class_name SpatialWorkspaceGenerativeHost
extends RefCounted
## Owns generative spatial UI parts, QuickLook file previews, 3D maps,
## OpenSCAD parts, web panels, and scene-graph snapshots.

const PANEL_SCENE := preload("res://scenes/ui/spatial_panel_3d.tscn")
const RuntimeMeshLoaderScript := preload("res://scripts/ui/runtime_mesh_loader.gd")
const Procedural3DBuilderScript := preload("res://scripts/ui/procedural_3d_builder.gd")
const Web3DModelFetcherScript := preload("res://scripts/ui/web_3d_model_fetcher.gd")
const SpatialMapDioramaScript := preload("res://scripts/ui/spatial_map_diorama.gd")
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")
const SpatialUiParserScript := preload("res://scripts/ui/spatial_ui_parser.gd")
const SpatialUiRenderer2DScript := preload("res://scripts/ui/spatial_ui_renderer_2d.gd")
const SpatialVolume3DScript := preload("res://scripts/ui/spatial_volume_3d.gd")
const SpatialVolumeRenderer3DScript := preload("res://scripts/ui/spatial_volume_renderer_3d.gd")
const SpatialWebPanel3DScript := preload("res://scripts/ui/spatial_web_panel_3d.gd")
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")

func get_generative_parts(ws: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid in ws._generative_order:
		var rec_v: Variant = ws._generative_parts.get(pid, null)
		if rec_v is Dictionary:
			var rec: Dictionary = rec_v as Dictionary
			var n: Variant = rec.get("node", null)
			if n is Node3D and is_instance_valid(n as Node3D):
				out.append({
					"id": pid,
					"kind": str(rec.get("kind", "")),
					"title": str(rec.get("title", "")),
					"node": n,
				})
	return out


func clear_generative_parts(ws: Node) -> int:
	var count: int = 0
	var ids: Array[String] = ws._generative_order.duplicate()
	for pid in ids:
		if _unregister_generative_part(ws, pid, true):
			count += 1
	ws._generative_parts.clear()
	ws._generative_order.clear()
	return count


func get_spatial_scene_snapshot(ws: Node, include_hidden: bool = true) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	if ws._scene_registry == null:
		return {"ok": false, "objects": []}
	var cam: Camera3D = ws._active_spatial_camera()
	var snap: Dictionary = ws._scene_registry.build_egocentric_snapshot(cam)
	if include_hidden:
		var all_objs: Array[Dictionary] = ws._scene_registry.list_objects(false)
		var hidden_ids: Array[String] = []
		for entry in all_objs:
			if not bool(entry.get("visible", true)):
				hidden_ids.append(str(entry.get("id", "")))
		snap["hidden_ids"] = hidden_ids
	var semantic_surfaces: Array[Dictionary] = []
	var env: Node3D = ws._get_spatial_environment()
	if env != null and env.has_method("get_semantic_surfaces"):
		var surfaces_var: Variant = env.call("get_semantic_surfaces")
		if surfaces_var is Array:
			for surface_var in (surfaces_var as Array):
				if surface_var is Dictionary:
					semantic_surfaces.append(surface_var as Dictionary)
	snap["semantic_surfaces_count"] = semantic_surfaces.size()
	snap["compact_context"] = ws._scene_registry.build_compact_llm_context(cam, semantic_surfaces)
	if env != null and env.has_method("get_unified_semantic_scene_graph"):
		var unified_graph_var: Variant = env.call("get_unified_semantic_scene_graph")
		if unified_graph_var is Dictionary:
			snap["semantic_scene_graph"] = unified_graph_var
	var xr_mgr: XRManagerScript = ws._get_xr_manager()
	if xr_mgr != null:
		snap["interaction_modes"] = {
			"left": str(xr_mgr.get_interaction_mode(0)),
			"right": str(xr_mgr.get_interaction_mode(1)),
			"dominant_hand": str(xr_mgr.get_dominant_hand()),
			"one_handed_mode": bool(xr_mgr.is_one_handed_mode()),
			"targeting_priority": str(xr_mgr.get_targeting_priority()),
		}
	var snap_aim_mode: String = "hand_ray"
	var snap_micro_enabled: bool = true
	var snap_mgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	if snap_mgr != null:
		snap_aim_mode = snap_mgr.get_string("indirect_aim_mode")
		snap_micro_enabled = snap_mgr.get_bool("microgestures_enabled")
	if xr_mgr != null:
		if xr_mgr.has_method("get_indirect_aim_mode"):
			snap_aim_mode = str(xr_mgr.call("get_indirect_aim_mode"))
		if xr_mgr.has_method("is_microgestures_enabled"):
			snap_micro_enabled = bool(xr_mgr.call("is_microgestures_enabled"))
	snap["indirect_aim_mode"] = snap_aim_mode
	snap["microgestures_enabled"] = snap_micro_enabled
	var mesh: Node3D = ws._get_pico_mesh_manager()
	if mesh != null:
		var room_scan: Dictionary = {"scan_state": "unavailable", "coverage_ratio": 0.0}
		if mesh.has_method("get_scan_state"):
			room_scan["scan_state"] = str(mesh.call("get_scan_state"))
		if mesh.has_method("get_scan_coverage"):
			var cov_raw: Variant = mesh.call("get_scan_coverage")
			if cov_raw is float or cov_raw is int:
				room_scan["coverage_ratio"] = float(cov_raw)
		if mesh.has_method("get_stats"):
			var stats_var: Variant = mesh.call("get_stats")
			if stats_var is Dictionary:
				room_scan["stats"] = stats_var
		snap["room_scan"] = room_scan
	snap["ok"] = true
	snap["generative_count"] = ws._generative_parts.size()
	return snap


## Delegates semantic environment inspection to the SpatialEnvironment hybrid
## AI dispatcher (LAN broker / Gemini grounding / local scene graph fallback).
func inspect_environment_ai(ws: Node, prompt: String = "", tier: String = "") -> Dictionary:
	var env: Node3D = ws._get_spatial_environment()
	if env == null or not env.has_method("trigger_hybrid_environment_inspect"):
		return {
			"ok": false,
			"tier": tier,
			"dispatched_async": false,
			"scene_graph": {},
			"error": "SpatialEnvironment no disponible",
		}
	var result_var: Variant = env.call("trigger_hybrid_environment_inspect", prompt, tier)
	if result_var is Dictionary:
		return result_var as Dictionary
	return {
		"ok": false,
		"tier": tier,
		"dispatched_async": false,
		"scene_graph": {},
		"error": "Respuesta inválida de SpatialEnvironment",
	}


## Queries the unified semantic scene graph for objects matching `query`
## (case-insensitive substring over label/title/name/kind). Empty query returns
## every node.
func query_room_objects(ws: Node, query: String = "") -> Dictionary:
	var env: Node3D = ws._get_spatial_environment()
	var graph: Dictionary = {}
	if env != null and env.has_method("get_unified_semantic_scene_graph"):
		var graph_var: Variant = env.call("get_unified_semantic_scene_graph")
		if graph_var is Dictionary:
			graph = graph_var as Dictionary
	if graph.is_empty():
		var snap: Dictionary = get_spatial_scene_snapshot(ws, false)
		var sg_var: Variant = snap.get("semantic_scene_graph", null)
		if sg_var is Dictionary:
			graph = sg_var as Dictionary
	var nodes: Array = []
	var nodes_var: Variant = graph.get("nodes", [])
	if nodes_var is Array:
		nodes = nodes_var as Array
	var clean_query: String = query.strip_edges().to_lower()
	var matches: Array = []
	for node_var in nodes:
		if not (node_var is Dictionary):
			continue
		var node_d: Dictionary = node_var as Dictionary
		if clean_query.is_empty() or _room_node_matches(ws, node_d, clean_query):
			matches.append(node_d)
	return {
		"ok": true,
		"query": clean_query,
		"count": matches.size(),
		"total": nodes.size(),
		"objects": matches,
		"semantic_scene_graph": {
			"relations": graph.get("relations", []),
			"surfaces_count": int(graph.get("surfaces_count", 0)),
			"tracks_count": int(graph.get("tracks_count", 0)),
			"tier": str(graph.get("tier", "")),
			"lan_configured": bool(graph.get("lan_configured", false)),
			"gemini_configured": bool(graph.get("gemini_configured", false)),
		},
	}


func _room_node_matches(ws: Node, node_data: Dictionary, query_lower: String) -> bool:
	for key in ["label", "semantic_label", "title", "name", "kind", "surface_kind", "node_kind", "source"]:
		if node_data.has(key):
			var text: String = str(node_data.get(key, "")).to_lower()
			if not text.is_empty() and text.contains(query_lower):
				return true
	return false


func manipulate_spatial_object(ws: Node, params: Dictionary) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	if ws._object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	var cam: Camera3D = ws._active_spatial_camera()
	var utterance: String = str(params.get("utterance", "")).strip_edges()
	var anim: bool = bool(params.get("animate", DisplayServer.get_name() != "headless"))
	var res: Dictionary = {}
	if not utterance.is_empty() and str(params.get("action", "")).strip_edges().is_empty():
		res = ws._object_controller.parse_and_execute_voice(utterance, cam, anim)
	else:
		var clean_params: Dictionary = params.duplicate(true)
		if not clean_params.has("animate"):
			clean_params["animate"] = anim
		res = ws._object_controller.manipulate(clean_params, cam, true)
	var sum: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not sum.is_empty():
		ws._show_settings_toast(sum)
	return res


func arrange_spatial_workspace(ws: Node, mode: String, params: Dictionary = {}) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	var clean_mode: String = mode.strip_edges().to_lower()
	if clean_mode == "clear_generative":
		var removed: int = clear_generative_parts(ws)
		ws._show_settings_toast("Partes cerradas: %d" % removed)
		return {"ok": true, "mode": clean_mode, "cleared": removed, "summary": "Partes generativas limpiadas (%d)" % removed}
	if ws._object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	var cam: Camera3D = ws._active_spatial_camera()
	var res: Dictionary = ws._object_controller.arrange_workspace(clean_mode, params, cam)
	var sum: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not sum.is_empty():
		ws._show_settings_toast(sum)
	return res


func undo_spatial_action(ws: Node) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	if ws._object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	return ws._object_controller.undo()


func redo_spatial_action(ws: Node) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	if ws._object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	return ws._object_controller.redo()


func render_spatial_part(ws: Node, spec_or_text: Variant, options: Dictionary = {}) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	var parsed: Dictionary = SpatialUiParserScript.parse_spec(spec_or_text)
	if not bool(parsed.get("ok", false)):
		return {
			"ok": false,
			"error": str(parsed.get("error", "Especificación spatial-ui inválida")),
			"retry_prompt": str(parsed.get("retry_prompt", "")),
		}
	var spec: Dictionary = (parsed.get("spec", {}) as Dictionary).duplicate(true)
	var part_id: String = str(spec.get("part_id", options.get("part_id", ""))).strip_edges()
	if part_id.is_empty():
		ws._generative_counter += 1
		part_id = "part_%d" % ws._generative_counter
	spec["part_id"] = part_id

	var title: String = str(options.get("title", spec.get("title", "Parte Espacial"))).strip_edges()
	if title.is_empty():
		title = "Parte Espacial"
	var container: String = str(options.get("container", spec.get("container", "window"))).strip_edges().to_lower()
	if ws._generative_parts.has(part_id):
		_unregister_generative_part(ws, part_id, true)
	_evict_generative_if_needed(ws, part_id)

	var host_3d: Node3D = ws._get_generative_host()
	var smgr: SpatialSettingsManagerScript = ws.get_settings_manager()

	if container == "web":
		var root_node: Variant = spec.get("root", {})
		var web_url: String = str(options.get("url", ""))
		var web_html: String = str(options.get("html", ""))
		if root_node is Dictionary:
			var rn: Dictionary = root_node as Dictionary
			if web_url.is_empty():
				web_url = str(rn.get("url", ""))
			if web_html.is_empty():
				web_html = str(rn.get("html", ""))
		return open_web_url(ws, web_url, title, web_html)

	if container == "volume":
		var vol := SpatialVolume3DScript.new()
		vol.name = "GenVolume_%s" % part_id.replace(".", "_")
		vol.volume_id = part_id
		vol.volume_title = title
		var bounds_v: Variant = spec.get("bounds_m", null)
		if bounds_v is Vector3:
			vol.volume_bounds = bounds_v as Vector3
		elif bounds_v is Array and (bounds_v as Array).size() >= 3:
			var barr: Array = bounds_v as Array
			vol.volume_bounds = Vector3(maxf(float(barr[0]), 0.25), maxf(float(barr[1]), 0.25), maxf(float(barr[2]), 0.25))
		host_3d.add_child(vol)
		_place_generative_node(ws, vol, ws._generative_order.size(), str(options.get("placement_hint", "")))

		var vol_scale: float = smgr.get_float("default_volume_scale") if smgr != null else 1.0
		vol.scale = Vector3.ONE * clampf(vol_scale, 0.4, 2.0)

		var renderer_3d := SpatialVolumeRenderer3DScript.new()
		renderer_3d.name = "VolumeRenderer3D"
		vol.add_child(renderer_3d)
		renderer_3d.set_volume(vol)
		var built_ok: bool = renderer_3d.render_spec(spec)
		if renderer_3d.has_signal("callout_clicked"):
			renderer_3d.callout_clicked.connect(_on_spatial_volume_callout_clicked)
		if renderer_3d.has_signal("sub_action_triggered"):
			renderer_3d.sub_action_triggered.connect(_on_spatial_volume_sub_action)
		if smgr != null and bool(smgr.get_bool("auto_tabletop_snap")):
			vol.snap_to_tabletop = true
			vol.snap_to_tabletop_surface()
		_apply_settings_to_generative_node(ws, vol)
		_track_generative_part(ws, part_id, vol, "volume", title, [part_id, title, "volumen"], {"container": "volume", "rendered_nodes": renderer_3d.get_rendered_node_count()})
		ws._show_settings_toast("Volumen: %s" % title)
		return {
			"ok": built_ok,
			"part_id": part_id,
			"container": "volume",
			"title": title,
			"rendered_nodes": renderer_3d.get_rendered_node_count(),
			"node": vol,
		}

	var panel := PANEL_SCENE.instantiate() as Node3D
	if panel == null:
		return {"ok": false, "error": "No se pudo instanciar PANEL_SCENE"}
	panel.name = "GenPanel_%s" % part_id.replace(".", "_")
	if panel.get("panel_size") != null:
		panel.set("panel_size", Vector2(0.88, 0.62))
	host_3d.add_child(panel)
	_place_generative_node(ws, panel, ws._generative_order.size(), str(options.get("placement_hint", "")))

	var content_root: Control = _ensure_panel_content_root(ws, panel)
	var renderer_2d := SpatialUiRenderer2DScript.new()
	renderer_2d.name = "SpatialUiRenderer2D"
	if content_root != null:
		var margin := MarginContainer.new()
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 24)
		margin.add_theme_constant_override("margin_top", 22)
		margin.add_theme_constant_override("margin_right", 24)
		margin.add_theme_constant_override("margin_bottom", 22)
		content_root.add_child(margin)
		var scroll := ScrollContainer.new()
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin.add_child(scroll)
		scroll.add_child(renderer_2d)

	var ok_2d: bool = renderer_2d.render_spec(spec, true)
	if renderer_2d.has_signal("action_triggered"):
		renderer_2d.action_triggered.connect(ws._on_spatial_ui_action_triggered.bind(renderer_2d))
	if renderer_2d.has_signal("edit_requested"):
		renderer_2d.edit_requested.connect(ws._on_spatial_ui_edit_requested.bind(renderer_2d))
	_apply_settings_to_generative_node(ws, panel)
	_track_generative_part(ws, part_id, panel, "window", title, [part_id, title, "panel"], {"container": "window", "renderer_2d": renderer_2d})
	ws._show_settings_toast("UI: %s" % title)
	return {
		"ok": ok_2d,
		"part_id": part_id,
		"container": "window",
		"title": title,
		"node": panel,
		"renderer": renderer_2d,
	}


func preview_any_file(ws: Node, path_or_url: String, options: Dictionary = {}) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	if ws._quick_look == null:
		return {"ok": false, "error": "SpatialQuickLook no inicializado"}
	var target: String = path_or_url.strip_edges()
	var img_query: String = str(options.get("query", "")).strip_edges()
	var res: Dictionary = {}
	if target.is_empty() and not img_query.is_empty():
		res = ws._quick_look.search_web_images(img_query, int(options.get("max_results", 8)), options)
	else:
		res = ws._quick_look.preview_file(target, options)
	return res


func show_spatial_map(ws: Node, query: String, options: Dictionary = {}) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	var clean_query: String = query.strip_edges()
	var title: String = str(options.get("title", clean_query if not clean_query.is_empty() else "Diorama Topográfico 3D")).strip_edges()
	ws._generative_counter += 1
	var part_id: String = "map_%d" % ws._generative_counter
	_evict_generative_if_needed(ws, part_id)

	var host_3d: Node3D = ws._get_generative_host()
	var vol := SpatialVolume3DScript.new()
	vol.name = "GenMapVolume_%d" % ws._generative_counter
	vol.volume_id = part_id
	vol.volume_title = title
	vol.volume_bounds = Vector3(0.68, 0.44, 0.68)
	host_3d.add_child(vol)
	_place_generative_node(ws, vol, ws._generative_order.size())

	var smgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	var vol_scale: float = smgr.get_float("default_volume_scale") if smgr != null else 1.0
	vol.scale = Vector3.ONE * clampf(vol_scale, 0.4, 2.0)

	var diorama := SpatialMapDioramaScript.new()
	diorama.name = "SpatialMapDiorama"
	diorama.auto_load_on_ready = false
	diorama.allow_network = DisplayServer.get_name() != "headless"
	if not clean_query.is_empty():
		diorama.place_name = clean_query
	if options.has("zoom"):
		diorama.zoom = int(options.get("zoom", 14))
	vol.set_content_node(diorama, true)
	diorama.build_offline_demo_diorama()
	vol.auto_fit_content()

	if DisplayServer.get_name() != "headless":
		if options.has("lat") and options.has("lon"):
			diorama.load_coordinates(float(options["lat"]), float(options["lon"]), title)
		elif not clean_query.is_empty():
			diorama.load_place(clean_query)

	if smgr != null and bool(smgr.get_bool("auto_tabletop_snap")):
		vol.snap_to_tabletop = true
		vol.snap_to_tabletop_surface()
	_apply_settings_to_generative_node(ws, vol)
	_track_generative_part(ws, part_id, vol, "volume", title, [part_id, title, clean_query, "mapa", "map"], {"query": clean_query})
	ws._show_settings_toast("Mapa: %s" % title)
	return {
		"ok": true,
		"part_id": part_id,
		"title": title,
		"query": clean_query,
		"node": vol,
		"diorama": diorama,
	}


func open_web_url(ws: Node, url: String, title: String = "", html: String = "") -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	ws._generative_counter += 1
	var part_id: String = "web_%d" % ws._generative_counter
	_evict_generative_if_needed(ws, part_id)

	var panel := SpatialWebPanel3DScript.new()
	panel.name = "GenWebPanel_%d" % ws._generative_counter
	var host_3d: Node3D = ws._get_generative_host()
	host_3d.add_child(panel)
	_place_generative_node(ws, panel, ws._generative_order.size())

	var clean_url: String = url.strip_edges()
	var resolved_title: String = title.strip_edges()
	if not html.strip_edges().is_empty():
		if resolved_title.is_empty():
			resolved_title = "HTML Espacial"
		panel.load_html(html, resolved_title)
	else:
		if clean_url.is_empty():
			clean_url = "https://www.openstreetmap.org"
		if resolved_title.is_empty():
			resolved_title = clean_url
		panel.load_url(clean_url, resolved_title)

	_apply_settings_to_generative_node(ws, panel)
	_track_generative_part(ws, part_id, panel, "web", resolved_title, [part_id, resolved_title, "web", "navegador"], {"url": clean_url})
	ws._show_settings_toast("Web: %s" % resolved_title)
	return {
		"ok": true,
		"part_id": part_id,
		"title": resolved_title,
		"url": clean_url,
		"android_surface": panel.is_android_surface_active(),
		"node": panel,
	}


func compile_openscad_part(ws: Node, scad_code: String, title: String = "OpenSCAD 3D") -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	var resolved_title: String = title.strip_edges()
	if resolved_title.is_empty():
		resolved_title = "OpenSCAD 3D"
	ws._generative_counter += 1
	var part_id: String = "scad_%d" % ws._generative_counter
	_evict_generative_if_needed(ws, part_id)

	var host_3d: Node3D = ws._get_generative_host()
	var vol := SpatialVolume3DScript.new()
	vol.name = "GenScadVolume_%d" % ws._generative_counter
	vol.volume_id = part_id
	vol.volume_title = resolved_title
	host_3d.add_child(vol)
	_place_generative_node(ws, vol, ws._generative_order.size())

	var smgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	var sidecar_url: String = "http://127.0.0.1:4120"
	if smgr != null:
		var cfg_url: String = smgr.get_string("openscad_sidecar_url").strip_edges()
		if not cfg_url.is_empty():
			sidecar_url = cfg_url
		vol.scale = Vector3.ONE * clampf(smgr.get_float("default_volume_scale"), 0.4, 2.0)

	# Store SCAD code for anchor fidelity
	vol.set_meta("scad_code", scad_code)

	var compiled_started: bool = false
	var built_fb: Dictionary = Procedural3DBuilderScript.build_object_node(resolved_title)
	var fb_node: Variant = built_fb.get("node", null)
	if fb_node is Node3D:
		vol.set_content_node(fb_node as Node3D, true)
		vol.set_meta("procedural_fallback", true)
	if not scad_code.strip_edges().is_empty() and DisplayServer.get_name() != "headless":
		compiled_started = true
		RuntimeMeshLoaderScript.request_openscad_compile(host_3d, scad_code, sidecar_url, func(res: Dictionary) -> void:
			if not is_instance_valid(vol):
				return
			var n_var: Variant = res.get("node", null)
			if bool(res.get("ok", false)) and n_var is Node3D:
				vol.set_content_node(n_var as Node3D, true)
				vol.set_meta("procedural_fallback", false)
				vol.set_meta("openscad_refined", true)
				vol.set_meta("scad_code", scad_code)
				ws._status("OpenSCAD: %s" % resolved_title)
			else:
				ws._status("3D procedural activo (%s · sidecar offline)" % resolved_title)
		)

	_apply_settings_to_generative_node(ws, vol)
	_track_generative_part(ws, part_id, vol, "volume", resolved_title, [part_id, resolved_title, "openscad", "cad"], {"sidecar_url": sidecar_url})
	ws._show_settings_toast("OpenSCAD: %s" % resolved_title)
	return {
		"ok": true,
		"part_id": part_id,
		"title": resolved_title,
		"sidecar_url": sidecar_url,
		"compile_dispatched": compiled_started,
		"scad_code": scad_code,
		"node": vol,
	}


func search_3d_models_web(ws: Node, query: String = "", count: int = 3, options: Dictionary = {}) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	var n_count: int = clampi(count, 1, 4)
	var matches: Array[Dictionary] = Web3DModelFetcherScript.search_catalog(query, n_count)
	var host_3d: Node3D = ws._get_generative_host()
	var smgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	var vol_scale: float = clampf(smgr.get_float("default_volume_scale"), 0.4, 2.0) if smgr != null else 1.0
	var cam: Camera3D = ws._active_spatial_camera()
	var origin: Vector3 = Vector3(0.0, 1.38, 0.0)
	var forward: Vector3 = Vector3(0.0, 0.0, -1.0)
	if cam != null and is_instance_valid(cam):
		origin = cam.global_position
		forward = -cam.global_basis.z
		forward.y = 0.0
		forward = forward.normalized() if forward.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)

	var spawned: Array[Dictionary] = []
	var spawned_nodes: Array[Node3D] = []
	var spread_deg: float = 20.0
	var base_dist: float = maxf(float(options.get("distance_m", 1.22)), ws.GENERATIVE_PLACE_MIN_M)
	for i in range(matches.size()):
		var entry: Dictionary = matches[i]
		ws._generative_counter += 1
		var part_id: String = "web3d_%s_%d" % [String(entry.get("id", "m")), ws._generative_counter]
		_evict_generative_if_needed(ws, part_id)
		var vol := SpatialVolume3DScript.new()
		vol.name = "Web3DModel_%s_%d" % [String(entry.get("id", "m")), ws._generative_counter]
		vol.volume_id = part_id
		vol.volume_title = String(entry.get("title", "Modelo 3D"))
		vol.volume_bounds = Vector3(0.38, 0.38, 0.38)
		vol.snap_to_tabletop = false
		vol.turntable_enabled = true
		host_3d.add_child(vol)
		var centered_i: float = float(i) - float(matches.size() - 1) * 0.5
		var angle_rad: float = deg_to_rad(centered_i * spread_deg)
		var dir: Vector3 = forward.rotated(Vector3.UP, angle_rad)
		var pos: Vector3 = origin + dir * base_dist
		pos.y = origin.y + 0.04 + (0.06 if (i % 2 == 1) else -0.04)
		vol.global_position = pos
		var to_user: Vector3 = origin - pos
		to_user.y = 0.0
		if to_user.length_squared() > 0.0001:
			vol.rotation = Vector3(0.0, atan2(to_user.x, to_user.z), 0.0)
		vol.scale = Vector3.ONE * vol_scale
		vol.set_meta("face_orbit", true)
		vol.set_meta("provenance", "catalogo_cc0")
		vol.set_meta("provider", "catalogo_cc0")
		# Store source_url and glb_url for anchor fidelity (before async fetch completes)
		var glb_url: String = String(entry.get("glb_url", ""))
		if not glb_url.is_empty():
			vol.set_meta("source_url", glb_url)
			vol.set_meta("glb_url", glb_url)
		Web3DModelFetcherScript.fetch_and_attach_glb(host_3d, entry, vol, func(fetch_res: Dictionary) -> void:
			if bool(fetch_res.get("glb_loaded", false)):
				ws._status("GLB listo: %s" % String(fetch_res.get("title", "")))
		)
		_apply_settings_to_generative_node(ws, vol)
		_track_generative_part(ws, part_id, vol, "volume", vol.volume_title, [part_id, vol.volume_title, "modelo 3d", "glb"], {"url": String(entry.get("glb_url", "")), "query": query})
		spawned_nodes.append(vol)
		spawned.append({
			"part_id": part_id,
			"node_name": vol.name,
			"title": vol.volume_title,
			"glb_url": String(entry.get("glb_url", "")),
			"fallback_kind": String(entry.get("fallback_kind", "cube")),
			"provider": "catalogo_cc0",
			"source": "khronos_gltf_sample_assets",
		})

	var rt: Variant = ws.call("get_agent_runtime") if ws.has_method("get_agent_runtime") else null
	if rt != null and rt.has_method("record_action") and not spawned_nodes.is_empty():
		var refs: Array = []
		for n in spawned_nodes:
			refs.append(weakref(n))
		rt.call("record_action", str(options.get("actor", "orb_voice")), "Buscar modelos 3D (%d)" % spawned.size(), func() -> void:
			for wr in refs:
				var obj: Variant = (wr as WeakRef).get_ref()
				if obj is Node3D and is_instance_valid(obj):
					(obj as Node3D).visible = false
		, func() -> void:
			for wr in refs:
				var obj: Variant = (wr as WeakRef).get_ref()
				if obj is Node3D and is_instance_valid(obj):
					(obj as Node3D).visible = true
		)

	ws._show_settings_toast("Catálogo 3D CC0: %d modelos" % spawned.size())
	return {
		"ok": true,
		"query": query,
		"count": spawned.size(),
		"models": spawned,
		"reply": "Dale",
		"provider": "catalogo_cc0",
		"provenance": "Catálogo CC0 (Khronos glTF-Sample-Assets)",
	}


func create_3d_object(ws: Node, description: String, options: Dictionary = {}) -> Dictionary:
	if not ws._spatial_engines_initialized:
		ws._init_spatial_ai_engines()
	var built: Dictionary = Procedural3DBuilderScript.build_object_node(description)
	var kind: String = String(built.get("kind", "chair"))
	var resolved_title: String = String(options.get("title", built.get("title", "Objeto 3D"))).strip_edges()
	if resolved_title.is_empty():
		resolved_title = String(built.get("title", "Objeto 3D"))
	var scad_code: String = String(built.get("scad_code", ""))
	ws._generative_counter += 1
	var part_id: String = "obj3d_%s_%d" % [kind, ws._generative_counter]
	_evict_generative_if_needed(ws, part_id)

	var host_3d: Node3D = ws._get_generative_host()
	var vol := SpatialVolume3DScript.new()
	vol.name = "Gen3D_%s_%d" % [kind.capitalize(), ws._generative_counter]
	vol.volume_id = part_id
	vol.volume_title = resolved_title
	vol.volume_bounds = Vector3(0.46, 0.56, 0.46) if kind == "chair" else Vector3(0.44, 0.44, 0.44)
	vol.snap_to_tabletop = false
	vol.turntable_enabled = false
	host_3d.add_child(vol)

	var cam: Camera3D = ws._active_spatial_camera()
	var origin: Vector3 = Vector3(0.0, 1.38, 0.0)
	var forward: Vector3 = Vector3(0.0, 0.0, -1.0)
	if cam != null and is_instance_valid(cam):
		origin = cam.global_position
		forward = -cam.global_basis.z
		forward.y = 0.0
		forward = forward.normalized() if forward.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)
	var dist: float = maxf(float(options.get("distance_m", 1.18)), ws.GENERATIVE_PLACE_MIN_M)
	var pos: Vector3 = origin + forward * dist
	pos.y = origin.y - 0.06
	vol.global_position = pos
	var to_user: Vector3 = origin - pos
	to_user.y = 0.0
	if to_user.length_squared() > 0.0001:
		vol.rotation = Vector3(0.0, atan2(to_user.x, to_user.z) + deg_to_rad(-22.0), 0.0)
	vol.set_meta("face_orbit", true)

	var obj_node: Variant = built.get("node", null)
	if obj_node is Node3D:
		vol.set_content_node(obj_node as Node3D, true)
	vol.set_meta("object_kind", kind)
	vol.set_meta("procedural_3d", true)
	vol.set_meta("generator", "procedural")
	vol.set_meta("provenance", "procedural")
	# Store SCAD code template for anchor fidelity (even if not dispatched)
	vol.set_meta("scad_code", scad_code)

	var smgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	if smgr != null:
		vol.scale = Vector3.ONE * clampf(smgr.get_float("default_volume_scale"), 0.4, 2.0)

	var use_openscad: bool = bool(options.get("use_openscad", false))
	var scad_dispatched: bool = false
	if use_openscad and not scad_code.is_empty() and DisplayServer.get_name() != "headless":
		var sidecar_url: String = "http://127.0.0.1:4120"
		if smgr != null and not smgr.get_string("openscad_sidecar_url").strip_edges().is_empty():
			sidecar_url = smgr.get_string("openscad_sidecar_url").strip_edges()
		scad_dispatched = true
		RuntimeMeshLoaderScript.request_openscad_compile(host_3d, scad_code, sidecar_url, func(res: Dictionary) -> void:
			if not is_instance_valid(vol):
				return
			var n_var: Variant = res.get("node", null)
			if bool(res.get("ok", false)) and n_var is Node3D:
				vol.set_content_node(n_var as Node3D, true)
				vol.set_meta("openscad_refined", true)
				vol.set_meta("scad_code", scad_code)
				ws._status("OpenSCAD refinó: %s" % resolved_title)
		)

	_apply_settings_to_generative_node(ws, vol)
	_track_generative_part(ws, part_id, vol, "volume", resolved_title, [part_id, resolved_title, kind, "3d"], {"kind": kind, "description": description})
	var rt: Variant = ws.call("get_agent_runtime") if ws.has_method("get_agent_runtime") else null
	if rt != null and rt.has_method("record_action"):
		var vol_ref: WeakRef = weakref(vol)
		rt.call("record_action", str(options.get("actor", "orb_voice")), "Crear %s" % resolved_title, func() -> void:
			var obj: Variant = vol_ref.get_ref()
			if obj is Node3D and is_instance_valid(obj):
				(obj as Node3D).visible = false
		, func() -> void:
			var obj: Variant = vol_ref.get_ref()
			if obj is Node3D and is_instance_valid(obj):
				(obj as Node3D).visible = true
		)

	ws._show_settings_toast("3D procedural: %s" % resolved_title)
	return {
		"ok": true,
		"part_id": part_id,
		"node_name": vol.name,
		"kind": kind,
		"title": resolved_title,
		"openscad_dispatched": scad_dispatched,
		"reply": "Dale",
		"generator": "procedural",
		"provenance": "Procedural multiparte" + (" + OpenSCAD" if scad_dispatched else ""),
		"description": description,
		"scad_code": scad_code,
		"node": vol,
	}


func _ensure_panel_content_root(ws: Node, panel: Node3D) -> Control:
	if panel == null:
		return null
	var viewport := panel.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var existing := viewport.get_node_or_null("Content") as Control
	if existing != null:
		return existing
	var content := Control.new()
	content.name = "Content"
	viewport.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.move_child(content, 0)
	var panel_root := viewport.get_node_or_null("PanelRoot") as Control
	if panel_root != null:
		content.theme = panel_root.theme
	var demo := viewport.get_node_or_null("PanelRoot/Margin") as Control
	if demo != null:
		demo.visible = false
	return content


## Distance used for generative placement. Keeps generated panels/volumes out
## of the 0.50 m – 0.80 m direct/indirect hysteresis band.
func _resolve_generative_distance(ws: Node, requested_m: float, prefer_direct: bool) -> float:
	var distance: float = requested_m
	if prefer_direct:
		distance = clampf(distance, ws.GENERATIVE_PLACE_DIRECT_MIN_M, ws.GENERATIVE_PLACE_DIRECT_M)
		return distance
	distance = maxf(distance, ws.GENERATIVE_PLACE_MIN_M)
	if distance > ws.GENERATIVE_PLACE_BAND_MIN_M and distance < ws.GENERATIVE_PLACE_BAND_MAX_M:
		distance = ws.GENERATIVE_PLACE_MIN_M
	return distance


func _place_generative_node(ws: Node, node: Node3D, slot_idx: int, placement_hint: String = "") -> void:
	if node == null:
		return
	var cam: Camera3D = ws._active_spatial_camera()
	var origin: Vector3 = Vector3(0.0, 1.38, 0.0)
	var forward: Vector3 = Vector3(0.0, 0.0, -1.0)
	if cam != null and is_instance_valid(cam):
		origin = cam.global_position
		forward = -cam.global_basis.z
		forward.y = 0.0
		if forward.length_squared() < 0.0001:
			forward = Vector3(0.0, 0.0, -1.0)
		else:
			forward = forward.normalized()
	var hint: String = placement_hint.strip_edges().to_lower()
	if hint.is_empty() and node.has_meta("placement_hint"):
		hint = str(node.get_meta("placement_hint", "")).strip_edges().to_lower()
	var prefer_direct: bool = hint == "near" or hint == "direct" or hint == "reach" or hint == "hand" or hint == "cerca"
	var place_distance: float = _resolve_generative_distance(ws, ws.GENERATIVE_PLACE_DEFAULT_M, prefer_direct)
	var step_idx: int = slot_idx % 5
	var offset_i: int = step_idx - 2
	var angle_rad: float = deg_to_rad(float(offset_i) * 20.0)
	var rot_dir: Vector3 = forward.rotated(Vector3.UP, angle_rad)
	var pos: Vector3 = origin + rot_dir * place_distance
	pos.y = origin.y - 0.08 + float(slot_idx / 5) * 0.16
	node.global_position = pos
	var to_user: Vector3 = origin - pos
	to_user.y = 0.0
	if to_user.length_squared() > 0.0001:
		node.rotation = Vector3(0.0, atan2(to_user.x, to_user.z), 0.0)
	# Ambient parts also orbit back into the gaze arc when the user turns away.
	node.set_meta("face_orbit", true)


func _track_generative_part(ws: Node, part_id: String, node: Node3D, kind: String, title: String, aliases: Array = [], extra: Dictionary = {}) -> void:
	if node == null or not is_instance_valid(node):
		return
	ws._generative_parts[part_id] = {
		"id": part_id,
		"node": node,
		"kind": kind,
		"title": title,
		"extra": extra.duplicate(true),
	}
	if not ws._generative_order.has(part_id):
		ws._generative_order.append(part_id)
	if ws._scene_registry != null:
		ws._scene_registry.register_object(part_id, node, kind, title, aliases, extra)
	if node.has_signal("placement_state_changed") and not node.is_connected("placement_state_changed", ws._on_panel_placement_state_changed):
		node.connect("placement_state_changed", ws._on_panel_placement_state_changed)
	if node.has_signal("close_requested") and not node.is_connected("close_requested", ws._on_generative_part_close_requested.bind(part_id)):
		node.connect("close_requested", ws._on_generative_part_close_requested.bind(part_id))
	if node.has_signal("panel_focused") and not node.is_connected("panel_focused", ws._on_panel_focused):
		node.connect("panel_focused", ws._on_panel_focused)
	if node.has_signal("volume_focused") and not node.is_connected("volume_focused", ws._on_panel_focused):
		node.connect("volume_focused", ws._on_panel_focused)
	ws._apply_pending_surface_anchor(node)


func _unregister_generative_part(ws: Node, part_id: String, free_node: bool) -> bool:
	var existed: bool = ws._generative_parts.has(part_id)
	var rec_v: Variant = ws._generative_parts.get(part_id, null)
	ws._generative_parts.erase(part_id)
	ws._generative_order.erase(part_id)
	if ws._scene_registry != null:
		ws._scene_registry.unregister_object(part_id)
	if free_node and rec_v is Dictionary:
		var node_v: Variant = (rec_v as Dictionary).get("node", null)
		if node_v is Node and is_instance_valid(node_v as Node):
			(node_v as Node).queue_free()
	return existed


func _is_part_pinned(ws: Node, part_id: String) -> bool:
	var rec_v: Variant = ws._generative_parts.get(part_id, null)
	if not (rec_v is Dictionary):
		return false
	var node_v: Variant = (rec_v as Dictionary).get("node", null)
	if node_v is Node and is_instance_valid(node_v as Node):
		var node: Node = node_v as Node
		if node.has_method("is_pinned"):
			return bool(node.call("is_pinned"))
		if node.has_meta("pinned"):
			return bool(node.get_meta("pinned", false))
	return false


func _evict_generative_if_needed(ws: Node, incoming_id: String) -> void:
	var smgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	var limit: int = 8
	if smgr != null:
		limit = clampi(int(round(smgr.get_float("max_generative_parts"))), 1, 20)
	var safety: int = 32
	while ws._generative_order.size() >= limit and safety > 0:
		safety -= 1
		var candidate: String = ""
		for pid in ws._generative_order:
			if pid == incoming_id:
				continue
			if not _is_part_pinned(ws, pid):
				candidate = pid
				break
		if candidate.is_empty():
			break
		_unregister_generative_part(ws, candidate, true)


func _on_generative_part_close_requested(ws: Node, part_id: String) -> void:
	_unregister_generative_part(ws, part_id, true)


func _apply_settings_to_generative_node(ws: Node, node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var smgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	if smgr == null:
		return
	if node.has_method("apply_spatial_settings"):
		node.call("apply_spatial_settings", smgr.get_all_settings())
	if node.has_method("apply_interaction_rules"):
		node.call("apply_interaction_rules", smgr.get_all_rules())


func _on_spatial_ui_action_triggered(ws: Node, part_id: String, action: Dictionary, collected_values: Dictionary, renderer_node: Variant) -> void:
	var act_type: String = str(action.get("type", "callback")).strip_edges().to_lower()
	match act_type:
		"dismiss":
			_unregister_generative_part(ws, part_id, true)
			return
		"workspace_action":
			var act_name: String = str(action.get("action", action.get("event", "")))
			if act_name == "arrange":
				arrange_spatial_workspace(ws, str(action.get("mode", "arc")), action)
			elif ws._object_controller != null:
				manipulate_spatial_object(ws, action)
			else:
				ws._on_workspace_action_requested(act_name, action)
			return
		"patch_live_json":
			var patch_obj: Variant = action.get("patch", action)
			ws.patch_live_interaction_json(patch_obj, "ui", "spatial_ui:%s" % part_id)
			return
		"open_file":
			preview_any_file(ws, str(action.get("path", "")), action)
			return
		"open_url":
			open_web_url(ws, str(action.get("url", "")), str(action.get("title", "")))
			return

	var ev_name: String = str(action.get("event", "action"))
	if renderer_node != null and is_instance_valid(renderer_node) and renderer_node.has_method("freeze_snapshot"):
		renderer_node.call("freeze_snapshot", ev_name)
	var pairs: Array[String] = []
	for k in collected_values.keys():
		pairs.append("%s: %s" % [str(k), str(collected_values[k])])
	var summary_msg: String = ("Responded with: %s" % ", ".join(pairs)) if not pairs.is_empty() else ("Pressed: %s" % ev_name)
	ws._status("%s -> %s" % [part_id, summary_msg])
	var t2d: Node = ws._find_transcript_2d()
	if t2d != null and t2d.has_method("get_gpt_live_client"):
		var client: Variant = t2d.call("get_gpt_live_client")
		if client != null and client.has_method("is_live_connected") and bool(client.call("is_live_connected")):
			if client.has_method("send_text_turn"):
				client.call("send_text_turn", "[UI %s] %s" % [part_id, summary_msg])


func _on_spatial_ui_edit_requested(ws: Node, part_id: String, _prior_spec: Dictionary, renderer_node: Variant) -> void:
	if renderer_node != null and is_instance_valid(renderer_node) and renderer_node.has_method("unfreeze"):
		renderer_node.call("unfreeze")
	ws._status("Editando %s" % part_id)


func _on_spatial_volume_callout_clicked(ws: Node, part_id: String, callout_id: String, payload: Dictionary) -> void:
	var lbl: String = str(payload.get("label", callout_id))
	ws._show_settings_toast("%s · %s" % [part_id, lbl])


func _on_spatial_volume_sub_action(ws: Node, part_id: String, action: Dictionary) -> void:
	_on_spatial_ui_action_triggered(ws, part_id, action, {}, null)


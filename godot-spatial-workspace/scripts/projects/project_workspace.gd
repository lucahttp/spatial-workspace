class_name SpatialProjectWorkspace
extends Node3D
## Native Godot host for a `.spatialworkspace` project.
##
## Creates the project's spatial instruments as regular SpatialPanel3D windows
## (native Control surfaces), builds the 3D Idea Map + pointer-only dashed
## tether layer, wires selection across surfaces, and autosaves layout/state.

signal project_loaded(project_id: String)
signal project_closed(project_id: String)
signal barrio_selection_changed(key: String, source: String)
signal local_selection_changed(local_id: String, source: String)
signal item_focused(item_id: String)
signal context_changed(context: Dictionary)

const StoreScript := preload("res://scripts/projects/spatial_project_store.gd")
const SessionScript := preload("res://scripts/projects/spatial_project_session.gd")
const PinServiceScript := preload("res://scripts/projects/project_pin_service.gd")
const CompareServiceScript := preload("res://scripts/projects/project_compare_service.gd")
const DataScript := preload("res://scripts/projects/project_data.gd")
const IdeaMapScript := preload("res://scripts/projects/project_idea_map.gd")
const TetherLayerScript := preload("res://scripts/projects/idea_map_tether_layer.gd")
const SpotlightDockScript := preload("res://scripts/projects/project_spotlight_dock.gd")
const MapPanelScript := preload("res://scripts/ui/project/project_map_panel.gd")
const InsightsPanelScript := preload("res://scripts/ui/project/project_insights_panel.gd")
const ListingPanelScript := preload("res://scripts/ui/project/project_listing_panel.gd")
const ChatPanelScript := preload("res://scripts/ui/project/project_chat_panel.gd")
const DocPanelScript := preload("res://scripts/ui/project/project_doc_panel.gd")
const PANEL_SCENE := preload("res://scenes/ui/spatial_panel_3d.tscn")
const WebPanelScript := preload("res://scripts/ui/spatial_web_panel_3d.gd")
const SpatialVolume3DScript := preload("res://scripts/ui/spatial_volume_3d.gd")
const Web3DModelFetcherScript := preload("res://scripts/ui/web_3d_model_fetcher.gd")
const Procedural3DBuilderScript := preload("res://scripts/ui/procedural_3d_builder.gd")
const RuntimeMeshLoaderScript := preload("res://scripts/ui/runtime_mesh_loader.gd")
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")
const OrganizerShelfScript := preload("res://scripts/workspace/spatial_organizer_shelf_3d.gd")
const SAVE_DEBOUNCE_SEC := 0.85
const SHELF_EXCLUDED_IDS := ["gallery_tabs", "orbe", "orb", "spotlight", "spotlight_dock", "idea_map", "carousel", "graph", "pads"]
const WEB_SURFACE_PX_PER_M := 1000.0

var _ws: Node = null
var _store = null
var _session: RefCounted = null
var _project: Dictionary = {}
var _data: Dictionary = {}
var _project_id: String = ""
var _loaded: bool = false
var _items_by_id: Dictionary = {}
var _panels: Dictionary = {} # item_id -> SpatialPanel3D / WebPanel / Volume
var _content_by_item: Dictionary = {} # item_id -> Control (native panel content)
var _web_panels: Dictionary = {} # item_id -> SpatialWebPanel3D
var _registry_ids: Dictionary = {} # item_id -> registry object id
var _idea_map: Node3D = null
var _tether_layer: Node3D = null
var _gallery: Node3D = null
var _spotlight_dock: Node3D = null
var _selection_barrio: String = ""
var _selection_local: String = ""
var _dirty: bool = false
var _save_elapsed: float = 0.0
var _photo_cache: Dictionary = {}
var _stowed_meta: Dictionary = {}
var _suppress_history: bool = false
var _active_drop_hover_id: String = ""
var _active_drop_hover_node: WeakRef = null
var _active_drop_hover_in_zone: bool = false


func setup(workspace: Node, session: RefCounted = null) -> void:
	_ws = workspace
	_store = StoreScript.new()
	_session = session
	if _session == null:
		_session = SessionScript.new()


func _exit_tree() -> void:
	if _loaded and _dirty:
		flush_save()


func _process(delta: float) -> void:
	if not _loaded:
		return
	_update_tethers()
	if _gallery != null and is_instance_valid(_gallery) and _gallery.is_visible_in_tree():
		_poll_shelf_drop_targets()
	if _dirty:
		_save_elapsed += delta
		if _save_elapsed >= SAVE_DEBOUNCE_SEC:
			_save_elapsed = 0.0
			flush_save()


# --- Lifecycle --------------------------------------------------------------

func open_project(project_id: String) -> Dictionary:
	if _loaded:
		close_project(true)
	var res: Dictionary = _store.load_project(project_id)
	if not bool(res.get("ok", false)):
		return res
	_project = (res.get("project", {}) as Dictionary).duplicate(true)
	_project_id = String(res.get("project_id", project_id))
	var loaded_sources: Dictionary = _store.load_project_data(_project)
	_data = {}
	if loaded_sources.get("barrios", null) is Dictionary:
		_data = loaded_sources["barrios"] as Dictionary
	elif not loaded_sources.is_empty():
		var first_source: Variant = loaded_sources.values()[0]
		if first_source is Dictionary:
			_data = first_source as Dictionary
	_items_by_id.clear()
	_panels.clear()
	_content_by_item.clear()
	_web_panels.clear()
	_registry_ids.clear()
	_photo_cache.clear()
	_idea_map = null
	_tether_layer = null
	_gallery = null
	_spotlight_dock = null
	_stowed_meta.clear()
	_suppress_history = false
	_active_drop_hover_id = ""
	_active_drop_hover_node = null
	_active_drop_hover_in_zone = false

	var items_list: Array = _project.get("items", []) if _project.get("items", []) is Array else []
	for item_v in items_list:
		if item_v is Dictionary:
			var item: Dictionary = item_v as Dictionary
			var iid: String = String(item.get("id", "")).strip_edges()
			if not iid.is_empty():
				_items_by_id[iid] = item

	var sel_v: Variant = _project.get("selection", {})
	var sel: Dictionary = {}
	if sel_v is Dictionary:
		sel = sel_v as Dictionary
	_selection_barrio = String(sel.get("barrio_key", "")).strip_edges().to_lower()
	if DataScript.find_barrio(_data, _selection_barrio).is_empty():
		var ranked: Array = DataScript.sort_barrios_by_score(_data)
		if not ranked.is_empty() and ranked[0] is Dictionary:
			_selection_barrio = String((ranked[0] as Dictionary).get("k", ""))
	sel["barrio_key"] = _selection_barrio
	_selection_local = String(sel.get("local_id", "cdp-3756")).strip_edges()
	if _selection_local.is_empty():
		_selection_local = "cdp-3756"
	sel["local_id"] = _selection_local
	_project["selection"] = sel

	_loaded = true
	visible = true
	# Place the existing desktop ThinkingOrb at the project orb slot (the orb
	# is owned by the workspace shell, not duplicated per project).
	if _items_by_id.has("orbe") and _ws != null:
		var orb_v: Variant = _ws.get("_orb")
		if orb_v is Node3D and is_instance_valid(orb_v):
			_apply_item_transform(orb_v as Node3D, _items_by_id["orbe"] as Dictionary)
	# Spawn every panel once. Items saved as closed stay hidden (and can be
	# reopened from the Idea Map or Spotlight without losing their layout).
	for item_v in items_list:
		if item_v is Dictionary:
			_spawn_item_panel(item_v as Dictionary)
	# Hide project panels that were persisted as stowed in the organizer shelf.
	for key_v in _stowed_meta.keys():
		var hid_key: String = String(key_v)
		var stowed_panel_v: Variant = _panels.get(hid_key, null)
		if stowed_panel_v is Node3D and is_instance_valid(stowed_panel_v):
			(stowed_panel_v as Node3D).visible = false
		var stowed_item_v: Variant = _items_by_id.get(hid_key, null)
		if stowed_item_v is Dictionary:
			(stowed_item_v as Dictionary)["open"] = false
			(stowed_item_v as Dictionary)["stowed"] = true
	_build_idea_map()
	_build_spotlight_dock()
	_restore_custom_pins()
	_sync_content_selection()
	_sync_idea_barrio()
	sync_organizer_shelf()
	_dirty = false
	_save_elapsed = 0.0
	if _session != null:
		_session.reset(_project_id, {"barrio_key": _selection_barrio, "local_id": _selection_local}, {
			"revision": int(_project.get("revision", 0)),
		})
	project_loaded.emit(_project_id)
	return {
		"ok": true,
		"project_id": _project_id,
		"title": String(_project.get("title", _project_id)),
		"selection": _selection_barrio,
		"items": _panels.keys(),
		"data_keys": _data.keys(),
	}


func close_project(flush: bool = true) -> void:
	if not _loaded:
		return
	if flush and _dirty:
		flush_save()
	var old_id: String = _project_id
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	for iid_v in _registry_ids.keys():
		if reg != null and reg.has_method("unregister_object"):
			reg.call("unregister_object", String(_registry_ids[iid_v]))
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_panels.clear()
	_content_by_item.clear()
	_web_panels.clear()
	_registry_ids.clear()
	_items_by_id.clear()
	_idea_map = null
	_tether_layer = null
	_gallery = null
	_spotlight_dock = null
	_stowed_meta.clear()
	_suppress_history = false
	_active_drop_hover_id = ""
	_active_drop_hover_node = null
	_active_drop_hover_in_zone = false
	_project = {}
	_data = {}
	_project_id = ""
	_selection_barrio = ""
	_selection_local = ""
	_loaded = false
	_dirty = false
	_save_elapsed = 0.0
	_photo_cache.clear()
	if _session != null:
		_session.reset("", {}, {})
	project_closed.emit(old_id)


func is_loaded() -> bool:
	return _loaded


func get_project_id() -> String:
	return _project_id


func get_project_title() -> String:
	return String(_project.get("title", _project_id))


func get_selection_barrio() -> String:
	return _selection_barrio


func get_panel_for_item(item_id: String) -> Node3D:
	var v: Variant = _panels.get(item_id, null)
	if v is Node3D and is_instance_valid(v):
		return v as Node3D
	return null


func get_content_for_item(item_id: String) -> Control:
	var v: Variant = _content_by_item.get(item_id, null)
	if v is Control and is_instance_valid(v):
		return v as Control
	return null


func get_idea_map() -> Node3D:
	if _idea_map != null and is_instance_valid(_idea_map):
		return _idea_map
	return null


func get_tether_layer() -> Node3D:
	if _tether_layer != null and is_instance_valid(_tether_layer):
		return _tether_layer
	return null


func get_spotlight_dock() -> Node3D:
	if _spotlight_dock != null and is_instance_valid(_spotlight_dock):
		return _spotlight_dock
	return null


func get_data() -> Dictionary:
	return _data


func mark_dirty() -> void:
	if _loaded:
		_dirty = true


func flush_save() -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	sync_layout_from_scene()
	var res: Dictionary = _store.save_project(_project)
	if bool(res.get("ok", false)):
		_dirty = false
		_save_elapsed = 0.0
		_project["updated_at"] = String(res.get("updated_at", _project.get("updated_at", "")))
	else:
		push_warning("SpatialProjectWorkspace: save failed: %s" % str(res.get("error", "unknown")))
	return res


# --- Item panels ------------------------------------------------------------

func _spawn_item_panel(item: Dictionary) -> Node3D:
	var iid: String = String(item.get("id", "")).strip_edges()
	var item_type: String = String(item.get("type", "")).strip_edges().to_lower()
	if iid.is_empty() or item_type == "orb":
		return null
	match item_type:
		"web":
			return _spawn_web_item(item, "html_asset")
		"pdf":
			return _spawn_pdf_item(item)
		"gallery":
			return _spawn_gallery_item(item)
		"map":
			return _spawn_map_item(item)
		"dynui", "listing", "chat", "doc":
			return _spawn_native_panel(item, {}, "")
		"3d":
			return _spawn_3d_item(item)
	push_warning("SpatialProjectWorkspace: unsupported item type '%s' (%s)" % [item_type, iid])
	return null


func _spawn_3d_item(item: Dictionary) -> Node3D:
	var iid: String = String(item.get("id", "")).strip_edges()
	var data: Dictionary = _item_data(item)
	var title: String = String(item.get("title", data.get("title", iid)))
	var vol := SpatialVolume3DScript.new() as Node3D
	if vol == null:
		return null
	vol.name = "Project3D_%s" % iid.replace("-", "_").replace(".", "_")
	vol.set("volume_id", iid)
	vol.set("volume_title", title)
	vol.set("volume_bounds", DataScript.vec3_from_array(data.get("bounds", null), Vector3(0.44, 0.44, 0.44)))
	vol.set("snap_to_tabletop", false)
	vol.set("turntable_enabled", false)
	_apply_item_transform(vol, item)
	var kind: String = String(data.get("kind", data.get("fallback_kind", "cube")))
	var built: Dictionary = Procedural3DBuilderScript.build_object_node(kind)
	var content_v: Variant = built.get("node", null)
	if content_v is Node3D and vol.has_method("set_content_node"):
		vol.call("set_content_node", content_v as Node3D, true)
	vol.set_meta("project_id", _project_id)
	vol.set_meta("item_id", iid)
	vol.set_meta("project_item", true)
	vol.set_meta("project_item_type", "3d")
	vol.set_meta("generator", String(data.get("generator", "procedural")))
	vol.set_meta("provenance", String(data.get("provenance", "procedural")))
	add_child(vol)
	var vol_item_type: String = String(item.get("type", "3d")).strip_edges().to_lower()
	vol.visible = bool(item.get("open", true)) and not bool(item.get("stowed", false))
	if vol.has_signal("close_requested"):
		vol.connect("close_requested", _on_panel_close_requested.bind(iid))
	if vol.has_signal("drag_ended"):
		vol.connect("drag_ended", _on_panel_layout_changed)
	if vol.has_signal("volume_focused"):
		vol.connect("volume_focused", _on_project_panel_focused.bind(iid))
	_panels[iid] = vol
	_register_item_node(iid, item, vol)
	var provenance_str: String = String(data.get("provenance", "procedural"))
	var source_url: String = String(data.get("source_url", "")).strip_edges()
	if provenance_str == "catalogo_cc0" and not source_url.is_empty():
		# Restore the real public GLB when available; the procedural placeholder
		# mounted above keeps the object visible offline/headless.
		Web3DModelFetcherScript.fetch_and_attach_glb(self, {
			"id": iid,
			"title": title,
			"glb_url": source_url,
			"fallback_kind": kind,
		}, vol, Callable())
	# If scad_code is present and not headless, request OpenSCAD compilation
	var scad_code: String = String(data.get("scad_code", "")).strip_edges()
	if not scad_code.is_empty() and DisplayServer.get_name() != "headless":
		var smgr: SpatialSettingsManagerScript = _ws.get_settings_manager() if _ws != null else null
		var sidecar_url: String = "http://127.0.0.1:4120"
		if smgr != null:
			var cfg_url: String = smgr.get_string("openscad_sidecar_url").strip_edges()
			if not cfg_url.is_empty():
				sidecar_url = cfg_url
		# Preload RuntimeMeshLoaderScript if needed (already preloaded at top of file)
		RuntimeMeshLoaderScript.request_openscad_compile(self, scad_code, sidecar_url, func(res: Dictionary) -> void:
			if not is_instance_valid(vol):
				return
			var n_var: Variant = res.get("node", null)
			if bool(res.get("ok", false)) and n_var is Node3D:
				vol.call("set_content_node", n_var as Node3D, true)
				vol.set_meta("openscad_refined", true)
				vol.set_meta("provenance", "procedural + openscad")
				vol.set_meta("scad_code", scad_code)
			else:
				# Keep procedural fallback, optionally log
				pass
		)
	return vol


func _item_data(item: Dictionary) -> Dictionary:
	var dv: Variant = item.get("data", {})
	if dv is Dictionary:
		return (dv as Dictionary).duplicate(true)
	return {}


var _maplibre_http_ready: bool = false


func _can_use_native_maplibre() -> bool:
	return ClassDB.class_exists("MapLibreMap") and DisplayServer.get_name() != "headless"


func _ensure_maplibre_http_bridge() -> void:
	if _maplibre_http_ready or OS.get_name() != "Android":
		return
	var wrapped: Variant = JavaClassWrapper.wrap("com.godot.game.SpatialAndroidSurfaceBridge")
	if wrapped is Object:
		wrapped.call("initMapLibreHttp")
	_maplibre_http_ready = true


func _asset_file_url(rel_path: String) -> String:
	if rel_path.strip_edges().is_empty():
		return ""
	var resolved: String = String(_store.resolve_asset_path(_project_id, rel_path))
	if resolved.is_empty():
		return ""
	return "file://" + ProjectSettings.globalize_path(resolved).replace("\\", "/")


func _load_json_asset(rel_path: String) -> Variant:
	if rel_path.strip_edges().is_empty():
		return null
	var text: String = String(_store.read_asset_text(_project_id, rel_path))
	if text.strip_edges().is_empty():
		return null
	return JSON.parse_string(text)


func _spawn_map_item(item: Dictionary) -> Node3D:
	if _can_use_native_maplibre():
		_ensure_maplibre_http_bridge()
		var data: Dictionary = _item_data(item)
		var geo_v: Variant = _load_json_asset(String(data.get("geojson_asset", "")))
		var geo: Dictionary = geo_v as Dictionary if geo_v is Dictionary else {}
		var locals_v: Variant = _load_json_asset(String(data.get("locals_asset", "")))
		var locals: Array = locals_v as Array if locals_v is Array else []
		var style_urls: Dictionary = {}
		var sa_v: Variant = data.get("style_assets", {})
		if sa_v is Dictionary:
			for mode_v in (sa_v as Dictionary).keys():
				style_urls[String(mode_v)] = _asset_file_url(String((sa_v as Dictionary)[mode_v]))
		var native_cfg: Dictionary = {
			"geojson": geo,
			"locals": locals,
			"style_urls": style_urls,
			"center": data.get("center", {}),
		}
		var cfg: Dictionary = data.duplicate(true)
		cfg["shape"] = String(item.get("shape", "window"))
		cfg["use_native_maplibre"] = true
		cfg["native_config"] = native_cfg
		return _spawn_native_panel(item, cfg, "map")
	if OS.get_name() == "Android":
		# Android fallback when the native MapLibre GDExtension is unavailable:
		# real navigable MapLibre GL JS inside a real WebView.
		return _spawn_web_item(item, "web_html_asset")
	# Headless / desktop without GDExtension: native static fallback Control.
	var cfg_fb: Dictionary = _item_data(item).duplicate(true)
	cfg_fb["shape"] = String(item.get("shape", "window"))
	cfg_fb["use_native_maplibre"] = false
	return _spawn_native_panel(item, cfg_fb, "map")


func _spawn_native_panel(item: Dictionary, cfg_override: Dictionary = {}, type_override: String = "") -> Node3D:
	var iid: String = String(item.get("id", "")).strip_edges()
	var item_type: String = String(item.get("type", "")).strip_edges().to_lower()
	if not type_override.is_empty():
		item_type = type_override
	var content := _create_content(item, cfg_override, item_type)
	if content == null:
		return null
	var size: Vector2 = _item_size(item)
	var panel := PANEL_SCENE.instantiate() as Node3D
	if panel == null:
		return null
	var itype: String = String(item.get("type", item_type)).strip_edges().to_lower()
	panel.name = "ProjectPanel_%s" % iid.replace("-", "_").replace(".", "_")
	if panel.get("panel_size") != null:
		panel.set("panel_size", size)
	_apply_item_transform(panel, item)
	var vp := panel.get_node_or_null("PanelViewport") as SubViewport
	if vp != null:
		vp.size = Vector2i(
			int(round(clampf(size.x, 0.12, 2.4) * 1000.0)),
			int(round(clampf(size.y, 0.12, 2.4) * 1000.0))
		)
	# Build the 2D content before the panel enters the tree so SpatialPanel3D's
	# visionOS chrome binds the content buttons when _ready() runs.
	var content_root: Control = _get_content_root(panel)
	if content_root == null:
		push_warning("SpatialProjectWorkspace: panel has no content root (%s)" % iid)
		panel.queue_free()
		return null
	content_root.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	var shape_str: String = String(item.get("shape", "window")).strip_edges().to_lower()
	if panel.has_method("set_panel_shape"):
		panel.call("set_panel_shape", shape_str)
	var allow_tilt: bool = (itype == "map") or bool(item.get("allow_horizontal_tilt", false))
	if allow_tilt and panel.has_method("set_allow_horizontal_tilt"):
		panel.call("set_allow_horizontal_tilt", true)
		var start_flat: bool = bool(item.get("flat", false)) or absf(panel.rotation_degrees.x + 90.0) < 15.0
		if start_flat and panel.has_method("set_horizontal_flat"):
			panel.call("set_horizontal_flat", true, false)
	panel.set_meta("project_id", _project_id)
	panel.set_meta("item_id", iid)
	panel.set_meta("project_item", true)
	panel.set_meta("project_item_type", itype)
	panel.set_meta("panel_shape", shape_str)
	_content_by_item[iid] = content
	var wc_v: Variant = panel.get("_window_controls")
	if wc_v is CanvasItem and is_instance_valid(wc_v):
		(wc_v as CanvasItem).visible = false
	if content.has_signal("barrio_selected"):
		content.connect("barrio_selected", _on_panel_barrio_selected)
	if content.has_signal("local_selected"):
		content.connect("local_selected", _on_panel_local_selected)
	if content.has_signal("message_added"):
		content.connect("message_added", _on_chat_message_added.bind(iid))
	if content.has_signal("url_requested"):
		content.connect("url_requested", _on_listing_url_requested)
	panel.visible = bool(item.get("open", true)) and not bool(item.get("stowed", false))
	if panel.has_signal("close_requested"):
		panel.connect("close_requested", _on_panel_close_requested.bind(iid))
	if panel.has_signal("stow_requested"):
		panel.connect("stow_requested", _on_panel_stow_requested.bind(iid))
	if panel.has_signal("drag_ended"):
		panel.connect("drag_ended", _on_panel_layout_changed)
	if panel.has_signal("placement_state_changed"):
		panel.connect("placement_state_changed", _on_panel_placement_changed.bind(iid))
	_panels[iid] = panel
	_register_item_node(iid, item, panel)
	if panel.has_signal("panel_focused"):
		panel.connect("panel_focused", _on_project_panel_focused.bind(iid))
	if panel.has_signal("panel_clicked"):
		panel.connect("panel_clicked", _on_project_panel_clicked.bind(iid))
	return panel


func _create_content(item: Dictionary, cfg_override: Dictionary = {}, type_override: String = "") -> Control:
	var item_type: String = type_override if not type_override.is_empty() else String(item.get("type", "")).strip_edges().to_lower()
	var cfg: Dictionary = _item_data(item)
	if not cfg_override.is_empty():
		cfg = cfg_override
	match item_type:
		"map":
			var map_panel := MapPanelScript.new() as Control
			if map_panel.has_method("configure"):
				map_panel.call("configure", _data, _selection_barrio, cfg)
			return map_panel
		"dynui":
			var insights := InsightsPanelScript.new() as Control
			if insights.has_method("configure"):
				insights.call("configure", _data, _selection_barrio, cfg)
			return insights
		"listing":
			var listing := ListingPanelScript.new() as Control
			if listing.has_method("configure"):
				listing.call("configure", cfg, Callable(self, "_load_project_texture"))
			return listing
		"chat":
			var chat := ChatPanelScript.new() as Control
			if chat.has_method("configure"):
				chat.call("configure", cfg)
			return chat
		"doc":
			var doc := DocPanelScript.new() as Control
			if doc.has_method("configure"):
				doc.call("configure", cfg)
			return doc
	return null


func _create_web_panel(item: Dictionary, title: String) -> Node3D:
	var iid: String = String(item.get("id", "")).strip_edges()
	var size: Vector2 = _item_size(item)
	var panel := WebPanelScript.new() as Node3D
	if panel == null:
		return null
	panel.name = "ProjectWeb_%s" % iid.replace("-", "_").replace(".", "_")
	panel.set("respect_preconfigured_size", true)
	panel.set("panel_size", size)
	panel.set("native_surface_size", Vector2i(
		clampi(int(round(size.x * WEB_SURFACE_PX_PER_M)), 320, 2048),
		clampi(int(round(size.y * WEB_SURFACE_PX_PER_M)), 220, 2048)
	))
	_apply_item_transform(panel, item)
	add_child(panel)
	panel.set_meta("project_id", _project_id)
	panel.set_meta("item_id", iid)
	panel.set_meta("project_item", true)
	panel.set_meta("project_item_type", String(item.get("type", "web")))
	var wc_v: Variant = panel.get("_window_controls")
	if wc_v is CanvasItem and is_instance_valid(wc_v):
		(wc_v as CanvasItem).visible = false
	if panel.has_signal("web_event_received"):
		panel.connect("web_event_received", _on_web_event.bind(iid))
	if panel.has_signal("pin_toggled"):
		panel.connect("pin_toggled", _on_web_bookmark_toggled.bind(iid))
	if panel.has_signal("close_requested"):
		panel.connect("close_requested", _on_panel_close_requested.bind(iid))
	if panel.has_signal("stow_requested"):
		panel.connect("stow_requested", _on_panel_stow_requested.bind(iid))
	if panel.has_signal("drag_ended"):
		panel.connect("drag_ended", _on_panel_layout_changed)
	if panel.has_signal("placement_state_changed"):
		panel.connect("placement_state_changed", _on_panel_placement_changed.bind(iid))
	panel.visible = bool(item.get("open", true)) and not bool(item.get("stowed", false))
	_panels[iid] = panel
	_web_panels[iid] = panel
	_register_item_node(iid, item, panel)
	if panel.has_signal("panel_focused"):
		panel.connect("panel_focused", _on_project_panel_focused.bind(iid))
	if panel.has_signal("panel_clicked"):
		panel.connect("panel_clicked", _on_project_panel_clicked.bind(iid))
	return panel


func _spawn_web_item(item: Dictionary, asset_field: String = "html_asset") -> Node3D:
	var iid: String = String(item.get("id", "")).strip_edges()
	var data: Dictionary = _item_data(item)
	var title: String = String(item.get("title", data.get("title", iid)))
	var panel := _create_web_panel(item, title)
	if panel == null:
		return null
	var html_asset: String = String(data.get(asset_field, data.get("html_asset", "")))
	var loaded_html: bool = false
	if not html_asset.is_empty():
		var html_text: String = String(_store.read_asset_text(_project_id, html_asset))
		if not html_text.is_empty() and panel.has_method("load_html"):
			panel.call("load_html", html_text, title, "https://spatial.local/")
			loaded_html = true
		else:
			push_warning("SpatialProjectWorkspace: missing web asset '%s' (%s)" % [html_asset, iid])
	var url: String = String(data.get("url", "")).strip_edges()
	if not loaded_html and not url.is_empty() and panel.has_method("load_url"):
		panel.call("load_url", url, title)
	var display_url: String = String(data.get("display_url", url))
	if not display_url.is_empty() and panel.has_method("set_display_url"):
		panel.call("set_display_url", display_url)
	if bool(data.get("bookmarked", false)) and panel.has_method("set_pinned"):
		panel.call("set_pinned", true)
	if OS.get_name() != "Android":
		# Desktop fallback only (PICO renders the real WebView). Clean rest preview.
		var status_v: Variant = panel.get("_status_body_lbl")
		if status_v is RichTextLabel and not display_url.is_empty():
			(status_v as RichTextLabel).text = "[color=#f2f0f5][b]%s[/b][/color]\n[color=#9A94A6]%s[/color]\n\n[color=#b2acba]Pausá o abrí ⋯ para ver el detalle[/color]" % [title, display_url]
	if panel.has_method("set_dwell_metadata"):
		var meta: Dictionary = {"title": title, "url": display_url if not display_url.is_empty() else url}
		if iid == "dynui_insights" or html_asset.contains("dynui"):
			meta["inpage_dwell"] = true
			meta["kind"] = "dynui"
		elif data.has("messages"):
			meta["kind"] = "chat"
			meta["messages"] = (data.get("messages", []) as Array).duplicate(true) if data.get("messages", []) is Array else []
		elif data.has("photos"):
			meta["kind"] = "listing"
			meta["photos"] = (data.get("photos", []) as Array).duplicate(true) if data.get("photos", []) is Array else []
			meta["summary"] = "Ficha inmobiliaria vinculada al proyecto."
		panel.call("set_dwell_metadata", meta)
	return panel


func _spawn_pdf_item(item: Dictionary) -> Node3D:
	var iid: String = String(item.get("id", "")).strip_edges()
	var data: Dictionary = _item_data(item)
	var title: String = String(item.get("title", data.get("title", iid)))
	var panel := _create_web_panel(item, title)
	if panel == null:
		return null
	var rel_path: String = String(data.get("path", "")).strip_edges()
	var resolved: String = String(_store.resolve_asset_path(_project_id, rel_path))
	if resolved.is_empty():
		push_warning("SpatialProjectWorkspace: PDF asset missing '%s' (%s)" % [rel_path, iid])
	elif panel.has_method("open_pdf"):
		panel.call("open_pdf", ProjectSettings.globalize_path(resolved), title)
	var display_url: String = String(data.get("display_url", ""))
	if not display_url.is_empty() and panel.has_method("set_display_url"):
		panel.call("set_display_url", display_url)
	if panel.has_method("set_dwell_metadata"):
		panel.call("set_dwell_metadata", {
			"kind": "pdf",
			"title": title,
			"path": rel_path,
			"notes": String(data.get("notes", "Documento vinculado al proyecto. Usá ‹ › o el menú ⋯ para navegar y ver metadatos.")),
		})
	return panel


func _spawn_gallery_item(item: Dictionary) -> Node3D:
	var iid: String = String(item.get("id", "")).strip_edges()
	var gallery := OrganizerShelfScript.new() as Node3D
	if gallery == null:
		return null
	gallery.name = "ProjectGalleryTabs"
	_apply_item_transform(gallery, item)
	add_child(gallery)
	gallery.set_meta("project_id", _project_id)
	gallery.set_meta("item_id", iid)
	gallery.set_meta("project_item", true)
	gallery.set_meta("project_item_type", "gallery")
	var data: Dictionary = _item_data(item)
	var cards_v: Variant = data.get("cards", [])
	var cards: Array = cards_v if cards_v is Array else []
	if gallery.has_method("set_project_cards"):
		gallery.call("set_project_cards", cards)
	if gallery.has_signal("card_selected"):
		gallery.connect("card_selected", _on_gallery_card_selected)
	if gallery.has_signal("gallery_closed"):
		gallery.connect("gallery_closed", _on_gallery_closed.bind(iid))
	if gallery.has_signal("drag_ended"):
		gallery.connect("drag_ended", _on_panel_layout_changed)
	if gallery.has_signal("stow_requested_for_id"):
		gallery.connect("stow_requested_for_id", _on_shelf_stow_requested)
	if gallery.has_signal("item_unstowed"):
		gallery.connect("item_unstowed", _on_shelf_item_unstowed)
	# Restore persisted stowed entries (ids or rich dictionaries) into the
	# in-memory shelf state and hide the matching project panels.
	var stowed_v: Variant = data.get("stowed", [])
	if stowed_v is Array:
		for entry_v in (stowed_v as Array):
			var sid: String = ""
			var persisted: Dictionary = {}
			if entry_v is String or entry_v is StringName:
				sid = String(entry_v).strip_edges()
			elif entry_v is Dictionary:
				persisted = entry_v as Dictionary
				sid = String(persisted.get("id", "")).strip_edges()
			if sid.is_empty():
				continue
			if _is_shelf_excluded_id(sid) and not _items_by_id.has(sid):
				continue
			var item_v: Variant = _items_by_id.get(sid, null)
			var fallback_title: String = sid
			if item_v is Dictionary:
				fallback_title = String((item_v as Dictionary).get("title", sid))
			var meta: Dictionary = {
				"id": sid,
				"title": String(persisted.get("title", fallback_title)),
				"kind": String(persisted.get("kind", _shelf_kind_for_id(sid, null))),
				"badge": String(persisted.get("badge", "")),
				"summary": String(persisted.get("summary", "")),
				"saved_pos": _meta_vec3(persisted.get("saved_pos", null), Vector3.ZERO),
				"saved_rot": _meta_vec3(persisted.get("saved_rot", null), Vector3.ZERO),
				"saved_scale": _meta_vec3(persisted.get("saved_scale", null), Vector3.ONE),
				"saved_flat": bool(persisted.get("saved_flat", false)),
				"is_project_item": item_v is Dictionary,
				"node_ref": null,
				"prev_visible": false,
			}
			_stowed_meta[sid] = meta
			var stowed_panel_v: Variant = _panels.get(sid, null)
			if stowed_panel_v is Node3D and is_instance_valid(stowed_panel_v):
				(stowed_panel_v as Node3D).visible = false
			if item_v is Dictionary:
				(item_v as Dictionary)["open"] = false
				(item_v as Dictionary)["stowed"] = true
	gallery.visible = bool(item.get("open", true))
	_panels[iid] = gallery
	_gallery = gallery
	_register_item_node(iid, item, gallery)
	if gallery.has_signal("panel_focused"):
		gallery.connect("panel_focused", _on_project_panel_focused.bind(iid))
	if gallery.has_signal("panel_clicked"):
		gallery.connect("panel_clicked", _on_project_panel_clicked.bind(iid))
	return gallery


func _on_gallery_card_selected(card_id: String, _title: String, _badge: String, _summary: String) -> void:
	var item_id: String = String(card_id).strip_edges()
	if item_id.is_empty():
		return
	var clean_id: String = _strip_project_prefix(item_id)
	var is_stowed: bool = _stowed_meta.has(item_id) or _stowed_meta.has(clean_id)
	if not is_stowed and _gallery != null and is_instance_valid(_gallery) and _gallery.has_method("is_stowed"):
		is_stowed = bool(_gallery.call("is_stowed", item_id))
	if is_stowed:
		unstow_surface(item_id, Vector3.INF, "hand")
		return
	var target_id: String = item_id if _items_by_id.has(item_id) else clean_id
	if _items_by_id.has(target_id):
		focus_item(target_id)
		return
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg != null and reg.has_method("get_object"):
		var rec_v: Variant = reg.call("get_object", item_id)
		if (not (rec_v is Dictionary)) or (rec_v as Dictionary).is_empty():
			rec_v = reg.call("get_object", clean_id)
		if rec_v is Dictionary and not (rec_v as Dictionary).is_empty():
			var node_v: Variant = (rec_v as Dictionary).get("node", null)
			if node_v is Node3D and is_instance_valid(node_v):
				(node_v as Node3D).visible = true
				item_focused.emit(clean_id)
				sync_organizer_shelf()
				if _ws != null and _ws.has_method("_status"):
					_ws.call("_status", "Enfocado: %s" % String((rec_v as Dictionary).get("title", clean_id)))
				return
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Galería · pestaña sin superficie: %s" % item_id)


func _on_shelf_stow_requested(item_id: String) -> void:
	stow_surface(item_id, null, "hand")


func _on_shelf_item_unstowed(item_id: String, drop_world_pos: Variant = null) -> void:
	# Ignore the echo emitted by our own unstow_surface() -> gallery.unstow_entry()
	# call; only act on user-initiated unstows of items still tracked as stowed.
	var clean: String = _strip_project_prefix(item_id)
	if not _stowed_meta.has(item_id) and not _stowed_meta.has(clean):
		return
	var drop_pos: Vector3 = Vector3.INF
	if drop_world_pos is Vector3:
		drop_pos = drop_world_pos as Vector3
	elif drop_world_pos is Array and (drop_world_pos as Array).size() >= 3:
		var arr: Array = drop_world_pos as Array
		drop_pos = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	unstow_surface(item_id, drop_pos, "hand")


func _on_panel_stow_requested(item_id: String) -> void:
	var panel_v: Variant = _panels.get(item_id, null)
	var node: Node3D = null
	if panel_v is Node3D and is_instance_valid(panel_v):
		node = panel_v as Node3D
	stow_surface(item_id, node, "hand")


func _on_gallery_closed(item_id: String) -> void:
	if not _loaded:
		return
	var item_v: Variant = _items_by_id.get(item_id, null)
	if item_v is Dictionary:
		(item_v as Dictionary)["open"] = false
	mark_dirty()


func _get_content_root(panel: Node3D) -> Control:
	if _ws != null and _ws.has_method("_ensure_panel_content_root"):
		var root_v: Variant = _ws.call("_ensure_panel_content_root", panel)
		if root_v is Control:
			return root_v as Control
	var vp := panel.get_node_or_null("PanelViewport") as SubViewport
	if vp == null:
		return null
	var existing := vp.get_node_or_null("Content") as Control
	if existing != null:
		return existing
	var created := Control.new()
	created.name = "Content"
	vp.add_child(created)
	created.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var demo := vp.get_node_or_null("PanelRoot/Margin") as Control
	if demo != null:
		demo.visible = false
	return created


func _item_size(item: Dictionary) -> Vector2:
	var s_v: Variant = item.get("size", [0.5, 0.4])
	if s_v is Array and (s_v as Array).size() >= 2:
		var a: Array = s_v as Array
		return Vector2(clampf(float(a[0]), 0.12, 2.4), clampf(float(a[1]), 0.12, 2.4))
	return Vector2(0.5, 0.4)


func _apply_item_transform(node: Node3D, item: Dictionary) -> void:
	if node == null:
		return
	var tr_v: Variant = item.get("transform", {})
	var tr: Dictionary = {}
	if tr_v is Dictionary:
		tr = tr_v as Dictionary
	node.position = DataScript.vec3_from_array(tr.get("pos", null), Vector3(0.0, 1.3, -1.2))
	node.rotation_degrees = DataScript.vec3_from_array(tr.get("rot", null), Vector3.ZERO)
	var sc_v: Variant = tr.get("scale", null)
	if sc_v is Array and (sc_v as Array).size() >= 3:
		var sa: Array = sc_v as Array
		node.scale = Vector3(float(sa[0]), float(sa[1]), float(sa[2]))
	else:
		node.scale = Vector3.ONE


func _register_item_node(item_id: String, item: Dictionary, panel: Node3D) -> void:
	if panel != null and is_instance_valid(panel) and not panel.is_in_group("spatial_cull_target"):
		panel.add_to_group("spatial_cull_target")
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg == null or not reg.has_method("register_object"):
		return
	var rid: String = "project:%s:%s" % [_project_id, item_id]
	_registry_ids[item_id] = rid
	var title: String = String(item.get("title", item_id))
	var item_type: String = String(item.get("type", ""))
	reg.call("register_object", rid, panel, "window", title, [item_id, title, item_type], {
		"project_id": _project_id,
		"item_id": item_id,
		"project_item": true,
		"surface_kind": "project_" + item_type,
	})


func _build_idea_map() -> void:
	var idea_v: Variant = _project.get("idea_map", {})
	if not (idea_v is Dictionary) or (idea_v as Dictionary).is_empty():
		return
	_tether_layer = TetherLayerScript.new() as Node3D
	_tether_layer.name = "IdeaMapTetherLayer"
	add_child(_tether_layer)
	_idea_map = IdeaMapScript.new() as Node3D
	_idea_map.name = "ProjectIdeaMap3D"
	# Configure before entering the tree so the legacy IdeaGraph3D builds the
	# project's sources directly in _ready() (crystal + pearls + links).
	_idea_map.call("configure", idea_v, _data, _selection_barrio)
	add_child(_idea_map)
	if _idea_map.has_signal("source_hovered"):
		_idea_map.connect("source_hovered", _on_idea_hover_changed)
	if _idea_map.has_signal("source_lock_changed"):
		_idea_map.connect("source_lock_changed", _on_idea_lock_changed)


func _build_spotlight_dock() -> void:
	if _spotlight_dock != null and is_instance_valid(_spotlight_dock):
		return
	var dock := SpotlightDockScript.new() as Node3D
	dock.name = "ProjectSpotlightDock"
	dock.position = Vector3(0.02, 0.85, -1.22)
	if dock.has_method("setup"):
		dock.call("setup", _ws)
	add_child(dock)
	dock.set_meta("project_id", _project_id)
	dock.set_meta("item_id", "spotlight_dock")
	dock.set_meta("project_item", true)
	dock.set_meta("project_item_type", "spotlight_dock")
	_spotlight_dock = dock
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg != null and reg.has_method("register_object"):
		var rid := "project:%s:spotlight_dock" % _project_id
		_registry_ids["spotlight_dock"] = rid
		reg.call("register_object", rid, dock, "window", "Spotlight — buscar más", ["spotlight", "buscar", "search"], {
			"project_id": _project_id,
			"item_id": "spotlight_dock",
			"project_item": true,
		})


# --- Organizer shelf (stow / unstow / drop targets) -------------------------

func get_organizer_shelf() -> Node3D:
	if _gallery != null and is_instance_valid(_gallery):
		return _gallery
	return null


func _strip_project_prefix(raw_id: String) -> String:
	var id: String = raw_id.strip_edges()
	if id.is_empty():
		return ""
	if not _project_id.is_empty():
		var prefix: String = "project:%s:" % _project_id
		if id.begins_with(prefix):
			return id.substr(prefix.length())
	if id.begins_with("project:"):
		var rest: String = id.substr(8)
		var sep: int = rest.find(":")
		if sep >= 0:
			return rest.substr(sep + 1)
	return id


func _is_shelf_excluded_id(raw_id: String) -> bool:
	var id: String = raw_id.strip_edges()
	if id.is_empty():
		return true
	var clean: String = _strip_project_prefix(id)
	if SHELF_EXCLUDED_IDS.has(id) or SHELF_EXCLUDED_IDS.has(clean):
		return true
	if id.begins_with("project:"):
		for suffix in ["gallery_tabs", "spotlight_dock", "orbe", "orb", "idea_map"]:
			if id.ends_with(":" + suffix):
				return true
	return false


func _meta_vec3(value: Variant, fallback: Vector3) -> Vector3:
	if value is Vector3:
		return value as Vector3
	if value is Array and (value as Array).size() >= 3:
		var arr: Array = value as Array
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


func _node_is_dragging(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node.has_method("is_dragging"):
		return bool(node.call("is_dragging"))
	if node.has_method("is_window_dragging"):
		return bool(node.call("is_window_dragging"))
	return false


func _card_info_for_item(item_id: String) -> Dictionary:
	var gitem_v: Variant = _items_by_id.get("gallery_tabs", null)
	if not (gitem_v is Dictionary):
		return {}
	var gdata: Dictionary = _item_data(gitem_v as Dictionary)
	var cards_v: Variant = gdata.get("cards", [])
	if not (cards_v is Array):
		return {}
	for c_v in (cards_v as Array):
		if c_v is Dictionary:
			var card: Dictionary = c_v as Dictionary
			if String(card.get("id", "")).strip_edges() == item_id:
				return card
	return {}


func _shelf_title_for_id(id: String, node: Node3D = null) -> String:
	var clean: String = _strip_project_prefix(id)
	if _stowed_meta.has(clean):
		var sm: Dictionary = _stowed_meta[clean] as Dictionary
		var mt: String = String(sm.get("title", "")).strip_edges()
		if not mt.is_empty():
			return mt
	if _items_by_id.has(clean):
		return String((_items_by_id[clean] as Dictionary).get("title", clean))
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg != null and reg.has_method("get_object"):
		for cid in [id, clean]:
			var rec_v: Variant = reg.call("get_object", String(cid))
			if rec_v is Dictionary and not (rec_v as Dictionary).is_empty():
				var t: String = String((rec_v as Dictionary).get("title", cid)).strip_edges()
				if not t.is_empty():
					return t
	if node != null and is_instance_valid(node):
		if node.has_method("get_current_title"):
			var ct: String = String(node.call("get_current_title")).strip_edges()
			if not ct.is_empty():
				return ct
		if node.has_meta("item_id"):
			var mi: String = String(node.get_meta("item_id", "")).strip_edges()
			if not mi.is_empty() and mi != clean:
				return _shelf_title_for_id(mi, null)
		return String(node.name)
	return clean if not clean.is_empty() else id


func _shelf_kind_for_id(id: String, node: Node3D = null) -> String:
	var clean: String = _strip_project_prefix(id)
	if _stowed_meta.has(clean):
		var sk: String = String((_stowed_meta[clean] as Dictionary).get("kind", "")).strip_edges().to_lower()
		if not sk.is_empty():
			return sk
	if _items_by_id.has(clean):
		return String((_items_by_id[clean] as Dictionary).get("type", "item")).strip_edges().to_lower()
	var card_info: Dictionary = _card_info_for_item(clean)
	if not card_info.is_empty():
		var ck: String = String(card_info.get("kind", "")).strip_edges().to_lower()
		if not ck.is_empty():
			return ck
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg != null and reg.has_method("get_object"):
		for cid in [id, clean]:
			var rec_v: Variant = reg.call("get_object", String(cid))
			if rec_v is Dictionary and not (rec_v as Dictionary).is_empty():
				return String((rec_v as Dictionary).get("kind", "item")).strip_edges().to_lower()
	if node != null and is_instance_valid(node) and node.has_method("get_spatial_kind"):
		return String(node.call("get_spatial_kind")).strip_edges().to_lower()
	return "item"


func _shelf_meta_for_shelf(key: String, meta: Dictionary) -> Dictionary:
	var saved_pos: Vector3 = _meta_vec3(meta.get("saved_pos", null), Vector3.ZERO)
	var saved_rot: Vector3 = _meta_vec3(meta.get("saved_rot", null), Vector3.ZERO)
	var saved_scale: Vector3 = _meta_vec3(meta.get("saved_scale", null), Vector3.ONE)
	var saved_flat: bool = bool(meta.get("saved_flat", false))
	return {
		"id": key,
		"title": String(meta.get("title", key)),
		"kind": String(meta.get("kind", "item")),
		"badge": String(meta.get("badge", "")),
		"summary": String(meta.get("summary", "")),
		"saved_pos": saved_pos,
		"saved_rot": saved_rot,
		"saved_scale": saved_scale,
		"saved_flat": saved_flat,
		"saved_transform": {
			"pos": saved_pos,
			"rot": saved_rot,
			"scale": saved_scale,
			"flat": saved_flat,
		},
	}


func _list_shelf_candidates() -> Dictionary:
	var out: Dictionary = {}
	for iid_v in _panels.keys():
		var iid: String = String(iid_v)
		if _is_shelf_excluded_id(iid):
			continue
		var pv: Variant = _panels[iid_v]
		if pv is Node3D and is_instance_valid(pv):
			out[iid] = pv
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg == null:
		return out
	var objs_v: Variant = null
	if reg.has_method("list_objects"):
		objs_v = reg.call("list_objects", false)
	elif reg.has_method("get_all_objects"):
		objs_v = reg.call("get_all_objects")
	if objs_v is Array:
		for ent_v in (objs_v as Array):
			if not (ent_v is Dictionary):
				continue
			var ent: Dictionary = ent_v as Dictionary
			var oid: String = String(ent.get("id", "")).strip_edges()
			if oid.is_empty() or out.has(oid) or _is_shelf_excluded_id(oid) or oid.begins_with("project:"):
				continue
			var extra_v: Variant = ent.get("extra", {})
			if extra_v is Dictionary and bool((extra_v as Dictionary).get("project_item", false)):
				continue
			var kind: String = String(ent.get("kind", "")).strip_edges().to_lower()
			if not ["window", "volume", "note", "web", "quick_look"].has(kind):
				continue
			var nv: Variant = ent.get("node", null)
			if nv is Node3D and is_instance_valid(nv):
				out[oid] = nv
	return out


func _poll_shelf_drop_targets() -> void:
	if _gallery == null or not is_instance_valid(_gallery):
		return
	if not _gallery.has_method("is_point_in_drop_zone"):
		return
	var candidates: Dictionary = _list_shelf_candidates()
	var dragging_id: String = ""
	var dragging_node: Node3D = null
	for cid_v in candidates.keys():
		var n_v: Variant = candidates[cid_v]
		if not (n_v is Node3D) or not is_instance_valid(n_v):
			continue
		var n: Node3D = n_v as Node3D
		if not n.visible:
			continue
		if _node_is_dragging(n):
			dragging_id = String(cid_v)
			dragging_node = n
			break
	if dragging_node != null:
		var title: String = _shelf_title_for_id(dragging_id, dragging_node)
		var in_zone: bool = bool(_gallery.call("is_point_in_drop_zone", dragging_node.global_position))
		_active_drop_hover_id = dragging_id
		_active_drop_hover_node = weakref(dragging_node)
		_active_drop_hover_in_zone = in_zone
		if _gallery.has_method("set_drop_hover_target"):
			_gallery.call("set_drop_hover_target", title, in_zone)
		return
	if _active_drop_hover_id.is_empty():
		return
	var prev_id: String = _active_drop_hover_id
	var prev_node: Node3D = null
	if _active_drop_hover_node != null:
		var ref_v: Variant = _active_drop_hover_node.get_ref()
		if ref_v is Node3D and is_instance_valid(ref_v):
			prev_node = ref_v as Node3D
	var still_dragging: bool = prev_node != null and _node_is_dragging(prev_node)
	if still_dragging and prev_node != null:
		var in_zone2: bool = bool(_gallery.call("is_point_in_drop_zone", prev_node.global_position))
		_active_drop_hover_in_zone = in_zone2
		if _gallery.has_method("set_drop_hover_target"):
			_gallery.call("set_drop_hover_target", _shelf_title_for_id(prev_id, prev_node), in_zone2)
		return
	var was_in_zone: bool = _active_drop_hover_in_zone
	_active_drop_hover_id = ""
	_active_drop_hover_node = null
	_active_drop_hover_in_zone = false
	if _gallery.has_method("set_drop_hover_target"):
		_gallery.call("set_drop_hover_target", "", false)
	if was_in_zone:
		if prev_node != null and is_instance_valid(prev_node):
			stow_surface(prev_id, prev_node, "hand")
		elif _panels.has(prev_id):
			stow_surface(prev_id, null, "hand")


func stow_surface(target_id: String, node_override: Node3D = null, actor: String = "hand") -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var raw_id: String = target_id.strip_edges()
	if raw_id.is_empty():
		return {"ok": false, "error": "target_not_found", "id": target_id}
	var key: String = _strip_project_prefix(raw_id)
	if _is_shelf_excluded_id(raw_id) or _is_shelf_excluded_id(key):
		return {"ok": false, "error": "not_stowable", "id": raw_id}
	var node: Node3D = null
	if node_override != null and is_instance_valid(node_override):
		node = node_override
	if node == null:
		var pv: Variant = _panels.get(key, null)
		if pv is Node3D and is_instance_valid(pv):
			node = pv as Node3D
	if node == null:
		var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
		if reg != null and reg.has_method("get_object"):
			for cand_id in [raw_id, key]:
				if node != null:
					break
				var rec_v: Variant = reg.call("get_object", String(cand_id))
				if rec_v is Dictionary:
					var nv: Variant = (rec_v as Dictionary).get("node", null)
					if nv is Node3D and is_instance_valid(nv):
						node = nv as Node3D
						if raw_id.begins_with("project:") or key == raw_id:
							key = _strip_project_prefix(String(cand_id))
	if node == null:
		return {"ok": false, "error": "target_not_found", "id": target_id}
	if _is_shelf_excluded_id(key):
		return {"ok": false, "error": "not_stowable", "id": key}
	var card_info: Dictionary = _card_info_for_item(key)
	var title: String = _shelf_title_for_id(key, node)
	if _stowed_meta.has(key):
		var existing_meta: Dictionary = _stowed_meta[key] as Dictionary
		return {
			"ok": true,
			"id": key,
			"stowed": true,
			"title": String(existing_meta.get("title", title)),
			"already_stowed": true,
		}
	var kind: String = _shelf_kind_for_id(key, node)
	if not card_info.is_empty():
		var ck: String = String(card_info.get("kind", "")).strip_edges().to_lower()
		if not ck.is_empty():
			kind = ck
	var badge: String = String(card_info.get("badge", kind.to_upper()))
	var summary: String = String(card_info.get("summary", ""))
	var saved_pos: Vector3 = node.position
	var saved_rot: Vector3 = node.rotation_degrees
	var saved_scale: Vector3 = node.scale
	var saved_flat: bool = false
	if node.has_method("is_horizontal_flat"):
		saved_flat = bool(node.call("is_horizontal_flat"))
	var is_project: bool = _items_by_id.has(key) or bool(node.get_meta("project_item", false))
	var meta: Dictionary = {
		"id": key,
		"title": title,
		"kind": kind,
		"badge": badge,
		"summary": summary,
		"saved_pos": saved_pos,
		"saved_rot": saved_rot,
		"saved_scale": saved_scale,
		"saved_flat": saved_flat,
		"is_project_item": is_project,
		"node_ref": weakref(node),
		"prev_visible": node.visible,
		"actor": actor,
	}
	node.visible = false
	if is_project:
		var item_v: Variant = _items_by_id.get(key, null)
		if item_v is Dictionary:
			var item: Dictionary = item_v as Dictionary
			item["open"] = false
			item["stowed"] = true
	_stowed_meta[key] = meta
	if _gallery != null and is_instance_valid(_gallery) and _gallery.has_method("stow_entry"):
		_gallery.call("stow_entry", key, _shelf_meta_for_shelf(key, meta))
	sync_organizer_shelf()
	if not _suppress_history:
		var rt: Variant = _ws.call("get_agent_runtime") if _ws != null and _ws.has_method("get_agent_runtime") else null
		if rt != null and rt.has_method("record_action"):
			var action_key: String = key
			var action_actor: String = actor
			var undo_cb := func() -> void:
				_suppress_history = true
				unstow_surface(action_key, Vector3.INF, action_actor)
				_suppress_history = false
			var redo_cb := func() -> void:
				_suppress_history = true
				stow_surface(action_key, null, action_actor)
				_suppress_history = false
			rt.call("record_action", actor, "Guardar en bandeja: %s" % title, undo_cb, redo_cb, {
				"item_id": key,
				"action": "stow",
			})
	mark_dirty()
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Guardado en bandeja: %s" % title)
	return {"ok": true, "id": key, "stowed": true, "title": title}


func unstow_surface(target_id: String, drop_world_pos: Vector3 = Vector3.INF, actor: String = "hand") -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var raw_id: String = target_id.strip_edges()
	if raw_id.is_empty():
		return {"ok": false, "error": "target_missing", "id": target_id}
	var key: String = _strip_project_prefix(raw_id)
	var meta: Dictionary = {}
	if _stowed_meta.has(key):
		meta = _stowed_meta[key] as Dictionary
	elif _stowed_meta.has(raw_id):
		key = raw_id
		meta = _stowed_meta[key] as Dictionary
	var node: Node3D = null
	if meta.get("node_ref", null) is WeakRef:
		var ref_v: Variant = (meta["node_ref"] as WeakRef).get_ref()
		if ref_v is Node3D and is_instance_valid(ref_v):
			node = ref_v as Node3D
	if node == null:
		var pv: Variant = _panels.get(key, null)
		if pv is Node3D and is_instance_valid(pv):
			node = pv as Node3D
	if node == null:
		var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
		if reg != null and reg.has_method("get_object"):
			for cand_id in [raw_id, key]:
				if node != null:
					break
				var rec_v: Variant = reg.call("get_object", String(cand_id))
				if rec_v is Dictionary:
					var nv: Variant = (rec_v as Dictionary).get("node", null)
					if nv is Node3D and is_instance_valid(nv):
						node = nv as Node3D
	if node == null or not is_instance_valid(node):
		_stowed_meta.erase(key)
		if _gallery != null and is_instance_valid(_gallery) and _gallery.has_method("remove_entry"):
			_gallery.call("remove_entry", key)
		sync_organizer_shelf()
		return {"ok": false, "error": "target_missing", "id": key}
	var title: String = String(meta.get("title", _shelf_title_for_id(key, node)))
	var has_drop_pos: bool = drop_world_pos.is_finite()
	if meta.has("saved_rot"):
		node.rotation_degrees = _meta_vec3(meta.get("saved_rot", null), node.rotation_degrees)
	if meta.has("saved_scale"):
		node.scale = _meta_vec3(meta.get("saved_scale", null), node.scale)
	if has_drop_pos:
		node.global_position = drop_world_pos
	elif meta.has("saved_pos"):
		node.position = _meta_vec3(meta.get("saved_pos", null), node.position)
	if meta.has("saved_flat") and node.has_method("set_horizontal_flat"):
		node.call("set_horizontal_flat", bool(meta.get("saved_flat", false)), false)
	node.visible = true
	var item_v: Variant = _items_by_id.get(key, null)
	if item_v is Dictionary:
		var item: Dictionary = item_v as Dictionary
		item["open"] = true
		item["stowed"] = false
	_stowed_meta.erase(key)
	if _gallery != null and is_instance_valid(_gallery):
		if _gallery.has_method("unstow_entry"):
			_gallery.call("unstow_entry", key, drop_world_pos)
	sync_organizer_shelf()
	if not _suppress_history:
		var rt: Variant = _ws.call("get_agent_runtime") if _ws != null and _ws.has_method("get_agent_runtime") else null
		if rt != null and rt.has_method("record_action"):
			var action_key: String = key
			var action_actor: String = actor
			var action_node: Node3D = node
			var action_drop: Vector3 = drop_world_pos
			var undo_cb := func() -> void:
				_suppress_history = true
				stow_surface(action_key, action_node, action_actor)
				_suppress_history = false
			var redo_cb := func() -> void:
				_suppress_history = true
				unstow_surface(action_key, action_drop, action_actor)
				_suppress_history = false
			rt.call("record_action", actor, "Restaurar de bandeja: %s" % title, undo_cb, redo_cb, {
				"item_id": key,
				"action": "unstow",
			})
	mark_dirty()
	item_focused.emit(key)
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Restaurado de bandeja: %s" % title)
	return {"ok": true, "id": key, "stowed": false, "title": title, "visible": true}


func sync_organizer_shelf() -> void:
	if _gallery == null or not is_instance_valid(_gallery):
		return
	if not _gallery.has_method("sync_entries"):
		return
	var cards_by_id: Dictionary = {}
	var gitem_v: Variant = _items_by_id.get("gallery_tabs", null)
	if gitem_v is Dictionary:
		var gdata: Dictionary = _item_data(gitem_v as Dictionary)
		var cards_v: Variant = gdata.get("cards", [])
		if cards_v is Array:
			for c_v in (cards_v as Array):
				if c_v is Dictionary:
					var card: Dictionary = c_v as Dictionary
					var cid: String = String(card.get("id", "")).strip_edges()
					if not cid.is_empty():
						cards_by_id[cid] = card
	var entries: Array[Dictionary] = []
	var seen: Dictionary = {}
	for iid_v in _items_by_id.keys():
		var iid: String = String(iid_v)
		var item: Dictionary = _items_by_id[iid] as Dictionary
		var itype: String = String(item.get("type", "")).strip_edges().to_lower()
		if _is_shelf_excluded_id(iid) or itype == "orb" or itype == "gallery":
			continue
		var card: Dictionary = cards_by_id.get(iid, {}) as Dictionary
		var meta: Dictionary = _stowed_meta.get(iid, {}) as Dictionary
		var stowed: bool = _stowed_meta.has(iid)
		var node_v: Variant = _panels.get(iid, null)
		var vis: bool = false
		if node_v is Node3D and is_instance_valid(node_v):
			vis = (node_v as Node3D).visible
		var title: String = String(card.get("title", item.get("title", iid)))
		var kind: String = String(card.get("kind", meta.get("kind", itype))).strip_edges().to_lower()
		var badge: String = String(card.get("badge", meta.get("badge", itype.to_upper())))
		var summary: String = String(card.get("summary", meta.get("summary", "")))
		var project_entry: Dictionary = {
			"id": iid,
			"title": title,
			"kind": kind,
			"badge": badge,
			"summary": summary,
			"stowed": stowed,
			"visible": vis and not stowed,
			"project_item": true,
			"open": bool(item.get("open", true)) and not stowed,
		}
		if stowed and not meta.is_empty():
			project_entry["saved_transform"] = _shelf_meta_for_shelf(iid, meta).get("saved_transform", {})
		entries.append(project_entry)
		seen[iid] = true
	for key_v in _stowed_meta.keys():
		var skey: String = String(key_v)
		if seen.has(skey):
			continue
		var smeta: Dictionary = _stowed_meta[skey] as Dictionary
		var skind: String = String(smeta.get("kind", "item")).strip_edges().to_lower()
		var ext_entry: Dictionary = {
			"id": skey,
			"title": String(smeta.get("title", skey)),
			"kind": skind,
			"badge": String(smeta.get("badge", skind.to_upper())),
			"summary": String(smeta.get("summary", "")),
			"stowed": true,
			"visible": false,
			"project_item": false,
			"open": false,
		}
		ext_entry["saved_transform"] = _shelf_meta_for_shelf(skey, smeta).get("saved_transform", {})
		entries.append(ext_entry)
		seen[skey] = true
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg != null and reg.has_method("list_objects"):
		var objs_v: Variant = reg.call("list_objects", false)
		if objs_v is Array:
			for ent_v in (objs_v as Array):
				if not (ent_v is Dictionary):
					continue
				var ent: Dictionary = ent_v as Dictionary
				var oid: String = String(ent.get("id", "")).strip_edges()
				if oid.is_empty() or seen.has(oid) or _is_shelf_excluded_id(oid) or oid.begins_with("project:"):
					continue
				var extra_v: Variant = ent.get("extra", {})
				if extra_v is Dictionary and bool((extra_v as Dictionary).get("project_item", false)):
					continue
				var okay_kind: String = String(ent.get("kind", "")).strip_edges().to_lower()
				if not ["window", "volume", "note", "web", "quick_look"].has(okay_kind):
					continue
				var nv2: Variant = ent.get("node", null)
				if not (nv2 is Node3D) or not is_instance_valid(nv2):
					continue
				var vis2: bool = bool((nv2 as Node3D).visible)
				var stowed2: bool = _stowed_meta.has(oid)
				if not vis2 and not stowed2:
					continue
				entries.append({
					"id": oid,
					"title": String(ent.get("title", oid)),
					"kind": okay_kind,
					"badge": okay_kind.to_upper(),
					"summary": "",
					"stowed": stowed2,
					"visible": vis2 and not stowed2,
					"project_item": false,
					"open": vis2 and not stowed2,
				})
				seen[oid] = true
	_gallery.call("sync_entries", entries)


# --- Dynamic project surfaces (Spotlight / agent "agregar al proyecto") -----

func _next_custom_id(prefix: String) -> String:
	var idx: int = 1
	while _items_by_id.has("%s_%d" % [prefix, idx]):
		idx += 1
	return "%s_%d" % [prefix, idx]


func _next_custom_spawn_pos() -> Vector3:
	var count: int = 0
	if _project.get("items", null) is Array:
		count = (_project["items"] as Array).size()
	var col: int = count % 2
	var row: int = int(count / 2) % 3
	return Vector3(0.38 + float(col) * 0.26, 1.44 - float(row) * 0.18, -1.18 - float(row) * 0.06)


func _make_source_node_def(item_id: String, label: String, subtitle: String = "", color: String = "#c4b5fd") -> Dictionary:
	return {
		"id": "n_%s" % item_id,
		"label": label,
		"subtitle": subtitle,
		"color": color,
		"targets": [item_id],
	}


func _append_custom_item(item: Dictionary, source_node: Dictionary = {}) -> Node3D:
	if not _loaded:
		return null
	var iid: String = String(item.get("id", "")).strip_edges()
	if iid.is_empty() or _items_by_id.has(iid):
		return null
	if not (_project.get("items", null) is Array):
		_project["items"] = []
	(_project["items"] as Array).append(item)
	_items_by_id[iid] = item
	var panel: Node3D = _spawn_item_panel(item)
	if panel == null:
		_items_by_id.erase(iid)
		var items_arr_v: Variant = _project.get("items", [])
		if items_arr_v is Array:
			(items_arr_v as Array).erase(item)
		return null
	panel.visible = bool(item.get("open", true)) and not bool(item.get("stowed", false))
	if not source_node.is_empty():
		var idea_v: Variant = _project.get("idea_map", {})
		var idea_d: Dictionary = idea_v as Dictionary if idea_v is Dictionary else {}
		if not idea_d.has("nodes") or not (idea_d.get("nodes", null) is Array):
			idea_d["nodes"] = []
		var nodes_arr: Array = idea_d["nodes"] as Array
		var node_id: String = String(source_node.get("id", ""))
		var found: bool = false
		for n_v in nodes_arr:
			if n_v is Dictionary and String((n_v as Dictionary).get("id", "")) == node_id:
				found = true
				break
		if not found:
			nodes_arr.append(source_node.duplicate(true))
		_project["idea_map"] = idea_d
		if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("upsert_project_node"):
			_idea_map.call("upsert_project_node", source_node)
	sync_organizer_shelf()
	_sync_content_selection()
	mark_dirty()
	context_changed.emit(get_context_snapshot())
	return panel


func _remove_custom_item(item_id: String, source_node_id: String = "") -> bool:
	if not _loaded:
		return false
	var clean: String = item_id.strip_edges()
	var panel_v: Variant = _panels.get(clean, null)
	var panel: Node3D = null
	if panel_v is Node3D and is_instance_valid(panel_v):
		panel = panel_v as Node3D
	var removed_item: Dictionary = {}
	if _items_by_id.has(clean):
		removed_item = _items_by_id[clean] as Dictionary
		_items_by_id.erase(clean)
	# If this is a 3D item and workspace has the restore hook, try to re-adopt as generative
	var restored: bool = false
	if panel != null and is_instance_valid(panel):
		var item_type: String = String(removed_item.get("type", "")).strip_edges().to_lower()
		if item_type == "3d" and _ws != null and _ws.has_method("_restore_anchored_part_to_generative"):
			restored = bool(_ws.call("_restore_anchored_part_to_generative", removed_item, panel))
	if not restored:
		# Normal removal: free the panel/node
		if panel != null and is_instance_valid(panel):
			if panel.get_parent() != null:
				panel.get_parent().remove_child(panel)
			panel.queue_free()
	# Clean up project registry regardless (the item is removed from project manifest)
	_panels.erase(clean)
	_content_by_item.erase(clean)
	_web_panels.erase(clean)
	var reg_id: String = String(_registry_ids.get(clean, ""))
	if not reg_id.is_empty():
		var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
		if reg != null and reg.has_method("unregister_object"):
			reg.call("unregister_object", reg_id)
	_registry_ids.erase(clean)
	_stowed_meta.erase(clean)
	if _project.get("items", null) is Array:
		var items_arr: Array = _project["items"] as Array
		for i in range(items_arr.size() - 1, -1, -1):
			if items_arr[i] is Dictionary and String((items_arr[i] as Dictionary).get("id", "")) == clean:
				items_arr.remove_at(i)
	var node_id: String = source_node_id.strip_edges()
	if node_id.is_empty():
		node_id = _find_source_node_for_target(clean)
	if not node_id.is_empty():
		var idea_v: Variant = _project.get("idea_map", {})
		if idea_v is Dictionary:
			var idea_d: Dictionary = idea_v as Dictionary
			if idea_d.get("nodes", null) is Array:
				var nodes_arr: Array = idea_d["nodes"] as Array
				for i in range(nodes_arr.size() - 1, -1, -1):
					if nodes_arr[i] is Dictionary and String((nodes_arr[i] as Dictionary).get("id", "")) == node_id:
						nodes_arr.remove_at(i)
		if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("remove_project_node"):
			_idea_map.call("remove_project_node", node_id)
	if _session != null and _session.focused_item_id == clean:
		_session.set_focus("", "removed")
	sync_organizer_shelf()
	mark_dirty()
	context_changed.emit(get_context_snapshot())
	return true


func _find_source_node_for_target(item_id: String) -> String:
	var idea_v: Variant = _project.get("idea_map", {})
	if not (idea_v is Dictionary):
		return ""
	var nodes_v: Variant = (idea_v as Dictionary).get("nodes", [])
	if not (nodes_v is Array):
		return ""
	for n_v in (nodes_v as Array):
		if not (n_v is Dictionary):
			continue
		var node: Dictionary = n_v as Dictionary
		var nid: String = String(node.get("id", ""))
		var targets_v: Variant = node.get("targets", [])
		if targets_v is Array and (targets_v as Array).has(item_id):
			return nid
	return ""


func _record_custom_item_history(actor: String, label: String, item: Dictionary, source_node: Dictionary) -> void:
	if _ws == null or not _ws.has_method("get_agent_runtime"):
		return
	var rt: Variant = _ws.call("get_agent_runtime")
	if rt == null or not rt.has_method("record_action"):
		return
	var iid: String = String(item.get("id", ""))
	var nid: String = String(source_node.get("id", ""))
	var item_copy: Dictionary = item.duplicate(true)
	var node_copy: Dictionary = source_node.duplicate(true)
	var undo_cb := func() -> void:
		if not is_inside_tree():
			return
		_suppress_history = true
		_remove_custom_item(iid, nid)
		_suppress_history = false
	var redo_cb := func() -> void:
		if not is_inside_tree():
			return
		_suppress_history = true
		if String(item_copy.get("type", "")).to_lower() == "3d" and _ws != null and _ws.has_method("_consume_restored_generative_for_item"):
			_ws.call("_consume_restored_generative_for_item", item_copy)
		_append_custom_item(item_copy.duplicate(true), node_copy.duplicate(true))
		_suppress_history = false
	rt.call("record_action", _history_actor(actor), label, undo_cb, redo_cb, {"item_id": iid, "source_node": nid, "action": "add_item"})


func add_project_web(url: String, title: String = "", options: Dictionary = {}) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var clean_url: String = url.strip_edges()
	if clean_url.is_empty():
		return {"ok": false, "error": "missing_url"}
	if not (clean_url.begins_with("http://") or clean_url.begins_with("https://")):
		return {"ok": false, "error": "invalid_url"}
	var clean_title: String = title.strip_edges()
	if clean_title.is_empty():
		clean_title = clean_url.get_slice("//", 1).get_slice("/", 0)
	var iid: String = String(options.get("item_id", "")).strip_edges()
	if iid.is_empty():
		iid = _next_custom_id("web_custom")
	var pos: Vector3 = _next_custom_spawn_pos()
	var item: Dictionary = {
		"id": iid,
		"type": "web",
		"title": clean_title,
		"transform": {"pos": DataScript.array_from_vec3(pos), "rot": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0]},
		"size": [0.56, 0.4],
		"shape": "window",
		"open": true,
		"data": {"title": clean_title, "url": clean_url, "display_url": clean_url},
	}
	var source_node: Dictionary = {}
	if bool(options.get("link_idea", true)):
		source_node = _make_source_node_def(iid, clean_title, "Fuente web agregada", String(options.get("color", "#c4b5fd")))
	var panel: Node3D = _append_custom_item(item, source_node)
	if panel == null:
		return {"ok": false, "error": "spawn_failed"}
	if bool(options.get("focus", true)):
		focus_item(iid, false)
	var actor: String = String(options.get("actor", "hand"))
	if not _suppress_history:
		_record_custom_item_history(actor, "Agregar web al proyecto: %s" % clean_title, item, source_node)
	return {"ok": true, "item_id": iid, "node_id": String(source_node.get("id", "")), "title": clean_title, "url": clean_url}


func add_project_pdf(rel_path: String, title: String = "", options: Dictionary = {}) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var clean_rel: String = rel_path.strip_edges()
	if clean_rel.is_empty():
		return {"ok": false, "error": "missing_path"}
	var resolved: String = String(_store.resolve_asset_path(_project_id, clean_rel))
	if resolved.is_empty() or not FileAccess.file_exists(ProjectSettings.globalize_path(resolved)):
		return {"ok": false, "error": "asset_not_found", "path": clean_rel}
	var clean_title: String = title.strip_edges()
	if clean_title.is_empty():
		clean_title = clean_rel.get_file()
	var iid: String = String(options.get("item_id", "")).strip_edges()
	if iid.is_empty():
		iid = _next_custom_id("pdf_custom")
	var pos: Vector3 = _next_custom_spawn_pos()
	var item: Dictionary = {
		"id": iid,
		"type": "pdf",
		"title": clean_title,
		"transform": {"pos": DataScript.array_from_vec3(pos), "rot": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0]},
		"size": [0.56, 0.36],
		"shape": "window",
		"open": true,
		"data": {"title": clean_title, "path": clean_rel, "page": 0, "display_url": clean_rel},
	}
	var source_node: Dictionary = {}
	if bool(options.get("link_idea", true)):
		source_node = _make_source_node_def(iid, clean_title, "Documento agregado", String(options.get("color", "#f87171")))
	var panel: Node3D = _append_custom_item(item, source_node)
	if panel == null:
		return {"ok": false, "error": "spawn_failed"}
	if bool(options.get("focus", true)):
		focus_item(iid, false)
	var actor: String = String(options.get("actor", "hand"))
	if not _suppress_history:
		_record_custom_item_history(actor, "Agregar PDF al proyecto: %s" % clean_title, item, source_node)
	return {"ok": true, "item_id": iid, "node_id": String(source_node.get("id", "")), "title": clean_title, "path": clean_rel}


func add_project_dynui(title: String = "", options: Dictionary = {}) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var clean_title: String = title.strip_edges()
	if clean_title.is_empty():
		clean_title = "DynUI personalizado"
	var iid: String = String(options.get("item_id", "")).strip_edges()
	if iid.is_empty():
		iid = _next_custom_id("dynui_custom")
	var pos: Vector3 = _next_custom_spawn_pos()
	var data: Dictionary = {"title": clean_title}
	var cfg_v: Variant = options.get("config", null)
	if cfg_v is Dictionary:
		data.merge((cfg_v as Dictionary).duplicate(true), true)
		data["title"] = clean_title
	var item: Dictionary = {
		"id": iid,
		"type": "dynui",
		"title": clean_title,
		"transform": {"pos": DataScript.array_from_vec3(pos), "rot": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0]},
		"size": [0.56, 0.5],
		"shape": "window",
		"open": true,
		"data": data,
	}
	var source_node: Dictionary = {}
	if bool(options.get("link_idea", true)):
		source_node = _make_source_node_def(iid, clean_title, "DynUI agregado", String(options.get("color", "#5eead4")))
	var panel: Node3D = _append_custom_item(item, source_node)
	if panel == null:
		return {"ok": false, "error": "spawn_failed"}
	if bool(options.get("focus", true)):
		focus_item(iid, false)
	var actor: String = String(options.get("actor", "hand"))
	if not _suppress_history:
		_record_custom_item_history(actor, "Agregar DynUI al proyecto: %s" % clean_title, item, source_node)
	return {"ok": true, "item_id": iid, "node_id": String(source_node.get("id", "")), "title": clean_title}


func _unique_pin_id(base_id: String) -> String:
	var clean: String = base_id.strip_edges()
	if clean.is_empty():
		clean = "pin_custom"
	var existing: Dictionary = {}
	var pins_v: Variant = _project.get("pins", [])
	if pins_v is Array:
		for p_v in (pins_v as Array):
			if p_v is Dictionary:
				existing[String((p_v as Dictionary).get("id", ""))] = true
	var candidate: String = clean
	var idx: int = 2
	while existing.has(candidate):
		candidate = "%s_%d" % [clean, idx]
		idx += 1
	return candidate


func _pin_color_value(value: Variant) -> Color:
	if value is Color:
		return value as Color
	if value is String and not (value as String).strip_edges().is_empty():
		return Color.from_string(String(value), Color(0.98, 0.75, 0.14, 1.0))
	return Color(0.98, 0.75, 0.14, 1.0)


func _pin_color_hex(value: Variant) -> String:
	var col: Color = _pin_color_value(value)
	return "#" + col.to_html(false)


func _normalize_pin_price(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float:
		return int(round(float(value)))
	if value is String:
		var digits: String = ""
		for ch in (value as String):
			if ch >= "0" and ch <= "9":
				digits += ch
		if not digits.is_empty():
			return int(digits)
	return 0


func _map_panel_control() -> Control:
	var c_v: Variant = _content_by_item.get("map_main", null)
	if c_v is Control and is_instance_valid(c_v):
		return c_v as Control
	return null


func _apply_add_pin(pin: Dictionary, source_node: Dictionary = {}) -> bool:
	if not _loaded:
		return false
	var pin_id: String = String(pin.get("id", "")).strip_edges()
	if pin_id.is_empty():
		return false
	if not (_project.get("pins", null) is Array):
		_project["pins"] = []
	var pins_arr: Array = _project["pins"] as Array
	var exists: bool = false
	for p_v in pins_arr:
		if p_v is Dictionary and String((p_v as Dictionary).get("id", "")) == pin_id:
			exists = true
			break
	if not exists:
		var pin_store: Dictionary = pin.duplicate(true)
		pin_store["color"] = _pin_color_hex(pin.get("color", null))
		pins_arr.append(pin_store)
	var map_ctrl: Control = _map_panel_control()
	if map_ctrl != null and map_ctrl.has_method("add_custom_pin"):
		var pin_for_map: Dictionary = pin.duplicate(true)
		pin_for_map["color"] = _pin_color_value(pin.get("color", null))
		map_ctrl.call("add_custom_pin", pin_for_map)
	if not source_node.is_empty():
		var idea_v: Variant = _project.get("idea_map", {})
		var idea_d: Dictionary = idea_v as Dictionary if idea_v is Dictionary else {}
		if not idea_d.has("nodes") or not (idea_d.get("nodes", null) is Array):
			idea_d["nodes"] = []
		var nodes_arr: Array = idea_d["nodes"] as Array
		var node_copy: Dictionary = source_node.duplicate(true)
		var nid: String = String(node_copy.get("id", ""))
		var found: bool = false
		for n_v in nodes_arr:
			if n_v is Dictionary and String((n_v as Dictionary).get("id", "")) == nid:
				found = true
				break
		if not found:
			nodes_arr.append(node_copy)
		_project["idea_map"] = idea_d
		if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("upsert_project_node"):
			_idea_map.call("upsert_project_node", node_copy)
	mark_dirty()
	context_changed.emit(get_context_snapshot())
	return true


func _apply_remove_pin(pin_id: String, source_node_id: String = "") -> bool:
	if not _loaded:
		return false
	var clean: String = pin_id.strip_edges()
	if clean.is_empty():
		return false
	if _project.get("pins", null) is Array:
		var pins_arr: Array = _project["pins"] as Array
		for i in range(pins_arr.size() - 1, -1, -1):
			if pins_arr[i] is Dictionary and String((pins_arr[i] as Dictionary).get("id", "")) == clean:
				pins_arr.remove_at(i)
	var map_ctrl: Control = _map_panel_control()
	if map_ctrl != null and map_ctrl.has_method("remove_custom_pin"):
		map_ctrl.call("remove_custom_pin", clean)
	var nid: String = source_node_id.strip_edges()
	if nid.is_empty():
		nid = "n_" + clean
	if not nid.is_empty():
		var idea_v: Variant = _project.get("idea_map", {})
		if idea_v is Dictionary and (idea_v as Dictionary).get("nodes", null) is Array:
			var nodes_arr: Array = (idea_v as Dictionary)["nodes"] as Array
			for i in range(nodes_arr.size() - 1, -1, -1):
				if nodes_arr[i] is Dictionary and String((nodes_arr[i] as Dictionary).get("id", "")) == nid:
					nodes_arr.remove_at(i)
		if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("remove_project_node"):
			_idea_map.call("remove_project_node", nid)
	mark_dirty()
	context_changed.emit(get_context_snapshot())
	return true


func _restore_custom_pins() -> void:
	if not _loaded:
		return
	var pins_v: Variant = _project.get("pins", [])
	if not (pins_v is Array):
		return
	var map_ctrl: Control = _map_panel_control()
	if map_ctrl == null or not map_ctrl.has_method("add_custom_pin"):
		return
	for p_v in (pins_v as Array):
		if p_v is Dictionary:
			var pin_for_map: Dictionary = (p_v as Dictionary).duplicate(true)
			pin_for_map["color"] = _pin_color_value(pin_for_map.get("color", null))
			map_ctrl.call("add_custom_pin", pin_for_map)


func add_project_pin(args: Dictionary, options: Dictionary = {}) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var pin_raw_v: Variant = PinServiceScript.make_pin(args, _data)
	if not (pin_raw_v is Dictionary):
		return {"ok": false, "error": "invalid_pin"}
	var validation: Dictionary = PinServiceScript.validate_pin(pin_raw_v as Dictionary) as Dictionary
	if not bool(validation.get("ok", false)):
		return validation
	var pin: Dictionary = ((validation.get("pin", {}) as Dictionary) as Dictionary).duplicate(true)
	pin["id"] = _unique_pin_id(String(pin.get("id", "pin_custom")))
	pin["price"] = _normalize_pin_price(pin.get("price", 0))
	var source_node: Dictionary = {}
	if bool(options.get("link_idea", true)):
		source_node = PinServiceScript.make_source_node(pin) as Dictionary
		# Manifest Idea Map targets must reference existing project items.
		source_node["targets"] = ["map_main"]
		source_node["color"] = _pin_color_hex(pin.get("color", null))
	if not _apply_add_pin(pin, source_node):
		return {"ok": false, "error": "add_pin_failed"}
	var actor: String = String(options.get("actor", "hand"))
	if _ws != null and _ws.has_method("get_agent_runtime"):
		var rt: Variant = _ws.call("get_agent_runtime")
		if not _suppress_history and rt != null and rt.has_method("record_action"):
			var pin_copy: Dictionary = pin.duplicate(true)
			var node_copy: Dictionary = source_node.duplicate(true)
			var pid: String = String(pin.get("id", ""))
			var nid: String = String(source_node.get("id", ""))
			var undo_cb := func() -> void:
				if is_inside_tree():
					_apply_remove_pin(pid, nid)
			var redo_cb := func() -> void:
				if is_inside_tree():
					_apply_add_pin(pin_copy.duplicate(true), node_copy.duplicate(true))
			rt.call("record_action", _history_actor(actor), "Agregar pin al mapa: %s" % String(pin.get("label", pid)), undo_cb, redo_cb, {"pin_id": pid, "node_id": nid, "action": "add_pin"})
	var summary: String = String(PinServiceScript.format_pin_summary(pin))
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Pin agregado: %s" % summary)
	return {
		"ok": true,
		"pin_id": String(pin.get("id", "")),
		"node_id": String(source_node.get("id", "")),
		"pin": pin,
		"summary": summary,
	}


func compare_project(args: Dictionary) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var res_v: Variant = CompareServiceScript.compare(_data, args)
	var res: Dictionary = res_v if res_v is Dictionary else {"ok": false, "error": "compare_failed"}
	if bool(res.get("ok", false)):
		res["summary"] = String(CompareServiceScript.format_summary(res))
		res["context_line"] = String(CompareServiceScript.format_context_line(res))
		res["selected_barrio"] = _selection_barrio
		res["selected_local"] = _selection_local
	return res


func compare_from_text(text: String) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var folded: String = DataScript.fold_text(text)
	var keys: Array[String] = []
	for b_v in DataScript.barrios_array(_data):
		if not (b_v is Dictionary):
			continue
		var b: Dictionary = b_v as Dictionary
		var key: String = String(b.get("k", ""))
		if key.is_empty() or keys.has(key):
			continue
		for cand in [String(b.get("n", "")), String(b.get("lbl", "")), key]:
			var cf: String = DataScript.fold_text(cand)
			if cf.length() >= 4 and folded.contains(cf):
				keys.append(key)
				break
	if keys.size() < 2:
		return {"ok": false, "error": "need_two_barrios", "found": keys, "summary": "Nombrá al menos dos barrios para comparar."}
	return compare_project({"barrios": keys, "max_items": mini(keys.size(), 6)})


func link_project_idea(item_id: String, label: String = "", options: Dictionary = {}) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var clean: String = item_id.strip_edges()
	if not _items_by_id.has(clean):
		return {"ok": false, "error": "item_not_found", "item_id": clean}
	var existing: String = _find_source_node_for_target(clean)
	if not existing.is_empty():
		return {"ok": true, "node_id": existing, "item_id": clean, "already_linked": true}
	var title: String = label.strip_edges()
	if title.is_empty():
		title = String((_items_by_id[clean] as Dictionary).get("title", clean))
	var nid: String = String(options.get("node_id", "")).strip_edges()
	if nid.is_empty():
		nid = _next_custom_id("n_custom")
	var node_def: Dictionary = {
		"id": nid,
		"label": title,
		"subtitle": String(options.get("subtitle", "Fuente vinculada")),
		"color": String(options.get("color", "#7dd3fc")),
		"targets": [clean],
	}
	var idea_v: Variant = _project.get("idea_map", {})
	var idea_d: Dictionary = idea_v as Dictionary if idea_v is Dictionary else {}
	if not idea_d.has("nodes") or not (idea_d.get("nodes", null) is Array):
		idea_d["nodes"] = []
	(idea_d["nodes"] as Array).append(node_def)
	_project["idea_map"] = idea_d
	if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("upsert_project_node"):
		_idea_map.call("upsert_project_node", node_def)
	mark_dirty()
	context_changed.emit(get_context_snapshot())
	if _ws != null and _ws.has_method("get_agent_runtime"):
		var rt: Variant = _ws.call("get_agent_runtime")
		if not _suppress_history and rt != null and rt.has_method("record_action"):
			var undo_cb := func() -> void:
				if is_inside_tree():
					_suppress_history = true
					remove_project_idea_link(nid)
					_suppress_history = false
			var redo_cb := func() -> void:
				if is_inside_tree():
					_suppress_history = true
					link_project_idea(clean, title, {"node_id": nid, "subtitle": String(node_def.get("subtitle", ""))})
					_suppress_history = false
			rt.call("record_action", _history_actor(String(options.get("actor", "hand"))), "Vincular Idea Map: %s" % title, undo_cb, redo_cb, {"node_id": nid, "item_id": clean})
	return {"ok": true, "node_id": nid, "item_id": clean, "label": title}


func anchor_generated_node(part_id: String, node: Node3D, title: String, kind: String, options: Dictionary = {}) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	if node == null or not is_instance_valid(node):
		return {"ok": false, "error": "node_missing"}
	var iid: String = String(options.get("item_id", "")).strip_edges()
	if iid.is_empty():
		iid = _next_custom_id("3d_custom")
	var clean_title: String = title.strip_edges()
	if clean_title.is_empty():
		clean_title = "Objeto 3D"
	var clean_kind: String = kind.strip_edges().to_lower()
	if clean_kind.is_empty():
		clean_kind = "cube"
	var global_xf: Transform3D = node.global_transform
	var old_parent: Node = node.get_parent()
	if old_parent != null and old_parent != self:
		old_parent.remove_child(node)
	if node.get_parent() == null:
		add_child(node)
	node.global_transform = global_xf
	node.name = "Project3D_%s" % iid.replace("-", "_").replace(".", "_")
	if "volume_id" in node:
		node.set("volume_id", iid)
	if "volume_title" in node:
		node.set("volume_title", clean_title)
	var bounds: Array = [0.44, 0.44, 0.44]
	if "volume_bounds" in node:
		var vb_v: Variant = node.get("volume_bounds")
		if vb_v is Vector3:
			bounds = DataScript.array_from_vec3(vb_v as Vector3)
	var item: Dictionary = {
		"id": iid,
		"type": "3d",
		"title": clean_title,
		"transform": {
			"pos": DataScript.array_from_vec3(node.position),
			"rot": DataScript.array_from_vec3(node.rotation_degrees),
			"scale": DataScript.array_from_vec3(node.scale),
		},
		"open": true,
		"data": {
			"title": clean_title,
			"kind": clean_kind,
			"description": String(options.get("description", clean_title)),
			"generator": String(options.get("generator", "procedural")),
			"provenance": String(options.get("provenance", "procedural")),
			"bounds": bounds,
			"source_url": String(options.get("source_url", "")),
			"scad_code": String(options.get("scad_code", node.get_meta("scad_code", ""))),
			"from_part_id": part_id,
		},
	}
	if not (_project.get("items", null) is Array):
		_project["items"] = []
	(_project["items"] as Array).append(item)
	_items_by_id[iid] = item
	node.set_meta("project_id", _project_id)
	node.set_meta("item_id", iid)
	node.set_meta("project_item", true)
	node.set_meta("project_item_type", "3d")
	node.set_meta("generator", String((item["data"] as Dictionary).get("generator", "procedural")))
	node.set_meta("provenance", String((item["data"] as Dictionary).get("provenance", "procedural")))
	if node.has_signal("close_requested") and not node.is_connected("close_requested", _on_panel_close_requested):
		node.connect("close_requested", _on_panel_close_requested.bind(iid))
	if node.has_signal("drag_ended") and not node.is_connected("drag_ended", _on_panel_layout_changed):
		node.connect("drag_ended", _on_panel_layout_changed)
	_panels[iid] = node
	_register_item_node(iid, item, node)
	var source_node: Dictionary = {}
	if bool(options.get("link_idea", true)):
		source_node = _make_source_node_def(iid, clean_title, "Objeto 3D anclado", String(options.get("color", "#fbbf24")))
		var idea_v: Variant = _project.get("idea_map", {})
		var idea_d: Dictionary = idea_v as Dictionary if idea_v is Dictionary else {}
		if not idea_d.has("nodes") or not (idea_d.get("nodes", null) is Array):
			idea_d["nodes"] = []
		(idea_d["nodes"] as Array).append(source_node.duplicate(true))
		_project["idea_map"] = idea_d
		if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("upsert_project_node"):
			_idea_map.call("upsert_project_node", source_node)
	sync_organizer_shelf()
	mark_dirty()
	focus_item(iid, false)
	context_changed.emit(get_context_snapshot())
	if not _suppress_history:
		_record_custom_item_history(String(options.get("actor", "hand")), "Anclar 3D al proyecto: %s" % clean_title, item, source_node)
	return {"ok": true, "item_id": iid, "node_id": String(source_node.get("id", "")), "title": clean_title, "kind": clean_kind, "provenance": String((item["data"] as Dictionary).get("provenance", "procedural"))}


func remove_project_idea_link(node_id: String) -> bool:
	var clean: String = node_id.strip_edges()
	if clean.is_empty():
		return false
	var removed: Dictionary = {}
	var idea_v: Variant = _project.get("idea_map", {})
	if idea_v is Dictionary:
		var idea_d: Dictionary = idea_v as Dictionary
		if idea_d.get("nodes", null) is Array:
			var nodes_arr: Array = idea_d["nodes"] as Array
			for i in range(nodes_arr.size() - 1, -1, -1):
				if nodes_arr[i] is Dictionary and String((nodes_arr[i] as Dictionary).get("id", "")) == clean:
					removed = (nodes_arr[i] as Dictionary).duplicate(true)
					nodes_arr.remove_at(i)
	if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("remove_project_node"):
		_idea_map.call("remove_project_node", clean)
	mark_dirty()
	context_changed.emit(get_context_snapshot())
	return not removed.is_empty()


# --- Selection & interaction ------------------------------------------------

func select_barrio(key: String, source: String = "api") -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var clean: String = key.strip_edges().to_lower()
	var b: Dictionary = DataScript.find_barrio(_data, clean)
	if b.is_empty():
		return {"ok": false, "error": "barrio_not_found", "key": key}
	if clean == _selection_barrio:
		return {"ok": true, "key": clean, "changed": false, "score": int(b.get("sn", 0)), "locales": int(b.get("cnt", 0))}
	var prev_key: String = _selection_barrio
	_apply_selection_barrio(clean, source)
	if not _suppress_history:
		_record_selection_history("barrio", prev_key, clean, source)
	return {
		"ok": true,
		"key": clean,
		"changed": true,
		"score": int(b.get("sn", 0)),
		"locales": int(b.get("cnt", 0)),
		"context": get_context_text(),
	}


func _apply_selection_barrio(clean: String, source: String) -> void:
	var b: Dictionary = DataScript.find_barrio(_data, clean)
	_selection_barrio = clean
	var sel_v: Variant = _project.get("selection", {})
	var sel: Dictionary = {}
	if sel_v is Dictionary:
		sel = sel_v as Dictionary
	sel["barrio_key"] = clean
	_project["selection"] = sel
	if _session != null:
		_session.set_selection(clean, _selection_local, source)
	_sync_content_selection()
	_sync_idea_barrio()
	mark_dirty()
	barrio_selection_changed.emit(clean, source)
	context_changed.emit(get_context_snapshot())
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Barrio: %s / %d/100 / %d locales" % [
			String(b.get("n", clean)), int(b.get("sn", 0)), int(b.get("cnt", 0))
		])


func _record_selection_history(kind: String, prev_value: String, new_value: String, source: String) -> void:
	if _ws == null or not _ws.has_method("get_agent_runtime"):
		return
	var rt: Variant = _ws.call("get_agent_runtime")
	if rt == null or not rt.has_method("record_action"):
		return
	var actor: String = _history_actor(source)
	var label: String = ""
	if kind == "barrio":
		var b: Dictionary = DataScript.find_barrio(_data, new_value)
		label = "Seleccionar barrio: %s" % String(b.get("n", new_value))
	elif kind == "local":
		label = "Seleccionar local: %s" % new_value
	else:
		label = "Enfocar superficie"
	var undo_cb := func() -> void:
		if not is_inside_tree():
			return
		_suppress_history = true
		if kind == "barrio":
			_apply_selection_barrio(prev_value, "undo")
		elif kind == "local":
			_apply_selection_local(prev_value, "undo")
		_suppress_history = false
	var redo_cb := func() -> void:
		if not is_inside_tree():
			return
		_suppress_history = true
		if kind == "barrio":
			_apply_selection_barrio(new_value, "redo")
		elif kind == "local":
			_apply_selection_local(new_value, "redo")
		_suppress_history = false
	rt.call("record_action", actor, label, undo_cb, redo_cb, {"selection_kind": kind, "before": prev_value, "after": new_value})


func _history_actor(source: String) -> String:
	var s: String = source.strip_edges().to_lower()
	if s == "voice" or s == "orb_voice" or s == "gpt_live":
		return "voice"
	if s == "mcp" or s == "opencode_mcp":
		return "opencode_mcp"
	if s == "system" or s == "api" or s == "undo" or s == "redo":
		return "system"
	return "hand"


func get_session() -> RefCounted:
	return _session


func get_context_text() -> String:
	if not _loaded:
		return ""
	var b: Dictionary = DataScript.find_barrio(_data, _selection_barrio)
	var parts: Array[String] = []
	if not b.is_empty():
		parts.append(String(b.get("n", _selection_barrio)))
		parts.append("score %d/100" % int(b.get("sn", 0)))
		parts.append("%d locales" % int(b.get("cnt", 0)))
	if not _selection_local.is_empty():
		parts.append("Local %s" % _selection_local)
	return " - ".join(parts)


func get_context_snapshot() -> Dictionary:
	return {
		"project_id": _project_id,
		"title": get_project_title(),
		"barrio_key": _selection_barrio,
		"local_id": _selection_local,
		"focused_item_id": String(_session.focused_item_id) if _session != null else "",
		"context_text": get_context_text(),
	}


func get_all_panels() -> Array:
	return _panels.values()


func select_barrio_from_text(text: String) -> String:
	if not _loaded or text.strip_edges().is_empty():
		return ""
	var folded: String = DataScript.fold_text(text)
	var best_key: String = ""
	var best_len: int = 0
	for b_v in DataScript.barrios_array(_data):
		if not (b_v is Dictionary):
			continue
		var b: Dictionary = b_v as Dictionary
		for cand in [String(b.get("n", "")), String(b.get("lbl", "")), String(b.get("k", ""))]:
			var cf: String = DataScript.fold_text(cand)
			if cf.length() >= 4 and folded.contains(cf) and cf.length() > best_len:
				best_len = cf.length()
				best_key = String(b.get("k", ""))
	if best_key.is_empty():
		return ""
	select_barrio(best_key, "text")
	return best_key


func _sync_content_selection() -> void:
	var context_text: String = get_context_text()
	for iid_v in _content_by_item.keys():
		var content_v: Variant = _content_by_item[iid_v]
		if content_v is Control and is_instance_valid(content_v):
			var content: Control = content_v as Control
			if content.has_method("set_selected_barrio"):
				content.call("set_selected_barrio", _selection_barrio)
			if content.has_method("set_selected_local"):
				content.call("set_selected_local", _selection_local)
	for iid_v in _web_panels.keys():
		var panel_v: Variant = _web_panels[iid_v]
		if panel_v is Node3D and is_instance_valid(panel_v) and (panel_v as Node3D).has_method("set_project_context"):
			(panel_v as Node3D).call("set_project_context", context_text)
		_send_web_state(String(iid_v))


func _send_web_state(item_id: String) -> void:
	var panel_v: Variant = _web_panels.get(item_id, null)
	if not (panel_v is Node3D) or not is_instance_valid(panel_v):
		return
	var panel: Node3D = panel_v as Node3D
	if not panel.has_method("eval_js"):
		return
	# Never inject JS into external cross-origin pages (WhatsApp/Zonaprop).
	# Native context strip handles those; local HTML apps use these hooks.
	if panel.has_method("get_current_mode") and String(panel.call("get_current_mode")) != "html":
		return
	panel.call("eval_js", "window.setSelectedBarrio && window.setSelectedBarrio(%s);" % JSON.stringify(_selection_barrio))
	var item_v: Variant = _items_by_id.get(item_id, null)
	if item_v is Dictionary:
		var item_d: Dictionary = item_v as Dictionary
		if String(item_d.get("shape", "")) == "circle":
			panel.call("eval_js", "document.body.classList.add('pure-circle');")
		var data: Dictionary = _item_data(item_d)
		if data.has("messages"):
			var msgs_v: Variant = data.get("messages", [])
			var msgs: Array = msgs_v if msgs_v is Array else []
			panel.call("eval_js", "window.spatialSetMessages && window.spatialSetMessages(%s);" % JSON.stringify(msgs))
	if panel.has_method("is_detail_expanded"):
		panel.call("eval_js", "window.setDwellExpanded && window.setDwellExpanded(%s, false);" % ("true" if bool(panel.call("is_detail_expanded")) else "false"))


func _on_web_event(event: Dictionary, item_id: String) -> void:
	var etype: String = String(event.get("type", "")).strip_edges().to_lower()
	match etype:
		"web_ready":
			_send_web_state(item_id)
		"detail_toggled":
			var dp_v: Variant = _web_panels.get(item_id, null)
			if dp_v is Node3D and is_instance_valid(dp_v) and (dp_v as Node3D).has_method("set_detail_expanded"):
				(dp_v as Node3D).call("set_detail_expanded", bool(event.get("expanded", false)), "page")
		"barrio_selected", "select_barrio":
			var key: String = String(event.get("key", event.get("barrio_key", ""))).strip_edges()
			if not key.is_empty():
				select_barrio(key, "web")
		"local_selected":
			_on_panel_local_selected(String(event.get("local_id", "")))
		"chat_message":
			_append_chat_message(item_id, String(event.get("role", "me")), String(event.get("text", "")))
		"focus_item":
			focus_item(String(event.get("item_id", "")))


func _on_web_bookmark_toggled(pinned: bool, item_id: String) -> void:
	if not _loaded:
		return
	var item_v: Variant = _items_by_id.get(item_id, null)
	if not (item_v is Dictionary):
		return
	var item: Dictionary = item_v as Dictionary
	var data: Dictionary = _item_data(item)
	data["bookmarked"] = pinned
	var panel_v: Variant = _web_panels.get(item_id, null)
	if pinned and panel_v is Node3D and is_instance_valid(panel_v) and (panel_v as Node3D).has_method("get_current_url"):
		data["bookmark_url"] = String((panel_v as Node3D).call("get_current_url"))
	item["data"] = data
	mark_dirty()


func _sync_idea_barrio() -> void:
	if _idea_map == null or not is_instance_valid(_idea_map) or not _idea_map.has_method("set_barrio_selection"):
		return
	var b: Dictionary = DataScript.find_barrio(_data, _selection_barrio)
	_idea_map.call("set_barrio_selection", _selection_barrio, b)


func _on_panel_barrio_selected(key: String) -> void:
	select_barrio(key, "panel")


func _on_chat_message_added(role: String, text: String, item_id: String) -> void:
	_append_chat_message(item_id, role, text)


func _append_chat_message(item_id: String, role: String, text: String) -> void:
	if not _loaded:
		return
	var item_v: Variant = _items_by_id.get(item_id, null)
	if not (item_v is Dictionary):
		return
	var item: Dictionary = item_v as Dictionary
	var data_v: Variant = item.get("data", {})
	var data: Dictionary = {}
	if data_v is Dictionary:
		data = data_v as Dictionary
	var msgs_v: Variant = data.get("messages", [])
	var msgs: Array = []
	if msgs_v is Array:
		msgs = msgs_v as Array
	msgs.append({"role": role, "text": text})
	data["messages"] = msgs
	item["data"] = data
	mark_dirty()


func _on_panel_local_selected(local_id: String) -> void:
	if not _loaded or local_id.strip_edges().is_empty():
		return
	var clean: String = local_id.strip_edges()
	if clean == _selection_local:
		return
	var prev_local: String = _selection_local
	_apply_selection_local(clean, "panel")
	if not _suppress_history:
		_record_selection_history("local", prev_local, clean, "panel")


func _apply_selection_local(local_id: String, source: String) -> void:
	_selection_local = local_id.strip_edges()
	var sel_v: Variant = _project.get("selection", {})
	var sel: Dictionary = {}
	if sel_v is Dictionary:
		sel = sel_v as Dictionary
	sel["local_id"] = _selection_local
	_project["selection"] = sel
	if _session != null:
		_session.set_selection(_selection_barrio, _selection_local, source)
	_sync_content_selection()
	mark_dirty()
	local_selection_changed.emit(_selection_local, source)
	context_changed.emit(get_context_snapshot())
	if _ws != null and _ws.has_method("_status"):
		var label: String = "Local: %s" % _selection_local
		if _selection_local == "cdp-3756":
			label = "Local: Ciudad de la Paz 3756 · $1.9M/mes · Website/Chat vinculados"
		_ws.call("_status", label)


func _on_listing_url_requested(url: String, title: String) -> void:
	if url.strip_edges().is_empty() or _ws == null:
		return
	var rt: Variant = _ws.call("get_agent_runtime") if _ws.has_method("get_agent_runtime") else null
	if rt != null and rt.has_method("open_real_browser"):
		rt.call("open_real_browser", url, title if not title.is_empty() else "Website", "", "project")
	elif _ws.has_method("open_web_url"):
		_ws.call("open_web_url", url, title)


func _load_project_texture(rel_path: String) -> Texture2D:
	if _photo_cache.has(rel_path):
		var cached: Variant = _photo_cache[rel_path]
		if cached is Texture2D:
			return cached as Texture2D
		return null
	if _store == null or _project_id.is_empty():
		return null
	var bytes: PackedByteArray = _store.read_asset_bytes(_project_id, rel_path)
	if bytes.is_empty():
		_photo_cache[rel_path] = null
		return null
	var img := Image.new()
	var lower: String = rel_path.to_lower()
	var err: Error = ERR_UNAVAILABLE
	# Detect by magic bytes / extension: `.photo` assets are raw JPEG blobs
	# shipped verbatim so Godot's importer does not turn them into .ctex.
	if bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.size() >= 8 and bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47:
		err = img.load_png_from_buffer(bytes)
	elif bytes.size() >= 12 and bytes[0] == 0x52 and bytes[1] == 0x49 and bytes[2] == 0x46 and bytes[3] == 0x46 and bytes[8] == 0x57 and bytes[9] == 0x45 and bytes[10] == 0x42 and bytes[11] == 0x50:
		err = img.load_webp_from_buffer(bytes)
	elif lower.ends_with(".jpg") or lower.ends_with(".jpeg"):
		err = img.load_jpg_from_buffer(bytes)
	elif lower.ends_with(".png"):
		err = img.load_png_from_buffer(bytes)
	elif lower.ends_with(".webp"):
		err = img.load_webp_from_buffer(bytes)
	if err != OK:
		_photo_cache[rel_path] = null
		return null
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_photo_cache[rel_path] = tex
	return tex


func _on_panel_layout_changed() -> void:
	if not _loaded:
		return
	sync_layout_from_scene()
	mark_dirty()


func _on_panel_placement_changed(_state: String, _meta: Dictionary, _item_id: String) -> void:
	_on_panel_layout_changed()


func _on_panel_close_requested(item_id: String) -> void:
	if not _loaded:
		return
	var panel_v: Variant = _panels.get(item_id, null)
	if panel_v is Node3D and is_instance_valid(panel_v):
		(panel_v as Node3D).visible = false
	var item_v: Variant = _items_by_id.get(item_id, null)
	if item_v is Dictionary:
		(item_v as Dictionary)["open"] = false
	sync_organizer_shelf()
	mark_dirty()
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Superficie cerrada: %s (reabrir desde Idea Map o Spotlight)" % item_id)


func focus_item(item_id: String, record_history: bool = false) -> Dictionary:
	if not _loaded:
		return {"ok": false, "error": "no_project_open"}
	var clean: String = item_id.strip_edges()
	if clean == "orbe" or clean == "orb":
		_pulse_orb()
		_set_project_focus("orbe", "focus")
		item_focused.emit("orbe")
		return {"ok": true, "item_id": "orbe", "type": "orb", "brought_to_front": false}
	if clean == "idea_map":
		if _idea_map != null and is_instance_valid(_idea_map):
			_idea_map.visible = true
			_set_project_focus("idea_map", "focus")
			item_focused.emit("idea_map")
			return {"ok": true, "item_id": "idea_map", "type": "idea_map", "brought_to_front": false}
		return {"ok": false, "error": "idea_map_missing"}
	if _stowed_meta.has(clean):
		var unstow_res: Dictionary = unstow_surface(clean, Vector3.INF, "hand")
		if bool(unstow_res.get("ok", false)):
			var after_focus: Dictionary = focus_item(clean, false)
			after_focus["unstowed"] = true
			return after_focus
	var panel_v: Variant = _panels.get(clean, null)
	if not (panel_v is Node3D) or not is_instance_valid(panel_v):
		sync_organizer_shelf()
		return {"ok": false, "error": "item_not_found", "item_id": clean}
	var panel: Node3D = panel_v as Node3D
	var item_v: Variant = _items_by_id.get(clean, null)
	var was_visible: bool = panel.visible
	var was_open: bool = bool((item_v as Dictionary).get("open", true)) if item_v is Dictionary else true
	var prev_focus: String = String(_session.focused_item_id) if _session != null else ""
	var prev_pos: Vector3 = panel.position
	var prev_rot: Vector3 = panel.rotation
	panel.visible = true
	if item_v is Dictionary and not was_open:
		(item_v as Dictionary)["open"] = true
		mark_dirty()
	var moved: bool = _ensure_item_in_comfort(clean, panel)
	sync_organizer_shelf()
	_set_project_focus(clean, "focus")
	item_focused.emit(clean)
	if record_history and (prev_focus != clean or moved or not was_visible or not was_open):
		_record_focus_history(clean, prev_focus, was_visible, was_open, prev_pos, prev_rot)
	if _ws != null and _ws.has_method("_status"):
		var item_title: String = String((item_v as Dictionary).get("title", clean)) if item_v is Dictionary else clean
		_ws.call("_status", "Enfocado: %s%s" % [item_title, " (traído al frente)" if moved else ""])
	return {
		"ok": true,
		"item_id": clean,
		"title": String((item_v as Dictionary).get("title", clean)) if item_v is Dictionary else clean,
		"visible": panel.visible,
		"brought_to_front": moved,
	}


func _record_focus_history(
	item_id: String,
	prev_focus: String,
	was_visible: bool,
	was_open: bool,
	prev_pos: Vector3,
	prev_rot: Vector3
) -> void:
	if _ws == null or not _ws.has_method("get_agent_runtime"):
		return
	var rt: Variant = _ws.call("get_agent_runtime")
	if rt == null or not rt.has_method("record_action"):
		return
	var panel_v: Variant = _panels.get(item_id, null)
	if not (panel_v is Node3D) or not is_instance_valid(panel_v):
		return
	var panel: Node3D = panel_v as Node3D
	var new_pos: Vector3 = panel.position
	var new_rot: Vector3 = panel.rotation
	var title: String = String((_items_by_id.get(item_id, {}) as Dictionary).get("title", item_id)) if _items_by_id.get(item_id, null) is Dictionary else item_id
	var undo_cb := func() -> void:
		if not is_inside_tree():
			return
		_suppress_history = true
		var p_v: Variant = _panels.get(item_id, null)
		if p_v is Node3D and is_instance_valid(p_v):
			var p: Node3D = p_v as Node3D
			p.position = prev_pos
			p.rotation = prev_rot
			p.visible = was_visible
			var it_v: Variant = _items_by_id.get(item_id, null)
			if it_v is Dictionary:
				(it_v as Dictionary)["open"] = was_open
			sync_organizer_shelf()
		_set_project_focus(prev_focus, "undo")
		mark_dirty()
		_suppress_history = false
	var redo_cb := func() -> void:
		if not is_inside_tree():
			return
		_suppress_history = true
		var p_v: Variant = _panels.get(item_id, null)
		if p_v is Node3D and is_instance_valid(p_v):
			var p: Node3D = p_v as Node3D
			p.position = new_pos
			p.rotation = new_rot
			p.visible = true
			var it_v: Variant = _items_by_id.get(item_id, null)
			if it_v is Dictionary:
				(it_v as Dictionary)["open"] = true
			sync_organizer_shelf()
		_set_project_focus(item_id, "redo")
		mark_dirty()
		_suppress_history = false
	rt.call("record_action", "hand", "Enfocar: %s" % title, undo_cb, redo_cb, {"focus_item": item_id, "before": prev_focus, "after": item_id})


## Brings a panel into the comfortable field of view when it was left far off
## axis, without touching panels the user already placed comfortably.
func _ensure_item_in_comfort(_item_id: String, panel: Node3D) -> bool:
	if panel == null or not is_instance_valid(panel) or not is_inside_tree():
		return false
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam == null or not is_instance_valid(cam):
		return false
	var cam_pos: Vector3 = cam.global_position
	var center: Vector3 = panel.global_position
	var to_panel: Vector3 = center - cam_pos
	var flat: Vector3 = Vector3(to_panel.x, 0.0, to_panel.z)
	var flat_dist: float = flat.length()
	if flat_dist < 0.05:
		return false
	var fwd: Vector3 = -cam.global_basis.z
	var fwd_flat: Vector3 = Vector3(fwd.x, 0.0, fwd.z)
	if fwd_flat.length_squared() < 0.0001:
		fwd_flat = Vector3(0.0, 0.0, -1.0)
	fwd_flat = fwd_flat.normalized()
	var h_angle: float = rad_to_deg(absf(fwd_flat.angle_to(flat / flat_dist)))
	var v_angle: float = rad_to_deg(atan2(absf(to_panel.y), flat_dist))
	var in_front: bool = to_panel.dot(-cam.global_basis.z) > 0.0
	var dist: float = to_panel.length()
	if in_front and h_angle <= 35.0 and v_angle <= 22.0 and dist >= 0.65 and dist <= 2.40:
		return false
	var place_dist: float = clampf(dist, 1.15, 1.45)
	var target: Vector3 = cam_pos + fwd_flat * place_dist + Vector3(0.0, -0.05, 0.0)
	panel.global_position = target
	var yaw: float = atan2(cam_pos.x - target.x, cam_pos.z - target.z)
	panel.global_rotation = Vector3(panel.rotation.x, yaw, panel.rotation.z)
	mark_dirty()
	return true


func _set_project_focus(item_id: String, source: String) -> void:
	var clean: String = item_id.strip_edges()
	if _session != null:
		_session.set_focus(clean, source)
	if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("set_highlighted_target"):
		var target: String = "" if (clean == "orbe" or clean == "idea_map") else clean
		_idea_map.call("set_highlighted_target", target)
	_update_tethers()
	context_changed.emit(get_context_snapshot())


func _on_project_panel_clicked(active_panel: Node3D, iid: String) -> void:
	if not _loaded:
		return
	_set_project_focus(iid, "click")
	item_focused.emit(iid)
	if _ws != null and _ws.has_method("_on_panel_focused"):
		_ws.call("_on_panel_focused", active_panel)


func _on_project_panel_focused(_active_panel: Node3D, iid: String) -> void:
	if not _loaded:
		return
	if _session != null:
		_session.set_hovered_item(iid)
	if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("set_highlighted_target"):
		_idea_map.call("set_highlighted_target", iid)
	_update_tethers()


func _pulse_orb() -> void:
	if _ws == null:
		return
	var orb: Variant = _ws.get("_orb")
	if orb is Node3D and is_instance_valid(orb) and _ws.has_method("_status"):
		_ws.call("_status", "Orbe: proyecto %s · %s" % [get_project_title(), String(_project.get("subtitle", ""))])


func _sync_idea_session_state() -> void:
	if _session == null or _idea_map == null or not is_instance_valid(_idea_map):
		return
	var hovered: String = String(_idea_map.call("get_hovered_source_id")) if _idea_map.has_method("get_hovered_source_id") else ""
	var locked: String = String(_idea_map.call("get_locked_source_id")) if _idea_map.has_method("get_locked_source_id") else ""
	var targets: Array = []
	if not locked.is_empty() and _idea_map.has_method("get_node_targets"):
		var tv: Variant = _idea_map.call("get_node_targets", locked)
		if tv is Array:
			targets = tv as Array
	_session.set_idea_state(hovered, locked, targets)


func _on_idea_hover_changed(_node_id: String) -> void:
	_sync_idea_session_state()
	_update_tethers()


func _on_idea_lock_changed(node_id: String) -> void:
	_sync_idea_session_state()
	_update_tethers()
	if node_id.is_empty() or _idea_map == null or not is_instance_valid(_idea_map):
		return
	if not _idea_map.has_method("get_node_targets"):
		return
	var targets_v: Variant = _idea_map.call("get_node_targets", node_id)
	if not (targets_v is Array):
		return
	var targets: Array = targets_v as Array
	for t_v in targets:
		focus_item(String(t_v), false)
	if _idea_map != null and is_instance_valid(_idea_map) and _idea_map.has_method("set_highlighted_target"):
		_idea_map.call("set_highlighted_target", "")
	context_changed.emit(get_context_snapshot())
	if _ws != null and _ws.has_method("_status") and not targets.is_empty():
		_ws.call("_status", "Idea Map · %s -> %d superficie(s)" % [node_id, targets.size()])


func sync_layout_from_scene() -> void:
	for iid_v in _panels.keys():
		var panel_v: Variant = _panels[iid_v]
		var item_v: Variant = _items_by_id.get(iid_v, null)
		if not (panel_v is Node3D) or not is_instance_valid(panel_v) or not (item_v is Dictionary):
			continue
		var panel: Node3D = panel_v as Node3D
		var item: Dictionary = item_v as Dictionary
		item["transform"] = {
			"pos": DataScript.array_from_vec3(panel.position),
			"rot": DataScript.array_from_vec3(panel.rotation_degrees),
			"scale": DataScript.array_from_vec3(panel.scale),
		}
		if panel.has_method("is_horizontal_flat"):
			item["flat"] = bool(panel.call("is_horizontal_flat"))
	# Persist only project items as stowed in gallery_tabs.data.stowed. External
	# scene nodes (browser, volumes, notes) are ephemeral and don't survive a
	# restart, so they stay in memory only.
	var gitem_v: Variant = _items_by_id.get("gallery_tabs", null)
	if gitem_v is Dictionary:
		var gitem: Dictionary = gitem_v as Dictionary
		var gdata: Dictionary = _item_data(gitem)
		var stowed_arr: Array = []
		for key_v in _stowed_meta.keys():
			var skey: String = String(key_v)
			if not _items_by_id.has(skey):
				continue
			if _is_shelf_excluded_id(skey):
				continue
			var smeta: Dictionary = _stowed_meta[skey] as Dictionary
			stowed_arr.append({
				"id": skey,
				"title": String(smeta.get("title", skey)),
				"kind": String(smeta.get("kind", "")),
				"badge": String(smeta.get("badge", "")),
				"summary": String(smeta.get("summary", "")),
				"saved_pos": DataScript.array_from_vec3(_meta_vec3(smeta.get("saved_pos", null), Vector3.ZERO)),
				"saved_rot": DataScript.array_from_vec3(_meta_vec3(smeta.get("saved_rot", null), Vector3.ZERO)),
				"saved_scale": DataScript.array_from_vec3(_meta_vec3(smeta.get("saved_scale", null), Vector3.ONE)),
				"saved_flat": bool(smeta.get("saved_flat", false)),
			})
		gdata["stowed"] = stowed_arr
		gitem["data"] = gdata


# --- Idea Map tethers -------------------------------------------------------

func get_tether_anchor(item_id: String) -> Dictionary:
	var clean: String = item_id.strip_edges()
	if clean == "orbe" or clean == "orb":
		var orb: Variant = _ws.get("_orb") if _ws != null else null
		if orb is Node3D and is_instance_valid(orb):
			return {"ok": true, "position": (orb as Node3D).global_position}
		return {"ok": false}
	if clean == "idea_map":
		if _idea_map != null and is_instance_valid(_idea_map):
			return {"ok": true, "position": _idea_map.global_position}
		return {"ok": false}
	var panel_v: Variant = _panels.get(clean, null)
	if panel_v is Node3D and is_instance_valid(panel_v):
		var panel: Node3D = panel_v as Node3D
		if not panel.is_visible_in_tree():
			return {"ok": false}
		var size_v: Variant = panel.get("panel_size")
		var ps: Vector2 = size_v if size_v is Vector2 else Vector2(0.5, 0.4)
		var local_anchor := Vector3(0.0, ps.y * 0.5 + 0.02, 0.03)
		return {"ok": true, "position": panel.global_transform * local_anchor}
	return {"ok": false}


func _update_tethers() -> void:
	if _tether_layer == null or not is_instance_valid(_tether_layer) or not _tether_layer.has_method("show_tethers"):
		return
	if _idea_map == null or not is_instance_valid(_idea_map) or not _idea_map.is_visible_in_tree():
		_tether_layer.call("clear_tethers")
		return
	var node_id: String = String(_idea_map.call("get_active_tether_node"))
	if node_id.is_empty():
		_tether_layer.call("clear_tethers")
		return
	var from_v: Variant = _idea_map.call("get_node_world_position", node_id)
	var from_world: Vector3 = from_v if from_v is Vector3 else _idea_map.global_position
	var targets_v: Variant = _idea_map.call("get_node_targets", node_id)
	var target_points: Array = []
	if targets_v is Array:
		for t_v in (targets_v as Array):
			var anchor: Dictionary = get_tether_anchor(String(t_v))
			if bool(anchor.get("ok", false)):
				var p_v: Variant = anchor.get("position", null)
				if p_v is Vector3:
					target_points.append(p_v)
	_tether_layer.call("show_tethers", from_world, target_points)


# --- Introspection / MCP / Spotlight ---------------------------------------

func get_state_summary() -> Dictionary:
	var b: Dictionary = DataScript.find_barrio(_data, _selection_barrio)
	var sel_info: Dictionary = {"barrio_key": _selection_barrio}
	if not b.is_empty():
		var alt: Dictionary = DataScript.model_for_barrio(_data, b)
		sel_info["barrio_name"] = String(b.get("n", _selection_barrio))
		sel_info["score"] = int(b.get("sn", 0))
		sel_info["rent"] = String(b.get("alq", ""))
		sel_info["locales"] = int(b.get("cnt", 0))
		sel_info["alt_model"] = String(alt.get("short", ""))
		sel_info["alt_score"] = int(b.get("alt_sc", 0))
	var item_list: Array = []
	for iid_v in _items_by_id.keys():
		var item: Dictionary = _items_by_id[iid_v] as Dictionary
		var panel_v: Variant = _panels.get(iid_v, null)
		var is_open: bool = true
		if panel_v is Node3D and is_instance_valid(panel_v):
			is_open = (panel_v as Node3D).visible
		elif String(item.get("type", "")) == "orb":
			is_open = true
		item_list.append({
			"id": String(iid_v),
			"type": String(item.get("type", "")),
			"title": String(item.get("title", iid_v)),
			"open": is_open,
			"stowed": bool(item.get("stowed", false)),
		})
	var stowed_ids: Array = []
	for sk_v in _stowed_meta.keys():
		stowed_ids.append(String(sk_v))
	if _gallery != null and is_instance_valid(_gallery) and _gallery.has_method("get_stowed_ids"):
		var gs_v: Variant = _gallery.call("get_stowed_ids")
		if gs_v is Array:
			for sg_v in (gs_v as Array):
				var sgid: String = String(sg_v)
				if not stowed_ids.has(sgid):
					stowed_ids.append(sgid)
	var pins_list: Array = []
	if _project.get("pins", null) is Array:
		for p_v in (_project["pins"] as Array):
			if p_v is Dictionary:
				pins_list.append((p_v as Dictionary).duplicate(true))
	var map_state: Dictionary = {}
	if _idea_map != null and is_instance_valid(_idea_map):
		if _idea_map.has_method("get_hovered_node"):
			map_state["hovered_node"] = String(_idea_map.call("get_hovered_node"))
		if _idea_map.has_method("get_locked_node"):
			map_state["locked_node"] = String(_idea_map.call("get_locked_node"))
	return {
		"project_id": _project_id,
		"title": get_project_title(),
		"subtitle": String(_project.get("subtitle", "")),
		"selection": sel_info,
		"items": item_list,
		"stowed_ids": stowed_ids,
		"pins": pins_list,
		"stats": DataScript.stats(_data),
		"idea_map": map_state,
	}


func get_spotlight_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _loaded:
		return out
	out.append({
		"id": "project:%s" % _project_id,
		"title": get_project_title(),
		"subtitle": String(_project.get("subtitle", "")),
		"group": "apps",
		"action_kind": "project_open",
		"payload": {"project_id": _project_id},
		"keywords": "proyecto project caba locales 48 barrios cantina all day",
		"badge": "PROYECTO",
		"hint": "Abrir",
	})
	for iid_v in _items_by_id.keys():
		var iid: String = String(iid_v)
		var item: Dictionary = _items_by_id[iid] as Dictionary
		var itype: String = String(item.get("type", ""))
		if itype == "orb":
			continue
		out.append({
			"id": "project_item:%s:%s" % [_project_id, iid],
			"title": String(item.get("title", iid)),
			"subtitle": "Proyecto CABA Locales · %s" % itype,
			"group": "windows",
			"action_kind": "project_focus_item",
			"payload": {"project_id": _project_id, "item_id": iid},
			"keywords": "proyecto item %s %s %s" % [iid, itype, String(item.get("title", ""))],
			"badge": "PROYECTO",
			"hint": "Enfocar",
		})
	var ranked: Array = DataScript.sort_barrios_by_score(_data)
	var added: int = 0
	for b_v in ranked:
		if added >= 5:
			break
		if not (b_v is Dictionary):
			continue
		var b: Dictionary = b_v as Dictionary
		var key: String = String(b.get("k", ""))
		if key.is_empty():
			continue
		added += 1
		out.append({
			"id": "project_barrio:%s:%s" % [_project_id, key],
			"title": "Barrio · %s" % String(b.get("n", key)),
			"subtitle": "%d/100 · %d locales · alquiler %s" % [int(b.get("sn", 0)), int(b.get("cnt", 0)), String(b.get("alq", ""))],
			"group": "actions",
			"action_kind": "project_select_barrio",
			"payload": {"project_id": _project_id, "barrio_key": key},
			"keywords": "barrio %s %s proyecto caba score" % [String(b.get("n", key)), String(b.get("lbl", ""))],
			"badge": "BARRIO",
			"hint": "Seleccionar",
		})
	return out

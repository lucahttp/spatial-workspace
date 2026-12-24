class_name SpatialXrTestHarness
extends Node
## In-app XR Operator & Testing Harness for PICO 4 Ultra + Desktop Vulkan.
##
## Exposes deterministic scene inspection, telemetry, offscreen mono screenshot
## capture (bypassing PICO FLAG_SECURE & stereo eyebuffers), and debug-gated
## synthetic bare-hand/controller injection over the existing :4130/ws/godot
## MCP bridge.

const READ_ONLY_TOOLS := ["xr_test_capture", "xr_test_scene_dump", "xr_test_telemetry", "xr_test_hand_diagnostics"]
const INPUT_TOOLS := [
	"xr_test_set_hand_pose",
	"xr_test_move_window",
	"xr_test_close_window",
	"xr_test_click_hand_menu",
	"xr_test_clear_overrides",
	"xr_test_mesh",
	"xr_test_set_system_gesture",
]

var _ws: Node = null
var _runtime: Node = null
var _capture_vp: SubViewport = null
var _capture_cam: Camera3D = null
var _capture_in_progress: bool = false


func setup(workspace: Node, agent_runtime: Node) -> void:
	_ws = workspace
	_runtime = agent_runtime


static func handles_tool(tool_name: String) -> bool:
	return READ_ONLY_TOOLS.has(tool_name) or INPUT_TOOLS.has(tool_name)


static func is_read_only(tool_name: String) -> bool:
	return READ_ONLY_TOOLS.has(tool_name)


func _input_allowed() -> bool:
	if OS.is_debug_build():
		return true
	if _ws != null and _ws.has_meta("enable_xr_test_harness"):
		return bool(_ws.get_meta("enable_xr_test_harness"))
	return OS.get_environment("SPATIAL_ENABLE_XR_TEST_HARNESS") == "1"


func handle_tool(tool_name: String, args: Dictionary = {}) -> Dictionary:
	if not handles_tool(tool_name):
		return {"ok": false, "error": "unknown_xr_test_tool", "tool": tool_name}
	if INPUT_TOOLS.has(tool_name) and not _input_allowed():
		return {"ok": false, "error": "test_input_disabled_in_release"}

	match tool_name:
		"xr_test_capture":
			return await _capture_screenshot(args)
		"xr_test_scene_dump":
			return _scene_dump()
		"xr_test_telemetry":
			return _telemetry()
		"xr_test_set_hand_pose":
			return _set_hand_pose(args)
		"xr_test_move_window":
			return await _move_window(args)
		"xr_test_close_window":
			return await _close_window(args)
		"xr_test_click_hand_menu":
			return await _click_hand_menu(args)
		"xr_test_clear_overrides":
			return _clear_overrides()
		"xr_test_hand_diagnostics":
			return _hand_diagnostics()
		"xr_test_mesh":
			return _mesh_action(args)
		"xr_test_set_system_gesture":
			return _set_system_gesture(args)
		_:
			return {"ok": false, "error": "unhandled_tool", "tool": tool_name}


func _xr_manager() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("xr_manager")


func _ensure_capture_rig(width: int, height: int) -> void:
	if _capture_vp == null or not is_instance_valid(_capture_vp):
		_capture_vp = SubViewport.new()
		_capture_vp.name = "XrTestCaptureViewport"
		_capture_vp.own_world_3d = false
		_capture_vp.transparent_bg = false
		_capture_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_capture_vp)
	_capture_vp.size = Vector2i(width, height)
	# Reused rig: never keep a stale UPDATE_ONCE/UPDATE_ALWAYS active outside a capture.
	if not _capture_in_progress and _capture_vp.render_target_update_mode != SubViewport.UPDATE_DISABLED:
		_capture_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _capture_cam == null or not is_instance_valid(_capture_cam):
		_capture_cam = Camera3D.new()
		_capture_cam.name = "XrTestCaptureCamera"
		_capture_cam.near = 0.05
		_capture_cam.far = 200.0
		_capture_vp.add_child(_capture_cam)


func _disable_capture_viewport() -> void:
	_capture_in_progress = false
	if _capture_vp != null and is_instance_valid(_capture_vp):
		_capture_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _capture_screenshot(args: Dictionary) -> Dictionary:
	var width: int = clampi(int(args.get("width", 960)), 160, 1920)
	var height: int = clampi(int(args.get("height", 540)), 90, 1080)
	var main_vp := get_viewport()
	if main_vp == null:
		return {"ok": false, "error": "no_viewport"}
	var has_custom_cam: bool = args.has("pos") or args.has("look_at")
	var img: Image = null
	var source := "godot_main_viewport"

	# Fast path: non-XR Desktop viewport with no custom camera override reads directly.
	if (not main_vp.use_xr) and (not has_custom_cam):
		await get_tree().process_frame
		var main_tex := main_vp.get_texture()
		if main_tex != null:
			img = main_tex.get_image()
			if img != null and not img.is_empty():
				if img.get_width() != width or img.get_height() != height:
					img.resize(width, height, Image.INTERPOLATE_BILINEAR)

	# Offscreen SubViewport path: OpenXR, custom pos/look_at, or empty main image.
	if img == null or img.is_empty():
		source = "godot_subviewport"
		var active_cam := main_vp.get_camera_3d()
		_ensure_capture_rig(width, height)
		if active_cam != null:
			_capture_cam.global_transform = active_cam.global_transform
			_capture_cam.fov = active_cam.fov
		else:
			_capture_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.45, 0.4))
			_capture_cam.fov = 65.0
		var pos_v: Variant = args.get("pos", null)
		if pos_v is Array and (pos_v as Array).size() >= 3:
			var pa := pos_v as Array
			_capture_cam.global_position = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		var look_v: Variant = args.get("look_at", null)
		if look_v is Array and (look_v as Array).size() >= 3:
			var la := look_v as Array
			var target := Vector3(float(la[0]), float(la[1]), float(la[2]))
			if target.distance_squared_to(_capture_cam.global_position) > 0.001:
				_capture_cam.look_at(target, Vector3.UP)
		if args.has("fov"):
			_capture_cam.fov = clampf(float(args["fov"]), 25.0, 120.0)
		_capture_cam.make_current()
		_capture_in_progress = true
		_capture_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var tex := _capture_vp.get_texture()
		var captured: Image = tex.get_image() if tex != null else null
		_disable_capture_viewport()
		if tex == null:
			return {"ok": false, "error": "no_capture_texture"}
		img = captured

	if img == null or img.is_empty():
		return {"ok": false, "error": "empty_capture_image"}
	var png_bytes: PackedByteArray = img.save_png_to_buffer()
	if png_bytes.is_empty():
		return {"ok": false, "error": "png_encode_failed"}
	print("XR_TEST_CAPTURE: %dx%d %d bytes source=%s" % [img.get_width(), img.get_height(), png_bytes.size(), source])
	return {
		"ok": true,
		"width": img.get_width(),
		"height": img.get_height(),
		"bytes": png_bytes.size(),
		"png_base64": Marshalls.raw_to_base64(png_bytes),
		"source": source,
	}


func _vec3_arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _scene_dump() -> Dictionary:
	var windows: Array = []
	var seen_ids := {}
	if _runtime != null and _runtime.has_method("get_managed_windows"):
		var managed: Array = _runtime.call("get_managed_windows")
		for w_v in managed:
			if not (w_v is Node3D) or not is_instance_valid(w_v):
				continue
			var w := w_v as Node3D
			seen_ids[w.get_instance_id()] = true
			windows.append(_describe_spatial_node(w, "managed_window"))
	if _ws != null:
		var reg: Variant = _ws.get("_scene_registry")
		if reg != null and reg.has_method("list_objects"):
			var objs: Array = reg.call("list_objects")
			for entry_v in objs:
				if not (entry_v is Dictionary):
					continue
				var ed := entry_v as Dictionary
				var node_v: Variant = ed.get("node", null)
				if not (node_v is Node3D) or not is_instance_valid(node_v):
					continue
				var n := node_v as Node3D
				if seen_ids.has(n.get_instance_id()):
					continue
				seen_ids[n.get_instance_id()] = true
				var desc := _describe_spatial_node(n, String(ed.get("kind", "object")))
				desc["id"] = String(ed.get("id", desc["name"]))
				desc["title"] = String(ed.get("title", desc["name"]))
				windows.append(desc)

	var left_menu := _find_hand_menu("HandPalmMenu3D")
	var right_menu := _find_hand_menu("HandGaugeMenu3D")
	var orb: Node3D = _ws.get("_orb") as Node3D if _ws != null and _ws.get("_orb") is Node3D else null
	var project_info := {}
	if _ws != null and _ws.has_method("get_project_state"):
		var ps: Variant = _ws.call("get_project_state")
		if ps is Dictionary:
			project_info = ps as Dictionary

	var xr := _xr_manager()
	var sys_active := false
	var sys_paused := false
	var palm_menus_active := [false, false]
	if xr != null:
		if xr.has_method("is_system_gesture_active"):
			sys_active = bool(xr.call("is_system_gesture_active"))
		if xr.has_method("is_app_interaction_paused_by_system_gesture"):
			sys_paused = bool(xr.call("is_app_interaction_paused_by_system_gesture"))
		if xr.has_method("get") and xr.has_method("has"):
			var hpm: Variant = xr.get("_hand_palm_menu_active")
			if hpm is Array and hpm.size() >= 2:
				palm_menus_active = [bool(hpm[0]), bool(hpm[1])]

	return {
		"ok": true,
		"windows": windows,
		"hand_menus": {
			"left_open": bool(left_menu.call("is_menu_open")) if left_menu != null and left_menu.has_method("is_menu_open") else false,
			"right_open": bool(right_menu.call("is_menu_open")) if right_menu != null and right_menu.has_method("is_menu_open") else false,
			"right_pinned": bool(right_menu.call("is_pinned")) if right_menu != null and right_menu.has_method("is_pinned") else false,
		},
		"orb": {
			"present": orb != null and is_instance_valid(orb),
			"visible": orb.visible if orb != null and is_instance_valid(orb) else false,
			"position": _vec3_arr(orb.global_position) if orb != null and is_instance_valid(orb) else [],
			"state": int(orb.get("state")) if orb != null and is_instance_valid(orb) else -1,
		},
		"system_gesture": {
			"active": sys_active,
			"paused": sys_paused,
			"palm_menus_active": palm_menus_active,
		},
		"project": project_info,
	}


func _describe_spatial_node(n: Node3D, kind: String) -> Dictionary:
	var gb_pos := []
	var gb := _find_grab_bar_area(n)
	if gb != null:
		gb_pos = _vec3_arr(gb.global_position)
	var dwell_state := "rest"
	var detail_expanded := false
	if n.has_method("get_dwell_state"):
		dwell_state = String(n.call("get_dwell_state"))
	if n.has_method("is_detail_expanded"):
		detail_expanded = bool(n.call("is_detail_expanded"))
	else:
		var cc := n.find_child("ContextChrome", true, false)
		if cc != null:
			if cc.has_method("get_dwell_state"):
				dwell_state = String(cc.call("get_dwell_state"))
			if cc.has_method("is_detail_expanded"):
				detail_expanded = bool(cc.call("is_detail_expanded"))
	var info := {
		"name": String(n.name),
		"kind": kind,
		"visible": n.is_visible_in_tree() if n.is_inside_tree() else n.visible,
		"position": _vec3_arr(n.global_position),
		"scale": _vec3_arr(n.scale),
		"has_grab_bar": gb != null,
		"grab_bar_position": gb_pos,
		"grab_bar_layer": gb.collision_layer if gb != null else 0,
		"dragging": bool(n.call("is_dragging")) if n.has_method("is_dragging") else (bool(n.call("is_window_dragging")) if n.has_method("is_window_dragging") else false),
		"dwell_state": dwell_state,
		"detail_expanded": detail_expanded,
	}
	if n.has_method("get_browser_diagnostics"):
		info["browser"] = n.call("get_browser_diagnostics")
	if n.has_method("get_shelf_state"):
		info["organizer_shelf"] = n.call("get_shelf_state")
	return info


func _find_grab_bar_area(n: Node3D) -> Area3D:
	var found := n.find_child("GrabBarCollider", true, false)
	if found is Area3D:
		return found as Area3D
	return null


func _find_hand_menu(node_name: String) -> Node3D:
	if not is_inside_tree():
		return null
	var node := get_tree().root.find_child(node_name, true, false)
	return node as Node3D


func _telemetry() -> Dictionary:
	var xr := _xr_manager()
	var hands := []
	if xr != null:
		for h: int in [0, 1]:
			var po: Variant = xr.call("get_pinch_owner", h) if xr.has_method("get_pinch_owner") else null
			var go: Variant = xr.call("get_grip_owner", h) if xr.has_method("get_grip_owner") else null
			var origin: Vector3 = xr.call("get_aim_origin", h) as Vector3 if xr.has_method("get_aim_origin") else Vector3.ZERO
			var dir: Vector3 = xr.call("get_aim_direction", h) as Vector3 if xr.has_method("get_aim_direction") else Vector3.ZERO
			var entry := {
				"hand": h,
				"side": "left" if h == 0 else "right",
				"bare_hand": bool(xr.call("is_using_bare_hand", h)) if xr.has_method("is_using_bare_hand") else false,
				"controller": bool(xr.call("is_physical_controller_active", h)) if xr.has_method("is_physical_controller_active") else false,
				"tracking_valid": bool(xr.call("is_hand_tracking_valid", h)) if xr.has_method("is_hand_tracking_valid") else false,
				"tracking_grace": bool(xr.call("is_hand_tracking_grace_active", h)) if xr.has_method("is_hand_tracking_grace_active") else false,
				"has_valid_aim": bool(xr.call("has_valid_aim", h)) if xr.has_method("has_valid_aim") else false,
				"pointer_armed": bool(xr.call("is_hand_pointer_armed", h)) if xr.has_method("is_hand_pointer_armed") else false,
				"aim_origin": _vec3_arr(origin),
				"aim_direction": _vec3_arr(dir),
				"rest_zone": bool(xr.call("is_hand_in_rest_zone", h)) if xr.has_method("is_hand_in_rest_zone") else false,
				"occluded": bool(xr.call("is_hand_occluded_by_other", h)) if xr.has_method("is_hand_occluded_by_other") else false,
				"pose": String(xr.call("get_hand_pose_name", h)) if xr.has_method("get_hand_pose_name") else "idle",
				"pre_pinch": float(xr.call("get_hand_pre_pinch_factor", h)) if xr.has_method("get_hand_pre_pinch_factor") else 0.0,
				"pinch_strength": float(xr.call("get_hand_pinch_strength", h)) if xr.has_method("get_hand_pinch_strength") else 0.0,
				"interaction_kind": String(xr.call("get_interaction_kind_name", h)) if xr.has_method("get_interaction_kind_name") else "unknown",
				"pinch_owner": String(po.name) if po is Node else "",
				"grip_owner": String(go.name) if go is Node else "",
			}
			hands.append(entry)
	var build_id := ""
	if _ws != null:
		if _ws.has_method("get_build_id"):
			build_id = String(_ws.call("get_build_id"))
		elif _ws.get("BUILD_ID") != null:
			build_id = String(_ws.get("BUILD_ID"))
	var sys_active := false
	var sys_paused := false
	if xr != null:
		if xr.has_method("is_system_gesture_active"):
			sys_active = bool(xr.call("is_system_gesture_active"))
		if xr.has_method("is_app_interaction_paused_by_system_gesture"):
			sys_paused = bool(xr.call("is_app_interaction_paused_by_system_gesture"))
	return {
		"ok": true,
		"fps": Engine.get_frames_per_second(),
		"build_id": build_id,
		"runtime": int(xr.get("runtime")) if (xr != null and xr.has_meta("runtime")) else -1,
		"hands": hands,
		"mesh": _mesh_status(),
		"perf": _perf_snapshot(),
		"system_gesture": {
			"active": sys_active,
			"paused": sys_paused,
		},
	}


func _perf_snapshot() -> Dictionary:
	var mon := Performance
	var subviewports_total := 0
	var subviewports_active := 0
	var subviewports_always := 0
	var subviewports_disabled := 0
	var subviewport_pixels := 0
	var subviewport_once_pixels := 0
	var subviewport_always_pixels := 0
	var capture_viewport_active := false
	var active_subviewports: Array = []
	var visible_panels := 0
	if is_inside_tree():
		for node in get_tree().root.find_children("*", "SubViewport", true, false):
			if node == null or not is_instance_valid(node):
				continue
			var sv := node as SubViewport
			if sv == null:
				continue
			subviewports_total += 1
			var mode := sv.render_target_update_mode
			var px: int = sv.size.x * sv.size.y
			var is_capture_vp: bool = _capture_vp != null and is_instance_valid(_capture_vp) and sv == _capture_vp
			if is_capture_vp and mode != SubViewport.UPDATE_DISABLED:
				capture_viewport_active = true
			if mode == SubViewport.UPDATE_ALWAYS:
				subviewports_always += 1
				subviewport_always_pixels += px
			elif mode == SubViewport.UPDATE_ONCE:
				subviewport_once_pixels += px
			elif mode == SubViewport.UPDATE_DISABLED:
				subviewports_disabled += 1
			# The capture viewport only counts as active while a capture is actually running.
			var counts_active: bool = mode != SubViewport.UPDATE_DISABLED and (not is_capture_vp or _capture_in_progress)
			if counts_active:
				subviewports_active += 1
				subviewport_pixels += px
				if active_subviewports.size() < 24:
					active_subviewports.append({
						"name": String(sv.name),
						"path": String(sv.get_path()),
						"size": [sv.size.x, sv.size.y],
						"msaa": int(sv.msaa_2d),
						"mode": int(mode),
					})
		var visible_panel_ids := {}
		for panel in get_tree().get_nodes_in_group("spatial_panel"):
			if panel == null or not is_instance_valid(panel):
				continue
			if panel is Node3D and (panel as Node3D).is_visible_in_tree():
				visible_panel_ids[panel.get_instance_id()] = true
		for node in get_tree().root.find_children("*", "Node3D", true, false):
			if node == null or not is_instance_valid(node):
				continue
			if node.has_meta("project_item") and (node as Node3D).is_visible_in_tree():
				visible_panel_ids[node.get_instance_id()] = true
		visible_panels = visible_panel_ids.size()
	return {
		"fps": Engine.get_frames_per_second(),
		"process_ms": snappedf(float(mon.get_monitor(mon.TIME_PROCESS)) * 1000.0, 0.01),
		"physics_ms": snappedf(float(mon.get_monitor(mon.TIME_PHYSICS_PROCESS)) * 1000.0, 0.01),
		"navigation_ms": snappedf(float(mon.get_monitor(mon.TIME_NAVIGATION_PROCESS)) * 1000.0, 0.01),
		"objects_in_frame": int(mon.get_monitor(mon.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"primitives_in_frame": int(mon.get_monitor(mon.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"draw_calls_in_frame": int(mon.get_monitor(mon.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"node_count": int(mon.get_monitor(mon.OBJECT_NODE_COUNT)),
		"orphan_node_count": int(mon.get_monitor(mon.OBJECT_ORPHAN_NODE_COUNT)),
		"resource_count": int(mon.get_monitor(mon.OBJECT_RESOURCE_COUNT)),
		"video_mem_mb": snappedf(float(mon.get_monitor(mon.RENDER_VIDEO_MEM_USED)) / 1048576.0, 0.01),
		"texture_mem_mb": snappedf(float(mon.get_monitor(mon.RENDER_TEXTURE_MEM_USED)) / 1048576.0, 0.01),
		"buffer_mem_mb": snappedf(float(mon.get_monitor(mon.RENDER_BUFFER_MEM_USED)) / 1048576.0, 0.01),
		"static_mem_mb": snappedf(float(mon.get_monitor(mon.MEMORY_STATIC)) / 1048576.0, 0.01),
		"visible_panels": visible_panels,
		"subviewports_total": subviewports_total,
		"subviewports_active": subviewports_active,
		"subviewports_always": subviewports_always,
		"subviewports_disabled": subviewports_disabled,
		"subviewport_pixels": subviewport_pixels,
		"subviewport_once_pixels": subviewport_once_pixels,
		"subviewport_always_pixels": subviewport_always_pixels,
		"capture_viewport_active": capture_viewport_active,
		"active_subviewports": active_subviewports,
	}


func _spatial_environment() -> Node3D:
	if not is_inside_tree():
		return null
	var env := get_tree().get_first_node_in_group("spatial_environment") as Node3D
	if env == null and _ws != null and _ws.has_method("_get_spatial_environment"):
		var v: Variant = _ws.call("_get_spatial_environment")
		if v is Node3D:
			env = v as Node3D
	return env


func _mesh_manager() -> Node3D:
	var env := _spatial_environment()
	if env == null:
		return null
	if env.has_method("get_pico_mesh_manager"):
		var v: Variant = env.call("get_pico_mesh_manager")
		if v is Node3D and is_instance_valid(v as Node3D):
			return v as Node3D
	return null


func _mesh_status() -> Dictionary:
	var env := _spatial_environment()
	var mgr := _mesh_manager()
	if mgr == null:
		return {"available": false, "environment": env != null}
	var stats: Dictionary = mgr.call("get_stats") if mgr.has_method("get_stats") else {}
	var scan_diag: Dictionary = {}
	if env != null and env.has_method("get_scan_diagnostics"):
		var v: Variant = env.call("get_scan_diagnostics")
		if v is Dictionary:
			scan_diag = v as Dictionary
	return {
		"available": true,
		"environment": env != null,
		"demo_mode": bool(mgr.call("is_demo_mode")) if mgr.has_method("is_demo_mode") else false,
		"supported": bool(mgr.call("is_supported")) if mgr.has_method("is_supported") else false,
		"active_blocks": int(stats.get("active_blocks", 0)),
		"triangles": int(stats.get("triangles", 0)),
		"mesh_active": bool(stats.get("mesh_active", false)),
		"scan_state": String(stats.get("scan_state", "unknown")),
		"coverage": float(stats.get("coverage_ratio", 0.0)),
		"visual_mode": int(stats.get("visual_mode", -1)),
		"visual_mode_name": String(stats.get("visual_mode_name", "")),
		"lod": int(stats.get("lod", -1)),
		"provider_state": int(stats.get("provider_state", -1)),
		"snapshot_restored": bool(stats.get("snapshot_restored", false)),
		"has_saved_snapshot": bool(stats.get("has_saved_snapshot", false)),
		"quick_scan_pending": bool(stats.get("quick_scan_pending", false)),
		"scan_timer_remaining": float(stats.get("scan_timer_remaining", 0.0)),
		"extension_present": bool(stats.get("extension_present", false)),
		"last_error": String((stats.get("extension", {}) as Dictionary).get("last_error", "")) if stats.get("extension", null) is Dictionary else "",
		"last_room_capture": stats.get("last_room_capture", {}),
		"planes": int(scan_diag.get("planes", 0)),
		"surfaces": int(scan_diag.get("semantic_surfaces", 0)),
		"stats": stats,
	}


func _hand_diagnostics() -> Dictionary:
	var xr := _xr_manager()
	if xr == null:
		return {"ok": false, "error": "xr_manager_unavailable"}
	var per_hand: Array = []
	for h: int in [0, 1]:
		if xr.has_method("get_hand_tracking_diagnostics"):
			per_hand.append(xr.call("get_hand_tracking_diagnostics", h))
	var out := _telemetry()
	out["ok"] = true
	out["diagnostics"] = per_hand
	return out


func _mesh_action(args: Dictionary) -> Dictionary:
	var mgr := _mesh_manager()
	if mgr == null:
		return {"ok": false, "error": "spatial_mesh_manager_unavailable", "mesh": _mesh_status()}
	var action := String(args.get("action", "status")).strip_edges().to_lower()
	var allowed := ["status", "start", "start_scan", "freeze", "clear", "set_mode", "mode", "set_lod", "lod", "save_snapshot", "load_snapshot", "clear_snapshot", "room_capture", "clear_room_data"]
	if not allowed.has(action):
		return {"ok": false, "error": "unknown_mesh_action", "action": action, "allowed": allowed}
	match action:
		"status":
			pass
		"start", "start_scan":
			var duration := float(args.get("duration_sec", args.get("duration", 10.0)))
			if mgr.has_method("start_quick_scan"):
				mgr.call("start_quick_scan", duration)
			else:
				return {"ok": false, "error": "start_quick_scan_unavailable"}
		"freeze":
			if mgr.has_method("freeze_scanning"):
				mgr.call("freeze_scanning")
		"clear":
			if mgr.has_method("clear_meshes"):
				mgr.call("clear_meshes")
			if bool(args.get("delete_snapshot", false)) and mgr.has_method("clear_saved_snapshot"):
				mgr.call("clear_saved_snapshot")
		"set_mode", "mode":
			var mode_v: Variant = args.get("mode", 3)
			var mode_id := 3
			if mode_v is String:
				var mode_names := {
					"occlusion": 0, "occlusion_only": 0, "ocluir": 0,
					"semantic": 1, "semantic_debug": 1, "semantico": 1,
					"reskin": 2, "crystal": 2, "neon": 2,
					"wireframe": 3, "alambre": 3,
					"collision_only": 4, "collision": 4, "solo_colision": 4,
				}
				mode_id = int(mode_names.get(mode_v.strip_edges().to_lower(), -1))
				if mode_id < 0:
					return {"ok": false, "error": "unknown_visual_mode", "mode": mode_v}
			else:
				mode_id = clampi(int(mode_v), 0, 4)
			if mgr.has_method("set_visual_mode"):
				mgr.call("set_visual_mode", mode_id)
		"set_lod", "lod":
			var lod_id := clampi(int(args.get("lod", 0)), 0, 2)
			if mgr.has_method("set_lod"):
				mgr.call("set_lod", lod_id)
		"save_snapshot":
			var path := String(args.get("path", ""))
			var saved := bool(mgr.call("save_mesh_snapshot", path)) if mgr.has_method("save_mesh_snapshot") else false
			return {"ok": saved, "error": "" if saved else "snapshot_save_failed", "mesh": _mesh_status()}
		"load_snapshot":
			var lpath := String(args.get("path", ""))
			var loaded := bool(mgr.call("load_mesh_snapshot", lpath)) if mgr.has_method("load_mesh_snapshot") else false
			return {"ok": loaded, "error": "" if loaded else "snapshot_load_failed", "mesh": _mesh_status()}
		"clear_snapshot":
			var cpath := String(args.get("path", ""))
			var removed := bool(mgr.call("clear_saved_snapshot", cpath)) if mgr.has_method("clear_saved_snapshot") else false
			return {"ok": true, "removed": removed, "mesh": _mesh_status()}
		"room_capture":
			var env := _spatial_environment()
			if env != null and env.has_method("trigger_room_capture"):
				var accepted := bool(env.call("trigger_room_capture"))
				return {"ok": accepted, "accepted": accepted, "mesh": _mesh_status()}
			return {"ok": false, "error": "room_capture_unavailable", "mesh": _mesh_status()}
		"clear_room_data":
			var env2 := _spatial_environment()
			if env2 != null and env2.has_method("clear_saved_room_data"):
				env2.call("clear_saved_room_data")
			return {"ok": true, "mesh": _mesh_status()}
	var st := _mesh_status()
	var ok := true
	if action == "start" or action == "start_scan":
		var supported_or_demo: bool = bool(st.get("supported", false)) or bool(st.get("demo_mode", false))
		ok = supported_or_demo and String(st.get("scan_state", "")) != "degraded"
	return {"ok": ok, "action": action, "mesh": st}


func _close_window(args: Dictionary) -> Dictionary:
	var target := String(args.get("target", "")).strip_edges()
	var hand: int = clampi(int(args.get("hand", 1)), 0, 1)
	var node := _resolve_target_node(target)
	if node == null:
		return {"ok": false, "error": "target_not_found", "target": target}
	var xr := _xr_manager()
	if xr == null or not xr.has_method("set_test_override"):
		return {"ok": false, "error": "xr_manager_unavailable"}
	var close_area := node.find_child("CloseOrbCollider", true, false) as Node3D
	if close_area == null:
		return {"ok": false, "error": "no_close_orb_collider", "target": String(node.name)}
	var close_pos: Vector3 = close_area.global_position
	var front: Vector3 = node.global_basis.z.normalized()
	if front.length_squared() < 0.5:
		front = Vector3.BACK
	var aim_origin: Vector3 = close_pos + front * 0.55
	var aim_dir: Vector3 = (close_pos - aim_origin).normalized()
	var was_visible: bool = node.visible
	await get_tree().process_frame
	xr.call("set_test_override", hand, {
		"active": true, "mode": "bare_hand", "has_valid_aim": true, "pointer_armed": true,
		"aim_origin": aim_origin, "aim_direction": aim_dir, "grab_point": close_pos, "pinch": false, "grip": false,
	})
	await get_tree().process_frame
	xr.call("set_test_override", hand, {
		"active": true, "mode": "bare_hand", "has_valid_aim": true, "pointer_armed": true,
		"aim_origin": aim_origin, "aim_direction": aim_dir, "grab_point": close_pos, "pinch": true, "grip": false,
	})
	for _i in range(4):
		await get_tree().process_frame
	xr.call("set_test_override", hand, {
		"active": true, "mode": "bare_hand", "has_valid_aim": true, "pointer_armed": true,
		"aim_origin": aim_origin, "aim_direction": aim_dir, "grab_point": close_pos, "pinch": false, "grip": false,
	})
	await get_tree().process_frame
	xr.call("clear_test_overrides")
	await get_tree().process_frame
	var closed: bool = (not is_instance_valid(node)) or not node.visible or (was_visible and not node.visible)
	return {
		"ok": closed,
		"target": target,
		"was_visible": was_visible,
		"closed": closed,
		"closed_or_hidden": (not is_instance_valid(node)) or not node.visible,
	}


func _to_vec3(v: Variant, fallback: Vector3) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		var a := v as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


func _set_hand_pose(args: Dictionary) -> Dictionary:
	var xr := _xr_manager()
	if xr == null or not xr.has_method("set_test_override"):
		return {"ok": false, "error": "xr_manager_unavailable"}
	var hand: int = clampi(int(args.get("hand", 1)), 0, 1)
	var cfg := {
		"active": bool(args.get("active", true)),
		"mode": String(args.get("mode", "bare_hand")),
		"has_valid_aim": bool(args.get("has_valid_aim", true)),
		"pointer_armed": bool(args.get("pointer_armed", true)),
		"pinch": bool(args.get("pinch", false)),
		"grip": bool(args.get("grip", false)),
	}
	if args.has("aim_origin"):
		cfg["aim_origin"] = _to_vec3(args["aim_origin"], Vector3.ZERO)
	if args.has("aim_direction"):
		cfg["aim_direction"] = _to_vec3(args["aim_direction"], Vector3.FORWARD)
	if args.has("grab_point"):
		cfg["grab_point"] = _to_vec3(args["grab_point"], Vector3.ZERO)
	if args.has("index_tip"):
		cfg["index_tip"] = _to_vec3(args["index_tip"], Vector3.ZERO)
	xr.call("set_test_override", hand, cfg)
	return {"ok": true, "hand": hand, "override": cfg}


func _set_system_gesture(args: Dictionary) -> Dictionary:
	if not args.has("active"):
		return {"ok": false, "error": "missing_active"}
	var xr := _xr_manager()
	if xr == null:
		return {"ok": false, "error": "xr_manager_unavailable"}
	if not xr.has_method("set_system_gesture_active"):
		return {"ok": false, "error": "system_gesture_unsupported"}
	var active: bool = bool(args["active"])
	xr.call("set_system_gesture_active", active)
	var paused: bool = false
	if xr.has_method("is_app_interaction_paused_by_system_gesture"):
		paused = bool(xr.call("is_app_interaction_paused_by_system_gesture"))
	var sys_active: bool = false
	if xr.has_method("is_system_gesture_active"):
		sys_active = bool(xr.call("is_system_gesture_active"))
	return {"ok": true, "active": active, "paused": paused, "system_gesture_active": sys_active}


func _resolve_target_node(target: String) -> Node3D:
	if is_inside_tree():
		var found := get_tree().root.find_child(target, true, false)
		if found is Node3D and is_instance_valid(found):
			return found as Node3D
	if _ws != null:
		var reg: Variant = _ws.get("_scene_registry")
		if reg != null and reg.has_method("get_object"):
			var obj_v: Variant = reg.call("get_object", target)
			if obj_v is Node3D and is_instance_valid(obj_v):
				return obj_v as Node3D
	if _runtime != null:
		var et: Variant = _runtime.call("get_element_table")
		if et != null and et.has_method("resolve_target"):
			var r: Dictionary = et.call("resolve_target", target)
			if bool(r.get("ok", false)):
				var n: Variant = et.call("get_node_for_id", String(r.get("id", "")))
				if n is Node3D and is_instance_valid(n):
					return n as Node3D
	return null


func _move_window(args: Dictionary) -> Dictionary:
	var target := String(args.get("target", "")).strip_edges()
	var delta_v := _to_vec3(args.get("delta", [0.15, 0.05, 0.0]), Vector3(0.15, 0.05, 0.0))
	var hand: int = clampi(int(args.get("hand", 1)), 0, 1)
	var node := _resolve_target_node(target)
	if node == null:
		return {"ok": false, "error": "target_not_found", "target": target}
	var xr := _xr_manager()
	if xr == null or not xr.has_method("set_test_override"):
		return {"ok": false, "error": "xr_manager_unavailable"}
	var gb := _find_grab_bar_area(node)
	if gb == null:
		return {"ok": false, "error": "no_grab_bar_collider", "target": String(node.name)}
	var before_pos: Vector3 = node.global_position
	var gb_pos: Vector3 = gb.global_position
	var aim_origin: Vector3 = gb_pos + Vector3(0.0, 0.0, 0.55)
	var aim_dir: Vector3 = (gb_pos - aim_origin).normalized()
	xr.call("set_test_override", hand, {
		"active": true, "mode": "bare_hand", "has_valid_aim": true, "pointer_armed": true,
		"aim_origin": aim_origin, "aim_direction": aim_dir, "grab_point": gb_pos, "pinch": false, "grip": false,
	})
	await get_tree().process_frame
	xr.call("set_test_override", hand, {
		"active": true, "mode": "bare_hand", "has_valid_aim": true, "pointer_armed": true,
		"aim_origin": aim_origin, "aim_direction": aim_dir, "grab_point": gb_pos, "pinch": true, "grip": false,
	})
	for _i in range(4):
		await get_tree().process_frame
	for step in range(1, 9):
		var t := float(step) / 8.0
		var moved_pt := gb_pos + delta_v * t
		var moved_dir := (moved_pt - aim_origin).normalized()
		xr.call("set_test_override", hand, {
			"active": true, "mode": "bare_hand", "has_valid_aim": true, "pointer_armed": true,
			"aim_origin": aim_origin, "aim_direction": moved_dir, "grab_point": moved_pt, "pinch": true, "grip": false,
		})
		await get_tree().process_frame
	xr.call("set_test_override", hand, {
		"active": true, "mode": "bare_hand", "has_valid_aim": true, "pointer_armed": true,
		"aim_origin": aim_origin, "aim_direction": (gb_pos + delta_v - aim_origin).normalized(),
		"grab_point": gb_pos + delta_v, "pinch": false, "grip": false,
	})
	await get_tree().process_frame
	xr.call("clear_test_overrides")
	var after_pos: Vector3 = node.global_position
	var moved_m: float = before_pos.distance_to(after_pos)
	return {
		"ok": moved_m >= 0.02,
		"target": String(node.name),
		"before_pos": _vec3_arr(before_pos),
		"after_pos": _vec3_arr(after_pos),
		"moved_m": snappedf(moved_m, 0.001),
	}


func _click_hand_menu(args: Dictionary) -> Dictionary:
	var side := String(args.get("hand", "right")).strip_edges().to_lower()
	var action := String(args.get("action", "")).strip_edges().to_lower()
	var menu_name := "HandPalmMenu3D" if side == "left" else "HandGaugeMenu3D"
	var menu := _find_hand_menu(menu_name)
	if menu == null:
		return {"ok": false, "error": "hand_menu_not_found", "menu": menu_name}
	var anchor := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.35, -0.50))
	menu.call("set_menu_open", true, anchor)
	await get_tree().process_frame
	await get_tree().process_frame
	var btn: Button = null
	if side == "left" and menu.has_method("get_action_button"):
		btn = menu.call("get_action_button", action) as Button
	elif side != "left":
		match action:
			"apps", "menu":
				btn = menu.get("_menu_btn") as Button
			"spotlight":
				btn = menu.get("_spotlight_btn") as Button
			"sensor", "sensors", "sensor_lab", "lab":
				btn = menu.call("get_sensor_lab_button") as Button
			"undo":
				btn = menu.get("_undo_btn") as Button
			"redo":
				btn = menu.get("_redo_btn") as Button
			"pin":
				btn = menu.get("_pin_btn") as Button
			"close":
				btn = menu.get("_close_btn") as Button
	if btn == null:
		return {"ok": false, "error": "action_button_not_found", "side": side, "action": action}
	var center_px: Vector2 = btn.get_global_rect().get_center()
	var poke_hand: int = 1 if side == "left" else 0
	if menu.has_method("_trigger_poke_at_pixel"):
		if side == "left":
			menu.call("_trigger_poke_at_pixel", center_px)
		else:
			menu.call("_trigger_poke_at_pixel", center_px, poke_hand)
	await get_tree().process_frame
	return {
		"ok": true,
		"side": side,
		"action": action,
		"button_text": btn.text,
		"center_px": [snappedf(center_px.x, 0.1), snappedf(center_px.y, 0.1)],
	}


func _clear_overrides() -> Dictionary:
	var xr := _xr_manager()
	if xr != null:
		if xr.has_method("clear_test_overrides"):
			xr.call("clear_test_overrides")
		if xr.has_method("set_system_gesture_active"):
			xr.call("set_system_gesture_active", false)
	return {"ok": true}

extends SceneTree
## Headless regression test for SpatialVisibilityCuller (frustum-group culling).
##
## Covers:
##   - in-frustum target stays active; off-frustum target waits for hysteresis
##     then suspends its SubViewport (without hiding the node/colliders);
##   - returning into view resumes rendering;
##   - hover/drag exempt targets stay live;
##   - debug overlay geometry is built and toggles cleanly;
##   - SpatialOrganizerShelf3D (Bandeja) also culls/resumes its viewport.

const CullerScript := preload("res://scripts/workspace/spatial_visibility_culler.gd")
const SpatialPanel3DScript := preload("res://scripts/ui/spatial_panel_3d.gd")
const OrganizerShelfScript := preload("res://scripts/workspace/spatial_organizer_shelf_3d.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[VISIBILITY CULLING FAIL] ", msg)


func _assert_mode(viewport: SubViewport, expected: SubViewport.UpdateMode, msg: String) -> void:
	_checks += 1
	if viewport == null:
		_failures.append("%s (viewport is null)" % msg)
		printerr("[VISIBILITY CULLING FAIL] ", msg, " (viewport is null)")
		return
	if int(viewport.render_target_update_mode) != int(expected):
		_failures.append("%s (got %d, expected %d)" % [msg, int(viewport.render_target_update_mode), int(expected)])
		printerr("[VISIBILITY CULLING FAIL] ", _failures[-1])


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	await _test_frustum_culling_panel()
	await _test_shelf_culling()
	if _failures.is_empty():
		print("PERFORMANCE_VISIBILITY_CULLING_TEST_OK (%d checks)" % _checks)
		quit(0)
	else:
		printerr("PERFORMANCE_VISIBILITY_CULLING_TEST_FAILED: %d/%d checks" % [_failures.size(), _checks])
		for failure in _failures:
			printerr("  - ", failure)
		quit(1)


func _make_camera() -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.current = true
	root.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3.UP)
	return cam


func _make_panel() -> Node3D:
	var panel := SpatialPanel3DScript.new() as Node3D
	var viewport := SubViewport.new()
	viewport.name = "PanelViewport"
	viewport.size = Vector2i(320, 200)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	panel.add_child(viewport)
	root.add_child(panel)
	panel.add_to_group("spatial_cull_target")
	panel.position = Vector3(0.0, 0.0, -1.5)
	return panel


func _test_frustum_culling_panel() -> void:
	_assert(CullerScript.REFRESH_INTERVAL_SEC >= 0.08 and CullerScript.REFRESH_INTERVAL_SEC <= 0.25, "culler refresh cadence stays light (~8 Hz)")
	_assert(CullerScript.CULL_EXIT_HOLD_SEC >= 0.2, "culler keeps hysteresis before suspending")

	var cam := _make_camera()
	await process_frame
	var panel := _make_panel()
	await process_frame
	var vp := panel.get_node_or_null("PanelViewport") as SubViewport
	var culler := CullerScript.new() as Node3D
	culler.set_process(false)
	root.add_child(culler)
	await process_frame

	# 1. In-frustum target stays active.
	culler.call("update_culling", cam, 0.12)
	await process_frame
	_assert(not bool(panel.call("is_culling_suspended")), "panel in camera frustum is not suspended")
	_assert(not vp == null and vp.render_target_update_mode != SubViewport.UPDATE_DISABLED, "in-frustum panel viewport stays enabled")
	var snap: Dictionary = culler.call("get_state_snapshot")
	_assert(int(snap.get("active_count", 0)) == 1 and int(snap.get("culled_count", 0)) == 0, "culler reports one active target in view")

	# 2. Looking away requires hysteresis before suspending.
	cam.look_at_from_position(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3.UP)
	await process_frame
	culler.call("update_culling", cam, 0.12)
	_assert(not bool(panel.call("is_culling_suspended")), "panel is not suspended before hysteresis expires")
	culler.call("update_culling", cam, 0.12)
	_assert(not bool(panel.call("is_culling_suspended")), "panel still warm at 0.24 s off-screen")
	culler.call("update_culling", cam, 0.12)
	_assert(bool(panel.call("is_culling_suspended")), "panel suspends after 0.36 s off-screen")
	_assert(panel.visible, "culling never hides the panel node")
	_assert_mode(vp, SubViewport.UPDATE_DISABLED, "culled panel disables its SubViewport")
	snap = culler.call("get_state_snapshot")
	_assert(int(snap.get("culled_count", 0)) == 1, "culler reports one paused target")

	# 3. Returning into view resumes immediately.
	cam.look_at_from_position(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3.UP)
	await process_frame
	culler.call("update_culling", cam, 0.12)
	_assert(not bool(panel.call("is_culling_suspended")), "panel resumes when it re-enters the frustum")
	_assert(vp != null and vp.render_target_update_mode != SubViewport.UPDATE_DISABLED, "resumed panel viewport is re-enabled")
	snap = culler.call("get_state_snapshot")
	_assert(int(snap.get("active_count", 0)) == 1, "culler reports target active again")

	# 4. Dragging exempts a panel from culling.
	cam.look_at_from_position(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3.UP)
	panel.set("_dragging", true)
	await process_frame
	for i in range(4):
		culler.call("update_culling", cam, 0.12)
	_assert(not bool(panel.call("is_culling_suspended")), "dragged panel stays exempt from culling")
	panel.set("_dragging", false)
	for i in range(4):
		culler.call("update_culling", cam, 0.12)
	_assert(bool(panel.call("is_culling_suspended")), "panel culls again after drag ends")

	# 5. Debug overlay (Alt-Video-style frustum + bounds wireframe).
	culler.call("set_debug_overlay_enabled", true)
	await process_frame
	culler.call("update_culling", cam, 0.12)
	var dbg_mesh: MeshInstance3D = culler.get("_debug_mesh") as MeshInstance3D
	var dbg_im: ImmediateMesh = culler.get("_debug_im") as ImmediateMesh
	_assert(dbg_mesh != null and dbg_mesh.visible, "debug overlay becomes visible")
	_assert(dbg_im != null and dbg_im.get_surface_count() > 0, "debug overlay emits frustum and target lines")
	_assert(bool(culler.call("is_debug_overlay_enabled")), "debug overlay state reports enabled")
	var toggled: bool = bool(culler.call("toggle_debug_overlay"))
	_assert(not toggled and dbg_mesh != null and not dbg_mesh.visible, "toggle_debug_overlay hides the overlay")

	panel.queue_free()
	cam.queue_free()
	culler.queue_free()
	await process_frame


func _test_shelf_culling() -> void:
	var cam := _make_camera()
	await process_frame
	var shelf := OrganizerShelfScript.new() as Node3D
	root.add_child(shelf)
	shelf.position = Vector3(0.0, 0.0, -1.5)
	shelf.add_to_group("spatial_cull_target")
	await process_frame
	var shelf_vp: SubViewport = shelf.get("_viewport") as SubViewport
	_assert(shelf_vp != null, "shelf has a render SubViewport")
	var culler := CullerScript.new() as Node3D
	culler.set_process(false)
	root.add_child(culler)
	await process_frame

	culler.call("update_culling", cam, 0.12)
	_assert(not bool(shelf.call("is_culling_suspended")), "shelf in view stays active")
	cam.look_at_from_position(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3.UP)
	await process_frame
	for i in range(4):
		culler.call("update_culling", cam, 0.12)
	_assert(bool(shelf.call("is_culling_suspended")), "Bandeja shelf culls when behind the camera")
	_assert_mode(shelf_vp, SubViewport.UPDATE_DISABLED, "culled shelf disables its SubViewport")
	_assert(shelf.visible, "culled shelf keeps logical visibility")

	cam.look_at_from_position(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3.UP)
	await process_frame
	culler.call("update_culling", cam, 0.12)
	_assert(not bool(shelf.call("is_culling_suspended")), "shelf resumes when it re-enters view")
	_assert(shelf_vp != null and shelf_vp.render_target_update_mode != SubViewport.UPDATE_DISABLED, "resumed shelf SubViewport re-enables")

	shelf.queue_free()
	cam.queue_free()
	culler.queue_free()
	await process_frame

extends SceneTree
## Headless WP-B regression test for the SubViewport render policy.
##
## Covers:
##   - SpatialPanel3D: idle is never UPDATE_ALWAYS and re-pulses UPDATE_ONCE
##     after the idle interval; hover/continuous/drag switch to UPDATE_ALWAYS;
##     hidden (own or ancestor) is UPDATE_DISABLED.
##   - ProjectSpotlightDock: hidden is UPDATE_DISABLED, visible idle is not
##     UPDATE_ALWAYS (2 Hz pulse), hover is UPDATE_ALWAYS.
##   - SpatialOrganizerShelf3D (ProjectGalleryTabs): a shelf that is hidden in
##     the tree never keeps its PanelViewport active, hover switches it to
##     UPDATE_ALWAYS.
##   - system_bars: hidden bars disable both Top and Dock viewports.
##
## Run:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##     --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace ^
##     --script res://scenes/dev/performance_viewport_policy_test.gd

const SpatialPanel3DScript := preload("res://scripts/ui/spatial_panel_3d.gd")
const SpotlightDockScript := preload("res://scripts/projects/project_spotlight_dock.gd")
const OrganizerShelfScript := preload("res://scripts/workspace/spatial_organizer_shelf_3d.gd")
const SystemBarsScene := preload("res://scenes/ui/system_bars.tscn")
const SensorLabScript := preload("res://scripts/ui/sensor_lab_panel_3d.gd")
const TranscriptScene := preload("res://scenes/ui/transcript_panel_2d.tscn")
const SpatialLabScene := preload("res://scenes/ui/spatial_lab_panel_2d.tscn")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


## Minimal stand-ins for the workspace/agent runtime so the dock's throttled
## spotlight poll can be tested without a full workspace.
class StubRuntime:
	extends Node
	var _spotlight: Node3D = null

	func get_spotlight() -> Node3D:
		return _spotlight


class StubWorkspace:
	extends Node
	var runtime: Node = null

	func get_agent_runtime() -> Node:
		return runtime


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PERF VIEWPORT FAIL] ", msg)


func _assert_mode(viewport: SubViewport, expected: SubViewport.UpdateMode, msg: String) -> void:
	_checks += 1
	if viewport == null:
		_failures.append("%s (viewport is null)" % msg)
		printerr("[PERF VIEWPORT FAIL] ", msg, " (viewport is null)")
		return
	var actual: int = int(viewport.render_target_update_mode)
	if actual != int(expected):
		_failures.append("%s (got mode %d, expected %d)" % [msg, actual, int(expected)])
		printerr("[PERF VIEWPORT FAIL] ", _failures[-1])


func _assert_not_always(viewport: SubViewport, msg: String) -> void:
	_checks += 1
	if viewport == null:
		_failures.append("%s (viewport is null)" % msg)
		printerr("[PERF VIEWPORT FAIL] ", msg, " (viewport is null)")
		return
	if viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
		_failures.append("%s (stayed UPDATE_ALWAYS)" % msg)
		printerr("[PERF VIEWPORT FAIL] ", _failures[-1])


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	await _test_panel_idle_policy()
	await _test_panel_interaction_policy()
	await _test_panel_hidden_policy()
	await _test_spotlight_dock_policy()
	await _test_shelf_hidden_policy()
	await _test_system_bars_hidden_policy()
	await _test_sensor_lab_continuous_policy()
	await _test_transcript_hidden_policy()
	await _test_spatial_lab_hidden_diagnostics()
	if _failures.is_empty():
		print("PERFORMANCE_VIEWPORT_POLICY_TEST_OK (%d checks)" % _checks)
		quit(0)
	else:
		printerr("PERFORMANCE_VIEWPORT_POLICY_TEST_FAILED: %d/%d checks" % [_failures.size(), _checks])
		for failure in _failures:
			printerr("  - ", failure)
		quit(1)


func _await_frame() -> void:
	await process_frame


# ============================================================
# SpatialPanel3D
# ============================================================

## Standalone panel with a stub PanelViewport child (the default viewport path).
func _make_panel(parent: Node) -> Node3D:
	var panel := SpatialPanel3DScript.new() as Node3D
	var viewport := SubViewport.new()
	viewport.name = "PanelViewport"
	viewport.size = Vector2i(320, 200)
	# Worst case: a panel that inherited UPDATE_ALWAYS from the scene file must
	# be downgraded by the policy.
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	panel.add_child(viewport)
	parent.add_child(panel)
	return panel


func _panel_viewport(panel: Node3D) -> SubViewport:
	return panel.get_node_or_null("PanelViewport") as SubViewport


func _test_panel_idle_policy() -> void:
	_assert(SpatialPanel3DScript.IDLE_VIEWPORT_REFRESH_SEC >= 0.5, "panel idle refresh is at most 2 Hz")
	var panel := _make_panel(root)
	await _await_frame()
	var viewport := _panel_viewport(panel)
	_assert_not_always(viewport, "visible idle SpatialPanel3D is not left in UPDATE_ALWAYS")
	# Simulate the viewport having consumed its last UPDATE_ONCE.
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	panel.call("_refresh_viewport_update_mode", SpatialPanel3DScript.IDLE_VIEWPORT_REFRESH_SEC + 0.01, false)
	_assert_mode(viewport, SubViewport.UPDATE_ONCE, "idle SpatialPanel3D re-pulses UPDATE_ONCE after the idle interval")
	panel.queue_free()
	await _await_frame()


func _test_panel_interaction_policy() -> void:
	var panel := _make_panel(root)
	await _await_frame()
	var viewport := _panel_viewport(panel)

	panel.call("_on_bridge_hover_changed", true)
	_assert_mode(viewport, SubViewport.UPDATE_ALWAYS, "hovered SpatialPanel3D renders UPDATE_ALWAYS")

	panel.call("_on_bridge_hover_changed", false)
	_assert_mode(viewport, SubViewport.UPDATE_ONCE, "unhovered SpatialPanel3D falls back to UPDATE_ONCE")

	panel.call("set_continuous_panel_render", true)
	_assert_mode(viewport, SubViewport.UPDATE_ALWAYS, "continuous-render SpatialPanel3D renders UPDATE_ALWAYS")
	panel.call("set_continuous_panel_render", false)

	# Typing: a focused control inside the panel viewport must keep it live.
	var line_edit := LineEdit.new()
	viewport.add_child(line_edit)
	line_edit.grab_focus()
	await _await_frame()
	_assert_mode(viewport, SubViewport.UPDATE_ALWAYS, "focused text field keeps SpatialPanel3D UPDATE_ALWAYS")
	line_edit.release_focus()
	await _await_frame()

	panel.set("_dragging", true)
	panel.call("_sync_viewport_update_mode")
	_assert_mode(viewport, SubViewport.UPDATE_ALWAYS, "dragged SpatialPanel3D renders UPDATE_ALWAYS")
	panel.set("_dragging", false)
	panel.call("_sync_viewport_update_mode")
	_assert_mode(viewport, SubViewport.UPDATE_ONCE, "released SpatialPanel3D returns to UPDATE_ONCE")

	panel.queue_free()
	await _await_frame()


func _test_panel_hidden_policy() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var panel := _make_panel(holder)
	await _await_frame()
	var viewport := _panel_viewport(panel)

	panel.visible = false
	await _await_frame()
	_assert_mode(viewport, SubViewport.UPDATE_DISABLED, "hidden SpatialPanel3D is UPDATE_DISABLED")

	panel.visible = true
	holder.visible = true
	await _await_frame()
	_assert_not_always(viewport, "re-shown SpatialPanel3D is not UPDATE_ALWAYS")

	holder.visible = false
	await _await_frame()
	_assert_mode(viewport, SubViewport.UPDATE_DISABLED, "SpatialPanel3D under a hidden ancestor is UPDATE_DISABLED")

	# Hidden must win even while hovering.
	panel.call("_on_bridge_hover_changed", true)
	await _await_frame()
	_assert_mode(viewport, SubViewport.UPDATE_DISABLED, "hidden hovered SpatialPanel3D stays UPDATE_DISABLED")

	holder.queue_free()
	await _await_frame()


# ============================================================
# ProjectSpotlightDock
# ============================================================

func _make_dock(parent: Node) -> Node3D:
	var dock := SpotlightDockScript.new() as Node3D
	parent.add_child(dock)
	return dock


func _dock_viewport(dock: Node3D) -> SubViewport:
	return dock.get("_viewport") as SubViewport


func _test_spotlight_dock_policy() -> void:
	_assert(SpotlightDockScript.IDLE_VIEWPORT_REFRESH_SEC >= 0.5, "dock idle refresh is at most 2 Hz")
	var holder := Node3D.new()
	holder.visible = false
	root.add_child(holder)
	var dock := _make_dock(holder)
	await _await_frame()
	var viewport := _dock_viewport(dock)
	_assert_mode(viewport, SubViewport.UPDATE_DISABLED, "hidden ProjectSpotlightDock is UPDATE_DISABLED")

	holder.visible = true
	await _await_frame()
	_assert_not_always(viewport, "visible idle ProjectSpotlightDock is not UPDATE_ALWAYS")

	# Simulate the viewport having consumed its last UPDATE_ONCE.
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	dock.call("_refresh_viewport_update_mode", SpotlightDockScript.IDLE_VIEWPORT_REFRESH_SEC + 0.01)
	_assert_mode(viewport, SubViewport.UPDATE_ONCE, "idle ProjectSpotlightDock re-pulses UPDATE_ONCE after the idle interval")

	dock.call("_on_bridge_hover_changed", true)
	_assert_mode(viewport, SubViewport.UPDATE_ALWAYS, "hovered ProjectSpotlightDock renders UPDATE_ALWAYS")
	dock.call("_on_bridge_hover_changed", false)
	_assert_not_always(viewport, "unhovered ProjectSpotlightDock stops rendering every frame")

	# Throttled spotlight poll: visibility (and collider) only change when the
	# spotlight state really flips.
	var runtime := StubRuntime.new()
	var workspace := StubWorkspace.new()
	workspace.runtime = runtime
	root.add_child(workspace)
	var spot := Node3D.new()
	spot.visible = false
	root.add_child(spot)
	runtime._spotlight = spot
	dock.setup(workspace)
	dock.call("_poll_spotlight", SpotlightDockScript.SPOTLIGHT_POLL_SEC + 0.01)
	_assert(dock.visible, "dock stays visible while the spotlight is closed")
	spot.visible = true
	dock.call("_poll_spotlight", SpotlightDockScript.SPOTLIGHT_POLL_SEC + 0.01)
	_assert(not dock.visible, "dock hides when the spotlight opens")
	_assert_mode(viewport, SubViewport.UPDATE_DISABLED, "dock viewport disabled while the spotlight is open")
	spot.visible = false
	dock.call("_poll_spotlight", SpotlightDockScript.SPOTLIGHT_POLL_SEC + 0.01)
	_assert(dock.visible, "dock returns when the spotlight closes")

	holder.queue_free()
	workspace.queue_free()
	spot.queue_free()
	await _await_frame()
	runtime.free()


# ============================================================
# SpatialOrganizerShelf3D (ProjectGalleryTabs)
# ============================================================

func _test_shelf_hidden_policy() -> void:
	var holder := Node3D.new()
	holder.visible = false
	root.add_child(holder)
	var shelf := OrganizerShelfScript.new() as Node3D
	holder.add_child(shelf)
	await _await_frame()
	var viewport := shelf.get("_viewport") as SubViewport
	_assert_mode(viewport, SubViewport.UPDATE_DISABLED, "hidden shelf/gallery viewport is UPDATE_DISABLED at start")

	holder.visible = true
	await _await_frame()
	_assert_not_always(viewport, "visible idle shelf/gallery viewport is not UPDATE_ALWAYS")

	shelf.call("set_hovered_for_test", true)
	await _await_frame()
	_assert_mode(viewport, SubViewport.UPDATE_ALWAYS, "hovered shelf/gallery viewport renders UPDATE_ALWAYS")

	shelf.call("set_hovered_for_test", false)
	await _await_frame()
	_assert_not_always(viewport, "unhovered shelf/gallery viewport stops rendering every frame")

	holder.visible = false
	await _await_frame()
	_assert_mode(viewport, SubViewport.UPDATE_DISABLED, "shelf/gallery hidden by ancestor -> UPDATE_DISABLED")

	holder.queue_free()
	await _await_frame()


# ============================================================
# system_bars
# ============================================================

func _test_system_bars_hidden_policy() -> void:
	var holder := Node3D.new()
	holder.visible = false
	root.add_child(holder)
	var bars := SystemBarsScene.instantiate() as Node3D
	holder.add_child(bars)
	await _await_frame()
	var top_vp := bars.get_node_or_null("TopBar/TopViewport") as SubViewport
	var dock_vp := bars.get_node_or_null("Dock/DockViewport") as SubViewport
	_assert_mode(top_vp, SubViewport.UPDATE_DISABLED, "hidden system bars disable TopViewport")
	_assert_mode(dock_vp, SubViewport.UPDATE_DISABLED, "hidden system bars disable DockViewport")

	holder.visible = true
	await _await_frame()
	_assert_mode(top_vp, SubViewport.UPDATE_ALWAYS, "visible system bars render TopViewport")
	_assert_mode(dock_vp, SubViewport.UPDATE_ALWAYS, "visible system bars render DockViewport")

	holder.visible = false
	await _await_frame()
	_assert_mode(top_vp, SubViewport.UPDATE_DISABLED, "system bars hide again -> TopViewport disabled")
	_assert_mode(dock_vp, SubViewport.UPDATE_DISABLED, "system bars hide again -> DockViewport disabled")

	holder.queue_free()
	await _await_frame()


# ============================================================
# Perf-B: dynamic panels continuous render / hidden idle work
# ============================================================

func _test_sensor_lab_continuous_policy() -> void:
	var lab := SensorLabScript.new() as Node
	_assert(not bool(lab.call("_panel_requests_continuous_render")), "closed SensorLabPanel3D does not request continuous render")
	lab.set("_panel_open", true)
	lab.set("_selected", "anchors")
	_assert(not bool(lab.call("_panel_requests_continuous_render")), "open SensorLabPanel3D on static anchors tab does not request continuous render")
	var owned_flags: Array[String] = ["_camera_owned", "_stereo_owned", "_depth_owned", "_body_streaming_enabled"]
	for flag in owned_flags:
		lab.set(flag, true)
		_assert(bool(lab.call("_panel_requests_continuous_render")), "open SensorLabPanel3D with %s requests continuous render" % flag)
		lab.set(flag, false)
		_assert(not bool(lab.call("_panel_requests_continuous_render")), "open SensorLabPanel3D returns to idle after %s stops" % flag)
	lab.set("_selected", "pose")
	_assert(bool(lab.call("_panel_requests_continuous_render")), "open SensorLabPanel3D on pose tab requests continuous render")
	lab.set("_selected", "anchors")
	lab.set("_panel_open", false)
	for flag in owned_flags:
		lab.set(flag, true)
		_assert(not bool(lab.call("_panel_requests_continuous_render")), "closed SensorLabPanel3D never requests continuous render with %s" % flag)
		lab.set(flag, false)
	lab.set("_selected", "pose")
	_assert(not bool(lab.call("_panel_requests_continuous_render")), "closed SensorLabPanel3D never requests continuous render on pose tab")
	lab.free()


func _test_transcript_hidden_policy() -> void:
	var holder := Control.new()
	holder.visible = false
	root.add_child(holder)
	var panel := TranscriptScene.instantiate() as Control
	holder.add_child(panel)
	await _await_frame()
	var bars: Array = panel.get("_eq_bars") as Array
	_assert(not bars.is_empty(), "TranscriptPanel builds its equalizer bars")
	if not bars.is_empty():
		var bar := bars[0] as ColorRect
		bar.custom_minimum_size.y = 12.0
		bar.color = Color(0.2, 0.3, 0.4, 0.5)
		panel.set("_is_speaking", true)
		panel.set("_mic_active", true)
		panel.set("_current_mic_volume", 0.9)
		panel.call("_process", 0.25)
		_assert(is_equal_approx(bar.custom_minimum_size.y, 12.0) and bar.color.is_equal_approx(Color(0.2, 0.3, 0.4, 0.5)), "hidden TranscriptPanel skips EQ bar writes")
	_assert(not bool(panel.get("_eq_continuous_active")), "hidden TranscriptPanel leaves _eq_continuous_active false")
	holder.queue_free()
	await _await_frame()


func _test_spatial_lab_hidden_diagnostics() -> void:
	var holder := Control.new()
	holder.visible = false
	root.add_child(holder)
	var panel := SpatialLabScene.instantiate() as Control
	holder.add_child(panel)
	await _await_frame()
	var diag_before: String = String((panel.get("_diag_label") as Label).text)
	panel.call("_refresh_diagnostics")
	var diag_after: String = String((panel.get("_diag_label") as Label).text)
	_assert(diag_after == diag_before, "hidden SpatialLabPanel _refresh_diagnostics returns early without changing label")
	_assert(diag_after != "Sin sesión XR", "hidden SpatialLabPanel does not perform XR diagnostics work")
	holder.queue_free()
	await _await_frame()

extends SceneTree
## Headless test for WP-E performance telemetry (harness perf counters + capture viewport cleanup).
##
## Run:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace --script res://scenes/dev/performance_telemetry_test.gd

const HarnessScript = preload("res://scripts/ai/spatial_xr_test_harness.gd")

const REQUIRED_PERF_KEYS := [
	"fps", "process_ms", "physics_ms", "navigation_ms",
	"objects_in_frame", "primitives_in_frame", "draw_calls_in_frame",
	"node_count", "orphan_node_count", "resource_count",
	"video_mem_mb", "texture_mem_mb", "buffer_mem_mb", "static_mem_mb",
	"visible_panels", "subviewports_total", "subviewports_active",
	"subviewports_always", "subviewports_disabled", "subviewport_pixels",
	"subviewport_once_pixels", "subviewport_always_pixels",
	"capture_viewport_active", "active_subviewports",
]

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0
var _finished: bool = false


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PERFORMANCE_TELEMETRY FAIL] ", msg)


func _initialize() -> void:
	_watchdog()
	call_deferred("_run_checks")


func _watchdog() -> void:
	await create_timer(10.0).timeout
	if not _finished:
		printerr("PERFORMANCE_TELEMETRY_TEST_FAILED: watchdog timeout")
		quit(1)


func _finish() -> void:
	_finished = true
	if _failures.is_empty():
		print("PERFORMANCE_TELEMETRY_TEST_OK: %d checks passed" % _checks)
		quit(0)
	else:
		printerr("PERFORMANCE_TELEMETRY_TEST_FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _make_fake_workspace_script() -> Script:
	var script_src = """
extends Node

@export var _orb = null
"""
	var script = GDScript.new()
	script.source_code = script_src
	var err = script.reload()
	if err != OK:
		printerr("Failed to compile fake workspace script: ", err)
		return null
	return script


func _add_subviewport(vp_name: String, size: Vector2i, mode: SubViewport.UpdateMode) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.size = size
	vp.render_target_update_mode = mode
	root.add_child(vp)
	return vp


func _active_entry(vp: SubViewport, perf: Dictionary) -> Dictionary:
	for entry in perf.get("active_subviewports", []):
		if entry is Dictionary and String((entry as Dictionary).get("name", "")) == String(vp.name):
			return entry as Dictionary
	return {}


func _emit_frame_post_draw_after(delay: float) -> void:
	await create_timer(delay).timeout
	RenderingServer.frame_post_draw.emit()


func _run_capture(harness: Node, args: Dictionary) -> Dictionary:
	# Headless Godot never emits frame_post_draw and the dummy renderer has no
	# image data, so drive the exact _capture_screenshot coroutine by emitting
	# the signal it awaits; the capture then exits through its real cleanup path.
	_emit_frame_post_draw_after(0.1)
	var res: Dictionary = await harness._capture_screenshot(args)
	return res


func _run_checks() -> void:
	print("=== PERFORMANCE TELEMETRY TEST START ===")
	var fake_ws_script := _make_fake_workspace_script()
	_assert(fake_ws_script != null, "fake workspace script compiles")
	if fake_ws_script == null:
		_finish()
		return
	var fake_ws: Node = fake_ws_script.new()
	root.add_child(fake_ws)
	var harness: HarnessScript = HarnessScript.new()
	root.add_child(harness)
	harness.setup(fake_ws, fake_ws)
	await process_frame

	# --- 1. Telemetry shape: existing keys preserved, additive keys present ---
	var perf0: Dictionary = harness._perf_snapshot()
	for key in REQUIRED_PERF_KEYS:
		_assert(perf0.has(key), "perf has key '%s'" % key)
	var tel: Dictionary = harness._telemetry()
	_assert(tel.ok == true, "_telemetry() ok=true")
	_assert(tel.get("perf") is Dictionary, "_telemetry() has perf block")
	for key in ["subviewport_once_pixels", "subviewport_always_pixels", "subviewports_disabled", "capture_viewport_active"]:
		_assert((tel.perf as Dictionary).has(key), "_telemetry() perf has '%s'" % key)
	_assert(tel.has("system_gesture"), "_telemetry() keeps system_gesture block")
	_assert((tel.system_gesture as Dictionary).has("active") and (tel.system_gesture as Dictionary).has("paused"), "system_gesture keeps active/paused keys")

	# --- 2. Synthetic SubViewports: mode buckets and active pixel accounting ---
	var vp_always := _add_subviewport("WpEAlwaysVp", Vector2i(100, 50), SubViewport.UPDATE_ALWAYS)
	var vp_once := _add_subviewport("WpEOnceVp", Vector2i(40, 20), SubViewport.UPDATE_ONCE)
	var vp_disabled := _add_subviewport("WpEDisabledVp", Vector2i(30, 10), SubViewport.UPDATE_DISABLED)
	await process_frame
	var perf1: Dictionary = harness._perf_snapshot()
	_assert(int(perf1.subviewports_total) - int(perf0.subviewports_total) == 3, "subviewports_total +3 for synthetic viewports")
	_assert(int(perf1.subviewports_always) - int(perf0.subviewports_always) == 1, "subviewports_always +1")
	_assert(int(perf1.subviewports_disabled) - int(perf0.subviewports_disabled) == 1, "subviewports_disabled +1")
	_assert(int(perf1.subviewports_active) - int(perf0.subviewports_active) == 2, "subviewports_active +2 (disabled excluded)")
	_assert(int(perf1.subviewport_always_pixels) - int(perf0.subviewport_always_pixels) == 100 * 50, "subviewport_always_pixels += 5000")
	_assert(int(perf1.subviewport_once_pixels) - int(perf0.subviewport_once_pixels) == 40 * 20, "subviewport_once_pixels += 800")
	_assert(int(perf1.subviewport_pixels) - int(perf0.subviewport_pixels) == 100 * 50 + 40 * 20, "subviewport_pixels counts only active viewports")
	var entry_always := _active_entry(vp_always, perf1)
	var entry_once := _active_entry(vp_once, perf1)
	_assert(not entry_always.is_empty(), "UPDATE_ALWAYS viewport listed in active_subviewports")
	_assert(not entry_once.is_empty(), "UPDATE_ONCE viewport listed in active_subviewports")
	_assert(entry_always.has("mode") and entry_always.has("msaa"), "active entry keeps mode/msaa keys")
	_assert(int(entry_always.get("mode", -1)) == SubViewport.UPDATE_ALWAYS, "active entry mode == UPDATE_ALWAYS")
	_assert(int(entry_once.get("mode", -1)) == SubViewport.UPDATE_ONCE, "active entry mode == UPDATE_ONCE")
	_assert(_active_entry(vp_disabled, perf1).is_empty(), "UPDATE_DISABLED viewport excluded from active_subviewports")

	# --- 3. visible_panels: spatial_panel group OR project_item meta, deduplicated ---
	var panels0 := int(harness._perf_snapshot().visible_panels)
	var group_panel := Node3D.new()
	group_panel.name = "WpEGroupPanel"
	root.add_child(group_panel)
	group_panel.add_to_group("spatial_panel")
	var project_panel := Node3D.new()
	project_panel.name = "WpEProjectPanel"
	project_panel.set_meta("project_item", true)
	root.add_child(project_panel)
	var hidden_project := Node3D.new()
	hidden_project.name = "WpEHiddenProjectPanel"
	hidden_project.set_meta("project_item", true)
	hidden_project.visible = false
	root.add_child(hidden_project)
	var dual_panel := Node3D.new()
	dual_panel.name = "WpEDualPanel"
	dual_panel.set_meta("project_item", true)
	root.add_child(dual_panel)
	dual_panel.add_to_group("spatial_panel")
	await process_frame
	var panels1 := int(harness._perf_snapshot().visible_panels)
	_assert(panels1 - panels0 == 3, "visible_panels counts group + project-meta + dedup, skips hidden (delta=%d)" % (panels1 - panels0))

	# --- 4. Capture viewport cleanup through the real _capture_screenshot path ---
	var cap_res: Dictionary = await _run_capture(harness, {"width": 160, "height": 90, "pos": [0.0, 1.0, 0.0], "look_at": [0.0, 1.0, -1.0]})
	_assert(cap_res.get("ok") == false, "headless capture returns ok=false (dummy renderer)")
	var cap_err := String(cap_res.get("error", ""))
	_assert(cap_err == "empty_capture_image" or cap_err == "no_capture_texture", "capture fails on missing image data (got: '%s')" % cap_err)
	var cap_vp: SubViewport = harness._capture_vp
	_assert(cap_vp != null and is_instance_valid(cap_vp), "capture viewport exists after capture")
	_assert(cap_vp.render_target_update_mode == SubViewport.UPDATE_DISABLED, "capture viewport is UPDATE_DISABLED after _capture_screenshot")
	_assert(harness._capture_in_progress == false, "_capture_in_progress reset after _capture_screenshot")
	var perf_cap: Dictionary = harness._perf_snapshot()
	_assert(perf_cap.capture_viewport_active == false, "capture_viewport_active=false after capture")
	_assert(_active_entry(cap_vp, perf_cap).is_empty(), "capture viewport excluded from active_subviewports after capture")

	# --- 5. Reused rig: a stale active mode is reset by _ensure_capture_rig ---
	cap_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	harness._ensure_capture_rig(200, 100)
	_assert(cap_vp.render_target_update_mode == SubViewport.UPDATE_DISABLED, "_ensure_capture_rig resets stale capture viewport to UPDATE_DISABLED")
	_assert(cap_vp.size == Vector2i(200, 100), "capture rig size updated on reuse")

	# --- 6. In-flight capture is visible, cleanup removes it from the metrics ---
	harness._capture_in_progress = true
	cap_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var perf_mid: Dictionary = harness._perf_snapshot()
	_assert(perf_mid.capture_viewport_active == true, "capture_viewport_active=true while capture in progress")
	_assert(int(perf_mid.subviewport_once_pixels) - int(perf_cap.subviewport_once_pixels) == 200 * 100, "in-flight capture counts in subviewport_once_pixels")
	harness._disable_capture_viewport()
	var perf_clean: Dictionary = harness._perf_snapshot()
	_assert(perf_clean.capture_viewport_active == false, "capture_viewport_active=false after cleanup")
	_assert(int(perf_mid.subviewport_once_pixels) - int(perf_clean.subviewport_once_pixels) == 200 * 100, "cleanup removes capture pixels from subviewport_once_pixels")
	_assert(harness._capture_in_progress == false, "_capture_in_progress false after cleanup")

	_finish()

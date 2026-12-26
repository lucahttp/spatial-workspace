extends SceneTree
## Headless test for system gesture harness via XR test harness.
##
## Run:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace --script res://scenes/dev/system_gesture_harness_test.gd

const HarnessScript = preload("res://scripts/ai/spatial_xr_test_harness.gd")
const SafetyGateScript = preload("res://scripts/ai/spatial_safety_gate.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[SYSTEM_GESTURE_HARNESS FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _make_fake_xr_script() -> Script:
	## Create a minimal script for fake XR manager with system gesture hooks.
	var script_src = """
extends Node

@export var _system_gesture_active: bool = false
@export var _hand_palm_menu_active: Array[bool] = [false, false]
@export var _paused: bool = false
@export var runtime: int = 0

func _ready() -> void:
	add_to_group("xr_manager")

func set_system_gesture_active(active: bool) -> void:
	_system_gesture_active = active
	if active:
		for i in range(2):
			if _hand_palm_menu_active[i]:
				_hand_palm_menu_active[i] = false
	_paused = active

func is_system_gesture_active() -> bool:
	return _system_gesture_active

func is_app_interaction_paused_by_system_gesture() -> bool:
	return _paused

func get_system_gesture_state() -> Dictionary:
	return {
		"active": _system_gesture_active,
		"paused": _paused,
		"palm_menus_active": _hand_palm_menu_active,
	}

func set_palm_menu_active(hand: int, active: bool) -> void:
	if hand >= 0 and hand < 2:
		_hand_palm_menu_active[hand] = active

func set_test_override(hand: int, cfg: Dictionary) -> void:
	pass

func clear_test_overrides() -> void:
	pass
"""
	var script = GDScript.new()
	script.source_code = script_src
	var err = script.reload()
	if err != OK:
		printerr("Failed to compile fake XR script: ", err)
		return null
	return script


func _make_bad_xr_script() -> Script:
	## Create a script WITHOUT set_system_gesture_active method.
	var script_src = """
extends Node

@export var _system_gesture_active: bool = false
@export var runtime: int = 0

func _ready() -> void:
	add_to_group("xr_manager")

func is_system_gesture_active() -> bool:
	return _system_gesture_active

func is_app_interaction_paused_by_system_gesture() -> bool:
	return false
"""
	var script = GDScript.new()
	script.source_code = script_src
	var err = script.reload()
	if err != OK:
		printerr("Failed to compile bad XR script: ", err)
		return null
	return script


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


func _wait_frame() -> void:
	await process_frame


func _run_checks() -> void:
	print("=== SYSTEM GESTURE HARNESS TEST START ===")
	
	# --- Test 1: Static methods (no scene tree needed) ---
	_assert(HarnessScript.handles_tool("xr_test_set_system_gesture"), "handles_tool(xr_test_set_system_gesture) == true")
	_assert(not HarnessScript.is_read_only("xr_test_set_system_gesture"), "is_read_only(xr_test_set_system_gesture) == false")
	
	# --- Test 2: SafetyGate - xr_test_set_system_gesture in XR_TEST_INPUT_TOOLS ---
	var gate = SafetyGateScript.new()
	_assert("xr_test_set_system_gesture" in SafetyGateScript.XR_TEST_INPUT_TOOLS, "xr_test_set_system_gesture in XR_TEST_INPUT_TOOLS")
	
	# Test assess in debug mode (should allow - this is a debug build)
	var assess_res = gate.assess("xr_test_set_system_gesture", {}, {})
	_assert(assess_res.verdict == "allow", "assess verdict == allow in debug (got: %s)" % assess_res.verdict)
	_assert(assess_res.reason.begins_with("xr_test_harness_debug_allowed"), "reason mentions xr_test_harness_debug_allowed (got: %s)" % assess_res.reason)
	
	# Test with enable_xr_test_harness context - gate checks this in DRIVE mode
	gate.set_mode(SafetyGateScript.Mode.DRIVE)
	var ctx = {"enable_xr_test_harness": true}
	var assess_res2 = gate.assess("xr_test_set_system_gesture", {}, ctx)
	_assert(assess_res2.verdict == "allow", "assess with enable_xr_test_harness verdict == allow (got: %s)" % assess_res2.verdict)
	
	# In debug build, even without flag it allows (because OS.is_debug_build() is true)
	var ctx2 = {}
	var assess_res3 = gate.assess("xr_test_set_system_gesture", {}, ctx2)
	_assert(assess_res3.verdict == "allow", "assess without flag in debug == allow (got: %s)" % assess_res3.verdict)
	
	# Now test with scene tree for the harness methods
	# --- Test 3: Create fake XR manager and instantiate harness ---
	var fake_xr_script = _make_fake_xr_script()
	if fake_xr_script == null:
		_assert(false, "Failed to create fake XR script")
		quit(1)
	
	var fake_xr = fake_xr_script.new()
	root.add_child(fake_xr)
	
	# Create a minimal workspace-like node
	var fake_ws_script = _make_fake_workspace_script()
	if fake_ws_script == null:
		_assert(false, "Failed to create fake workspace script")
		quit(1)
	
	var fake_ws = fake_ws_script.new()
	root.add_child(fake_ws)
	
	# 3. Instantiate harness
	var harness: HarnessScript = HarnessScript.new()
	root.add_child(harness)
	harness.setup(fake_ws, fake_ws)  # Use fake_ws as both workspace and runtime for simplicity
	
	await _wait_frame()
	
	# --- Test 4: handle_tool with active=true ---
	var res1 = await harness.handle_tool("xr_test_set_system_gesture", {"active": true})
	_assert(res1.ok == true, "handle_tool(active=true) ok=true (got: %s)" % res1)
	_assert(res1.active == true, "res1.active == true (got: %s)" % res1.active)
	_assert(res1.paused == true, "res1.paused == true (got: %s)" % res1.paused)
	_assert(res1.system_gesture_active == true, "res1.system_gesture_active == true (got: %s)" % res1.system_gesture_active)
	
	# Verify fake XR manager state
	var mgr_state = fake_xr.get_system_gesture_state()
	_assert(mgr_state.active == true, "fake XR manager active == true")
	_assert(mgr_state.paused == true, "fake XR manager paused == true")
	
	# --- Test 5: handle_tool with active=false ---
	var res2 = await harness.handle_tool("xr_test_set_system_gesture", {"active": false})
	_assert(res2.ok == true, "handle_tool(active=false) ok=true (got: %s)" % res2)
	_assert(res2.active == false, "res2.active == false (got: %s)" % res2.active)
	_assert(res2.paused == false, "res2.paused == false (got: %s)" % res2.paused)
	_assert(res2.system_gesture_active == false, "res2.system_gesture_active == false (got: %s)" % res2.system_gesture_active)
	
	mgr_state = fake_xr.get_system_gesture_state()
	_assert(mgr_state.active == false, "fake XR manager active == false after disable")
	_assert(mgr_state.paused == false, "fake XR manager paused == false after disable")
	
	# --- Test 6: handle_tool without active (should error) ---
	var res3 = await harness.handle_tool("xr_test_set_system_gesture", {})
	_assert(res3.ok == false, "handle_tool(no active) ok=false (got: %s)" % res3)
	_assert(res3.error == "missing_active", "error == missing_active (got: %s)" % res3.error)
	
	# --- Test 7: _scene_dump includes system_gesture block ---
	await _wait_frame()
	var dump = harness._scene_dump()
	_assert(dump.ok == true, "_scene_dump() ok=true")
	_assert(dump.has("system_gesture"), "_scene_dump() has system_gesture key")
	_assert(dump.system_gesture.active == false, "dump.system_gesture.active == false (got: %s)" % dump.system_gesture.active)
	_assert(dump.system_gesture.paused == false, "dump.system_gesture.paused == false (got: %s)" % dump.system_gesture.paused)
	_assert(dump.system_gesture.palm_menus_active.size() == 2, "dump.system_gesture.palm_menus_active has 2 entries")
	
	# --- Test 8: _telemetry includes system_gesture ---
	var telemetry = harness._telemetry()
	_assert(telemetry.ok == true, "_telemetry() ok=true")
	_assert(telemetry.has("system_gesture"), "_telemetry() has system_gesture key")
	_assert(telemetry.system_gesture.active == false, "telemetry.system_gesture.active == false")
	_assert(telemetry.system_gesture.paused == false, "telemetry.system_gesture.paused == false")
	
	# --- Test 9: _clear_overrides disables system gesture ---
	await harness.handle_tool("xr_test_set_system_gesture", {"active": true})
	await _wait_frame()
	mgr_state = fake_xr.get_system_gesture_state()
	_assert(mgr_state.active == true, "system gesture active before clear")
	
	var clear_res = harness._clear_overrides()
	_assert(clear_res.ok == true, "_clear_overrides() ok=true")
	await _wait_frame()
	mgr_state = fake_xr.get_system_gesture_state()
	_assert(mgr_state.active == false, "system gesture inactive after _clear_overrides")
	_assert(mgr_state.paused == false, "system gesture paused false after _clear_overrides")
	
	# --- Test 10: xr_manager_unavailable error when no XR manager ---
	var harness2: HarnessScript = HarnessScript.new()
	root.add_child(harness2)
	harness2.setup(fake_ws, fake_ws)
	await _wait_frame()
	# Remove the XR manager from group
	fake_xr.remove_from_group("xr_manager")
	var res_no_mgr = await harness2.handle_tool("xr_test_set_system_gesture", {"active": true})
	_assert(res_no_mgr.ok == false, "without XR manager ok=false (got: %s)" % res_no_mgr)
	_assert(res_no_mgr.error == "xr_manager_unavailable", "error == xr_manager_unavailable (got: %s)" % res_no_mgr.error)
	
	# --- Test 11: system_gesture_unsupported error when method missing ---
	var harness3: HarnessScript = HarnessScript.new()
	root.add_child(harness3)
	harness3.setup(fake_ws, fake_ws)
	await _wait_frame()
	# Add a fake XR manager WITHOUT the method
	var bad_xr_script = _make_bad_xr_script()
	if bad_xr_script == null:
		_assert(false, "Failed to create bad XR script")
		quit(1)
	
	var bad_xr = bad_xr_script.new()
	root.add_child(bad_xr)
	await _wait_frame()
	
	var res_unsupported = await harness3.handle_tool("xr_test_set_system_gesture", {"active": true})
	_assert(res_unsupported.ok == false, "without set_system_gesture_active ok=false (got: %s)" % res_unsupported)
	_assert(res_unsupported.error == "system_gesture_unsupported", "error == system_gesture_unsupported (got: %s)" % res_unsupported.error)
	
	# Print results
	if _failures.is_empty():
		print("SYSTEM_GESTURE_HARNESS_TEST_OK: %d checks passed" % _checks)
		quit(0)
	else:
		printerr("SYSTEM_GESTURE_HARNESS_TEST_FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)
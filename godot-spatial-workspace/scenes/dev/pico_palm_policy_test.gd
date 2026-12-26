extends SceneTree
## Headless test for PICO System Gesture Guard + Palm Invocation Policy.
##
## Run:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace --script res://scenes/dev/pico_palm_policy_test.gd

const GuardScript = preload("res://scripts/xr/pico_system_gesture_guard.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PALM POLICY FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _make_input(overrides: Dictionary = {}) -> Dictionary:
	## Base input: open palm, facing camera, valid height, valid tracking, no system gesture
	var base: Dictionary = {
		"hand": 0,
		"tracking_valid": true,
		"palm_pos": Vector3(0.0, 1.4, -0.35),  # palm at chest height
		"head_pos": Vector3(0.0, 1.6, -0.3),
		"head_forward": Vector3(0.0, 0.0, -1.0),
		"palm_normal": Vector3(0.0, 0.0, -1.0),  # facing camera
		"open_palm": true,
		"pinch_or_grip": false,
		"system_gesture_active": false,
		"controller_active": false,
		"menu_open": false,
		"now_ms": 1000,
	}
	for k in overrides:
		base[k] = overrides[k]
	return base


func _run_checks() -> void:
	_test_palm_invocation_hold_threshold()
	_test_palm_invocation_height_check()
	_test_palm_invocation_orientation_check()
	_test_palm_invocation_pinch_resets()
	_test_palm_invocation_system_gesture_closes()
	_test_palm_invocation_invalid_tracking()
	_test_palm_invocation_controller_active()
	_test_palm_invocation_cooldown()
	_test_palm_invocation_keep_open_grace()
	_test_system_gesture_guard_active()
	_test_system_gesture_guard_resume_grace()
	_test_system_gesture_guard_pause_interaction()
	
	if _failures.is_empty():
		print("PICO_PALM_POLICY_TEST_OK: %d checks passed" % _checks)
		quit(0)
	else:
		printerr("PICO_PALM_POLICY_TEST_FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


## Test 1: hold < hold_sec -> no open; hold >= hold_sec -> open; then keep_open
func _test_palm_invocation_hold_threshold() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	policy.hold_sec = 0.38
	policy.min_height_margin_m = 0.45
	policy.require_facing_camera_dot = 0.25
	policy.cooldown_sec = 0.8
	policy.grace_sec = 0.35
	
	# Frame 1: hold 0.02s
	var res1 = policy.evaluate(_make_input({"now_ms": 1000, "menu_open": false}), 0.02)
	_assert(not res1.open, "hold 0.02s < 0.38s: no open")
	_assert(not res1.keep_open, "hold 0.02s: not keep_open")
	_assert(absf(res1.hold_elapsed - 0.02) < 0.001, "hold_elapsed ~0.02 (got %.3f)" % res1.hold_elapsed)
	_assert(res1.reason == "holding", "reason=holding (got %s)" % res1.reason)
	_assert(res1.deliberate, "deliberate=true when criteria met")
	
	# Frame 2: hold 0.10s (total 0.12s)
	var res2 = policy.evaluate(_make_input({"now_ms": 1020, "menu_open": false}), 0.10)
	_assert(not res2.open, "hold 0.12s < 0.38s: no open")
	_assert(absf(res2.hold_elapsed - 0.12) < 0.001, "hold_elapsed ~0.12 (got %.3f)" % res2.hold_elapsed)
	
	# Frame 3: hold 0.28s (total 0.40s) - exceeds 0.38s
	var res3 = policy.evaluate(_make_input({"now_ms": 1120, "menu_open": false}), 0.28)
	_assert(res3.open, "hold 0.40s >= 0.38s: open=true")
	_assert(res3.reason == "hold_met", "reason=hold_met (got %s)" % res3.reason)
	
	# Frame 4: menu now open, keep_open should be true
	var res4 = policy.evaluate(_make_input({"now_ms": 1400, "menu_open": true}), 0.016)
	_assert(res4.keep_open, "menu open -> keep_open=true")
	_assert(res4.reason == "hold_met", "reason=hold_met (got %s)" % res4.reason)
	
	# Reset test
	policy.reset(0)
	var res5 = policy.evaluate(_make_input({"now_ms": 2000, "menu_open": false}), 0.02)
	_assert(absf(res5.hold_elapsed - 0.02) < 0.001, "hold reset after reset()")


## Test 2: palm too low (lap level) -> no open; grace when already open
func _test_palm_invocation_height_check() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	policy.hold_sec = 0.38
	policy.min_height_margin_m = 0.45
	
	# Palm at y=1.0, head at y=1.6 -> drop = 0.6 > 0.45 margin -> too low
	var input_low = _make_input({
		"palm_pos": Vector3(0.0, 1.0, -0.35),
		"head_pos": Vector3(0.0, 1.6, -0.3),
		"now_ms": 1000,
	})
	
	var res = policy.evaluate(input_low, 0.40)
	_assert(not res.open, "palm too low: no open")
	_assert(res.reason == "height", "reason=height (got %s)" % res.reason)
	
	# Open the menu with a valid palm, then drop it: grace keeps it open briefly.
	var policy2 = GuardScript.PalmInvocationPolicy.new()
	var opened = policy2.evaluate(_make_input({"now_ms": 1000}), 0.40)
	_assert(opened.open, "valid palm opens before grace test")
	var res_grace = policy2.evaluate(_make_input({
		"palm_pos": Vector3(0.0, 1.0, -0.35),
		"head_pos": Vector3(0.0, 1.6, -0.3),
		"menu_open": true,
		"now_ms": 1016,
	}), 0.016)
	_assert(res_grace.keep_open, "menu open + low palm -> grace keeps open")
	_assert(res_grace.reason == "grace", "reason=grace (got %s)" % res_grace.reason)
	
	# Drain the 0.35 s grace window frame by frame.
	var t: int = 1032
	var rg: Dictionary = res_grace
	var frames: int = 0
	while bool(rg.get("keep_open", false)) and frames < 40:
		rg = policy2.evaluate(_make_input({
			"palm_pos": Vector3(0.0, 1.0, -0.35),
			"head_pos": Vector3(0.0, 1.6, -0.3),
			"menu_open": true,
			"now_ms": t,
		}), 0.016)
		t += 16
		frames += 1
	_assert(frames < 40, "grace drains in finite frames (got %d)" % frames)
	_assert(rg.close, "grace expired -> close=true")
	_assert(rg.reason == "height", "reason=height after grace (got %s)" % rg.reason)


## Test 3: palm normal not facing camera -> no open
func _test_palm_invocation_orientation_check() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	policy.require_facing_camera_dot = 0.25

	# Palm normal points away from camera (dot = -1) -> rejected.
	var res = policy.evaluate(_make_input({
		"palm_normal": Vector3(0.0, 0.0, 1.0),
		"head_forward": Vector3(0.0, 0.0, -1.0),
		"now_ms": 1000,
	}), 0.40)
	_assert(not res.open, "palm facing away: no open")
	_assert(res.reason == "orientation", "reason=orientation (got %s)" % res.reason)
	_assert(res.hold_elapsed == 0.0, "hold reset when orientation invalid")

	# Side-on palm (dot = 0) is below the 0.25 threshold -> rejected.
	var res_side = policy.evaluate(_make_input({
		"palm_normal": Vector3(1.0, 0.0, 0.0),
		"head_forward": Vector3(0.0, 0.0, -1.0),
		"now_ms": 1100,
	}), 0.40)
	_assert(not res_side.open, "palm side-on: no open")
	_assert(res_side.reason == "orientation", "side-on reason=orientation (got %s)" % res_side.reason)
	# A deliberately held open palm facing upward (palm-tray posture) is valid
	# even though its normal is perpendicular to head_forward.
	var res_up = policy.evaluate(_make_input({
		"palm_normal": Vector3(0.0, -1.0, 0.0),
		"palm_up": true,
		"now_ms": 1200,
	}), 0.40)
	_assert(res_up.open, "open palm facing upward opens the menu (palm_up=true)")
	_assert(res_up.reason == "hold_met", "palm_up opens with reason=hold_met (got %s)" % res_up.reason)


## Test 4: pinch during hold -> no open and resets hold
func _test_palm_invocation_pinch_resets() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	policy.hold_sec = 0.38
	
	# Build up hold
	var res1 = policy.evaluate(_make_input({"now_ms": 1000}), 0.10)
	_assert(absf(res1.hold_elapsed - 0.10) < 0.001, "hold 0.10s accumulated")
	
	# Pinch happens
	var res2 = policy.evaluate(_make_input({"now_ms": 1100, "pinch_or_grip": true}), 0.10)
	_assert(not res2.open, "pinch during hold: no open")
	_assert(res2.reason == "pinch", "reason=pinch (got %s)" % res2.reason)
	
	# Next frame without pinch - hold should be reset
	var res3 = policy.evaluate(_make_input({"now_ms": 1200, "pinch_or_grip": false}), 0.10)
	_assert(absf(res3.hold_elapsed - 0.10) < 0.001, "hold reset after pinch (got %.3f)" % res3.hold_elapsed)


## Test 4: system_gesture_active with menu open -> close=true, guard pauses
func _test_palm_invocation_system_gesture_closes() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	var guard = GuardScript.SystemGestureGuard.new()
	guard.set_resume_grace_ms(350)
	
	# Menu is open
	var res1 = policy.evaluate(_make_input({"menu_open": true, "now_ms": 1000}), 0.016)
	_assert(res1.keep_open, "menu stays open initially")
	
	# System gesture activates
	var res2 = policy.evaluate(_make_input({"menu_open": true, "system_gesture_active": true, "now_ms": 1016}), 0.016)
	_assert(res2.close, "system gesture -> close=true")
	_assert(res2.reason == "system_gesture", "reason=system_gesture (got %s)" % res2.reason)
	
	# Guard should be paused
	guard.notify_system_gesture(true, 1016)
	var gstate = guard.get_state(1016)
	_assert(gstate.active, "guard active=true")
	_assert(gstate.paused, "guard paused=true")
	_assert(guard.should_pause_app_interaction(1016), "should_pause_app_interaction=true")
	_assert(guard.should_suppress_palm_menu(1016), "should_suppress_palm_menu=true")
	
	# System gesture deactivates
	var res3 = policy.evaluate(_make_input({"menu_open": false, "system_gesture_active": false, "now_ms": 2000}), 0.016)
	_assert(not res3.close, "system gesture ended -> no close (menu already closed)")
	
	# Guard still paused during grace
	guard.notify_system_gesture(false, 2000)
	var gstate2 = guard.get_state(2000)
	_assert(not gstate2.active, "guard active=false after gesture ends")
	_assert(gstate2.paused, "guard still paused during grace")
	_assert(guard.should_pause_app_interaction(2000), "should_pause_app_interaction=true during grace")
	
	# After grace expires
	var gstate3 = guard.get_state(2500)  # 500ms later, > 350ms grace
	_assert(not gstate3.paused, "guard not paused after grace expires")
	_assert(not guard.should_pause_app_interaction(2500), "should_pause_app_interaction=false after grace")


## Test 5: invalid tracking -> no open, close if open
func _test_palm_invocation_invalid_tracking() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	
	var res1 = policy.evaluate(_make_input({"tracking_valid": false, "now_ms": 1000}), 0.02)
	_assert(not res1.open, "invalid tracking -> no open")
	_assert(res1.reason == "tracking", "reason=tracking (got %s)" % res1.reason)
	
	# If menu was open, should close
	var res2 = policy.evaluate(_make_input({"tracking_valid": false, "menu_open": true, "now_ms": 1000}), 0.02)
	_assert(res2.close, "invalid tracking with menu open -> close=true")


## Test 6: controller active -> no open
func _test_palm_invocation_controller_active() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	
	var res = policy.evaluate(_make_input({"controller_active": true, "now_ms": 1000}), 0.02)
	_assert(not res.open, "controller active -> no open")
	_assert(res.reason == "controller", "reason=controller (got %s)" % res.reason)


## Test 7: cooldown after close prevents immediate reopen
func _test_palm_invocation_cooldown() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	policy.hold_sec = 0.38
	policy.cooldown_sec = 0.8
	
	# Open menu
	var res1 = policy.evaluate(_make_input({"now_ms": 1000, "menu_open": false}), 0.40)
	_assert(res1.open, "first open works")
	
	# Close it (menu is open, palm stops being open)
	var res2 = policy.evaluate(_make_input({"now_ms": 1500, "menu_open": true, "open_palm": false}), 0.016)
	_assert(res2.close, "menu closes when palm not open")
	
	# Immediately try to reopen - should be in cooldown
	var res3 = policy.evaluate(_make_input({"now_ms": 1516, "menu_open": false}), 0.40)
	_assert(not res3.open, "cooldown prevents immediate reopen")
	_assert(res3.reason == "cooldown", "reason=cooldown (got %s)" % res3.reason)
	_assert(res3.hold_elapsed == 0.0, "hold_elapsed=0 during cooldown")
	
	# Wait for cooldown to expire (0.8s = 800ms)
	var res4 = policy.evaluate(_make_input({"now_ms": 2400, "menu_open": false}), 0.40)
	_assert(res4.open, "after cooldown expires -> open works")


## Test 8: keep_open with grace when menu already open
func _test_palm_invocation_keep_open_grace() -> void:
	var policy = GuardScript.PalmInvocationPolicy.new()
	policy.hold_sec = 0.38
	policy.grace_sec = 0.35
	
	# Open menu
	var res1 = policy.evaluate(_make_input({"now_ms": 1000, "menu_open": false}), 0.40)
	_assert(res1.open, "menu opens")
	
	# Keep open with slight orientation drop (still within grace)
	var res2 = policy.evaluate(_make_input({
		"menu_open": true,
		"palm_normal": Vector3(0.0, 0.3, -0.95).normalized(),  # slightly tilted
		"now_ms": 1016,
	}), 0.016)
	_assert(res2.keep_open, "keep_open with slight orientation drop")
	
	# Palm drops slightly but within grace
	var res3 = policy.evaluate(_make_input({
		"menu_open": true,
		"palm_pos": Vector3(0.0, 1.3, -0.35),  # slightly lower but still above margin
		"now_ms": 1032,
	}), 0.016)
	_assert(res3.keep_open, "keep_open with slight height drop")
	
	# Grace timer should be refreshed each frame
	_assert(res2.reason == "hold_met", "reason=hold_met during keep_open")
	_assert(res3.reason == "hold_met", "reason=hold_met during keep_open")


## Test 9: SystemGestureGuard active state
func _test_system_gesture_guard_active() -> void:
	var guard = GuardScript.SystemGestureGuard.new()
	
	# Initially not active
	var s1 = guard.get_state(1000)
	_assert(not s1.active, "initially not active")
	_assert(not s1.paused, "initially not paused")
	
	# Activate
	guard.notify_system_gesture(true, 1000)
	var s2 = guard.get_state(1000)
	_assert(s2.active, "active after notify true")
	_assert(s2.paused, "paused when active")
	_assert(s2.since_ms == 1000, "since_ms=1000")
	_assert(s2.reason == "system_gesture", "reason=system_gesture")
	
	# Deactivate
	guard.notify_system_gesture(false, 2000)
	var s3 = guard.get_state(2000)
	_assert(not s3.active, "not active after notify false")
	# Still paused during grace
	_assert(s3.paused, "paused during grace after deactivate")
	
	# After grace
	var s4 = guard.get_state(2500)
	_assert(not s4.active, "not active")
	_assert(not s4.paused, "not paused after grace")


## Test 10: SystemGestureGuard resume grace
func _test_system_gesture_guard_resume_grace() -> void:
	var guard = GuardScript.SystemGestureGuard.new()
	guard.set_resume_grace_ms(350)
	
	guard.notify_system_gesture(true, 1000)
	_assert(guard.is_paused(1000), "paused at start")
	_assert(guard.is_paused(1200), "paused at 200ms")
	
	guard.notify_system_gesture(false, 2000)
	_assert(guard.is_paused(2000), "paused immediately after deactivate")
	_assert(guard.is_paused(2200), "paused at 200ms grace")
	_assert(guard.is_paused(2340), "paused at 340ms grace")
	_assert(not guard.is_paused(2351), "not paused at 351ms grace (>350)")
	
	# Test update() interface
	guard.reset()
	guard.update(true, 1000)
	_assert(guard.is_paused(1000), "update(true) works")
	guard.update(false, 2000)
	_assert(guard.is_paused(2200), "update(false) works")


## Test 11: should_pause_app_interaction and should_suppress_palm_menu
func _test_system_gesture_guard_pause_interaction() -> void:
	var guard = GuardScript.SystemGestureGuard.new()
	guard.set_resume_grace_ms(350)
	
	# During active gesture
	guard.notify_system_gesture(true, 1000)
	_assert(guard.should_pause_app_interaction(1000), "pause interaction during active")
	_assert(guard.should_suppress_palm_menu(1000), "suppress palm menu during active")
	
	# During grace after gesture ends
	guard.notify_system_gesture(false, 2000)
	_assert(guard.should_pause_app_interaction(2000), "pause interaction during grace")
	_assert(guard.should_suppress_palm_menu(2000), "suppress palm menu during grace")
	
	# After grace
	_assert(not guard.should_pause_app_interaction(2500), "no pause after grace")
	_assert(not guard.should_suppress_palm_menu(2500), "no suppress after grace")
	
	# Reset clears state
	guard.reset()
	_assert(not guard.should_pause_app_interaction(3000), "no pause after reset")
	_assert(not guard.should_suppress_palm_menu(3000), "no suppress after reset")
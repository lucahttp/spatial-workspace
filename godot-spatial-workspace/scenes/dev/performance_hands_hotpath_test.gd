extends SceneTree
## Headless hotpath test for bare-hand gesture engine allocation optimizations.
##
## Verifies:
##   - joint buffers are reused (same instance / no reallocation) across repeated readings;
##   - template/body-pose throttling: over N small-dt calls the module work runs at reduced cadence
##     but first call runs and forced transitions evaluate immediately;
##   - allocation-free match_pose parity with template capture+compute_difference on right and left hands;
##   - body pose hold/start/end behavior unchanged at throttled cadence.
##
## Run:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##     --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace ^
##     --script res://scenes/dev/performance_hands_hotpath_test.gd

const PoseEngineScript = preload("res://scripts/xr/hand_pose_engine.gd")
const PoseLibraryScript = preload("res://scripts/xr/hand_pose_library.gd")
const PoseTemplateScript = preload("res://scripts/xr/hand_pose_template.gd")
const BodyPoseDetectorScript = preload("res://scripts/xr/hand_body_pose_detector.gd")
const HandInputProcessorScript = preload("res://scripts/xr/xr_hand_input_processor.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PERF FAIL] ", msg)


class JointStubManager extends Node:
	func _hand_joint_world_xf(origin_xf: Transform3D, _tracker: XRHandTracker, joint_idx: int) -> Transform3D:
		return Transform3D(Basis.IDENTITY, origin_xf.origin + Vector3(0.001 * float(joint_idx), 0.0, 0.0))


class CountingLibrary extends RefCounted:
	var calls: int = 0
	var templates: Array = []

	func match_pose(_joints: Array[Vector3], _is_right: bool, _incumbent: String = "", _stabilizer: float = 0.015) -> Dictionary:
		calls += 1
		return {"matched": false, "name": "", "confidence": 0.0, "difference": INF, "best_other": ""}


class CountingBodyDetector extends RefCounted:
	var calls: int = 0

	func get_definition_count() -> int:
		return 1

	func make_default_definitions() -> void:
		pass

	func reset_hand(_hand: int) -> void:
		pass

	func evaluate_all(_hand_pos: Vector3, _hand_basis: Basis, _head_xf: Transform3D, _hand: int, _dt: float = 0.016) -> Array[Dictionary]:
		calls += 1
		return []


class GestureStubManager extends Node:
	signal hand_template_pose_changed(hand: int, pose_name: String, confidence: float)
	signal hand_body_pose_event(hand: int, pose_name: String, phase: String, ev: Dictionary)

	enum Hand { LEFT = 0, RIGHT = 1 }

	var _gesture_modules_initialized: bool = true
	var _pose_library: Variant = null
	var _body_pose_detector: Variant = null
	var _action_bridge: Variant = preload("res://scripts/xr/hand_action_bridge.gd").new()
	var _pose_library_enabled: bool = true
	var _body_poses_enabled: bool = true
	var _hand_tracking_valid: Array[bool] = [true, true]
	var _last_template_poses: Array[String] = ["", ""]
	var _last_template_confidence: Array[float] = [0.0, 0.0]
	var _last_body_poses: Array = [[], []]

	func _xr_camera() -> XRCamera3D:
		return null

	func _hand_joint_world_xf(origin_xf: Transform3D, _tracker: XRHandTracker, joint_idx: int) -> Transform3D:
		return Transform3D(Basis.IDENTITY, origin_xf.origin + Vector3(0.0, 0.001 * float(joint_idx), 0.0))


func _initialize() -> void:
	call_deferred("_run_checks")


func _make_synthetic_hand(is_right: bool) -> Array[Vector3]:
	var j: Array[Vector3] = []
	j.resize(26)
	var x_sign := 1.0 if is_right else -1.0
	var wrist := Vector3(x_sign * 0.20, 1.32, -0.35)
	j[XRHandTracker.HAND_JOINT_WRIST] = wrist
	j[XRHandTracker.HAND_JOINT_PALM] = wrist + Vector3(0.0, 0.0, -0.055)
	var idx_x := 0.025 if is_right else -0.025
	j[XRHandTracker.HAND_JOINT_THUMB_METACARPAL] = wrist + Vector3(idx_x * 0.9, 0.005, -0.025)
	j[XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL] = wrist + Vector3(idx_x * 1.5, 0.008, -0.050)
	j[XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL] = wrist + Vector3(idx_x * 1.9, 0.010, -0.075)
	j[XRHandTracker.HAND_JOINT_THUMB_TIP] = wrist + Vector3(idx_x * 2.2, 0.010, -0.100)
	var finger_metas := [
		XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL,
	]
	var finger_xs := [idx_x, 0.0, -idx_x * 0.72, -idx_x * 1.40]
	for f_idx in range(4):
		var meta_pos := wrist + Vector3(finger_xs[f_idx], 0.0, -0.035 if f_idx == 1 else -0.032)
		var base: int = int(finger_metas[f_idx])
		j[base] = meta_pos
		j[base + 1] = meta_pos + Vector3(0.0, 0.0, -0.053)
		j[base + 2] = meta_pos + Vector3(0.0, 0.035, -0.053)
		j[base + 3] = meta_pos + Vector3(0.0, 0.042, -0.025)
		j[base + 4] = meta_pos + Vector3(0.0, 0.025, -0.012)
	return j


func _mirror_hand(joints: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	out.resize(joints.size())
	for i in range(joints.size()):
		out[i] = Vector3(-joints[i].x, joints[i].y, joints[i].z)
	return out


func _old_path_best(lib: Variant, joints: Array[Vector3], is_right: bool, incumbent: String = "", stabilizer: float = 0.0) -> Dictionary:
	# Reference implementation matching the previous match_pose() path.
	var probe = PoseTemplateScript.capture_from_joints(joints, is_right, "__probe__")
	var least_other := ""
	var least_other_diff := INF
	var best_name := ""
	var best_diff := INF
	var second_name := ""
	var second_diff := INF
	var incumbent_diff := INF
	var incumbent_usable := false
	var hand := "right" if is_right else "left"
	if probe == null:
		return {"matched": false, "name": "", "confidence": 0.0, "difference": INF, "best_other": ""}
	for i in range(lib.templates.size()):
		var template = lib.templates[i]
		if template == null or not template.is_complete():
			continue
		var candidate = template
		if template.handedness != "any" and template.handedness != hand:
			if not template.mirror_allowed:
				continue
			candidate = template.mirrored()
		var diff: float = PoseLibraryScript.compute_difference(probe, candidate)
		if not is_finite(diff):
			continue
		if template.template_name == incumbent:
			incumbent_diff = diff
			incumbent_usable = true
		if diff < best_diff:
			second_name = best_name
			second_diff = best_diff
			best_name = template.template_name
			best_diff = diff
		elif diff < second_diff:
			second_name = template.template_name
			second_diff = diff
	if best_name.is_empty():
		return {"matched": false, "name": "", "confidence": 0.0, "difference": INF, "best_other": ""}
	var chosen_name := best_name
	var chosen_diff := best_diff
	var other_name := second_name
	if incumbent_usable and incumbent != best_name and incumbent_diff - stabilizer < best_diff:
		chosen_name = incumbent
		chosen_diff = incumbent_diff
		other_name = best_name
	var confidence: float = clampf(1.0 - chosen_diff / PoseLibraryScript.DIFFERENCE_NORMALIZATION, 0.0, 1.0)
	return {
		"matched": confidence >= PoseLibraryScript.MATCH_CONFIDENCE_MIN,
		"name": chosen_name,
		"confidence": confidence,
		"difference": chosen_diff,
		"best_other": other_name,
	}


func _run_checks() -> void:
	_test_reusable_joints_buffer()
	_test_match_pose_allocation_free()
	_test_body_pose_detector_state_reuse()
	_test_gesture_module_throttling()
	_finish()


func _test_reusable_joints_buffer() -> void:
	var proc = HandInputProcessorScript.new()
	var stub := JointStubManager.new()
	root.add_child(stub)
	var tracker := XRHandTracker.new()
	var origin_xf := Transform3D(Basis.IDENTITY, Vector3(1.0, 2.0, 3.0))

	var buf_a: Array[Vector3] = proc._get_hand_joint_buf(0)
	var buf_b: Array[Vector3] = proc._get_hand_joint_buf(0)
	_assert(buf_a.size() == 26, "hand joint buffer sized to 26 joints")
	_assert(buf_a == buf_b, "hand joint buffer contents identical on repeat")
	# Same Array instance: mutating through one handle is visible through the other.
	buf_a[0] = Vector3(9.0, 9.0, 9.0)
	_assert(buf_b[0] == Vector3(9.0, 9.0, 9.0), "hand joint buffer returns same Array instance")
	var buf_other: Array[Vector3] = proc._get_hand_joint_buf(1)
	_assert(buf_other[0] != Vector3(9.0, 9.0, 9.0), "left/right hand buffers are independent")

	var filled: Array[Vector3] = proc.read_hand_joints_into(stub, origin_xf, tracker, buf_a)
	_assert(filled == buf_a, "read_hand_joints_into returns the provided buffer")
	_assert(filled[0] == origin_xf.origin, "joint 0 read into reused buffer")
	_assert(filled[25].is_equal_approx(origin_xf.origin + Vector3(0.025, 0.0, 0.0)), "joint 25 read into reused buffer")
	var filled2: Array[Vector3] = proc.read_hand_joints_into(stub, origin_xf, tracker, buf_a)
	_assert(filled2 == filled, "repeat read returns same buffer instance/content")
	# Backward-compatible allocating API still works and returns 26 joints.
	var legacy: Array[Vector3] = proc.read_hand_joints(stub, origin_xf, tracker)
	_assert(legacy.size() == 26, "legacy read_hand_joints returns 26 joints")

	_assert(proc._hand_joint_radii_buf.size() == 2, "per-hand radii buffer slots exist")
	_assert(proc._hand_joint_flags_buf.size() == 2, "per-hand flags buffer slots exist")
	_assert(proc._hand_joint_radii_buf[0] is PackedFloat32Array, "radii buffer slot is PackedFloat32Array")
	_assert(proc._hand_joint_flags_buf[0] is PackedInt64Array, "flags buffer slot is PackedInt64Array")
	proc._hand_joint_radii_buf[0].resize(26)
	proc._hand_joint_radii_buf[0][5] = 0.125
	_assert(is_equal_approx(proc._hand_joint_radii_buf[0][5], 0.125), "radii buffer resized in place")
	proc._hand_joint_flags_buf[0].resize(26)
	proc._hand_joint_flags_buf[0][5] = 7
	_assert(int(proc._hand_joint_flags_buf[0][5]) == 7, "flags buffer resized in place")
	stub.queue_free()


func _test_match_pose_allocation_free() -> void:
	var lib = PoseLibraryScript.new()
	var err: int = int(lib.load_from_file(lib.DEFAULT_LIBRARY_PATH))
	_assert(err == OK, "default pose library loaded")
	if err != OK or lib.templates.is_empty():
		return

	var joints_r := _make_synthetic_hand(true)
	var actual_r: Dictionary = lib.match_pose(joints_r, true, "", 0.0)
	var expected_r: Dictionary = _old_path_best(lib, joints_r, true, "", 0.0)
	_assert(String(actual_r.get("name", "")) == String(expected_r.get("name", "")), "right match_pose name parity with old path")
	_assert(bool(actual_r.get("matched", false)) == bool(expected_r.get("matched", false)), "right match_pose matched parity")
	_assert(absf(float(actual_r.get("confidence", 0.0)) - float(expected_r.get("confidence", 0.0))) < 0.0001, "right match_pose confidence parity")
	_assert(absf(float(actual_r.get("difference", 0.0)) - float(expected_r.get("difference", 0.0))) < 0.0001, "right match_pose difference parity")
	_assert(String(actual_r.get("best_other", "")) == String(expected_r.get("best_other", "")), "right match_pose best_other parity")
	_assert(lib._probe_joint_positions.size() == 26 and lib._probe_tip_offsets.size() == 5 and lib._probe_finger_curls.size() == 5, "scratch probe arrays populated")

	# Repeated calls must be deterministic and reuse scratch buffers.
	var actual_r2: Dictionary = lib.match_pose(joints_r, true, "", 0.0)
	_assert(String(actual_r2.get("name", "")) == String(actual_r.get("name", "")) and absf(float(actual_r2.get("difference", 0.0)) - float(actual_r.get("difference", 0.0))) < 0.00001, "repeat match_pose deterministic")

	# Incumbent hysteresis parity.
	var incumbent: String = String(actual_r.get("name", ""))
	var actual_inc: Dictionary = lib.match_pose(joints_r, true, incumbent, 0.015)
	var expected_inc: Dictionary = _old_path_best(lib, joints_r, true, incumbent, 0.015)
	_assert(String(actual_inc.get("name", "")) == String(expected_inc.get("name", "")) and String(actual_inc.get("best_other", "")) == String(expected_inc.get("best_other", "")), "incumbent hysteresis parity")

	# Left/mirrored parity.
	var joints_l := _mirror_hand(joints_r)
	var actual_l: Dictionary = lib.match_pose(joints_l, false, "", 0.0)
	var expected_l: Dictionary = _old_path_best(lib, joints_l, false, "", 0.0)
	_assert(String(actual_l.get("name", "")) == String(expected_l.get("name", "")), "left/mirrored match_pose name parity")
	_assert(absf(float(actual_l.get("difference", 0.0)) - float(expected_l.get("difference", 0.0))) < 0.0001, "left/mirrored match_pose difference parity")

	# Self-match should be perfect.
	var probe = PoseTemplateScript.capture_from_joints(joints_r, true, "probe")
	var lib_self = PoseLibraryScript.new()
	lib_self.add_template(probe)
	var self_res: Dictionary = lib_self.match_pose(joints_r, true, "", 0.0)
	_assert(bool(self_res.get("matched", false)) and String(self_res.get("name", "")) == "probe", "self match succeeds")
	_assert(absf(float(self_res.get("confidence", 0.0)) - 1.0) < 0.0001 and absf(float(self_res.get("difference", 1.0))) < 0.0001, "self match confidence/difference perfect")

	# Invalid input rejected.
	var short_joints: Array[Vector3] = []
	var bad_res: Dictionary = lib.match_pose(short_joints, true, "", 0.0)
	_assert(not bool(bad_res.get("matched", true)), "invalid joints do not match")


func _test_body_pose_detector_state_reuse() -> void:
	var det = BodyPoseDetectorScript.new()
	det.make_default_definitions()
	_assert(det.get_definition_count() == 3, "body detector has 3 default definitions")
	_assert(det._state_active.size() == 6 and det._state_hold.size() == 6 and det._state_release.size() == 6, "body detector state arrays sized to definitions x2")

	var head_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.6, 0.0))
	var shoulder := det.estimate_shoulder(head_xf, 1)
	var up_pos := shoulder.origin + Vector3(0.0, 0.35, -0.05)

	# First evaluation (hold not yet met)
	det.evaluate_all(up_pos, Basis.IDENTITY, head_xf, 1, 0.01)
	# After enough frames with dt=0.01, ~19 frames should meet the 0.18s hold
	var held_seen := false
	for _i in range(20):
		var res := det.evaluate_all(up_pos, Basis.IDENTITY, head_xf, 1, 0.01)
		for ev in res:
			if String(ev.get("name", "")) == "hand_up" and bool(ev.get("active", false)):
				held_seen = true
				break
		if held_seen:
			break
	_assert(held_seen, "body detector reaches held state after accumulating dt")

	# Verify per-hand hysteresis isolation
	det.reset_hand(0)
	var left_res := det.evaluate_all(up_pos, Basis.IDENTITY, head_xf, 0, 0.05)
	var left_active := false
	for ev in left_res:
		if String(ev.get("name", "")) == "hand_up" and bool(ev.get("active", false)):
			left_active = true
			break
	_assert(not left_active, "reset_hand(0) cleared left-hand timers")

	# Right hand (id 1) should remain active across the reset above
	var right_res := det.evaluate_all(up_pos, Basis.IDENTITY, head_xf, 1, 0.05)
	var right_active := false
	for ev in right_res:
		if String(ev.get("name", "")) == "hand_up" and bool(ev.get("active", false)):
			right_active = true
			break
	_assert(right_active, "reset_hand(0) does not clear right-hand state")


func _test_gesture_module_throttling() -> void:
	var proc = HandInputProcessorScript.new()
	var interval: float = proc.GESTURE_MODULE_INTERVAL_SEC
	_assert(interval > 0.04 and interval < 0.07, "GESTURE_MODULE_INTERVAL_SEC in ~15-20 Hz range (got %.3fs)" % [interval])

	var stub := GestureStubManager.new()
	root.add_child(stub)
	var counter_lib = CountingLibrary.new()
	var counter_body = CountingBodyDetector.new()
	stub._pose_library = counter_lib
	stub._body_pose_detector = counter_body
	var joints := _make_synthetic_hand(true)
	var origin_xf := Transform3D.IDENTITY
	var tracker := XRHandTracker.new()

	# Template module only: first call runs immediately, then throttled.
	counter_lib.calls = 0
	proc.process_hand_gesture_modules(stub, 1, joints, origin_xf, tracker, 0.01, false, false, false, false, true, false)
	_assert(counter_lib.calls == 1, "first template evaluation runs immediately")
	_assert(proc._gesture_ever_eval[1], "first call marks hand ever-evaluated")
	for _i in range(4):
		proc.process_hand_gesture_modules(stub, 1, joints, origin_xf, tracker, 0.01, false, false, false, false, true, false)
	_assert(counter_lib.calls == 1, "template evaluation skipped before interval")
	proc.process_hand_gesture_modules(stub, 1, joints, origin_xf, tracker, 0.01, false, false, false, false, true, false)
	_assert(counter_lib.calls == 2, "template evaluation runs after accumulated interval")

	# Body module only: first call runs immediately, then throttled.
	proc._gesture_ever_eval[1] = false
	proc._gesture_last_eval[1] = 0.0
	counter_body.calls = 0
	for _i in range(12):
		proc.process_hand_gesture_modules(stub, 1, joints, origin_xf, tracker, 0.01, false, false, false, false, false, true)
	_assert(counter_body.calls == 3, "body evaluation runs at first call + ~20 Hz over 12 small frames (got %d)" % counter_body.calls)

	# Forced state (rest) evaluates immediately even below interval.
	proc._gesture_ever_eval[1] = false
	proc._gesture_last_eval[1] = 0.0
	counter_body.calls = 0
	proc.process_hand_gesture_modules(stub, 1, joints, origin_xf, tracker, 0.001, true, false, false, false, false, true)
	_assert(counter_body.calls == 1, "rest/forced state evaluates immediately")

	stub.queue_free()


func _finish() -> void:
	if _failures.is_empty():
		print("PERFORMANCE_HANDS_HOTPATH_TEST_OK (%d checks)" % _checks)
		quit(0)
	else:
		printerr("PERFORMANCE HANDS HOTPATH TEST FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)

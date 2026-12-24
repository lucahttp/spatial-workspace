extends SceneTree
## Headless CPU-path regression test for bare-hand joint buffers, gesture
## module throttling, pose-library scratch buffers and body-pose timing.
##
## Run with:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off \
##     --path godot-spatial-workspace --script res://scenes/dev/performance_hand_cpu_test.gd

const HandInputProcessor = preload("res://scripts/xr/xr_hand_input_processor.gd")
const PoseLibrary = preload("res://scripts/xr/hand_pose_library.gd")
const PoseTemplate = preload("res://scripts/xr/hand_pose_template.gd")
const BodyDetector = preload("res://scripts/xr/hand_body_pose_detector.gd")
const ActionBridge = preload("res://scripts/xr/hand_action_bridge.gd")
const HandPoseEngine = preload("res://scripts/xr/hand_pose_engine.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


class ResetStub extends RefCounted:
	var calls: int = 0

	func reset_hand(_hand: int) -> void:
		calls += 1


class JointStubMgr extends Node:
	var offsets: Array[Vector3] = []

	func _hand_joint_world_xf(origin_xf: Transform3D, _tracker: Variant, joint: int) -> Transform3D:
		var off: Vector3 = offsets[joint]
		return Transform3D(Basis.IDENTITY, origin_xf * off)


class CountingPoseLibrary extends RefCounted:
	var lib: RefCounted
	var calls: int = 0

	func _init(p_lib: RefCounted) -> void:
		lib = p_lib

	func match_pose(joints: Array[Vector3], is_right: bool, incumbent: String = "", stabilizer: float = 0.015) -> Dictionary:
		calls += 1
		return lib.call("match_pose", joints, is_right, incumbent, stabilizer)


class CountingBodyDetector extends RefCounted:
	var detector: RefCounted
	var calls: int = 0
	var last_dt: float = 0.0
	var total_dt: float = 0.0

	func _init(p_detector: RefCounted) -> void:
		detector = p_detector

	func get_definition_count() -> int:
		return int(detector.call("get_definition_count"))

	func reset_hand(hand: int) -> void:
		detector.call("reset_hand", hand)

	func evaluate_all(
		hand_pos: Vector3,
		hand_global_basis: Basis,
		head_transform: Transform3D,
		hand: int,
		dt: float = 0.016
	) -> Array[Dictionary]:
		calls += 1
		last_dt = dt
		total_dt += dt
		var raw: Array = detector.call("evaluate_all", hand_pos, hand_global_basis, head_transform, hand, dt)
		var out: Array[Dictionary] = []
		for item in raw:
			out.append(item as Dictionary)
		return out


class CountingActionBridge extends RefCounted:
	var bridge: RefCounted
	var update_calls: int = 0
	var reset_calls: int = 0
	var last_dt: float = 0.0
	var last_trigger: bool = false
	var last_grip: bool = false

	func _init(p_bridge: RefCounted) -> void:
		bridge = p_bridge

	func update_hand(
		hand: int,
		pinch_pressed: bool,
		grip_pressed: bool,
		stick: Vector2 = Vector2.ZERO,
		stick_click: bool = false,
		ax: bool = false,
		by: bool = false,
		menu: bool = false,
		dt: float = 0.016
	) -> void:
		update_calls += 1
		last_dt = dt
		last_trigger = pinch_pressed
		last_grip = grip_pressed
		bridge.call("update_hand", hand, pinch_pressed, grip_pressed, stick, stick_click, ax, by, menu, dt)

	func reset_hand(hand: int) -> void:
		reset_calls += 1
		bridge.call("reset_hand", hand)

	func is_pressed(hand: int, action: int) -> bool:
		return bool(bridge.call("is_pressed", hand, action))

	func just_released(hand: int, action: int) -> bool:
		return bool(bridge.call("just_released", hand, action))


class ProcessorStubMgr extends Node:
	enum Hand { LEFT = 0, RIGHT = 1 }

	signal hand_template_pose_changed(hand: int, pose_name: String, confidence: float)
	signal hand_body_pose_event(hand: int, pose_name: String, phase: String, event: Dictionary)
	signal hand_pose_changed(hand: int, pose_name: String, active: bool)
	signal palm_menu_toggled(hand: int, open: bool, palm_xf: Transform3D)

	var template_event_log: Array[String] = []
	var body_event_log: Array[String] = []

	var _gesture_modules_initialized: bool = true
	var _pose_library_enabled: bool = true
	var _pose_library = null
	var _body_poses_enabled: bool = true
	var _body_pose_detector = null
	var _action_bridge = null
	var _last_template_poses: Array[String] = ["", ""]
	var _last_template_confidence: Array[float] = [0.0, 0.0]
	var _last_body_poses: Array = [[], []]
	var _hand_tracking_valid: Array[bool] = [true, true]

	var wrist_world_pos: Vector3 = Vector3.ZERO
	var wrist_world_basis: Basis = Basis.IDENTITY

	var _pose_engine: RefCounted
	var _aim_stabilizer: RefCounted
	var _microgesture_engine: RefCounted
	var _hand_pinch_gap_m: Array[float] = [0.10, 0.10]
	var _hand_pre_pinch_factor: Array[float] = [0.0, 0.0]
	var _aim_latched: Array[bool] = [false, false]
	var _last_microgesture_scroll: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
	var _hand_pinch_strength: Array[float] = [0.0, 0.0]
	var _hand_grab_points: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var _hand_index_extended: Array[bool] = [false, false]
	var _hand_pointer_armed: Array[bool] = [false, false]
	var _hand_pointer_arm_timer: Array[float] = [0.0, 0.0]
	var _hand_pointer_disarm_timer: Array[float] = [0.0, 0.0]
	var _hand_pointer_pointing: Array[bool] = [false, false]
	var _hand_index_aim_blend: Array[float] = [0.0, 0.0]
	var _hand_thumb_tap_pulse_timer: Array[float] = [0.0, 0.0]
	var _hand_cached_index_ray_dir: Array[Vector3] = [Vector3.FORWARD, Vector3.FORWARD]
	var _hand_cached_index_ray_origin: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var _grip_just_pressed: Array[bool] = [false, false]
	var _trigger_just_pressed: Array[bool] = [false, false]
	var _grip_down: Array[bool] = [false, false]
	var _trigger_down: Array[bool] = [false, false]
	var _grip_owners: Array = [null, null]
	var _pinch_owners: Array = [null, null]
	var _hand_in_rest_zone: Array[bool] = [false, false]
	var _hand_occluded_by_other: Array[bool] = [false, false]
	var _overlap_hold_timer: Array[float] = [0.0, 0.0]
	var _has_clean_hand_pos: Array[bool] = [false, false]
	var _hand_reacquire_frames: Array[int] = [0, 0]
	var _aim_spike_frames: Array[int] = [0, 0]
	var _palm_up_pending: Array[bool] = [false, false]
	var _hand_pose_names: Array[String] = ["idle", "idle"]
	var _hand_palm_menu_active: Array[bool] = [false, false]
	var _hand_palm_transforms: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
	var _interaction_router = null

	func _init() -> void:
		_pose_engine = ResetStub.new()
		_aim_stabilizer = ResetStub.new()
		_microgesture_engine = ResetStub.new()
		hand_template_pose_changed.connect(_on_template_event)
		hand_body_pose_event.connect(_on_body_event)

	func _xr_camera() -> XRCamera3D:
		return null

	func _hand_joint_world_xf(_origin_xf: Transform3D, _tracker: Variant, _joint: int) -> Transform3D:
		return Transform3D(wrist_world_basis, wrist_world_pos)

	func _on_template_event(_hand: int, pose_name: String, _confidence: float) -> void:
		template_event_log.append(pose_name)

	func _on_body_event(_hand: int, pose_name: String, phase: String, _event: Dictionary) -> void:
		body_event_log.append(pose_name + ":" + phase)


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[HAND CPU FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	_test_typed_joint_buffer_reuse()
	_test_pose_library_scratch_buffers()
	_test_body_pose_detector_timings()
	_test_processor_throttle_and_action_bridge()
	if _failures.is_empty():
		print("PERFORMANCE_HAND_CPU_TEST_OK: %d checks passed" % _checks)
		quit(0)
	else:
		printerr("PERFORMANCE_HAND_CPU_TEST_FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _dup_joints(joints: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	out.resize(joints.size())
	for i in range(joints.size()):
		out[i] = joints[i]
	return out


func _find_event(events: Array[Dictionary], pose_name: String) -> Dictionary:
	for ev in events:
		if String(ev.get("name", "")) == pose_name:
			return ev
	return {}


# --- Test 1: typed joint buffers reused without alloc/errors ----------------

func _test_typed_joint_buffer_reuse() -> void:
	var proc = HandInputProcessor.new()
	var mgr := JointStubMgr.new()
	for j in range(HandPoseEngine.JOINT_COUNT):
		mgr.offsets.append(Vector3(0.01 * float(j), 0.02 * float(j), -0.03 * float(j)))
	var origin_xf := Transform3D(Basis.IDENTITY, Vector3(1.0, 2.0, 3.0))

	var buf_l: Array[Vector3] = proc._get_hand_joint_buf(0)
	var buf_r: Array[Vector3] = proc._get_hand_joint_buf(1)
	_assert(buf_l.size() == HandPoseEngine.JOINT_COUNT, "left joint buffer sized to 26 (got %d)" % buf_l.size())
	_assert(buf_r.size() == HandPoseEngine.JOINT_COUNT, "right joint buffer sized to 26 (got %d)" % buf_r.size())
	_assert(is_same(buf_l, proc._get_hand_joint_buf(0)), "left joint buffer returns the same Array instance every call")
	_assert(is_same(buf_r, proc._get_hand_joint_buf(1)), "right joint buffer returns the same Array instance every call")
	_assert(not is_same(buf_l, buf_r), "left and right joint buffers are distinct instances")
	_assert(buf_l.is_typed() and buf_l.get_typed_builtin() == TYPE_VECTOR3, "left joint buffer is typed Array[Vector3]")
	_assert(buf_r.is_typed() and buf_r.get_typed_builtin() == TYPE_VECTOR3, "right joint buffer is typed Array[Vector3]")

	var res_l: Array[Vector3] = proc.read_hand_joints_into(mgr, origin_xf, null, proc._get_hand_joint_buf(0))
	_assert(is_same(res_l, buf_l), "read_hand_joints_into returns the exact passed left buffer instance")
	var left_ok: bool = true
	for j in range(HandPoseEngine.JOINT_COUNT):
		if res_l[j].distance_to(origin_xf * mgr.offsets[j]) > 1e-5:
			left_ok = false
	_assert(left_ok, "left joint origins match all 26 expected transforms")

	for j in range(HandPoseEngine.JOINT_COUNT):
		mgr.offsets[j] = Vector3(-0.01 * float(j), 0.03 * float(j), 0.02 * float(j) + 0.5)
	var res_r: Array[Vector3] = proc.read_hand_joints_into(mgr, origin_xf, null, proc._get_hand_joint_buf(1))
	_assert(is_same(res_r, buf_r), "read_hand_joints_into returns the exact passed right buffer instance")
	var right_ok: bool = true
	for j in range(HandPoseEngine.JOINT_COUNT):
		if res_r[j].distance_to(origin_xf * mgr.offsets[j]) > 1e-5:
			right_ok = false
	_assert(right_ok, "right joint origins match all 26 expected transforms")
	var left_untouched: bool = true
	for j in range(HandPoseEngine.JOINT_COUNT):
		if res_l[j].distance_to(origin_xf * Vector3(0.01 * float(j), 0.02 * float(j), -0.03 * float(j))) > 1e-5:
			left_untouched = false
	_assert(left_untouched, "reading right hand does not overwrite the left buffer")

	# Repeated calls on both hands stay on the same typed instances and update values.
	for _call in range(4):
		for j in range(HandPoseEngine.JOINT_COUNT):
			mgr.offsets[j] = Vector3(0.02 * float(j) + 0.1, -0.01 * float(j), 0.04 * float(j))
		var again_l: Array[Vector3] = proc.read_hand_joints_into(mgr, origin_xf, null, proc._get_hand_joint_buf(0))
		var again_r: Array[Vector3] = proc.read_hand_joints_into(mgr, origin_xf, null, proc._get_hand_joint_buf(1))
		_assert(is_same(again_l, buf_l), "repeated left reads reuse the same typed buffer")
		_assert(is_same(again_r, buf_r), "repeated right reads reuse the same typed buffer")
		_assert(again_l.size() == HandPoseEngine.JOINT_COUNT and again_r.size() == HandPoseEngine.JOINT_COUNT, "buffers stay sized to 26 across repeated reads")
		var exact: bool = true
		for j in range(HandPoseEngine.JOINT_COUNT):
			var expected: Vector3 = origin_xf * Vector3(0.02 * float(j) + 0.1, -0.01 * float(j), 0.04 * float(j))
			if again_l[j].distance_to(expected) > 1e-5 or again_r[j].distance_to(expected) > 1e-5:
				exact = false
		_assert(exact, "repeated reads fill all 26 joints accurately")

	# Compat read_hand_joints still allocates a fresh typed array per call.
	var fresh_a: Array[Vector3] = proc.read_hand_joints(mgr, origin_xf, null)
	var fresh_b: Array[Vector3] = proc.read_hand_joints(mgr, origin_xf, null)
	_assert(fresh_a.size() == HandPoseEngine.JOINT_COUNT, "read_hand_joints returns 26 joints")
	_assert(not is_same(fresh_a, fresh_b), "read_hand_joints allocates a new array per call")
	_assert(not is_same(fresh_a, buf_l) and not is_same(fresh_a, buf_r), "read_hand_joints does not alias internal buffers")
	var fresh_ok: bool = true
	for j in range(HandPoseEngine.JOINT_COUNT):
		var expected2: Vector3 = origin_xf * Vector3(0.02 * float(j) + 0.1, -0.01 * float(j), 0.04 * float(j))
		if fresh_a[j].distance_to(expected2) > 1e-5:
			fresh_ok = false
	_assert(fresh_ok, "read_hand_joints origins match expected joints")
	mgr.free()


# --- Test 2: pose library scratch buffers without drift ---------------------

func _test_pose_library_scratch_buffers() -> void:
	var lib = PoseLibrary.make_default_library()
	_assert(lib.templates.size() == 8, "default pose library has 8 templates (got %d)" % lib.templates.size())
	var specs: Array = PoseLibrary._default_pose_specs()
	var spec_by_name: Dictionary = {}
	for spec_var in specs:
		var spec: Dictionary = spec_var
		spec_by_name[String(spec.get("name", ""))] = spec
	var open_spec: Dictionary = spec_by_name["open_palm"]
	var fist_spec: Dictionary = spec_by_name["fist"]
	var open_joints: Array[Vector3] = PoseLibrary._synthetic_pose_joints(open_spec)
	var fist_joints: Array[Vector3] = PoseLibrary._synthetic_pose_joints(fist_spec)

	_assert(lib._probe_joint_positions.is_empty() and lib._probe_tip_offsets.is_empty() and lib._probe_finger_curls.is_empty(), "scratch buffers start empty")

	var res_open: Dictionary = lib.match_pose(open_joints, true, "", 0.0)
	_assert(bool(res_open.get("matched", false)) and String(res_open.get("name", "")) == "open_palm", "open pose matches open_palm template")
	_assert(lib._probe_joint_positions.size() == 26, "probe joint scratch buffer sized 26")
	_assert(lib._probe_tip_offsets.size() == 5, "probe tip scratch buffer sized 5")
	_assert(lib._probe_finger_curls.size() == 5, "probe curl scratch buffer sized 5")

	var probe_pos_before: PackedVector3Array = lib._probe_joint_positions
	var probe_tips_before: PackedVector3Array = lib._probe_tip_offsets
	var probe_curls_before: PackedFloat32Array = lib._probe_finger_curls

	# Expected features computed independently into fresh arrays.
	var exp_pos: PackedVector3Array = PackedVector3Array()
	var exp_tips: PackedVector3Array = PackedVector3Array()
	var exp_curls: PackedFloat32Array = PackedFloat32Array()
	_assert(PoseLibrary.capture_features_into(open_joints, true, exp_pos, exp_tips, exp_curls), "capture_features_into computes reference open features")
	var probe_matches: bool = true
	for i in range(26):
		if lib._probe_joint_positions[i].distance_to(exp_pos[i]) > 1e-6:
			probe_matches = false
	for i in range(5):
		if lib._probe_tip_offsets[i].distance_to(exp_tips[i]) > 1e-6:
			probe_matches = false
		if absf(lib._probe_finger_curls[i] - exp_curls[i]) > 1e-6:
			probe_matches = false
	_assert(probe_matches, "probe scratch contents match independent capture_features_into output")

	var base_conf: float = float(res_open.get("confidence", 0.0))
	var base_diff: float = float(res_open.get("difference", 0.0))

	# Alternate poses; scratch buffers must not drift or grow.
	var res_fist: Dictionary = lib.match_pose(fist_joints, true, "", 0.0)
	_assert(bool(res_fist.get("matched", false)) and String(res_fist.get("name", "")) == "fist", "fist pose matches fist template")
	var res_open_again: Dictionary = lib.match_pose(open_joints, true, "", 0.0)
	_assert(String(res_open_again.get("name", "")) == "open_palm", "repeat open match selects open_palm")
	_assert(absf(float(res_open_again.get("confidence", 0.0)) - base_conf) < 1e-6, "repeat open confidence has no drift")
	_assert(absf(float(res_open_again.get("difference", 0.0)) - base_diff) < 1e-6, "repeat open difference has no drift")
	_assert(lib._probe_joint_positions.size() == 26 and lib._probe_tip_offsets.size() == 5 and lib._probe_finger_curls.size() == 5, "scratch buffers stay sized after repeated matches")
	_assert(is_same(lib._probe_joint_positions, probe_pos_before), "probe joint scratch buffer instance is reused")
	_assert(is_same(lib._probe_tip_offsets, probe_tips_before), "probe tip scratch buffer instance is reused")
	_assert(is_same(lib._probe_finger_curls, probe_curls_before), "probe curl scratch buffer instance is reused")
	var drift_ok: bool = true
	for i in range(26):
		if lib._probe_joint_positions[i].distance_to(exp_pos[i]) > 1e-6:
			drift_ok = false
	for i in range(5):
		if lib._probe_tip_offsets[i].distance_to(exp_tips[i]) > 1e-6:
			drift_ok = false
		if absf(lib._probe_finger_curls[i] - exp_curls[i]) > 1e-6:
			drift_ok = false
	_assert(drift_ok, "scratch contents return to the exact open features with no drift")

	# Mirroring: left-hand mirrored pose matches mirrored right-hand templates
	# and the mirror cache stays stable across repeated calls.
	var left_joints: Array[Vector3] = _dup_joints(open_joints)
	for i in range(left_joints.size()):
		var p: Vector3 = left_joints[i]
		left_joints[i] = Vector3(-p.x, p.y, p.z)
	var left_res: Dictionary = lib.match_pose(left_joints, false, "", 0.0)
	_assert(bool(left_res.get("matched", false)), "left mirrored joints match")
	_assert(String(left_res.get("name", "")) == "open_palm", "left mirrored match selects open_palm (got '%s')" % String(left_res.get("name", "")))
	_assert(lib._mirror_cache.size() == lib.templates.size(), "mirror cache populated for all right-hand templates (got %d)" % lib._mirror_cache.size())
	var left_conf: float = float(left_res.get("confidence", 0.0))
	var left_diff: float = float(left_res.get("difference", 0.0))
	var left_res_again: Dictionary = lib.match_pose(left_joints, false, "", 0.0)
	_assert(String(left_res_again.get("name", "")) == "open_palm", "repeat left mirrored match stays open_palm")
	_assert(absf(float(left_res_again.get("confidence", 0.0)) - left_conf) < 1e-6, "mirrored confidence stable across repeat")
	_assert(absf(float(left_res_again.get("difference", 0.0)) - left_diff) < 1e-6, "mirrored difference stable across repeat")
	_assert(lib._mirror_cache.size() == lib.templates.size(), "mirror cache size stays stable")

	# Stabilizer hysteresis: incumbent pose wins while within stabilizer margin,
	# and the closest fresh pose wins when stabilizer is zero.
	var stab_lib = PoseLibrary.new()
	var base_joints: Array[Vector3] = _dup_joints(open_joints)
	var nudged: Array[Vector3] = _dup_joints(open_joints)
	var nudge := Vector3(0.004, 0.0, 0.0)
	nudged[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = nudged[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] + nudge
	nudged[XRHandTracker.HAND_JOINT_THUMB_TIP] = nudged[XRHandTracker.HAND_JOINT_THUMB_TIP] + nudge
	nudged[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL] = nudged[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL] + nudge
	var template_a = PoseTemplate.capture_from_joints(base_joints, true, "pose_a")
	var template_b = PoseTemplate.capture_from_joints(nudged, true, "pose_b")
	_assert(template_a != null and template_b != null, "stabilizer test templates capture successfully")
	_assert(stab_lib.add_template(template_a) and stab_lib.add_template(template_b), "stabilizer test templates added")
	var closest: Dictionary = stab_lib.match_pose(nudged, true, "", 0.0)
	_assert(String(closest.get("name", "")) == "pose_b", "nearest template wins without incumbent (got '%s')" % String(closest.get("name", "")))
	var incumbent_kept: Dictionary = stab_lib.match_pose(nudged, true, "pose_a", 0.05)
	_assert(String(incumbent_kept.get("name", "")) == "pose_a", "stabilizer keeps incumbent pose within margin (got '%s')" % String(incumbent_kept.get("name", "")))
	_assert(String(incumbent_kept.get("best_other", "")) == "pose_b", "stabilizer reports runner-up best_other")
	var incumbent_dropped: Dictionary = stab_lib.match_pose(nudged, true, "pose_a", 0.0)
	_assert(String(incumbent_dropped.get("name", "")) == "pose_b", "zero stabilizer drops incumbent for closest pose (got '%s')" % String(incumbent_dropped.get("name", "")))


# --- Test 3: body pose detector parallel arrays and timing ------------------

func _test_body_pose_detector_timings() -> void:
	var det = BodyDetector.new()
	det.min_hold_sec = 0.15
	det.release_sec = 0.10
	det.make_default_definitions()
	_assert(det.get_definition_count() == 3, "body detector default definition count is 3")
	_assert(det._state_active.size() == 6, "parallel state active array has definition_count*2 slots")
	_assert(det._state_hold.size() == 6, "parallel state hold array has definition_count*2 slots")
	_assert(det._state_release.size() == 6, "parallel state release array has definition_count*2 slots")
	_assert(det._state_hold is PackedFloat32Array and det._state_release is PackedFloat32Array, "hold/release timers stored in PackedFloat32Array")

	var head_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.6, 0.0))
	var shoulder_r: Transform3D = BodyDetector.estimate_shoulder(head_xf, 1)
	var shoulder_l: Transform3D = BodyDetector.estimate_shoulder(head_xf, 0)
	var up_r: Vector3 = shoulder_r.origin + Vector3(0.0, 0.35, -0.05)
	var down_r: Vector3 = shoulder_r.origin + Vector3(0.0, -0.30, -0.05)
	var up_l: Vector3 = shoulder_l.origin + Vector3(0.0, 0.35, -0.05)
	var dt: float = 0.05

	# Hold frames: 0.05, 0.10 (< 0.15), then 0.15 triggers started.
	var f1: Array[Dictionary] = det.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
	var e1: Dictionary = _find_event(f1, "hand_up")
	_assert(bool(e1.get("fulfilled", false)), "hand_up fulfilled at raised position")
	_assert(not bool(e1.get("active", false)) and not bool(e1.get("started", false)), "hand_up inactive before min_hold_sec")
	_assert(absf(float(e1.get("progress", -1.0)) - (0.05 / 0.15)) < 1e-4, "hold progress after 0.05s matches dt/min_hold_sec")
	var f2: Array[Dictionary] = det.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
	var e2: Dictionary = _find_event(f2, "hand_up")
	_assert(not bool(e2.get("active", false)) and not bool(e2.get("started", false)), "hand_up still inactive at 0.10s")
	_assert(absf(float(e2.get("progress", -1.0)) - (0.10 / 0.15)) < 1e-4, "hold progress after 0.10s matches dt/min_hold_sec")
	var f3: Array[Dictionary] = det.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
	var e3: Dictionary = _find_event(f3, "hand_up")
	_assert(bool(e3.get("active", false)) and bool(e3.get("started", false)), "hand_up starts exactly at min_hold_sec (0.15s, 3rd frame)")
	_assert(not bool(e3.get("held", false)) and not bool(e3.get("ended", false)), "started frame is not held/ended")
	_assert(absf(float(e3.get("progress", -1.0)) - 1.0) < 1e-4, "active started progress is 1.0")
	var f4: Array[Dictionary] = det.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
	var e4: Dictionary = _find_event(f4, "hand_up")
	_assert(bool(e4.get("active", false)) and bool(e4.get("held", false)) and not bool(e4.get("started", false)), "next active frame emits held only")

	# Release: 0.05 (< 0.10) stays active, 0.10 ends exactly.
	var f5: Array[Dictionary] = det.evaluate_all(down_r, Basis.IDENTITY, head_xf, 1, dt)
	var e5: Dictionary = _find_event(f5, "hand_up")
	_assert(not bool(e5.get("fulfilled", false)), "hand_up not fulfilled when hand lowered")
	_assert(bool(e5.get("active", false)) and bool(e5.get("held", false)) and not bool(e5.get("ended", false)), "hand_up stays active during release window")
	_assert(absf(float(e5.get("progress", -1.0)) - 0.5) < 1e-4, "release progress after 0.05s is 0.5")
	var f6: Array[Dictionary] = det.evaluate_all(down_r, Basis.IDENTITY, head_xf, 1, dt)
	var e6: Dictionary = _find_event(f6, "hand_up")
	_assert(not bool(e6.get("active", false)) and bool(e6.get("ended", false)) and not bool(e6.get("held", false)), "hand_up ends exactly at release_sec (0.10s, 2nd release frame)")
	_assert(float(e6.get("progress", -1.0)) == 0.0, "ended frame progress resets to 0")

	# reset_hand clears only the requested hand's hysteresis.
	var det2 = BodyDetector.new()
	det2.min_hold_sec = 0.15
	det2.release_sec = 0.10
	det2.make_default_definitions()
	for _i in range(3):
		det2.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
		det2.evaluate_all(up_l, Basis.IDENTITY, head_xf, 0, dt)
	var pre_left: Dictionary = _find_event(det2.evaluate_all(up_l, Basis.IDENTITY, head_xf, 0, dt), "hand_up")
	_assert(bool(pre_left.get("active", false)), "left hand active before reset_hand")
	det2.reset_hand(0)
	var after_left: Dictionary = _find_event(det2.evaluate_all(up_l, Basis.IDENTITY, head_xf, 0, dt), "hand_up")
	_assert(not bool(after_left.get("active", false)) and not bool(after_left.get("started", false)), "reset_hand(0) clears left hand hysteresis")
	_assert(absf(float(after_left.get("progress", -1.0)) - (0.05 / 0.15)) < 1e-4, "left hand restarts hold progress after reset_hand(0)")
	var after_right: Dictionary = _find_event(det2.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt), "hand_up")
	_assert(bool(after_right.get("active", false)) and bool(after_right.get("held", false)), "reset_hand(0) leaves right hand hysteresis intact")

	# clear_definitions + add_definition rebuild parallel state arrays cleanly.
	det2.clear_definitions()
	_assert(det2.get_definition_count() == 0, "clear_definitions removes all definitions")
	_assert(det2._state_active.is_empty() and det2._state_hold.is_empty() and det2._state_release.is_empty(), "clear_definitions clears parallel state arrays")
	var custom = BodyDetector.XRHandBodyPoseDefinition.new()
	custom.pose_name = "custom_up"
	custom.hand = 1
	custom.check_type = BodyDetector.XRHandBodyPoseDefinition.CheckType.STANDARD_OR_MIRRORED
	custom.vertical_min_deg = 25.0
	custom.vertical_max_deg = 90.0
	custom.horizontal_min_deg = -60.0
	custom.horizontal_max_deg = 60.0
	det2.add_definition(custom)
	_assert(det2.get_definition_count() == 1, "add_definition registers one definition")
	_assert(det2._state_active.size() == 2 and det2._state_hold.size() == 2 and det2._state_release.size() == 2, "add_definition sizes parallel arrays to count*2")
	_assert(not bool(det2._state_active[0]) and not bool(det2._state_active[1]) and float(det2._state_hold[1]) == 0.0 and float(det2._state_release[1]) == 0.0, "new definition state slots start inactive with zero timers")
	var custom_idle: Array[Dictionary] = det2.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
	_assert(custom_idle.size() == 1 and String((custom_idle[0] as Dictionary).get("name", "")) == "custom_up", "evaluate_all returns only newly added definition")
	det2.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
	var custom_started: Array[Dictionary] = det2.evaluate_all(up_r, Basis.IDENTITY, head_xf, 1, dt)
	var custom_ev: Dictionary = (custom_started[0] as Dictionary) if custom_started.size() > 0 else {}
	_assert(bool(custom_ev.get("started", false)), "rebuilt custom definition starts at min_hold_sec")


# --- Test 4: processor gesture module throttling + action bridge ------------

func _test_processor_throttle_and_action_bridge() -> void:
	var proc = HandInputProcessor.new()
	var mgr := ProcessorStubMgr.new()
	var real_lib = PoseLibrary.make_default_library()
	var pose_counter = CountingPoseLibrary.new(real_lib)
	var real_body = BodyDetector.new()
	real_body.min_hold_sec = 0.18
	real_body.release_sec = 0.12
	real_body.make_default_definitions()
	var body_counter = CountingBodyDetector.new(real_body)
	var real_bridge = ActionBridge.new()
	real_bridge.configure(0.15, 0.05)
	var bridge_counter = CountingActionBridge.new(real_bridge)
	mgr._gesture_modules_initialized = true
	mgr._pose_library = pose_counter
	mgr._body_pose_detector = body_counter
	mgr._action_bridge = bridge_counter
	mgr._hand_tracking_valid[0] = true
	mgr._hand_tracking_valid[1] = true

	var specs: Array = PoseLibrary._default_pose_specs()
	var spec_by_name: Dictionary = {}
	for spec_var in specs:
		var spec: Dictionary = spec_var
		spec_by_name[String(spec.get("name", ""))] = spec
	var open_spec: Dictionary = spec_by_name["open_palm"]
	var open_joints: Array[Vector3] = PoseLibrary._synthetic_pose_joints(open_spec)
	var origin_xf := Transform3D.IDENTITY

	# Body detector head at origin with no camera; raised right wrist above shoulder.
	var head_xf := Transform3D(Basis.IDENTITY, Vector3.ZERO)
	var shoulder_r: Transform3D = BodyDetector.estimate_shoulder(head_xf, 1)
	var up_r: Vector3 = shoulder_r.origin + Vector3(0.0, 0.35, -0.05)
	var down_r: Vector3 = shoulder_r.origin + Vector3(0.0, -0.30, -0.05)
	mgr.wrist_world_pos = up_r
	mgr.wrist_world_basis = Basis.IDENTITY

	# First call: template + body evaluate and action bridge updates.
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, true, false)
	_assert(pose_counter.calls == 1, "first call evaluates template pose (got %d)" % pose_counter.calls)
	_assert(body_counter.calls == 1, "first call evaluates body pose (got %d)" % body_counter.calls)
	_assert(bridge_counter.update_calls == 1, "first call updates action bridge (got %d)" % bridge_counter.update_calls)
	_assert(bridge_counter.last_trigger and not bridge_counter.last_grip, "first call forwards trigger to action bridge")
	_assert(bridge_counter.is_pressed(1, ActionBridge.Action.TRIGGER), "action bridge TRIGGER pressed on first call")
	_assert(mgr._last_template_poses[1] == "open_palm", "first call sets template pose to open_palm (got '%s')" % mgr._last_template_poses[1])
	_assert(mgr.template_event_log.size() > 0 and mgr.template_event_log[0] == "open_palm", "first call emits template pose channel")
	_assert(absf(body_counter.last_dt - 0.016) < 1e-5, "first call body eval_dt is the first delta (got %.6f)" % body_counter.last_dt)
	_assert(not mgr.body_event_log.has("hand_up:started"), "body hand_up not started on first call")

	# Throttled frame: modules skipped but action bridge still updates (release).
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(pose_counter.calls == 1, "throttled frame skips template evaluation")
	_assert(body_counter.calls == 1, "throttled frame skips body evaluation")
	_assert(bridge_counter.update_calls == 2, "throttled frame still updates action bridge (got %d)" % bridge_counter.update_calls)
	_assert(not bridge_counter.last_trigger, "throttled frame forwards released trigger to action bridge")
	_assert(not bridge_counter.is_pressed(1, ActionBridge.Action.TRIGGER), "action bridge clears TRIGGER on throttled frame")
	_assert(bridge_counter.just_released(1, ActionBridge.Action.TRIGGER), "action bridge emits TRIGGER release on throttled frame")

	# Two more sub-interval frames accumulate to 0.048 (< 0.05) and stay throttled.
	for _i in range(2):
		proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(pose_counter.calls == 1 and body_counter.calls == 1, "sub-interval accumulated calls remain throttled")
	_assert(absf(proc._gesture_last_eval[1] - 0.048) < 1e-4, "throttle accumulator equals 3*0.016=0.048 (got %.6f)" % proc._gesture_last_eval[1])
	_assert(bridge_counter.update_calls == 4, "action bridge updated on every throttled frame (got %d)" % bridge_counter.update_calls)

	# Next frame crosses 0.05s and passes the accumulated eval_dt (0.064).
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(pose_counter.calls == 2, "frame 5 crossing interval evaluates template (got %d)" % pose_counter.calls)
	_assert(body_counter.calls == 2, "frame 5 crossing interval evaluates body pose (got %d)" % body_counter.calls)
	_assert(absf(body_counter.last_dt - 0.064) < 1e-4, "frame 5 passes accumulated eval_dt 0.064 (got %.6f)" % body_counter.last_dt)
	_assert(absf(proc._gesture_last_eval[1]) < 1e-6, "throttle accumulator resets after evaluation")
	_assert(absf(body_counter.total_dt - 0.080) < 1e-4, "body detector accumulated 0.080s wall time after frame 5 (got %.6f)" % body_counter.total_dt)
	_assert(not mgr.body_event_log.has("hand_up:started"), "body hand_up not started by frame 5")

	# Frames 6..12: next eval at frame 9, still below 0.18s hold.
	for _frame in range(6, 13):
		proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(body_counter.calls == 3, "body evaluated at frames 1, 5 and 9 only (got %d)" % body_counter.calls)
	_assert(absf(body_counter.total_dt - 0.144) < 1e-4, "body detector accumulated 0.144s wall time by frame 12 (got %.6f)" % body_counter.total_dt)
	_assert(not mgr.body_event_log.has("hand_up:started"), "body hand_up not started before 0.18s hold")

	# Frame 13 reaches 0.208s accumulated and must trigger started (old delta bug needed ~0.72s).
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(body_counter.calls == 4, "frame 13 is the 4th body evaluation (got %d)" % body_counter.calls)
	_assert(absf(body_counter.total_dt - 0.208) < 1e-4, "body detector accumulated 0.208s wall time by frame 13 (got %.6f)" % body_counter.total_dt)
	_assert(mgr.body_event_log.has("hand_up:started"), "hand_up started at 0.208s accumulated wall time, not 3.5x slow")
	var last_body_events: Array = mgr._last_body_poses[1]
	var started_ev: Dictionary = {}
	for ev_var in last_body_events:
		var ev: Dictionary = ev_var
		if String(ev.get("name", "")) == "hand_up":
			started_ev = ev
	_assert(bool(started_ev.get("started", false)), "frame 13 body result flags hand_up started")

	# Release timing uses accumulated dt too: keep held in text, not long forms.
	# Release needs 0.12s: frame 17 passes 0.064s (held), frame 21 ends.
	mgr.wrist_world_pos = down_r
	for _i in range(3):
		proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(body_counter.calls == 4, "first 3 release frames remain throttled")
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(body_counter.calls == 5, "frame 17 evaluates body during release")
	_assert(absf(body_counter.last_dt - 0.064) < 1e-4, "release eval receives accumulated eval_dt 0.064")
	_assert(not mgr.body_event_log.has("hand_up:ended"), "hand_up does not end at 0.064s release (< 0.12s)")
	for _i in range(3):
		proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(body_counter.calls == 5, "release frames 18..20 remain throttled")
	_assert(not mgr.body_event_log.has("hand_up:ended"), "hand_up does not end before release_sec")
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(body_counter.calls == 6, "frame 21 evaluates body at release_sec")
	_assert(absf(body_counter.last_dt - 0.064) < 1e-4, "frame 21 release eval dt is 0.064")
	_assert(mgr.body_event_log.has("hand_up:ended"), "hand_up ends after 0.128s release at frame 21")

	# in_rest forces immediate module evaluation and clears template pose even on a sub-interval frame.
	var pose_calls_before: int = pose_counter.calls
	var body_calls_before: int = body_counter.calls
	var bridge_calls_before: int = bridge_counter.update_calls
	_assert(mgr._last_template_poses[1] == "open_palm", "template pose still open_palm before rest clear")
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, true, false, false, false)
	_assert(mgr._last_template_poses[1] == "", "in_rest clears template pose immediately")
	_assert(mgr.template_event_log[mgr.template_event_log.size() - 1] == "", "in_rest emits empty template pose event")
	_assert(pose_counter.calls == pose_calls_before, "in_rest clear bypasses template matching")
	_assert(body_counter.calls == body_calls_before + 1, "in_rest forces immediate body evaluation")
	_assert(absf(body_counter.last_dt - 0.016) < 1e-4, "in_rest forced body eval uses accumulated dt 0.016")
	_assert(bridge_counter.update_calls == bridge_calls_before + 1, "in_rest still updates action bridge")
	_assert(absf(proc._gesture_last_eval[1]) < 1e-6, "in_rest forced eval resets throttle accumulator")

	# Re-establish template pose, then occluded forces immediate clear the same way.
	mgr.wrist_world_pos = up_r
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.06, false, false, false, false)
	_assert(mgr._last_template_poses[1] == "open_palm", "template pose re-established after rest")
	pose_calls_before = pose_counter.calls
	body_calls_before = body_counter.calls
	bridge_calls_before = bridge_counter.update_calls
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, true, false, false)
	_assert(mgr._last_template_poses[1] == "", "occluded clears template pose immediately")
	_assert(mgr.template_event_log[mgr.template_event_log.size() - 1] == "", "occluded emits empty template pose event")
	_assert(pose_counter.calls == pose_calls_before, "occluded clear bypasses template matching")
	_assert(body_counter.calls == body_calls_before + 1, "occluded forces immediate body evaluation")
	_assert(absf(body_counter.last_dt - 0.016) < 1e-4, "occluded forced body eval uses accumulated dt 0.016")
	_assert(bridge_counter.update_calls == bridge_calls_before + 1, "occluded still updates action bridge")
	_assert(absf(proc._gesture_last_eval[1]) < 1e-6, "occluded forced eval resets throttle accumulator")

	# reset_bare_hand_state resets gesture eval guards and accumulator.
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(absf(proc._gesture_last_eval[1] - 0.016) < 1e-4, "throttled call accumulates 0.016 before reset")
	_assert(proc._gesture_ever_eval[1], "gesture_ever_eval true before reset")
	var reset_before: int = bridge_counter.reset_calls
	proc.reset_bare_hand_state(mgr, 1)
	_assert(not proc._gesture_ever_eval[1], "reset_bare_hand_state clears _gesture_ever_eval")
	_assert(proc._gesture_last_eval[1] == 0.0, "reset_bare_hand_state clears _gesture_last_eval")
	_assert(not mgr._hand_tracking_valid[1], "reset_bare_hand_state marks hand tracking invalid")
	_assert(mgr._last_body_poses[1].is_empty(), "reset_bare_hand_state clears cached body poses")
	_assert(bridge_counter.reset_calls == reset_before + 1, "reset_bare_hand_state resets action bridge")

	# After reset the next call force-evaluates even with a sub-interval dt.
	mgr._hand_tracking_valid[1] = true
	pose_calls_before = pose_counter.calls
	body_calls_before = body_counter.calls
	bridge_calls_before = bridge_counter.update_calls
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.016, false, false, false, false)
	_assert(proc._gesture_ever_eval[1], "call after reset marks gesture_ever_eval true")
	_assert(pose_counter.calls == pose_calls_before + 1, "first call after reset force-evaluates template")
	_assert(body_counter.calls == body_calls_before + 1, "first call after reset force-evaluates body")
	_assert(absf(proc._gesture_last_eval[1]) < 1e-6, "first call after reset resets throttle accumulator")
	_assert(bridge_counter.update_calls == bridge_calls_before + 1, "first call after reset updates action bridge")
	_assert(mgr._last_template_poses[1] == "open_palm", "first call after reset restores template pose")

	# run_template=false + run_body=false: modules skip, action bridge still runs.
	pose_calls_before = pose_counter.calls
	body_calls_before = body_counter.calls
	bridge_calls_before = bridge_counter.update_calls
	proc.process_hand_gesture_modules(mgr, 1, open_joints, origin_xf, null, 0.10, false, false, true, true, false, false)
	_assert(pose_counter.calls == pose_calls_before and body_counter.calls == body_calls_before, "disabled modules skip template and body evaluation")
	_assert(bridge_counter.update_calls == bridge_calls_before + 1, "action bridge runs even with template and body disabled")
	_assert(bridge_counter.last_trigger and bridge_counter.last_grip, "disabled modules still forward trigger and grip to action bridge")
	_assert(bridge_counter.is_pressed(1, ActionBridge.Action.TRIGGER) and bridge_counter.is_pressed(1, ActionBridge.Action.GRIP), "disabled modules still press TRIGGER and GRIP")

	# Invalid hand index returns without touching action bridge or estimator.
	bridge_calls_before = bridge_counter.update_calls
	pose_calls_before = pose_counter.calls
	body_calls_before = body_counter.calls
	proc.process_hand_gesture_modules(mgr, 2, open_joints, origin_xf, null, 0.10, false, false, true, true)
	proc.process_hand_gesture_modules(mgr, -1, open_joints, origin_xf, null, 0.10, false, false, true, true)
	_assert(bridge_counter.update_calls == bridge_calls_before, "invalid hand index skips action bridge")
	_assert(pose_counter.calls == pose_calls_before and body_counter.calls == body_calls_before, "invalid hand index skips modules")
	mgr.free()

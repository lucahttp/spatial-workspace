extends SceneTree
## Headless gesture subsystem test suite (no main.tscn dependency).
## Covers: XRHandGeometry, XRHandPoseEngine regression, XRHandGestureState,
## XRHandMicrogestureEngine + MLP weight loader, XRHandPoseTemplate/Library,
## XRHandPoseRecorder, XRHandGestureDatasetLogger, XRHandBodyPoseDetector and
## XRHandActionBridge.
##
## Run with:
##   Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off \
##     --path godot-spatial-workspace --script res://scenes/dev/gesture_suite_test.gd

const HandGeometry = preload("res://scripts/xr/hand_geometry.gd")
const PoseEngine = preload("res://scripts/xr/hand_pose_engine.gd")
const MicrogestureEngine = preload("res://scripts/xr/hand_microgesture_engine.gd")
const GestureState = preload("res://scripts/xr/hand_gesture_state.gd")
const PoseTemplate = preload("res://scripts/xr/hand_pose_template.gd")
const PoseLibrary = preload("res://scripts/xr/hand_pose_library.gd")
const PoseRecorder = preload("res://scripts/xr/hand_pose_recorder.gd")
const DatasetLogger = preload("res://scripts/xr/hand_gesture_dataset_logger.gd")
const BodyDetector = preload("res://scripts/xr/hand_body_pose_detector.gd")
const ActionBridge = preload("res://scripts/xr/hand_action_bridge.gd")
const HandInputProcessor = preload("res://scripts/xr/xr_hand_input_processor.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[GESTURE FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _make_synthetic_hand(is_right: bool, mode: String) -> Array[Vector3]:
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
		var curl_this := (mode == "fist_grip") or (mode == "point" and f_idx >= 1)
		if curl_this:
			j[base + 1] = meta_pos + Vector3(0.0, 0.0, -0.053)
			j[base + 2] = meta_pos + Vector3(0.0, 0.035, -0.053)
			j[base + 3] = meta_pos + Vector3(0.0, 0.042, -0.025)
			j[base + 4] = meta_pos + Vector3(0.0, 0.025, -0.012)
		else:
			j[base + 1] = meta_pos + Vector3(0.0, 0.0, -0.053)
			j[base + 2] = meta_pos + Vector3(0.0, 0.0, -0.088)
			j[base + 3] = meta_pos + Vector3(0.0, 0.0, -0.112)
			j[base + 4] = meta_pos + Vector3(0.0, 0.0, -0.130)
	if mode == "pinch":
		j[XRHandTracker.HAND_JOINT_THUMB_TIP] = j[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] + Vector3(0.004, 0.0, 0.0)
	return j


func _run_checks() -> void:
	_test_geometry_and_pose_engine()
	_test_index_pointing_and_clicks()
	_test_microgesture_and_mlp()
	_test_gesture_state_machine()
	_test_pose_library_and_recorder()
	_test_dataset_logger()
	_test_body_pose_detector()
	_test_action_bridge()
	if _failures.is_empty():
		print("GESTURE SUITE PASSED: %d checks" % _checks)
		quit(0)
	else:
		printerr("GESTURE SUITE FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _test_geometry_and_pose_engine() -> void:
	var pinch_hand := _make_synthetic_hand(true, "pinch")
	var open_hand := _make_synthetic_hand(true, "open")
	var span: float = float(HandGeometry.compute_palm_span(open_hand))
	_assert(span > 0.05 and span < 0.15, "palm_span in plausible range (got %.4f)" % span)
	var curls: Dictionary = HandGeometry.compute_finger_curls(open_hand)
	_assert(curls.has("index") and curls.has("thumb"), "compute_finger_curls keys present")
	var geo: Dictionary = HandGeometry.compute_feature_geometry(open_hand, span)
	_assert(bool(geo.get("valid", false)), "feature geometry valid on synthetic hand")
	var feats_var: Variant = geo.get("features", null)
	_assert(feats_var is PackedFloat32Array and (feats_var as PackedFloat32Array).size() == 8, "feature geometry returns 8 features")

	var engine = PoseEngine.new()
	var head := Vector3(0.0, 1.6, -0.3)
	var pinch_res: Dictionary = engine.call("update_hand", 1, pinch_hand, head, 0.02)
	_assert(bool(pinch_res.get("is_pinch_index", false)), "pinch pose detected")
	_assert(float(pinch_res.get("pinch_strength", 0.0)) > 0.7, "pinch strength > 0.7")
	_assert(bool(pinch_res.get("trigger", false)), "pinch triggers on first frame")
	_assert(float(pinch_res.get("pinch_confidence", -1.0)) >= 0.0, "pinch_confidence exposed")
	_assert(float(pinch_res.get("grip_confidence", -1.0)) >= 0.0, "grip_confidence exposed")

	var fist_engine = PoseEngine.new()
	var fist_res: Dictionary = fist_engine.call("update_hand", 1, _make_synthetic_hand(true, "fist_grip"), head, 0.02)
	_assert(bool(fist_res.get("is_fist_grip", false)), "fist grip pose detected")
	_assert(bool(fist_res.get("grip", false)), "fist grip triggers grip")

	var point_engine = PoseEngine.new()
	var point_res: Dictionary = point_engine.call("update_hand", 1, _make_synthetic_hand(true, "point"), head, 0.02)
	_assert(bool(point_res.get("is_point_poke", false)), "point pose detected")
	_assert(not bool(point_res.get("grip", false)), "point never triggers grip")


func _test_index_pointing_and_clicks() -> void:
	# 1. Angled pointing hand (40 deg right from -Z) validates true index ray.
	var angled := _make_synthetic_hand(true, "point")
	var finger_dir := Vector3(sin(deg_to_rad(40.0)), 0.0, -cos(deg_to_rad(40.0))).normalized()
	var i_meta: Vector3 = angled[XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL]
	var i_prox: Vector3 = i_meta + finger_dir * 0.045
	angled[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL] = i_prox
	angled[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE] = i_prox + finger_dir * 0.036
	angled[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL] = i_prox + finger_dir * 0.062
	angled[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = i_prox + finger_dir * 0.082

	var idx_ray: Dictionary = HandGeometry.compute_index_pointing_ray(angled)
	_assert(bool(idx_ray.get("valid", false)), "compute_index_pointing_ray valid on angled finger")
	var idx_dir: Vector3 = idx_ray.get("direction", Vector3.ZERO) as Vector3
	var idx_origin: Vector3 = idx_ray.get("origin", Vector3.ZERO) as Vector3
	_assert(rad_to_deg(idx_dir.angle_to(finger_dir)) < 2.0, "index ray tracks angled phalanx direction")
	var expected_origin: Vector3 = angled[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL].lerp(angled[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE], 0.55)
	_assert(idx_origin.distance_to(expected_origin) < 0.001, "index ray origin sits along index finger shaft")

	var head_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.60, 0.0))
	var aim_res: Dictionary = HandInputProcessor.compute_bare_hand_aim_ray(angled, head_xf, 1, 1.0, 0.0)
	_assert(bool(aim_res.get("active", false)), "compute_bare_hand_aim_ray active when pointing")
	var aim_dir: Vector3 = aim_res.get("direction", Vector3.ZERO) as Vector3
	var err_deg: float = rad_to_deg(aim_dir.angle_to(finger_dir))
	_assert(err_deg < 8.0, "bare-hand pointing aim aligns within 8 deg of index finger (got %.2f deg)" % err_deg)

	# 2. Pre-pinch lock prevents aim snap when curling index toward thumb.
	var dipped := angled.duplicate()
	var dip_dir := Vector3(0.0, -sin(deg_to_rad(45.0)), -cos(deg_to_rad(45.0))).normalized()
	dipped[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE] = i_prox + dip_dir * 0.036
	dipped[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL] = i_prox + dip_dir * 0.062
	dipped[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = i_prox + dip_dir * 0.082
	var locked_aim: Dictionary = HandInputProcessor.compute_bare_hand_aim_ray(dipped, head_xf, 1, 1.0, 0.65, idx_dir, idx_origin)
	var locked_dir: Vector3 = locked_aim.get("direction", Vector3.ZERO) as Vector3
	var lock_drift: float = rad_to_deg(locked_dir.angle_to(aim_dir))
	_assert(lock_drift < 2.0, "pre-pinch cached finger direction prevents snap/dip (drift %.2f deg)" % lock_drift)

	# 3. Pointing hysteresis stays armed when middle/ring relax slightly (~0.36 curl).
	var hyst_engine = PoseEngine.new()
	var head := Vector3(0.0, 1.6, -0.3)
	var enter_res: Dictionary = hyst_engine.call("update_hand", 1, _make_synthetic_hand(true, "point"), head, 0.02)
	_assert(bool(enter_res.get("is_point_poke", false)), "hysteresis enters point pose")
	var relaxed := _make_synthetic_hand(true, "point")
	for base in [XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL]:
		var m: Vector3 = relaxed[base]
		var d0 := Vector3(0.0, 0.0, -1.0)
		var d1 := d0.rotated(Vector3.RIGHT, deg_to_rad(-42.0))
		var d2 := d0.rotated(Vector3.RIGHT, deg_to_rad(-84.0))
		var d3 := d0.rotated(Vector3.RIGHT, deg_to_rad(-126.0))
		relaxed[base + 1] = m + d0 * 0.050
		relaxed[base + 2] = relaxed[base + 1] + d1 * 0.035
		relaxed[base + 3] = relaxed[base + 2] + d2 * 0.025
		relaxed[base + 4] = relaxed[base + 3] + d3 * 0.018
	var mid_curls: Dictionary = HandGeometry.compute_finger_curls(relaxed)
	var m_curl: float = float(mid_curls.get("middle", 0.0))
	var r_curl: float = float(mid_curls.get("ring", 0.0))
	_assert(m_curl > 0.32 and m_curl < 0.42 and r_curl > 0.32 and r_curl < 0.42, "relaxed test pose sits inside hysteresis band (m=%.2f r=%.2f)" % [m_curl, r_curl])
	var stay_res: Dictionary = hyst_engine.call("update_hand", 1, relaxed, head, 0.02)
	_assert(bool(stay_res.get("is_point_poke", false)), "pointing hysteresis stays active during slight relaxation")

	# 4. Middle-finger thumb pinch while index stays straight clicks without breaking is_pinch_middle==false.
	var mc_engine = PoseEngine.new()
	var mc_hand := _make_synthetic_hand(true, "point")
	mc_hand[XRHandTracker.HAND_JOINT_THUMB_TIP] = mc_hand[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP] + Vector3(0.004, 0.0, 0.0)
	var mc_res: Dictionary = mc_engine.call("update_hand", 1, mc_hand, head, 0.02)
	_assert(bool(mc_res.get("is_pointing_middle_click", false)), "middle-thumb pinch activates is_pointing_middle_click")
	_assert(bool(mc_res.get("trigger", false)), "is_pointing_middle_click drives trigger=true")
	_assert(bool(mc_res.get("is_point_poke", false)), "is_pointing_middle_click keeps pointing pose active")
	_assert(not bool(mc_res.get("is_pinch_middle", false)), "is_pinch_middle diagnostic contract remains false")


func _test_microgesture_and_mlp() -> void:
	var mg = MicrogestureEngine.new()
	var joints := _make_synthetic_hand(true, "point")
	var feats: PackedFloat32Array = mg.call("extract_features", joints, 0.088)
	_assert(feats.size() == 8, "extract_features returns 8 floats")
	var res: Dictionary = mg.call("update_hand", 1, joints, 0.02, true, 0.088)
	_assert(bool(res.get("tracking_valid", false)), "microgesture engine accepts valid joints")
	_assert(res.has("event") and res.has("scroll_rate"), "microgesture result keys present")

	var repo_root: String = ProjectSettings.globalize_path("res://").simplify_path().path_join("..").simplify_path()
	var weights_path: String = repo_root.path_join("tools/hand_gesture_ml/out/weights.json")
	if FileAccess.file_exists(weights_path):
		var text: String = FileAccess.get_file_as_string(weights_path)
		var parsed: Variant = JSON.parse_string(text)
		_assert(parsed is Dictionary, "ML weights JSON parses to Dictionary")
		if parsed is Dictionary:
			var loaded: bool = bool(mg.call("load_classifier_weights", parsed))
			_assert(loaded, "MLP weights load into XRHandMicrogestureEngine")
			if loaded:
				var pred_var: Variant = mg.call("classify_features", feats)
				var pred: Dictionary = pred_var
				var label: String = String(pred.get("label", ""))
				var conf: float = float(pred.get("confidence", 0.0))
				_assert(not label.is_empty(), "MLP produces a non-empty label")
				_assert(conf >= 0.0 and conf <= 1.0, "MLP confidence within 0..1 (got %.3f)" % conf)
				_assert(mg.call("_is_valid_event", label) == true, "MLP label is a valid microgesture event (got '%s')" % label)
	else:
		printerr("[GESTURE INFO] Skipping MLP weight load check: missing ", weights_path)


func _test_gesture_state_machine() -> void:
	var sm = GestureState.new()
	sm.call("configure", 0.30, 0.60, 0.80, 3)
	var started_count: int = 0
	var held_seen: bool = false
	for _i in range(6):
		var r0: Dictionary = sm.call("update", 0.9, 0.0, 0.02)
		if bool(r0.get("started", false)):
			started_count += 1
	for _i in range(8):
		var r1: Dictionary = sm.call("update", 0.9, 1.0, 0.02)
		if bool(r1.get("started", false)):
			started_count += 1
		if bool(r1.get("held", false)):
			held_seen = true
	_assert(started_count == 1, "state machine starts exactly once (got %d)" % started_count)
	_assert(held_seen, "state machine holds after start")
	var ended_seen: bool = false
	for _i in range(8):
		var r2: Dictionary = sm.call("update", 0.0, 0.0, 0.02)
		if bool(r2.get("ended", false)):
			ended_seen = true
	_assert(ended_seen, "state machine ends after confidence drop")
	for _i in range(8):
		sm.call("update", 0.0, 0.0, 0.02)
	_assert(not bool(sm.call("is_holding")), "state machine settles out of HOLD")


func _test_pose_library_and_recorder() -> void:
	var lib = PoseLibrary.new()
	var err: int = int(lib.call("load_from_file", PoseLibrary.DEFAULT_LIBRARY_PATH))
	_assert(err == OK, "default hand pose library JSON loads (err %d)" % err)
	var names: PackedStringArray = lib.call("list_names")
	_assert(names.size() == 8, "default library has 8 templates (got %d)" % names.size())
	for expected in ["open_palm", "fist", "pinch", "point", "thumbs_up", "thumbs_down", "victory", "stop"]:
		_assert(names.has(expected), "default library contains '%s'" % expected)

	var template: Variant = PoseTemplate.capture_from_joints(_make_synthetic_hand(true, "point"), true, "test_point")
	_assert(template != null, "capture_from_joints builds a template")
	if template != null:
		var t = template
		_assert(t.joint_positions.size() == 26 and t.tip_offsets.size() == 5 and t.finger_curls.size() == 5, "template arrays sized 26/5/5")
		var mirrored = t.mirrored()
		_assert(mirrored.handedness == "left", "mirrored flips handedness")
		_assert(absf(mirrored.joint_positions[0].x + t.joint_positions[0].x) < 1e-4, "mirrored negates joint X")
		var dict: Dictionary = t.to_dict()
		var roundtrip: Variant = PoseTemplate.from_dict(dict)
		_assert(roundtrip != null, "template to_dict/from_dict roundtrip")
		if roundtrip != null:
			var rt = roundtrip
			_assert(rt.template_name == "test_point" and rt.joint_positions.size() == 26, "roundtrip preserves template data")
		_assert(PoseTemplate.from_dict({}) == null, "from_dict rejects malformed dictionary")

	var specs: Array = PoseLibrary._default_pose_specs()
	_assert(specs.size() == 8, "default pose specs count is 8")
	for spec_var in specs:
		var spec: Dictionary = spec_var
		var pose_name: String = String(spec.get("name", ""))
		var joints: Array[Vector3] = PoseLibrary._synthetic_pose_joints(spec)
		_assert(joints.size() == 26, "synthetic joints for '%s' have 26 points" % pose_name)
		var match_res: Dictionary = lib.call("match_pose", joints, true, "", 0.0)
		_assert(bool(match_res.get("matched", false)), "template '%s' matches its own synthetic pose" % pose_name)
		_assert(String(match_res.get("name", "")) == pose_name, "template '%s' wins self-match (got '%s')" % [pose_name, String(match_res.get("name", ""))])

	# Left hand vs right-handed templates exercises the cached mirrored comparison.
	var open_spec: Dictionary = {}
	for spec_var in specs:
		if String((spec_var as Dictionary).get("name", "")) == "open_palm":
			open_spec = spec_var
	if not open_spec.is_empty():
		var open_joints: Array[Vector3] = PoseLibrary._synthetic_pose_joints(open_spec)
		var left_joints: Array[Vector3] = []
		left_joints.resize(open_joints.size())
		for i in range(open_joints.size()):
			var p: Vector3 = open_joints[i]
			left_joints[i] = Vector3(-p.x, p.y, p.z)
		var left_res: Dictionary = lib.call("match_pose", left_joints, false, "", 0.0)
		_assert(bool(left_res.get("matched", false)), "left-hand pose matches mirrored template")
		_assert(String(left_res.get("name", "")) == "open_palm", "left-hand mirrored match selects open_palm (got '%s')" % String(left_res.get("name", "")))
		var left_res_again: Dictionary = lib.call("match_pose", left_joints, false, "", 0.0)
		_assert(String(left_res_again.get("name", "")) == "open_palm", "cached mirror stays consistent on repeat match")

	var recorder = PoseRecorder.new()
	recorder.library_path = "user://gesture_suite_poses.json"
	recorder.library = PoseLibrary.new()
	var recorded: Variant = recorder.capture_from_joints(_make_synthetic_hand(true, "fist_grip"), true, "suite_fist", true)
	_assert(recorded != null, "recorder captures template from joints")
	_assert(recorder.library.get_template("suite_fist") != null, "recorder adds template to library")
	var load_err: int = int(recorder.load_library())
	_assert(load_err == OK, "recorder reloads saved library (err %d)" % load_err)
	_assert(recorder.library.get_template("suite_fist") != null, "saved template persists on disk")
	recorder.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://gesture_suite_poses.json"))


func _test_dataset_logger() -> void:
	var logger = DatasetLogger.new()
	logger.output_path = "user://gesture_suite_dataset.csv"
	logger.clear_dataset()
	logger.begin_recording()
	_assert(logger.is_recording(), "dataset logger begins recording")
	var row: PackedFloat32Array = PackedFloat32Array([0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8])
	_assert(logger.append_row(row, "thumb_tap"), "dataset logger appends feature row")
	var joints := _make_synthetic_hand(true, "pinch")
	_assert(logger.capture_from_joints(joints, 0.088, "thumb_swipe_left"), "dataset logger captures features from joints")
	logger.stop_recording()
	var abs_path: String = ProjectSettings.globalize_path(logger.output_path)
	if FileAccess.file_exists(abs_path):
		var content: String = FileAccess.get_file_as_string(abs_path)
		var lines: PackedStringArray = content.strip_edges().split("\n")
		_assert(lines.size() == 3, "dataset CSV has header + 2 rows (got %d)" % lines.size())
		_assert(lines.size() > 0 and lines[0].strip_edges() == "label,f0,f1,f2,f3,f4,f5,f6,f7", "dataset CSV header matches trainer")
		_assert(lines.size() > 1 and lines[1].begins_with("thumb_tap,"), "dataset CSV row carries label")
	else:
		_assert(false, "dataset CSV file was not written")
	logger.clear_dataset()
	logger.free()


func _test_body_pose_detector() -> void:
	var det = BodyDetector.new()
	det.call("make_default_definitions")
	_assert(int(det.call("get_definition_count")) == 3, "body detector creates 3 default definitions")
	var head_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.6, 0.0))
	var shoulder_r: Transform3D = BodyDetector.estimate_shoulder(head_xf, 1)
	var shoulder_l: Transform3D = BodyDetector.estimate_shoulder(head_xf, 0)
	_assert(absf(shoulder_r.origin.x - 0.18) < 1e-4 and absf(shoulder_l.origin.x + 0.18) < 1e-4, "shoulders estimated symmetrically")

	# Right hand raised above shoulder -> hand_up
	var up_pos: Vector3 = shoulder_r.origin + Vector3(0.0, 0.35, -0.05)
	var angles_up: Dictionary = BodyDetector.compute_polar_angles(shoulder_r, up_pos, 1)
	_assert(float(angles_up.get("vertical_deg", 0.0)) > 70.0, "raised hand gives high vertical angle")
	var res_up: Array = det.call("evaluate_all", up_pos, Basis.IDENTITY, head_xf, 1, 0.05)
	var hand_up_active: bool = false
	for _i in range(3):
		res_up = det.call("evaluate_all", up_pos, Basis.IDENTITY, head_xf, 1, 0.05)
		for ev_var in res_up:
			var ev: Dictionary = ev_var
			if String(ev.get("name", "")) == "hand_up" and bool(ev.get("active", false)):
				hand_up_active = true
	_assert(hand_up_active, "hand_up becomes active after hold time")
	var up_started: bool = false
	for ev_var in res_up:
		if String((ev_var as Dictionary).get("name", "")) == "hand_up" and bool((ev_var as Dictionary).get("started", false)):
			up_started = true
	_assert(up_started, "hand_up emits started on activation frame")

	# Right hand extended out to the side -> hand_out
	var out_pos: Vector3 = shoulder_r.origin + Vector3(0.40, 0.05, -0.05)
	var res_out: Array = det.call("evaluate_all", out_pos, Basis.IDENTITY, head_xf, 1, 0.05)
	var hand_out_fulfilled: bool = false
	var up_ended_seen: bool = false
	for ev_var in res_out:
		if String((ev_var as Dictionary).get("name", "")) == "hand_up" and bool((ev_var as Dictionary).get("ended", false)):
			up_ended_seen = true
	for _i in range(4):
		res_out = det.call("evaluate_all", out_pos, Basis.IDENTITY, head_xf, 1, 0.05)
		for ev_var in res_out:
			var ev_out: Dictionary = ev_var
			if String(ev_out.get("name", "")) == "hand_out" and bool(ev_out.get("fulfilled", false)):
				hand_out_fulfilled = true
			if String(ev_out.get("name", "")) == "hand_up" and bool(ev_out.get("ended", false)):
				up_ended_seen = true
	_assert(hand_out_fulfilled, "hand_out direction fulfilled for extended arm")

	# Left arm extended out -> hand_out also works (outward-relative convention)
	var out_left: Vector3 = shoulder_l.origin + Vector3(-0.40, 0.05, -0.05)
	var left_angles: Dictionary = BodyDetector.compute_polar_angles(shoulder_l, out_left, 0)
	_assert(float(left_angles.get("horizontal_deg", 0.0)) > 60.0, "left outward arm maps to positive horizontal angle")

	# Right hand forward -> hand_forward
	var fwd_pos: Vector3 = shoulder_r.origin + Vector3(0.02, 0.0, -0.40)
	var fwd_def = BodyDetector.XRHandBodyPoseDefinition.new()
	fwd_def.pose_name = "hand_forward"
	fwd_def.check_type = 0
	fwd_def.vertical_min_deg = -25.0
	fwd_def.vertical_max_deg = 35.0
	fwd_def.horizontal_min_deg = -25.0
	fwd_def.horizontal_max_deg = 25.0
	fwd_def.min_distance = 0.25
	var fwd_eval: Dictionary = det.call("evaluate", fwd_def, fwd_pos, Basis.IDENTITY, head_xf, 1)
	_assert(bool(fwd_eval.get("fulfilled", false)), "hand_forward fulfilled in front of shoulder")

	# Mirrored check: def requiring positive horizontal must fail MIRRORED on +82 deg
	fwd_def.check_type = 1
	var mirror_eval: Dictionary = det.call("evaluate", fwd_def, out_pos, Basis.IDENTITY, head_xf, 1)
	_assert(not bool(mirror_eval.get("fulfilled", false)), "MIRRORED check negates horizontal angle")
	_assert(bool(mirror_eval.get("mirrored_used", false)), "MIRRORED check flags mirrored_used")

	# Release after moving hand down away from hand_up: either the out_pos or
	# the down_pos frames complete the release window for hand_up.
	var down_pos: Vector3 = shoulder_r.origin + Vector3(0.0, -0.30, -0.05)
	for _i in range(6):
		var res_down: Array = det.call("evaluate_all", down_pos, Basis.IDENTITY, head_xf, 1, 0.05)
		for ev_var in res_down:
			if String((ev_var as Dictionary).get("name", "")) == "hand_up" and bool((ev_var as Dictionary).get("ended", false)):
				up_ended_seen = true
	_assert(up_ended_seen, "hand_up emits ended after release")
	det.call("reset")

	# Per-hand hysteresis reset: reset_hand(0) must not clear the right hand.
	var det2 = BodyDetector.new()
	det2.call("make_default_definitions")
	var up_pos_left: Vector3 = shoulder_l.origin + Vector3(0.0, 0.35, -0.05)
	for _i in range(5):
		det2.call("evaluate_all", up_pos, Basis.IDENTITY, head_xf, 1, 0.05)
		det2.call("evaluate_all", up_pos_left, Basis.IDENTITY, head_xf, 0, 0.05)
	det2.call("reset_hand", 0)
	var left_after_reset: Array = det2.call("evaluate_all", up_pos_left, Basis.IDENTITY, head_xf, 0, 0.05)
	var left_active_immediately: bool = false
	for ev_var in left_after_reset:
		if String((ev_var as Dictionary).get("name", "")) == "hand_up" and bool((ev_var as Dictionary).get("active", false)):
			left_active_immediately = true
	_assert(not left_active_immediately, "reset_hand(0) clears left hysteresis (must re-hold)")
	var right_after_reset: Array = det2.call("evaluate_all", up_pos, Basis.IDENTITY, head_xf, 1, 0.05)
	var right_active_after_reset: bool = false
	for ev_var in right_after_reset:
		if String((ev_var as Dictionary).get("name", "")) == "hand_up" and bool((ev_var as Dictionary).get("active", false)):
			right_active_after_reset = true
	_assert(right_active_after_reset, "reset_hand(0) keeps right-hand hysteresis intact")

	var def_dict: Dictionary = fwd_def.to_dict()
	var parsed_def: Variant = BodyDetector.XRHandBodyPoseDefinition.from_dict(def_dict)
	_assert(parsed_def != null and String(parsed_def.pose_name) == "hand_forward", "body pose definition dict roundtrip")


func _test_action_bridge() -> void:
	var bridge = ActionBridge.new()
	bridge.call("configure", 0.15, 0.05)
	bridge.call("update_hand", 1, true, false, Vector2(0.5, 0.0), false, false, false, false, 0.016)
	_assert(bool(bridge.call("is_pressed", 1, ActionBridge.Action.TRIGGER)), "bridge maps pinch to TRIGGER")
	_assert(bool(bridge.call("just_pressed", 1, ActionBridge.Action.TRIGGER)), "bridge emits just_pressed on rising edge")
	var strength_1: float = float(bridge.call("get_strength", 1, ActionBridge.Action.TRIGGER))
	_assert(strength_1 > 0.0 and strength_1 < 1.0, "bridge ramps trigger strength (got %.3f)" % strength_1)
	bridge.call("update_hand", 1, true, false, Vector2(0.5, 0.0), false, false, false, false, 0.016)
	_assert(not bool(bridge.call("just_pressed", 1, ActionBridge.Action.TRIGGER)), "bridge just_pressed only fires once")
	_assert(float(bridge.call("get_strength", 1, ActionBridge.Action.TRIGGER)) > strength_1, "bridge strength increases while held")
	var stick: Vector2 = bridge.call("get_stick", 1)
	_assert(absf(stick.x - ((0.5 - 0.15) / 0.85)) < 0.01 and absf(stick.y) < 1e-4, "bridge rescales stick outside deadzone (got %s)" % str(stick))
	var expected_mask: int = (1 << ActionBridge.Action.TRIGGER) | (1 << ActionBridge.Action.TRIGGER_CLICK)
	_assert(int(bridge.call("get_button_mask", 1)) == expected_mask, "bridge button mask sets TRIGGER + TRIGGER_CLICK bits")
	bridge.call("update_hand", 1, false, true, Vector2(0.05, 0.0), false, false, false, false, 0.20)
	_assert(bool(bridge.call("just_released", 1, ActionBridge.Action.TRIGGER)), "bridge emits just_released on falling edge")
	_assert(bool(bridge.call("is_pressed", 1, ActionBridge.Action.GRIP)), "bridge maps fist to GRIP")
	var stick_dead: Vector2 = bridge.call("get_stick", 1)
	_assert(stick_dead.length() < 1e-4, "bridge zeros stick inside deadzone")
	bridge.call("reset_hand", 1)
	_assert(not bool(bridge.call("is_pressed", 1, ActionBridge.Action.GRIP)), "bridge reset clears hand state")

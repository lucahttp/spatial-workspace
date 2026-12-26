extends SceneTree
## Headless tests for the PICO-inspired UX improvements:
##   - hybrid angle + chord/chain finger curls (XRHandGeometry)
##   - stable bone frames without roll flips (hand_visuals helper)
##   - Momentum Poke math (SpatialManipulationMath)
##   - Webcam hand bridge ingest (XRWebcamHandBridge)
##
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##      --path godot-spatial-workspace --script res://scenes/dev/pico_ux_test.gd

const HandGeometry = preload("res://scripts/xr/hand_geometry.gd")
const PoseEngine = preload("res://scripts/xr/hand_pose_engine.gd")
const ManipulationMath = preload("res://scripts/ui/spatial_manipulation_math.gd")
const WebcamBridge = preload("res://scripts/xr/webcam_hand_bridge.gd")
const InteractionRouter = preload("res://scripts/xr/interaction_router.gd")
const HoverState = preload("res://scripts/ui/spatial_hover_state.gd")
const XRManagerScript = preload("res://scripts/xr/xr_manager.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PICO UX FAIL] ", msg)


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
	_test_hybrid_curl()
	_test_pose_engine_hybrid()
	_test_stable_bone_basis()
	_test_momentum_math()
	_test_poke_release_math()
	_test_hover_contract()
	_test_interaction_kind_and_poke_claims()
	_test_interaction_profiles()
	_test_webcam_bridge_payload()
	if _failures.is_empty():
		print("PICO UX SUITE PASSED: %d checks" % _checks)
		quit(0)
	else:
		printerr("PICO UX SUITE FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _test_hybrid_curl() -> void:
	var open_hand := _make_synthetic_hand(true, "open")
	var fist := _make_synthetic_hand(true, "fist_grip")
	var open_h: Dictionary = HandGeometry.compute_finger_curls_hybrid(open_hand)
	var fist_h: Dictionary = HandGeometry.compute_finger_curls_hybrid(fist)
	var open_mid: float = float(open_h.get("middle", 0.0))
	var fist_mid: float = float(fist_h.get("middle", 0.0))
	_assert(open_mid < 0.25, "hybrid curl open hand is low (got %.3f)" % open_mid)
	_assert(fist_mid > 0.45, "hybrid curl fist is high (got %.3f)" % fist_mid)
	_assert(fist_mid > open_mid + 0.3, "hybrid curl separates open vs fist")
	_assert(open_h.has("thumb") and fist_h.has("thumb"), "hybrid curls include thumb")
	# Hand-size invariance: scale joints about the wrist by 1.6x.
	var scaled: Array[Vector3] = []
	scaled.resize(26)
	var wrist: Vector3 = fist[XRHandTracker.HAND_JOINT_WRIST]
	for i in range(26):
		scaled[i] = wrist + (fist[i] - wrist) * 1.6
	var scaled_h: Dictionary = HandGeometry.compute_finger_curls_hybrid(scaled)
	var scaled_mid: float = float(scaled_h.get("middle", 0.0))
	_assert(absf(scaled_mid - fist_mid) < 0.01, "hybrid curl invariant to hand scale (%.3f vs %.3f)" % [fist_mid, scaled_mid])
	# Chord/chain edge cases are finite.
	_assert(HandGeometry.compute_chord_chain_ratio([]) == 0.0, "chord ratio empty is zero")
	_assert(HandGeometry.compute_chord_chain_ratio([Vector3.ZERO, Vector3.ZERO]) == 0.0, "chord ratio degenerate is zero")
	var nan_pts: Array[Vector3] = [Vector3(NAN, 0, 0), Vector3(0.1, 0, 0)]
	_assert(HandGeometry.compute_chord_chain_ratio(nan_pts) == 0.0, "chord ratio rejects NaN")
	_assert(is_finite(float(HandGeometry.blend_hybrid_curl(NAN, INF))), "blend clamps non-finite safely")


func _test_pose_engine_hybrid() -> void:
	var engine = PoseEngine.new()
	var head := Vector3(0.0, 1.6, -0.3)
	var fist_res: Dictionary = engine.call("update_hand", 1, _make_synthetic_hand(true, "fist_grip"), head, 0.02)
	_assert(bool(fist_res.get("grip", false)), "fist still triggers grip with hybrid confirmation")
	_assert(float(fist_res.get("middle_curl_hybrid", 0.0)) > 0.45, "pose result exposes hybrid curls")
	_assert(float(fist_res.get("four_curl_hybrid_avg", 0.0)) > 0.45, "pose result exposes hybrid average")
	var pinch_engine = PoseEngine.new()
	var pinch_res: Dictionary = pinch_engine.call("update_hand", 1, _make_synthetic_hand(true, "pinch"), head, 0.02)
	_assert(bool(pinch_res.get("trigger", false)), "pinch still triggers without becoming fist")
	_assert(not bool(pinch_res.get("is_fist_grip", false)), "pinch is not misclassified as fist with hybrid curls")
	var point_engine = PoseEngine.new()
	var point_res: Dictionary = point_engine.call("update_hand", 1, _make_synthetic_hand(true, "point"), head, 0.02)
	_assert(bool(point_res.get("is_point_poke", false)), "point still detected with hybrid curls")
	_assert(not bool(point_res.get("grip", false)), "point never triggers grip with hybrid curls")


func _test_stable_bone_basis() -> void:
	var max_jump_deg: float = 0.0
	var prev_q: Quaternion = Quaternion.IDENTITY
	var have_prev: bool = false
	var a := Vector3(0.0, 0.0, 0.0)
	# Sweep the bone direction in the palm plane (perpendicular to the palm
	# normal), crossing +/-X and +/-Y where fixed world references used to flip.
	var palm_normal := Vector3(0.0, 0.0, 1.0)
	var lateral := Vector3(1.0, 0.0, 0.0)
	var prev_roll: Vector3 = Vector3.ZERO
	for step in range(72):
		var phi: float = deg_to_rad(float(step) * 5.0)
		var b := Vector3(cos(phi), sin(phi), 0.0) * 0.08
		var basis: Basis = HandGeometry.stable_bone_basis(a, b, palm_normal, lateral, prev_roll)
		prev_roll = basis.z
		_assert(absf(basis.x.length() - 1.0) < 0.001 and absf(basis.y.length() - 1.0) < 0.001 and absf(basis.z.length() - 1.0) < 0.001, "stable basis orthonormal lengths at step %d" % step)
		_assert(absf(basis.x.dot(basis.y)) < 0.001 and absf(basis.y.dot(basis.z)) < 0.001, "stable basis orthogonal at step %d" % step)
		_assert(basis.determinant() > 0.99, "stable basis right-handed at step %d" % step)
		var q: Quaternion = basis.orthonormalized().get_rotation_quaternion()
		if have_prev:
			var dot_q: float = clampf(absf(prev_q.dot(q)), 0.0, 1.0)
			var jump_deg: float = rad_to_deg(2.0 * acos(dot_q))
			if jump_deg > max_jump_deg:
				max_jump_deg = jump_deg
		prev_q = q
		have_prev = true
	_assert(max_jump_deg < 15.0, "bone basis has no roll flips sweeping palm plane (max %.2f deg)" % max_jump_deg)
	# Finger flexion toward the palm normal stays smooth up to 80 degrees.
	var flex_max_jump: float = 0.0
	var flex_prev_q: Quaternion = Quaternion.IDENTITY
	var flex_have_prev: bool = false
	prev_roll = Vector3.ZERO
	for step in range(17):
		var angle: float = deg_to_rad(float(step) * 5.0)
		var b_flex := Vector3(0.0, cos(angle), sin(angle)) * 0.08
		var flex_basis: Basis = HandGeometry.stable_bone_basis(a, b_flex, palm_normal, Vector3(1.0, 0.0, 0.0), prev_roll)
		prev_roll = flex_basis.z
		var fq: Quaternion = flex_basis.orthonormalized().get_rotation_quaternion()
		if flex_have_prev:
			var fdot: float = clampf(absf(flex_prev_q.dot(fq)), 0.0, 1.0)
			flex_max_jump = maxf(flex_max_jump, rad_to_deg(2.0 * acos(fdot)))
		flex_prev_q = fq
		flex_have_prev = true
	_assert(flex_max_jump < 10.0, "bone basis smooth while flexing toward palm (max %.2f deg)" % flex_max_jump)
	# Degenerate cases.
	_assert(HandGeometry.stable_bone_basis(a, a, Vector3.UP, Vector3.RIGHT) == Basis.IDENTITY, "zero-length bone returns identity")
	var parallel_basis: Basis = HandGeometry.stable_bone_basis(a, Vector3(0.0, 0.05, 0.0), Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0))
	_assert(parallel_basis.determinant() > 0.99 and parallel_basis.x.is_finite(), "bone parallel to palm normal falls back to lateral reference")
	var nan_basis: Basis = HandGeometry.stable_bone_basis(a, Vector3(0.05, 0.0, 0.0), Vector3(NAN, 0.0, 0.0), Vector3(NAN, 1.0, 0.0))
	_assert(nan_basis.determinant() > 0.99 and nan_basis.x.is_finite(), "NaN roll references fall back to finite basis")


func _test_momentum_math() -> void:
	# Pure normal motion produces no tangential velocity.
	var v_normal: Vector3 = ManipulationMath.compute_tangential_velocity(Vector3(0.05, 0.0, 0.0), 0.05, Vector3.RIGHT)
	_assert(v_normal.length() < 1e-4, "normal-only motion has zero tangential velocity")
	var v_t: Vector3 = ManipulationMath.compute_tangential_velocity(Vector3(0.02, 0.015, 0.0), 0.02, Vector3.RIGHT)
	_assert(absf(v_t.y - 0.75) < 1e-4 and absf(v_t.x) < 1e-4, "tangential velocity keeps tangential component")
	# r = +X, v = +Z => omega along -Y (right-hand rule) with expected magnitude.
	var omega: Vector3 = ManipulationMath.compute_poke_angular_velocity(Vector3(0.1, 0.0, 0.0), Vector3(0.0, 0.0, 0.5), 0.18, 0.18, 6.0)
	_assert(omega.y < -4.0 and omega.y > -6.0 and absf(omega.x) < 1e-4 and absf(omega.z) < 1e-4, "poke omega direction/magnitude (got %s)" % str(omega))
	var omega_small_radius: Vector3 = ManipulationMath.compute_poke_angular_velocity(Vector3(0.02, 0.0, 0.0), Vector3(0.0, 0.0, 0.5), 0.18, 0.18, 6.0)
	_assert(omega_small_radius.length() <= 6.0001, "poke omega clamped near center (got %.2f)" % omega_small_radius.length())
	var omega_fast: Vector3 = ManipulationMath.compute_poke_angular_velocity(Vector3(0.1, 0.0, 0.0), Vector3(0.0, 0.0, 5.0), 0.18, 0.18, 6.0)
	_assert(absf(omega_fast.length() - 6.0) < 1e-3, "poke omega clamps to max speed")
	var omega_big: Vector3 = ManipulationMath.compute_poke_angular_velocity(Vector3(0.1, 0.0, 0.0), Vector3(0.0, 0.0, 0.5), 0.5, 0.18, 100.0)
	var omega_small_obj: Vector3 = ManipulationMath.compute_poke_angular_velocity(Vector3(0.1, 0.0, 0.0), Vector3(0.0, 0.0, 0.5), 0.05, 0.18, 100.0)
	_assert(omega_big.length() > omega_small_obj.length(), "scale-linked gain increases for larger objects")
	var decayed: Vector3 = ManipulationMath.step_angular_momentum(Vector3(0.0, 2.0, 0.0), 0.016, 2.0, 0.05)
	_assert(decayed.y < 2.0 and decayed.y > 1.8, "momentum decays exponentially")
	_assert(ManipulationMath.step_angular_momentum(Vector3(0.0, 0.04, 0.0), 0.016, 2.0, 0.05) == Vector3.ZERO, "momentum settles below stop speed")
	_assert(ManipulationMath.scale_linked_gain(4.0) > ManipulationMath.scale_linked_gain(0.25), "scale_linked_gain monotonic")
	_assert(ManipulationMath.compute_poke_angular_velocity(Vector3(NAN, 0, 0), Vector3(0, 0, 1), 0.2) == Vector3.ZERO, "poke omega rejects NaN")


func _test_poke_release_math() -> void:
	var K = InteractionRouter.InteractionKind
	_assert(InteractionRouter.resolve_interaction_kind(true, false, true, false, false) == K.DIRECT_PINCH, "resolver: pinch + direct mode -> DIRECT_PINCH")
	_assert(InteractionRouter.resolve_interaction_kind(true, false, false, false, false) == K.RAY_BASED_PINCH, "resolver: pinch + ray -> RAY_BASED_PINCH")
	_assert(InteractionRouter.resolve_interaction_kind(false, true, false, false, false) == K.POKE, "resolver: extended index without pinch -> POKE")
	_assert(InteractionRouter.resolve_interaction_kind(false, false, false, true, false) == K.POKE, "resolver: near-field poke -> POKE")
	_assert(InteractionRouter.resolve_interaction_kind(false, false, false, false, true) == K.RAY_BASED_PINCH, "resolver: controller ray -> RAY_BASED_PINCH")
	_assert(InteractionRouter.resolve_interaction_kind(false, false, false, false, false) == K.UNKNOWN, "resolver: idle -> UNKNOWN")
	_assert(InteractionRouter.interaction_kind_name(K.DIRECT_PINCH) == "direct_pinch", "interaction kind names exposed")
	# Poke accumulation while touching and release finalization.
	var a0: Vector3 = ManipulationMath.accumulate_poke_angular_velocity(Vector3.ZERO, Vector3(0.0, 2.0, 0.0), 0.016, 0.07)
	_assert(a0.y > 0.3 and a0.y < 0.7, "poke accumulation blends toward target (got %.3f)" % a0.y)
	var a1: Vector3 = a0
	for _i in range(30):
		a1 = ManipulationMath.accumulate_poke_angular_velocity(a1, Vector3(0.0, 2.0, 0.0), 0.016, 0.07)
	_assert(absf(a1.y - 2.0) < 0.02, "poke accumulation converges to target (got %.3f)" % a1.y)
	_assert(ManipulationMath.accumulate_poke_angular_velocity(Vector3(NAN, 0, 0), Vector3(0, 2, 0), 0.016) == Vector3.ZERO, "poke accumulation rejects NaN")
	var released: Vector3 = ManipulationMath.finalize_poke_release(Vector3(0.0, 10.0, 0.0), 6.0, 0.05)
	_assert(absf(released.length() - 6.0) < 1e-4 and absf(released.x) < 1e-4 and absf(released.z) < 1e-4, "poke release clamps accumulated spin to max speed")
	_assert(ManipulationMath.finalize_poke_release(Vector3(0.0, 0.02, 0.0)) == Vector3.ZERO, "poke release settles below stop speed")
	_assert(ManipulationMath.poke_contact_should_brake(0.8, 0.05), "slow touch on spinning object brakes")
	_assert(not ManipulationMath.poke_contact_should_brake(0.8, 0.5), "fast swipe on spinning object restarts poke")
	_assert(not ManipulationMath.poke_contact_should_brake(0.05, 0.02), "slow touch on idle object does not brake")


func _test_hover_contract() -> void:
	var hs = HoverState.new()
	_assert(hs.update(0.6, 0.016) == 0.0 and not hs.is_active(), "hover requires 2 frames above enter threshold (first frame waits)")
	var mix: float = hs.update(0.6, 0.016)
	_assert(hs.is_active() and mix > 0.0 and mix < 1.0, "hover activates on second frame and starts fading in")
	for _i in range(8):
		mix = hs.update(0.6, 0.016)
	_assert(mix > 0.99, "hover fades in within ~70 ms (got %.3f)" % mix)
	# Score between keep and enter holds an active hover; low score has grace.
	mix = hs.update(0.40, 0.05)
	_assert(hs.is_active(), "hover keeps active above keep threshold")
	mix = hs.update(0.0, 0.05)
	_assert(hs.is_active(), "hover grace tolerates brief occlusion (0.05 s)")
	mix = hs.update(0.0, 0.05)
	_assert(hs.is_active(), "hover grace still active at 0.10 s")
	mix = hs.update(0.0, 0.05)
	_assert(not hs.is_active(), "hover deactivates after 0.12 s grace")
	for _i in range(12):
		mix = hs.update(0.0, 0.016)
	_assert(mix < 0.01, "hover fades out to zero (got %.4f)" % mix)
	var hs2 = HoverState.new()
	_assert(hs2.update(0.5, 0.016) == 0.0 and hs2.update(0.5, 0.016) == 0.0 and not hs2.is_active(), "hover score below 0.55 never enters")
	hs2.force_active(true)
	hs2.update(0.4, 0.016)
	_assert(hs2.is_active(), "hover keeps active at 0.40 when already active")
	hs2.reset()
	_assert(not hs2.is_active() and hs2.get_mix() == 0.0, "hover reset clears state")


func _test_interaction_kind_and_poke_claims() -> void:
	var mgr = XRManagerScript.new()
	var owner_a = RefCounted.new()
	var owner_b = RefCounted.new()
	_assert(bool(mgr.call("claim_poke", 1, owner_a)), "claim_poke succeeds for free hand")
	_assert(not bool(mgr.call("claim_poke", 1, owner_b)), "second entity cannot steal poke claim")
	_assert(mgr.call("get_poke_owner", 1) == owner_a, "get_poke_owner returns claiming entity")
	_assert(bool(mgr.call("claim_poke", 1, owner_a)), "re-claim by same owner is idempotent")
	mgr.call("release_poke", 1, owner_b)
	_assert(mgr.call("get_poke_owner", 1) == owner_a, "release by non-owner does not clear claim")
	mgr.call("release_poke", 1, owner_a)
	_assert(mgr.call("get_poke_owner", 1) == null, "release_poke clears owner")
	_assert(not bool(mgr.call("claim_poke", 5, owner_a)), "claim_poke rejects invalid hand")
	# Test override drives InteractionKind + poke helper.
	mgr.call("set_test_override", 1, {"pointing": true})
	_assert(int(mgr.call("get_active_interaction_kind", 1)) == InteractionRouter.InteractionKind.POKE, "override pointing resolves to POKE")
	_assert(bool(mgr.call("is_poke_interaction", 1)), "is_poke_interaction true for POKE")
	mgr.call("set_test_override", 1, {"pinch": true, "pointing": false, "direct": false})
	_assert(int(mgr.call("get_active_interaction_kind", 1)) == InteractionRouter.InteractionKind.RAY_BASED_PINCH, "override pinch resolves to RAY_BASED_PINCH")
	mgr.call("set_test_override", 1, {"interaction_kind": InteractionRouter.InteractionKind.DIRECT_PINCH})
	_assert(int(mgr.call("get_active_interaction_kind", 1)) == InteractionRouter.InteractionKind.DIRECT_PINCH, "explicit interaction_kind override wins")
	mgr.call("clear_test_overrides")
	_assert(mgr.call("get_poke_owner", 1) == null, "clearing overrides clears poke owners")
	mgr.free()


func _test_interaction_profiles() -> void:
	var vol_script = load("res://scripts/ui/spatial_volume_3d.gd")
	var vol = vol_script.new()
	_assert(String(vol.call("get_interaction_profile")) == "balanced", "volume defaults to balanced interaction profile")
	_assert(absf(float(vol.call("get_poke_damping")) - 2.0) < 0.001, "balanced poke damping is 2.0")
	_assert(float(vol.call("get_rotation_snap_deg")) == 0.0, "balanced has no rotation snapping")
	vol.call("apply_interaction_rules", {"interaction_profile": "editing"})
	_assert(String(vol.call("get_interaction_profile")) == "editing", "editing profile applied")
	_assert(absf(float(vol.call("get_poke_sensitivity")) - 0.75) < 0.001, "editing lowers poke sensitivity")
	_assert(absf(float(vol.call("get_poke_damping")) - 2.5) < 0.001, "editing raises damping for precision")
	_assert(absf(float(vol.call("get_rotation_snap_deg")) - 15.0) < 0.001, "editing enables 15 deg snapping")
	vol.call("apply_interaction_rules", {"interaction_profile": "showcase", "poke_sensitivity": 0.9})
	_assert(String(vol.call("get_interaction_profile")) == "showcase", "showcase profile applied")
	_assert(absf(float(vol.call("get_poke_max_speed")) - 7.0) < 0.001, "showcase raises max spin speed")
	_assert(absf(float(vol.call("get_poke_sensitivity")) - 0.9) < 0.001, "explicit rule overrides profile value")
	vol.call("apply_interaction_rules", {"interaction_profile": "balanced"})
	_assert(String(vol.call("get_interaction_profile")) == "balanced" and absf(float(vol.call("get_poke_sensitivity")) - 1.0) < 0.001, "balanced profile resets gains")
	vol.free()


func _test_webcam_bridge_payload() -> void:
	var bridge = WebcamBridge.new()
	bridge.enabled = true
	bridge.udp_port = 42651
	root.add_child(bridge)
	await process_frame
	var point_joints: Array[Vector3] = _make_synthetic_hand(true, "point")
	var payload: Dictionary = {"handedness": "right", "joints": []}
	for p in point_joints:
		(payload["joints"] as Array).append([p.x, p.y, p.z])
	var updated: int = int(bridge.call("ingest_payload", payload, Transform3D.IDENTITY))
	_assert(updated == 1, "webcam bridge ingests one right-hand payload")
	var ov: Dictionary = bridge.call("get_override", 1)
	_assert(bool(ov.get("active", false)), "webcam override is active")
	_assert(String(ov.get("mode", "")) == "bare_hand", "webcam override uses bare_hand mode")
	_assert(bool(ov.get("has_valid_aim", false)) and ov.has("aim_origin") and ov.has("aim_direction"), "webcam override carries index aim ray")
	_assert(bool(ov.get("pointing", false)), "pointing hand sets pointing flag for poke/momentum")
	_assert(not bool(ov.get("pinch", false)), "open pointing hand is not pinching")
	var left_before: Dictionary = bridge.call("get_override", 0)
	_assert(left_before.is_empty(), "left hand override stays empty")
	var fist_joints: Array[Vector3] = _make_synthetic_hand(true, "fist_grip")
	var fist_payload: Dictionary = {"handedness": "right", "joints": []}
	for p in fist_joints:
		(fist_payload["joints"] as Array).append([p.x, p.y, p.z])
	bridge.call("ingest_payload", fist_payload, Transform3D.IDENTITY)
	var fist_ov: Dictionary = bridge.call("get_override", 1)
	_assert(bool(fist_ov.get("grip", false)), "fist hand sets grip flag")
	var pinch_joints: Array[Vector3] = _make_synthetic_hand(true, "pinch")
	var pinch_payload: Dictionary = {"handedness": "right", "joints": []}
	for p in pinch_joints:
		(pinch_payload["joints"] as Array).append([p.x, p.y, p.z])
	_assert(int(bridge.call("ingest_payload", pinch_payload, Transform3D.IDENTITY)) == 1, "webcam bridge ingests pinch payload")
	var pinch_ov: Dictionary = bridge.call("get_override", 1)
	_assert(bool(pinch_ov.get("pinch", false)), "pinch hand sets pinch flag")
	var left_payload: Dictionary = {"handedness": "left", "joints": pinch_payload["joints"]}
	_assert(int(bridge.call("ingest_payload", left_payload, Transform3D.IDENTITY)) == 1, "webcam bridge ingests left-hand payload")
	var left_ov: Dictionary = bridge.call("get_override", 0)
	_assert(bool(left_ov.get("active", false)) and bool(left_ov.get("pinch", false)), "left-hand pinch payload lands on left override")
	var bad_payload: Dictionary = {"handedness": "right", "joints": [[0, 0, 0]]}
	_assert(int(bridge.call("ingest_payload", bad_payload, Transform3D.IDENTITY)) == 0, "malformed payload (wrong joint count) is rejected")
	root.remove_child(bridge)
	bridge.free()

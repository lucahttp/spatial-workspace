class_name SpatialXRHandInputProcessor
extends RefCounted
## Processes bare-hand tracking joints, gesture libraries (template poses,
## body-relative poses, action bridge, microgestures), rest-zone & two-hand
## overlap arbitration, pointer arming, and aim smoothing.
##
## Extracted from SpatialXRManager so hand tracking math and gesture pipeline
## stay modular and testable without bloating the XR facade.

const OneEuroFilterScript := preload("res://scripts/xr/one_euro_filter.gd")
const HandGeometryScript := preload("res://scripts/xr/hand_geometry.gd")
const HandPoseEngineScript := preload("res://scripts/xr/hand_pose_engine.gd")
const HandPoseLibraryScript := preload("res://scripts/xr/hand_pose_library.gd")
const PicoGestureGuardScript := preload("res://scripts/xr/pico_system_gesture_guard.gd")

const REST_ZONE_DROP_Y_M := 0.48
const REST_ZONE_EXIT_DROP_Y_M := 0.40
const REST_ZONE_HARD_DROP_Y_M := 0.80
const REST_ZONE_MIN_FWD_DOT := 0.12
const REST_ZONE_EXIT_FWD_DOT := 0.18
const REST_ZONE_HARD_MIN_FWD_DOT := -0.25
const REST_ZONE_MIN_DIST_M := 0.05
const REST_ZONE_MAX_DIST_M := 1.80
const REST_ZONE_EXIT_MAX_DIST_M := 1.90
const REST_ZONE_HARD_MAX_DIST_M := 2.40
const REST_ZONE_ENGAGED_PRE_PINCH := 0.12
const REST_ZONE_UI_ENGAGED_RADIUS_M := 0.45
const OVERLAP_PROXIMITY_ENTER_M := 0.12
const OVERLAP_PROXIMITY_EXIT_M := 0.165
const OVERLAP_CONE_ENTER_DEG := 13.0
const OVERLAP_CONE_EXIT_DEG := 18.0
const OVERLAP_DEPTH_WINDOW_M := 0.38
const OVERLAP_DEPTH_SEPARATION_M := 0.09
const OVERLAP_HOLD_GRACE_SEC := 0.25
const OVERLAP_SPIKE_MAX_JUMP_M := 0.15
const OVERLAP_RECOVERY_SEC := 0.14
const HAND_POINTER_ARM_DWELL_SEC := 0.05
const HAND_POINTER_DISARM_GRACE_SEC := 0.55
const HAND_POINTER_UI_DISARM_GRACE_SEC := 0.85
const THUMB_TAP_CLICK_PULSE_SEC := 0.085
const INDEX_AIM_MAX_DEFLECTION_DEG := 75.0
const INDEX_AIM_WEIGHT := 0.90
const NEAR_FIELD_PROXIMITY_MIN_M := 0.10

## Per-hand cadence budget for optional template/body-pose gesture modules.
## Template matching and body-relative pose detection do not need 72 Hz; run
## them at ~15-20 Hz per hand (0.05 s accumulated dt). Always evaluate on the
## first call for a hand and on state transitions that clear poses
## (rest/occluded/invalid/tracking cancelled).
const GESTURE_MODULE_INTERVAL_SEC := 0.05

## Reusable per-hand buffers so process_bare_hand_pinch stops allocating new
## joint/radii/flags arrays every frame. 26 Vector3 per hand, plus one
## PackedFloat32Array and one PackedInt64Array of JOINT_COUNT length per hand.
## Joint buffers are two properly typed Array[Vector3] fields (GDScript cannot
## support nested typed collections like Array[Array[Vector3]]).
var _hand_joint_buf_l: Array[Vector3] = []
var _hand_joint_buf_r: Array[Vector3] = []
var _hand_joint_radii_buf: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var _hand_joint_flags_buf: Array[PackedInt64Array] = [PackedInt64Array(), PackedInt64Array()]

## Throttle accumulators and first-eval guards for optional gesture modules.
## keyed by hand (0/1). _gesture_last_eval[hand] holds the accumulated dt since
## the last module evaluation; _gesture_ever_eval[hand] tracks whether the
## hand was ever evaluated (used to force first call).
var _gesture_last_eval: Array[float] = [0.0, 0.0]
var _gesture_ever_eval: Array[bool] = [false, false]


## Per-hand palm-menu exemption flags (also mirrored from XRManager state).
var _palm_menu_open: Array[bool] = [false, false]
## PICO OS 6 palm invocation policy + system gesture guard (palm + pinch).
var _pico_palm_policy: RefCounted = null
var _pico_system_guard: RefCounted = null
var _pico_system_gesture_active: bool = false


func _ensure_pico_guards() -> void:
	if _pico_palm_policy == null:
		_pico_palm_policy = PicoGestureGuardScript.PalmInvocationPolicy.new()
	if _pico_system_guard == null:
		_pico_system_guard = PicoGestureGuardScript.SystemGestureGuard.new()


func set_system_gesture_active(active: bool) -> void:
	_pico_system_gesture_active = active
	_ensure_pico_guards()
	_pico_system_guard.call("notify_system_gesture", active, Time.get_ticks_msec())


func is_system_gesture_active() -> bool:
	return _pico_system_gesture_active


func is_app_interaction_paused_by_system_gesture() -> bool:
	_ensure_pico_guards()
	return bool(_pico_system_guard.call("should_pause_app_interaction", Time.get_ticks_msec()))


func get_pico_palm_policy() -> RefCounted:
	_ensure_pico_guards()
	return _pico_palm_policy


func get_pico_system_guard() -> RefCounted:
	_ensure_pico_guards()
	return _pico_system_guard


## Explicit palm-menu state setter so hand-menu interaction can opt a hand out
## of two-hand self-occlusion arbitration when the opposite hand reaches in to
## tap a palm pill.
func set_palm_menu_open(hand: int, open: bool) -> void:
	if hand < 0 or hand > 1:
		return
	_palm_menu_open[hand] = open


func is_palm_menu_open(mgr: Node, hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	if _palm_menu_open[hand]:
		return true
	if mgr != null:
		var active_var: Variant = mgr.get("_hand_palm_menu_active")
		if active_var is Array:
			var active_arr: Array = active_var as Array
			if hand < active_arr.size():
				return bool(active_arr[hand])
	return false


func ensure_hand_gesture_modules(mgr: Node) -> void:
	if mgr._gesture_modules_initialized:
		return
	mgr._gesture_modules_initialized = true
	mgr._pose_library = HandPoseLibraryScript.new()
	var load_err: Error = mgr._pose_library.load_from_file(HandPoseLibraryScript.DEFAULT_LIBRARY_PATH)
	if load_err != OK or mgr._pose_library.templates.is_empty():
		mgr._pose_library = HandPoseLibraryScript.make_default_library()
	if mgr._body_pose_detector != null and mgr._body_pose_detector.get_definition_count() == 0:
		mgr._body_pose_detector.make_default_definitions()


## Returns the reusable typed joint buffer for a hand (0 = left, 1 = right),
## sized to JOINT_COUNT. Always returns the same Array[Vector3] instance for
## the same hand so callers never reallocate per frame.
func _get_hand_joint_buf(hand: int) -> Array[Vector3]:
	var buf: Array[Vector3] = _hand_joint_buf_l if hand == 0 else _hand_joint_buf_r
	if buf.size() < HandPoseEngineScript.JOINT_COUNT:
		buf.resize(HandPoseEngineScript.JOINT_COUNT)
	return buf


## Reads the hand's 26 joints into a preallocated per-hand buffer without
## reallocating. Returns the same out_joints Array instance that was passed in,
## filled with joint origins. Callers must treat the returned Array as scratch
## valid only until the next read_hand_joints_into call for the same hand.
##
## origin_xf: world origin transform (typically mgr._world_origin_transform()).
## tracker: XRHandTracker for the hand.
## out_joints: Array[Vector3] of at least JOINT_COUNT length (reused per hand).
func read_hand_joints_into(mgr: Node, origin_xf: Transform3D, tracker: XRHandTracker, out_joints: Array[Vector3]) -> Array[Vector3]:
	var joint_count: int = HandPoseEngineScript.JOINT_COUNT
	if out_joints.size() < joint_count:
		out_joints.resize(joint_count)
	for j in range(joint_count):
		out_joints[j] = mgr._hand_joint_world_xf(origin_xf, tracker, j).origin
	return out_joints


## Reads the hand's 26 joints into a freshly allocated Array[Vector3]. Kept for
## backward compatibility with existing callers and unit tests.
##
## See read_hand_joints_into() for the allocation-free variant.
func read_hand_joints(mgr: Node, origin_xf: Transform3D, tracker: XRHandTracker) -> Array[Vector3]:
	var joint_count: int = HandPoseEngineScript.JOINT_COUNT
	var joints: Array[Vector3] = []
	joints.resize(joint_count)
	for j in range(joint_count):
		joints[j] = mgr._hand_joint_world_xf(origin_xf, tracker, j).origin
	return joints


func clear_template_pose(mgr: Node, hand: int) -> void:
	if hand < 0 or hand > 1:
		return
	if not mgr._last_template_poses[hand].is_empty():
		mgr._last_template_poses[hand] = ""
		mgr._last_template_confidence[hand] = 0.0
		mgr.hand_template_pose_changed.emit(hand, "", 0.0)


func process_hand_gesture_modules(
	mgr: Node,
	hand: int,
	joints: Array[Vector3],
	origin_xf: Transform3D,
	tracker: XRHandTracker,
	delta: float,
	in_rest: bool,
	occluded: bool,
	next_trigger: bool,
	next_grip: bool,
	run_template: bool = true,
	run_body: bool = true
) -> void:
	if hand < 0 or hand > 1:
		return
	ensure_hand_gesture_modules(mgr)

	# Throttle optional template/body-pose work to ~15-20 Hz per hand (~0.05 s
	# accumulated dt). Always evaluate on the first call for a hand and on
	# state transitions that clear poses (rest/occluded/invalid/tracking
	# cancelled) so gesture recognition never misses an intentional pose and
	# transitions are not delayed. Hold timers in HandBodyPoseDetector use the
	# accumulated eval_dt so they stay accurate across throttled frames.
	# The action bridge always runs every frame (even when modules throttle or
	# are disabled) so pinch -> trigger / fist -> grip never drop a frame.
	_gesture_last_eval[hand] += delta
	var force_eval: bool = (not _gesture_ever_eval[hand]) or (not mgr._hand_tracking_valid[hand]) or in_rest or occluded
	var run_modules: bool = (run_template or run_body) and (force_eval or _gesture_last_eval[hand] >= GESTURE_MODULE_INTERVAL_SEC)
	if run_modules:
		_gesture_ever_eval[hand] = true
		var eval_dt: float = maxf(_gesture_last_eval[hand], delta)
		_gesture_last_eval[hand] = 0.0

		# 1. Template pose catalogue (palm-normalized 26-joint templates + mirroring).
		if run_template:
			if not mgr._pose_library_enabled:
				clear_template_pose(mgr, hand)
			elif mgr._pose_library != null:
				if in_rest or occluded:
					clear_template_pose(mgr, hand)
				else:
					var match_res: Dictionary = mgr._pose_library.match_pose(
						joints,
						hand == mgr.Hand.RIGHT,
						mgr._last_template_poses[hand],
						0.015
					)
					var matched: bool = bool(match_res.get("matched", false))
					var next_name: String = String(match_res.get("name", "")) if matched else ""
					mgr._last_template_confidence[hand] = float(match_res.get("confidence", 0.0))
					if next_name != mgr._last_template_poses[hand]:
						mgr._last_template_poses[hand] = next_name
						mgr.hand_template_pose_changed.emit(hand, next_name, mgr._last_template_confidence[hand])

		# 2. Body-relative poses (shoulder->hand polar angles + wrist orientation).
		if run_body:
			if not mgr._body_poses_enabled:
				if mgr._body_pose_detector != null:
					mgr._body_pose_detector.reset_hand(hand)
				mgr._last_body_poses[hand] = []
			elif mgr._body_pose_detector != null:
				var cam: XRCamera3D = mgr._xr_camera()
				var head_basis: Basis = cam.global_basis.orthonormalized() if cam != null else Basis.IDENTITY
				var head_xf: Transform3D = Transform3D(head_basis, cam.global_position if cam != null else Vector3.ZERO)
				var wrist_xf: Transform3D = mgr._hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_WRIST)
				var body_events: Array[Dictionary] = mgr._body_pose_detector.evaluate_all(
					wrist_xf.origin,
					wrist_xf.basis,
					head_xf,
					hand,
					eval_dt
				)
				mgr._last_body_poses[hand] = body_events
				for ev in body_events:
					var ev_phase: String = ""
					if bool(ev.get("started", false)):
						ev_phase = "started"
					elif bool(ev.get("ended", false)):
						ev_phase = "ended"
					elif bool(ev.get("held", false)):
						ev_phase = "held"
					if not ev_phase.is_empty():
						mgr.hand_body_pose_event.emit(hand, String(ev.get("name", "")), ev_phase, ev)

	# 3. Controller-style action bridge (pinch -> trigger, fist -> grip).
	if mgr._action_bridge != null:
		mgr._action_bridge.update_hand(hand, next_trigger, next_grip, Vector2.ZERO, false, false, false, false, delta)


func reset_bare_hand_state(mgr: Node, hand: int) -> void:
	mgr._pose_engine.reset_hand(hand)
	mgr._aim_stabilizer.reset_hand(hand)
	mgr._microgesture_engine.reset_hand(hand)
	clear_template_pose(mgr, hand)
	if mgr._action_bridge != null:
		mgr._action_bridge.reset_hand(hand)
	if mgr._body_pose_detector != null:
		mgr._body_pose_detector.reset_hand(hand)
	if hand >= 0 and hand <= 1:
		mgr._last_body_poses[hand] = []
		_gesture_ever_eval[hand] = false
		_gesture_last_eval[hand] = 0.0
	mgr._hand_pinch_gap_m[hand] = 0.10
	mgr._hand_pre_pinch_factor[hand] = 0.0
	mgr._aim_latched[hand] = false
	mgr._last_microgesture_scroll[hand] = Vector2.ZERO
	mgr._hand_pinch_strength[hand] = 0.0
	mgr._hand_grab_points[hand] = Vector3.ZERO
	mgr._hand_index_extended[hand] = false
	mgr._hand_pointer_armed[hand] = false
	mgr._hand_pointer_arm_timer[hand] = 0.0
	mgr._hand_pointer_disarm_timer[hand] = 0.0
	mgr._hand_pointer_pointing[hand] = false
	mgr._hand_index_aim_blend[hand] = 0.0
	mgr._hand_thumb_tap_pulse_timer[hand] = 0.0
	mgr._hand_cached_index_ray_dir[hand] = Vector3.FORWARD
	mgr._hand_cached_index_ray_origin[hand] = Vector3.ZERO
	mgr._grip_just_pressed[hand] = false
	mgr._trigger_just_pressed[hand] = false
	if not mgr._grip_down[hand]:
		mgr._grip_owners[hand] = null
	if not mgr._trigger_down[hand]:
		mgr._pinch_owners[hand] = null
	mgr._hand_in_rest_zone[hand] = false
	mgr._hand_occluded_by_other[hand] = false
	mgr._overlap_hold_timer[hand] = 0.0
	mgr._has_clean_hand_pos[hand] = false
	mgr._hand_tracking_valid[hand] = false
	mgr._hand_reacquire_frames[hand] = 0
	mgr._aim_spike_frames[hand] = 0
	mgr._palm_up_pending[hand] = false
	if mgr._hand_pose_names[hand] != "idle":
		mgr._hand_pose_names[hand] = "idle"
		mgr.hand_pose_changed.emit(hand, "idle", false)
	if mgr._hand_palm_menu_active[hand]:
		mgr._hand_palm_menu_active[hand] = false
		_sync_router_palm_menu(mgr, hand, false)
		mgr.palm_menu_toggled.emit(hand, false, mgr._hand_palm_transforms[hand])


func update_hand_pointer_state(mgr: Node, hand: int, point_pose: bool, pinch_held: bool, blocked: bool, delta: float) -> void:
	if hand < 0 or hand > 1:
		return
	var dt: float = maxf(delta, 0.001)
	if blocked:
		mgr._hand_pointer_arm_timer[hand] = 0.0
		mgr._hand_pointer_pointing[hand] = false
		if not mgr._hand_pointer_armed[hand] or pinch_held:
			mgr._hand_pointer_disarm_timer[hand] = 0.0
			if not pinch_held:
				mgr._hand_pointer_armed[hand] = false
			return
		# Rest/occlusion can be transient while reaching for the bottom chrome.
		# Keep the pointer armed through the normal grace instead of dropping
		# it on the first blocked frame.
		mgr._hand_pointer_disarm_timer[hand] += dt
		var blocked_grace: float = HAND_POINTER_DISARM_GRACE_SEC
		if mgr != null and mgr.has_method("is_hand_over_ui_surface") and bool(mgr.call("is_hand_over_ui_surface", hand)):
			blocked_grace = HAND_POINTER_UI_DISARM_GRACE_SEC
		if mgr._hand_pointer_disarm_timer[hand] >= blocked_grace:
			mgr._hand_pointer_armed[hand] = false
			mgr._hand_pointer_disarm_timer[hand] = 0.0
		return
	mgr._hand_pointer_pointing[hand] = point_pose
	if point_pose:
		mgr._hand_pointer_arm_timer[hand] += dt
		mgr._hand_pointer_disarm_timer[hand] = 0.0
		if mgr._hand_pointer_arm_timer[hand] >= HAND_POINTER_ARM_DWELL_SEC:
			mgr._hand_pointer_armed[hand] = true
		return
	mgr._hand_pointer_arm_timer[hand] = 0.0
	if not mgr._hand_pointer_armed[hand]:
		return
	if pinch_held:
		mgr._hand_pointer_disarm_timer[hand] = 0.0
		return
	mgr._hand_pointer_disarm_timer[hand] += dt
	var grace_sec: float = HAND_POINTER_DISARM_GRACE_SEC
	if mgr != null and mgr.has_method("is_hand_over_ui_surface") and bool(mgr.call("is_hand_over_ui_surface", hand)):
		grace_sec = HAND_POINTER_UI_DISARM_GRACE_SEC
	if mgr._hand_pointer_disarm_timer[hand] >= grace_sec:
		mgr._hand_pointer_armed[hand] = false
		mgr._hand_pointer_disarm_timer[hand] = 0.0


## Bare hands may expose the OpenXR hand_interaction_ext profile through the
## XRController3D shim; that is still hand tracking, not a physical controller,
## so it must never block palm-menu invocation. Only a real controller does.
static func is_palm_menu_controller_active(has_hand_ext: bool, physical_controller_active: bool) -> bool:
	if has_hand_ext and not physical_controller_active:
		return false
	return physical_controller_active


func process_bare_hand_pinch(mgr: Node, hand: int, delta: float) -> void:
	var hand_name := "left" if hand == mgr.Hand.LEFT else "right"
	var tracker: XRHandTracker = mgr._hand_tracker(hand_name)
	var controller: XRController3D = mgr.get_controller(hand)
	var profile: String = mgr._controller_tracker_profile(hand)
	var is_hand_profile: bool = profile.contains("hand_interaction") or profile.contains("/hand")
	var has_hand_ext: bool = controller != null and controller.get_is_active() and is_hand_profile

	var native_pinch := 0.0
	var native_grasp := 0.0
	var native_trigger_down := false
	var native_grip_down := false
	if has_hand_ext:
		native_pinch = controller.get_float(mgr.ACTION_TRIGGER)
		native_grasp = controller.get_float(mgr.ACTION_GRIP)
		native_trigger_down = native_pinch > mgr._trigger_threshold or controller.is_button_pressed("trigger_click") or controller.is_button_pressed("trigger")
		native_grip_down = native_grasp > mgr._grip_threshold or controller.is_button_pressed("grip_click") or controller.is_button_pressed("grip")

	if tracker != null and tracker.has_tracking_data and mgr._hand_tracker_has_valid_pose(hand):
		var origin_xf: Transform3D = mgr._world_origin_transform()
		# Reuse preallocated per-hand buffers instead of allocating new
		# joint/radii/flags arrays every frame.
		var joints: Array[Vector3] = read_hand_joints_into(mgr, origin_xf, tracker, _get_hand_joint_buf(hand))
		var joint_radii: PackedFloat32Array = _hand_joint_radii_buf[hand]
		var joint_flags: PackedInt64Array = _hand_joint_flags_buf[hand]
		joint_radii.resize(HandPoseEngineScript.JOINT_COUNT)
		joint_flags.resize(HandPoseEngineScript.JOINT_COUNT)
		for j in range(HandPoseEngineScript.JOINT_COUNT):
			joint_radii[j] = tracker.get_hand_joint_radius(j)
			joint_flags[j] = tracker.get_hand_joint_flags(j)

		var cam: XRCamera3D = mgr._xr_camera()
		var head_pos := cam.global_position if cam != null else Vector3.ZERO
		var head_fwd: Vector3 = -cam.global_basis.z if cam != null else Vector3.FORWARD
		var palm_pos: Vector3 = joints[XRHandTracker.HAND_JOINT_PALM]
		var is_holding_claim: bool = (mgr._pinch_owners[hand] != null) or (mgr._grip_owners[hand] != null)
		var res: Dictionary = mgr._pose_engine.update_hand(hand, joints, head_pos, delta, joint_radii, joint_flags)
		var tracking_cancelled_now: bool = bool(res.get("tracking_cancelled", false))
		var tracking_valid_now: bool = bool(res.get("tracking_valid", false)) and not tracking_cancelled_now
		# The rest-zone guard must only silence a relaxed hand. A hand that is
		# pointing, pinching, pre-pinching or hovering an interactive surface
		# is engaged even when its palm drops to the bottom chrome (grab bar /
		# close orb) and must not be treated as resting.
		var engaged_gesture: bool = bool(res.get("is_point_poke", false)) \
			or bool(res.get("is_pinch_index", false)) \
			or bool(res.get("is_fist_grip", false)) \
			or bool(res.get("trigger", false)) \
			or bool(res.get("grip", false)) \
			or (float(res.get("index_curl", 1.0)) < 0.46 and float(res.get("pre_pinch_factor", 0.0)) >= REST_ZONE_ENGAGED_PRE_PINCH)
		var engaged_ui: bool = _hand_near_interactive_surface(mgr, hand, palm_pos)
		var in_rest: bool = evaluate_hand_rest_zone(
			palm_pos,
			head_pos,
			head_fwd,
			is_holding_claim,
			mgr._hand_in_rest_zone[hand],
			engaged_gesture or engaged_ui
		)
		mgr._hand_in_rest_zone[hand] = in_rest
		mgr._hand_tracking_valid[hand] = tracking_valid_now
		if tracking_valid_now:
			mgr._hand_reacquire_frames[hand] = mini(mgr._hand_reacquire_frames[hand] + 1, 10)
		else:
			mgr._hand_reacquire_frames[hand] = 0
		mgr._palm_up_pending[hand] = tracking_valid_now and (bool(res.get("palm_up_pending", false)) or bool(res.get("is_palm_up", false)) or bool(res.get("palm_up_held", false)))
		if tracking_cancelled_now:
			clear_template_pose(mgr, hand)
			if mgr._action_bridge != null:
				mgr._action_bridge.reset_hand(hand)
			if mgr._body_pose_detector != null:
				mgr._body_pose_detector.reset_hand(hand)
			mgr._last_body_poses[hand] = []
			mgr._hand_pointer_armed[hand] = false
			mgr._hand_pointer_arm_timer[hand] = 0.0
			mgr._hand_pointer_disarm_timer[hand] = 0.0
			mgr._hand_pointer_pointing[hand] = false
			# Tracking cancelled: force the next gesture-module evaluation to
			# re-detect poses once tracking returns (never leave a stale pose).
			_gesture_ever_eval[hand] = false
		elif not tracking_valid_now:
			clear_template_pose(mgr, hand)
			if mgr._body_pose_detector != null:
				mgr._body_pose_detector.reset_hand(hand)
			mgr._last_body_poses[hand] = []
			_gesture_ever_eval[hand] = false

		var next_trigger: bool = bool(res.get("trigger", false))
		var next_grip: bool = bool(res.get("grip", false))
		var is_middle_click_now: bool = bool(res.get("is_pointing_middle_click", false))
		var is_index_pinch_raw: bool = bool(res.get("is_pinch_index", false))
		_ensure_pico_guards()
		var palm_now_ms: int = Time.get_ticks_msec()
		var sys_active_now: bool = _pico_system_gesture_active
		if mgr.has_method("is_system_gesture_active"):
			sys_active_now = bool(mgr.call("is_system_gesture_active"))
		_pico_system_guard.call("update", sys_active_now, palm_now_ms)
		var policy_head_forward: Vector3 = head_fwd
		var palm_normal: Vector3 = res.get("palm_normal", Vector3.UP) as Vector3
		var palm_up_posture: bool = bool(res.get("is_palm_up", false)) \
			or (bool(res.get("is_open_palm", false)) and palm_normal.y > 0.40)
		var policy_palm_facing: Vector3 = -palm_normal
		var physical_controller_active: bool = mgr.has_method("is_physical_controller_active") and bool(mgr.call("is_physical_controller_active", hand))
		var palm_controller_active: bool = is_palm_menu_controller_active(has_hand_ext, physical_controller_active)
		var palm_policy_res: Dictionary = _pico_palm_policy.call("evaluate", {
			"hand": hand,
			"tracking_valid": tracking_valid_now,
			"palm_pos": palm_pos,
			"head_pos": head_pos,
			"head_forward": policy_head_forward,
			"palm_normal": policy_palm_facing,
			"palm_up": palm_up_posture,
			"open_palm": bool(res.get("is_open_palm", false)),
			"pinch_or_grip": bool(res.get("trigger", false)) or bool(res.get("grip", false)) or bool(res.get("is_pinch_index", false)),
			"system_gesture_active": bool(_pico_system_guard.call("get_state", palm_now_ms).get("active", false)),
			"controller_active": palm_controller_active,
			"menu_open": bool(mgr._hand_palm_menu_active[hand]) or _palm_menu_open[hand],
			"now_ms": palm_now_ms,
		}, delta) as Dictionary
		var sys_paused_now: bool = bool(_pico_system_guard.call("should_pause_app_interaction", palm_now_ms))
		var next_palm_menu: bool = mgr._palm_menu_enabled \
			and (bool(palm_policy_res.get("open", false)) or bool(palm_policy_res.get("keep_open", false))) \
			and not bool(_pico_system_guard.call("should_suppress_palm_menu", palm_now_ms))
		var is_point_poke_raw: bool = bool(res.get("is_point_poke", false))
		var index_tip_xf: Transform3D = mgr._hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP)
		var index_tip_pos: Vector3 = index_tip_xf.origin
		var index_tip_dir: Vector3 = -index_tip_xf.basis.z.normalized()
		var near_probe_hit: Dictionary = {}
		var next_near_field: bool = false
		var occluded: bool = mgr._hand_occluded_by_other[hand]
		if mgr._near_field_enabled and is_point_poke_raw and not in_rest and not occluded and not next_grip:
			var world_nf: World3D = mgr.get_viewport().find_world_3d()
			if world_nf != null and index_tip_pos.is_finite() and index_tip_dir.is_finite() and index_tip_dir.length_squared() > 0.0001:
				var probe_dist: float = maxf(mgr._near_field_poke_depth_m * 3.0, NEAR_FIELD_PROXIMITY_MIN_M)
				var probe_q := PhysicsRayQueryParameters3D.create(index_tip_pos, index_tip_pos + index_tip_dir * probe_dist, 0x0002)
				probe_q.collide_with_areas = true
				probe_q.collide_with_bodies = false
				near_probe_hit = world_nf.direct_space_state.intersect_ray(probe_q)
				if not near_probe_hit.is_empty():
					next_near_field = true

		if occluded:
			if mgr._trigger_down[hand] or mgr._grip_down[hand]:
				mgr._overlap_hold_timer[hand] += maxf(delta, 0.001)
				if mgr._overlap_hold_timer[hand] <= OVERLAP_HOLD_GRACE_SEC:
					next_trigger = mgr._trigger_down[hand]
					next_grip = mgr._grip_down[hand]
				else:
					next_trigger = false
					next_grip = false
					mgr._hand_thumb_tap_pulse_timer[hand] = 0.0
			else:
				mgr._overlap_hold_timer[hand] = 0.0
				next_trigger = false
				next_grip = false
				mgr._hand_thumb_tap_pulse_timer[hand] = 0.0
			next_palm_menu = false
			next_near_field = false
			mgr._microgesture_engine.reset_hand(hand)
			mgr._last_microgesture_scroll[hand] = Vector2.ZERO
		else:
			mgr._overlap_hold_timer[hand] = 0.0

		if in_rest:
			next_trigger = false
			next_grip = false
			next_palm_menu = false
			next_near_field = false
			mgr._hand_thumb_tap_pulse_timer[hand] = 0.0
			mgr._microgesture_engine.reset_hand(hand)
			mgr._last_microgesture_scroll[hand] = Vector2.ZERO

		if sys_paused_now:
			next_trigger = false
			next_grip = false
			next_palm_menu = false
			next_near_field = false

		if next_near_field != mgr._near_field_active[hand]:
			mgr._near_field_active[hand] = next_near_field
			mgr.set_near_field_interaction(hand, next_near_field)

		# Run microgestures BEFORE finalizing trigger so a thumb_tap while
		# pointing emits a zero-latency click pulse on the exact same frame.
		var hand_source_allows_micro: bool = tracker.hand_tracking_source != XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER
		if mgr._microgestures_enabled and not sys_paused_now and tracking_valid_now and hand_source_allows_micro and not in_rest and not occluded and not next_grip and not is_index_pinch_raw and not is_middle_click_now and not next_near_field:
			var palm_span: float = float(res.get("palm_span", 0.088))
			var mg: Dictionary = mgr._microgesture_engine.update_hand(hand, joints, delta, true, palm_span)
			mgr._last_microgesture_scroll[hand] = mg.get("scroll_rate", Vector2.ZERO) as Vector2
			if mgr._last_microgesture_scroll[hand].length_squared() > 0.0001:
				mgr.microgesture_scroll.emit(hand, mgr._last_microgesture_scroll[hand])
			var ev: String = String(mg.get("event", ""))
			if not ev.is_empty():
				if ev == "thumb_tap" and mgr._hand_pointer_armed[hand]:
					mgr._hand_thumb_tap_pulse_timer[hand] = THUMB_TAP_CLICK_PULSE_SEC
				mgr.microgesture_triggered.emit(hand, ev, joints[XRHandTracker.HAND_JOINT_THUMB_TIP])
				for node in mgr.get_tree().get_nodes_in_group("hand_visuals"):
					if node != null and node.has_method("trigger_microgesture_pulse"):
						node.call("trigger_microgesture_pulse", hand, ev)
		else:
			mgr._microgesture_engine.reset_hand(hand)
			mgr._last_microgesture_scroll[hand] = Vector2.ZERO

		var thumb_tap_click_active: bool = false
		if mgr._hand_thumb_tap_pulse_timer[hand] > 0.0:
			thumb_tap_click_active = true
			next_trigger = true
			mgr._hand_thumb_tap_pulse_timer[hand] = maxf(0.0, mgr._hand_thumb_tap_pulse_timer[hand] - maxf(delta, 0.001))

		var is_pointing_click: bool = is_middle_click_now or thumb_tap_click_active
		var point_pose_now: bool = is_point_poke_raw and not next_grip and ((not next_trigger) or is_pointing_click)
		var pointer_blocked: bool = in_rest or occluded or next_grip or sys_paused_now
		if sys_paused_now:
			point_pose_now = false
		update_hand_pointer_state(mgr, hand, point_pose_now, next_trigger, pointer_blocked, delta)

		if next_trigger != mgr._trigger_down[hand]:
			mgr._trigger_down[hand] = next_trigger
			if not next_trigger:
				mgr._pinch_owners[hand] = null
			mgr.trigger_changed.emit(hand, next_trigger)

		if next_grip != mgr._grip_down[hand]:
			mgr._grip_down[hand] = next_grip
			if not next_grip:
				mgr._grip_owners[hand] = null
			mgr.grip_changed.emit(hand, next_grip)

		mgr._hand_pinch_strength[hand] = 0.0 if (in_rest or (occluded and not next_trigger)) else float(res.get("pinch_strength", 0.0))
		mgr._hand_pinch_gap_m[hand] = float(res.get("pinch_gap_m", 0.10))
		mgr._hand_pre_pinch_factor[hand] = 0.0 if in_rest else float(res.get("pre_pinch_factor", 0.0))
		mgr._hand_index_extended[hand] = (not in_rest and not occluded) and (is_point_poke_raw or (float(res.get("index_curl", 1.0)) < 0.34 and not next_grip))

		var blend_target: float = 1.0 if (mgr._hand_index_extended[hand] or mgr._hand_pointer_armed[hand]) else 0.0
		var freeze_index_aim: bool = (mgr._hand_pre_pinch_factor[hand] > 0.18 or next_trigger) and not is_pointing_click
		if not freeze_index_aim:
			mgr._hand_index_aim_blend[hand] = move_toward(mgr._hand_index_aim_blend[hand], blend_target, maxf(delta, 0.001) * 11.0)
			var live_idx_ray: Dictionary = HandGeometryScript.compute_index_pointing_ray(joints)
			if bool(live_idx_ray.get("valid", false)):
				mgr._hand_cached_index_ray_dir[hand] = live_idx_ray["direction"] as Vector3
				mgr._hand_cached_index_ray_origin[hand] = live_idx_ray["origin"] as Vector3

		var raw_grab_pos: Vector3 = res.get("grab_point", Vector3.ZERO) as Vector3
		var spiked: bool = false
		if (mgr._hands_overlapping or mgr._overlap_recovery_timer[hand] > 0.0) and mgr._has_clean_hand_pos[hand]:
			if raw_grab_pos.distance_to(mgr._last_clean_grab_pos[hand]) > OVERLAP_SPIKE_MAX_JUMP_M:
				raw_grab_pos = mgr._last_clean_grab_pos[hand].move_toward(raw_grab_pos, 0.045)
				spiked = true
		if occluded and mgr._has_clean_hand_pos[hand] and (mgr._trigger_down[hand] or mgr._grip_down[hand]):
			raw_grab_pos = mgr._last_clean_grab_pos[hand]
		mgr._hand_grab_points[hand] = raw_grab_pos
		if not occluded and not spiked and raw_grab_pos != Vector3.ZERO:
			mgr._last_clean_grab_pos[hand] = raw_grab_pos
			mgr._has_clean_hand_pos[hand] = true

		var palm_xf: Transform3D = mgr._hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_PALM)
		mgr._hand_palm_transforms[hand] = palm_xf

		var next_pose: String = String(res.get("pose_name", "idle"))
		if in_rest:
			next_pose = "rest"
		elif next_trigger:
			next_pose = "point" if is_pointing_click else "pinch"
		elif not occluded and is_point_poke_raw:
			next_pose = "point"
		elif next_grip:
			next_pose = "grip"
		elif occluded:
			next_pose = "occluded"
		if next_pose != mgr._hand_pose_names[hand]:
			mgr._hand_pose_names[hand] = next_pose
			mgr.hand_pose_changed.emit(hand, next_pose, next_pose != "idle" and next_pose != "rest")

		if next_palm_menu != mgr._hand_palm_menu_active[hand] or next_palm_menu:
			mgr._hand_palm_menu_active[hand] = next_palm_menu
			_sync_router_palm_menu(mgr, hand, next_palm_menu)
			mgr.palm_menu_toggled.emit(hand, next_palm_menu, palm_xf)

		if tracking_valid_now:
			process_hand_gesture_modules(mgr, hand, joints, origin_xf, tracker, delta, in_rest, occluded, next_trigger, next_grip)

		if next_near_field and not near_probe_hit.is_empty() and near_probe_hit.has("collider"):
			var hit_pos_nf: Vector3 = near_probe_hit.get("position", index_tip_pos) as Vector3
			if hit_pos_nf.distance_to(index_tip_pos) <= mgr._near_field_poke_depth_m * 1.5:
				mgr.set_hovered_collider_node(hand, near_probe_hit["collider"], hit_pos_nf, near_probe_hit.get("normal", Vector3.UP) as Vector3)
		return

	if mgr.has_method("is_hand_tracking_grace_active") and bool(mgr.call("is_hand_tracking_grace_active", hand)):
		_freeze_hand_during_tracking_grace(mgr, hand)
		return

	if has_hand_ext:
		if native_trigger_down != mgr._trigger_down[hand]:
			mgr._trigger_down[hand] = native_trigger_down
			if not native_trigger_down:
				mgr._pinch_owners[hand] = null
			mgr.trigger_changed.emit(hand, native_trigger_down)
		if native_grip_down != mgr._grip_down[hand]:
			mgr._grip_down[hand] = native_grip_down
			if not native_grip_down:
				mgr._grip_owners[hand] = null
			mgr.grip_changed.emit(hand, native_grip_down)
		mgr._hand_pinch_strength[hand] = native_pinch
		mgr._hand_grab_points[hand] = controller.global_position
		var ext_pose := "pinch" if native_trigger_down else ("grip" if native_grip_down else "idle")
		if ext_pose != mgr._hand_pose_names[hand]:
			mgr._hand_pose_names[hand] = ext_pose
			mgr.hand_pose_changed.emit(hand, ext_pose, ext_pose != "idle")
		clear_template_pose(mgr, hand)
		if mgr._body_pose_detector != null:
			mgr._body_pose_detector.reset_hand(hand)
		mgr._last_body_poses[hand] = []
		return

	var lost: Dictionary = mgr._pose_engine.on_tracking_lost(hand, delta)
	mgr._hand_tracking_valid[hand] = false
	mgr._hand_reacquire_frames[hand] = 0
	mgr._palm_up_pending[hand] = false
	var lost_trigger: bool = bool(lost.get("trigger", false))
	var lost_grip: bool = bool(lost.get("grip", false))
	if lost_trigger != mgr._trigger_down[hand]:
		mgr._trigger_down[hand] = lost_trigger
		if not lost_trigger:
			mgr._pinch_owners[hand] = null
		mgr.trigger_changed.emit(hand, lost_trigger)
	if lost_grip != mgr._grip_down[hand]:
		mgr._grip_down[hand] = lost_grip
		if not lost_grip:
			mgr._grip_owners[hand] = null
		mgr.grip_changed.emit(hand, lost_grip)
	if bool(lost.get("tracking_cancelled", false)):
		# Only clear the hand/pointer state once tracking loss is confirmed
		# (>= 120 ms). A 1-2 frame dropout keeps the pointer and aim alive for
		# the hold grace instead of flickering off mid-drag.
		reset_bare_hand_state(mgr, hand)


static func compute_bare_hand_aim_ray(
	joints: Array[Vector3],
	head_xf: Transform3D,
	hand: int,
	index_blend: float,
	pre_pinch_t: float,
	cached_finger_dir: Vector3 = Vector3.ZERO,
	cached_finger_origin: Vector3 = Vector3.ZERO,
	has_head: bool = true
) -> Dictionary:
	if joints.size() < HandPoseEngineScript.JOINT_COUNT:
		return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
	var palm_p: Vector3 = joints[XRHandTracker.HAND_JOINT_PALM]
	var wrist_p: Vector3 = joints[XRHandTracker.HAND_JOINT_WRIST]
	var idx_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL]
	if not (palm_p.is_finite() and wrist_p.is_finite() and idx_prox.is_finite()):
		return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
	var palm_anchor: Vector3 = palm_p.lerp(idx_prox, 0.55)
	var shoulder_ray: Vector3
	if has_head:
		var fwd_flat := Vector3(-head_xf.basis.z.x, 0.0, -head_xf.basis.z.z)
		if fwd_flat.length_squared() > 1e-4:
			fwd_flat = fwd_flat.normalized()
		else:
			fwd_flat = (-head_xf.basis.z).normalized()
		var right_flat := Vector3(head_xf.basis.x.x, 0.0, head_xf.basis.x.z)
		if right_flat.length_squared() > 1e-4:
			right_flat = right_flat.normalized()
		else:
			right_flat = head_xf.basis.x.normalized()
		var side := -1.0 if hand == 0 else 1.0
		var shoulder := head_xf.origin + Vector3(0.0, -0.22, 0.0) + right_flat * (0.17 * side) - fwd_flat * 0.04
		shoulder_ray = (palm_anchor - shoulder).normalized() if palm_anchor.distance_squared_to(shoulder) > 1e-4 else fwd_flat
	else:
		shoulder_ray = (idx_prox - wrist_p).normalized() if idx_prox.distance_to(wrist_p) > 0.03 else Vector3.FORWARD

	var forearm_vec: Vector3 = idx_prox - wrist_p
	var forearm_dir: Vector3 = forearm_vec.normalized() if forearm_vec.length() > 0.025 else shoulder_ray
	var forearm_palm_blend: Vector3 = forearm_dir * 0.55 + shoulder_ray * 0.45
	var forearm_palm_ray: Vector3 = forearm_palm_blend.normalized() if forearm_palm_blend.length_squared() > 1e-6 else shoulder_ray

	var blend: float = clampf(index_blend, 0.0, 1.0)
	var ray_dir: Vector3 = forearm_palm_ray
	var ray_origin: Vector3 = palm_anchor
	var finger_ray: Dictionary = HandGeometryScript.compute_index_pointing_ray(joints)
	var finger_valid: bool = bool(finger_ray.get("valid", false))
	var use_cached: bool = pre_pinch_t > 0.18 and cached_finger_dir.is_finite() and cached_finger_dir.length_squared() > 1e-4
	var active_finger_dir: Vector3 = Vector3.ZERO
	var active_finger_origin: Vector3 = palm_anchor
	if use_cached:
		active_finger_dir = cached_finger_dir.normalized()
		if cached_finger_origin.is_finite() and cached_finger_origin.length_squared() > 1e-6:
			active_finger_origin = cached_finger_origin
		elif finger_valid:
			active_finger_origin = finger_ray["origin"] as Vector3
	elif finger_valid:
		active_finger_dir = (finger_ray["direction"] as Vector3).normalized()
		active_finger_origin = finger_ray["origin"] as Vector3

	if (finger_valid or use_cached) and active_finger_dir.length_squared() > 1e-4 and blend > 0.001:
		var max_ang := deg_to_rad(INDEX_AIM_MAX_DEFLECTION_DEG)
		var ang := shoulder_ray.angle_to(active_finger_dir)
		var clamped_finger_dir := active_finger_dir
		if ang > max_ang and ang > 1e-4:
			clamped_finger_dir = shoulder_ray.slerp(active_finger_dir, max_ang / ang).normalized()
		var pointing_dir := shoulder_ray.slerp(clamped_finger_dir, INDEX_AIM_WEIGHT).normalized()
		ray_dir = forearm_palm_ray.slerp(pointing_dir, blend).normalized()
		ray_origin = palm_anchor.lerp(active_finger_origin, blend)

	if ray_origin.is_finite() and ray_origin.length_squared() > 1e-6 and ray_dir.is_finite() and ray_dir.length_squared() > 1e-6:
		return {
			"active": true,
			"origin": ray_origin,
			"direction": ray_dir,
			"finger_valid": finger_valid,
			"finger_direction": (finger_ray["direction"] as Vector3) if finger_valid else Vector3.ZERO,
			"finger_origin": (finger_ray["origin"] as Vector3) if finger_valid else Vector3.ZERO,
		}
	return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}


func raw_aim_ray(mgr: Node, hand: int) -> Dictionary:
	var controller: XRController3D = mgr.get_controller(hand)
	var profile: String = mgr._controller_tracker_profile(hand)
	var bare: bool = mgr.is_using_bare_hand(hand)
	var phys: bool = mgr.is_physical_controller_active(hand)

	if bare:
		if not mgr._hand_tracker_has_valid_pose(hand):
			return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
		var hand_name := "left" if hand == mgr.Hand.LEFT else "right"
		var tracker: XRHandTracker = mgr._hand_tracker(hand_name)
		if tracker != null and tracker.has_tracking_data:
			var origin_xf: Transform3D = mgr._world_origin_transform()
			var palm_c: Dictionary = mgr._hand_joint_world_xf_checked(origin_xf, tracker, XRHandTracker.HAND_JOINT_PALM)
			var wrist_c: Dictionary = mgr._hand_joint_world_xf_checked(origin_xf, tracker, XRHandTracker.HAND_JOINT_WRIST)
			var idx_prox_c: Dictionary = mgr._hand_joint_world_xf_checked(origin_xf, tracker, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL)
			if not (bool(palm_c.get("valid", false)) and bool(wrist_c.get("valid", false)) and bool(idx_prox_c.get("valid", false))):
				return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
			var joints: Array[Vector3] = read_hand_joints_into(mgr, origin_xf, tracker, _get_hand_joint_buf(hand))
			var cam: XRCamera3D = mgr._xr_camera()
			var has_head: bool = cam != null
			var head_xf: Transform3D = cam.global_transform if cam != null else Transform3D.IDENTITY
			var pre_pinch_t: float = clampf(mgr._hand_pre_pinch_factor[hand], 0.0, 1.0)
			if mgr.is_trigger_pressed(hand) and mgr._hand_thumb_tap_pulse_timer[hand] <= 0.0:
				pre_pinch_t = maxf(pre_pinch_t, 0.5)
			var aim_res: Dictionary = compute_bare_hand_aim_ray(
				joints,
				head_xf,
				hand,
				mgr._hand_index_aim_blend[hand],
				pre_pinch_t,
				mgr._hand_cached_index_ray_dir[hand],
				mgr._hand_cached_index_ray_origin[hand],
				has_head
			)
			if bool(aim_res.get("active", false)):
				return {
					"active": true,
					"origin": aim_res["origin"] as Vector3,
					"direction": aim_res["direction"] as Vector3,
				}
			return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
		if mgr._controller_has_valid_pose(controller) and (profile.contains("hand_interaction") or profile.contains("/hand")):
			var c_pos: Vector3 = controller.global_position
			var c_basis: Basis = controller.global_basis
			if c_pos.is_finite() and c_basis.z.is_finite() and c_basis.z.length_squared() > 1e-6 and c_pos.length_squared() > 1e-6:
				return {
					"active": true,
					"origin": c_pos,
					"direction": -c_basis.z.normalized(),
				}
		return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}

	if phys and mgr._controller_has_valid_pose(controller):
		var c_pos: Vector3 = controller.global_position
		var c_basis: Basis = controller.global_basis
		return {
			"active": true,
			"origin": c_pos,
			"direction": -c_basis.z.normalized(),
		}
	return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}


func update_aim_smoothing(mgr: Node, delta: float) -> void:
	var dt := maxf(delta, 0.001)
	for hand: int in [mgr.Hand.LEFT, mgr.Hand.RIGHT]:
		var raw := raw_aim_ray(mgr, hand)
		if not bool(raw.get("active", false)):
			# Keep the last valid ray frozen across a brief tracker dropout so
			# the pointer does not blink off for a single missing frame.
			var hold_grace: bool = mgr.is_using_bare_hand(hand) \
				and not mgr._hand_tracker_has_valid_pose(hand) \
				and float(mgr._bare_hand_mode_hold[hand]) > 0.0 \
				and mgr._smooth_init[hand] \
				and mgr._smooth_dir[hand].length_squared() > 0.0001
			if hold_grace:
				continue
			mgr._smooth_init[hand] = false
			mgr._smooth_origin[hand] = Vector3.ZERO
			mgr._smooth_dir[hand] = Vector3.ZERO
			mgr._prev_raw_origin[hand] = Vector3.ZERO
			mgr._aim_spike_frames[hand] = 0
			mgr._aim_stabilizer.reset_hand(hand)
			if hand < mgr._origin_filters.size():
				(mgr._origin_filters[hand] as OneEuroFilterScript).reset()
			if hand < mgr._dir_filters.size():
				(mgr._dir_filters[hand] as OneEuroFilterScript).reset()
			continue
		var raw_origin: Vector3 = raw["origin"]
		var raw_dir: Vector3 = raw["direction"]
		if mgr.is_using_bare_hand(hand) and mgr._smooth_init[hand] and dt < 0.05 and mgr._smooth_dir[hand].length_squared() > 1e-4:
			var jump_deg: float = rad_to_deg(mgr._smooth_dir[hand].angle_to(raw_dir))
			var pos_jump: float = mgr._prev_raw_origin[hand].distance_to(raw_origin) if mgr._prev_raw_origin[hand] != Vector3.ZERO else 0.0
			if (jump_deg > 38.0 and pos_jump > 0.12) or jump_deg > 55.0:
				mgr._aim_spike_frames[hand] += 1
				if mgr._aim_spike_frames[hand] < 2:
					continue
			else:
				mgr._aim_spike_frames[hand] = 0
		else:
			mgr._aim_spike_frames[hand] = 0
		mgr._prev_raw_origin[hand] = raw_origin

		if mgr.is_using_bare_hand(hand):
			var aim_origin: Vector3 = raw_origin
			var aim_dir: Vector3 = raw_dir
			if mgr._indirect_aim_mode == "head_hand_t2i":
				var cam: XRCamera3D = mgr._xr_camera()
				if cam != null:
					var t2i: Dictionary = mgr._aim_stabilizer.compute_head_hand_ray(hand, cam.global_position, -cam.global_basis.z, raw_origin, raw_dir, dt)
					var t2i_origin: Variant = t2i.get("origin", raw_origin)
					if t2i_origin is Vector3:
						aim_origin = t2i_origin as Vector3
					var t2i_dir: Variant = t2i.get("direction", raw_dir)
					if t2i_dir is Vector3:
						aim_dir = t2i_dir as Vector3
			var grip_locked: bool = mgr.get_grip_owner(hand) != null
			var pinch_dragging: bool = mgr.get_pinch_owner(hand) != null
			var is_pinching_for_latch: bool = mgr.is_trigger_pressed(hand) and not pinch_dragging
			var stab: Dictionary = mgr._aim_stabilizer.stabilize_aim(hand, aim_origin, aim_dir, is_pinching_for_latch, mgr._hand_pinch_gap_m[hand], dt, grip_locked)
			mgr._smooth_origin[hand] = stab.get("origin", aim_origin) as Vector3
			mgr._smooth_dir[hand] = stab.get("direction", aim_dir) as Vector3
			mgr._aim_latched[hand] = bool(stab.get("latched", false))
			mgr._smooth_init[hand] = true
		else:
			var cutoff_scale := 1.0
			if hand < mgr._origin_filters.size() and hand < mgr._dir_filters.size():
				var o_filter := mgr._origin_filters[hand] as OneEuroFilterScript
				var d_filter := mgr._dir_filters[hand] as OneEuroFilterScript
				mgr._smooth_origin[hand] = o_filter.filter(raw_origin, dt, cutoff_scale)
				var filtered_dir := d_filter.filter(raw_dir, dt, cutoff_scale)
				mgr._smooth_dir[hand] = filtered_dir.normalized() if filtered_dir.length_squared() > 0.0001 else raw_dir
				mgr._smooth_init[hand] = true
			else:
				mgr._smooth_origin[hand] = raw_origin
				mgr._smooth_dir[hand] = raw_dir
				mgr._smooth_init[hand] = true

		var hovered: Object = mgr.get_hovered_collider_node(hand)
		if hovered is Node3D:
			var hovered_node := hovered as Node3D
			mgr.update_hand_target_distance(hand, mgr._smooth_origin[hand].distance_to(hovered_node.global_position))


## Freezes pointer, trigger/grip ownership and last aim pose while a short
## tracker dropout is inside the bare-hand hold grace. Returns without firing
## release events so a held drag/window survives 1-2 dropped frames.
func _freeze_hand_during_tracking_grace(mgr: Node, hand: int) -> void:
	mgr._hand_tracking_valid[hand] = false
	mgr._hand_reacquire_frames[hand] = 0
	mgr._palm_up_pending[hand] = false
	mgr._hand_thumb_tap_pulse_timer[hand] = 0.0
	clear_template_pose(mgr, hand)
	if mgr._action_bridge != null:
		mgr._action_bridge.reset_hand(hand)
	if mgr._body_pose_detector != null:
		mgr._body_pose_detector.reset_hand(hand)
	mgr._last_body_poses[hand] = []
	mgr._microgesture_engine.reset_hand(hand)
	mgr._last_microgesture_scroll[hand] = Vector2.ZERO
	# Keep _trigger_down / _grip_down / owners / pointer_armed untouched: the
	# aim smoother freezes the last valid ray via its own hold_grace branch.
	if mgr._near_field_active[hand] and mgr._pinch_owners[hand] == null and mgr._grip_owners[hand] == null:
		mgr._near_field_active[hand] = false
		mgr.set_near_field_interaction(hand, false)


## True when the hand is hovering/aiming at chrome or an interactive surface
## near the palm, used to exempt active reaches from the rest-zone guard.
func _hand_near_interactive_surface(mgr: Node, hand: int, palm_pos: Vector3) -> bool:
	if mgr == null or hand < 0 or hand > 1:
		return false
	if mgr.has_method("is_hand_over_ui_surface") and bool(mgr.call("is_hand_over_ui_surface", hand)):
		return true
	var hits_v: Variant = mgr.get("_hovered_hits")
	if hits_v is Array:
		var hits: Array = hits_v as Array
		if hand < hits.size():
			var hit_v: Variant = hits[hand]
			if hit_v is Dictionary:
				var hit: Dictionary = hit_v as Dictionary
				var col: Variant = hit.get("collider", null)
				var pos_v: Variant = hit.get("position", null)
				if col != null and is_instance_valid(col) and pos_v is Vector3:
					var hit_pos: Vector3 = pos_v as Vector3
					if hit_pos.is_finite() and hit_pos != Vector3.ZERO and palm_pos.is_finite():
						return palm_pos.distance_to(hit_pos) <= REST_ZONE_UI_ENGAGED_RADIUS_M
	return false


static func evaluate_hand_rest_zone(
	palm_pos: Vector3,
	head_pos: Vector3,
	head_fwd: Vector3,
	is_holding: bool = false,
	was_in_rest: bool = false,
	engaged: bool = false
) -> bool:
	if is_holding or palm_pos == Vector3.ZERO or head_pos == Vector3.ZERO:
		return false
	# Hard rest limits always win, even for an engaged pose: a hand hanging far
	# below / behind the body or unreachable far away is truly at rest.
	var drop_now: float = head_pos.y - palm_pos.y
	if drop_now > REST_ZONE_HARD_DROP_Y_M:
		return true
	var to_palm: Vector3 = palm_pos - head_pos
	var dist_sq: float = to_palm.length_squared()
	if dist_sq > 0.0001:
		var dist_hard: float = sqrt(dist_sq)
		if dist_hard > REST_ZONE_HARD_MAX_DIST_M:
			return true
		if head_fwd.length_squared() > 0.01 and (to_palm / dist_hard).dot(head_fwd.normalized()) < REST_ZONE_HARD_MIN_FWD_DOT:
			return true
	if engaged:
		return false
	var drop_limit: float = REST_ZONE_EXIT_DROP_Y_M if was_in_rest else REST_ZONE_DROP_Y_M
	if drop_now > drop_limit:
		return true
	if dist_sq > 0.0001:
		var dist: float = sqrt(dist_sq)
		var max_dist: float = REST_ZONE_EXIT_MAX_DIST_M if was_in_rest else REST_ZONE_MAX_DIST_M
		if dist < REST_ZONE_MIN_DIST_M or dist > max_dist:
			return true
		if head_fwd.length_squared() > 0.01:
			var dir: Vector3 = to_palm / dist
			var min_dot: float = REST_ZONE_EXIT_FWD_DOT if was_in_rest else REST_ZONE_MIN_FWD_DOT
			if dir.dot(head_fwd.normalized()) < min_dot or dir.y < -0.85:
				return true
	return false


static func evaluate_hand_overlap(
	palm_left: Vector3,
	palm_right: Vector3,
	head_pos: Vector3,
	was_overlapping: bool,
	held_left: bool = false,
	held_right: bool = false,
	dominant_hand: int = 1,
	palm_menu_left_open: bool = false,
	palm_menu_right_open: bool = false
) -> Dictionary:
	var dist_m: float = palm_left.distance_to(palm_right)
	var angle_deg: float = 180.0
	var vl: Vector3 = palm_left - head_pos
	var vr: Vector3 = palm_right - head_pos
	var depth_l: float = vl.length()
	var depth_r: float = vr.length()
	if depth_l > 0.01 and depth_r > 0.01:
		angle_deg = rad_to_deg(vl.normalized().angle_to(vr.normalized()))
	# Bringing the opposite hand close to tap a palm pill is intentional, never
	# self-occlusion: exempt both hands while a palm menu is active.
	if palm_menu_left_open or palm_menu_right_open:
		return {
			"overlapping": false,
			"occluded_hand": -1,
			"primary_hand": -1,
			"distance_m": dist_m,
			"angle_deg": angle_deg,
			"palm_menu_exempt": true,
		}
	var prox_t: float = OVERLAP_PROXIMITY_EXIT_M if was_overlapping else OVERLAP_PROXIMITY_ENTER_M
	var cone_t: float = OVERLAP_CONE_EXIT_DEG if was_overlapping else OVERLAP_CONE_ENTER_DEG
	var by_prox: bool = dist_m <= prox_t
	var depth_gap: float = absf(depth_l - depth_r)
	var by_cone: bool = angle_deg <= cone_t and depth_gap >= OVERLAP_DEPTH_SEPARATION_M and depth_gap <= OVERLAP_DEPTH_WINDOW_M and dist_m <= 0.32
	if not (by_prox or by_cone):
		return {
			"overlapping": false,
			"occluded_hand": -1,
			"primary_hand": -1,
			"distance_m": dist_m,
			"angle_deg": angle_deg,
		}
	var primary: int = dominant_hand
	if held_left and not held_right:
		primary = 0
	elif held_right and not held_left:
		primary = 1
	elif absf(depth_l - depth_r) > 0.02:
		primary = 0 if depth_l < depth_r else 1
	return {
		"overlapping": true,
		"occluded_hand": 1 - primary,
		"primary_hand": primary,
		"distance_m": dist_m,
		"angle_deg": angle_deg,
	}


func _sync_router_palm_menu(mgr: Node, hand: int, active: bool) -> void:
	if mgr == null:
		return
	var router_var: Variant = mgr.get("_interaction_router")
	if router_var != null and router_var.has_method("set_palm_menu_active"):
		router_var.call("set_palm_menu_active", hand, active)


func update_hand_overlap_state(mgr: Node, delta: float) -> void:
	for h: int in [mgr.Hand.LEFT, mgr.Hand.RIGHT]:
		if mgr._overlap_recovery_timer[h] > 0.0:
			mgr._overlap_recovery_timer[h] = maxf(0.0, mgr._overlap_recovery_timer[h] - maxf(delta, 0.001))
	var was_ovl: bool = mgr._hands_overlapping
	var palm_menu_l: bool = is_palm_menu_open(mgr, 0)
	var palm_menu_r: bool = is_palm_menu_open(mgr, 1)
	_sync_router_palm_menu(mgr, 0, palm_menu_l or mgr._palm_up_pending[0])
	_sync_router_palm_menu(mgr, 1, palm_menu_r or mgr._palm_up_pending[1])
	var t_l: XRHandTracker = mgr._hand_tracker("left")
	var t_r: XRHandTracker = mgr._hand_tracker("right")
	var both_tracked: bool = (
		mgr.is_using_bare_hand(mgr.Hand.LEFT)
		and mgr.is_using_bare_hand(mgr.Hand.RIGHT)
		and t_l != null and t_l.has_tracking_data
		and t_r != null and t_r.has_tracking_data
	)
	if not both_tracked:
		mgr._hands_overlapping = false
		mgr._hand_occluded_by_other[0] = false
		mgr._hand_occluded_by_other[1] = false
		mgr._hand_overlap_dist_m = 99.0
		if was_ovl:
			mgr._overlap_recovery_timer[0] = OVERLAP_RECOVERY_SEC
			mgr._overlap_recovery_timer[1] = OVERLAP_RECOVERY_SEC
		return
	var origin_xf: Transform3D = mgr._world_origin_transform()
	var palm_l: Vector3 = mgr._hand_joint_world_xf(origin_xf, t_l, XRHandTracker.HAND_JOINT_PALM).origin
	var palm_r: Vector3 = mgr._hand_joint_world_xf(origin_xf, t_r, XRHandTracker.HAND_JOINT_PALM).origin

	if palm_menu_l or palm_menu_r:
		mgr._hands_overlapping = false
		mgr._hand_occluded_by_other[0] = false
		mgr._hand_occluded_by_other[1] = false
		mgr._hand_overlap_dist_m = palm_l.distance_to(palm_r)
		mgr._overlap_recovery_timer[0] = 0.0
		mgr._overlap_recovery_timer[1] = 0.0
		return

	var pinch_l: Variant = mgr._pinch_owners[0]
	var pinch_r: Variant = mgr._pinch_owners[1]
	var grip_l: Variant = mgr._grip_owners[0]
	var grip_r: Variant = mgr._grip_owners[1]
	if (pinch_l != null and pinch_l == pinch_r) or (grip_l != null and grip_l == grip_r):
		mgr._hands_overlapping = false
		mgr._hand_occluded_by_other[0] = false
		mgr._hand_occluded_by_other[1] = false
		mgr._hand_overlap_dist_m = palm_l.distance_to(palm_r)
		return

	var cam: XRCamera3D = mgr._xr_camera()
	var head_pos: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var held_l: bool = (mgr._pinch_owners[0] != null) or (mgr._grip_owners[0] != null)
	var held_r: bool = (mgr._pinch_owners[1] != null) or (mgr._grip_owners[1] != null)
	var dom_idx: int = 0 if mgr._dominant_hand == "left" else 1
	var ev: Dictionary = evaluate_hand_overlap(palm_l, palm_r, head_pos, was_ovl, held_l, held_r, dom_idx, palm_menu_l, palm_menu_r)
	mgr._hands_overlapping = bool(ev.get("overlapping", false))
	mgr._hand_overlap_dist_m = float(ev.get("distance_m", 99.0))
	var occ_hand: int = int(ev.get("occluded_hand", -1))
	mgr._hand_occluded_by_other[0] = mgr._hands_overlapping and occ_hand == 0
	mgr._hand_occluded_by_other[1] = mgr._hands_overlapping and occ_hand == 1
	if was_ovl and not mgr._hands_overlapping:
		mgr._overlap_recovery_timer[0] = OVERLAP_RECOVERY_SEC
		mgr._overlap_recovery_timer[1] = OVERLAP_RECOVERY_SEC

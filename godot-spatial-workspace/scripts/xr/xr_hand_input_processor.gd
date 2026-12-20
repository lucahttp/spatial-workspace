class_name SpatialXRHandInputProcessor
extends RefCounted
## Processes bare-hand tracking joints, gesture libraries (template poses,
## body-relative poses, action bridge, microgestures), rest-zone & two-hand
## overlap arbitration, pointer arming, and aim smoothing.
##
## Extracted from SpatialXRManager so hand tracking math and gesture pipeline
## stay modular and testable without bloating the XR facade.

const OneEuroFilterScript := preload("res://scripts/xr/one_euro_filter.gd")
const HandPoseEngineScript := preload("res://scripts/xr/hand_pose_engine.gd")
const HandPoseLibraryScript := preload("res://scripts/xr/hand_pose_library.gd")

const REST_ZONE_DROP_Y_M := 0.48
const REST_ZONE_MIN_FWD_DOT := 0.12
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
const HAND_POINTER_DISARM_GRACE_SEC := 0.22

## Per-hand palm-menu exemption flags (also mirrored from XRManager state).
var _palm_menu_open: Array[bool] = [false, false]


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
	next_grip: bool
) -> void:
	ensure_hand_gesture_modules(mgr)
	# 1. Template pose catalogue (palm-normalized 26-joint templates + mirroring).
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
			delta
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
		mgr._hand_pointer_armed[hand] = false
		mgr._hand_pointer_arm_timer[hand] = 0.0
		mgr._hand_pointer_disarm_timer[hand] = 0.0
		mgr._hand_pointer_pointing[hand] = false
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
	if mgr._hand_pointer_disarm_timer[hand] >= HAND_POINTER_DISARM_GRACE_SEC:
		mgr._hand_pointer_armed[hand] = false
		mgr._hand_pointer_disarm_timer[hand] = 0.0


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

	if tracker != null and tracker.has_tracking_data:
		var origin_xf: Transform3D = mgr._world_origin_transform()
		var joints: Array[Vector3] = read_hand_joints(mgr, origin_xf, tracker)

		var joint_radii := PackedFloat32Array()
		var joint_flags := PackedInt64Array()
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
		var in_rest: bool = evaluate_hand_rest_zone(palm_pos, head_pos, head_fwd, is_holding_claim)
		mgr._hand_in_rest_zone[hand] = in_rest
		var res: Dictionary = mgr._pose_engine.update_hand(hand, joints, head_pos, delta, joint_radii, joint_flags)
		var tracking_cancelled_now: bool = bool(res.get("tracking_cancelled", false))
		var tracking_valid_now: bool = bool(res.get("tracking_valid", false)) and not tracking_cancelled_now
		if tracking_cancelled_now:
			clear_template_pose(mgr, hand)
			if mgr._action_bridge != null:
				mgr._action_bridge.reset_hand(hand)
			if mgr._body_pose_detector != null:
				mgr._body_pose_detector.reset_hand(hand)
			mgr._last_body_poses[hand] = []
		elif not tracking_valid_now:
			clear_template_pose(mgr, hand)
			if mgr._body_pose_detector != null:
				mgr._body_pose_detector.reset_hand(hand)
			mgr._last_body_poses[hand] = []

		var next_trigger: bool = bool(res.get("trigger", false))
		var next_grip: bool = bool(res.get("grip", false))
		var next_palm_menu: bool = mgr._palm_menu_enabled and bool(res.get("palm_up_held", false))
		var next_near_field: bool = mgr._near_field_enabled and bool(res.get("is_point_poke", false))

		var occluded: bool = mgr._hand_occluded_by_other[hand]
		if occluded:
			if mgr._trigger_down[hand] or mgr._grip_down[hand]:
				mgr._overlap_hold_timer[hand] += maxf(delta, 0.001)
				if mgr._overlap_hold_timer[hand] <= OVERLAP_HOLD_GRACE_SEC:
					next_trigger = mgr._trigger_down[hand]
					next_grip = mgr._grip_down[hand]
				else:
					next_trigger = false
					next_grip = false
			else:
				mgr._overlap_hold_timer[hand] = 0.0
				next_trigger = false
				next_grip = false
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
			mgr._microgesture_engine.reset_hand(hand)
			mgr._last_microgesture_scroll[hand] = Vector2.ZERO

		var point_pose_now: bool = bool(res.get("is_point_poke", false)) and not next_trigger and not next_grip
		update_hand_pointer_state(mgr, hand, point_pose_now, next_trigger, in_rest or occluded or next_grip, delta)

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
		mgr._hand_index_extended[hand] = (not in_rest and not occluded) and (bool(res.get("is_point_poke", false)) or (float(res.get("index_curl", 1.0)) < 0.32 and not next_grip))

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
		var palm_normal: Vector3 = res.get("palm_normal", Vector3.UP) as Vector3
		palm_xf.origin += palm_normal.normalized() * 0.08
		mgr._hand_palm_transforms[hand] = palm_xf

		var next_pose: String = String(res.get("pose_name", "idle"))
		if in_rest:
			next_pose = "rest"
		elif next_trigger:
			next_pose = "pinch"
		elif not occluded and bool(res.get("is_point_poke", false)):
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

		if next_near_field != mgr._near_field_active[hand]:
			mgr._near_field_active[hand] = next_near_field
			mgr.set_near_field_interaction(hand, next_near_field)

		var hand_source_allows_micro: bool = tracker.hand_tracking_source != XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER
		if mgr._microgestures_enabled and tracking_valid_now and hand_source_allows_micro and not in_rest and not occluded and not next_grip and not next_trigger and not mgr._near_field_active[hand]:
			var palm_span: float = float(res.get("palm_span", 0.088))
			var mg: Dictionary = mgr._microgesture_engine.update_hand(hand, joints, delta, true, palm_span)
			mgr._last_microgesture_scroll[hand] = mg.get("scroll_rate", Vector2.ZERO) as Vector2
			if mgr._last_microgesture_scroll[hand].length_squared() > 0.0001:
				mgr.microgesture_scroll.emit(hand, mgr._last_microgesture_scroll[hand])
			var ev: String = String(mg.get("event", ""))
			if not ev.is_empty():
				mgr.microgesture_triggered.emit(hand, ev, joints[XRHandTracker.HAND_JOINT_THUMB_TIP])
				for node in mgr.get_tree().get_nodes_in_group("hand_visuals"):
					if node != null and node.has_method("trigger_microgesture_pulse"):
						node.call("trigger_microgesture_pulse", hand, ev)
		else:
			mgr._microgesture_engine.reset_hand(hand)
			mgr._last_microgesture_scroll[hand] = Vector2.ZERO

		if tracking_valid_now:
			process_hand_gesture_modules(mgr, hand, joints, origin_xf, tracker, delta, in_rest, occluded, next_trigger, next_grip)

		if next_near_field:
			var index_tip_xf: Transform3D = mgr._hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP)
			var index_tip_pos := index_tip_xf.origin
			var index_tip_dir := -index_tip_xf.basis.z.normalized()
			var world: World3D = mgr.get_viewport().find_world_3d()
			if world != null:
				var space := world.direct_space_state
				var poke_depth: float = mgr._near_field_poke_depth_m
				var query := PhysicsRayQueryParameters3D.create(index_tip_pos, index_tip_pos + index_tip_dir * poke_depth)
				query.collide_with_areas = true
				query.collide_with_bodies = false
				var hit: Dictionary = space.intersect_ray(query)
				if not hit.is_empty() and hit.has("collider"):
					mgr.set_hovered_collider_node(hand, hit["collider"])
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
	if bool(lost.get("tracking_cancelled", false)):
		clear_template_pose(mgr, hand)
		if mgr._action_bridge != null:
			mgr._action_bridge.reset_hand(hand)
		if mgr._body_pose_detector != null:
			mgr._body_pose_detector.reset_hand(hand)
		mgr._last_body_poses[hand] = []
		mgr._grip_owners[hand] = null
		mgr._pinch_owners[hand] = null
		mgr._trigger_just_pressed[hand] = false
		mgr._grip_just_pressed[hand] = false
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
	if lost_trigger or lost_grip:
		return
	reset_bare_hand_state(mgr, hand)


func raw_aim_ray(mgr: Node, hand: int) -> Dictionary:
	var controller: XRController3D = mgr.get_controller(hand)
	var profile: String = mgr._controller_tracker_profile(hand)
	var bare: bool = mgr.is_using_bare_hand(hand)
	var phys: bool = mgr.is_physical_controller_active(hand)

	if bare:
		if not mgr._hand_tracker_has_valid_pose(hand):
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
		var hand_name := "left" if hand == mgr.Hand.LEFT else "right"
		var tracker: XRHandTracker = mgr._hand_tracker(hand_name)
		if tracker != null and tracker.has_tracking_data:
			var origin_xf: Transform3D = mgr._world_origin_transform()
			var palm_xf: Transform3D = mgr._hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_PALM)
			var palm_p: Vector3 = palm_xf.origin
			var idx_prox: Vector3 = mgr._hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL).origin
			var idx_tip: Vector3 = mgr._hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin
			var anchor: Vector3 = palm_p.lerp(idx_prox, 0.5)
			var palm_fwd: Vector3 = (-palm_xf.basis.z).normalized()
			var finger_vec: Vector3 = idx_tip - idx_prox
			var ray_dir: Vector3 = palm_fwd
			if mgr.is_index_extended(hand) and finger_vec.length_squared() > 0.0004:
				ray_dir = palm_fwd.lerp(finger_vec.normalized(), 0.65).normalized()
			elif finger_vec.length_squared() > 0.0009:
				ray_dir = palm_fwd.lerp(finger_vec.normalized(), 0.25).normalized()
			if anchor.is_finite() and anchor.length_squared() > 1e-6 and ray_dir.is_finite() and ray_dir.length_squared() > 1e-6:
				return {
					"active": true,
					"origin": anchor,
					"direction": ray_dir,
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
			mgr._smooth_init[hand] = false
			mgr._smooth_origin[hand] = Vector3.ZERO
			mgr._smooth_dir[hand] = Vector3.ZERO
			mgr._prev_raw_origin[hand] = Vector3.ZERO
			if hand < mgr._origin_filters.size():
				(mgr._origin_filters[hand] as OneEuroFilterScript).reset()
			if hand < mgr._dir_filters.size():
				(mgr._dir_filters[hand] as OneEuroFilterScript).reset()
			continue
		var raw_origin: Vector3 = raw["origin"]
		var raw_dir: Vector3 = raw["direction"]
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
			var stab: Dictionary = mgr._aim_stabilizer.stabilize_aim(hand, aim_origin, aim_dir, mgr.is_trigger_pressed(hand), mgr._hand_pinch_gap_m[hand], dt, grip_locked)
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


static func evaluate_hand_rest_zone(palm_pos: Vector3, head_pos: Vector3, head_fwd: Vector3, is_holding: bool = false) -> bool:
	if is_holding or palm_pos == Vector3.ZERO or head_pos == Vector3.ZERO:
		return false
	if palm_pos.y < head_pos.y - REST_ZONE_DROP_Y_M:
		return true
	if head_fwd.length_squared() > 0.01:
		var to_palm: Vector3 = palm_pos - head_pos
		if to_palm.length_squared() > 0.01:
			var dir: Vector3 = to_palm.normalized()
			if dir.dot(head_fwd.normalized()) < REST_ZONE_MIN_FWD_DOT or dir.y < -0.85:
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
	_sync_router_palm_menu(mgr, 0, palm_menu_l)
	_sync_router_palm_menu(mgr, 1, palm_menu_r)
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

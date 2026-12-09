class_name XRHandPoseEngine
extends RefCounted
## 26-joint OpenXR biomechanical hand pose & gesture engine for PICO 4 Ultra + PCVR.
##
## Combines:
##   - Palm-normalized metrics & smoothstep fitness (GodotXRHandPoseDetector style)
##   - Free-index fist grip + palm-up quick pose (Godot-XR-AH style, proven on PICO)
##   - Custom bimanual palm summon gesture with hold/release hysteresis (Happy Beam)

const JOINT_COUNT := 26
const PINCH_PRESS_NORM := 0.34
const PINCH_RELEASE_NORM := 0.44
const MIDDLE_PINCH_PRESS_NORM := 0.35
const MIDDLE_PINCH_RELEASE_NORM := 0.44
const GRIP_CURL_PRESS := 0.62
const GRIP_CURL_RELEASE := 0.45
const PALM_UP_HOLD_SEC := 0.32
const PALM_UP_RELEASE_SEC := 0.20
const BIMANUAL_HOLD_SEC := 0.65
const BIMANUAL_COOLDOWN_SEC := 1.8

var _trigger_down: Array[bool] = [false, false]
var _grip_down: Array[bool] = [false, false]
var _palm_up_held: Array[bool] = [false, false]
var _palm_hold_timer: Array[float] = [0.0, 0.0]
var _palm_release_timer: Array[float] = [0.0, 0.0]
var _hand_palm_ready: Array[bool] = [false, false]
var _bimanual_timer: float = 0.0
var _bimanual_cooldown: float = 0.0


static func compute_palm_span(joints: Array[Vector3]) -> float:
	if joints.size() < JOINT_COUNT:
		return 0.085
	var wrist := joints[XRHandTracker.HAND_JOINT_WRIST]
	var mid_meta := joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL]
	var span := wrist.distance_to(mid_meta)
	if span < 0.01:
		return 0.085
	return clampf(span, 0.055, 0.13)


static func compute_finger_curl(joints: Array[Vector3], proximal: int, intermediate: int, distal: int, tip: int) -> float:
	if joints.size() < JOINT_COUNT:
		return 0.0
	var d0 := joints[intermediate] - joints[proximal]
	var d1 := joints[distal] - joints[intermediate]
	var d2 := joints[tip] - joints[distal]
	if d0.length_squared() < 1e-6 or d1.length_squared() < 1e-6 or d2.length_squared() < 1e-6:
		return 0.0
	var v0 := d0.normalized()
	var v1 := d1.normalized()
	var v2 := d2.normalized()
	var bend1 := clampf((1.0 - v0.dot(v1)) * 0.5, 0.0, 1.0)
	var bend2 := clampf((1.0 - v1.dot(v2)) * 0.5, 0.0, 1.0)
	var bend_overall := clampf((1.0 - v0.dot(v2)) * 0.5, 0.0, 1.0)
	return clampf((bend1 + bend2) * 0.65 + bend_overall * 0.45, 0.0, 1.0)


static func compute_palm_normal(joints: Array[Vector3], is_right: bool) -> Vector3:
	if joints.size() < JOINT_COUNT:
		return Vector3.UP
	var wrist := joints[XRHandTracker.HAND_JOINT_WRIST]
	var v_index := joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL] - wrist
	var v_pinky := joints[XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL] - wrist
	var raw_cross := v_pinky.cross(v_index) if is_right else v_index.cross(v_pinky)
	if raw_cross.length_squared() < 1e-8:
		return Vector3.UP
	return raw_cross.normalized()


static func evaluate_pose_snapshot(joints: Array[Vector3], head_pos: Vector3, is_right: bool) -> Dictionary:
	if joints.size() < JOINT_COUNT:
		return {
			"palm_span": 0.085,
			"pinch_index_norm": 1.0,
			"pinch_strength": 0.0,
			"pinch_middle_norm": 1.0,
			"index_curl": 0.0,
			"middle_curl": 0.0,
			"ring_curl": 0.0,
			"pinky_curl": 0.0,
			"grip_curl_avg": 0.0,
			"palm_pos": Vector3.ZERO,
			"palm_normal": Vector3.UP,
			"pinch_point": Vector3.ZERO,
			"grab_point": Vector3.ZERO,
			"is_pinch_index": false,
			"is_fist_grip": false,
			"is_pinch_middle": false,
			"is_point_poke": false,
			"is_open_palm": false,
			"is_palm_up": false,
			"pose_name": "idle",
		}

	var palm_span := compute_palm_span(joints)
	var thumb_tip := joints[XRHandTracker.HAND_JOINT_THUMB_TIP]
	var index_tip := joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP]
	var middle_tip := joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP]

	var pinch_index_norm := thumb_tip.distance_to(index_tip) / palm_span
	var pinch_middle_norm := thumb_tip.distance_to(middle_tip) / palm_span
	var pinch_strength := 1.0 - smoothstep(0.24, 0.58, pinch_index_norm)

	var index_curl := compute_finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP
	)
	var middle_curl := compute_finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP
	)
	var ring_curl := compute_finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_TIP
	)
	var pinky_curl := compute_finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP
	)
	var grip_curl_avg := (middle_curl + ring_curl + pinky_curl) / 3.0

	var palm_pos := joints[XRHandTracker.HAND_JOINT_PALM]
	var palm_normal := compute_palm_normal(joints, is_right)
	var pinch_point := (thumb_tip + index_tip) * 0.5
	var grab_point := palm_pos.lerp(pinch_point, 0.45)

	var is_pinch_index := pinch_index_norm < PINCH_PRESS_NORM
	var is_pinch_middle := pinch_middle_norm < MIDDLE_PINCH_PRESS_NORM and not is_pinch_index
	var is_fist_grip := (grip_curl_avg > GRIP_CURL_PRESS and index_curl < 0.55) or (
		middle_curl > GRIP_CURL_PRESS and ring_curl > GRIP_CURL_PRESS and pinky_curl > GRIP_CURL_PRESS
	)
	var is_point_poke := index_curl < 0.30 and middle_curl > 0.50 and ring_curl > 0.50 and not is_pinch_index
	var is_open_palm := (
		index_curl < 0.32 and middle_curl < 0.32 and ring_curl < 0.32 and pinky_curl < 0.32
		and pinch_index_norm > 0.50
	)
	var head_delta := head_pos - palm_pos
	var facing_head := true
	if head_pos != Vector3.ZERO and head_delta.length_squared() > 0.0025:
		facing_head = palm_normal.dot(head_delta.normalized()) > 0.15
	var is_palm_up := is_open_palm and palm_normal.y > 0.55 and facing_head

	var pose_name := "idle"
	if is_pinch_index:
		pose_name = "pinch"
	elif is_fist_grip or is_pinch_middle:
		pose_name = "grip"
	elif is_palm_up:
		pose_name = "palm_up"
	elif is_point_poke:
		pose_name = "point"
	elif is_open_palm:
		pose_name = "open_palm"

	return {
		"palm_span": palm_span,
		"pinch_index_norm": pinch_index_norm,
		"pinch_strength": pinch_strength,
		"pinch_middle_norm": pinch_middle_norm,
		"index_curl": index_curl,
		"middle_curl": middle_curl,
		"ring_curl": ring_curl,
		"pinky_curl": pinky_curl,
		"grip_curl_avg": grip_curl_avg,
		"palm_pos": palm_pos,
		"palm_normal": palm_normal,
		"pinch_point": pinch_point,
		"grab_point": grab_point,
		"is_pinch_index": is_pinch_index,
		"is_fist_grip": is_fist_grip,
		"is_pinch_middle": is_pinch_middle,
		"is_point_poke": is_point_poke,
		"is_open_palm": is_open_palm,
		"is_palm_up": is_palm_up,
		"pose_name": pose_name,
	}


func update_hand(hand: int, joints: Array[Vector3], head_pos: Vector3, dt: float) -> Dictionary:
	if hand < 0 or hand > 1:
		return {}
	var safe_dt := maxf(dt, 0.001)
	var is_right := hand == 1
	var snap: Dictionary = evaluate_pose_snapshot(joints, head_pos, is_right)

	var pinch_index_norm: float = float(snap.get("pinch_index_norm", 1.0))
	var next_trigger := _trigger_down[hand]
	if not next_trigger and pinch_index_norm < PINCH_PRESS_NORM:
		next_trigger = true
	elif next_trigger and pinch_index_norm > PINCH_RELEASE_NORM:
		next_trigger = false
	_trigger_down[hand] = next_trigger

	var is_fist: bool = bool(snap.get("is_fist_grip", false))
	var is_mid_pinch: bool = bool(snap.get("is_pinch_middle", false))
	var grip_curl_avg: float = float(snap.get("grip_curl_avg", 0.0))
	var pinch_middle_norm: float = float(snap.get("pinch_middle_norm", 1.0))
	var next_grip := _grip_down[hand]
	if not next_grip and (is_fist or is_mid_pinch):
		next_grip = true
	elif next_grip and not (grip_curl_avg > GRIP_CURL_RELEASE or (pinch_middle_norm < MIDDLE_PINCH_RELEASE_NORM and not next_trigger)):
		next_grip = false
	_grip_down[hand] = next_grip

	var palm_up_now: bool = bool(snap.get("is_palm_up", false)) and not next_trigger and not next_grip
	if palm_up_now:
		_palm_hold_timer[hand] += safe_dt
		_palm_release_timer[hand] = 0.0
		if _palm_hold_timer[hand] >= PALM_UP_HOLD_SEC:
			_palm_up_held[hand] = true
	else:
		_palm_hold_timer[hand] = maxf(0.0, _palm_hold_timer[hand] - safe_dt * 1.5)
		_palm_release_timer[hand] += safe_dt
		if _palm_release_timer[hand] >= PALM_UP_RELEASE_SEC:
			_palm_up_held[hand] = false

	_hand_palm_ready[hand] = palm_up_now or bool(snap.get("is_open_palm", false))

	snap["trigger"] = next_trigger
	snap["grip"] = next_grip
	snap["palm_up_held"] = _palm_up_held[hand]
	if next_trigger:
		snap["pose_name"] = "pinch"
	elif next_grip:
		snap["pose_name"] = "grip"
	return snap


func update_bimanual(dt: float) -> String:
	var safe_dt := maxf(dt, 0.001)
	if _bimanual_cooldown > 0.0:
		_bimanual_cooldown = maxf(0.0, _bimanual_cooldown - safe_dt)
		return ""
	if _hand_palm_ready[0] and _hand_palm_ready[1] and not _trigger_down[0] and not _trigger_down[1] and not _grip_down[0] and not _grip_down[1]:
		_bimanual_timer += safe_dt
		if _bimanual_timer >= BIMANUAL_HOLD_SEC:
			_bimanual_timer = 0.0
			_bimanual_cooldown = BIMANUAL_COOLDOWN_SEC
			return "bimanual_recenter"
	else:
		_bimanual_timer = maxf(0.0, _bimanual_timer - safe_dt * 2.0)
	return ""


func reset_hand(hand: int) -> void:
	if hand < 0 or hand > 1:
		return
	_trigger_down[hand] = false
	_grip_down[hand] = false
	_palm_up_held[hand] = false
	_palm_hold_timer[hand] = 0.0
	_palm_release_timer[hand] = 0.0
	_hand_palm_ready[hand] = false
	_bimanual_timer = 0.0

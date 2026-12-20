class_name XRHandBodyPoseDetector
extends RefCounted
## Body-relative hand pose detector (Temp-ID / VR-Gesture-Recognition style, adapted to HMD).
##
## Each pose is described by where the hand sits relative to an *estimated shoulder*
## (polar angles in the head basis) plus optional wrist Euler bounds. No XR nodes and
## no XRServer access: everything is pure math, so it runs headless with synthetic data.
##
## Axis conventions (Godot, right-handed, -Z forward, +Y up, +X right):
##   head basis        : local +X = user right, +Y = up, -Z = look direction.
##   vertical_deg      : atan2(up, horizontal_distance), +90 = straight up, -90 = down.
##   horizontal_deg    : atan2(lateral, forward), 0 = straight ahead,
##                       positive = towards the outer side of that hand
##                       (+X for the right hand, -X for the left hand).
##   wrist euler (deg) : basis.get_euler(EULER_ORDER_YXZ) -> (x = pitch, y = yaw, z = roll).
##   distance          : metres from the estimated shoulder to the hand position.
##
## Mirroring (CheckType.MIRRORED / STANDARD_OR_MIRRORED) negates horizontal_deg and
## the wrist yaw, which is what a left/right mirrored pose needs.

enum RecognitionMode { INSIDE, OUTSIDE }
enum CheckType { STANDARD, MIRRORED, STANDARD_OR_MIRRORED }

const LEFT_HAND := 0
const RIGHT_HAND := 1
const ANY_HAND := -1
## Default shoulder offset from the head origin, for the RIGHT hand.
const DEFAULT_SHOULDER_OFFSET := Vector3(0.18, -0.24, -0.03)
## Confidence falloff: 1.0 while inside the bounds, linear to 0.0 this far outside.
const DEFAULT_CONFIDENCE_FALLOFF_DEG := 15.0
## Same falloff for the distance bounds, in metres.
const DEFAULT_DISTANCE_FALLOFF_M := 0.10
const DEFAULT_MIN_HOLD_SEC := 0.18
const DEFAULT_RELEASE_SEC := 0.12
const FULL_ROTATION_MIN_DEG := -180.0
const FULL_ROTATION_MAX_DEG := 180.0
const MAX_DISTANCE_M := 100.0

static var shoulder_offset: Vector3 = DEFAULT_SHOULDER_OFFSET
static var confidence_falloff_deg: float = DEFAULT_CONFIDENCE_FALLOFF_DEG
static var distance_falloff_m: float = DEFAULT_DISTANCE_FALLOFF_M

var min_hold_sec: float = DEFAULT_MIN_HOLD_SEC
var release_sec: float = DEFAULT_RELEASE_SEC

var _definitions: Array[XRHandBodyPoseDefinition] = []
## Per (pose name + hand) hysteresis state.
var _state: Dictionary = {}


## One body-relative pose description.
class XRHandBodyPoseDefinition extends RefCounted:
	var pose_name: String = ""
	## 0 = left, 1 = right, -1 = any hand.
	var hand: int = XRHandBodyPoseDetector.ANY_HAND
	var check_type: XRHandBodyPoseDetector.CheckType = XRHandBodyPoseDetector.CheckType.STANDARD_OR_MIRRORED
	var vertical_min_deg: float = -90.0
	var vertical_max_deg: float = 90.0
	var horizontal_min_deg: float = -180.0
	var horizontal_max_deg: float = 180.0
	var vertical_mode: XRHandBodyPoseDetector.RecognitionMode = XRHandBodyPoseDetector.RecognitionMode.INSIDE
	var horizontal_mode: XRHandBodyPoseDetector.RecognitionMode = XRHandBodyPoseDetector.RecognitionMode.INSIDE
	var distance_min_m: float = 0.0
	var distance_max_m: float = XRHandBodyPoseDetector.MAX_DISTANCE_M
	var distance_mode: XRHandBodyPoseDetector.RecognitionMode = XRHandBodyPoseDetector.RecognitionMode.INSIDE
	var wrist_pitch_min_deg: float = XRHandBodyPoseDetector.FULL_ROTATION_MIN_DEG
	var wrist_pitch_max_deg: float = XRHandBodyPoseDetector.FULL_ROTATION_MAX_DEG
	var wrist_yaw_min_deg: float = XRHandBodyPoseDetector.FULL_ROTATION_MIN_DEG
	var wrist_yaw_max_deg: float = XRHandBodyPoseDetector.FULL_ROTATION_MAX_DEG
	var wrist_roll_min_deg: float = XRHandBodyPoseDetector.FULL_ROTATION_MIN_DEG
	var wrist_roll_max_deg: float = XRHandBodyPoseDetector.FULL_ROTATION_MAX_DEG
	var wrist_pitch_mode: XRHandBodyPoseDetector.RecognitionMode = XRHandBodyPoseDetector.RecognitionMode.INSIDE
	var wrist_yaw_mode: XRHandBodyPoseDetector.RecognitionMode = XRHandBodyPoseDetector.RecognitionMode.INSIDE
	var wrist_roll_mode: XRHandBodyPoseDetector.RecognitionMode = XRHandBodyPoseDetector.RecognitionMode.INSIDE

	func to_dict() -> Dictionary:
		return {
			"pose_name": pose_name,
			"hand": hand,
			"check_type": int(check_type),
			"vertical_min_deg": vertical_min_deg,
			"vertical_max_deg": vertical_max_deg,
			"horizontal_min_deg": horizontal_min_deg,
			"horizontal_max_deg": horizontal_max_deg,
			"vertical_mode": int(vertical_mode),
			"horizontal_mode": int(horizontal_mode),
			"distance_min_m": distance_min_m,
			"distance_max_m": distance_max_m,
			"distance_mode": int(distance_mode),
			"wrist_pitch_min_deg": wrist_pitch_min_deg,
			"wrist_pitch_max_deg": wrist_pitch_max_deg,
			"wrist_yaw_min_deg": wrist_yaw_min_deg,
			"wrist_yaw_max_deg": wrist_yaw_max_deg,
			"wrist_roll_min_deg": wrist_roll_min_deg,
			"wrist_roll_max_deg": wrist_roll_max_deg,
			"wrist_pitch_mode": int(wrist_pitch_mode),
			"wrist_yaw_mode": int(wrist_yaw_mode),
			"wrist_roll_mode": int(wrist_roll_mode),
		}

	static func from_dict(data: Dictionary) -> XRHandBodyPoseDefinition:
		var def := XRHandBodyPoseDefinition.new()
		def.pose_name = str(data.get("pose_name", ""))
		def.hand = int(data.get("hand", XRHandBodyPoseDetector.ANY_HAND))
		def.check_type = int(data.get("check_type", XRHandBodyPoseDetector.CheckType.STANDARD_OR_MIRRORED)) as XRHandBodyPoseDetector.CheckType
		def.vertical_min_deg = float(data.get("vertical_min_deg", -90.0))
		def.vertical_max_deg = float(data.get("vertical_max_deg", 90.0))
		def.horizontal_min_deg = float(data.get("horizontal_min_deg", -180.0))
		def.horizontal_max_deg = float(data.get("horizontal_max_deg", 180.0))
		def.vertical_mode = int(data.get("vertical_mode", XRHandBodyPoseDetector.RecognitionMode.INSIDE)) as XRHandBodyPoseDetector.RecognitionMode
		def.horizontal_mode = int(data.get("horizontal_mode", XRHandBodyPoseDetector.RecognitionMode.INSIDE)) as XRHandBodyPoseDetector.RecognitionMode
		def.distance_min_m = float(data.get("distance_min_m", 0.0))
		def.distance_max_m = float(data.get("distance_max_m", XRHandBodyPoseDetector.MAX_DISTANCE_M))
		def.distance_mode = int(data.get("distance_mode", XRHandBodyPoseDetector.RecognitionMode.INSIDE)) as XRHandBodyPoseDetector.RecognitionMode
		def.wrist_pitch_min_deg = float(data.get("wrist_pitch_min_deg", XRHandBodyPoseDetector.FULL_ROTATION_MIN_DEG))
		def.wrist_pitch_max_deg = float(data.get("wrist_pitch_max_deg", XRHandBodyPoseDetector.FULL_ROTATION_MAX_DEG))
		def.wrist_yaw_min_deg = float(data.get("wrist_yaw_min_deg", XRHandBodyPoseDetector.FULL_ROTATION_MIN_DEG))
		def.wrist_yaw_max_deg = float(data.get("wrist_yaw_max_deg", XRHandBodyPoseDetector.FULL_ROTATION_MAX_DEG))
		def.wrist_roll_min_deg = float(data.get("wrist_roll_min_deg", XRHandBodyPoseDetector.FULL_ROTATION_MIN_DEG))
		def.wrist_roll_max_deg = float(data.get("wrist_roll_max_deg", XRHandBodyPoseDetector.FULL_ROTATION_MAX_DEG))
		def.wrist_pitch_mode = int(data.get("wrist_pitch_mode", XRHandBodyPoseDetector.RecognitionMode.INSIDE)) as XRHandBodyPoseDetector.RecognitionMode
		def.wrist_yaw_mode = int(data.get("wrist_yaw_mode", XRHandBodyPoseDetector.RecognitionMode.INSIDE)) as XRHandBodyPoseDetector.RecognitionMode
		def.wrist_roll_mode = int(data.get("wrist_roll_mode", XRHandBodyPoseDetector.RecognitionMode.INSIDE)) as XRHandBodyPoseDetector.RecognitionMode
		return def


## Estimated shoulder in world space, using the head basis.
static func estimate_shoulder(head_transform: Transform3D, hand: int) -> Transform3D:
	var side: float = 1.0 if hand != LEFT_HAND else -1.0
	var local := Vector3(shoulder_offset.x * side, shoulder_offset.y, shoulder_offset.z)
	return Transform3D(head_transform.basis, head_transform * local)


## Polar angles of the hand around the estimated shoulder, in the head basis.
static func compute_polar_angles(shoulder: Transform3D, hand_pos: Vector3, hand: int) -> Dictionary:
	var rel: Vector3 = shoulder.basis.inverse() * (hand_pos - shoulder.origin)
	var flat: float = sqrt(rel.x * rel.x + rel.z * rel.z)
	var vertical_deg: float = rad_to_deg(atan2(rel.y, flat))
	var side: float = 1.0 if hand != LEFT_HAND else -1.0
	var lateral: float = rel.x * side
	var forward: float = -rel.z
	var horizontal_deg: float = rad_to_deg(atan2(lateral, forward))
	if is_nan(vertical_deg):
		vertical_deg = 0.0
	if is_nan(horizontal_deg):
		horizontal_deg = 0.0
	return {
		"vertical_deg": clampf(vertical_deg, -180.0, 180.0),
		"horizontal_deg": clampf(horizontal_deg, -180.0, 180.0),
		"distance": rel.length(),
	}


## Wrist Euler angles in degrees: (x = pitch, y = yaw, z = roll).
## Extracted with EULER_ORDER_YXZ from the basis of a transform already expressed
## relative to the head, so yaw is around the head up axis and pitch around its right axis.
static func compute_wrist_euler_deg(hand_xf_relative_to_head: Transform3D) -> Vector3:
	var e: Vector3 = hand_xf_relative_to_head.basis.get_euler(EULER_ORDER_YXZ)
	var out := Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z))
	if is_nan(out.x) or is_nan(out.y) or is_nan(out.z):
		return Vector3.ZERO
	return out


func add_definition(def: XRHandBodyPoseDefinition) -> void:
	if def == null:
		return
	_definitions.append(def)


func clear_definitions() -> void:
	_definitions.clear()
	reset()


func get_definitions() -> Array[XRHandBodyPoseDefinition]:
	return _definitions


## Built-in vocabulary: hand_up, hand_out, hand_forward, hand_down.
static func make_default_definitions() -> Array[XRHandBodyPoseDefinition]:
	var defs: Array[XRHandBodyPoseDefinition] = []

	var up := XRHandBodyPoseDefinition.new()
	up.pose_name = "hand_up"
	up.hand = ANY_HAND
	up.check_type = CheckType.STANDARD_OR_MIRRORED
	up.vertical_min_deg = 25.0
	up.vertical_max_deg = 90.0
	up.horizontal_min_deg = -60.0
	up.horizontal_max_deg = 60.0
	defs.append(up)

	var out := XRHandBodyPoseDefinition.new()
	out.pose_name = "hand_out"
	out.hand = ANY_HAND
	out.check_type = CheckType.STANDARD_OR_MIRRORED
	out.horizontal_min_deg = 60.0
	out.horizontal_max_deg = 110.0
	out.vertical_min_deg = -25.0
	out.vertical_max_deg = 35.0
	defs.append(out)

	var forward := XRHandBodyPoseDefinition.new()
	forward.pose_name = "hand_forward"
	forward.hand = ANY_HAND
	forward.check_type = CheckType.STANDARD_OR_MIRRORED
	forward.horizontal_min_deg = -25.0
	forward.horizontal_max_deg = 25.0
	forward.vertical_min_deg = -25.0
	forward.vertical_max_deg = 35.0
	forward.distance_min_m = 0.25
	defs.append(forward)

	var down := XRHandBodyPoseDefinition.new()
	down.pose_name = "hand_down"
	down.hand = ANY_HAND
	down.check_type = CheckType.STANDARD_OR_MIRRORED
	down.vertical_min_deg = -90.0
	down.vertical_max_deg = -25.0
	down.horizontal_min_deg = -60.0
	down.horizontal_max_deg = 60.0
	defs.append(down)

	return defs


## Evaluates one definition. `hand_global_basis` is the hand basis in world space.
func evaluate(def: XRHandBodyPoseDefinition, hand_pos: Vector3, hand_global_basis: Basis, head_transform: Transform3D, hand: int) -> Dictionary:
	var shoulder: Transform3D = estimate_shoulder(head_transform, hand)
	var polar: Dictionary = compute_polar_angles(shoulder, hand_pos, hand)
	var vertical_deg: float = polar["vertical_deg"]
	var horizontal_deg: float = polar["horizontal_deg"]
	var distance: float = polar["distance"]
	var rel_basis: Basis = head_transform.basis.inverse() * hand_global_basis
	var wrist: Vector3 = compute_wrist_euler_deg(Transform3D(rel_basis, Vector3.ZERO))

	if def == null or (def.hand != ANY_HAND and def.hand != hand):
		return {
			"fulfilled": false,
			"vertical_deg": vertical_deg,
			"horizontal_deg": horizontal_deg,
			"wrist_euler_deg": wrist,
			"distance": distance,
			"mirrored_used": false,
			"confidence": 0.0,
		}

	var standard: Dictionary = _score(def, vertical_deg, horizontal_deg, wrist, distance)
	var result: Dictionary = standard
	result["mirrored_used"] = false

	if def.check_type == CheckType.MIRRORED or def.check_type == CheckType.STANDARD_OR_MIRRORED:
		var mirrored_wrist := Vector3(wrist.x, -wrist.y, wrist.z)
		var mirrored: Dictionary = _score(def, vertical_deg, -horizontal_deg, mirrored_wrist, distance)
		var mirrored_conf: float = mirrored["confidence"]
		var standard_conf: float = standard["confidence"]
		if def.check_type == CheckType.MIRRORED or mirrored_conf > standard_conf:
			result = mirrored
			result["mirrored_used"] = true

	result["vertical_deg"] = vertical_deg
	result["horizontal_deg"] = horizontal_deg
	result["wrist_euler_deg"] = result["wrist_euler_deg"]
	result["distance"] = distance
	return result


## Evaluates every definition with per-definition + per-hand temporal hysteresis.
func evaluate_all(hand_pos: Vector3, hand_global_basis: Basis, head_transform: Transform3D, hand: int, dt: float = 0.016) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for def: XRHandBodyPoseDefinition in _definitions:
		var evaluation: Dictionary = evaluate(def, hand_pos, hand_global_basis, head_transform, hand)
		var fulfilled: bool = evaluation["fulfilled"]
		var confidence: float = evaluation["confidence"]
		var key: String = "%s:%d" % [def.pose_name, hand]
		var state: Dictionary = _state.get(key, {"hold": 0.0, "release": 0.0, "active": false})
		var hold: float = state["hold"]
		var release: float = state["release"]
		var was_active: bool = state["active"]
		var active: bool = was_active
		var started: bool = false
		var ended: bool = false

		if fulfilled:
			release = 0.0
			if not was_active:
				hold += maxf(dt, 0.0)
				if hold >= min_hold_sec:
					active = true
					started = true
			else:
			hold = 0.0
			if was_active:
				release += maxf(dt, 0.0)
				if release >= release_sec:
					active = false
					ended = true
					release = 0.0

		_state[key] = {"hold": hold, "release": release, "active": active}
		var progress: float = 1.0 if active else clampf(hold / maxf(min_hold_sec, 0.0001), 0.0, 1.0)
		results.append({
			"name": def.pose_name,
			"hand": hand,
			"active": active,
			"started": started,
			"held": active and not started,
			"ended": ended,
			"progress": progress,
			"confidence": confidence,
			"vertical_deg": evaluation["vertical_deg"],
			"horizontal_deg": evaluation["horizontal_deg"],
			"distance": evaluation["distance"],
		})
	return results


func reset() -> void:
	_state.clear()


## Scores one (possibly mirrored) reading against a definition.
func _score(def: XRHandBodyPoseDefinition, vertical_deg: float, horizontal_deg: float, wrist: Vector3, distance: float) -> Dictionary:
	var worst_deg: float = 0.0
	worst_deg = maxf(worst_deg, _overshoot(vertical_deg, def.vertical_min_deg, def.vertical_max_deg, def.vertical_mode))
	worst_deg = maxf(worst_deg, _overshoot(horizontal_deg, def.horizontal_min_deg, def.horizontal_max_deg, def.horizontal_mode))
	worst_deg = maxf(worst_deg, _overshoot(wrist.x, def.wrist_pitch_min_deg, def.wrist_pitch_max_deg, def.wrist_pitch_mode))
	worst_deg = maxf(worst_deg, _overshoot(wrist.y, def.wrist_yaw_min_deg, def.wrist_yaw_max_deg, def.wrist_yaw_mode))
	worst_deg = maxf(worst_deg, _overshoot(wrist.z, def.wrist_roll_min_deg, def.wrist_roll_max_deg, def.wrist_roll_mode))
	var worst_m: float = _overshoot(distance, def.distance_min_m, def.distance_max_m, def.distance_mode)

	var angle_conf: float = 1.0
	if worst_deg > 0.0:
		angle_conf = clampf(1.0 - worst_deg / maxf(confidence_falloff_deg, 0.0001), 0.0, 1.0)
	var distance_conf: float = 1.0
	if worst_m > 0.0:
		distance_conf = clampf(1.0 - worst_m / maxf(distance_falloff_m, 0.0001), 0.0, 1.0)

	return {
		"fulfilled": worst_deg <= 0.0 and worst_m <= 0.0,
		"confidence": angle_conf * distance_conf,
		"wrist_euler_deg": wrist,
	}


## Distance outside the accepted bounds, in the unit of the bound (0.0 = satisfied).
static func _overshoot(value: float, min_v: float, max_v: float, mode: RecognitionMode) -> float:
	if min_v > max_v:
		return 0.0
	if mode == RecognitionMode.INSIDE:
		if value < min_v:
			return min_v - value
		if value > max_v:
			return value - max_v
		return 0.0
	# OUTSIDE: the value must sit outside [min_v, max_v].
	if value >= min_v and value <= max_v:
		return minf(value - min_v, max_v - value)
	return 0.0

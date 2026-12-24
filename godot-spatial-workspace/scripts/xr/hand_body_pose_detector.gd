class_name XRHandBodyPoseDetector
extends RefCounted
## Body-relative hand pose recognition for XR (HMD + bare hands).
##
## Adapted from the Temp-ID / VR-Gesture-Recognition idea: a pose is described
## as angular bounds around an estimated shoulder instead of absolute joint
## positions, so definitions survive different hand sizes, arm lengths and
## tracking skeletons. Everything is pure math and runs on desktop/headless
## with synthetic transforms: no nodes, no XRServer, no active XR session.
##
## Space conventions (Godot, right-handed, Y up):
##   X = user right, Y = user up, -Z = user forward (head/user space).
##
## Vertical angle: elevation over the horizon, +90 = straight up, -90 = down.
## Horizontal angle: azimuth in the horizontal plane, 0 = straight ahead (-Z)
## and positive towards the OUTER side of the evaluated hand: +X for the right
## hand and -X for the left hand. Range -180..180.
##
## Wrist rotation is the hand basis expressed in head space and decomposed with
## EULER_ORDER_YXZ: X = pitch, Y = yaw, Z = roll, all in degrees.
##
## Confidence policy: for INSIDE bounds it is 1.0 anywhere inside and decays
## linearly to 0.0 over [member confidence_falloff_deg] (15 deg by default)
## outside. For OUTSIDE bounds it is 0.0 at the boundary and grows linearly to
## 1.0 over the same falloff as the value leaves the interval. The pose
## confidence is the minimum across every constrained axis (worst axis wins).

enum RecognitionMode { INSIDE, OUTSIDE }

const HAND_LEFT := 0
const HAND_RIGHT := 1
const HAND_ANY := -1
const DEFAULT_MIN_HOLD_SEC := 0.18
const DEFAULT_RELEASE_SEC := 0.12
const FULL_ROTATION_MIN_DEG := -180.0
const FULL_ROTATION_MAX_DEG := 180.0
const MAX_DISTANCE_M := 100.0

## Shoulder offset in head-local space for the RIGHT hand. estimate_shoulder()
## mirrors X for the left hand, so the default is (-0.18, -0.24, -0.03) on the
## left and (0.18, -0.24, -0.03) on the right.
static var shoulder_offset: Vector3 = Vector3(0.18, -0.24, -0.03)
## Linear confidence falloff (degrees) outside INSIDE bounds.
static var confidence_falloff_deg: float = 15.0
## Linear confidence falloff (metres) outside distance bounds.
static var distance_falloff_m: float = 0.10


## Declarative description of one body-relative hand pose.
##
## Angles are in degrees. [member hand] uses 0 = left, 1 = right, -1 = any.
## Mode fields use the values of [enum RecognitionMode]: 0 = INSIDE,
## 1 = OUTSIDE. Distance bounds are optional: [member distance_max_m]
## defaults to a generous 100 m and [member distance_mode] accepts OUTSIDE too.
class XRHandBodyPoseDefinition extends RefCounted:
	## STANDARD uses the reading as-is, MIRRORED negates the horizontal angle
	## and the wrist yaw, STANDARD_OR_MIRRORED keeps whichever fits best.
	enum CheckType { STANDARD, MIRRORED, STANDARD_OR_MIRRORED }

	## Mirrors XRHandBodyPoseDetector.RecognitionMode without depending on it.
	const MODE_INSIDE: int = 0
	const MODE_OUTSIDE: int = 1
	## Local copies of the outer defaults so the inner class stays self-contained.
	const ROTATION_MIN_DEG: float = -180.0
	const ROTATION_MAX_DEG: float = 180.0
	const DEFAULT_DISTANCE_MAX_M: float = 100.0
	const CHECK_TYPE_NAMES: Array[String] = ["standard", "mirrored", "standard_or_mirrored"]
	const MODE_NAMES: Array[String] = ["inside", "outside"]

	var pose_name: String = "unnamed"
	## 0 = left, 1 = right, -1 = any hand.
	var hand: int = -1
	var check_type: int = CheckType.STANDARD

	var vertical_min_deg: float = -90.0
	var vertical_max_deg: float = 90.0
	var horizontal_min_deg: float = -180.0
	var horizontal_max_deg: float = 180.0
	var vertical_mode: int = MODE_INSIDE
	var horizontal_mode: int = MODE_INSIDE

	var wrist_pitch_min_deg: float = ROTATION_MIN_DEG
	var wrist_pitch_max_deg: float = ROTATION_MAX_DEG
	var wrist_yaw_min_deg: float = ROTATION_MIN_DEG
	var wrist_yaw_max_deg: float = ROTATION_MAX_DEG
	var wrist_roll_min_deg: float = ROTATION_MIN_DEG
	var wrist_roll_max_deg: float = ROTATION_MAX_DEG
	var wrist_pitch_mode: int = MODE_INSIDE
	var wrist_yaw_mode: int = MODE_INSIDE
	var wrist_roll_mode: int = MODE_INSIDE

	var distance_min_m: float = 0.0
	var distance_max_m: float = DEFAULT_DISTANCE_MAX_M
	var distance_mode: int = MODE_INSIDE
	## Alias of [member distance_min_m] for callers that use the shorter name.
	var min_distance: float:
		get:
			return distance_min_m
		set(value):
			distance_min_m = value


	func to_dict() -> Dictionary:
		return {
			"pose_name": pose_name,
			"hand": hand,
			"check_type": check_type,
			"vertical_min_deg": vertical_min_deg,
			"vertical_max_deg": vertical_max_deg,
			"horizontal_min_deg": horizontal_min_deg,
			"horizontal_max_deg": horizontal_max_deg,
			"vertical_mode": vertical_mode,
			"horizontal_mode": horizontal_mode,
			"wrist_pitch_min_deg": wrist_pitch_min_deg,
			"wrist_pitch_max_deg": wrist_pitch_max_deg,
			"wrist_yaw_min_deg": wrist_yaw_min_deg,
			"wrist_yaw_max_deg": wrist_yaw_max_deg,
			"wrist_roll_min_deg": wrist_roll_min_deg,
			"wrist_roll_max_deg": wrist_roll_max_deg,
			"wrist_pitch_mode": wrist_pitch_mode,
			"wrist_yaw_mode": wrist_yaw_mode,
			"wrist_roll_mode": wrist_roll_mode,
			"distance_min_m": distance_min_m,
			"distance_max_m": distance_max_m,
			"distance_mode": distance_mode,
		}


	## Builds a definition from a [method to_dict] payload. Unknown keys are
	## ignored and missing keys keep the defaults. Enum values accept both
	## integers and their lowercase names ("inside", "mirrored", ...).
	static func from_dict(data: Dictionary) -> XRHandBodyPoseDefinition:
		var definition: XRHandBodyPoseDefinition = XRHandBodyPoseDefinition.new()
		definition.pose_name = str(data.get("pose_name", definition.pose_name))
		definition.hand = clampi(int(data.get("hand", definition.hand)), -1, 1)
		definition.check_type = _parse_named_int(
			data.get("check_type", definition.check_type), CHECK_TYPE_NAMES, CheckType.STANDARD
		)
		definition.vertical_min_deg = float(data.get("vertical_min_deg", definition.vertical_min_deg))
		definition.vertical_max_deg = float(data.get("vertical_max_deg", definition.vertical_max_deg))
		definition.horizontal_min_deg = float(
			data.get("horizontal_min_deg", definition.horizontal_min_deg)
		)
		definition.horizontal_max_deg = float(
			data.get("horizontal_max_deg", definition.horizontal_max_deg)
		)
		definition.vertical_mode = _parse_named_int(
			data.get("vertical_mode", definition.vertical_mode), MODE_NAMES, MODE_INSIDE
		)
		definition.horizontal_mode = _parse_named_int(
			data.get("horizontal_mode", definition.horizontal_mode), MODE_NAMES, MODE_INSIDE
		)
		definition.wrist_pitch_min_deg = float(
			data.get("wrist_pitch_min_deg", definition.wrist_pitch_min_deg)
		)
		definition.wrist_pitch_max_deg = float(
			data.get("wrist_pitch_max_deg", definition.wrist_pitch_max_deg)
		)
		definition.wrist_yaw_min_deg = float(data.get("wrist_yaw_min_deg", definition.wrist_yaw_min_deg))
		definition.wrist_yaw_max_deg = float(data.get("wrist_yaw_max_deg", definition.wrist_yaw_max_deg))
		definition.wrist_roll_min_deg = float(
			data.get("wrist_roll_min_deg", definition.wrist_roll_min_deg)
		)
		definition.wrist_roll_max_deg = float(
			data.get("wrist_roll_max_deg", definition.wrist_roll_max_deg)
		)
		definition.wrist_pitch_mode = _parse_named_int(
			data.get("wrist_pitch_mode", definition.wrist_pitch_mode), MODE_NAMES, MODE_INSIDE
		)
		definition.wrist_yaw_mode = _parse_named_int(
			data.get("wrist_yaw_mode", definition.wrist_yaw_mode), MODE_NAMES, MODE_INSIDE
		)
		definition.wrist_roll_mode = _parse_named_int(
			data.get("wrist_roll_mode", definition.wrist_roll_mode), MODE_NAMES, MODE_INSIDE
		)
		definition.distance_min_m = float(data.get("distance_min_m", definition.distance_min_m))
		definition.distance_max_m = float(data.get("distance_max_m", definition.distance_max_m))
		definition.distance_mode = _parse_named_int(
			data.get("distance_mode", definition.distance_mode), MODE_NAMES, MODE_INSIDE
		)
		return definition


	static func _parse_named_int(value: Variant, names: Array[String], fallback: int) -> int:
		if value is String:
			var index: int = names.find(str(value).strip_edges().to_lower())
			if index >= 0:
				return index
			return fallback
		if value is int or value is float:
			var number: int = int(value)
			if number >= 0 and number < names.size():
				return number
		return fallback


var min_hold_sec: float = DEFAULT_MIN_HOLD_SEC
var release_sec: float = DEFAULT_RELEASE_SEC

var _definitions: Array[XRHandBodyPoseDefinition] = []
## Per-definition/per-hand hysteresis stored in parallel arrays instead of a
## Dictionary of dictionaries, so evaluate_all() does not allocate a state
## Dictionary per definition every frame. Key = definition index * 2 + hand
## (hand 0 = left, 1 = right). Each slot holds {active, hold, release}.
var _state_active: Array[bool] = []
var _state_hold: PackedFloat32Array = PackedFloat32Array()
var _state_release: PackedFloat32Array = PackedFloat32Array()


## Sizes the per-definition/per-hand hysteresis arrays to match the current
## definition count (slots = definition_count * 2, one per hand). New slots
## start inactive with zero hold/release timers.
func _ensure_state_size() -> void:
	var target: int = _definitions.size() * 2
	# Grow slots as needed (new slots start inactive with zero timers).
	while _state_active.size() < target:
		_state_active.append(false)
		_state_hold.append(0.0)
		_state_release.append(0.0)
	# Shrink when definitions were removed (keeps indices aligned).
	_state_active.resize(target)
	_state_hold.resize(target)
	_state_release.resize(target)


func add_definition(definition: XRHandBodyPoseDefinition) -> void:
	if definition == null:
		return
	_definitions.append(definition)
	_ensure_state_size()


func clear_definitions() -> void:
	_definitions.clear()
	_state_active.clear()
	_state_hold.clear()
	_state_release.clear()


func get_definitions() -> Array[XRHandBodyPoseDefinition]:
	return _definitions


func get_definition_count() -> int:
	return _definitions.size()


## Fills the detector with the built-in vocabulary.
func make_default_definitions() -> void:
	clear_definitions()
	for definition in build_default_definitions():
		add_definition(definition)


## Built-in vocabulary: hand_up, hand_out and hand_forward.
##
##   hand_up      hand above the shoulder (vertical 25..90), within +-60 of
##                the front, any hand.
##   hand_out     arm extended sideways (horizontal 60..110), roughly level
##                (vertical -25..35), any hand.
##   hand_forward arm reaching forward (horizontal -25..25, vertical -25..35)
##                at least 25 cm from the shoulder, any hand.
static func build_default_definitions() -> Array[XRHandBodyPoseDefinition]:
	var definitions: Array[XRHandBodyPoseDefinition] = []

	var hand_up: XRHandBodyPoseDefinition = XRHandBodyPoseDefinition.new()
	hand_up.pose_name = "hand_up"
	hand_up.hand = HAND_ANY
	hand_up.check_type = XRHandBodyPoseDefinition.CheckType.STANDARD_OR_MIRRORED
	hand_up.vertical_min_deg = 25.0
	hand_up.vertical_max_deg = 90.0
	hand_up.horizontal_min_deg = -60.0
	hand_up.horizontal_max_deg = 60.0
	definitions.append(hand_up)

	var hand_out: XRHandBodyPoseDefinition = XRHandBodyPoseDefinition.new()
	hand_out.pose_name = "hand_out"
	hand_out.hand = HAND_ANY
	hand_out.check_type = XRHandBodyPoseDefinition.CheckType.STANDARD_OR_MIRRORED
	hand_out.horizontal_min_deg = 60.0
	hand_out.horizontal_max_deg = 110.0
	hand_out.vertical_min_deg = -25.0
	hand_out.vertical_max_deg = 35.0
	definitions.append(hand_out)

	var hand_forward: XRHandBodyPoseDefinition = XRHandBodyPoseDefinition.new()
	hand_forward.pose_name = "hand_forward"
	hand_forward.hand = HAND_ANY
	hand_forward.check_type = XRHandBodyPoseDefinition.CheckType.STANDARD_OR_MIRRORED
	hand_forward.horizontal_min_deg = -25.0
	hand_forward.horizontal_max_deg = 25.0
	hand_forward.vertical_min_deg = -25.0
	hand_forward.vertical_max_deg = 35.0
	hand_forward.distance_min_m = 0.25
	definitions.append(hand_forward)

	return definitions


## Estimated shoulder pivot in world space, oriented like the head.
##
## [member shoulder_offset] is authored for the right hand; X is mirrored for
## the left hand (hand = 0) and kept positive for the right hand (hand = 1).
static func estimate_shoulder(head_transform: Transform3D, hand: int) -> Transform3D:
	var head_basis: Basis = head_transform.basis.orthonormalized()
	var side: float = -1.0 if hand == HAND_LEFT else 1.0
	var offset: Vector3 = Vector3(absf(shoulder_offset.x) * side, shoulder_offset.y, shoulder_offset.z)
	var shoulder_origin: Vector3 = head_transform.origin + head_basis * offset
	return Transform3D(head_basis, shoulder_origin)


## Polar angles of the hand around the shoulder, expressed in the shoulder
## (head-aligned) basis. Returns
## {"vertical_deg": float, "horizontal_deg": float, "distance": float}.
##
## hand = 0 uses the left-hand convention (positive horizontal towards -X),
## hand = 1 or -1 uses the right-hand convention (positive towards +X).
## Degenerate or non-finite input returns all zeros instead of NaN.
static func compute_polar_angles(shoulder: Transform3D, hand_pos: Vector3, hand: int) -> Dictionary:
	var result: Dictionary = {"vertical_deg": 0.0, "horizontal_deg": 0.0, "distance": 0.0}
	if not hand_pos.is_finite():
		return result
	var local: Vector3 = shoulder.basis.inverse() * (hand_pos - shoulder.origin)
	if not local.is_finite():
		return result
	var distance: float = local.length()
	if distance < 1e-5:
		return result
	var direction: Vector3 = local / distance
	var planar: float = sqrt(direction.x * direction.x + direction.z * direction.z)
	var vertical_deg: float = rad_to_deg(atan2(direction.y, planar))
	var side: float = -1.0 if hand == HAND_LEFT else 1.0
	var lateral: float = direction.x * side
	var forward: float = -direction.z
	var horizontal_deg: float = rad_to_deg(atan2(lateral, forward))
	if is_nan(vertical_deg):
		vertical_deg = 0.0
	if is_nan(horizontal_deg):
		horizontal_deg = 0.0
	return {
		"vertical_deg": clampf(vertical_deg, -90.0, 90.0),
		"horizontal_deg": clampf(horizontal_deg, -180.0, 180.0),
		"distance": distance,
	}


## Wrist Euler angles in degrees from a hand transform already expressed in
## head/user space: Vector3(pitch, yaw, roll) = EULER_ORDER_YXZ components.
## Degenerate bases return Vector3.ZERO instead of NaN.
static func compute_wrist_euler_deg(hand_xf_relative_to_head: Transform3D) -> Vector3:
	var basis: Basis = hand_xf_relative_to_head.basis
	var determinant: float = basis.determinant()
	if not is_finite(determinant) or absf(determinant) < 1e-6:
		return Vector3.ZERO
	var euler: Vector3 = basis.orthonormalized().get_euler(EULER_ORDER_YXZ)
	var result: Vector3 = Vector3(rad_to_deg(euler.x), rad_to_deg(euler.y), rad_to_deg(euler.z))
	if not result.is_finite():
		return Vector3.ZERO
	return result


## Evaluates one definition without temporal hysteresis.
##
## Returns {"fulfilled": bool, "vertical_deg": float, "horizontal_deg": float,
## "wrist_euler_deg": Vector3, "distance": float, "mirrored_used": bool,
## "confidence": float}. [param wrist_euler_deg] is always the real reading;
## the mirrored yaw is only used internally for bound checks.
func evaluate(
	definition: XRHandBodyPoseDefinition,
	hand_pos: Vector3,
	hand_global_basis: Basis,
	head_transform: Transform3D,
	hand: int
) -> Dictionary:
	if definition == null or not hand_pos.is_finite() or not _transform_is_finite(head_transform):
		return _neutral_result()
	if definition.hand != HAND_ANY and definition.hand != hand:
		return _neutral_result()

	var shoulder: Transform3D = estimate_shoulder(head_transform, hand)
	var polar: Dictionary = compute_polar_angles(shoulder, hand_pos, hand)
	var vertical_deg: float = float(polar.get("vertical_deg", 0.0))
	var horizontal_deg: float = float(polar.get("horizontal_deg", 0.0))
	var distance: float = float(polar.get("distance", 0.0))

	var head_basis: Basis = head_transform.basis.orthonormalized()
	var relative_basis: Basis = head_basis.inverse() * hand_global_basis.orthonormalized()
	var wrist_euler: Vector3 = compute_wrist_euler_deg(Transform3D(relative_basis, Vector3.ZERO))

	var standard: Dictionary = _score(
		definition, vertical_deg, horizontal_deg, wrist_euler, distance, false
	)
	var chosen: Dictionary = standard
	var mirrored_used: bool = false
	var check_type: int = definition.check_type
	if check_type != XRHandBodyPoseDefinition.CheckType.STANDARD:
		var mirrored: Dictionary = _score(
			definition, vertical_deg, horizontal_deg, wrist_euler, distance, true
		)
		if check_type == XRHandBodyPoseDefinition.CheckType.MIRRORED:
			chosen = mirrored
			mirrored_used = true
		else:
			var standard_fulfilled: bool = bool(standard.get("fulfilled", false))
			var standard_confidence: float = float(standard.get("confidence", 0.0))
			var mirrored_fulfilled: bool = bool(mirrored.get("fulfilled", false))
			var mirrored_confidence: float = float(mirrored.get("confidence", 0.0))
			if mirrored_fulfilled and (not standard_fulfilled or mirrored_confidence > standard_confidence):
				chosen = mirrored
				mirrored_used = true
			elif not standard_fulfilled and mirrored_confidence > standard_confidence:
				chosen = mirrored
				mirrored_used = true

	return {
		"fulfilled": bool(chosen.get("fulfilled", false)),
		"vertical_deg": vertical_deg,
		"horizontal_deg": horizontal_deg,
		"wrist_euler_deg": wrist_euler,
		"distance": distance,
		"mirrored_used": mirrored_used,
		"confidence": clampf(float(chosen.get("confidence", 0.0)), 0.0, 1.0),
	}


## Evaluates every applicable definition with per-definition/per-hand
## hysteresis and returns one record per definition:
##
## {"name": String, "hand": int, "active": bool, "started": bool,
##  "held": bool, "ended": bool, "progress": float, "confidence": float,
##  "vertical_deg": float, "horizontal_deg": float, "distance": float}
##
## "started"/"ended" are one-frame edges. "held" is true while active after the
## starting frame. "progress" is the hold progress while inactive (0..1) and
## the release progress while active (1 down to 0 during the release window).
func evaluate_all(
	hand_pos: Vector3,
	hand_global_basis: Basis,
	head_transform: Transform3D,
	hand: int,
	dt: float = 0.016
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if hand < HAND_LEFT or hand > HAND_RIGHT:
		return results
	var safe_dt: float = maxf(dt, 0.0)
	for index in range(_definitions.size()):
		var definition: XRHandBodyPoseDefinition = _definitions[index]
		if definition == null:
			continue
		if definition.hand != HAND_ANY and definition.hand != hand:
			continue

		var evaluation: Dictionary = evaluate(
			definition, hand_pos, hand_global_basis, head_transform, hand
		)
		var fulfilled: bool = bool(evaluation.get("fulfilled", false))
		var key: int = index * 2 + hand
		var active: bool = _state_active[key]
		var hold: float = _state_hold[key]
		var release: float = _state_release[key]
		var started: bool = false
		var ended: bool = false

		if active:
			if fulfilled:
				release = 0.0
			else:
				release += safe_dt
				if release >= release_sec:
					active = false
					ended = true
					release = 0.0
					hold = 0.0
		elif fulfilled:
			hold += safe_dt
			if hold >= min_hold_sec:
				active = true
				started = true
				hold = min_hold_sec
		else:
			hold = 0.0

		_state_active[key] = active
		_state_hold[key] = hold
		_state_release[key] = release

		var progress: float = 0.0
		if active:
			progress = 1.0 - clampf(release / maxf(release_sec, 0.001), 0.0, 1.0)
		else:
			progress = clampf(hold / maxf(min_hold_sec, 0.001), 0.0, 1.0)

		results.append({
			"name": definition.pose_name,
			"hand": hand,
			"fulfilled": fulfilled,
			"active": active,
			"started": started,
			"held": active and not started,
			"ended": ended,
			"progress": progress,
			"confidence": clampf(float(evaluation.get("confidence", 0.0)), 0.0, 1.0),
			"vertical_deg": float(evaluation.get("vertical_deg", 0.0)),
			"horizontal_deg": float(evaluation.get("horizontal_deg", 0.0)),
			"distance": float(evaluation.get("distance", 0.0)),
		})
	return results


func reset() -> void:
	for i in range(_state_active.size()):
		_state_active[i] = false
		_state_hold[i] = 0.0
		_state_release[i] = 0.0


## Clears the temporal hysteresis of one hand only (slots are index * 2 + hand).
func reset_hand(hand: int) -> void:
	if hand != HAND_LEFT and hand != HAND_RIGHT:
		return
	for index in range(_definitions.size()):
		var key: int = index * 2 + hand
		_state_active[key] = false
		_state_hold[key] = 0.0
		_state_release[key] = 0.0


## Scores one reading (optionally mirrored) against a definition.
func _score(
	definition: XRHandBodyPoseDefinition,
	vertical_deg: float,
	horizontal_deg: float,
	wrist: Vector3,
	distance: float,
	mirrored: bool
) -> Dictionary:
	var effective_horizontal: float = -horizontal_deg if mirrored else horizontal_deg
	var effective_yaw: float = -wrist.y if mirrored else wrist.y
	var angle_falloff: float = maxf(confidence_falloff_deg, 0.001)
	var metric_falloff: float = maxf(distance_falloff_m, 0.001)

	var fulfilled: bool = true
	var confidence: float = 1.0

	fulfilled = fulfilled and _check_axis(
		vertical_deg, definition.vertical_min_deg, definition.vertical_max_deg, definition.vertical_mode
	)
	confidence = minf(confidence, _axis_confidence(
		vertical_deg, definition.vertical_min_deg, definition.vertical_max_deg,
		definition.vertical_mode, angle_falloff
	))

	fulfilled = fulfilled and _check_axis(
		effective_horizontal, definition.horizontal_min_deg, definition.horizontal_max_deg,
		definition.horizontal_mode
	)
	confidence = minf(confidence, _axis_confidence(
		effective_horizontal, definition.horizontal_min_deg, definition.horizontal_max_deg,
		definition.horizontal_mode, angle_falloff
	))

	fulfilled = fulfilled and _check_axis(
		wrist.x, definition.wrist_pitch_min_deg, definition.wrist_pitch_max_deg,
		definition.wrist_pitch_mode
	)
	confidence = minf(confidence, _axis_confidence(
		wrist.x, definition.wrist_pitch_min_deg, definition.wrist_pitch_max_deg,
		definition.wrist_pitch_mode, angle_falloff
	))

	fulfilled = fulfilled and _check_axis(
		effective_yaw, definition.wrist_yaw_min_deg, definition.wrist_yaw_max_deg,
		definition.wrist_yaw_mode
	)
	confidence = minf(confidence, _axis_confidence(
		effective_yaw, definition.wrist_yaw_min_deg, definition.wrist_yaw_max_deg,
		definition.wrist_yaw_mode, angle_falloff
	))

	fulfilled = fulfilled and _check_axis(
		wrist.z, definition.wrist_roll_min_deg, definition.wrist_roll_max_deg,
		definition.wrist_roll_mode
	)
	confidence = minf(confidence, _axis_confidence(
		wrist.z, definition.wrist_roll_min_deg, definition.wrist_roll_max_deg,
		definition.wrist_roll_mode, angle_falloff
	))

	fulfilled = fulfilled and _check_axis(
		distance, definition.distance_min_m, definition.distance_max_m, definition.distance_mode
	)
	confidence = minf(confidence, _axis_confidence(
		distance, definition.distance_min_m, definition.distance_max_m,
		definition.distance_mode, metric_falloff
	))

	return {"fulfilled": fulfilled, "confidence": clampf(confidence, 0.0, 1.0)}


## True when [param value] satisfies an INSIDE or OUTSIDE interval.
## Bounds are normalized (min/max are swapped when reversed) and inclusive
## for INSIDE; OUTSIDE is the strict complement.
static func _check_axis(value: float, min_v: float, max_v: float, mode: int) -> bool:
	var low: float = minf(min_v, max_v)
	var high: float = maxf(min_v, max_v)
	if mode == RecognitionMode.OUTSIDE:
		return value < low or value > high
	return value >= low and value <= high


## See the confidence policy in the class documentation.
static func _axis_confidence(
	value: float,
	min_v: float,
	max_v: float,
	mode: int,
	falloff: float
) -> float:
	var low: float = minf(min_v, max_v)
	var high: float = maxf(min_v, max_v)
	var safe_falloff: float = maxf(falloff, 0.001)
	if mode == RecognitionMode.OUTSIDE:
		var outside_distance: float = maxf(low - value, value - high)
		return clampf(outside_distance / safe_falloff, 0.0, 1.0)
	if value >= low and value <= high:
		return 1.0
	var overshoot: float = low - value if value < low else value - high
	return clampf(1.0 - overshoot / safe_falloff, 0.0, 1.0)


static func _neutral_result() -> Dictionary:
	return {
		"fulfilled": false,
		"vertical_deg": 0.0,
		"horizontal_deg": 0.0,
		"wrist_euler_deg": Vector3.ZERO,
		"distance": 0.0,
		"mirrored_used": false,
		"confidence": 0.0,
	}


static func _transform_is_finite(transform: Transform3D) -> bool:
	return (
		transform.origin.is_finite()
		and transform.basis.x.is_finite()
		and transform.basis.y.is_finite()
		and transform.basis.z.is_finite()
	)

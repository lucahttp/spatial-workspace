class_name XRHandPoseTemplate
extends Resource
## Authorable static pose template for the 26-joint OpenXR hand skeleton.
##
## A template stores a pose as palm-frame, palm-span-normalized features, so it
## is independent of hand size, wrist position and world orientation:
##   - finger_curls    : 5 floats (index, middle, ring, pinky, thumb), 0..1
##   - joint_positions : 26 vectors, origin = PALM joint, axes = palm_basis
##   - tip_offsets     : 5 tip vectors (thumb, index, middle, ring, pinky)
##
## Handedness convention: "left", "right" or "any". A template authored for one
## hand is reusable for the other through mirrored() when mirror_allowed is true.

const JOINT_COUNT: int = 26
const FINGER_COUNT: int = 5
const TIP_COUNT: int = 5
const DEFAULT_PALM_SPAN: float = 0.088
const MIN_PALM_SPAN: float = 0.060
const MAX_PALM_SPAN: float = 0.13

## tip_offsets order (thumb first, unlike finger_curls which ends with thumb).
const TIP_JOINTS: Array[int] = [
	XRHandTracker.HAND_JOINT_THUMB_TIP,
	XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
	XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP,
	XRHandTracker.HAND_JOINT_RING_FINGER_TIP,
	XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP,
]

@export var template_name: String = ""
@export var handedness: String = "any"
@export var mirror_allowed: bool = true
@export var finger_curls: PackedFloat32Array = PackedFloat32Array()
@export var joint_positions: PackedVector3Array = PackedVector3Array()
@export var tip_offsets: PackedVector3Array = PackedVector3Array()


## True when every feature array has the expected length.
func is_complete() -> bool:
	return (
		finger_curls.size() == FINGER_COUNT
		and joint_positions.size() == JOINT_COUNT
		and tip_offsets.size() == TIP_COUNT
	)


## Palm span (wrist -> middle proximal), clamped to a sane anatomical range.
static func compute_palm_span(joints: Array[Vector3]) -> float:
	if joints.size() < JOINT_COUNT:
		return DEFAULT_PALM_SPAN
	var wrist: Vector3 = joints[XRHandTracker.HAND_JOINT_WRIST]
	var mid_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL]
	var span: float = wrist.distance_to(mid_prox)
	if not is_finite(span) or span < 0.01:
		return DEFAULT_PALM_SPAN
	return clampf(span, MIN_PALM_SPAN, MAX_PALM_SPAN)


## Orthonormal palm frame: Y = palm -> middle proximal (index proximal as
## fallback), Z = palm normal (index x pinky for a right hand, flipped for a
## left hand), X = Y.cross(Z). Always re-orthonormalized.
static func palm_basis(joints: Array[Vector3], is_right: bool) -> Basis:
	if joints.size() < JOINT_COUNT:
		return Basis.IDENTITY
	var origin: Vector3 = joints[XRHandTracker.HAND_JOINT_PALM]
	if not origin.is_finite():
		return Basis.IDENTITY
	var mid_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL]
	var idx_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL]
	var pnk_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL]
	var y_axis: Vector3 = mid_prox - origin
	if not y_axis.is_finite() or y_axis.length_squared() < 1e-10:
		y_axis = idx_prox - origin
	if not y_axis.is_finite() or y_axis.length_squared() < 1e-10:
		return Basis.IDENTITY
	y_axis = y_axis.normalized()

	var v_index: Vector3 = idx_prox - origin
	var v_pinky: Vector3 = pnk_prox - origin
	var z_axis: Vector3 = v_index.cross(v_pinky) if (v_index.is_finite() and v_pinky.is_finite()) else Vector3.ZERO
	if not is_right:
		z_axis = -z_axis
	# Degenerate / collinear knuckles: fall back to any perpendicular axis.
	z_axis = z_axis - y_axis * z_axis.dot(y_axis)
	if not z_axis.is_finite() or z_axis.length_squared() < 1e-10:
		var fallback: Vector3 = Vector3.UP if absf(y_axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
		z_axis = fallback - y_axis * fallback.dot(y_axis)
	z_axis = z_axis.normalized()
	var x_axis: Vector3 = y_axis.cross(z_axis).normalized()
	# Final re-orthonormalization pass keeps the frame numerically clean.
	z_axis = x_axis.cross(y_axis).normalized()
	return Basis(x_axis, y_axis, z_axis)


## Metacarpal-aware 3-segment curl (same formula as the pose engine).
static func _finger_curl(joints: Array[Vector3], proximal: int, intermediate: int, distal: int, tip: int, metacarpal: int) -> float:
	var d0: Vector3 = joints[intermediate] - joints[proximal]
	var d1: Vector3 = joints[distal] - joints[intermediate]
	var d2: Vector3 = joints[tip] - joints[distal]
	if d0.length_squared() < 1e-6 or d1.length_squared() < 1e-6 or d2.length_squared() < 1e-6:
		return 0.0
	var v0: Vector3 = d0.normalized()
	var v1: Vector3 = d1.normalized()
	var v2: Vector3 = d2.normalized()
	var bend1: float = clampf((1.0 - v0.dot(v1)) * 0.5, 0.0, 1.0)
	var bend2: float = clampf((1.0 - v1.dot(v2)) * 0.5, 0.0, 1.0)
	var bend_overall: float = clampf((1.0 - v0.dot(v2)) * 0.5, 0.0, 1.0)
	var d_meta: Vector3 = joints[proximal] - joints[metacarpal]
	if d_meta.length_squared() >= 1e-6:
		var v_meta: Vector3 = d_meta.normalized()
		var bend0: float = clampf((1.0 - v_meta.dot(v0)) * 0.5, 0.0, 1.0)
		var bend_meta_tip: float = clampf((1.0 - v_meta.dot(v2)) * 0.5, 0.0, 1.0)
		return clampf(bend0 * 0.25 + bend1 * 0.45 + bend2 * 0.35 + bend_meta_tip * 0.30, 0.0, 1.0)
	return clampf((bend1 + bend2) * 0.65 + bend_overall * 0.45, 0.0, 1.0)


## Thumb curl (same formula as the microgesture engine).
static func _thumb_curl(joints: Array[Vector3]) -> float:
	var p_meta: Vector3 = joints[XRHandTracker.HAND_JOINT_THUMB_METACARPAL]
	var p_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL]
	var p_distal: Vector3 = joints[XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL]
	var p_tip: Vector3 = joints[XRHandTracker.HAND_JOINT_THUMB_TIP]
	var d0: Vector3 = p_prox - p_meta
	var d1: Vector3 = p_distal - p_prox
	var d2: Vector3 = p_tip - p_distal
	if d0.length_squared() < 1e-8 or d1.length_squared() < 1e-8 or d2.length_squared() < 1e-8:
		return 0.0
	var v0: Vector3 = d0.normalized()
	var v1: Vector3 = d1.normalized()
	var v2: Vector3 = d2.normalized()
	var b0: float = clampf((1.0 - v0.dot(v1)) * 0.5, 0.0, 1.0)
	var b1: float = clampf((1.0 - v1.dot(v2)) * 0.5, 0.0, 1.0)
	var overall: float = clampf((1.0 - v0.dot(v2)) * 0.5, 0.0, 1.0)
	return clampf((b0 + b1) * 0.34 + overall * 0.32, 0.0, 1.0)


## Curls in template order: index, middle, ring, pinky, thumb.
static func compute_curls(joints: Array[Vector3]) -> PackedFloat32Array:
	var curls: PackedFloat32Array = PackedFloat32Array()
	curls.resize(FINGER_COUNT)
	if joints.size() < JOINT_COUNT:
		return curls
	curls[0] = _finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL
	)
	curls[1] = _finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL
	)
	curls[2] = _finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_TIP,
		XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL
	)
	curls[3] = _finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL
	)
	curls[4] = _thumb_curl(joints)
	return curls


## Builds a template from live joints. Returns null when the joints are
## unusable (fewer than 26 entries or any non-finite coordinate).
static func capture_from_joints(joints: Array[Vector3], is_right: bool, pose_name: String) -> XRHandPoseTemplate:
	if joints.size() < JOINT_COUNT:
		return null
	for i in range(JOINT_COUNT):
		if not joints[i].is_finite():
			return null

	var palm_span: float = compute_palm_span(joints)
	if palm_span <= 0.0:
		return null
	var basis: Basis = palm_basis(joints, is_right)
	var inv_basis: Basis = basis.transposed()
	var origin: Vector3 = joints[XRHandTracker.HAND_JOINT_PALM]

	var positions: PackedVector3Array = PackedVector3Array()
	positions.resize(JOINT_COUNT)
	for i in range(JOINT_COUNT):
		positions[i] = (inv_basis * (joints[i] - origin)) / palm_span

	var tips: PackedVector3Array = PackedVector3Array()
	tips.resize(TIP_COUNT)
	for i in range(TIP_COUNT):
		tips[i] = positions[TIP_JOINTS[i]]

	var template := XRHandPoseTemplate.new()
	template.template_name = pose_name
	template.handedness = "right" if is_right else "left"
	template.mirror_allowed = true
	template.finger_curls = compute_curls(joints)
	template.joint_positions = positions
	template.tip_offsets = tips
	return template


static func _flip_handedness(value: String) -> String:
	if value == "left":
		return "right"
	if value == "right":
		return "left"
	return "any"


## Deep copy mirrored across the palm YZ plane (X negated), handedness flipped.
func mirrored() -> XRHandPoseTemplate:
	var copy := XRHandPoseTemplate.new()
	copy.template_name = template_name
	copy.handedness = _flip_handedness(handedness)
	copy.mirror_allowed = mirror_allowed
	copy.finger_curls = finger_curls.duplicate()

	copy.joint_positions = PackedVector3Array()
	copy.joint_positions.resize(joint_positions.size())
	for i in range(joint_positions.size()):
		var p: Vector3 = joint_positions[i]
		copy.joint_positions[i] = Vector3(-p.x, p.y, p.z)

	copy.tip_offsets = PackedVector3Array()
	copy.tip_offsets.resize(tip_offsets.size())
	for i in range(tip_offsets.size()):
		var t: Vector3 = tip_offsets[i]
		copy.tip_offsets[i] = Vector3(-t.x, t.y, t.z)
	return copy


static func _vec3_to_array(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func _array_to_vec3(value: Variant) -> Vector3:
	if value is Vector3:
		var direct: Vector3 = value
		return direct
	if not (value is Array):
		return Vector3(INF, INF, INF)
	var arr: Array = value
	if arr.size() != 3:
		return Vector3(INF, INF, INF)
	var out: Vector3 = Vector3.ZERO
	for i in range(3):
		var item: Variant = arr[i]
		if not (item is int or item is float):
			return Vector3(INF, INF, INF)
		var f: float = float(item)
		if not is_finite(f):
			return Vector3(INF, INF, INF)
		if i == 0:
			out.x = f
		elif i == 1:
			out.y = f
		else:
			out.z = f
	return out


func to_dict() -> Dictionary:
	var curls: Array = []
	for i in range(finger_curls.size()):
		curls.append(finger_curls[i])
	var positions: Array = []
	for i in range(joint_positions.size()):
		positions.append(_vec3_to_array(joint_positions[i]))
	var tips: Array = []
	for i in range(tip_offsets.size()):
		tips.append(_vec3_to_array(tip_offsets[i]))
	return {
		"template_name": template_name,
		"handedness": handedness,
		"mirror_allowed": mirror_allowed,
		"finger_curls": curls,
		"joint_positions": positions,
		"tip_offsets": tips,
	}


## Rebuilds a template from to_dict() output. Returns null when malformed.
static func from_dict(d: Dictionary) -> XRHandPoseTemplate:
	var name_var: Variant = d.get("template_name", null)
	if not (name_var is String):
		return null
	var name_value: String = name_var
	if name_value.strip_edges().is_empty():
		return null

	var curls_var: Variant = d.get("finger_curls", null)
	var positions_var: Variant = d.get("joint_positions", null)
	var tips_var: Variant = d.get("tip_offsets", null)
	if not (curls_var is Array) or not (positions_var is Array) or not (tips_var is Array):
		return null
	var curls_arr: Array = curls_var
	var positions_arr: Array = positions_var
	var tips_arr: Array = tips_var
	if curls_arr.size() != FINGER_COUNT or positions_arr.size() != JOINT_COUNT or tips_arr.size() != TIP_COUNT:
		return null

	var curls: PackedFloat32Array = PackedFloat32Array()
	curls.resize(FINGER_COUNT)
	for i in range(FINGER_COUNT):
		var c_var: Variant = curls_arr[i]
		if not (c_var is int or c_var is float):
			return null
		var c: float = float(c_var)
		if not is_finite(c):
			return null
		curls[i] = clampf(c, 0.0, 1.0)

	var positions: PackedVector3Array = PackedVector3Array()
	positions.resize(JOINT_COUNT)
	for i in range(JOINT_COUNT):
		var p: Vector3 = _array_to_vec3(positions_arr[i])
		if not p.is_finite():
			return null
		positions[i] = p

	var tips: PackedVector3Array = PackedVector3Array()
	tips.resize(TIP_COUNT)
	for i in range(TIP_COUNT):
		var t: Vector3 = _array_to_vec3(tips_arr[i])
		if not t.is_finite():
			return null
		tips[i] = t

	var hand_var: Variant = d.get("handedness", "any")
	var hand_value: String = String(hand_var).strip_edges().to_lower() if (hand_var is String) else "any"
	if hand_value != "left" and hand_value != "right":
		hand_value = "any"
	var mirror_var: Variant = d.get("mirror_allowed", true)

	var template := XRHandPoseTemplate.new()
	template.template_name = name_value
	template.handedness = hand_value
	template.mirror_allowed = bool(mirror_var) if (mirror_var is bool or mirror_var is int or mirror_var is float) else true
	template.finger_curls = curls
	template.joint_positions = positions
	template.tip_offsets = tips
	return template

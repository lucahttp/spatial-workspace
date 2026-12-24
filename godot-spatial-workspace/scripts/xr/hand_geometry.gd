class_name XRHandGeometry
extends RefCounted
## Shared 26-joint OpenXR hand geometry math.
##
## Centralizes the palm metrics, finger curls and thumb/index feature geometry
## used by XRHandPoseEngine and XRHandMicrogestureEngine so both engines share
## one numerically identical implementation.

const JOINT_COUNT := 26
const DEFAULT_PALM_SPAN := 0.088


static func compute_palm_span(joints: Array[Vector3]) -> float:
	if joints.size() < JOINT_COUNT:
		return DEFAULT_PALM_SPAN
	var wrist: Vector3 = joints[XRHandTracker.HAND_JOINT_WRIST]
	var mid_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL]
	var span: float = wrist.distance_to(mid_prox)
	if not is_finite(span) or span < 0.01:
		return DEFAULT_PALM_SPAN
	return clampf(span, 0.060, 0.13)


## Metacarpal-aware 3-segment curl used by the pose engine.
static func compute_finger_curl(joints: Array[Vector3], proximal: int, intermediate: int, distal: int, tip: int, metacarpal: int = -1) -> float:
	if joints.size() < JOINT_COUNT:
		return 0.0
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
	if metacarpal >= 0:
		var d_meta: Vector3 = joints[proximal] - joints[metacarpal]
		if d_meta.length_squared() >= 1e-6:
			var v_meta: Vector3 = d_meta.normalized()
			var bend0: float = clampf((1.0 - v_meta.dot(v0)) * 0.5, 0.0, 1.0)
			var bend_meta_tip: float = clampf((1.0 - v_meta.dot(v2)) * 0.5, 0.0, 1.0)
			return clampf(bend0 * 0.25 + bend1 * 0.45 + bend2 * 0.35 + bend_meta_tip * 0.30, 0.0, 1.0)
	return clampf((bend1 + bend2) * 0.65 + bend_overall * 0.45, 0.0, 1.0)


## 4-segment (metacarpal to tip) curl used by the microgesture feature vector.
static func compute_finger_curl_chain(joints: Array[Vector3], metacarpal: int, proximal: int, intermediate: int, distal: int, tip: int) -> float:
	if joints.size() < JOINT_COUNT:
		return 0.0
	var p_meta: Vector3 = joints[metacarpal]
	var p_prox: Vector3 = joints[proximal]
	var p_inter: Vector3 = joints[intermediate]
	var p_distal: Vector3 = joints[distal]
	var p_tip: Vector3 = joints[tip]
	var d0: Vector3 = p_prox - p_meta
	var d1: Vector3 = p_inter - p_prox
	var d2: Vector3 = p_distal - p_inter
	var d3: Vector3 = p_tip - p_distal
	if d0.length_squared() < 1e-8 or d1.length_squared() < 1e-8 or d2.length_squared() < 1e-8 or d3.length_squared() < 1e-8:
		return 0.0
	var v0: Vector3 = d0.normalized()
	var v1: Vector3 = d1.normalized()
	var v2: Vector3 = d2.normalized()
	var v3: Vector3 = d3.normalized()
	var b0: float = clampf((1.0 - v0.dot(v1)) * 0.5, 0.0, 1.0)
	var b1: float = clampf((1.0 - v1.dot(v2)) * 0.5, 0.0, 1.0)
	var b2: float = clampf((1.0 - v2.dot(v3)) * 0.5, 0.0, 1.0)
	var overall: float = clampf((1.0 - v0.dot(v3)) * 0.5, 0.0, 1.0)
	return clampf((b0 + b1 + b2) * 0.28 + overall * 0.32, 0.0, 1.0)


static func compute_palm_normal(joints: Array[Vector3], is_right: bool) -> Vector3:
	if joints.size() < JOINT_COUNT:
		return Vector3.UP
	var wrist: Vector3 = joints[XRHandTracker.HAND_JOINT_WRIST]
	var v_index: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL] - wrist
	var v_pinky: Vector3 = joints[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL] - wrist
	var raw_cross: Vector3 = v_index.cross(v_pinky) if is_right else v_pinky.cross(v_index)
	if raw_cross.length_squared() < 1e-8:
		return Vector3.UP
	return raw_cross.normalized()


static func compute_thumb_curl(joints: Array[Vector3]) -> float:
	if joints.size() < JOINT_COUNT:
		return 0.0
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


## Per-finger curls using the pose-engine (metacarpal-aware) formula plus thumb.
static func compute_finger_curls(joints: Array[Vector3]) -> Dictionary:
	return {
		"index": compute_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL
		),
		"middle": compute_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL
		),
		"ring": compute_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_RING_FINGER_TIP,
			XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL
		),
		"pinky": compute_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL
		),
		"thumb": compute_thumb_curl(joints),
	}


## Thumb/index geometry + the 8 normalized microgesture features.
##
## This is a 1:1 port of the former XRHandMicrogestureEngine._compute_geometry
## so the feature vector stays bit-identical.
static func compute_feature_geometry(joints: Array[Vector3], palm_span: float = DEFAULT_PALM_SPAN) -> Dictionary:
	if joints.size() < JOINT_COUNT:
		return {"valid": false}
	for i in range(JOINT_COUNT):
		if not joints[i].is_finite():
			return {"valid": false}

	var span: float = palm_span
	if not is_finite(span) or span < 0.01:
		span = DEFAULT_PALM_SPAN

	var i_meta: int = XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL
	var i_prox: int = XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL
	var i_inter: int = XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE
	var i_distal: int = XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL
	var i_tip: int = XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP
	var thumb_tip: Vector3 = joints[XRHandTracker.HAND_JOINT_THUMB_TIP]
	var p_prox: Vector3 = joints[i_prox]
	var axis_vec: Vector3 = joints[i_tip] - p_prox
	var index_len: float = axis_vec.length()
	if index_len < 1e-4:
		return {"valid": false}
	var axis: Vector3 = axis_vec / index_len

	var rel: Vector3 = thumb_tip - p_prox
	var proj_m: float = rel.dot(axis)
	var along_norm: float = proj_m / index_len
	var ortho_vec: Vector3 = rel - axis * proj_m
	var ortho_gap_m: float = ortho_vec.length()

	# Lateral direction in the palm plane (index proximal -> pinky proximal),
	# orthogonalized against the index axis.
	var lat_raw: Vector3 = joints[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL] - p_prox
	lat_raw = lat_raw - axis * lat_raw.dot(axis)
	var lateral_dir: Vector3 = Vector3.RIGHT
	if lat_raw.length_squared() > 1e-8:
		lateral_dir = lat_raw.normalized()
	else:
		var alt_lat: Vector3 = axis.cross(Vector3.UP)
		if alt_lat.length_squared() > 1e-8:
			lateral_dir = alt_lat.normalized()
	var lateral_m: float = rel.dot(lateral_dir)

	var d_prox: float = thumb_tip.distance_to(p_prox)
	var d_inter: float = thumb_tip.distance_to(joints[i_inter])
	var d_distal: float = thumb_tip.distance_to(joints[i_distal])

	var features: PackedFloat32Array = PackedFloat32Array()
	features.resize(8)
	features[0] = d_prox / span
	features[1] = d_inter / span
	features[2] = d_distal / span
	features[3] = clampf(along_norm, -1.5, 2.5)
	features[4] = ortho_gap_m / span
	features[5] = compute_thumb_curl(joints)
	features[6] = compute_finger_curl_chain(joints, i_meta, i_prox, i_inter, i_distal, i_tip)
	features[7] = clampf(proj_m / span, -2.0, 4.0)

	return {
		"valid": true,
		"features": features,
		"span": span,
		"thumb_tip": thumb_tip,
		"index_axis": axis,
		"lateral_dir": lateral_dir,
		"index_len": index_len,
		"proj_m": proj_m,
		"lateral_m": lateral_m,
		"along_norm": along_norm,
		"ortho_gap_m": ortho_gap_m,
	}


## Multi-segment index-finger pointing ray from 26 OpenXR hand joints.
## Blends distal phalanx trajectory (proximal -> tip) with the full shaft
## (metacarpal -> distal) and places the origin along the index shaft so the
## visual laser beam tracks where the finger actually points with minimal parallax.
static func compute_index_pointing_ray(joints: Array[Vector3]) -> Dictionary:
	if joints.size() < JOINT_COUNT:
		return {"valid": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
	var required: Array[int] = [
		XRHandTracker.HAND_JOINT_WRIST,
		XRHandTracker.HAND_JOINT_PALM,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
	]
	for idx in required:
		if not joints[idx].is_finite():
			return {"valid": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
	var p_meta: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL]
	var p_prox: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL]
	var p_inter: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE]
	var p_dist: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL]
	var p_tip: Vector3 = joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP]
	var distal_vec: Vector3 = p_tip - p_prox
	var shaft_vec: Vector3 = p_dist - p_meta
	var dir: Vector3 = Vector3.ZERO
	if distal_vec.length() > 0.015 and shaft_vec.length() > 0.015:
		var distal_dir: Vector3 = distal_vec.normalized()
		var shaft_dir: Vector3 = shaft_vec.normalized()
		var blended: Vector3 = distal_dir * 0.70 + shaft_dir * 0.30
		if blended.length_squared() > 1e-6:
			dir = blended.normalized()
		else:
			dir = distal_dir
	elif distal_vec.length() > 0.020:
		dir = distal_vec.normalized()
	else:
		return {"valid": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
	var origin: Vector3 = p_prox.lerp(p_inter, 0.55)
	if not origin.is_finite() or not dir.is_finite():
		return {"valid": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}
	return {
		"valid": true,
		"origin": origin,
		"direction": dir,
		"knuckle": p_prox,
	}


## Chord/chain finger curl ratio (PICO emulator hand tracking style).
## 0.0 = extended (chord == bone chain length), approaching 1.0 when folded.
## Uses only segment lengths, so it is invariant to hand size and stable
## under tracker self-occlusion of intermediate phalanges.
static func compute_chord_chain_ratio(points: Array[Vector3]) -> float:
	if points.size() < 2:
		return 0.0
	for p in points:
		if not p.is_finite():
			return 0.0
	var chain_length: float = 0.0
	for i in range(points.size() - 1):
		chain_length += points[i].distance_to(points[i + 1])
	if chain_length < 1e-5:
		return 0.0
	var chord: float = points[0].distance_to(points[points.size() - 1])
	return clampf(1.0 - chord / chain_length, 0.0, 1.0)


## Blends angular curl and chord/chain ratio into a single 0..1 metric.
static func blend_hybrid_curl(angle_curl: float, chord_ratio: float, angle_weight: float = 0.65) -> float:
	var a: float = angle_curl if is_finite(angle_curl) else 0.0
	var c: float = chord_ratio if is_finite(chord_ratio) else 0.0
	var w: float = angle_weight if is_finite(angle_weight) else 0.65
	w = clampf(w, 0.0, 1.0)
	return clampf(lerpf(clampf(c, 0.0, 1.0), clampf(a, 0.0, 1.0), w), 0.0, 1.0)


## Hybrid angle + chord/chain curl for one finger (0..1).
static func compute_hybrid_finger_curl(joints: Array[Vector3], proximal: int, intermediate: int, distal: int, tip: int, metacarpal: int = -1) -> float:
	if joints.size() < JOINT_COUNT:
		return 0.0
	var angle_value: float = compute_finger_curl(joints, proximal, intermediate, distal, tip, metacarpal)
	var points: Array[Vector3] = []
	if metacarpal >= 0:
		points = [joints[metacarpal], joints[proximal], joints[intermediate], joints[distal], joints[tip]]
	else:
		points = [joints[proximal], joints[intermediate], joints[distal], joints[tip]]
	return blend_hybrid_curl(angle_value, compute_chord_chain_ratio(points), 0.65)


## Hybrid angle + chord/chain curl for the thumb (0..1).
static func compute_hybrid_thumb_curl(joints: Array[Vector3]) -> float:
	if joints.size() < JOINT_COUNT:
		return 0.0
	var angle_value: float = compute_thumb_curl(joints)
	var points: Array[Vector3] = [
		joints[XRHandTracker.HAND_JOINT_THUMB_METACARPAL],
		joints[XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL],
		joints[XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL],
		joints[XRHandTracker.HAND_JOINT_THUMB_TIP],
	]
	return blend_hybrid_curl(angle_value, compute_chord_chain_ratio(points), 0.70)


## Per-finger hybrid curls (index/middle/ring/pinky/thumb) in 0..1.
static func compute_finger_curls_hybrid(joints: Array[Vector3]) -> Dictionary:
	return {
		"index": compute_hybrid_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
			XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL
		),
		"middle": compute_hybrid_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP,
			XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL
		),
		"ring": compute_hybrid_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_RING_FINGER_TIP,
			XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL
		),
		"pinky": compute_hybrid_finger_curl(
			joints,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP,
			XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL
		),
		"thumb": compute_hybrid_thumb_curl(joints),
	}


## Stable bone basis using the palm normal and knuckle lateral axis as roll
## references (avoids the 90-degree flips of a fixed world reference when a
## finger bone points along +/-X or +/-Y). Columns: X lateral, Y bone, Z roll.
static func stable_bone_basis(a: Vector3, b: Vector3, palm_normal: Vector3, lateral_hint: Vector3, prev_z: Vector3 = Vector3.ZERO) -> Basis:
	var delta: Vector3 = b - a
	if not delta.is_finite() or delta.length_squared() < 1e-10:
		return Basis.IDENTITY
	var y: Vector3 = delta.normalized()
	var z: Vector3 = Vector3.ZERO
	if palm_normal.is_finite() and palm_normal.length_squared() > 1e-8:
		var n: Vector3 = palm_normal.normalized()
		var n_proj: Vector3 = n - y * n.dot(y)
		if n_proj.length_squared() > 0.0025:
			z = n_proj.normalized()
	if z == Vector3.ZERO and prev_z.is_finite() and prev_z.length_squared() > 1e-8:
		# Prefer the previous roll reference near singularities so the frame
		# rotates continuously instead of snapping to a different fallback.
		var p_proj: Vector3 = prev_z - y * prev_z.dot(y)
		if p_proj.length_squared() > 0.0025:
			z = p_proj.normalized()
	if z == Vector3.ZERO and lateral_hint.is_finite() and lateral_hint.length_squared() > 1e-8:
		var l_proj: Vector3 = lateral_hint - y * lateral_hint.dot(y)
		if l_proj.length_squared() > 0.0025:
			z = l_proj.normalized()
	if z == Vector3.ZERO:
		var axis: Vector3 = Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
		var fallback: Vector3 = y.cross(axis)
		if fallback.length_squared() < 1e-8:
			fallback = y.cross(Vector3.UP)
		z = fallback.normalized()
	var x: Vector3 = y.cross(z)
	if x.length_squared() < 1e-8:
		return Basis.IDENTITY
	x = x.normalized()
	z = x.cross(y).normalized()
	return Basis(x, y, z)

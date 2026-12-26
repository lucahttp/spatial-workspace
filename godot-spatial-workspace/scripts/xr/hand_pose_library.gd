class_name XRHandPoseLibrary
extends Resource
## Authorable library of static hand pose templates (see XRHandPoseTemplate).
##
## Templates are matched against live 26-joint hand data with a weighted
## palm-normalized difference plus hysteresis on the incumbent pose.

const DEFAULT_LIBRARY_PATH: String = "res://gestures/default_hand_poses.json"
const LIBRARY_VERSION: int = 1
const MATCH_CONFIDENCE_MIN: float = 0.55
const DIFFERENCE_NORMALIZATION: float = 0.5
const WEIGHT_TIPS: float = 0.55
const WEIGHT_JOINTS: float = 0.30
const WEIGHT_CURLS: float = 0.15

@export var templates: Array[XRHandPoseTemplate] = []

# Mirrored copies cached by template instance id to avoid allocating Resources
# every frame when matching left-hand joints against right-handed templates.
var _mirror_cache: Dictionary = {}
var _mirror_cache_count: int = -1

## Scratch buffers reused across match_pose() calls so the live-joint probe no
## longer allocates a new XRHandPoseTemplate (+ PackedArrays) every frame. The
## probe's palm-normalized joint positions, tip offsets and finger curls are
## written directly into these reused arrays, then compared against each
## template's stored features with the exact same math/weights as
## XRHandPoseTemplate.capture_from_joints() + compute_difference().
var _probe_joint_positions: PackedVector3Array = PackedVector3Array()
var _probe_tip_offsets: PackedVector3Array = PackedVector3Array()
var _probe_finger_curls: PackedFloat32Array = PackedFloat32Array()


## Adds a template, replacing any existing one with the same name.
## Returns false when the template is null or unnamed.
func add_template(template: XRHandPoseTemplate) -> bool:
	if template == null:
		return false
	if template.template_name.strip_edges().is_empty():
		return false
	_mirror_cache.clear()
	_mirror_cache_count = -1
	for i in range(templates.size()):
		if templates[i] != null and templates[i].template_name == template.template_name:
			templates[i] = template
			return true
	templates.append(template)
	return true


func get_template(template_name: String) -> XRHandPoseTemplate:
	for i in range(templates.size()):
		if templates[i] != null and templates[i].template_name == template_name:
			return templates[i]
	return null


func list_names() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	for i in range(templates.size()):
		if templates[i] != null and not templates[i].template_name.is_empty():
			names.append(templates[i].template_name)
	return names


func to_dict() -> Dictionary:
	var list: Array = []
	for i in range(templates.size()):
		if templates[i] == null:
			continue
		list.append(templates[i].to_dict())
	return {"version": LIBRARY_VERSION, "templates": list}


func save_to_file(path: String) -> Error:
	if path.is_empty():
		return ERR_INVALID_PARAMETER
	var dir_path: String = path.get_base_dir()
	if not dir_path.is_empty():
		var abs_dir: String = ProjectSettings.globalize_path(dir_path)
		if not DirAccess.dir_exists_absolute(abs_dir):
			var mk_err: Error = DirAccess.make_dir_recursive_absolute(abs_dir)
			if mk_err != OK:
				return mk_err
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(to_dict(), "\t"))
	file.close()
	return OK


## Loads {"version":1,"templates":[...]}. The library is only replaced on
## success; malformed entries are skipped instead of aborting the load.
func load_from_file(path: String) -> Error:
	if path.is_empty():
		return ERR_INVALID_PARAMETER
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return ERR_PARSE_ERROR
	var data: Dictionary = parsed
	var version_var: Variant = data.get("version", null)
	if not (version_var is int or version_var is float):
		return ERR_INVALID_DATA
	var version_num: float = float(version_var)
	if not is_finite(version_num) or version_num != float(LIBRARY_VERSION):
		return ERR_INVALID_DATA
	var list_var: Variant = data.get("templates", null)
	if not (list_var is Array):
		return ERR_INVALID_DATA
	var list: Array = list_var

	var loaded: Array[XRHandPoseTemplate] = []
	for i in range(list.size()):
		var item: Variant = list[i]
		if not (item is Dictionary):
			continue
		var template: XRHandPoseTemplate = XRHandPoseTemplate.from_dict(item)
		if template == null:
			continue
		var replaced: bool = false
		for j in range(loaded.size()):
			if loaded[j].template_name == template.template_name:
				loaded[j] = template
				replaced = true
				break
		if not replaced:
			loaded.append(template)
	templates = loaded
	_mirror_cache.clear()
	_mirror_cache_count = -1
	return OK


static func _mean_distance(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var count: int = mini(a.size(), b.size())
	if count <= 0:
		return 1.0
	var total: float = 0.0
	for i in range(count):
		total += a[i].distance_to(b[i])
	return total / float(count)


static func _mean_abs(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var count: int = mini(a.size(), b.size())
	if count <= 0:
		return 1.0
	var total: float = 0.0
	for i in range(count):
		total += absf(a[i] - b[i])
	return total / float(count)


## Fills out_positions/out_tips/out_curls with the same palm-normalized
## features that XRHandPoseTemplate.capture_from_joints() would compute, into
## reused scratch arrays so no new Resource or PackedArray is allocated.
## Returns false when the joints are unusable (fewer than 26 entries or any
## non-finite coordinate). Mirrors capture_from_joints() exactly: palm span,
## palm basis (handedness-aware), inverse-basis normalization and the
## metacarpal-aware / thumb curl formulas.
static func capture_features_into(
	joints: Array[Vector3],
	is_right: bool,
	out_positions: PackedVector3Array,
	out_tips: PackedVector3Array,
	out_curls: PackedFloat32Array
) -> bool:
	if joints.size() < XRHandPoseTemplate.JOINT_COUNT:
		return false
	for i in range(XRHandPoseTemplate.JOINT_COUNT):
		if not joints[i].is_finite():
			return false

	var palm_span: float = XRHandPoseTemplate.compute_palm_span(joints)
	if palm_span <= 0.0:
		return false
	var basis: Basis = XRHandPoseTemplate.palm_basis(joints, is_right)
	var inv_basis: Basis = basis.transposed()
	var origin: Vector3 = joints[XRHandTracker.HAND_JOINT_PALM]

	out_positions.resize(XRHandPoseTemplate.JOINT_COUNT)
	for i in range(XRHandPoseTemplate.JOINT_COUNT):
		out_positions[i] = (inv_basis * (joints[i] - origin)) / palm_span

	out_tips.resize(XRHandPoseTemplate.TIP_COUNT)
	for i in range(XRHandPoseTemplate.TIP_COUNT):
		out_tips[i] = out_positions[XRHandPoseTemplate.TIP_JOINTS[i]]

	out_curls.resize(XRHandPoseTemplate.FINGER_COUNT)
	out_curls[0] = XRHandPoseTemplate._finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL
	)
	out_curls[1] = XRHandPoseTemplate._finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL
	)
	out_curls[2] = XRHandPoseTemplate._finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_TIP,
		XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL
	)
	out_curls[3] = XRHandPoseTemplate._finger_curl(
		joints,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL
	)
	out_curls[4] = XRHandPoseTemplate._thumb_curl(joints)
	return true


## Weighted palm-normalized difference between two complete templates.
static func compute_difference(a: XRHandPoseTemplate, b: XRHandPoseTemplate) -> float:
	if a == null or b == null or not a.is_complete() or not b.is_complete():
		return INF
	return (
		WEIGHT_TIPS * _mean_distance(a.tip_offsets, b.tip_offsets)
		+ WEIGHT_JOINTS * _mean_distance(a.joint_positions, b.joint_positions)
		+ WEIGHT_CURLS * _mean_abs(a.finger_curls, b.finger_curls)
	)


## Matches live joints against the library.
##
## Returns {"matched", "name", "confidence", "difference", "best_other"} where
## "best_other" is the runner-up template name ("" when there is none).
## A template is used when its handedness is "any" or matches the hand; when it
## does not, its mirrored() copy is used if mirror_allowed is set.
##
## The live-joint probe is computed into reused scratch buffers (see
## capture_features_into()) so match_pose() no longer allocates a new
## XRHandPoseTemplate + PackedArrays every frame. Results are identical to the
## previous capture_from_joints() + compute_difference() path.
func match_pose(joints: Array[Vector3], is_right: bool, incumbent: String = "", stabilizer: float = 0.015) -> Dictionary:
	var result: Dictionary = {
		"matched": false,
		"name": "",
		"confidence": 0.0,
		"difference": INF,
		"best_other": "",
	}

	var probe_ok: bool = capture_features_into(
		joints,
		is_right,
		_probe_joint_positions,
		_probe_tip_offsets,
		_probe_finger_curls
	)
	if not probe_ok:
		return result

	var hand: String = "right" if is_right else "left"
	var best_name: String = ""
	var best_diff: float = INF
	var second_name: String = ""
	var second_diff: float = INF
	var incumbent_diff: float = INF
	var incumbent_usable: bool = false
	if _mirror_cache_count != templates.size():
		_mirror_cache.clear()
		_mirror_cache_count = templates.size()

	for i in range(templates.size()):
		var template: XRHandPoseTemplate = templates[i]
		if template == null or not template.is_complete():
			continue
		var template_hand: String = template.handedness
		var cand_positions: PackedVector3Array
		var cand_tips: PackedVector3Array
		var cand_curls: PackedFloat32Array
		if template_hand == "any" or template_hand == hand:
			cand_positions = template.joint_positions
			cand_tips = template.tip_offsets
			cand_curls = template.finger_curls
		elif not template.mirror_allowed:
			continue
		else:
			var template_id: int = template.get_instance_id()
			var cached_mirror: XRHandPoseTemplate = _mirror_cache.get(template_id) as XRHandPoseTemplate
			if cached_mirror == null:
				cached_mirror = template.mirrored()
				_mirror_cache[template_id] = cached_mirror
			cand_positions = cached_mirror.joint_positions
			cand_tips = cached_mirror.tip_offsets
			cand_curls = cached_mirror.finger_curls

		var diff: float = (
			WEIGHT_TIPS * _mean_distance(_probe_tip_offsets, cand_tips)
			+ WEIGHT_JOINTS * _mean_distance(_probe_joint_positions, cand_positions)
			+ WEIGHT_CURLS * _mean_abs(_probe_finger_curls, cand_curls)
		)
		if not is_finite(diff):
			continue
		if template.template_name == incumbent:
			incumbent_diff = diff
			incumbent_usable = true
		if diff < best_diff:
			second_name = best_name
			second_diff = best_diff
			best_name = template.template_name
			best_diff = diff
		elif diff < second_diff:
			second_name = template.template_name
			second_diff = diff

	if best_name.is_empty():
		return result

	var chosen_name: String = best_name
	var chosen_diff: float = best_diff
	var other_name: String = second_name
	if incumbent_usable and incumbent != best_name and incumbent_diff - stabilizer < best_diff:
		chosen_name = incumbent
		chosen_diff = incumbent_diff
		other_name = best_name

	var confidence: float = clampf(1.0 - chosen_diff / DIFFERENCE_NORMALIZATION, 0.0, 1.0)
	result["matched"] = confidence >= MATCH_CONFIDENCE_MIN
	result["name"] = chosen_name
	result["confidence"] = confidence
	result["difference"] = chosen_diff
	result["best_other"] = other_name
	return result


# --- Synthetic default library -------------------------------------------------

## Right-hand finger bases (hand space: +Y towards fingers, +X index side,
## +Z palmar). Wrist -> middle proximal is exactly DEFAULT_PALM_SPAN.
static func _synthetic_bases() -> Dictionary:
	return {
		"index": Vector3(0.022, 0.040, 0.0),
		"middle": Vector3(0.000, 0.043, 0.0),
		"ring": Vector3(-0.020, 0.040, 0.0),
		"pinky": Vector3(-0.038, 0.034, 0.0),
	}


static func _synthetic_lengths() -> Dictionary:
	return {
		"index": Vector3(0.038, 0.024, 0.021),
		"middle": Vector3(0.041, 0.027, 0.022),
		"ring": Vector3(0.038, 0.025, 0.021),
		"pinky": Vector3(0.030, 0.019, 0.018),
	}


## Builds one finger chain: base joint plus three phalanx segments that bend
## towards +Z (palmar) by an amount proportional to curl.
static func _build_finger(joints: Array[Vector3], proximal: int, intermediate: int, distal: int, tip: int, base: Vector3, lengths: Vector3, curl: float, yaw: float) -> void:
	var b1: float = curl * 1.35
	var b2: float = curl * 1.55
	var b3: float = curl * 1.05
	var phis: Array[float] = [b1, b1 + b2, b1 + b2 + b3]
	var lens: Array[float] = [lengths.x, lengths.y, lengths.z]
	joints[proximal] = base
	var p: Vector3 = base
	for k in range(3):
		var phi: float = phis[k]
		var dir: Vector3 = Vector3(sin(yaw) * cos(phi), cos(yaw) * cos(phi), sin(phi))
		p = p + dir * lens[k]
		if k == 0:
			joints[intermediate] = p
		elif k == 1:
			joints[distal] = p
		else:
			joints[tip] = p


static func _synthetic_joints(spec: Dictionary) -> Array[Vector3]:
	var joints: Array[Vector3] = []
	joints.resize(XRHandPoseTemplate.JOINT_COUNT)
	joints[XRHandTracker.HAND_JOINT_PALM] = Vector3.ZERO
	joints[XRHandTracker.HAND_JOINT_WRIST] = Vector3(0.0, -0.045, 0.0)
	joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL] = Vector3(0.014, 0.012, 0.0)
	joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL] = Vector3(0.0, 0.014, 0.0)
	joints[XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL] = Vector3(-0.013, 0.012, 0.0)
	joints[XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL] = Vector3(-0.026, 0.006, 0.0)
	joints[XRHandTracker.HAND_JOINT_THUMB_METACARPAL] = Vector3(0.028, -0.018, 0.008)

	var curls: Array = spec.get("curl", [0.0, 0.0, 0.0, 0.0])
	var yaws: Array = spec.get("yaw", [0.0, 0.0, 0.0, 0.0])
	var bases: Dictionary = _synthetic_bases()
	var lengths: Dictionary = _synthetic_lengths()

	_build_finger(
		joints,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
		bases["index"], lengths["index"], float(curls[0]), float(yaws[0])
	)
	_build_finger(
		joints,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP,
		bases["middle"], lengths["middle"], float(curls[1]), float(yaws[1])
	)
	_build_finger(
		joints,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_TIP,
		bases["ring"], lengths["ring"], float(curls[2]), float(yaws[2])
	)
	_build_finger(
		joints,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP,
		bases["pinky"], lengths["pinky"], float(curls[3]), float(yaws[3])
	)

	# Thumb: metacarpal -> proximal uses "thumb_dir", then either explicit
	# directions or a target point the distal chain aims at.
	var thumb_dir: Vector3 = spec.get("thumb_dir", Vector3(0.72, 0.52, 0.30))
	var meta: Vector3 = joints[XRHandTracker.HAND_JOINT_THUMB_METACARPAL]
	var prox: Vector3 = meta + thumb_dir.normalized() * 0.036
	joints[XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL] = prox

	if spec.has("thumb_target"):
		var target: Vector3 = spec["thumb_target"]
		var aim: Vector3 = target - prox
		if aim.length_squared() < 1e-8:
			aim = Vector3(0.0, 1.0, 0.0)
		aim = aim.normalized()
		var distal: Vector3 = prox + aim * 0.030
		joints[XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL] = distal
		joints[XRHandTracker.HAND_JOINT_THUMB_TIP] = distal + aim * 0.027
	else:
		var dirs: Array = spec.get("thumb_dirs", [Vector3(0.72, 0.52, 0.30), Vector3(0.60, 0.70, 0.32), Vector3(0.48, 0.80, 0.30)])
		var d1: Vector3 = (dirs[1] as Vector3).normalized()
		var d2: Vector3 = (dirs[2] as Vector3).normalized()
		var distal2: Vector3 = prox + d1 * 0.030
		joints[XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL] = distal2
		joints[XRHandTracker.HAND_JOINT_THUMB_TIP] = distal2 + d2 * 0.027
	return joints


## Thumb targets are expressed relative to a joint index so they follow the
## finger geometry of each pose.
static func _thumb_target(joints: Array[Vector3], joint: int, offset: Vector3) -> Vector3:
	return joints[joint] + offset


## The eight default poses, as synthetic right-hand joint layouts.
static func _default_pose_specs() -> Array:
	var specs: Array = []

	var open_spec: Dictionary = {
		"name": "open_palm",
		"curl": [0.04, 0.04, 0.05, 0.06],
		"yaw": [0.10, 0.02, -0.07, -0.17],
		"thumb_dir": Vector3(0.72, 0.52, 0.30),
		"thumb_dirs": [Vector3(0.72, 0.52, 0.30), Vector3(0.60, 0.70, 0.32), Vector3(0.48, 0.80, 0.30)],
	}
	specs.append(open_spec)

	var fist_spec: Dictionary = {
		"name": "fist",
		"curl": [0.95, 0.95, 0.95, 0.95],
		"yaw": [0.02, 0.0, -0.02, -0.04],
		"thumb_dir": Vector3(0.45, 0.60, 0.65),
		"thumb_dirs": [Vector3(0.45, 0.60, 0.65), Vector3(-0.05, 0.50, 0.86), Vector3(-0.62, 0.30, 0.72)],
	}
	specs.append(fist_spec)

	var pinch_spec: Dictionary = {
		"name": "pinch",
		"curl": [0.50, 0.28, 0.32, 0.38],
		"yaw": [0.05, 0.0, -0.05, -0.12],
		"thumb_dir": Vector3(0.65, 0.45, 0.45),
		"thumb_target_joint": XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP,
		"thumb_target_offset": Vector3(0.003, -0.004, 0.006),
	}
	specs.append(pinch_spec)

	var point_spec: Dictionary = {
		"name": "point",
		"curl": [0.05, 0.92, 0.92, 0.92],
		"yaw": [0.03, 0.0, -0.02, -0.05],
		"thumb_dir": Vector3(0.40, 0.60, 0.60),
		"thumb_target_joint": XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
		"thumb_target_offset": Vector3(0.006, -0.004, 0.008),
	}
	specs.append(point_spec)

	var thumbs_up_spec: Dictionary = {
		"name": "thumbs_up",
		"curl": [0.93, 0.95, 0.95, 0.95],
		"yaw": [0.02, 0.0, -0.02, -0.04],
		"thumb_dir": Vector3(0.80, 0.50, 0.20),
		"thumb_dirs": [Vector3(0.80, 0.50, 0.20), Vector3(0.70, 0.70, 0.10), Vector3(0.60, 0.80, 0.05)],
	}
	specs.append(thumbs_up_spec)

	# Templates are palm-frame relative, so up/down cannot be separated by
	# orientation: thumbs_down only differs by a slightly adducted thumb.
	var thumbs_down_spec: Dictionary = {
		"name": "thumbs_down",
		"curl": [0.90, 0.93, 0.93, 0.93],
		"yaw": [0.02, 0.0, -0.02, -0.04],
		"thumb_dir": Vector3(0.72, 0.40, 0.42),
		"thumb_dirs": [Vector3(0.72, 0.40, 0.42), Vector3(0.52, 0.62, 0.45), Vector3(0.35, 0.72, 0.50)],
	}
	specs.append(thumbs_down_spec)

	var victory_spec: Dictionary = {
		"name": "victory",
		"curl": [0.05, 0.05, 0.92, 0.92],
		"yaw": [0.24, -0.10, -0.05, -0.10],
		"thumb_dir": Vector3(0.42, 0.58, 0.60),
		"thumb_target_joint": XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
		"thumb_target_offset": Vector3(0.008, -0.006, 0.006),
	}
	specs.append(victory_spec)

	var stop_spec: Dictionary = {
		"name": "stop",
		"curl": [0.10, 0.10, 0.10, 0.12],
		"yaw": [0.02, 0.0, -0.02, -0.05],
		"thumb_dir": Vector3(0.86, 0.40, 0.22),
		"thumb_dirs": [Vector3(0.86, 0.40, 0.22), Vector3(0.88, 0.45, 0.12), Vector3(0.85, 0.52, 0.08)],
	}
	specs.append(stop_spec)
	return specs


static func _synthetic_pose_joints(spec: Dictionary) -> Array[Vector3]:
	if spec.has("thumb_target_joint"):
		# Thumb targets depend on the finger chain, so resolve them in two
		# passes: build once with a provisional target, then rebuild.
		var first_pass: Array[Vector3] = _synthetic_joints(spec)
		var offset: Vector3 = spec.get("thumb_target_offset", Vector3.ZERO)
		var resolved: Dictionary = spec.duplicate()
		resolved["thumb_target"] = _thumb_target(first_pass, int(spec["thumb_target_joint"]), offset)
		return _synthetic_joints(resolved)
	return _synthetic_joints(spec)


## Library with the eight synthetic default poses (right hand, mirrorable).
static func make_default_library() -> XRHandPoseLibrary:
	var library := XRHandPoseLibrary.new()
	var specs: Array = _default_pose_specs()
	for i in range(specs.size()):
		var spec: Dictionary = specs[i]
		var joints: Array[Vector3] = _synthetic_pose_joints(spec)
		var template: XRHandPoseTemplate = XRHandPoseTemplate.capture_from_joints(
			joints, true, String(spec.get("name", "pose_%d" % i))
		)
		if template == null:
			continue
		library.add_template(template)
	return library

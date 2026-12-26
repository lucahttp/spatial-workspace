class_name XRHandVisuals
extends Node3D
## Renders articulated OpenXR hand joints, bone segments, and a pinch glow
## indicator for each hand. Attach under XROrigin3D so tracking space aligns.

const JOINT_COUNT := 26
const HAND_PATHS := ["/user/hand_tracker/left", "/user/hand_tracker/right"]
const GHOST_PENETRATION_THRESHOLD := 0.015
const PINCH_RING_TRIGGER_SCALE := 0.83
const MICROGESTURE_PULSE_SEC := 0.28
const BONE_PAIRS := [
	[XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_THUMB_METACARPAL],
	[XRHandTracker.HAND_JOINT_THUMB_METACARPAL, XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL],
	[XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL],
	[XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_THUMB_TIP],
	[XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL],
	[XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL],
	[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE],
	[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL],
	[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP],
	[XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL],
	[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL],
	[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE],
	[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL],
	[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP],
	[XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL],
	[XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL],
	[XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE],
	[XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL],
	[XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_RING_FINGER_TIP],
	[XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL],
	[XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL],
	[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE],
	[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL],
	[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP],
]

var _xr_manager: Node = null
var _meshes: Array[MultiMeshInstance3D] = []
var _joint_mats: Array[StandardMaterial3D] = []
var _bones: Array[MultiMeshInstance3D] = []
var _bone_mats: Array[StandardMaterial3D] = []
var _pinch_orbs: Array[MeshInstance3D] = []
var _pinch_mats: Array[StandardMaterial3D] = []
var _thumb_tips: Array[MeshInstance3D] = []
var _index_tips: Array[MeshInstance3D] = []
var _tip_mats: Array[StandardMaterial3D] = []
var _palm_rings: Array[MeshInstance3D] = []
var _palm_mats: Array[StandardMaterial3D] = []
var _poke_rings: Array[MeshInstance3D] = []
var _poke_mats: Array[StandardMaterial3D] = []
## Layered penetration cue: translucent ghost sphere at the un-clamped index
## tip when it overshoots a touched surface plane.
var _ghost_tip_spheres: Array[MeshInstance3D] = []
var _ghost_tip_mats: Array[StandardMaterial3D] = []
## Pinch-readiness progress ring at the thumb-index midpoint.
var _pinch_rings: Array[MeshInstance3D] = []
var _pinch_ring_mats: Array[StandardMaterial3D] = []
var _pulse_timers: Array[float] = []
var _pulse_kinds: Array[String] = []
## Depth-only hand proxies used for MR occlusion in passthrough.
var _depth_proxies: Array[MultiMeshInstance3D] = []
## Reusable joint buffers (two hands) and cached XR reference frame.
var _joint_pos_buf: Array = [[], []]
var _frame_world_scale: float = 1.0
var _frame_reference: Transform3D = Transform3D.IDENTITY


func _ready() -> void:
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	for i in HAND_PATHS.size():
		var buf: Array[Vector3] = []
		buf.resize(JOINT_COUNT)
		_joint_pos_buf[i] = buf
		var mmi := _make_hand_mesh()
		mmi.name = "HandJoints%d" % i
		add_child(mmi)
		_meshes.append(mmi)
		_joint_mats.append(mmi.material_override as StandardMaterial3D)

		var bmi := _make_bone_mesh()
		bmi.name = "HandBones%d" % i
		add_child(bmi)
		_bones.append(bmi)
		_bone_mats.append(bmi.material_override as StandardMaterial3D)

		var orb_data := _make_pinch_orb()
		var orb := orb_data["mesh"] as MeshInstance3D
		orb.name = "PinchOrb%d" % i
		add_child(orb)
		_pinch_orbs.append(orb)
		_pinch_mats.append(orb_data["mat"] as StandardMaterial3D)

		var tip_mat := StandardMaterial3D.new()
		tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tip_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		tip_mat.albedo_color = Color(0.95, 0.97, 1.0, 0.35)
		_tip_mats.append(tip_mat)

		var tip_sphere := SphereMesh.new()
		tip_sphere.radius = 0.0085
		tip_sphere.height = 0.017
		tip_sphere.radial_segments = 10
		tip_sphere.rings = 6

		var t_cap := MeshInstance3D.new()
		t_cap.name = "ThumbTipGlow%d" % i
		t_cap.mesh = tip_sphere
		t_cap.material_override = tip_mat
		t_cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t_cap.visible = false
		add_child(t_cap)
		_thumb_tips.append(t_cap)

		var i_cap := MeshInstance3D.new()
		i_cap.name = "IndexTipGlow%d" % i
		i_cap.mesh = tip_sphere
		i_cap.material_override = tip_mat
		i_cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		i_cap.visible = false
		add_child(i_cap)
		_index_tips.append(i_cap)

		var palm_data := _make_ring_mesh(0.032, 0.037, Color(0.88, 0.91, 0.96, 0.30))
		var p_ring := palm_data["mesh"] as MeshInstance3D
		p_ring.name = "PalmAuraRing%d" % i
		add_child(p_ring)
		_palm_rings.append(p_ring)
		_palm_mats.append(palm_data["mat"] as StandardMaterial3D)

		var poke_data := _make_ring_mesh(0.011, 0.014, Color(0.95, 0.97, 1.0, 0.55))
		var idx_ring := poke_data["mesh"] as MeshInstance3D
		idx_ring.name = "PokeRing%d" % i
		add_child(idx_ring)
		_poke_rings.append(idx_ring)
		_poke_mats.append(poke_data["mat"] as StandardMaterial3D)

		var ghost_data: Dictionary = _make_ghost_sphere()
		var ghost_sphere: MeshInstance3D = ghost_data["mesh"] as MeshInstance3D
		ghost_sphere.name = "GhostTipSphere%d" % i
		add_child(ghost_sphere)
		_ghost_tip_spheres.append(ghost_sphere)
		_ghost_tip_mats.append(ghost_data["mat"] as StandardMaterial3D)

		var pinch_ring_data := _make_ring_mesh(0.010, 0.013, Color(0.95, 0.97, 1.0, 0.30))
		var pinch_ring: MeshInstance3D = pinch_ring_data["mesh"] as MeshInstance3D
		pinch_ring.name = "PinchReadinessRing%d" % i
		add_child(pinch_ring)
		_pinch_rings.append(pinch_ring)
		_pinch_ring_mats.append(pinch_ring_data["mat"] as StandardMaterial3D)
		_pulse_timers.append(0.0)
		_pulse_kinds.append("")


func _make_hand_mesh() -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var sphere := SphereMesh.new()
	sphere.radius = 0.0075
	sphere.height = 0.015
	sphere.radial_segments = 8
	sphere.rings = 4
	mm.mesh = sphere
	mm.instance_count = JOINT_COUNT

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.86, 0.89, 0.94, 0.38)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


func _make_bone_mesh() -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0042
	cyl.bottom_radius = 0.0052
	cyl.height = 1.0
	cyl.radial_segments = 6
	mm.mesh = cyl
	mm.instance_count = BONE_PAIRS.size()

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.78, 0.82, 0.88, 0.22)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

	var bmi := MultiMeshInstance3D.new()
	bmi.multimesh = mm
	bmi.material_override = material
	bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return bmi


func _make_pinch_orb() -> Dictionary:
	var mi := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.010
	sphere.height = 0.020
	sphere.radial_segments = 10
	sphere.rings = 6
	mi.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.albedo_color = Color(0.95, 0.97, 1.0, 0.22)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return {"mesh": mi, "mat": mat}


func _make_ghost_sphere() -> Dictionary:
	var mi := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.011
	sphere.height = 0.022
	sphere.radial_segments = 12
	sphere.rings = 6
	mi.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.95, 0.97, 1.0, 0.14)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return {"mesh": mi, "mat": mat}


func _make_ring_mesh(inner_r: float, outer_r: float, color: Color) -> Dictionary:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = inner_r
	torus.outer_radius = outer_r
	torus.rings = 24
	torus.ring_segments = 8
	mi.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return {"mesh": mi, "mat": mat}


func _hide_hand_visuals(idx: int) -> void:
	_meshes[idx].visible = false
	_bones[idx].visible = false
	_pinch_orbs[idx].visible = false
	_thumb_tips[idx].visible = false
	_index_tips[idx].visible = false
	_palm_rings[idx].visible = false
	_poke_rings[idx].visible = false
	if idx < _ghost_tip_spheres.size() and _ghost_tip_spheres[idx] != null:
		_ghost_tip_spheres[idx].visible = false
	if idx < _pinch_rings.size() and _pinch_rings[idx] != null:
		_pinch_rings[idx].visible = false


## Briefly pulses the pinch-readiness ring to confirm a microgesture tap/swipe.
func trigger_microgesture_pulse(hand: int, kind: String) -> void:
	if hand < 0 or hand >= _pulse_timers.size():
		return
	_pulse_timers[hand] = MICROGESTURE_PULSE_SEC
	_pulse_kinds[hand] = kind


func _process(delta: float) -> void:
	if _xr_manager == null:
		_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	for i in HAND_PATHS.size():
		if i < _pulse_timers.size() and _pulse_timers[i] > 0.0:
			_pulse_timers[i] = maxf(0.0, _pulse_timers[i] - delta)
		_update_hand(i, HAND_PATHS[i])


func _update_hand(idx: int, tracker_path: String) -> void:
	if _xr_manager != null and _xr_manager.has_method("is_using_bare_hand") and not bool(_xr_manager.call("is_using_bare_hand", idx)):
		_hide_hand_visuals(idx)
		return

	var mmi := _meshes[idx]
	var bmi := _bones[idx]
	var orb := _pinch_orbs[idx]
	var mat := _pinch_mats[idx]
	var tracker := XRServer.get_tracker(tracker_path) as XRHandTracker
	var grace_active: bool = _xr_manager != null \
		and _xr_manager.has_method("is_hand_tracking_grace_active") \
		and bool(_xr_manager.call("is_hand_tracking_grace_active", idx))
	if tracker == null or not tracker.has_tracking_data:
		# Hold the last articulated pose during a 1-2 frame tracker dropout so
		# the hands never blink out mid-gesture.
		if grace_active:
			return
		_hide_hand_visuals(idx)
		return
	if _xr_manager != null and _xr_manager.has_method("_hand_tracker_has_valid_pose") and not bool(_xr_manager.call("_hand_tracker_has_valid_pose", idx)):
		if grace_active:
			return
		_hide_hand_visuals(idx)
		return
	var palm_flags: int = int(tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_PALM))
	var pos_mask: int = XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	if palm_flags != 0 and (palm_flags & pos_mask) == 0:
		if grace_active:
			return
		_hide_hand_visuals(idx)
		return
	# Cache the XR reference frame once per hand/frame instead of per joint.
	_frame_world_scale = float(XRServer.get_world_scale())
	_frame_reference = XRServer.get_reference_frame()
	var raw_palm_origin: Vector3 = _adjusted_joint_transform(tracker, XRHandTracker.HAND_JOINT_PALM).origin
	if not raw_palm_origin.is_finite() or raw_palm_origin.length_squared() <= 1e-6:
		_hide_hand_visuals(idx)
		return
	var mr_on := _xr_manager != null and _xr_manager.has_method("is_passthrough_enabled") and bool(_xr_manager.call("is_passthrough_enabled"))
	var skel_opacity: float = 1.0
	if _xr_manager != null and _xr_manager.has_method("get_hand_skeleton_opacity"):
		skel_opacity = float(_xr_manager.call("get_hand_skeleton_opacity"))
	# Touch limiting + panel proximity: mute the skeleton so it never paints
	# over the UI the hand is actually touching.
	var touch_limit: Dictionary = _read_touch_limit(idx)
	var touch_active: bool = bool(touch_limit.get("active", false))
	var aim_distance := _read_aim_distance(idx)
	var near_panel := touch_active or aim_distance < 0.55
	var alpha_scale := 1.0
	if near_panel:
		alpha_scale = 0.35
	if mr_on:
		alpha_scale = minf(alpha_scale, 0.5)
	if _xr_manager != null:
		if _xr_manager.has_method("is_hand_occluded_by_other") and bool(_xr_manager.call("is_hand_occluded_by_other", idx)):
			alpha_scale = minf(alpha_scale, 0.35)
		elif _xr_manager.has_method("is_hand_in_rest_zone") and bool(_xr_manager.call("is_hand_in_rest_zone", idx)):
			alpha_scale = minf(alpha_scale, 0.40)
	var alpha_mul: float = clampf(skel_opacity * alpha_scale, 0.0, 1.0)
	var show_skel := alpha_mul > 0.01
	if idx < _joint_mats.size() and _joint_mats[idx] != null:
		_joint_mats[idx].albedo_color = Color(0.90, 0.92, 0.96, clampf((0.24 if mr_on else 0.42) * alpha_mul, 0.0, 1.0))
	if idx < _bone_mats.size() and _bone_mats[idx] != null:
		_bone_mats[idx].albedo_color = Color(0.82, 0.86, 0.92, clampf((0.18 if mr_on else 0.28) * alpha_mul, 0.0, 1.0))
	mmi.visible = show_skel
	bmi.visible = show_skel

	var mm := mmi.multimesh
	var joint_pos: Array[Vector3] = _joint_pos_buf[idx] as Array[Vector3]
	var palm_xf := Transform3D.IDENTITY
	for joint in JOINT_COUNT:
		var xf := _adjusted_joint_transform(tracker, joint)
		mm.set_instance_transform(joint, xf)
		joint_pos[joint] = xf.origin
		if joint == XRHandTracker.HAND_JOINT_PALM:
			palm_xf = xf

	# Touch limiting: only clamp the visual fingertip when the real tip actually
	# penetrates the glass by more than 2 mm. Hovering near the panel must never
	# pull the hand marker onto the surface (that made the index tip look detached
	# from the real hand). The distal bone follows the clamped tip through
	# joint_pos, while pinch metrics keep using the real tip below.
	var index_tip_joint: int = XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP
	var real_index_tip: Vector3 = joint_pos[index_tip_joint]
	if touch_active:
		var contact_point: Vector3 = touch_limit.get("contact_point", Vector3.ZERO) as Vector3
		var contact_normal: Vector3 = touch_limit.get("contact_normal", Vector3.UP) as Vector3
		if contact_normal.length_squared() > 1e-6:
			var normal_n := contact_normal.normalized()
			var penetration: float = (contact_point - real_index_tip).dot(normal_n)
			if penetration > 0.002:
				var clamped_tip: Vector3 = contact_point + normal_n * 0.002
				var tip_xf: Transform3D = _adjusted_joint_transform(tracker, index_tip_joint)
				joint_pos[index_tip_joint] = clamped_tip
				mm.set_instance_transform(index_tip_joint, Transform3D(tip_xf.basis, clamped_tip))

	var bm := bmi.multimesh
	# Stable per-bone frames: use the palm normal + knuckle lateral axis as
	# roll references instead of a fixed world vector, so bones pointing along
	# +/-X or +/-Y never flip 90 degrees (PICO emulator retargeting insight).
	var hand_is_right: bool = idx == 1
	var palm_normal_world: Vector3 = XRHandGeometry.compute_palm_normal(joint_pos, hand_is_right)
	var lateral_hint: Vector3 = joint_pos[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL] - joint_pos[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL]
	if not lateral_hint.is_finite() or lateral_hint.length_squared() < 1e-8:
		lateral_hint = Vector3.RIGHT if hand_is_right else Vector3.LEFT
	var prev_bone_z: Vector3 = Vector3.ZERO
	for b_idx in BONE_PAIRS.size():
		var pair: Array = BONE_PAIRS[b_idx]
		var a: Vector3 = joint_pos[int(pair[0])]
		var b: Vector3 = joint_pos[int(pair[1])]
		var delta_v := b - a
		var length := delta_v.length()
		if length < 0.001:
			bm.set_instance_transform(b_idx, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), a))
			continue
		var basis := XRHandGeometry.stable_bone_basis(a, b, palm_normal_world, lateral_hint, prev_bone_z)
		if basis.determinant() == 0.0:
			basis = Basis.IDENTITY
		prev_bone_z = basis.z
		bm.set_instance_transform(b_idx, Transform3D(Basis(basis.x, basis.y * length, basis.z), (a + b) * 0.5))

	var thumb_tip: Vector3 = joint_pos[XRHandTracker.HAND_JOINT_THUMB_TIP]
	var index_tip: Vector3 = joint_pos[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP]
	var pinch_dist := thumb_tip.distance_to(real_index_tip)
	orb.position = (thumb_tip + real_index_tip) * 0.5
	var pinch_t := clampf((0.045 - pinch_dist) / 0.025, 0.0, 1.0)
	if _xr_manager != null:
		pinch_t = maxf(pinch_t, float(_xr_manager.call("get_hand_pinch_strength", idx)))

	var tip_color := Color(0.95, 0.97, 1.0, 0.28 + pinch_t * 0.34) if pinch_t < 0.72 else Color(1.0, 0.97, 0.93, 0.82)
	_tip_mats[idx].albedo_color = tip_color
	_thumb_tips[idx].position = thumb_tip
	_thumb_tips[idx].scale = Vector3.ONE * lerpf(0.85, 1.25, pinch_t)
	_thumb_tips[idx].visible = true
	_index_tips[idx].position = index_tip
	_index_tips[idx].scale = Vector3.ONE * lerpf(0.9, 1.3, pinch_t)
	_index_tips[idx].visible = not touch_active

	if pinch_t > 0.05 or pinch_dist < 0.070:
		orb.visible = true
		orb.scale = Vector3.ONE * lerpf(0.6, 1.35, pinch_t)
		mat.albedo_color = Color(0.95, 0.97, 1.0, lerpf(0.16, 0.62, pinch_t)) if pinch_t < 0.72 else Color(1.0, 0.97, 0.93, 0.82)
	else:
		orb.visible = false

	var palm_ring := _palm_rings[idx]
	var palm_mat := _palm_mats[idx]
	var pose_name: String = String(_xr_manager.call("get_hand_pose_name", idx)) if _xr_manager != null else "idle"
	if pose_name == "grip" or pose_name == "palm_up" or pose_name == "open_palm":
		palm_ring.visible = true
		palm_ring.transform = palm_xf
		if pose_name == "grip":
			palm_mat.albedo_color = Color(0.96, 0.98, 1.0, 0.50)
		elif pose_name == "palm_up":
			palm_mat.albedo_color = Color(1.0, 0.97, 0.93, 0.58)
		else:
			palm_mat.albedo_color = Color(0.88, 0.91, 0.96, 0.28)
	else:
		palm_ring.visible = false

	var poke_ring := _poke_rings[idx]
	var near_poke := _xr_manager != null and bool(_xr_manager.call("is_near_field_interaction", idx))
	if touch_active:
		poke_ring.visible = true
		poke_ring.transform = _surface_ring_transform(touch_limit)
		if idx < _poke_mats.size() and _poke_mats[idx] != null:
			_poke_mats[idx].albedo_color = Color(0.96, 0.98, 1.0, 0.62)
	elif near_poke:
		poke_ring.visible = true
		poke_ring.position = index_tip
		if idx < _poke_mats.size() and _poke_mats[idx] != null:
			_poke_mats[idx].albedo_color = Color(0.90, 0.94, 0.98, 0.48)
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			poke_ring.look_at(cam.global_position, Vector3.UP)
			poke_ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	else:
		poke_ring.visible = false

	# Layered penetration cue: reveal a soft ghost sphere at the real un-clamped
	# index tip only when it overshoots the touched surface plane significantly.
	var ghost_sphere := _ghost_tip_spheres[idx]
	var ghost_mat := _ghost_tip_mats[idx]
	var ghost_depth := 0.0
	if touch_active:
		var contact_point: Vector3 = touch_limit.get("contact_point", Vector3.ZERO) as Vector3
		var contact_normal: Vector3 = touch_limit.get("contact_normal", Vector3.UP) as Vector3
		if contact_normal.length_squared() > 1e-6:
			ghost_depth = (contact_point - real_index_tip).dot(contact_normal.normalized())
	if touch_active and ghost_depth > GHOST_PENETRATION_THRESHOLD:
		ghost_sphere.visible = true
		ghost_sphere.position = real_index_tip
		ghost_mat.albedo_color = Color(0.95, 0.97, 1.0, clampf(0.10 + (ghost_depth - GHOST_PENETRATION_THRESHOLD) * 4.0, 0.10, 0.26))
	else:
		ghost_sphere.visible = false

	# Pinch-readiness progress ring: sits at the thumb-index midpoint, shrinks
	# smoothly toward the trigger and brightens into soft pearl near pinch onset.
	var pinch_ring := _pinch_rings[idx]
	var pinch_ring_mat := _pinch_ring_mats[idx]
	var pulse_t: float = _pulse_timers[idx]
	var ring_hidden_pose: bool = pose_name == "grip" or pose_name == "fist"
	if ring_hidden_pose and pulse_t <= 0.0:
		pinch_ring.visible = false
	else:
		pinch_ring.visible = true
		pinch_ring.position = (thumb_tip + real_index_tip) * 0.5
		var cam_ring := get_viewport().get_camera_3d()
		if cam_ring != null and cam_ring.global_position.distance_squared_to(pinch_ring.global_position) > 1e-5:
			pinch_ring.look_at(cam_ring.global_position, Vector3.UP)
			pinch_ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		var ring_scale: float = lerpf(1.0, PINCH_RING_TRIGGER_SCALE, pinch_t)
		var ring_color := Color(0.94, 0.96, 1.0, 0.26) if pinch_t < 0.45 else Color(0.95, 0.97, 1.0, 0.30 + pinch_t * 0.30)
		if pinch_t >= 0.45:
			ring_color = Color(0.96, 0.98, 1.0, clampf(0.34 + (pinch_t - 0.45) * 0.45, 0.0, 0.76))
		if pinch_t >= 0.72:
			ring_color = Color(1.0, 0.97, 0.93, 0.78)
		if pulse_t > 0.0:
			var pulse_norm: float = clampf(pulse_t / MICROGESTURE_PULSE_SEC, 0.0, 1.0)
			ring_scale *= 1.0 + 0.26 * pulse_norm
			if _pulse_kinds[idx] == "swipe":
				ring_color = Color(1.0, 0.97, 0.93, 0.72)
			elif _pulse_kinds[idx] == "tap":
				ring_color = Color(0.98, 0.99, 1.0, 0.76)
			else:
				ring_color = Color(1.0, 0.97, 0.93, 0.66)
			ring_color.a = clampf(0.22 + pulse_norm * 0.55, 0.0, 0.82)
		pinch_ring.scale = Vector3.ONE * ring_scale
		pinch_ring_mat.albedo_color = ring_color


## Mirrors XRPose::get_adjusted_transform() for hand joints: applies the XR
## world scale and the XRServer recenter/reference frame before parenting the
## joint under XROrigin3D. Without this, XRServer.center_on_hmd() moved the
## camera and controllers but left the raw hand skeleton behind, so virtual
## hands drifted away from the real ones after any recenter.
func _adjusted_joint_transform(tracker: XRHandTracker, joint: int) -> Transform3D:
	var xf := tracker.get_hand_joint_transform(joint)
	if not _is_transform_finite(xf):
		xf = Transform3D.IDENTITY
	xf.origin *= _frame_world_scale
	return _frame_reference * xf


static func _is_transform_finite(xf: Transform3D) -> bool:
	return xf.origin.is_finite() and xf.basis.x.is_finite() and xf.basis.y.is_finite() and xf.basis.z.is_finite()


func _read_touch_limit(idx: int) -> Dictionary:
	if _xr_manager == null or not _xr_manager.has_method("get_hand_touch_limit"):
		return {}
	var result_var: Variant = _xr_manager.call("get_hand_touch_limit", idx)
	if result_var is Dictionary:
		var result: Dictionary = result_var
		return result
	return {}


func _read_aim_distance(idx: int) -> float:
	if _xr_manager == null or not _xr_manager.has_method("get_hand_aim_state"):
		return 99.0
	var state_var: Variant = _xr_manager.call("get_hand_aim_state", idx)
	if state_var is Dictionary:
		var state: Dictionary = state_var
		return float(state.get("distance_m", 99.0))
	return 99.0


## Contact point + 2 mm along the surface normal: the visual fingertip never
## sinks deeper than that into a touched panel.
func _touch_clamped_tip(touch_limit: Dictionary) -> Vector3:
	var point: Vector3 = touch_limit.get("contact_point", Vector3.ZERO) as Vector3
	var normal: Vector3 = touch_limit.get("contact_normal", Vector3.UP) as Vector3
	if normal.length_squared() < 1e-6:
		normal = Vector3.UP
	return point + normal.normalized() * 0.002


## Ring parked flat on the touched surface, oriented by the contact normal.
func _surface_ring_transform(touch_limit: Dictionary) -> Transform3D:
	var ring_pos := _touch_clamped_tip(touch_limit)
	var normal: Vector3 = touch_limit.get("contact_normal", Vector3.UP) as Vector3
	if normal.length_squared() < 1e-6:
		normal = Vector3.UP
	normal = normal.normalized()
	var ref := Vector3.RIGHT if absf(normal.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x_axis := normal.cross(ref).normalized()
	var z_axis := x_axis.cross(normal).normalized()
	return Transform3D(Basis(x_axis, normal, z_axis), ring_pos)


## Depth-proxy occlusion meshes are intentionally disabled in passthrough
## (they caused black silhouette artifacts on PICO 4 Ultra); stubs stay
## present for API contract compatibility.
func _make_hand_depth_proxy_mesh() -> MultiMeshInstance3D:
	return null


func _update_depth_proxy(_hand_idx: int, _joint_transforms: Array, _show: bool) -> void:
	pass

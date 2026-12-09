class_name XRHandVisuals
extends Node3D
## Renders articulated OpenXR hand joints, bone segments, and a pinch glow
## indicator for each hand. Attach under XROrigin3D so tracking space aligns.

const JOINT_COUNT := 26
const HAND_PATHS := ["/user/hand_tracker/left", "/user/hand_tracker/right"]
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


func _ready() -> void:
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	for i in HAND_PATHS.size():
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
		tip_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		tip_mat.albedo_color = Color(0.55, 0.95, 1.0, 0.55)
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

		var palm_data := _make_ring_mesh(0.032, 0.037, Color(0.65, 0.48, 1.0, 0.65))
		var p_ring := palm_data["mesh"] as MeshInstance3D
		p_ring.name = "PalmAuraRing%d" % i
		add_child(p_ring)
		_palm_rings.append(p_ring)
		_palm_mats.append(palm_data["mat"] as StandardMaterial3D)

		var poke_data := _make_ring_mesh(0.011, 0.014, Color(0.45, 0.95, 1.0, 0.85))
		var idx_ring := poke_data["mesh"] as MeshInstance3D
		idx_ring.name = "PokeRing%d" % i
		add_child(idx_ring)
		_poke_rings.append(idx_ring)
		_poke_mats.append(poke_data["mat"] as StandardMaterial3D)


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
	material.albedo_color = Color(0.35, 0.78, 1.0, 0.75)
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
	material.albedo_color = Color(0.28, 0.68, 0.96, 0.55)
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
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(0.4, 0.9, 1.0, 0.3)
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
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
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


func _process(_delta: float) -> void:
	if _xr_manager == null:
		_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	for i in HAND_PATHS.size():
		_update_hand(i, HAND_PATHS[i])


func _update_hand(idx: int, tracker_path: String) -> void:
	if _xr_manager != null and _xr_manager.has_method("is_physical_controller_active") and bool(_xr_manager.call("is_physical_controller_active", idx)):
		_hide_hand_visuals(idx)
		return

	var mmi := _meshes[idx]
	var bmi := _bones[idx]
	var orb := _pinch_orbs[idx]
	var mat := _pinch_mats[idx]
	var tracker := XRServer.get_tracker(tracker_path) as XRHandTracker
	if tracker == null or not tracker.has_tracking_data:
		_hide_hand_visuals(idx)
		return
	var mr_on := _xr_manager != null and _xr_manager.has_method("is_passthrough_enabled") and bool(_xr_manager.call("is_passthrough_enabled"))
	var skel_opacity: float = 1.0
	if _xr_manager != null and _xr_manager.has_method("get_hand_skeleton_opacity"):
		skel_opacity = float(_xr_manager.call("get_hand_skeleton_opacity"))
	var show_skel := skel_opacity > 0.01
	if idx < _joint_mats.size() and _joint_mats[idx] != null:
		_joint_mats[idx].albedo_color = Color(0.42, 0.86, 1.0, clampf((0.42 if mr_on else 0.78) * skel_opacity, 0.0, 1.0))
	if idx < _bone_mats.size() and _bone_mats[idx] != null:
		_bone_mats[idx].albedo_color = Color(0.32, 0.74, 0.98, clampf((0.30 if mr_on else 0.58) * skel_opacity, 0.0, 1.0))
	mmi.visible = show_skel
	bmi.visible = show_skel

	var mm := mmi.multimesh
	var joint_pos: Array[Vector3] = []
	joint_pos.resize(JOINT_COUNT)
	var palm_xf := Transform3D.IDENTITY
	for joint in JOINT_COUNT:
		var xf := tracker.get_hand_joint_transform(joint)
		mm.set_instance_transform(joint, xf)
		joint_pos[joint] = xf.origin
		if joint == XRHandTracker.HAND_JOINT_PALM:
			palm_xf = xf

	var bm := bmi.multimesh
	for b_idx in BONE_PAIRS.size():
		var pair: Array = BONE_PAIRS[b_idx]
		var a: Vector3 = joint_pos[int(pair[0])]
		var b: Vector3 = joint_pos[int(pair[1])]
		var delta_v := b - a
		var length := delta_v.length()
		if length < 0.001:
			bm.set_instance_transform(b_idx, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), a))
			continue
		var y_axis := delta_v / length
		var ref := Vector3.RIGHT if absf(y_axis.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
		var x_axis := y_axis.cross(ref).normalized()
		var z_axis := x_axis.cross(y_axis).normalized()
		var basis := Basis(x_axis, y_axis * length, z_axis)
		bm.set_instance_transform(b_idx, Transform3D(basis, (a + b) * 0.5))

	var thumb_tip: Vector3 = joint_pos[XRHandTracker.HAND_JOINT_THUMB_TIP]
	var index_tip: Vector3 = joint_pos[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP]
	var pinch_dist := thumb_tip.distance_to(index_tip)
	orb.position = (thumb_tip + index_tip) * 0.5
	var pinch_t := clampf((0.045 - pinch_dist) / 0.025, 0.0, 1.0)
	if _xr_manager != null:
		pinch_t = maxf(pinch_t, float(_xr_manager.call("get_hand_pinch_strength", idx)))

	var tip_color := Color(0.45, 0.92, 1.0, 0.45 + pinch_t * 0.45) if pinch_t < 0.72 else Color(0.32, 1.0, 0.65, 0.95)
	_tip_mats[idx].albedo_color = tip_color
	_thumb_tips[idx].position = thumb_tip
	_thumb_tips[idx].scale = Vector3.ONE * lerpf(0.85, 1.25, pinch_t)
	_thumb_tips[idx].visible = true
	_index_tips[idx].position = index_tip
	_index_tips[idx].scale = Vector3.ONE * lerpf(0.9, 1.3, pinch_t)
	_index_tips[idx].visible = true

	if pinch_t > 0.05 or pinch_dist < 0.070:
		orb.visible = true
		orb.scale = Vector3.ONE * lerpf(0.6, 1.35, pinch_t)
		mat.albedo_color = Color(0.25, 0.95, 1.0, lerpf(0.25, 0.95, pinch_t)) if pinch_t < 0.72 else Color(0.3, 1.0, 0.6, 0.95)
	else:
		orb.visible = false

	var palm_ring := _palm_rings[idx]
	var palm_mat := _palm_mats[idx]
	var pose_name: String = String(_xr_manager.call("get_hand_pose_name", idx)) if _xr_manager != null else "idle"
	if pose_name == "grip" or pose_name == "palm_up" or pose_name == "open_palm":
		palm_ring.visible = true
		palm_ring.transform = palm_xf
		if pose_name == "grip":
			palm_mat.albedo_color = Color(1.0, 0.72, 0.25, 0.75)
		elif pose_name == "palm_up":
			palm_mat.albedo_color = Color(0.75, 0.55, 1.0, 0.85)
		else:
			palm_mat.albedo_color = Color(0.35, 0.85, 1.0, 0.45)
	else:
		palm_ring.visible = false

	var poke_ring := _poke_rings[idx]
	var near_poke := _xr_manager != null and bool(_xr_manager.call("is_near_field_interaction", idx))
	if near_poke:
		poke_ring.visible = true
		poke_ring.position = index_tip
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			poke_ring.look_at(cam.global_position, Vector3.UP)
			poke_ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	else:
		poke_ring.visible = false

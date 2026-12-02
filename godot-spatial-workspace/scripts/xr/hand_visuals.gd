class_name XRHandVisuals
extends Node3D
## Renders the tracked OpenXR hand joints as small spheres for each hand.
## Attach under XROrigin3D so the joint transforms (tracking space) line up.
## Only visible while the runtime reports tracking data for that hand.

const JOINT_COUNT := 26
const HAND_PATHS := ["/user/hand_tracker/left", "/user/hand_tracker/right"]

var _meshes: Array[MultiMeshInstance3D] = []


func _ready() -> void:
	for i in HAND_PATHS.size():
		var mmi := _make_hand_mesh()
		mmi.name = "Hand%d" % i
		add_child(mmi)
		_meshes.append(mmi)


func _make_hand_mesh() -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var sphere := SphereMesh.new()
	sphere.radius = 0.012
	sphere.height = 0.024
	sphere.radial_segments = 8
	sphere.rings = 4
	mm.mesh = sphere
	mm.instance_count = JOINT_COUNT

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.35, 0.75, 1.0)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


func _process(_delta: float) -> void:
	for i in HAND_PATHS.size():
		_update_hand(_meshes[i], HAND_PATHS[i])


func _update_hand(mmi: MultiMeshInstance3D, tracker_path: String) -> void:
	var tracker := XRServer.get_tracker(tracker_path) as XRHandTracker
	if tracker == null or not tracker.has_tracking_data:
		mmi.visible = false
		return
	mmi.visible = true
	var mm := mmi.multimesh
	for joint in JOINT_COUNT:
		mm.set_instance_transform(joint, tracker.get_hand_joint_transform(joint))

class_name SpatialEnvironment
extends Node3D
## Turns OpenXR plane trackers (floor, walls, ceiling, tables) into scene
## meshes and colliders so the workspace can occlude virtual objects behind
## real surfaces and place content on the room.
##
## Relies on the built-in plane detection from the OpenXR spatial entities
## extension. Attach this node under XROrigin3D.

var _planes: Dictionary = {}


func _ready() -> void:
	XRServer.tracker_added.connect(_on_tracker_added)
	XRServer.tracker_removed.connect(_on_tracker_removed)
	for tracker_name in XRServer.get_trackers(XRServer.TRACKER_ANCHOR):
		_add_plane(tracker_name)


func _exit_tree() -> void:
	if XRServer.tracker_added.is_connected(_on_tracker_added):
		XRServer.tracker_added.disconnect(_on_tracker_added)
	if XRServer.tracker_removed.is_connected(_on_tracker_removed):
		XRServer.tracker_removed.disconnect(_on_tracker_removed)


func _on_tracker_added(tracker_name: StringName, type: int) -> void:
	if type == XRServer.TRACKER_ANCHOR:
		_add_plane(tracker_name)


func _on_tracker_removed(tracker_name: StringName, type: int) -> void:
	if type != XRServer.TRACKER_ANCHOR or not _planes.has(tracker_name):
		return
	var entry: Dictionary = _planes[tracker_name]
	var anchor: Node3D = entry["anchor"]
	if is_instance_valid(anchor):
		anchor.queue_free()
	_planes.erase(tracker_name)


func _add_plane(tracker_name: StringName) -> void:
	if _planes.has(tracker_name):
		return
	var tracker: Variant = XRServer.get_tracker(tracker_name)
	if tracker == null or tracker.get_class() != "OpenXRPlaneTracker":
		return

	var anchor := XRAnchor3D.new()
	anchor.name = "Plane_" + String(tracker_name).replace("/", "_")
	anchor.tracker = tracker_name
	anchor.pose = "default"

	var body := StaticBody3D.new()
	var mesh_instance := MeshInstance3D.new()
	var collision := CollisionShape3D.new()
	body.add_child(mesh_instance)
	body.add_child(collision)
	anchor.add_child(body)
	add_child(anchor)

	var material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = "shader_type spatial;\nrender_mode unshaded, shadow_to_opacity;\nvoid fragment() { ALBEDO = vec3(0.0); }\n"
	material.shader = shader
	mesh_instance.material_override = material

	_planes[tracker_name] = {
		"anchor": anchor,
		"body": body,
		"mesh": mesh_instance,
		"collision": collision,
	}

	if tracker.has_signal("mesh_changed"):
		tracker.mesh_changed.connect(_update_plane.bind(tracker_name))
	_update_plane(tracker_name)


func _update_plane(tracker_name: StringName) -> void:
	if not _planes.has(tracker_name):
		return
	var tracker: Variant = XRServer.get_tracker(tracker_name)
	if tracker == null:
		return
	var entry: Dictionary = _planes[tracker_name]
	var body: StaticBody3D = entry["body"]
	var mesh_instance: MeshInstance3D = entry["mesh"]
	var collision: CollisionShape3D = entry["collision"]

	if tracker.has_method("get_mesh_offset"):
		body.transform = tracker.get_mesh_offset()
	if tracker.has_method("get_mesh"):
		mesh_instance.mesh = tracker.get_mesh()
	if tracker.has_method("get_shape"):
		collision.shape = tracker.get_shape()

class_name SpatialEnvironment
extends Node3D
## Turns OpenXR plane trackers (floor, walls, ceiling, tables) and live PICO
## Spatial Mesh (`XR_BD_spatial_mesh`) into scene meshes and colliders so the
## workspace can occlude virtual objects behind real surfaces and interact with
## room geometry.
##
## Attach this node under XROrigin3D.

const PicoSpatialMeshManagerScript := preload("res://scripts/xr/pico_spatial_mesh_manager.gd")

@export var prefer_pico_spatial_mesh := true

var _planes: Dictionary = {}
var _pico_mesh_manager: Node3D = null


func _ready() -> void:
	_setup_pico_mesh_manager()
	XRServer.tracker_added.connect(_on_tracker_added)
	XRServer.tracker_removed.connect(_on_tracker_removed)
	for tracker_name in XRServer.get_trackers(XRServer.TRACKER_ANCHOR):
		_add_plane(tracker_name)


func _setup_pico_mesh_manager() -> void:
	if has_node("PicoSpatialMeshManager"):
		_pico_mesh_manager = get_node("PicoSpatialMeshManager") as Node3D
		return
	var mgr := PicoSpatialMeshManagerScript.new()
	mgr.name = "PicoSpatialMeshManager"
	mgr.first_mesh_received.connect(_on_pico_first_mesh_received)
	add_child(mgr)
	_pico_mesh_manager = mgr


func get_pico_mesh_manager() -> Node3D:
	return _pico_mesh_manager


func _on_pico_first_mesh_received() -> void:
	if prefer_pico_spatial_mesh:
		# Live 3D mesh now owns occlusion & collision on PICO; hide coarse planes to avoid Z-fighting.
		for tracker_name in _planes.keys():
			var entry: Dictionary = _planes[tracker_name]
			var anchor: Node3D = entry["anchor"]
			if is_instance_valid(anchor):
				anchor.visible = false
			var collision: CollisionShape3D = entry["collision"]
			if is_instance_valid(collision):
				collision.disabled = true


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
	shader.code = "shader_type spatial;\nrender_mode unshaded, depth_draw_always, shadow_to_opacity;\nvoid fragment() { ALBEDO = vec3(0.0); }\n"
	material.shader = shader
	material.render_priority = -10
	mesh_instance.material_override = material

	if prefer_pico_spatial_mesh and _pico_mesh_manager != null and bool(_pico_mesh_manager.call("has_mesh_blocks")):
		anchor.visible = false
		collision.disabled = true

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

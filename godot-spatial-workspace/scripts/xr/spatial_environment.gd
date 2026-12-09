class_name SpatialEnvironment
extends Node3D
## Turns OpenXR plane trackers (floor, walls, ceiling, tables) and live PICO
## Spatial Mesh (`XR_BD_spatial_mesh`) into scene meshes and colliders so the
## workspace can occlude virtual objects behind real surfaces and interact with
## room geometry.
##
## Attach this node under XROrigin3D.
##
## In offline demo mode the same pipeline runs without any PICO extension:
## a procedural semantic room, a simulated calibrated camera, simulated depth
## and YOLO tensors, and simulated SpatialLM / NVIDIA NIM answers.

const PicoSpatialMeshManagerScript := preload("res://scripts/xr/pico_spatial_mesh_manager.gd")
const PicoOnDeviceAiManagerScript := preload("res://scripts/xr/pico_ondevice_ai_manager.gd")
const RoomLayoutBuilderScript := preload("res://scripts/spatial_ai/room_layout_builder.gd")
const CloudSpatialApiClientScript := preload("res://scripts/spatial_ai/cloud_spatial_api_client.gd")
const RoomMeshExporterScript := preload("res://scripts/spatial_ai/room_mesh_exporter.gd")

signal demo_mode_changed(enabled: bool)
signal demo_pipeline_changed(active: bool)
signal demo_room_refined(layout: Dictionary)
signal demo_nim_analysis_ready(text: String)

@export var prefer_pico_spatial_mesh := true
## Starts the offline demo pipeline as soon as the environment is ready.
@export var demo_mode := false
## Simulated camera resolution used by the demo pipeline.
@export var demo_camera_width := 128
@export var demo_camera_height := 96
@export var demo_camera_fps := 4

var _planes: Dictionary = {}
var _pico_mesh_manager: Node3D = null
var _ondevice_ai_manager: Node3D = null
var _room_layout_builder: Node3D = null
var _cloud_api_client: Node = null
var _demo_mode: bool = false
var _demo_pipeline_active: bool = false
var _demo_layout_active: bool = false


func _ready() -> void:
	add_to_group("spatial_environment")
	_setup_pico_mesh_manager()
	_setup_spatial_ai_stack()
	XRServer.tracker_added.connect(_on_tracker_added)
	XRServer.tracker_removed.connect(_on_tracker_removed)
	for tracker_name in XRServer.get_trackers(XRServer.TRACKER_ANCHOR):
		_add_plane(tracker_name)
	if demo_mode:
		enable_demo_mode(true)


func _setup_pico_mesh_manager() -> void:
	if has_node("PicoSpatialMeshManager"):
		_pico_mesh_manager = get_node("PicoSpatialMeshManager") as Node3D
		return
	var mgr := PicoSpatialMeshManagerScript.new()
	mgr.name = "PicoSpatialMeshManager"
	mgr.first_mesh_received.connect(_on_pico_first_mesh_received)
	add_child(mgr)
	_pico_mesh_manager = mgr


func _setup_spatial_ai_stack() -> void:
	if not has_node("RoomLayoutBuilder"):
		var builder := RoomLayoutBuilderScript.new()
		builder.name = "RoomLayoutBuilder"
		add_child(builder)
		_room_layout_builder = builder
	else:
		_room_layout_builder = get_node("RoomLayoutBuilder") as Node3D

	if not has_node("PicoOnDeviceAiManager"):
		var ondev := PicoOnDeviceAiManagerScript.new()
		ondev.name = "PicoOnDeviceAiManager"
		add_child(ondev)
		_ondevice_ai_manager = ondev
	else:
		_ondevice_ai_manager = get_node("PicoOnDeviceAiManager") as Node3D

	if not has_node("CloudSpatialApiClient"):
		var cloud := CloudSpatialApiClientScript.new()
		cloud.name = "CloudSpatialApiClient"
		add_child(cloud)
		_cloud_api_client = cloud
	else:
		_cloud_api_client = get_node("CloudSpatialApiClient")

	if _cloud_api_client != null and not _cloud_api_client.is_connected("room_layout_received", _on_cloud_room_layout_received):
		_cloud_api_client.connect("room_layout_received", _on_cloud_room_layout_received)
	if _cloud_api_client != null and not _cloud_api_client.is_connected("vlm_analysis_received", _on_cloud_vlm_analysis_received):
		_cloud_api_client.connect("vlm_analysis_received", _on_cloud_vlm_analysis_received)


func get_pico_mesh_manager() -> Node3D:
	return _pico_mesh_manager


func get_ondevice_ai_manager() -> Node3D:
	return _ondevice_ai_manager


func get_room_layout_builder() -> Node3D:
	return _room_layout_builder


func get_cloud_ai_client() -> Node:
	return _cloud_api_client


# --- Offline demo mode ------------------------------------------------------
## True while the environment serves the procedural demo room.
func is_demo_mode() -> bool:
	return _demo_mode


## Alias kept for callers that use the `set_*` naming convention.
func set_demo_mode(enabled: bool) -> void:
	enable_demo_mode(enabled)


## Switches the whole spatial stack between the live PICO pipeline and the
## offline demo pipeline. The demo pipeline feeds the very same consumers:
## scene mesh, camera frames, NPU tensors and cloud answers.
func enable_demo_mode(enabled: bool) -> void:
	if _demo_mode == enabled:
		return
	_demo_mode = enabled
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("set_demo_mode"):
		_pico_mesh_manager.call("set_demo_mode", enabled)
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("set_demo_mode"):
		_ondevice_ai_manager.call("set_demo_mode", enabled)
	if _cloud_api_client != null and _cloud_api_client.has_method("set_demo_mode"):
		_cloud_api_client.call("set_demo_mode", enabled)
	demo_mode_changed.emit(enabled)
	if enabled:
		start_demo_pipeline()
	else:
		stop_demo_pipeline()


## Starts the simulated camera, the simulated NPU and the demo room mesh.
func start_demo_pipeline() -> bool:
	if not _demo_mode:
		enable_demo_mode(true)
		if not _demo_mode:
			return false
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("start_demo_mesh"):
		if not (_pico_mesh_manager.has_method("has_mesh_blocks") and bool(_pico_mesh_manager.call("has_mesh_blocks"))):
			_pico_mesh_manager.call("start_demo_mesh")
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("start_camera_stream"):
		_ondevice_ai_manager.call("start_camera_stream", 2, demo_camera_width, demo_camera_height, demo_camera_fps, true)
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("start_yolo_npu"):
		_ondevice_ai_manager.call("start_yolo_npu")
	_demo_pipeline_active = true
	demo_pipeline_changed.emit(true)
	return true


## Stops the simulated camera and NPU.
func stop_demo_pipeline() -> void:
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("stop_npu"):
		_ondevice_ai_manager.call("stop_npu")
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("stop_camera_stream"):
		_ondevice_ai_manager.call("stop_camera_stream")
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("stop_demo_mesh"):
		_pico_mesh_manager.call("stop_demo_mesh")
	if _demo_layout_active and _room_layout_builder != null and _room_layout_builder.has_method("clear_layout"):
		_room_layout_builder.call("clear_layout")
	_demo_layout_active = false
	_demo_pipeline_active = false
	demo_pipeline_changed.emit(false)


## Runs the simulated SpatialLM refinement over the demo room mesh and returns
## the refined layout to the RoomLayoutBuilder.
func trigger_demo_room_refinement() -> bool:
	if not _demo_mode:
		enable_demo_mode(true)
	if _pico_mesh_manager == null or _cloud_api_client == null:
		return false
	if _pico_mesh_manager.has_method("start_demo_mesh"):
		_pico_mesh_manager.call("start_demo_mesh")
	var blocks: Array[Dictionary] = _pico_mesh_manager.call("get_mesh_blocks_snapshot")
	if blocks.is_empty():
		return false
	var ply_bytes: PackedByteArray = RoomMeshExporterScript.export_blocks_to_ply(blocks)
	if ply_bytes.is_empty():
		return false
	return bool(_cloud_api_client.call("refine_room_layout_from_ply", ply_bytes, "demo"))


## Runs the simulated NVIDIA NIM VLM analysis over the latest demo keyframe.
func trigger_demo_nim_analysis() -> bool:
	if not _demo_mode:
		enable_demo_mode(true)
	if _ondevice_ai_manager == null or _cloud_api_client == null:
		return false
	var frame: Dictionary = {}
	if _ondevice_ai_manager.has_method("capture_keyframe"):
		var captured: Variant = _ondevice_ai_manager.call("capture_keyframe")
		if captured is Dictionary:
			frame = captured
	var image: Image = frame.get("image", null) as Image
	if image == null or image.is_empty():
		return false
	var jpeg := image.save_jpg_to_buffer(0.8)
	if jpeg.is_empty():
		return false
	return bool(_cloud_api_client.call("analyze_view_with_nim", jpeg, "Describe this indoor room for a spatial computing demo."))


## Visual mode of the refined room layout (0 semantic, 1 debug, 2 boxes).
func set_refined_layout_mode(mode: int) -> void:
	if _room_layout_builder != null and _room_layout_builder.has_method("set_visual_mode"):
		_room_layout_builder.call("set_visual_mode", mode)


## Summary of the offline demo state, for the diagnostics panel.
func get_demo_diagnostics() -> Dictionary:
	return {
		"demo_mode": _demo_mode,
		"pipeline_active": _demo_pipeline_active,
		"layout_active": _demo_layout_active,
		"camera": {
			"capturing": _ondevice_ai_manager != null and bool(_ondevice_ai_manager.call("is_camera_capturing")),
		},
		"npu_mode": String(_ondevice_ai_manager.call("get_active_npu_mode")) if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("get_active_npu_mode") else "",
	}


func request_cloud_room_refinement(prompt_hint: String = "") -> bool:
	if _pico_mesh_manager == null or _cloud_api_client == null:
		return false
	var blocks: Array[Dictionary] = _pico_mesh_manager.call("get_mesh_blocks_snapshot")
	var ply_bytes: PackedByteArray = RoomMeshExporterScript.export_blocks_to_ply(blocks)
	if ply_bytes.is_empty():
		return false
	return bool(_cloud_api_client.call("refine_room_layout_from_ply", ply_bytes, prompt_hint))


func export_local_room_ply(filename: String = "room_scan.ply") -> Dictionary:
	if _pico_mesh_manager == null:
		return {"ok": false, "error": "PicoSpatialMeshManager no inicializado."}
	var blocks: Array[Dictionary] = _pico_mesh_manager.call("get_mesh_blocks_snapshot")
	if blocks.is_empty():
		return {"ok": false, "error": "Sin bloques de mesh escaneados todavía."}
	var ply_bytes: PackedByteArray = RoomMeshExporterScript.export_blocks_to_ply(blocks)
	if ply_bytes.is_empty():
		return {"ok": false, "error": "No se pudieron extraer vértices del mesh."}

	var clean_name := filename.get_file()
	if clean_name.is_empty():
		clean_name = "room_scan.ply"

	var target_dirs: PackedStringArray = PackedStringArray(["user://exports"])
	if OS.has_feature("android"):
		target_dirs = PackedStringArray([
			PicoOnDeviceAiManagerScript.ANDROID_EXT_EXPORTS_DIR,
			"user://exports",
		])

	for dir_path in target_dirs:
		var mk_err := DirAccess.make_dir_recursive_absolute(dir_path)
		if mk_err != OK and not DirAccess.dir_exists_absolute(dir_path):
			continue
		var full_path := dir_path.path_join(clean_name)
		var f := FileAccess.open(full_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(ply_bytes)
			f.flush()
			return {
				"ok": true,
				"path": full_path,
				"bytes": ply_bytes.size(),
				"blocks": blocks.size(),
			}

	return {"ok": false, "error": "No se pudo escribir el archivo .ply en almacenamiento local."}


func _on_cloud_room_layout_received(layout: Dictionary) -> void:
	if _room_layout_builder != null:
		_room_layout_builder.call("build_from_layout", layout)
		if _demo_mode:
			if _room_layout_builder.has_method("set_visual_mode"):
				_room_layout_builder.call("set_visual_mode", 1)
		else:
			_room_layout_builder.call("save_layout", layout)
	_demo_layout_active = _demo_mode
	demo_room_refined.emit(layout)


func _on_cloud_vlm_analysis_received(text: String, _raw: Dictionary) -> void:
	demo_nim_analysis_ready.emit(text)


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

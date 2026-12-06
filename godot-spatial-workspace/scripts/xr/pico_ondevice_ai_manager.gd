class_name PicoOnDeviceAiManager
extends Node3D
## High-level GDScript coordinator for on-device PICO 4 Ultra CV & NPU AI:
##   - `OpenXRBdCameraImageExtension` (`XR_BD_camera_image`) for live calibrated RGB frames
##   - `OpenXRPicoSecureMrExtension` (`XR_PICO_secure_mixed_reality` + `XR_PICO_readback_tensor`)
##     for Hexagon NPU inference with Qualcomm QNN `.serialized.bin` models
##
## Uses dynamic `Engine.get_singleton(...)` lookups only so non-PICO/Desktop builds
## keep parsing cleanly without native PICO libraries.

signal camera_started(success: bool, xr_result: int)
signal keyframe_captured(frame_data: Dictionary)
signal npu_tensor_received(tensor_name: String, data: PackedByteArray, meta: Dictionary)
signal error_reported(message: String)

const CAMERA_PERMISSION := "android.permission.CAMERA"

@export var max_keyframes_cached := 16

var _camera_ext: Object = null
var _securemr_ext: Object = null
var _keyframes: Array[Dictionary] = []
var _waiting_permission := false
var _pending_action: Callable = Callable()


func _ready() -> void:
	if Engine.has_singleton("OpenXRBdCameraImageExtension"):
		_camera_ext = Engine.get_singleton("OpenXRBdCameraImageExtension")
		_camera_ext.connect("camera_started", _on_camera_started)
		_camera_ext.connect("frame_received", _on_frame_received)
	if Engine.has_singleton("OpenXRPicoSecureMrExtension"):
		_securemr_ext = Engine.get_singleton("OpenXRPicoSecureMrExtension")
		_securemr_ext.connect("tensor_readback_ready", _on_tensor_readback_ready)
		_securemr_ext.connect("readback_failed", _on_readback_failed)


func _exit_tree() -> void:
	if _camera_ext != null:
		if _camera_ext.is_connected("camera_started", _on_camera_started):
			_camera_ext.disconnect("camera_started", _on_camera_started)
		if _camera_ext.is_connected("frame_received", _on_frame_received):
			_camera_ext.disconnect("frame_received", _on_frame_received)
		_camera_ext.call("stop_camera")
	if _securemr_ext != null:
		if _securemr_ext.is_connected("tensor_readback_ready", _on_tensor_readback_ready):
			_securemr_ext.disconnect("tensor_readback_ready", _on_tensor_readback_ready)
		if _securemr_ext.is_connected("readback_failed", _on_readback_failed):
			_securemr_ext.disconnect("readback_failed", _on_readback_failed)
		_securemr_ext.call("shutdown_framework")


func is_camera_supported() -> bool:
	return _camera_ext != null and bool(_camera_ext.call("is_camera_image_supported"))


func is_secure_mr_supported() -> bool:
	return _securemr_ext != null and bool(_securemr_ext.call("is_secure_mr_supported"))


func start_camera_stream(position: int = 2, width: int = 640, height: int = 480, fps: int = 15, auto_emit: bool = false) -> bool:
	if not is_camera_supported():
		error_reported.emit("XR_BD_camera_image not supported on this device/OS (requires PICO OS >= 5.15.0).")
		return false
	if not _ensure_camera_permission(func() -> void: start_camera_stream(position, width, height, fps, auto_emit)):
		return false
	_camera_ext.call("set_auto_emit_frames", auto_emit)
	var ok := bool(_camera_ext.call("start_camera", position, width, height, fps))
	if not ok:
		error_reported.emit(String(_camera_ext.call("get_last_error")))
	return ok


func stop_camera_stream() -> void:
	if _camera_ext != null:
		_camera_ext.call("stop_camera")


func capture_keyframe() -> Dictionary:
	if _camera_ext == null:
		return {"valid": false}
	var frame: Dictionary = _camera_ext.call("acquire_latest_frame")
	if bool(frame.get("valid", false)):
		_cache_keyframe(frame)
		keyframe_captured.emit(frame)
	return frame


func get_cached_keyframes() -> Array[Dictionary]:
	return _keyframes.duplicate()


func clear_cached_keyframes() -> void:
	_keyframes.clear()


func start_depth_anything_npu(model_path: String = "user://models/depth_anything_v2_small.serialized.bin", width: int = 518, height: int = 518) -> bool:
	var output_specs := [
		{
			"name": "depth_map",
			"node_name": "depth",
			"dimensions": PackedInt32Array([height, width]),
			"channels": 1,
			"data_type": 6, # FLOAT32
			"usage": 6,     # MAT
			"encoding": 1,  # FLOAT_32
		}
	]
	return _start_qnn_pipeline(model_path, "depth_anything_v2", width, height, "image", output_specs)


func start_yolo_npu(model_path: String = "user://models/yolov11_det.serialized.bin", width: int = 640, height: int = 640, num_boxes: int = 8400, box_channels: int = 84) -> bool:
	var output_specs := [
		{
			"name": "yolo_out",
			"node_name": "output0",
			"dimensions": PackedInt32Array([1, num_boxes]),
			"channels": box_channels,
			"data_type": 6, # FLOAT32
			"usage": 6,     # MAT
			"encoding": 1,  # FLOAT_32
		}
	]
	return _start_qnn_pipeline(model_path, "yolo_det", width, height, "images", output_specs)


func execute_npu_and_readback(output_tensor_name: String) -> bool:
	if _securemr_ext == null or not bool(_securemr_ext.call("execute_model_pipeline")):
		return false
	if bool(_securemr_ext.call("is_readback_supported")):
		return bool(_securemr_ext.call("request_tensor_readback", output_tensor_name))
	return true


func unproject_pixel_to_world_hit(pixel: Vector2, frame_data: Dictionary, max_distance: float = 8.0) -> Dictionary:
	if _camera_ext == null or not bool(frame_data.get("valid", false)):
		return {}
	var focal: Vector2 = frame_data.get("focal_length", Vector2.ZERO)
	var principal: Vector2 = frame_data.get("principal_point", Vector2.ZERO)
	if focal.x <= 0.0 or focal.y <= 0.0:
		return {}

	var ray_local: Vector3 = _camera_ext.call("pixel_to_ray_local", pixel, focal, principal)
	var extrinsics: Transform3D = frame_data.get("extrinsics", Transform3D.IDENTITY)
	var ray_origin := extrinsics.origin
	var ray_dir := (extrinsics.basis * ray_local).normalized()

	var world := get_world_3d()
	if world == null:
		return {}
	var space := world.direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * max_distance)
	return space.intersect_ray(query)


func _start_qnn_pipeline(model_path: String, model_name: String, width: int, height: int, input_node_name: String, output_specs: Array) -> bool:
	if not is_secure_mr_supported():
		error_reported.emit("XR_PICO_secure_mixed_reality not supported (requires PICO OS >= 5.15.0 + pvr.app.secure_mr=1).")
		return false
	if not FileAccess.file_exists(model_path):
		error_reported.emit("QNN model file not found: " + model_path)
		return false
	var model_bytes := FileAccess.get_file_as_bytes(model_path)
	if model_bytes.is_empty():
		error_reported.emit("QNN model file is empty: " + model_path)
		return false
	return bool(_securemr_ext.call("create_vst_model_pipeline", model_bytes, model_name, width, height, input_node_name, output_specs, true, 1))


func _ensure_camera_permission(on_granted: Callable) -> bool:
	if not OS.has_feature("android"):
		return true
	if CAMERA_PERMISSION in OS.get_granted_permissions():
		return true
	if _waiting_permission:
		return false
	_waiting_permission = true
	_pending_action = on_granted
	var tree := get_tree()
	if tree != null and tree.has_signal("on_request_permissions_result"):
		if not tree.is_connected("on_request_permissions_result", _on_permission_result):
			tree.connect("on_request_permissions_result", _on_permission_result)
	OS.request_permission(CAMERA_PERMISSION)
	return false


func _on_permission_result(permission: String, granted: bool) -> void:
	if permission != CAMERA_PERMISSION:
		return
	_waiting_permission = false
	if granted and _pending_action.is_valid():
		var cb := _pending_action
		_pending_action = Callable()
		cb.call()
	elif not granted:
		_pending_action = Callable()
		error_reported.emit("User denied android.permission.CAMERA.")


func _cache_keyframe(frame: Dictionary) -> void:
	_keyframes.append(frame)
	while _keyframes.size() > maxi(1, max_keyframes_cached):
		_keyframes.remove_at(0)


func _on_camera_started(success: bool, xr_result: int) -> void:
	camera_started.emit(success, xr_result)


func _on_frame_received(frame: Dictionary) -> void:
	_cache_keyframe(frame)
	keyframe_captured.emit(frame)


func _on_tensor_readback_ready(tensor_name: String, data: PackedByteArray, meta: Dictionary) -> void:
	npu_tensor_received.emit(tensor_name, data, meta)


func _on_readback_failed(tensor_name: String, xr_result: int) -> void:
	error_reported.emit("SecureMR readback failed for '%s' (XrResult=%d)" % [tensor_name, xr_result])

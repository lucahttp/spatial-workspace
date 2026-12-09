class_name PicoOnDeviceAiManager
extends Node3D
## High-level GDScript coordinator for on-device PICO 4 Ultra CV & NPU AI:
##   - `OpenXRBdCameraImageExtension` (`XR_BD_camera_image`) for live calibrated RGB frames
##   - `OpenXRPicoSecureMrExtension` (`XR_PICO_secure_mixed_reality` + `XR_PICO_readback_tensor`)
##     for Hexagon NPU inference with Qualcomm QNN `.serialized.bin` models
##
## Uses dynamic `Engine.get_singleton(...)` lookups only so non-PICO/Desktop builds
## keep parsing cleanly without native PICO libraries.

const OnDeviceTensorDecodersScript := preload("res://scripts/spatial_ai/ondevice_tensor_decoders.gd")
const DemoSimulator := preload("res://scripts/spatial_ai/spatial_demo_simulator.gd")

signal camera_started(success: bool, xr_result: int)
signal keyframe_captured(frame_data: Dictionary)
signal npu_tensor_received(tensor_name: String, data: PackedByteArray, meta: Dictionary)
signal depth_map_ready(image: Image, stats: Dictionary)
signal detections_ready(detections: Array)
signal npu_state_changed(active_mode: String, running: bool)
signal error_reported(message: String)

const CAMERA_PERMISSION := "android.permission.CAMERA"
const USER_MODELS_DIR := "user://models"
const ANDROID_EXT_MODELS_DIR := "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/models"
const RES_MODELS_DIR := "res://models"
const ANDROID_EXT_EXPORTS_DIR := "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/exports"
## Demo pacing: the simulated camera never runs faster than 5 fps and the
## simulated NPU inference runs at 4 Hz, which reads well on a demo capture.
const DEMO_CAMERA_INTERVAL_SEC := 0.5
const DEMO_NPU_INTERVAL_SEC := 0.6
const DEMO_CACHE_SLOTS := 12

@export var max_keyframes_cached := 16

var _camera_ext: Object = null
var _securemr_ext: Object = null
var _keyframes: Array[Dictionary] = []
var _waiting_permission := false
var _pending_action: Callable = Callable()

var _npu_mode: String = ""
var _npu_output_tensor: String = ""
var _npu_auto_run: bool = false
var _npu_interval_sec: float = 0.2
var _npu_elapsed: float = 0.0
var _npu_readback_in_flight: bool = false
var _npu_in_flight_sec: float = 0.0
var _active_model_width: int = 640
var _active_model_height: int = 640
var _active_model_path: String = ""
var _last_detections: Array[Dictionary] = []
var _markers_root: Node3D = null

# --- Offline demo mode ------------------------------------------------------
# When enabled the manager simulates the PICO camera and the SecureMR NPU
# readback so the whole pipeline can be exercised on Desktop, without the
# native PICO extensions and without the QNN `.serialized.bin` models.
var _demo_mode: bool = false
var _demo_time: float = 0.0
var _demo_camera_on: bool = false
var _demo_cam_elapsed: float = 0.0
var _demo_cam_interval: float = DEMO_CAMERA_INTERVAL_SEC
var _demo_frame_width: int = DemoSimulator.CAMERA_FRAME_WIDTH
var _demo_frame_height: int = DemoSimulator.CAMERA_FRAME_HEIGHT
var _demo_frames_acquired: int = 0
var _demo_npu_executions: int = 0
var _demo_cam_cache: Dictionary = {}
var _demo_depth_cache: Dictionary = {}
var _cached_models: PackedStringArray = PackedStringArray()
var _models_scanned: bool = false


func _ready() -> void:
	if Engine.has_singleton("OpenXRBdCameraImageExtension"):
		_camera_ext = Engine.get_singleton("OpenXRBdCameraImageExtension")
		_camera_ext.connect("camera_started", _on_camera_started)
		_camera_ext.connect("frame_received", _on_frame_received)
	if Engine.has_singleton("OpenXRPicoSecureMrExtension"):
		_securemr_ext = Engine.get_singleton("OpenXRPicoSecureMrExtension")
		_securemr_ext.connect("tensor_readback_ready", _on_tensor_readback_ready)
		_securemr_ext.connect("readback_failed", _on_readback_failed)


func _process(delta: float) -> void:
	if _demo_mode:
		_process_demo(delta)
		return
	if _npu_mode.is_empty():
		return
	if _npu_readback_in_flight:
		_npu_in_flight_sec += delta
		if _npu_in_flight_sec >= 3.0:
			_npu_readback_in_flight = false
			_npu_in_flight_sec = 0.0
	if not _npu_auto_run or _npu_output_tensor.is_empty():
		return
	_npu_elapsed += delta
	if not _npu_readback_in_flight and _npu_elapsed >= _npu_interval_sec:
		_npu_elapsed = 0.0
		execute_npu_and_readback(_npu_output_tensor)


func _exit_tree() -> void:
	stop_npu()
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
	if _demo_mode:
		return true
	return _camera_ext != null and bool(_camera_ext.call("is_camera_image_supported"))


func is_camera_capturing() -> bool:
	if _demo_mode:
		return _demo_camera_on
	if _camera_ext == null:
		return false
	var diag: Dictionary = _camera_ext.call("get_diagnostics")
	return bool(diag.get("capturing", false))


func is_secure_mr_supported() -> bool:
	if _demo_mode:
		# The demo simulates the SecureMR NPU and its readback path.
		return true
	return _securemr_ext != null and bool(_securemr_ext.call("is_secure_mr_supported"))


func get_active_npu_mode() -> String:
	return _npu_mode


func get_last_detections() -> Array[Dictionary]:
	return _last_detections.duplicate()


func get_diagnostics() -> Dictionary:
	var cam_diag: Dictionary = {}
	var smr_diag: Dictionary = {}
	if _demo_mode:
		cam_diag = {
			"supported": true,
			"capturing": _demo_camera_on,
			"frames_acquired": _demo_frames_acquired,
			"source": "demo_simulator",
		}
		smr_diag = {
			"supported": true,
			"executions_count": _demo_npu_executions,
			"mode": _npu_mode,
			"source": "demo_simulator",
		}
	else:
		cam_diag = _camera_ext.call("get_diagnostics") if _camera_ext != null else {}
		smr_diag = _securemr_ext.call("get_diagnostics") if _securemr_ext != null else {}
	return {
		"camera_supported": is_camera_supported(),
		"camera": cam_diag,
		"securemr_supported": is_secure_mr_supported(),
		"securemr": smr_diag,
		"npu_mode": _npu_mode,
		"npu_auto_run": _npu_auto_run,
		"active_model_path": _active_model_path,
		"available_models": list_available_models(),
		"keyframes_cached": _keyframes.size(),
		"detections_count": _last_detections.size(),
		"demo_mode": _demo_mode,
		"demo_frames_acquired": _demo_frames_acquired,
		"demo_npu_executions": _demo_npu_executions,
	}


# --- Offline demo mode ------------------------------------------------------

func is_demo_mode() -> bool:
	return _demo_mode


func set_demo_mode(enabled: bool) -> void:
	if _demo_mode == enabled:
		return
	_demo_mode = enabled
	_demo_time = 0.0
	_demo_cam_elapsed = 0.0
	_demo_frames_acquired = 0
	_demo_npu_executions = 0
	_demo_cam_cache.clear()
	_demo_depth_cache.clear()
	if not enabled:
		_demo_camera_on = false
		stop_npu()


func _process_demo(delta: float) -> void:
	_demo_time += delta

	if _demo_camera_on:
		_demo_cam_elapsed += delta
		if _demo_cam_elapsed >= _demo_cam_interval:
			_demo_cam_elapsed = 0.0
			_emit_demo_camera_frame()

	if _npu_mode.is_empty() or not _npu_auto_run:
		return
	_npu_elapsed += delta
	if _npu_elapsed >= _npu_interval_sec:
		_npu_elapsed = 0.0
		_emit_demo_npu_tensor()


func _emit_demo_camera_frame() -> void:
	var period: float = float(DEMO_CACHE_SLOTS) * DEMO_CAMERA_INTERVAL_SEC
	var slot: int = int(floor(fposmod(_demo_time, period) / DEMO_CAMERA_INTERVAL_SEC)) % DEMO_CACHE_SLOTS
	var cache_key: String = "%d_%dx%d" % [slot, _demo_frame_width, _demo_frame_height]
	var frame: Dictionary = {}
	if _demo_cam_cache.has(cache_key):
		frame = _demo_cam_cache[cache_key]
	else:
		var slot_time: float = float(slot) * DEMO_CAMERA_INTERVAL_SEC
		frame = DemoSimulator.generate_demo_camera_frame(
			slot_time, _demo_frame_width, _demo_frame_height
		)
		_demo_cam_cache[cache_key] = frame
	_demo_frames_acquired += 1
	_on_frame_received(frame)


func _emit_demo_npu_tensor() -> void:
	var payload: Dictionary = {}
	if _npu_mode == "depth":
		var period: float = float(DEMO_CACHE_SLOTS) * DEMO_NPU_INTERVAL_SEC
		var slot: int = int(floor(fposmod(_demo_time, period) / DEMO_NPU_INTERVAL_SEC)) % DEMO_CACHE_SLOTS
		if _demo_depth_cache.has(slot):
			payload = _demo_depth_cache[slot]
		else:
			payload = DemoSimulator.generate_demo_depth_tensor(float(slot) * DEMO_NPU_INTERVAL_SEC)
			_demo_depth_cache[slot] = payload
	elif _npu_mode == "yolo":
		payload = DemoSimulator.generate_demo_yolo_tensor(_demo_time)
	else:
		return
	_demo_npu_executions += 1
	_handle_tensor(_npu_output_tensor, payload["data"], payload["meta"])


func resolve_model_path(model_name_or_path: String) -> String:
	var trimmed := model_name_or_path.strip_edges()
	if trimmed.is_empty():
		return ""
	if FileAccess.file_exists(trimmed):
		return trimmed
	var fname := trimmed.get_file()
	for base_dir: String in [USER_MODELS_DIR, ANDROID_EXT_MODELS_DIR, RES_MODELS_DIR]:
		var candidate := base_dir.path_join(fname)
		if FileAccess.file_exists(candidate):
			return candidate
	return ""


func list_available_models(force_refresh: bool = false) -> PackedStringArray:
	if _models_scanned and not force_refresh:
		return _cached_models
	var found: Dictionary = {}
	for base_dir: String in [USER_MODELS_DIR, ANDROID_EXT_MODELS_DIR, RES_MODELS_DIR]:
		var da := DirAccess.open(base_dir)
		if da == null:
			continue
		da.list_dir_begin()
		var fname := da.get_next()
		while not fname.is_empty():
			if not da.current_is_dir() and fname.ends_with(".serialized.bin"):
				found[fname] = true
			fname = da.get_next()
		da.list_dir_end()
	var list := PackedStringArray()
	for k in found.keys():
		list.append(String(k))
	list.sort()
	_cached_models = list
	_models_scanned = true
	return _cached_models


func _read_model_sidecar(resolved_bin_path: String) -> Dictionary:
	if resolved_bin_path.is_empty():
		return {}
	var stem := resolved_bin_path
	if stem.ends_with(".serialized.bin"):
		stem = stem.substr(0, stem.length() - ".serialized.bin".length())
	for candidate: String in [stem + ".json", resolved_bin_path + ".json"]:
		if FileAccess.file_exists(candidate):
			var text := FileAccess.get_file_as_string(candidate)
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				return parsed
	return {}


func start_camera_stream(position: int = 2, width: int = 640, height: int = 480, fps: int = 15, auto_emit: bool = false) -> bool:
	if _demo_mode:
		return _start_demo_camera_stream(width, height, fps)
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


func _start_demo_camera_stream(width: int, height: int, fps: int) -> bool:
	_demo_frame_width = clampi(width, 64, 640)
	_demo_frame_height = clampi(height, 64, 480)
	# The demo room is simulated at a calm, readable pace: never faster than
	# DEMO_CAMERA_INTERVAL_SEC, but a slower request is honoured as-is.
	_demo_cam_interval = maxf(1.0 / float(maxi(1, fps)), DEMO_CAMERA_INTERVAL_SEC)
	_demo_cam_elapsed = 0.0
	_demo_camera_on = true
	camera_started.emit(true, 0)
	return true


func stop_camera_stream() -> void:
	if _demo_mode:
		_demo_camera_on = false
		return
	if _camera_ext != null:
		_camera_ext.call("stop_camera")


func capture_keyframe() -> Dictionary:
	if _demo_mode:
		var demo_frame: Dictionary = DemoSimulator.generate_demo_camera_frame(
			_demo_time, _demo_frame_width, _demo_frame_height
		)
		_demo_frames_acquired += 1
		_cache_keyframe(demo_frame)
		keyframe_captured.emit(demo_frame)
		return demo_frame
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
	if _demo_mode:
		return _start_demo_npu("depth", "depth_map")
	var resolved := resolve_model_path(model_path)
	if resolved.is_empty():
		error_reported.emit(
			"Modelo Depth no encontrado (%s). Subilo a %s/ con ADB." % [
				model_path.get_file(),
				"/sdcard/Android/data/com.spatialworkspace.pico/files/models",
			]
		)
		return false
	var sidecar := _read_model_sidecar(resolved)
	var model_w := int(sidecar.get("width", width))
	var model_h := int(sidecar.get("height", height))
	var input_node := String(sidecar.get("input_node_name", "image"))
	var output_node := String(sidecar.get("output_node_name", "depth"))

	var output_specs := [
		{
			"name": "depth_map",
			"node_name": output_node,
			"dimensions": PackedInt32Array([model_h, model_w]),
			"channels": 1,
			"data_type": 6, # FLOAT32
			"usage": 6,     # MAT
			"encoding": 1,  # FLOAT_32
		}
	]
	var retry_cb := func() -> void: start_depth_anything_npu(model_path, width, height)
	if not _start_qnn_pipeline(resolved, "depth_anything_v2", model_w, model_h, input_node, output_specs, retry_cb):
		return false

	clear_yolo_3d_markers()
	_active_model_width = model_w
	_active_model_height = model_h
	_active_model_path = resolved
	_npu_mode = "depth"
	_npu_output_tensor = "depth_map"
	_npu_auto_run = true
	_npu_readback_in_flight = false
	_npu_in_flight_sec = 0.0
	_npu_elapsed = _npu_interval_sec
	npu_state_changed.emit(_npu_mode, true)
	return true


func start_yolo_npu(model_path: String = "user://models/yolov11_det.serialized.bin", width: int = 640, height: int = 640, num_boxes: int = 8400, box_channels: int = 84) -> bool:
	if _demo_mode:
		return _start_demo_npu("yolo", "yolo_out")
	var resolved := resolve_model_path(model_path)
	if resolved.is_empty():
		error_reported.emit(
			"Modelo YOLOv11 no encontrado (%s). Subilo a %s/ con ADB." % [
				model_path.get_file(),
				"/sdcard/Android/data/com.spatialworkspace.pico/files/models",
			]
		)
		return false
	var sidecar := _read_model_sidecar(resolved)
	var model_w := int(sidecar.get("width", width))
	var model_h := int(sidecar.get("height", height))
	var boxes := int(sidecar.get("num_boxes", num_boxes))
	var channels := int(sidecar.get("box_channels", box_channels))
	var input_node := String(sidecar.get("input_node_name", "images"))
	var output_node := String(sidecar.get("output_node_name", "output0"))

	var output_specs := [
		{
			"name": "yolo_out",
			"node_name": output_node,
			"dimensions": PackedInt32Array([1, boxes]),
			"channels": channels,
			"data_type": 6, # FLOAT32
			"usage": 6,     # MAT
			"encoding": 1,  # FLOAT_32
		}
	]
	var retry_cb := func() -> void: start_yolo_npu(model_path, width, height, num_boxes, box_channels)
	if not _start_qnn_pipeline(resolved, "yolo_det", model_w, model_h, input_node, output_specs, retry_cb):
		return false

	_active_model_width = model_w
	_active_model_height = model_h
	_active_model_path = resolved
	_npu_mode = "yolo"
	_npu_output_tensor = "yolo_out"
	_npu_auto_run = true
	_npu_readback_in_flight = false
	_npu_in_flight_sec = 0.0
	_npu_elapsed = _npu_interval_sec
	npu_state_changed.emit(_npu_mode, true)
	return true


func _start_demo_npu(mode: String, output_tensor: String) -> bool:
	if mode == "depth":
		clear_yolo_3d_markers()
	_active_model_width = DemoSimulator.CAMERA_FRAME_WIDTH
	_active_model_height = DemoSimulator.CAMERA_FRAME_HEIGHT
	_active_model_path = "demo://simulated_npu"
	_npu_mode = mode
	_npu_output_tensor = output_tensor
	_npu_auto_run = true
	_npu_interval_sec = DEMO_NPU_INTERVAL_SEC
	_npu_readback_in_flight = false
	_npu_in_flight_sec = 0.0
	_npu_elapsed = _npu_interval_sec
	npu_state_changed.emit(_npu_mode, true)
	return true


func stop_npu() -> void:
	var was_running := not _npu_mode.is_empty() or _npu_auto_run
	_npu_auto_run = false
	_npu_mode = ""
	_npu_output_tensor = ""
	_npu_readback_in_flight = false
	_npu_in_flight_sec = 0.0
	_npu_elapsed = 0.0
	clear_yolo_3d_markers()
	if not _demo_mode and _securemr_ext != null:
		_securemr_ext.call("shutdown_framework")
	if was_running:
		npu_state_changed.emit("", false)


func set_npu_auto_run(enabled: bool, interval_sec: float = 0.2) -> void:
	_npu_auto_run = enabled
	_npu_interval_sec = maxf(0.05, interval_sec)
	if enabled:
		_npu_elapsed = _npu_interval_sec
	npu_state_changed.emit(_npu_mode, _npu_auto_run and not _npu_mode.is_empty())


func execute_npu_and_readback(output_tensor_name: String) -> bool:
	if _demo_mode:
		_emit_demo_npu_tensor()
		return true
	if _securemr_ext == null or not bool(_securemr_ext.call("execute_model_pipeline")):
		if _securemr_ext != null:
			error_reported.emit(String(_securemr_ext.call("get_last_error")))
		return false
	if bool(_securemr_ext.call("is_readback_supported")):
		var ok := bool(_securemr_ext.call("request_tensor_readback", output_tensor_name))
		if ok:
			_npu_readback_in_flight = true
			_npu_in_flight_sec = 0.0
		else:
			error_reported.emit(String(_securemr_ext.call("get_last_error")))
		return ok
	return true


func unproject_pixel_to_world_hit(pixel: Vector2, frame_data: Dictionary, max_distance: float = 8.0) -> Dictionary:
	if not bool(frame_data.get("valid", false)):
		return {}
	var focal: Vector2 = frame_data.get("focal_length", Vector2.ZERO)
	var principal: Vector2 = frame_data.get("principal_point", Vector2.ZERO)
	if focal.x <= 0.0 or focal.y <= 0.0:
		return {}

	var ray_local: Vector3 = Vector3.ZERO
	if _camera_ext != null:
		ray_local = _camera_ext.call("pixel_to_ray_local", pixel, focal, principal)
	else:
		ray_local = Vector3(
			(pixel.x - principal.x) / focal.x,
			(pixel.y - principal.y) / focal.y,
			-1.0
		).normalized()

	var extrinsics: Transform3D = frame_data.get("extrinsics", Transform3D.IDENTITY)
	if _demo_mode:
		# Demo frames carry room-local extrinsics; lift them into world space.
		extrinsics = get_global_transform() * extrinsics
	var ray_origin := extrinsics.origin
	var ray_dir := (extrinsics.basis * ray_local).normalized()

	var world := get_world_3d()
	if world == null:
		return {}
	var space := world.direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * max_distance)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return space.intersect_ray(query)


func clear_yolo_3d_markers() -> void:
	_last_detections.clear()
	if _markers_root == null or not is_instance_valid(_markers_root):
		return
	for child in _markers_root.get_children():
		if child is Node3D:
			(child as Node3D).visible = false


func _start_qnn_pipeline(
	model_path: String,
	model_name: String,
	width: int,
	height: int,
	input_node_name: String,
	output_specs: Array,
	on_permission_granted: Callable = Callable()
) -> bool:
	if not is_secure_mr_supported():
		error_reported.emit("XR_PICO_secure_mixed_reality not supported (requires PICO OS >= 5.15.0 + pvr.app.secure_mr=1).")
		return false
	if not _ensure_camera_permission(on_permission_granted):
		return false
	if not FileAccess.file_exists(model_path):
		error_reported.emit("QNN model file not found: " + model_path)
		return false
	var model_bytes := FileAccess.get_file_as_bytes(model_path)
	if model_bytes.is_empty():
		error_reported.emit("QNN model file is empty: " + model_path)
		return false
	var ok := bool(_securemr_ext.call("create_vst_model_pipeline", model_bytes, model_name, width, height, input_node_name, output_specs, true, 1))
	if not ok:
		error_reported.emit(String(_securemr_ext.call("get_last_error")))
	return ok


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
	_handle_tensor(tensor_name, data, meta)


func _handle_tensor(tensor_name: String, data: PackedByteArray, meta: Dictionary) -> void:
	_npu_readback_in_flight = false
	_npu_in_flight_sec = 0.0
	npu_tensor_received.emit(tensor_name, data, meta)

	if tensor_name == "depth_map" or _npu_mode == "depth":
		var depth_res: Dictionary = OnDeviceTensorDecodersScript.decode_depth_to_heatmap(data, meta, 160)
		if bool(depth_res.get("valid", false)):
			depth_map_ready.emit(depth_res["image"], depth_res)
	elif tensor_name == "yolo_out" or _npu_mode == "yolo":
		var dets: Array[Dictionary] = OnDeviceTensorDecodersScript.decode_yolo_detections(
			data, meta, _active_model_width, _active_model_height
		)
		for det in dets:
			var proj := _project_detection_to_world(det)
			if not proj.is_empty():
				det["world_position"] = proj["position"]
				det["distance"] = proj["distance"]
				det["hit_mesh"] = proj["hit_mesh"]
		_last_detections = dets
		_update_yolo_3d_markers(dets)
		detections_ready.emit(dets)


func _on_readback_failed(tensor_name: String, xr_result: int) -> void:
	_npu_readback_in_flight = false
	_npu_in_flight_sec = 0.0
	error_reported.emit("SecureMR readback failed for '%s' (XrResult=%d)" % [tensor_name, xr_result])


func _project_detection_to_world(det: Dictionary) -> Dictionary:
	if _demo_mode:
		var demo_proj := _demo_detection_position(det)
		if not demo_proj.is_empty():
			return demo_proj
	return _project_norm_to_world(det.get("center_norm", Vector2(0.5, 0.5)))


func _demo_detection_position(det: Dictionary) -> Dictionary:
	var class_id := int(det.get("class_id", -1))
	var positions: Dictionary = DemoSimulator.demo_object_world_positions()
	if not positions.has(class_id):
		return {}
	var local_pos: Vector3 = positions[class_id]
	var global_pos: Vector3 = get_global_transform() * local_pos
	var cam_local := _demo_camera_local_position()
	var cam_global: Vector3 = get_global_transform() * cam_local
	return {
		"position": global_pos,
		"distance": cam_global.distance_to(global_pos),
		"hit_mesh": true,
	}


func _demo_camera_local_position() -> Vector3:
	if _keyframes.is_empty():
		return Vector3.ZERO
	var frame: Dictionary = _keyframes[_keyframes.size() - 1]
	var extr: Transform3D = frame.get("extrinsics", Transform3D.IDENTITY)
	return extr.origin


func _demo_ray_projection(center_norm: Vector2) -> Dictionary:
	if _keyframes.is_empty():
		return {}
	var frame: Dictionary = _keyframes[_keyframes.size() - 1]
	if not bool(frame.get("valid", false)):
		return {}
	var fw := int(frame.get("width", 0))
	var fh := int(frame.get("height", 0))
	if fw <= 0 or fh <= 0:
		return {}
	var focal: Vector2 = frame.get("focal_length", Vector2.ZERO)
	var principal: Vector2 = frame.get("principal_point", Vector2.ZERO)
	if focal.x <= 0.0 or focal.y <= 0.0:
		return {}

	var px := Vector2(center_norm.x * float(fw), center_norm.y * float(fh))
	var ray_local := Vector3(
		(px.x - principal.x) / focal.x,
		(px.y - principal.y) / focal.y,
		-1.0
	).normalized()
	var extr: Transform3D = frame.get("extrinsics", Transform3D.IDENTITY)
	var xform := get_global_transform() * extr
	var origin := xform.origin
	var dir := (xform.basis * ray_local).normalized()

	var world := get_world_3d()
	if world == null or world.direct_space_state == null:
		return {"position": origin + dir * 2.0, "distance": 2.0, "hit_mesh": false}
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 6.0)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		return {"position": hit_pos, "distance": origin.distance_to(hit_pos), "hit_mesh": true}
	return {"position": origin + dir * 2.0, "distance": 2.0, "hit_mesh": false}


func _project_norm_to_world(center_norm: Vector2) -> Dictionary:
	if _demo_mode:
		var demo_proj := _demo_ray_projection(center_norm)
		if not demo_proj.is_empty():
			return demo_proj
	if not _keyframes.is_empty() and _camera_ext != null:
		var frame: Dictionary = _keyframes[_keyframes.size() - 1]
		var fw := int(frame.get("width", 0))
		var fh := int(frame.get("height", 0))
		if fw > 0 and fh > 0 and bool(frame.get("valid", false)):
			var px := Vector2(center_norm.x * float(fw), center_norm.y * float(fh))
			var hit := unproject_pixel_to_world_hit(px, frame, 6.0)
			var extr: Transform3D = frame.get("extrinsics", Transform3D.IDENTITY)
			if not hit.is_empty():
				var pos: Vector3 = hit["position"]
				return {"position": pos, "distance": extr.origin.distance_to(pos), "hit_mesh": true}

	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam == null:
		return {}

	var fov_deg := clampf(cam.fov if cam.fov > 10.0 else 90.0, 20.0, 140.0)
	var half_tan := tan(deg_to_rad(fov_deg) * 0.5)
	var nx := (center_norm.x * 2.0 - 1.0) * half_tan
	var ny := (1.0 - center_norm.y * 2.0) * half_tan
	var origin := cam.global_position
	var ray_dir := (cam.global_basis * Vector3(nx, ny, -1.0)).normalized()

	var world := get_world_3d()
	if world != null and world.direct_space_state != null:
		var query := PhysicsRayQueryParameters3D.create(origin, origin + ray_dir * 6.0)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		var hit: Dictionary = world.direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			return {"position": hit_pos, "distance": origin.distance_to(hit_pos), "hit_mesh": true}

	return {"position": origin + ray_dir * 2.0, "distance": 2.0, "hit_mesh": false}


func _update_yolo_3d_markers(detections: Array[Dictionary]) -> void:
	if _markers_root == null or not is_instance_valid(_markers_root):
		_markers_root = Node3D.new()
		_markers_root.name = "Yolo3DMarkers"
		add_child(_markers_root)

	var needed := detections.size()
	while _markers_root.get_child_count() < needed:
		var marker := Node3D.new()
		marker.name = "Marker_%d" % _markers_root.get_child_count()

		var dot := MeshInstance3D.new()
		dot.name = "Dot"
		var sphere := SphereMesh.new()
		sphere.radius = 0.022
		sphere.height = 0.044
		dot.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.05, 0.92, 0.98, 1.0)
		dot.material_override = mat
		marker.add_child(dot)

		var lbl := Label3D.new()
		lbl.name = "Tag"
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.pixel_size = 0.0022
		lbl.outline_size = 8
		lbl.modulate = Color(0.95, 0.98, 1.0, 1.0)
		lbl.outline_modulate = Color(0.06, 0.04, 0.14, 1.0)
		lbl.position = Vector3(0.0, 0.06, 0.0)
		marker.add_child(lbl)

		_markers_root.add_child(marker)

	for i in range(_markers_root.get_child_count()):
		var marker := _markers_root.get_child(i) as Node3D
		if marker == null:
			continue
		if i >= needed:
			marker.visible = false
			continue
		var det := detections[i]
		if not det.has("world_position"):
			marker.visible = false
			continue
		marker.visible = true
		marker.global_position = det["world_position"]
		var lbl := marker.get_node_or_null("Tag") as Label3D
		if lbl != null:
			var pct := int(round(float(det.get("confidence", 0.0)) * 100.0))
			var dist := float(det.get("distance", 0.0))
			var src := "mesh" if bool(det.get("hit_mesh", false)) else "est"
			lbl.text = "%s %d%% · %.1fm (%s)" % [String(det.get("label", "obj")), pct, dist, src]

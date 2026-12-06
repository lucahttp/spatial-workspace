class_name CloudSpatialApiClient
extends Node
## Unified async HTTP client for Cloud Room Intelligence APIs:
##   - Google Colab Pro (FastAPI tunnel) / Hugging Face Inference Endpoint:
##       SpatialLM 1.1 (`spatiallm_layout`) & MapAnything (`mapanything_reconstruct`)
##   - NVIDIA NIM (multimodal VLM scene reasoning via OpenAI-compatible chat endpoint)
##
## Reads credentials from `user://cloud_ai_config.json` at runtime so no secrets
## are ever stored in the repository.

signal room_layout_received(layout: Dictionary)
signal room_glb_received(scene_root: Node3D)
signal vlm_analysis_received(text: String, raw: Dictionary)
signal request_failed(endpoint: String, error: String)

const CONFIG_PATH := "user://cloud_ai_config.json"
const ANDROID_EXT_CONFIG_PATH := "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/cloud_ai_config.json"
const DEFAULT_NIM_URL := "https://integrate.api.nvidia.com/v1/chat/completions"
const DEFAULT_NIM_MODEL := "meta/llama-3.2-11b-vision-instruct"

const DemoSimulator := preload("res://scripts/spatial_ai/spatial_demo_simulator.gd")

@export var spatial_endpoint_url := ""
@export var spatial_api_token := ""
@export var nim_api_url := DEFAULT_NIM_URL
@export var nim_api_key := ""
@export var nim_model := DEFAULT_NIM_MODEL
## When true the client answers with the offline demo simulator instead of
## calling the remote SpatialLM / MapAnything / NVIDIA NIM endpoints.
@export var demo_mode := false


func _ready() -> void:
	reload_config()


func reload_config() -> void:
	var active_path := ""
	if FileAccess.file_exists(CONFIG_PATH):
		active_path = CONFIG_PATH
	elif OS.has_feature("android") and FileAccess.file_exists(ANDROID_EXT_CONFIG_PATH):
		active_path = ANDROID_EXT_CONFIG_PATH
	else:
		return
	var text := FileAccess.get_file_as_string(active_path)
	if text.is_empty():
		return
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("CloudSpatialApiClient: invalid JSON in " + CONFIG_PATH)
		return
	var cfg: Dictionary = parsed
	if cfg.has("spatial_endpoint_url"):
		spatial_endpoint_url = String(cfg["spatial_endpoint_url"]).strip_edges().rstrip("/")
	if cfg.has("spatial_api_token"):
		spatial_api_token = String(cfg["spatial_api_token"]).strip_edges()
	if cfg.has("nim_api_url") and not String(cfg["nim_api_url"]).strip_edges().is_empty():
		nim_api_url = String(cfg["nim_api_url"]).strip_edges().rstrip("/")
	if cfg.has("nim_api_key"):
		nim_api_key = String(cfg["nim_api_key"]).strip_edges()
	if cfg.has("nim_model") and not String(cfg["nim_model"]).strip_edges().is_empty():
		nim_model = String(cfg["nim_model"]).strip_edges()


func save_config() -> Error:
	var cfg := {
		"spatial_endpoint_url": spatial_endpoint_url,
		"spatial_api_token": spatial_api_token,
		"nim_api_url": nim_api_url,
		"nim_api_key": nim_api_key,
		"nim_model": nim_model,
	}
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(cfg, "\t"))
	return OK


func is_spatial_endpoint_configured() -> bool:
	return not spatial_endpoint_url.is_empty()


func is_nim_configured() -> bool:
	return not nim_api_url.is_empty() and not nim_api_key.is_empty()


# --- Offline demo mode ------------------------------------------------------

func is_demo_mode() -> bool:
	return demo_mode


func set_demo_mode(enabled: bool) -> void:
	demo_mode = enabled


func refine_room_layout_from_ply(ply_bytes: PackedByteArray, prompt_hint: String = "") -> bool:
	if demo_mode:
		call_deferred("_emit_demo_room_layout")
		return true
	if ply_bytes.is_empty():
		request_failed.emit("spatiallm_layout", "Empty PLY payload.")
		return false
	if not is_spatial_endpoint_configured():
		request_failed.emit("spatiallm_layout", "spatial_endpoint_url not configured in user://cloud_ai_config.json.")
		return false

	var payload := {
		"inputs": {
			"task": "spatiallm_layout",
			"ply_base64": Marshalls.raw_to_base64(ply_bytes),
			"prompt_hint": prompt_hint,
		}
	}
	return _post_json(
		spatial_endpoint_url,
		_spatial_headers(),
		payload,
		_on_spatiallm_response
	)


func reconstruct_room_glb_from_frames(keyframes: Array[Dictionary], jpeg_quality: float = 0.80) -> bool:
	if demo_mode:
		call_deferred("_emit_demo_room_glb")
		return true
	if keyframes.is_empty():
		request_failed.emit("mapanything_reconstruct", "No keyframes provided.")
		return false
	if not is_spatial_endpoint_configured():
		request_failed.emit("mapanything_reconstruct", "spatial_endpoint_url not configured in user://cloud_ai_config.json.")
		return false

	var payload := RoomMeshExporter.build_keyframes_payload(keyframes, jpeg_quality)
	if payload["inputs"]["keyframes"].is_empty():
		request_failed.emit("mapanything_reconstruct", "Failed to encode keyframes to JPEG.")
		return false

	return _post_json(
		spatial_endpoint_url,
		_spatial_headers(),
		payload,
		_on_mapanything_response
	)


func analyze_view_with_nim(jpeg_bytes: PackedByteArray, prompt: String) -> bool:
	if demo_mode:
		call_deferred("_emit_demo_nim_analysis")
		return true
	if jpeg_bytes.is_empty():
		request_failed.emit("nvidia_nim", "Empty JPEG image.")
		return false
	if not is_nim_configured():
		request_failed.emit("nvidia_nim", "nim_api_key not configured in user://cloud_ai_config.json.")
		return false

	var b64 := Marshalls.raw_to_base64(jpeg_bytes)
	var payload := {
		"model": nim_model,
		"max_tokens": 512,
		"temperature": 0.2,
		"messages": [
			{
				"role": "user",
				"content": [
					{"type": "text", "text": prompt},
					{"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + b64}},
				],
			}
		],
	}

	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Accept: application/json",
		"Authorization: Bearer " + nim_api_key,
	])
	return _post_json(nim_api_url, headers, payload, _on_nim_response)


func _emit_demo_room_layout() -> void:
	room_layout_received.emit(DemoSimulator.generate_demo_room_layout())


func _emit_demo_nim_analysis() -> void:
	var text := DemoSimulator.generate_demo_nim_analysis()
	vlm_analysis_received.emit(text, {
		"model": "demo://spatial-nim",
		"source": "demo_simulator",
		"choices": [{"message": {"role": "assistant", "content": text}}],
	})


## Builds a procedural stand-in for the MapAnything GLB reconstruction.
func _emit_demo_room_glb() -> void:
	var layout: Dictionary = DemoSimulator.generate_demo_room_layout()
	var scene_root := Node3D.new()
	scene_root.name = "DemoReconstructedRoom"

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.80, 0.84, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	var walls: Array = layout.get("walls", [])
	for i in range(walls.size()):
		var wall: Dictionary = walls[i]
		var start_v: Vector3 = _demo_vec3(wall.get("start", Vector3.ZERO))
		var end_v: Vector3 = _demo_vec3(wall.get("end", Vector3.ZERO))
		min_x = minf(min_x, minf(start_v.x, end_v.x))
		max_x = maxf(max_x, maxf(start_v.x, end_v.x))
		min_z = minf(min_z, minf(start_v.z, end_v.z))
		max_z = maxf(max_z, maxf(start_v.z, end_v.z))
		var height := float(wall.get("height", 2.8))
		var thickness := float(wall.get("thickness", 0.1))
		var delta := end_v - start_v
		var length := Vector2(delta.x, delta.z).length()
		if length <= 0.001:
			continue
		var yaw := atan2(-delta.z, delta.x)
		var center := Vector3((start_v.x + end_v.x) * 0.5, height * 0.5, (start_v.z + end_v.z) * 0.5)
		_demo_add_box(scene_root, center, Vector3(length, height, thickness), yaw, mat)

	if min_x < max_x and min_z < max_z:
		_demo_add_box(
			scene_root,
			Vector3((min_x + max_x) * 0.5, -0.02, (min_z + max_z) * 0.5),
			Vector3(max_x - min_x, 0.04, max_z - min_z),
			0.0,
			mat
		)

	var objects: Array = layout.get("objects", [])
	for i in range(objects.size()):
		var obj: Dictionary = objects[i]
		var center := _demo_vec3(obj.get("center", Vector3.ZERO))
		var size := _demo_vec3(obj.get("size", Vector3.ONE))
		var yaw := deg_to_rad(float(obj.get("yaw_deg", 0.0)))
		_demo_add_box(scene_root, center, size, yaw, mat)

	for group in ["doors", "windows"]:
		var openings: Array = layout.get(group, [])
		for i in range(openings.size()):
			var opening: Dictionary = openings[i]
			var center := _demo_vec3(opening.get("center", Vector3.ZERO))
			var size := _demo_vec3(opening.get("size", Vector3.ONE))
			var yaw := deg_to_rad(float(opening.get("yaw_deg", 0.0)))
			_demo_add_box(scene_root, center, size, yaw, mat)

	room_glb_received.emit(scene_root)


func _demo_add_box(parent: Node3D, center: Vector3, size: Vector3, yaw: float, mat: Material) -> void:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.material_override = mat
	mesh_instance.transform = Transform3D(Basis(Vector3.UP, yaw), center)
	parent.add_child(mesh_instance)


func _demo_vec3(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if value is Array:
		var arr: Array = value
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return Vector3.ZERO


func _spatial_headers() -> PackedStringArray:
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Accept: application/json",
	])
	if not spatial_api_token.is_empty():
		headers.append("Authorization: Bearer " + spatial_api_token)
	return headers


func _post_json(url: String, headers: PackedStringArray, body: Dictionary, callback: Callable) -> bool:
	var req := HTTPRequest.new()
	req.timeout = 90.0
	add_child(req)
	req.request_completed.connect(func(result: int, response_code: int, resp_headers: PackedStringArray, resp_body: PackedByteArray) -> void:
		req.queue_free()
		callback.call(result, response_code, resp_headers, resp_body)
	)
	var err := req.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		req.queue_free()
		request_failed.emit(url, "HTTPRequest.request failed with error %d" % err)
		return false
	return true


func _on_spatiallm_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		request_failed.emit("spatiallm_layout", "HTTP error result=%d status=%d" % [result, code])
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary:
		var d: Dictionary = parsed
		if d.has("layout") and d["layout"] is Dictionary:
			room_layout_received.emit(d["layout"])
			return
		room_layout_received.emit(d)
	else:
		request_failed.emit("spatiallm_layout", "Expected JSON object response.")


func _on_mapanything_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		request_failed.emit("mapanything_reconstruct", "HTTP error result=%d status=%d" % [result, code])
		return

	var glb_bytes := PackedByteArray()
	# GLB magic bytes "glTF" = 0x67 0x6C 0x54 0x46
	if body.size() >= 4 and body[0] == 0x67 and body[1] == 0x6C and body[2] == 0x54 and body[3] == 0x46:
		glb_bytes = body
	else:
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary and parsed.has("glb_base64"):
			glb_bytes = Marshalls.base64_to_raw(String(parsed["glb_base64"]))

	if glb_bytes.is_empty():
		request_failed.emit("mapanything_reconstruct", "Response did not contain valid GLB data or glb_base64.")
		return

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_buffer(glb_bytes, "", state)
	if err != OK:
		request_failed.emit("mapanything_reconstruct", "GLTFDocument.append_from_buffer failed (%d)." % err)
		return

	var scene_root := doc.generate_scene(state) as Node3D
	if scene_root == null:
		request_failed.emit("mapanything_reconstruct", "GLTFDocument.generate_scene returned null Node3D.")
		return
	room_glb_received.emit(scene_root)


func _on_nim_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		request_failed.emit("nvidia_nim", "HTTP error result=%d status=%d" % [result, code])
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		request_failed.emit("nvidia_nim", "Invalid JSON response from NVIDIA NIM.")
		return
	var d: Dictionary = parsed
	var content_text := ""
	if d.has("choices") and d["choices"] is Array and not d["choices"].is_empty():
		var first: Variant = d["choices"][0]
		if first is Dictionary and first.has("message") and first["message"] is Dictionary:
			content_text = String(first["message"].get("content", ""))
	vlm_analysis_received.emit(content_text, d)

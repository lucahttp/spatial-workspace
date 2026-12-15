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
signal spatial_grounding_received(result: Dictionary)
signal lan_health_checked(ok: bool, capabilities: Dictionary)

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
@export var lan_server_url := ""
@export var lan_api_token := ""
@export var gemini_api_key := ""
@export var gemini_model := "gemini-robotics-er-2-preview"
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
	if cfg.has("lan_server_url"):
		lan_server_url = String(cfg["lan_server_url"]).strip_edges().rstrip("/")
	if cfg.has("lan_api_token"):
		lan_api_token = String(cfg["lan_api_token"]).strip_edges()
	if cfg.has("gemini_api_key"):
		gemini_api_key = String(cfg["gemini_api_key"]).strip_edges()
	if cfg.has("gemini_model") and not String(cfg["gemini_model"]).strip_edges().is_empty():
		gemini_model = String(cfg["gemini_model"]).strip_edges()


func save_config() -> Error:
	var cfg := {
		"spatial_endpoint_url": spatial_endpoint_url,
		"spatial_api_token": spatial_api_token,
		"nim_api_url": nim_api_url,
		"nim_api_key": nim_api_key,
		"nim_model": nim_model,
		"lan_server_url": lan_server_url,
		"lan_api_token": lan_api_token,
		"gemini_api_key": gemini_api_key,
		"gemini_model": gemini_model,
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


func is_lan_server_configured() -> bool:
	return not lan_server_url.is_empty()


func is_gemini_configured() -> bool:
	return not gemini_api_key.is_empty()


## Builds the canonical `xr.observation.v1` keyframe envelope shared by the LAN
## broker and cloud spatial grounders. No secrets are included.
static func build_observation_envelope(
	jpeg_bytes: PackedByteArray,
	camera_pose: Transform3D,
	intrinsics: Dictionary,
	local_tracks: Array = [],
	prompt: String = "",
	tasks: Array = ["detect_3d"]
) -> Dictionary:
	var origin: Vector3 = camera_pose.origin
	var basis: Basis = camera_pose.basis
	var bx: Vector3 = basis.x
	var by: Vector3 = basis.y
	var bz: Vector3 = basis.z
	return {
		"schema": "xr.observation.v1",
		"timestamp_ms": Time.get_ticks_msec(),
		"image_jpeg_base64": Marshalls.raw_to_base64(jpeg_bytes),
		"camera_pose": {
			"origin": [origin.x, origin.y, origin.z],
			"basis_x": [bx.x, bx.y, bx.z],
			"basis_y": [by.x, by.y, by.z],
			"basis_z": [bz.x, bz.y, bz.z],
		},
		"intrinsics": intrinsics.duplicate(true),
		"local_tracks": local_tracks.duplicate(true),
		"prompt": prompt,
		"tasks": tasks.duplicate(),
	}


## Tolerantly parses Gemini Robotics ER 2 (`box_2d` = [ymin, xmin, ymax, xmax],
## `point` = [y, x]) and Qwen3-VL (`bbox_2d` = [x1, y1, x2, y2], `point_2d` =
## [x, y], `bbox_3d`) outputs in 0..1000 coordinates, as JSON strings (with or
## without markdown fences) or already-parsed Variants.
## Canonical output items:
##   {label, bbox_norm: [x1,y1,x2,y2] 0..1, point_norm: [x,y] 0..1,
##    box_3d, confidence, raw}
static func parse_normalized_boxes_1000(raw_input: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_collect_normalized_detections(raw_input, out, 0)
	return out


static func _collect_normalized_detections(raw: Variant, out: Array[Dictionary], depth: int) -> void:
	if depth > 8 or raw == null:
		return
	if raw is String:
		var text: String = raw
		var candidate: String = _extract_json_candidate(text)
		if candidate.is_empty():
			return
		var parsed: Variant = JSON.parse_string(candidate)
		if parsed == null:
			return
		_collect_normalized_detections(parsed, out, depth + 1)
		return
	if raw is Dictionary:
		var d: Dictionary = raw
		if _looks_like_detection(d):
			var det: Dictionary = _detection_from_dict(d)
			if not det.is_empty():
				out.append(det)
			return
		for key in ["detections", "detections_2d", "objects", "objects_3d", "boxes", "items", "results", "predictions", "grounding", "spatial_grounding", "result", "data"]:
			if d.has(key):
				var known_v: Variant = d[key]
				if known_v is Array or known_v is Dictionary or known_v is String:
					var tmp: Array[Dictionary] = []
					_collect_normalized_detections(known_v, tmp, depth + 1)
					if not tmp.is_empty():
						out.append_array(tmp)
						return
		# Raw Gemini generateContent / OpenAI-compatible response wrappers.
		if d.has("candidates") or d.has("choices"):
			var wrapper_text: String = _extract_wrapped_response_text(d)
			if not wrapper_text.is_empty():
				_collect_normalized_detections(wrapper_text, out, depth + 1)
				if not out.is_empty():
					return
		# Fallback: scan arbitrary values for nested detection containers.
		for value in d.values():
			if value is Array or value is Dictionary:
				var tmp_any: Array[Dictionary] = []
				_collect_normalized_detections(value, tmp_any, depth + 1)
				if not tmp_any.is_empty():
					out.append_array(tmp_any)
					return
		return
	if raw is Array:
		var arr: Array = raw
		# Bare numeric 4-array is treated as an xyxy 0..1000 bbox.
		if arr.size() == 4 and _is_numeric_array(arr):
			var bare_dict: Dictionary = {"bbox_2d": arr}
			out.append(_detection_from_dict(bare_dict))
			return
		for element in arr:
			_collect_normalized_detections(element, out, depth + 1)
		return


static func _extract_json_candidate(text: String) -> String:
	var s: String = text.strip_edges()
	if s.begins_with("```"):
		var first_nl: int = s.find("\n")
		if first_nl >= 0:
			s = s.substr(first_nl + 1)
		else:
			s = s.trim_prefix("```json").trim_prefix("```")
	if s.ends_with("```"):
		s = s.substr(0, s.length() - 3)
	s = s.strip_edges()
	if s.is_empty():
		return ""
	var direct: Variant = JSON.parse_string(s)
	if direct != null:
		return s
	var start_arr: int = s.find("[")
	var start_obj: int = s.find("{")
	var start_idx: int = -1
	if start_arr >= 0 and (start_obj < 0 or start_arr < start_obj):
		start_idx = start_arr
	elif start_obj >= 0:
		start_idx = start_obj
	if start_idx < 0:
		return ""
	var end_arr: int = s.rfind("]")
	var end_obj: int = s.rfind("}")
	var end_idx: int = maxi(end_arr, end_obj)
	if end_idx <= start_idx:
		return ""
	return s.substr(start_idx, end_idx - start_idx + 1)


static func _looks_like_detection(d: Dictionary) -> bool:
	for key in ["box_2d", "bbox_2d", "bbox", "box", "point", "point_2d", "point_yx", "bbox_3d", "box_3d"]:
		if d.has(key):
			return true
	return false


static func _is_numeric_array(arr: Array) -> bool:
	for v in arr:
		if not (v is float or v is int):
			return false
	return true


static func _norm_1000(v: Variant) -> float:
	return clampf(float(v), 0.0, 1000.0) / 1000.0


static func _detection_from_dict(d: Dictionary) -> Dictionary:
	var label: String = "object"
	for key in ["label", "name", "text", "category", "class", "tag"]:
		if d.has(key):
			var label_v: Variant = d[key]
			if label_v is String or label_v is StringName:
				var candidate: String = String(label_v).strip_edges()
				if not candidate.is_empty():
					label = candidate
					break
	var confidence: float = 1.0
	for key in ["confidence", "score", "probability"]:
		if d.has(key):
			var conf_v: Variant = d[key]
			if conf_v is float or conf_v is int:
				confidence = clampf(float(conf_v), 0.0, 1.0)
				break
	var bbox_norm: Array = []
	var point_norm: Array = []
	var box_3d: Variant = []

	if d.has("box_2d"):
		var box_v: Variant = d["box_2d"]
		if box_v is Array and (box_v as Array).size() >= 4:
			var arr: Array = box_v
			# Gemini ER 2 order: [ymin, xmin, ymax, xmax].
			var ymin: float = _norm_1000(arr[0])
			var xmin: float = _norm_1000(arr[1])
			var ymax: float = _norm_1000(arr[2])
			var xmax: float = _norm_1000(arr[3])
			bbox_norm = [minf(xmin, xmax), minf(ymin, ymax), maxf(xmin, xmax), maxf(ymin, ymax)]
	elif d.has("bbox_2d"):
		var qbox_v: Variant = d["bbox_2d"]
		if qbox_v is Array and (qbox_v as Array).size() >= 4:
			var qarr: Array = qbox_v
			# Qwen3-VL order: [x1, y1, x2, y2].
			var x1: float = _norm_1000(qarr[0])
			var y1: float = _norm_1000(qarr[1])
			var x2: float = _norm_1000(qarr[2])
			var y2: float = _norm_1000(qarr[3])
			bbox_norm = [minf(x1, x2), minf(y1, y2), maxf(x1, x2), maxf(y1, y2)]
	elif d.has("bbox") or d.has("box"):
		var gbox_v: Variant = d.get("bbox", d.get("box", null))
		if gbox_v is Array and (gbox_v as Array).size() >= 4 and _is_numeric_array(gbox_v as Array):
			var garr: Array = gbox_v
			var gx1: float = _norm_1000(garr[0])
			var gy1: float = _norm_1000(garr[1])
			var gx2: float = _norm_1000(garr[2])
			var gy2: float = _norm_1000(garr[3])
			bbox_norm = [minf(gx1, gx2), minf(gy1, gy2), maxf(gx1, gx2), maxf(gy1, gy2)]

	if d.has("point"):
		var pt_v: Variant = d["point"]
		if pt_v is Array and (pt_v as Array).size() >= 2:
			var parr: Array = pt_v
			# Gemini ER 2 order: [y, x].
			point_norm = [_norm_1000(parr[1]), _norm_1000(parr[0])]
	elif d.has("point_2d"):
		var p2_v: Variant = d["point_2d"]
		if p2_v is Array and (p2_v as Array).size() >= 2:
			var p2arr: Array = p2_v
			# Qwen3-VL order: [x, y].
			point_norm = [_norm_1000(p2arr[0]), _norm_1000(p2arr[1])]
	elif d.has("point_yx"):
		var pyx_v: Variant = d["point_yx"]
		if pyx_v is Array and (pyx_v as Array).size() >= 2:
			var pyxarr: Array = pyx_v
			point_norm = [_norm_1000(pyxarr[1]), _norm_1000(pyxarr[0])]

	if d.has("bbox_3d"):
		var b3_v: Variant = d["bbox_3d"]
		if b3_v is Array or b3_v is Dictionary:
			box_3d = b3_v
	elif d.has("box_3d"):
		var b3b_v: Variant = d["box_3d"]
		if b3b_v is Array or b3b_v is Dictionary:
			box_3d = b3b_v

	return {
		"label": label,
		"bbox_norm": bbox_norm,
		"point_norm": point_norm,
		"box_3d": box_3d,
		"confidence": confidence,
		"raw": d.duplicate(true),
	}


static func _extract_wrapped_response_text(d: Dictionary) -> String:
	var pieces: PackedStringArray = PackedStringArray()
	if d.has("candidates"):
		var cands_v: Variant = d["candidates"]
		if cands_v is Array:
			for cand_v in cands_v:
				if not (cand_v is Dictionary):
					continue
				var cand: Dictionary = cand_v
				var content_v: Variant = cand.get("content", {})
				if not (content_v is Dictionary):
					continue
				var content: Dictionary = content_v
				var parts_v: Variant = content.get("parts", [])
				if not (parts_v is Array):
					continue
				for part_v in parts_v:
					if part_v is Dictionary:
						var part: Dictionary = part_v
						if part.has("text"):
							pieces.append(String(part["text"]))
	if d.has("choices") and pieces.is_empty():
		var choices_v: Variant = d["choices"]
		if choices_v is Array:
			for choice_v in choices_v:
				if not (choice_v is Dictionary):
					continue
				var choice: Dictionary = choice_v
				var msg_v: Variant = choice.get("message", {})
				if msg_v is Dictionary:
					var msg: Dictionary = msg_v
					var content_v: Variant = msg.get("content", "")
					if content_v is String or content_v is Array:
						pieces.append(JSON.stringify(content_v))
	for key in ["text", "output_text", "response"]:
		if pieces.is_empty() and d.has(key) and d[key] is String:
			pieces.append(String(d[key]))
	return "\n".join(pieces)


# --- Offline demo mode ------------------------------------------------------

func is_demo_mode() -> bool:
	return demo_mode


func set_demo_mode(enabled: bool) -> void:
	demo_mode = enabled


# --- Hybrid LAN broker / Gemini Robotics ER 2 grounding ---------------------

func check_lan_server_health() -> bool:
	if demo_mode:
		call_deferred("_emit_demo_lan_health")
		return true
	if not is_lan_server_configured():
		lan_health_checked.emit(false, {})
		request_failed.emit("lan_health", "lan_server_url not configured in user://cloud_ai_config.json.")
		return false
	var headers: PackedStringArray = PackedStringArray([
		"Accept: application/json",
	])
	if not lan_api_token.is_empty():
		headers.append("Authorization: Bearer " + lan_api_token)
	var url: String = lan_server_url.rstrip("/") + "/health"
	var ok_started: bool = _get_json(url, headers, _on_lan_health_response)
	if not ok_started:
		lan_health_checked.emit(false, {})
	return ok_started


func submit_lan_observation(envelope: Dictionary) -> bool:
	if demo_mode:
		call_deferred("_emit_demo_spatial_grounding")
		return true
	if envelope.is_empty():
		request_failed.emit("lan_observe", "Empty observation envelope.")
		return false
	if not is_lan_server_configured():
		request_failed.emit("lan_observe", "lan_server_url not configured in user://cloud_ai_config.json.")
		return false
	var url: String = lan_server_url.rstrip("/") + "/v1/observe"
	return _post_json(url, _lan_headers(), envelope, _on_lan_observe_response)


func query_gemini_spatial_grounding(jpeg_bytes: PackedByteArray, prompt: String, mode: String = "boxes_2d") -> bool:
	if demo_mode:
		call_deferred("_emit_demo_spatial_grounding")
		return true
	if jpeg_bytes.is_empty():
		request_failed.emit("gemini_spatial_grounding", "Empty JPEG image.")
		return false
	if not is_gemini_configured():
		request_failed.emit("gemini_spatial_grounding", "gemini_api_key not configured in user://cloud_ai_config.json.")
		return false

	var mode_key: String = mode.strip_edges().to_lower()
	var effective_prompt: String = prompt.strip_edges()
	if effective_prompt.is_empty():
		match mode_key:
			"points":
				effective_prompt = "Point to the main objects in this image. Return a JSON array of {\"label\": string, \"point\": [y, x]} with coordinates normalized 0..1000."
			"boxes_3d", "3d":
				effective_prompt = "Detect the main objects in this image and return a JSON array of {\"label\": string, \"box_2d\": [ymin, xmin, ymax, xmax], \"bbox_3d\": [...], \"confidence\": float} with 2D coordinates normalized 0..1000."
			_:
				effective_prompt = "Detect the main objects in this image and return a JSON array of {\"label\": string, \"box_2d\": [ymin, xmin, ymax, xmax], \"confidence\": float} with coordinates normalized 0..1000."
	if not effective_prompt.to_lower().contains("json"):
		effective_prompt += "\nRespond only with valid JSON."

	var generation_config: Dictionary = {
		"temperature": 0.1,
		"responseMimeType": "application/json",
	}
	if mode_key == "boxes_2d" or mode_key == "points":
		generation_config["thinkingConfig"] = {
			"thinkingBudget": 0,
			"includeThoughts": false,
		}

	var payload: Dictionary = {
		"contents": [
			{
				"role": "user",
				"parts": [
					{"text": effective_prompt},
					{
						"inline_data": {
							"mime_type": "image/jpeg",
							"data": Marshalls.raw_to_base64(jpeg_bytes),
						},
					},
				],
			},
		],
		"generationConfig": generation_config,
	}

	var headers: PackedStringArray = PackedStringArray([
		"Content-Type: application/json",
		"Accept: application/json",
		"x-goog-api-key: " + gemini_api_key,
	])
	var url: String = "https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent" % gemini_model
	return _post_json(url, headers, payload, _on_gemini_grounding_response.bind(mode_key))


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


func _emit_demo_spatial_grounding() -> void:
	spatial_grounding_received.emit(DemoSimulator.generate_demo_spatial_grounding())


func _emit_demo_lan_health() -> void:
	lan_health_checked.emit(true, {
		"source": "demo://hybrid-lan",
		"demo": true,
		"service": "hybrid-lan-demo",
		"capabilities": {
			"observe": true,
			"grounding_2d": true,
			"grounding_3d": true,
			"scene_graph": true,
		},
	})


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


func _lan_headers() -> PackedStringArray:
	var headers: PackedStringArray = PackedStringArray([
		"Content-Type: application/json",
		"Accept: application/json",
	])
	if not lan_api_token.is_empty():
		headers.append("Authorization: Bearer " + lan_api_token)
	return headers


func _get_json(url: String, headers: PackedStringArray, callback: Callable) -> bool:
	var req := HTTPRequest.new()
	req.timeout = 15.0
	add_child(req)
	req.request_completed.connect(func(result: int, response_code: int, resp_headers: PackedStringArray, resp_body: PackedByteArray) -> void:
		req.queue_free()
		callback.call(result, response_code, resp_headers, resp_body)
	)
	var err: Error = req.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		request_failed.emit(url, "HTTPRequest.request failed with error %d" % err)
		return false
	return true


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


func _on_lan_health_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var ok: bool = result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	var capabilities: Dictionary = {}
	if ok:
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary:
			var d: Dictionary = parsed
			if d.get("capabilities") is Dictionary:
				var caps: Dictionary = d["capabilities"]
				capabilities = caps
			else:
				capabilities = d
		else:
			request_failed.emit("lan_health", "Invalid JSON response from LAN spatial server.")
			lan_health_checked.emit(false, {})
			return
	else:
		request_failed.emit("lan_health", "HTTP error result=%d status=%d" % [result, code])
	lan_health_checked.emit(ok, capabilities)


func _on_lan_observe_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		request_failed.emit("lan_observe", "HTTP error result=%d status=%d" % [result, code])
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		request_failed.emit("lan_observe", "Invalid JSON response from LAN spatial server.")
		return
	var d: Dictionary = parsed
	if d.get("result") is Dictionary and not d.has("schema") and not d.has("ok"):
		var inner: Dictionary = d["result"]
		spatial_grounding_received.emit(inner)
		return
	spatial_grounding_received.emit(d)


func _on_gemini_grounding_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, mode: String) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		request_failed.emit("gemini_spatial_grounding", "HTTP error result=%d status=%d" % [result, code])
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		request_failed.emit("gemini_spatial_grounding", "Invalid JSON response from Gemini.")
		return
	var d: Dictionary = parsed
	var text: String = _extract_wrapped_response_text(d)
	if text.strip_edges().is_empty():
		request_failed.emit("gemini_spatial_grounding", "Gemini response did not contain text content.")
		return
	var detections: Array[Dictionary] = parse_normalized_boxes_1000(text)
	var result_dict: Dictionary = {
		"ok": true,
		"schema": "xr.grounding.v1",
		"source": "gemini",
		"provider": "gemini:" + gemini_model,
		"model": gemini_model,
		"mode": mode,
		"coordinate_convention": "normalized_0_1_xyxy",
		"detections": detections,
		"raw": d,
	}
	spatial_grounding_received.emit(result_dict)

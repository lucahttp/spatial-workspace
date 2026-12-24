class_name SpatialQuickLook
extends RefCounted

signal preview_spawned(record: Dictionary)
signal preview_closed(preview_id: String)
signal pop_out_requested(file_info: Dictionary)
signal web_preview_requested(kind: String, path: String)

const PANEL_SCENE_PATH := "res://scenes/ui/spatial_panel_3d.tscn"
const VOLUME_SCRIPT_PATH := "res://scripts/ui/spatial_volume_3d.gd"
const MESH_LOADER_SCRIPT_PATH := "res://scripts/ui/runtime_mesh_loader.gd"
const WEB_PANEL_SCRIPT_PATH := "res://scripts/ui/spatial_web_panel_3d.gd"
const SPATIAL_AUDIO_SCRIPT_PATH := "res://scripts/audio/spatial_audio.gd"

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const OverflowMenuScript := preload("res://scripts/ui/spatial_overflow_menu.gd")
const PREVIEW_TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0) # TEXT_PRIMARY
const PREVIEW_TEXT_SECONDARY := Color(0.6039, 0.5804, 0.6510, 1.0) # TEXT_MUTED_AA

const AUDIO_EXTENSIONS := ["mp3", "wav", "ogg", "flac", "m4a", "opus", "aac"]
const VIDEO_EXTENSIONS := ["mp4", "webm", "m4v", "mov", "mkv", "avi", "ogv"]
const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "gif", "bmp", "tga", "psd", "webp", "svg"]
const CODE_EXTENSIONS := ["gd", "gdscript", "js", "jsx", "ts", "tsx", "py", "pyi", "rb", "rs", "c", "cpp", "h", "hpp", "cs", "java", "kt", "go", "swift", "php", "sh", "bat", "ps1", "sql", "html", "htm", "css", "scss", "less", "json", "jsonc", "json5", "yaml", "yml", "toml", "ini", "cfg", "conf", "md", "markdown", "tsv", "csv"]
const MODEL_EXTENSIONS := ["glb", "gltf", "obj", "fbx", "dae", "stl", "ply", "3ds", "abc", "x3d", "wrl"]
const SPECIAL_EXTENSIONS := ["openscad", "scad", "parquet", "pdf"]

const MIME_CATEGORY_IMAGE := "image"
const MIME_CATEGORY_VIDEO := "video"
const MIME_CATEGORY_AUDIO := "audio"
const MIME_CATEGORY_FOLDER := "folder"
const MIME_CATEGORY_OPENSCAD := "openscad"
const MIME_CATEGORY_3D_MODEL := "3d_model"
const MIME_CATEGORY_TEXT := "text"
const MIME_CATEGORY_JSON := "json"
const MIME_CATEGORY_MARKDOWN := "markdown"
const MIME_CATEGORY_CODE := "code"
const MIME_CATEGORY_CSV := "csv"
const MIME_CATEGORY_TABLE := "table"
const MIME_CATEGORY_PARQUET := "parquet"
const MIME_CATEGORY_PDF := "pdf"
const MIME_CATEGORY_UNKNOWN := "unknown"

const DEFAULT_SIDECAR_URL := "http://127.0.0.1:4120"

var _host_3d: Node3D
var _registry: Object
var _sidecar_url: String
var _next_preview_id: int
var _active_previews: Array[Dictionary]
var _panel_scene: PackedScene
var _mesh_loader_script: GDScript
var _volume_script: GDScript
var _web_panel_script: GDScript
var _spatial_audio_script: GDScript
var _status_nodes: Dictionary

func _init() -> void:
	_host_3d = null
	_registry = null
	_sidecar_url = DEFAULT_SIDECAR_URL
	_next_preview_id = 1
	_active_previews = []
	_panel_scene = null
	_mesh_loader_script = null
	_volume_script = null
	_web_panel_script = null
	_spatial_audio_script = null
	_status_nodes = {}

func configure(host_3d: Node3D, registry: Object = null, sidecar_url: String = DEFAULT_SIDECAR_URL) -> void:
	_host_3d = host_3d
	_registry = registry
	_sidecar_url = sidecar_url.strip_edges()
	if _sidecar_url.is_empty():
		_sidecar_url = DEFAULT_SIDECAR_URL
	_load_panel_scene()
	_load_optional_scripts()


func _load_panel_scene() -> void:
	if not ResourceLoader.exists(PANEL_SCENE_PATH):
		print("[QuickLook] Panel scene not found at %s" % PANEL_SCENE_PATH)
		return
	_panel_scene = load(PANEL_SCENE_PATH)
	if _panel_scene == null:
		print("[QuickLook] Failed to load panel scene")


func _load_optional_scripts() -> void:
	if ResourceLoader.exists(MESH_LOADER_SCRIPT_PATH):
		_mesh_loader_script = load(MESH_LOADER_SCRIPT_PATH) as GDScript
	if ResourceLoader.exists(VOLUME_SCRIPT_PATH):
		_volume_script = load(VOLUME_SCRIPT_PATH) as GDScript
	if ResourceLoader.exists(WEB_PANEL_SCRIPT_PATH):
		_web_panel_script = load(WEB_PANEL_SCRIPT_PATH) as GDScript
	if ResourceLoader.exists(SPATIAL_AUDIO_SCRIPT_PATH):
		_spatial_audio_script = load(SPATIAL_AUDIO_SCRIPT_PATH) as GDScript


static func _decode_image_from_bytes(bytes: PackedByteArray) -> Image:
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) == OK:
		return img
	if img.load_jpg_from_buffer(bytes) == OK:
		return img
	if img.load_webp_from_buffer(bytes) == OK:
		return img
	if img.load_bmp_from_buffer(bytes) == OK:
		return img
	if img.load_svg_from_buffer(bytes) == OK:
		return img
	return null


func _start_http_get(url: String, callback: Callable) -> void:
	var request := HTTPRequest.new()
	_add_request(request, callback)
	if request.is_inside_tree():
		request.request(url, PackedStringArray(["User-Agent: SpatialWorkspaceXR/1.0"]), HTTPClient.METHOD_GET, "")
	else:
		request.queue_free()
		callback.call_deferred(false, PackedByteArray(), "not_in_tree")


func _start_http_post(url: String, body: String, callback: Callable) -> void:
	var request := HTTPRequest.new()
	_add_request(request, callback)
	var headers := PackedStringArray(["Content-Type: application/json", "User-Agent: SpatialWorkspaceXR/1.0"])
	if request.is_inside_tree():
		request.request(url, headers, HTTPClient.METHOD_POST, body)
	else:
		request.queue_free()
		callback.call_deferred(false, PackedByteArray(), "not_in_tree")


func _add_request(request: HTTPRequest, callback: Callable) -> void:
	request.timeout = 15
	request.request_completed.connect(func(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
		var ok := result == 0 and response_code >= 200 and response_code < 300
		var error := ""
		if not ok:
			if result != 0:
				error = "network_error"
			else:
				error = "http_%d" % response_code
		callback.call_deferred(ok, body, error)
		request.queue_free()
	)
	_host_3d.add_child(request)


func _script_has_method(script_obj: Variant, method_name: String) -> bool:
	if not (script_obj is Script):
		return false
	for m in (script_obj as Script).get_script_method_list():
		if m is Dictionary and String((m as Dictionary).get("name", "")) == method_name:
			return true
	return false


func _play_interaction_sound(kind: String) -> void:
	if _spatial_audio_script == null or _host_3d == null or not is_instance_valid(_host_3d):
		return
	var static_func := ""
	match kind:
		"panel_open": static_func = "play_chime"
		"panel_close": static_func = "play_click"
		"pop_out": static_func = "play_undock"
		"button_hover": static_func = "play_click"
		_:
			return
	if _script_has_method(_spatial_audio_script, static_func):
		var tree: SceneTree = _host_3d.get_tree() if _host_3d.is_inside_tree() else null
		if tree != null:
			_spatial_audio_script.call(static_func, tree, _host_3d.global_position)


func _is_url(path: String) -> bool:
	var lower := path.to_lower()
	return lower.begins_with("http://") or lower.begins_with("https://")


# --- URL preview ------------------------------------------------------------

func _preview_url(record: Dictionary, url: String, options: Dictionary) -> Dictionary:
	var lower := url.to_lower()
	if lower.begins_with("https://commons.wikimedia.org") or lower.begins_with("https://upload.wikimedia.org"):
		return _preview_wikimedia_url(record, url, options)
	if lower.begins_with("https://github.com") or lower.begins_with("https://gitlab.com"):
		return _preview_git_url(record, url, options)
	if lower.begins_with("https://") and (lower.ends_with(".scad") or lower.contains(".scad?")):
		return _preview_openscad_url(record, url, options)
	return _preview_generic_url(record, url, options)


func _preview_wikimedia_url(record: Dictionary, url: String, options: Dictionary) -> Dictionary:
	var panel := _spawn_panel(record, str(record["title"]), "Wikimedia Commons", options)
	if panel == null:
		return _failed_record(url, MIME_CATEGORY_IMAGE, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(url, MIME_CATEGORY_IMAGE, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, str(record["title"]), url)
	var status_lbl := Label.new()
	status_lbl.text = "Descargando imagen..."
	status_lbl.add_theme_font_size_override("font_size", 15)
	column.add_child(status_lbl)
	_start_http_get(url, func(ok: bool, body: PackedByteArray, error: String) -> void:
		if not is_instance_valid(column):
			return
		if is_instance_valid(status_lbl):
			status_lbl.queue_free()
		if not ok:
			var err_lbl := Label.new()
			err_lbl.text = "Error descargando imagen: %s" % error
			column.add_child(err_lbl)
			return
		var img: Image = _decode_image_from_bytes(body)
		if img == null:
			var bad_lbl := Label.new()
			bad_lbl.text = "Formato de imagen no soportado"
			column.add_child(bad_lbl)
			return
		var texture: ImageTexture = ImageTexture.create_from_image(img)
		_build_image_view(column, texture)
	)
	_register_preview(record)
	return record


func _preview_git_url(record: Dictionary, url: String, options: Dictionary) -> Dictionary:
	var panel := _spawn_panel(record, record["title"], url, options)
	if panel == null:
		return _failed_record(url, MIME_CATEGORY_TEXT, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(url, MIME_CATEGORY_TEXT, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], url)
	var status := Label.new()
	status.text = "Cargando..."
	status.add_theme_font_size_override("font_size", 16)
	column.add_child(status)
	_register_preview(record)
	var raw_url := _git_raw_url(url)
	_start_http_get(raw_url, func(ok: bool, body: PackedByteArray, error: String) -> void:
		if not ok:
			if is_instance_valid(status):
				status.text = "Fallo: " + error
			return
		var text := body.get_string_from_utf8()
		if is_instance_valid(status):
			status.queue_free()
		_build_text_view(column, text, true)
	)
	return record


func _preview_generic_url(record: Dictionary, url: String, options: Dictionary) -> Dictionary:
	var panel := _spawn_panel(record, record["title"], url, options)
	if panel == null:
		return _failed_record(url, MIME_CATEGORY_UNKNOWN, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(url, MIME_CATEGORY_UNKNOWN, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], url)
	var open_browser_cb: Callable = func() -> void: OS.shell_open(url)
	_set_preview_overflow_actions(content, [
		{"id": "open_browser", "label": "Abrir en navegador", "callback": open_browser_cb},
	])
	_register_preview(record)
	return record


func _preview_openscad_url(record: Dictionary, url: String, options: Dictionary) -> Dictionary:
	return _preview_openscad_source(record, url, options, url)


# --- Local file preview -----------------------------------------------------

func _preview_local_image(record: Dictionary, path: String, options: Dictionary) -> Dictionary:
	var img: Image = Image.load_from_file(path)
	if img == null:
		return _failed_record(path, MIME_CATEGORY_IMAGE, "load_failed", "No se pudo cargar la imagen")
	var texture: ImageTexture = ImageTexture.create_from_image(img)
	if texture == null:
		return _failed_record(path, MIME_CATEGORY_IMAGE, "texture_failed", "No se pudo crear la textura")
	var panel := _spawn_panel(record, str(record["title"]), path, options)
	if panel == null:
		return _failed_record(path, MIME_CATEGORY_IMAGE, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(path, MIME_CATEGORY_IMAGE, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], path)
	_build_image_view(column, texture)
	_register_preview(record)
	return record


func _preview_local_audio(record: Dictionary, path: String, options: Dictionary) -> Dictionary:
	var panel := _spawn_panel(record, record["title"], path, options)
	if panel == null:
		return _failed_record(path, MIME_CATEGORY_AUDIO, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(path, MIME_CATEGORY_AUDIO, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], path)
	var player := AudioStreamPlayer.new()
	var stream := AudioStreamOggVorbis.new()
	stream.data = FileAccess.get_file_as_bytes(path)
	player.stream = stream
	player.autoplay = false
	_host_3d.add_child(player)
	_build_audio_playback(content, column, player)
	_register_preview(record)
	return record


func _build_audio_playback(content: Control, column: VBoxContainer, player: AudioStreamPlayer) -> void:
	var controls := HBoxContainer.new()
	controls.name = "AudioControls"
	column.add_child(controls)
	var toggle_btn := Button.new()
	toggle_btn.name = "AudioToggleButton"
	toggle_btn.text = "▶ Reproducir"
	toggle_btn.tooltip_text = "Reproducir"
	toggle_btn.custom_minimum_size = Vector2(200.0, 72.0)
	toggle_btn.focus_mode = Control.FOCUS_ALL
	VisionOSThemeScript.enforce_button_ergonomics(toggle_btn)
	controls.add_child(toggle_btn)
	var sync_fn := func() -> void: _sync_audio_toggle(toggle_btn, player)
	toggle_btn.pressed.connect(func() -> void:
		if not is_instance_valid(player):
			return
		if player.playing:
			player.stream_paused = not player.stream_paused
		else:
			player.stream_paused = false
			player.play()
		sync_fn.call()
	)
	player.finished.connect(func() -> void:
		if is_instance_valid(player):
			player.stream_paused = false
		sync_fn.call()
	)
	sync_fn.call()
	var stop_audio_cb: Callable = func() -> void:
		if is_instance_valid(player):
			player.stop()
			player.stream_paused = false
		sync_fn.call()
	_set_preview_overflow_actions(content, [
		{"id": "stop_audio", "label": "■ Detener", "callback": stop_audio_cb},
	])


func _sync_audio_toggle(btn: Button, player: AudioStreamPlayer) -> void:
	if btn == null or not is_instance_valid(btn) or player == null or not is_instance_valid(player):
		return
	var active: bool = player.playing and not player.stream_paused
	btn.text = "⏸ Pausar" if active else "▶ Reproducir"
	btn.tooltip_text = "Pausar" if active else "Reproducir"


func _preview_local_model(record: Dictionary, path: String, options: Dictionary) -> Dictionary:
	return _preview_3d_model(record, path, options)


func _preview_local_openscad(record: Dictionary, path: String, options: Dictionary) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return _failed_record(path, MIME_CATEGORY_OPENSCAD, "empty_file", "Archivo vacio")
	var code := bytes.get_string_from_utf8()
	return _preview_openscad_source(record, path, options, code)


func _preview_local_text(record: Dictionary, path: String, options: Dictionary) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return _failed_record(path, record["kind"], "empty_file", "Archivo vacio")
	if bytes.size() > MAX_TEXT_BYTES:
		bytes = bytes.slice(0, MAX_TEXT_BYTES)
	var text := bytes.get_string_from_utf8()
	return _preview_text_payload(record, text, options)


func _preview_bytes_payload(record: Dictionary, bytes: PackedByteArray, options: Dictionary) -> Dictionary:
	if record["kind"] == MIME_CATEGORY_IMAGE:
		return _preview_image_bytes(record, bytes, options)
	if record["kind"] == MIME_CATEGORY_AUDIO:
		return _preview_audio_bytes(record, bytes, options)
	if record["kind"] == MIME_CATEGORY_3D_MODEL:
		return _preview_model_bytes(record, bytes, options)
	if record["kind"] == MIME_CATEGORY_OPENSCAD:
		var code := bytes.get_string_from_utf8()
		return _preview_openscad_source(record, record["source"], options, code)
	var text := bytes.get_string_from_utf8()
	return _preview_text_payload(record, text, options)


func _preview_text_payload(record: Dictionary, text: String, options: Dictionary) -> Dictionary:
	var panel := _spawn_panel(record, record["title"], record["subtitle"], options)
	if panel == null:
		return _failed_record(record["source"], record["kind"], "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(record["source"], record["kind"], "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], record["subtitle"])
	match record["kind"]:
		MIME_CATEGORY_MARKDOWN:
			_build_markdown_view(column, text)
		MIME_CATEGORY_CSV, MIME_CATEGORY_TABLE:
			var rows := parse_csv_rows(text, int(options.get("max_rows", MAX_TABLE_ROWS)))
			_build_table_view(column, rows, int(options.get("max_rows", MAX_TABLE_ROWS)))
		MIME_CATEGORY_JSON:
			_build_json_view(column, text)
		_:
			_build_text_view(column, text, record["kind"] == MIME_CATEGORY_CODE)
	_register_preview(record)
	return record


func _preview_image_bytes(record: Dictionary, bytes: PackedByteArray, options: Dictionary) -> Dictionary:
	var image: Image = _decode_image_from_bytes(bytes)
	if image == null:
		return _failed_record(str(record["source"]), MIME_CATEGORY_IMAGE, "decode_failed", "No se pudo decodificar la imagen")
	var texture := ImageTexture.create_from_image(image)
	if texture == null:
		return _failed_record(record["source"], MIME_CATEGORY_IMAGE, "texture_failed", "No se pudo crear la textura")
	var panel := _spawn_panel(record, record["title"], record["subtitle"], options)
	if panel == null:
		return _failed_record(record["source"], MIME_CATEGORY_IMAGE, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(record["source"], MIME_CATEGORY_IMAGE, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], record["subtitle"])
	_build_image_view(column, texture)
	_register_preview(record)
	return record


func _preview_audio_bytes(record: Dictionary, bytes: PackedByteArray, options: Dictionary) -> Dictionary:
	var panel := _spawn_panel(record, record["title"], record["subtitle"], options)
	if panel == null:
		return _failed_record(record["source"], MIME_CATEGORY_AUDIO, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(record["source"], MIME_CATEGORY_AUDIO, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], record["subtitle"])
	var player := AudioStreamPlayer.new()
	var stream := AudioStreamOggVorbis.new()
	stream.data = bytes
	player.stream = stream
	player.autoplay = false
	_host_3d.add_child(player)
	_build_audio_playback(content, column, player)
	_register_preview(record)
	return record


func set_sidecar_url(url: String) -> void:
	if url.is_empty():
		_sidecar_url = DEFAULT_SIDECAR_URL
	else:
		_sidecar_url = url

func get_active_previews() -> Array[Dictionary]:
	var valid: Array[Dictionary] = []
	var cleanup_indices: Array[int] = []
	for i in range(_active_previews.size()):
		var rec: Dictionary = _active_previews[i]
		var ok := true
		if rec.has("preview_node"):
			var n: Node = rec["preview_node"]
			if n == null or not is_instance_valid(n):
				ok = false
		if ok:
			valid.append(_safe_preview_record_copy(rec))
		else:
			cleanup_indices.append(i)
	for idx in range(cleanup_indices.size() - 1, -1, -1):
		_active_previews.remove_at(cleanup_indices[idx])
	return valid

func _safe_preview_record_copy(record: Dictionary) -> Dictionary:
	var safe: Dictionary = {}
	for key in record:
		var val: Variant = record[key]
		if val is Node:
			var n: Node = val
			if n != null and is_instance_valid(n):
				if n.has_method("to_dictionary"):
					var node_dict: Variant = n.call("to_dictionary")
					if node_dict is Dictionary:
						safe[key] = node_dict
					else:
						safe[key] = n.get_class()
				else:
					safe[key] = n.get_class()
			else:
				safe[key] = null
		elif val is Array:
			var arr_copy: Array = []
			var v_arr: Array = val
			for item in v_arr:
				if item is Node:
					var item_n: Node = item
					if item_n != null and is_instance_valid(item_n):
						arr_copy.append(item_n.get_class())
					else:
						arr_copy.append(null)
				else:
					arr_copy.append(item)
			safe[key] = arr_copy
		else:
			safe[key] = val
	return safe

func close_preview(preview_id: String) -> bool:
	var found_index := -1
	var found_record: Dictionary = {}
	for i in range(_active_previews.size()):
		var rec: Dictionary = _active_previews[i]
		var id_val: Variant = rec.get("preview_id", "")
		if id_val is String and id_val == preview_id:
			found_index = i
			found_record = rec.duplicate()
			break
	if found_index == -1:
		return false
	_active_previews.remove_at(found_index)
	var removed: Dictionary = found_record
	var target_node: Variant = removed.get("node", removed.get("preview_node", null))
	if target_node is Node and is_instance_valid(target_node as Node):
		var n: Node = target_node as Node
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
		n.queue_free()
	_play_interaction_sound("panel_close")
	preview_closed.emit(preview_id)
	return true

func _next_id() -> String:
	var id := str("ql_", _next_preview_id)
	_next_preview_id += 1
	return id


# --- Static helpers ---------------------------------------------------------

## Returns the preview category for a path or URL.
##
## `mime_hint` wins over the file extension when it is recognised, so callers
## that already know the MIME type do not have to duplicate the table.
static func classify_file(path_or_url: String, mime_hint: String = "") -> String:
	var clean := _clean_path(path_or_url)
	if clean.is_empty():
		return MIME_CATEGORY_UNKNOWN

	var mime := mime_hint.strip_edges().to_lower()
	if not mime.is_empty():
		var by_mime := _category_for_mime(mime)
		if by_mime != MIME_CATEGORY_UNKNOWN:
			return by_mime

	var ext := _extension_of(clean)
	if not ext.is_empty():
		var by_ext := _category_for_extension(ext)
		if by_ext != MIME_CATEGORY_UNKNOWN:
			return by_ext

	if clean.ends_with("/"):
		return MIME_CATEGORY_FOLDER
	if DirAccess.dir_exists_absolute(clean):
		return MIME_CATEGORY_FOLDER
	return MIME_CATEGORY_UNKNOWN


static func _category_for_mime(mime: String) -> String:
	if mime.begins_with("image/"):
		return MIME_CATEGORY_IMAGE
	if mime.begins_with("video/"):
		return MIME_CATEGORY_VIDEO
	if mime.begins_with("audio/"):
		return MIME_CATEGORY_AUDIO
	if mime == "text/markdown" or mime == "text/x-markdown":
		return MIME_CATEGORY_MARKDOWN
	if mime == "text/csv":
		return MIME_CATEGORY_CSV
	if mime == "text/tab-separated-values":
		return MIME_CATEGORY_TABLE
	if mime == "application/json" or mime.ends_with("+json"):
		return MIME_CATEGORY_JSON
	if mime == "application/pdf":
		return MIME_CATEGORY_PDF
	if mime == "application/x-parquet" or mime == "application/parquet":
		return MIME_CATEGORY_PARQUET
	if mime == "application/x-openscad" or mime == "text/x-scad":
		return MIME_CATEGORY_OPENSCAD
	if mime == "model/gltf+json" or mime == "model/gltf-binary":
		return MIME_CATEGORY_3D_MODEL
	if mime == "model/obj" or mime == "model/stl":
		return MIME_CATEGORY_3D_MODEL
	if mime.begins_with("text/"):
		return MIME_CATEGORY_TEXT
	return MIME_CATEGORY_UNKNOWN


static func _category_for_extension(ext: String) -> String:
	if ext == "scad" or ext == "openscad":
		return MIME_CATEGORY_OPENSCAD
	if ext == "parquet":
		return MIME_CATEGORY_PARQUET
	if ext == "pdf":
		return MIME_CATEGORY_PDF
	if ext == "md" or ext == "markdown":
		return MIME_CATEGORY_MARKDOWN
	if ext == "csv":
		return MIME_CATEGORY_CSV
	if ext == "tsv":
		return MIME_CATEGORY_TABLE
	if ext == "json":
		return MIME_CATEGORY_JSON
	if ext == "txt" or ext == "log" or ext == "text" or ext == "rst":
		return MIME_CATEGORY_TEXT
	if ext in AUDIO_EXTENSIONS:
		return MIME_CATEGORY_AUDIO
	if ext in VIDEO_EXTENSIONS:
		return MIME_CATEGORY_VIDEO
	if ext in IMAGE_EXTENSIONS:
		return MIME_CATEGORY_IMAGE
	if ext in MODEL_EXTENSIONS:
		return MIME_CATEGORY_3D_MODEL
	if ext in CODE_EXTENSIONS:
		return MIME_CATEGORY_CODE
	return MIME_CATEGORY_UNKNOWN


static func _clean_path(path_or_url: String) -> String:
	var clean := path_or_url.strip_edges()
	var cut := clean.find("?")
	if cut != -1:
		clean = clean.substr(0, cut)
	cut = clean.find("#")
	if cut != -1:
		clean = clean.substr(0, cut)
	return clean


static func _extension_of(path_or_url: String) -> String:
	var clean := _clean_path(path_or_url)
	var slash := clean.rfind("/")
	if slash != -1:
		clean = clean.substr(slash + 1)
	var dot := clean.rfind(".")
	if dot <= 0:
		return ""
	return clean.substr(dot + 1).to_lower()


static func _basename_from_path(path_or_url: String, is_url: bool) -> String:
	var clean := _clean_path(path_or_url)
	var slash := clean.rfind("/")
	if slash != -1:
		clean = clean.substr(slash + 1)
	if clean.is_empty():
		return "preview"
	return clean


## Converts a small Markdown subset into BBCode for RichTextLabel.
static func markdown_to_bbcode(md: String) -> String:
	var out: Array[String] = []
	var in_code := false
	var code_lines: Array[String] = []
	for raw_line in md.split("\n"):
		var line := str(raw_line)
		var trimmed := line.strip_edges()
		if trimmed.begins_with("```"):
			if in_code:
				out.append("[code]" + "\n".join(code_lines) + "[/code]")
				code_lines.clear()
				in_code = false
			else:
				in_code = true
			continue
		if in_code:
			code_lines.append(line)
			continue
		out.append(_markdown_line_to_bbcode(line))
	if in_code and not code_lines.is_empty():
		out.append("[code]" + "\n".join(code_lines) + "[/code]")
	return "\n".join(out)


static func _markdown_line_to_bbcode(line: String) -> String:
	var trimmed := line.strip_edges()
	if trimmed.is_empty():
		return ""
	if trimmed.begins_with("### "):
		return "[b][font_size=22]" + _inline_markdown(trimmed.substr(4)) + "[/font_size][/b]"
	if trimmed.begins_with("## "):
		return "[b][font_size=26]" + _inline_markdown(trimmed.substr(3)) + "[/font_size][/b]"
	if trimmed.begins_with("# "):
		return "[b][font_size=30]" + _inline_markdown(trimmed.substr(2)) + "[/font_size][/b]"
	if trimmed.begins_with("- ") or trimmed.begins_with("* "):
		return "• " + _inline_markdown(trimmed.substr(2))
	if trimmed.begins_with("> "):
		return "[i]" + _inline_markdown(trimmed.substr(2)) + "[/i]"
	return _inline_markdown(line)


static func _inline_markdown(text: String) -> String:
	var out := text
	out = _replace_regex(out, "!\\[([^\\]]*)\\]\\(([^)\\s]+)\\)", "[img]$2[/img]")
	out = _replace_regex(out, "\\[([^\\]]+)\\]\\(([^)\\s]+)\\)", "[url=$2]$1[/url]")
	out = _replace_regex(out, "```([^`]*)```", "[code]$1[/code]")
	out = _replace_regex(out, "`([^`]+)`", "[code]$1[/code]")
	out = _replace_regex(out, "\\*\\*([^*]+)\\*\\*", "[b]$1[/b]")
	out = _replace_regex(out, "__([^_]+)__", "[b]$1[/b]")
	out = _replace_regex(out, "(?<!\\*)\\*([^*\\n]+)\\*(?!\\*)", "[i]$1[/i]")
	out = _replace_regex(out, "(?<!_)_([^_\\n]+)_(?!_)", "[i]$1[/i]")
	return out


static func _replace_regex(text: String, pattern: String, replacement: String) -> String:
	var regex := RegEx.new()
	var err := regex.compile(pattern)
	if err != OK:
		return text
	return regex.sub(text, replacement, true)


## Parses CSV or TSV text into an array of rows of cells.
##
## Quoted cells may contain the delimiter and doubled quotes are unescaped.
static func parse_csv_rows(csv_text: String, max_rows: int = 80) -> Array:
	var rows: Array = []
	if csv_text.is_empty():
		return rows
	var delimiter := _detect_delimiter(csv_text)
	var current: Array[String] = []
	var cell := ""
	var in_quotes := false
	var index := 0
	var length := csv_text.length()
	while index < length:
		var ch := csv_text.substr(index, 1)
		if in_quotes:
			if ch == "\"":
				if index + 1 < length and csv_text.substr(index + 1, 1) == "\"":
					cell += "\""
					index += 2
					continue
				in_quotes = false
				index += 1
				continue
			cell += ch
			index += 1
			continue
		if ch == "\"":
			in_quotes = true
			index += 1
			continue
		if ch == delimiter:
			current.append(cell)
			cell = ""
			index += 1
			continue
		if ch == "\r":
			index += 1
			continue
		if ch == "\n":
			current.append(cell)
			cell = ""
			rows.append(current)
			current = []
			index += 1
			continue
		cell += ch
		index += 1
	if not cell.is_empty() or not current.is_empty():
		current.append(cell)
		rows.append(current)
	if max_rows > 0 and rows.size() > max_rows:
		rows = rows.slice(0, max_rows)
	return rows


static func _detect_delimiter(csv_text: String) -> String:
	var first_line := csv_text.split("\n")[0] if not csv_text.split("\n").is_empty() else ""
	var counts := {
		",": first_line.count(","),
		";": first_line.count(";"),
		"\t": first_line.count("\t"),
	}
	var best := ","
	var best_count := -1
	for key in counts:
		var count: int = counts[key]
		if count > best_count:
			best_count = count
			best = str(key)
	if best_count <= 0:
		return ","
	return best


# --- Preview entry points ---------------------------------------------------

const ARC_RADIUS := 1.25
const ARC_SPACING_DEG := 24.0
const PREVIEW_HEIGHT := 1.15
const DEFAULT_PANEL_SIZE := Vector2(0.94, 0.58)
const TEXT_PANEL_SIZE := Vector2(0.94, 0.64)
const IMAGE_PANEL_SIZE := Vector2(0.86, 0.68)
const DEFAULT_ACCENT := Color(0.86, 0.90, 0.96, 1.0)
const MAX_TEXT_BYTES := 262144
const MAX_TABLE_ROWS := 80
const REGISTRY_APP_ID := "mcp.quick_look"


## Previews a file that lives on disk or behind an http(s) URL.
##
## `options` accepts "mime", "title", "subtitle", "size" (Vector2 in meters),
## "max_rows" (CSV row limit) and "accent" (Color used by 3D previews).
func preview_file(path_or_url: String, options: Dictionary = {}) -> Dictionary:
	var target := path_or_url.strip_edges()
	if target.is_empty():
		return _failed_record("", MIME_CATEGORY_UNKNOWN, "empty_path", "Ruta vacia")
	var mime_hint := String(options.get("mime", ""))
	var category := classify_file(target, mime_hint)
	var title := String(options.get("title", ""))
	if title.is_empty():
		title = _basename_from_path(target, _is_url(target))
	var record := _make_record(target, category, title, options)
	if category == MIME_CATEGORY_PDF or category == MIME_CATEGORY_VIDEO:
		return _preview_in_web_panel(record, target, category, options)
	if _is_url(target):
		return _preview_url(record, target, options)
	match category:
		MIME_CATEGORY_IMAGE:
			return _preview_local_image(record, target, options)
		MIME_CATEGORY_AUDIO:
			return _preview_local_audio(record, target, options)
		MIME_CATEGORY_3D_MODEL:
			return _preview_local_model(record, target, options)
		MIME_CATEGORY_OPENSCAD:
			return _preview_local_openscad(record, target, options)
		MIME_CATEGORY_FOLDER:
			return preview_folder(target, [], options)
		MIME_CATEGORY_PDF:
			return _preview_local_web_media(record, target, "pdf", options)
		MIME_CATEGORY_VIDEO:
			return _preview_local_web_media(record, target, "video", options)
		MIME_CATEGORY_TEXT, MIME_CATEGORY_MARKDOWN, MIME_CATEGORY_CODE, MIME_CATEGORY_CSV, MIME_CATEGORY_TABLE, MIME_CATEGORY_JSON:
			return _preview_local_text(record, target, options)
		_:
			return _preview_local_binary(record, target, options)


## Delegates PDF and Video previews to the real SpatialWebPanel3D
## (Android PdfRenderer / MediaPlayer / WebView, desktop fallback UI).
func _preview_in_web_panel(record: Dictionary, target: String, category: String, _options: Dictionary) -> Dictionary:
	if _web_panel_script == null and ResourceLoader.exists(WEB_PANEL_SCRIPT_PATH):
		_web_panel_script = load(WEB_PANEL_SCRIPT_PATH) as GDScript
	web_preview_requested.emit(category, target)
	if _web_panel_script == null or _host_3d == null:
		return _failed_record(target, category, "no_web_panel", "SpatialWebPanel3D no disponible para %s" % category)
	var panel_v: Variant = _web_panel_script.new()
	if not (panel_v is Node3D):
		return _failed_record(target, category, "no_web_panel", "No se pudo instanciar SpatialWebPanel3D")
	var panel: Node3D = panel_v as Node3D
	panel.name = "QuickLookWebPanel"
	_host_3d.add_child(panel)
	_place_node(panel, _active_previews.size())
	var title: String = str(record.get("title", ""))
	if title.is_empty():
		title = _basename_from_path(target, _is_url(target))
	var handed_off: bool = false
	if category == MIME_CATEGORY_PDF:
		if _is_url(target):
			if panel.has_method("load_url"):
				panel.call("load_url", target, title)
				handed_off = true
		elif panel.has_method("open_pdf"):
			var opened_v: Variant = panel.call("open_pdf", target, title)
			handed_off = bool(opened_v) if opened_v is bool else true
	elif category == MIME_CATEGORY_VIDEO:
		if panel.has_method("play_video"):
			panel.call("play_video", target, title)
			handed_off = true
		elif panel.has_method("load_url"):
			panel.call("load_url", target, title)
			handed_off = true
	if not handed_off:
		if panel.get_parent() != null:
			panel.get_parent().remove_child(panel)
		panel.queue_free()
		return _failed_record(target, category, "web_panel_failed", "SpatialWebPanel3D no pudo abrir %s" % target)
	record["node"] = panel
	record["metadata"] = {"web_panel": true, "mode": category}
	_register_preview(record)
	return record


## Previews in memory content. `content_or_bytes` accepts a String (text) or a
## PackedByteArray (binary payload).
func preview_buffer(filename: String, content_or_bytes: Variant, options: Dictionary = {}) -> Dictionary:
	var name := filename.strip_edges()
	if name.is_empty():
		return _failed_record("", MIME_CATEGORY_UNKNOWN, "empty_name", "Nombre vacio")
	var mime_hint := String(options.get("mime", ""))
	var category := classify_file(name, mime_hint)
	var title := String(options.get("title", ""))
	if title.is_empty():
		title = _basename_from_path(name, false)
	var record := _make_record(name, category, title, options)
	if content_or_bytes is String:
		return _preview_text_payload(record, content_or_bytes, options)
	if content_or_bytes is PackedByteArray:
		return _preview_bytes_payload(record, content_or_bytes, options)
	return _failed_record(name, category, "unsupported_payload", "Tipo de contenido no soportado")


## Previews a folder with the given entries. Each entry may be a String or a
## Dictionary with "name", "path" and "size" keys.
func preview_folder(dir_path: String, entries: Array = [], options: Dictionary = {}) -> Dictionary:
	var target := dir_path.strip_edges()
	var title := String(options.get("title", ""))
	if title.is_empty():
		title = _basename_from_path(target, false)
		if title.is_empty() or title == "preview":
			title = "Carpeta"
	var record := _make_record(target, MIME_CATEGORY_FOLDER, title, options)
	var rows: Array = []
	for entry in entries:
		var row := _folder_row(entry)
		if not row.is_empty():
			rows.append(row)
	if rows.is_empty() and not target.is_empty():
		rows = _read_folder_entries(target)
	var panel := _spawn_panel(record, title, "Carpeta", options)
	if panel == null:
		return _failed_record(target, MIME_CATEGORY_FOLDER, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(target, MIME_CATEGORY_FOLDER, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, title, target)
	_build_folder_list(column, rows)
	_register_preview(record)
	return record


## Searches the web for images and previews the result grid.
##
## The provider is the public Wikimedia Commons API, so no API key is needed.
func search_web_images(query: String, max_results: int = 8, options: Dictionary = {}) -> Dictionary:
	var text := query.strip_edges()
	if text.is_empty():
		return _failed_record("", MIME_CATEGORY_IMAGE, "empty_query", "Consulta vacia")
	var limit := maxi(max_results, 1)
	var title := String(options.get("title", ""))
	if title.is_empty():
		title = "Busqueda: " + text
	var record := _make_record("web:" + text, MIME_CATEGORY_IMAGE, title, options)
	var panel := _spawn_panel(record, title, "Buscando imagenes...", options)
	if panel == null:
		return _failed_record("web:" + text, MIME_CATEGORY_IMAGE, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record("web:" + text, MIME_CATEGORY_IMAGE, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, title, "commons.wikimedia.org")
	var status := Label.new()
	status.text = "Consultando Wikimedia Commons..."
	status.add_theme_font_size_override("font_size", 16)
	column.add_child(status)
	_register_preview(record)
	var url := _commons_search_url(text, limit)
	_start_http_get(url, func(ok: bool, body: PackedByteArray, error: String) -> void:
		if not ok:
			status.text = "Fallo de red: " + error
			return
		var results := _parse_commons_results(body, limit)
		record["metadata"] = {"results": results}
		_fill_image_grid(column, status, results)
	)
	return record


# --- Records ----------------------------------------------------------------

func _make_record(source: String, category: String, title: String, options: Dictionary) -> Dictionary:
	return {
		"preview_id": _next_id(),
		"kind": category,
		"source": source,
		"title": title,
		"subtitle": String(options.get("subtitle", "")),
		"node": null,
		"ok": true,
		"error": "",
		"metadata": {},
		"created_at": Time.get_unix_time_from_system(),
	}


func _failed_record(source: String, category: String, code: String, message: String) -> Dictionary:
	return {
		"preview_id": "",
		"kind": category,
		"source": source,
		"title": message,
		"subtitle": "",
		"node": null,
		"ok": false,
		"error": code,
		"metadata": {},
		"created_at": Time.get_unix_time_from_system(),
	}


func _register_preview(record: Dictionary) -> void:
	_active_previews.append(record)
	_notify_registry(record)
	_play_interaction_sound("panel_open")
	preview_spawned.emit(record)


## Publishes the preview in the MCP artifact registry when that registry knows
## the quick look app id. Unknown app ids are skipped so no placeholder
## artifact is spawned.
func _notify_registry(record: Dictionary) -> void:
	if _registry == null:
		return
	if not _registry.has_method("populate_artifact"):
		return
	var reg_script: Script = _registry.get_script() as Script
	var constants: Dictionary = reg_script.get_script_constant_map() if reg_script != null else {}
	var apps: Variant = constants.get("MCP_APPS", {})
	if apps is Dictionary:
		var app_table: Dictionary = apps
		if not app_table.has(REGISTRY_APP_ID):
			return
	var payload := {
		"title": String(record.get("title", "")),
		"subtitle": String(record.get("subtitle", "")),
		"body": String(record.get("kind", "")),
	}
	_registry.call("populate_artifact", REGISTRY_APP_ID, payload)


# --- Panel helpers ----------------------------------------------------------

## Instantiates the shared panel scene, sizes it, adds it to the host and
## prepares the 2D content root inside its SubViewport.
func _spawn_panel(record: Dictionary, title: String, subtitle: String, options: Dictionary) -> Node3D:
	if _panel_scene == null or _host_3d == null:
		return null
	var panel: Node3D = _panel_scene.instantiate() as Node3D
	if panel == null:
		return null
	panel.name = "QuickLookPanel"
	panel.set("panel_size", _panel_size_for(options, DEFAULT_PANEL_SIZE))
	_host_3d.add_child(panel)
	_place_node(panel, _active_previews.size())
	_build_content_root(panel)
	_sanitize_preview_panel(panel, title)
	if panel.has_method("set_dwell_metadata"):
		panel.call("set_dwell_metadata", {
			"kind": "quick_look",
			"title": title,
			"category": String(record.get("kind", "")),
			"path": String(record.get("path", "")),
			"size": String(record.get("size_label", record.get("size", ""))),
			"summary": subtitle,
		})
	record["node"] = panel
	return panel


## Keeps spawned preview panels clean: hides demo helper copy and legacy
## affordance pills so the concise header shell is the only chrome text.
func _sanitize_preview_panel(panel: Node3D, title: String) -> void:
	if panel == null:
		return
	var affordance := panel.get_node_or_null("Affordance") as Node3D
	if affordance != null:
		affordance.visible = false
	var viewport := panel.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return
	var panel_root := viewport.get_node_or_null("PanelRoot") as Control
	if panel_root == null:
		return
	var demo := panel_root.get_node_or_null("Margin") as Control
	if demo != null:
		demo.visible = false
	var title_label := panel_root.get_node_or_null("Margin/Column/Title") as Label
	if title_label != null:
		title_label.text = _concise_header_text(title)
	var subtitle_label := panel_root.get_node_or_null("Margin/Column/Subtitle") as Label
	if subtitle_label != null:
		subtitle_label.text = ""
	var body_label := panel_root.get_node_or_null("Margin/Column/Body") as Label
	if body_label != null:
		body_label.text = ""


## The 2D content root of a panel, when the scene exposes one.
func _panel_content_root(panel: Node3D) -> Control:
	if panel == null:
		return null
	var viewport := panel.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	return viewport.get_node_or_null("Content") as Control


## Creates the "Content" control of a panel SubViewport.
##
## The panel scene only ships a demo "Margin", so the content root is created
## at runtime. It is moved to the bottom of the viewport so the window traffic
## lights of the panel chrome stay on top, and the demo content is hidden.
func _build_content_root(panel: Node3D) -> Control:
	if panel == null:
		return null
	var viewport := panel.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var existing := viewport.get_node_or_null("Content") as Control
	if existing != null:
		return existing
	var content := Control.new()
	content.name = "Content"
	viewport.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.move_child(content, 0)
	var panel_root := viewport.get_node_or_null("PanelRoot") as Control
	if panel_root != null:
		content.theme = _make_preview_theme()
	var demo := viewport.get_node_or_null("PanelRoot/Margin") as Control
	if demo != null:
		demo.visible = false
	return content


func _make_preview_theme() -> Theme:
	var theme: Theme = VisionOSThemeScript.make_button_theme(DEFAULT_ACCENT)
	theme.set_color("font_color", "Label", Color(0.90, 0.92, 0.96, 0.95))
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	theme.set_color("default_color", "RichTextLabel", Color(0.90, 0.92, 0.96, 0.95))
	theme.set_color("font_color", "RichTextLabel", Color(0.90, 0.92, 0.96, 0.95))
	var state_names: Array[String] = ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]
	for state_name: String in state_names:
		theme.set_color(state_name, "Button", PREVIEW_TEXT_PRIMARY)
	return theme


func _concise_header_text(raw: String) -> String:
	var text := raw.strip_edges().replace("\r", " ").replace("\n", " · ")
	while text.contains("  "):
		text = text.replace("  ", " ")
	if text.length() > 64:
		text = text.substr(0, 61).strip_edges() + "..."
	return text


## Builds the title block of a preview (with the always-visible overflow "…"
## menu) and returns the column that holds the body of the preview.
func _build_shell(content: Control, title: String, subtitle: String) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 20)
	content.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var header := HBoxContainer.new()
	header.name = "QuickLookHeader"
	header.add_theme_constant_override("separation", 16)
	column.add_child(header)
	var title_block := VBoxContainer.new()
	title_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_block.add_theme_constant_override("separation", 6)
	header.add_child(title_block)
	var title_label := Label.new()
	title_label.text = _concise_header_text(title)
	title_label.add_theme_font_size_override("font_size", 26)
	title_label.add_theme_color_override("font_color", PREVIEW_TEXT_PRIMARY)
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_block.add_child(title_label)
	var subtitle_text := _concise_header_text(subtitle)
	if not subtitle_text.is_empty():
		var subtitle_label := Label.new()
		subtitle_label.text = subtitle_text
		subtitle_label.add_theme_font_size_override("font_size", 14)
		subtitle_label.add_theme_color_override("font_color", PREVIEW_TEXT_SECONDARY)
		subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_block.add_child(subtitle_label)
	var overflow_btn := Button.new()
	overflow_btn.name = "OverflowButton"
	overflow_btn.text = "…"
	overflow_btn.tooltip_text = "Más opciones"
	overflow_btn.custom_minimum_size = Vector2(66.0, 66.0)
	overflow_btn.focus_mode = Control.FOCUS_ALL
	VisionOSThemeScript.enforce_button_ergonomics(overflow_btn)
	header.add_child(overflow_btn)
	var menu: OverflowMenuScript = OverflowMenuScript.new()
	menu.configure(content, null, 24.0)
	overflow_btn.pressed.connect(func() -> void: menu.toggle())
	content.set_meta("ql_overflow_menu", menu)
	content.set_meta("ql_overflow_button", overflow_btn)
	_set_preview_overflow_actions(content, [])
	return column


## Rebuilds the preview overflow menu with the given actions plus a final
## "Cerrar" entry wired to the owning panel's request_close().
func _set_preview_overflow_actions(content: Control, extra_actions: Array) -> void:
	if content == null or not content.has_meta("ql_overflow_menu"):
		return
	var menu_v: Variant = content.get_meta("ql_overflow_menu")
	if menu_v == null or not is_instance_valid(menu_v as Object):
		return
	menu_v.call("clear_items")
	for item_v in extra_actions:
		if not (item_v is Dictionary):
			continue
		var item: Dictionary = item_v as Dictionary
		var cb: Callable = item.get("callback", Callable())
		menu_v.call("add_item", String(item.get("id", "")), String(item.get("label", "")), cb)
	var close_cb := _preview_close_callback(content)
	if close_cb.is_valid():
		var vp := content.get_parent()
		var panel_node: Node = vp.get_parent() if vp != null else null
		if panel_node != null and panel_node.has_method("set_detail_expanded") and panel_node.has_method("is_detail_expanded"):
			menu_v.call("add_item", "toggle_detail", "ℹ Ver detalle", func() -> void:
				panel_node.call("set_detail_expanded", not bool(panel_node.call("is_detail_expanded")), "overflow")
			)
		menu_v.call("add_item", "close", "Cerrar", close_cb)


func _preview_close_callback(content: Control) -> Callable:
	if content == null:
		return Callable()
	var vp := content.get_parent()
	var panel_node: Node = vp.get_parent() if vp != null else null
	if panel_node != null and panel_node.has_method("request_close"):
		return Callable(panel_node, "request_close")
	return Callable()


## Lets the panel bind the hover feedback of the buttons that were added after
## its own _ready() ran.
func _finalize_panel(panel: Node3D) -> void:
	if panel == null:
		return
	if panel.has_method("_bind_control_feedback"):
		panel.call("_bind_control_feedback")


func _panel_size_for(options: Dictionary, fallback: Vector2) -> Vector2:
	var raw: Variant = options.get("size", null)
	if raw is Vector2:
		var size_value: Vector2 = raw
		return size_value
	return fallback


## Places a preview in an arc in front of the host.
func _place_node(node: Node3D, slot: int) -> void:
	if node == null or _host_3d == null:
		return
	if not node.is_inside_tree():
		return
	var host_pos := _host_3d.global_position
	var basis := _host_3d.global_transform.basis
	var forward := -basis.z
	forward.y = 0.0
	if forward.length() < 0.001:
		forward = Vector3(0.0, 0.0, -1.0)
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	if right.length() < 0.001:
		right = Vector3.RIGHT
	right = right.normalized()
	var peers := maxi(_active_previews.size() - 1, 0)
	var angle := deg_to_rad(ARC_SPACING_DEG) * (float(slot) - float(peers) * 0.5)
	var direction := (forward * cos(angle) + right * sin(angle)).normalized()
	var position := host_pos + direction * ARC_RADIUS
	position.y = host_pos.y + PREVIEW_HEIGHT
	node.global_position = position
	var look_at_point := host_pos
	look_at_point.y = position.y
	if (look_at_point - position).length() > 0.001:
		node.look_at(look_at_point, Vector3.UP)


# --- Body renderers ---------------------------------------------------------

func _build_text_view(column: VBoxContainer, text: String, monospace: bool) -> void:
	var view := RichTextLabel.new()
	view.bbcode_enabled = false
	view.fit_content = true
	view.scroll_active = false
	view.selection_enabled = true
	view.text = text
	if monospace:
		view.add_theme_font_override("normal_font", _mono_font())
		view.add_theme_font_size_override("normal_font_size", 15)
	else:
		view.add_theme_font_size_override("normal_font_size", 17)
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)
	scroll.add_child(view)


func _build_markdown_view(column: VBoxContainer, markdown: String) -> void:
	var view := RichTextLabel.new()
	view.bbcode_enabled = true
	view.fit_content = true
	view.scroll_active = false
	view.selection_enabled = true
	view.text = markdown_to_bbcode(markdown)
	view.add_theme_font_size_override("normal_font_size", 17)
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)
	scroll.add_child(view)


func _build_json_view(column: VBoxContainer, text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		_build_text_view(column, text, true)
		return
	_build_text_view(column, JSON.stringify(parsed, "  "), true)


func _build_table_view(column: VBoxContainer, rows: Array, max_rows: int) -> void:
	if rows.is_empty():
		_build_text_view(column, "(sin filas)", false)
		return
	var limit := maxi(max_rows, 1)
	var used: Array = rows.slice(0, mini(rows.size(), limit))
	var columns := 0
	for row in used:
		var cells: Array = row
		columns = maxi(columns, cells.size())
	columns = maxi(columns, 1)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for row_index in range(used.size()):
		var cells: Array = used[row_index]
		for column_index in range(columns):
			var text := ""
			if column_index < cells.size():
				var cell: Variant = cells[column_index]
				text = str(cell)
			var label := Label.new()
			label.text = text
			label.add_theme_font_override("font", _mono_font())
			label.add_theme_font_size_override("font_size", 14)
			label.add_theme_color_override("font_color", PREVIEW_TEXT_PRIMARY if row_index == 0 else Color(0.82, 0.85, 0.90, 0.95))
			grid.add_child(label)


func _build_folder_list(column: VBoxContainer, rows: Array) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 22)
	scroll.add_child(box)
	for item in rows:
		var entry: Dictionary = item
		var size_text := ""
		var raw_size: Variant = entry.get("size", 0)
		if raw_size is int or raw_size is float:
			size_text = "   %s" % _format_bytes(int(raw_size))
		var path := String(entry.get("path", ""))
		var row_text := String(entry.get("name", "")) + size_text
		if path.is_empty():
			var row_label := Label.new()
			row_label.text = row_text
			row_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row_label.add_theme_font_size_override("font_size", 16)
			box.add_child(row_label)
			continue
		# Whole row is the action; no per-row "Abrir" button.
		var row_button := Button.new()
		row_button.text = row_text
		row_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row_button.focus_mode = Control.FOCUS_ALL
		row_button.clip_text = true
		row_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row_button.custom_minimum_size = Vector2(0.0, 66.0)
		row_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		VisionOSThemeScript.enforce_button_ergonomics(row_button)
		row_button.pressed.connect(func() -> void: preview_file(path))
		box.add_child(row_button)


func _build_image_view(column: VBoxContainer, texture: Texture2D) -> void:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(0.0, 420.0)
	rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(rect)


func _build_binary_view(column: VBoxContainer, lines: Array) -> void:
	for item in lines:
		var text := str(item)
		var label := Label.new()
		label.text = text
		label.add_theme_font_override("font", _mono_font())
		label.add_theme_font_size_override("font_size", 15)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(label)


func _fill_image_grid(column: VBoxContainer, status: Label, results: Array) -> void:
	if status != null and is_instance_valid(status):
		status.text = "%d resultado(s) en Wikimedia Commons" % results.size()
	if results.is_empty():
		return
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)
	var rows_box := VBoxContainer.new()
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_box.add_theme_constant_override("separation", 22)
	scroll.add_child(rows_box)
	for item in results:
		var entry: Dictionary = item
		var url := String(entry.get("url", ""))
		var page := String(entry.get("page", ""))
		var title := String(entry.get("title", ""))
		var button := Button.new()
		button.text = title if not title.is_empty() else url
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.custom_minimum_size = Vector2(0.0, 66.0)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_ALL
		button.tooltip_text = page
		VisionOSThemeScript.enforce_button_ergonomics(button)
		button.pressed.connect(func() -> void:
			if not url.is_empty():
				preview_file(url, {"mime": "image/jpeg", "title": title})
		)
		rows_box.add_child(button)


func _mono_font() -> Font:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "Menlo", "DejaVu Sans Mono", "Courier New", "monospace"])
	font.allow_system_fallback = true
	return font


func _format_bytes(size: int) -> String:
	if size < 1024:
		return "%d B" % size
	if size < 1048576:
		return "%.1f KB" % (float(size) / 1024.0)
	return "%.1f MB" % (float(size) / 1048576.0)


# --- 3D model preview -------------------------------------------------------

func _preview_model_bytes(record: Dictionary, bytes: PackedByteArray, options: Dictionary) -> Dictionary:
	if _mesh_loader_script == null:
		return _failed_record(str(record["source"]), MIME_CATEGORY_3D_MODEL, "no_loader", "Cargador 3D no disponible")
	var accent: Color = options.get("accent", DEFAULT_ACCENT) if options.get("accent", null) is Color else DEFAULT_ACCENT
	var mesh_var: Variant = _mesh_loader_script.call("load_mesh_node_from_buffer", str(record["source"]), bytes, accent)
	if not (mesh_var is Node3D):
		return _failed_record(str(record["source"]), MIME_CATEGORY_3D_MODEL, "parse_failed", "No se pudo interpretar el modelo 3D")
	var mesh_node := mesh_var as Node3D
	if _volume_script != null and _host_3d != null:
		var vol := _volume_script.new() as Node3D
		if vol != null:
			vol.name = "QuickLookVolume"
			vol.set("volume_title", str(record["title"]))
			_host_3d.add_child(vol)
			_place_node(vol, _active_previews.size())
			vol.call("set_content_node", mesh_node, true)
			record["node"] = vol
			_register_preview(record)
			return record
	var panel := _spawn_panel(record, str(record["title"]), str(record["subtitle"]), options)
	if panel == null:
		mesh_node.queue_free()
		return _failed_record(str(record["source"]), MIME_CATEGORY_3D_MODEL, "no_panel", "No hay escena de panel disponible")
	panel.add_child(mesh_node)
	_register_preview(record)
	return record


func _preview_3d_model(record: Dictionary, path: String, options: Dictionary) -> Dictionary:
	if _mesh_loader_script == null:
		return _failed_record(path, MIME_CATEGORY_3D_MODEL, "no_loader", "Cargador 3D no disponible")
	var accent: Color = options.get("accent", DEFAULT_ACCENT) if options.get("accent", null) is Color else DEFAULT_ACCENT
	var mesh_var: Variant = _mesh_loader_script.call("load_mesh_node_from_file", path, accent)
	if not (mesh_var is Node3D):
		return _failed_record(path, MIME_CATEGORY_3D_MODEL, "load_failed", "No se pudo cargar el modelo 3D")
	var mesh_node := mesh_var as Node3D
	if _volume_script != null and _host_3d != null:
		var vol := _volume_script.new() as Node3D
		if vol != null:
			vol.name = "QuickLookVolume"
			vol.set("volume_title", str(record["title"]))
			_host_3d.add_child(vol)
			_place_node(vol, _active_previews.size())
			vol.call("set_content_node", mesh_node, true)
			record["node"] = vol
			_register_preview(record)
			return record
	var panel := _spawn_panel(record, str(record["title"]), path, options)
	if panel == null:
		mesh_node.queue_free()
		return _failed_record(path, MIME_CATEGORY_3D_MODEL, "no_panel", "No hay escena de panel disponible")
	panel.add_child(mesh_node)
	_register_preview(record)
	return record


func _add_volume_to_panel(panel: Node3D, title: String, _options: Dictionary) -> Node3D:
	if _volume_script == null:
		return null
	var volume := _volume_script.new() as Node3D
	if volume == null:
		return null
	volume.name = "PreviewVolume"
	volume.set("volume_bounds", Vector3(0.55, 0.42, 0.55))
	volume.set("volume_title", title)
	panel.add_child(volume)
	return volume


# --- OpenSCAD preview -------------------------------------------------------

func _preview_openscad_source(record: Dictionary, source: String, options: Dictionary, code: String) -> Dictionary:
	if _mesh_loader_script == null:
		return _failed_record(source, MIME_CATEGORY_OPENSCAD, "no_loader", "Cargador 3D no disponible")
	var scad_title: String = str(record["title"])
	if _volume_script != null and _host_3d != null:
		var vol := _volume_script.new() as Node3D
		if vol != null:
			vol.name = "OpenSCADVolume"
			vol.set("volume_title", scad_title)
			_host_3d.add_child(vol)
			_place_node(vol, _active_previews.size())
			record["node"] = vol
			_register_preview(record)
			_mesh_loader_script.call("request_openscad_compile", _host_3d, code, _sidecar_url, func(res: Dictionary) -> void:
				if not is_instance_valid(vol):
					return
				var n_var: Variant = res.get("node", null)
				if bool(res.get("ok", false)) and n_var is Node3D:
					vol.call("set_content_node", n_var as Node3D, true)
			)
			return record
	var panel := _spawn_panel(record, scad_title, "OpenSCAD: %s" % _basename_from_path(source, _is_url(source)), options)
	if panel == null:
		return _failed_record(source, MIME_CATEGORY_OPENSCAD, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(source, MIME_CATEGORY_OPENSCAD, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, scad_title, "Compilando con OpenSCAD Manifold...")
	var status := Label.new()
	status.text = "Enviando a sidecar OpenSCAD..."
	status.add_theme_font_size_override("font_size", 16)
	column.add_child(status)
	_register_preview(record)
	_mesh_loader_script.call("request_openscad_compile", _host_3d, code, _sidecar_url, func(res: Dictionary) -> void:
		if not is_instance_valid(status):
			return
		if not bool(res.get("ok", false)):
			status.text = "Compilación OpenSCAD: %s" % str(res.get("error", "Error"))
			return
		status.text = "Modelo 3D compilado (%s)" % str(res.get("format", "stl"))
		var n_var: Variant = res.get("node", null)
		if n_var is Node3D:
			var volume_node := _add_volume_to_panel(panel, scad_title, options)
			if volume_node != null:
				volume_node.call("set_content_node", n_var as Node3D, true)
	)
	return record


# --- Folder helpers ---------------------------------------------------------

func _folder_row(entry: Variant) -> Dictionary:
	if entry is String:
		return {"name": entry, "path": "", "size": 0}
	if entry is Dictionary:
		var name := String(entry.get("name", ""))
		var path := String(entry.get("path", ""))
		var size := int(entry.get("size", 0))
		if name.is_empty():
			return {}
		return {"name": name, "path": path, "size": size}
	return {}


func _read_folder_entries(dir_path: String) -> Array:
	var entries: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return entries
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if name != "." and name != "..":
			var full_path := dir_path.path_join(name)
			var size: int = 0
			if not dir.current_is_dir():
				size = dir.current_get_size()
			entries.append({"name": name, "path": full_path, "size": size})
		name = dir.get_next()
	dir.list_dir_end()
	return entries


# --- Git URL helper ---------------------------------------------------------

func _git_raw_url(url: String) -> String:
	var lower := url.to_lower()
	if lower.begins_with("https://github.com"):
		var replaced := url.replace("github.com", "raw.githubusercontent.com")
		if not replaced.ends_with("/"):
			replaced = replaced.replace("/blob/", "/")
		return replaced
	if lower.begins_with("https://gitlab.com"):
		return url.replace("/blob/", "/raw/")
	return url


# --- Wikimedia Commons search -----------------------------------------------

func _commons_search_url(query: String, limit: int) -> String:
	var encoded: String = query.uri_encode()
	return "https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrsearch=%s&gsrnamespace=6&gsrlimit=%d&prop=imageinfo&iiprop=url|thumburl&iiurlwidth=512&format=json" % [encoded, limit]


func _parse_commons_results(body: PackedByteArray, limit: int) -> Array:
	var text: String = body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return []
	var root_d: Dictionary = parsed as Dictionary
	var query_var: Variant = root_d.get("query", {})
	if not (query_var is Dictionary):
		return []
	var query: Dictionary = query_var as Dictionary
	var pages_var: Variant = query.get("pages", {})
	var results: Array = []
	if pages_var is Dictionary:
		var pages: Dictionary = pages_var as Dictionary
		for key_v in pages.keys():
			if results.size() >= limit:
				break
			var page_v: Variant = pages[key_v]
			if not (page_v is Dictionary):
				continue
			var page: Dictionary = page_v as Dictionary
			var title: String = str(page.get("title", ""))
			var file_title: String = title.substr(5) if title.begins_with("File:") else title
			var info_var: Variant = page.get("imageinfo", [])
			if not (info_var is Array) or (info_var as Array).is_empty():
				continue
			var first_info: Variant = (info_var as Array)[0]
			if not (first_info is Dictionary):
				continue
			var info_d: Dictionary = first_info as Dictionary
			var url: String = str(info_d.get("thumburl", info_d.get("url", "")))
			if url.is_empty():
				continue
			results.append({
				"title": file_title,
				"url": url,
				"full_url": str(info_d.get("url", url)),
				"page": "https://commons.wikimedia.org/wiki/File:" + file_title.uri_encode(),
			})
	return results


func _preview_local_web_media(record: Dictionary, path: String, mode: String, options: Dictionary) -> Dictionary:
	if _web_panel_script == null or _host_3d == null:
		return _preview_local_binary(record, path, options)
	var web_panel: Node3D = _web_panel_script.new() as Node3D
	if web_panel == null:
		return _preview_local_binary(record, path, options)
	web_panel.name = "QuickLookWebPanel_%s" % mode
	_host_3d.add_child(web_panel)
	_place_node(web_panel, _active_previews.size())
	var title_txt: String = String(record.get("title", path.get_file()))
	if mode == "pdf" and web_panel.has_method("open_pdf"):
		web_panel.call("open_pdf", path, title_txt)
	elif mode == "video" and web_panel.has_method("play_video"):
		web_panel.call("play_video", path, title_txt)
	elif web_panel.has_method("load_url"):
		web_panel.call("load_url", path, title_txt)
	record["node"] = web_panel
	record["renderer"] = "spatial_web_panel_3d"
	_register_preview(record)
	return record


# --- Local binary fallback --------------------------------------------------

func _preview_local_binary(record: Dictionary, path: String, options: Dictionary) -> Dictionary:
	var panel := _spawn_panel(record, record["title"], path, options)
	if panel == null:
		return _failed_record(path, MIME_CATEGORY_UNKNOWN, "no_panel", "No hay escena de panel disponible")
	var content := _panel_content_root(panel)
	if content == null:
		return _failed_record(path, MIME_CATEGORY_UNKNOWN, "no_content", "El panel no expone contenido")
	var column := _build_shell(content, record["title"], path)
	var label := Label.new()
	label.text = "Archivo binario sin vista previa disponible"
	label.add_theme_font_size_override("font_size", 16)
	column.add_child(label)
	_register_preview(record)
	return record
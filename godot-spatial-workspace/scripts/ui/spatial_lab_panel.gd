extends Control
## In-headset Spatial Lab control & diagnostics panel for 100% local testing on PICO 4 Ultra:
##   - Live Scene Mesh visual modes (Semantic / Occlusion / Reskin), LOD, Freeze, Clear, Room Capture, PLY export
##   - Live Camera Passthrough preview (`XR_BD_camera_image`)
##   - On-device Hexagon NPU execution (`XR_PICO_secure_mixed_reality`): Depth-Anything heatmap & YOLOv11 3D markers

const MODE_OCCLUSION := 0
const MODE_SEMANTIC := 1
const MODE_RESKIN := 2

@onready var _diag_label: Label = %DiagLabel
@onready var _btn_mode_semantic: Button = %BtnModeSemantic
@onready var _btn_mode_occlusion: Button = %BtnModeOcclusion
@onready var _btn_mode_reskin: Button = %BtnModeReskin
@onready var _btn_lod_coarse: Button = %BtnLodCoarse
@onready var _btn_lod_medium: Button = %BtnLodMedium
@onready var _btn_lod_fine: Button = %BtnLodFine
@onready var _btn_mesh_toggle: Button = %BtnMeshToggle
@onready var _btn_mesh_clear: Button = %BtnMeshClear
@onready var _btn_room_capture: Button = %BtnRoomCapture
@onready var _btn_export_ply: Button = %BtnExportPly

@onready var _btn_camera_toggle: Button = %BtnCameraToggle
@onready var _btn_depth_npu: Button = %BtnDepthNpu
@onready var _btn_yolo_npu: Button = %BtnYoloNpu
@onready var _btn_stop_npu: Button = %BtnStopNpu
@onready var _btn_scan_models: Button = %BtnScanModels

@onready var _preview_title: Label = %PreviewTitle
@onready var _preview_tex_rect: TextureRect = %PreviewTexture
@onready var _log_text: RichTextLabel = %LogText
@onready var _status_label: Label = %StatusLabel
@onready var _btn_cloud_refine: Button = %BtnCloudRefine

var _spatial_env: Node3D = null
var _mesh_mgr: Node3D = null
var _ai_mgr: Node3D = null
var _cloud_client: Node = null
var _signals_bound := false
var _preview_tex: ImageTexture = null
var _poll_timer: Timer = null
var _log_lines: Array[String] = []


func _ready() -> void:
	_bind_buttons()
	_poll_timer = Timer.new()
	_poll_timer.wait_time = 0.5
	_poll_timer.autostart = true
	_poll_timer.timeout.connect(_refresh_diagnostics)
	add_child(_poll_timer)
	call_deferred("_refresh_diagnostics")


func _bind_buttons() -> void:
	_btn_mode_semantic.pressed.connect(func() -> void: _set_mesh_visual_mode(MODE_SEMANTIC, "Semántico"))
	_btn_mode_occlusion.pressed.connect(func() -> void: _set_mesh_visual_mode(MODE_OCCLUSION, "Oclusión MR"))
	_btn_mode_reskin.pressed.connect(func() -> void: _set_mesh_visual_mode(MODE_RESKIN, "Reskin Neón"))

	_btn_lod_coarse.pressed.connect(func() -> void: _set_mesh_lod(0, "Coarse"))
	_btn_lod_medium.pressed.connect(func() -> void: _set_mesh_lod(1, "Medium"))
	_btn_lod_fine.pressed.connect(func() -> void: _set_mesh_lod(2, "Fine"))

	_btn_mesh_toggle.pressed.connect(_on_mesh_toggle_pressed)
	_btn_mesh_clear.pressed.connect(_on_mesh_clear_pressed)
	_btn_room_capture.pressed.connect(_on_room_capture_pressed)
	_btn_export_ply.pressed.connect(_on_export_ply_pressed)

	_btn_camera_toggle.pressed.connect(_on_camera_toggle_pressed)
	_btn_depth_npu.pressed.connect(_on_depth_npu_pressed)
	_btn_yolo_npu.pressed.connect(_on_yolo_npu_pressed)
	_btn_stop_npu.pressed.connect(_on_stop_npu_pressed)
	_btn_scan_models.pressed.connect(_on_scan_models_pressed)
	_btn_cloud_refine.pressed.connect(_on_cloud_refine_pressed)


func _ensure_spatial_env() -> bool:
	if _spatial_env == null or not is_instance_valid(_spatial_env):
		_signals_bound = false
		var tree := get_tree()
		if tree != null:
			_spatial_env = tree.get_first_node_in_group("spatial_environment") as Node3D
			if _spatial_env == null and tree.root != null:
				_spatial_env = tree.root.find_child("SpatialEnvironment", true, false) as Node3D

	if _spatial_env == null:
		return false

	_mesh_mgr = _spatial_env.call("get_pico_mesh_manager") as Node3D
	_ai_mgr = _spatial_env.call("get_ondevice_ai_manager") as Node3D
	_cloud_client = _spatial_env.call("get_cloud_ai_client") as Node

	if not _signals_bound:
		_connect_env_signals()
		_signals_bound = true
	return true


func _connect_env_signals() -> void:
	if _mesh_mgr != null:
		if not _mesh_mgr.is_connected("mesh_started", _on_mesh_started):
			_mesh_mgr.connect("mesh_started", _on_mesh_started)
		if not _mesh_mgr.is_connected("first_mesh_received", _on_first_mesh_received):
			_mesh_mgr.connect("first_mesh_received", _on_first_mesh_received)
		if not _mesh_mgr.is_connected("error_reported", _on_error_reported):
			_mesh_mgr.connect("error_reported", _on_error_reported)

	if _ai_mgr != null:
		if not _ai_mgr.is_connected("camera_started", _on_camera_started):
			_ai_mgr.connect("camera_started", _on_camera_started)
		if not _ai_mgr.is_connected("keyframe_captured", _on_keyframe_captured):
			_ai_mgr.connect("keyframe_captured", _on_keyframe_captured)
		if not _ai_mgr.is_connected("depth_map_ready", _on_depth_map_ready):
			_ai_mgr.connect("depth_map_ready", _on_depth_map_ready)
		if not _ai_mgr.is_connected("detections_ready", _on_detections_ready):
			_ai_mgr.connect("detections_ready", _on_detections_ready)
		if not _ai_mgr.is_connected("npu_state_changed", _on_npu_state_changed):
			_ai_mgr.connect("npu_state_changed", _on_npu_state_changed)
		if not _ai_mgr.is_connected("error_reported", _on_error_reported):
			_ai_mgr.connect("error_reported", _on_error_reported)

	if _cloud_client != null:
		if not _cloud_client.is_connected("request_failed", _on_cloud_failed):
			_cloud_client.connect("request_failed", _on_cloud_failed)


func _refresh_diagnostics() -> void:
	if not is_visible_in_tree():
		return
	if not _ensure_spatial_env():
		_diag_label.text = "Modo Desktop / sin sesión XR activa. En PICO 4 Ultra aquí verás telemetría live OpenXR."
		return

	var mesh_summary := "Mesh: N/D"
	if _mesh_mgr != null:
		var m_sup := bool(_mesh_mgr.call("is_supported"))
		var stats: Dictionary = _mesh_mgr.call("get_stats")
		var active := bool(stats.get("mesh_active", false))
		var blocks := int(stats.get("active_blocks", 0))
		var tris := int(stats.get("triangles", 0))
		var ext_diag: Dictionary = stats.get("extension", {})
		var m_err := String(ext_diag.get("last_error", ""))
		mesh_summary = "Mesh: %s | bloques=%d tris=%d" % [
			("ON" if active else ("listo" if m_sup else "NO soportado")),
			blocks,
			tris,
		]
		if not m_err.is_empty():
			mesh_summary += " (%s)" % m_err
		_btn_mesh_toggle.text = "Pausar Scan" if active else "Reanudar Scan"

	var ai_summary := "Cámara: -- | NPU: -- | Modelos: 0"
	if _ai_mgr != null:
		var ad: Dictionary = _ai_mgr.call("get_diagnostics")
		var cam_sup := bool(ad.get("camera_supported", false))
		var cam_d: Dictionary = ad.get("camera", {})
		var cam_on := bool(cam_d.get("capturing", false))
		var cam_frames := int(cam_d.get("frames_acquired", 0))
		var smr_sup := bool(ad.get("securemr_supported", false))
		var smr_d: Dictionary = ad.get("securemr", {})
		var smr_exec := int(smr_d.get("executions_count", 0))
		var npu_mode := String(ad.get("npu_mode", ""))
		var models: PackedStringArray = ad.get("available_models", PackedStringArray())

		var cam_txt := "ON (%df)" % cam_frames if cam_on else ("listo" if cam_sup else "NO")
		var npu_txt := "%s (%dx)" % [npu_mode.to_upper(), smr_exec] if not npu_mode.is_empty() else ("listo" if smr_sup else "NO")
		ai_summary = "Cámara: %s | SecureMR NPU: %s | Modelos locales: %d" % [cam_txt, npu_txt, models.size()]
		_btn_camera_toggle.text = "Cámara OFF" if cam_on else "Cámara ON"

	_diag_label.text = mesh_summary + "\n" + ai_summary


func _set_mesh_visual_mode(mode_int: int, label_name: String) -> void:
	if not _ensure_spatial_env() or _mesh_mgr == null:
		_set_status("SpatialEnvironment no disponible en esta vista.")
		return
	_mesh_mgr.call("set_visual_mode", mode_int)
	_append_log("[color=#22d3ee]Mesh visual -> %s[/color]" % label_name)
	_set_status("Modo Scene Mesh: %s" % label_name)


func _set_mesh_lod(lod: int, label_name: String) -> void:
	if not _ensure_spatial_env() or _mesh_mgr == null:
		_set_status("SpatialEnvironment no disponible en esta vista.")
		return
	_mesh_mgr.call("set_lod", lod)
	_append_log("[color=#a78bfa]Mesh LOD -> %s[/color]" % label_name)
	_set_status("LOD cambiado a %s" % label_name)


func _on_mesh_toggle_pressed() -> void:
	if not _ensure_spatial_env() or _mesh_mgr == null:
		_set_status("SpatialEnvironment no disponible.")
		return
	if bool(_mesh_mgr.call("is_scanning_active")):
		_mesh_mgr.call("freeze_scanning")
		_append_log("[color=#fbbf24]Escaneo congelado (bloques preservados).[/color]")
		_set_status("Escaneo pausado.")
	else:
		_mesh_mgr.call("resume_scanning")
		_append_log("[color=#34d399]Escaneo reanudado.[/color]")
		_set_status("Escaneo activo.")
	_refresh_diagnostics()


func _on_mesh_clear_pressed() -> void:
	if not _ensure_spatial_env() or _mesh_mgr == null:
		return
	_mesh_mgr.call("clear_meshes")
	_append_log("[color=#fb7185]Cache de Scene Mesh limpiada.[/color]")
	_set_status("Scene Mesh limpiado.")
	_refresh_diagnostics()


func _on_room_capture_pressed() -> void:
	if not _ensure_spatial_env() or _mesh_mgr == null:
		return
	var ok := bool(_mesh_mgr.call("trigger_room_capture"))
	if ok:
		_append_log("[color=#38bdf8]Room Capture del sistema PICO solicitado.[/color]")
		_set_status("Room Capture iniciado.")
	else:
		_append_log("[color=#f87171]Room Capture no disponible (requiere XR_BD_spatial_scene).[/color]")
		_set_status("Room Capture no soportado aquí.")


func _on_export_ply_pressed() -> void:
	if not _ensure_spatial_env():
		_set_status("SpatialEnvironment no disponible.")
		return
	var res: Dictionary = _spatial_env.call("export_local_room_ply", "room_scan.ply")
	if bool(res.get("ok", false)):
		var path := String(res.get("path", ""))
		var bytes := int(res.get("bytes", 0))
		var blocks := int(res.get("blocks", 0))
		_append_log("[color=#34d399]PLY guardado (%d bloques, %d bytes):[/color]\n%s" % [blocks, bytes, path])
		_set_status("PLY exportado (%d bytes)" % bytes)
	else:
		var err := String(res.get("error", "Error desconocido"))
		_append_log("[color=#f87171]Export PLY:[/color] %s" % err)
		_set_status(err)


func _on_camera_toggle_pressed() -> void:
	if not _ensure_spatial_env() or _ai_mgr == null:
		_set_status("Requiere sesión PICO OpenXR activa.")
		return
	if bool(_ai_mgr.call("is_camera_capturing")):
		_ai_mgr.call("stop_camera_stream")
		_append_log("[color=#fbbf24]Cámara detenida.[/color]")
		_set_status("Cámara apagada.")
	else:
		var ok := bool(_ai_mgr.call("start_camera_stream", 2, 640, 480, 15, true))
		if ok:
			_append_log("[color=#34d399]Iniciando flujo cámara XR_BD_camera_image (640x480 @ 15fps)...[/color]")
			_set_status("Iniciando cámara...")
		else:
			_set_status("Esperando permiso o soporte de cámara.")
	_refresh_diagnostics()


func _on_depth_npu_pressed() -> void:
	if not _ensure_spatial_env() or _ai_mgr == null:
		_set_status("Requiere sesión PICO OpenXR activa.")
		return
	var ok := bool(_ai_mgr.call("start_depth_anything_npu"))
	if ok:
		_append_log("[color=#22d3ee]Depth-Anything-V2-Small activo en NPU Hexagon (SecureMR).[/color]")
		_set_status("Depth NPU corriendo...")
	else:
		_append_log("[color=#fbbf24]Para usar Depth NPU subí depth_anything_v2_small.serialized.bin a /sdcard/Android/data/com.spatialworkspace.pico/files/models/[/color]")
	_refresh_diagnostics()


func _on_yolo_npu_pressed() -> void:
	if not _ensure_spatial_env() or _ai_mgr == null:
		_set_status("Requiere sesión PICO OpenXR activa.")
		return
	var ok := bool(_ai_mgr.call("start_yolo_npu"))
	if ok:
		_append_log("[color=#22d3ee]YOLOv11 3D activo en NPU Hexagon (SecureMR).[/color]")
		_set_status("YOLOv11 NPU corriendo...")
	else:
		_append_log("[color=#fbbf24]Para usar YOLO NPU subí yolov11_det.serialized.bin a /sdcard/Android/data/com.spatialworkspace.pico/files/models/[/color]")
	_refresh_diagnostics()


func _on_stop_npu_pressed() -> void:
	if not _ensure_spatial_env() or _ai_mgr == null:
		return
	_ai_mgr.call("stop_npu")
	_append_log("[color=#fbbf24]NPU SecureMR detenido.[/color]")
	_set_status("NPU detenido.")
	_refresh_diagnostics()


func _on_scan_models_pressed() -> void:
	if not _ensure_spatial_env() or _ai_mgr == null:
		_set_status("SpatialEnvironment no disponible.")
		return
	var models: PackedStringArray = _ai_mgr.call("list_available_models")
	if models.is_empty():
		_append_log("[color=#fbbf24]0 modelos .serialized.bin detectados.[/color]\nRuta ADB esperada:\n/sdcard/Android/data/com.spatialworkspace.pico/files/models/")
		_set_status("Sin modelos QNN locales todavía.")
	else:
		_append_log("[color=#34d399]Modelos QNN detectados (%d):[/color]\n• %s" % [models.size(), "\n• ".join(models)])
		_set_status("%d modelos QNN listos." % models.size())
	_refresh_diagnostics()


func _on_cloud_refine_pressed() -> void:
	if not _ensure_spatial_env() or _cloud_client == null:
		_set_status("Requiere sesión XR activa.")
		return
	if not bool(_cloud_client.call("is_spatial_endpoint_configured")):
		_append_log("[color=#94a3b8]Modo 100% local activo. Cuando quieras Fase 2 (Colab/HF/GPU), configurá cloud_ai_config.json.[/color]")
		_set_status("Sin endpoint Cloud (modo 100% local).")
		return
	var ok := bool(_spatial_env.call("request_cloud_room_refinement", "Indoor room layout"))
	_append_log("[color=#38bdf8]Enviando Scene Mesh .ply al endpoint Cloud...[/color]" if ok else "[color=#f87171]Escaneá el mesh primero antes de enviar a Cloud.[/color]")
	_set_status("Solicitud Cloud enviada..." if ok else "Mesh vacío para Cloud.")


func _on_mesh_started() -> void:
	_append_log("[color=#34d399]XR_BD_spatial_mesh iniciado correctamente.[/color]")
	_refresh_diagnostics()


func _on_first_mesh_received() -> void:
	_append_log("[color=#22d3ee]Primeros bloques de Scene Mesh recibidos en tiempo real.[/color]")
	_refresh_diagnostics()


func _on_camera_started(success: bool, xr_result: int) -> void:
	if success:
		_append_log("[color=#34d399]Cámara PICO iniciada.[/color]")
		_set_status("Cámara transmitiendo.")
	else:
		_append_log("[color=#f87171]Error al abrir cámara (XrResult=%d).[/color]" % xr_result)
		_set_status("Fallo al iniciar cámara.")
	_refresh_diagnostics()


func _on_keyframe_captured(frame: Dictionary) -> void:
	if not is_visible_in_tree():
		return
	var img := frame.get("image", null) as Image
	if img == null or img.is_empty():
		return
	if _ai_mgr != null and String(_ai_mgr.call("get_active_npu_mode")) == "depth":
		return
	_update_preview_image(img, "Cámara PICO (%dx%d)" % [img.get_width(), img.get_height()])


func _on_depth_map_ready(image: Image, stats: Dictionary) -> void:
	var src_w := int(stats.get("src_width", 0))
	var src_h := int(stats.get("src_height", 0))
	var c_val := float(stats.get("center", 0.0))
	_update_preview_image(image, "Depth-Anything NPU (%dx%d · centro %.2f)" % [src_w, src_h, c_val])
	_set_status("Depth NPU actualizado (min=%.2f max=%.2f)" % [float(stats.get("min", 0.0)), float(stats.get("max", 0.0))])


func _on_detections_ready(detections: Array) -> void:
	if detections.is_empty():
		_set_status("YOLOv11 NPU: 0 objetos visibles")
		return
	var lines := PackedStringArray()
	var limit := mini(6, detections.size())
	for i in range(limit):
		var d: Dictionary = detections[i]
		var pct := int(round(float(d.get("confidence", 0.0)) * 100.0))
		var dist := float(d.get("distance", 0.0))
		var src := "mesh" if bool(d.get("hit_mesh", false)) else "est"
		lines.append("• %s %d%% (%.1fm · %s)" % [String(d.get("label", "obj")), pct, dist, src])
	_append_log("[b][color=#22d3ee]YOLOv11 3D (%d):[/color][/b]\n%s" % [detections.size(), "\n".join(lines)])
	_set_status("YOLOv11 3D: %d objetos" % detections.size())


func _on_npu_state_changed(active_mode: String, running: bool) -> void:
	if active_mode.is_empty() or not running:
		_set_status("NPU inactivo.")
	else:
		_set_status("NPU activo: %s" % active_mode.to_upper())
	_refresh_diagnostics()


func _on_error_reported(msg: String) -> void:
	_append_log("[color=#f87171]Error:[/color] %s" % msg)
	_set_status(msg)


func _on_cloud_failed(endpoint: String, err: String) -> void:
	_append_log("[color=#f87171]Cloud (%s):[/color] %s" % [endpoint, err])


func _update_preview_image(img: Image, title: String) -> void:
	if img == null or img.is_empty():
		return
	if _preview_tex == null or _preview_tex.get_width() != img.get_width() or _preview_tex.get_height() != img.get_height() or _preview_tex.get_format() != img.get_format():
		_preview_tex = ImageTexture.create_from_image(img)
		_preview_tex_rect.texture = _preview_tex
	else:
		_preview_tex.update(img)
	_preview_title.text = title


func _append_log(bbcode_msg: String) -> void:
	_log_lines.append(bbcode_msg)
	while _log_lines.size() > 14:
		_log_lines.remove_at(0)
	if _log_text != null:
		_log_text.text = "\n".join(_log_lines)


func _set_status(msg: String) -> void:
	if _status_label != null:
		_status_label.text = msg

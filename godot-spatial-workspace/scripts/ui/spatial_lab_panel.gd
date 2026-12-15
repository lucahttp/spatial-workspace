extends Control
## In-headset Spatial Lab control & diagnostics panel for 100% local testing on PICO 4 Ultra:
##   - Live Scene Mesh visual modes (Semantic / Occlusion / Reskin), LOD, Freeze, Clear, Room Capture, PLY export
##   - Live Camera Passthrough preview (`XR_BD_camera_image`)
##   - On-device Hexagon NPU execution (`XR_PICO_secure_mixed_reality`): Depth-Anything heatmap & YOLOv11 3D markers
##   - Demo mode, full demo tour and the nine-capability counter used by the pitch

const MODE_OCCLUSION := 0
const MODE_SEMANTIC := 1
const MODE_RESKIN := 2

## The nine capabilities the demo proves, in the order they are reported.
const CAPABILITIES := [
	"Mesh",
	"LOD",
	"PLY",
	"Cam",
	"Depth",
	"YOLO",
	"Layout",
	"NIM",
	"Nota3D",
]

## Visual modes of the refined layout (RoomLayoutBuilder.VisualMode).
const LAYOUT_MODE_NAMES := ["Oclusión MR", "Wireframe Debug", "Reskin Neón"]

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

@onready var _btn_demo_mode: Button = %BtnDemoMode
@onready var _btn_demo_tour: Button = %BtnDemoTour
@onready var _btn_spawn_note: Button = %BtnSpawnNote
@onready var _btn_layout_demo: Button = %BtnLayoutDemo
@onready var _btn_layout_mode: Button = %BtnLayoutMode
@onready var _btn_nim_demo: Button = %BtnNimDemo
@onready var _capability_label: Label = %CapabilityLabel

var _spatial_env: Node3D = null
var _mesh_mgr: Node3D = null
var _ai_mgr: Node3D = null
var _cloud_client: Node = null
var _signals_bound := false
var _preview_tex: ImageTexture = null
var _poll_timer: Timer = null
var _log_lines: Array[String] = []
var _capabilities: Dictionary = {}
var _demo_mode := false
var _layout_visual_mode := 0
var _last_yolo_log_sig: String = ""
var _last_yolo_log_msec: int = 0


func _ready() -> void:
	_init_capabilities()
	_bind_buttons()
	_update_demo_button()
	_update_layout_button()
	_update_capability_label()
	_poll_timer = Timer.new()
	_poll_timer.wait_time = 0.5
	_poll_timer.autostart = true
	_poll_timer.timeout.connect(_refresh_diagnostics)
	add_child(_poll_timer)
	call_deferred("_refresh_diagnostics")


func _init_capabilities() -> void:
	_capabilities.clear()
	for cap_name in CAPABILITIES:
		_capabilities[cap_name] = false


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

	_btn_demo_mode.pressed.connect(_on_demo_mode_pressed)
	_btn_demo_tour.pressed.connect(_on_demo_tour_pressed)
	_btn_spawn_note.pressed.connect(_on_spawn_note_pressed)
	_btn_layout_demo.pressed.connect(_on_layout_demo_pressed)
	_btn_layout_mode.pressed.connect(_on_layout_mode_pressed)
	_btn_nim_demo.pressed.connect(_on_nim_demo_pressed)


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
		if not _cloud_client.is_connected("room_layout_received", _on_room_layout_received):
			_cloud_client.connect("room_layout_received", _on_room_layout_received)
		if not _cloud_client.is_connected("room_glb_received", _on_room_glb_received):
			_cloud_client.connect("room_glb_received", _on_room_glb_received)
		if not _cloud_client.is_connected("vlm_analysis_received", _on_vlm_analysis_received):
			_cloud_client.connect("vlm_analysis_received", _on_vlm_analysis_received)


func _refresh_diagnostics() -> void:
	if not is_visible_in_tree():
		return
	if not _ensure_spatial_env():
		_diag_label.text = "Modo Desktop / sin sesión XR activa. En PICO 4 Ultra aquí verás telemetría live OpenXR."
		return

	_sync_demo_mode_from_env()

	var scan_diag: Dictionary = {}
	if _spatial_env != null and _spatial_env.has_method("get_scan_diagnostics"):
		scan_diag = _spatial_env.call("get_scan_diagnostics")

	var tracks_count := int(scan_diag.get("tracks_count", 0))
	var ai_tier := String(scan_diag.get("spatial_ai_tier", "hybrid_lan"))
	var mesh_summary := "Mesh: N/D"
	var mesh_ai_included := false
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
		var mesh_ms := float(stats.get("last_mesh_ms", 0.0))
		var collision_ms := float(stats.get("last_collision_ms", 0.0))
		var scan_state := String(stats.get("scan_state", "idle"))
		var coverage := float(stats.get("coverage_ratio", 0.0))
		var surfaces := int(scan_diag.get("semantic_surfaces", 0))
		var planes := int(scan_diag.get("planes", 0))
		mesh_summary += "\nFrame: mesh_ms=%.2f collision_ms=%.2f | scan_state=%s coverage=%.0f%% | surfaces=%d planes=%d tracks=%d tier=%s" % [
			mesh_ms,
			collision_ms,
			scan_state,
			coverage * 100.0,
			surfaces,
			planes,
			tracks_count,
			ai_tier,
		]
		mesh_ai_included = true
		_btn_mesh_toggle.text = "Pausar Scan" if active else "Reanudar Scan"
	if not mesh_ai_included:
		mesh_summary += "\nIA espacial: tracks=%d tier=%s" % [tracks_count, ai_tier]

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
	_mark_capability("LOD")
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
		_mark_capability("PLY")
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
			_mark_capability("Cam")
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
		_mark_capability("Depth")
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
		_mark_capability("YOLO")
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
	var models: PackedStringArray = _ai_mgr.call("list_available_models", true)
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


# --- Demo mode, demo tour and capability counter ----------------------------

## True while the local demo mode is active.
func is_demo_mode() -> bool:
	return _demo_mode


## Turns the demo mode on or off and mirrors it to the SpatialEnvironment.
## When the environment does not own the demo mode, the Pico spatial mesh
## manager is used instead: it serves the procedural demo room.
func enable_demo_mode(enabled: bool) -> void:
	_demo_mode = enabled
	if _ensure_spatial_env():
		if _spatial_env.has_method("enable_demo_mode"):
			_spatial_env.call("enable_demo_mode", enabled)
		elif _mesh_mgr != null and _mesh_mgr.has_method("set_demo_mode"):
			_mesh_mgr.call("set_demo_mode", enabled)
	_update_demo_button()
	_append_log("[color=#a78bfa]Modo Demo: %s[/color]" % ("ON" if enabled else "OFF"))
	_set_status("Modo Demo %s." % ("activado" if enabled else "desactivado"))


## Marks one of the nine demo capabilities as exercised.
func mark_capability(cap_name: String) -> void:
	_mark_capability(cap_name)


## Exercises count as (done, total) for the nine demo capabilities.
func capability_count() -> Vector2i:
	var done := 0
	for value in _capabilities.values():
		if bool(value):
			done += 1
	return Vector2i(done, CAPABILITIES.size())


## Reflects the layout visual mode selected elsewhere (demo tour).
func set_layout_mode_display(mode: int) -> void:
	_layout_visual_mode = posmod(mode, LAYOUT_MODE_NAMES.size())
	_update_layout_button()


## The workspace coordinator, when this panel runs inside the main scene.
func _find_coordinator() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var current := tree.current_scene
	if current != null:
		var direct := current.get_node_or_null(^"Coordinator") as Node
		if direct != null:
			return direct
	if tree.root != null:
		return tree.root.find_child("Coordinator", true, false) as Node
	return null


func _mark_capability(cap_name: String) -> void:
	if not _capabilities.has(cap_name):
		return
	if bool(_capabilities[cap_name]):
		return
	_capabilities[cap_name] = true
	_update_capability_label()


func _update_capability_label() -> void:
	if _capability_label == null:
		return
	var counts := capability_count()
	_capability_label.text = "Probadas: %d/%d" % [counts.x, counts.y]


func _update_demo_button() -> void:
	if _btn_demo_mode != null:
		_btn_demo_mode.text = "Modo Demo: ON" if _demo_mode else "Modo Demo: OFF"


func _update_layout_button() -> void:
	if _btn_layout_mode != null:
		_btn_layout_mode.text = "Layout: %s" % LAYOUT_MODE_NAMES[_layout_visual_mode]


## Mirrors the demo mode owned by the SpatialEnvironment or, when the
## environment does not expose one, by the Pico spatial mesh manager.
func _sync_demo_mode_from_env() -> void:
	if _spatial_env == null:
		return
	var env_demo := false
	if _spatial_env.has_method("is_demo_mode"):
		env_demo = bool(_spatial_env.call("is_demo_mode"))
	elif _is_manager_demo_mode():
		env_demo = true
	else:
		return
	if env_demo == _demo_mode:
		return
	_demo_mode = env_demo
	_update_demo_button()


## True when the Pico spatial mesh manager serves the procedural demo room.
func _is_manager_demo_mode() -> bool:
	if _mesh_mgr == null or not _mesh_mgr.has_method("is_demo_mode"):
		return false
	return bool(_mesh_mgr.call("is_demo_mode"))


func _on_demo_mode_pressed() -> void:
	enable_demo_mode(not _demo_mode)


func _on_demo_tour_pressed() -> void:
	var coordinator := _find_coordinator()
	if coordinator == null or not coordinator.has_method("run_full_demo_showcase"):
		_set_status("Coordinator no disponible para el Demo Tour.")
		return
	coordinator.call("run_full_demo_showcase")
	_append_log("[color=#38bdf8]Demo Tour: secuencia completa iniciada (8 pasos).[/color]")
	_set_status("Demo Tour en marcha...")


func _on_spawn_note_pressed() -> void:
	var coordinator := _find_coordinator()
	if coordinator == null or not coordinator.has_method("spawn_spatial_note"):
		_set_status("Coordinator no disponible para notas 3D.")
		return
	var note := coordinator.call("spawn_spatial_note") as Node3D
	if note == null:
		_set_status("No se pudo crear la nota 3D.")
		return
	_mark_capability("Nota3D")
	_append_log("[color=#f472b6]Nota 3D creada en el espacio.[/color]")
	_set_status("Nota 3D creada.")


func _on_layout_demo_pressed() -> void:
	if not _ensure_spatial_env():
		_set_status("SpatialEnvironment no disponible.")
		return
	if _spatial_env.has_method("trigger_demo_room_refinement"):
		_spatial_env.call("trigger_demo_room_refinement")
		_mark_capability("Layout")
		_append_log("[color=#34d399]Refinado de layout (SpatialLM) solicitado.[/color]")
		_set_status("Layout Demo en marcha...")
		return
	if _cloud_client != null and bool(_cloud_client.call("is_spatial_endpoint_configured")):
		var sent := bool(_spatial_env.call("request_cloud_room_refinement", "Indoor room layout"))
		if sent:
			_mark_capability("Layout")
			_append_log("[color=#38bdf8]Refinado de layout enviado al endpoint Cloud.[/color]")
			_set_status("Layout Demo (Cloud) en marcha...")
		else:
			_append_log("[color=#fbbf24]Escaneá el Scene Mesh antes de refinar el layout.[/color]")
			_set_status("Mesh vacío para refinar.")
		return
	var builder := _room_layout_builder()
	if builder != null and builder.has_method("load_saved_layout"):
		if bool(builder.call("load_saved_layout")):
			_mark_capability("Layout")
			_append_log("[color=#34d399]Layout refinado local recargado desde disco.[/color]")
			_set_status("Layout local recargado.")
			return
	_append_log("[color=#94a3b8]Sin refinador de layout disponible en este runtime.[/color]")
	_set_status("Refinado de layout no disponible.")


func _on_layout_mode_pressed() -> void:
	if not _ensure_spatial_env():
		_set_status("SpatialEnvironment no disponible.")
		return
	_layout_visual_mode = posmod(_layout_visual_mode + 1, LAYOUT_MODE_NAMES.size())
	_apply_layout_visual_mode(_layout_visual_mode)
	_mark_capability("Layout")
	_append_log("[color=#a78bfa]Modo layout -> %s[/color]" % LAYOUT_MODE_NAMES[_layout_visual_mode])
	_set_status("Layout visual: %s" % LAYOUT_MODE_NAMES[_layout_visual_mode])


func _on_nim_demo_pressed() -> void:
	if not _ensure_spatial_env():
		_set_status("SpatialEnvironment no disponible.")
		return
	if _spatial_env.has_method("trigger_demo_nim_analysis"):
		_spatial_env.call("trigger_demo_nim_analysis")
		_mark_capability("NIM")
		_set_status("NIM VLM: análisis solicitado.")
		return
	if _cloud_client == null or not bool(_cloud_client.call("is_nim_configured")):
		_append_log("[color=#94a3b8]NIM VLM necesita un endpoint Vision Cloud (Fase 2). El resto del pipeline ya corre 100% on-device.[/color]")
		_set_status("NIM VLM sin endpoint configurado.")
		return
	var jpeg := _latest_keyframe_jpeg()
	if jpeg.is_empty():
		_set_status("Sin keyframes de cámara para analizar.")
		return
	var sent := bool(_cloud_client.call("analyze_view_with_nim", jpeg, "Describe this indoor room for a spatial computing demo."))
	if sent:
		_mark_capability("NIM")
		_set_status("NIM VLM: análisis en marcha...")
	else:
		_set_status("NIM VLM: la solicitud falló.")


## Applies a layout visual mode to the refined layout, when one is available.
func _apply_layout_visual_mode(mode: int) -> void:
	if not _ensure_spatial_env():
		return
	if _spatial_env.has_method("set_refined_layout_mode"):
		_spatial_env.call("set_refined_layout_mode", mode)
		return
	var builder := _room_layout_builder()
	if builder != null and builder.has_method("set_visual_mode"):
		builder.call("set_visual_mode", mode)


## The RoomLayoutBuilder of the SpatialEnvironment, when it exposes one.
func _room_layout_builder() -> Node3D:
	if _spatial_env == null or not _spatial_env.has_method("get_room_layout_builder"):
		return null
	return _spatial_env.call("get_room_layout_builder") as Node3D


## JPEG bytes of the most recent camera keyframe, empty when there is none.
func _latest_keyframe_jpeg() -> PackedByteArray:
	if _ai_mgr == null or not _ai_mgr.has_method("get_cached_keyframes"):
		return PackedByteArray()
	var frames: Variant = _ai_mgr.call("get_cached_keyframes")
	if not (frames is Array):
		return PackedByteArray()
	var list: Array = frames
	for i in range(list.size() - 1, -1, -1):
		var frame: Variant = list[i]
		if not (frame is Dictionary):
			continue
		var frame_data: Dictionary = frame
		var img := frame_data.get("image", null) as Image
		if img == null or img.is_empty():
			continue
		return img.save_jpg_to_buffer(0.8)
	return PackedByteArray()


func _on_mesh_started() -> void:
	_append_log("[color=#34d399]XR_BD_spatial_mesh iniciado correctamente.[/color]")
	if _is_manager_demo_mode():
		_mark_capability("Mesh")
		_append_log("[color=#a78bfa]Malla demo procedural servida por el manager.[/color]")
	_refresh_diagnostics()


func _on_first_mesh_received() -> void:
	_mark_capability("Mesh")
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
	_mark_capability("Depth")
	var src_w := int(stats.get("src_width", 0))
	var src_h := int(stats.get("src_height", 0))
	var c_val := float(stats.get("center", 0.0))
	_update_preview_image(image, "Depth-Anything NPU (%dx%d · centro %.2f)" % [src_w, src_h, c_val])
	_set_status("Depth NPU actualizado (min=%.2f max=%.2f)" % [float(stats.get("min", 0.0)), float(stats.get("max", 0.0))])


func _on_detections_ready(detections: Array) -> void:
	if detections.is_empty():
		_set_status("YOLOv11 NPU: 0 objetos visibles")
		return
	_mark_capability("YOLO")
	var lines := PackedStringArray()
	var sig_parts := PackedStringArray()
	var limit := mini(6, detections.size())
	for i in range(limit):
		var d: Dictionary = detections[i]
		var lbl_str: String = String(d.get("label", "obj"))
		var pct := int(round(float(d.get("confidence", 0.0)) * 100.0))
		var dist := float(d.get("distance", 0.0))
		var src := "mesh" if bool(d.get("hit_mesh", false)) else "est"
		lines.append("• %s %d%% (%.1fm · %s)" % [lbl_str, pct, dist, src])
		sig_parts.append("%s:%d" % [lbl_str, int(round(dist * 10.0))])
	_set_status("YOLOv11 3D: %d objetos" % detections.size())

	var sig := ",".join(sig_parts)
	var now_msec := Time.get_ticks_msec()
	if sig != _last_yolo_log_sig or (now_msec - _last_yolo_log_msec) >= 4000:
		_last_yolo_log_sig = sig
		_last_yolo_log_msec = now_msec
		_append_log("[b][color=#22d3ee]YOLOv11 3D (%d):[/color][/b]\n%s" % [detections.size(), "\n".join(lines)])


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


func _on_room_layout_received(layout: Dictionary) -> void:
	_mark_capability("Layout")
	_append_log("[color=#34d399]Layout refinado recibido del Cloud (%d claves).[/color]" % layout.size())
	_set_status("Layout refinado recibido.")


func _on_room_glb_received(scene_root: Node3D) -> void:
	if scene_root == null:
		return
	_append_log("[color=#34d399]Escena GLB de la sala reconstruida y colocada en el espacio.[/color]")
	_set_status("GLB de la sala recibido.")


func _on_vlm_analysis_received(text: String, _raw: Dictionary) -> void:
	_mark_capability("NIM")
	_append_log("[color=#22d3ee]NIM VLM:[/color]\n%s" % text)
	_set_status("Análisis NIM recibido.")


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

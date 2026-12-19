extends Node3D
## Sensor Lab: banco de pruebas real de cámaras y sensores del PICO 4 Ultra.
## Se abre desde el botón "🔬 Sensores" del menú de la mano derecha
## (HandGaugeMenu3D). Permite probar cada fuente por separado, ver la señal en
## vivo y medir su calidad orientativa antes de decidir si sirve para el caso.
##
## Pruebas incluidas:
##   - RGB izquierda / RGB derecha: frames reales vía PicoOnDeviceAiManager
##     (XR_BD_camera_image), FPS medido, brillo/contraste/nitidez, intrínsecos
##     y guardado de muestra JPG + JSON para inspección offline.
##   - Profundidad: estado de iToF (no expuesto) + Depth IA local por SecureMR
##     (modelo NPU, claramente etiquetado como "no iToF").
##   - Manos: tracking OpenXR por mano, fuente, pose, pinza y resumen.
##   - Cuerpo / Motion Trackers: diagnóstico de extensión y limitación actual.
##   - Pose 6DoF / IMU: pose de cabeza, velocidad estimada, mandos y FPS.
##   - Malla espacial: iniciar/pausar escaneo, stats y cobertura.
##   - Planos / Escena: contadores, extensiones y Room Capture.
##   - Anclas: trackers de ancla y extensiones disponibles.
##
## En Desktop usa el modo demo existente (cámara/NPU simulados) para poder
## validar la UI sin visor; no etiqueta esos datos como captura real.

signal closed()

const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

const PANEL_SIZE := Vector2(0.84, 0.525)
const PIXEL_SIZE := Vector2i(1280, 800)
const CAMERA_PERMISSION := "android.permission.CAMERA"
const SAMPLE_DIR_NAME := "sensor_lab"
const CAMERA_REQUEST_WIDTH := 640
const CAMERA_REQUEST_HEIGHT := 480
const CAMERA_REQUEST_FPS := 15
const METRICS_REFRESH_SEC := 0.25
const QUALITY_CALC_INTERVAL_MS := 250

const COLOR_OK := Color(0.42, 0.98, 0.68, 1.0)
const COLOR_WARN := Color(1.0, 0.78, 0.36, 1.0)
const COLOR_OFF := Color(0.95, 0.58, 0.62, 1.0)
const COLOR_DEMO := Color(0.80, 0.70, 1.0, 1.0)
const COLOR_MUTED := Color(0.68, 0.78, 0.92, 0.95)
const COLOR_TEXT := Color(0.94, 0.97, 1.0, 1.0)
const COLOR_FOOTER := Color(0.60, 0.88, 1.0, 0.95)

const TEST_ORDER: Array[String] = [
	"cam_left",
	"stereo",
	"cam_right",
	"depth",
	"hands",
	"body",
	"pose",
	"mesh",
	"planes",
	"anchors",
]

const TEST_LABELS := {
	"cam_left": "📷 RGB Izquierda",
	"stereo": "👓 Estéreo L+R",
	"cam_right": "📷 RGB Derecha",
	"depth": "🌊 Profundidad (iToF)",
	"hands": "✋ Manos (26 joints)",
	"body": "🧍 Cuerpo / Trackers",
	"pose": "🧭 Pose 6DoF / IMU",
	"mesh": "🧱 Malla espacial",
	"planes": "📐 Planos / Escena",
	"anchors": "📌 Anclas",
}

const TEST_TITLES := {
	"cam_left": "Cámara RGB · Izquierda (passthrough)",
	"stereo": "Cámara estéreo · L + R simultáneo",
	"cam_right": "Cámara RGB · Derecha (passthrough)",
	"depth": "Profundidad · iToF / SecureMR",
	"hands": "Manos · OpenXR Hand Tracking",
	"body": "Cuerpo · PICO Motion Trackers (24 joints)",
	"pose": "Pose 6DoF · Cabeza / Mandos / IMU",
	"mesh": "Malla espacial · XR_BD_spatial_mesh",
	"planes": "Planos y Escena · Room Understanding",
	"anchors": "Anclas espaciales",
}

const BODY_BONES: Array[int] = [-1, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9, 12, 13, 14, 16, 17, 18, 19, 20, 21]

var _surface: MeshInstance3D = null
var _viewport: SubViewport = null
var _collider: Area3D = null
var _bridge: Node3D = null

var _title_lbl: Label = null
var _availability_lbl: Label = null
var _list_vbox: VBoxContainer = null
var _preview_rect: TextureRect = null
var _preview_rect_right: TextureRect = null
var _preview_placeholder: Label = null
var _preview_badge: Label = null
var _body_canvas: Control = null
var _metrics_lbl: Label = null
var _action_row: HBoxContainer = null
var _primary_btn: Button = null
var _secondary_btn: Button = null
var _footer_lbl: Label = null
var _test_buttons: Dictionary = {}

var _panel_open := false
var _anchor_xf := Transform3D.IDENTITY
var _selected := "cam_left"
var _preview_tex: ImageTexture = null
var _preview_tex_right: ImageTexture = null

var _xr_mgr: Node = null
var _spatial_env: Node3D = null
var _ai_mgr: Node3D = null
var _mesh_mgr: Node3D = null
var _cam_ext: Object = null
var _body_ext: Object = null

var _open_elapsed := 0.0
var _last_refresh_msec := 0
var _last_quality_calc_msec := 0

# Stereo test state
var _stereo_owned := false
var _stereo_request_pending := false
var _stereo_metrics: Dictionary = {}

# Body test state
var _body_joints: Array = []
var _body_all_tracked := false
var _body_last_update_msec := 0
var _body_last_timestamp_ns := 0
var _body_streaming_enabled := false

# Camera test state
var _camera_owned := false
var _cam_request_pending := false
var _cam_requested_pos := -1
var _cam_frame_count := 0
var _cam_window_start_msec := 0
var _cam_window_frames := 0
var _cam_measured_fps := 0.0
var _cam_last_frame_msec := 0
var _cam_latest_image: Image = null
var _cam_brightness := 0.0
var _cam_contrast := 0.0
var _cam_sharpness := 0.0
var _cam_quality_valid := false
var _cam_intrinsics_txt := "—"
var _cam_pose_txt := "—"
var _cam_inventory: Array = []
var _cam_inventory_txt := "sin enumerar"
var _cam_inventory_msec := 0
var _save_counter := 0

# Depth test state
var _depth_owned := false
var _depth_latest_image: Image = null
var _depth_stats: Dictionary = {}
var _depth_models: PackedStringArray = PackedStringArray()
var _depth_models_scanned := false

# Pose test state
var _pose_prev_pos := Vector3.ZERO
var _pose_prev_msec := 0
var _pose_speed := 0.0
var _pose_has_prev := false


func _ready() -> void:
	_build_ui()
	visible = false
	scale = Vector3(0.9, 0.9, 0.9)
	if _collider != null:
		_collider.visible = false
		_collider.collision_layer = 0
		_collider.monitorable = false
	call_deferred("_ensure_runtime")


func _exit_tree() -> void:
	_stop_owned_camera()
	_stop_owned_depth()
	_set_body_streaming(false)
	_disconnect_ai_signals()
	if _body_ext != null and _body_ext.has_signal("joints_updated") and _body_ext.is_connected("joints_updated", _on_body_joints_updated):
		_body_ext.disconnect("joints_updated", _on_body_joints_updated)


# --- Public API -------------------------------------------------------------

func set_open(open: bool, anchor_xf: Transform3D = Transform3D.IDENTITY) -> void:
	if not open:
		if not _panel_open:
			return
		_panel_open = false
		_stop_owned_camera()
		_stop_owned_depth()
		_set_body_streaming(false)
		if _body_canvas != null:
			_body_canvas.visible = false
		if _viewport != null:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _collider != null:
			_collider.visible = false
			_collider.collision_layer = 0
			_collider.monitorable = false
		visible = false
		closed.emit()
		return

	_panel_open = true
	if anchor_xf != Transform3D.IDENTITY:
		_anchor_xf = anchor_xf
		global_position = anchor_xf.origin
		_snap_face_camera()
	visible = true
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if _collider != null:
		_collider.visible = true
		_collider.collision_layer = 2
		_collider.monitorable = true
	_open_elapsed = 0.0
	_last_refresh_msec = 0
	_ensure_runtime()
	_refresh_camera_inventory(true)
	_prepare_test(_selected, true)
	_refresh_visible_test(true)
	VisionOSMotionScript.spring_to(self, "scale", Vector3.ONE, 0.22)


func is_panel_open() -> bool:
	return _panel_open


func get_selected_test() -> String:
	return _selected


func get_test_ids() -> Array[String]:
	return TEST_ORDER.duplicate()


func select_test(test_id: String) -> void:
	if not TEST_LABELS.has(test_id):
		return
	if _selected == test_id and _panel_open:
		_refresh_visible_test(true)
		return
	_selected = test_id
	var btn := _test_buttons.get(test_id) as Button
	if btn != null:
		btn.button_pressed = true
	_prepare_test(test_id, true)
	_refresh_visible_test(true)


# --- UI construction --------------------------------------------------------

func _build_ui() -> void:
	_surface = MeshInstance3D.new()
	_surface.name = "Surface"
	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE
	_surface.mesh = quad
	add_child(_surface)

	_viewport = SubViewport.new()
	_viewport.name = "SensorLabViewport"
	_viewport.size = PIXEL_SIZE
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.msaa_2d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _viewport.get_texture()
	_surface.material_override = mat

	var root_panel := PanelContainer.new()
	root_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_panel.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(Color("#071120"), 0.94, 26))
	_viewport.add_child(root_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	root_panel.add_child(margin)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	margin.add_child(outer)

	outer.add_child(_build_header())
	outer.add_child(_build_body())
	outer.add_child(_build_footer())

	_collider = Area3D.new()
	_collider.name = "SensorLabCollider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(PANEL_SIZE.x, PANEL_SIZE.y, 0.024)
	shape.shape = box
	_collider.add_child(shape)
	add_child(_collider)

	_bridge = ViewportBridgeScript.new()
	_bridge.name = "Bridge"
	_bridge.set("sub_viewport_path", NodePath("../SensorLabViewport"))
	_bridge.set("surface_path", NodePath("../Surface"))
	_bridge.set("collider_path", NodePath("../SensorLabCollider"))
	add_child(_bridge)


func _build_header() -> Control:
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 58)
	header.add_theme_constant_override("separation", 14)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 0)
	var title := Label.new()
	title.text = "🧪 SENSOR LAB · PICO 4 ULTRA"
	title.add_theme_font_size_override("font_size", 25)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	title_col.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Probá cada cámara/sensor en vivo · calidad orientativa y utilidad"
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", COLOR_MUTED)
	title_col.add_child(subtitle)
	header.add_child(title_col)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.theme = VisionOSThemeScript.make_button_theme(Color("#fb7185"))
	close_btn.custom_minimum_size = Vector2(58, 52)
	close_btn.add_theme_font_size_override("font_size", 22)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree(), global_position)
		set_open(false)
	)
	header.add_child(close_btn)
	return header


func _build_body() -> Control:
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)

	# Left list
	var list_panel := PanelContainer.new()
	list_panel.custom_minimum_size = Vector2(292, 0)
	list_panel.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(Color(0.06, 0.11, 0.21), 0.90, 18))
	body.add_child(list_panel)

	var list_margin := MarginContainer.new()
	list_margin.add_theme_constant_override("margin_left", 10)
	list_margin.add_theme_constant_override("margin_right", 10)
	list_margin.add_theme_constant_override("margin_top", 10)
	list_margin.add_theme_constant_override("margin_bottom", 10)
	list_panel.add_child(list_margin)

	var list_col := VBoxContainer.new()
	list_col.add_theme_constant_override("separation", 8)
	list_margin.add_child(list_col)

	var list_title := Label.new()
	list_title.text = "CÁMARAS Y SENSORES"
	list_title.add_theme_font_size_override("font_size", 14)
	list_title.add_theme_color_override("font_color", COLOR_MUTED)
	list_col.add_child(list_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_col.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 7)
	scroll.add_child(_list_vbox)

	var btn_theme: Theme = VisionOSThemeScript.make_button_theme(Color("#38bdf8"))
	var group := ButtonGroup.new()
	for test_id in TEST_ORDER:
		var btn := Button.new()
		btn.name = "Test_" + test_id
		btn.text = String(TEST_LABELS.get(test_id, test_id))
		btn.theme = btn_theme
		btn.toggle_mode = true
		btn.button_group = group
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 16)
		btn.pressed.connect(_on_test_button_pressed.bind(test_id))
		_list_vbox.add_child(btn)
		_test_buttons[test_id] = btn

	# Right detail
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	body.add_child(right)

	var title_row := HBoxContainer.new()
	title_row.custom_minimum_size = Vector2(0, 44)
	title_row.add_theme_constant_override("separation", 12)
	right.add_child(title_row)

	_title_lbl = Label.new()
	_title_lbl.text = "Cámara RGB · Izquierda (passthrough)"
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_lbl.clip_text = true
	_title_lbl.add_theme_font_size_override("font_size", 23)
	_title_lbl.add_theme_color_override("font_color", COLOR_TEXT)
	title_row.add_child(_title_lbl)

	_availability_lbl = Label.new()
	_availability_lbl.text = "● DISPONIBLE"
	_availability_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_availability_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_availability_lbl.add_theme_font_size_override("font_size", 16)
	_availability_lbl.add_theme_color_override("font_color", COLOR_OK)
	title_row.add_child(_availability_lbl)

	var preview_panel := PanelContainer.new()
	preview_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_panel.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(Color(0.02, 0.035, 0.07), 0.90, 18))
	right.add_child(preview_panel)

	var preview_area := Control.new()
	preview_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_area.clip_contents = true
	preview_panel.add_child(preview_area)

	var preview_row := HBoxContainer.new()
	preview_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	preview_row.add_theme_constant_override("separation", 6)
	preview_area.add_child(preview_row)

	_preview_rect = TextureRect.new()
	_preview_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_rect.visible = false
	preview_row.add_child(_preview_rect)

	_preview_rect_right = TextureRect.new()
	_preview_rect_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_rect_right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_rect_right.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_rect_right.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_rect_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_rect_right.visible = false
	preview_row.add_child(_preview_rect_right)

	_preview_placeholder = Label.new()
	_preview_placeholder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_preview_placeholder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_placeholder.add_theme_font_size_override("font_size", 22)
	_preview_placeholder.add_theme_color_override("font_color", Color(0.82, 0.90, 1.0, 0.92))
	_preview_placeholder.text = "Esperando frame…"
	preview_area.add_child(_preview_placeholder)

	_preview_badge = Label.new()
	_preview_badge.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_preview_badge.position = Vector2(14, 10)
	_preview_badge.add_theme_font_size_override("font_size", 15)
	_preview_badge.add_theme_color_override("font_color", COLOR_TEXT)
	_preview_badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_preview_badge.add_theme_constant_override("outline_size", 6)
	_preview_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_badge.visible = false
	preview_area.add_child(_preview_badge)

	# 2D live stick-figure preview for the body tracking test.
	_body_canvas = Control.new()
	_body_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_body_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_canvas.visible = false
	_body_canvas.draw.connect(_on_body_canvas_draw)
	preview_area.add_child(_body_canvas)

	var metrics_panel := PanelContainer.new()
	metrics_panel.custom_minimum_size = Vector2(0, 178)
	metrics_panel.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(Color(0.05, 0.09, 0.17), 0.88, 16))
	right.add_child(metrics_panel)

	var metrics_margin := MarginContainer.new()
	metrics_margin.add_theme_constant_override("margin_left", 12)
	metrics_margin.add_theme_constant_override("margin_right", 12)
	metrics_margin.add_theme_constant_override("margin_top", 8)
	metrics_margin.add_theme_constant_override("margin_bottom", 8)
	metrics_panel.add_child(metrics_margin)

	_metrics_lbl = Label.new()
	_metrics_lbl.text = ""
	_metrics_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_metrics_lbl.add_theme_font_size_override("font_size", 16)
	_metrics_lbl.add_theme_color_override("font_color", COLOR_TEXT)
	_metrics_lbl.add_theme_constant_override("line_spacing", 2)
	metrics_margin.add_child(_metrics_lbl)

	_action_row = HBoxContainer.new()
	_action_row.custom_minimum_size = Vector2(0, 54)
	_action_row.add_theme_constant_override("separation", 12)
	right.add_child(_action_row)

	var action_theme: Theme = VisionOSThemeScript.make_button_theme(Color("#34d399"))
	_primary_btn = Button.new()
	_primary_btn.theme = action_theme
	_primary_btn.text = "Iniciar cámara"
	_primary_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_primary_btn.custom_minimum_size = Vector2(0, 54)
	_primary_btn.add_theme_font_size_override("font_size", 18)
	_primary_btn.focus_mode = Control.FOCUS_NONE
	_primary_btn.pressed.connect(_on_primary_pressed)
	_action_row.add_child(_primary_btn)

	_secondary_btn = Button.new()
	_secondary_btn.theme = action_theme
	_secondary_btn.text = "Guardar muestra"
	_secondary_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_secondary_btn.custom_minimum_size = Vector2(0, 54)
	_secondary_btn.add_theme_font_size_override("font_size", 17)
	_secondary_btn.focus_mode = Control.FOCUS_NONE
	_secondary_btn.pressed.connect(_on_secondary_pressed)
	_action_row.add_child(_secondary_btn)

	return body


func _build_footer() -> Control:
	_footer_lbl = Label.new()
	_footer_lbl.text = "Apunta con el rayo o toca con el índice · datos reales del visor; en Desktop usa demo simulado."
	_footer_lbl.custom_minimum_size = Vector2(0, 22)
	_footer_lbl.clip_text = true
	_footer_lbl.add_theme_font_size_override("font_size", 14)
	_footer_lbl.add_theme_color_override("font_color", COLOR_FOOTER)
	return _footer_lbl


# --- Runtime binding --------------------------------------------------------

func _ensure_runtime() -> void:
	if not is_inside_tree():
		return
	if _xr_mgr == null or not is_instance_valid(_xr_mgr):
		_xr_mgr = get_tree().get_first_node_in_group("xr_manager")
	if _spatial_env == null or not is_instance_valid(_spatial_env):
		_spatial_env = get_tree().get_first_node_in_group("spatial_environment") as Node3D
		if _spatial_env == null and get_tree().root != null:
			_spatial_env = get_tree().root.find_child("SpatialEnvironment", true, false) as Node3D
	if _spatial_env != null and is_instance_valid(_spatial_env):
		if _spatial_env.has_method("get_ondevice_ai_manager"):
			var ai_v: Variant = _spatial_env.call("get_ondevice_ai_manager")
			if ai_v is Node3D and is_instance_valid(ai_v as Node3D):
				_ai_mgr = ai_v as Node3D
		if _spatial_env.has_method("get_pico_mesh_manager"):
			var mesh_v: Variant = _spatial_env.call("get_pico_mesh_manager")
			if mesh_v is Node3D and is_instance_valid(mesh_v as Node3D):
				_mesh_mgr = mesh_v as Node3D
	if _cam_ext == null and Engine.has_singleton("OpenXRBdCameraImageExtension"):
		_cam_ext = Engine.get_singleton("OpenXRBdCameraImageExtension")
	if _body_ext == null and Engine.has_singleton("OpenXRBdBodyTrackingExtension"):
		_body_ext = Engine.get_singleton("OpenXRBdBodyTrackingExtension")
		if _body_ext.has_signal("joints_updated") and not _body_ext.is_connected("joints_updated", _on_body_joints_updated):
			_body_ext.connect("joints_updated", _on_body_joints_updated)
	_connect_ai_signals()


func _connect_ai_signals() -> void:
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		return
	_connect_if_needed("camera_started", "_on_camera_started")
	_connect_if_needed("camera_started_at", "_on_camera_started_at")
	_connect_if_needed("keyframe_captured", "_on_keyframe_captured")
	_connect_if_needed("depth_map_ready", "_on_depth_map_ready")
	_connect_if_needed("error_reported", "_on_ai_error_reported")
	_connect_if_needed("npu_state_changed", "_on_npu_state_changed")


func _connect_if_needed(sig: String, method: String) -> void:
	if _ai_mgr == null or not _ai_mgr.has_signal(sig):
		return
	var cb := Callable(self, method)
	if not _ai_mgr.is_connected(sig, cb):
		_ai_mgr.connect(sig, cb)


func _disconnect_ai_signals() -> void:
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		return
	for pair in [
		["camera_started", "_on_camera_started"],
		["camera_started_at", "_on_camera_started_at"],
		["keyframe_captured", "_on_keyframe_captured"],
		["depth_map_ready", "_on_depth_map_ready"],
		["error_reported", "_on_ai_error_reported"],
		["npu_state_changed", "_on_npu_state_changed"],
	]:
		var sig := String(pair[0])
		var cb := Callable(self, String(pair[1]))
		if _ai_mgr.has_signal(sig) and _ai_mgr.is_connected(sig, cb):
			_ai_mgr.disconnect(sig, cb)


# --- Test lifecycle ---------------------------------------------------------

func _on_test_button_pressed(test_id: String) -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	select_test(test_id)


func _prepare_test(test_id: String, _changed: bool) -> void:
	_title_lbl.text = String(TEST_TITLES.get(test_id, test_id))
	_stop_owned_camera()
	if test_id != "depth":
		_stop_owned_depth()
	_set_body_streaming(test_id == "body")
	if test_id == "body":
		_body_joints = []
		_body_all_tracked = false
		_body_last_update_msec = 0
		_body_last_timestamp_ns = 0
	if test_id == "cam_left" or test_id == "cam_right":
		_clear_preview()
		_reset_camera_metrics()
		_refresh_camera_inventory(true)
		if _panel_open:
			var pos := 2 if test_id == "cam_left" else 3
			_start_camera_position(pos)
	elif test_id == "stereo":
		_clear_preview()
		_reset_stereo_metrics()
		_refresh_camera_inventory(true)
		if _panel_open:
			_start_stereo_stream()
	elif test_id == "depth":
		_clear_preview()
		_depth_latest_image = null
		_depth_stats = {}
		_refresh_depth_models(false)
		_pose_has_prev = false
	else:
		_clear_preview()
		if test_id == "pose":
			_pose_has_prev = false
			_pose_speed = 0.0


func _clear_preview() -> void:
	_preview_tex = null
	_preview_tex_right = null
	if _preview_rect != null:
		_preview_rect.texture = null
		_preview_rect.visible = false
	if _preview_rect_right != null:
		_preview_rect_right.texture = null
		_preview_rect_right.visible = false
	if _body_canvas != null:
		_body_canvas.visible = false
		_body_canvas.queue_redraw()
	if _preview_placeholder != null:
		_preview_placeholder.visible = true
	if _preview_badge != null:
		_preview_badge.visible = false


func _set_metrics(text: String) -> void:
	if _metrics_lbl != null:
		_metrics_lbl.text = text


func _set_placeholder(text: String) -> void:
	if _preview_placeholder == null:
		return
	_preview_placeholder.text = text
	_preview_placeholder.visible = true
	if _preview_rect != null:
		_preview_rect.visible = false
	if _preview_rect_right != null:
		_preview_rect_right.visible = false
	if _body_canvas != null:
		_body_canvas.visible = false
	if _preview_badge != null:
		_preview_badge.visible = false


func _update_rect_texture(rect: TextureRect, tex: ImageTexture, image: Image) -> ImageTexture:
	if image == null or image.is_empty() or rect == null:
		return tex
	if tex == null or tex.get_width() != image.get_width() or tex.get_height() != image.get_height() or tex.get_format() != image.get_format():
		tex = ImageTexture.create_from_image(image)
		rect.texture = tex
	else:
		tex.update(image)
	return tex


func _set_preview_image(image: Image, badge: String) -> void:
	if image == null or image.is_empty():
		return
	_preview_tex = _update_rect_texture(_preview_rect, _preview_tex, image)
	_preview_rect.visible = true
	if _preview_rect_right != null:
		_preview_rect_right.visible = false
	if _body_canvas != null:
		_body_canvas.visible = false
	_preview_placeholder.visible = false
	_preview_badge.visible = true
	_preview_badge.text = badge


func _set_footer(text: String, color: Color = COLOR_FOOTER) -> void:
	if _footer_lbl == null:
		return
	_footer_lbl.text = text
	_footer_lbl.add_theme_color_override("font_color", color)


func _set_availability(text: String, color: Color) -> void:
	if _availability_lbl == null:
		return
	_availability_lbl.text = text
	_availability_lbl.add_theme_color_override("font_color", color)


func _set_actions(primary_text: String, primary_visible: bool, secondary_text: String = "", secondary_visible: bool = false, primary_disabled: bool = false, secondary_disabled: bool = false) -> void:
	if _action_row == null:
		return
	_action_row.visible = primary_visible or secondary_visible
	_primary_btn.visible = primary_visible
	_secondary_btn.visible = secondary_visible
	if primary_visible:
		_primary_btn.text = primary_text
		_primary_btn.disabled = primary_disabled
	if secondary_visible:
		_secondary_btn.text = secondary_text
		_secondary_btn.disabled = secondary_disabled


# --- Camera test ------------------------------------------------------------

func _reset_camera_metrics() -> void:
	_cam_frame_count = 0
	_cam_window_start_msec = 0
	_cam_window_frames = 0
	_cam_measured_fps = 0.0
	_cam_last_frame_msec = 0
	_cam_latest_image = null
	_cam_brightness = 0.0
	_cam_contrast = 0.0
	_cam_sharpness = 0.0
	_cam_quality_valid = false
	_cam_intrinsics_txt = "—"
	_cam_pose_txt = "—"


func _is_camera_running() -> bool:
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		return false
	return bool(_ai_mgr.call("is_camera_capturing"))


func _start_camera_position(position: int) -> void:
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		_set_footer("Sin sesión XR activa: la cámara sólo está disponible en el visor.", COLOR_WARN)
		return
	if _is_camera_running() or _cam_request_pending:
		_ai_mgr.call("stop_camera_stream")
		_camera_owned = false
		_cam_request_pending = false
	_reset_camera_metrics()
	_cam_requested_pos = position
	if _cam_ext != null:
		_cam_ext.call("set_auto_emit_frames", true)
		_cam_ext.call("set_min_frame_interval_ms", 66)
	var ok := bool(_ai_mgr.call("start_camera_stream", position, CAMERA_REQUEST_WIDTH, CAMERA_REQUEST_HEIGHT, CAMERA_REQUEST_FPS, true))
	if ok:
		_camera_owned = true
		# Demo mode starts synchronously and emits camera_started before
		# start_camera_stream returns, so only stay "pending" if the camera is
		# not already capturing.
		_cam_request_pending = not _is_camera_running()
		_set_footer("Iniciando cámara %s… (el primer uso pide permiso CAMERA)" % ("izquierda" if position == 2 else "derecha"))
	else:
		if bool(_ai_mgr.call("is_demo_mode")):
			_camera_owned = true
		elif OS.has_feature("android") and not (CAMERA_PERMISSION in OS.get_granted_permissions()):
			_camera_owned = true
			_cam_request_pending = true
			_set_footer("Solicitando permiso de cámara… aceptá el diálogo en el visor.", COLOR_WARN)
		else:
			_set_footer("No se pudo iniciar la cámara. Revisá soporte XR_PICO/XR_BD y permiso CAMERA.", COLOR_WARN)


func _stop_owned_camera() -> void:
	if _stereo_owned or _stereo_request_pending:
		if _ai_mgr != null and is_instance_valid(_ai_mgr):
			if _ai_mgr.has_method("stop_stereo_stream"):
				_ai_mgr.call("stop_stereo_stream")
		_stereo_owned = false
		_stereo_request_pending = false
	if not _camera_owned and not _cam_request_pending:
		return
	if _ai_mgr != null and is_instance_valid(_ai_mgr):
		_ai_mgr.call("stop_camera_stream")
	_camera_owned = false
	_cam_request_pending = false


# --- Stereo test ------------------------------------------------------------

func _reset_stereo_metrics() -> void:
	_stereo_metrics = {
		"left_image": null,
		"right_image": null,
		"left_frames": 0,
		"right_frames": 0,
		"left_win_start": 0,
		"right_win_start": 0,
		"left_win_frames": 0,
		"right_win_frames": 0,
		"left_fps": 0.0,
		"right_fps": 0.0,
		"left_capture": 0,
		"right_capture": 0,
		"left_brightness": 0.0,
		"right_brightness": 0.0,
		"left_contrast": 0.0,
		"right_contrast": 0.0,
		"left_sharpness": 0.0,
		"right_sharpness": 0.0,
		"left_q_valid": false,
		"right_q_valid": false,
		"left_q_ms": 0,
		"right_q_ms": 0,
	}


func _is_stereo_running() -> bool:
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		return false
	if _ai_mgr.has_method("is_stereo_capturing"):
		return bool(_ai_mgr.call("is_stereo_capturing"))
	return false


func _start_stereo_stream() -> void:
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		_set_footer("Sin sesión XR activa: el estéreo sólo está disponible en el visor.", COLOR_WARN)
		return
	_reset_stereo_metrics()
	if _cam_ext != null:
		_cam_ext.call("set_min_frame_interval_ms", 66)
	var ok := bool(_ai_mgr.call("start_stereo_stream", 2, 3, CAMERA_REQUEST_WIDTH, CAMERA_REQUEST_HEIGHT, CAMERA_REQUEST_FPS, true))
	if ok:
		_stereo_owned = true
		_stereo_request_pending = not _is_stereo_running()
		_set_footer("Iniciando estéreo L+R… (el primer uso pide permiso CAMERA)")
	else:
		if bool(_ai_mgr.call("is_demo_mode")):
			_stereo_owned = true
		elif OS.has_feature("android") and not (CAMERA_PERMISSION in OS.get_granted_permissions()):
			_stereo_owned = true
			_stereo_request_pending = true
			_set_footer("Solicitando permiso de cámara para estéreo… aceptá el diálogo en el visor.", COLOR_WARN)
		else:
			_set_footer("No se pudo iniciar estéreo L+R. Revisá soporte XR_PICO/XR_BD y permiso CAMERA.", COLOR_WARN)


func _on_camera_started_at(position: int, success: bool, xr_result: int) -> void:
	if not _panel_open or _selected != "stereo":
		return
	var side_txt := "izquierda (L)" if position == 2 else ("derecha (R)" if position == 3 else "pos %d" % position)
	if success:
		_stereo_request_pending = false
		_set_footer("Estéreo: cámara %s iniciada. Esperando frames de ambas…" % side_txt)
	else:
		_set_footer("Estéreo: cámara %s falló (XrResult=%d)." % [side_txt, xr_result], COLOR_WARN)
	_refresh_visible_test(true)


func _handle_stereo_frame(frame: Dictionary) -> void:
	if not bool(frame.get("valid", false)):
		return
	var img_v: Variant = frame.get("image", null)
	if not (img_v is Image):
		return
	var img := img_v as Image
	if img == null or img.is_empty():
		return
	var slot := int(frame.get("slot", -1))
	if slot != 0 and slot != 1:
		var pos := int(frame.get("position", 0))
		if pos == 2:
			slot = 0
		elif pos == 3:
			slot = 1
	if slot < 0:
		return
	var side := "left" if slot == 0 else "right"
	var now := Time.get_ticks_msec()
	_stereo_metrics[side + "_image"] = img
	_stereo_metrics[side + "_frames"] = int(_stereo_metrics.get(side + "_frames", 0)) + 1
	var win_start := int(_stereo_metrics.get(side + "_win_start", 0))
	if win_start == 0:
		win_start = now
		_stereo_metrics[side + "_win_start"] = win_start
	var win_frames := int(_stereo_metrics.get(side + "_win_frames", 0)) + 1
	_stereo_metrics[side + "_win_frames"] = win_frames
	var elapsed := now - win_start
	if elapsed >= 1000:
		_stereo_metrics[side + "_fps"] = float(win_frames) * 1000.0 / float(elapsed)
		_stereo_metrics[side + "_win_start"] = now
		_stereo_metrics[side + "_win_frames"] = 0
	_stereo_metrics[side + "_capture"] = int(frame.get("capture_time", 0))
	var q_ms := int(_stereo_metrics.get(side + "_q_ms", 0))
	if now - q_ms >= QUALITY_CALC_INTERVAL_MS:
		_stereo_metrics[side + "_q_ms"] = now
		var q := _compute_image_quality(img)
		if not q.is_empty():
			_stereo_metrics[side + "_brightness"] = float(q.get("brightness", 0.0))
			_stereo_metrics[side + "_contrast"] = float(q.get("contrast", 0.0))
			_stereo_metrics[side + "_sharpness"] = float(q.get("sharpness", 0.0))
			_stereo_metrics[side + "_q_valid"] = true
	_update_stereo_preview()


func _update_stereo_preview() -> void:
	var limg_v: Variant = _stereo_metrics.get("left_image", null)
	var rimg_v: Variant = _stereo_metrics.get("right_image", null)
	var has_l: bool = limg_v is Image and not (limg_v as Image).is_empty()
	var has_r: bool = rimg_v is Image and not (rimg_v as Image).is_empty()
	if has_l:
		var limg := limg_v as Image
		_preview_tex = _update_rect_texture(_preview_rect, _preview_tex, limg)
	if has_r:
		var rimg := rimg_v as Image
		_preview_tex_right = _update_rect_texture(_preview_rect_right, _preview_tex_right, rimg)
	if has_l or has_r:
		_preview_rect.visible = has_l
		_preview_rect_right.visible = has_r
		if _body_canvas != null:
			_body_canvas.visible = false
		_preview_placeholder.visible = false
		_preview_badge.visible = true
		var ltxt := "L esperando…"
		if has_l:
			var limg := limg_v as Image
			ltxt = "L %dx%d" % [limg.get_width(), limg.get_height()]
		var rtxt := "R esperando…"
		if has_r:
			var rimg := rimg_v as Image
			rtxt = "R %dx%d" % [rimg.get_width(), rimg.get_height()]
		var demo_txt := " (DEMO)" if _ai_mgr != null and bool(_ai_mgr.call("is_demo_mode")) else ""
		_preview_badge.text = "ESTÉREO%s · %s | %s" % [demo_txt, ltxt, rtxt]
	else:
		_preview_rect.visible = false
		_preview_rect_right.visible = false
		_preview_badge.visible = false
		_preview_placeholder.visible = true


func _exposure_label(mean: float) -> String:
	if mean < 40.0:
		return "oscura"
	if mean > 215.0:
		return "sobreexpuesta"
	return "OK"


func _refresh_stereo_test() -> void:
	_refresh_camera_inventory(false)
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		_set_availability("○ SIN SESIÓN XR", COLOR_OFF)
		_set_placeholder("👓 Cámara estéreo L+R\nSin sesión XR activa en esta vista.")
		_set_metrics("Estéreo: sin gestor de IA on-device.\nEn PICO 4 Ultra abrí la app con OpenXR y PICO OS ≥ 5.15.\nPermiso requerido: android.permission.CAMERA.")
		_set_actions("Iniciar estéreo L+R", true, "", false, true)
		return

	var demo := bool(_ai_mgr.call("is_demo_mode"))
	var supported := bool(_ai_mgr.call("is_camera_supported"))
	var diag: Dictionary = {}
	if _cam_ext != null:
		var dv: Variant = _cam_ext.call("get_diagnostics")
		if dv is Dictionary:
			diag = dv as Dictionary
	var ext_pico := bool(diag.get("ext_pico_camera_image", false))
	var ext_bd := bool(diag.get("ext_bd_camera_image", false))
	var backend_txt := String(diag.get("backend", "demo" if demo else "—"))
	var left_diag: Dictionary = {}
	var right_diag: Dictionary = {}
	var ld_v: Variant = diag.get("left", {})
	if ld_v is Dictionary:
		left_diag = ld_v as Dictionary
	var rd_v: Variant = diag.get("right", {})
	if rd_v is Dictionary:
		right_diag = rd_v as Dictionary

	var l_cap := false
	var r_cap := false
	var l_pending := false
	var r_pending := false
	if demo:
		var both_on := _is_stereo_running()
		l_cap = both_on
		r_cap = both_on
	else:
		l_cap = bool(left_diag.get("capturing", false))
		r_cap = bool(right_diag.get("capturing", false))
		l_pending = bool(left_diag.get("start_pending", false))
		r_pending = bool(right_diag.get("start_pending", false))
		if _stereo_request_pending:
			l_pending = l_pending or not l_cap
			r_pending = r_pending or not r_cap

	if demo:
		_set_availability("● ESTÉREO DEMO (SIMULADO, NO CÁMARAS REALES)", COLOR_DEMO)
	elif supported:
		_set_availability("● DISPONIBLE · %s · L+R" % ("XR_PICO_camera_image" if ext_pico else "XR_BD_camera_image"), COLOR_OK)
	else:
		_set_availability("○ NO SOPORTADO EN ESTE RUNTIME", COLOR_OFF)

	var l_state := "ON" if l_cap else ("…" if l_pending else "OFF")
	var r_state := "ON" if r_cap else ("…" if r_pending else "OFF")
	var l_target := "simulado" if demo else "%dx%d@%d" % [int(left_diag.get("target_width", 0)), int(left_diag.get("target_height", 0)), int(left_diag.get("target_fps", 0))]
	var r_target := "simulado" if demo else "%dx%d@%d" % [int(right_diag.get("target_width", 0)), int(right_diag.get("target_height", 0)), int(right_diag.get("target_fps", 0))]
	var l_frames := int(_stereo_metrics.get("left_frames", 0))
	var r_frames := int(_stereo_metrics.get("right_frames", 0))
	var lfps := float(_stereo_metrics.get("left_fps", 0.0))
	var rfps := float(_stereo_metrics.get("right_fps", 0.0))
	var lfps_txt := ("%.1f fps" % lfps) if lfps > 0.0 else "midiendo…"
	var rfps_txt := ("%.1f fps" % rfps) if rfps > 0.0 else "midiendo…"
	var l_capture := int(_stereo_metrics.get("left_capture", 0))
	var r_capture := int(_stereo_metrics.get("right_capture", 0))
	var delta_txt := "—"
	var delta_ms := -1.0
	if l_capture != 0 and r_capture != 0:
		delta_ms = absf(float(l_capture - r_capture)) / 1000000.0
		delta_txt = "%.1f ms" % delta_ms
	var l_qual := ""
	if bool(_stereo_metrics.get("left_q_valid", false)):
		var lb := float(_stereo_metrics.get("left_brightness", 0.0))
		var ls := float(_stereo_metrics.get("left_sharpness", 0.0))
		l_qual = "L: brillo %.0f/255 (%s) · contraste %.0f · nitidez %.0f (%s)" % [lb, _exposure_label(lb), float(_stereo_metrics.get("left_contrast", 0.0)), ls, _sharpness_label(ls)]
	else:
		l_qual = "L: brillo/contraste/nitidez esperando primer frame…"
	var r_qual := ""
	if bool(_stereo_metrics.get("right_q_valid", false)):
		var rb := float(_stereo_metrics.get("right_brightness", 0.0))
		var rs := float(_stereo_metrics.get("right_sharpness", 0.0))
		r_qual = "R: brillo %.0f/255 (%s) · contraste %.0f · nitidez %.0f (%s)" % [rb, _exposure_label(rb), float(_stereo_metrics.get("right_contrast", 0.0)), rs, _sharpness_label(rs)]
	else:
		r_qual = "R: brillo/contraste/nitidez esperando primer frame…"

	var verdict := "detenido / esperando inicio"
	if l_cap and r_cap and l_frames > 0 and r_frames > 0:
		if demo:
			verdict = "demo UI: frames simulados, NO miden sincronía real"
		elif lfps > 3.0 and rfps > 3.0:
			if delta_ms >= 0.0 and delta_ms <= 100.0:
				verdict = "✓ L+R simultáneo, flujo estable y Δts bajo (apto estéreo/CV)"
			elif delta_ms >= 0.0:
				verdict = "✓ L+R simultáneo y estable; Δts alto (revisar sincronía)"
			else:
				verdict = "✓ L+R simultáneo y flujo estable"
		else:
			verdict = "flujo aún lento/arrancando: esperá unos segundos"
	elif l_cap and not r_cap:
		verdict = "✗ sólo L activa: R no abrió (revisar diagnóstico/ocupación)"
	elif r_cap and not l_cap:
		verdict = "✗ sólo R activa: L no abrió (revisar diagnóstico/ocupación)"
	elif l_cap or r_cap:
		verdict = "abriendo L+R…"
	elif l_pending or r_pending:
		verdict = "abriendo L+R (permiso/async)…"

	var metrics := "Estéreo L+R · backend: %s · ext: %s%s · L:%s R:%s\n" % [backend_txt, "PICO" if ext_pico else "—", ("/BD" if ext_bd else ""), l_state, r_state]
	metrics += "Target L: %s · R: %s · Frames L:%d R:%d\n" % [l_target, r_target, l_frames, r_frames]
	metrics += "Preview FPS L: %s · R: %s · Δts L-R: %s\n" % [lfps_txt, rfps_txt, delta_txt]
	metrics += l_qual + "\n" + r_qual + "\n"
	var l_err := String(left_diag.get("last_error", ""))
	var r_err := String(right_diag.get("last_error", ""))
	if not l_err.is_empty() or not r_err.is_empty():
		metrics += "Error L: %s · R: %s\n" % [l_err if not l_err.is_empty() else "—", r_err if not r_err.is_empty() else "—"]
	metrics += "Veredicto: %s" % verdict
	_set_metrics(metrics)

	var limg_v: Variant = _stereo_metrics.get("left_image", null)
	var rimg_v: Variant = _stereo_metrics.get("right_image", null)
	var has_l: bool = limg_v is Image
	var has_r: bool = rimg_v is Image
	if not has_l and not has_r:
		if demo:
			_set_placeholder("👓 Estéreo DEMO L+R\nEsperando frames simulados…")
		elif not l_cap and not r_cap and not l_pending and not r_pending:
			_set_placeholder("👓 Cámara estéreo L+R\nDetenida · tocá «Iniciar estéreo L+R».")
		else:
			_set_placeholder("👓 Cámara estéreo L+R\nEsperando permiso / frames de ambas cámaras…")
	var running := l_cap or r_cap or l_pending or r_pending or _stereo_owned or _stereo_request_pending
	_set_actions(
		"Detener estéreo" if running else "Iniciar estéreo L+R",
		true,
		"Guardar muestras L+R",
		true,
		false,
		not has_l and not has_r
	)


func _save_stereo_samples() -> void:
	var limg_v: Variant = _stereo_metrics.get("left_image", null)
	var rimg_v: Variant = _stereo_metrics.get("right_image", null)
	var has_l: bool = limg_v is Image
	var has_r: bool = rimg_v is Image
	if not has_l and not has_r:
		_set_footer("Todavía no hay frames estéreo para guardar.", COLOR_WARN)
		return
	var dir := _sample_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	_save_counter += 1
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-").replace(" ", "_")
	var base := "stereo_%s_%03d" % [stamp, _save_counter]
	var abs_left := ""
	var abs_right := ""
	if has_l:
		var p_l := dir.path_join(base + "_left.jpg")
		(limg_v as Image).save_jpg(p_l, 0.92)
		abs_left = ProjectSettings.globalize_path(p_l)
	if has_r:
		var p_r := dir.path_join(base + "_right.jpg")
		(rimg_v as Image).save_jpg(p_r, 0.92)
		abs_right = ProjectSettings.globalize_path(p_r)
	var l_capture := int(_stereo_metrics.get("left_capture", 0))
	var r_capture := int(_stereo_metrics.get("right_capture", 0))
	var meta := {
		"test": "stereo",
		"timestamp": Time.get_datetime_string_from_system(true),
		"left_saved": has_l,
		"right_saved": has_r,
		"left_frames": int(_stereo_metrics.get("left_frames", 0)),
		"right_frames": int(_stereo_metrics.get("right_frames", 0)),
		"left_fps": float(_stereo_metrics.get("left_fps", 0.0)),
		"right_fps": float(_stereo_metrics.get("right_fps", 0.0)),
		"capture_time_left_ns": l_capture,
		"capture_time_right_ns": r_capture,
		"delta_ms": absf(float(l_capture - r_capture)) / 1000000.0 if (l_capture != 0 and r_capture != 0) else -1.0,
		"left_brightness": float(_stereo_metrics.get("left_brightness", 0.0)),
		"right_brightness": float(_stereo_metrics.get("right_brightness", 0.0)),
		"left_sharpness": float(_stereo_metrics.get("left_sharpness", 0.0)),
		"right_sharpness": float(_stereo_metrics.get("right_sharpness", 0.0)),
		"demo_mode": _ai_mgr != null and bool(_ai_mgr.call("is_demo_mode")),
	}
	var json_path := dir.path_join(base + ".json")
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(meta, "  "))
		f.close()
	_set_footer("Muestras estéreo guardadas: %s | %s" % [abs_left if not abs_left.is_empty() else "(sin L)", abs_right if not abs_right.is_empty() else "(sin R)"], COLOR_OK)


func _refresh_camera_inventory(force: bool = false) -> void:
	var now := Time.get_ticks_msec()
	if not force and _cam_inventory_msec > 0 and now - _cam_inventory_msec < 2000:
		return
	_cam_inventory_msec = now
	_cam_inventory = []
	_cam_inventory_txt = "sin extensión de cámara"
	if _cam_ext == null:
		return
	var arr_v: Variant = _cam_ext.call("enumerate_cameras")
	if not (arr_v is Array):
		_cam_inventory_txt = "0 cámaras"
		return
	_cam_inventory = arr_v as Array
	if _cam_inventory.is_empty():
		_cam_inventory_txt = "0 cámaras"
		return
	var parts := PackedStringArray()
	for c_v in _cam_inventory:
		if not (c_v is Dictionary):
			continue
		var c: Dictionary = c_v
		var pos := int(c.get("position", 0))
		var pos_txt := "?"

		if pos == 2:
			pos_txt = "L"
		elif pos == 3:
			pos_txt = "R"
		var res_list: Array = []
		var rl_v: Variant = c.get("resolutions_fps", [])
		if rl_v is Array:
			res_list = rl_v as Array
		var cap_txt := "?"
		if not res_list.is_empty() and res_list[0] is Dictionary:
			var r0: Dictionary = res_list[0]
			cap_txt = "%dx%d@%d" % [int(r0.get("width", 0)), int(r0.get("height", 0)), int(r0.get("fps", 0))]
			if res_list.size() > 1:
				cap_txt += "+%d" % (res_list.size() - 1)
		parts.append("%s:%s" % [pos_txt, cap_txt])
	_cam_inventory_txt = ", ".join(parts)


func _active_camera_label() -> String:
	if _cam_ext == null:
		return "—"
	var diag_v: Variant = _cam_ext.call("get_diagnostics")
	if not (diag_v is Dictionary):
		return "—"
	var diag: Dictionary = diag_v
	var active_id := int(diag.get("active_camera_id", 0))
	if active_id == 0:
		return "—"
	for c_v in _cam_inventory:
		if not (c_v is Dictionary):
			continue
		var c: Dictionary = c_v
		if int(c.get("camera_id", 0)) == active_id:
			var pos := int(c.get("position", 0))
			if pos == 2:
				return "L"
			if pos == 3:
				return "R"
	return "id %d" % active_id


func _on_camera_started(success: bool, xr_result: int) -> void:
	if _selected == "stereo":
		# Stereo emits one camera_started per eye; per-eye status is handled in
		# _on_camera_started_at so a single eye success/failure is not mistaken
		# for the single-camera state.
		if _panel_open:
			_refresh_visible_test(true)
		return
	_cam_request_pending = false
	if not success:
		_camera_owned = false
		_set_footer("Error al iniciar cámara (XrResult=%d)." % xr_result, COLOR_WARN)
	else:
		if _panel_open and (_selected == "cam_left" or _selected == "cam_right"):
			_camera_owned = true
			_set_footer("Cámara activa. Midiendo calidad y esperando frames…")
	if _panel_open:
		_refresh_visible_test(true)


func _on_keyframe_captured(frame: Dictionary) -> void:
	if not _panel_open:
		return
	if _selected == "stereo":
		_handle_stereo_frame(frame)
		return
	if _selected != "cam_left" and _selected != "cam_right":
		return
	if _ai_mgr != null and String(_ai_mgr.call("get_active_npu_mode")) == "depth":
		return
	if not bool(frame.get("valid", false)):
		return
	var img_v: Variant = frame.get("image", null)
	if not (img_v is Image):
		return
	var img := img_v as Image
	if img == null or img.is_empty():
		return
	var now := Time.get_ticks_msec()
	_cam_last_frame_msec = now
	_cam_frame_count += 1
	_cam_window_frames += 1
	if _cam_window_start_msec == 0:
		_cam_window_start_msec = now
	var elapsed := now - _cam_window_start_msec
	if elapsed >= 1000:
		_cam_measured_fps = float(_cam_window_frames) * 1000.0 / float(elapsed)
		_cam_window_start_msec = now
		_cam_window_frames = 0
	_cam_latest_image = img

	var focal_v: Variant = frame.get("focal_length", Vector2.ZERO)
	var principal_v: Variant = frame.get("principal_point", Vector2.ZERO)
	var fov_v: Variant = frame.get("fov", Vector2.ZERO)
	if focal_v is Vector2 and principal_v is Vector2 and fov_v is Vector2:
		var focal: Vector2 = focal_v
		var principal: Vector2 = principal_v
		var fov: Vector2 = fov_v
		if focal.x > 0.0 or focal.y > 0.0:
			_cam_intrinsics_txt = "fx=%.1f fy=%.1f | cx=%.1f cy=%.1f | fov=%.3f×%.3f" % [focal.x, focal.y, principal.x, principal.y, fov.x, fov.y]
	var extr_v: Variant = frame.get("extrinsics", null)
	if extr_v is Transform3D:
		var xf: Transform3D = extr_v
		_cam_pose_txt = "x=%.3f y=%.3f z=%.3f m" % [xf.origin.x, xf.origin.y, xf.origin.z]

	if now - _last_quality_calc_msec >= QUALITY_CALC_INTERVAL_MS:
		_last_quality_calc_msec = now
		var q := _compute_image_quality(img)
		if not q.is_empty():
			_cam_brightness = float(q.get("brightness", 0.0))
			_cam_contrast = float(q.get("contrast", 0.0))
			_cam_sharpness = float(q.get("sharpness", 0.0))
			_cam_quality_valid = true

	var pos_txt := "IZQ" if _selected == "cam_left" else "DER"
	var demo_txt := " (DEMO)" if _ai_mgr != null and bool(_ai_mgr.call("is_demo_mode")) else ""
	_set_preview_image(img, "RGB %s%s · %dx%d" % [pos_txt, demo_txt, img.get_width(), img.get_height()])


func _compute_image_quality(img: Image) -> Dictionary:
	if img == null or img.get_width() < 4 or img.get_height() < 4:
		return {}
	var work := img.duplicate() as Image
	if work == null:
		return {}
	var tw := mini(160, maxi(8, img.get_width()))
	var th := mini(100, maxi(8, img.get_height()))
	work.resize(tw, th, Image.INTERPOLATE_BILINEAR)
	var lum := PackedFloat32Array()
	lum.resize(tw * th)
	var sum := 0.0
	var idx := 0
	for y in range(th):
		for x in range(tw):
			var c := work.get_pixel(x, y)
			var l := c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			lum[idx] = l
			sum += l
			idx += 1
	var mean := sum / float(tw * th)
	var var_acc := 0.0
	for i in range(lum.size()):
		var d := lum[i] - mean
		var_acc += d * d
	var contrast := sqrt(var_acc / float(maxi(lum.size(), 1)))
	var lap_sum := 0.0
	var lap_sq_sum := 0.0
	var lap_count := 0
	for y in range(1, th - 1):
		for x in range(1, tw - 1):
			var i := y * tw + x
			var lap := 4.0 * lum[i] - lum[i - 1] - lum[i + 1] - lum[i - tw] - lum[i + tw]
			lap_sum += lap
			lap_sq_sum += lap * lap
			lap_count += 1
	var sharp := 0.0
	if lap_count > 0:
		var lap_mean := lap_sum / float(lap_count)
		sharp = maxf(0.0, lap_sq_sum / float(lap_count) - lap_mean * lap_mean)
	return {
		"brightness": mean,
		"contrast": contrast,
		"sharpness": sharp,
	}


func _refresh_camera_test() -> void:
	var pos_name := "Izquierda" if _selected == "cam_left" else "Derecha"
	_refresh_camera_inventory(false)
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		_set_availability("○ SIN SESIÓN XR", COLOR_OFF)
		_set_placeholder("📷 Cámara RGB %s\nSin sesión XR activa en esta vista." % pos_name)
		_set_metrics("Cámara: sin gestor de IA on-device.\nEn PICO 4 Ultra abrí la app con OpenXR y PICO OS ≥ 5.15.\nPermiso requerido: android.permission.CAMERA.")
		_set_actions("Iniciar cámara", true, "", false, true)
		return

	var demo := bool(_ai_mgr.call("is_demo_mode"))
	var supported := bool(_ai_mgr.call("is_camera_supported"))
	var capturing := _is_camera_running()
	if demo:
		_set_availability("● DEMO SIMULADO (NO CÁMARA REAL)", COLOR_DEMO)
	elif supported:
		_set_availability("● DISPONIBLE", COLOR_OK)
	else:
		_set_availability("○ NO SOPORTADO EN ESTE RUNTIME", COLOR_OFF)

	var diag: Dictionary = {}
	if _cam_ext != null:
		var diag_v: Variant = _cam_ext.call("get_diagnostics")
		if diag_v is Dictionary:
			diag = diag_v as Dictionary
	var ext_ok := bool(diag.get("ext_camera_image", false))
	var target_w := int(diag.get("target_width", 0))
	var target_h := int(diag.get("target_height", 0))
	var target_fps := int(diag.get("target_fps", 0))
	var frames_total := int(diag.get("frames_acquired", 0))
	var last_error := String(diag.get("last_error", ""))

	var exposure := "sin datos"
	if _cam_quality_valid:
		if _cam_brightness < 40.0:
			exposure = "oscura"
		elif _cam_brightness > 215.0:
			exposure = "sobreexpuesta"
		else:
			exposure = "OK"
	var sharp_lbl := _sharpness_label(_cam_sharpness) if _cam_quality_valid else "sin datos"
	var preview_fps := "midiendo…"
	if _cam_measured_fps > 0.0:
		preview_fps = "%.1f fps" % _cam_measured_fps
	var target_txt := "—"
	if target_w > 0 and target_h > 0:
		target_txt = "%dx%d @ %d fps" % [target_w, target_h, target_fps]
	if demo:
		target_txt = "simulado (modo demo)"
	var quality_txt := "esperando frames…"
	if _cam_frame_count > 0:
		if demo:
			quality_txt = "demo UI: los frames NO son de la cámara física"
		elif _cam_measured_fps > 0.0 and _cam_measured_fps < 4.0:
			quality_txt = "flujo lento: revisar carga/permisos"
		elif _cam_quality_valid and _cam_brightness < 35.0:
			quality_txt = "imagen oscura: mejorar luz o exposición"
		elif _cam_quality_valid and _cam_sharpness < 40.0:
			quality_txt = "poca nitidez: revisar foco/movimiento"
		else:
			quality_txt = "✓ flujo estable y nítido (apto CV básico)"

	var metrics := "Cámara: RGB %s · pedido %dx%d @ %d fps\n" % [pos_name, CAMERA_REQUEST_WIDTH, CAMERA_REQUEST_HEIGHT, CAMERA_REQUEST_FPS]
	metrics += "Enumeradas: %s | Activa: %s | Ext cámara: %s\n" % [_cam_inventory_txt, _active_camera_label(), "sí" if ext_ok else "no"]
	metrics += "Target runtime: %s | Frames: %d (total %d) | Preview: %s\n" % [target_txt, _cam_frame_count, frames_total, preview_fps]
	if _cam_quality_valid:
		metrics += "Brillo: %.0f/255 (%s) · Contraste: %.0f · Nitidez: %.0f (%s)\n" % [_cam_brightness, exposure, _cam_contrast, _cam_sharpness, sharp_lbl]
	else:
		metrics += "Brillo/contraste/nitidez: esperando primer frame…\n"
	metrics += "Intrínsecos: %s\n" % _cam_intrinsics_txt
	metrics += "Pose cámara: %s\n" % _cam_pose_txt
	if not last_error.is_empty():
		metrics += "Último error: %s\n" % last_error
	metrics += "Veredicto: %s" % quality_txt
	_set_metrics(metrics)

	if _cam_latest_image == null:
		if demo:
			_set_placeholder("📷 Cámara RGB %s (DEMO)\nEsperando frame simulado…" % pos_name)
		elif not capturing and not _cam_request_pending:
			_set_placeholder("📷 Cámara RGB %s\nDetenida · tocá «Iniciar cámara»." % pos_name)
		else:
			_set_placeholder("📷 Cámara RGB %s\nEsperando permiso / primer frame…" % pos_name)
	var running := capturing or _cam_request_pending
	_set_actions(
		"Detener cámara" if running else "Iniciar cámara",
		true,
		"Guardar muestra",
		true,
		false,
		_cam_latest_image == null
	)


func _sharpness_label(value: float) -> String:
	if value < 30.0:
		return "muy baja"
	if value < 100.0:
		return "baja"
	if value < 400.0:
		return "media"
	return "alta"


func _save_camera_sample() -> void:
	if _cam_latest_image == null or _cam_latest_image.is_empty():
		_set_footer("Todavía no hay frame para guardar.", COLOR_WARN)
		return
	var dir := _sample_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	_save_counter += 1
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-").replace(" ", "_")
	var base := "%s_%s_%03d" % [_selected, stamp, _save_counter]
	var img_path := dir.path_join(base + ".jpg")
	var err := _cam_latest_image.save_jpg(img_path, 0.92)
	if err != OK:
		_set_footer("No se pudo guardar la muestra (error %d)." % err, COLOR_OFF)
		return
	var meta := {
		"test": _selected,
		"timestamp": Time.get_datetime_string_from_system(true),
		"width": _cam_latest_image.get_width(),
		"height": _cam_latest_image.get_height(),
		"frames": _cam_frame_count,
		"preview_fps": _cam_measured_fps,
		"brightness": _cam_brightness,
		"contrast": _cam_contrast,
		"sharpness": _cam_sharpness,
		"intrinsics": _cam_intrinsics_txt,
		"camera_pose": _cam_pose_txt,
		"demo_mode": _ai_mgr != null and bool(_ai_mgr.call("is_demo_mode")),
	}
	var json_path := dir.path_join(base + ".json")
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(meta, "  "))
		f.close()
	var abs_img := ProjectSettings.globalize_path(img_path)
	_set_footer("Muestra guardada: %s" % abs_img, COLOR_OK)


func _sample_dir() -> String:
	if OS.has_feature("android"):
		var base := "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files"
		if DirAccess.dir_exists_absolute(base):
			return base.path_join(SAMPLE_DIR_NAME)
	return "user://" + SAMPLE_DIR_NAME


# --- Depth test -------------------------------------------------------------

func _refresh_depth_models(force: bool) -> void:
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		_depth_models = PackedStringArray()
		return
	if _depth_models_scanned and not force:
		return
	var list_v: Variant = _ai_mgr.call("list_available_models", true)
	if list_v is PackedStringArray:
		_depth_models = list_v as PackedStringArray
	elif list_v is Array:
		var tmp := PackedStringArray()
		for m in (list_v as Array):
			tmp.append(String(m))
		_depth_models = tmp
	_depth_models_scanned = true


func _stop_owned_depth() -> void:
	if not _depth_owned:
		return
	_depth_owned = false
	if _ai_mgr != null and is_instance_valid(_ai_mgr):
		var mode := ""
		if _ai_mgr.has_method("get_active_npu_mode"):
			mode = String(_ai_mgr.call("get_active_npu_mode"))
		if mode == "depth":
			_ai_mgr.call("stop_npu")


func _on_depth_map_ready(image: Image, stats: Dictionary) -> void:
	if not _panel_open or _selected != "depth":
		return
	if image == null or image.is_empty():
		return
	_depth_latest_image = image
	_depth_stats = stats.duplicate(true)
	var demo_txt := " (DEMO)" if _ai_mgr != null and bool(_ai_mgr.call("is_demo_mode")) else ""
	_set_preview_image(image, "DEPTH IA%s · no iToF · centro %.2f" % [demo_txt, float(stats.get("center", 0.0))])


func _on_npu_state_changed(active_mode: String, running: bool) -> void:
	if not _panel_open:
		return
	if active_mode == "depth" and not running:
		_depth_owned = false
	if _selected == "depth":
		_refresh_visible_test(true)


func _refresh_depth_test() -> void:
	_ensure_runtime()
	_refresh_depth_models(false)
	if _ai_mgr == null or not is_instance_valid(_ai_mgr):
		_set_availability("○ SIN SESIÓN XR", COLOR_OFF)
		_set_placeholder("🌊 Profundidad\nSin gestor on-device en esta vista.\nSpatialML Capture graba depth en PICO 4 Ultra (OS ≥ 5.14).")
		_set_metrics("iToF directo: no accesible a apps.\nRuta oficial para dataset: SpatialML Capture + SpatialMP4 SDK.\nSecureMR getDepthMap: 128×160, FOV 90°×109°, float en metros.")
		_set_actions("Probar Depth IA", false, "", false, true)
		return

	var demo := bool(_ai_mgr.call("is_demo_mode"))
	var mode := String(_ai_mgr.call("get_active_npu_mode"))
	var npu_depth_on := mode == "depth"
	var securemr := bool(_ai_mgr.call("is_secure_mr_supported"))
	if npu_depth_on:
		_set_availability("◐ DEPTH IA LOCAL ON · iToF NO DIRECTO", COLOR_WARN)
	else:
		_set_availability("◐ iToF NO DIRECTO · DEPTH IA LOCAL DISPONIBLE", COLOR_WARN)

	var stats_line := "Sin mapa IA todavía."
	if not _depth_stats.is_empty():
		stats_line = "Último mapa IA: centro=%.2f m · min=%.2f · max=%.2f" % [
			float(_depth_stats.get("center", 0.0)),
			float(_depth_stats.get("min", 0.0)),
			float(_depth_stats.get("max", 0.0)),
		]
	var models_txt := "%d modelo(s) QNN" % _depth_models.size()
	if demo:
		models_txt = "demo simulada (no requiere modelo)"
	var metrics := "iToF directo: NO accesible desde app en PICO 4 Ultra (OS 5.15): SecureMR nativo 3.0.0 no expone operador depth.\n"
	metrics += "getDepthMap (128×160 · FOV 90°×109°) existe en PICO Spatial SDK Kotlin para PICO OS 6 / Project Swan.\n"
	metrics += "Depth IA local (modelo NPU, NO es iToF): %s%s · SecureMR: %s\n" % [
		"ON" if npu_depth_on else "OFF",
		" (demo)" if demo else "",
		"demo" if demo else ("soportado" if securemr else "no soportado"),
	]
	metrics += "%s\n" % models_txt
	metrics += "Dataset real: app SpatialML Capture (OS ≥ 5.14) → RGB estéreo + depth + pose 6DoF.\n"
	metrics += "%s" % stats_line
	_set_metrics(metrics)

	if _depth_latest_image == null:
		if npu_depth_on:
			_set_placeholder("🌊 Depth IA %s corriendo…\nEsperando mapa de profundidad del modelo NPU." % ("(DEMO)" if demo else "local"))
		else:
			_set_placeholder("🌊 Profundidad iToF\nSin API pública en PICO 4 Ultra OS 5.15.\ngetDepthMap sólo en PICO Spatial SDK (OS 6).\nSpatialML Capture: ruta oficial para grabar depth.\nPodés probar Depth IA local (no es iToF) con el botón.")
	_set_actions(
		"Detener Depth IA" if npu_depth_on else "Probar Depth IA (NPU)",
		true,
		"Buscar modelos QNN",
		true
	)


func _on_scan_models() -> void:
	_refresh_depth_models(true)
	if _depth_models.is_empty():
		_set_footer("0 modelos .serialized.bin en /sdcard/Android/data/com.spatialworkspace.pico/files/models", COLOR_WARN)
	else:
		_set_footer("Modelos QNN detectados (%d): %s" % [_depth_models.size(), ", ".join(_depth_models)])
	_refresh_visible_test(true)


# --- Hands test -------------------------------------------------------------

func _hand_source_text(source: int) -> String:
	if source == -1:
		return "sin tracker"
	if source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED:
		return "óptico"
	if source == XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER:
		return "controlador"
	return "src=%d" % source


func _refresh_hands_test() -> void:
	_ensure_runtime()
	var session_active := _xr_mgr != null and bool(_xr_mgr.call("is_session_active"))
	_set_availability("● OPENXR HAND TRACKING" if session_active else "○ SIN SESIÓN XR", COLOR_OK if session_active else COLOR_OFF)
	var l_active := false
	var r_active := false
	var l_desc := "sin datos"
	var r_desc := "sin datos"
	if _xr_mgr != null and is_instance_valid(_xr_mgr):
		l_active = bool(_xr_mgr.call("is_hand_tracking_active", "left"))
		r_active = bool(_xr_mgr.call("is_hand_tracking_active", "right"))
		l_desc = _describe_hand(0, "left", l_active)
		r_desc = _describe_hand(1, "right", r_active)
	_set_placeholder("✋ MANOS EN VIVO\n\nIZQUIERDA: %s\n%s\n\nDERECHA: %s\n%s" % [
		"ACTIVA" if l_active else "SIN DATOS",
		l_desc,
		"ACTIVA" if r_active else "SIN DATOS",
		r_desc,
	])
	var debug_txt := "Escritorio"
	if _xr_mgr != null and _xr_mgr.has_method("get_hand_debug_summary"):
		debug_txt = String(_xr_mgr.call("get_hand_debug_summary"))
	var any_active := l_active or r_active
	var verdict := "✓ manos ópticas detectadas: pose y pinza en vivo" if any_active else "Sin manos ópticas: usá manos (sin controladores) o revisá sesión XR"
	var metrics := "Resumen: %s\n" % debug_txt
	metrics += "Joint set: 26 joints por mano (XR_EXT_hand_tracking) · fuente por mano.\n"
	metrics += "En PICO 4 Ultra manos ópticas y controladores son excluyentes.\n"
	metrics += "Probá abrir palma, pinza, puño y apuntar para ver cambiar pose/pinza.\n"
	metrics += "Veredicto: %s" % verdict
	_set_metrics(metrics)
	_set_actions("", false, "", false)


func _describe_hand(hand: int, hand_name: String, active: bool) -> String:
	if _xr_mgr == null or not is_instance_valid(_xr_mgr):
		return "Sin XRManager"
	var pose := String(_xr_mgr.call("get_hand_pose_name", hand))
	var pinch := float(_xr_mgr.call("get_hand_pinch_strength", hand))
	var bare := bool(_xr_mgr.call("is_using_bare_hand", hand))
	var src := -1
	if _xr_mgr.has_method("hand_tracking_source"):
		src = int(_xr_mgr.call("hand_tracking_source", hand_name))
	return "fuente=%s · pose=%s · pinza=%.2f · %s" % [
		_hand_source_text(src),
		pose,
		pinch,
		"mano óptica" if bare else "controlador/sin mano",
	]


# --- Body test --------------------------------------------------------------

func _set_body_streaming(enabled: bool) -> void:
	_body_streaming_enabled = enabled
	if _body_ext == null:
		return
	if _body_ext.has_method("is_streaming_enabled") and _body_ext.has_method("set_streaming_enabled"):
		if bool(_body_ext.call("is_streaming_enabled")) != enabled:
			_body_ext.call("set_streaming_enabled", enabled)
	if enabled and _body_ext.has_method("ensure_tracker"):
		_body_ext.call("ensure_tracker")


func _on_body_joints_updated(joints: Array, all_tracked: bool, timestamp_ns: int) -> void:
	_body_joints = joints
	_body_all_tracked = all_tracked
	_body_last_update_msec = Time.get_ticks_msec()
	_body_last_timestamp_ns = timestamp_ns
	if _panel_open and _selected == "body":
		if _body_canvas != null and _body_canvas.visible:
			_body_canvas.queue_redraw()
		_refresh_visible_test(false)


func _on_body_canvas_draw() -> void:
	if _body_canvas == null or _body_joints.is_empty():
		return
	var sz := _body_canvas.size
	if sz.x < 40.0 or sz.y < 40.0:
		return
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var any_valid := false
	for j_v in _body_joints:
		if not (j_v is Dictionary):
			continue
		var j: Dictionary = j_v
		if not bool(j.get("valid", false)):
			continue
		var p_v: Variant = j.get("position", Vector3.ZERO)
		if not (p_v is Vector3):
			continue
		var p: Vector3 = p_v
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
		any_valid = true
	if not any_valid:
		return
	var center := Vector2((min_x + max_x) * 0.5, (min_y + max_y) * 0.5)
	var span_x := maxf(max_x - min_x, 0.35)
	var span_y := maxf(max_y - min_y, 0.55)
	var scale := minf((sz.x - 90.0) / span_x, (sz.y - 80.0) / span_y)
	var origin := Vector2(sz.x * 0.5, sz.y * 0.5 + 8.0)
	var pts: Array[Vector2] = []
	pts.resize(_body_joints.size())
	for i in range(_body_joints.size()):
		var j_v: Variant = _body_joints[i]
		var p := Vector3.ZERO
		if j_v is Dictionary:
			var p_v: Variant = (j_v as Dictionary).get("position", Vector3.ZERO)
			if p_v is Vector3:
				p = p_v as Vector3
		pts[i] = origin + Vector2(p.x - center.x, -(p.y - center.y)) * scale

	var bone_count := mini(_body_joints.size(), BODY_BONES.size())
	for i in range(1, bone_count):
		var parent := BODY_BONES[i]
		if parent < 0 or parent >= _body_joints.size():
			continue
		var ja_v: Variant = _body_joints[i]
		var jb_v: Variant = _body_joints[parent]
		if not (ja_v is Dictionary) or not (jb_v is Dictionary):
			continue
		var va := bool((ja_v as Dictionary).get("valid", false))
		var vb := bool((jb_v as Dictionary).get("valid", false))
		var col := Color(0.36, 0.9, 1.0, 0.95) if (va and vb) else Color(0.45, 0.55, 0.7, 0.32)
		_body_canvas.draw_line(pts[parent], pts[i], col, 5.0 if (va and vb) else 2.0, true)

	for i in range(_body_joints.size()):
		var j_v: Variant = _body_joints[i]
		if not (j_v is Dictionary):
			continue
		var valid := bool((j_v as Dictionary).get("valid", false))
		var col := Color(0.5, 0.58, 0.72, 0.45)
		if valid:
			match i:
				0:
					col = Color(1.0, 0.86, 0.35, 1.0) # pelvis
				15:
					col = Color(0.96, 0.98, 1.0, 1.0) # head
				7, 8:
					col = Color(1.0, 0.62, 0.3, 1.0) # ankles
				10, 11:
					col = Color(0.45, 1.0, 0.62, 1.0) # feet
				22, 23:
					col = Color(1.0, 0.58, 0.82, 1.0) # hands
				_:
					col = Color(0.36, 0.88, 1.0, 1.0)
		_body_canvas.draw_circle(pts[i], 6.0 if valid else 3.0, col)


func _refresh_body_test() -> void:
	_ensure_runtime()
	if _body_ext == null:
		_set_availability("○ SIN GDEXTENSION DE BODY TRACKING", COLOR_OFF)
		_set_placeholder("🧍 CUERPO / MOTION TRACKERS\nGDExtension OpenXRBdBodyTrackingExtension no cargada en este binario.")
		_set_metrics("Body tracking: GDExtension ausente.\nRecompilá addons/pico_openxr_spatial para incluir OpenXRBdBodyTrackingExtension.\nExtensión esperada: XR_BD_body_tracking.")
		_set_actions("", false, "", false)
		return

	var supported := bool(_body_ext.call("is_body_tracking_supported"))
	var tracker_created := bool(_body_ext.call("is_tracker_created"))
	var diag: Dictionary = {}
	var dv: Variant = _body_ext.call("get_diagnostics")
	if dv is Dictionary:
		diag = dv as Dictionary
	var streaming_on := bool(diag.get("streaming_enabled", false))
	var frames_updated := int(diag.get("frames_updated", 0))
	var err := String(diag.get("last_error", ""))
	var now := Time.get_ticks_msec()
	var age_ms := 999999
	if _body_last_update_msec > 0:
		age_ms = now - _body_last_update_msec
	var live := _body_last_update_msec > 0 and age_ms <= 1500
	var valid_now := 0
	if live:
		for j_v in _body_joints:
			if j_v is Dictionary and bool((j_v as Dictionary).get("valid", false)):
				valid_now += 1

	if not supported:
		_set_availability("○ NO DISPONIBLE EN ESTE RUNTIME", COLOR_OFF)
	elif not tracker_created:
		_set_availability("◐ XR_BD_body_tracking · SIN TRACKER", COLOR_WARN)
	elif live and valid_now > 0:
		_set_availability("● CUERPO EN VIVO · %d/24 JOINTS" % valid_now, COLOR_OK)
	elif live:
		_set_availability("◐ TRACKER OK · 0/24 VÁLIDOS", COLOR_WARN)
	else:
		_set_availability("● TRACKER CREADO · ESPERANDO DATOS", COLOR_WARN)

	if not supported:
		_set_placeholder("🧍 CUERPO / MOTION TRACKERS\n\nXR_BD_body_tracking no disponible en este runtime.\nRequiere PICO OS ≥ 5.15 y GDExtension cargada.")
	elif not tracker_created:
		_set_placeholder("🧍 CUERPO / MOTION TRACKERS\n\nTracker no creado.\n%s\nUsá «Reintentar tracker»." % (err if not err.is_empty() else "Sin detalle del runtime."))
	elif not live or _body_joints.is_empty() or valid_now == 0:
		var msg := "Esperando datos de cuerpo (30 Hz)…\nAsegurate de emparejar y calibrar PICO Motion Trackers."
		if live and valid_now == 0:
			msg = "Tracker activo pero sin joints válidos (0/24).\nEmparejá/calibrá PICO Motion Trackers en la app Motion Tracker.\nEn WebXR puede requerir activación enterprise."
		_set_placeholder("🧍 CUERPO / MOTION TRACKERS\n\n" + msg)
	else:
		if _preview_rect != null:
			_preview_rect.visible = false
		if _preview_rect_right != null:
			_preview_rect_right.visible = false
		if _preview_placeholder != null:
			_preview_placeholder.visible = false
		if _preview_badge != null:
			_preview_badge.visible = true
			_preview_badge.text = "CUERPO · %d/24 válidos · all_tracked=%s" % [valid_now, "sí" if _body_all_tracked else "no"]
		if _body_canvas != null:
			_body_canvas.visible = true
			_body_canvas.queue_redraw()

	var metrics := "Ext XR_BD_body_tracking: %s · Tracker: %s · Streaming: %s\n" % ["sí" if supported else "no", "sí" if tracker_created else "no", "sí" if streaming_on else "no"]
	metrics += "Joints válidos: %d/24 · all_tracked: %s · Frames: %d · Edad: %s\n" % [valid_now, "sí" if _body_all_tracked else "no", frames_updated, ("%d ms" % age_ms) if live else "sin datos"]
	metrics += "Datos: 24 joints en play-space (posición+rotación) · 30 Hz · 2–5 Motion Trackers calibrados.\n"
	if not err.is_empty():
		metrics += "Último error: %s\n" % err
	var verdict := "esperando datos del tracker…"
	if not supported:
		verdict = "extensión no soportada en este runtime/firmware"
	elif not tracker_created:
		verdict = "tracker sin crear: revisá el error y reintentá"
	elif live and valid_now == 24:
		verdict = "✓ cuerpo completo 24/24 en vivo (apto body tracking)"
	elif live and valid_now > 0:
		verdict = "parcial %d/24: revisar calibración/oclusión de trackers" % valid_now
	elif live:
		verdict = "sin joints válidos: emparejar/calibrar Motion Trackers"
	metrics += "Veredicto: %s" % verdict
	_set_metrics(metrics)
	_set_actions("Reintentar tracker", not tracker_created and supported, "", false)


# --- Pose test --------------------------------------------------------------

func _refresh_pose_test() -> void:
	_ensure_runtime()
	var session_active := _xr_mgr != null and bool(_xr_mgr.call("is_session_active"))
	_set_availability("● OPENXR 6DOF" if session_active else "○ ESCRITORIO / SIN SESIÓN XR", COLOR_OK if session_active else COLOR_OFF)
	var cam := get_viewport().get_camera_3d()
	var head_pos := Vector3.ZERO
	var head_basis := Basis.IDENTITY
	if cam != null:
		head_pos = cam.global_position
		head_basis = cam.global_basis
	var now := Time.get_ticks_msec()
	if _pose_has_prev and now > _pose_prev_msec:
		var dt := float(now - _pose_prev_msec) / 1000.0
		if dt > 0.02:
			_pose_speed = head_pos.distance_to(_pose_prev_pos) / dt
	_pose_prev_pos = head_pos
	_pose_prev_msec = now
	_pose_has_prev = true
	var euler := head_basis.get_euler()
	var l_ctrl := false
	var r_ctrl := false
	if _xr_mgr != null and is_instance_valid(_xr_mgr):
		l_ctrl = bool(_xr_mgr.call("is_physical_controller_active", 0))
		r_ctrl = bool(_xr_mgr.call("is_physical_controller_active", 1))
	var runtime_txt := "Escritorio"
	if _xr_mgr != null and is_instance_valid(_xr_mgr):
		var rv: Variant = _xr_mgr.get("runtime")
		if rv != null:
			var ri := int(rv)
			if ri == 1:
				runtime_txt = "OpenXR"
			elif ri == 2:
				runtime_txt = "RealityKit"
	_set_placeholder("🧭 POSE 6DOF EN VIVO\n\nCabeza:  x=%.2f  y=%.2f  z=%.2f m\nVelocidad: %.2f m/s\nMandos físicos:  I=%s  D=%s" % [
		head_pos.x, head_pos.y, head_pos.z, _pose_speed,
		"ON" if l_ctrl else "OFF", "ON" if r_ctrl else "OFF",
	])
	var metrics := "Runtime: %s · Sesión XR: %s · FPS render: %d\n" % [runtime_txt, "sí" if session_active else "no", int(Engine.get_frames_per_second())]
	metrics += "Rotación cabeza (yaw/pitch/roll): %.1f° / %.1f° / %.1f°\n" % [rad_to_deg(euler.y), rad_to_deg(euler.x), rad_to_deg(euler.z)]
	metrics += "Pose de cabeza y mandos: estándar OpenXR (6DoF). Mové la cabeza para ver variar la velocidad.\n"
	metrics += "IMU crudo (acelerómetro/giroscopio): NO expuesto por el SDK XR; requiere Android SensorManager (no integrado en esta build).\n"
	var verdict := "✓ pose 6DoF viva: sirve para tracking de cabeza/mandos" if session_active else "En Desktop no hay tracking real; probar en visor PICO"
	metrics += "Veredicto: %s" % verdict
	_set_metrics(metrics)
	_set_actions("", false, "", false)


# --- Mesh test --------------------------------------------------------------

func _refresh_mesh_test() -> void:
	_ensure_runtime()
	if _mesh_mgr == null or not is_instance_valid(_mesh_mgr):
		_set_availability("○ SPATIAL ENVIRONMENT NO DISPONIBLE", COLOR_OFF)
		_set_placeholder("🧱 Malla espacial\nSin PicoSpatialMeshManager en esta vista.")
		_set_metrics("Iniciá la app en PICO 4 Ultra con OpenXR y permiso com.picovr.permission.SPATIAL_DATA.")
		_set_actions("Iniciar escaneo", true, "", false, true)
		return

	var demo := bool(_mesh_mgr.call("is_demo_mode"))
	var supported := bool(_mesh_mgr.call("is_supported"))
	var active := bool(_mesh_mgr.call("is_scanning_active"))
	var scan_state := String(_mesh_mgr.call("get_scan_state"))
	var coverage := float(_mesh_mgr.call("get_scan_coverage"))
	var stats: Dictionary = {}
	var stats_v: Variant = _mesh_mgr.call("get_stats")
	if stats_v is Dictionary:
		stats = stats_v as Dictionary
	var blocks := int(stats.get("active_blocks", 0))
	var tris := int(stats.get("triangles", 0))
	var verts := int(stats.get("vertices", 0))
	var mesh_ms := float(stats.get("last_mesh_ms", 0.0))
	var coll_ms := float(stats.get("last_collision_ms", 0.0))
	var peak_ms := float(stats.get("peak_frame_ms", 0.0))
	var lod := 0
	if _mesh_mgr.has_method("get_lod"):
		lod = int(_mesh_mgr.call("get_lod"))
	if demo:
		_set_availability("● DEMO SIMULADO (MALLA PROCEDURAL)", COLOR_DEMO)
	elif supported:
		_set_availability("● DISPONIBLE", COLOR_OK)
	else:
		_set_availability("○ NO SOPORTADO EN ESTE RUNTIME", COLOR_OFF)

	_set_placeholder("🧱 MALLA ESPACIAL\n\nEstado: %s · LOD: %d\nBloques: %d\nTriángulos: %d\nCobertura: %.0f%%" % [
		scan_state, lod, blocks, tris, coverage * 100.0,
	])
	var metrics := "Soportada: %s%s · Activa: %s · Bloques: %d · Vértices: %d · Triángulos: %d\n" % [
		"sí" if supported else "no", " (demo)" if demo else "", "sí" if active else "no", blocks, verts, tris,
	]
	metrics += "Estado: %s · Cobertura: %.0f%% · LOD: %d (0=Coarse,1=Medium,2=Fine)\n" % [scan_state, coverage * 100.0, lod]
	metrics += "Tiempos: mesh=%.2f ms · colisión=%.2f ms · pico=%.2f ms\n" % [mesh_ms, coll_ms, peak_ms]
	metrics += "Probá iniciar escaneo (10 s) y movete por la habitación; \"Limpiar\" borra la caché local.\n"
	var verdict := "esperando bloques: iniciá el escaneo"
	if demo:
		verdict = "demo UI: la malla es procedural, no del visor"
	elif blocks > 0 and coverage >= 0.2:
		verdict = "✓ malla viva con bloques: sirve para oclusión/colisión"
	elif active:
		verdict = "escaneando: aún sin cobertura suficiente"
	elif not supported:
		verdict = "no soportada en este runtime/firmware"
	metrics += "Veredicto: %s" % verdict
	_set_metrics(metrics)

	var primary_text := "Iniciar escaneo (10 s)"
	if active:
		primary_text = "Pausar / Congelar escaneo"
	elif scan_state == "frozen" or scan_state == "partial":
		primary_text = "Reanudar escaneo"
	_set_actions(primary_text, true, "Limpiar malla", true, not supported and not demo, false)


# --- Planes / Scene test ----------------------------------------------------

func _refresh_planes_test() -> void:
	_ensure_runtime()
	var session_active := _xr_mgr != null and bool(_xr_mgr.call("is_session_active"))
	_set_availability("● ROOM UNDERSTANDING" if session_active else "○ ESCRITORIO / SIN SESIÓN XR", COLOR_OK if session_active else COLOR_OFF)
	var diag: Dictionary = {}
	if _spatial_env != null and is_instance_valid(_spatial_env) and _spatial_env.has_method("get_scan_diagnostics"):
		var dv: Variant = _spatial_env.call("get_scan_diagnostics")
		if dv is Dictionary:
			diag = dv as Dictionary
	var planes := int(diag.get("planes", 0))
	var surfaces := int(diag.get("semantic_surfaces", 0))
	var blocks := int(diag.get("active_blocks", 0))
	var tracks := int(diag.get("tracks_count", 0))
	var probe: Dictionary = {}
	if _spatial_env != null and is_instance_valid(_spatial_env) and _spatial_env.has_method("probe_anchor_extensions"):
		var pv: Variant = _spatial_env.call("probe_anchor_extensions")
		if pv is Dictionary:
			probe = pv as Dictionary
	_set_placeholder("📐 PLANOS Y ESCENA\n\nPlanos detectados: %d\nSuperficies semánticas: %d\nBloques de malla: %d\nTracks: %d" % [planes, surfaces, blocks, tracks])
	var metrics := "Extensiones: spatial_scene=%s · spatial_plane=%s · spatial_anchor=%s\n" % [
		"sí" if bool(probe.get("xr_bd_spatial_scene", false)) else "no",
		"sí" if bool(probe.get("xr_bd_spatial_plane", false)) else "no",
		"sí" if bool(probe.get("xr_bd_spatial_anchor", false)) or bool(probe.get("xr_ext_spatial_anchor", false)) else "no",
	]
	metrics += "Planos: %d · Superficies semánticas: %d · Bloques de malla: %d · Tracks: %d\n" % [planes, surfaces, blocks, tracks]
	metrics += "Room Capture abre la app del sistema para escanear la habitación; luego la app lee los anclajes semánticos.\n"
	var verdict := "✓ datos de entorno disponibles" if (planes > 0 or surfaces > 0 or blocks > 0) else "Sin planos/escena todavía: iniciá Room Capture o escaneo de malla"
	metrics += "Veredicto: %s" % verdict
	_set_metrics(metrics)
	var capture_ok := _mesh_mgr != null and is_instance_valid(_mesh_mgr)
	_set_actions("Lanzar Room Capture OS", true, "", false, not capture_ok)


# --- Anchors test -----------------------------------------------------------

func _refresh_anchors_test() -> void:
	_ensure_runtime()
	var session_active := _xr_mgr != null and bool(_xr_mgr.call("is_session_active"))
	_set_availability("● ANCLAS ESPACIALES" if session_active else "○ ESCRITORIO / SIN SESIÓN XR", COLOR_OK if session_active else COLOR_OFF)
	var tracker_count := XRServer.get_trackers(XRServer.TRACKER_ANCHOR).size()
	var persisted := 0
	var probe: Dictionary = {}
	if _spatial_env != null and is_instance_valid(_spatial_env):
		if _spatial_env.has_method("load_surface_anchors"):
			var av: Variant = _spatial_env.call("load_surface_anchors")
			if av is Dictionary:
				persisted = (av as Dictionary).size()
		if _spatial_env.has_method("probe_anchor_extensions"):
			var pv: Variant = _spatial_env.call("probe_anchor_extensions")
			if pv is Dictionary:
				probe = pv as Dictionary
	_set_placeholder("📌 ANCLAS ESPACIALES\n\nTrackers de ancla activos: %d\nAnclas persistidas en disco: %d\nXR_EXT_spatial_anchor: %s\nXR_BD_spatial_anchor: %s" % [
		tracker_count,
		persisted,
		"sí" if bool(probe.get("xr_ext_spatial_anchor", false)) else "no",
		"sí" if bool(probe.get("xr_bd_spatial_anchor", false)) else "no",
	])
	var metrics := "Trackers XRServer.TRACKER_ANCHOR: %d · Anclas persistidas: %d\n" % [tracker_count, persisted]
	metrics += "Extensiones runtime: XR_EXT_spatial_anchor=%s · XR_BD_spatial_anchor=%s\n" % [
		"sí" if bool(probe.get("xr_ext_spatial_anchor", false)) else "no",
		"sí" if bool(probe.get("xr_bd_spatial_anchor", false)) else "no",
	]
	metrics += "Las anclas se prueban mejor creando una nota 3D o un panel y moviéndote: debe quedar fija en el espacio.\n"
	var verdict := "✓ hay anclas activas en el espacio" if tracker_count > 0 or persisted > 0 else "Sin anclas activas todavía; probá anclar una nota 3D"
	metrics += "Veredicto: %s" % verdict
	_set_metrics(metrics)
	_set_actions("", false, "", false)


# --- Action handlers --------------------------------------------------------

func _on_primary_pressed() -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	_ensure_runtime()
	match _selected:
		"cam_left", "cam_right":
			if _is_camera_running() or _cam_request_pending:
				_stop_owned_camera()
				_set_footer("Cámara detenida.")
			else:
				_start_camera_position(2 if _selected == "cam_left" else 3)
		"stereo":
			if _is_stereo_running() or _stereo_request_pending or _stereo_owned:
				_stop_owned_camera()
				_set_footer("Estéreo detenido.")
			else:
				_start_stereo_stream()
		"body":
			if _body_ext == null:
				_set_footer("GDExtension de body tracking no cargada.", COLOR_WARN)
			else:
				if _body_ext.has_method("ensure_tracker"):
					var ok_t := bool(_body_ext.call("ensure_tracker"))
					_set_footer("Tracker de cuerpo creado correctamente." if ok_t else "No se pudo crear el tracker: %s" % String(_body_ext.call("get_last_error")), COLOR_FOOTER if ok_t else COLOR_WARN)
				_set_body_streaming(true)
		"depth":
			if _ai_mgr == null or not is_instance_valid(_ai_mgr):
				_set_footer("Sin gestor on-device en esta vista.", COLOR_WARN)
			else:
				var mode := String(_ai_mgr.call("get_active_npu_mode"))
				if mode == "depth":
					_ai_mgr.call("stop_npu")
					_depth_owned = false
					_depth_stats = {}
					_set_footer("Depth IA detenido. iToF directo sigue sin acceso.")
				else:
					var ok := bool(_ai_mgr.call("start_depth_anything_npu"))
					_depth_owned = ok
					if ok:
						_depth_stats = {}
						_depth_latest_image = null
						_set_footer("Depth IA iniciado (modelo NPU local, no es iToF).")
					else:
						_set_footer("No se pudo iniciar Depth IA: revisá modelo QNN y ruta ADB.", COLOR_WARN)
		"mesh":
			if _mesh_mgr == null or not is_instance_valid(_mesh_mgr):
				_set_footer("Sin PicoSpatialMeshManager en esta vista.", COLOR_WARN)
			else:
				var active := bool(_mesh_mgr.call("is_scanning_active"))
				var state := String(_mesh_mgr.call("get_scan_state"))
				if active:
					_mesh_mgr.call("freeze_scanning")
					_set_footer("Escaneo congelado. Bloques preservados.")
				elif state == "frozen" or state == "partial":
					_mesh_mgr.call("resume_scanning")
					_set_footer("Escaneo reanudado.")
				else:
					_mesh_mgr.call("start_quick_scan", 10.0)
					_set_footer("Escaneo rápido iniciado (hasta 10 s o 70% cobertura).")
		"planes":
			if _mesh_mgr == null or not is_instance_valid(_mesh_mgr):
				_set_footer("Sin PicoSpatialMeshManager en esta vista.", COLOR_WARN)
			else:
				var ok_cap := bool(_mesh_mgr.call("trigger_room_capture"))
				if ok_cap:
					_set_footer("Room Capture del sistema solicitado.")
				else:
					_set_footer("Room Capture no disponible (requiere XR_BD_spatial_scene).", COLOR_WARN)
		_:
			pass
	_refresh_visible_test(true)


func _on_secondary_pressed() -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	_ensure_runtime()
	match _selected:
		"cam_left", "cam_right":
			_save_camera_sample()
		"stereo":
			_save_stereo_samples()
		"depth":
			_on_scan_models()
		"mesh":
			if _mesh_mgr != null and is_instance_valid(_mesh_mgr):
				_mesh_mgr.call("clear_meshes")
				_set_footer("Caché de malla limpiada.")
			else:
				_set_footer("Sin PicoSpatialMeshManager en esta vista.", COLOR_WARN)
			_refresh_visible_test(true)
		_:
			pass


# --- Per-frame refresh ------------------------------------------------------

func _on_ai_error_reported(message: String) -> void:
	if not _panel_open:
		return
	if _selected == "cam_left" or _selected == "cam_right" or _selected == "stereo" or _selected == "depth":
		_set_footer("⚠ %s" % message, COLOR_WARN)


func _refresh_visible_test(force: bool = false) -> void:
	if not _panel_open:
		return
	var now := Time.get_ticks_msec()
	if not force and now - _last_refresh_msec < int(METRICS_REFRESH_SEC * 1000.0):
		return
	_last_refresh_msec = now
	_ensure_runtime()
	match _selected:
		"cam_left", "cam_right":
			_refresh_camera_test()
		"stereo":
			_refresh_stereo_test()
		"depth":
			_refresh_depth_test()
		"hands":
			_refresh_hands_test()
		"body":
			_refresh_body_test()
		"pose":
			_refresh_pose_test()
		"mesh":
			_refresh_mesh_test()
		"planes":
			_refresh_planes_test()
		"anchors":
			_refresh_anchors_test()
		_:
			pass


func _process(delta: float) -> void:
	if not _panel_open:
		return
	_open_elapsed += delta
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var to_cam := cam.global_position - global_position
		if to_cam.length_squared() > 0.001:
			var flat := Vector3(to_cam.x, to_cam.y * 0.35, to_cam.z).normalized()
			var yaw := atan2(flat.x, flat.z)
			rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 10.0, 0.0, 1.0))
			rotation.x = lerpf(rotation.x, -0.09, clampf(delta * 10.0, 0.0, 1.0))
	_refresh_visible_test(false)


func _snap_face_camera() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to_cam := cam.global_position - global_position
	if to_cam.length_squared() <= 0.001:
		return
	var flat := Vector3(to_cam.x, to_cam.y * 0.35, to_cam.z).normalized()
	rotation.y = atan2(flat.x, flat.z)
	rotation.x = -0.09

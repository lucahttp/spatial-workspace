class_name HandGaugeMenu3D
extends Node3D
## Right-hand frosted-glass launcher + Action History dock inspired by visionOS.
##
## Replaces the old radial dial pages: it lifts automatically over the user's
## open right palm (or pins into mid-air with the shared GrabBar + CloseOrb
## chrome) and exposes a one-tap launcher row (Apps / Spotlight / Sensor Lab),
## Undo / Redo pills plus a compact timeline of the most recent workspace
## actions.
##
## Tapping works with an armed ray-pinch through the shared viewport bridge or
## with a direct near-field poke from the opposite (left) index fingertip.

signal gauge_setting_changed(key: String, new_value: Variant)
signal pin_toggled(pinned: bool)
signal preset_cycled(preset_name: String)
signal sensor_lab_requested()
signal undo_requested()
signal redo_requested()
signal menu_requested()
signal spotlight_requested()

const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const SpatialSurfaceChromeScript := preload("res://scripts/ui/spatial_surface_chrome.gd")

const PANEL_SIZE := Vector2(0.29, 0.175)
const PIXEL_SIZE := Vector2i(580, 350)
const GRACE_HOLD_SEC := 0.35

const TIMELINE_MAX_ROWS := 2
const LAUNCHER_HEIGHT_PX := 66
const HEADER_HEIGHT_PX := 64
const ROW_HEIGHT_PX := 44
const BUTTON_FONT_PX: int = VisionOSThemeScript.BODY_FONT_MID_PX
const ANCHOR_UP_OFFSET_M := 0.145
const ANCHOR_TO_CAM_OFFSET_M := 0.025
const ANCHOR_DEADBAND_M := 0.015
const FREEZE_APPROACH_DIST_M := 0.14
const HOVER_HOLD_DIST_M := 0.18

## 7 mm button travel: recoil on press (80 ms) and return on release (100 ms).
const PRESS_TRAVEL_M := 0.007
const PRESS_TRAVEL_IN_SEC := 0.08
const PRESS_TRAVEL_OUT_SEC := 0.10

## Dedicated near-field opposite-index tap detector (hand menu only).
const POKE_ENTER_M := 0.018
const POKE_EXIT_M := 0.032
const POKE_COOLDOWN_MS := 220
const OPPOSITE_HAND := 0

const ACTOR_PREFIXES := {
	"hand": "✋ Mano",
	"voice": "🎙️ Voz",
	"opencode_mcp": "🤖 OpenCode",
	"system": "⚙ Sistema",
}

const TINT_BASE_BG := Color(1.0, 1.0, 1.0, 0.10)
const TINT_BASE_BORDER := Color(0.0, 0.0, 0.0, 0.0)
const UNDO_BG := Color(0.9412, 0.9412, 0.9412, 1.0)
const UNDO_BORDER := Color(0.0, 0.0, 0.0, 0.0)
const REDO_BG := Color(1.0, 1.0, 1.0, 0.12)
const REDO_BORDER := Color(0.0, 0.0, 0.0, 0.0)
const CLOSE_HOVER_BG := Color(1.0, 0.1882, 0.2824, 0.92)

static var _shadow_texture: ImageTexture = null

var _surface: MeshInstance3D = null
var _shadow_mesh: MeshInstance3D = null
var _glass_material: ShaderMaterial = null
var _viewport: SubViewport = null
var _collider: Area3D = null
var _bridge: Node3D = null
var _xr_manager: Node = null
var _history: RefCounted = null
var _chrome: SpatialSurfaceChromeScript = null

var _menu_open: bool = false
var _pinned: bool = false
var _anchor_xf: Transform3D = Transform3D.IDENTITY
var _grace_timer: float = 0.0
var _travel_tween: Tween = null

var _button_theme: Theme = null
var _menu_btn: Button = null
var _spotlight_btn: Button = null
var _sensor_btn: Button = null
var _undo_btn: Button = null
var _redo_btn: Button = null
var _pin_btn: Button = null
var _close_btn: Button = null
var _empty_label: Label = null
var _timeline_rows: Array[Dictionary] = []

var _launcher_open: bool = false
var _spotlight_open: bool = false
var _sensor_lab_open: bool = false
var _undo_depth: int = 0
var _redo_depth: int = 0
var _recent_entries: Array = []

## Drag state for a pinned dock grabbed by its GrabBar.
var _dragging: bool = false
var _drag_hand: int = -1
var _drag_use_pinch: bool = false
var _drag_direct: bool = false
var _drag_depth: float = 0.0
var _drag_offset: Vector3 = Vector3.ZERO

var _poke_touching: bool = false
var _poke_hovering: bool = false
var _poke_last_pixel: Vector2 = Vector2.ZERO
var _poke_cooldown_until_ms: int = 0
var _poke_prev_local_z: float = 1.0
var _poke_active_hand: int = -1
var _last_deadband_target: Vector3 = Vector3.ZERO
var _has_deadband_target: bool = false


func _ready() -> void:
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	_button_theme = VisionOSThemeScript.make_button_theme(VisionOSThemeScript.SKY)
	_build_menu_nodes()
	visible = false
	scale = Vector3(0.85, 0.85, 0.85)
	if _collider != null:
		_collider.visible = false
		_collider.collision_layer = 0
		_collider.monitorable = false
	_sync_chrome()
	_refresh_pin_button()
	update_history_view(_undo_depth, _redo_depth, _recent_entries)


func _build_menu_nodes() -> void:
	_surface = MeshInstance3D.new()
	_surface.name = "Surface"
	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE
	_surface.mesh = quad
	add_child(_surface)

	_setup_drop_shadow()

	_viewport = SubViewport.new()
	_viewport.name = "MenuViewport"
	_viewport.size = PIXEL_SIZE
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.msaa_2d = Viewport.MSAA_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	var mat := ShaderMaterial.new()
	mat.shader = VisionOSGlassShader
	var viewport_tex: ViewportTexture = _viewport.get_texture()
	mat.set_shader_parameter("content_tex", viewport_tex)
	mat.set_shader_parameter("surface_tex", viewport_tex)
	mat.set_shader_parameter("aspect_ratio", PANEL_SIZE.x / maxf(PANEL_SIZE.y, 0.01))
	mat.set_shader_parameter("corner_radius", 0.048)
	mat.set_shader_parameter("border_width", 0.005)
	mat.set_shader_parameter("glass_tint", Color(0.0471, 0.0392, 0.0549, 0.96))
	mat.set_shader_parameter("border_color", Color(0.949, 0.941, 0.961, 0.14))
	mat.set_shader_parameter("hover_mix", 0.0)
	mat.set_shader_parameter("focus_dim", 1.0)
	mat.set_shader_parameter("panel_alpha", 1.0)
	_surface.material_override = mat
	_glass_material = mat

	var root_panel := PanelContainer.new()
	root_panel.name = "RootPanel"
	root_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_viewport.add_child(root_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_panel.add_child(margin)

	var outer_col := VBoxContainer.new()
	outer_col.name = "OuterColumn"
	outer_col.add_theme_constant_override("separation", 10)
	outer_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(outer_col)

	# Top primary launcher row: Apps + Spotlight + Sensor Lab. Three equal
	# one-tap destinations mirror PICO/Meta quick launchers and visionOS
	# toolbar parity: no submenu required to reach the sensor bench.
	var launch_row := HBoxContainer.new()
	launch_row.name = "LauncherRow"
	launch_row.add_theme_constant_override("separation", 10)
	launch_row.custom_minimum_size = Vector2(0.0, float(LAUNCHER_HEIGHT_PX))
	launch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_col.add_child(launch_row)

	_menu_btn = _make_header_button("⊞ Apps", BUTTON_FONT_PX)
	_menu_btn.name = "AppsMenuButton"
	_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu_btn.pressed.connect(_on_menu_pressed)
	launch_row.add_child(_menu_btn)

	_spotlight_btn = _make_header_button("🔍 Spotlight", BUTTON_FONT_PX)
	_spotlight_btn.name = "SpotlightButton"
	_spotlight_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spotlight_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_spotlight_btn.pressed.connect(_on_spotlight_pressed)
	launch_row.add_child(_spotlight_btn)

	_sensor_btn = _make_header_button("🔬 Sensor Lab", BUTTON_FONT_PX)
	_sensor_btn.name = "SensorLabButton"
	_sensor_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sensor_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sensor_btn.pressed.connect(_on_sensor_lab_pressed)
	launch_row.add_child(_sensor_btn)
	_apply_button_tint(_menu_btn, TINT_BASE_BG, TINT_BASE_BORDER)
	_apply_button_tint(_spotlight_btn, TINT_BASE_BG, TINT_BASE_BORDER)
	_apply_button_tint(_sensor_btn, TINT_BASE_BG, TINT_BASE_BORDER)

	# Header / primary action row.
	var header := HBoxContainer.new()
	header.name = "HistoryHeader"
	header.add_theme_constant_override("separation", 10)
	header.custom_minimum_size = Vector2(0.0, float(HEADER_HEIGHT_PX))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_col.add_child(header)

	_undo_btn = _make_header_button("↶ Atrás", BUTTON_FONT_PX)
	_undo_btn.name = "UndoButton"
	_undo_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_undo_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_undo_btn.pressed.connect(_on_undo_pressed)
	_apply_button_tint(_undo_btn, TINT_BASE_BG, TINT_BASE_BORDER)
	header.add_child(_undo_btn)

	_redo_btn = _make_header_button("↷ Adelante", BUTTON_FONT_PX)
	_redo_btn.name = "RedoButton"
	_redo_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_redo_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_redo_btn.pressed.connect(_on_redo_pressed)
	_apply_button_tint(_redo_btn, REDO_BG, REDO_BORDER)
	header.add_child(_redo_btn)

	_pin_btn = _make_header_button("Pin", 16)
	_pin_btn.name = "PinButton"
	_pin_btn.custom_minimum_size = Vector2(84.0, 0.0)
	_pin_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_pin_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pin_btn.pressed.connect(_on_pin_pressed)
	header.add_child(_pin_btn)

	_close_btn = _make_header_button("×", BUTTON_FONT_PX)
	_close_btn.name = "CloseButton"
	_close_btn.custom_minimum_size = Vector2(76.0, 0.0)
	_close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_close_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_close_btn.pressed.connect(_on_close_pressed)
	_apply_button_tint(_close_btn, TINT_BASE_BG, TINT_BASE_BORDER, CLOSE_HOVER_BG)
	header.add_child(_close_btn)

	# Timeline list (up to 3 compact frosted rows).
	var timeline := VBoxContainer.new()
	timeline.name = "Timeline"
	timeline.size_flags_vertical = Control.SIZE_EXPAND_FILL
	timeline.add_theme_constant_override("separation", 6)
	timeline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_col.add_child(timeline)

	_empty_label = Label.new()
	_empty_label.name = "EmptyLabel"
	_empty_label.text = "Sin acciones aún"
	_empty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_label.add_theme_font_size_override("font_size", 16)
	_empty_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
	timeline.add_child(_empty_label)

	for row_idx in range(TIMELINE_MAX_ROWS):
		var row_panel := PanelContainer.new()
		row_panel.name = "TimelineRow%d" % row_idx
		row_panel.custom_minimum_size = Vector2(0.0, float(ROW_HEIGHT_PX))
		row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_panel.add_theme_stylebox_override("panel", _make_row_style())
		row_panel.visible = false
		timeline.add_child(row_panel)

		var row_margin := MarginContainer.new()
		row_margin.add_theme_constant_override("margin_left", 12)
		row_margin.add_theme_constant_override("margin_right", 12)
		row_margin.add_theme_constant_override("margin_top", 4)
		row_margin.add_theme_constant_override("margin_bottom", 4)
		row_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_panel.add_child(row_margin)

		var row_box := HBoxContainer.new()
		row_box.add_theme_constant_override("separation", 10)
		row_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_margin.add_child(row_box)

		var actor_lbl := Label.new()
		actor_lbl.custom_minimum_size = Vector2(116.0, 0.0)
		actor_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		actor_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		actor_lbl.clip_text = true
		actor_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		actor_lbl.add_theme_font_size_override("font_size", 15)
		actor_lbl.add_theme_color_override("font_color", Color(0.76, 0.86, 0.98, 0.94))
		row_box.add_child(actor_lbl)

		var action_lbl := Label.new()
		action_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		action_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		action_lbl.clip_text = true
		action_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		action_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		action_lbl.add_theme_font_size_override("font_size", 16)
		action_lbl.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
		row_box.add_child(action_lbl)

		_timeline_rows.append({
			"panel": row_panel,
			"actor": actor_lbl,
			"action": action_lbl,
		})

	_collider = Area3D.new()
	_collider.name = "MenuCollider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(PANEL_SIZE.x, PANEL_SIZE.y, 0.026)
	shape.shape = box
	_collider.add_child(shape)
	add_child(_collider)

	_bridge = ViewportBridgeScript.new()
	_bridge.name = "Bridge"
	_bridge.set("sub_viewport_path", NodePath("../MenuViewport"))
	_bridge.set("surface_path", NodePath("../Surface"))
	_bridge.set("collider_path", NodePath("../MenuCollider"))
	add_child(_bridge)

	_setup_chrome()


func _setup_drop_shadow() -> void:
	if _surface == null or _shadow_mesh != null:
		return
	var shadow := MeshInstance3D.new()
	shadow.name = "DropShadow"
	var q := QuadMesh.new()
	q.size = PANEL_SIZE + Vector2(0.07, 0.07)
	shadow.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = _get_shadow_texture()
	mat.albedo_color = Color(0.0, 0.02, 0.06, 0.42)
	shadow.material_override = mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.position = Vector3(0.0, -0.008, -0.012)
	add_child(shadow)
	_shadow_mesh = shadow


static func _get_shadow_texture() -> ImageTexture:
	if _shadow_texture != null:
		return _shadow_texture
	var sz := 64
	var img := Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	var half := Vector2(float(sz) * 0.5, float(sz) * 0.5)
	var inner := half * 0.68
	var rad := float(sz) * 0.14
	for y in sz:
		for x in sz:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - half
			var q := Vector2(maxf(absf(p.x) - (inner.x - rad), 0.0), maxf(absf(p.y) - (inner.y - rad), 0.0))
			var d := q.length() + minf(maxf(absf(p.x) - (inner.x - rad), absf(p.y) - (inner.y - rad)), 0.0) - rad
			var t := clampf(1.0 - (d / (float(sz) * 0.28)), 0.0, 1.0)
			var alpha := t * t * 0.85
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_shadow_texture = ImageTexture.create_from_image(img)
	return _shadow_texture


func _make_row_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 1.0, 1.0, 0.06)
	sb.border_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 0.0
	sb.content_margin_top = 0.0
	sb.content_margin_right = 0.0
	sb.content_margin_bottom = 0.0
	sb.set_anti_aliased(true)
	sb.set_corner_detail(4)
	return sb


func _make_header_button(label_text: String, font_px: int) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.theme = _button_theme
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_text = true
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.add_theme_font_size_override("font_size", font_px)
	return btn


func _make_pill_style(bg: Color, border: Color, radius: int = 12, margin: Vector4 = Vector4(12.0, 8.0, 12.0, 8.0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(0 if border.a <= 0.001 else 1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin.x
	sb.content_margin_top = margin.y
	sb.content_margin_right = margin.z
	sb.content_margin_bottom = margin.w
	sb.set_anti_aliased(true)
	sb.set_corner_detail(4)
	return sb


func _apply_button_tint(btn: Button, bg: Color, border: Color, hover_override: Color = Color(0, 0, 0, 0), dark_text: bool = false) -> void:
	if btn == null:
		return
	var margin := Vector4(12.0, 8.0, 12.0, 8.0)
	var hover_bg: Color = hover_override if hover_override.a > 0.01 else bg.lerp(Color(1.0, 1.0, 1.0, minf(bg.a + 0.08, 1.0)), 0.35)
	var hover_border: Color = border
	var pressed_bg: Color = hover_bg.lerp(Color(1.0, 1.0, 1.0, minf(hover_bg.a + 0.06, 1.0)), 0.35)
	var normal: StyleBoxFlat = _make_pill_style(bg, border, 12, margin)
	var hover: StyleBoxFlat = _make_pill_style(hover_bg, hover_border, 12, margin)
	var pressed: StyleBoxFlat = _make_pill_style(pressed_bg, border, 12, margin)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("hover_pressed", pressed)
	btn.add_theme_stylebox_override("normal_mirrored", normal)
	btn.add_theme_stylebox_override("hover_mirrored", hover)
	btn.add_theme_stylebox_override("pressed_mirrored", pressed)
	btn.add_theme_stylebox_override("hover_pressed_mirrored", pressed)
	var text_col: Color = VisionOSThemeScript.TEXT_ON_LIGHT if dark_text else VisionOSThemeScript.TEXT_PRIMARY
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col)
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_color_override("font_hover_pressed_color", text_col)


func _setup_chrome() -> void:
	if _chrome != null:
		return
	_chrome = SpatialSurfaceChromeScript.new()
	var bar_w: float = clampf(PANEL_SIZE.x * 0.34, 0.12, 0.22)
	var col_w: float = maxf(bar_w + 0.06, clampf(PANEL_SIZE.x * 0.48, 0.17, 0.24))
	_chrome.attach(self, Vector3(0.0, -PANEL_SIZE.y * 0.5 - 0.044, 0.016), bar_w, col_w, true, 0.0075, 0.042)
	if _chrome.root != null:
		_chrome.root.name = "GrabBar"
	_chrome.set_visible(false)


func _sync_chrome() -> void:
	if _chrome == null:
		return
	var active: bool = _menu_open and _pinned
	_chrome.set_visible(active)
	if not active:
		_end_drag()


# --- Action History public API ---------------------------------------------

## Binds a SpatialActionHistory (or compatible RefCounted) and mirrors its
## history_changed signal into the dock pills and timeline.
func bind_action_history(history: RefCounted) -> void:
	if _history != null and _history.has_signal("history_changed") and _history.is_connected("history_changed", _on_history_changed):
		_history.disconnect("history_changed", _on_history_changed)
	_history = history
	if history == null:
		update_history_view(0, 0, [])
		return
	if history.has_signal("history_changed") and not history.is_connected("history_changed", _on_history_changed):
		history.connect("history_changed", _on_history_changed)
	var undo_depth: int = 0
	var redo_depth: int = 0
	var entries: Array = []
	if history.has_method("get_undo_depth"):
		undo_depth = int(history.call("get_undo_depth"))
	if history.has_method("get_redo_depth"):
		redo_depth = int(history.call("get_redo_depth"))
	if history.has_method("get_recent_entries"):
		var rec_var: Variant = history.call("get_recent_entries", 5)
		if rec_var is Array:
			entries = rec_var as Array
	update_history_view(undo_depth, redo_depth, entries)


func _on_history_changed(undo_depth: int, redo_depth: int, recent_entries: Array) -> void:
	if _menu_open:
		_bump_grace()
	update_history_view(undo_depth, redo_depth, recent_entries)


func update_history_view(undo_depth: int, redo_depth: int, recent_entries: Array) -> void:
	_undo_depth = maxi(undo_depth, 0)
	_redo_depth = maxi(redo_depth, 0)
	_recent_entries = recent_entries.duplicate()
	if _undo_btn != null:
		if _undo_depth > 0:
			_undo_btn.text = "↶ Atrás (%d)" % _undo_depth
		else:
			_undo_btn.text = "↶ Atrás"
		_undo_btn.disabled = _undo_depth <= 0
	if _redo_btn != null:
		if _redo_depth > 0:
			_redo_btn.text = "↷ Adelante (%d)" % _redo_depth
		else:
			_redo_btn.text = "↷ Adelante"
		_redo_btn.disabled = _redo_depth <= 0
	_refresh_timeline()


func _refresh_timeline() -> void:
	if _timeline_rows.is_empty():
		return
	var entries: Array[Dictionary] = []
	for item_v in _recent_entries:
		if item_v is Dictionary:
			entries.append(item_v as Dictionary)
		if entries.size() >= TIMELINE_MAX_ROWS:
			break
	if _empty_label != null:
		_empty_label.visible = entries.is_empty()
	for i in range(TIMELINE_MAX_ROWS):
		var row: Dictionary = _timeline_rows[i]
		var panel: PanelContainer = row.get("panel", null) as PanelContainer
		var actor_lbl: Label = row.get("actor", null) as Label
		var action_lbl: Label = row.get("action", null) as Label
		if panel == null or actor_lbl == null or action_lbl == null:
			continue
		if i >= entries.size():
			panel.visible = false
			continue
		var entry: Dictionary = entries[i]
		var actor: String = String(entry.get("actor", "system"))
		var stack_name: String = String(entry.get("stack", "undo"))
		var is_redo: bool = stack_name == "redo"
		panel.visible = true
		panel.modulate = Color(1.0, 1.0, 1.0, 0.62 if is_redo else 1.0)
		actor_lbl.text = _actor_prefix(actor)
		action_lbl.text = _truncate_action(String(entry.get("label", "")))
		if is_redo:
			action_lbl.add_theme_color_override("font_color", Color(0.82, 0.85, 0.90, 0.92))
		else:
			action_lbl.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)


func _actor_prefix(actor: String) -> String:
	var prefix_var: Variant = ACTOR_PREFIXES.get(actor, null)
	if prefix_var is String:
		return String(prefix_var)
	return "⚙ Sistema"


func _truncate_action(text: String, max_chars: int = 40) -> String:
	var clean: String = text.strip_edges().replace("\n", " ")
	if clean.length() <= max_chars:
		return clean
	return clean.substr(0, maxi(max_chars - 1, 1)).strip_edges() + "…"


func _on_undo_pressed() -> void:
	if _undo_btn != null and _undo_btn.disabled:
		return
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	undo_requested.emit()


func _on_redo_pressed() -> void:
	if _redo_btn != null and _redo_btn.disabled:
		return
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	redo_requested.emit()


func _on_pin_pressed() -> void:
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	set_pinned(not _pinned)


func _on_close_pressed() -> void:
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	set_pinned(false)
	set_menu_open(false, Transform3D.IDENTITY, true)


func _refresh_pin_button() -> void:
	if _pin_btn == null:
		return
	_pin_btn.text = "Fijo" if _pinned else "Pin"
	if _pinned:
		_apply_button_tint(_pin_btn, UNDO_BG, UNDO_BORDER, Color(1, 1, 1, 1), true)
	else:
		_apply_button_tint(_pin_btn, TINT_BASE_BG, TINT_BASE_BORDER)


# --- Dedicated near-field opposite-index tap detector -----------------------

func _closest_poke_hand_info() -> Dictionary:
	if _xr_manager == null and is_inside_tree():
		_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	if _xr_manager == null or not _xr_manager.has_method("get_hand_index_tip_position"):
		return {}
	var hands: Array = [0, 1] if _pinned else [OPPOSITE_HAND]
	var best_hand: int = -1
	var best_dist: float = 99.0
	var best_local: Vector3 = Vector3.ZERO
	for h in hands:
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", h)
		if not bool(tip_info.get("active", false)):
			continue
		var tip_var: Variant = tip_info.get("position", null)
		if not (tip_var is Vector3):
			continue
		var local: Vector3 = _surface.to_local(tip_var as Vector3)
		var d: float = absf(local.z)
		if absf(local.x) <= PANEL_SIZE.x * 0.5 + 0.06 and absf(local.y) <= PANEL_SIZE.y * 0.5 + 0.06:
			if d < best_dist:
				best_dist = d
				best_hand = h
				best_local = local
	if best_hand < 0:
		return {}
	return {"hand": best_hand, "local": best_local, "dist": best_dist}


func _is_poke_hand_approaching(dist_limit_m: float) -> bool:
	var info := _closest_poke_hand_info()
	if info.is_empty():
		return false
	return float(info.get("dist", 99.0)) <= dist_limit_m


func _update_opposite_index_poke() -> void:
	if not _menu_open or _surface == null or _viewport == null:
		_reset_poke_state()
		return
	var info := _closest_poke_hand_info()
	if info.is_empty():
		_reset_poke_state()
		return
	var poke_hand: int = int(info["hand"])
	var local: Vector3 = info["local"] as Vector3
	var plane_dist: float = absf(local.z)
	if plane_dist <= HOVER_HOLD_DIST_M:
		_bump_grace()
	if _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
		_xr_manager.call("set_near_field_interaction", poke_hand, plane_dist <= 0.15)
	if _poke_active_hand != poke_hand:
		_poke_active_hand = poke_hand
		_poke_prev_local_z = local.z
	var half_x: float = PANEL_SIZE.x * 0.5
	var half_y: float = PANEL_SIZE.y * 0.5
	var within_xy: bool = absf(local.x) <= half_x and absf(local.y) <= half_y
	if not within_xy or plane_dist >= POKE_EXIT_M:
		_poke_touching = false
		_poke_prev_local_z = local.z
		_set_poke_hover(false, Vector2.ZERO)
		return
	var uv := Vector2(local.x / PANEL_SIZE.x + 0.5, 0.5 - local.y / PANEL_SIZE.y)
	var pixel := Vector2(uv.x * float(_viewport.size.x), uv.y * float(_viewport.size.y))
	_set_poke_hover(true, pixel)
	# Front-side crossing guard + extended-index & unclaimed-hand check.
	var crossed_front: bool = _poke_prev_local_z > 0.012 and local.z >= -0.015 and local.z <= POKE_ENTER_M
	var idx_ok: bool = true
	if _xr_manager != null and _xr_manager.has_method("is_index_extended"):
		idx_ok = bool(_xr_manager.call("is_index_extended", poke_hand))
	var hand_free: bool = true
	if _xr_manager != null and _xr_manager.has_method("get_grip_owner"):
		hand_free = _xr_manager.call("get_grip_owner", poke_hand) == null
	if crossed_front and idx_ok and hand_free:
		if not _poke_touching:
			_poke_touching = true
			var now_ms: int = Time.get_ticks_msec()
			if now_ms >= _poke_cooldown_until_ms:
				_poke_cooldown_until_ms = now_ms + POKE_COOLDOWN_MS
				_trigger_poke_at_pixel(pixel, poke_hand)
	_poke_prev_local_z = local.z


func _trigger_poke_at_pixel(pixel: Vector2, poke_hand: int = OPPOSITE_HAND) -> void:
	var btn: Button = _button_at_pixel(pixel)
	if btn == null or btn.disabled:
		return
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", poke_hand, 140.0, 0.22, 0.035)
	if btn == _menu_btn:
		_on_menu_pressed()
	elif btn == _spotlight_btn:
		_on_spotlight_pressed()
	elif btn == _sensor_btn:
		_on_sensor_lab_pressed()
	elif btn == _undo_btn:
		_on_undo_pressed()
	elif btn == _redo_btn:
		_on_redo_pressed()
	elif btn == _pin_btn:
		_on_pin_pressed()
	elif btn == _close_btn:
		_on_close_pressed()


func _button_at_pixel(pixel: Vector2) -> Button:
	var candidates: Array[Button] = [_menu_btn, _spotlight_btn, _sensor_btn, _undo_btn, _redo_btn, _pin_btn, _close_btn]
	for btn in candidates:
		if btn == null or not btn.visible:
			continue
		if btn.get_global_rect().has_point(pixel):
			return btn
	return null


func _set_poke_hover(hovering: bool, pixel: Vector2) -> void:
	if _viewport == null:
		return
	if hovering:
		var first_hover: bool = not _poke_hovering
		if first_hover:
			_poke_hovering = true
			_poke_last_pixel = pixel
			_viewport.notify_mouse_entered()
		if first_hover or _poke_last_pixel.distance_squared_to(pixel) >= 0.04:
			var motion := InputEventMouseMotion.new()
			motion.position = pixel
			motion.global_position = pixel
			motion.relative = pixel - _poke_last_pixel
			motion.button_mask = 0
			_poke_last_pixel = pixel
			_viewport.push_input(motion, true)
	elif _poke_hovering:
		_poke_hovering = false
		_viewport.notify_mouse_exited()


func _reset_poke_state() -> void:
	_poke_touching = false
	_poke_prev_local_z = 1.0
	if _xr_manager != null and _poke_active_hand >= 0 and _xr_manager.has_method("set_near_field_interaction"):
		_xr_manager.call("set_near_field_interaction", _poke_active_hand, false)
	_poke_active_hand = -1
	if _poke_hovering and _viewport != null:
		_poke_hovering = false
		_viewport.notify_mouse_exited()
	_poke_hovering = false


# --- Pinned GrabBar drag + chrome interaction -------------------------------

func _update_chrome_interaction() -> void:
	if _chrome == null or _xr_manager == null:
		return
	if not (_menu_open and _pinned):
		_end_drag()
		return
	var state: Dictionary = _chrome.update_interaction(_xr_manager, self, _dragging, false)
	if bool(state.get("close_requested", false)):
		_end_drag()
		set_pinned(false)
		set_menu_open(false, Transform3D.IDENTITY, true)
		return
	if _dragging:
		return
	for hand: int in [0, 1]:
		var can_grip: bool = bool(_xr_manager.call("can_claim_grip_press", hand, self))
		var can_pinch: bool = bool(_xr_manager.call("can_claim_pinch_press", hand, self))
		if not can_grip and not can_pinch:
			continue
		var hit: Dictionary = _chrome.hit_grab_bar(_xr_manager, hand, self, false)
		if hit.is_empty():
			continue
		if can_pinch and bool(_xr_manager.call("claim_pinch", hand, self)):
			_start_drag(hand, hit, true)
			break
		if can_grip and bool(_xr_manager.call("claim_grip", hand, self)):
			_start_drag(hand, hit, false)
			break


func _start_drag(hand: int, hit: Dictionary, use_pinch: bool) -> void:
	if hit.is_empty() or _xr_manager == null:
		return
	_dragging = true
	_drag_hand = hand
	_drag_use_pinch = use_pinch
	_drag_direct = bool(hit.get("direct", false))
	var hit_pos: Vector3 = hit["position"]
	_drag_offset = global_position - hit_pos
	if _drag_direct:
		_drag_depth = 0.0
	else:
		var origin_var: Variant = _xr_manager.call("get_aim_origin", hand)
		if origin_var is Vector3:
			var origin: Vector3 = origin_var as Vector3
			_drag_depth = maxf(origin.distance_to(hit_pos), 0.15)
		else:
			_drag_depth = 0.15
	_bump_grace()
	SpatialAudioScript.play_grab(get_tree(), global_position)
	if _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", hand, 110.0, 0.24, 0.04)


func _update_drag() -> void:
	if not _dragging or _xr_manager == null:
		return
	if _drag_hand < 0 or _drag_hand > 1:
		_end_drag()
		return
	var holding: bool = bool(_xr_manager.call("is_trigger_pressed", _drag_hand)) if _drag_use_pinch else bool(_xr_manager.call("is_grip_pressed", _drag_hand))
	if not holding:
		_end_drag()
		return
	var point := Vector3.ZERO
	var have_point := false
	if _drag_direct and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", _drag_hand)
		if bool(grab_info.get("active", false)):
			var gp_var: Variant = grab_info.get("position", null)
			if gp_var is Vector3:
				var gp: Vector3 = gp_var as Vector3
				if gp != Vector3.ZERO:
					point = gp
					have_point = true
	if not have_point:
		var origin_var: Variant = _xr_manager.call("get_aim_origin", _drag_hand)
		var dir_var: Variant = _xr_manager.call("get_aim_direction", _drag_hand)
		if origin_var is Vector3 and dir_var is Vector3:
			var origin: Vector3 = origin_var as Vector3
			var dir: Vector3 = dir_var as Vector3
			if dir.length_squared() > 0.0001:
				point = origin + dir.normalized() * maxf(_drag_depth, 0.15)
				have_point = true
	if not have_point:
		return
	global_position = point + _drag_offset
	_anchor_xf.origin = global_position


func _end_drag() -> void:
	if not _dragging:
		return
	var hand: int = _drag_hand
	var use_pinch: bool = _drag_use_pinch
	_dragging = false
	_drag_hand = -1
	_drag_use_pinch = false
	_drag_direct = false
	if _xr_manager != null and hand >= 0:
		if use_pinch:
			_xr_manager.call("release_pinch", hand, self)
		else:
			_xr_manager.call("release_grip", hand, self)
		if _xr_manager.has_method("pulse_haptic"):
			_xr_manager.call("pulse_haptic", hand, 110.0, 0.12, 0.03)
	if is_inside_tree():
		SpatialAudioScript.play_release(get_tree(), global_position)


func is_dragging() -> bool:
	return _dragging


# --- Surface motion & legacy compatibility ---------------------------------

func _bump_grace() -> void:
	var base_grace: float = GRACE_HOLD_SEC
	if _xr_manager != null and _xr_manager.has_method("get_palm_menu_grace_sec"):
		base_grace = float(_xr_manager.call("get_palm_menu_grace_sec"))
	_grace_timer = maxf(base_grace, 0.25)


## 7 mm recoil of the menu surface on press (80 ms) plus the matching return
## (100 ms). Travel is pure local -Z, so pointer UV mapping stays unchanged.
func _animate_press_travel() -> void:
	if _surface == null or not is_inside_tree():
		return
	if _travel_tween != null and _travel_tween.is_valid():
		_travel_tween.kill()
	var start_z: float = _surface.position.z
	_travel_tween = create_tween()
	if start_z <= -0.0005:
		var spring_step: PropertyTweener = _travel_tween.tween_property(
			_surface, "position:z", 0.0, PRESS_TRAVEL_OUT_SEC
		)
		spring_step.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		_travel_tween.parallel().tween_callback(_on_travel_peak).set_delay(PRESS_TRAVEL_IN_SEC)
		return
	_surface.position.z = 0.0
	var press_step: PropertyTweener = _travel_tween.tween_property(
		_surface, "position:z", -PRESS_TRAVEL_M, PRESS_TRAVEL_IN_SEC
	)
	press_step.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_travel_tween.parallel().tween_callback(_on_travel_peak).set_delay(PRESS_TRAVEL_IN_SEC)
	var return_step: PropertyTweener = _travel_tween.tween_property(
		_surface, "position:z", 0.0, PRESS_TRAVEL_OUT_SEC
	)
	return_step.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


func _on_travel_peak() -> void:
	if not is_inside_tree():
		return
	SpatialAudioScript.play_release(get_tree(), global_position)


func _process(delta: float) -> void:
	if _grace_timer > 0.0:
		_grace_timer = maxf(0.0, _grace_timer - delta)
	if not _menu_open:
		return
	_update_chrome_interaction()
	if _dragging:
		_update_drag()
	_update_opposite_index_poke()
	if _xr_manager != null and _xr_manager.has_method("sync_palm_menu_open_state"):
		_xr_manager.call("sync_palm_menu_open_state", 1, _menu_open)
	# Freeze position/orientation when opposite fingertip approaches so poking
	# never chases a wobbling dock.
	if not _pinned and _is_poke_hand_approaching(FREEZE_APPROACH_DIST_M):
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var to_cam := cam.global_position - global_position
		if not _pinned and _anchor_xf != Transform3D.IDENTITY:
			var cam_dir := to_cam.normalized() if to_cam.length_squared() > 0.001 else Vector3.BACK
			var raw_target := _anchor_xf.origin + Vector3.UP * ANCHOR_UP_OFFSET_M + cam_dir * ANCHOR_TO_CAM_OFFSET_M
			if not _has_deadband_target or raw_target.distance_to(_last_deadband_target) >= ANCHOR_DEADBAND_M:
				_last_deadband_target = raw_target
				_has_deadband_target = true
			global_position = global_position.lerp(_last_deadband_target, clampf(delta * 10.0, 0.0, 1.0))
		if to_cam.length_squared() > 0.001:
			var to_cam_n := to_cam.normalized()
			var yaw := atan2(to_cam_n.x, to_cam_n.z)
			var target_pitch := clampf(-asin(clampf(to_cam_n.y, -0.9, 0.9)) * 0.65, deg_to_rad(-45.0), deg_to_rad(15.0))
			rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 8.0, 0.0, 1.0))
			rotation.x = lerpf(rotation.x, target_pitch, clampf(delta * 8.0, 0.0, 1.0))


func set_menu_open(open: bool, anchor_xf: Transform3D = Transform3D.IDENTITY, force: bool = false) -> void:
	if anchor_xf != Transform3D.IDENTITY and not _pinned:
		_anchor_xf = anchor_xf
	if not open:
		if force:
			_pinned = false
			_grace_timer = 0.0
		elif _pinned or _grace_timer > 0.0:
			return
	var changed := _menu_open != open
	_menu_open = open
	if _xr_manager != null and _xr_manager.has_method("sync_palm_menu_open_state"):
		_xr_manager.call("sync_palm_menu_open_state", 1, _menu_open)
	if not open:
		_has_deadband_target = false
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if open else SubViewport.UPDATE_DISABLED
	if _collider != null:
		_collider.visible = open
		_collider.collision_layer = 2 if open else 0
		_collider.monitorable = open
	if not open:
		_reset_poke_state()
		_end_drag()
	_sync_chrome()
	_refresh_pin_button()
	if open:
		if anchor_xf != Transform3D.IDENTITY and not visible:
			global_position = anchor_xf.origin
		visible = true
		update_history_view(_undo_depth, _redo_depth, _recent_entries)
		if changed:
			VisionOSMotionScript.spring_to(self, "scale", Vector3.ONE, 0.22)
	else:
		if changed:
			var t: Tween = VisionOSMotionScript.spring_to(self, "scale", Vector3(0.82, 0.82, 0.82), 0.16)
			if t != null:
				t.finished.connect(func() -> void:
					if not _menu_open:
						visible = false
				)
			else:
				visible = false


func is_menu_open() -> bool:
	return _menu_open


func set_pinned(pinned: bool) -> void:
	_pinned = pinned
	if not pinned:
		_end_drag()
	_sync_chrome()
	_refresh_pin_button()
	pin_toggled.emit(_pinned)


func is_pinned() -> bool:
	return _pinned


## Legacy settings binding kept as a no-op stub: the dock now reflects action
## history instead of right-hand gauge pages.
func bind_settings_manager(_mgr: RefCounted) -> void:
	pass


## Legacy pagination / preset stubs kept so older callers never break.
func get_page_index() -> int:
	return 0


func get_page_count() -> int:
	return 1


func next_page() -> void:
	pass


func prev_page() -> void:
	pass


func cycle_preset() -> void:
	pass


func get_active_gauge_keys() -> Array[String]:
	return []


func request_sensor_lab() -> void:
	sensor_lab_requested.emit()


func get_sensor_lab_button() -> Button:
	return _sensor_btn


func get_glass_material() -> ShaderMaterial:
	return _glass_material


func _set_launch_button_active(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		_apply_button_tint(btn, UNDO_BG, UNDO_BORDER, Color(1, 1, 1, 1), true)
	else:
		_apply_button_tint(btn, TINT_BASE_BG, TINT_BASE_BORDER)


func set_launcher_open(open: bool) -> void:
	_launcher_open = open
	_set_launch_button_active(_menu_btn, open)


func set_spotlight_open(open: bool) -> void:
	_spotlight_open = open
	_set_launch_button_active(_spotlight_btn, open)


func set_sensor_lab_open(open: bool) -> void:
	_sensor_lab_open = open
	_set_launch_button_active(_sensor_btn, open)


func _on_menu_pressed() -> void:
	_bump_grace()
	_animate_press_travel()
	SpatialAudioScript.play_click(get_tree(), global_position)
	menu_requested.emit()


func _on_spotlight_pressed() -> void:
	_bump_grace()
	_animate_press_travel()
	SpatialAudioScript.play_click(get_tree(), global_position)
	spotlight_requested.emit()


func _on_sensor_lab_pressed() -> void:
	_bump_grace()
	_animate_press_travel()
	SpatialAudioScript.play_click(get_tree(), global_position)
	sensor_lab_requested.emit()

class_name HandGaugeMenu3D
extends Node3D
## Right-hand floating radial gauges bar inspired by visionOS dark frosted glass.
## Lifts automatically over the user's open right palm, or pins into mid-air where
## it can be dragged with its bottom GrabBar and closed with its CloseOrb.
## Syncs bidirectionally with the Live JSON.

signal gauge_setting_changed(key: String, new_value: Variant)
signal pin_toggled(pinned: bool)
signal preset_cycled(preset_name: String)
signal sensor_lab_requested()

const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")

const PANEL_SIZE := Vector2(0.38, 0.145)
const PIXEL_SIZE := Vector2i(760, 290)
const PAGE_SIZE := 4
const GRACE_HOLD_SEC := 0.35
const PRESET_ORDER: Array[String] = ["balanceado", "preciso", "rapido", "minimalista", "accesible"]
const GRAB_BAR_BG := Color(0.88, 0.93, 0.98, 0.68)

## Ergonomics: PANEL_SIZE.x / PIXEL_SIZE.x = 0.5 mm per pixel. Every interactive
## target is at least 44 px (22 mm) tall and gaps grow to >= 16 px (8 mm) so
## neighbouring controls never share a poke/ray target (>= 22 mm / >= 3 deg).
const TARGET_MIN_PX := 44
const SPACING_MIN_PX := 16
const DIAL_MIN_SIZE_PX := Vector2(148, 152)

## 7 mm button travel: recoil on press (80 ms) and return on release (100 ms).
const PRESS_TRAVEL_M := 0.007
const PRESS_TRAVEL_IN_SEC := 0.08
const PRESS_TRAVEL_OUT_SEC := 0.10

const SHORT_LABELS := {
	"pinch_sensitivity": "Pinza",
	"grip_sensitivity": "Agarre",
	"pointer_smoothing": "Suavizado",
	"pinch_lock_strength": "PinchLock",
	"pinch_drag_threshold_cm": "Arrastre",
	"direct_grab_radius_cm": "RadioGrab",
	"near_field_poke_cm": "ToqueProf",
	"hand_skeleton_opacity": "Esqueleto",
	"audio_volume": "Volumen",
	"haptic_strength": "Háptica",
	"mic_vad_threshold": "Mic VAD",
	"mic_silence_timeout_sec": "MicPausa",
	"palm_menu_hold_sec": "PalmHold",
	"panel_drag_yaw_follow_speed": "GiroVent",
	"panel_wall_snap_offset_cm": "SepPared",
	"hover_elevation_mm": "Hover mm",
	"focus_dim_alpha": "BrilloInact",
	"palm_menu_grace_sec": "Retención",
	"ray_visible": "Rayo Láser",
	"reticle_visible": "Retícula",
	"near_field_enabled": "ToqueDedos",
	"palm_menu_enabled": "MenúPalma",
	"bimanual_scale_enabled": "Escala 2M",
	"bimanual_rotate_enabled": "Rotar 2M",
	"panel_wall_snap": "SnapPared",
	"panel_auto_face_user": "AutoMirar",
	"passthrough_enabled": "Passthrough",
	"grab_bar_visible": "Barrita",
	"reduced_motion": "ReducAnim",
	"audio_muted": "Mute SFX",
}

var _surface: MeshInstance3D = null
var _viewport: SubViewport = null
var _collider: Area3D = null
var _bridge: Node3D = null
var _xr_manager: Node = null
var _settings_mgr: RefCounted = null

var _menu_open: bool = false
var _pinned: bool = false
var _anchor_xf: Transform3D = Transform3D.IDENTITY
var _grace_timer: float = 0.0
var _page_index: int = 0
var _toast_timer: float = 0.0
var _travel_tween: Tween = null

var _status_badge: Label = null
var _page_prev_btn: Button = null
var _page_label: Label = null
var _page_next_btn: Button = null
var _preset_btn: Button = null
var _sensors_btn: Button = null
var _pin_btn: Button = null
var _close_btn: Button = null

var _slots: Array[Dictionary] = []

# Pinned-menu bottom GrabBar + CloseOrb.
var _grab_bar_root: Node3D = null
var _grab_bar_mesh: MeshInstance3D = null
var _grab_bar_mat: StandardMaterial3D = null
var _grab_bar_area: Area3D = null
var _grab_bar_half_w: float = 0.10
var _grab_bar_hovered: bool = false
var _close_orb_mesh: MeshInstance3D = null
var _close_orb_mat: StandardMaterial3D = null
var _close_orb_area: Area3D = null
var _close_orb_hovered: bool = false
var _close_trigger_consumed: Array[bool] = [false, false]

# Drag state for a pinned menu grabbed by its GrabBar.
var _dragging: bool = false
var _drag_hand: int = -1
var _drag_use_pinch: bool = false
var _drag_direct: bool = false
var _drag_depth: float = 0.0
var _drag_offset: Vector3 = Vector3.ZERO


func _ready() -> void:
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	_build_menu_nodes()
	visible = false
	scale = Vector3(0.85, 0.85, 0.85)
	if _collider != null:
		_collider.visible = false
		_collider.collision_layer = 0
		_collider.monitorable = false
	_sync_grab_bar()
	if _settings_mgr == null and _xr_manager != null and _xr_manager.has_method("get_settings_manager"):
		var mgr_v: Variant = _xr_manager.call("get_settings_manager")
		if mgr_v is RefCounted:
			bind_settings_manager(mgr_v as RefCounted)
	_refresh_gauges()


func bind_settings_manager(mgr: RefCounted) -> void:
	if mgr == null:
		return
	_settings_mgr = mgr
	if mgr.has_signal("settings_changed") and not mgr.is_connected("settings_changed", _on_mgr_settings_changed):
		mgr.connect("settings_changed", _on_mgr_settings_changed)
	if mgr.has_signal("live_json_updated") and not mgr.is_connected("live_json_updated", _on_mgr_live_json_updated):
		mgr.connect("live_json_updated", _on_mgr_live_json_updated)
	_refresh_gauges()


func _ensure_mgr() -> SpatialSettingsManagerScript:
	if _settings_mgr != null and _settings_mgr is SpatialSettingsManagerScript:
		return _settings_mgr as SpatialSettingsManagerScript
	if _xr_manager == null and is_inside_tree():
		_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	if _xr_manager != null and _xr_manager.has_method("get_settings_manager"):
		var mv: Variant = _xr_manager.call("get_settings_manager")
		if mv is SpatialSettingsManagerScript:
			bind_settings_manager(mv as RefCounted)
			return _settings_mgr as SpatialSettingsManagerScript
	var fallback := SpatialSettingsManagerScript.new(true)
	bind_settings_manager(fallback)
	return fallback


func _build_menu_nodes() -> void:
	_surface = MeshInstance3D.new()
	_surface.name = "Surface"
	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE
	_surface.mesh = quad
	add_child(_surface)

	_viewport = SubViewport.new()
	_viewport.name = "MenuViewport"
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
	root_panel.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(Color(0.11, 0.12, 0.15), 0.84, 26))
	_viewport.add_child(root_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	root_panel.add_child(margin)

	var outer_col := VBoxContainer.new()
	outer_col.add_theme_constant_override("separation", 8)
	margin.add_child(outer_col)

	var btn_theme: Theme = _make_glass_button_theme()

	# Header Row
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", SPACING_MIN_PX)
	outer_col.add_child(header)

	_status_badge = Label.new()
	_status_badge.text = "Balanceado"
	_status_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_badge.clip_text = true
	_status_badge.add_theme_font_size_override("font_size", 15)
	_status_badge.add_theme_color_override("font_color", Color(0.94, 0.96, 0.99, 0.96))
	header.add_child(_status_badge)

	_page_prev_btn = Button.new()
	_page_prev_btn.text = "◀"
	_page_prev_btn.theme = btn_theme
	_page_prev_btn.custom_minimum_size = Vector2(TARGET_MIN_PX, TARGET_MIN_PX)
	_page_prev_btn.focus_mode = Control.FOCUS_NONE
	_page_prev_btn.pressed.connect(prev_page)
	header.add_child(_page_prev_btn)

	_page_label = Label.new()
	_page_label.text = "1/2"
	_page_label.custom_minimum_size = Vector2(42, TARGET_MIN_PX)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_page_label.add_theme_font_size_override("font_size", 14)
	header.add_child(_page_label)

	_page_next_btn = Button.new()
	_page_next_btn.text = "▶"
	_page_next_btn.theme = btn_theme
	_page_next_btn.custom_minimum_size = Vector2(TARGET_MIN_PX, TARGET_MIN_PX)
	_page_next_btn.focus_mode = Control.FOCUS_NONE
	_page_next_btn.pressed.connect(next_page)
	header.add_child(_page_next_btn)

	_preset_btn = Button.new()
	_preset_btn.text = "Preset"
	_preset_btn.theme = btn_theme
	_preset_btn.custom_minimum_size = Vector2(104, TARGET_MIN_PX)
	_preset_btn.add_theme_font_size_override("font_size", 14)
	_preset_btn.focus_mode = Control.FOCUS_NONE
	_preset_btn.pressed.connect(cycle_preset)
	header.add_child(_preset_btn)

	# Opens the Sensor Lab.
	_sensors_btn = Button.new()
	_sensors_btn.name = "SensorLabButton"
	_sensors_btn.text = "Sensores"
	_sensors_btn.theme = btn_theme
	_sensors_btn.custom_minimum_size = Vector2(112, TARGET_MIN_PX)
	_sensors_btn.add_theme_font_size_override("font_size", 14)
	_sensors_btn.focus_mode = Control.FOCUS_NONE
	_sensors_btn.pressed.connect(_on_sensors_pressed)
	header.add_child(_sensors_btn)

	_pin_btn = Button.new()
	_pin_btn.text = "Pin"
	_pin_btn.theme = btn_theme
	_pin_btn.custom_minimum_size = Vector2(TARGET_MIN_PX, TARGET_MIN_PX)
	_pin_btn.focus_mode = Control.FOCUS_NONE
	_pin_btn.pressed.connect(func() -> void:
		_bump_grace()
		_animate_press_travel()
		SpatialAudioScript.play_click(get_tree(), global_position)
		set_pinned(not _pinned)
	)
	header.add_child(_pin_btn)

	_close_btn = Button.new()
	_close_btn.text = "×"
	_close_btn.theme = btn_theme
	_close_btn.custom_minimum_size = Vector2(TARGET_MIN_PX, TARGET_MIN_PX)
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.pressed.connect(func() -> void:
		SpatialAudioScript.play_click(get_tree(), global_position)
		_animate_press_travel()
		set_pinned(false)
		set_menu_open(false, Transform3D.IDENTITY, true)
	)
	header.add_child(_close_btn)

	# 4-Gauge Card Row
	var cards_row := HBoxContainer.new()
	cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards_row.add_theme_constant_override("separation", SPACING_MIN_PX)
	outer_col.add_child(cards_row)

	for slot_idx in range(PAGE_SIZE):
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(Color(0.15, 0.16, 0.19), 0.72, 16))
		cards_row.add_child(card)

		var c_margin := MarginContainer.new()
		c_margin.add_theme_constant_override("margin_left", 6)
		c_margin.add_theme_constant_override("margin_right", 6)
		c_margin.add_theme_constant_override("margin_top", 4)
		c_margin.add_theme_constant_override("margin_bottom", 6)
		card.add_child(c_margin)

		var c_box := VBoxContainer.new()
		c_box.add_theme_constant_override("separation", 4)
		c_margin.add_child(c_box)

		var dial := Control.new()
		dial.custom_minimum_size = DIAL_MIN_SIZE_PX
		dial.size_flags_vertical = Control.SIZE_EXPAND_FILL
		dial.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dial.mouse_filter = Control.MOUSE_FILTER_STOP
		dial.draw.connect(_on_dial_draw.bind(slot_idx))
		dial.gui_input.connect(_on_dial_gui_input.bind(slot_idx))
		c_box.add_child(dial)

		var val_lbl := Label.new()
		val_lbl.anchor_left = 0.0
		val_lbl.anchor_right = 1.0
		val_lbl.anchor_top = 0.42
		val_lbl.anchor_bottom = 0.72
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		val_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		val_lbl.add_theme_font_size_override("font_size", 19)
		val_lbl.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99, 1.0))
		dial.add_child(val_lbl)

		var title_lbl := Label.new()
		title_lbl.anchor_left = 0.0
		title_lbl.anchor_right = 1.0
		title_lbl.anchor_top = 0.72
		title_lbl.anchor_bottom = 0.98
		title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title_lbl.clip_text = true
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_lbl.add_theme_font_size_override("font_size", 13)
		title_lbl.add_theme_color_override("font_color", Color(0.80, 0.84, 0.90, 0.92))
		dial.add_child(title_lbl)

		var btn_row := HBoxContainer.new()
		btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_row.add_theme_constant_override("separation", SPACING_MIN_PX)
		c_box.add_child(btn_row)

		var dec_btn := Button.new()
		dec_btn.text = "－"
		dec_btn.theme = btn_theme
		dec_btn.custom_minimum_size = Vector2(70, TARGET_MIN_PX)
		dec_btn.add_theme_font_size_override("font_size", 20)
		dec_btn.focus_mode = Control.FOCUS_NONE
		dec_btn.pressed.connect(_on_slot_step.bind(slot_idx, -1))
		btn_row.add_child(dec_btn)

		var inc_btn := Button.new()
		inc_btn.text = "＋"
		inc_btn.theme = btn_theme
		inc_btn.custom_minimum_size = Vector2(70, TARGET_MIN_PX)
		inc_btn.add_theme_font_size_override("font_size", 20)
		inc_btn.focus_mode = Control.FOCUS_NONE
		inc_btn.pressed.connect(_on_slot_step.bind(slot_idx, 1))
		btn_row.add_child(inc_btn)

		var toggle_btn := Button.new()
		toggle_btn.text = "ON"
		toggle_btn.theme = btn_theme
		toggle_btn.custom_minimum_size = Vector2(142, TARGET_MIN_PX)
		toggle_btn.add_theme_font_size_override("font_size", 16)
		toggle_btn.focus_mode = Control.FOCUS_NONE
		toggle_btn.visible = false
		toggle_btn.pressed.connect(_on_slot_toggle.bind(slot_idx))
		btn_row.add_child(toggle_btn)

		_slots.append({
			"card": card,
			"dial": dial,
			"val_label": val_lbl,
			"title_label": title_lbl,
			"dec_btn": dec_btn,
			"inc_btn": inc_btn,
			"toggle_btn": toggle_btn,
			"key": "",
			"norm": 0.5,
			"default_norm": 0.5,
			"accent": Color(0.86, 0.92, 1.0, 1.0),
			"scrubbing": false,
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

	_setup_grab_bar()


func _make_glass_button_theme() -> Theme:
	var theme := Theme.new()
	var margin := Vector4(10.0, 8.0, 10.0, 8.0)
	var normal := _glass_button_style(Color(1.0, 1.0, 1.0, 0.08), Color(1.0, 1.0, 1.0, 0.20), 14, margin)
	var hover := _glass_button_style(Color(1.0, 1.0, 1.0, 0.16), Color(1.0, 1.0, 1.0, 0.38), 14, margin)
	var pressed := _glass_button_style(Color(1.0, 1.0, 1.0, 0.24), Color(1.0, 1.0, 1.0, 0.55), 14, margin)
	var disabled := _glass_button_style(Color(1.0, 1.0, 1.0, 0.03), Color(1.0, 1.0, 1.0, 0.10), 14, margin)
	var focus := StyleBoxFlat.new()
	focus.set_bg_color(Color(0, 0, 0, 0))
	focus.set_draw_center(false)
	focus.set_border_width_all(2)
	focus.set_border_color(Color(1.0, 1.0, 1.0, 0.55))
	focus.set_corner_radius_all(14)
	focus.set_expand_margin_all(2.0)
	focus.set_anti_aliased(true)
	theme.set_stylebox("normal", "Button", normal)
	theme.set_stylebox("hover", "Button", hover)
	theme.set_stylebox("pressed", "Button", pressed)
	theme.set_stylebox("hover_pressed", "Button", pressed)
	theme.set_stylebox("disabled", "Button", disabled)
	theme.set_stylebox("focus", "Button", focus)
	theme.set_stylebox("normal_mirrored", "Button", normal)
	theme.set_stylebox("hover_mirrored", "Button", hover)
	theme.set_stylebox("pressed_mirrored", "Button", pressed)
	theme.set_stylebox("hover_pressed_mirrored", "Button", pressed)
	theme.set_stylebox("disabled_mirrored", "Button", disabled)
	theme.set_stylebox("focus_mirrored", "Button", focus)
	var white := Color(0.96, 0.97, 0.99, 1.0)
	theme.set_color("font_color", "Button", white)
	theme.set_color("font_hover_color", "Button", white)
	theme.set_color("font_pressed_color", "Button", white)
	theme.set_color("font_hover_pressed_color", "Button", white)
	theme.set_color("font_focus_color", "Button", white)
	theme.set_color("font_disabled_color", "Button", Color(0.68, 0.72, 0.78, 1.0))
	theme.set_color("font_outline_color", "Button", Color(0, 0, 0, 0))
	theme.set_constant("outline_size", "Button", 0)
	return theme


func _glass_button_style(bg: Color, border: Color, radius: int, margin: Vector4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin.x
	sb.content_margin_top = margin.y
	sb.content_margin_right = margin.z
	sb.content_margin_bottom = margin.w
	sb.set_anti_aliased(true)
	sb.set_corner_detail(4)
	return sb


func _setup_grab_bar() -> void:
	if _grab_bar_root != null:
		return
	var bar_w: float = clampf(PANEL_SIZE.x * 0.34, 0.12, 0.22)
	_grab_bar_half_w = clampf(PANEL_SIZE.x * 0.24, 0.085, 0.16)

	_grab_bar_root = Node3D.new()
	_grab_bar_root.name = "GrabBar"
	_grab_bar_root.position = Vector3(0.0, -PANEL_SIZE.y * 0.5 - 0.044, 0.016)
	_grab_bar_root.visible = false
	add_child(_grab_bar_root)

	_grab_bar_mesh = MeshInstance3D.new()
	_grab_bar_mesh.name = "GrabBarPill"
	var pill := CapsuleMesh.new()
	pill.radius = 0.0075
	pill.height = bar_w
	pill.radial_segments = 12
	pill.rings = 4
	_grab_bar_mesh.mesh = pill
	_grab_bar_mesh.rotation = Vector3(0.0, 0.0, PI * 0.5)
	_grab_bar_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_grab_bar_mat = StandardMaterial3D.new()
	_grab_bar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_grab_bar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grab_bar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_grab_bar_mat.albedo_color = GRAB_BAR_BG
	_grab_bar_mesh.material_override = _grab_bar_mat
	_grab_bar_root.add_child(_grab_bar_mesh)

	_grab_bar_area = Area3D.new()
	_grab_bar_area.name = "GrabBarCollider"
	_grab_bar_area.collision_layer = 0
	_grab_bar_area.collision_mask = 0
	_grab_bar_area.monitorable = false
	var bar_shape := CollisionShape3D.new()
	var bar_box := BoxShape3D.new()
	bar_box.size = Vector3(clampf(PANEL_SIZE.x * 0.48, 0.17, 0.24), 0.072, 0.048)
	bar_shape.shape = bar_box
	_grab_bar_area.add_child(bar_shape)
	_grab_bar_root.add_child(_grab_bar_area)

	_close_orb_mesh = MeshInstance3D.new()
	_close_orb_mesh.name = "CloseOrb"
	var orb_sp := SphereMesh.new()
	orb_sp.radius = 0.014
	orb_sp.height = 0.028
	orb_sp.radial_segments = 16
	orb_sp.rings = 8
	_close_orb_mesh.mesh = orb_sp
	_close_orb_mesh.position = Vector3(-bar_w * 0.5 - 0.038, 0.0, 0.0)
	_close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)
	_close_orb_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_close_orb_mat = StandardMaterial3D.new()
	_close_orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_close_orb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_close_orb_mat.albedo_color = Color(0.92, 0.32, 0.35, 0.72)
	_close_orb_mesh.material_override = _close_orb_mat
	_grab_bar_root.add_child(_close_orb_mesh)

	var x_lbl := Label3D.new()
	x_lbl.name = "CloseGlyph"
	x_lbl.text = "x"
	x_lbl.font_size = 28
	x_lbl.pixel_size = 0.0005
	x_lbl.position = Vector3(-bar_w * 0.5 - 0.038, 0.0, 0.008)
	x_lbl.modulate = Color(0.96, 0.98, 1.0, 0.94)
	x_lbl.outline_size = 0
	x_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grab_bar_root.add_child(x_lbl)

	_close_orb_area = Area3D.new()
	_close_orb_area.name = "CloseOrbCollider"
	_close_orb_area.collision_layer = 0
	_close_orb_area.collision_mask = 0
	_close_orb_area.monitorable = false
	var orb_shape := CollisionShape3D.new()
	var orb_box := BoxShape3D.new()
	orb_box.size = Vector3(0.055, 0.055, 0.04)
	orb_shape.shape = orb_box
	_close_orb_area.add_child(orb_shape)
	_close_orb_area.position = Vector3(-bar_w * 0.5 - 0.038, 0.0, 0.0)
	_grab_bar_root.add_child(_close_orb_area)


func _sync_grab_bar() -> void:
	var active: bool = _menu_open and _pinned
	if _grab_bar_root != null:
		_grab_bar_root.visible = active
	if _grab_bar_area != null:
		_grab_bar_area.collision_layer = 2 if active else 0
		_grab_bar_area.monitorable = active
	if _close_orb_area != null:
		_close_orb_area.collision_layer = 2 if active else 0
		_close_orb_area.monitorable = active
	if not active:
		_end_drag()


func _update_grab_bar_and_close() -> void:
	if _grab_bar_root == null or _xr_manager == null:
		return
	var active: bool = _menu_open and _pinned
	if not active:
		_end_drag()
		return
	var hovered_bar := false
	var hovered_close := false
	for hand: int in [0, 1]:
		if not hovered_bar and not _hit_on_grab_bar(hand).is_empty():
			hovered_bar = true
		if _hit_on_close_orb(hand):
			hovered_close = true
			if bool(_xr_manager.call("is_trigger_just_pressed", hand)):
				if not _close_trigger_consumed[hand]:
					_close_trigger_consumed[hand] = true
					_end_drag()
					set_pinned(false)
					set_menu_open(false, Transform3D.IDENTITY, true)
					return
			elif not bool(_xr_manager.call("is_trigger_pressed", hand)):
				_close_trigger_consumed[hand] = false
		else:
			if not bool(_xr_manager.call("is_trigger_pressed", hand)):
				_close_trigger_consumed[hand] = false

	_grab_bar_hovered = hovered_bar
	_close_orb_hovered = hovered_close

	if not _dragging:
		for hand: int in [0, 1]:
			var can_grip: bool = bool(_xr_manager.call("can_claim_grip_press", hand, self))
			var can_pinch: bool = bool(_xr_manager.call("can_claim_pinch_press", hand, self))
			if not can_grip and not can_pinch:
				continue
			var hit: Dictionary = _hit_on_grab_bar(hand)
			if hit.is_empty():
				continue
			if can_grip and bool(_xr_manager.call("claim_grip", hand, self)):
				_start_drag(hand, hit, false)
				break
			if can_pinch and bool(hit.get("direct", false)) and bool(_xr_manager.call("claim_pinch", hand, self)):
				_start_drag(hand, hit, true)
				break

	if _grab_bar_mat != null and _grab_bar_mesh != null:
		if _dragging:
			_grab_bar_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.96)
			_grab_bar_mesh.scale = Vector3(1.10, 1.15, 1.15)
		elif _grab_bar_hovered:
			_grab_bar_mat.albedo_color = Color(0.96, 0.98, 1.0, 0.92)
			_grab_bar_mesh.scale = Vector3(1.08, 1.12, 1.12)
		else:
			_grab_bar_mat.albedo_color = GRAB_BAR_BG
			_grab_bar_mesh.scale = Vector3.ONE

	if _close_orb_mat != null and _close_orb_mesh != null:
		if _close_orb_hovered:
			_close_orb_mat.albedo_color = Color(1.0, 0.36, 0.38, 0.98)
			_close_orb_mesh.scale = Vector3(1.18, 1.18, 0.42)
		else:
			_close_orb_mat.albedo_color = Color(0.92, 0.32, 0.35, 0.72)
			_close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)


func _hit_on_grab_bar(hand: int) -> Dictionary:
	if _grab_bar_root == null or _xr_manager == null:
		return {}
	if not (_menu_open and _pinned):
		return {}
	if _xr_manager.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			var local_tip: Vector3 = _grab_bar_root.to_local(tip_pos)
			if absf(local_tip.x) <= _grab_bar_half_w and absf(local_tip.y) <= 0.048 and absf(local_tip.z) <= 0.065:
				return {"position": tip_pos, "direct": true}
	if _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var g_pos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			var local_g: Vector3 = _grab_bar_root.to_local(g_pos)
			if absf(local_g.x) <= _grab_bar_half_w and absf(local_g.y) <= 0.055 and absf(local_g.z) <= 0.075:
				return {"position": g_pos, "direct": true}
	if _grab_bar_area != null and get_world_3d() != null:
		var origin_var: Variant = _xr_manager.call("get_aim_origin", hand)
		var dir_var: Variant = _xr_manager.call("get_aim_direction", hand)
		if origin_var is Vector3 and dir_var is Vector3:
			var origin: Vector3 = origin_var
			var dir: Vector3 = dir_var
			if dir.length_squared() > 0.0001:
				var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
				q.collide_with_areas = true
				q.collide_with_bodies = false
				var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
				if not hit.is_empty() and hit.get("collider") == _grab_bar_area:
					return {"position": hit["position"] as Vector3, "direct": false}
	return {}


func _hit_on_close_orb(hand: int) -> bool:
	if _close_orb_mesh == null or _xr_manager == null:
		return false
	if not (_menu_open and _pinned):
		return false
	if _xr_manager.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			if tip_pos.distance_to(_close_orb_mesh.global_position) <= 0.038:
				return true
	if _close_orb_area != null and get_world_3d() != null:
		var origin_var: Variant = _xr_manager.call("get_aim_origin", hand)
		var dir_var: Variant = _xr_manager.call("get_aim_direction", hand)
		if origin_var is Vector3 and dir_var is Vector3:
			var origin: Vector3 = origin_var
			var dir: Vector3 = dir_var
			if dir.length_squared() > 0.0001:
				var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
				q.collide_with_areas = true
				q.collide_with_bodies = false
				var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
				if not hit.is_empty() and hit.get("collider") == _close_orb_area:
					return true
	return false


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
			var origin: Vector3 = origin_var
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
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				point = gp
				have_point = true
	if not have_point:
		var origin_var: Variant = _xr_manager.call("get_aim_origin", _drag_hand)
		var dir_var: Variant = _xr_manager.call("get_aim_direction", _drag_hand)
		if origin_var is Vector3 and dir_var is Vector3:
			var origin: Vector3 = origin_var
			var dir: Vector3 = dir_var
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
	SpatialAudioScript.play_release(get_tree(), global_position)


func _on_mgr_settings_changed(_keys: PackedStringArray, _snap: Dictionary) -> void:
	_refresh_gauges()


func _on_mgr_live_json_updated(_keys: PackedStringArray, _doc: Dictionary, actor: String) -> void:
	if actor == "model" or actor == "voice_model" or actor == "live_json_file":
		_toast_timer = 3.5
	_refresh_gauges(actor)


func _on_dial_draw(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= _slots.size():
		return
	var slot: Dictionary = _slots[slot_idx]
	var dial := slot["dial"] as Control
	if dial == null:
		return
	var sz: Vector2 = dial.size
	if sz.x < 16.0 or sz.y < 16.0:
		return

	var center := Vector2(sz.x * 0.5, sz.y * 0.54)
	var radius: float = minf(sz.x, sz.y) * 0.42
	var start_a: float = deg_to_rad(145.0)
	var end_a: float = deg_to_rad(395.0)
	var norm_t: float = clampf(float(slot.get("norm", 0.5)), 0.0, 1.0)
	var def_t: float = clampf(float(slot.get("default_norm", 0.5)), 0.0, 1.0)
	var cur_a: float = lerpf(start_a, end_a, norm_t)
	var def_a: float = lerpf(start_a, end_a, def_t)
	var accent: Color = slot.get("accent", Color(0.86, 0.92, 1.0, 1.0)) as Color

	# Outer dark track
	dial.draw_arc(center, radius, start_a, end_a, 32, Color(0.22, 0.24, 0.28, 0.85), 9.0, true)
	# Default reference tick
	var p_in := center + Vector2(cos(def_a), sin(def_a)) * (radius - 7.0)
	var p_out := center + Vector2(cos(def_a), sin(def_a)) * (radius + 7.0)
	dial.draw_line(p_in, p_out, Color(0.95, 0.96, 0.98, 0.40), 2.0, true)
	# Active value arc
	if norm_t > 0.01:
		dial.draw_arc(center, radius, start_a, cur_a, 32, accent, 10.0, true)
	# Indicator dot at arc tip
	var tip_pt := center + Vector2(cos(cur_a), sin(cur_a)) * radius
	dial.draw_circle(tip_pt, 6.5 if bool(slot.get("scrubbing", false)) else 5.0, Color(0.98, 0.99, 1.0, 1.0))
	# Inner subtle ring
	dial.draw_arc(center, radius - 14.0, 0.0, TAU, 28, Color(0.85, 0.88, 0.94, 0.16), 1.5, true)


func _on_dial_gui_input(event: InputEvent, slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= _slots.size():
		return
	var slot: Dictionary = _slots[slot_idx]
	var key: String = str(slot.get("key", ""))
	if key.is_empty():
		return
	var mgr: SpatialSettingsManagerScript = _ensure_mgr()
	var spec: Dictionary = SpatialSettingsManagerScript.get_spec(key)
	var s_type: String = str(spec.get("type", "float"))

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_bump_grace()
				if s_type == "bool" or s_type == "enum":
					_on_slot_toggle(slot_idx)
					return
				_animate_press_travel()
				slot["scrubbing"] = true
				_apply_dial_scrub(slot_idx, mb.position, false)
			elif bool(slot.get("scrubbing", false)):
				slot["scrubbing"] = false
				_apply_dial_scrub(slot_idx, mb.position, true)
				SpatialAudioScript.play_click(get_tree(), global_position)
	elif event is InputEventMouseMotion and bool(slot.get("scrubbing", false)):
		var mm := event as InputEventMouseMotion
		_bump_grace()
		_apply_dial_scrub(slot_idx, mm.position, false)


func _apply_dial_scrub(slot_idx: int, local_pos: Vector2, persist: bool) -> void:
	var slot: Dictionary = _slots[slot_idx]
	var dial := slot["dial"] as Control
	var key: String = str(slot.get("key", ""))
	if dial == null or key.is_empty():
		return
	var spec: Dictionary = SpatialSettingsManagerScript.get_spec(key)
	if str(spec.get("type", "float")) != "float":
		return
	var span: float = maxf(dial.size.x - 24.0, 1.0)
	var t: float = clampf((local_pos.x - 12.0) / span, 0.0, 1.0)
	var min_v: float = float(spec.get("min", 0.0))
	var max_v: float = float(spec.get("max", 1.0))
	var raw_val: float = lerpf(min_v, max_v, t)
	var mgr: SpatialSettingsManagerScript = _ensure_mgr()
	var res: Dictionary = mgr.set_setting(key, raw_val, persist, "right_hand_gauge")
	gauge_setting_changed.emit(key, res.get("value", raw_val))


func _on_slot_step(slot_idx: int, dir: int) -> void:
	if slot_idx < 0 or slot_idx >= _slots.size():
		return
	var slot: Dictionary = _slots[slot_idx]
	var key: String = str(slot.get("key", ""))
	if key.is_empty():
		return
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	var mgr: SpatialSettingsManagerScript = _ensure_mgr()
	var res: Dictionary = mgr.step_setting(key, dir, 1, true, "right_hand_gauge")
	gauge_setting_changed.emit(key, res.get("value", 0.0))


func _on_slot_toggle(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= _slots.size():
		return
	var slot: Dictionary = _slots[slot_idx]
	var key: String = str(slot.get("key", ""))
	if key.is_empty():
		return
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	var mgr: SpatialSettingsManagerScript = _ensure_mgr()
	var spec: Dictionary = SpatialSettingsManagerScript.get_spec(key)
	var s_type: String = str(spec.get("type", "bool"))
	if s_type == "bool":
		var res: Dictionary = mgr.set_setting(key, not mgr.get_bool(key), true, "right_hand_gauge")
		gauge_setting_changed.emit(key, res.get("value", false))
	else:
		var res_e: Dictionary = mgr.step_setting(key, 1, 1, true, "right_hand_gauge")
		gauge_setting_changed.emit(key, res_e.get("value", ""))


## 7 mm recoil of the menu surface on press (80 ms) plus the matching return
## (100 ms). Travel is pure local -Z, so the dial/button UV mapping is unchanged.
## If the shared viewport bridge already pushed the quad in, only the spring
## back runs so the two animations never fight each other.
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


func _refresh_gauges(actor: String = "") -> void:
	if _slots.is_empty():
		return
	var mgr: SpatialSettingsManagerScript = _ensure_mgr()
	var gauges: Array[String] = mgr.get_right_hand_gauges()
	var total_pages: int = maxi(1, int(ceil(float(gauges.size()) / float(PAGE_SIZE))))
	_page_index = clampi(_page_index, 0, total_pages - 1)

	if _page_label != null:
		_page_label.text = "%d/%d" % [_page_index + 1, total_pages]
	if _preset_btn != null:
		_preset_btn.text = "%s" % mgr.get_profile_name().capitalize()
	if _pin_btn != null:
		_pin_btn.text = "Fijo" if _pinned else "Pin"
		_pin_btn.modulate = Color(1.0, 1.0, 1.0, 1.0) if _pinned else Color(0.80, 0.83, 0.88, 1.0)
	if _status_badge != null:
		var resolved_actor: String = actor if not actor.is_empty() else mgr.get_last_actor()
		if _toast_timer > 0.0 and (resolved_actor == "model" or resolved_actor == "voice_model"):
			var note: String = mgr.get_last_model_note()
			_status_badge.text = "%s" % (note if not note.is_empty() else "Actualizado")
			_status_badge.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
		elif _toast_timer > 0.0 and resolved_actor == "live_json_file":
			_status_badge.text = "Actualizado"
			_status_badge.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
		else:
			_status_badge.text = "%s" % mgr.get_profile_name().capitalize()
			_status_badge.add_theme_color_override("font_color", Color(0.94, 0.96, 0.99, 0.96))

	var start_idx: int = _page_index * PAGE_SIZE
	for i in range(PAGE_SIZE):
		var slot: Dictionary = _slots[i]
		var card := slot["card"] as Control
		var dial := slot["dial"] as Control
		var val_lbl := slot["val_label"] as Label
		var title_lbl := slot["title_label"] as Label
		var dec_btn := slot["dec_btn"] as Button
		var inc_btn := slot["inc_btn"] as Button
		var toggle_btn := slot["toggle_btn"] as Button

		var g_idx: int = start_idx + i
		if g_idx >= gauges.size():
			slot["key"] = ""
			if card != null:
				card.visible = false
			continue

		var key: String = gauges[g_idx]
		var spec: Dictionary = SpatialSettingsManagerScript.get_spec(key)
		var s_type: String = str(spec.get("type", "float"))
		# Non-scalar settings ("string" / "array") cannot be scrubbed by a dial;
		# hide their card but keep alphabetical page order intact.
		if s_type == "string" or s_type == "array":
			slot["key"] = ""
			if card != null:
				card.visible = false
			continue

		if card != null:
			card.visible = true
		slot["key"] = key
		var cat: String = str(spec.get("category", "XR"))
		slot["accent"] = _accent_for_category(cat)

		if title_lbl != null:
			title_lbl.text = str(SHORT_LABELS.get(key, mgr.get_label(key).substr(0, 11)))
		if val_lbl != null:
			val_lbl.text = "ON" if (s_type == "bool" and mgr.get_bool(key)) else ("OFF" if s_type == "bool" else mgr.format_value(key))

		if s_type == "bool":
			var b_on: bool = mgr.get_bool(key)
			slot["norm"] = 1.0 if b_on else 0.0
			slot["default_norm"] = 1.0 if bool(spec.get("default", false)) else 0.0
			if not b_on:
				slot["accent"] = Color(0.45, 0.48, 0.54, 0.70)
			if dec_btn != null: dec_btn.visible = false
			if inc_btn != null: inc_btn.visible = false
			if toggle_btn != null:
				toggle_btn.visible = true
				toggle_btn.text = "ON" if b_on else "OFF"
		elif s_type == "enum":
			var vals: Array = spec.get("values", [])
			var e_idx: int = maxi(0, vals.find(mgr.get_string(key)))
			slot["norm"] = float(e_idx + 1) / float(maxi(vals.size(), 1))
			slot["default_norm"] = 0.33
			if dec_btn != null: dec_btn.visible = false
			if inc_btn != null: inc_btn.visible = false
			if toggle_btn != null:
				toggle_btn.visible = true
				toggle_btn.text = mgr.format_value(key)
		else:
			var min_v: float = float(spec.get("min", 0.0))
			var max_v: float = float(spec.get("max", 1.0))
			var def_v: float = float(spec.get("default", min_v))
			var cur_v: float = mgr.get_float(key)
			var denom: float = maxf(max_v - min_v, 0.0001)
			slot["norm"] = clampf((cur_v - min_v) / denom, 0.0, 1.0)
			slot["default_norm"] = clampf((def_v - min_v) / denom, 0.0, 1.0)
			if dec_btn != null: dec_btn.visible = true
			if inc_btn != null: inc_btn.visible = true
			if toggle_btn != null: toggle_btn.visible = false

		if dial != null:
			dial.queue_redraw()


static func _accent_for_category(cat: String) -> Color:
	match cat:
		"Manos":
			return Color(0.86, 0.93, 1.0, 1.0)
		"Puntero":
			return Color(0.80, 0.90, 0.98, 1.0)
		"Visual", "Ventanas":
			return Color(0.90, 0.90, 0.96, 1.0)
		"Audio":
			return Color(0.88, 0.93, 0.98, 1.0)
		"Reglas XR":
			return Color(0.82, 0.89, 0.97, 1.0)
	return Color(0.86, 0.92, 1.0, 1.0)


func next_page() -> void:
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	var total: int = maxi(1, int(ceil(float(_ensure_mgr().get_right_hand_gauges().size()) / float(PAGE_SIZE))))
	_page_index = (_page_index + 1) % total
	_refresh_gauges()


func prev_page() -> void:
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	var total: int = maxi(1, int(ceil(float(_ensure_mgr().get_right_hand_gauges().size()) / float(PAGE_SIZE))))
	_page_index = (_page_index - 1 + total) % total
	_refresh_gauges()


func _on_sensors_pressed() -> void:
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	sensor_lab_requested.emit()


## Public helper so tests/tools can trigger the same intent as tapping the
## "Sensores" button without synthesizing pointer events.
func request_sensor_lab() -> void:
	_on_sensors_pressed()


func get_sensor_lab_button() -> Button:
	return _sensors_btn


func cycle_preset() -> void:
	_bump_grace()
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	var mgr: SpatialSettingsManagerScript = _ensure_mgr()
	var idx: int = PRESET_ORDER.find(mgr.get_profile_name())
	var next_p: String = PRESET_ORDER[(idx + 1) % PRESET_ORDER.size()]
	mgr.apply_preset(next_p, true, "right_hand_gauge")
	preset_cycled.emit(next_p)


func set_pinned(pinned: bool) -> void:
	_pinned = pinned
	if not pinned:
		_end_drag()
	_sync_grab_bar()
	_refresh_gauges()
	pin_toggled.emit(pinned)


func is_pinned() -> bool:
	return _pinned


func get_active_gauge_keys() -> Array[String]:
	var out: Array[String] = []
	for s in _slots:
		var k: String = str(s.get("key", ""))
		if not k.is_empty():
			out.append(k)
	return out


func _bump_grace() -> void:
	var base_grace: float = GRACE_HOLD_SEC
	if _xr_manager != null and _xr_manager.has_method("get_palm_menu_grace_sec"):
		base_grace = float(_xr_manager.call("get_palm_menu_grace_sec"))
	_grace_timer = maxf(base_grace, 0.25)


func _process(delta: float) -> void:
	if _grace_timer > 0.0:
		_grace_timer = maxf(0.0, _grace_timer - delta)
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0:
			_refresh_gauges()
	if not _menu_open:
		return
	_update_grab_bar_and_close()
	if _dragging:
		_update_drag()
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		if not _pinned and _anchor_xf != Transform3D.IDENTITY:
			global_position = global_position.lerp(_anchor_xf.origin, clampf(delta * 12.0, 0.0, 1.0))
		var to_cam := cam.global_position - global_position
		if to_cam.length_squared() > 0.001:
			var flat := Vector3(to_cam.x, to_cam.y * 0.35, to_cam.z).normalized()
			var yaw := atan2(flat.x, flat.z)
			rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 8.0, 0.0, 1.0))
			rotation.x = lerpf(rotation.x, -0.16, clampf(delta * 8.0, 0.0, 1.0))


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
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if open else SubViewport.UPDATE_DISABLED
	if _collider != null:
		_collider.visible = open
		_collider.collision_layer = 2 if open else 0
		_collider.monitorable = open
	if not open:
		_end_drag()
	_sync_grab_bar()
	if open:
		if anchor_xf != Transform3D.IDENTITY and not visible:
			global_position = anchor_xf.origin
		visible = true
		_refresh_gauges()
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

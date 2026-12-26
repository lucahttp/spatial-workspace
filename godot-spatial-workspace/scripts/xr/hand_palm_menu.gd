class_name HandPalmMenu3D
extends Node3D
## VisionOS-inspired frosted-glass quick-action bar floating above the user's
## open left palm.
##
## Tapping works two ways:
##   * Direct near-field: the opposite (right) index fingertip pokes a pill
##     across the surface plane (1.8 cm enter / 3.2 cm exit hysteresis).
##   * Armed ray-pinch through the shared viewport bridge.
## Only this hand menu owns a local poke detector; world panels stay on the
## armed-pointer-only interaction model.

signal action_selected(action_id: String)

const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")

const PANEL_SIZE := Vector2(0.27, 0.135)
const PIXEL_SIZE := Vector2i(540, 270)
const GRACE_HOLD_SEC := 0.35
const ANCHOR_UP_OFFSET_M := 0.115
const ANCHOR_TO_CAM_OFFSET_M := 0.020
const ANCHOR_DEADBAND_M := 0.015
const FREEZE_APPROACH_DIST_M := 0.14
const HOVER_HOLD_DIST_M := 0.18

## Compact Aeri quick-dock: 4x2 default (~124 x 119 px tiles) with 3 columns
## for compact/custom lists (<= 6 items), keeping 18 px labels unclipped.
const BUTTON_GAP_PX := 8
const BUTTON_FONT_PX: int = VisionOSThemeScript.BODY_FONT_MID_PX

## 7 mm button travel: recoil on press (80 ms) and return on release (100 ms).
const PRESS_TRAVEL_M := 0.007
const PRESS_TRAVEL_IN_SEC := 0.08
const PRESS_TRAVEL_OUT_SEC := 0.10

## Dedicated near-field opposite-index tap detector (hand menu only).
const POKE_ENTER_M := 0.018
const POKE_EXIT_M := 0.032
const POKE_COOLDOWN_MS := 220
const OPPOSITE_HAND := 1

const DEFAULT_ACTIONS: Array[String] = ["sensor_lab", "mic_mute", "agent_studio", "toggle_mr", "desktop", "recenter", "spawn_note", "spotlight"]
const ACTION_LABELS := {
	"menu": "Menú",
	"spotlight": "Spotlight",
	"mic_mute": "Micrófono",
	"agent_studio": "Agente IA",
	"desktop": "Escritorio",
	"recenter": "Recentrar",
	"spawn_note": "Nueva nota",
	"toggle_mr": "MR/VR",
	"sensor_lab": "Sensor Lab",
	"sensors": "Sensor Lab",
	# Legacy action ids kept for existing configurations.
	"voice": "Voz",
	"reset_layout": "Restablecer",
	"settings": "Ajustes",
}

const TINT_BASE_BG := Color(1.0, 1.0, 1.0, 0.10)
const TINT_BASE_BORDER := Color(0.0, 0.0, 0.0, 0.0)
const TINT_SKY_BG := Color(0.9412, 0.9412, 0.9412, 1.0)
const TINT_SKY_BORDER := Color(0.0, 0.0, 0.0, 0.0)
const TINT_CORAL_BG := Color(1.0, 0.1882, 0.2824, 0.95)
const TINT_CORAL_BORDER := Color(0.0, 0.0, 0.0, 0.0)
const TINT_MINT_BG := Color(0.2902, 0.8706, 0.5020, 0.22)
const TINT_MINT_BORDER := Color(0.0, 0.0, 0.0, 0.0)
const TINT_AMBER_BG := Color(1.0, 0.7020, 0.2784, 0.26)
const TINT_AMBER_BORDER := Color(0.0, 0.0, 0.0, 0.0)

static var _shadow_texture: ImageTexture = null

var _surface: MeshInstance3D = null
var _shadow_mesh: MeshInstance3D = null
var _glass_material: ShaderMaterial = null
var _viewport: SubViewport = null
var _collider: Area3D = null
var _bridge: Node3D = null
var _xr_manager: Node = null
var _settings_mgr: RefCounted = null

var _menu_open: bool = false
var _anchor_xf: Transform3D = Transform3D.IDENTITY
var _grace_timer: float = 0.0
var _travel_tween: Tween = null

var _row: GridContainer = null
var _button_theme: Theme = null
var _actions: Array[String] = []
var _action_buttons: Dictionary = {}

var _launcher_open: bool = false
var _spotlight_open: bool = false
var _mic_muted: bool = false
var _desktop_hidden: bool = false
var _sensor_lab_open: bool = false

var _poke_touching: bool = false
var _poke_hovering: bool = false
var _poke_last_pixel: Vector2 = Vector2.ZERO
var _poke_cooldown_until_ms: int = 0
var _poke_prev_local_z: float = 1.0
var _last_deadband_target: Vector3 = Vector3.ZERO
var _has_deadband_target: bool = false


func _ready() -> void:
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	_bind_settings_manager()
	_actions = _read_configured_actions()
	_build_menu_nodes()
	visible = false
	scale = Vector3(0.85, 0.85, 0.85)
	if _collider != null:
		_collider.visible = false
		_collider.collision_layer = 0
		_collider.monitorable = false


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
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_panel.add_child(margin)

	_row = GridContainer.new()
	_row.name = "ActionRow"
	_row.columns = 3
	_row.add_theme_constant_override("h_separation", BUTTON_GAP_PX)
	_row.add_theme_constant_override("v_separation", BUTTON_GAP_PX)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_row)

	_button_theme = _make_compact_button_theme()

	_collider = Area3D.new()
	_collider.name = "MenuCollider"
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
	_bridge.set("sub_viewport_path", NodePath("../MenuViewport"))
	_bridge.set("surface_path", NodePath("../Surface"))
	_bridge.set("collider_path", NodePath("../MenuCollider"))
	add_child(_bridge)

	rebuild_from_actions(_actions)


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
	shadow.position = Vector3(0.0, -0.006, -0.012)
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


func _make_compact_button_theme() -> Theme:
	var theme: Theme = VisionOSThemeScript.make_button_theme(VisionOSThemeScript.SKY)
	var style_names: Array[String] = [
		"normal", "hover", "pressed", "hover_pressed", "disabled", "focus",
		"normal_mirrored", "hover_mirrored", "pressed_mirrored", "hover_pressed_mirrored",
		"disabled_mirrored", "focus_mirrored",
	]
	for style_name in style_names:
		if not theme.has_stylebox(style_name, "Button"):
			continue
		var sb: StyleBox = theme.get_stylebox(style_name, "Button")
		if sb is StyleBoxFlat:
			var flat: StyleBoxFlat = (sb as StyleBoxFlat).duplicate()
			flat.content_margin_left = 8.0
			flat.content_margin_right = 8.0
			flat.content_margin_top = 6.0
			flat.content_margin_bottom = 6.0
			theme.set_stylebox(style_name, "Button", flat)
	return theme


func _make_pill_style(bg: Color, border: Color, radius: int = 12, margin: Vector4 = Vector4(8.0, 8.0, 8.0, 8.0)) -> StyleBoxFlat:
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


func _apply_pill_style(btn: Button, bg: Color, border: Color, dark_text: bool = false) -> void:
	if btn == null:
		return
	var margin := Vector4(8.0, 8.0, 8.0, 8.0)
	var hover_bg: Color = bg.lerp(Color(1.0, 1.0, 1.0, minf(bg.a + 0.08, 1.0)), 0.35)
	var pressed_bg: Color = hover_bg.lerp(Color(1.0, 1.0, 1.0, minf(hover_bg.a + 0.06, 1.0)), 0.35)
	var normal: StyleBoxFlat = _make_pill_style(bg, border, 12, margin)
	var hover: StyleBoxFlat = _make_pill_style(hover_bg, border, 12, margin)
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


func _bind_settings_manager() -> void:
	if _xr_manager == null and is_inside_tree():
		_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	if _xr_manager == null or not _xr_manager.has_method("get_settings_manager"):
		return
	var mgr_var: Variant = _xr_manager.call("get_settings_manager")
	if mgr_var is RefCounted:
		_set_settings_manager(mgr_var as RefCounted)


func _set_settings_manager(mgr: RefCounted) -> void:
	if _settings_mgr == mgr:
		return
	if _settings_mgr != null and _settings_mgr.has_signal("settings_changed") and _settings_mgr.is_connected("settings_changed", _on_settings_changed):
		_settings_mgr.disconnect("settings_changed", _on_settings_changed)
	_settings_mgr = mgr
	if mgr != null and mgr.has_signal("settings_changed") and not mgr.is_connected("settings_changed", _on_settings_changed):
		mgr.connect("settings_changed", _on_settings_changed)


func _on_settings_changed(changed_keys: PackedStringArray, _snapshot: Dictionary) -> void:
	if changed_keys.is_empty() or changed_keys.has("left_palm_actions"):
		rebuild_from_actions(_read_configured_actions())


func _read_configured_actions() -> Array[String]:
	var out: Array[String] = []
	if _settings_mgr != null and _settings_mgr.has_method("get_rule"):
		var raw_var: Variant = _settings_mgr.call("get_rule", "left_palm_actions", null)
		if raw_var is Array:
			for item_v in (raw_var as Array):
				var aid: String = str(item_v).strip_edges().to_lower()
				if not aid.is_empty() and not out.has(aid):
					out.append(aid)
	# Auto-migrate stale saved profiles so users receive the left-hand quick
	# dock with the one-tap Sensor Lab shortcut. Apps live on the right hand;
	# Spotlight stays available on both docks.
	var legacy_default_v1: Array[String] = ["voice", "spawn_note", "toggle_mr", "recenter", "reset_layout", "settings"]
	var legacy_default_v2: Array[String] = ["menu", "spotlight", "mic_mute", "desktop", "recenter"]
	var legacy_default_v3: Array[String] = ["mic_mute", "agent_studio", "toggle_mr", "desktop", "recenter", "spawn_note"]
	var has_legacy_pair: bool = out.has("voice") and out.has("settings") and not out.has("mic_mute")
	if out.is_empty() or out == legacy_default_v1 or out == legacy_default_v2 or out == legacy_default_v3 or has_legacy_pair:
		out.clear()
		for default_id in DEFAULT_ACTIONS:
			out.append(default_id)
	return out


## Rebuilds the visible pill row from a configured action id list. Legacy ids
## (voice, spawn_note, toggle_mr, reset_layout, settings) stay supported.
func rebuild_from_actions(actions: Array) -> void:
	var parsed: Array[String] = []
	for item_v in actions:
		var aid: String = str(item_v).strip_edges().to_lower()
		if not aid.is_empty() and not parsed.has(aid):
			parsed.append(aid)
	if parsed.is_empty():
		for default_id in DEFAULT_ACTIONS:
			parsed.append(default_id)
	_actions = parsed
	if _row == null:
		return
	_row.columns = 4 if parsed.size() > 6 else 3
	for child in _row.get_children():
		_row.remove_child(child)
		child.queue_free()
	_action_buttons.clear()
	if _button_theme == null:
		_button_theme = _make_compact_button_theme()
	for action_id in _actions:
		var btn := Button.new()
		btn.name = "Action_%s" % action_id
		btn.theme = _button_theme
		btn.text = _label_for_action(action_id)
		btn.focus_mode = Control.FOCUS_NONE
		btn.clip_text = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", BUTTON_FONT_PX)
		btn.pressed.connect(_on_button_clicked.bind(action_id))
		_row.add_child(btn)
		_action_buttons[action_id] = btn
	_apply_action_pills()


func _label_for_action(action_id: String) -> String:
	if action_id == "mic_mute":
		return "Micrófono Off" if _mic_muted else "Micrófono"
	var label_var: Variant = ACTION_LABELS.get(action_id, null)
	if label_var is String:
		return String(label_var)
	return action_id.capitalize()


func _apply_action_pills() -> void:
	for action_id in _actions:
		var btn_var: Variant = _action_buttons.get(action_id, null)
		if not (btn_var is Button):
			continue
		var btn: Button = btn_var as Button
		btn.text = _label_for_action(action_id)
		var bg: Color = TINT_BASE_BG
		var border: Color = TINT_BASE_BORDER
		var dark_text := false
		match action_id:
			"menu":
				if _launcher_open:
					bg = TINT_SKY_BG
					border = TINT_SKY_BORDER
					dark_text = true
			"spotlight":
				if _spotlight_open:
					bg = TINT_SKY_BG
					border = TINT_SKY_BORDER
					dark_text = true
			"sensor_lab", "sensors":
				if _sensor_lab_open:
					bg = TINT_SKY_BG
					border = TINT_SKY_BORDER
					dark_text = true
			"mic_mute":
				if _mic_muted:
					bg = TINT_CORAL_BG
					border = TINT_CORAL_BORDER
				else:
					bg = TINT_MINT_BG
					border = TINT_MINT_BORDER
			"desktop":
				if _desktop_hidden:
					bg = TINT_AMBER_BG
					border = TINT_AMBER_BORDER
		_apply_pill_style(btn, bg, border, dark_text)


func set_launcher_open(open: bool) -> void:
	_launcher_open = open
	_apply_action_pills()


func set_spotlight_open(open: bool) -> void:
	_spotlight_open = open
	_apply_action_pills()


func set_mic_muted(muted: bool) -> void:
	_mic_muted = muted
	_apply_action_pills()


func set_desktop_hidden(hidden: bool) -> void:
	_desktop_hidden = hidden
	_apply_action_pills()


func set_sensor_lab_open(open: bool) -> void:
	_sensor_lab_open = open
	_apply_action_pills()


func get_actions() -> Array[String]:
	return _actions.duplicate()


func get_action_button(action_id: String) -> Button:
	var btn_var: Variant = _action_buttons.get(action_id, null)
	if btn_var is Button:
		return btn_var as Button
	return null


func _on_button_clicked(action_id: String) -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	var grace: float = GRACE_HOLD_SEC
	var xr_mgr: Node = get_tree().get_first_node_in_group("xr_manager") if is_inside_tree() else null
	if xr_mgr != null and xr_mgr.has_method("get_palm_menu_grace_sec"):
		grace = float(xr_mgr.call("get_palm_menu_grace_sec"))
	_grace_timer = grace
	action_selected.emit(action_id)


## 7 mm recoil of the menu surface on press (80 ms) plus the matching return
## (100 ms). Pure local -Z travel, so pointer UV mapping stays untouched.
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


func _process(delta: float) -> void:
	if _grace_timer > 0.0:
		_grace_timer = maxf(0.0, _grace_timer - delta)
	if not _menu_open:
		return
	_update_opposite_index_poke()
	if _xr_manager != null and _xr_manager.has_method("sync_palm_menu_open_state"):
		_xr_manager.call("sync_palm_menu_open_state", 0, _menu_open)
	if _is_poke_hand_approaching(FREEZE_APPROACH_DIST_M):
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var to_cam := cam.global_position - global_position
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
			rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 10.0, 0.0, 1.0))
			rotation.x = lerpf(rotation.x, target_pitch, clampf(delta * 10.0, 0.0, 1.0))


# --- Dedicated near-field opposite-index tap detector -----------------------

func _is_poke_hand_approaching(dist_limit_m: float) -> bool:
	if _xr_manager == null and is_inside_tree():
		_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	if _xr_manager == null or not _xr_manager.has_method("get_hand_index_tip_position"):
		return false
	var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", OPPOSITE_HAND)
	if not bool(tip_info.get("active", false)):
		return false
	var tip_var: Variant = tip_info.get("position", null)
	if not (tip_var is Vector3):
		return false
	var local: Vector3 = _surface.to_local(tip_var as Vector3)
	return absf(local.x) <= PANEL_SIZE.x * 0.5 + 0.06 and absf(local.y) <= PANEL_SIZE.y * 0.5 + 0.06 and absf(local.z) <= dist_limit_m


func _update_opposite_index_poke() -> void:
	if not _menu_open or _surface == null or _viewport == null:
		_reset_poke_state()
		return
	if _xr_manager == null and is_inside_tree():
		_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	if _xr_manager == null or not _xr_manager.has_method("get_hand_index_tip_position"):
		_reset_poke_state()
		return
	var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", OPPOSITE_HAND)
	if not bool(tip_info.get("active", false)):
		_reset_poke_state()
		return
	var tip_var: Variant = tip_info.get("position", null)
	if not (tip_var is Vector3):
		_reset_poke_state()
		return
	var tip_pos: Vector3 = tip_var as Vector3
	var local: Vector3 = _surface.to_local(tip_pos)
	var half_x: float = PANEL_SIZE.x * 0.5
	var half_y: float = PANEL_SIZE.y * 0.5
	var within_xy: bool = absf(local.x) <= half_x and absf(local.y) <= half_y
	var plane_dist: float = absf(local.z)
	if within_xy and plane_dist <= HOVER_HOLD_DIST_M:
		_grace_timer = maxf(_grace_timer, GRACE_HOLD_SEC)
	if _xr_manager.has_method("set_near_field_interaction"):
		_xr_manager.call("set_near_field_interaction", OPPOSITE_HAND, within_xy and plane_dist <= 0.15)
	if not within_xy or plane_dist >= POKE_EXIT_M:
		_poke_touching = false
		_poke_prev_local_z = local.z
		_set_poke_hover(false, Vector2.ZERO)
		return
	var uv := Vector2(local.x / PANEL_SIZE.x + 0.5, 0.5 - local.y / PANEL_SIZE.y)
	var pixel := Vector2(uv.x * float(_viewport.size.x), uv.y * float(_viewport.size.y))
	_set_poke_hover(true, pixel)
	var crossed_front: bool = _poke_prev_local_z > 0.012 and local.z >= -0.015 and local.z <= POKE_ENTER_M
	var idx_ok: bool = true
	if _xr_manager.has_method("is_index_extended"):
		idx_ok = bool(_xr_manager.call("is_index_extended", OPPOSITE_HAND))
	var hand_free: bool = true
	if _xr_manager.has_method("get_grip_owner"):
		hand_free = _xr_manager.call("get_grip_owner", OPPOSITE_HAND) == null
	if crossed_front and idx_ok and hand_free:
		if not _poke_touching:
			_poke_touching = true
			var now_ms: int = Time.get_ticks_msec()
			if now_ms >= _poke_cooldown_until_ms:
				_poke_cooldown_until_ms = now_ms + POKE_COOLDOWN_MS
				_trigger_poke_at_pixel(pixel)
	_poke_prev_local_z = local.z


func _trigger_poke_at_pixel(pixel: Vector2) -> void:
	var btn: Button = _button_at_pixel(pixel)
	if btn == null or btn.disabled:
		return
	var matched_id: String = ""
	for action_id in _actions:
		var b_var: Variant = _action_buttons.get(action_id, null)
		if b_var is Button and (b_var as Button) == btn:
			matched_id = action_id
			break
	if matched_id.is_empty():
		return
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", OPPOSITE_HAND, 140.0, 0.22, 0.035)
	_on_button_clicked(matched_id)


func _button_at_pixel(pixel: Vector2) -> Button:
	for action_id in _actions:
		var b_var: Variant = _action_buttons.get(action_id, null)
		if not (b_var is Button):
			continue
		var btn: Button = b_var as Button
		if not btn.visible:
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
	if _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
		_xr_manager.call("set_near_field_interaction", OPPOSITE_HAND, false)
	if _poke_hovering and _viewport != null:
		_poke_hovering = false
		_viewport.notify_mouse_exited()
	_poke_hovering = false


func set_menu_open(open: bool, anchor_xf: Transform3D = Transform3D.IDENTITY) -> void:
	if anchor_xf != Transform3D.IDENTITY:
		_anchor_xf = anchor_xf
	if not open and _grace_timer > 0.0:
		return
	var changed := _menu_open != open
	_menu_open = open
	if _xr_manager != null and _xr_manager.has_method("sync_palm_menu_open_state"):
		_xr_manager.call("sync_palm_menu_open_state", 0, _menu_open)
	if not open:
		_has_deadband_target = false
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if open else SubViewport.UPDATE_DISABLED
	if _collider != null:
		_collider.visible = open
		_collider.collision_layer = 2 if open else 0
		_collider.monitorable = open
	if open:
		if anchor_xf != Transform3D.IDENTITY and not visible:
			global_position = anchor_xf.origin
		visible = true
		if changed:
			VisionOSMotionScript.spring_to(self, "scale", Vector3.ONE, 0.22)
	else:
		_reset_poke_state()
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


func get_glass_material() -> ShaderMaterial:
	return _glass_material

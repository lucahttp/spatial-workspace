class_name HandPalmMenu3D
extends Node3D
## VisionOS-inspired quick-action bar floating above the user's open palm.
## Can be tapped via right-hand near-field index poke OR ray pinch.

signal action_selected(action_id: String)

const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

const PANEL_SIZE := Vector2(0.36, 0.076)
const PIXEL_SIZE := Vector2i(720, 152)
const GRACE_HOLD_SEC := 0.25

## Ergonomics: PANEL_SIZE.x / PIXEL_SIZE.x = 0.5 mm per pixel, so a 16 px gap
## is 8 mm of separation and a 100x88 px cell is a 50x44 mm target.
const BUTTON_GAP_PX := 16
const BUTTON_SIZE_PX := Vector2(100, 88)
const BUTTON_FONT_PX := 15

## 7 mm button travel: recoil on press (80 ms) and return on release (100 ms).
const PRESS_TRAVEL_M := 0.007
const PRESS_TRAVEL_IN_SEC := 0.08
const PRESS_TRAVEL_OUT_SEC := 0.10

var _surface: MeshInstance3D = null
var _viewport: SubViewport = null
var _collider: Area3D = null
var _bridge: Node3D = null
var _menu_open: bool = false
var _anchor_xf: Transform3D = Transform3D.IDENTITY
var _grace_timer: float = 0.0
var _travel_tween: Tween = null


func _ready() -> void:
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
	root_panel.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(Color(0.11, 0.12, 0.15), 0.80, 26))
	_viewport.add_child(root_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	root_panel.add_child(margin)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", BUTTON_GAP_PX)
	margin.add_child(row)

	var theme := _make_glass_button_theme()
	var items := [
		{"id": "voice", "label": "Voz"},
		{"id": "spawn_note", "label": "Nota"},
		{"id": "toggle_mr", "label": "MR"},
		{"id": "recenter", "label": "Recentrar"},
		{"id": "reset_layout", "label": "Reset"},
		{"id": "settings", "label": "Ajustes"},
	]
	for item in items:
		var btn := Button.new()
		btn.text = String(item["label"])
		btn.theme = theme
		btn.custom_minimum_size = BUTTON_SIZE_PX
		btn.add_theme_font_size_override("font_size", BUTTON_FONT_PX)
		btn.clip_text = true
		btn.focus_mode = Control.FOCUS_NONE
		var aid: String = String(item["id"])
		btn.pressed.connect(func() -> void:
			_on_button_clicked(aid)
		)
		row.add_child(btn)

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


func _make_glass_button_theme() -> Theme:
	var theme := Theme.new()
	var margin := Vector4(8.0, 8.0, 8.0, 8.0)
	var normal := _glass_button_style(Color(1.0, 1.0, 1.0, 0.10), Color(1.0, 1.0, 1.0, 0.22), 20, margin)
	var hover := _glass_button_style(Color(1.0, 1.0, 1.0, 0.18), Color(1.0, 1.0, 1.0, 0.40), 20, margin)
	var pressed := _glass_button_style(Color(1.0, 1.0, 1.0, 0.26), Color(1.0, 1.0, 1.0, 0.55), 20, margin)
	var disabled := _glass_button_style(Color(1.0, 1.0, 1.0, 0.04), Color(1.0, 1.0, 1.0, 0.10), 20, margin)
	var focus := StyleBoxFlat.new()
	focus.set_bg_color(Color(0, 0, 0, 0))
	focus.set_draw_center(false)
	focus.set_border_width_all(2)
	focus.set_border_color(Color(1.0, 1.0, 1.0, 0.55))
	focus.set_corner_radius_all(20)
	focus.set_expand_margin_all(3.0)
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


func _on_button_clicked(action_id: String) -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	_animate_press_travel()
	var grace: float = GRACE_HOLD_SEC
	var xr_mgr := get_tree().get_first_node_in_group("xr_manager") if is_inside_tree() else null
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
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var target_pos := _anchor_xf.origin
		global_position = global_position.lerp(target_pos, clampf(delta * 12.0, 0.0, 1.0))
		var to_cam := cam.global_position - global_position
		if to_cam.length_squared() > 0.001:
			var flat := Vector3(to_cam.x, to_cam.y * 0.35, to_cam.z).normalized()
			var yaw := atan2(flat.x, flat.z)
			rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 10.0, 0.0, 1.0))
			rotation.x = lerpf(rotation.x, -0.18, clampf(delta * 10.0, 0.0, 1.0))


func set_menu_open(open: bool, anchor_xf: Transform3D = Transform3D.IDENTITY) -> void:
	if anchor_xf != Transform3D.IDENTITY:
		_anchor_xf = anchor_xf
	if not open and _grace_timer > 0.0:
		return
	var changed := _menu_open != open
	_menu_open = open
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

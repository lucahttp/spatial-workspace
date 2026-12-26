class_name ProjectSpotlightDock
extends Node3D
## Compact Aeri frosted-glass Spotlight launcher bar docked directly below the
## circular project map (IMG_3730.jpg: "Spotlight - buscar más").

signal search_requested()
signal mic_requested()

const BAR_SIZE := Vector2(0.54, 0.078)
const VIEWPORT_PX := Vector2i(720, 104)
## Idle dock content only changes on state changes, so it re-renders twice a
## second instead of every frame.
const IDLE_VIEWPORT_REFRESH_SEC := 0.5
## The spotlight node is polled a few times per second, not every frame.
const SPOTLIGHT_POLL_SEC := 0.15

const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

var _ws: Node = null
var _viewport: SubViewport = null
var _surface: MeshInstance3D = null
var _collider: Area3D = null
var _bridge: Node = null
var _glass_mat: ShaderMaterial = null
var _search_btn: Button = null
var _mic_btn: Button = null
var _viewport_shown: bool = false
var _viewport_active: bool = false
var _viewport_idle_timer: float = 0.0
var _viewport_mode_applied: int = -1
var _dock_hovered: bool = false
var _spotlight_poll_timer: float = 0.0


func setup(workspace: Node) -> void:
	_ws = workspace


func _ready() -> void:
	_build()
	_sync_collider()
	_refresh_viewport_update_mode(0.0)


func _process(delta: float) -> void:
	_poll_spotlight(delta)
	_refresh_viewport_update_mode(delta)


## Polls the agent runtime spotlight state at a low rate: the dock only needs
## to react when the spotlight opens or closes, not every frame.
func _poll_spotlight(delta: float) -> void:
	if _ws == null or not is_instance_valid(_ws):
		return
	_spotlight_poll_timer += delta
	if _spotlight_poll_timer < SPOTLIGHT_POLL_SEC:
		return
	_spotlight_poll_timer = 0.0
	var rt: Variant = _ws.call("get_agent_runtime") if _ws.has_method("get_agent_runtime") else null
	if rt == null:
		return
	var spot_open := false
	if rt.has_method("get_spotlight"):
		var spot: Variant = rt.call("get_spotlight")
		spot_open = spot is Node3D and is_instance_valid(spot) and (spot as Node3D).visible
	else:
		var spot_v: Variant = rt.get("_spotlight")
		spot_open = spot_v is Node3D and is_instance_valid(spot_v) and (spot_v as Node3D).visible
	var want_visible := not spot_open
	if want_visible == visible:
		return
	visible = want_visible
	_sync_collider()


## Hidden -> UPDATE_DISABLED. Hover/focus/press -> UPDATE_ALWAYS. Visible idle
## -> a single UPDATE_ONCE every [constant IDLE_VIEWPORT_REFRESH_SEC].
func _refresh_viewport_update_mode(delta: float) -> void:
	if _viewport == null or not is_instance_valid(_viewport):
		return
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	if not vis:
		_viewport_shown = false
		_viewport_active = false
		_viewport_idle_timer = 0.0
		_apply_viewport_mode(SubViewport.UPDATE_DISABLED)
		return
	var active := _dock_needs_active_render()
	if not _viewport_shown or active != _viewport_active:
		_viewport_shown = true
		_viewport_active = active
		_viewport_idle_timer = 0.0
		_apply_viewport_mode(SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_ONCE)
		return
	if active:
		return
	_viewport_idle_timer += delta
	if _viewport_idle_timer >= IDLE_VIEWPORT_REFRESH_SEC:
		_viewport_idle_timer = 0.0
		# The previous UPDATE_ONCE may already have been consumed (the viewport
		# disables itself after drawing), so this pulse is always re-applied.
		_apply_viewport_mode(SubViewport.UPDATE_ONCE, true)


func _dock_needs_active_render() -> bool:
	if _dock_hovered:
		return true
	if _viewport != null and is_instance_valid(_viewport) and _viewport.gui_get_focus_owner() != null:
		return true
	if _search_btn != null and _search_btn.button_pressed:
		return true
	if _mic_btn != null and _mic_btn.button_pressed:
		return true
	return false


func _apply_viewport_mode(mode: SubViewport.UpdateMode, force: bool = false) -> void:
	if _viewport == null or not is_instance_valid(_viewport):
		return
	if not force and int(mode) == _viewport_mode_applied:
		return
	_viewport_mode_applied = int(mode)
	_viewport.render_target_update_mode = mode


## Re-renders the dock UI once after a visual state change while idle.
func _request_viewport_redraw() -> void:
	if _viewport == null or not is_instance_valid(_viewport):
		return
	if not (is_visible_in_tree() if is_inside_tree() else visible):
		return
	_viewport_idle_timer = 0.0
	_apply_viewport_mode(SubViewport.UPDATE_ALWAYS if _viewport_active else SubViewport.UPDATE_ONCE, true)


func _on_bridge_hover_changed(hovering: bool) -> void:
	_dock_hovered = hovering
	if _glass_mat != null:
		_glass_mat.set_shader_parameter("hover_mix", 1.0 if hovering else 0.0)
	_refresh_viewport_update_mode(0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_collider()
		_refresh_viewport_update_mode(0.0)


func _sync_collider() -> void:
	if _collider != null and is_instance_valid(_collider):
		var active := is_visible_in_tree() if is_inside_tree() else visible
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active


func _build() -> void:
	if _viewport != null:
		return

	_viewport = SubViewport.new()
	_viewport.name = "DockViewport"
	_viewport.size = VIEWPORT_PX
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.msaa_2d = Viewport.MSAA_DISABLED
	add_child(_viewport)
	_viewport_shown = false

	var root := Control.new()
	root.name = "DockRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = VisionOSThemeScript.make_button_theme(Color(0.949, 0.941, 0.961))
	_viewport.add_child(root)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	root.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	_search_btn = Button.new()
	_search_btn.name = "SpotlightDockSearchBtn"
	_search_btn.text = "Buscar en Spotlight"
	_search_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_search_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_search_btn.flat = true
	_search_btn.add_theme_font_size_override("font_size", 28)
	_search_btn.add_theme_color_override("font_color", Color(0.95, 0.94, 0.96, 0.92))
	_search_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	_search_btn.pressed.connect(_on_search_pressed)
	row.add_child(_search_btn)

	_mic_btn = Button.new()
	_mic_btn.name = "SpotlightDockMicBtn"
	_mic_btn.text = "Dictar"
	_mic_btn.custom_minimum_size = Vector2(122.0, 0.0)
	_mic_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mic_btn.add_theme_font_size_override("font_size", 22)
	var mic_style := StyleBoxFlat.new()
	mic_style.bg_color = Color(0.94, 0.94, 0.96, 0.14)
	mic_style.set_corner_radius_all(32)
	mic_style.border_color = Color(0.95, 0.94, 0.96, 0.24)
	mic_style.set_border_width_all(1)
	_mic_btn.add_theme_stylebox_override("normal", mic_style)
	var mic_hover := mic_style.duplicate() as StyleBoxFlat
	mic_hover.bg_color = Color(1.0, 0.188, 0.282, 0.85)
	_mic_btn.add_theme_stylebox_override("hover", mic_hover)
	_mic_btn.add_theme_color_override("font_color", Color(0.96, 0.96, 0.98, 1.0))
	_mic_btn.pressed.connect(_on_mic_pressed)
	row.add_child(_mic_btn)

	_surface = MeshInstance3D.new()
	_surface.name = "DockSurface"
	var quad := QuadMesh.new()
	quad.size = BAR_SIZE
	_surface.mesh = quad
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = VisionOSGlassShader
	_glass_mat.set_shader_parameter("content_tex", _viewport.get_texture())
	_glass_mat.set_shader_parameter("aspect_ratio", BAR_SIZE.x / maxf(BAR_SIZE.y, 0.01))
	_glass_mat.set_shader_parameter("corner_radius", 0.42)
	_glass_mat.set_shader_parameter("border_width", 0.014)
	_glass_mat.set_shader_parameter("glass_tint", Color(0.055, 0.044, 0.064, 0.94))
	_glass_mat.set_shader_parameter("border_color", Color(0.95, 0.94, 0.96, 0.26))
	_glass_mat.set_shader_parameter("hover_mix", 0.0)
	_glass_mat.set_shader_parameter("focus_dim", 1.0)
	_glass_mat.set_shader_parameter("panel_alpha", 1.0)
	_surface.material_override = _glass_mat
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_surface)

	_collider = Area3D.new()
	_collider.name = "DockCollider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var sh := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(BAR_SIZE.x, BAR_SIZE.y, 0.025)
	sh.shape = bx
	_collider.add_child(sh)
	add_child(_collider)

	_bridge = ViewportBridgeScript.new()
	_bridge.name = "DockBridge"
	_bridge.set("sub_viewport_path", NodePath("../DockViewport"))
	_bridge.set("surface_path", NodePath("../DockSurface"))
	_bridge.set("collider_path", NodePath("../DockCollider"))
	add_child(_bridge)
	if _bridge.has_signal("hover_changed"):
		_bridge.connect("hover_changed", _on_bridge_hover_changed)


func trigger_search() -> void:
	_on_search_pressed()


func trigger_mic() -> void:
	_on_mic_pressed()


func _on_search_pressed() -> void:
	_request_viewport_redraw()
	if is_inside_tree():
		SpatialAudioScript.play_spotlight(get_tree(), global_position)
	search_requested.emit()
	if _ws != null and is_instance_valid(_ws) and _ws.has_method("toggle_spotlight"):
		_ws.call("toggle_spotlight")


func _on_mic_pressed() -> void:
	_request_viewport_redraw()
	if is_inside_tree():
		SpatialAudioScript.play_listening_start(get_tree(), global_position)
	mic_requested.emit()
	if _ws != null and is_instance_valid(_ws) and _ws.has_method("toggle_spotlight"):
		var spot: Variant = _ws.call("toggle_spotlight")
		if spot != null and is_instance_valid(spot) and spot.has_signal("dictation_requested"):
			spot.emit_signal("dictation_requested")

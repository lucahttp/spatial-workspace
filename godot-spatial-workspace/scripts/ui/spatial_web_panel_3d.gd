class_name SpatialWebPanel3D
extends "res://scripts/ui/spatial_panel_3d.gd"
## Spatial Web / HTML / Hardware Video / Native PDF panel.
##
## On standalone Android/PICO 4 Ultra with an active OpenXR session and
## XR_KHR_android_surface_swapchain support, renders via OpenXRCompositionLayerQuad
## + SpatialAndroidSurfaceBridge (hardware WebView / MediaPlayer / PdfRenderer).
## On Desktop / Headless or before session initialization, renders a clean visionOS
## glass SubViewport fallback with interactive toolbar and status/page preview.

signal web_event_received(event: Dictionary)
signal url_changed(url: String)
signal pin_toggled(pinned: bool)

enum ContentMode { IDLE, URL, HTML, VIDEO, PDF }

## OpenXR composition strategy for the hardware WebView / PDF quad.
##   ALPHA_OVERLAY (A): alpha-blended overlay sorted on top. Crisp, but the
##                      runtime may show alpha fringing and it can visually
##                      swallow a real hand poking through it.
##   HOLE_PUNCH    (B): the runtime punches the quad out of the composition
##                      stack. Recommended default: no alpha artifact and the
##                      hand occlusion is handled by the runtime.
enum CompositionMode { ALPHA_OVERLAY = 0, HOLE_PUNCH = 1 }

const BridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const ThemeHelperScript := preload("res://scripts/ui/visionos_theme.gd")

## Mode A hand-proximity fade: any hand closer than this to the quad fades it.
const HAND_FADE_RADIUS_M := 0.35
const HAND_FADE_MIN_ALPHA := 0.45
const HAND_FADE_SPEED := 8.0
const TOOLBAR_BUTTON_MIN_H := 48.0
const WEB_SCROLL_STEP_PX := 280

@export var native_surface_size: Vector2i = Vector2i(1280, 800)
@export var enable_native_surface: bool = true
@export var flip_y: bool = false
@export var auto_load_url: String = ""
@export var composition_mode: CompositionMode = CompositionMode.ALPHA_OVERLAY

var _content_mode: ContentMode = ContentMode.IDLE
var _target_url: String = ""
var _target_html: String = ""
var _current_title: String = "Web"
var _video_url: String = ""
var _video_playing: bool = false
var _pdf_id: String = ""
var _pdf_path: String = ""
var _pdf_page: int = 0
var _pdf_page_count: int = 0
var _pdf_texture: ImageTexture = null
var _pinned: bool = false

var _comp_layer: Node3D = null
var _android_surface: Object = null
var _surface_ready: bool = false
var _bridge: Object = null
var _surface_id: String = ""
var _native_attached: bool = false
var _waiting_for_session: bool = false
var _surface_poll_attempts: int = 0

var _fallback_viewport: SubViewport = null
var _fallback_surface: MeshInstance3D = null
var _fallback_collider: Area3D = null
var _fallback_content_root: Control = null
var _web_bridge: Node = null
var _video_player: VideoStreamPlayer = null

var _header_title_lbl: Label = null
var _url_edit: LineEdit = null
var _toolbar_container: HBoxContainer = null
var _mode_badge_lbl: Label = null
var _status_body_lbl: RichTextLabel = null
var _pdf_tex_rect: TextureRect = null
var _pdf_controls_row: HBoxContainer = null
var _pdf_page_lbl: Label = null
var _video_controls_row: HBoxContainer = null
var _pin_btn: Button = null

var _pointer_active: bool = false
var _pointer_pressed: Array[bool] = [false, false]
var _last_uvs: Array[Vector2] = [Vector2(-1.0, -1.0), Vector2(-1.0, -1.0)]
var _active_hand: int = -1
var _nav_history: Array[String] = []
var _panel_alpha: float = 1.0
var _comp_has_opacity: bool = false


func _ready() -> void:
	panel_size = Vector2(1.04, 0.68)
	_surface_id = "webpanel_%d" % get_instance_id()
	_build_panel_nodes()
	surface_path = NodePath("PanelSurface")
	collider_path = NodePath("PanelCollider")
	viewport_path = NodePath("PanelViewport")
	_setup_composition_layer()
	_setup_kotlin_bridge()
	super._ready()
	_sync_viewport_update_mode()
	if not auto_load_url.is_empty():
		call_deferred("load_url", auto_load_url)


func _build_panel_nodes() -> void:
	if get_node_or_null("PanelViewport") != null:
		return

	var viewport := SubViewport.new()
	viewport.name = "PanelViewport"
	viewport.size = native_surface_size
	viewport.transparent_bg = true
	viewport.handle_input_locally = true
	viewport.gui_embed_subwindows = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_2d = Viewport.MSAA_2X
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(viewport)
	_fallback_viewport = viewport

	var panel_root := Control.new()
	panel_root.name = "PanelRoot"
	panel_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(panel_root)

	var content_root := Control.new()
	content_root.name = "Content"
	content_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_root.mouse_filter = Control.MOUSE_FILTER_PASS
	panel_root.add_child(content_root)
	_fallback_content_root = content_root

	_build_fallback_ui(content_root)

	var surface := MeshInstance3D.new()
	surface.name = "PanelSurface"
	var quad := QuadMesh.new()
	quad.size = panel_size
	surface.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = viewport.get_texture()
	surface.material_override = mat
	add_child(surface)
	_fallback_surface = surface

	var collider := Area3D.new()
	collider.name = "PanelCollider"
	collider.collision_layer = 2
	collider.collision_mask = 0
	collider.monitorable = true
	var collider_shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(panel_size.x, panel_size.y, 0.02)
	collider_shape.shape = box_shape
	collider.add_child(collider_shape)
	add_child(collider)
	_fallback_collider = collider

	var bridge := BridgeScript.new() as Node
	bridge.name = "Bridge"
	bridge.set("sub_viewport_path", NodePath("../PanelViewport"))
	bridge.set("surface_path", NodePath("../PanelSurface"))
	bridge.set("collider_path", NodePath("../PanelCollider"))
	add_child(bridge)
	_web_bridge = bridge


func _build_fallback_ui(parent: Control) -> void:
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_stylebox_override("panel", ThemeHelperScript.make_glass_style(Color(0.14, 0.15, 0.18, 1.0), 0.78, 26))
	parent.add_child(frame)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	frame.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	vbox.add_child(toolbar)
	_toolbar_container = toolbar

	var btn_theme: Theme = ThemeHelperScript.make_button_theme(Color(0.86, 0.90, 0.96, 1.0))

	var back_btn := Button.new()
	back_btn.text = "◀"
	back_btn.theme = btn_theme
	back_btn.custom_minimum_size = Vector2(56, TOOLBAR_BUTTON_MIN_H)
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.pressed.connect(go_back)
	toolbar.add_child(back_btn)

	var fwd_btn := Button.new()
	fwd_btn.text = "▶"
	fwd_btn.theme = btn_theme
	fwd_btn.custom_minimum_size = Vector2(56, TOOLBAR_BUTTON_MIN_H)
	fwd_btn.focus_mode = Control.FOCUS_NONE
	fwd_btn.pressed.connect(go_forward)
	toolbar.add_child(fwd_btn)

	var reload_btn := Button.new()
	reload_btn.text = "↻"
	reload_btn.theme = btn_theme
	reload_btn.custom_minimum_size = Vector2(56, TOOLBAR_BUTTON_MIN_H)
	reload_btn.focus_mode = Control.FOCUS_NONE
	reload_btn.pressed.connect(reload)
	toolbar.add_child(reload_btn)

	# Meta guidance: pinch-drag scrolling fails inside embedded WebViews, so the
	# fallback toolbar ships explicit direct-scroll buttons instead.
	var scroll_up_btn := Button.new()
	scroll_up_btn.text = "▲"
	scroll_up_btn.theme = btn_theme
	scroll_up_btn.custom_minimum_size = Vector2(56, TOOLBAR_BUTTON_MIN_H)
	scroll_up_btn.focus_mode = Control.FOCUS_NONE
	scroll_up_btn.tooltip_text = "Desplazar arriba"
	scroll_up_btn.pressed.connect(scroll_web_up)
	toolbar.add_child(scroll_up_btn)

	var scroll_down_btn := Button.new()
	scroll_down_btn.text = "▼"
	scroll_down_btn.theme = btn_theme
	scroll_down_btn.custom_minimum_size = Vector2(56, TOOLBAR_BUTTON_MIN_H)
	scroll_down_btn.focus_mode = Control.FOCUS_NONE
	scroll_down_btn.tooltip_text = "Desplazar abajo"
	scroll_down_btn.pressed.connect(scroll_web_down)
	toolbar.add_child(scroll_down_btn)

	_mode_badge_lbl = Label.new()
	_mode_badge_lbl.text = "WEB"
	_mode_badge_lbl.add_theme_font_size_override("font_size", 13)
	_mode_badge_lbl.add_theme_color_override("font_color", Color(0.88, 0.91, 0.96, 0.95))
	toolbar.add_child(_mode_badge_lbl)

	_header_title_lbl = Label.new()
	_header_title_lbl.visible = false
	_header_title_lbl.text = _current_title
	toolbar.add_child(_header_title_lbl)

	_url_edit = LineEdit.new()
	_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_edit.custom_minimum_size = Vector2(220, TOOLBAR_BUTTON_MIN_H)
	_url_edit.placeholder_text = "https://..."
	_url_edit.text = _target_url
	_url_edit.add_theme_font_size_override("font_size", 16)
	_url_edit.text_submitted.connect(func(new_url: String) -> void:
		var trimmed: String = new_url.strip_edges()
		if trimmed.is_empty():
			return
		if not trimmed.begins_with("http://") and not trimmed.begins_with("https://"):
			trimmed = "https://" + trimmed
		load_url(trimmed)
	)
	toolbar.add_child(_url_edit)

	var go_btn := Button.new()
	go_btn.text = "Ir"
	go_btn.theme = btn_theme
	go_btn.custom_minimum_size = Vector2(62, TOOLBAR_BUTTON_MIN_H)
	go_btn.focus_mode = Control.FOCUS_NONE
	go_btn.pressed.connect(func() -> void:
		if _url_edit != null:
			var trimmed: String = _url_edit.text.strip_edges()
			if not trimmed.is_empty():
				if not trimmed.begins_with("http://") and not trimmed.begins_with("https://"):
					trimmed = "https://" + trimmed
				load_url(trimmed)
	)
	toolbar.add_child(go_btn)

	_pin_btn = Button.new()
	_pin_btn.text = "Fijar"
	_pin_btn.theme = btn_theme
	_pin_btn.custom_minimum_size = Vector2(96, TOOLBAR_BUTTON_MIN_H)
	_pin_btn.focus_mode = Control.FOCUS_NONE
	_pin_btn.pressed.connect(func() -> void: set_pinned(not _pinned))
	toolbar.add_child(_pin_btn)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.theme = btn_theme
	close_btn.custom_minimum_size = Vector2(56, TOOLBAR_BUTTON_MIN_H)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(request_close)
	toolbar.add_child(close_btn)

	_pdf_controls_row = HBoxContainer.new()
	_pdf_controls_row.visible = false
	_pdf_controls_row.add_theme_constant_override("separation", 8)
	var pdf_prev := Button.new()
	pdf_prev.text = "◀"
	pdf_prev.theme = btn_theme
	pdf_prev.custom_minimum_size = Vector2(0, TOOLBAR_BUTTON_MIN_H)
	pdf_prev.focus_mode = Control.FOCUS_NONE
	pdf_prev.pressed.connect(prev_pdf_page)
	_pdf_controls_row.add_child(pdf_prev)
	_pdf_page_lbl = Label.new()
	_pdf_page_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pdf_page_lbl.custom_minimum_size = Vector2(0, TOOLBAR_BUTTON_MIN_H)
	_pdf_page_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pdf_page_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pdf_page_lbl.text = "Página 1 / 1"
	_pdf_controls_row.add_child(_pdf_page_lbl)
	var pdf_next := Button.new()
	pdf_next.text = "▶"
	pdf_next.theme = btn_theme
	pdf_next.custom_minimum_size = Vector2(0, TOOLBAR_BUTTON_MIN_H)
	pdf_next.focus_mode = Control.FOCUS_NONE
	pdf_next.pressed.connect(next_pdf_page)
	_pdf_controls_row.add_child(pdf_next)
	vbox.add_child(_pdf_controls_row)

	_video_controls_row = HBoxContainer.new()
	_video_controls_row.visible = false
	_video_controls_row.add_theme_constant_override("separation", 8)
	var play_btn := Button.new()
	play_btn.text = "▶"
	play_btn.theme = btn_theme
	play_btn.custom_minimum_size = Vector2(0, TOOLBAR_BUTTON_MIN_H)
	play_btn.focus_mode = Control.FOCUS_NONE
	play_btn.pressed.connect(resume_video)
	_video_controls_row.add_child(play_btn)
	var pause_btn := Button.new()
	pause_btn.text = "⏸"
	pause_btn.theme = btn_theme
	pause_btn.custom_minimum_size = Vector2(0, TOOLBAR_BUTTON_MIN_H)
	pause_btn.focus_mode = Control.FOCUS_NONE
	pause_btn.pressed.connect(pause_video)
	_video_controls_row.add_child(pause_btn)
	var stop_btn := Button.new()
	stop_btn.text = "⏹"
	stop_btn.theme = btn_theme
	stop_btn.custom_minimum_size = Vector2(0, TOOLBAR_BUTTON_MIN_H)
	stop_btn.focus_mode = Control.FOCUS_NONE
	stop_btn.pressed.connect(stop_video)
	_video_controls_row.add_child(stop_btn)
	vbox.add_child(_video_controls_row)

	_pdf_tex_rect = TextureRect.new()
	_pdf_tex_rect.visible = false
	_pdf_tex_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pdf_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pdf_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vbox.add_child(_pdf_tex_rect)

	_status_body_lbl = RichTextLabel.new()
	_status_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status_body_lbl.bbcode_enabled = true
	_status_body_lbl.selection_enabled = true
	_status_body_lbl.add_theme_font_size_override("normal_font_size", 16)
	_status_body_lbl.text = "Sin contenido"
	vbox.add_child(_status_body_lbl)


func _setup_composition_layer() -> void:
	if not enable_native_surface or OS.get_name() != "Android":
		return
	if not ClassDB.class_exists("OpenXRCompositionLayerQuad"):
		return
	var inst: Object = ClassDB.instantiate("OpenXRCompositionLayerQuad")
	if not (inst is Node3D):
		return
	_comp_layer = inst as Node3D
	_comp_layer.name = "CompositionLayer"
	_comp_layer.set("quad_size", Vector2(panel_size.x * 0.96, panel_size.y * 0.83))
	_comp_layer.position = Vector3(0.0, -panel_size.y * 0.068, 0.008)
	_comp_layer.set("use_android_surface", true)
	_comp_layer.set("android_surface_size", native_surface_size)
	_comp_layer.visible = visible
	_comp_has_opacity = _has_named_property(_comp_layer, "opacity")
	_apply_composition_mode()
	add_child(_comp_layer)

	var xr_interface: XRInterface = XRServer.find_interface("OpenXR")
	if xr_interface != null and xr_interface.is_initialized():
		_on_session_begun()
	elif xr_interface != null and xr_interface.has_signal("session_begun"):
		xr_interface.connect("session_begun", _on_session_begun)
		_waiting_for_session = true


## Switches composition strategy live (also driven by the "web_composition_mode"
## interaction rule). Keeps mode A's hand fade from leaking into mode B.
func set_composition_mode(mode: int) -> void:
	if mode == CompositionMode.HOLE_PUNCH:
		composition_mode = CompositionMode.HOLE_PUNCH
	else:
		composition_mode = CompositionMode.ALPHA_OVERLAY
	set_meta("web_composition_mode", "hole_punch" if composition_mode == CompositionMode.HOLE_PUNCH else "alpha_overlay")
	_panel_alpha = 1.0
	_apply_panel_alpha(1.0)
	_apply_composition_mode()


func get_composition_mode() -> int:
	return int(composition_mode)


func _apply_composition_mode() -> void:
	if _comp_layer == null:
		return
	if composition_mode == CompositionMode.HOLE_PUNCH:
		_comp_layer.set("enable_hole_punch", true)
		_comp_layer.set("sort_order", -1)
		_comp_layer.set("alpha_blend", false)
	else:
		# Opaque crisp overlay sorted cleanly above the frosted glass bezel:
		# avoids hole-punch black cutouts and passthrough alpha bleed on PICO 4 Ultra.
		_comp_layer.set("enable_hole_punch", false)
		_comp_layer.set("sort_order", 1)
		_comp_layer.set("alpha_blend", false)


static func _has_named_property(obj: Object, prop_name: String) -> bool:
	if obj == null:
		return false
	for entry in obj.get_property_list():
		var prop: Dictionary = entry as Dictionary
		if str(prop.get("name", "")) == prop_name:
			return true
	return false


func _on_session_begun() -> void:
	_waiting_for_session = false
	_surface_poll_attempts = 0
	_poll_android_surface()


func _setup_kotlin_bridge() -> void:
	if OS.get_name() != "Android":
		return
	var wrapped: Variant = JavaClassWrapper.wrap("com.godot.game.SpatialAndroidSurfaceBridge")
	if wrapped is Object:
		_bridge = wrapped as Object


func _poll_android_surface() -> void:
	if _comp_layer == null or _android_surface != null or _surface_poll_attempts > 60:
		return
	if not _comp_layer.has_method("get_android_surface"):
		return
	_surface_poll_attempts += 1
	var s_var: Variant = _comp_layer.call("get_android_surface")
	if s_var is Object:
		_android_surface = s_var as Object
		_surface_ready = true
		_attach_native_surface()


func _attach_native_surface() -> void:
	if _bridge == null or _android_surface == null or _native_attached:
		return
	if _content_mode == ContentMode.PDF:
		return
	var ok_var: Variant = _bridge.call("attachWebView", _surface_id, _android_surface, native_surface_size.x, native_surface_size.y, flip_y)
	if bool(ok_var):
		_native_attached = true
		if _status_body_lbl != null:
			_status_body_lbl.visible = false
		_apply_content_mode_native()


func _apply_content_mode_native() -> void:
	if _bridge == null:
		return
	match _content_mode:
		ContentMode.URL:
			if not _target_url.is_empty():
				_bridge.call("loadUrl", _surface_id, _target_url)
		ContentMode.HTML:
			if not _target_html.is_empty():
				_bridge.call("loadHtml", _surface_id, _target_html, "https://spatial.local/")
		ContentMode.VIDEO:
			if not _video_url.is_empty() and _android_surface != null:
				_bridge.call("playVideo", _surface_id, _android_surface, _video_url)


func _process(delta: float) -> void:
	super._process(delta)
	if not visible:
		return
	_process_hand_alpha_fade(delta)
	if _comp_layer != null and not _waiting_for_session and _android_surface == null and _surface_poll_attempts <= 60:
		_poll_android_surface()
	if _native_attached:
		_process_native_pointers()
		_poll_web_events()


## Mode A only: when a hand pokes through the quad the surface fades down
## (0.45..1.0) instead of hiding the real hand behind virtual pixels.
func _process_hand_alpha_fade(delta: float) -> void:
	if composition_mode != CompositionMode.ALPHA_OVERLAY or _xr_manager == null:
		if _panel_alpha < 0.999:
			_apply_panel_alpha(1.0)
		return
	var hand_dist: float = _closest_front_hand_distance()
	var target: float = 1.0
	if hand_dist < HAND_FADE_RADIUS_M:
		var t: float = clampf(hand_dist / HAND_FADE_RADIUS_M, 0.0, 1.0)
		target = lerpf(HAND_FADE_MIN_ALPHA, 1.0, t)
	var next_alpha: float = lerpf(_panel_alpha, target, clampf(delta * HAND_FADE_SPEED, 0.0, 1.0))
	if absf(next_alpha - _panel_alpha) < 0.001:
		return
	_apply_panel_alpha(next_alpha)


## Smallest distance from any tracked hand to the quad's front face, or INF
## when no hand is in front of (and within) the panel bounds.
func _closest_front_hand_distance() -> float:
	if _xr_manager == null:
		return INF
	var half_w: float = panel_size.x * 0.6
	var half_h: float = panel_size.y * 0.6
	var best: float = INF
	for hand: int in [0, 1]:
		var hand_pos: Vector3 = Vector3(INF, INF, INF)
		if _xr_manager.has_method("get_hand_index_tip_position"):
			var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
			if bool(tip_info.get("active", false)):
				hand_pos = tip_info.get("position", Vector3.ZERO)
		if not hand_pos.is_finite() and _xr_manager.has_method("get_hand_grab_point"):
			var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
			if bool(grab_info.get("active", false)):
				hand_pos = grab_info.get("position", Vector3.ZERO)
		if not hand_pos.is_finite():
			continue
		var local_pos: Vector3 = to_local(hand_pos)
		if local_pos.z <= 0.0 or local_pos.z >= HAND_FADE_RADIUS_M:
			continue
		if absf(local_pos.x) > half_w or absf(local_pos.y) > half_h:
			continue
		best = minf(best, local_pos.z)
	return best


func _apply_panel_alpha(alpha: float) -> void:
	var clamped: float = clampf(alpha, HAND_FADE_MIN_ALPHA, 1.0)
	_panel_alpha = clamped
	if _fallback_surface != null and _fallback_surface.material_override is StandardMaterial3D:
		var mat := _fallback_surface.material_override as StandardMaterial3D
		var base := mat.albedo_color
		mat.albedo_color = Color(base.r, base.g, base.b, clamped)
	if _comp_layer != null and _comp_has_opacity:
		_comp_layer.set("opacity", clamped)


func _process_native_pointers() -> void:
	if _xr_manager == null:
		return
	for hand: int in [0, 1]:
		# Bare hands only interact with the web layer through the armed pointer.
		if _xr_manager.is_using_bare_hand(hand) and _xr_manager.has_method("is_hand_pointer_armed") and not bool(_xr_manager.call("is_hand_pointer_armed", hand)):
			if _pointer_pressed[hand]:
				_pointer_pressed[hand] = false
				var rel_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(rel_uv.x, rel_uv.y, 1)
			continue
		var owned_pinch: bool = _xr_manager.has_method("get_pinch_owner") and _xr_manager.call("get_pinch_owner", hand) != null
		var trigger: bool = (not owned_pinch) and _xr_manager.is_trigger_pressed(hand)
		var trigger_just: bool = (not owned_pinch) and (_xr_manager.is_trigger_just_pressed(hand) if _xr_manager.has_method("is_trigger_just_pressed") else trigger)
		var was_pressed: bool = _pointer_pressed[hand]
		if not trigger and not was_pressed:
			continue
		var origin: Vector3 = _xr_manager.get_aim_origin(hand)
		var direction: Vector3 = _xr_manager.get_aim_direction(hand)
		if direction.length_squared() < 0.0001:
			if was_pressed:
				_pointer_pressed[hand] = false
				var prev_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(prev_uv.x, prev_uv.y, 1)
			continue
		var uv: Vector2 = _intersect_composition_layer(origin, direction)
		if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
			if was_pressed:
				_pointer_pressed[hand] = false
				var out_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(out_uv.x, out_uv.y, 1)
			continue
		_last_uvs[hand] = uv
		_active_hand = hand
		var action: int = 2
		if trigger_just and not was_pressed:
			action = 0
			_pointer_pressed[hand] = true
		elif not trigger and was_pressed:
			action = 1
			_pointer_pressed[hand] = false
		elif not was_pressed:
			# Already holding trigger from outside the web panel: avoid sweep-click.
			continue
		_dispatch_pointer(uv.x, uv.y, action)
		_pointer_active = true


func _dispatch_pointer(norm_x: float, norm_y: float, action: int) -> void:
	if _bridge != null:
		_bridge.call("dispatchPointer", _surface_id, norm_x, norm_y, action)


func _poll_web_events() -> void:
	if _bridge == null:
		return
	var event_json: String = str(_bridge.call("pollWebEvent", _surface_id))
	if event_json.is_empty():
		return
	var parsed: Variant = JSON.parse_string(event_json)
	if parsed is Dictionary:
		var ev: Dictionary = parsed as Dictionary
		web_event_received.emit(ev)
		if str(ev.get("type", "")) == "url_changed":
			var new_url: String = str(ev.get("url", ""))
			if not new_url.is_empty():
				_target_url = new_url
				url_changed.emit(new_url)


func _intersect_composition_layer(origin: Vector3, direction: Vector3) -> Vector2:
	if _comp_layer == null or not _comp_layer.has_method("intersects_ray"):
		return Vector2(-1.0, -1.0)
	var uv_var: Variant = _comp_layer.call("intersects_ray", origin, direction)
	if uv_var is Vector2:
		return uv_var as Vector2
	return Vector2(-1.0, -1.0)


func _update_toolbar_ui(mode_tag: String, title_text: String, body_bbcode: String) -> void:
	if _mode_badge_lbl != null:
		_mode_badge_lbl.text = mode_tag
	if _header_title_lbl != null:
		_header_title_lbl.text = title_text
	if _url_edit != null and _content_mode == ContentMode.URL and not _target_url.is_empty():
		_url_edit.text = _target_url
	if _pdf_controls_row != null:
		_pdf_controls_row.visible = (_content_mode == ContentMode.PDF)
	if _video_controls_row != null:
		_video_controls_row.visible = (_content_mode == ContentMode.VIDEO)
	if _pdf_tex_rect != null:
		_pdf_tex_rect.visible = (_content_mode == ContentMode.PDF and _pdf_texture != null)
	if _status_body_lbl != null:
		var hide_for_native: bool = _native_attached and (_content_mode == ContentMode.URL or _content_mode == ContentMode.HTML or _content_mode == ContentMode.VIDEO)
		_status_body_lbl.visible = (not hide_for_native) and not (_content_mode == ContentMode.PDF and _pdf_texture != null)
		_status_body_lbl.text = body_bbcode


func apply_interaction_rules(rules: Dictionary) -> void:
	super.apply_interaction_rules(rules)
	if not rules.has("web_composition_mode"):
		return
	var mode_tag: String = str(rules.get("web_composition_mode", "hole_punch")).strip_edges().to_lower()
	if mode_tag == "alpha_overlay" or mode_tag == "alpha" or mode_tag == "overlay":
		set_composition_mode(CompositionMode.ALPHA_OVERLAY)
	elif mode_tag == "hole_punch" or mode_tag == "holepunch" or mode_tag == "hole":
		set_composition_mode(CompositionMode.HOLE_PUNCH)


# --- Public API -------------------------------------------------------------

func set_url(url: String) -> void:
	load_url(url)


func load_url(url: String, title: String = "") -> void:
	_clear_fallback_media()
	_content_mode = ContentMode.URL
	_target_url = url
	_current_title = title if not title.is_empty() else url
	if _nav_history.is_empty() or _nav_history[_nav_history.size() - 1] != url:
		_nav_history.append(url)
	_update_toolbar_ui("WEB", _current_title, "[color=#e2e8f0]URL:[/color] %s\n\n%s" % [
		url,
		"Renderizado nativo OpenXR WebView activo." if _native_attached else "Vista previa desktop / fallback lista.",
	])
	url_changed.emit(url)
	if _native_attached and _bridge != null:
		_bridge.call("loadUrl", _surface_id, url)


func set_html(html: String) -> void:
	load_html(html)


func load_html(html: String, title: String = "HTML Preview", base_url: String = "https://spatial.local/") -> void:
	_clear_fallback_media()
	_content_mode = ContentMode.HTML
	_target_html = html
	_current_title = title
	var snippet: String = html.strip_edges().substr(0, 600).replace("[", "(").replace("]", ")")
	_update_toolbar_ui("HTML", title, "[color=#e2e8f0]HTML / WebGL interactivo[/color]\n[color=#a7b0bf]%s[/color]\n\n[code]%s[/code]" % [base_url, snippet])
	if _native_attached and _bridge != null:
		_bridge.call("loadHtml", _surface_id, html, base_url)


func play_video(url_or_path: String, title: String = "Video") -> void:
	_clear_fallback_media()
	_content_mode = ContentMode.VIDEO
	_video_url = url_or_path
	_video_playing = true
	_current_title = title if not title.is_empty() else url_or_path.get_file()
	_update_toolbar_ui("VIDEO", _current_title, "[color=#e2e8f0]Reproduciendo video:[/color] %s" % url_or_path)
	if _bridge != null and _android_surface != null:
		_bridge.call("playVideo", _surface_id, _android_surface, url_or_path)
	else:
		_play_video_fallback(url_or_path)


func pause_video() -> void:
	_video_playing = false
	if _bridge != null and OS.get_name() == "Android":
		_bridge.call("pauseVideo", _surface_id)
	elif _video_player != null:
		_video_player.paused = true


func resume_video() -> void:
	_video_playing = true
	if _bridge != null and OS.get_name() == "Android":
		_bridge.call("resumeVideo", _surface_id)
	elif _video_player != null:
		_video_player.paused = false


func seek_video_ms(ms: int) -> void:
	if _bridge != null and OS.get_name() == "Android":
		_bridge.call("seekVideoMs", _surface_id, ms)
	elif _video_player != null:
		_video_player.seek(float(ms) / 1000.0)


func stop_video() -> void:
	_video_playing = false
	if _bridge != null and OS.get_name() == "Android":
		_bridge.call("stopVideo", _surface_id)
	_content_mode = ContentMode.IDLE
	_video_url = ""
	_clear_fallback_media()
	_update_toolbar_ui("IDLE", "Video detenido", "Reproducción detenida.")


func open_pdf(file_path: String, title: String = "PDF") -> bool:
	_clear_fallback_media()
	_content_mode = ContentMode.PDF
	_pdf_path = file_path
	_pdf_page = 0
	_pdf_id = "pdf_%d" % get_instance_id()
	_current_title = title if not title.is_empty() else file_path.get_file()
	if _bridge != null and OS.get_name() == "Android":
		var cnt_var: Variant = _bridge.call("openPdf", _pdf_id, file_path)
		_pdf_page_count = maxi(0, int(cnt_var))
		if _pdf_page_count > 0:
			_render_pdf_page_native(0)
			return true
	_pdf_page_count = 1
	if _pdf_page_lbl != null:
		_pdf_page_lbl.text = "Página 1 / 1"
	_update_toolbar_ui("PDF", _current_title, "[color=#e2e8f0]Documento PDF:[/color] %s\n(Renderizado nativo PdfRenderer disponible en PICO/Android)" % file_path)
	return true


func next_pdf_page() -> void:
	if _pdf_page_count <= 0:
		return
	_pdf_page = clampi(_pdf_page + 1, 0, _pdf_page_count - 1)
	if _bridge != null and OS.get_name() == "Android":
		_render_pdf_page_native(_pdf_page)
	elif _pdf_page_lbl != null:
		_pdf_page_lbl.text = "Página %d / %d" % [_pdf_page + 1, _pdf_page_count]


func prev_pdf_page() -> void:
	if _pdf_page_count <= 0:
		return
	_pdf_page = clampi(_pdf_page - 1, 0, _pdf_page_count - 1)
	if _bridge != null and OS.get_name() == "Android":
		_render_pdf_page_native(_pdf_page)
	elif _pdf_page_lbl != null:
		_pdf_page_lbl.text = "Página %d / %d" % [_pdf_page + 1, _pdf_page_count]


func get_pdf_page_count() -> int:
	return _pdf_page_count


func get_current_pdf_page() -> int:
	return _pdf_page


func _render_pdf_page_native(page: int) -> void:
	if _bridge == null or _pdf_id.is_empty():
		return
	var bytes_var: Variant = _bridge.call("renderPdfPagePng", _pdf_id, page, native_surface_size.x)
	if bytes_var is PackedByteArray and (bytes_var as PackedByteArray).size() > 0:
		var img := Image.new()
		if img.load_png_from_buffer(bytes_var as PackedByteArray) == OK:
			_pdf_texture = ImageTexture.create_from_image(img)
			if _pdf_tex_rect != null:
				_pdf_tex_rect.texture = _pdf_texture
			if _pdf_page_lbl != null:
				_pdf_page_lbl.text = "Página %d / %d" % [page + 1, maxi(_pdf_page_count, 1)]
			_update_toolbar_ui("PDF", _current_title, "")


func go_back() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("goBack", _surface_id)
	elif _nav_history.size() > 1:
		_nav_history.pop_back()
		load_url(_nav_history[_nav_history.size() - 1], _current_title)


func go_forward() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("goForward", _surface_id)


func can_go_back() -> bool:
	return _nav_history.size() > 1


func reload() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("reload", _surface_id)
	elif _content_mode == ContentMode.URL and not _target_url.is_empty():
		load_url(_target_url, _current_title)
	elif _content_mode == ContentMode.HTML and not _target_html.is_empty():
		load_html(_target_html, _current_title)


func eval_js(js: String) -> void:
	if _native_attached and _bridge != null:
		_bridge.call("evalJs", _surface_id, js)


## Direct upward scroll for the native WebView (pinch-drag scrolling is
## unreliable on Meta/PICO, so the toolbar exposes explicit buttons).
func scroll_web_up() -> void:
	eval_js("window.scrollBy(0, -%d)" % WEB_SCROLL_STEP_PX)


## Direct downward scroll for the native WebView.
func scroll_web_down() -> void:
	eval_js("window.scrollBy(0, %d)" % WEB_SCROLL_STEP_PX)


func get_current_mode() -> String:
	match _content_mode:
		ContentMode.URL: return "url"
		ContentMode.HTML: return "html"
		ContentMode.VIDEO: return "video"
		ContentMode.PDF: return "pdf"
	return "idle"


func get_current_url() -> String:
	return _target_url


func get_current_title() -> String:
	return _current_title


func is_android_surface_active() -> bool:
	return _native_attached


func set_pinned(pinned: bool) -> void:
	_pinned = pinned
	set_meta("pinned", pinned)
	if _pin_btn != null:
		_pin_btn.text = "Fijado" if pinned else "Fijar"
	pin_toggled.emit(pinned)


func is_pinned() -> bool:
	return _pinned


func set_panel_visible(vis: bool) -> void:
	visible = vis
	if _comp_layer != null:
		_comp_layer.visible = vis
	_sync_panel_colliders(vis)


func _sync_panel_colliders(active: bool) -> void:
	var layer_val: int = 2 if active else 0
	if _fallback_collider != null:
		_fallback_collider.visible = active
		_fallback_collider.collision_layer = layer_val
		_fallback_collider.monitorable = active
	_sync_colliders_enabled()


func _play_video_fallback(url: String) -> void:
	_clear_fallback_media()
	if _fallback_viewport == null or not url.to_lower().ends_with(".ogv"):
		return
	_video_player = VideoStreamPlayer.new()
	var stream := VideoStreamTheora.new()
	stream.file = url
	_video_player.stream = stream
	_video_player.autoplay = true
	_video_player.loop = true
	_video_player.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _fallback_content_root != null:
		_fallback_content_root.add_child(_video_player)


func _clear_fallback_media() -> void:
	if _video_player != null:
		_video_player.stop()
		_video_player.queue_free()
		_video_player = null
	_pdf_texture = null
	if _pdf_tex_rect != null:
		_pdf_tex_rect.texture = null
		_pdf_tex_rect.visible = false


func _release_native_content() -> void:
	if _bridge != null and _native_attached:
		_bridge.call("detachSurface", _surface_id)
		_native_attached = false
	if _bridge != null and not _pdf_id.is_empty():
		_bridge.call("closePdf", _pdf_id)
	_clear_fallback_media()


func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if _comp_layer != null:
			_comp_layer.visible = visible
		if _fallback_collider != null:
			_fallback_collider.visible = visible
			_fallback_collider.collision_layer = 2 if visible else 0
			_fallback_collider.monitorable = visible
	elif what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_release_native_content()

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
signal stow_requested()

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
const ContextOrnamentScript := preload("res://scripts/ui/spatial_context_ornament.gd")
const OverflowMenuScript := preload("res://scripts/ui/spatial_overflow_menu.gd")

## Mode A hand-proximity fade: any hand closer than this to the quad fades it.
const HAND_FADE_RADIUS_M := 0.35
const HAND_FADE_MIN_ALPHA := 0.45
const HAND_FADE_SPEED := 8.0
## Ergonomic floor (px): contextual controls never drop below the project's
## 66 px gaze/pinch target floor.
const TOOLBAR_BUTTON_MIN_H := 66.0
const CONTROL_SEPARATION := 22.0
const ORNAMENT_BOTTOM_MARGIN := 12.0
const OVERFLOW_BOTTOM_MARGIN := 108.0
const WEB_SCROLL_STEP_PX := 280

@export var native_surface_size: Vector2i = Vector2i(1280, 800)
@export var enable_native_surface: bool = true
@export var flip_y: bool = false
@export var auto_load_url: String = ""
@export var composition_mode: CompositionMode = CompositionMode.ALPHA_OVERLAY
## When true, callers may set `panel_size` and `native_surface_size` before
## adding the node to the tree; `_ready()` will not overwrite the size preset.
@export var respect_preconfigured_size: bool = false
## Compact toolbar for smaller project browser windows.
@export var compact_toolbar: bool = false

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
var _surface_poll_cooldown: float = 0.0
var _session_signals_connected: bool = false

var _fallback_viewport: SubViewport = null
var _fallback_surface: MeshInstance3D = null
var _fallback_collider: Area3D = null
var _fallback_content_root: Control = null
var _web_bridge: Node = null
var _video_player: VideoStreamPlayer = null

var _header_title_lbl: Label = null
var _header_row: HBoxContainer = null
var _project_context_strip: PanelContainer = null
var _project_context_label: Label = null
var _project_context_text: String = ""
var _content_margin: MarginContainer = null
var _url_row: HBoxContainer = null
var _url_pill_btn: Button = null
var _url_edit: LineEdit = null
var _go_btn: Button = null
var _toolbar_container: HBoxContainer = null
var _mode_badge_lbl: Label = null
var _status_body_lbl: RichTextLabel = null
var _pdf_tex_rect: TextureRect = null
var _web_tex_rect: TextureRect = null
var _web_texture: ImageTexture = null
var _desktop_web_frame_ready: bool = false
var _desktop_web_loading: bool = false
var _desktop_web_last_error: String = ""
var _desktop_web_retry_count: int = 0
var _desktop_web_retry_timer: float = 0.0
var _desktop_web_last_endpoint: String = ""
var _desktop_web_last_payload: Dictionary = {}
var _desktop_web_focused: bool = false
var _desktop_render_seq: int = 0
var _desktop_web_req: HTTPRequest = null
var _desktop_bridge_url: String = "http://127.0.0.1:4130"
var _pdf_controls_row: HBoxContainer = null
var _pdf_page_lbl: Label = null
var _pdf_prev_btn: Button = null
var _pdf_next_btn: Button = null
var _video_controls_row: HBoxContainer = null
var _overflow_menu: OverflowMenuScript = null
var _back_btn: Button = null
var _forward_btn: Button = null
var _ornament_web: ContextOrnamentScript = null
var _ornament_pdf: ContextOrnamentScript = null
var _ornament_video: ContextOrnamentScript = null
var _context_hover_active: bool = false
var _brief_hover_active: bool = false
var _context_focus_active: bool = false
var _url_editing: bool = false
var _overflow_actions_mode: String = ""
var _last_visibility_mode: int = -1
var _dwell_detail_card: PanelContainer = null
var _dwell_detail_title: Label = null
var _dwell_detail_body: RichTextLabel = null
var _dwell_detail_tween: Tween = null

var _pointer_active: bool = false
var _pointer_pressed: Array[bool] = [false, false]
var _pointer_hovered: Array[bool] = [false, false]
var _scroll_cooldown: Array[float] = [0.0, 0.0]
var _last_uvs: Array[Vector2] = [Vector2(-1.0, -1.0), Vector2(-1.0, -1.0)]
var _active_hand: int = -1

## Hover coalescing: the native WebView receives hover moves (action 5) at
## ~30 Hz and only when the normalized UV actually moved. Press, release, drag
## and enter/exit/cancel transitions always dispatch immediately.
const HOVER_DISPATCH_INTERVAL := 0.033
const HOVER_UV_EPSILON := 0.0015
## Hand-proximity sampling cadence for the mode A fade. The fade alpha itself
## is still interpolated every frame; only the XR hand query is throttled.
const HAND_FADE_SAMPLE_INTERVAL := 0.05
var _hover_dispatch_accum: Array[float] = [0.0, 0.0]
var _last_hover_uv: Array[Vector2] = [Vector2(-2.0, -2.0), Vector2(-2.0, -2.0)]
var _last_pointer_action: Array[int] = [-1, -1]
var _map_panel_meta_cached: String = ""
var _map_panel_flag_cached: bool = false
var _map_panel_flag_computed: bool = false
var _hand_fade_sample_accum: float = HAND_FADE_SAMPLE_INTERVAL
var _hand_fade_target_cached: float = 1.0
var _hand_fade_last_sampled_dist: float = INF
var _nav_history: Array[String] = []
var _panel_alpha: float = 1.0
var _comp_has_opacity: bool = false
var _compact_toolbar: bool = false
var _home_mode: int = -1
var _home_url: String = ""
var _home_html: String = ""
var _home_title: String = ""
var _home_base_url: String = "https://spatial.local/"
var _home_display_url: String = ""
var _forward_history: Array[String] = []
var _navigating_history: bool = false


func _ready() -> void:
	if not respect_preconfigured_size:
		panel_size = Vector2(1.04, 0.68)
	_compact_toolbar = compact_toolbar or native_surface_size.x < 860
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
	viewport.msaa_2d = Viewport.MSAA_DISABLED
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
	frame.add_theme_stylebox_override("panel", ThemeHelperScript.make_glass_style(ThemeHelperScript.SURFACE_MENU, 0.96, 22))
	parent.add_child(frame)

	var margin := MarginContainer.new()
	_content_margin = margin
	var compact: bool = _compact_toolbar
	margin.add_theme_constant_override("margin_left", 10 if compact else 18)
	margin.add_theme_constant_override("margin_right", 10 if compact else 18)
	margin.add_theme_constant_override("margin_top", 6 if compact else 12)
	# Compact project panels (e.g. 560x300) fold the header and URL row so the
	# web/PDF surface keeps >=60% of the panel; the ornament remains an overlay.
	margin.add_theme_constant_override("margin_bottom", 78 if compact else 108)
	frame.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6 if compact else 10)
	margin.add_child(vbox)

	# Compatibility slot for subclasses (SpatialMapLibreWindow) that own their
	# persistent toolbar. Empty for the browser/PDF panel, so it stays hidden.
	_toolbar_container = HBoxContainer.new()
	_toolbar_container.name = "Toolbar"
	_toolbar_container.add_theme_constant_override("separation", int(CONTROL_SEPARATION))
	_toolbar_container.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toolbar_container.visible = false
	vbox.add_child(_toolbar_container)

	# Resting header: title (1 line, trimmed) + PDF page indicator text.
	_header_row = HBoxContainer.new()
	_header_row.name = "HeaderRow"
	_header_row.add_theme_constant_override("separation", 16)
	vbox.add_child(_header_row)

	_header_title_lbl = Label.new()
	_header_title_lbl.name = "HeaderTitle"
	_header_title_lbl.text = _current_title
	_header_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_title_lbl.clip_text = true
	_header_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_header_title_lbl.add_theme_font_size_override("font_size", 18 if compact else 22)
	_header_title_lbl.add_theme_color_override("font_color", ThemeHelperScript.TEXT_PRIMARY)
	_header_row.add_child(_header_title_lbl)

	_pdf_page_lbl = Label.new()
	_pdf_page_lbl.name = "PdfPageLabel"
	_pdf_page_lbl.visible = false
	_pdf_page_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pdf_page_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pdf_page_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pdf_page_lbl.add_theme_font_size_override("font_size", 18)
	_pdf_page_lbl.add_theme_color_override("font_color", ThemeHelperScript.TEXT_SECONDARY)
	_pdf_page_lbl.text = "1 / 1"
	_header_row.add_child(_pdf_page_lbl)

	# Native project-context strip. Works for cross-origin WebViews and PDFs
	# where injecting JS into the page is not possible or desirable.
	_project_context_strip = PanelContainer.new()
	_project_context_strip.name = "ProjectContextStrip"
	_project_context_strip.visible = false
	_project_context_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ctx_style := StyleBoxFlat.new()
	ctx_style.bg_color = Color(0.25, 0.55, 0.62, 0.26)
	ctx_style.border_color = Color(0.55, 0.86, 0.92, 0.42)
	ctx_style.set_border_width_all(1)
	ctx_style.set_corner_radius_all(12)
	ctx_style.content_margin_left = 10.0
	ctx_style.content_margin_right = 10.0
	ctx_style.content_margin_top = 3.0
	ctx_style.content_margin_bottom = 3.0
	_project_context_strip.add_theme_stylebox_override("panel", ctx_style)
	_project_context_label = Label.new()
	_project_context_label.name = "ProjectContextLabel"
	_project_context_label.text = ""
	_project_context_label.clip_text = true
	_project_context_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_project_context_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_project_context_label.add_theme_font_size_override("font_size", 14 if compact else 15)
	_project_context_label.add_theme_color_override("font_color", Color(0.82, 0.96, 1.0, 0.96))
	_project_context_strip.add_child(_project_context_label)
	vbox.add_child(_project_context_strip)

	# URL row: read-only pill (tap to edit) + hidden edit/go controls.
	_url_row = HBoxContainer.new()
	_url_row.name = "UrlRow"
	_url_row.add_theme_constant_override("separation", int(CONTROL_SEPARATION))
	vbox.add_child(_url_row)

	var btn_theme: Theme = ThemeHelperScript.make_button_theme(Color(0.86, 0.90, 0.96, 1.0))

	_url_pill_btn = Button.new()
	_url_pill_btn.name = "UrlPill"
	_url_pill_btn.text = "https://..."
	_url_pill_btn.tooltip_text = "Tocar para editar la URL"
	_url_pill_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_pill_btn.custom_minimum_size = Vector2(220.0, TOOLBAR_BUTTON_MIN_H)
	_url_pill_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_url_pill_btn.clip_text = true
	_url_pill_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_url_pill_btn.focus_mode = Control.FOCUS_ALL
	_url_pill_btn.theme = btn_theme
	_url_pill_btn.add_theme_font_size_override("font_size", 16)
	_url_pill_btn.pressed.connect(_begin_url_edit)
	ThemeHelperScript.enforce_button_ergonomics(_url_pill_btn)
	_url_row.add_child(_url_pill_btn)

	_url_edit = LineEdit.new()
	_url_edit.visible = false
	_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_edit.custom_minimum_size = Vector2(220.0, TOOLBAR_BUTTON_MIN_H)
	_url_edit.placeholder_text = "https://..."
	_url_edit.tooltip_text = "Escribí una URL y presioná Enter"
	_url_edit.text = _target_url
	_url_edit.add_theme_font_size_override("font_size", 16)
	_url_edit.text_submitted.connect(func(_new_url: String) -> void: _navigate_from_url_edit())
	_url_row.add_child(_url_edit)

	_go_btn = _make_browser_button("Ir", "Ir a la URL", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	_go_btn.visible = false
	_go_btn.pressed.connect(_navigate_from_url_edit)
	_url_row.add_child(_go_btn)

	_pdf_tex_rect = TextureRect.new()
	_pdf_tex_rect.visible = false
	_pdf_tex_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pdf_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pdf_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vbox.add_child(_pdf_tex_rect)

	_web_tex_rect = TextureRect.new()
	_web_tex_rect.name = "DesktopWebView"
	_web_tex_rect.visible = false
	_web_tex_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_web_tex_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_web_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_web_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_web_tex_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_web_tex_rect.gui_input.connect(_on_desktop_web_gui_input)
	vbox.add_child(_web_tex_rect)

	_status_body_lbl = RichTextLabel.new()
	_status_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status_body_lbl.bbcode_enabled = true
	_status_body_lbl.selection_enabled = true
	_status_body_lbl.add_theme_font_size_override("normal_font_size", 14 if compact else 16)
	_status_body_lbl.text = "Sin contenido"
	vbox.add_child(_status_body_lbl)

	_build_context_ornaments(parent, btn_theme)
	_refresh_mode_visibility()


func _build_context_ornaments(host: Control, btn_theme: Theme) -> void:
	# Web contextual toolbar: ← → ↻ Ini … (revealed by panel hover/focus).
	var web_row := HBoxContainer.new()
	web_row.name = "WebContextToolbar"
	web_row.add_theme_constant_override("separation", int(CONTROL_SEPARATION))
	web_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_back_btn = _make_browser_button("←", "Atrás", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	_back_btn.pressed.connect(go_back)
	web_row.add_child(_back_btn)
	_forward_btn = _make_browser_button("→", "Adelante", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	_forward_btn.pressed.connect(go_forward)
	web_row.add_child(_forward_btn)
	var reload_btn := _make_browser_button("↻", "Recargar", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	reload_btn.pressed.connect(reload)
	web_row.add_child(reload_btn)
	var home_btn := _make_browser_button("Ini", "Inicio", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	home_btn.pressed.connect(go_home)
	web_row.add_child(home_btn)
	var web_more_btn := _make_browser_button("…", "Más opciones", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	web_more_btn.pressed.connect(_toggle_overflow_menu)
	web_row.add_child(web_more_btn)
	_ornament_web = ContextOrnamentScript.new()
	_ornament_web.configure(host, web_row, ORNAMENT_BOTTOM_MARGIN, true)

	# PDF contextual ornament: ‹ › … (fixed position, opacity reveal only).
	_pdf_controls_row = HBoxContainer.new()
	_pdf_controls_row.name = "PdfControls"
	_pdf_controls_row.visible = false
	_pdf_controls_row.add_theme_constant_override("separation", int(CONTROL_SEPARATION))
	_pdf_controls_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_pdf_prev_btn = _make_browser_button("‹", "Página anterior", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	_pdf_prev_btn.pressed.connect(prev_pdf_page)
	_pdf_controls_row.add_child(_pdf_prev_btn)
	_pdf_next_btn = _make_browser_button("›", "Página siguiente", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	_pdf_next_btn.pressed.connect(next_pdf_page)
	_pdf_controls_row.add_child(_pdf_next_btn)
	var pdf_more_btn := _make_browser_button("…", "Más opciones", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	pdf_more_btn.pressed.connect(_toggle_overflow_menu)
	_pdf_controls_row.add_child(pdf_more_btn)
	_ornament_pdf = ContextOrnamentScript.new()
	_ornament_pdf.configure(host, _pdf_controls_row, ORNAMENT_BOTTOM_MARGIN, true)

	# Video controls keep their explicit buttons but live in the same fixed
	# contextual ornament, above the target floor.
	_video_controls_row = HBoxContainer.new()
	_video_controls_row.name = "VideoControls"
	_video_controls_row.visible = false
	_video_controls_row.add_theme_constant_override("separation", int(CONTROL_SEPARATION))
	_video_controls_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var play_btn := _make_browser_button("▶", "Reanudar", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	play_btn.pressed.connect(resume_video)
	_video_controls_row.add_child(play_btn)
	var pause_btn := _make_browser_button("⏸", "Pausar", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	pause_btn.pressed.connect(pause_video)
	_video_controls_row.add_child(pause_btn)
	var stop_btn := _make_browser_button("■", "Detener", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
	stop_btn.pressed.connect(stop_video)
	_video_controls_row.add_child(stop_btn)
	_ornament_video = ContextOrnamentScript.new()
	_ornament_video.configure(host, _video_controls_row, ORNAMENT_BOTTOM_MARGIN, true)

	_overflow_menu = OverflowMenuScript.new()
	_overflow_menu.configure(host, btn_theme, OVERFLOW_BOTTOM_MARGIN)
	_overflow_menu.opened.connect(_on_overflow_menu_opened)
	_overflow_menu.closed.connect(_on_overflow_menu_closed)
	_build_dwell_detail_card(host, btn_theme)


func _build_dwell_detail_card(host: Control, btn_theme: Theme) -> void:
	if _dwell_detail_card != null:
		return
	var short_panel: bool = native_surface_size.y < 380
	var card := PanelContainer.new()
	card.name = "DwellDetailCard"
	card.z_index = 80
	card.anchor_left = 0.04
	card.anchor_right = 0.96
	card.anchor_top = 0.0
	card.anchor_bottom = 1.0
	card.offset_left = 0.0
	card.offset_right = 0.0
	card.offset_top = 10.0
	card.offset_bottom = -(ORNAMENT_BOTTOM_MARGIN + 96.0)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.modulate.a = 0.0
	card.add_theme_stylebox_override("panel", ThemeHelperScript.make_glass_style(Color(0.086, 0.072, 0.114, 0.96), 0.96, 18 if short_panel else 22))
	host.add_child(card)
	_dwell_detail_card = card

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12 if short_panel else 18)
	margin.add_theme_constant_override("margin_right", 12 if short_panel else 18)
	margin.add_theme_constant_override("margin_top", 8 if short_panel else 14)
	margin.add_theme_constant_override("margin_bottom", 8 if short_panel else 14)
	card.add_child(margin)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4 if short_panel else 8)
	margin.add_child(col)

	var hdr := HBoxContainer.new()
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_theme_constant_override("separation", 8 if short_panel else 10)
	col.add_child(hdr)

	var badge := Label.new()
	badge.text = "Detalle"
	badge.add_theme_font_size_override("font_size", 12) # PICO minimum 12 sp
	badge.add_theme_color_override("font_color", Color(1.0, 0.5412, 0.5961, 1.0))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(badge)

	_dwell_detail_title = Label.new()
	_dwell_detail_title.name = "DwellDetailTitle"
	_dwell_detail_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dwell_detail_title.clip_text = true
	_dwell_detail_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_dwell_detail_title.add_theme_font_size_override("font_size", 15 if short_panel else 19)
	_dwell_detail_title.add_theme_color_override("font_color", ThemeHelperScript.TEXT_PRIMARY)
	hdr.add_child(_dwell_detail_title)

	if short_panel:
		var hint_lbl := Label.new()
		hint_lbl.text = "⋯ para cerrar"
		hint_lbl.add_theme_font_size_override("font_size", 12) # PICO minimum 12 sp
		hint_lbl.add_theme_color_override("font_color", Color(0.51, 0.49, 0.55, 1.0))
		hint_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hdr.add_child(hint_lbl)
	else:
		var close_btn := _make_browser_button("×", "Ocultar detalle", btn_theme, TOOLBAR_BUTTON_MIN_H, TOOLBAR_BUTTON_MIN_H)
		close_btn.pressed.connect(func() -> void: set_detail_expanded(false, "close_card"))
		hdr.add_child(close_btn)

	_dwell_detail_body = RichTextLabel.new()
	_dwell_detail_body.name = "DwellDetailBody"
	_dwell_detail_body.bbcode_enabled = true
	_dwell_detail_body.fit_content = false
	_dwell_detail_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dwell_detail_body.add_theme_font_size_override("normal_font_size", 13 if short_panel else 16)
	_dwell_detail_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_dwell_detail_body)


func _make_browser_button(label_text: String, tooltip_text: String, btn_theme: Theme, width: float, height: float) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.tooltip_text = tooltip_text
	btn.theme = btn_theme
	btn.custom_minimum_size = Vector2(width, height)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_size_override("font_size", 18)
	ThemeHelperScript.enforce_button_ergonomics(btn)
	if not tooltip_text.is_empty():
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return btn


func _begin_url_edit() -> void:
	if _content_mode != ContentMode.URL and _content_mode != ContentMode.HTML:
		return
	_url_editing = true
	_desktop_web_focused = false
	if _url_edit != null:
		_url_edit.text = _target_url
	_refresh_mode_visibility()
	if _url_edit != null:
		_url_edit.grab_focus()
	_sync_comp_layer_visibility_and_rect()


func _finish_url_edit() -> void:
	_url_editing = false
	if _url_edit != null:
		_url_edit.visible = false
		if _url_edit.has_focus():
			_url_edit.release_focus()
	if _go_btn != null:
		_go_btn.visible = false
	if _url_pill_btn != null:
		_url_pill_btn.text = _target_url if not _target_url.is_empty() else "https://..."
	_refresh_mode_visibility()
	_sync_comp_layer_visibility_and_rect()


func _set_url_field_text(value: String) -> void:
	if _url_edit != null:
		_url_edit.text = value
	if _url_pill_btn != null and not _url_editing:
		_url_pill_btn.text = value if not value.is_empty() else "https://..."
		_url_pill_btn.tooltip_text = "Tocar para editar la URL"


func _navigate_from_url_edit() -> void:
	if _url_edit == null:
		return
	var trimmed: String = _url_edit.text.strip_edges()
	if trimmed.is_empty():
		return
	if not trimmed.begins_with("http://") and not trimmed.begins_with("https://"):
		trimmed = "https://" + trimmed
	_finish_url_edit()
	load_url(trimmed)


func _toggle_overflow_menu() -> void:
	if _overflow_menu == null:
		return
	_overflow_menu.toggle()


func _on_overflow_menu_opened() -> void:
	_refresh_context_reveal()
	_sync_comp_layer_visibility_and_rect()


func _on_overflow_menu_closed() -> void:
	_refresh_context_reveal()
	_sync_comp_layer_visibility_and_rect()


func _on_control_focus_entered(button: Button) -> void:
	super._on_control_focus_entered(button)
	_context_focus_active = true
	_refresh_context_reveal()


func _on_control_focus_exited(button: Button) -> void:
	super._on_control_focus_exited(button)
	call_deferred("_refresh_web_focus_active")


func _refresh_web_focus_active() -> void:
	if not is_inside_tree():
		return
	var any_focused := false
	if _fallback_viewport != null and _panel_root != null:
		var owner: Control = _fallback_viewport.gui_get_focus_owner()
		any_focused = owner != null and (owner == _panel_root or _panel_root.is_ancestor_of(owner))
	if any_focused != _context_focus_active:
		_context_focus_active = any_focused
		_refresh_context_reveal()


func _refresh_mode_visibility() -> void:
	if _last_visibility_mode != int(_content_mode):
		_last_visibility_mode = int(_content_mode)
		if _overflow_menu != null and _overflow_menu.is_open():
			_overflow_menu.close()
	var is_pdf: bool = _content_mode == ContentMode.PDF
	var is_web: bool = _content_mode == ContentMode.URL or _content_mode == ContentMode.HTML
	var is_video: bool = _content_mode == ContentMode.VIDEO
	var has_subclass_toolbar: bool = _toolbar_container != null and _toolbar_container.get_child_count() > 0
	# Subclasses (MapLibre) own their persistent toolbar container.
	# Compact panels hide the resting title and fold the URL row into the
	# overflow menu (shown again while editing) to protect web/PDF area.
	if _header_row != null:
		_header_row.visible = not has_subclass_toolbar and not _compact_toolbar
	if _url_row != null:
		_url_row.visible = is_web and not has_subclass_toolbar and (not _compact_toolbar or _url_editing)
	if not is_web or has_subclass_toolbar:
		if _url_editing:
			_finish_url_edit()
		if _url_edit != null and _url_edit.visible:
			_url_edit.visible = false
			if _url_edit.has_focus():
				_url_edit.release_focus()
		if _url_pill_btn != null:
			_url_pill_btn.visible = false
		if _go_btn != null:
			_go_btn.visible = false
	else:
		if _url_pill_btn != null:
			_url_pill_btn.visible = not _url_editing
		if _url_edit != null:
			_url_edit.visible = _url_editing
		if _go_btn != null:
			_go_btn.visible = _url_editing
	if _pdf_page_lbl != null:
		_pdf_page_lbl.visible = is_pdf
	if _toolbar_container != null:
		_toolbar_container.visible = is_web and has_subclass_toolbar
		for child in _toolbar_container.get_children():
			if child is Button:
				ThemeHelperScript.enforce_button_ergonomics(child as Button)
	if _content_margin != null:
		_content_margin.add_theme_constant_override(
			"margin_bottom",
			(6 if _compact_toolbar else 12) if has_subclass_toolbar else (78 if _compact_toolbar else 108)
		)
	if _pdf_controls_row != null:
		_pdf_controls_row.visible = is_pdf
	if _video_controls_row != null:
		_video_controls_row.visible = is_video
	if _ornament_web != null:
		_ornament_web.set_enabled_for_mode(is_web and not has_subclass_toolbar)
	if _ornament_pdf != null:
		_ornament_pdf.set_enabled_for_mode(is_pdf)
	if _ornament_video != null:
		_ornament_video.set_enabled_for_mode(is_video)
	_refresh_context_reveal()
	_sync_comp_layer_visibility_and_rect()


func _refresh_context_reveal() -> void:
	var menu_open: bool = _overflow_menu != null and _overflow_menu.is_open()
	var reveal: bool = _brief_hover_active or _context_focus_active or _url_editing or menu_open
	if _ornament_web != null:
		_ornament_web.set_active(reveal)
	if _ornament_pdf != null:
		_ornament_pdf.set_active(reveal)
	if _ornament_video != null:
		_ornament_video.set_active(reveal)


func _on_bridge_hover_changed(hovering: bool) -> void:
	super._on_bridge_hover_changed(hovering)
	_context_hover_active = hovering
	if not hovering:
		_brief_hover_active = false
	_refresh_context_reveal()


func _on_brief_hover_changed(active: bool) -> void:
	_brief_hover_active = active
	_refresh_context_reveal()


func _uses_inpage_dwell() -> bool:
	return bool(_dwell_metadata.get("inpage_dwell", false)) or _target_html.contains("setDwellExpanded")


func _on_detail_expanded_changed(expanded: bool, reason: String) -> void:
	super._on_detail_expanded_changed(expanded, reason)
	_update_detail_menu_label()
	if _uses_inpage_dwell():
		_set_dwell_card_visible(false)
		var is_pinned: bool = (reason == "focus" or reason == "overflow" or reason == "api" or reason == "page")
		eval_js("window.setDwellExpanded && window.setDwellExpanded(%s, %s);" % [
			"true" if expanded else "false",
			"true" if is_pinned else "false",
		])
		_sync_comp_layer_visibility_and_rect()
		return
	if expanded:
		_populate_dwell_detail_card()
	_set_dwell_card_visible(expanded)
	_sync_comp_layer_visibility_and_rect()


func _set_dwell_card_visible(show: bool) -> void:
	if _dwell_detail_card == null or not is_instance_valid(_dwell_detail_card):
		return
	_dwell_detail_card.mouse_filter = Control.MOUSE_FILTER_STOP if show else Control.MOUSE_FILTER_IGNORE
	if _dwell_detail_body != null and is_instance_valid(_dwell_detail_body):
		_dwell_detail_body.mouse_filter = Control.MOUSE_FILTER_PASS if show else Control.MOUSE_FILTER_IGNORE
	if _dwell_detail_tween != null and _dwell_detail_tween.is_valid():
		_dwell_detail_tween.kill()
	var dur: float = VisionOSMotionScript.anim_sec(0.14)
	if is_inside_tree() and dur > 0.0:
		_dwell_detail_tween = create_tween()
		_dwell_detail_tween.tween_property(_dwell_detail_card, "modulate:a", 1.0 if show else 0.0, dur)
	else:
		_dwell_detail_card.modulate.a = 1.0 if show else 0.0
	_sync_comp_layer_visibility_and_rect()


func _populate_dwell_detail_card() -> void:
	if _dwell_detail_title == null or _dwell_detail_body == null:
		return
	_dwell_detail_title.text = _current_title
	var lines: Array[String] = []
	var kind: String = String(_dwell_metadata.get("kind", "")).to_lower()
	if kind == "chat" or _dwell_metadata.has("messages"):
		var msgs_v: Variant = _dwell_metadata.get("messages", [])
		var msgs: Array = msgs_v if msgs_v is Array else []
		lines.append("[color=#b2acba]Conversación guardada, %d mensajes[/color]" % msgs.size())
		var start_idx: int = maxi(0, msgs.size() - 3)
		for i in range(start_idx, msgs.size()):
			var m_v: Variant = msgs[i]
			if not (m_v is Dictionary):
				continue
			var m: Dictionary = m_v as Dictionary
			var role: String = "Vos" if String(m.get("role", "me")).to_lower() == "me" else "Inmobiliaria"
			var mtxt: String = String(m.get("text", "")).replace("[", "(").replace("]", ")")
			lines.append("[b]%s:[/b] %s" % [role, mtxt])
	elif _content_mode == ContentMode.PDF or kind == "pdf":
		var fname: String = String(_dwell_metadata.get("path", _pdf_path)).get_file()
		lines.append("[b]Archivo:[/b] %s" % (fname if not fname.is_empty() else "—"))
		lines.append("[b]Página:[/b] %d / %d" % [clampi(_pdf_page + 1, 1, maxi(_pdf_page_count, 1)), maxi(_pdf_page_count, 1)])
		var notes: String = String(_dwell_metadata.get("notes", "")).strip_edges()
		if not notes.is_empty():
			lines.append("\n[color=#b2acba]%s[/color]" % notes.replace("[", "(").replace("]", ")"))
	elif kind == "quick_look":
		for key_label in [["category", "Tipo"], ["path", "Ruta"], ["size", "Tamaño"], ["summary", "Detalle"]]:
			var val: String = String(_dwell_metadata.get(key_label[0], "")).strip_edges()
			if not val.is_empty():
				lines.append("[b]%s:[/b] %s" % [key_label[1], val.replace("[", "(").replace("]", ")")])
	else:
		var u: String = String(_dwell_metadata.get("url", _target_url)).strip_edges()
		if not u.is_empty():
			lines.append("[b]URL:[/b] %s" % u.replace("[", "(").replace("]", ")"))
		lines.append("[b]Fijado:[/b] %s" % ("Sí" if _pinned else "No"))
		lines.append("[b]Historial:[/b] %d" % _nav_history.size())
		var photos_v: Variant = _dwell_metadata.get("photos", [])
		if photos_v is Array and not (photos_v as Array).is_empty():
			lines.append("[b]Fotos vinculadas:[/b] %d" % (photos_v as Array).size())
		var summary_txt: String = String(_dwell_metadata.get("summary", "")).strip_edges()
		if not summary_txt.is_empty():
			lines.append("\n[color=#b2acba]%s[/color]" % summary_txt.replace("[", "(").replace("]", ")"))
	_dwell_detail_body.text = "\n".join(lines) if not lines.is_empty() else "[color=#9A94A6]Sin metadatos adicionales.[/color]"


func _update_detail_menu_label() -> void:
	if _overflow_menu != null and _overflow_menu.has_item("toggle_detail"):
		_overflow_menu.set_item_label("toggle_detail", "Ocultar detalle" if is_detail_expanded() else "Ver detalle")


func _update_nav_button_states() -> void:
	var can_back: bool = can_go_back()
	var can_fwd: bool = can_go_forward()
	if _back_btn != null and is_instance_valid(_back_btn):
		_back_btn.disabled = not can_back
		_back_btn.tooltip_text = "Atrás" if can_back else "Sin historial hacia atrás"
	if _forward_btn != null and is_instance_valid(_forward_btn):
		_forward_btn.disabled = not can_fwd
		_forward_btn.tooltip_text = "Adelante" if can_fwd else "Sin historial hacia adelante"


func _update_pdf_nav_states() -> void:
	if _pdf_prev_btn != null and is_instance_valid(_pdf_prev_btn):
		_pdf_prev_btn.disabled = _pdf_page <= 0
	if _pdf_next_btn != null and is_instance_valid(_pdf_next_btn):
		_pdf_next_btn.disabled = _pdf_page >= maxi(_pdf_page_count - 1, 0)


func _update_pdf_page_label() -> void:
	if _pdf_page_lbl == null:
		return
	var total: int = maxi(_pdf_page_count, 1)
	var current: int = clampi(_pdf_page + 1, 1, total)
	_pdf_page_lbl.text = "%d / %d" % [current, total]


func _update_pin_menu_label() -> void:
	if _overflow_menu == null:
		return
	if _overflow_menu.has_item("pin"):
		_overflow_menu.set_item_label("pin", "Fijado" if _pinned else "Fijar")


func _refresh_overflow_actions(mode_tag: String) -> void:
	if _overflow_menu == null:
		return
	if _overflow_actions_mode == mode_tag:
		_update_pin_menu_label()
		return
	_overflow_actions_mode = mode_tag
	_overflow_menu.clear_items()
	if _overflow_menu.is_open():
		_overflow_menu.close()
	match _content_mode:
		ContentMode.URL, ContentMode.HTML:
			if _compact_toolbar:
				_overflow_menu.add_item("edit_url", "Editar URL", _begin_url_edit)
			_overflow_menu.add_item("pin", "Fijar", func() -> void: set_pinned(not _pinned))
			_overflow_menu.add_item("scroll_up", "Subir página", scroll_web_up)
			_overflow_menu.add_item("scroll_down", "Bajar página", scroll_web_down)
			_overflow_menu.add_item("reload", "Recargar", reload)
			_overflow_menu.add_item("home", "Inicio", go_home)
			_overflow_menu.add_item("toggle_detail", "Ver detalle", func() -> void: set_detail_expanded(not is_detail_expanded(), "overflow"))
			_overflow_menu.add_item("stow", "Guardar en bandeja", func() -> void: stow_requested.emit())
			_overflow_menu.add_item("close", "Cerrar", request_close)
		ContentMode.PDF:
			_overflow_menu.add_item("toggle_detail", "Ver detalle", func() -> void: set_detail_expanded(not is_detail_expanded(), "overflow"))
			_overflow_menu.add_item("stow", "Guardar en bandeja", func() -> void: stow_requested.emit())
			_overflow_menu.add_item("close", "Cerrar", request_close)
		ContentMode.VIDEO:
			_overflow_menu.add_item("stop_video", "Detener", stop_video)
			_overflow_menu.add_item("stow", "Guardar en bandeja", func() -> void: stow_requested.emit())
			_overflow_menu.add_item("close", "Cerrar", request_close)
		_:
			_overflow_menu.add_item("close", "Cerrar", request_close)
	_update_pin_menu_label()
	_update_detail_menu_label()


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
	_comp_layer.set("quad_size", Vector2(panel_size.x * 0.94, panel_size.y * 0.64))
	_comp_layer.position = Vector3(0.0, -panel_size.y * 0.02, 0.006)
	_comp_layer.set("use_android_surface", true)
	_comp_layer.set("android_surface_size", native_surface_size)
	_apply_runtime_vertical_flip()
	_comp_layer.visible = false
	_comp_has_opacity = _has_named_property(_comp_layer, "opacity")
	_apply_composition_mode()
	add_child(_comp_layer)
	_sync_comp_layer_visibility_and_rect()

	var xr_interface: XRInterface = XRServer.find_interface("OpenXR")
	if xr_interface != null:
		if not _session_signals_connected:
			if xr_interface.has_signal("session_begun") and not xr_interface.is_connected("session_begun", _on_session_begun):
				xr_interface.connect("session_begun", _on_session_begun)
			if xr_interface.has_signal("session_visible") and not xr_interface.is_connected("session_visible", _on_session_begun):
				xr_interface.connect("session_visible", _on_session_begun)
			_session_signals_connected = true
		if xr_interface.is_initialized():
			_on_session_begun()
		else:
			_waiting_for_session = true


func _apply_runtime_vertical_flip() -> void:
	if _comp_layer == null:
		return
	var prop_name := "XR_FB_composition_layer_image_layout/vertical_flip"
	if not _has_named_property(_comp_layer, prop_name):
		return
	var driver := RenderingServer.get_current_rendering_driver_name().to_lower()
	var is_vulkan := driver.contains("vulkan")
	var should_flip := (OS.get_name() == "Android" and is_vulkan) or flip_y
	_comp_layer.set(prop_name, should_flip)


func set_culling_suspended(suspended: bool) -> void:
	super.set_culling_suspended(suspended)
	_sync_comp_layer_visibility_and_rect()


func _sync_comp_layer_visibility_and_rect() -> void:
	if _comp_layer == null or not is_instance_valid(_comp_layer):
		return
	var menu_open: bool = _overflow_menu != null and _overflow_menu.is_open()
	var dwell_overlay_open: bool = is_detail_expanded() and not _uses_inpage_dwell()
	var mode_allowed: bool = _content_mode == ContentMode.URL or _content_mode == ContentMode.HTML or _content_mode == ContentMode.VIDEO
	var should_show: bool = visible and _native_attached and mode_allowed and (not menu_open) and (not _url_editing) and (not dwell_overlay_open) and (not _culling_suspended)
	_comp_layer.visible = should_show
	var q_size := Vector2(panel_size.x * 0.94, panel_size.y * 0.64)
	var q_pos := Vector3(0.0, -panel_size.y * 0.02, 0.006)
	if _web_tex_rect != null and is_instance_valid(_web_tex_rect) and _fallback_viewport != null:
		var vp_sz := Vector2(_fallback_viewport.size)
		var r := _web_tex_rect.get_global_rect()
		if vp_sz.x > 1.0 and vp_sz.y > 1.0 and r.size.x > 16.0 and r.size.y > 16.0:
			var nx0 := clampf(r.position.x / vp_sz.x, 0.0, 1.0)
			var ny0 := clampf(r.position.y / vp_sz.y, 0.0, 1.0)
			var nx1 := clampf((r.position.x + r.size.x) / vp_sz.x, 0.0, 1.0)
			var ny1 := clampf((r.position.y + r.size.y) / vp_sz.y, 0.0, 1.0)
			q_size = Vector2(maxf(0.1, (nx1 - nx0) * panel_size.x), maxf(0.1, (ny1 - ny0) * panel_size.y))
			var cx := ((nx0 + nx1) * 0.5 - 0.5) * panel_size.x
			var cy := (0.5 - (ny0 + ny1) * 0.5) * panel_size.y
			q_pos = Vector3(cx, cy, 0.006)
	_comp_layer.set("quad_size", q_size)
	_comp_layer.position = q_pos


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
	_surface_poll_cooldown = 0.0
	_poll_android_surface()


func _setup_kotlin_bridge() -> void:
	if OS.get_name() != "Android":
		return
	var wrapped: Variant = JavaClassWrapper.wrap("com.godot.game.SpatialAndroidSurfaceBridge")
	if wrapped is Object:
		_bridge = wrapped as Object


func _poll_android_surface() -> void:
	if _comp_layer == null or _android_surface != null or _content_mode == ContentMode.PDF:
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
		_sync_comp_layer_visibility_and_rect()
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


func _panel_requests_continuous_render() -> bool:
	# Only live content keeps the web viewport on every frame. Idle native /
	# static panels fall back to the base panel's throttled refresh pulse.
	if _video_player != null and not _video_player.paused:
		return true
	if _desktop_web_loading:
		return true
	if _overflow_menu != null and _overflow_menu.is_open():
		return true
	if _url_editing or _context_hover_active or _brief_hover_active:
		return true
	return false


func _process(delta: float) -> void:
	super._process(delta)
	if not visible:
		return
	_scroll_cooldown[0] = maxf(0.0, _scroll_cooldown[0] - delta)
	_scroll_cooldown[1] = maxf(0.0, _scroll_cooldown[1] - delta)
	if _desktop_web_retry_timer > 0.0:
		_desktop_web_retry_timer -= delta
		if _desktop_web_retry_timer <= 0.0 and not _desktop_web_last_endpoint.is_empty():
			_request_desktop_web_render(_desktop_web_last_endpoint, _desktop_web_last_payload, true)
	_process_hand_alpha_fade(delta)
	if _comp_layer != null and _android_surface == null and _content_mode != ContentMode.PDF:
		if _surface_poll_attempts < 120:
			_poll_android_surface()
		else:
			_surface_poll_cooldown -= delta
			if _surface_poll_cooldown <= 0.0:
				_surface_poll_cooldown = 0.25
				_poll_android_surface()
	if _native_attached:
		_process_native_pointers(delta)
		_poll_web_events()


## Mode A only: when a hand pokes through the quad the surface fades down
## (0.45..1.0) instead of hiding the real hand behind virtual pixels.
##
## The XR hand-proximity query is throttled to ~20 Hz; only the alpha lerp runs
## every frame so the fade still converges smoothly between samples.
func _process_hand_alpha_fade(delta: float) -> void:
	if composition_mode != CompositionMode.ALPHA_OVERLAY or _xr_manager == null:
		if _panel_alpha < 0.999:
			_apply_panel_alpha(1.0)
		_hand_fade_sample_accum = HAND_FADE_SAMPLE_INTERVAL
		return
	var hand_dist: float = _closest_front_hand_distance_throttled(delta)
	var target: float = 1.0
	if hand_dist < HAND_FADE_RADIUS_M:
		var t: float = clampf(hand_dist / HAND_FADE_RADIUS_M, 0.0, 1.0)
		target = lerpf(HAND_FADE_MIN_ALPHA, 1.0, t)
	_hand_fade_target_cached = target
	var next_alpha: float = lerpf(_panel_alpha, target, clampf(delta * HAND_FADE_SPEED, 0.0, 1.0))
	if absf(next_alpha - _panel_alpha) < 0.001:
		return
	_apply_panel_alpha(next_alpha)


## Smallest distance from any tracked hand to the quad's front face, or INF
## when no hand is in front of (and within) the panel bounds.
## Samples only every HAND_FADE_SAMPLE_INTERVAL seconds; between samples it
## returns the cached distance so callers can still lerp alpha each frame.
func _closest_front_hand_distance_throttled(delta: float) -> float:
	if _xr_manager == null:
		return INF
	_hand_fade_sample_accum += delta
	if _hand_fade_sample_accum < HAND_FADE_SAMPLE_INTERVAL:
		var dist: float = _hand_fade_last_sampled_dist
		return dist if (not is_inf(dist) and not is_nan(dist)) else INF
	_hand_fade_sample_accum = 0.0
	var dist: float = _closest_front_hand_distance_raw()
	_hand_fade_last_sampled_dist = dist
	return dist


func _closest_front_hand_distance_raw() -> float:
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
		if (is_inf(hand_pos.x) or is_nan(hand_pos.x) or is_inf(hand_pos.y) or is_nan(hand_pos.y) or is_inf(hand_pos.z) or is_nan(hand_pos.z)) and _xr_manager.has_method("get_hand_grab_point"):
			var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
			if bool(grab_info.get("active", false)):
				hand_pos = grab_info.get("position", Vector3.ZERO)
		if is_inf(hand_pos.x) or is_nan(hand_pos.x) or is_inf(hand_pos.y) or is_nan(hand_pos.y) or is_inf(hand_pos.z) or is_nan(hand_pos.z):
			continue
		var local_pos: Vector3 = to_local(hand_pos)
		if local_pos.z <= 0.0 or local_pos.z >= HAND_FADE_RADIUS_M:
			continue
		if absf(local_pos.x) > half_w or absf(local_pos.y) > half_h:
			continue
		best = minf(best, local_pos.z)
	return best


func _apply_panel_alpha(alpha: float) -> void:
	# alpha is the hand-proximity fade alpha (HAND_FADE_MIN_ALPHA..1.0)
	# Effective alpha combines MR safeguard alpha multiplicatively
	var clamped: float = clampf(alpha, HAND_FADE_MIN_ALPHA, 1.0)
	_panel_alpha = clamped
	var effective_alpha: float = clampf(_panel_alpha * _mr_safeguard_alpha, 0.05, 1.0)
	if _fallback_surface != null and _fallback_surface.material_override is StandardMaterial3D:
		var mat := _fallback_surface.material_override as StandardMaterial3D
		var base := mat.albedo_color
		mat.albedo_color = Color(base.r, base.g, base.b, effective_alpha)
	if _comp_layer != null and _comp_has_opacity:
		_comp_layer.set("opacity", effective_alpha)


## MR Safeguard visual alpha (clamped 0.05..1.0)
## Combines multiplicatively with _panel_alpha (hand fade) for effective alpha.
func set_mr_safeguard_alpha(alpha: float) -> void:
	var clamped := clampf(alpha, 0.05, 1.0)
	if is_equal_approx(_mr_safeguard_alpha, clamped):
		return
	_mr_safeguard_alpha = clamped
	# Re-apply effective alpha without breaking existing hand fade
	_apply_panel_alpha(_panel_alpha)


func get_mr_safeguard_alpha() -> float:
	return _mr_safeguard_alpha


func _process_native_pointers(delta: float = -1.0) -> void:
	var dt: float = delta if delta >= 0.0 else get_process_delta_time()
	if _xr_manager == null or _comp_layer == null or not _comp_layer.visible:
		return
	# When the viewport bridge owns a two-hand map gesture (zoom/pitch), cancel
	# any single-finger WebView touch so both hands never fight on pointer id 0.
	if _web_bridge != null and bool(_web_bridge.get("_map_gesture_active")):
		for h_cancel: int in [0, 1]:
			if _pointer_pressed[h_cancel]:
				_pointer_pressed[h_cancel] = false
				var c_uv: Vector2 = _last_uvs[h_cancel]
				_dispatch_pointer(c_uv.x, c_uv.y, 7)
				_last_pointer_action[h_cancel] = 7
			if _pointer_hovered[h_cancel]:
				_pointer_hovered[h_cancel] = false
				var ch_uv: Vector2 = _last_uvs[h_cancel]
				_dispatch_pointer(ch_uv.x, ch_uv.y, 6)
				_last_pointer_action[h_cancel] = 6
				_last_hover_uv[h_cancel] = ch_uv
		return
	var is_map_panel: bool = _is_map_panel_cached()
	for hand: int in [0, 1]:
		var owned_pinch: bool = _xr_manager.has_method("get_pinch_owner") and _xr_manager.call("get_pinch_owner", hand) != null
		var trigger: bool = (not owned_pinch) and _xr_manager.is_trigger_pressed(hand)
		# Bare hands normally require the armed pointer, except map panels allow
		# relaxed one-hand pinch panning when aim is valid and unobstructed.
		var allow_map_unarmed: bool = is_map_panel \
			and (not owned_pinch) \
			and trigger \
			and (not _xr_manager.has_method("has_valid_aim") or bool(_xr_manager.call("has_valid_aim", hand))) \
			and (not _xr_manager.has_method("is_hand_in_rest_zone") or not bool(_xr_manager.call("is_hand_in_rest_zone", hand))) \
			and (not _xr_manager.has_method("is_hand_occluded_by_other") or not bool(_xr_manager.call("is_hand_occluded_by_other", hand)))
		if _xr_manager.is_using_bare_hand(hand) and _xr_manager.has_method("is_hand_pointer_armed") and not bool(_xr_manager.call("is_hand_pointer_armed", hand)) and not allow_map_unarmed:
			if _pointer_pressed[hand]:
				_pointer_pressed[hand] = false
				var rel_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(rel_uv.x, rel_uv.y, 7)
				_last_pointer_action[hand] = 7
			if _pointer_hovered[hand]:
				_pointer_hovered[hand] = false
				var h_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(h_uv.x, h_uv.y, 6)
				_last_pointer_action[hand] = 6
				_last_hover_uv[hand] = h_uv
				_hover_dispatch_accum[hand] = HOVER_DISPATCH_INTERVAL
			continue
		var trigger_just: bool = (not owned_pinch) and (_xr_manager.is_trigger_just_pressed(hand) if _xr_manager.has_method("is_trigger_just_pressed") else trigger)
		var was_pressed: bool = _pointer_pressed[hand]
		var origin: Vector3 = _xr_manager.get_aim_origin(hand)
		var direction: Vector3 = _xr_manager.get_aim_direction(hand)
		if direction.length_squared() < 0.0001:
			if was_pressed:
				_pointer_pressed[hand] = false
				var prev_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(prev_uv.x, prev_uv.y, 7)
				_last_pointer_action[hand] = 7
			if _pointer_hovered[hand]:
				_pointer_hovered[hand] = false
				var prev_h_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(prev_h_uv.x, prev_h_uv.y, 6)
				_last_pointer_action[hand] = 6
				_last_hover_uv[hand] = prev_h_uv
				_hover_dispatch_accum[hand] = HOVER_DISPATCH_INTERVAL
			continue
		var uv: Vector2 = _intersect_composition_layer(origin, direction)
		if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
			if was_pressed:
				_pointer_pressed[hand] = false
				var out_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(out_uv.x, out_uv.y, 7)
				_last_pointer_action[hand] = 7
			if _pointer_hovered[hand]:
				_pointer_hovered[hand] = false
				var out_h_uv: Vector2 = _last_uvs[hand]
				_dispatch_pointer(out_h_uv.x, out_h_uv.y, 6)
				_last_pointer_action[hand] = 6
				_last_hover_uv[hand] = out_h_uv
				_hover_dispatch_accum[hand] = HOVER_DISPATCH_INTERVAL
			continue
		_last_uvs[hand] = uv
		_active_hand = hand
		if trigger_just and not was_pressed:
			# Hover must be established before press so clicks land on the
			# hovered control (press reuses the same UV).
			_pointer_hovered[hand] = false
			_pointer_pressed[hand] = true
			_dispatch_pointer(uv.x, uv.y, 0)
			_last_pointer_action[hand] = 0
			_last_hover_uv[hand] = uv
			_hover_dispatch_accum[hand] = HOVER_DISPATCH_INTERVAL
			_pointer_active = true
		elif not trigger and was_pressed:
			_pointer_pressed[hand] = false
			_dispatch_pointer(uv.x, uv.y, 1)
			_last_pointer_action[hand] = 1
			_last_hover_uv[hand] = uv
			_hover_dispatch_accum[hand] = HOVER_DISPATCH_INTERVAL
			_pointer_active = true
		elif was_pressed:
			_dispatch_pointer(uv.x, uv.y, 2)
			_last_pointer_action[hand] = 2
			_last_hover_uv[hand] = uv
			_pointer_active = true
		else:
			var was_hovered: bool = _pointer_hovered[hand]
			_pointer_hovered[hand] = true
			var dispatch_hover: bool = false
			if not was_hovered:
				# Enter transition: always dispatch so the WebView opens the
				# hover state (Kotlin emits HOVER_ENTER on the first action 5).
				dispatch_hover = true
				_hover_dispatch_accum[hand] = 0.0
			else:
				_hover_dispatch_accum[hand] += dt
				if _hover_dispatch_accum[hand] >= HOVER_DISPATCH_INTERVAL \
						and uv.distance_squared_to(_last_hover_uv[hand]) >= (HOVER_UV_EPSILON * HOVER_UV_EPSILON):
					dispatch_hover = true
					_hover_dispatch_accum[hand] = 0.0
			if dispatch_hover:
				_dispatch_pointer(uv.x, uv.y, 5)
				_last_pointer_action[hand] = 5
				_last_hover_uv[hand] = uv
		if _scroll_cooldown[hand] <= 0.0 and _xr_manager.has_method("get_thumbstick"):
			var stick: Vector2 = _xr_manager.call("get_thumbstick", hand)
			if absf(stick.y) > 0.25 or absf(stick.x) > 0.25:
				_scroll_cooldown[hand] = 0.06
				if _bridge != null:
					_bridge.call("dispatchScroll", _surface_id, uv.x, uv.y, -stick.x * 0.6, stick.y * 0.6)


func _is_map_panel_cached() -> bool:
	# Lazily computed once; map meta is set at panel spawn and is not expected
	# to change mid-life, so this avoids per-frame meta/signal lookups.
	if _map_panel_meta_cached.is_empty() and not _map_panel_flag_computed:
		_map_panel_flag_computed = true
		var mt: String = ""
		if has_meta("project_item_type"):
			mt = String(get_meta("project_item_type")).strip_edges().to_lower()
		_map_panel_meta_cached = mt
		_map_panel_flag_cached = (mt == "map") or has_signal("diorama_requested")
	return _map_panel_flag_cached


## Reset any per-pointer cached hover/dispatch state when the pointer leaves,
## the panel is hidden, or the content is released, so no hover stays stuck.
func _reset_pointer_cache(hand: int) -> void:
	if _pointer_pressed[hand]:
		_pointer_pressed[hand] = false
		_dispatch_pointer(_last_uvs[hand].x, _last_uvs[hand].y, 7)
		_last_pointer_action[hand] = 7
	if _pointer_hovered[hand]:
		_pointer_hovered[hand] = false
		_dispatch_pointer(_last_uvs[hand].x, _last_uvs[hand].y, 6)
		_last_pointer_action[hand] = 6
		_last_hover_uv[hand] = _last_uvs[hand]
	_hover_dispatch_accum[hand] = HOVER_DISPATCH_INTERVAL
	_last_uvs[hand] = Vector2(-1.0, -1.0)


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
		var etype: String = str(ev.get("type", "")).strip_edges().to_lower()
		web_event_received.emit(ev)
		if etype == "url_changed":
			var new_url: String = str(ev.get("url", ""))
			if not new_url.is_empty():
				var is_internal: bool = new_url.begins_with("https://spatial.local") or new_url.begins_with("about:blank") or new_url.begins_with("data:")
				if _content_mode == ContentMode.HTML and is_internal:
					pass
				else:
					if _content_mode == ContentMode.HTML:
						_content_mode = ContentMode.URL
						_refresh_mode_visibility()
					_target_url = new_url
					_set_url_field_text(new_url)
					_update_nav_button_states()
					url_changed.emit(new_url)
		elif etype == "page_loaded":
			var loaded_url: String = str(ev.get("url", ""))
			if not loaded_url.is_empty() and not loaded_url.begins_with("https://spatial.local"):
				_target_url = loaded_url
				_set_url_field_text(loaded_url)
			var loaded_title: String = str(ev.get("title", "")).strip_edges()
			if not loaded_title.is_empty():
				_current_title = loaded_title
				if _header_title_lbl != null:
					_header_title_lbl.text = loaded_title
			if _mode_badge_lbl != null and _mode_badge_lbl.visible:
				_mode_badge_lbl.text = "Web"
		elif etype == "page_error":
			var desc := str(ev.get("description", "")).strip_edges()
			if not desc.is_empty():
				_desktop_web_last_error = desc
			if _mode_badge_lbl != null and _mode_badge_lbl.visible:
				_mode_badge_lbl.text = "Error"


func _intersect_composition_layer(origin: Vector3, direction: Vector3) -> Vector2:
	if _comp_layer == null or not _comp_layer.has_method("intersects_ray"):
		return Vector2(-1.0, -1.0)
	var uv_var: Variant = _comp_layer.call("intersects_ray", origin, direction)
	if uv_var is Vector2:
		return uv_var as Vector2
	return Vector2(-1.0, -1.0)


func _mode_badge_display(mode_tag: String) -> String:
	match mode_tag:
		"WEB":
			return "Web"
		"HTML":
			return "HTML"
		"VIDEO":
			return "Video"
		"PDF":
			return "PDF"
		"ERROR":
			return "Error"
		_:
			return mode_tag.capitalize()


func _update_toolbar_ui(mode_tag: String, title_text: String, body_bbcode: String) -> void:
	if _mode_badge_lbl != null:
		_mode_badge_lbl.text = _mode_badge_display(mode_tag)
	if _header_title_lbl != null:
		_header_title_lbl.text = title_text
	var is_web_mode: bool = _content_mode == ContentMode.URL or _content_mode == ContentMode.HTML
	if is_web_mode and not _target_url.is_empty():
		_set_url_field_text(_target_url)
	_refresh_mode_visibility()
	_update_nav_button_states()
	_update_pdf_nav_states()
	_update_pdf_page_label()
	_refresh_overflow_actions(mode_tag)
	if _pdf_tex_rect != null:
		_pdf_tex_rect.visible = (_content_mode == ContentMode.PDF and _pdf_texture != null)
	if _web_tex_rect != null:
		_web_tex_rect.visible = (not _native_attached) and _desktop_web_frame_ready and (_content_mode == ContentMode.URL or _content_mode == ContentMode.HTML)
	if _status_body_lbl != null:
		var hide_for_native: bool = _native_attached and (_content_mode == ContentMode.URL or _content_mode == ContentMode.HTML or _content_mode == ContentMode.VIDEO)
		var hide_for_desktop_web: bool = _desktop_web_frame_ready and (_content_mode == ContentMode.URL or _content_mode == ContentMode.HTML)
		_status_body_lbl.visible = (not hide_for_native) and (not hide_for_desktop_web) and not (_content_mode == ContentMode.PDF and _pdf_texture != null)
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


static func _extract_host(url: String) -> String:
	var s := url.strip_edges()
	var scheme_idx := s.find("://")
	if scheme_idx >= 0:
		s = s.substr(scheme_idx + 3)
	var slash_idx := s.find("/")
	if slash_idx >= 0:
		s = s.substr(0, slash_idx)
	return s if not s.is_empty() else url


func load_url(url: String, title: String = "") -> void:
	_clear_fallback_media()
	_surface_poll_attempts = 0
	_surface_poll_cooldown = 0.0
	_desktop_web_retry_count = 0
	_desktop_web_retry_timer = 0.0
	_desktop_web_last_error = ""
	if _home_mode < 0:
		_home_mode = ContentMode.URL
		_home_url = url
		_home_title = title if not title.is_empty() else url
	_content_mode = ContentMode.URL
	_target_url = url
	_current_title = title if not title.is_empty() else url
	if not _navigating_history:
		_forward_history.clear()
	if _nav_history.is_empty() or _nav_history[_nav_history.size() - 1] != url:
		_nav_history.append(url)
	var desktop_msg := "Cargando %s..." % _extract_host(url) if _should_use_desktop_web_render() else "Vista previa desktop / fallback lista."
	_update_toolbar_ui("WEB", _current_title, "[color=#e2e8f0]URL:[/color] %s\n\n%s" % [
		url,
		"Renderizado nativo OpenXR WebView activo." if _native_attached else desktop_msg,
	])
	_set_url_field_text(url)
	url_changed.emit(url)
	if _native_attached and _bridge != null:
		_bridge.call("loadUrl", _surface_id, url)
	elif _should_use_desktop_web_render():
		_desktop_web_frame_ready = false
		_desktop_web_loading = true
		_request_desktop_web_render("/web-render/open", {
			"id": _surface_id,
			"url": url,
			"width": clampi(native_surface_size.x, 480, 1280),
			"height": clampi(native_surface_size.y, 320, 900),
		})


func set_html(html: String) -> void:
	load_html(html)


func load_html(html: String, title: String = "HTML Preview", base_url: String = "https://spatial.local/") -> void:
	_clear_fallback_media()
	_surface_poll_attempts = 0
	_surface_poll_cooldown = 0.0
	_desktop_web_retry_count = 0
	_desktop_web_retry_timer = 0.0
	_desktop_web_last_error = ""
	if _home_mode < 0:
		_home_mode = ContentMode.HTML
		_home_html = html
		_home_title = title
		_home_base_url = base_url
	_content_mode = ContentMode.HTML
	_target_html = html
	if _home_mode == ContentMode.HTML and not _home_display_url.is_empty():
		_target_url = _home_display_url
	_current_title = title
	var snippet: String = html.strip_edges().substr(0, 600).replace("[", "(").replace("]", ")")
	_update_toolbar_ui("HTML", title, "[color=#e2e8f0]HTML / WebGL interactivo[/color]\n[color=#a7b0bf]%s[/color]\n\n[code]%s[/code]" % [base_url, snippet])
	if _native_attached and _bridge != null:
		_bridge.call("loadHtml", _surface_id, html, base_url)
	elif _should_use_desktop_web_render():
		_desktop_web_frame_ready = false
		_desktop_web_loading = true
		_request_desktop_web_render("/web-render/open", {
			"id": _surface_id,
			"html": html,
			"width": clampi(native_surface_size.x, 480, 1280),
			"height": clampi(native_surface_size.y, 320, 900),
		})


## Shows a URL-like label in the toolbar (useful for local HTML project pages
## loaded through load_html()).
func set_display_url(display_url: String) -> void:
	_target_url = display_url
	if _content_mode == ContentMode.HTML or _home_mode == ContentMode.HTML:
		_home_display_url = display_url
	_set_url_field_text(display_url)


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
			_update_toolbar_ui("PDF", _current_title, "")
			return true
	_pdf_page_count = 1
	_update_pdf_page_label()
	_update_toolbar_ui("PDF", _current_title, "[color=#e2e8f0]Documento PDF:[/color] %s\n(Renderizado nativo PdfRenderer disponible en PICO/Android)" % file_path)
	return true


func next_pdf_page() -> void:
	if _pdf_page_count <= 0:
		return
	_pdf_page = clampi(_pdf_page + 1, 0, _pdf_page_count - 1)
	_update_pdf_page_label()
	_update_pdf_nav_states()
	if _bridge != null and OS.get_name() == "Android":
		_render_pdf_page_native(_pdf_page)


func prev_pdf_page() -> void:
	if _pdf_page_count <= 0:
		return
	_pdf_page = clampi(_pdf_page - 1, 0, _pdf_page_count - 1)
	_update_pdf_page_label()
	_update_pdf_nav_states()
	if _bridge != null and OS.get_name() == "Android":
		_render_pdf_page_native(_pdf_page)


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
			_update_pdf_page_label()
			_update_toolbar_ui("PDF", _current_title, "")


func go_back() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("goBack", _surface_id)
	elif _should_use_desktop_web_render() and _desktop_web_frame_ready:
		if _nav_history.size() > 1:
			var cur_u: String = _nav_history.pop_back()
			_forward_history.append(cur_u)
			_target_url = _nav_history[_nav_history.size() - 1]
			_set_url_field_text(_target_url)
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "back"})
	elif _nav_history.size() > 1:
		var current: String = _nav_history.pop_back()
		_forward_history.append(current)
		var prev_url: String = _nav_history[_nav_history.size() - 1]
		_navigating_history = true
		load_url(prev_url, _current_title)
		_navigating_history = false
	_update_nav_button_states()


func go_forward() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("goForward", _surface_id)
	elif _should_use_desktop_web_render() and _desktop_web_frame_ready:
		if not _forward_history.is_empty():
			_target_url = _forward_history.pop_back()
			_nav_history.append(_target_url)
			_set_url_field_text(_target_url)
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "forward"})
	elif not _forward_history.is_empty():
		var next_url: String = _forward_history.pop_back()
		_navigating_history = true
		load_url(next_url, _current_title)
		_navigating_history = false
	_update_nav_button_states()


func can_go_back() -> bool:
	return _nav_history.size() > 1


func can_go_forward() -> bool:
	return not _forward_history.is_empty()


func go_home() -> void:
	if _home_mode == ContentMode.HTML and not _home_html.is_empty():
		load_html(_home_html, _home_title, _home_base_url)
		if not _home_display_url.is_empty():
			set_display_url(_home_display_url)
	elif _home_mode == ContentMode.URL and not _home_url.is_empty():
		load_url(_home_url, _home_title)
	else:
		reload()


func reload() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("reload", _surface_id)
	elif _should_use_desktop_web_render() and _desktop_web_frame_ready:
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "reload"})
	elif _content_mode == ContentMode.URL and not _target_url.is_empty():
		load_url(_target_url, _current_title)
	elif _content_mode == ContentMode.HTML and not _target_html.is_empty():
		load_html(_target_html, _current_title, _home_base_url)


func eval_js(js: String) -> void:
	if _native_attached and _bridge != null:
		_bridge.call("evalJs", _surface_id, js)
	elif _should_use_desktop_web_render() and _desktop_web_frame_ready and not js.strip_edges().is_empty():
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "eval", "expression": js})


## Direct upward scroll for the native WebView (pinch-drag scrolling is
## unreliable on Meta/PICO, so the toolbar exposes explicit buttons).
func scroll_web_up() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("dispatchScroll", _surface_id, 0.5, 0.5, 0.0, 2.0)
		return
	if _should_use_desktop_web_render() and _desktop_web_frame_ready:
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "scroll_up"})
		return
	eval_js("window.scrollBy(0, -%d)" % WEB_SCROLL_STEP_PX)


## Direct downward scroll for the native WebView.
func scroll_web_down() -> void:
	if _native_attached and _bridge != null:
		_bridge.call("dispatchScroll", _surface_id, 0.5, 0.5, 0.0, -2.0)
		return
	if _should_use_desktop_web_render() and _desktop_web_frame_ready:
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "scroll_down"})
		return
	eval_js("window.scrollBy(0, %d)" % WEB_SCROLL_STEP_PX)


func has_desktop_web_frame() -> bool:
	return _desktop_web_frame_ready


func _should_use_desktop_web_render() -> bool:
	return OS.get_name() != "Android" and DisplayServer.get_name() != "headless"


func _show_desktop_web_error(msg: String) -> void:
	_desktop_web_last_error = msg
	_desktop_web_loading = false
	if _status_body_lbl != null and not _desktop_web_frame_ready:
		_status_body_lbl.visible = true
		_status_body_lbl.text = "[color=#ff6b7a]No se pudo cargar la página[/color]\n[color=#e2e8f0]%s[/color]\n\n[color=#a7b0bf]Probá Recargar.[/color]" % msg


func _request_desktop_web_render(endpoint: String, payload: Dictionary, is_retry: bool = false) -> void:
	if not _should_use_desktop_web_render() or not is_inside_tree():
		return
	if endpoint == "/web-render/open":
		_desktop_web_last_endpoint = endpoint
		_desktop_web_last_payload = payload.duplicate(true)
		_desktop_web_loading = true
		if not is_retry:
			_desktop_web_retry_count = 0
			_desktop_web_retry_timer = 0.0
	_desktop_render_seq += 1
	var my_seq := _desktop_render_seq
	if _desktop_web_req != null and is_instance_valid(_desktop_web_req):
		_desktop_web_req.cancel_request()
		_desktop_web_req.queue_free()
		_desktop_web_req = null
	var req := HTTPRequest.new()
	req.name = "DesktopWebRenderReq"
	req.timeout = 25.0
	add_child(req)
	_desktop_web_req = req
	req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		if _desktop_web_req == req:
			_desktop_web_req = null
		if is_instance_valid(req):
			req.queue_free()
		if my_seq != _desktop_render_seq or not is_instance_valid(self):
			return
		if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300 or body.is_empty():
			if endpoint == "/web-render/open" and result != HTTPRequest.RESULT_SUCCESS and _desktop_web_retry_count < 2:
				_desktop_web_retry_count += 1
				_desktop_web_retry_timer = 1.5
				_desktop_web_last_error = "bridge_retry_%d (result=%d)" % [_desktop_web_retry_count, result]
				if _status_body_lbl != null and not _desktop_web_frame_ready:
					_status_body_lbl.visible = true
					_status_body_lbl.text = "[color=#e2e8f0]Conectando con renderizador web (%d/2)...[/color]\n[color=#a7b0bf]%s[/color]" % [_desktop_web_retry_count, _extract_host(_target_url)]
				return
			_show_desktop_web_error("Bridge HTTP error (result=%d, code=%d)" % [result, response_code])
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if not (parsed is Dictionary):
			_show_desktop_web_error("Respuesta inválida del bridge")
			return
		var data: Dictionary = parsed as Dictionary
		if not bool(data.get("ok", false)):
			_show_desktop_web_error(String(data.get("error", "render_failed")))
			return
		var nav_err := String(data.get("error", "")).strip_edges()
		if not nav_err.is_empty():
			_desktop_web_last_error = nav_err
		else:
			_desktop_web_last_error = ""
		var b64: String = String(data.get("frame_base64", ""))
		if b64.is_empty():
			_show_desktop_web_error("Frame vacío desde renderizador web")
			return
		var raw_bytes: PackedByteArray = Marshalls.base64_to_raw(b64)
		var img := Image.new()
		var mime: String = String(data.get("mime", "image/jpeg")).to_lower()
		var err: Error = img.load_png_from_buffer(raw_bytes) if mime.contains("png") else img.load_jpg_from_buffer(raw_bytes)
		if err != OK:
			_show_desktop_web_error("No se pudo decodificar la imagen (%d)" % err)
			return
		_desktop_web_loading = false
		_desktop_web_retry_timer = 0.0
		_web_texture = ImageTexture.create_from_image(img)
		if _web_tex_rect != null:
			_web_tex_rect.texture = _web_texture
			_web_tex_rect.visible = true
		_desktop_web_frame_ready = true
		if _status_body_lbl != null:
			_status_body_lbl.visible = false
		var r_url: String = String(data.get("url", ""))
		if not r_url.is_empty() and r_url != "about:blank" and _content_mode == ContentMode.URL:
			_target_url = r_url
			_set_url_field_text(r_url)
		var r_title: String = String(data.get("title", ""))
		if not r_title.is_empty():
			_current_title = r_title
			if _header_title_lbl != null:
				_header_title_lbl.text = r_title
	)
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json"])
	var token := OS.get_environment("SPATIAL_LAN_TOKEN").strip_edges()
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var err_req: Error = req.request(_desktop_bridge_url + endpoint, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err_req != OK:
		if _desktop_web_req == req:
			_desktop_web_req = null
		req.queue_free()
		if endpoint == "/web-render/open" and _desktop_web_retry_count < 2:
			_desktop_web_retry_count += 1
			_desktop_web_retry_timer = 1.5
			_desktop_web_last_error = "request_err_%d" % err_req
		else:
			_show_desktop_web_error("No se pudo iniciar la petición HTTP (%d)" % err_req)


func _on_desktop_web_gui_input(event: InputEvent) -> void:
	if not _desktop_web_frame_ready or not _should_use_desktop_web_render() or _web_tex_rect == null:
		return
	var sz := _web_tex_rect.size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		var nx := clampf(mb.position.x / sz.x, 0.0, 1.0)
		var ny := clampf(mb.position.y / sz.y, 0.0, 1.0)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_desktop_web_focused = true
			_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "click", "x": nx, "y": ny})
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "wheel", "x": nx, "y": ny, "deltaY": -320})
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "wheel", "x": nx, "y": ny, "deltaY": 320})


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _desktop_web_focused or not _desktop_web_frame_ready or _url_editing or not _should_use_desktop_web_render():
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.ctrl_pressed or ke.meta_pressed:
		return
	var mapped_key := ""
	match ke.keycode:
		KEY_ENTER, KEY_KP_ENTER: mapped_key = "Enter"
		KEY_BACKSPACE: mapped_key = "Backspace"
		KEY_TAB: mapped_key = "Tab"
		KEY_DELETE: mapped_key = "Delete"
		KEY_LEFT: mapped_key = "ArrowLeft"
		KEY_RIGHT: mapped_key = "ArrowRight"
		KEY_UP: mapped_key = "ArrowUp"
		KEY_DOWN: mapped_key = "ArrowDown"
		KEY_HOME: mapped_key = "Home"
		KEY_END: mapped_key = "End"
		KEY_ESCAPE:
			mapped_key = "Escape"
			_desktop_web_focused = false
	if not mapped_key.is_empty():
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "key", "key": mapped_key})
		get_viewport().set_input_as_handled()
	elif ke.unicode >= 32:
		_request_desktop_web_render("/web-render/input", {"id": _surface_id, "type": "text", "text": String.chr(ke.unicode)})
		get_viewport().set_input_as_handled()


func get_browser_diagnostics() -> Dictionary:
	var k_state := "none"
	var k_err := ""
	if _bridge != null:
		if _bridge.has_method("webViewState"):
			k_state = str(_bridge.call("webViewState", _surface_id))
		if _bridge.has_method("getLastError"):
			k_err = str(_bridge.call("getLastError", _surface_id))
	return {
		"surface_id": _surface_id,
		"mode": get_current_mode(),
		"url": _target_url,
		"title": _current_title,
		"native_attached": _native_attached,
		"android_surface_ready": _surface_ready,
		"comp_layer_visible": _comp_layer != null and is_instance_valid(_comp_layer) and _comp_layer.visible,
		"comp_layer_has_surface": _android_surface != null,
		"kotlin_state": k_state,
		"kotlin_error": k_err,
		"desktop_frame_ready": _desktop_web_frame_ready,
		"desktop_loading": _desktop_web_loading,
		"desktop_last_error": _desktop_web_last_error,
		"desktop_retry_count": _desktop_web_retry_count,
		"surface_poll_attempts": _surface_poll_attempts,
		"waiting_for_session": _waiting_for_session,
		"url_editing": _url_editing,
		"overflow_open": _overflow_menu != null and _overflow_menu.is_open(),
	}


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


func set_project_context(context_text: String) -> void:
	_project_context_text = context_text.strip_edges()
	if _project_context_label != null:
		_project_context_label.text = _project_context_text
	if _project_context_strip != null:
		_project_context_strip.visible = not _project_context_text.is_empty()


func get_project_context() -> String:
	return _project_context_text


func is_android_surface_active() -> bool:
	return _native_attached


func set_pinned(pinned: bool) -> void:
	_pinned = pinned
	set_meta("pinned", pinned)
	_update_pin_menu_label()
	pin_toggled.emit(pinned)


func is_pinned() -> bool:
	return _pinned


func set_panel_visible(vis: bool) -> void:
	if vis == visible:
		return
	visible = vis
	if vis:
		_surface_poll_attempts = 0
		_surface_poll_cooldown = 0.0
	else:
		_desktop_web_focused = false
		# Clear any stuck native hover/press state when the panel hides.
		for h: int in [0, 1]:
			_reset_pointer_cache(h)
	_sync_comp_layer_visibility_and_rect()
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
	_desktop_web_frame_ready = false
	if _web_tex_rect != null:
		_web_tex_rect.visible = false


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
		if visible:
			_surface_poll_attempts = 0
			_surface_poll_cooldown = 0.0
		else:
			_desktop_web_focused = false
			# Clear any stuck native hover/press state when the panel hides.
			for h: int in [0, 1]:
				_reset_pointer_cache(h)
		_sync_comp_layer_visibility_and_rect()
		if _fallback_collider != null:
			_fallback_collider.visible = visible
			_fallback_collider.collision_layer = 2 if visible else 0
			_fallback_collider.monitorable = visible
	elif what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		for h: int in [0, 1]:
			_reset_pointer_cache(h)
		_release_native_content()

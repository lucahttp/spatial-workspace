class_name SpatialAgentStudioWindow
extends "res://scripts/ui/spatial_window_3d.gd"
## T3-Code-inspired frosted-glass Agent Studio window for the spatial workspace.
##
## Layout (0.96 x 0.64 m / 1440 x 960 px):
##   - Left collapsible sidebar ("Hilos"): + Nuevo, session list, OpenCode and
##     MCP connection pills.
##   - Center conversation: header with session title, safety mode pill and
##     surface bar toggle; scrollable chat stream with streaming assistant text,
##     collapsible tool pills and inline permission approval cards; composer
##     with model selector, big STT dictation button, editable prompt and
##     Enviar / Stop buttons.
##   - Right compact "Abrir superficie" column mirroring T3 Code's surface menu.
##
## The same class doubles as the compact "Side chat" window through
## configure_compact_side_chat(context_title).

signal surface_requested(surface_id: String, params: Dictionary)
signal dictation_requested()
signal prompt_submitted(session_id: String, text: String)
signal close_requested()

# Extra signals for host/workspace wiring.
signal session_selected(session_id: String)
signal session_create_requested()
signal interrupt_requested(session_id: String)
signal safety_mode_changed(mode: String)
signal mcp_connection_changed(connected: bool)
signal model_changed(provider_id: String, model_id: String, session_id: String)
signal permission_answered(session_id: String, request_id: String, decision: String)
signal sidebar_toggled(collapsed: bool)
signal surface_bar_toggled(visible: bool)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const SpatialViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const ContextChromeScript := preload("res://scripts/ui/context_chrome.gd")

const PANEL_SIZE := Vector2(0.96, 0.64)
const VIEWPORT_SIZE := Vector2i(1440, 960)
const SIDE_CHAT_PANEL_SIZE := Vector2(0.64, 0.64)
const SIDE_CHAT_VIEWPORT_SIZE := Vector2i(960, 960)

const DEFAULT_MODEL_PROVIDER := "opencode-go"
const DEFAULT_MODEL_ID := "deepseek-v4.1-flash"
const DEFAULT_MODEL_LABEL := "opencode-go/deepseek-v4.1-flash"
const MODEL_LABEL := "Modelo"
const SEND_LABEL := "Enviar"
const STOP_LABEL := "Stop"
const DICTATE_LABEL := "🎙️ Dictar (ES/EN)"
const DICTATE_ACTIVE_LABEL := "⏹ Detener dictado (ES/EN)"

const SURFACES: Array[Dictionary] = [
	{"id": "web", "label": "Browser", "glyph": "🌐"},
	{"id": "terminal", "label": "Terminal", "glyph": "⌘"},
	{"id": "files", "label": "Files", "glyph": "🗂"},
	{"id": "diff", "label": "Diff", "glyph": "±"},
	{"id": "openscad", "label": "3D OpenSCAD", "glyph": "⬢"},
	{"id": "subagents", "label": "Subagents", "glyph": "🧩"},
	{"id": "side_chat", "label": "Side chat", "glyph": "💬"},
	{"id": "device", "label": "Device", "glyph": "📡"},
	{"id": "pr", "label": "Pull request", "glyph": "⑂"},
	{"id": "linked", "label": "Linked items", "glyph": "🔗"},
]

const CLIENT_SIGNALS: Array[String] = [
	"health_checked",
	"sessions_loaded",
	"session_created",
	"messages_loaded",
	"models_loaded",
	"text_delta",
	"text_ended",
	"tool_event",
	"permission_asked",
	"session_idle",
	"session_failed",
	"sse_connection_changed",
	"permission_replied",
	"request_failed",
]

const TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0)
const TEXT_SECONDARY := Color(0.6980, 0.6745, 0.7294, 1.0)
const TEXT_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0)
const ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)
const OK_COLOR := Color(0.2902, 0.8706, 0.5020, 1.0)
const WARN_COLOR := Color(1.0, 0.7020, 0.2784, 1.0)
const ERROR_COLOR := Color(1.0, 0.3608, 0.4235, 1.0)
const USER_BUBBLE_BG := Color(0.1490, 0.1333, 0.1647, 0.92)
const ASSISTANT_BUBBLE_BG := Color(1.0, 1.0, 1.0, 0.055)
const CARD_BG := Color(0.1098, 0.0941, 0.1255, 0.88)
const PANEL_BG := Color(0.0902, 0.0745, 0.1137, 0.72)

# --- 3D window state ---------------------------------------------------------
var panel_size: Vector2 = PANEL_SIZE
var _viewport_pixels: Vector2i = VIEWPORT_SIZE
var _viewport: SubViewport = null
var _root: Control = null
var _surface: MeshInstance3D = null
var _glass_material: ShaderMaterial = null
var _shadow_mesh: MeshInstance3D = null
var _collider: Area3D = null
var _bridge: Node = null

var _dragging: bool = false
var _drag_hand: int = -1
var _drag_depth: float = 1.0
var _drag_offset: Vector3 = Vector3.ZERO
var _xr_cache: Node = null
static var _shadow_texture: ImageTexture = null

# --- Agent state -------------------------------------------------------------
var _client: Node = null
var _sessions: Array[Dictionary] = []
var _active_session_id: String = ""
var _active_session_title: String = ""
var _online: bool = false
var _sse_connected: bool = false
var _health_info: Dictionary = {}
var _mcp_connected: bool = false
var _safety_mode: String = "drive"
var _dictating: bool = false
var _streaming: bool = false
var _compact_side_chat: bool = false
var _side_chat_context: String = ""
var _context_prefix: String = ""
var _sidebar_collapsed: bool = true
var _surface_bar_visible: bool = false
var _auto_select_first_session: bool = true

var _pending_prompt_text: String = ""
var _pending_prompt_to_send: String = ""
var _pending_prompt_title: String = ""
var _pending_prompt_sessionless: bool = false

var _stream_labels: Dictionary = {}
var _stream_texts: Dictionary = {}
var _tool_widgets: Dictionary = {}
var _permission_cards: Dictionary = {}
var _session_buttons: Dictionary = {}

var _model_entries: Array[Dictionary] = []
var _selected_model: Dictionary = {
	"provider_id": DEFAULT_MODEL_PROVIDER,
	"model_id": DEFAULT_MODEL_ID,
	"label": DEFAULT_MODEL_LABEL,
}

# --- UI nodes ----------------------------------------------------------------
var _sidebar: PanelContainer = null
var _session_list: VBoxContainer = null
var _connection_pill: PanelContainer = null
var _connection_pill_label: Label = null
var _mcp_pill: PanelContainer = null
var _mcp_pill_label: Label = null
var _header_title_label: Label = null
var _safety_pill: PanelContainer = null
var _safety_pill_label: Label = null
var _sidebar_toggle_btn: Button = null
var _surface_toggle_btn: Button = null
var _chat_scroll: ScrollContainer = null
var _chat_stream: VBoxContainer = null
var _model_selector: OptionButton = null
var _dictate_button: Button = null
var _prompt_input: LineEdit = null
var _send_button: Button = null
var _stop_button: Button = null
var _surface_column: PanelContainer = null
var _surface_list: VBoxContainer = null
var _status_hint_label: Label = null
var _chrome_context: Node = null
var _overflow_button: Button = null


func _ready() -> void:
	panel_size = SIDE_CHAT_PANEL_SIZE if _compact_side_chat else PANEL_SIZE
	_viewport_pixels = SIDE_CHAT_VIEWPORT_SIZE if _compact_side_chat else VIEWPORT_SIZE
	_build_window_nodes()
	if _root != null and _root.get_child_count() == 0:
		_build_ui(_root)
	_setup_chrome()
	_refresh_all_ui()
	_sync_visibility_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_visibility_state()


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var xr: Node = _get_xr_manager()
	if xr == null:
		return
	_update_chrome_and_drag(xr)


func is_dragging() -> bool:
	return _dragging


func request_close() -> void:
	close_requested.emit()


# --- 3D window construction --------------------------------------------------

func _build_window_nodes() -> void:
	if get_node_or_null("PanelViewport") != null:
		return

	_viewport = SubViewport.new()
	_viewport.name = "PanelViewport"
	_viewport.size = _viewport_pixels
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_2d = Viewport.MSAA_DISABLED
	_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_viewport)

	_root = Control.new()
	_root.name = "PanelRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.theme = VisionOSThemeScript.make_button_theme(ACCENT)
	_viewport.add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_surface = MeshInstance3D.new()
	_surface.name = "PanelSurface"
	var quad := QuadMesh.new()
	quad.size = panel_size
	_surface.mesh = quad
	_glass_material = ShaderMaterial.new()
	_glass_material.shader = VisionOSGlassShader
	_glass_material.set_shader_parameter("content_tex", _viewport.get_texture())
	_glass_material.set_shader_parameter("aspect_ratio", panel_size.x / maxf(panel_size.y, 0.01))
	_glass_material.set_shader_parameter("corner_radius", 0.032)
	_glass_material.set_shader_parameter("border_width", 0.004)
	_glass_material.set_shader_parameter("border_color", Color(0.949, 0.941, 0.961, 0.14))
	_glass_material.set_shader_parameter("glass_tint", Color(0.0471, 0.0392, 0.0549, 0.88))
	_glass_material.set_shader_parameter("hover_mix", 0.0)
	_glass_material.set_shader_parameter("focus_dim", 1.0)
	_glass_material.set_shader_parameter("panel_alpha", 1.0)
	_surface.material_override = _glass_material
	add_child(_surface)

	_shadow_mesh = MeshInstance3D.new()
	_shadow_mesh.name = "DropShadow"
	var shadow_quad := QuadMesh.new()
	shadow_quad.size = panel_size + Vector2(0.08, 0.08)
	_shadow_mesh.mesh = shadow_quad
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	shadow_mat.albedo_texture = _get_shadow_texture()
	shadow_mat.albedo_color = Color(0.0, 0.02, 0.06, 0.42)
	_shadow_mesh.material_override = shadow_mat
	_shadow_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow_mesh.position = Vector3(0.0, -0.008, -0.014)
	add_child(_shadow_mesh)

	_collider = Area3D.new()
	_collider.name = "PanelCollider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var collider_shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(panel_size.x, panel_size.y, 0.02)
	collider_shape.shape = box_shape
	_collider.add_child(collider_shape)
	add_child(_collider)

	_bridge = SpatialViewportBridgeScript.new() as Node
	_bridge.name = "Bridge"
	_bridge.set("sub_viewport_path", NodePath("../PanelViewport"))
	_bridge.set("surface_path", NodePath("../PanelSurface"))
	_bridge.set("collider_path", NodePath("../PanelCollider"))
	add_child(_bridge)


static func _get_shadow_texture() -> ImageTexture:
	if _shadow_texture != null:
		return _shadow_texture
	var sz: int = 64
	var img := Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	var half := Vector2(float(sz) * 0.5, float(sz) * 0.5)
	var inner: Vector2 = half * 0.68
	var rad: float = float(sz) * 0.14
	for y in sz:
		for x in sz:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - half
			var q := Vector2(maxf(absf(p.x) - (inner.x - rad), 0.0), maxf(absf(p.y) - (inner.y - rad), 0.0))
			var d: float = q.length() + minf(maxf(absf(p.x) - (inner.x - rad), absf(p.y) - (inner.y - rad)), 0.0) - rad
			var t: float = clampf(1.0 - (d / (float(sz) * 0.28)), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, t * t * 0.85))
	_shadow_texture = ImageTexture.create_from_image(img)
	return _shadow_texture


func _setup_chrome() -> void:
	var bar_w: float = clampf(panel_size.x * 0.34, 0.18, 0.34)
	var col_w: float = maxf(bar_w + 0.06, clampf(panel_size.x * 0.50, 0.28, 0.48))
	var chrome := get_surface_chrome()
	chrome.attach(self, Vector3(0.0, -panel_size.y * 0.5 - 0.044, 0.016), bar_w, col_w, true, 0.0075, 0.042)
	if chrome.root != null:
		chrome.root.name = "GrabBar"


func _apply_geometry(size_m: Vector2, pixels: Vector2i) -> void:
	panel_size = size_m
	_viewport_pixels = pixels
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.size = pixels
	if _glass_material != null:
		_glass_material.set_shader_parameter("aspect_ratio", size_m.x / maxf(size_m.y, 0.01))
		if _viewport != null:
			_glass_material.set_shader_parameter("content_tex", _viewport.get_texture())
	if _surface != null and _surface.mesh is QuadMesh:
		(_surface.mesh as QuadMesh).size = size_m
	if _shadow_mesh != null and _shadow_mesh.mesh is QuadMesh:
		(_shadow_mesh.mesh as QuadMesh).size = size_m + Vector2(0.08, 0.08)
	if _collider != null:
		var shape_node := _collider.get_child(0) as CollisionShape3D
		if shape_node != null and shape_node.shape is BoxShape3D:
			(shape_node.shape as BoxShape3D).size = Vector3(size_m.x, size_m.y, 0.02)
	if _chrome_context != null and _chrome_context.has_method("close_menu"):
		_chrome_context.call("close_menu")
	if is_inside_tree():
		_setup_chrome()


func _sync_visibility_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _collider != null and is_instance_valid(_collider):
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active
	get_surface_chrome().set_colliders_enabled(active)
	if not active:
		if _chrome_context != null and _chrome_context.has_method("close_menu"):
			_chrome_context.call("close_menu")
		if _dragging:
			_release_drag()


func _get_xr_manager() -> Node:
	if _xr_cache != null and is_instance_valid(_xr_cache):
		return _xr_cache
	if not is_inside_tree():
		return null
	_xr_cache = get_tree().get_first_node_in_group("xr_manager")
	return _xr_cache


func _release_drag() -> void:
	release_window_drag(_xr_cache)
	_dragging = false
	_drag_hand = -1


func _update_chrome_and_drag(xr: Node) -> void:
	_dragging = update_chrome_and_window_drag(xr, Callable(self, "request_close"))
	_drag_hand = _win_drag_hand


# --- 2D UI construction ------------------------------------------------------

func _style_panel(bg: Color, border: Color, radius: int = 16, margin: int = 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_bg_color(bg)
	style.set_border_width_all(1)
	style.set_border_color(border)
	style.set_corner_radius_all(radius)
	style.content_margin_left = float(margin)
	style.content_margin_right = float(margin)
	style.content_margin_top = float(margin)
	style.content_margin_bottom = float(margin)
	style.set_anti_aliased(true)
	style.set_corner_detail(4)
	return style


func _make_label(text: String, font_size: int = 16, color: Color = TEXT_PRIMARY) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _make_pill(initial_text: String, bg: Color, border: Color, font_size: int = 14) -> PanelContainer:
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", _style_panel(bg, border, 999, 8))
	var label := _make_label(initial_text, font_size, TEXT_PRIMARY)
	pill.add_child(label)
	return pill


func _pill_label(pill: PanelContainer) -> Label:
	if pill == null:
		return null
	for child in pill.get_children():
		if child is Label:
			return child as Label
	return null


func _build_ui(host: Control) -> void:
	var backdrop := PanelContainer.new()
	backdrop.name = "Backdrop"
	backdrop.add_theme_stylebox_override("panel", _style_panel(Color(0.0902, 0.0745, 0.1137, 0.78), Color(0.9490, 0.9412, 0.9608, 0.14), 28, 12))
	host.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_chrome_context = ContextChromeScript.new()
	_chrome_context.name = "ContextChrome"
	host.add_child(_chrome_context)
	_chrome_context.call("setup", host, _bridge, 82.0)
	_chrome_context.set("menu_provider", Callable(self, "_build_studio_menu_items"))
	_chrome_context.set("detail_provider", Callable(self, "_build_dwell_detail"))

	var main_row := HBoxContainer.new()
	main_row.name = "MainRow"
	main_row.add_theme_constant_override("separation", 12)
	backdrop.add_child(main_row)

	_build_sidebar(main_row)
	_build_center(main_row)
	_build_surface_column(main_row)


func _build_sidebar(parent: Control) -> void:
	_sidebar = PanelContainer.new()
	_sidebar.name = "Sidebar"
	_sidebar.custom_minimum_size = Vector2(250, 0)
	_sidebar.add_theme_stylebox_override("panel", _style_panel(PANEL_BG, Color(1.0, 1.0, 1.0, 0.08), 18, 10))
	parent.add_child(_sidebar)

	var col := VBoxContainer.new()
	col.name = "SidebarColumn"
	col.add_theme_constant_override("separation", 12)
	_sidebar.add_child(col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 22)
	col.add_child(header)

	var threads_title := _make_label("Hilos", 20, TEXT_PRIMARY)
	threads_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(threads_title)

	var new_btn := Button.new()
	new_btn.name = "NewSessionButton"
	new_btn.text = "+ Nuevo"
	new_btn.focus_mode = Control.FOCUS_ALL
	new_btn.custom_minimum_size = Vector2(66, 66)
	new_btn.add_theme_font_size_override("font_size", 16)
	VisionOSThemeScript.enforce_button_ergonomics(new_btn)
	VisionOSThemeScript.apply_unified_button_style(new_btn, "secondary", 16, 18)
	new_btn.pressed.connect(_on_new_session_pressed)
	header.add_child(new_btn)

	var scroll := ScrollContainer.new()
	scroll.name = "SessionScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	_session_list = VBoxContainer.new()
	_session_list.name = "SessionList"
	_session_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_session_list.add_theme_constant_override("separation", 22)
	scroll.add_child(_session_list)

	_connection_pill = _make_pill("OpenCode :4096 · offline", Color(0.25, 0.26, 0.30, 0.65), Color(1.0, 1.0, 1.0, 0.14))
	_connection_pill.name = "ConnectionPill"
	_connection_pill_label = _pill_label(_connection_pill)
	col.add_child(_connection_pill)

	_mcp_pill = _make_pill("MCP :4130 · offline", Color(0.25, 0.26, 0.30, 0.65), Color(1.0, 1.0, 1.0, 0.14))
	_mcp_pill.name = "McpPill"
	_mcp_pill_label = _pill_label(_mcp_pill)
	col.add_child(_mcp_pill)

	if _compact_side_chat:
		_sidebar.visible = false


func _build_center(parent: Control) -> void:
	var center := PanelContainer.new()
	center.name = "CenterPanel"
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_theme_stylebox_override("panel", _style_panel(PANEL_BG, Color(1.0, 1.0, 1.0, 0.08), 18, 10))
	parent.add_child(center)

	var col := VBoxContainer.new()
	col.name = "CenterColumn"
	col.add_theme_constant_override("separation", 10)
	center.add_child(col)

	# Header
	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 22)
	col.add_child(header)

	_sidebar_toggle_btn = Button.new()
	_sidebar_toggle_btn.name = "SidebarToggleButton"
	_sidebar_toggle_btn.text = "☰"
	_sidebar_toggle_btn.tooltip_text = "Paneles: hilos y superficies"
	_sidebar_toggle_btn.focus_mode = Control.FOCUS_NONE
	_sidebar_toggle_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_sidebar_toggle_btn.custom_minimum_size = Vector2(66, 66)
	_sidebar_toggle_btn.add_theme_font_size_override("font_size", 24)
	_sidebar_toggle_btn.pressed.connect(_on_panel_menu_pressed)
	VisionOSThemeScript.enforce_button_ergonomics(_sidebar_toggle_btn)
	if _chrome_context != null:
		_chrome_context.call("style_icon_button", _sidebar_toggle_btn, false)
	header.add_child(_sidebar_toggle_btn)

	_header_title_label = _make_label("Nuevo hilo", 20, TEXT_PRIMARY)
	_header_title_label.name = "HeaderTitle"
	_header_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_title_label.clip_text = true
	_header_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_header_title_label)

	_safety_pill = _make_pill("Drive", Color(0.22, 0.40, 0.30, 0.70), Color(0.56, 0.86, 0.68, 0.55), 14)
	_safety_pill.name = "SafetyModePill"
	_safety_pill_label = _pill_label(_safety_pill)
	header.add_child(_safety_pill)

	_overflow_button = _chrome_context.call("make_overflow_button", "OverflowButton") as Button
	header.add_child(_overflow_button)
	_surface_toggle_btn = null

	# Chat stream
	_chat_scroll = ScrollContainer.new()
	_chat_scroll.name = "ChatScroll"
	_chat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_chat_scroll)

	_chat_stream = VBoxContainer.new()
	_chat_stream.name = "ChatStream"
	_chat_stream.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_stream.add_theme_constant_override("separation", 8)
	_chat_scroll.add_child(_chat_stream)

	var hint := _make_label("Dictá o escribí tu pedido. OpenCode puede abrir superficies en el espacio.", 14, TEXT_MUTED)
	hint.name = "WelcomeHint"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_chat_stream.add_child(hint)

	# Composer
	var composer := PanelContainer.new()
	composer.name = "Composer"
	composer.add_theme_stylebox_override("panel", _style_panel(Color(1.0, 1.0, 1.0, 0.06), Color(1.0, 1.0, 1.0, 0.10), 18, 10))
	col.add_child(composer)

	var composer_col := VBoxContainer.new()
	composer_col.add_theme_constant_override("separation", 8)
	composer.add_child(composer_col)

	# Kept for API/test compatibility but hidden: model choice lives in the "…" menu.
	_model_selector = OptionButton.new()
	_model_selector.name = "ModelSelector"
	_model_selector.focus_mode = Control.FOCUS_NONE
	_model_selector.visible = false
	_model_selector.custom_minimum_size = Vector2(120, 48)
	_model_selector.add_theme_font_size_override("font_size", 15)
	_model_selector.add_item(DEFAULT_MODEL_LABEL)
	_model_selector.selected = 0
	_model_selector.item_selected.connect(_on_model_selected)
	composer_col.add_child(_model_selector)

	_status_hint_label = _make_label("", 14, TEXT_MUTED)
	_status_hint_label.name = "StatusHint"
	_status_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_hint_label.clip_text = true
	_status_hint_label.visible = false
	composer_col.add_child(_status_hint_label)

	var input_row := HBoxContainer.new()
	input_row.name = "ComposerRow"
	input_row.add_theme_constant_override("separation", 22)
	composer_col.add_child(input_row)

	var prompt_normal := _style_panel(Color(0.0353, 0.0275, 0.0431, 0.72), Color(0.9490, 0.9412, 0.9608, 0.14), 22, 14)
	prompt_normal.content_margin_right = 82.0
	var prompt_focus := _style_panel(Color(0.0353, 0.0275, 0.0431, 0.82), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.85), 22, 14)
	prompt_focus.content_margin_right = 82.0
	_prompt_input = LineEdit.new()
	_prompt_input.name = "PromptInput"
	_prompt_input.placeholder_text = "Escribí tu pedido o dictá en ES/EN…"
	_prompt_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_input.custom_minimum_size = Vector2(0, 72)
	_prompt_input.add_theme_font_size_override("font_size", 18)
	_prompt_input.add_theme_color_override("font_color", TEXT_PRIMARY)
	_prompt_input.add_theme_color_override("font_placeholder_color", TEXT_MUTED)
	_prompt_input.add_theme_stylebox_override("normal", prompt_normal)
	_prompt_input.add_theme_stylebox_override("focus", prompt_focus)
	_prompt_input.text = _pending_prompt_text
	_prompt_input.text_submitted.connect(_on_prompt_text_submitted)
	input_row.add_child(_prompt_input)

	_dictate_button = Button.new()
	_dictate_button.name = "DictateButton"
	_dictate_button.text = "🎙"
	_dictate_button.tooltip_text = "Dictar pedido (ES/EN)"
	_dictate_button.toggle_mode = true
	_dictate_button.focus_mode = Control.FOCUS_NONE
	_dictate_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_dictate_button.custom_minimum_size = Vector2(64, 56)
	_dictate_button.add_theme_font_size_override("font_size", 24)
	_dictate_button.toggled.connect(_on_dictate_toggled)
	_prompt_input.add_child(_dictate_button)
	_dictate_button.anchor_left = 1.0
	_dictate_button.anchor_right = 1.0
	_dictate_button.anchor_top = 0.0
	_dictate_button.anchor_bottom = 1.0
	_dictate_button.offset_left = -70.0
	_dictate_button.offset_right = -3.0
	_dictate_button.offset_top = 3.0
	_dictate_button.offset_bottom = -3.0
	VisionOSThemeScript.enforce_button_ergonomics(_dictate_button)
	if _chrome_context != null:
		_chrome_context.call("style_icon_button", _dictate_button, false)

	_send_button = Button.new()
	_send_button.name = "SendButton"
	_send_button.text = SEND_LABEL
	_send_button.tooltip_text = "Enviar pedido (Enter)"
	_send_button.focus_mode = Control.FOCUS_ALL
	_send_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_send_button.custom_minimum_size = Vector2(132, 56)
	_send_button.add_theme_font_size_override("font_size", 16)
	VisionOSThemeScript.enforce_button_ergonomics(_send_button)
	_send_button.pressed.connect(_on_primary_action_pressed)
	input_row.add_child(_send_button)

	_stop_button = Button.new()
	_stop_button.name = "StopButton"
	_stop_button.text = STOP_LABEL
	_stop_button.tooltip_text = "Detener respuesta"
	_stop_button.focus_mode = Control.FOCUS_ALL
	_stop_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_stop_button.custom_minimum_size = Vector2(132, 56)
	_stop_button.add_theme_font_size_override("font_size", 16)
	VisionOSThemeScript.enforce_button_ergonomics(_stop_button)
	_stop_button.pressed.connect(_on_stop_pressed)
	input_row.add_child(_stop_button)

	_apply_primary_button_style()


func _build_surface_column(parent: Control) -> void:
	_surface_column = PanelContainer.new()
	_surface_column.name = "SurfaceColumn"
	_surface_column.custom_minimum_size = Vector2(206, 0)
	_surface_column.add_theme_stylebox_override("panel", _style_panel(PANEL_BG, Color(1.0, 1.0, 1.0, 0.08), 18, 10))
	parent.add_child(_surface_column)

	var col := VBoxContainer.new()
	col.name = "SurfaceColumnBox"
	col.add_theme_constant_override("separation", 12)
	_surface_column.add_child(col)

	var title := _make_label("Abrir superficie", 18, TEXT_PRIMARY)
	title.name = "SurfaceColumnTitle"
	col.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.name = "SurfaceScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	_surface_list = VBoxContainer.new()
	_surface_list.name = "SurfaceList"
	_surface_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_surface_list.add_theme_constant_override("separation", 22)
	scroll.add_child(_surface_list)

	for surface_def: Dictionary in SURFACES:
		var surface_id: String = String(surface_def.get("id", ""))
		var btn := Button.new()
		btn.name = "Surface_%s_Button" % surface_id
		btn.text = "%s  %s" % [String(surface_def.get("glyph", "")), String(surface_def.get("label", surface_id))]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_ALL
		btn.custom_minimum_size = Vector2(0, 66)
		btn.add_theme_font_size_override("font_size", 16)
		VisionOSThemeScript.enforce_button_ergonomics(btn)
		VisionOSThemeScript.apply_unified_button_style(btn, "secondary", 16, 16)
		btn.pressed.connect(_on_surface_button_pressed.bind(surface_id))
		_surface_list.add_child(btn)

	if _compact_side_chat:
		_surface_column.visible = false


# --- Public API --------------------------------------------------------------

## Binds an OpenCodeV2Client (or compatible mock) to this window and connects
## all of its signals.
func bind_opencode_client(client: Node) -> void:
	if _client != null and is_instance_valid(_client):
		for sig_name: String in CLIENT_SIGNALS:
			if _client.has_signal(sig_name):
				var old_cb: Callable = _handler_for_signal(sig_name)
				if old_cb.is_valid() and _client.is_connected(sig_name, old_cb):
					_client.disconnect(sig_name, old_cb)
	_client = client
	if _client == null:
		_online = false
		_sse_connected = false
		_update_connection_pill()
		return
	for sig_name: String in CLIENT_SIGNALS:
		if _client.has_signal(sig_name):
			var cb: Callable = _handler_for_signal(sig_name)
			if cb.is_valid() and not _client.is_connected(sig_name, cb):
				_client.connect(sig_name, cb)
	if _client.has_method("is_sse_connected"):
		_sse_connected = bool(_client.call("is_sse_connected"))
	_update_connection_pill()
	_probe_client()


func _handler_for_signal(sig_name: String) -> Callable:
	match sig_name:
		"health_checked":
			return Callable(self, "_on_health_checked")
		"sessions_loaded":
			return Callable(self, "_on_sessions_loaded")
		"session_created":
			return Callable(self, "_on_session_created")
		"messages_loaded":
			return Callable(self, "_on_messages_loaded")
		"models_loaded":
			return Callable(self, "_on_models_loaded")
		"text_delta":
			return Callable(self, "_on_text_delta")
		"text_ended":
			return Callable(self, "_on_text_ended")
		"tool_event":
			return Callable(self, "_on_tool_event")
		"permission_asked":
			return Callable(self, "_on_permission_asked")
		"session_idle":
			return Callable(self, "_on_session_idle")
		"session_failed":
			return Callable(self, "_on_session_failed")
		"sse_connection_changed":
			return Callable(self, "_on_sse_connection_changed")
		"permission_replied":
			return Callable(self, "_on_permission_replied")
		"request_failed":
			return Callable(self, "_on_request_failed")
	return Callable()


func _probe_client() -> void:
	if _client != null and _client.has_method("check_health"):
		_client.call_deferred("check_health")


func _refresh_from_client() -> void:
	if _client == null:
		return
	if _client.has_method("list_sessions"):
		_client.call_deferred("list_sessions")
	if _client.has_method("list_models"):
		_client.call_deferred("list_models")


## Updates the MCP bridge pill (`MCP :4130`).
func set_mcp_connected(connected: bool) -> void:
	_mcp_connected = connected
	_update_mcp_pill()
	mcp_connection_changed.emit(connected)


func is_mcp_connected() -> bool:
	return _mcp_connected


## Sets the safety mode pill: "drive" | "guide" | "dry_run" (accepts labels too).
func set_safety_mode(mode: String) -> void:
	var canonical: String = _normalize_safety_mode(mode)
	_safety_mode = canonical
	_update_safety_pill()
	safety_mode_changed.emit(canonical)


func get_safety_mode() -> String:
	return _safety_mode


## Toggles the visual dictation state of the composer microphone icon.
func set_dictating(active: bool) -> void:
	_dictating = active
	if _dictate_button != null and is_instance_valid(_dictate_button):
		_dictate_button.set_pressed_no_signal(active)
	_apply_dictate_button_visuals()
	_update_status_hint("Dictando…" if active else "")


func _apply_dictate_button_visuals() -> void:
	if _dictate_button == null or not is_instance_valid(_dictate_button):
		return
	_dictate_button.text = "■" if _dictating else "🎙"
	_dictate_button.tooltip_text = "Detener dictado (ES/EN)" if _dictating else "Dictar pedido (ES/EN)"
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("style_icon_button", _dictate_button, _dictating)


func is_dictating() -> bool:
	return _dictating


## Appends dictated text into the editable composer; optionally auto-sends it.
func append_dictated_text(text: String, auto_send: bool = false) -> void:
	var clean: String = text.strip_edges()
	if clean.is_empty():
		return
	var current: String = _prompt_input.text if _prompt_input != null else _pending_prompt_text
	if current.is_empty():
		current = clean
	elif not current.ends_with(" "):
		current = current + " " + clean
	else:
		current = current + clean
	if _prompt_input != null:
		_prompt_input.text = current
		_prompt_input.caret_column = current.length()
	else:
		_pending_prompt_text = current
	if auto_send:
		submit_prompt_text(current)


## Submits prompt text to the active session (creating one when needed).
func submit_prompt_text(text: String) -> void:
	var clean: String = text.strip_edges()
	if clean.is_empty():
		return
	var wire_text: String = clean
	if not _context_prefix.is_empty() and not clean.begins_with("CONTEXTO_XR"):
		wire_text = _context_prefix + "\n\n" + clean
	_pending_prompt_text = ""
	if _prompt_input != null:
		_prompt_input.text = ""
	_add_user_bubble(clean)
	if _active_session_id.is_empty():
		if _client != null and _client.has_method("create_session"):
			_pending_prompt_to_send = wire_text
			_pending_prompt_title = _make_title_from_text(clean)
			_pending_prompt_sessionless = true
			_update_status_hint("Creando hilo.")
			_set_streaming(true)
			_client.call("create_session", _make_title_from_text(clean))
			session_create_requested.emit()
			return
		prompt_submitted.emit("", wire_text)
		return
	prompt_submitted.emit(_active_session_id, wire_text)
	if _client != null and _client.has_method("send_prompt"):
		_set_streaming(true)
		_client.call("send_prompt", _active_session_id, wire_text, "steer")


## Injects the compact workspace context block into every prompt sent from
## this window (Agent Studio, Side Chat and any compact surface subclass).
func set_context_prefix(prefix: String) -> void:
	_context_prefix = prefix.strip_edges()


func get_context_prefix() -> String:
	return _context_prefix


## Returns the current Side Chat context title (set via configure_compact_side_chat).
func get_side_chat_context() -> String:
	return _side_chat_context


## Switches this window into the compact Side Chat layout (sidebar + surfaces hidden).
func configure_compact_side_chat(context_title: String = "") -> void:
	_compact_side_chat = true
	_side_chat_context = context_title
	if _chrome_context != null and _chrome_context.has_method("close_menu"):
		_chrome_context.call("close_menu")
	if _sidebar != null:
		_sidebar.visible = false
	if _surface_column != null:
		_surface_column.visible = false
	if _sidebar_toggle_btn != null:
		_sidebar_toggle_btn.visible = false
	if _viewport != null or _surface != null:
		_apply_geometry(SIDE_CHAT_PANEL_SIZE, SIDE_CHAT_VIEWPORT_SIZE)
	_update_header()


func is_compact_side_chat() -> bool:
	return _compact_side_chat


func toggle_sidebar() -> void:
	set_sidebar_collapsed(not _sidebar_collapsed)


func set_sidebar_collapsed(collapsed: bool) -> void:
	_sidebar_collapsed = collapsed
	if _sidebar != null:
		_sidebar.visible = not collapsed and not _compact_side_chat
	sidebar_toggled.emit(collapsed)


func toggle_surface_bar() -> void:
	set_surface_bar_visible(not _surface_bar_visible)


func set_surface_bar_visible(visible_bar: bool) -> void:
	_surface_bar_visible = visible_bar
	if _surface_column != null:
		_surface_column.visible = visible_bar and not _compact_side_chat
	surface_bar_toggled.emit(visible_bar)


## Selects a session in the sidebar and loads its messages.
func select_session(session_id: String) -> void:
	if session_id.is_empty():
		return
	_active_session_id = session_id
	var title: String = _find_session_title(session_id)
	_active_session_title = title if not title.is_empty() else session_id
	_update_header()
	_rebuild_session_list()
	_clear_chat_stream()
	if _client != null and _client.has_method("get_session_messages"):
		_client.call("get_session_messages", session_id)
	session_selected.emit(session_id)


func get_active_session_id() -> String:
	return _active_session_id


func get_active_session_title() -> String:
	return _active_session_title


func get_selected_model() -> Dictionary:
	return _selected_model.duplicate()


func is_opencode_online() -> bool:
	return _online


## True while the active thread is streaming a response (primary button shows Stop).
func is_streaming() -> bool:
	return _streaming


func set_streaming(active: bool) -> void:
	_set_streaming(active)


func _set_streaming(active: bool) -> void:
	if _streaming == active:
		return
	_streaming = active
	_update_primary_button()


func _update_primary_button() -> void:
	if _send_button == null or not is_instance_valid(_send_button):
		return
	if _stop_button == null or not is_instance_valid(_stop_button):
		return
	# Mutually exclusive: only one button active at a time
	if _streaming:
		_send_button.visible = false
		_send_button.disabled = true
		_stop_button.visible = true
		_stop_button.disabled = false
	else:
		_send_button.visible = true
		_send_button.disabled = false
		_stop_button.visible = false
		_stop_button.disabled = true
	_apply_primary_button_style()


func _apply_primary_button_style() -> void:
	if _send_button == null or not is_instance_valid(_send_button):
		return
	if _stop_button == null or not is_instance_valid(_stop_button):
		return
	# Unified action hierarchy: light primary pill with dark ink for Send,
	# coral destructive pill with dark ink for Stop, both with visible focus.
	VisionOSThemeScript.apply_unified_button_style(_send_button, "primary", 16, 22)
	VisionOSThemeScript.apply_unified_button_style(_stop_button, "destructive", 16, 22)


func get_sessions() -> Array[Dictionary]:
	return _sessions.duplicate()


## Appends a streaming assistant text delta for (session_id, message_id).
func append_stream_delta(session_id: String, message_id: String, delta: String) -> void:
	if delta.is_empty():
		return
	_set_streaming(true)
	var key: String = _stream_key(session_id, message_id)
	var acc: String = String(_stream_texts.get(key, "")) + delta
	_stream_texts[key] = acc
	if _chat_stream == null:
		return
	if not session_id.is_empty() and not _active_session_id.is_empty() and session_id != _active_session_id:
		return
	var label: RichTextLabel = _get_or_create_assistant_label(session_id, message_id)
	if label != null and is_instance_valid(label):
		label.text = acc
		_scroll_chat_to_bottom()


## Finalizes a streaming assistant message with its full text.
func finish_stream(session_id: String, message_id: String, full_text: String) -> void:
	var key: String = _stream_key(session_id, message_id)
	var acc: String = String(_stream_texts.get(key, ""))
	if full_text.length() >= acc.length():
		acc = full_text
	_stream_texts[key] = acc
	if _chat_stream == null:
		return
	if not session_id.is_empty() and not _active_session_id.is_empty() and session_id != _active_session_id:
		return
	var label: RichTextLabel = _get_or_create_assistant_label(session_id, message_id)
	if label != null and is_instance_valid(label) and not acc.is_empty():
		label.text = acc
	_set_streaming(false)
	_scroll_chat_to_bottom()


## Adds a tool call pill to the chat stream (called by the client bridge too).
func add_tool_pill(session_id: String, event_type: String, data: Dictionary) -> void:
	if _chat_stream == null:
		return
	if not session_id.is_empty() and not _active_session_id.is_empty() and session_id != _active_session_id:
		return
	_handle_tool_event_ui(session_id, event_type, data)


## Adds an inline permission approval card (Permitir una vez / Siempre / Rechazar).
func add_permission_request(request: Dictionary) -> void:
	if _chat_stream == null:
		return
	var req_id: String = String(request.get("id", ""))
	if req_id.is_empty():
		req_id = "perm_%d" % Time.get_ticks_msec()
	if _permission_cards.has(req_id):
		var existing_v: Variant = _permission_cards[req_id]
		if existing_v is PanelContainer and is_instance_valid(existing_v as PanelContainer):
			return
	var session_id: String = String(request.get("sessionID", request.get("session_id", _active_session_id)))
	var action: String = String(request.get("action", "acción"))
	var resources: String = ""
	var res_v: Variant = request.get("resources", [])
	if res_v is Array:
		var parts: PackedStringArray = PackedStringArray()
		for item_v: Variant in (res_v as Array):
			parts.append(String(item_v))
		resources = ", ".join(parts)
	elif res_v != null:
		resources = String(res_v)
	var message: String = String(request.get("message", ""))

	var card := PanelContainer.new()
	card.name = "PermissionCard_%s" % req_id
	card.add_theme_stylebox_override("panel", _style_panel(Color(0.36, 0.27, 0.10, 0.72), Color(WARN_COLOR.r, WARN_COLOR.g, WARN_COLOR.b, 0.6), 16, 12))
	_chat_stream.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)

	var title := _make_label("🔐 Permiso requerido · %s" % action, 16, Color(1.0, 0.92, 0.74, 1.0))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)

	var detail_parts: PackedStringArray = PackedStringArray()
	if not resources.is_empty():
		detail_parts.append("Recurso: %s" % resources)
	if not message.is_empty():
		detail_parts.append(message)
	if not detail_parts.is_empty():
		var detail := _make_label(" · ".join(detail_parts), 14, Color(0.94, 0.88, 0.78, 0.96))
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(detail)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 22)
	col.add_child(btn_row)

	var once_btn := Button.new()
	once_btn.name = "AllowOnceButton"
	once_btn.text = "Permitir una vez"
	once_btn.focus_mode = Control.FOCUS_ALL
	once_btn.custom_minimum_size = Vector2(0, 66)
	once_btn.add_theme_font_size_override("font_size", 16)
	VisionOSThemeScript.enforce_button_ergonomics(once_btn)
	VisionOSThemeScript.apply_unified_button_style(once_btn, "primary", 16, 22)
	btn_row.add_child(once_btn)

	var always_btn := Button.new()
	always_btn.name = "AllowAlwaysButton"
	always_btn.text = "Siempre"
	always_btn.focus_mode = Control.FOCUS_ALL
	always_btn.custom_minimum_size = Vector2(0, 66)
	always_btn.add_theme_font_size_override("font_size", 16)
	VisionOSThemeScript.enforce_button_ergonomics(always_btn)
	VisionOSThemeScript.apply_unified_button_style(always_btn, "secondary", 16, 22)
	btn_row.add_child(always_btn)

	var reject_btn := Button.new()
	reject_btn.name = "RejectButton"
	reject_btn.text = "Rechazar"
	reject_btn.focus_mode = Control.FOCUS_ALL
	reject_btn.custom_minimum_size = Vector2(0, 66)
	reject_btn.add_theme_font_size_override("font_size", 16)
	VisionOSThemeScript.enforce_button_ergonomics(reject_btn)
	VisionOSThemeScript.apply_unified_button_style(reject_btn, "destructive", 16, 22)
	btn_row.add_child(reject_btn)

	var status_lbl := _make_label("Esperando decisión…", 14, TEXT_SECONDARY)
	status_lbl.name = "PermissionStatus"
	col.add_child(status_lbl)

	once_btn.pressed.connect(_on_permission_button_pressed.bind(card, session_id, req_id, "once", status_lbl))
	always_btn.pressed.connect(_on_permission_button_pressed.bind(card, session_id, req_id, "always", status_lbl))
	reject_btn.pressed.connect(_on_permission_button_pressed.bind(card, session_id, req_id, "reject", status_lbl))

	_permission_cards[req_id] = card
	_scroll_chat_to_bottom()


## Resolves a permission card programmatically (same path as its buttons).
func answer_permission(session_id: String, request_id: String, decision: String) -> void:
	var card_v: Variant = _permission_cards.get(request_id, null)
	if card_v is PanelContainer:
		var card: PanelContainer = card_v as PanelContainer
		var status_lbl := card.find_child("PermissionStatus", true, false) as Label
		_apply_permission_decision(card, session_id, request_id, decision, status_lbl)


## Emits surface_requested for a surface id (public helper for hosts/tests).
func request_surface(surface_id: String) -> void:
	_on_surface_button_pressed(surface_id)


# --- UI state refresh --------------------------------------------------------

func _refresh_all_ui() -> void:
	_update_connection_pill()
	_update_mcp_pill()
	_update_safety_pill()
	_update_header()
	_update_model_selector()
	if _dictate_button != null:
		_dictate_button.set_pressed_no_signal(_dictating)
	_apply_dictate_button_visuals()
	_update_primary_button()
	if _sidebar != null:
		_sidebar.visible = not _sidebar_collapsed and not _compact_side_chat
	if _surface_column != null:
		_surface_column.visible = _surface_bar_visible and not _compact_side_chat
	if _sidebar_toggle_btn != null:
		_sidebar_toggle_btn.visible = not _compact_side_chat
	_rebuild_session_list()


func _normalize_safety_mode(mode: String) -> String:
	var m: String = mode.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	match m:
		"drive", "auto", "act":
			return "drive"
		"guide", "guiar":
			return "guide"
		"dry_run", "dryrun", "dry", "plan", "dryrun_":
			return "dry_run"
		_:
			return "drive" if m.is_empty() else m


func _safety_mode_label(mode: String) -> String:
	match mode:
		"drive":
			return "Drive"
		"guide":
			return "Guide"
		"dry_run":
			return "Dry-run"
		_:
			return mode.capitalize()


func _set_pill_style(pill: PanelContainer, bg: Color, border: Color) -> void:
	if pill != null and is_instance_valid(pill):
		pill.add_theme_stylebox_override("panel", _style_panel(bg, border, 999, 8))


func _update_safety_pill() -> void:
	if _safety_pill_label != null:
		_safety_pill_label.text = _safety_mode_label(_safety_mode)
	match _safety_mode:
		"drive":
			_set_pill_style(_safety_pill, Color(0.22, 0.40, 0.30, 0.72), Color(OK_COLOR.r, OK_COLOR.g, OK_COLOR.b, 0.6))
		"guide":
			_set_pill_style(_safety_pill, Color(0.18, 0.32, 0.48, 0.72), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.6))
		"dry_run":
			_set_pill_style(_safety_pill, Color(0.42, 0.30, 0.12, 0.72), Color(WARN_COLOR.r, WARN_COLOR.g, WARN_COLOR.b, 0.6))
		_:
			_set_pill_style(_safety_pill, Color(0.25, 0.26, 0.30, 0.65), Color(1.0, 1.0, 1.0, 0.16))


func _extract_port() -> String:
	if _client != null:
		var raw: String = ""
		if _client.get("base_url") != null:
			raw = String(_client.get("base_url"))
		if raw.is_empty() and _client.has_method("get_base_url"):
			raw = String(_client.call("get_base_url"))
		if not raw.is_empty():
			var rest: String = raw
			if rest.begins_with("http://"):
				rest = rest.substr(7)
			elif rest.begins_with("https://"):
				rest = rest.substr(8)
			var slash: int = rest.find("/")
			if slash != -1:
				rest = rest.substr(0, slash)
			var colon: int = rest.rfind(":")
			if colon != -1 and rest.substr(colon + 1).is_valid_int():
				return rest.substr(colon + 1)
			return "443" if raw.begins_with("https://") else "80"
	return "4096"


func _update_connection_pill() -> void:
	var port: String = _extract_port()
	var text: String = "OpenCode :%s · %s" % [port, "online" if _online else "offline"]
	if _connection_pill_label != null:
		_connection_pill_label.text = text
	if _online:
		_set_pill_style(_connection_pill, Color(0.18, 0.36, 0.27, 0.72), Color(OK_COLOR.r, OK_COLOR.g, OK_COLOR.b, 0.6))
	else:
		_set_pill_style(_connection_pill, Color(0.25, 0.26, 0.30, 0.65), Color(1.0, 1.0, 1.0, 0.14))
	if _connection_pill != null:
		_connection_pill.tooltip_text = "OpenCode %s · %s" % [port, "en línea" if _online else "sin conexión"]


func _update_mcp_pill() -> void:
	if _mcp_pill_label != null:
		_mcp_pill_label.text = "MCP :4130 · %s" % ("online" if _mcp_connected else "offline")
	if _mcp_connected:
		_set_pill_style(_mcp_pill, Color(0.18, 0.36, 0.27, 0.72), Color(OK_COLOR.r, OK_COLOR.g, OK_COLOR.b, 0.6))
	else:
		_set_pill_style(_mcp_pill, Color(0.25, 0.26, 0.30, 0.65), Color(1.0, 1.0, 1.0, 0.14))


func _update_header() -> void:
	if _header_title_label == null:
		return
	if _compact_side_chat:
		if _side_chat_context.is_empty():
			_header_title_label.text = "Side chat"
		else:
			_header_title_label.text = "Side chat · %s" % _side_chat_context
		return
	if not _active_session_title.is_empty():
		_header_title_label.text = _active_session_title
	elif not _active_session_id.is_empty():
		_header_title_label.text = _active_session_id
	else:
		_header_title_label.text = "Nuevo hilo"


func _update_status_hint(text: String) -> void:
	if _status_hint_label != null:
		_status_hint_label.text = text
		_status_hint_label.visible = not text.strip_edges().is_empty()


func _update_model_selector() -> void:
	if _model_selector == null:
		return
	var target_label: String = String(_selected_model.get("label", DEFAULT_MODEL_LABEL))
	var idx: int = 0
	for i in _model_selector.item_count:
		if _model_selector.get_item_text(i) == target_label:
			idx = i
			break
	if _model_selector.item_count > 0:
		_model_selector.select(idx)


func _rebuild_session_list() -> void:
	if _session_list == null:
		return
	for child in _session_list.get_children():
		_session_list.remove_child(child)
		child.queue_free()
	_session_buttons.clear()
	for session: Dictionary in _sessions:
		var sid: String = String(session.get("id", ""))
		var title: String = String(session.get("title", "")).strip_edges()
		if title.is_empty():
			title = "Hilo %s" % (sid.substr(0, 8) if not sid.is_empty() else "nuevo")
		var btn := Button.new()
		btn.name = "Session_%s" % sid
		btn.text = title
		btn.tooltip_text = "%s\n%s" % [title, sid]
		btn.toggle_mode = true
		btn.button_pressed = (sid == _active_session_id)
		btn.focus_mode = Control.FOCUS_ALL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.custom_minimum_size = Vector2(0, 66)
		btn.add_theme_font_size_override("font_size", 16)
		VisionOSThemeScript.enforce_button_ergonomics(btn)
		if sid == _active_session_id:
			btn.add_theme_stylebox_override("normal", _style_panel(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.26), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55), 16, 12))
			btn.add_theme_stylebox_override("hover", _style_panel(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.32), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.65), 16, 12))
		btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 16, 2, 3.0))
		btn.pressed.connect(_on_session_button_pressed.bind(sid))
		_session_list.add_child(btn)
		_session_buttons[sid] = btn


func _find_session_title(session_id: String) -> String:
	for session: Dictionary in _sessions:
		if String(session.get("id", "")) == session_id:
			return String(session.get("title", "")).strip_edges()
	return ""


func _make_title_from_text(text: String) -> String:
	var clean: String = text.strip_edges().replace("\n", " ")
	if clean.length() > 48:
		clean = clean.substr(0, 48).strip_edges() + "…"
	return clean


# --- Chat stream helpers -----------------------------------------------------

func _clear_chat_stream() -> void:
	_stream_labels.clear()
	_stream_texts.clear()
	_tool_widgets.clear()
	_permission_cards.clear()
	if _chat_stream == null:
		return
	for child in _chat_stream.get_children():
		_chat_stream.remove_child(child)
		child.queue_free()


func _stream_key(session_id: String, message_id: String) -> String:
	return "%s::%s" % [session_id, message_id]


func _scroll_chat_to_bottom() -> void:
	if _chat_scroll == null or not is_instance_valid(_chat_scroll):
		return
	call_deferred("_do_scroll_chat_to_bottom")


func _do_scroll_chat_to_bottom() -> void:
	if _chat_scroll == null or not is_instance_valid(_chat_scroll):
		return
	var bar: VScrollBar = _chat_scroll.get_v_scroll_bar()
	if bar != null:
		_chat_scroll.scroll_vertical = int(bar.max_value)


func _add_user_bubble(text: String) -> void:
	if _chat_stream == null:
		return
	_hide_welcome_hint()
	var panel := PanelContainer.new()
	panel.name = "UserBubble"
	panel.add_theme_stylebox_override("panel", _style_panel(USER_BUBBLE_BG, Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.38), 16, 10))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_stream.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)
	var author := _make_label("Vos", 12, TEXT_SECONDARY)
	col.add_child(author)
	var body := RichTextLabel.new()
	body.name = "UserText"
	body.bbcode_enabled = false
	body.fit_content = true
	body.scroll_active = false
	body.selection_enabled = true
	body.add_theme_font_size_override("normal_font_size", 17)
	body.add_theme_color_override("default_color", TEXT_PRIMARY)
	body.text = text
	col.add_child(body)
	_scroll_chat_to_bottom()


func _make_assistant_label(text: String) -> RichTextLabel:
	var panel := PanelContainer.new()
	panel.name = "AssistantBubble"
	panel.add_theme_stylebox_override("panel", _style_panel(ASSISTANT_BUBBLE_BG, Color(1.0, 1.0, 1.0, 0.08), 16, 10))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_stream.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)
	var author := _make_label("OpenCode", 12, TEXT_PRIMARY)
	col.add_child(author)
	var body := RichTextLabel.new()
	body.name = "AssistantText"
	body.bbcode_enabled = false
	body.fit_content = true
	body.scroll_active = false
	body.selection_enabled = true
	body.add_theme_font_size_override("normal_font_size", 17)
	body.add_theme_color_override("default_color", TEXT_PRIMARY)
	body.text = text
	col.add_child(body)
	return body


func _add_chat_bubble(text: String, is_user: bool, _author: String = "") -> RichTextLabel:
	_hide_welcome_hint()
	if is_user:
		_add_user_bubble(text)
		return null
	return _make_assistant_label(text)


func _add_notice(text: String, color: Color = TEXT_SECONDARY) -> void:
	if _chat_stream == null:
		return
	_hide_welcome_hint()
	var panel := PanelContainer.new()
	panel.name = "Notice"
	panel.add_theme_stylebox_override("panel", _style_panel(Color(1.0, 1.0, 1.0, 0.04), Color(1.0, 1.0, 1.0, 0.08), 12, 8))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_stream.add_child(panel)
	var label := _make_label(text, 14, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(label)
	_scroll_chat_to_bottom()


func _hide_welcome_hint() -> void:
	if _chat_stream == null:
		return
	var hint := _chat_stream.get_node_or_null("WelcomeHint")
	if hint != null:
		_chat_stream.remove_child(hint)
		hint.queue_free()


func _get_or_create_assistant_label(session_id: String, message_id: String) -> RichTextLabel:
	var key: String = _stream_key(session_id, message_id)
	if _stream_labels.has(key):
		var existing_v: Variant = _stream_labels[key]
		if existing_v is RichTextLabel and is_instance_valid(existing_v as RichTextLabel):
			return existing_v as RichTextLabel
	_hide_welcome_hint()
	var label: RichTextLabel = _make_assistant_label(String(_stream_texts.get(key, "")))
	_stream_labels[key] = label
	return label


func _tool_name_from_data(data: Dictionary) -> String:
	for key: String in ["name", "tool", "toolName", "title"]:
		if data.has(key):
			var val: String = String(data[key]).strip_edges()
			if not val.is_empty():
				return val
	var native_v: Variant = data.get("native", null)
	if native_v is Dictionary:
		var nd: Dictionary = native_v as Dictionary
		for key2: String in ["name", "tool", "toolName"]:
			if nd.has(key2) and not String(nd[key2]).is_empty():
				return String(nd[key2])
	return String(data.get("id", "tool"))


func _tool_status_text(event_type: String) -> String:
	match event_type:
		"session.tool.called":
			return "llamando"
		"session.tool.progress":
			return "en progreso"
		"session.tool.success":
			return "listo"
		"session.tool.failed":
			return "error"
		_:
			return event_type


func _tool_status_glyph(event_type: String) -> String:
	match event_type:
		"session.tool.called":
			return "⚙"
		"session.tool.progress":
			return "⏳"
		"session.tool.success":
			return "✅"
		"session.tool.failed":
			return "❌"
		_:
			return "🔧"


func _tool_detail_from_data(data: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if data.has("input"):
		parts.append(JSON.stringify(data["input"]))
	if data.has("metadata"):
		var md: Variant = data["metadata"]
		if md is Dictionary and not (md as Dictionary).is_empty():
			parts.append(JSON.stringify(md))
	if data.has("error"):
		var err_v: Variant = data["error"]
		if err_v is Dictionary:
			parts.append(String((err_v as Dictionary).get("message", JSON.stringify(err_v))))
		else:
			parts.append(String(err_v))
	if data.has("content"):
		var content_v: Variant = data["content"]
		if content_v is Array:
			for item_v: Variant in (content_v as Array):
				if item_v is Dictionary:
					var item: Dictionary = item_v as Dictionary
					if item.has("text"):
						parts.append(String(item["text"]))
		else:
			parts.append(String(content_v))
	return "\n".join(parts)


func _handle_tool_event_ui(session_id: String, event_type: String, data: Dictionary) -> void:
	if _chat_stream == null:
		return
	var tool_name: String = _tool_name_from_data(data)
	var tool_id: String = String(data.get("id", ""))
	var widget_key: String = "%s::%s" % [session_id, tool_id if not tool_id.is_empty() else tool_name]
	var status_text: String = _tool_status_text(event_type)
	var glyph: String = _tool_status_glyph(event_type)
	var detail_text: String = _tool_detail_from_data(data)

	var button: Button = null
	var detail: Label = null
	if _tool_widgets.has(widget_key):
		var w_v: Variant = _tool_widgets[widget_key]
		if w_v is Dictionary:
			var w: Dictionary = w_v as Dictionary
			var b_v: Variant = w.get("button", null)
			var d_v: Variant = w.get("detail", null)
			if b_v is Button and is_instance_valid(b_v as Button):
				button = b_v as Button
			if d_v is Label and is_instance_valid(d_v as Label):
				detail = d_v as Label
	if button == null or detail == null:
		_hide_welcome_hint()
		var wrapper := VBoxContainer.new()
		wrapper.name = "ToolPill"
		wrapper.add_theme_constant_override("separation", 4)
		wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_chat_stream.add_child(wrapper)
		var pill := Button.new()
		pill.name = "ToolButton"
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_ALL
		pill.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pill.clip_text = true
		pill.custom_minimum_size = Vector2(0, 66)
		pill.add_theme_font_size_override("font_size", 16)
		VisionOSThemeScript.enforce_button_ergonomics(pill)
		pill.add_theme_stylebox_override("normal", VisionOSThemeScript.make_unified_card_style(false, 16, 10.0, 10.0))
		pill.add_theme_stylebox_override("hover", VisionOSThemeScript.make_unified_card_style(true, 16, 10.0, 10.0))
		pill.add_theme_stylebox_override("pressed", VisionOSThemeScript.make_selected_style(ACCENT, 16, Vector4(10.0, 10.0, 10.0, 10.0)))
		pill.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 16, 2, 3.0))
		wrapper.add_child(pill)
		var detail_lbl := _make_label("", 14, TEXT_SECONDARY)
		detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_lbl.visible = false
		detail_lbl.add_theme_stylebox_override("normal", _style_panel(Color(0.05, 0.06, 0.09, 0.6), Color(1.0, 1.0, 1.0, 0.08), 12, 8))
		wrapper.add_child(detail_lbl)
		button = pill
		detail = detail_lbl
		button.toggled.connect(func(pressed: bool) -> void:
			if detail != null and is_instance_valid(detail):
				detail.visible = pressed
		)
		_tool_widgets[widget_key] = {"button": button, "detail": detail, "wrapper": wrapper, "name": tool_name}

	button.text = "%s  %s  ·  %s" % [glyph, tool_name, status_text]
	if not detail_text.is_empty():
		var existing_detail: String = detail.text
		if existing_detail.is_empty():
			detail.text = detail_text
		elif not existing_detail.contains(detail_text):
			detail.text = existing_detail + "\n" + detail_text
	_scroll_chat_to_bottom()


func _add_stream_label_for_existing(session_id: String, message_id: String, text: String) -> void:
	var key: String = _stream_key(session_id, message_id)
	_stream_texts[key] = text
	var label: RichTextLabel = _get_or_create_assistant_label(session_id, message_id)
	if label != null and is_instance_valid(label):
		label.text = text
	_stream_labels[key] = label


func _render_messages(messages: Array) -> void:
	if _chat_stream == null:
		return
	_clear_chat_stream()
	var list: Array = _sorted_messages(messages)
	for msg_v: Variant in list:
		if not (msg_v is Dictionary):
			continue
		var msg: Dictionary = msg_v as Dictionary
		var msg_type: String = String(msg.get("type", ""))
		var msg_id: String = String(msg.get("id", ""))
		match msg_type:
			"user":
				var text: String = String(msg.get("text", ""))
				if not text.is_empty():
					_add_user_bubble(text)
			"assistant":
				var content_v: Variant = msg.get("content", [])
				if not (content_v is Array):
					continue
				var text_parts: PackedStringArray = PackedStringArray()
				for part_v: Variant in (content_v as Array):
					if not (part_v is Dictionary):
						continue
					var part: Dictionary = part_v as Dictionary
					var ptype: String = String(part.get("type", ""))
					if ptype == "text":
						var pt: String = String(part.get("text", ""))
						if not pt.is_empty():
							text_parts.append(pt)
					elif ptype == "tool":
						var t_name: String = String(part.get("name", part.get("tool", "tool")))
						var state_v: Variant = part.get("state", {})
						var state_str: String = ""
						var state_detail: String = ""
						if state_v is Dictionary:
							var sd: Dictionary = state_v as Dictionary
							state_str = String(sd.get("status", ""))
							if sd.has("output"):
								state_detail = String(sd["output"])
							elif sd.has("input"):
								state_detail = JSON.stringify(sd["input"])
						var event_type: String = "session.tool.called"
						if state_str == "completed" or state_str == "success":
							event_type = "session.tool.success"
						elif state_str == "error" or state_str == "failed":
							event_type = "session.tool.failed"
						elif state_str == "running":
							event_type = "session.tool.progress"
						var tool_data: Dictionary = {
							"id": String(part.get("id", "")),
							"name": t_name,
							"content": state_detail,
						}
						_handle_tool_event_ui(_active_session_id, event_type, tool_data)
				if not text_parts.is_empty():
					_add_stream_label_for_existing(_active_session_id, msg_id, "\n\n".join(text_parts))
			"shell":
				var cmd: String = String(msg.get("command", ""))
				var shell_data: Dictionary = {"id": String(msg.get("id", "")), "name": "shell", "input": cmd}
				var out_v: Variant = msg.get("output", {})
				if out_v is Dictionary and (out_v as Dictionary).has("output"):
					shell_data["content"] = String((out_v as Dictionary)["output"])
				_handle_tool_event_ui(_active_session_id, "session.tool.success", shell_data)
			_:
				pass
	_scroll_chat_to_bottom()


func _sorted_messages(messages: Array) -> Array:
	var out: Array = []
	var all_timed: bool = messages.size() > 0
	for m_v: Variant in messages:
		out.append(m_v)
		if not (m_v is Dictionary):
			all_timed = false
			continue
		var created: int = _message_created_ms(m_v)
		if created <= 0:
			all_timed = false
	if all_timed:
		out.sort_custom(func(a: Variant, b: Variant) -> bool:
			return _message_created_ms(a) < _message_created_ms(b)
		)
	return out


func _message_created_ms(msg_v: Variant) -> int:
	if not (msg_v is Dictionary):
		return 0
	var d: Dictionary = msg_v as Dictionary
	var time_v: Variant = d.get("time", null)
	if time_v is Dictionary:
		return int((time_v as Dictionary).get("created", 0))
	return 0


# --- Client signal handlers --------------------------------------------------

func _on_health_checked(online: bool, info: Dictionary) -> void:
	_online = online
	_health_info = info.duplicate()
	_update_connection_pill()
	if online:
		_refresh_from_client()


func _on_sessions_loaded(sessions: Array) -> void:
	_sessions.clear()
	for s_v: Variant in sessions:
		if s_v is Dictionary:
			_sessions.append((s_v as Dictionary).duplicate())
	if not _active_session_id.is_empty():
		var t: String = _find_session_title(_active_session_id)
		if not t.is_empty():
			_active_session_title = t
	elif _auto_select_first_session and not _sessions.is_empty():
		var first_id: String = String(_sessions[0].get("id", ""))
		_rebuild_session_list()
		_update_header()
		if not first_id.is_empty():
			select_session(first_id)
		return
	_rebuild_session_list()
	_update_header()


func _on_session_created(session: Dictionary) -> void:
	if session.is_empty():
		return
	var sid: String = String(session.get("id", ""))
	var found: bool = false
	for i in _sessions.size():
		if String(_sessions[i].get("id", "")) == sid:
			_sessions[i] = session.duplicate()
			found = true
			break
	if not found and not sid.is_empty():
		_sessions.insert(0, session.duplicate())
	if not sid.is_empty():
		_active_session_id = sid
		var title: String = String(session.get("title", "")).strip_edges()
		if title.is_empty() and not _pending_prompt_to_send.is_empty():
			title = _pending_prompt_title if not _pending_prompt_title.is_empty() else _make_title_from_text(_pending_prompt_to_send)
		_active_session_title = title if not title.is_empty() else "Nuevo hilo"
	_update_header()
	_rebuild_session_list()
	_update_status_hint("")
	if _pending_prompt_sessionless and not _pending_prompt_to_send.is_empty():
		var text: String = _pending_prompt_to_send
		_pending_prompt_to_send = ""
		_pending_prompt_title = ""
		_pending_prompt_sessionless = false
		prompt_submitted.emit(_active_session_id, text)
		if _client != null and _client.has_method("send_prompt"):
			_client.call("send_prompt", _active_session_id, text, "steer")
	session_selected.emit(_active_session_id)


func _on_messages_loaded(session_id: String, messages: Array) -> void:
	if not _active_session_id.is_empty() and session_id != _active_session_id:
		return
	_render_messages(messages)


func _on_models_loaded(models: Array) -> void:
	var entries: Array[Dictionary] = _extract_model_entries(models)
	if entries.is_empty():
		return
	_model_entries = entries
	if _model_selector != null:
		_model_selector.clear()
		for entry: Dictionary in _model_entries:
			_model_selector.add_item(String(entry.get("label", "")))
	var default_idx: int = 0
	var preferred_idx: int = -1
	for i in _model_entries.size():
		var e: Dictionary = _model_entries[i]
		if String(e.get("provider_id", "")) == DEFAULT_MODEL_PROVIDER and String(e.get("model_id", "")) == DEFAULT_MODEL_ID:
			default_idx = i
			preferred_idx = i
			break
		if preferred_idx == -1 and String(e.get("model_id", "")).contains(DEFAULT_MODEL_ID):
			preferred_idx = i
	if preferred_idx != -1:
		default_idx = preferred_idx
	_selected_model = _model_entries[default_idx].duplicate()
	_update_model_selector()


func _extract_model_entries(models: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for m_v: Variant in models:
		if not (m_v is Dictionary):
			continue
		var m: Dictionary = m_v as Dictionary
		var nested_v: Variant = m.get("models", null)
		if nested_v is Array:
			var prov_default: String = String(m.get("providerID", m.get("provider_id", m.get("id", ""))))
			for child_v: Variant in (nested_v as Array):
				if not (child_v is Dictionary):
					continue
				var child: Dictionary = child_v as Dictionary
				var cpid: String = String(child.get("providerID", child.get("provider_id", prov_default)))
				var cmid: String = String(child.get("modelID", child.get("id", child.get("model_id", ""))))
				if cmid.is_empty():
					continue
				if cpid.is_empty():
					cpid = DEFAULT_MODEL_PROVIDER
				var clabel: String = "%s/%s" % [cpid, cmid]
				if not seen.has(clabel):
					seen[clabel] = true
					out.append({"provider_id": cpid, "model_id": cmid, "label": clabel})
			continue
		var provider: String = String(m.get("providerID", m.get("provider_id", "")))
		var model_ident: String = String(m.get("modelID", m.get("id", m.get("model_id", ""))))
		if provider.is_empty() and model_ident.contains("/"):
			var slash: int = model_ident.find("/")
			provider = model_ident.substr(0, slash)
			model_ident = model_ident.substr(slash + 1)
		if model_ident.is_empty():
			continue
		if provider.is_empty():
			provider = DEFAULT_MODEL_PROVIDER
		var label: String = "%s/%s" % [provider, model_ident]
		if not seen.has(label):
			seen[label] = true
			out.append({"provider_id": provider, "model_id": model_ident, "label": label})
	return out


func _on_text_delta(session_id: String, message_id: String, delta: String) -> void:
	append_stream_delta(session_id, message_id, delta)


func _on_text_ended(session_id: String, message_id: String, full_text: String) -> void:
	finish_stream(session_id, message_id, full_text)


func _on_tool_event(session_id: String, event_type: String, data: Dictionary) -> void:
	_handle_tool_event_ui(session_id, event_type, data)


func _on_permission_asked(request: Dictionary) -> void:
	add_permission_request(request)


func _on_session_idle(session_id: String) -> void:
	for i in _sessions.size():
		var s: Dictionary = _sessions[i]
		if String(s.get("id", "")) == session_id:
			var time_v: Variant = s.get("time", null)
			if time_v is Dictionary:
				var td: Dictionary = (time_v as Dictionary).duplicate()
				td["idle"] = int(td.get("busy", td.get("idle", 0))) + 1
				s["time"] = td
				_sessions[i] = s
			break
	_rebuild_session_list()
	if session_id == _active_session_id:
		_set_streaming(false)
		_update_status_hint("")


func _on_session_failed(session_id: String, error_text: String) -> void:
	if _active_session_id.is_empty() or session_id.is_empty() or session_id == _active_session_id:
		_set_streaming(false)
		_add_notice("⚠️ Error de sesión: %s" % error_text, ERROR_COLOR)


func _on_sse_connection_changed(connected: bool) -> void:
	_sse_connected = connected
	if connected:
		_online = true
		_update_connection_pill()
		_probe_client()
		_refresh_from_client()
	else:
		_online = false
		_update_connection_pill()


func _on_permission_replied(session_id: String, request_id: String, decision: String, ok: bool) -> void:
	var card_v: Variant = _permission_cards.get(request_id, null)
	if not (card_v is PanelContainer):
		return
	var card: PanelContainer = card_v as PanelContainer
	if ok:
		return
	var status_lbl := card.find_child("PermissionStatus", true, false) as Label
	if status_lbl != null:
		status_lbl.text = "No se pudo enviar la decisión (%s) para %s" % [decision, session_id]
		status_lbl.add_theme_color_override("font_color", ERROR_COLOR)
	for btn in _card_buttons(card):
		btn.disabled = false


func _on_request_failed(action: String, message: String) -> void:
	if action == "health":
		return
	if _chat_stream != null and not _online:
		_add_notice("⚠️ %s: %s" % [action, message], WARN_COLOR)


# --- UI callbacks ------------------------------------------------------------

func _on_new_session_pressed() -> void:
	session_create_requested.emit()
	if _client != null and _client.has_method("create_session"):
		_pending_prompt_to_send = ""
		_pending_prompt_sessionless = false
		_update_status_hint("Creando hilo…")
		_client.call("create_session", "")
	else:
		_update_status_hint("OpenCode offline")


func _on_session_button_pressed(session_id: String) -> void:
	select_session(session_id)


func _on_prompt_text_submitted(text: String) -> void:
	submit_prompt_text(text)


func _on_primary_action_pressed() -> void:
	if _streaming:
		_on_stop_pressed()
	else:
		_on_send_pressed()


func _on_send_pressed() -> void:
	var text: String = _prompt_input.text if _prompt_input != null else ""
	submit_prompt_text(text)


func _on_stop_pressed() -> void:
	if _client != null and _client.has_method("interrupt_session") and not _active_session_id.is_empty():
		_client.call("interrupt_session", _active_session_id)
	interrupt_requested.emit(_active_session_id)
	_set_streaming(false)
	_update_status_hint("Interrumpido")


func _on_dictate_toggled(pressed: bool) -> void:
	_dictating = pressed
	_apply_dictate_button_visuals()
	_update_status_hint("Dictando…" if pressed else "")
	dictation_requested.emit()


func _on_menu_dictate() -> void:
	var next: bool = not _dictating
	if _dictate_button != null and is_instance_valid(_dictate_button):
		_dictate_button.set_pressed_no_signal(next)
	_on_dictate_toggled(next)


func _on_model_selected(index: int) -> void:
	if index < 0 or index >= _model_entries.size():
		return
	_select_model_entry(_model_entries[index])


func _select_model_entry(entry: Dictionary) -> void:
	_selected_model = entry.duplicate()
	var provider_id: String = String(_selected_model.get("provider_id", DEFAULT_MODEL_PROVIDER))
	var model_ident: String = String(_selected_model.get("model_id", DEFAULT_MODEL_ID))
	if _client != null and _client.has_method("set_session_model") and not _active_session_id.is_empty():
		_client.call("set_session_model", _active_session_id, provider_id, model_ident)
	_update_model_selector()
	model_changed.emit(provider_id, model_ident, _active_session_id)


func _on_panel_menu_pressed() -> void:
	if _chrome_context == null or _sidebar_toggle_btn == null:
		return
	_chrome_context.call("toggle_menu", _sidebar_toggle_btn, _build_panel_menu_items())


func _build_panel_menu_items() -> Array:
	var items: Array = []
	items.append({"header": "Paneles"})
	items.append({
		"text": "Ocultar hilos" if not _sidebar_collapsed else "Mostrar hilos",
		"callback": Callable(self, "toggle_sidebar"),
	})
	items.append({
		"text": "Ocultar superficies" if _surface_bar_visible else "Mostrar superficies",
		"callback": Callable(self, "toggle_surface_bar"),
	})
	items.append({"header": "Hilo"})
	items.append({
		"text": "＋ Nuevo hilo",
		"callback": Callable(self, "_on_new_session_pressed"),
	})
	if _streaming:
		items.append({
			"text": "⏹ Detener",
			"callback": Callable(self, "_on_stop_pressed"),
		})
	return items


func _build_studio_menu_items() -> Array:
	var items: Array = []
	items.append({"header": "Modelo"})
	var models: Array = []
	if _model_entries.is_empty():
		models.append(_selected_model.duplicate())
	else:
		for entry_v: Dictionary in _model_entries:
			models.append(entry_v)
	var selected_label: String = String(_selected_model.get("label", DEFAULT_MODEL_LABEL))
	for entry_v: Variant in models:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v as Dictionary
		var label: String = String(entry.get("label", DEFAULT_MODEL_LABEL))
		var prefix: String = "✓ " if label == selected_label else ""
		items.append({
			"text": prefix + label,
			"callback": Callable(self, "_select_model_entry").bind(entry.duplicate()),
		})
	items.append({"header": "Hilo"})
	items.append({
		"text": "＋ Nuevo hilo",
		"callback": Callable(self, "_on_new_session_pressed"),
	})
	if _streaming:
		items.append({
			"text": "⏹ Detener",
			"destructive": true,
			"callback": Callable(self, "_on_stop_pressed"),
		})
	items.append({
		"text": "⏹ Detener dictado (ES/EN)" if _dictating else "🎙 Dictar (ES/EN)",
		"callback": Callable(self, "_on_menu_dictate"),
	})
	if not _compact_side_chat:
		items.append({
			"text": "Ocultar hilos" if not _sidebar_collapsed else "Mostrar hilos",
			"callback": Callable(self, "toggle_sidebar"),
		})
		items.append({
			"text": "Ocultar superficies" if _surface_bar_visible else "Mostrar superficies",
			"callback": Callable(self, "toggle_surface_bar"),
		})
	items.append({"header": "Abrir superficie"})
	for surface_def: Dictionary in SURFACES:
		var surface_id: String = String(surface_def.get("id", ""))
		items.append({
			"text": "%s  %s" % [String(surface_def.get("glyph", "")), String(surface_def.get("label", surface_id))],
			"callback": Callable(self, "_on_surface_button_pressed").bind(surface_id),
		})
	items.append({"header": "Conexiones"})
	items.append({
		"text": "OpenCode :%s · %s" % [_extract_port(), "online" if _online else "offline"],
		"disabled": true,
	})
	items.append({
		"text": "MCP :4130 · %s" % ("online" if _mcp_connected else "offline"),
		"disabled": true,
	})
	return items


func _on_surface_button_pressed(surface_id: String) -> void:
	surface_requested.emit(surface_id, _build_surface_params(surface_id))


func _build_surface_params(surface_id: String) -> Dictionary:
	var params: Dictionary = {"session_id": _active_session_id}
	match surface_id:
		"files":
			params["path"] = ""
			params["directory"] = ""
		"diff":
			params["title"] = _active_session_title
		"terminal":
			params["command"] = ""
		"side_chat":
			params["context"] = _active_session_title
		"web":
			params["url"] = ""
	return params


func _on_permission_button_pressed(
	card: PanelContainer,
	session_id: String,
	request_id: String,
	decision: String,
	status_label: Label
) -> void:
	_apply_permission_decision(card, session_id, request_id, decision, status_label)


func _apply_permission_decision(
	card: PanelContainer,
	session_id: String,
	request_id: String,
	decision: String,
	status_label: Label
) -> void:
	var normalized: String = decision.strip_edges().to_lower()
	if not (normalized in ["once", "always", "reject"]):
		normalized = "reject"
	if status_label != null:
		match normalized:
			"once":
				status_label.text = "Permitido una vez"
				status_label.add_theme_color_override("font_color", OK_COLOR)
			"always":
				status_label.text = "Permitido siempre"
				status_label.add_theme_color_override("font_color", OK_COLOR)
			_:
				status_label.text = "Rechazado"
				status_label.add_theme_color_override("font_color", ERROR_COLOR)
	if _client != null and _client.has_method("reply_permission"):
		_client.call("reply_permission", session_id, request_id, normalized)
	for btn in _card_buttons(card):
		btn.disabled = true
	permission_answered.emit(session_id, request_id, normalized)


func _card_buttons(card: PanelContainer) -> Array[Button]:
	var out: Array[Button] = []
	if card == null or not is_instance_valid(card):
		return out
	for child in card.find_children("*", "Button", true, false):
		if child is Button:
			out.append(child as Button)
	return out


func _build_dwell_detail() -> Dictionary:
	var lines: Array[String] = []
	lines.append("Sesión: %s" % (_active_session_title if not _active_session_title.is_empty() else "Sin sesión activa"))
	lines.append("Hilos: %d   ·   Estado: %s" % [_sessions.size(), "online" if _online else "offline"])
	lines.append("Modo seguridad: %s   ·   MCP: %s" % [_safety_mode, "conectado" if _mcp_connected else "desconectado"])
	return {"title": "Agent Studio", "lines": lines}


func get_dwell_state() -> String:
	return String(_chrome_context.call("get_dwell_state")) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"


func is_detail_expanded() -> bool:
	return bool(_chrome_context.call("is_detail_expanded")) if _chrome_context != null and is_instance_valid(_chrome_context) else false


func set_detail_expanded(expanded: bool, reason: String = "api") -> void:
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("set_detail_expanded", expanded, reason)


func advance_dwell_for_test(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> String:
	return String(_chrome_context.call("advance_dwell_for_test", delta, pointer_px)) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"

extends Node3D
## System bars: the simplified top bar and the visionOS-style bottom dock.
##
## Top bar
## -------
## Three primary buttons: "MR / VR" (switches the XR session
## between mixed reality and virtual reality), "Demo" (runs the full Spatial
## Lab showcase) and "Ajustes".
##
## Bottom dock
## ------------
## A compact floating row of quick access buttons, the same set the web
## build had (Inicio, wZed, Preview, Fuentes, Voz).
##
## Both bars are spatial panels: each one is a QuadMesh textured with a
## SubViewport, styled as smoked charcoal frosted-glass visionOS pills.

signal passthrough_mode_changed(mode: int)
signal settings_pressed()
signal dock_item_pressed(id: String)

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")

# Plum Obsidian / Aeri glass tokens (shared with VisionOSTheme).
const GLASS_BG := Color(0.1490, 0.1333, 0.1647, 0.88) # SURFACE_MENU @ 0.88
const GLASS_BORDER := Color(0.9490, 0.9412, 0.9608, 0.14) # BORDER_SPECULAR
const GLASS_TEXT := Color(0.9490, 0.9412, 0.9608, 1.0) # TEXT_PRIMARY
const GLASS_TEXT_DIM := Color(0.6039, 0.5804, 0.6510, 1.0) # TEXT_MUTED_AA
const BAR_TARGET_HEIGHT := 60.0 # visionOS 60 pt / Meta 60 dp primary target

const DOCK_ITEMS := [
	{"id": "all", "label": "Inicio"},
	{"id": "code", "label": "wZed"},
	{"id": "preview", "label": "Preview"},
	{"id": "carousel", "label": "Fuentes"},
	{"id": "graph", "label": "Mapa"},
	{"id": "pads", "label": "Bandejas"},
	{"id": "orchestrator", "label": "Orquestador"},
	{"id": "spatial_lab", "label": "Escaneo"},
	{"id": "voice", "label": "Voz"},
	{"id": "recenter", "label": "Recentrar"},
]

## Top bar and dock are rebuilt from code so the theme and the button set
## live in one place.
const TOP_BAR_SIZE := Vector2(0.62, 0.062)
const DOCK_SIZE := Vector2(0.76, 0.052)
const TOP_BAR_PIXELS := Vector2i(1000, 100)
const DOCK_PIXELS := Vector2i(1300, 90)

var _xr: XRManagerScript
var _passthrough_button: Button
var _top_viewport: SubViewport
var _dock_viewport: SubViewport

var _shared_button_theme: Theme
var _bar_hover_count: Dictionary = {"top": 0, "dock": 0}
var _top_bar_node: Node3D
var _dock_bar_node: Node3D
var _input_status_label: Label = null
var _status_refresh_timer: float = 0.0
var _toast_timer: float = 0.0
var _toast_text: String = ""
var _bars_visible_cached: bool = false
var _bars_mode_applied: int = -1


func _ready() -> void:
	_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_shared_button_theme = _make_shared_button_theme()
	_top_bar_node = get_node_or_null("TopBar")
	_dock_bar_node = get_node_or_null("Dock")
	_build_top_bar()
	_build_dock()
	_sync_bar_viewports(true)
	for bridge_path in ["TopBar/TopBridge", "Dock/DockBridge"]:
		var br := get_node_or_null(bridge_path)
		if br != null and br.has_signal("hover_changed"):
			var key := "top" if bridge_path.begins_with("TopBar") else "dock"
			br.connect("hover_changed", _on_bar_bridge_hover.bind(key))
	if _xr != null:
		if not _xr.passthrough_changed.is_connected(sync_passthrough_state):
			_xr.passthrough_changed.connect(sync_passthrough_state)
		if _xr.has_signal("passthrough_backend_changed"):
			_xr.connect("passthrough_backend_changed", _on_xr_backend_changed)
		call_deferred("sync_passthrough_state", _xr.is_passthrough_enabled())


# --- Construction ----------------------------------------------------------

func _build_top_bar() -> void:
	var surface := get_node_or_null("TopBar/Surface") as MeshInstance3D
	var viewport := get_node_or_null("TopBar/TopViewport") as SubViewport
	if surface == null or viewport == null:
		return
	_top_viewport = viewport
	_bind_texture(surface, viewport)

	var root := viewport.get_node_or_null("Root") as Control
	if root == null:
		return
	root.theme = _shared_button_theme
	_add_bar_backdrop(root, 50)

	var row := root.get_node_or_null("Row") as HBoxContainer
	if row == null:
		return

	_passthrough_button = Button.new()
	_passthrough_button.text = "MR / VR"
	_passthrough_button.pressed.connect(_on_passthrough_pressed)
	_style_visionos_button(_passthrough_button, "top")
	row.add_child(_passthrough_button)

	var demo_button := Button.new()
	demo_button.text = "Demo"
	demo_button.pressed.connect(func() -> void: dock_item_pressed.emit("demo_tour"))
	_style_visionos_button(demo_button, "top")
	row.add_child(demo_button)

	var settings_button := Button.new()
	settings_button.text = "Ajustes"
	settings_button.pressed.connect(func() -> void: settings_pressed.emit())
	_style_visionos_button(settings_button, "top")
	row.add_child(settings_button)

	var status_pill := PanelContainer.new()
	status_pill.name = "InputStatusPill"
	status_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill_sb := StyleBoxFlat.new()
	pill_sb.bg_color = Color(0.0902, 0.0745, 0.1137, 0.84) # SURFACE_CARD @ 0.84
	pill_sb.border_color = GLASS_BORDER
	pill_sb.set_border_width_all(1)
	pill_sb.set_corner_radius_all(18)
	pill_sb.content_margin_left = 16
	pill_sb.content_margin_right = 16
	pill_sb.content_margin_top = 6
	pill_sb.content_margin_bottom = 6
	pill_sb.set_anti_aliased(true)
	status_pill.add_theme_stylebox_override("panel", pill_sb)

	_input_status_label = Label.new()
	_input_status_label.name = "InputStatusLabel"
	_input_status_label.text = "Listo"
	_input_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_input_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_input_status_label.add_theme_font_size_override("font_size", 16)
	_input_status_label.add_theme_color_override("font_color", GLASS_TEXT)
	status_pill.add_child(_input_status_label)
	row.add_child(status_pill)


func show_status_toast(message: String, duration_sec: float = 4.0) -> void:
	_toast_text = message
	_toast_timer = maxf(duration_sec, 0.5)
	if _input_status_label != null:
		_input_status_label.text = message
		_input_status_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)


func _on_bar_bridge_hover(hovering: bool, key: String) -> void:
	_bar_hover_count[key] = 1 if hovering else 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_bar_viewports(true)


## Bars render only while visible in the tree; hidden bars used to keep two
## SubViewports (with MSAA 2x) drawing every frame behind the scenes.
func _sync_bar_viewports(force: bool = false) -> void:
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	if not force and vis == _bars_visible_cached:
		return
	_bars_visible_cached = vis
	var mode: SubViewport.UpdateMode = SubViewport.UPDATE_ALWAYS if vis else SubViewport.UPDATE_DISABLED
	if int(mode) == _bars_mode_applied:
		return
	_bars_mode_applied = int(mode)
	for vp in [_top_viewport, _dock_viewport]:
		if vp != null and is_instance_valid(vp):
			(vp as SubViewport).render_target_update_mode = mode


func _process(delta: float) -> void:
	_sync_bar_viewports()
	if not _bars_visible_cached:
		return
	if _input_status_label == null or _xr == null:
		return
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		_input_status_label.text = _toast_text
		if _toast_timer <= 0.0:
			_toast_text = ""
			_input_status_label.add_theme_color_override("font_color", GLASS_TEXT)
		else:
			return
	_status_refresh_timer += delta
	if _status_refresh_timer < 0.25:
		return
	_status_refresh_timer = 0.0
	if _xr.is_session_active() and _xr.has_method("get_hand_debug_summary"):
		_input_status_label.text = String(_xr.call("get_hand_debug_summary"))
	else:
		_input_status_label.text = "Escritorio"


func _build_dock() -> void:
	var surface := get_node_or_null("Dock/Surface") as MeshInstance3D
	var viewport := get_node_or_null("Dock/DockViewport") as SubViewport
	if surface == null or viewport == null:
		return
	_dock_viewport = viewport
	_bind_texture(surface, viewport)

	var root := viewport.get_node_or_null("Root") as Control
	if root == null:
		return
	root.theme = _shared_button_theme
	_add_bar_backdrop(root, 45)

	var row := root.get_node_or_null("Row") as HBoxContainer
	if row == null:
		return
	for item in DOCK_ITEMS:
		var button := Button.new()
		button.text = item["label"]
		button.pressed.connect(_on_dock_pressed.bind(item["id"]))
		_style_visionos_button(button, "dock")
		row.add_child(button)


## The ViewportTexture of a hand written .tscn cannot resolve its viewport
## at runtime, so the texture is bound here instead.
func _bind_texture(surface: MeshInstance3D, viewport: SubViewport) -> void:
	viewport.msaa_2d = Viewport.MSAA_DISABLED
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var material := surface.material_override as StandardMaterial3D
	if material == null:
		material = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		surface.material_override = material
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.albedo_texture = viewport.get_texture()


func _add_bar_backdrop(root: Control, radius: int) -> void:
	if root == null or root.has_node("GlassPill"):
		return
	var backdrop := Panel.new()
	backdrop.name = "GlassPill"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_theme_stylebox_override(
		"panel",
		VisionOSThemeScript.make_unified_glass_style(true, radius, Vector4.ZERO)
	)
	root.add_child(backdrop)
	root.move_child(backdrop, 0)


func _make_glass_button_style(bg: Color, border: Color, radius: int, margin: Vector4) -> StyleBoxFlat:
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
	sb.set_corner_detail(6)
	return sb


func _make_shared_button_theme() -> Theme:
	var theme := Theme.new()
	var margin := Vector4(18.0, 12.0, 18.0, 12.0)
	var radius := 26
	var transparent_border := Color(0.0, 0.0, 0.0, 0.0)
	# Aeri ghost ladder: 10% rest -> 18% hover -> 24% pressed.
	var normal := _make_glass_button_style(Color(1.0, 1.0, 1.0, 0.10), transparent_border, radius, margin)
	var hover := _make_glass_button_style(Color(1.0, 1.0, 1.0, 0.18), transparent_border, radius, margin)
	var pressed := _make_glass_button_style(Color(1.0, 1.0, 1.0, 0.24), transparent_border, radius, margin)
	var disabled := _make_glass_button_style(Color(1.0, 1.0, 1.0, 0.05), transparent_border, radius, margin)
	var focus := VisionOSThemeScript.make_focus_ring_style(VisionOSThemeScript.TEXT_PRIMARY, radius, 2, 3.0)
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
	theme.set_color("font_color", "Button", GLASS_TEXT)
	theme.set_color("font_hover_color", "Button", GLASS_TEXT)
	theme.set_color("font_pressed_color", "Button", GLASS_TEXT)
	theme.set_color("font_hover_pressed_color", "Button", GLASS_TEXT)
	theme.set_color("font_focus_color", "Button", GLASS_TEXT)
	theme.set_color("font_disabled_color", "Button", GLASS_TEXT_DIM)
	theme.set_color("font_outline_color", "Button", Color(0, 0, 0, 0))
	theme.set_constant("h_separation", "Button", 10)
	theme.set_constant("outline_size", "Button", 0)
	theme.set_font_size("font_size", "Button", 20)
	return theme


func _style_visionos_button(button: Button, context: String) -> void:
	if button == null:
		return
	if context == "top":
		button.custom_minimum_size = Vector2(180, BAR_TARGET_HEIGHT)
	else:
		button.custom_minimum_size = Vector2(84, BAR_TARGET_HEIGHT)
	button.add_theme_font_size_override("font_size", 20)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


# --- Actions ---------------------------------------------------------------

func _on_xr_backend_changed(_backend: String, _chroma_hex: String) -> void:
	if _xr != null:
		sync_passthrough_state(_xr.is_passthrough_enabled())


func _on_passthrough_pressed() -> void:
	if _xr == null:
		return
	# The button toggles between MR (passthrough on) and VR (opaque).
	var want_enabled := not _xr.is_passthrough_enabled()
	_xr.set_passthrough(want_enabled)
	var actual := _xr.is_passthrough_enabled()
	_update_passthrough_label(actual)
	passthrough_mode_changed.emit(0 if actual else 1)


func _update_passthrough_label(enabled: bool) -> void:
	if _passthrough_button == null:
		return
	if not enabled:
		_passthrough_button.text = "VR"
		return
	var backend := ""
	if _xr != null and _xr.has_method("get_passthrough_backend"):
		backend = String(_xr.call("get_passthrough_backend"))
	_passthrough_button.text = "MR Chroma" if backend == "pcvr_chroma" else "MR"


func _on_dock_pressed(id: String) -> void:
	dock_item_pressed.emit(id)


## Shows the passthrough state that the XR session is actually in.
func sync_passthrough_state(enabled: bool) -> void:
	_update_passthrough_label(enabled)

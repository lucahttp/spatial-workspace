extends Node3D
## System bars: the simplified top bar and the visionOS-style bottom dock.
##
## Top bar
## -------
## Three primary buttons: "Passthrough MR / VR" (switches the XR session
## between mixed reality and virtual reality), "Demo" (runs the full Spatial
## Lab showcase) and "Ajustes".
##
## Bottom dock
## ------------
## A compact floating row of quick access buttons, the same set the web
## build had (Inicio, wZed, Preview, Fuentes, Voz).
##
## Both bars are spatial panels: each one is a QuadMesh textured with a
## SubViewport, so the vaporwave theme applies to every button.

signal passthrough_mode_changed(mode: int)
signal settings_pressed()
signal dock_item_pressed(id: String)

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")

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


func _ready() -> void:
	_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_shared_button_theme = _make_shared_button_theme()
	_top_bar_node = get_node_or_null("TopBar")
	_dock_bar_node = get_node_or_null("Dock")
	_build_top_bar()
	_build_dock()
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

	var row := root.get_node_or_null("Row") as HBoxContainer
	if row == null:
		return

	_passthrough_button = Button.new()
	_passthrough_button.text = "Passthrough MR / VR"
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
	pill_sb.bg_color = Color(0.07, 0.12, 0.22, 0.85)
	pill_sb.border_color = Color(0.32, 0.76, 0.98, 0.45)
	pill_sb.set_border_width_all(1)
	pill_sb.set_corner_radius_all(18)
	pill_sb.content_margin_left = 14
	pill_sb.content_margin_right = 14
	pill_sb.content_margin_top = 6
	pill_sb.content_margin_bottom = 6
	status_pill.add_theme_stylebox_override("panel", pill_sb)

	_input_status_label = Label.new()
	_input_status_label.name = "InputStatusLabel"
	_input_status_label.text = "XR · Listo"
	_input_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_input_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_input_status_label.add_theme_font_size_override("font_size", 16)
	_input_status_label.add_theme_color_override("font_color", Color(0.62, 0.92, 1.0, 0.96))
	status_pill.add_child(_input_status_label)
	row.add_child(status_pill)


func show_status_toast(message: String, duration_sec: float = 4.0) -> void:
	_toast_text = message
	_toast_timer = maxf(duration_sec, 0.5)
	if _input_status_label != null:
		_input_status_label.text = message
		_input_status_label.add_theme_color_override("font_color", Color(0.28, 0.98, 0.72, 1.0))


func _process(delta: float) -> void:
	if _input_status_label == null or _xr == null:
		return
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		_input_status_label.text = _toast_text
		if _toast_timer <= 0.0:
			_toast_text = ""
			_input_status_label.add_theme_color_override("font_color", Color(0.62, 0.92, 1.0, 0.96))
		else:
			return
	_status_refresh_timer += delta
	if _status_refresh_timer < 0.25:
		return
	_status_refresh_timer = 0.0
	if _xr.is_session_active() and _xr.has_method("get_hand_debug_summary"):
		_input_status_label.text = String(_xr.call("get_hand_debug_summary"))
	else:
		_input_status_label.text = "Escritorio · Mouse"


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
	viewport.msaa_2d = Viewport.MSAA_2X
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


func _make_shared_button_theme() -> Theme:
	var theme := VisionOSThemeScript.make_button_theme(Color("#0ea5e9"))
	theme.set_font_size("font_size", "Button", 20)
	return theme


func _style_visionos_button(button: Button, context: String) -> void:
	if button == null:
		return
	if context == "top":
		button.custom_minimum_size = Vector2(180, 56)
	else:
		button.custom_minimum_size = Vector2(84, 56)
	button.add_theme_font_size_override("font_size", 20)
	button.mouse_entered.connect(_on_button_hover.bind(button, true))
	button.mouse_exited.connect(_on_button_hover.bind(button, false))


func _on_button_hover(button: Button, entered: bool) -> void:
	if button == null:
		return
	button.modulate = Color(1.0, 1.0, 1.0, 1.0) if entered else Color(0.94, 0.96, 1.0, 1.0)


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
	_passthrough_button.text = "MR Chroma" if backend == "pcvr_chroma" else "Passthrough MR"


func _on_dock_pressed(id: String) -> void:
	dock_item_pressed.emit(id)


## Shows the passthrough state that the XR session is actually in.
func sync_passthrough_state(enabled: bool) -> void:
	_update_passthrough_label(enabled)

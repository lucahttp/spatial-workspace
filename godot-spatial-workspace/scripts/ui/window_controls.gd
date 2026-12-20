class_name VisionOSWindowControls
extends HBoxContainer
## VisionOS / macOS-style window traffic light controls: three round buttons in a row
## (close, minimize, resize). Designed to live inside a panel's SubViewport alongside
## other 2D UI; emits signals the host (e.g. spatial panel or workspace) connects to.
##
## Signals
## -------
##   close_pressed       : user tapped/clicked the close button
##   minimize_pressed    : user tapped/clicked the minimize button
##   resize_started      : user tapped/clicked the resize button (host begins interactive resize)
##
## How to mount inside a panel SubViewport (without touching other files)
## ---------------------------------------------------------------------------
##
## Option A — Code-only (recommended):
##   - In your panel's content root (a Control inside the SubViewport), create an instance:
##
##       var controls := VisionOSWindowControls.new()
##       controls.set_anchors_preset(Control.PRESET_TOP_RIGHT)
##       controls.offset_top = 6
##       controls.offset_right = -6
##       get_node("SomeContentContainer").add_child(controls)
##
##   - Connect the signals to your panel's logic:
##
##       controls.close_pressed.connect(_request_close)
##       controls.minimize_pressed.connect(_minimize_or_hide)
##       controls.resize_started.connect(_begin_interactive_resize)
##
## Option B — Scene file:
##   - Add an HBoxContainer node to your panel's SubViewport 2D scene
##   - Attach this script (`res://scripts/ui/window_controls.gd`)
##   - The script creates three buttons at runtime in `_ready()`. Do NOT manually add
##     Button children named "CloseButton", "MinimizeButton", or "ResizeButton" unless
##     you want to style those in the editor (this script finds and reuses them).
##
## Recommended SubViewport sizing to hit the ≥60pt conceptual tap target:
##   - A `SubViewport` at 1024x640 mapped onto a ~0.95m panel makes 44px buttons
##     feel smaller. Increase the SubViewport size (e.g. 1536x960), or add a scale
##     to this container (`scale = Vector2(1.5, 1.5)`), to push the effective tap target
##     over the visionOS / Apple HIG minimum of 44pt / recommended 60pt.
##
## Exports
## -------
##   accent      : restrained glass tint applied to the chrome buttons in hover/pressed states
##   button_size : minimum size for each button (default 44x44 per spec; increase for safer VR)
##   glyphs      : text glyphs for each button (replace if your font lacks the defaults)
##
## Public API
## ----------
##   set_accent(color) -> void
##       Recolors the traffic lights to use a new accent. Changes take effect immediately.
##
##   get_close_button() -> Button?
##   get_minimize_button() -> Button?
##   get_resize_button() -> Button?
##       Return the underlying Button node for advanced styling or `gui_input` connections.
##
## Notes
## -----
##   - This container uses `mouse_filter = MOUSE_FILTER_IGNORE` so it doesn't block pointer
##     interactions with the panel behind the buttons.
##   - Buttons use `focus_mode = FOCUS_NONE` to avoid focus outlines in VR.
##   - The script will be registered under `class_name VisionOSWindowControls` after the
##     Godot editor imports it and generates a `.uid` file.

signal close_pressed
signal minimize_pressed
signal resize_started

const CLOSE_BASE := Color(1.0, 1.0, 1.0, 0.12)
const MINIMIZE_BASE := Color(1.0, 1.0, 1.0, 0.10)
const RESIZE_BASE := Color(1.0, 1.0, 1.0, 0.10)

const GLYPH_COLOR := Color(0.96, 0.97, 0.99)
const GLYPH_ALPHA := 0.92

const ACCENT_MIX_NORMAL := 0.06
const ACCENT_MIX_HOVER := 0.14
const ACCENT_MIX_PRESSED := 0.26

const BUTTON_SEPARATION := 8

@export var accent: Color = Color(0.78, 0.88, 1.0, 1.0)

@export var button_size := Vector2(44.0, 44.0)

@export var close_glyph := "×"
@export var minimize_glyph := "-"
@export var resize_glyph := "+"

@export var close_tooltip := "Cerrar ventana"
@export var minimize_tooltip := "Minimizar ventana"
@export var resize_tooltip := "Redimensionar ventana"

var _close_btn: Button
var _minimize_btn: Button
var _resize_btn: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", BUTTON_SEPARATION)

	_close_btn = _find_or_create_button("CloseButton")
	_minimize_btn = _find_or_create_button("MinimizeButton")
	_resize_btn = _find_or_create_button("ResizeButton")

	_apply_button_base(_close_btn)
	_apply_button_base(_minimize_btn)
	_apply_button_base(_resize_btn)

	_close_btn.text = close_glyph
	_minimize_btn.text = minimize_glyph
	_resize_btn.text = resize_glyph

	_close_btn.tooltip_text = close_tooltip
	_minimize_btn.tooltip_text = minimize_tooltip
	_resize_btn.tooltip_text = resize_tooltip

	_close_btn.pressed.connect(func() -> void: close_pressed.emit())
	_minimize_btn.pressed.connect(func() -> void: minimize_pressed.emit())
	_resize_btn.pressed.connect(func() -> void: resize_started.emit())

	apply_styles()


func _find_or_create_button(node_name: String) -> Button:
	var existing := get_node_or_null(node_name) as Button
	if existing != null:
		return existing
	var btn := Button.new()
	btn.name = node_name
	add_child(btn)
	return btn


func _apply_button_base(btn: Button) -> void:
	if btn == null:
		return
	btn.custom_minimum_size = button_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.mouse_filter = Control.MOUSE_FILTER_STOP


func apply_styles() -> void:
	if _close_btn != null:
		_apply_styles_for_button(_close_btn, CLOSE_BASE)
	if _minimize_btn != null:
		_apply_styles_for_button(_minimize_btn, MINIMIZE_BASE)
	if _resize_btn != null:
		_apply_styles_for_button(_resize_btn, RESIZE_BASE)


func _apply_styles_for_button(btn: Button, base_color: Color) -> void:
	var radius := button_size.x * 0.5
	var glyph_color := GLYPH_COLOR.lerp(accent, ACCENT_MIX_NORMAL * 0.5)
	glyph_color.a = GLYPH_ALPHA
	btn.add_theme_color_override("font_color", glyph_color)
	btn.add_theme_color_override("font_hover_color", glyph_color)
	btn.add_theme_color_override("font_pressed_color", glyph_color)
	btn.add_theme_color_override("font_focus_color", glyph_color)
	btn.add_theme_color_override("font_hover_pressed_color", glyph_color)
	btn.add_theme_color_override("font_disabled_color", Color(0.96, 0.97, 0.99, 0.42))

	var normal := _make_round_stylebox(
		base_color.lerp(accent, ACCENT_MIX_NORMAL),
		radius,
		Color(1.0, 1.0, 1.0, 0.16)
	)
	var hover := _make_round_stylebox(
		base_color.lerp(accent, ACCENT_MIX_HOVER),
		radius,
		Color(1.0, 1.0, 1.0, 0.30)
	)
	var pressed := _make_round_stylebox(
		base_color.lerp(accent, ACCENT_MIX_PRESSED),
		radius,
		Color(0.88, 0.93, 1.0, 0.42)
	)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", normal)


func _make_round_stylebox(
	bg_color: Color,
	radius: float,
	border_color: Color = Color(1.0, 1.0, 1.0, 0.16)
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.corner_radius_top_left = int(round(radius))
	sb.corner_radius_top_right = int(round(radius))
	sb.corner_radius_bottom_left = int(round(radius))
	sb.corner_radius_bottom_right = int(round(radius))
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = border_color
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.20)
	sb.shadow_size = 4
	sb.set_anti_aliased(true)
	return sb


func set_accent(new_accent: Color) -> void:
	accent = new_accent
	apply_styles()


func get_close_button() -> Button:
	return _close_btn


func get_minimize_button() -> Button:
	return _minimize_btn


func get_resize_button() -> Button:
	return _resize_btn

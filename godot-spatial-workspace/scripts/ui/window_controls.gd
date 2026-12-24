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
##   - Buttons keep a visible 2 px focus ring for keyboard / controller / gaze parity.
##   - The script will be registered under `class_name VisionOSWindowControls` after the
##     Godot editor imports it and generates a `.uid` file.

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")

signal close_pressed
signal minimize_pressed
signal resize_started

const SURFACE_NORMAL := Color(0.1490, 0.1333, 0.1647, 0.84) # SURFACE_MENU @ 0.84
const SURFACE_HOVER := Color(1.0, 1.0, 1.0, 0.18) # ghost hover ladder
const SURFACE_PRESSED := Color(1.0, 1.0, 1.0, 0.24)
const CLOSE_HOVER := Color(1.0, 0.1882, 0.2824, 0.96) # ACCENT_PRIMARY
const CLOSE_PRESSED := Color(1.0, 0.3020, 0.3804, 0.98) # ACCENT_HOVER
const BORDER_NORMAL := Color(0.9490, 0.9412, 0.9608, 0.16)
const BORDER_HOVER := Color(0.9490, 0.9412, 0.9608, 0.30)

const GLYPH_COLOR := Color(0.9490, 0.9412, 0.9608) # TEXT_PRIMARY (no pure white)
const GLYPH_ALPHA := 0.94
const GLYPH_ON_DANGER := Color(0.0588, 0.0588, 0.0588) # TEXT_ON_LIGHT

const BUTTON_SEPARATION := 8

@export var accent: Color = Color(1.0, 0.1882, 0.2824, 1.0)

## visionOS 60 pt / Meta 60 dp primary target; PICO 56 dp floor.
@export var button_size := Vector2(60.0, 60.0)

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

	_apply_button_base(_close_btn, true)
	_apply_button_base(_minimize_btn, false)
	_apply_button_base(_resize_btn, false)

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


func _apply_button_base(btn: Button, is_close: bool) -> void:
	if btn == null:
		return
	btn.custom_minimum_size = button_size
	btn.focus_mode = Control.FOCUS_ALL
	btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_size_override("font_size", 22)
	btn.set_meta("is_close_control", is_close)


func apply_styles() -> void:
	if _close_btn != null:
		_apply_styles_for_button(_close_btn, true)
	if _minimize_btn != null:
		_apply_styles_for_button(_minimize_btn, false)
	if _resize_btn != null:
		_apply_styles_for_button(_resize_btn, false)


func _apply_styles_for_button(btn: Button, is_close: bool) -> void:
	var radius := button_size.x * 0.5
	var glyph_color := GLYPH_COLOR
	glyph_color.a = GLYPH_ALPHA
	var hover_glyph := glyph_color
	var pressed_glyph := glyph_color
	if is_close:
		hover_glyph = GLYPH_ON_DANGER
		pressed_glyph = GLYPH_ON_DANGER
	btn.add_theme_color_override("font_color", glyph_color)
	btn.add_theme_color_override("font_hover_color", hover_glyph)
	btn.add_theme_color_override("font_pressed_color", pressed_glyph)
	btn.add_theme_color_override("font_focus_color", hover_glyph)
	btn.add_theme_color_override("font_hover_pressed_color", pressed_glyph)
	btn.add_theme_color_override("font_disabled_color", Color(GLYPH_COLOR.r, GLYPH_COLOR.g, GLYPH_COLOR.b, 0.42))

	var normal := _make_round_stylebox(SURFACE_NORMAL, radius, BORDER_NORMAL)
	var close_hover := Color(accent.r, accent.g, accent.b, 0.96)
	var close_pressed := accent.lerp(Color(1.0, 1.0, 1.0, 1.0), 0.16)
	close_pressed.a = 0.98
	var hover_bg := close_hover if is_close else SURFACE_HOVER
	var hover_border := Color(0.0, 0.0, 0.0, 0.0) if is_close else BORDER_HOVER
	var pressed_bg := close_pressed if is_close else SURFACE_PRESSED
	var hover := _make_round_stylebox(hover_bg, radius, hover_border)
	var pressed := _make_round_stylebox(pressed_bg, radius, hover_border)
	var focus := VisionOSThemeScript.make_focus_ring_style(VisionOSThemeScript.TEXT_PRIMARY, int(round(radius)), 2, 3.0)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("hover_pressed", pressed)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", focus)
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

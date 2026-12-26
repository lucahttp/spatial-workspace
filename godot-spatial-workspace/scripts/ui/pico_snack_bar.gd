class_name PicoSnackBar
extends Control
## PICO Snack: transient bottom notification for the 2D panel layer.
##
## Spec (PICO Design Guidelines, spatial-design_foundation_component_presentation_snack):
##   - sits 32 dp above the bottom edge (BOTTOM_MARGIN) and +32 dp in Z;
##   - container width adapts to content with a 480 dp maximum (MAX_WIDTH);
##   - no Action  -> auto-dismiss after 4 s (AUTO_DISMISS_SEC);
##   - with Action -> stays until the user interacts or closes it;
##   - does NOT take focus and never blocks content behind it;
##   - only one Snack at a time: a new message replaces the current one.
##
## The whole tree is built in code so the component can be dropped into any
## panel / SubViewport (`root.add_child(PicoSnackBar.new())`) with no .tscn.

signal action_pressed()
signal dismissed()

# --- PICO geometry / timing (dp == px at the panel reference density) --------
const AUTO_DISMISS_SEC: float = 4.0
const BOTTOM_MARGIN: float = 32.0
const MAX_WIDTH: float = 480.0
## Snack body text is 18 px; the accepted legible band is 12..24 px.
const MAX_FONT_PX: int = 24
const MIN_FONT_PX: int = 12

# --- Internal palette (muted dark surfaces, high-contrast text) --------------
const _BG := Color(0.0902, 0.0745, 0.1137, 0.97) # SURFACE_CARD
const _TEXT := Color(0.9490, 0.9412, 0.9608, 1.0) # TEXT_PRIMARY
const _INFO := Color(0.2431, 0.6510, 1.0, 1.0) # SEMANTIC_LINK
const _SUCCESS := Color(0.2902, 0.8706, 0.5020, 1.0) # SEMANTIC_OK
const _WARNING := Color(1.0, 0.7020, 0.2784, 1.0) # SEMANTIC_WARN
const _ERROR := Color(1.0, 0.3608, 0.4235, 1.0) # SEMANTIC_ERROR
const _BTN_BG := Color(1.0, 1.0, 1.0, 0.10)
const _BTN_HOVER := Color(1.0, 1.0, 1.0, 0.18)
const _BTN_PRESSED := Color(1.0, 1.0, 1.0, 0.24)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const _SNACK_FONT_PX := 18
const _ACTION_FONT_PX := 16
const _ACTION_MIN_HEIGHT := 56.0
const _MIN_WIDTH := 160.0

var _panel: PanelContainer = null
var _hbox: HBoxContainer = null
var _label: Label = null
var _action_button: Button = null

var _message: String = ""
var _action_label: String = ""
var _severity: String = "info"
var _has_action: bool = false
var _auto_dismiss: bool = true
var _timer: float = 0.0

## Test clock: once advance_for_test() is used the engine-driven _process is
## disabled so timer checks are deterministic (no real frame delta leaks in).
var _manual_clock: bool = false


func _init() -> void:
	name = "PicoSnackBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build_ui()
	visibility_changed.connect(_on_visibility_changed)


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	add_child(_panel)

	_hbox = HBoxContainer.new()
	_hbox.name = "HBoxContainer"
	_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hbox.add_theme_constant_override("separation", 12)
	_panel.add_child(_hbox)

	_label = Label.new()
	_label.name = "Label"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", _SNACK_FONT_PX)
	_label.add_theme_color_override("font_color", _TEXT)
	_hbox.add_child(_label)

	_action_button = Button.new()
	_action_button.name = "ActionButton"
	_action_button.visible = false
	_action_button.focus_mode = Control.FOCUS_ALL
	_action_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_action_button.custom_minimum_size = Vector2(0, _ACTION_MIN_HEIGHT)
	_action_button.add_theme_font_size_override("font_size", _ACTION_FONT_PX)
	_action_button.add_theme_color_override("font_color", _TEXT)
	_action_button.add_theme_color_override("font_hover_color", _TEXT)
	_action_button.add_theme_color_override("font_pressed_color", _TEXT)
	_action_button.add_theme_stylebox_override("normal", _make_button_style(_BTN_BG))
	_action_button.add_theme_stylebox_override("hover", _make_button_style(_BTN_HOVER))
	_action_button.add_theme_stylebox_override("pressed", _make_button_style(_BTN_PRESSED))
	_action_button.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(_TEXT, 12, 2, 3.0))
	_action_button.pressed.connect(_on_action_pressed)
	_hbox.add_child(_action_button)

	_apply_severity_style()


func _make_button_style(bg: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(12)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


func _severity_color() -> Color:
	match _severity:
		"success":
			return _SUCCESS
		"warning":
			return _WARNING
		"error":
			return _ERROR
		_:
			return _INFO


func _apply_severity_style() -> void:
	if _panel == null:
		return
	var style := StyleBoxFlat.new()
	style.bg_color = _BG
	style.set_corner_radius_all(16)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	var sev: Color = _severity_color()
	style.border_color = Color(sev.r, sev.g, sev.b, 0.55)
	style.set_border_width_all(1)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	style.shadow_size = 8
	_panel.add_theme_stylebox_override("panel", style)


# --- Public API ---------------------------------------------------------------

## Shows [param text], replacing any current message and restarting the timer.
## options:
##   action_label: String  -> action button caption (Snack then stays open)
##   duration_sec: float   -> explicit auto-dismiss (overrides the defaults)
##   severity: "info" | "success" | "warning" | "error"
func show_message(text: String, options: Dictionary = {}) -> void:
	_message = text
	_label.text = text

	_action_label = String(options.get("action_label", ""))
	_has_action = not _action_label.is_empty()
	_action_button.text = _action_label
	_action_button.visible = _has_action

	_severity = String(options.get("severity", "info"))
	_apply_severity_style()

	# No action -> 4 s default. With action -> stays open unless the caller
	# passes an explicit duration_sec.
	if options.has("duration_sec"):
		_auto_dismiss = true
		_timer = maxf(float(options["duration_sec"]), 0.0)
	else:
		_auto_dismiss = not _has_action
		_timer = AUTO_DISMISS_SEC

	visible = true
	_layout()
	set_process(not _manual_clock and _auto_dismiss)


## Hides the Snack and emits dismissed().
func dismiss() -> void:
	if not visible:
		return
	visible = false
	_timer = 0.0
	dismissed.emit()


func is_message_visible() -> bool:
	return visible


func get_current_message() -> String:
	return _message


func get_action_label() -> String:
	return _action_label


## Test hook: presses the action button as the user would.
func press_action_for_test() -> void:
	if _has_action and visible:
		_on_action_pressed()


## Test hook: advances the timer without waiting real time.
func advance_for_test(delta: float) -> void:
	_manual_clock = true
	set_process(false)
	_tick(delta)


# --- Internals ----------------------------------------------------------------

func _tick(delta: float) -> void:
	if not visible or not _auto_dismiss:
		return
	_timer -= delta
	if _timer <= 0.0:
		dismiss()


func _process(delta: float) -> void:
	if _manual_clock:
		return
	_tick(delta)


func _on_visibility_changed() -> void:
	if not visible:
		set_process(false)


func _on_action_pressed() -> void:
	action_pressed.emit()
	dismiss()


## Places the panel at bottom-center: 32 dp above the bottom edge, width
## adapted to the content and clamped to MAX_WIDTH.
func _layout() -> void:
	if _panel == null:
		return
	var min_size := _panel.get_combined_minimum_size()
	var width := clampf(min_size.x, _MIN_WIDTH, MAX_WIDTH)
	var height := maxf(min_size.y, 0.0)
	_panel.offset_left = -width * 0.5
	_panel.offset_right = width * 0.5
	_panel.offset_top = -height - BOTTOM_MARGIN
	_panel.offset_bottom = -BOTTOM_MARGIN
	# The component never demands more than the 480 dp Snack width.
	custom_minimum_size.x = minf(width, MAX_WIDTH)

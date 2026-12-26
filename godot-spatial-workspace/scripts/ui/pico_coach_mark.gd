class_name PicoCoachMark
extends Control
## PICO Coach Mark: contextual, NON-blocking hint for the 2D panel layer.
##
## Spec (PICO Design Guidelines, spatial-design_foundation_component_surface-content_coach-mark):
##   - does not block interaction: only the action buttons receive input,
##     the rest of the page stays responsive;
##   - one Coach Mark at a time;
##   - at most 2 actions (extra actions are ignored);
##   - legible text: title 22 px, body 17 px (PICO floor is 12 sp).
##
## Default width cap is 420 px (DEFAULT_MAX_WIDTH): Coach Marks float next to
## the element they explain, so they stay narrower than a Snack (480 dp).
## Auto-dismiss is opt-in through options.duration_sec (0 = stays open).

signal action_selected(action_id: String, step_id: String)
signal step_dismissed(step_id: String)

# --- PICO limits ---------------------------------------------------------------
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const MAX_ACTIONS: int = 2
const MIN_FONT_PX: int = 12
const DEFAULT_MAX_WIDTH: float = 420.0

# --- Internal palette (dark glass, high-contrast text) ------------------------
const _BG := Color(0.0902, 0.0745, 0.1137, 0.96) # SURFACE_CARD
const _BORDER := Color(0.9490, 0.9412, 0.9608, 0.14) # BORDER_SPECULAR
const _TEXT := Color(0.9490, 0.9412, 0.9608, 1.0) # TEXT_PRIMARY
const _TEXT_SOFT := Color(0.6039, 0.5804, 0.6510, 1.0) # TEXT_MUTED_AA
const _ACCENT := Color(0.9412, 0.9412, 0.9412, 1.0) # PRIMARY_PILL_BG
const _ACCENT_HOVER := Color(0.9804, 0.9765, 0.9843, 1.0) # PRIMARY_PILL_HOVER (soft white)
const _ACCENT_TEXT := Color(0.0588, 0.0588, 0.0588, 1.0) # TEXT_ON_LIGHT
const _BTN_BG := Color(1.0, 1.0, 1.0, 0.10)
const _BTN_HOVER := Color(1.0, 1.0, 1.0, 0.18)
const _BTN_PRESSED := Color(1.0, 1.0, 1.0, 0.24)

const _TITLE_FONT_PX := 22
const _BODY_FONT_PX := 17
const _ACTION_FONT_PX := 16
const _ACTION_MIN_HEIGHT := 56.0
const _MIN_WIDTH := 200.0

var _panel: PanelContainer = null
var _vbox: VBoxContainer = null
var _title_label: Label = null
var _body_label: Label = null
var _actions_hbox: HBoxContainer = null

var _step_id: String = ""
var _visible_action_count: int = 0
var _duration_sec: float = 0.0
var _timer: float = 0.0

## Test clock: see PicoSnackBar.advance_for_test().
var _manual_clock: bool = false


func _init() -> void:
	name = "PicoCoachMark"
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
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	add_child(_panel)

	var style := StyleBoxFlat.new()
	style.bg_color = _BG
	style.set_corner_radius_all(16)
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 16.0
	style.content_margin_bottom = 16.0
	style.set_border_width_all(1)
	style.border_color = _BORDER
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	style.shadow_size = 10
	_panel.add_theme_stylebox_override("panel", style)

	_vbox = VBoxContainer.new()
	_vbox.name = "VBoxContainer"
	_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(_vbox)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.add_theme_font_size_override("font_size", _TITLE_FONT_PX)
	_title_label.add_theme_color_override("font_color", _TEXT)
	_vbox.add_child(_title_label)

	_body_label = Label.new()
	_body_label.name = "BodyLabel"
	_body_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.add_theme_font_size_override("font_size", _BODY_FONT_PX)
	_body_label.add_theme_color_override("font_color", _TEXT_SOFT)
	_vbox.add_child(_body_label)

	_actions_hbox = HBoxContainer.new()
	_actions_hbox.name = "ActionsHBoxContainer"
	_actions_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions_hbox.alignment = BoxContainer.ALIGNMENT_END
	_actions_hbox.add_theme_constant_override("separation", 12)
	_vbox.add_child(_actions_hbox)


# --- Public API ---------------------------------------------------------------

## Shows a step. step = {id, title, body, actions: [{id, label, primary?}]}.
## Only the first MAX_ACTIONS actions are built. options:
##   duration_sec: float -> auto-dismiss after that many seconds (0 = never).
func show_step(step: Dictionary, options: Dictionary = {}) -> void:
	_step_id = String(step.get("id", ""))
	_title_label.text = String(step.get("title", ""))
	_body_label.text = String(step.get("body", ""))

	_clear_actions()
	var actions: Array = step.get("actions", [])
	_visible_action_count = 0
	for i in range(mini(actions.size(), MAX_ACTIONS)):
		var action: Dictionary = actions[i]
		_add_action_button(
			String(action.get("id", "action_%d" % i)),
			String(action.get("label", "Action")),
			bool(action.get("primary", false))
		)
		_visible_action_count += 1

	_duration_sec = maxf(float(options.get("duration_sec", 0.0)), 0.0)
	_timer = _duration_sec

	visible = true
	_layout()
	set_process(not _manual_clock and _duration_sec > 0.0)


## Hides the Coach Mark and emits step_dismissed(step_id).
func dismiss() -> void:
	if not visible:
		return
	var dismissed_id := _step_id
	visible = false
	_timer = 0.0
	_step_id = ""
	_visible_action_count = 0
	step_dismissed.emit(dismissed_id)


func is_showing() -> bool:
	return visible


func get_step_id() -> String:
	return _step_id


func get_visible_action_count() -> int:
	return _visible_action_count


## Test hook: selects an action by id, as the user would.
func press_action_for_test(action_id: String) -> void:
	if not visible:
		return
	for child in _actions_hbox.get_children():
		if child is Button and child.has_meta("action_id") and String(child.get_meta("action_id")) == action_id:
			_on_action_pressed(action_id)
			return


## Test hook: advances the timer without waiting real time.
func advance_for_test(delta: float) -> void:
	_manual_clock = true
	set_process(false)
	_tick(delta)


# --- Internals ----------------------------------------------------------------

func _add_action_button(action_id: String, label: String, primary: bool) -> void:
	var btn := Button.new()
	btn.name = "ActionButton_" + action_id
	btn.text = label
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.custom_minimum_size = Vector2(0, _ACTION_MIN_HEIGHT)
	btn.add_theme_font_size_override("font_size", _ACTION_FONT_PX)
	btn.set_meta("action_id", action_id)

	if primary:
		btn.add_theme_color_override("font_color", _ACCENT_TEXT)
		btn.add_theme_color_override("font_hover_color", _ACCENT_TEXT)
		btn.add_theme_color_override("font_pressed_color", _ACCENT_TEXT)
		btn.add_theme_stylebox_override("normal", _make_button_style(_ACCENT))
		btn.add_theme_stylebox_override("hover", _make_button_style(_ACCENT_HOVER))
		btn.add_theme_stylebox_override("pressed", _make_button_style(Color(0.82, 0.82, 0.83, 1.0)))
	else:
		btn.add_theme_color_override("font_color", _TEXT)
		btn.add_theme_color_override("font_hover_color", _TEXT)
		btn.add_theme_color_override("font_pressed_color", _TEXT)
		btn.add_theme_stylebox_override("normal", _make_button_style(_BTN_BG))
		btn.add_theme_stylebox_override("hover", _make_button_style(_BTN_HOVER))
		btn.add_theme_stylebox_override("pressed", _make_button_style(_BTN_PRESSED))
	btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(_TEXT, 12, 2, 3.0))

	btn.pressed.connect(_on_action_pressed.bind(action_id))
	_actions_hbox.add_child(btn)


func _make_button_style(bg: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(12)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


## Removes previous action buttons immediately (queue_free alone would keep
## duplicate node names alive until the end of the frame).
func _clear_actions() -> void:
	for child in _actions_hbox.get_children():
		_actions_hbox.remove_child(child)
		child.queue_free()


func _tick(delta: float) -> void:
	if not visible or _duration_sec <= 0.0:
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


func _on_action_pressed(action_id: String) -> void:
	action_selected.emit(action_id, _step_id)
	dismiss()


## Places the panel on the right side of the parent, vertically centered,
## with a 16 px margin; width is content-adaptive and capped at DEFAULT_MAX_WIDTH.
func _layout() -> void:
	if _panel == null:
		return
	var min_size := _panel.get_combined_minimum_size()
	var width := clampf(min_size.x, _MIN_WIDTH, DEFAULT_MAX_WIDTH)
	var height := maxf(min_size.y, 0.0)
	_panel.offset_right = -16.0
	_panel.offset_left = -16.0 - width
	_panel.offset_top = -height * 0.5
	_panel.offset_bottom = height * 0.5
	custom_minimum_size.x = minf(width, DEFAULT_MAX_WIDTH)

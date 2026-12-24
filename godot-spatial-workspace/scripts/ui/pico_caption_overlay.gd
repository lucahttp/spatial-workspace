class_name PicoCaptionOverlay
extends Control
## PICO Caption Overlay: accessible subtitles for 2D panel layer.
##
## Spec (PICO UX guidelines for captions):
##   - sits ~80 dp above bottom edge (BOTTOM_MARGIN) to stay above Snack;
##   - max width 680 dp (MAX_WIDTH);
##   - text base 22 px, clamp 16..32 px (MIN_FONT_PX..MAX_FONT_PX);
##   - max ~2-3 lines (MAX_LINES);
##   - speaker label 14-16 px in accent color;
##   - dark semi-transparent pill panel with border;
##   - anchored bottom-center; mouse_filter = IGNORE everywhere;
##   - auto-dismiss after DEFAULT_DURATION_SEC (4.5 s);
##   - new caption replaces and restarts timer.
##
## The component is built entirely in code so it can be dropped into any
## panel / SubViewport (`root.add_child(PicoCaptionOverlay.new())`) with no .tscn.

signal caption_dismissed()

# --- PICO geometry / timing (dp == px at panel reference density) ----------
const DEFAULT_DURATION_SEC: float = 4.5
const BOTTOM_MARGIN: float = 80.0
const MAX_WIDTH: float = 680.0
const MIN_FONT_PX: int = 16
const MAX_FONT_PX: int = 32
const MAX_LINES: int = 3
const BASE_FONT_PX: int = 22
const SPEAKER_FONT_PX: int = 14

# --- Internal palette (muted dark surfaces, high-contrast text) -------------
const _BG := Color(0.078, 0.075, 0.094, 0.94)
const _TEXT := Color(0.949, 0.941, 0.961, 1.0)
const _ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)  # visionos_theme ACCENT_PRIMARY
const _SPEAKER_TEXT := Color(1.0, 0.1882, 0.2824, 1.0)
const _BORDER := Color(0.949, 0.941, 0.961, 0.14)

var _panel: PanelContainer = null
var _vbox: VBoxContainer = null
var _speaker_label: Label = null
var _text_label: Label = null

var _current_text: String = ""
var _current_speaker: String = ""
var _timer: float = 0.0
var _auto_dismiss: bool = true
var _captions_enabled: bool = true
var _font_scale: float = 1.0
var _manual_clock: bool = false


func _init() -> void:
	name = "PicoCaptionOverlay"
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

	var style := StyleBoxFlat.new()
	style.bg_color = _BG
	style.set_corner_radius_all(16)
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0
	style.border_width_left = 4
	style.border_color = _ACCENT
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	style.shadow_size = 8
	_panel.add_theme_stylebox_override("panel", style)

	_vbox = VBoxContainer.new()
	_vbox.name = "VBoxContainer"
	_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vbox.add_theme_constant_override("separation", 4)
	_panel.add_child(_vbox)

	_speaker_label = Label.new()
	_speaker_label.name = "SpeakerLabel"
	_speaker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speaker_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_speaker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_speaker_label.add_theme_font_size_override("font_size", SPEAKER_FONT_PX)
	_speaker_label.add_theme_color_override("font_color", _SPEAKER_TEXT)
	_vbox.add_child(_speaker_label)

	_text_label = Label.new()
	_text_label.name = "TextLabel"
	_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_text_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text_label.add_theme_font_size_override("font_size", BASE_FONT_PX)
	_text_label.add_theme_color_override("font_color", _TEXT)
	_vbox.add_child(_text_label)

	_apply_font_scale()


func _apply_font_scale() -> void:
	if _text_label != null:
		var scaled_size: int = roundi(BASE_FONT_PX * _font_scale)
		scaled_size = clampi(scaled_size, MIN_FONT_PX, MAX_FONT_PX)
		_text_label.add_theme_font_size_override("font_size", scaled_size)


# --- Public API --------------------------------------------------------------

## Shows [param text], replacing any current caption and restarting the timer.
## options:
##   speaker: String       -> "Vos" | "Orbe" | "Agente" | custom
##   duration_sec: float   -> explicit auto-dismiss (overrides default)
##   severity: String      -> reserved for future styling
func show_caption(text: String, options: Dictionary = {}) -> void:
	if not _captions_enabled:
		visible = false
		return

	_current_text = text
	_current_speaker = String(options.get("speaker", ""))

	_text_label.text = text
	_speaker_label.text = _current_speaker
	_speaker_label.visible = not _current_speaker.is_empty()

	var explicit_duration: bool = options.has("duration_sec")
	if explicit_duration:
		_auto_dismiss = true
		_timer = maxf(float(options["duration_sec"]), 0.0)
	else:
		_auto_dismiss = true
		_timer = DEFAULT_DURATION_SEC

	visible = true
	_layout()
	set_process(not _manual_clock and _auto_dismiss)


## Hides the caption and emits caption_dismissed().
func dismiss() -> void:
	if not visible:
		return
	visible = false
	_timer = 0.0
	caption_dismissed.emit()


func is_caption_visible() -> bool:
	return visible


func get_current_caption() -> String:
	return _current_text


func get_speaker() -> String:
	return _current_speaker


func set_captions_enabled(enabled: bool) -> void:
	_captions_enabled = enabled
	if not enabled:
		dismiss()


func is_captions_enabled() -> bool:
	return _captions_enabled


func set_font_scale(scale: float) -> void:
	_font_scale = clampf(scale, 0.8, 1.5)
	_apply_font_scale()
	if visible:
		_layout()


func get_font_scale() -> float:
	return _font_scale


## Test hook: advances the timer without waiting real time.
func advance_for_test(delta: float) -> void:
	_manual_clock = true
	set_process(false)
	_tick(delta)


# --- Internals ---------------------------------------------------------------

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


## Places the panel at bottom-center: 80 dp above the bottom edge, width
## adapted to the content and clamped to MAX_WIDTH.
func _layout() -> void:
	if _panel == null:
		return
	var min_size := _panel.get_combined_minimum_size()
	var width := clampf(min_size.x, 120.0, MAX_WIDTH)
	var height := maxf(min_size.y, 0.0)
	_panel.offset_left = -width * 0.5
	_panel.offset_right = width * 0.5
	_panel.offset_top = -height - BOTTOM_MARGIN
	_panel.offset_bottom = -BOTTOM_MARGIN
	custom_minimum_size.x = minf(width, MAX_WIDTH)
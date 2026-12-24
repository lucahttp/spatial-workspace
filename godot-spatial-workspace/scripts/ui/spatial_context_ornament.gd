class_name SpatialContextOrnament
extends Control
## Fixed-position bottom ornament (visionOS style) that reveals its controls
## only by modulating opacity. The overlay never participates in the host's
## layout, so revealing or hiding it never moves controls under the finger.
## Hidden controls are made mouse/focus passive so they cannot steal input
## while invisible. Any Button discovered inside the content is raised to the
## project ergonomic floor (VisionOSTheme.enforce_button_ergonomics).

signal reveal_changed(revealed: bool)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const REVEAL_SEC := 0.14
const HIDDEN_ALPHA := 0.0
const SHOWN_ALPHA := 1.0

var _content: Control = null
var _pill: PanelContainer = null
var _altitude_active: bool = false
var _forced_open: bool = false
var _child_focus: bool = false
var _mode_enabled: bool = true
var _revealed: bool = false
var _tween: Tween = null
var _controls: Dictionary = {}


## Builds the overlay under [param host] (expected to be a full-rect Control)
## and adopts [param content] (usually an HBoxContainer of buttons) inside a
## fixed bottom-center glass pill.
func configure(
	host: Control,
	content: Control,
	bottom_margin: float = 12.0,
	with_pill: bool = true
) -> void:
	if host == null or content == null:
		return
	name = "ContextOrnament"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 10
	host.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.name = "OrnamentMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_bottom", int(round(bottom_margin)))
	add_child(margin)

	var column := VBoxContainer.new()
	column.name = "OrnamentColumn"
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	_pill = PanelContainer.new()
	_pill.name = "OrnamentPill"
	_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if with_pill:
		_pill.add_theme_stylebox_override(
			"panel",
			VisionOSThemeScript.make_glass_style(VisionOSThemeScript.SURFACE_MENU, 0.88, 30)
		)
	else:
		_pill.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	column.add_child(_pill)

	if content.get_parent() != null:
		content.get_parent().remove_child(content)
	_content = content
	_pill.add_child(_content)

	modulate.a = HIDDEN_ALPHA
	_revealed = false
	_sync_controls()
	_set_controls_active(false)
	set_process(true)


## Enables the ornament for the active content mode. Switching modes may
## toggle visibility; hover/focus reveals only ever change opacity.
func set_enabled_for_mode(enabled: bool) -> void:
	_mode_enabled = enabled
	visible = enabled
	if not enabled:
		_altitude_active = false
		_forced_open = false
		_child_focus = false
		_update_reveal(false, true)
		return
	_update_reveal(_should_reveal(), false)


## Panel hover (ray/pointer over the window) or keyboard focus drives this.
func set_active(active: bool) -> void:
	_altitude_active = active
	_update_reveal(_should_reveal(), false)


## Keeps the ornament visible while a popover opened from it is on screen.
func set_forced_open(open: bool) -> void:
	_forced_open = open
	_update_reveal(_should_reveal(), false)


func is_revealed() -> bool:
	return _revealed


func get_alpha() -> float:
	return modulate.a


func _should_reveal() -> bool:
	return _mode_enabled and (_altitude_active or _forced_open or _child_focus)


func _update_reveal(reveal: bool, instant: bool) -> void:
	if not _mode_enabled:
		reveal = false
	var changed: bool = _revealed != reveal
	_revealed = reveal
	_set_controls_active(reveal)
	var target_alpha: float = SHOWN_ALPHA if reveal else HIDDEN_ALPHA
	if instant or not is_inside_tree() or VisionOSMotionScript.reduced_motion:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = null
		modulate.a = target_alpha
	else:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = create_tween()
		_tween.tween_property(self, "modulate:a", target_alpha, REVEAL_SEC)
	if changed:
		reveal_changed.emit(_revealed)


func _process(_delta: float) -> void:
	if _content == null or not is_instance_valid(_content):
		return
	_sync_controls()
	if not _revealed:
		# Catch controls added dynamically while the ornament is hidden.
		for id in _controls.keys():
			var entry: Dictionary = _controls[id] as Dictionary
			var c: Control = entry.get("ref", null) as Control
			if c == null or not is_instance_valid(c):
				continue
			if c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				c.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if c.focus_mode != Control.FOCUS_NONE:
				c.focus_mode = Control.FOCUS_NONE


func _sync_controls() -> void:
	if _content == null or not is_instance_valid(_content):
		return
	var stack: Array[Control] = [_content]
	while not stack.is_empty():
		var c: Control = stack.pop_back() as Control
		if c == null or not is_instance_valid(c):
			continue
		var id: int = c.get_instance_id()
		if not _controls.has(id):
			var entry: Dictionary = {
				"ref": c,
				"mouse": int(c.mouse_filter),
				"focus": int(c.focus_mode),
			}
			if c is BaseButton:
				entry["focus"] = int(Control.FOCUS_ALL)
			_controls[id] = entry
			if c is Button:
				VisionOSThemeScript.enforce_button_ergonomics(c as Button)
			if not c.focus_entered.is_connected(_on_child_focus_entered):
				c.focus_entered.connect(_on_child_focus_entered)
			if not c.focus_exited.is_connected(_on_child_focus_exited):
				c.focus_exited.connect(_on_child_focus_exited)
			if not _revealed:
				c.mouse_filter = Control.MOUSE_FILTER_IGNORE
				c.focus_mode = Control.FOCUS_NONE
		for child in c.get_children():
			if child is Control:
				stack.append(child as Control)


func _set_controls_active(reveal: bool) -> void:
	_sync_controls()
	for id in _controls.keys():
		var entry: Dictionary = _controls[id] as Dictionary
		var c: Control = entry.get("ref", null) as Control
		if c == null or not is_instance_valid(c):
			continue
		if reveal:
			c.set("mouse_filter", int(entry.get("mouse", Control.MOUSE_FILTER_STOP)))
			c.set("focus_mode", int(entry.get("focus", Control.FOCUS_NONE)))
		else:
			if c.has_focus():
				c.release_focus()
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
			c.focus_mode = Control.FOCUS_NONE


func _on_child_focus_entered() -> void:
	_refresh_child_focus()


func _on_child_focus_exited() -> void:
	# Focus can move between two ornament controls in the same frame.
	call_deferred("_refresh_child_focus")


func _refresh_child_focus() -> void:
	if not is_inside_tree():
		return
	var any_focused := false
	for id in _controls.keys():
		var entry: Dictionary = _controls[id] as Dictionary
		var c: Control = entry.get("ref", null) as Control
		if c != null and is_instance_valid(c) and c.has_focus():
			any_focused = true
			break
	if any_focused != _child_focus:
		_child_focus = any_focused
		_update_reveal(_should_reveal(), false)

class_name SpatialOverflowMenu
extends Control
## Modal overflow ("…") menu overlay with ergonomic full-width rows. Lives in
## the 2D panel SubViewport as a full-rect overlay; a transparent backdrop
## closes it on outside click. Opened from a button callback, this helper
## keeps the menu items at the project target floor (66 px) and spacing floor
## (22 px) with destructive/close actions placed last by the caller.

signal opened()
signal closed()

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const ITEM_HEIGHT := 66.0
const ITEM_WIDTH := 300.0
const ITEM_SEPARATION := 22.0

var _backdrop: ColorRect = null
var _panel: PanelContainer = null
var _list: VBoxContainer = null
var _items: Array[Dictionary] = []
var _by_id: Dictionary = {}
var _button_theme: Theme = null


func configure(
	host: Control,
	button_theme: Theme = null,
	bottom_margin: float = 24.0,
	item_width: float = ITEM_WIDTH
) -> void:
	if host == null:
		return
	name = "OverflowMenu"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	_button_theme = button_theme
	if _button_theme == null:
		_button_theme = VisionOSThemeScript.make_button_theme(VisionOSThemeScript.ACCENT_PRIMARY)
	host.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_backdrop = ColorRect.new()
	_backdrop.name = "Backdrop"
	_backdrop.color = Color(0.0, 0.0, 0.0, 0.0)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.gui_input.connect(_on_backdrop_gui_input)
	add_child(_backdrop)

	var margin := MarginContainer.new()
	margin.name = "MenuMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", int(round(bottom_margin)))
	add_child(margin)

	var column := VBoxContainer.new()
	column.name = "MenuColumn"
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	_panel = PanelContainer.new()
	_panel.name = "MenuPanel"
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override(
		"panel",
		VisionOSThemeScript.make_glass_style(VisionOSThemeScript.SURFACE_MENU, 0.92, 24)
	)
	column.add_child(_panel)

	_list = VBoxContainer.new()
	_list.name = "Items"
	_list.add_theme_constant_override("separation", int(ITEM_SEPARATION))
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_list)
	visible = false


func add_item(id: String, label: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.name = "Item_%s" % id
	btn.text = label
	btn.custom_minimum_size = Vector2(ITEM_WIDTH, ITEM_HEIGHT)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.focus_mode = Control.FOCUS_ALL
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if _button_theme != null:
		btn.theme = _button_theme
	VisionOSThemeScript.enforce_button_ergonomics(btn)
	btn.pressed.connect(_on_item_pressed.bind(id))
	if _list != null:
		_list.add_child(btn)
	var entry: Dictionary = {"id": id, "button": btn, "callback": callback}
	_items.append(entry)
	_by_id[id] = entry
	return btn


func clear_items() -> void:
	for entry_v in _items:
		var entry: Dictionary = entry_v as Dictionary
		var btn_v: Variant = entry.get("button", null)
		if btn_v != null and is_instance_valid(btn_v as Object):
			var btn: Button = btn_v as Button
			if btn != null:
				btn.visible = false
				btn.disabled = true
				btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
				btn.queue_free()
	_items.clear()
	_by_id.clear()


func has_item(id: String) -> bool:
	return _by_id.has(id)


func get_item_count() -> int:
	return _items.size()


func set_item_label(id: String, label: String) -> void:
	if not _by_id.has(id):
		return
	var entry: Dictionary = _by_id[id] as Dictionary
	var btn: Button = entry.get("button", null) as Button
	if btn != null and is_instance_valid(btn):
		btn.text = label


func set_item_disabled(id: String, disabled: bool) -> void:
	if not _by_id.has(id):
		return
	var entry: Dictionary = _by_id[id] as Dictionary
	var btn: Button = entry.get("button", null) as Button
	if btn != null and is_instance_valid(btn):
		btn.disabled = disabled


func get_item_button(id: String) -> Button:
	if not _by_id.has(id):
		return null
	var entry: Dictionary = _by_id[id] as Dictionary
	return entry.get("button", null) as Button


func open() -> void:
	if visible:
		return
	visible = true
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func is_open() -> bool:
	return visible


func _on_item_pressed(id: String) -> void:
	var callback: Callable = Callable()
	if _by_id.has(id):
		var entry: Dictionary = _by_id[id] as Dictionary
		callback = entry.get("callback", Callable())
	close()
	if callback.is_valid():
		callback.call()


func _on_backdrop_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			close()

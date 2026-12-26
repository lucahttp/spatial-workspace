class_name SpatialUiRenderer2D
extends VBoxContainer
## Native visionOS-style renderer for the `spatial-ui/v1` 2D schema.
##
## Turns a normalized spec dictionary into a real Godot `Control` tree using
## liquid-glass platters, pill buttons and glass sliders. Interactive nodes
## register themselves so the host can read live form state and so a button
## can hand its `action` back to the orchestrator.

signal action_triggered(part_id: String, action: Dictionary, collected_values: Dictionary)
signal history_changed(depth: int)
signal edit_requested(part_id: String, prior_spec: Dictionary)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

const MAX_HISTORY := 24

var _part_id: String = ""
var _current_spec: Dictionary = {}
var _history: Array[Dictionary] = []
var _inputs: Dictionary = {}
var _buttons: Array[Button] = []
var _in_flight: bool = false
var _frozen: bool = false
var _frozen_spec: Dictionary = {}
var _highlight: String = ""


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


# --- Public API -------------------------------------------------------------

## Renders a normalized spec. Returns false when the spec cannot be drawn.
func render_spec(spec: Dictionary, push_history: bool = true) -> bool:
	return _apply_spec(spec, push_history)


## Reads the live value of every registered form control.
## When `ids` is provided only those ids are returned.
func collect_form_values(ids: Array = []) -> Dictionary:
	var values: Dictionary = {}
	for key in _inputs.keys():
		var id: String = str(key)
		if not ids.is_empty() and not ids.has(id):
			continue
		var entry: Variant = _inputs.get(key)
		if entry is Dictionary:
			values[id] = _read_custom_value(entry as Dictionary)
		elif entry is Control:
			values[id] = _read_control_value(entry as Control)
	return values


## Marks the renderer as busy while a callback is in flight.
func set_in_flight(active: bool, pressed_btn: Button = null) -> void:
	_in_flight = active
	for btn in _buttons:
		if btn == null:
			continue
		btn.disabled = active
		if pressed_btn != null and btn == pressed_btn:
			btn.modulate = Color(1.0, 1.0, 1.0, 0.55) if active else Color(1.0, 1.0, 1.0, 1.0)
		else:
			btn.modulate = Color(1.0, 1.0, 1.0, 1.0)


## Freezes the current tree into a read-only snapshot and highlights a label.
func freeze_snapshot(highlighted_label: String = "") -> void:
	_frozen = true
	_frozen_spec = _current_spec.duplicate(true)
	_highlight = highlighted_label
	for btn in _buttons:
		if btn != null:
			btn.disabled = true
	for key in _inputs.keys():
		var entry: Variant = _inputs.get(key)
		if entry is Control:
			(entry as Control).disabled = true
	if not highlighted_label.is_empty():
		_apply_highlight(highlighted_label)


## Restores the tree to an editable state.
func unfreeze() -> void:
	_frozen = false
	_highlight = ""
	for btn in _buttons:
		if btn != null:
			btn.disabled = false
	for key in _inputs.keys():
		var entry: Variant = _inputs.get(key)
		if entry is Control:
			(entry as Control).disabled = false


## Pops the previous spec and renders it. Returns false when there is none.
func go_back() -> bool:
	if _history.is_empty():
		return false
	var previous: Dictionary = _history.pop_back()
	_apply_spec(previous, false)
	return true


## True when at least one previous spec is available.
func can_go_back() -> bool:
	return not _history.is_empty()


## Number of specs kept in the back history.
func get_history_depth() -> int:
	return _history.size()


## The part id of the spec currently on screen.
func get_part_id() -> String:
	return _part_id


## The spec currently on screen.
func get_current_spec() -> Dictionary:
	return _current_spec


## The frozen snapshot, empty when nothing is frozen.
func get_frozen_spec() -> Dictionary:
	return _frozen_spec


## True while a callback is in flight.
func is_in_flight() -> bool:
	return _in_flight


# --- Internals --------------------------------------------------------------

## Shared render path for `render_spec` and `go_back`.
func _apply_spec(spec: Dictionary, push_history: bool) -> bool:
	if spec.is_empty():
		return false
	if _frozen:
		_frozen_spec = spec.duplicate(true)
		return false
	if push_history and not _current_spec.is_empty():
		_history.append(_current_spec.duplicate(true))
		while _history.size() > MAX_HISTORY:
			_history.remove_at(0)
	_current_spec = spec.duplicate(true)
	_part_id = str(spec.get("part_id", ""))
	_rebuild()
	history_changed.emit(get_history_depth())
	return true


## Wipes and rebuilds the whole control tree.
func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_inputs.clear()
	_buttons.clear()
	_frozen = false
	_highlight = ""

	var title: String = str(_current_spec.get("title", ""))
	if not title.is_empty():
		_add_header(title)

	var root: Variant = _current_spec.get("root", {})
	if root is Dictionary:
		_build_node(root as Dictionary, self)
	VisionOSMotionScript.fade_in(self, 0.18)


## Builds the title bar with an optional back affordance.
func _add_header(title: String) -> void:
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	add_child(header)

	var label: Label = Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)

	if can_go_back():
		var back: Button = Button.new()
		back.text = "<"
		back.tooltip_text = "Back"
		back.custom_minimum_size = Vector2(34, 28)
		back.focus_mode = Control.FOCUS_NONE
		back.pressed.connect(_on_back_pressed)
		header.add_child(back)
		_buttons.append(back)


## Dispatches one node by type.
func _build_node(node: Dictionary, parent: Control) -> Control:
	var node_type: String = str(node.get("type", "")).to_lower()
	match node_type:
		"column", "vbox":
			return _build_column(node, parent)
		"row", "hbox":
			return _build_row(node, parent)
		"grid":
			return _build_grid(node, parent)
		"card":
			return _build_card(node, parent)
		"tabs":
			return _build_tabs(node, parent)
		"scroll":
			return _build_scroll(node, parent)
		"divider":
			return _build_divider(node, parent)
		"spacer":
			return _build_spacer(node, parent)
		"text", "markdown":
			return _build_text(node, parent)
		"badge", "tag":
			return _build_badge(node, parent)
		"stat", "kpi":
			return _build_stat(node, parent)
		"progress":
			return _build_progress(node, parent)
		"bar_chart":
			return _build_bar_chart(node, parent)
		"radial_gauge":
			return _build_radial_gauge(node, parent)
		"table":
			return _build_table(node, parent)
		"code_block":
			return _build_code_block(node, parent)
		"image_preview":
			return _build_image_preview(node, parent)
		"text_input", "input":
			return _build_text_input(node, parent)
		"button":
			return _build_button(node, parent)
		"chip_group":
			return _build_chip_group(node, parent)
		"segmented":
			return _build_segmented(node, parent)
		"toggle", "switch":
			return _build_toggle(node, parent)
		"slider":
			return _build_slider(node, parent)
		"stepper":
			return _build_stepper(node, parent)
		"countdown", "timer":
			return _build_countdown(node, parent)
		_:
			var fallback: Label = Label.new()
			fallback.text = str(node.get("value", node.get("label", "")))
			fallback.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
			parent.add_child(fallback)
			return fallback


## Builds every child of a node into `parent`.
func _build_children(node: Dictionary, parent: Control) -> void:
	var children: Variant = node.get("children", [])
	if not (children is Array):
		return
	for child_v in children:
		if child_v is Dictionary:
			_build_node(child_v as Dictionary, parent)


func _build_column(node: Dictionary, parent: Control) -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", int(node.get("gap", 10)))
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	_build_children(node, column)
	return column


func _build_row(node: Dictionary, parent: Control) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", int(node.get("gap", 8)))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	_build_children(node, row)
	return row


func _build_grid(node: Dictionary, parent: Control) -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = maxi(1, int(node.get("columns", 2)))
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(grid)
	_build_children(node, grid)
	return grid


func _build_card(node: Dictionary, parent: Control) -> Control:
	var card: PanelContainer = PanelContainer.new()
	var accent: Color = _accent_of(node)
	var tint: Color = VisionOSThemeScript.SURFACE_CARD.lerp(accent, 0.05)
	var style: StyleBoxFlat = VisionOSThemeScript.make_glass_style(
		tint, 0.92, 22)
	card.add_theme_stylebox_override("panel", style)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 8)
	card.add_child(inner)

	var title: String = str(node.get("title", ""))
	if not title.is_empty():
		var title_label: Label = Label.new()
		title_label.text = title
		title_label.add_theme_font_size_override("font_size", 16)
		title_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
		inner.add_child(title_label)
	_build_children(node, inner)
	return card


func _build_tabs(node: Dictionary, parent: Control) -> Control:
	var tabs: TabContainer = TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(tabs)
	var tab_list: Variant = node.get("tabs", [])
	if not (tab_list is Array):
		return tabs
	for tab_v in tab_list:
		if not (tab_v is Dictionary):
			continue
		var tab: Dictionary = tab_v as Dictionary
		var tab_label: String = str(tab.get("label", "Tab"))
		var page: VBoxContainer = VBoxContainer.new()
		page.name = tab_label
		page.add_theme_constant_override("separation", 8)
		tabs.add_child(page)
		var tab_children: Variant = tab.get("children", [])
		if tab_children is Array:
			for child_v in tab_children:
				if child_v is Dictionary:
					_build_node(child_v as Dictionary, page)
	return tabs


func _build_scroll(node: Dictionary, parent: Control) -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	var inner: VBoxContainer = VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 8)
	scroll.add_child(inner)
	_build_children(node, inner)
	return scroll


func _build_divider(_node: Dictionary, parent: Control) -> Control:
	var divider: HSeparator = HSeparator.new()
	parent.add_child(divider)
	return divider


func _build_spacer(node: Dictionary, parent: Control) -> Control:
	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(
		float(node.get("width", 0.0)),
		float(node.get("height", 12.0)))
	parent.add_child(spacer)
	return spacer


func _build_text(node: Dictionary, parent: Control) -> Control:
	var value: String = str(node.get("value", node.get("text", "")))
	var style: String = str(node.get("style", "body")).to_lower()
	var text_node: RichTextLabel = RichTextLabel.new()
	text_node.bbcode_enabled = value.contains("[")
	text_node.fit_content = true
	text_node.scroll_active = false
	text_node.text = value
	text_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match style:
		"title":
			text_node.add_theme_font_size_override("normal_font_size", 24)
			text_node.add_theme_color_override("default_color", VisionOSThemeScript.TEXT_PRIMARY)
		"subtitle":
			text_node.add_theme_font_size_override("normal_font_size", 18)
			text_node.add_theme_color_override("default_color", VisionOSThemeScript.TEXT_PRIMARY)
		"caption":
			text_node.add_theme_font_size_override("normal_font_size", 12)
			text_node.add_theme_color_override("default_color", VisionOSThemeScript.TEXT_SECONDARY)
		"mono":
			text_node.add_theme_font_size_override("normal_font_size", 13)
			text_node.add_theme_color_override("default_color", VisionOSThemeScript.TEXT_SECONDARY)
		_:
			text_node.add_theme_font_size_override("normal_font_size", 15)
			text_node.add_theme_color_override("default_color", VisionOSThemeScript.TEXT_PRIMARY)
	parent.add_child(text_node)
	return text_node


func _build_badge(node: Dictionary, parent: Control) -> Control:
	var accent: Color = _accent_of(node)
	var pill: PanelContainer = PanelContainer.new()
	var tint: Color = Color(0.14, 0.16, 0.20).lerp(accent, 0.08)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(tint.r, tint.g, tint.b, 0.74)
	style.set_corner_radius_all(12)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	style.border_width_bottom = 1
	style.border_width_top = 1
	style.border_width_left = 1
	style.border_width_right = 1
	style.border_color = Color(1.0, 1.0, 1.0, 0.18)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.0)
	pill.add_theme_stylebox_override("panel", style)
	parent.add_child(pill)

	var label: Label = Label.new()
	label.text = str(node.get("label", node.get("value", "")))
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color",
		accent.lerp(VisionOSThemeScript.TEXT_PRIMARY, 0.55))
	pill.add_child(label)
	return pill


func _build_stat(node: Dictionary, parent: Control) -> Control:
	var accent: Color = _accent_of(node)
	var card: PanelContainer = PanelContainer.new()
	var tint: Color = VisionOSThemeScript.SURFACE_CARD.lerp(accent, 0.06)
	var style: StyleBoxFlat = VisionOSThemeScript.make_glass_style(
		tint, 0.90, 20)
	card.add_theme_stylebox_override("panel", style)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 2)
	card.add_child(inner)

	var caption: Label = Label.new()
	caption.text = str(node.get("label", ""))
	caption.add_theme_font_size_override("font_size", 12)
	caption.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
	inner.add_child(caption)

	var value: Label = Label.new()
	value.text = str(node.get("value", ""))
	value.add_theme_font_size_override("font_size", 28)
	value.add_theme_color_override("font_color",
		accent.lerp(VisionOSThemeScript.TEXT_PRIMARY, 0.35))
	inner.add_child(value)

	var delta_text: String = str(node.get("delta", node.get("trend", "")))
	if not delta_text.is_empty():
		var delta: Label = Label.new()
		delta.text = delta_text
		delta.add_theme_font_size_override("font_size", 12)
		delta.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		inner.add_child(delta)
	return card


func _build_progress(node: Dictionary, parent: Control) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)

	var value: float = _to_float(node.get("value", 0.0))
	var accent: Color = _accent_of(node).lerp(VisionOSThemeScript.ACCENT, 0.45)
	var bar: ProgressBar = ProgressBar.new()
	if value <= 1.0:
		bar.max_value = 1.0
		bar.value = value
	else:
		bar.max_value = 100.0
		bar.value = value
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 8.0)
	bar.add_theme_stylebox_override("background", _make_pill_style(
		Color(0.07, 0.08, 0.10, 0.72), Color(1.0, 1.0, 1.0, 0.14), 1, 8))
	bar.add_theme_stylebox_override("fill", _make_pill_style(
		Color(accent.r, accent.g, accent.b, 0.88), Color(1.0, 1.0, 1.0, 0.0), 0, 8))
	box.add_child(bar)

	var caption: String = str(node.get("label", ""))
	if not caption.is_empty():
		var label: Label = Label.new()
		label.text = caption
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		box.add_child(label)
	return box


func _build_bar_chart(node: Dictionary, parent: Control) -> Control:
	var chart: Control = Control.new()
	chart.custom_minimum_size = Vector2(220.0, 120.0)
	chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(chart)

	var bars: Array = []
	var bars_v: Variant = node.get("bars", [])
	if bars_v is Array:
		bars = bars_v as Array
	chart.resized.connect(chart.queue_redraw)
	chart.draw.connect(_on_bar_chart_draw.bind(chart, bars))
	chart.queue_redraw()
	return chart


func _build_radial_gauge(node: Dictionary, parent: Control) -> Control:
	var gauge: Control = Control.new()
	gauge.custom_minimum_size = Vector2(120.0, 120.0)
	parent.add_child(gauge)

	var state: Dictionary = {
		"value": _to_float(node.get("value", 0.0)),
		"min": _to_float(node.get("min", 0.0)),
		"max": _to_float(node.get("max", 100.0)),
		"label": str(node.get("label", "")),
		"accent": _accent_of(node),
	}
	gauge.resized.connect(gauge.queue_redraw)
	gauge.draw.connect(_on_radial_gauge_draw.bind(gauge, state))
	gauge.queue_redraw()
	return gauge


func _build_table(node: Dictionary, parent: Control) -> Control:
	var grid: GridContainer = GridContainer.new()
	var columns: Array = []
	var columns_v: Variant = node.get("columns", [])
	if columns_v is Array:
		columns = columns_v as Array
	grid.columns = maxi(1, columns.size())
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)

	for column_v in columns:
		var header: Label = Label.new()
		header.text = str(column_v)
		header.add_theme_font_size_override("font_size", 12)
		header.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		grid.add_child(header)

	var rows: Array = []
	var rows_v: Variant = node.get("rows", [])
	if rows_v is Array:
		rows = rows_v as Array
	for row_v in rows:
		if not (row_v is Array):
			continue
		var row: Array = row_v as Array
		for cell_v in row:
			var cell: Label = Label.new()
			cell.text = str(cell_v)
			cell.add_theme_font_size_override("font_size", 14)
			cell.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
			grid.add_child(cell)
	return grid


func _build_code_block(node: Dictionary, parent: Control) -> Control:
	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = VisionOSThemeScript.make_glass_style(
		Color(0.07, 0.08, 0.10), 0.72, 16)
	card.add_theme_stylebox_override("panel", style)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	card.add_child(inner)

	var language: String = str(node.get("language", ""))
	if not language.is_empty():
		var tag: Label = Label.new()
		tag.text = language.to_upper()
		tag.add_theme_font_size_override("font_size", 12) # PICO minimum 12 sp
		tag.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		inner.add_child(tag)

	var code: Label = Label.new()
	code.text = str(node.get("code", node.get("value", "")))
	code.add_theme_font_size_override("font_size", 13)
	code.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	code.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(code)
	return card


func _build_image_preview(node: Dictionary, parent: Control) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)

	var path: String = str(node.get("url", node.get("path", "")))
	var texture: Texture2D = _load_texture(path)
	if texture != null:
		var preview: TextureRect = TextureRect.new()
		preview.texture = texture
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.custom_minimum_size = Vector2(180.0, 130.0)
		box.add_child(preview)

	var caption: String = str(node.get("caption", ""))
	if not caption.is_empty():
		var label: Label = Label.new()
		label.text = caption
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		box.add_child(label)
	return box


func _build_text_input(node: Dictionary, parent: Control) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)

	var caption: String = str(node.get("label", ""))
	if not caption.is_empty():
		var caption_label: Label = Label.new()
		caption_label.text = caption
		caption_label.add_theme_font_size_override("font_size", 12)
		caption_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		box.add_child(caption_label)

	var input: LineEdit = LineEdit.new()
	input.text = str(node.get("value", ""))
	input.placeholder_text = str(node.get("placeholder", ""))
	input.virtual_keyboard_enabled = false
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.text_submitted.connect(_on_input_submitted.bind(node))
	box.add_child(input)

	_register_input(node, input)
	return box


func _build_button(node: Dictionary, parent: Control) -> Control:
	var accent: Color = _accent_of(node)
	var button: Button = Button.new()
	button.text = str(node.get("label", node.get("title", "Button")))
	button.custom_minimum_size = Vector2(0.0, 34.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.theme = VisionOSThemeScript.make_button_theme(accent)
	button.pressed.connect(_on_button_pressed.bind(node))
	parent.add_child(button)
	_buttons.append(button)

	if node.has("id"):
		_register_input(node, button)
	return button


func _build_chip_group(node: Dictionary, parent: Control) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)

	var options: Array = []
	var options_v: Variant = node.get("options", [])
	if options_v is Array:
		options = options_v as Array
	var multi: bool = bool(node.get("multi", false))
	var selected: Array = []
	var selected_v: Variant = node.get("selected", [])
	if selected_v is Array:
		selected = selected_v as Array

	var chips: Array[Button] = []
	for option_v in options:
		var option_text: String = str(option_v)
		var chip: Button = Button.new()
		chip.text = option_text
		chip.toggle_mode = true
		chip.focus_mode = Control.FOCUS_ALL
		chip.button_pressed = selected.has(option_text)
		chip.custom_minimum_size = Vector2(0.0, 44.0)
		chip.add_theme_stylebox_override("normal", VisionOSThemeScript.make_glass_style(
			VisionOSThemeScript.SURFACE_CARD, 0.90, 15))
		chip.add_theme_stylebox_override("hover", VisionOSThemeScript.make_glass_style(
			VisionOSThemeScript.SURFACE_MENU, 0.94, 15))
		chip.add_theme_stylebox_override("pressed", VisionOSThemeScript.make_glass_style(
			VisionOSThemeScript.ACCENT, 0.22, 15))
		chip.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(VisionOSThemeScript.TEXT_PRIMARY, 15, 2, 3.0))
		chip.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
		chip.add_theme_color_override("font_hover_color", VisionOSThemeScript.TEXT_PRIMARY)
		chip.add_theme_color_override("font_pressed_color", VisionOSThemeScript.TEXT_PRIMARY)
		chip.add_theme_color_override("font_hover_pressed_color", VisionOSThemeScript.TEXT_PRIMARY)
		row.add_child(chip)
		chips.append(chip)
		_buttons.append(chip)
		chip.toggled.connect(_on_chip_toggled.bind(chip, chips, multi))

	var id: String = str(node.get("id", ""))
	if not id.is_empty():
		_register_custom(node, {"kind": "chips", "buttons": chips, "multi": multi})
	return row


func _build_segmented(node: Dictionary, parent: Control) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)

	var options: Array = []
	var options_v: Variant = node.get("options", [])
	if options_v is Array:
		options = options_v as Array
	var selected: String = str(node.get("selected", ""))
	if selected.is_empty() and not options.is_empty():
		selected = str(options[0])

	var segments: Array[Button] = []
	for option_v in options:
		var option_text: String = str(option_v)
		var segment: Button = Button.new()
		segment.text = option_text
		segment.toggle_mode = true
		segment.focus_mode = Control.FOCUS_NONE
		segment.button_pressed = option_text == selected
		segment.custom_minimum_size = Vector2(0.0, 30.0)
		row.add_child(segment)
		segments.append(segment)
		_buttons.append(segment)
		segment.toggled.connect(_on_segment_toggled.bind(segment, segments, node))

	var id: String = str(node.get("id", ""))
	if not id.is_empty():
		_register_custom(node, {"kind": "chips", "buttons": segments, "multi": false})
	return row


func _build_toggle(node: Dictionary, parent: Control) -> Control:
	var accent: Color = _accent_of(node)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var toggle: CheckButton = CheckButton.new()
	toggle.text = str(node.get("label", ""))
	toggle.button_pressed = bool(node.get("value", false))
	toggle.focus_mode = Control.FOCUS_NONE
	toggle.theme = VisionOSThemeScript.make_toggle_theme(accent)
	row.add_child(toggle)

	_register_input(node, toggle)
	return row


func _build_slider(node: Dictionary, parent: Control) -> Control:
	var accent: Color = _accent_of(node)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var caption: String = str(node.get("label", ""))
	if not caption.is_empty():
		var caption_label: Label = Label.new()
		caption_label.text = caption
		caption_label.add_theme_font_size_override("font_size", 12)
		caption_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		row.add_child(caption_label)

	var slider: HSlider = HSlider.new()
	slider.min_value = _to_float(node.get("min", 0.0))
	slider.max_value = _to_float(node.get("max", 100.0))
	slider.step = _to_float(node.get("step", 0.0))
	if slider.step <= 0.0:
		slider.step = 0.01
	slider.value = _to_float(node.get("value", slider.min_value))
	slider.custom_minimum_size = Vector2(140.0, 24.0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.focus_mode = Control.FOCUS_NONE
	slider.theme = VisionOSThemeScript.make_slider_theme(accent)
	row.add_child(slider)

	_register_input(node, slider)
	return row


func _build_stepper(node: Dictionary, parent: Control) -> Control:
	var accent: Color = _accent_of(node)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)

	var caption: String = str(node.get("label", ""))
	if not caption.is_empty():
		var caption_label: Label = Label.new()
		caption_label.text = caption
		caption_label.add_theme_font_size_override("font_size", 12)
		caption_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		row.add_child(caption_label)

	var minimum: float = _to_float(node.get("min", 0.0))
	var maximum: float = _to_float(node.get("max", 100.0))
	var step: float = _to_float(node.get("step", 1.0))
	if step <= 0.0:
		step = 1.0
	var state: Dictionary = {"value": _to_float(node.get("value", minimum))}

	var minus: Button = Button.new()
	minus.text = "-"
	minus.custom_minimum_size = Vector2(32.0, 30.0)
	minus.focus_mode = Control.FOCUS_NONE
	minus.theme = VisionOSThemeScript.make_button_theme(accent)
	row.add_child(minus)
	_buttons.append(minus)

	var value_label: Label = Label.new()
	value_label.text = _format_number(_to_float(state.get("value", 0.0)))
	value_label.custom_minimum_size = Vector2(56.0, 0.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.add_theme_font_size_override("font_size", 16)
	value_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	row.add_child(value_label)

	var plus: Button = Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(32.0, 30.0)
	plus.focus_mode = Control.FOCUS_NONE
	plus.theme = VisionOSThemeScript.make_button_theme(accent)
	row.add_child(plus)
	_buttons.append(plus)

	minus.pressed.connect(_on_stepper_pressed.bind(state, value_label, minimum, maximum, -step))
	plus.pressed.connect(_on_stepper_pressed.bind(state, value_label, minimum, maximum, step))

	var id: String = str(node.get("id", ""))
	if not id.is_empty():
		_register_custom(node, {"kind": "stepper", "value": _to_float(state.get("value", 0.0))})
	return row


func _build_countdown(node: Dictionary, parent: Control) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)

	var seconds: float = _to_float(node.get("seconds", 0.0))
	var display: Label = Label.new()
	display.text = _format_seconds(seconds)
	display.add_theme_font_size_override("font_size", 26)
	display.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	box.add_child(display)

	var caption: String = str(node.get("label", ""))
	if not caption.is_empty():
		var caption_label: Label = Label.new()
		caption_label.text = caption
		caption_label.add_theme_font_size_override("font_size", 12)
		caption_label.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
		box.add_child(caption_label)

	var timer: Timer = Timer.new()
	timer.wait_time = 1.0
	timer.one_shot = false
	box.add_child(timer)

	var state: Dictionary = {"remaining": seconds}
	timer.timeout.connect(_on_countdown_timeout.bind(timer, display, state, node))
	if seconds > 0.0:
		timer.start()
	return box


# --- Signal handlers --------------------------------------------------------

func _on_back_pressed() -> void:
	go_back()


func _on_button_pressed(node: Dictionary) -> void:
	_emit_action(node)


func _on_input_submitted(text: String, node: Dictionary) -> void:
	var action: Dictionary = _action_of(node)
	if action.is_empty():
		return
	var payload: Dictionary = action.duplicate(true)
	payload["value"] = text
	action_triggered.emit(_part_id, payload, collect_form_values())


func _on_chip_toggled(_pressed: bool, chip: Button, chips: Array[Button], multi: bool) -> void:
	if not multi:
		for other in chips:
			if other != chip:
				other.set_pressed_no_signal(false)
	SpatialAudioScript.play_click(get_tree())
	chip.modulate = Color(1.0, 1.0, 1.0, 1.0)


func _on_segment_toggled(
	pressed: bool,
	segment: Button,
	segments: Array[Button],
	node: Dictionary
) -> void:
	if not pressed:
		return
	for other in segments:
		if other != segment:
			other.set_pressed_no_signal(false)
	SpatialAudioScript.play_click(get_tree())
	var id: String = str(node.get("id", ""))
	if not id.is_empty() and _inputs.has(id):
		var entry: Dictionary = _inputs[id] as Dictionary
		entry["value"] = segment.text


func _on_stepper_pressed(
	state: Dictionary,
	value_label: Label,
	minimum: float,
	maximum: float,
	delta: float
) -> void:
	var next_value: float = _to_float(state.get("value", 0.0)) + delta
	next_value = clampf(next_value, minimum, maximum)
	state["value"] = next_value
	value_label.text = _format_number(next_value)
	SpatialAudioScript.play_click(get_tree())
	var id: String = str(state.get("id", ""))
	if not id.is_empty() and _inputs.has(id):
		var entry: Dictionary = _inputs[id] as Dictionary
		entry["value"] = next_value


func _on_countdown_timeout(
	timer: Timer,
	display: Label,
	state: Dictionary,
	node: Dictionary
) -> void:
	var remaining: float = _to_float(state.get("remaining", 0.0)) - 1.0
	state["remaining"] = remaining
	display.text = _format_seconds(maxf(0.0, remaining))
	if remaining <= 0.0:
		timer.stop()
		var action: Dictionary = _action_of(node)
		if not action.is_empty():
			action_triggered.emit(_part_id, action.duplicate(true), collect_form_values())


# --- Custom drawing ---------------------------------------------------------

func _on_bar_chart_draw(chart: Control, bars: Array) -> void:
	var size: Vector2 = chart.size
	if size.x <= 0.0 or size.y <= 0.0 or bars.is_empty():
		return
	var accent: Color = VisionOSThemeScript.ACCENT
	var gap: float = 6.0
	var bar_width: float = maxf(8.0, (size.x - gap * float(bars.size() - 1)) / float(bars.size()))
	var max_value: float = 0.0
	for bar_v in bars:
		var value: float = _to_float(_value_of(bar_v))
		max_value = maxf(max_value, value)
	if max_value <= 0.0:
		max_value = 1.0
	for index in range(bars.size()):
		var bar_v: Variant = bars[index]
		var value: float = _to_float(_value_of(bar_v))
		var ratio: float = clampf(value / max_value, 0.0, 1.0)
		var height: float = (size.y - 18.0) * ratio
		var x: float = float(index) * (bar_width + gap)
		var rect: Rect2 = Rect2(Vector2(x, size.y - 16.0 - height), Vector2(bar_width, height))
		chart.draw_rect(rect, accent, true)
		var caption: String = str(_label_of(bar_v))
		if not caption.is_empty():
			chart.draw_string(ThemeDB.fallback_font, Vector2(x, size.y - 4.0), caption,
			HORIZONTAL_ALIGNMENT_CENTER, bar_width, 10, VisionOSThemeScript.TEXT_SECONDARY)


func _on_radial_gauge_draw(gauge: Control, state: Dictionary) -> void:
	var center: Vector2 = gauge.size * 0.5
	var radius: float = minf(gauge.size.x, gauge.size.y) * 0.38
	if radius <= 1.0:
		return
	var minimum: float = _to_float(state.get("min", 0.0))
	var maximum: float = _to_float(state.get("max", 100.0))
	var value: float = _to_float(state.get("value", 0.0))
	var ratio: float = 0.0
	if maximum > minimum:
		ratio = clampf((value - minimum) / (maximum - minimum), 0.0, 1.0)
	var accent: Color = state.get("accent", VisionOSThemeScript.ACCENT)
	accent = accent.lerp(VisionOSThemeScript.ACCENT, 0.35)
	gauge.draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU, 48, Color(1, 1, 1, 0.12), 8.0, true)
	gauge.draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * ratio, 48, accent, 8.0, true)
	gauge.draw_string(ThemeDB.fallback_font, Vector2(0.0, center.y + 6.0),
		_format_number(value), HORIZONTAL_ALIGNMENT_CENTER, gauge.size.x, 20, accent)
	var caption: String = str(state.get("label", ""))
	if not caption.is_empty():
		gauge.draw_string(ThemeDB.fallback_font, Vector2(0.0, center.y + 24.0),
			caption, HORIZONTAL_ALIGNMENT_CENTER, gauge.size.x, 11, VisionOSThemeScript.TEXT_SECONDARY)


# --- Helpers ----------------------------------------------------------------

## Emits the action of a node together with the live form values.
func _emit_action(node: Dictionary) -> void:
	var action: Dictionary = _action_of(node)
	if action.is_empty():
		return
	var action_type: String = str(action.get("type", ""))
	if action_type == "edit":
		edit_requested.emit(_part_id, _current_spec.duplicate(true))
		return
	var payload: Dictionary = action.duplicate(true)
	var collect_from: Variant = action.get("collectFrom", [])
	if collect_from is Array and not (collect_from as Array).is_empty():
		var ids: Array = collect_from as Array
		var values: Dictionary = collect_form_values(ids)
		for key in values.keys():
			payload[str(key)] = values[key]
	action_triggered.emit(_part_id, payload, collect_form_values())


## Returns the action dictionary of a node, accepting both `action` and inline keys.
func _action_of(node: Dictionary) -> Dictionary:
	var action: Variant = node.get("action", null)
	if action is Dictionary:
		return action as Dictionary
	if node.has("onTap") or node.has("on_press") or node.has("type"):
		var built: Dictionary = {}
		for key in ["id", "label", "href", "url", "collectFrom", "intent"]:
			if node.has(key):
				built[key] = node[key]
		if node.has("onTap"):
			built["type"] = "callback"
		return built
	return {}


## Registers a plain control so its value can be collected.
func _register_input(node: Dictionary, control: Control) -> void:
	var id: String = str(node.get("id", ""))
	if id.is_empty():
		return
	_inputs[id] = control


## Registers a composed control whose value is computed by hand.
func _register_custom(node: Dictionary, entry: Dictionary) -> void:
	var id: String = str(node.get("id", ""))
	if id.is_empty():
		return
	entry["id"] = id
	_inputs[id] = entry


## Reads the current value of a plain control.
func _read_control_value(control: Control) -> Variant:
	if control is LineEdit:
		return (control as LineEdit).text
	if control is TextEdit:
		return (control as TextEdit).text
	if control is CheckButton:
		return (control as CheckButton).button_pressed
	if control is CheckBox:
		return (control as CheckBox).button_pressed
	if control is HSlider:
		return (control as HSlider).value
	if control is VSlider:
		return (control as VSlider).value
	if control is OptionButton:
		return (control as OptionButton).get_item_text((control as OptionButton).selected)
	if control is SpinBox:
		return (control as SpinBox).value
	if control is Button:
		return (control as Button).text
	return null


## Reads the current value of a composed control.
func _read_custom_value(entry: Dictionary) -> Variant:
	var kind: String = str(entry.get("kind", ""))
	if kind == "chips":
		var buttons: Array = entry.get("buttons", [])
		var multi: bool = bool(entry.get("multi", false))
		if multi:
			var selected: Array = []
			for button_v in buttons:
				if button_v is Button and (button_v as Button).button_pressed:
					selected.append((button_v as Button).text)
			return selected
		for button_v in buttons:
			if button_v is Button and (button_v as Button).button_pressed:
				return (button_v as Button).text
		return ""
	if kind == "stepper":
		return _to_float(entry.get("value", 0.0))
	return entry.get("value", null)


## Highlights a node label by giving its text a brighter colour.
func _apply_highlight(highlighted_label: String) -> void:
	for child in get_children():
		_highlight_node(child, highlighted_label)


func _highlight_node(node: Node, highlighted_label: String) -> void:
	if node is Label:
		var label: Label = node as Label
		if label.text == highlighted_label:
			label.add_theme_color_override("font_color", VisionOSThemeScript.ACCENT)
	for child in node.get_children():
		_highlight_node(child, highlighted_label)


## Builds a compact rounded stylebox without extra content margins.
func _make_pill_style(
	bg: Color,
	border: Color,
	border_width: int,
	radius: int
) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg
	style.set_border_width_all(border_width)
	style.border_color = border
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.0)
	style.set_anti_aliased(true)
	return style


## Resolves the accent colour of a node (restrained silver-blue by default).
func _accent_of(node: Dictionary) -> Color:
	var accent: Variant = node.get("accent", null)
	if accent is Color:
		return accent as Color
	if accent is String:
		return _color_from_string(str(accent))
	return VisionOSThemeScript.ACCENT


## Maps a colour name to a restrained visionOS palette colour.
func _color_from_string(name: String) -> Color:
	var key: String = name.to_lower()
	match key:
		"mint", "green":
			return VisionOSThemeScript.MINT
		"lavender", "purple":
			return VisionOSThemeScript.LAVENDER
		"accent", "blue":
			return VisionOSThemeScript.ACCENT
		"sky":
			return VisionOSThemeScript.SKY
		"red", "danger":
			return Color(0.96, 0.46, 0.52, 1.0)
		"orange", "warn":
			return Color(0.92, 0.78, 0.52, 1.0)
		"yellow":
			return Color(0.88, 0.82, 0.58, 1.0)
		"white":
			return VisionOSThemeScript.TEXT_PRIMARY
		"black":
			return Color(0.07, 0.08, 0.10, 1.0)
		_:
			return VisionOSThemeScript.ACCENT


## Loads a texture from a res:// or user:// path.
func _load_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if ResourceLoader.exists(path):
		var resource: Resource = load(path)
		if resource is Texture2D:
			return resource as Texture2D
	var image: Image = Image.new()
	if image.load(path) == OK:
		return ImageTexture.create_from_image(image)
	return null


## Returns the numeric value of a chart entry.
func _value_of(entry: Variant) -> Variant:
	if entry is Dictionary:
		return (entry as Dictionary).get("value", 0.0)
	return entry


## Returns the caption of a chart entry.
func _label_of(entry: Variant) -> String:
	if entry is Dictionary:
		return str((entry as Dictionary).get("label", ""))
	return ""


## Converts a value to float safely.
func _to_float(value: Variant) -> float:
	if value is float or value is int:
		return float(value)
	if value is String:
		return float(value.to_float())
	return 0.0


## Formats a number without a trailing decimal when it is whole.
func _format_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return String.num(value, 2)


## Formats seconds as `MM:SS`.
func _format_seconds(seconds: float) -> String:
	var total: int = int(ceilf(maxf(0.0, seconds)))
	var minutes: int = total / 60
	var rest: int = total % 60
	return "%02d:%02d" % [minutes, rest]

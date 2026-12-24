class_name ProjectInsightsPanel
extends Control
const UiStyle := preload("res://scripts/ui/project/project_ui_style.gd")
const ProjectDataScript := preload("res://scripts/projects/project_data.gd")
## Native DynUI surface bound to the active project selection:
## - timeline of the highlighted local (manifest item data)
## - live score bars for the selected barrio (from full-data)
## - clickable top-barrios comparator

signal barrio_selected(key: String)

const TIMELINE_ACCENTS := [
	Color(0.2902, 0.8706, 0.5020, 0.95),
	Color(1.0, 0.1882, 0.2824, 0.95),
	Color(1.0, 0.7020, 0.2784, 0.95),
]

const SCORE_METRICS := [
	{"id": "sn", "label": "Nuestra idea", "max": 100.0},
	{"id": "s_all", "label": "Noche / verano", "max": 20.0},
	{"id": "s_caja", "label": "Caja", "max": 20.0},
	{"id": "s_tren", "label": "Trenes", "max": 20.0},
	{"id": "s_4v", "label": "4 vientos", "max": 20.0},
]

var _data: Dictionary = {}
var _config: Dictionary = {}
var _selected_key: String = ""
var _built: bool = false

var _title_label: Label = null
var _chip_panel: PanelContainer = null
var _chip_label: Label = null
var _score_values: Dictionary = {}
var _score_bars: Dictionary = {}
var _cmp_box: VBoxContainer = null
var _rest_card: PanelContainer = null
var _rest_score_lbl: Label = null
var _rest_barrio_lbl: Label = null
var _rest_sub_lbl: Label = null
var _expanded_box: VBoxContainer = null
var _detail_expanded: bool = false


func configure(data: Dictionary, selected_key: String, config: Dictionary = {}) -> void:
	_data = data
	_config = config
	_selected_key = selected_key.strip_edges().to_lower()
	if _built:
		_sync_from_selection()


func _ready() -> void:
	if not _built:
		_build()


func _build() -> void:
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body: VBoxContainer = UiStyle.create_shell(self, 14.0, 7, 24)

	# Resting minimal view (1 KPI + barrio name only; +8s dwell or click expands).
	_rest_card = UiStyle.make_card(16.0, 14.0, 16)
	_rest_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_rest_card)
	var rest_col := VBoxContainer.new()
	rest_col.alignment = BoxContainer.ALIGNMENT_CENTER
	rest_col.add_theme_constant_override("separation", 6)
	_rest_card.add_child(rest_col)
	rest_col.add_child(UiStyle.make_label("DynUI · KPI", 11, UiStyle.COL_MUTED))
	_rest_score_lbl = UiStyle.make_label("—", 46, UiStyle.COL_TEAL)
	rest_col.add_child(_rest_score_lbl)
	_rest_barrio_lbl = UiStyle.make_label("—", 20, UiStyle.COL_TEXT)
	rest_col.add_child(_rest_barrio_lbl)
	_rest_sub_lbl = UiStyle.make_clip_label("", 12, UiStyle.COL_MUTED)
	rest_col.add_child(_rest_sub_lbl)
	var expand_btn: Button = UiStyle.make_pill_button("Ver señales", UiStyle.COL_TEAL, 11, 32.0, false, "primary")
	expand_btn.pressed.connect(func() -> void: set_detail_expanded(true))
	rest_col.add_child(expand_btn)

	# Expanded view (full timeline, 5 score bars, Top-6 comparator).
	_expanded_box = VBoxContainer.new()
	_expanded_box.add_theme_constant_override("separation", 7)
	_expanded_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_expanded_box)

	# Header.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	_expanded_box.add_child(header)
	_title_label = UiStyle.make_label(String(_config.get("title", "DynUI · Historial y señales")), 17, UiStyle.COL_TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_title_label)
	_chip_panel = PanelContainer.new()
	_chip_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_chip_panel)
	_chip_label = UiStyle.make_label("—", 12, UiStyle.COL_TEXT)
	_chip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_chip_panel.add_child(_chip_label)
	var collapse_btn: Button = UiStyle.make_pill_button("Contraer", UiStyle.COL_MUTED, 10, 26.0, false, "secondary")
	collapse_btn.pressed.connect(func() -> void: set_detail_expanded(false))
	header.add_child(collapse_btn)

	# Timeline card.
	var timeline_card: PanelContainer = UiStyle.make_card(10.0, 7.0, 12)
	_expanded_box.add_child(timeline_card)
	var timeline_box := VBoxContainer.new()
	timeline_box.add_theme_constant_override("separation", 5)
	timeline_card.add_child(timeline_box)
	var tl_header := HBoxContainer.new()
	tl_header.add_theme_constant_override("separation", 6)
	timeline_box.add_child(tl_header)
	var tl_title: Label = UiStyle.make_label("Historial del local · CdP 3756", 11, UiStyle.COL_MUTED)
	tl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl_header.add_child(tl_title)
	var timeline_v: Variant = _config.get("timeline", [])
	if timeline_v is Array:
		var idx: int = 0
		for item_v in (timeline_v as Array):
			if not (item_v is Dictionary):
				continue
			var item: Dictionary = item_v as Dictionary
			var accent: Color = TIMELINE_ACCENTS[idx % TIMELINE_ACCENTS.size()]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 7)
			timeline_box.add_child(row)
			var bar := ColorRect.new()
			bar.color = accent
			bar.custom_minimum_size = Vector2(3.0, 26.0)
			bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(bar)
			var texts := VBoxContainer.new()
			texts.add_theme_constant_override("separation", 0)
			texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(texts)
			var title_lbl: Label = UiStyle.make_clip_label(String(item.get("title", "")), 12, UiStyle.COL_TEXT)
			var detail_lbl: Label = UiStyle.make_clip_label(String(item.get("detail", "")), 10, UiStyle.COL_MUTED)
			detail_lbl.tooltip_text = String(item.get("detail", ""))
			texts.add_child(title_lbl)
			texts.add_child(detail_lbl)
			idx += 1

	# Score signals.
	var signals_box := VBoxContainer.new()
	signals_box.add_theme_constant_override("separation", 5)
	_expanded_box.add_child(signals_box)
	signals_box.add_child(UiStyle.make_label("Señales del barrio", 11, UiStyle.COL_MUTED))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	signals_box.add_child(grid)
	for metric_v in SCORE_METRICS:
		var metric: Dictionary = metric_v as Dictionary
		var mid: String = String(metric.get("id", ""))
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 2)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(cell)
		var top_row := HBoxContainer.new()
		top_row.add_theme_constant_override("separation", 4)
		cell.add_child(top_row)
		var name_lbl: Label = UiStyle.make_clip_label(String(metric.get("label", mid)), 11, UiStyle.COL_MUTED)
		top_row.add_child(name_lbl)
		var value_lbl: Label = UiStyle.make_label("—", 12, UiStyle.COL_TEXT)
		value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top_row.add_child(value_lbl)
		var bar: ProgressBar = UiStyle.make_bar(0.0, UiStyle.COL_TEAL, 5.0)
		cell.add_child(bar)
		_score_values[mid] = value_lbl
		_score_bars[mid] = bar

	# Top-barrios comparator.
	var cmp_box := VBoxContainer.new()
	cmp_box.add_theme_constant_override("separation", 4)
	_expanded_box.add_child(cmp_box)
	var cmp_header := HBoxContainer.new()
	cmp_header.add_theme_constant_override("separation", 4)
	cmp_box.add_child(cmp_header)
	var cmp_title: Label = UiStyle.make_label("Top barrios · comparar", 11, UiStyle.COL_MUTED)
	cmp_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cmp_header.add_child(cmp_title)
	cmp_header.add_child(UiStyle.make_label("score · locales", 10, UiStyle.COL_DIM))
	_cmp_box = VBoxContainer.new()
	_cmp_box.add_theme_constant_override("separation", 3)
	cmp_box.add_child(_cmp_box)

	_apply_detail_visibility()
	_sync_from_selection()


func set_detail_expanded(expanded: bool) -> void:
	_detail_expanded = expanded
	_apply_detail_visibility()


func is_detail_expanded() -> bool:
	return _detail_expanded


func _apply_detail_visibility() -> void:
	if _rest_card != null:
		_rest_card.visible = not _detail_expanded
	if _expanded_box != null:
		_expanded_box.visible = _detail_expanded


func _sync_from_selection() -> void:
	if not _built:
		return
	var b: Dictionary = ProjectDataScript.find_barrio(_data, _selected_key)
	if b.is_empty():
		return
	var sn: int = int(b.get("sn", 0))
	var fill: Color = ProjectDataScript.score_color(float(sn))
	if _rest_score_lbl != null:
		_rest_score_lbl.text = "%d/100" % sn
		_rest_score_lbl.add_theme_color_override("font_color", fill)
	if _rest_barrio_lbl != null:
		_rest_barrio_lbl.text = String(b.get("n", _selected_key))
	if _rest_sub_lbl != null:
		_rest_sub_lbl.text = "%d locales · %s" % [int(b.get("cnt", 0)), String(b.get("alq", "—"))]
	if _chip_label != null:
		_chip_label.text = "%s · %d/100" % [String(b.get("n", _selected_key)), sn]
	if _chip_panel != null:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(fill.r, fill.g, fill.b, 0.30)
		style.border_color = Color(fill.r, fill.g, fill.b, 0.76)
		style.set_border_width_all(1)
		style.set_corner_radius_all(11)
		style.content_margin_left = 8.0
		style.content_margin_right = 8.0
		style.content_margin_top = 3.0
		style.content_margin_bottom = 3.0
		_chip_panel.add_theme_stylebox_override("panel", style)
	for metric_v in SCORE_METRICS:
		var metric: Dictionary = metric_v as Dictionary
		var mid: String = String(metric.get("id", ""))
		var max_v: float = maxf(float(metric.get("max", 20.0)), 1.0)
		var raw_val: float = float(b.get(mid, 0.0))
		var ratio: float = clampf(raw_val / max_v, 0.0, 1.0)
		if _score_values.has(mid):
			var value_lbl: Label = _score_values[mid] as Label
			if mid == "sn":
				value_lbl.text = "%d/100" % int(round(raw_val))
			else:
				value_lbl.text = "%d/20" % int(round(raw_val))
		if _score_bars.has(mid):
			var bar: ProgressBar = _score_bars[mid] as ProgressBar
			bar.value = ratio * 100.0
			var bar_color: Color = fill if mid == "sn" else ProjectDataScript.score_color(raw_val * 5.0)
			_style_bar_fill(bar, bar_color)
	_rebuild_comparator()


func _style_bar_fill(bar: ProgressBar, color: Color) -> void:
	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = color
	fill_style.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fill_style)


func _rebuild_comparator() -> void:
	if _cmp_box == null:
		return
	for child in _cmp_box.get_children():
		_cmp_box.remove_child(child)
		child.queue_free()
	var ranked: Array = ProjectDataScript.sort_barrios_by_score(_data)
	var chosen: Array[Dictionary] = []
	for b_v in ranked:
		if chosen.size() >= 6:
			break
		if b_v is Dictionary:
			chosen.append(b_v as Dictionary)
	var in_list: bool = false
	for row in chosen:
		if String(row.get("k", "")) == _selected_key:
			in_list = true
			break
	if not in_list and not chosen.is_empty():
		var selected_barrio: Dictionary = ProjectDataScript.find_barrio(_data, _selected_key)
		if not selected_barrio.is_empty():
			chosen[chosen.size() - 1] = selected_barrio
			chosen.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
				return int(a.get("sn", 0)) >= int(c.get("sn", 0))
			)
	for b_v in chosen:
		var b: Dictionary = b_v as Dictionary
		var key: String = String(b.get("k", ""))
		var is_sel: bool = key == _selected_key
		var btn: Button = UiStyle.make_pill_button("", UiStyle.COL_TEAL, 12, 26.0, false)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = "%s%s   ·   %d/100 · %d loc." % [
			"▸ " if is_sel else "   ",
			String(b.get("n", key)),
			int(b.get("sn", 0)),
			int(b.get("cnt", 0)),
		]
		UiStyle.apply_button_styles(btn, UiStyle.COL_TEAL, is_sel, 12)
		btn.pressed.connect(_on_comparator_pressed.bind(key))
		_cmp_box.add_child(btn)


func _on_comparator_pressed(key: String) -> void:
	var next: String = key.strip_edges().to_lower()
	if next.is_empty() or next == _selected_key:
		return
	_selected_key = next
	_sync_from_selection()
	barrio_selected.emit(next)


func set_selected_barrio(key: String) -> void:
	var next: String = key.strip_edges().to_lower()
	if next == _selected_key:
		if _built:
			_sync_from_selection()
		return
	_selected_key = next
	if _built:
		_sync_from_selection()


func get_selected_barrio() -> String:
	return _selected_key

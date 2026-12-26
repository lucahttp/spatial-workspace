class_name ProjectDocPanel
extends Control
const UiStyle := preload("res://scripts/ui/project/project_ui_style.gd")
## Native document/checklist surface for the habilitación summary. It shows
## structured checks (no fake PDF pages); a real PDF item can be added later.

var _config: Dictionary = {}
var _built: bool = false


func configure(config: Dictionary) -> void:
	_config = config
	if _built:
		_rebuild()


func _ready() -> void:
	if not _built:
		_build()


func _tone_color(tone: String) -> Color:
	match tone.strip_edges().to_lower():
		"ok", "done":
			return UiStyle.COL_TEAL
		"warn", "warning":
			return UiStyle.COL_AMBER
		"bad", "error":
			return UiStyle.COL_RED
		"info":
			return UiStyle.COL_BLUE
	return UiStyle.COL_MUTED


func _build() -> void:
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rebuild()


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var body: VBoxContainer = UiStyle.create_shell(self, 12.0, 6, 22)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	body.add_child(header)
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 0)
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_col)
	title_col.add_child(UiStyle.make_clip_label(String(_config.get("title", "Habilitación y planos")), 15, UiStyle.COL_TEXT))
	var kicker: String = String(_config.get("kicker", ""))
	if not kicker.is_empty():
		title_col.add_child(UiStyle.make_clip_label(kicker, 9, UiStyle.COL_MUTED))
	var stamp: String = String(_config.get("stamp", ""))
	if not stamp.is_empty():
		var tone: Color = _tone_color(String(_config.get("stamp_tone", "warn")))
		var stamp_panel := PanelContainer.new()
		var stamp_style := StyleBoxFlat.new()
		stamp_style.bg_color = Color(tone.r, tone.g, tone.b, 0.16)
		stamp_style.border_color = Color(tone.r, tone.g, tone.b, 0.64)
		stamp_style.set_border_width_all(1)
		stamp_style.set_corner_radius_all(7)
		stamp_style.content_margin_left = 6.0
		stamp_style.content_margin_right = 6.0
		stamp_style.content_margin_top = 2.0
		stamp_style.content_margin_bottom = 2.0
		stamp_panel.add_theme_stylebox_override("panel", stamp_style)
		stamp_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		stamp_panel.add_child(UiStyle.make_label(stamp, 9, Color(tone.r, tone.g, tone.b, 1.0)))
		header.add_child(stamp_panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(list)
	var items_v: Variant = _config.get("checklist", [])
	if items_v is Array:
		for item_v in (items_v as Array):
			if not (item_v is Dictionary):
				continue
			var item: Dictionary = item_v as Dictionary
			var color: Color = _tone_color(String(item.get("state", "info")))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 7)
			list.add_child(row)
			var dot := ColorRect.new()
			dot.color = color
			dot.custom_minimum_size = Vector2(3.0, 18.0)
			dot.size_flags_vertical = Control.SIZE_EXPAND_FILL
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(dot)
			var texts := VBoxContainer.new()
			texts.add_theme_constant_override("separation", 0)
			texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(texts)
			var item_title: Label = UiStyle.make_clip_label(String(item.get("title", "")), 11, UiStyle.COL_TEXT)
			var item_detail: Label = UiStyle.make_clip_label(String(item.get("detail", "")), 9, UiStyle.COL_MUTED)
			item_detail.tooltip_text = String(item.get("detail", ""))
			texts.add_child(item_title)
			texts.add_child(item_detail)

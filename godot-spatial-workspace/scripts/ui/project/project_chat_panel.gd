class_name ProjectChatPanel
extends Control
const UiStyle := preload("res://scripts/ui/project/project_ui_style.gd")
## Native consultation log for the highlighted local. Messages come from the
## project manifest; new messages typed by the user are appended and persisted
## back into the manifest by the workspace (no synthetic replies).

signal message_added(role: String, text: String)

var _config: Dictionary = {}
var _messages: Array[Dictionary] = []
var _built: bool = false

var _scroll: ScrollContainer = null
var _messages_box: VBoxContainer = null
var _input_edit: LineEdit = null
var _send_btn: Button = null
var _count_label: Label = null


func configure(config: Dictionary) -> void:
	_config = config
	_messages.clear()
	var msgs_v: Variant = config.get("messages", [])
	if msgs_v is Array:
		for m_v in (msgs_v as Array):
			if m_v is Dictionary:
				_messages.append((m_v as Dictionary).duplicate(true))
	if _built:
		_rebuild_messages()


func _ready() -> void:
	if not _built:
		_build()


func _build() -> void:
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body: VBoxContainer = UiStyle.create_shell(self, 12.0, 6, 22)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	body.add_child(header)
	var title_lbl: Label = UiStyle.make_label(String(_config.get("title", "Consulta inmobiliaria")), 15, UiStyle.COL_TEXT)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title_lbl)
	_count_label = UiStyle.make_label("", 10, UiStyle.COL_DIM)
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_count_label)
	var badge_text: String = String(_config.get("badge", ""))
	if not badge_text.is_empty():
		var badge_panel := PanelContainer.new()
		var badge_style := StyleBoxFlat.new()
		badge_style.bg_color = Color(UiStyle.COL_BLUE.r, UiStyle.COL_BLUE.g, UiStyle.COL_BLUE.b, 0.18)
		badge_style.border_color = Color(UiStyle.COL_BLUE.r, UiStyle.COL_BLUE.g, UiStyle.COL_BLUE.b, 0.36)
		badge_style.set_border_width_all(1)
		badge_style.set_corner_radius_all(9)
		badge_style.content_margin_left = 6.0
		badge_style.content_margin_right = 6.0
		badge_style.content_margin_top = 1.0
		badge_style.content_margin_bottom = 1.0
		badge_panel.add_theme_stylebox_override("panel", badge_style)
		badge_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge_panel.add_child(UiStyle.make_label(badge_text, UiStyle.TEXT_MIN_PX, UiStyle.COL_TEXT))
		header.add_child(badge_panel)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	body.add_child(_scroll)
	_messages_box = VBoxContainer.new()
	_messages_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_messages_box.add_theme_constant_override("separation", 4)
	_scroll.add_child(_messages_box)

	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 5)
	body.add_child(input_row)
	_input_edit = LineEdit.new()
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.custom_minimum_size = Vector2(0.0, UiStyle.COMPACT_TARGET_HEIGHT)
	_input_edit.placeholder_text = String(_config.get("placeholder", "Escribí una consulta…"))
	_input_edit.max_length = 280
	_input_edit.add_theme_font_size_override("font_size", UiStyle.TEXT_MIN_PX)
	_input_edit.add_theme_color_override("font_color", UiStyle.COL_TEXT)
	_input_edit.add_theme_color_override("font_placeholder_color", UiStyle.COL_MUTED)
	_input_edit.add_theme_stylebox_override("normal", UiStyle.card_style(Color(0.0902, 0.0745, 0.1137, 0.90), 12, 10.0, 8.0))
	_input_edit.add_theme_stylebox_override("focus", UiStyle.card_style(Color(0.0902, 0.0745, 0.1137, 0.96), 12, 10.0, 8.0, Color(UiStyle.COL_BLUE.r, UiStyle.COL_BLUE.g, UiStyle.COL_BLUE.b, 0.7)))
	_input_edit.text_submitted.connect(func(_t: String) -> void: _send_current())
	input_row.add_child(_input_edit)
	_send_btn = UiStyle.make_pill_button("Enviar", UiStyle.COL_BLUE, UiStyle.TEXT_MIN_PX, UiStyle.COMPACT_TARGET_HEIGHT, false, "primary")
	_send_btn.custom_minimum_size.x = 76.0
	_send_btn.pressed.connect(_send_current)
	input_row.add_child(_send_btn)

	_rebuild_messages()


func _rebuild_messages() -> void:
	if _messages_box == null:
		return
	for child in _messages_box.get_children():
		_messages_box.remove_child(child)
		child.queue_free()
	for m in _messages:
		_add_message_card(m)
	if _count_label != null:
		_count_label.text = "%d" % _messages.size()
	_scroll_to_bottom_deferred()


func _add_message_card(msg: Dictionary) -> void:
	if _messages_box == null:
		return
	var role: String = String(msg.get("role", "me")).strip_edges().to_lower()
	var text: String = String(msg.get("text", ""))
	var is_me: bool = role == "me"
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	if is_me:
		style.bg_color = Color(0.1490, 0.1333, 0.1647, 0.86)
		style.border_color = Color(UiStyle.COL_BLUE.r, UiStyle.COL_BLUE.g, UiStyle.COL_BLUE.b, 0.42)
	else:
		style.bg_color = Color(0.0902, 0.0745, 0.1137, 0.78)
		style.border_color = UiStyle.COL_BORDER_SOFT
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 5.0
	card.add_theme_stylebox_override("panel", style)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_messages_box.add_child(card)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 1)
	card.add_child(inner)
	var role_text: String = "Vos" if is_me else "Inmobiliaria"
	inner.add_child(UiStyle.make_label(role_text, 12, UiStyle.COL_TEXT if is_me else UiStyle.COL_MUTED))
	var text_lbl: Label = UiStyle.make_label(text, UiStyle.TEXT_MIN_PX, UiStyle.COL_TEXT, true)
	inner.add_child(text_lbl)


func _scroll_to_bottom_deferred() -> void:
	if not is_inside_tree():
		return
	call_deferred("_scroll_to_bottom")


func _scroll_to_bottom() -> void:
	if _scroll == null or not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	await tree.process_frame
	if not is_inside_tree() or _scroll == null or not is_instance_valid(_scroll):
		return
	if _scroll.is_inside_tree():
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func _send_current() -> void:
	if _input_edit == null:
		return
	var text: String = _input_edit.text.strip_edges()
	if text.is_empty():
		return
	_input_edit.text = ""
	send_message("me", text)


func send_message(role: String, text: String) -> bool:
	var clean: String = text.strip_edges()
	if clean.is_empty():
		return false
	var msg: Dictionary = {"role": role.strip_edges().to_lower(), "text": clean}
	_messages.append(msg)
	if _built:
		_add_message_card(msg)
		if _count_label != null:
			_count_label.text = "%d" % _messages.size()
		_scroll_to_bottom_deferred()
	message_added.emit(msg["role"], clean)
	return true


func get_messages() -> Array[Dictionary]:
	return _messages.duplicate(true)


func get_message_count() -> int:
	return _messages.size()

class_name ProjectListingPanel
extends Control
const UiStyle := preload("res://scripts/ui/project/project_ui_style.gd")
## Native listing card for the highlighted local (photo, price, facts, tags).
## Photos are loaded from the project assets through the workspace-provided
## texture loader callable; clicking the photo cycles through them.

signal url_requested(url: String, title: String)

var _config: Dictionary = {}
var _texture_loader: Callable = Callable()
var _built: bool = false
var _photos: Array[String] = []
var _photo_index: int = 0
var _photo_texture_rect: TextureRect = null
var _photo_placeholder: Label = null
var _photo_counter: Label = null
var _loaded_photo_count: int = 0


func configure(config: Dictionary, texture_loader: Callable = Callable()) -> void:
	_config = config
	_texture_loader = texture_loader
	_photos.clear()
	var photos_v: Variant = config.get("photos", [])
	if photos_v is Array:
		for p in (photos_v as Array):
			_photos.append(String(p))
	if _built:
		_load_photos()
		_update_photo()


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
	var kicker: Label = UiStyle.make_clip_label(String(_config.get("kicker", "")), 10, UiStyle.COL_MUTED)
	kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(kicker)
	_photo_counter = UiStyle.make_label("", 10, UiStyle.COL_DIM)
	_photo_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_photo_counter)

	# Photo frame.
	var frame := PanelContainer.new()
	frame.name = "PhotoFrame"
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.custom_minimum_size = Vector2(0.0, 122.0)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = UiStyle.COL_CARD
	frame_style.border_color = UiStyle.COL_BORDER_SOFT
	frame_style.set_border_width_all(1)
	frame_style.set_corner_radius_all(12)
	frame_style.content_margin_left = 0.0
	frame_style.content_margin_right = 0.0
	frame_style.content_margin_top = 0.0
	frame_style.content_margin_bottom = 0.0
	frame.add_theme_stylebox_override("panel", frame_style)
	body.add_child(frame)
	if _photos.size() > 0:
		frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	frame.gui_input.connect(_on_photo_gui_input)

	_photo_texture_rect = TextureRect.new()
	_photo_texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_photo_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_photo_texture_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_photo_texture_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(_photo_texture_rect)

	_photo_placeholder = UiStyle.make_label("Foto del local", 12, UiStyle.COL_DIM)
	_photo_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_photo_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_photo_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_child(_photo_placeholder)

	var title_lbl: Label = UiStyle.make_label(String(_config.get("title", "")), 14, UiStyle.COL_TEXT, true)
	body.add_child(title_lbl)

	var price_row := HBoxContainer.new()
	price_row.add_theme_constant_override("separation", 5)
	body.add_child(price_row)
	var price_lbl: Label = UiStyle.make_label(String(_config.get("price", "")), 23, UiStyle.COL_GREEN)
	price_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	price_row.add_child(price_lbl)
	var unit_lbl: Label = UiStyle.make_label(String(_config.get("price_unit", "/mes")), 11, UiStyle.COL_MUTED)
	unit_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	price_row.add_child(unit_lbl)

	var meta_lbl: Label = UiStyle.make_clip_label(String(_config.get("meta", "")), 11, UiStyle.COL_TEXT)
	body.add_child(meta_lbl)
	var desc_lbl: Label = UiStyle.make_clip_label(String(_config.get("description", "")), 10, UiStyle.COL_MUTED)
	body.add_child(desc_lbl)

	var tags_flow := HFlowContainer.new()
	tags_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tags_flow.add_theme_constant_override("h_separation", 5)
	tags_flow.add_theme_constant_override("v_separation", 3)
	body.add_child(tags_flow)
	var tags_v: Variant = _config.get("tags", [])
	if tags_v is Array:
		for tag_v in (tags_v as Array):
			var tag_text: String = String(tag_v)
			if tag_text.is_empty():
				continue
			var pill := PanelContainer.new()
			var pill_style := StyleBoxFlat.new()
			pill_style.bg_color = Color(0.9490, 0.9412, 0.9608, 0.10)
			pill_style.border_color = Color(0.9490, 0.9412, 0.9608, 0.14)
			pill_style.set_border_width_all(1)
			pill_style.set_corner_radius_all(8)
			pill_style.content_margin_left = 6.0
			pill_style.content_margin_right = 6.0
			pill_style.content_margin_top = 1.0
			pill_style.content_margin_bottom = 1.0
			pill.add_theme_stylebox_override("panel", pill_style)
			pill.add_child(UiStyle.make_label(tag_text, 10, UiStyle.COL_TEXT))
			tags_flow.add_child(pill)

	var footer_row := HBoxContainer.new()
	footer_row.add_theme_constant_override("separation", 6)
	body.add_child(footer_row)
	var source_lbl: Label = UiStyle.make_clip_label(String(_config.get("source_note", "")), 9, UiStyle.COL_DIM)
	source_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_row.add_child(source_lbl)
	var url: String = String(_config.get("url", "")).strip_edges()
	if not url.is_empty():
		var open_btn: Button = UiStyle.make_pill_button("Abrir web", UiStyle.COL_BLUE, 10, 24.0, false, "primary")
		open_btn.pressed.connect(func() -> void: url_requested.emit(url, String(_config.get("title", url))))
		footer_row.add_child(open_btn)

	_load_photos()
	_update_photo()


func _load_photos() -> void:
	_loaded_photo_count = 0
	if not _texture_loader.is_valid():
		return
	for p in _photos:
		var tex_v: Variant = _texture_loader.call(p)
		if tex_v is Texture2D:
			_loaded_photo_count += 1
	if _photo_index >= _photos.size():
		_photo_index = 0


func _update_photo() -> void:
	if _photo_texture_rect == null:
		return
	var tex: Texture2D = null
	if _loaded_photo_count > 0 and _texture_loader.is_valid() and _photo_index < _photos.size():
		var tex_v: Variant = _texture_loader.call(_photos[_photo_index])
		if tex_v is Texture2D:
			tex = tex_v as Texture2D
	if tex != null:
		_photo_texture_rect.texture = tex
		_photo_texture_rect.visible = true
		if _photo_placeholder != null:
			_photo_placeholder.visible = false
	else:
		_photo_texture_rect.visible = false
		if _photo_placeholder != null:
			_photo_placeholder.visible = true
	if _photo_counter != null:
		if _photos.size() > 1:
			_photo_counter.text = "Foto %d/%d · click" % [_photo_index + 1, _photos.size()]
		else:
			_photo_counter.text = ""


func _on_photo_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _photos.size() > 1:
			_photo_index = (_photo_index + 1) % _photos.size()
			_update_photo()
			accept_event()


func cycle_photo() -> void:
	if _photos.size() <= 1:
		return
	_photo_index = (_photo_index + 1) % _photos.size()
	_update_photo()


func get_photo_index() -> int:
	return _photo_index


func get_loaded_photo_count() -> int:
	return _loaded_photo_count

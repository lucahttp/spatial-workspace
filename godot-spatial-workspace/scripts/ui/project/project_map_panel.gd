class_name ProjectMapPanel
extends Control
const UiStyle := preload("res://scripts/ui/project/project_ui_style.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const ProjectDataScript := preload("res://scripts/projects/project_data.gd")
const PinService := preload("res://scripts/projects/project_pin_service.gd")
## Native map surface: header, coloring mode pills, the circular 48-barrio map,
## a dynamic legend and the selected barrio KPI footer.

signal barrio_selected(key: String)
signal local_selected(local_id: String)
signal custom_pin_selected(pin_id: String)

const NativeMapScript := preload("res://scripts/ui/project/project_maplibre_map.gd")
const MODES := [
	{"id": "nuestra", "label": "Nuestra idea"},
	{"id": "alt", "label": "Mejor alt."},
	{"id": "alq", "label": "Alquiler"},
	{"id": "dens", "label": "Densidad"},
]

const MapControlScript := preload("res://scripts/ui/project/caba_barrios_map.gd")

var _data: Dictionary = {}
var _config: Dictionary = {}
var _selected_key: String = ""
var _mode: String = "nuestra"
var _built: bool = false
var _use_native: bool = false
var _custom_pins: Array[Dictionary] = []

var _map: Control = null
var _nav_box: HBoxContainer = null
var _title_label: Label = null
var _score_panel: PanelContainer = null
var _score_chip: Label = null
var _legend_flow: HFlowContainer = null
var _info_line: Label = null
var _polos_line: Label = null
var _mode_buttons: Dictionary = {}
var _dwell_pill: PanelContainer = null
var _dwell_pill_label: Label = null
var _detail_expanded: bool = false


func configure(data: Dictionary, selected_key: String, config: Dictionary = {}) -> void:
	_data = data
	_config = config
	_use_native = bool(config.get("use_native_maplibre", false))
	_selected_key = selected_key.strip_edges().to_lower()
	_mode = String(config.get("default_mode", "nuestra")).strip_edges().to_lower()
	if _mode.is_empty():
		_mode = "nuestra"
	if _built:
		_apply_mode_state()
		_rebuild_legend()
		_sync_from_selection()


func _ready() -> void:
	if not _built:
		_build()


func _build() -> void:
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shape_str: String = String(_config.get("shape", "window")).strip_edges().to_lower()
	var is_pure_circle: bool = shape_str == "circle"
	if is_pure_circle:
		# Pure circular MapLibre portal: zero frame, zero header, zero buttons, zero footer.
		if _use_native and ClassDB.class_exists("MapLibreMap"):
			_map = NativeMapScript.new() as Control
			_map.name = "ProjectMapLibreView"
			_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
			add_child(_map)
			_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var native_cfg_pure_v: Variant = _config.get("native_config", {})
			var native_cfg_pure: Dictionary = native_cfg_pure_v as Dictionary if native_cfg_pure_v is Dictionary else {}
			_map.call("configure", native_cfg_pure, _selected_key, _mode)
			_map.connect("barrio_clicked", _on_map_barrio_clicked)
			if _map.has_signal("local_clicked"):
				_map.connect("local_clicked", _on_map_local_clicked)
		else:
			_use_native = false
			_map = MapControlScript.new() as Control
			_map.name = "CabaBarriosMap"
			_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
			add_child(_map)
			_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			if _map.has_method("configure"):
				_map.call("configure", _data, _mode)
			if _map.has_signal("barrio_clicked"):
				_map.connect("barrio_clicked", _on_map_barrio_clicked)
		_build_dwell_pill()
		_finish_map_setup()
		_sync_from_selection()
		return
	var is_oval: bool = shape_str == "oval"
	var body: VBoxContainer = UiStyle.create_shell(self, 44.0 if is_oval else 14.0, 6 if is_oval else 8, 220 if is_oval else 24)
	if is_oval:
		var m_node := body.get_parent() as MarginContainer
		if m_node != null:
			m_node.add_theme_constant_override("margin_left", 108)
			m_node.add_theme_constant_override("margin_right", 108)
			m_node.add_theme_constant_override("margin_top", 66)
			m_node.add_theme_constant_override("margin_bottom", 62)
		var b_node := get_node_or_null("Backdrop") as Panel
		if b_node != null:
			b_node.visible = false

	# Header row: title + selected barrio score chip.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	body.add_child(header)
	_title_label = UiStyle.make_label(String(_config.get("title", "Mapa CABA · 48 barrios")), 17, UiStyle.COL_TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_title_label)
	if _use_native:
		_nav_box = HBoxContainer.new()
		_nav_box.add_theme_constant_override("separation", 4)
		_nav_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(_nav_box)
		for def in [
			{"t": "−", "m": "zoom_by", "a": -0.7},
			{"t": "+", "m": "zoom_by", "a": 0.7},
			{"t": "2D/3D", "m": "toggle_tilt", "a": null},
			{"t": "Rot", "m": "rotate_by", "a": 30.0},
			{"t": "Cen", "m": "recenter", "a": null},
		]:
			var nb: Button = UiStyle.make_pill_button(String(def["t"]), UiStyle.COL_BLUE, UiStyle.TEXT_MIN_PX, UiStyle.COMPACT_TARGET_HEIGHT, false, "secondary")
			nb.custom_minimum_size.x = 58.0 if String(def["t"]) in ["2D/3D", "Rot", "Cen"] else 48.0
			nb.pressed.connect(_on_map_nav_pressed.bind(String(def["m"]), def["a"]))
			_nav_box.add_child(nb)
	_score_panel = PanelContainer.new()
	_score_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_score_panel)
	_score_chip = UiStyle.make_label("—", 12, UiStyle.COL_TEXT)
	_score_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_score_panel.add_child(_score_chip)

	# Mode pills.
	var pills := HBoxContainer.new()
	pills.add_theme_constant_override("separation", 6)
	body.add_child(pills)
	var group := ButtonGroup.new()
	group.allow_unpress = false
	for mode_v in MODES:
		var mode_def: Dictionary = mode_v as Dictionary
		var mid: String = String(mode_def.get("id", "nuestra"))
		var btn: Button = UiStyle.make_pill_button(
			String(mode_def.get("label", mid)),
			UiStyle.COL_BLUE,
			12,
			34.0,
			true
		)
		btn.button_group = group
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_mode_pressed.bind(mid))
		pills.add_child(btn)
		_mode_buttons[mid] = btn

	# Navigable map: native MapLibreMap (maplibre-native-godot) on desktop when
	# the GDExtension is available; the static circular Control is only the
	# headless/fallback renderer.
	if _use_native and ClassDB.class_exists("MapLibreMap"):
		_map = NativeMapScript.new() as Control
		_map.name = "ProjectMapLibreView"
		_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_map.custom_minimum_size = Vector2(280.0, 220.0) if is_oval else Vector2(320.0, 300.0)
		body.add_child(_map)
		var native_cfg_v: Variant = _config.get("native_config", {})
		var native_cfg: Dictionary = native_cfg_v as Dictionary if native_cfg_v is Dictionary else {}
		_map.call("configure", native_cfg, _selected_key, _mode)
		_map.connect("barrio_clicked", _on_map_barrio_clicked)
		if _map.has_signal("local_clicked"):
			_map.connect("local_clicked", _on_map_local_clicked)
	else:
		_use_native = false
		if _nav_box != null:
			_nav_box.visible = false
		_map = MapControlScript.new() as Control
		_map.name = "CabaBarriosMap"
		_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_map.custom_minimum_size = Vector2(280.0, 220.0) if is_oval else Vector2(320.0, 300.0)
		body.add_child(_map)
		if _map.has_method("configure"):
			_map.call("configure", _data, _mode)
		if _map.has_signal("barrio_clicked"):
			_map.connect("barrio_clicked", _on_map_barrio_clicked)

	# Dynamic legend.
	_legend_flow = HFlowContainer.new()
	_legend_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_legend_flow.add_theme_constant_override("h_separation", 9)
	_legend_flow.add_theme_constant_override("v_separation", 2)
	_legend_flow.visible = not is_oval
	body.add_child(_legend_flow)

	# Selected barrio footer.
	var info_card: PanelContainer = UiStyle.make_card(10.0, 6.0, 10)
	body.add_child(info_card)
	var info_box := VBoxContainer.new()
	info_box.add_theme_constant_override("separation", 2)
	info_card.add_child(info_box)
	_info_line = UiStyle.make_clip_label("", 12, UiStyle.COL_TEXT)
	_polos_line = UiStyle.make_clip_label("", 10, UiStyle.COL_MUTED)
	info_box.add_child(_info_line)
	info_box.add_child(_polos_line)

	_apply_mode_state()
	_rebuild_legend()
	_build_dwell_pill()
	_finish_map_setup()
	_sync_from_selection()


func _finish_map_setup() -> void:
	if _map == null:
		return
	if _map.has_signal("custom_pin_clicked"):
		_map.connect("custom_pin_clicked", _on_map_custom_pin_clicked)
	# Re-apply pins added before the inner control existed.
	for pin in _custom_pins:
		if _map.has_method("add_custom_pin"):
			_map.call("add_custom_pin", pin)


func _build_dwell_pill() -> void:
	if _dwell_pill != null:
		return
	var pill := PanelContainer.new()
	pill.name = "MapDwellPill"
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.z_index = 25
	pill.anchor_left = 0.5
	pill.anchor_right = 0.5
	pill.anchor_top = 1.0
	pill.anchor_bottom = 1.0
	pill.offset_left = -210.0
	pill.offset_right = 210.0
	pill.offset_top = -92.0
	pill.offset_bottom = -42.0
	pill.modulate.a = 1.0 if _detail_expanded else 0.0
	var st := StyleBoxFlat.new()
	st.bg_color = UiStyle.COL_CARD_STRONG
	st.border_color = UiStyle.COL_BORDER
	st.set_border_width_all(1)
	st.set_corner_radius_all(18)
	st.content_margin_left = 14.0
	st.content_margin_right = 14.0
	st.content_margin_top = 6.0
	st.content_margin_bottom = 6.0
	pill.add_theme_stylebox_override("panel", st)
	_dwell_pill_label = UiStyle.make_clip_label("", 12, UiStyle.COL_TEXT)
	_dwell_pill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dwell_pill_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill.add_child(_dwell_pill_label)
	add_child(pill)
	_dwell_pill = pill


func set_detail_expanded(expanded: bool) -> void:
	_detail_expanded = expanded
	if _dwell_pill == null:
		return
	var dur: float = VisionOSMotionScript.anim_sec(0.14)
	if is_inside_tree() and dur > 0.0:
		var tw := create_tween()
		tw.tween_property(_dwell_pill, "modulate:a", 1.0 if expanded else 0.0, dur)
	else:
		_dwell_pill.modulate.a = 1.0 if expanded else 0.0


func is_detail_expanded() -> bool:
	return _detail_expanded


func _on_map_nav_pressed(method: String, arg: Variant) -> void:
	if _map == null or not _map.has_method(method):
		return
	if arg == null:
		_map.call(method)
	else:
		_map.call(method, float(arg))


func _on_mode_pressed(mode_id: String) -> void:
	if mode_id == _mode:
		_apply_mode_state()
		return
	_mode = mode_id
	if _map != null and _map.has_method("set_mode"):
		_map.call("set_mode", _mode)
	_apply_mode_state()
	_rebuild_legend()


func _apply_mode_state() -> void:
	for mid_v in _mode_buttons.keys():
		var mid: String = String(mid_v)
		var btn: Button = _mode_buttons[mid] as Button
		if btn == null:
			continue
		btn.set_pressed_no_signal(mid == _mode)
		UiStyle.apply_button_styles(btn, UiStyle.COL_BLUE, mid == _mode, 12)


func _rebuild_legend() -> void:
	if _legend_flow == null:
		return
	for child in _legend_flow.get_children():
		_legend_flow.remove_child(child)
		child.queue_free()
	var entries: Array[Dictionary] = ProjectDataScript.legend_entries(_data, _mode)
	for entry in entries:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var swatch := ColorRect.new()
		swatch.color = entry.get("color", Color.WHITE)
		swatch.custom_minimum_size = Vector2(9.0, 9.0)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
		row.add_child(UiStyle.make_label(String(entry.get("label", "")), 10, UiStyle.COL_MUTED))
		_legend_flow.add_child(row)


func _sync_from_selection() -> void:
	if not _built:
		return
	var b: Dictionary = ProjectDataScript.find_barrio(_data, _selected_key)
	if b.is_empty():
		return
	var sn: int = int(b.get("sn", 0))
	var fill: Color = ProjectDataScript.score_color(float(sn))
	if _score_chip != null:
		_score_chip.text = "%s · %d/100" % [String(b.get("n", _selected_key)), sn]
	if _score_panel != null:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(fill.r, fill.g, fill.b, 0.32)
		style.border_color = Color(fill.r, fill.g, fill.b, 0.78)
		style.set_border_width_all(1)
		style.set_corner_radius_all(11)
		style.content_margin_left = 9.0
		style.content_margin_right = 9.0
		style.content_margin_top = 3.0
		style.content_margin_bottom = 3.0
		_score_panel.add_theme_stylebox_override("panel", style)
	if _map != null:
		if _map.has_method("set_selected_barrio") and _map.has_method("has_native_maplibre"):
			_map.call("set_selected_barrio", _selected_key, false)
		elif _map.has_method("set_selected"):
			_map.call("set_selected", _selected_key)
	if _info_line != null:
		var alt: Dictionary = ProjectDataScript.model_for_barrio(_data, b)
		_info_line.text = "Alquiler %s   ·   %d locales   ·   Mejor alt.: %s (%d)" % [
			String(b.get("alq", "—")),
			int(b.get("cnt", 0)),
			String(alt.get("short", "—")),
			int(b.get("alt_sc", 0)),
		]
	if _polos_line != null:
		_polos_line.text = "Micro-polos: %s" % String(b.get("polos", "—"))
	if _dwell_pill_label != null:
		_dwell_pill_label.text = "%s · %d/100 · %s · %d locales" % [
			String(b.get("n", _selected_key)),
			sn,
			String(b.get("alq", "—")),
			int(b.get("cnt", 0)),
		]


func set_selected_barrio(key: String) -> void:
	var next: String = key.strip_edges().to_lower()
	if next == _selected_key:
		if _built:
			_sync_from_selection()
		return
	_selected_key = next
	if _built:
		_sync_from_selection()
		if _map != null and _map.has_method("set_selected_barrio") and _map.has_method("has_native_maplibre"):
			_map.call("set_selected_barrio", next, true)


func get_selected_barrio() -> String:
	return _selected_key


func set_mode(mode_id: String) -> void:
	_on_mode_pressed(mode_id.strip_edges().to_lower())


func get_mode() -> String:
	return _mode


func _on_map_barrio_clicked(key: String) -> void:
	var next: String = key.strip_edges().to_lower()
	if next.is_empty():
		return
	_selected_key = next
	_sync_from_selection()
	barrio_selected.emit(next)


func _on_map_local_clicked(local_id: String) -> void:
	if not local_id.is_empty():
		local_selected.emit(local_id)


func _on_map_custom_pin_clicked(pin_id: String) -> void:
	if not pin_id.is_empty():
		custom_pin_selected.emit(pin_id)


# --- Custom pins API ---------------------------------------------------------

## Adds (or ignores, if the id already exists) a custom pin. The pin is
## validated/normalized through ProjectPinService and forwarded to the inner map
## control when it supports custom pins. Returns true when it was added.
func add_custom_pin(pin: Dictionary) -> bool:
	var res: Dictionary = PinService.validate_pin(pin)
	if not bool(res.get("ok", false)):
		printerr("[ProjectMapPanel] Invalid pin: %s" % String(res.get("error", "")))
		return false
	var normalized: Dictionary = res["pin"] as Dictionary
	for p in _custom_pins:
		if String(p.get("id", "")) == String(normalized.get("id", "")):
			return false
	_custom_pins.append(normalized)
	if _map != null and _map.has_method("add_custom_pin"):
		_map.call("add_custom_pin", normalized)
	return true


func remove_custom_pin(pin_id: String) -> bool:
	var kept: Array[Dictionary] = []
	for p in _custom_pins:
		if String(p.get("id", "")) != pin_id:
			kept.append(p)
	if kept.size() == _custom_pins.size():
		return false
	_custom_pins = kept
	if _map != null and _map.has_method("remove_custom_pin"):
		_map.call("remove_custom_pin", pin_id)
	return true


func get_custom_pins() -> Array[Dictionary]:
	return _custom_pins.duplicate(true)

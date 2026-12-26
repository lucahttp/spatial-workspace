extends Node
## Local minimal-chrome helper for the group-B windows (Files, Terminal, Diff,
## Agent Studio, Spotlight). It owns:
##   - a fixed-position contextual ornament row anchored to the bottom-center
##     of the window's 2D root; it only fades opacity on panel hover / focus
##     and never re-lays out the window content;
##   - an overflow "…" button plus a popover menu anchored to any Control;
##   - ergonomic styling helpers that honour the 66 px target floor and the
##     22 px minimum spacing from VisionOSTheme.
##
## Self-contained on purpose: it does not depend on the group-A shared helper.

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const HoverDwellScript := preload("res://scripts/ui/spatial_hover_dwell.gd")

const TARGET_MIN_PX := 66
const TARGET_SPACING_PX := 22
const POPOVER_WIDTH := 380.0
const POPOVER_MARGIN := 10.0
const POPOVER_BG := Color(0.1098, 0.0941, 0.1255, 0.98)
const POPOVER_BORDER := Color(1.0, 1.0, 1.0, 0.14)
const ITEM_BG := Color(1.0, 1.0, 1.0, 0.06)
const ITEM_HOVER := Color(1.0, 1.0, 1.0, 0.14)
const ITEM_PRESSED := Color(1.0, 1.0, 1.0, 0.22)
const TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0)
const TEXT_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0)
const TEXT_DISABLED := Color(0.9490, 0.9412, 0.9608, 0.55)
const ERROR_COLOR := Color(1.0, 0.3608, 0.4235, 1.0)
const ACTIVE_BG := Color(0.84, 0.14, 0.22, 0.95)
const ACTIVE_HOVER := Color(1.0, 0.1882, 0.2824, 1.0)

## Optional Callable returning an Array of item dictionaries. Each item is
## either `{"header": "Title"}` or a button item with `"text"` (or `"label"`),
## `"callback"` (Callable), and optional `"disabled"`, `"destructive"`, `"name"`.
var menu_provider: Callable = Callable()
## Optional Callable returning `{ "title": String, "lines": Array[String] }` for
## the non-modal +8s prolonged-hover detail overlay.
var detail_provider: Callable = Callable()

var _host: Control = null
var _bridge: Node = null
var _panel_hovered: bool = false
var _focus_inside: bool = false
var _ornament_hovered: bool = false
var _forced_reveal: bool = false
var _ornament_revealed: bool = false
var _menu_open: bool = false
var _hover_dwell = HoverDwellScript.new()
var _ornament_tween: Tween = null
var _dwell_card: PanelContainer = null
var _dwell_title_lbl: Label = null
var _dwell_body_lbl: RichTextLabel = null
var _dwell_tween: Tween = null

var _ornament_strip: CenterContainer = null
var _ornament_panel: PanelContainer = null
var _ornament_row: HBoxContainer = null
var _ornament_controls: Array[Control] = []

var _popover: PanelContainer = null
var _popover_catcher: Control = null
var _popover_scroll: ScrollContainer = null
var _popover_list: VBoxContainer = null
var _menu_anchor: Control = null


func setup(host: Control, bridge: Node = null, ornament_bottom_margin: float = 86.0) -> void:
	_host = host
	_bridge = bridge
	if _bridge != null and is_instance_valid(_bridge):
		if _bridge.has_signal("hover_changed") and not _bridge.is_connected("hover_changed", Callable(self, "_on_bridge_hover_changed")):
			_bridge.connect("hover_changed", Callable(self, "_on_bridge_hover_changed"))
		if _bridge.has_method("is_hovering"):
			_panel_hovered = bool(_bridge.call("is_hovering"))
	_build_ornament(ornament_bottom_margin)
	_build_dwell_card(ornament_bottom_margin)
	_build_popover_nodes()
	if _hover_dwell != null:
		if not _hover_dwell.brief_hover_changed.is_connected(_on_brief_hover_changed):
			_hover_dwell.brief_hover_changed.connect(_on_brief_hover_changed)
		if not _hover_dwell.detail_expanded_changed.is_connected(_on_detail_expanded_changed):
			_hover_dwell.detail_expanded_changed.connect(_on_detail_expanded_changed)
	_update_reveal()


func _process(delta: float) -> void:
	if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
		return
	if _panel_hovered and _hover_dwell != null:
		_hover_dwell.step(delta, _current_pointer_px())
	var focus_owner: Control = _host.get_viewport().gui_get_focus_owner()
	var inside: bool = focus_owner != null and (focus_owner == _host or _host.is_ancestor_of(focus_owner))
	if inside != _focus_inside:
		_focus_inside = inside
		_update_reveal()


func _current_pointer_px() -> Vector2:
	if _bridge != null and is_instance_valid(_bridge) and _bridge.has_method("get_pointer_position"):
		var pv: Variant = _bridge.call("get_pointer_position")
		if pv is Vector2:
			return pv as Vector2
	return Vector2(-1.0, -1.0)


func _build_dwell_card(bottom_margin: float) -> void:
	if _host == null or _dwell_card != null:
		return
	var card := PanelContainer.new()
	card.name = "DwellDetailCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.anchor_left = 0.08
	card.anchor_right = 0.92
	card.anchor_top = 1.0
	card.anchor_bottom = 1.0
	card.offset_left = 0.0
	card.offset_right = 0.0
	card.offset_top = -(bottom_margin + 276.0)
	card.offset_bottom = -(bottom_margin + 104.0)
	card.z_index = 35
	card.modulate.a = 0.0
	card.add_theme_stylebox_override("panel", VisionOSThemeScript.make_unified_card_style(false, 20, 18.0, 14.0))
	_host.add_child(card)
	_dwell_card = card

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)

	var hdr := HBoxContainer.new()
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_theme_constant_override("separation", 10)
	col.add_child(hdr)

	var badge := Label.new()
	badge.text = "Detalle"
	badge.add_theme_font_size_override("font_size", 12)
	badge.add_theme_color_override("font_color", Color(1.0, 0.5412, 0.5961, 1.0))
	hdr.add_child(badge)

	_dwell_title_lbl = Label.new()
	_dwell_title_lbl.name = "DwellDetailTitle"
	_dwell_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dwell_title_lbl.clip_text = true
	_dwell_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_dwell_title_lbl.add_theme_font_size_override("font_size", 17)
	_dwell_title_lbl.add_theme_color_override("font_color", TEXT_PRIMARY)
	hdr.add_child(_dwell_title_lbl)

	_dwell_body_lbl = RichTextLabel.new()
	_dwell_body_lbl.name = "DwellDetailBody"
	_dwell_body_lbl.bbcode_enabled = true
	_dwell_body_lbl.fit_content = false
	_dwell_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dwell_body_lbl.add_theme_font_size_override("normal_font_size", 15)
	_dwell_body_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_dwell_body_lbl)


# --- Contextual ornament -----------------------------------------------------

func _build_ornament(bottom_margin: float) -> void:
	if _host == null:
		return
	var strip := CenterContainer.new()
	strip.name = "ContextOrnamentStrip"
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.anchor_left = 0.0
	strip.anchor_right = 1.0
	strip.anchor_top = 1.0
	strip.anchor_bottom = 1.0
	strip.offset_left = 0.0
	strip.offset_right = 0.0
	strip.offset_top = -(bottom_margin + 96.0)
	strip.offset_bottom = -bottom_margin
	strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	strip.z_index = 30
	_host.add_child(strip)
	_ornament_strip = strip

	var panel := PanelContainer.new()
	panel.name = "ContextOrnament"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _flat_style(POPOVER_BG, POPOVER_BORDER, 26, Vector4(12.0, 8.0, 12.0, 8.0), 1))
	panel.mouse_entered.connect(_on_ornament_mouse_entered)
	panel.mouse_exited.connect(_on_ornament_mouse_exited)
	strip.add_child(panel)
	_ornament_panel = panel

	_ornament_row = HBoxContainer.new()
	_ornament_row.name = "ContextOrnamentRow"
	_ornament_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ornament_row.add_theme_constant_override("separation", TARGET_SPACING_PX)
	panel.add_child(_ornament_row)


func add_ornament_control(control: Control) -> void:
	if control == null or _ornament_row == null:
		return
	_ornament_row.add_child(control)
	if control is Button:
		VisionOSThemeScript.enforce_button_ergonomics(control as Button)
	_ornament_controls.append(control)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_reveal()


func clear_ornament() -> void:
	if _ornament_row == null:
		return
	for child in _ornament_row.get_children():
		_ornament_row.remove_child(child)
		child.queue_free()
	_ornament_controls.clear()
	_update_reveal()


## Forces the ornament visible regardless of hover/focus (e.g. while the
## Terminal command field holds text so its contextual Run button stays shown).
func set_forced_reveal(active: bool) -> void:
	if _forced_reveal == active:
		return
	_forced_reveal = active
	_update_reveal()


## Re-evaluates visibility after a window toggles ornament children visibility.
func refresh_reveal() -> void:
	_update_reveal()


func _on_bridge_hover_changed(hovering: bool) -> void:
	_panel_hovered = hovering
	if _hover_dwell != null:
		_hover_dwell.set_hovering(hovering, _current_pointer_px())
	if not hovering:
		_ornament_hovered = false
	_update_reveal()


func _on_brief_hover_changed(_active: bool) -> void:
	_update_reveal()


func _on_detail_expanded_changed(expanded: bool, _reason: String) -> void:
	if expanded:
		_populate_dwell_card()
	if _dwell_card != null and is_instance_valid(_dwell_card):
		if _dwell_tween != null and _dwell_tween.is_valid():
			_dwell_tween.kill()
		var show: bool = expanded and detail_provider.is_valid()
		var dur: float = VisionOSMotionScript.anim_sec(0.14)
		if _host != null and _host.is_inside_tree() and dur > 0.0:
			_dwell_tween = _host.create_tween()
			_dwell_tween.tween_property(_dwell_card, "modulate:a", 1.0 if show else 0.0, dur)
		else:
			_dwell_card.modulate.a = 1.0 if show else 0.0
	_update_reveal()


func _populate_dwell_card() -> void:
	if _dwell_title_lbl == null or _dwell_body_lbl == null or not detail_provider.is_valid():
		return
	var res_v: Variant = detail_provider.call()
	if not (res_v is Dictionary):
		return
	var info: Dictionary = res_v as Dictionary
	_dwell_title_lbl.text = String(info.get("title", "Detalle"))
	var lines_v: Variant = info.get("lines", [])
	var out: PackedStringArray = PackedStringArray()
	if lines_v is Array:
		for lv in (lines_v as Array):
			out.append(String(lv).replace("[", "(").replace("]", ")"))
	_dwell_body_lbl.text = "\n".join(out) if not out.is_empty() else "Sin metadatos adicionales."


func set_dwell_exempt(exempt: bool) -> void:
	if _hover_dwell != null:
		_hover_dwell.set_exempt(exempt)
	_update_reveal()


func set_detail_delay_sec(sec: float) -> void:
	if _hover_dwell != null:
		_hover_dwell.set_detail_delay_sec(sec)


func set_detail_expanded(expanded: bool, reason: String = "api") -> void:
	if _hover_dwell != null:
		_hover_dwell.set_focused_detail(expanded, reason)


func is_detail_expanded() -> bool:
	return _hover_dwell != null and _hover_dwell.is_detail_expanded()


func get_dwell_state() -> String:
	return _hover_dwell.get_state_name() if _hover_dwell != null else "rest"


func advance_dwell_for_test(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> String:
	if _hover_dwell == null:
		return "rest"
	_panel_hovered = true
	if not _hover_dwell.is_hovering():
		_hover_dwell.set_hovering(true, pointer_px)
	_hover_dwell.step(delta, pointer_px)
	return _hover_dwell.get_state_name()


func _on_ornament_mouse_entered() -> void:
	_ornament_hovered = true
	_update_reveal()


func _on_ornament_mouse_exited() -> void:
	_ornament_hovered = false
	_update_reveal()


func _ornament_has_content() -> bool:
	if _ornament_row == null:
		return false
	for child in _ornament_row.get_children():
		if child is CanvasItem and (child as CanvasItem).visible:
			return true
	return false


func _update_reveal() -> void:
	if _ornament_panel == null or not is_instance_valid(_ornament_panel):
		return
	var has_content: bool = _ornament_has_content()
	_ornament_panel.visible = has_content
	if not has_content:
		_apply_ornament_reveal(false)
		return
	var hover_reveal: bool = _panel_hovered if (_hover_dwell != null and _hover_dwell.is_exempt()) else (_hover_dwell != null and _hover_dwell.is_brief_hover_active())
	var revealed: bool = hover_reveal or _focus_inside or _menu_open or _forced_reveal or _ornament_hovered
	_apply_ornament_reveal(revealed)


func _apply_ornament_reveal(revealed: bool) -> void:
	if _ornament_panel == null or not is_instance_valid(_ornament_panel):
		return
	_ornament_revealed = revealed
	var target_a: float = 1.0 if revealed else 0.0
	if _ornament_tween != null and _ornament_tween.is_valid():
		_ornament_tween.kill()
	var dur: float = VisionOSMotionScript.anim_sec(0.14)
	if _host != null and _host.is_inside_tree() and dur > 0.0:
		_ornament_tween = _host.create_tween()
		_ornament_tween.tween_property(_ornament_panel, "modulate:a", target_a, dur)
	else:
		_ornament_panel.modulate.a = target_a
	_ornament_panel.mouse_filter = Control.MOUSE_FILTER_STOP if revealed else Control.MOUSE_FILTER_IGNORE
	for control: Control in _ornament_controls:
		if control != null and is_instance_valid(control):
			control.mouse_filter = Control.MOUSE_FILTER_STOP if revealed else Control.MOUSE_FILTER_IGNORE
			if control is BaseButton:
				control.focus_mode = Control.FOCUS_ALL if revealed else Control.FOCUS_NONE


# --- Overflow button + popover ----------------------------------------------

func make_menu_button(btn_name: String, label: String = "…", tooltip: String = "Más acciones") -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = label
	btn.tooltip_text = tooltip
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_size_override("font_size", 25 if label == "…" else 17)
	btn.pressed.connect(_on_menu_button_pressed.bind(btn))
	VisionOSThemeScript.enforce_button_ergonomics(btn)
	if label == "…":
		btn.add_theme_font_size_override("font_size", 25)
	style_icon_button(btn)
	return btn


func make_overflow_button(btn_name: String = "OverflowButton") -> Button:
	return make_menu_button(btn_name, "…", "Más acciones")


func _on_menu_button_pressed(btn: Button) -> void:
	toggle_menu(btn)


func toggle_menu(anchor: Control = null, items_override: Array = []) -> void:
	if _menu_open and (anchor == null or anchor == _menu_anchor):
		close_menu()
		return
	open_menu(anchor, items_override)


func open_menu(anchor: Control = null, items_override: Array = []) -> void:
	if _host == null or _popover == null:
		return
	var items: Array = items_override.duplicate()
	if items.is_empty() and menu_provider.is_valid():
		var res_v: Variant = menu_provider.call()
		if res_v is Array:
			items = (res_v as Array).duplicate()
	if detail_provider.is_valid() and _hover_dwell != null and not _hover_dwell.is_exempt():
		var toggle_item := {
			"text": "Ocultar detalle" if is_detail_expanded() else "Ver detalle",
			"name": "ToggleDetailButton",
			"callback": Callable(self, "_toggle_detail_from_menu"),
		}
		var insert_at: int = items.size()
		if insert_at > 0 and items[insert_at - 1] is Dictionary and bool((items[insert_at - 1] as Dictionary).get("destructive", false)):
			insert_at -= 1
		items.insert(insert_at, toggle_item)
	_menu_anchor = anchor
	_build_menu_items(items)
	_menu_open = true
	_popover_catcher.visible = true
	_popover.visible = true
	_position_menu(anchor)
	_focus_first_menu_item()
	_update_reveal()


func close_menu() -> void:
	if _popover == null:
		return
	var anchor_to_restore: Control = _menu_anchor
	_menu_open = false
	_menu_anchor = null
	if _popover_catcher != null:
		_popover_catcher.visible = false
		_popover.visible = false
	if _popover_list != null:
		for child in _popover_list.get_children():
			_popover_list.remove_child(child)
			child.queue_free()
	if anchor_to_restore != null and is_instance_valid(anchor_to_restore) and anchor_to_restore.is_inside_tree() and anchor_to_restore.is_visible_in_tree():
		anchor_to_restore.grab_focus()
	_update_reveal()


func _ui_focus_owner() -> Control:
	if _host != null and is_instance_valid(_host):
		var vp: Viewport = _host.get_viewport()
		if vp != null:
			return vp.gui_get_focus_owner()
	if is_inside_tree():
		return get_viewport().gui_get_focus_owner()
	return null


func _menu_focusables() -> Array[Button]:
	var out: Array[Button] = []
	if _popover_list == null:
		return out
	for child in _popover_list.get_children():
		if child is Button and is_instance_valid(child):
			var b: Button = child as Button
			if b.visible and not b.disabled:
				out.append(b)
	return out


func _focus_first_menu_item() -> void:
	if not _menu_open:
		return
	var items := _menu_focusables()
	if not items.is_empty():
		items[0].grab_focus()


func _cycle_menu_focus(step: int) -> void:
	var items := _menu_focusables()
	if items.is_empty():
		return
	var cur: Control = _ui_focus_owner()
	var idx: int = items.find(cur as Button) if cur is Button else -1
	var next_idx: int = 0
	if idx >= 0:
		next_idx = posmod(idx + step, items.size())
	elif step < 0:
		next_idx = items.size() - 1
	items[next_idx].grab_focus()


func is_menu_open() -> bool:
	return _menu_open


## Closes the popover if it is open. Returns true when the event was consumed.
func handle_escape() -> bool:
	if not _menu_open:
		return false
	close_menu()
	return true


func _input(event: InputEvent) -> void:
	if not _menu_open:
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		close_menu()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_TAB:
		_cycle_menu_focus(-1 if key.shift_pressed else 1)
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_DOWN:
		_cycle_menu_focus(1)
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_UP:
		_cycle_menu_focus(-1)
		get_viewport().set_input_as_handled()


func _build_popover_nodes() -> void:
	if _host == null:
		return
	var catcher := ColorRect.new()
	catcher.name = "MenuCatcher"
	catcher.color = VisionOSThemeScript.SCRIM_BG
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.z_index = 40
	catcher.visible = false
	_host.add_child(catcher)
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.gui_input.connect(_on_catcher_gui_input)
	_popover_catcher = catcher

	var popover := PanelContainer.new()
	popover.name = "OverflowPopover"
	popover.z_index = 45
	popover.visible = false
	popover.add_theme_stylebox_override("panel", _flat_style(POPOVER_BG, POPOVER_BORDER, 20, Vector4(POPOVER_MARGIN, POPOVER_MARGIN, POPOVER_MARGIN, POPOVER_MARGIN), 1))
	_host.add_child(popover)
	_popover = popover

	_popover_scroll = ScrollContainer.new()
	_popover_scroll.name = "PopoverScroll"
	_popover_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_popover_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	popover.add_child(_popover_scroll)

	_popover_list = VBoxContainer.new()
	_popover_list.name = "PopoverList"
	_popover_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_popover_list.add_theme_constant_override("separation", TARGET_SPACING_PX)
	_popover_scroll.add_child(_popover_list)


func _on_catcher_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close_menu()
			if _popover_catcher != null:
				_popover_catcher.accept_event()


func _menu_width() -> float:
	var host_w: float = _host.size.x if _host != null else POPOVER_WIDTH
	return clampf(host_w - 24.0, 240.0, POPOVER_WIDTH)


func _build_menu_items(items: Array) -> void:
	if _popover_list == null:
		return
	for child in _popover_list.get_children():
		_popover_list.remove_child(child)
		child.queue_free()
	var panel_w: float = _menu_width()
	var content_w: float = maxf(panel_w - POPOVER_MARGIN * 2.0, 160.0)
	var content_h: float = 0.0
	var added_count: int = 0
	if items.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Sin acciones disponibles"
		empty_lbl.add_theme_font_size_override("font_size", 15)
		empty_lbl.add_theme_color_override("font_color", TEXT_MUTED)
		_popover_list.add_child(empty_lbl)
		content_h = 26.0
		added_count = 1
	else:
		for item_v: Variant in items:
			if not (item_v is Dictionary):
				continue
			var item: Dictionary = item_v as Dictionary
			if item.has("header"):
				_popover_list.add_child(_make_menu_header(String(item.get("header", ""))))
				content_h += 28.0
			else:
				_popover_list.add_child(_make_menu_item(item, content_w - 16.0))
				content_h += float(TARGET_MIN_PX)
			added_count += 1
	if added_count > 1:
		content_h += float(added_count - 1) * float(TARGET_SPACING_PX)
	var max_h: float = clampf((_host.size.y if _host != null else 640.0) - 200.0, 160.0, 620.0)
	var scroll_h: float = clampf(content_h, 66.0, max_h)
	_popover_scroll.custom_minimum_size = Vector2(content_w, scroll_h)
	_popover_scroll.size = Vector2(content_w, scroll_h)
	_popover.custom_minimum_size = Vector2(panel_w, scroll_h + POPOVER_MARGIN * 2.0)
	_popover.size = Vector2(panel_w, scroll_h + POPOVER_MARGIN * 2.0)


func _make_menu_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(0.0, 28.0)
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", TEXT_MUTED)
	return lbl


func _make_menu_item(def: Dictionary, width_px: float) -> Button:
	var btn := Button.new()
	var item_name: String = String(def.get("name", ""))
	if not item_name.is_empty():
		btn.name = item_name
	btn.text = String(def.get("text", def.get("label", "")))
	btn.tooltip_text = btn.text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.focus_mode = Control.FOCUS_ALL
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.disabled = bool(def.get("disabled", false))
	var destructive: bool = bool(def.get("destructive", false))
	var margin := Vector4(18.0, 14.0, 18.0, 14.0)
	btn.add_theme_stylebox_override("normal", _flat_style(ITEM_BG, Color(0.0, 0.0, 0.0, 0.0), 14, margin, 0))
	btn.add_theme_stylebox_override("hover", _flat_style(ITEM_HOVER, Color(0.0, 0.0, 0.0, 0.0), 14, margin, 0))
	btn.add_theme_stylebox_override("pressed", _flat_style(ITEM_PRESSED, Color(0.0, 0.0, 0.0, 0.0), 14, margin, 0))
	btn.add_theme_stylebox_override("hover_pressed", _flat_style(ITEM_PRESSED, Color(0.0, 0.0, 0.0, 0.0), 14, margin, 0))
	btn.add_theme_stylebox_override("disabled", _flat_style(Color(1.0, 1.0, 1.0, 0.03), Color(0.0, 0.0, 0.0, 0.0), 14, margin, 0))
	btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 14, 2, 3.0))
	var txt_col: Color = ERROR_COLOR if destructive else TEXT_PRIMARY
	btn.add_theme_color_override("font_color", txt_col)
	btn.add_theme_color_override("font_hover_color", txt_col)
	btn.add_theme_color_override("font_pressed_color", txt_col)
	btn.add_theme_color_override("font_hover_pressed_color", txt_col)
	btn.add_theme_color_override("font_disabled_color", TEXT_MUTED)
	btn.add_theme_font_size_override("font_size", 17)
	VisionOSThemeScript.enforce_button_ergonomics(btn)
	btn.custom_minimum_size = Vector2(width_px, maxf(btn.custom_minimum_size.y, float(TARGET_MIN_PX)))
	var cb_v: Variant = def.get("callback", Callable())
	if cb_v is Callable:
		btn.pressed.connect(_on_menu_item_pressed.bind(cb_v as Callable))
	return btn


func _on_menu_item_pressed(cb: Callable) -> void:
	close_menu()
	if cb.is_valid():
		cb.call()


func _toggle_detail_from_menu() -> void:
	if _hover_dwell != null:
		_hover_dwell.toggle_focused_detail("overflow")


func _position_menu(anchor: Control) -> void:
	if _host == null or _popover == null:
		return
	var host_rect: Rect2 = _host.get_global_rect()
	var w: float = _popover.size.x
	var h: float = _popover.size.y
	var pos := Vector2(host_rect.size.x - w - 12.0, 86.0)
	if anchor != null and is_instance_valid(anchor):
		var ar: Rect2 = anchor.get_global_rect()
		pos.x = ar.end.x - host_rect.position.x - w
		pos.y = ar.end.y - host_rect.position.y + 8.0
	pos.x = clampf(pos.x, 12.0, maxf(12.0, host_rect.size.x - w - 12.0))
	var max_y: float = maxf(12.0, host_rect.size.y - h - 96.0)
	if pos.y > max_y:
		var above_y: float = 12.0
		if anchor != null and is_instance_valid(anchor):
			var ar2: Rect2 = anchor.get_global_rect()
			above_y = ar2.position.y - host_rect.position.y - h - 8.0
		pos.y = clampf(above_y if above_y >= 12.0 else max_y, 12.0, max_y)
	_popover.position = pos


# --- Styling helpers ---------------------------------------------------------

func style_icon_button(btn: Button, active: bool = false) -> void:
	if btn == null:
		return
	var margin := Vector4(18.0, 14.0, 18.0, 14.0)
	var normal_bg := ACTIVE_BG if active else Color(1.0, 1.0, 1.0, 0.08)
	var hover_bg := ACTIVE_HOVER if active else Color(1.0, 1.0, 1.0, 0.16)
	var pressed_bg := ACTIVE_HOVER if active else Color(1.0, 1.0, 1.0, 0.24)
	btn.add_theme_stylebox_override("normal", _flat_style(normal_bg, Color(0.0, 0.0, 0.0, 0.0), 22, margin, 0))
	btn.add_theme_stylebox_override("hover", _flat_style(hover_bg, Color(0.0, 0.0, 0.0, 0.0), 22, margin, 0))
	btn.add_theme_stylebox_override("pressed", _flat_style(pressed_bg, Color(0.0, 0.0, 0.0, 0.0), 22, margin, 0))
	btn.add_theme_stylebox_override("hover_pressed", _flat_style(pressed_bg, Color(0.0, 0.0, 0.0, 0.0), 22, margin, 0))
	btn.add_theme_stylebox_override("disabled", _flat_style(Color(1.0, 1.0, 1.0, 0.03), Color(0.0, 0.0, 0.0, 0.0), 22, margin, 0))
	btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 22, 2, 3.0))
	btn.focus_mode = Control.FOCUS_ALL if not _ornament_controls.has(btn) or _ornament_revealed else Control.FOCUS_NONE
	btn.add_theme_color_override("font_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_hover_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_pressed_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_hover_pressed_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_disabled_color", TEXT_DISABLED)


func make_stylebox(bg: Color, border: Color, radius: int, margin: Vector4, border_width: int = 0) -> StyleBoxFlat:
	return _flat_style(bg, border, radius, margin, border_width)


func _flat_style(bg: Color, border: Color, radius: int, margin: Vector4, border_width: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin.x
	sb.content_margin_top = margin.y
	sb.content_margin_right = margin.z
	sb.content_margin_bottom = margin.w
	sb.set_anti_aliased(true)
	sb.set_corner_detail(4)
	return sb

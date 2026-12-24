class_name CabaBarriosMap
extends Control
const ProjectDataScript := preload("res://scripts/projects/project_data.gd")
const PinService := preload("res://scripts/projects/project_pin_service.gd")
## Native circular map of the 48 CABA barrios drawn directly with Control._draw.
##
## Reads the same `full-data` polygons used by the original HTML explorer,
## clips them to a circular disc and exposes hover/click selection without a
## WebView. Works inside any SpatialPanel3D SubViewport (pointer bridge sends
## regular mouse events) and in isolated headless unit tests.

signal barrio_clicked(key: String)
signal barrio_hovered(key: String)
signal custom_pin_clicked(pin_id: String)

const DATA_CENTER := Vector2(260.0, 250.0)
const DATA_RADIUS := 240.0
# Approximate CABA bounding box used to project custom pins inside the disc.
const PIN_LAT_MIN := -34.75
const PIN_LAT_MAX := -34.50
const PIN_LON_MIN := -58.60
const PIN_LON_MAX := -58.30

var _data: Dictionary = {}
var _custom_pins: Array[Dictionary] = []
var _mode: String = "nuestra"
var _selected: String = ""
var _hovered: String = ""

var _raw_polys: Dictionary = {} # key -> PackedVector2Array
var _raw_areas: Dictionary = {} # key -> float
var _barrio_keys: Array[String] = []
var _center_points: Dictionary = {} # key -> Vector2 (mapped)

var _geo_size: Vector2 = Vector2.ZERO
var _disc_center: Vector2 = Vector2.ZERO
var _disc_radius: float = 0.0
var _clipped: Dictionary = {} # key -> Array[PackedVector2Array]
var _clipped_total: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	resized.connect(_on_resized)
	mouse_exited.connect(_on_mouse_exited)


func configure(data: Dictionary, mode: String = "nuestra") -> void:
	_data = data
	_mode = mode if not mode.is_empty() else "nuestra"
	_raw_polys.clear()
	_raw_areas.clear()
	_barrio_keys.clear()
	_center_points.clear()
	_barrio_lookup_cache.clear()
	_geo_size = Vector2.ZERO
	var arr: Array = ProjectDataScript.barrios_array(_data)
	for b_v in arr:
		if not (b_v is Dictionary):
			continue
		var b: Dictionary = b_v as Dictionary
		var key: String = String(b.get("k", ""))
		if key.is_empty():
			continue
		_barrio_keys.append(key)
		var poly: PackedVector2Array = ProjectDataScript.parse_svg_polygon(String(b.get("d", "")))
		_raw_polys[key] = poly
		_raw_areas[key] = absf(_polygon_area(poly))
		var cx: float = float(b.get("cx", DATA_CENTER.x))
		var cy: float = float(b.get("cy", DATA_CENTER.y))
		_center_points[key] = Vector2(cx, cy)
	_ensure_geometry(true)
	queue_redraw()


func get_selected() -> String:
	return _selected


func get_mode() -> String:
	return _mode


func get_barrio_count() -> int:
	return _barrio_keys.size()


func get_clipped_polygon_count() -> int:
	_ensure_geometry(true)
	return _clipped_total


func set_selected(key: String) -> void:
	var next: String = key.strip_edges().to_lower()
	if next == _selected:
		return
	_selected = next
	queue_redraw()


func set_mode(mode: String) -> void:
	var next: String = mode.strip_edges().to_lower()
	if next == _mode:
		return
	_mode = next
	queue_redraw()


func _on_resized() -> void:
	_geo_size = Vector2.ZERO
	_ensure_geometry(true)
	queue_redraw()


func _on_mouse_exited() -> void:
	_update_hovered("")


func _update_hovered(key: String) -> void:
	var next: String = key if _raw_polys.has(key) else ""
	if next == _hovered:
		return
	_hovered = next
	barrio_hovered.emit(_hovered)
	queue_redraw()


func _usable_size() -> Vector2:
	if size.x >= 12.0 and size.y >= 12.0:
		return size
	if custom_minimum_size.x >= 12.0 and custom_minimum_size.y >= 12.0:
		return custom_minimum_size
	return Vector2(480.0, 480.0)


func _ensure_geometry(force: bool = false) -> void:
	var usable: Vector2 = _usable_size()
	if not force and _geo_size.is_equal_approx(usable):
		return
	_geo_size = usable
	_disc_center = usable * 0.5
	_disc_radius = maxf(minf(usable.x, usable.y) * 0.5 - 5.0, 16.0)
	_clipped.clear()
	_clipped_total = 0
	if _barrio_keys.is_empty():
		return
	var scale: float = maxf((_disc_radius - 8.0) / DATA_RADIUS, 0.001)
	var clip_poly: PackedVector2Array = PackedVector2Array()
	var segments: int = 96
	for i in range(segments):
		var ang: float = (float(i) / float(segments)) * TAU
		clip_poly.append(_disc_center + Vector2(cos(ang), sin(ang)) * (_disc_radius - 2.0))
	for key in _barrio_keys:
		var raw_v: Variant = _raw_polys.get(key, PackedVector2Array())
		var raw: PackedVector2Array = raw_v if raw_v is PackedVector2Array else PackedVector2Array()
		if raw.size() < 3:
			_clipped[key] = []
			continue
		var mapped: PackedVector2Array = PackedVector2Array()
		mapped.resize(raw.size())
		for i in range(raw.size()):
			mapped[i] = _disc_center + (raw[i] - DATA_CENTER) * scale
		var intersected: Array = Geometry2D.intersect_polygons(mapped, clip_poly)
		var parts: Array[PackedVector2Array] = []
		for part_v in intersected:
			if part_v is PackedVector2Array and (part_v as PackedVector2Array).size() >= 3:
				parts.append(part_v as PackedVector2Array)
		if parts.is_empty() and Geometry2D.is_point_in_polygon(mapped[0], clip_poly):
			# Degenerate clip fallback: keep the mapped polygon as-is.
			parts.append(mapped)
		_clipped[key] = parts
		_clipped_total += parts.size()


func map_to_local(data_point: Vector2) -> Vector2:
	_ensure_geometry()
	var usable: Vector2 = _usable_size()
	var scale: float = maxf((_disc_radius - 8.0) / DATA_RADIUS, 0.001)
	return _disc_center + (data_point - DATA_CENTER) * scale


func hit_test(local_pos: Vector2) -> String:
	_ensure_geometry()
	if local_pos.distance_to(_disc_center) > _disc_radius:
		return ""
	for key in _barrio_keys:
		var parts_v: Variant = _clipped.get(key, [])
		if not (parts_v is Array):
			continue
		for part_v in (parts_v as Array):
			if part_v is PackedVector2Array:
				var part: PackedVector2Array = part_v as PackedVector2Array
				if Geometry2D.is_point_in_polygon(local_pos, part):
					return key
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_update_hovered(hit_test(mm.position))
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var pin_id: String = _hit_test_custom_pin(mb.position)
			if not pin_id.is_empty():
				custom_pin_clicked.emit(pin_id)
				accept_event()
				return
			var key: String = hit_test(mb.position)
			if not key.is_empty():
				_update_hovered(key)
				barrio_clicked.emit(key)
				accept_event()


func _label_text(barrio: Dictionary) -> String:
	var lbl: String = String(barrio.get("lbl", barrio.get("n", "")))
	if _mode == "dens":
		return "%s (%d)" % [lbl, int(barrio.get("cnt", 0))]
	return lbl


func _draw() -> void:
	_ensure_geometry()
	if _barrio_keys.is_empty():
		_draw_custom_pins()
		return
	# Frosted circular disc with a subtle outer halo and ring.
	draw_circle(_disc_center, _disc_radius + 3.0, Color(0.24, 0.42, 0.78, 0.12))
	draw_circle(_disc_center, _disc_radius, Color(0.025, 0.045, 0.09, 0.94))
	draw_arc(_disc_center, _disc_radius - 1.0, 0.0, TAU, 96, Color(0.58, 0.76, 0.98, 0.44), 1.8, true)
	draw_arc(_disc_center, _disc_radius - 6.0, 0.0, TAU, 96, Color(0.58, 0.76, 0.98, 0.10), 1.0, true)

	# Fills.
	for b_v in ProjectDataScript.barrios_array(_data):
		if not (b_v is Dictionary):
			continue
		var b: Dictionary = b_v as Dictionary
		var key: String = String(b.get("k", ""))
		var parts_v: Variant = _clipped.get(key, [])
		if not (parts_v is Array):
			continue
		var fill: Color = ProjectDataScript.barrio_fill_color(_data, b, _mode)
		if key == _hovered and key != _selected:
			fill = fill.lightened(0.18)
		elif key == _selected:
			fill = fill.lightened(0.06)
		for part_v in (parts_v as Array):
			if part_v is PackedVector2Array:
				var part: PackedVector2Array = part_v as PackedVector2Array
				if part.size() >= 3:
					draw_colored_polygon(part, fill)

	# Hover outline.
	if not _hovered.is_empty() and _hovered != _selected:
		_draw_outline(_hovered, Color(1.0, 1.0, 1.0, 0.72), 1.6)
	# Selected outline on top.
	if not _selected.is_empty():
		_draw_outline(_selected, Color(1.0, 1.0, 1.0, 0.96), 2.8)

	_draw_labels()
	_draw_custom_pins()


func _draw_outline(key: String, color: Color, width: float) -> void:
	var parts_v: Variant = _clipped.get(key, [])
	if not (parts_v is Array):
		return
	for part_v in (parts_v as Array):
		if part_v is PackedVector2Array:
			var part: PackedVector2Array = part_v as PackedVector2Array
			if part.size() < 3:
				continue
			var closed: PackedVector2Array = PackedVector2Array(part)
			closed.append(part[0])
			draw_polyline(closed, color, width, true)


func _sorted_keys_for_labels() -> Array[String]:
	var keys: Array[String] = _barrio_keys.duplicate()
	keys.sort_custom(func(a: String, b: String) -> bool:
		return float(_raw_areas.get(a, 0.0)) > float(_raw_areas.get(b, 0.0))
	)
	return keys


func _draw_labels() -> void:
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	if font == null:
		return
	var usable: Vector2 = _usable_size()
	var base_size: int = int(clampf(_disc_radius * 0.045, 10.0, 14.0))
	# Priority: hovered, selected, then largest polygons.
	var order: Array[String] = []
	if not _hovered.is_empty() and _raw_polys.has(_hovered):
		order.append(_hovered)
	if not _selected.is_empty() and _selected != _hovered and _raw_polys.has(_selected):
		order.append(_selected)
	for k in _sorted_keys_for_labels():
		if k != _hovered and k != _selected:
			order.append(k)
	var placed: Array[Rect2] = []
	var pending: Array[Dictionary] = []
	for key in order:
		var b: Dictionary = _find_barrio_raw(key)
		if b.is_empty():
			continue
		var center_v: Variant = _center_points.get(key, DATA_CENTER)
		var data_center: Vector2 = center_v if center_v is Vector2 else DATA_CENTER
		var anchor: Vector2 = map_to_local(data_center)
		if anchor.distance_to(_disc_center) > _disc_radius * 0.94:
			continue
		var text: String = _label_text(b)
		var is_focus: bool = key == _hovered or key == _selected
		var fsize: int = base_size + (2 if is_focus else 0)
		var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		if text_size.x > usable.x:
			continue
		var text_pos: Vector2 = Vector2(anchor.x - text_size.x * 0.5, anchor.y + (font.get_ascent(fsize) - font.get_descent(fsize)) * 0.5)
		var rect := Rect2(text_pos - Vector2(2.0, 1.0), text_size + Vector2(4.0, 2.0))
		if not is_focus:
			var overlaps: bool = false
			for other in placed:
				if other.intersects(rect):
					overlaps = true
					break
			if overlaps:
				continue
		placed.append(rect)
		var color: Color = Color(1.0, 1.0, 1.0, 1.0) if is_focus else Color(0.93, 0.96, 1.0, 0.94)
		pending.append({
			"text": text,
			"pos": text_pos,
			"size": fsize,
			"color": color,
			"focus": is_focus,
		})
	# Non-focus labels first, focus labels on top.
	for item_v in pending:
		var item: Dictionary = item_v as Dictionary
		if bool(item.get("focus", false)):
			continue
		_draw_label_item(font, item)
	for item_v in pending:
		var item: Dictionary = item_v as Dictionary
		if bool(item.get("focus", false)):
			_draw_label_item(font, item)


func _draw_label_item(font: Font, item: Dictionary) -> void:
	var text: String = String(item.get("text", ""))
	var pos: Vector2 = item.get("pos", Vector2.ZERO)
	var fsize: int = int(item.get("size", 11))
	var color: Color = item.get("color", Color.WHITE)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 4, Color(0.015, 0.035, 0.075, 0.92))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, color)


var _barrio_lookup_cache: Dictionary = {}
func _find_barrio_raw(key: String) -> Dictionary:
	if _barrio_lookup_cache.is_empty():
		for b_v in ProjectDataScript.barrios_array(_data):
			if b_v is Dictionary:
				var b: Dictionary = b_v as Dictionary
				_barrio_lookup_cache[String(b.get("k", ""))] = b
	if _barrio_lookup_cache.has(key):
		return _barrio_lookup_cache[key] as Dictionary
	return {}


func add_custom_pin(pin: Dictionary) -> bool:
	var res: Dictionary = PinService.validate_pin(pin)
	if not bool(res.get("ok", false)):
		printerr("[CabaBarriosMap] Invalid pin: %s" % String(res.get("error", "")))
		return false
	var validated: Dictionary = res["pin"]
	for p in _custom_pins:
		if String(p.get("id", "")) == String(validated.get("id", "")):
			return false
	_custom_pins.append(validated)
	queue_redraw()
	return true

func remove_custom_pin(pin_id: String) -> bool:
	var kept: Array[Dictionary] = []
	for p in _custom_pins:
		if String(p.get("id", "")) != pin_id:
			kept.append(p)
	if kept.size() == _custom_pins.size():
		return false
	_custom_pins = kept
	queue_redraw()
	return true

func clear_custom_pins() -> void:
	if _custom_pins.is_empty():
		return
	_custom_pins.clear()
	queue_redraw()

func get_custom_pins() -> Array[Dictionary]:
	return _custom_pins.duplicate(true)


func _hit_test_custom_pin(local_pos: Vector2) -> String:
	var best: String = ""
	var best_dist: float = 16.0
	for pin in _custom_pins:
		var px: Vector2 = latlon_to_local(float(pin.get("lat", 0.0)), float(pin.get("lon", 0.0)))
		var d: float = px.distance_to(local_pos)
		if d < best_dist:
			best_dist = d
			best = String(pin.get("id", ""))
	return best

## Linear approximation of lat/lon inside the circular disc (the static map has
## no geographic projection; the disc is only a schematic of CABA).
func latlon_to_local(lat: float, lon: float) -> Vector2:
	_ensure_geometry()
	var tx: float = clampf((lon - PIN_LON_MIN) / (PIN_LON_MAX - PIN_LON_MIN), 0.0, 1.0)
	var ty: float = clampf((PIN_LAT_MAX - lat) / (PIN_LAT_MAX - PIN_LAT_MIN), 0.0, 1.0)
	var half: float = maxf(_disc_radius * 0.92, 1.0)
	return _disc_center + Vector2((tx - 0.5) * 2.0 * half, (ty - 0.5) * 2.0 * half)


func _draw_custom_pins() -> void:
	if _custom_pins.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	for pin in _custom_pins:
		var lat: float = float(pin.get("lat", 0.0))
		var lon: float = float(pin.get("lon", 0.0))
		var px: Vector2 = latlon_to_local(lat, lon)
		if px.distance_to(_disc_center) > _disc_radius + 10.0:
			continue
		var col: Color = pin.get("color", Color(0.98, 0.75, 0.14, 1.0))
		if not (col is Color):
			col = Color(0.98, 0.75, 0.14, 1.0)
		var r: float = 6.0
		draw_circle(px, r + 2.0, Color(0.02, 0.04, 0.08, 0.7))
		draw_circle(px, r, col)
		draw_arc(px, r + 2.0, 0.0, TAU, 20, Color(1, 1, 1, 0.85), 1.2, true)
		if font != null:
			var label: String = String(pin.get("label", ""))
			if not label.is_empty():
				var fsize: int = 10
				var tsize: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
				var box := Rect2(px + Vector2(10.0, -tsize.y * 0.5), tsize + Vector2(8.0, 4.0))
				draw_rect(box, Color(0.03, 0.07, 0.14, 0.86))
				draw_rect(box, col, false, 1.0)
				draw_string(font, box.position + Vector2(4.0, tsize.y * 0.5 + 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(1.0, 1.0, 1.0, 1.0))

static func _polygon_area(poly: PackedVector2Array) -> float:
	if poly.size() < 3:
		return 0.0
	var area: float = 0.0
	var j: int = poly.size() - 1
	for i in range(poly.size()):
		area += (poly[j].x + poly[i].x) * (poly[j].y - poly[i].y)
		j = i
	return area * 0.5

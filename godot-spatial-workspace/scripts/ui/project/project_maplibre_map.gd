class_name ProjectMapLibreView
extends Control
## Native navigable MapLibre map for desktop builds using the
## `maplibre-native-godot` GDExtension (MapLibreMap TextureRect node).
##
## - Renders a real OpenFreeMap Liberty vector style with the 48 CABA barrios
##   injected as an inline GeoJSON layer (4 pre-built local style variants).
## - Pan by dragging, zoom with wheel or buttons, 2D/3D pitch + bearing.
## - Draws selection outline, barrio label and local pins in a Control overlay
##   using `geo_to_screen` so overlays follow the live map camera.
## - Emits `barrio_clicked` / `local_clicked` on click hit-tests.

signal barrio_clicked(key: String)
signal local_clicked(local_id: String)
signal custom_pin_clicked(pin_id: String)

const MapGestureScript := preload("res://scripts/ui/project/map_gesture_controller.gd")
const PinService := preload("res://scripts/projects/project_pin_service.gd")

const FONT_SIZE_LABEL := 11
const PIN_RADIUS := 5.0
const DRAG_THRESHOLD_PX := 5.0

var _geojson: Dictionary = {}
var _locals: Array = []
var _style_urls: Dictionary = {}
var _features_by_key: Dictionary = {}
var _selected_key: String = ""
var _mode: String = "nuestra"
var _configured: bool = false

var _map_node: Node = null
var _overlay: Control = null
var _native_ready: bool = false

# Camera state mirrored locally (maplibre-native-godot may return nullopt for
# individual camera fields on some backends, so we track what we request).
var _lat: float = -34.5940
var _lon: float = -58.4584
var _zoom: float = 11.2
var _bearing: float = -8.0
var _pitch: float = 22.0

var _pointer_down: bool = false
var _drag_moved: bool = false
var _left_double_click: bool = false
var _down_pos: Vector2 = Vector2.ZERO
var _last_pos: Vector2 = Vector2.ZERO
var _drag_start_center: Vector2 = Vector2(-34.5940, -58.4584)
var _drag_geo_right: Vector2 = Vector2.ZERO
var _drag_geo_down: Vector2 = Vector2.ZERO
var _right_down: bool = false
var _right_moved: bool = false
var _right_down_pos: Vector2 = Vector2.ZERO
var _right_last_pos: Vector2 = Vector2.ZERO
var _gesture_pan_held: bool = false
var _last_pan_motion_ms: int = 0
var _pending_jump: bool = false
var _last_color_key: String = ""
var _gesture = MapGestureScript.new()
var _custom_pins: Array[Dictionary] = []
var _host_panel: Node = null
var _host_panel_continuous: bool = false
var _interaction_requested: bool = false
var _fly_anim_until_msec: int = 0


func configure(config: Dictionary, selected_key: String, mode: String = "nuestra") -> void:
	_configured = true
	var geo_v: Variant = config.get("geojson", {})
	_geojson = geo_v as Dictionary if geo_v is Dictionary else {}
	_features_by_key.clear()
	var feats_v: Variant = _geojson.get("features", [])
	if feats_v is Array:
		for f_v in (feats_v as Array):
			if f_v is Dictionary:
				var f: Dictionary = f_v as Dictionary
				var props_v: Variant = f.get("properties", {})
				if props_v is Dictionary:
					var key: String = String((props_v as Dictionary).get("key", ""))
					if not key.is_empty():
						_features_by_key[key] = f
	var locs_v: Variant = config.get("locals", [])
	_locals = []
	if locs_v is Array:
		_locals = locs_v as Array
	var styles_v: Variant = config.get("style_urls", {})
	_style_urls = styles_v as Dictionary if styles_v is Dictionary else {}
	var center_v: Variant = config.get("center", {})
	if center_v is Dictionary:
		var center: Dictionary = center_v as Dictionary
		_lat = float(center.get("lat", _lat))
		_lon = float(center.get("lon", _lon))
		_zoom = float(center.get("zoom", _zoom))
	_selected_key = selected_key.strip_edges().to_lower()
	_mode = mode.strip_edges().to_lower() if not mode.strip_edges().is_empty() else "nuestra"
	if _selected_key.is_empty() or not _features_by_key.has(_selected_key):
		_selected_key = "villa crespo" if _features_by_key.has("villa crespo") else ""
	if is_inside_tree():
		_ensure_nodes()
		_apply_initial_camera_and_style()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _configured:
		_ensure_nodes()
		_apply_initial_camera_and_style()


func has_native_maplibre() -> bool:
	return _native_ready


func _get_host_panel() -> Node:
	if _host_panel != null and is_instance_valid(_host_panel):
		return _host_panel
	_host_panel = null
	var node := get_parent()
	while node != null:
		if node.has_method("set_continuous_panel_render"):
			_host_panel = node
			return _host_panel
		node = node.get_parent()
	return null


func _update_host_continuous(active: bool) -> void:
	if _host_panel_continuous == active:
		return
	var host := _get_host_panel()
	if host == null:
		if not active:
			_host_panel_continuous = false
		return
	_host_panel_continuous = active
	host.call("set_continuous_panel_render", active)


func _request_host_redraw() -> void:
	if not is_visible_in_tree():
		return
	var host := _get_host_panel()
	if host != null and host.has_method("request_panel_redraw"):
		host.call("request_panel_redraw")


func _mark_interaction() -> void:
	_interaction_requested = true
	if is_inside_tree() and is_visible_in_tree():
		_update_host_continuous(true)


func _is_map_interacting() -> bool:
	if _interaction_requested or _pending_jump:
		return true
	if _pointer_down or _right_down or _gesture_pan_held:
		return true
	if _gesture.has_pan_inertia() or _gesture.is_two_hand_active():
		return true
	if _fly_anim_until_msec > 0 and Time.get_ticks_msec() < _fly_anim_until_msec:
		return true
	return false


func _exit_tree() -> void:
	_update_host_continuous(false)
	_host_panel = null


func _ensure_nodes() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		return
	if ClassDB.class_exists("MapLibreMap"):
		var inst: Variant = ClassDB.instantiate("MapLibreMap")
		if inst is Control:
			_map_node = inst as Node
			var map_control: Control = inst as Control
			map_control.name = "MapLibreMapNode"
			map_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
			map_control.set("expand_mode", TextureRect.EXPAND_IGNORE_SIZE)
			map_control.set("stretch_mode", TextureRect.STRETCH_SCALE)
			add_child(map_control)
			map_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			if map_control.has_method("set_idle_redraw_interval_ms"):
				map_control.call("set_idle_redraw_interval_ms", 90)
			_native_ready = true
	_overlay = Control.new()
	_overlay.name = "MapOverlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.focus_mode = Control.FOCUS_NONE
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)
	_overlay.draw.connect(_on_overlay_draw)
	_overlay.gui_input.connect(_on_overlay_gui_input)
	_overlay.mouse_exited.connect(func() -> void:
		_overlay.queue_redraw()
		_request_host_redraw()
	)
	if not _native_ready:
		_overlay.queue_redraw()


func _apply_initial_camera_and_style() -> void:
	if _map_node == null or not is_instance_valid(_map_node):
		return
	if _map_node.has_method("set_style_url"):
		var url: String = String(_style_urls.get(_mode, ""))
		if not url.is_empty():
			_map_node.call("set_style_url", url)
		_last_color_key = ""
	if _map_node.has_method("jump_to"):
		_map_node.call("jump_to", _lat, _lon, _zoom, _bearing, _pitch)
	_pending_jump = false
	_last_color_key = _mode
	if _overlay != null:
		_overlay.queue_redraw()
	_request_host_redraw()


func _process(delta: float) -> void:
	if not visible:
		_interaction_requested = false
		_pointer_down = false
		_right_down = false
		_gesture_pan_held = false
		_pending_jump = false
		_fly_anim_until_msec = 0
		_gesture.cancel_pan_inertia()
		_update_host_continuous(false)
		return
	_interaction_requested = false
	if _pending_jump:
		_pending_jump = false
		if _map_node != null and is_instance_valid(_map_node) and _map_node.has_method("jump_to"):
			_map_node.call("jump_to", _lat, _lon, _zoom, _bearing, _pitch)
		_mark_interaction()
		_request_host_redraw()
	if not _pointer_down and not _right_down and not _gesture_pan_held:
		var inertia_step: Vector2 = _gesture.step_pan_inertia(delta)
		if inertia_step.length_squared() > 0.0001:
			_pan_by_pixels(inertia_step)
			_apply_camera_now()
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_redraw()
	_update_host_continuous(_is_map_interacting())


func _apply_camera_now() -> void:
	_pending_jump = false
	if _map_node != null and is_instance_valid(_map_node) and _map_node.has_method("jump_to"):
		_map_node.call("jump_to", _lat, _lon, _zoom, _bearing, _pitch)
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_redraw()
	_mark_interaction()
	_request_host_redraw()


# --- Public camera / selection API -----------------------------------------

func set_selected_barrio(key: String, fly_to_it: bool = false) -> void:
	var next: String = key.strip_edges().to_lower()
	if next.is_empty():
		return
	_selected_key = next
	if fly_to_it:
		var f: Variant = _features_by_key.get(next, null)
		if f is Dictionary:
			var props_v: Variant = (f as Dictionary).get("properties", {})
			if props_v is Dictionary:
				var props: Dictionary = props_v as Dictionary
				var clat: float = float(props.get("centroid_lat", _lat))
				var clon: float = float(props.get("centroid_lon", _lon))
				var z: float = MapGestureScript.clamp_zoom(clampf(maxf(_zoom, 12.2), 3.0, 18.5))
				_lat = MapGestureScript.clamp_lat(clat)
				_lon = MapGestureScript.clamp_lon(clon)
				_zoom = z
				_gesture.cancel_pan_inertia()
				_gesture_pan_held = false
				if _map_node != null and is_instance_valid(_map_node):
					if _map_node.has_method("fly_to"):
						_map_node.call("fly_to", _lat, _lon, _zoom)
						_fly_anim_until_msec = Time.get_ticks_msec() + 750
						_mark_interaction()
					elif _map_node.has_method("jump_to"):
						_map_node.call("jump_to", _lat, _lon, _zoom, _bearing, _pitch)
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_redraw()
	_request_host_redraw()


func set_mode(mode_id: String) -> void:
	var next: String = mode_id.strip_edges().to_lower()
	if next == _mode:
		return
	_mode = next
	if _map_node != null and is_instance_valid(_map_node) and _map_node.has_method("set_style_url"):
		var url: String = String(_style_urls.get(_mode, ""))
		if not url.is_empty():
			_map_node.call("set_style_url", url)
			_map_node.call("jump_to", _lat, _lon, _zoom, _bearing, _pitch)
	if _overlay != null:
		_overlay.queue_redraw()
	_request_host_redraw()


func get_selected_barrio() -> String:
	return _selected_key


func get_mode() -> String:
	return _mode


func zoom_by(delta_zoom: float) -> void:
	_zoom = MapGestureScript.clamp_zoom(_zoom + delta_zoom)
	_pending_jump = true
	_mark_interaction()


func pitch_by(delta_deg: float) -> void:
	_pitch = MapGestureScript.snap_pitch(_pitch + delta_deg)
	_pending_jump = true
	_mark_interaction()


func set_pitch_deg(value: float) -> void:
	_pitch = MapGestureScript.clamp_pitch(value)
	_pending_jump = true
	_mark_interaction()


func reset_pitch() -> void:
	_pitch = 0.0
	_pending_jump = true
	_mark_interaction()


func toggle_tilt() -> void:
	_pitch = 0.0 if _pitch > 20.0 else 48.0
	_pending_jump = true
	_mark_interaction()


func rotate_by(delta_deg: float) -> void:
	_bearing = fposmod(_bearing + delta_deg, 360.0)
	_pending_jump = true
	_mark_interaction()


func recenter() -> void:
	_lat = -34.5940
	_lon = -58.4584
	_zoom = 11.2
	_bearing = -8.0
	_pitch = 22.0
	_gesture.cancel_pan_inertia()
	_gesture_pan_held = false
	_pending_jump = true
	_mark_interaction()


func fly_to_barrio(key: String) -> void:
	set_selected_barrio(key, true)


func pan_by_pixels(delta_px: Vector2) -> void:
	_gesture.cancel_pan_inertia()
	_pan_by_pixels(delta_px)
	_apply_camera_now()


func get_camera_state() -> Dictionary:
	return {
		"lat": _lat,
		"lon": _lon,
		"zoom": _zoom,
		"bearing": _bearing,
		"pitch": _pitch,
	}


func supports_map_gesture() -> bool:
	return true


## Shared map gesture entry point used by SpatialViewportBridge for hand
## gestures (and available to other callers/tests). Recognized keys:
##   "pan": Vector2 pixel delta, "zoom": float zoom delta,
##   "pitch"/"pitch_deg": float degrees, "reset_pitch": bool,
##   "phase": "begin" | "end" (starts/stops the pan inertia tracker).
func handle_map_gesture(gesture: Dictionary) -> bool:
	if gesture.is_empty():
		return false
	var handled: bool = false
	var phase: String = String(gesture.get("phase", "")).strip_edges().to_lower()
	if phase == "begin":
		_gesture.cancel_pan_inertia()
		_gesture.begin_pointer_pan()
		_gesture_pan_held = true
		_last_pan_motion_ms = Time.get_ticks_msec()
		_mark_interaction()
		handled = true
	if bool(gesture.get("reset_pitch", false)):
		_pitch = 0.0
		_apply_camera_now()
		handled = true
	if gesture.has("zoom"):
		var zoom_v: Variant = gesture.get("zoom")
		if zoom_v is float or zoom_v is int:
			var dz: float = float(zoom_v)
			if not is_zero_approx(dz):
				_zoom = MapGestureScript.clamp_zoom(_zoom + dz)
				_apply_camera_now()
				handled = true
	if gesture.has("pitch") or gesture.has("pitch_deg"):
		var pitch_v: Variant = gesture.get("pitch", gesture.get("pitch_deg", 0.0))
		if pitch_v is float or pitch_v is int:
			var dp: float = float(pitch_v)
			if not is_zero_approx(dp):
				_pitch = MapGestureScript.snap_pitch(_pitch + dp)
				_apply_camera_now()
				handled = true
	if gesture.has("pan"):
		var pan_v: Variant = gesture.get("pan")
		if pan_v is Vector2:
			var pan_delta: Vector2 = pan_v as Vector2
			if pan_delta.length_squared() > 0.0001:
				var now_ms: int = Time.get_ticks_msec()
				var dt: float = clampf(float(now_ms - _last_pan_motion_ms) / 1000.0, 0.001, 0.1)
				_last_pan_motion_ms = now_ms
				if not _gesture_pan_held:
					_gesture.begin_pointer_pan()
					_gesture_pan_held = true
				_gesture.update_pointer_drag(pan_delta, dt)
				_pan_by_pixels(pan_delta)
				_apply_camera_now()
				handled = true
	if phase == "end":
		if _gesture_pan_held:
			_gesture_pan_held = false
			_gesture.end_pointer_pan()
		handled = true
	if _interaction_requested or phase == "end":
		_update_host_continuous(_is_map_interacting())
	return handled


# --- Projection helpers -----------------------------------------------------

func _to_screen(feature: Dictionary, lon: float, lat: float) -> Vector2:
	if _map_node == null or not is_instance_valid(_map_node) or not _map_node.has_method("geo_to_screen"):
		return Vector2(-9999.0, -9999.0)
	var v: Variant = _map_node.call("geo_to_screen", lat, lon)
	if v is Vector2:
		return v as Vector2
	return Vector2(-9999.0, -9999.0)


func _screen_to_geo(point: Vector2) -> Dictionary:
	if _map_node == null or not is_instance_valid(_map_node) or not _map_node.has_method("screen_to_geo"):
		return {"lat": _lat, "lon": _lon}
	var v: Variant = _map_node.call("screen_to_geo", point.x, point.y)
	if v is Dictionary:
		return v as Dictionary
	return {"lat": _lat, "lon": _lon}


# --- Input ------------------------------------------------------------------

## Geographic delta produced by a 100 px move right / down around [param anchor].
## Falls back to an analytical Web-Mercator approximation when the native
## MapLibre widget is unavailable (headless/fallback), so gesture math and
## camera state stay testable without the GDExtension.
func _drag_basis_at(anchor: Vector2) -> Dictionary:
	if _map_node != null and is_instance_valid(_map_node) and _map_node.has_method("screen_to_geo"):
		var c0: Dictionary = _screen_to_geo(anchor)
		var right: Dictionary = _screen_to_geo(anchor + Vector2(100.0, 0.0))
		var down: Dictionary = _screen_to_geo(anchor + Vector2(0.0, 100.0))
		var clat: float = float(c0.get("lat", _lat))
		var clon: float = float(c0.get("lon", _lon))
		var right_delta := Vector2(float(right.get("lat", _lat)) - clat, float(right.get("lon", _lon)) - clon)
		var down_delta := Vector2(float(down.get("lat", _lat)) - clat, float(down.get("lon", _lon)) - clon)
		if absf(right_delta.x) + absf(right_delta.y) + absf(down_delta.x) + absf(down_delta.y) > 0.0000001:
			return {"right": right_delta, "down": down_delta}
	var world_px: float = 256.0 * pow(2.0, clampf(_zoom, 0.0, 22.0))
	var lon_per_px: float = 360.0 / maxf(world_px, 1.0)
	var lat_per_px: float = lon_per_px * maxf(cos(deg_to_rad(clampf(_lat, -85.0, 85.0))), 0.05)
	return {
		"right": Vector2(0.0, lon_per_px * 100.0),
		"down": Vector2(-lat_per_px * 100.0, 0.0),
	}


## Moves the camera as if the map content were dragged by [param delta_px].
func _pan_by_pixels(delta_px: Vector2) -> void:
	if delta_px.length_squared() <= 0.0000001:
		return
	var anchor: Vector2 = Vector2.ZERO
	if _overlay != null and is_instance_valid(_overlay):
		anchor = _overlay.size * 0.5
	elif size.x > 0.0 or size.y > 0.0:
		anchor = size * 0.5
	var geo_basis: Dictionary = _drag_basis_at(anchor)
	var right: Vector2 = Vector2.ZERO
	var down: Vector2 = Vector2.ZERO
	var right_v: Variant = geo_basis.get("right", Vector2.ZERO)
	var down_v: Variant = geo_basis.get("down", Vector2.ZERO)
	if right_v is Vector2:
		right = right_v as Vector2
	if down_v is Vector2:
		down = down_v as Vector2
	var dx: float = delta_px.x / 100.0
	var dy: float = delta_px.y / 100.0
	_lat = MapGestureScript.clamp_lat(_lat - dx * right.x - dy * down.x)
	_lon = MapGestureScript.clamp_lon(_lon - dx * right.y - dy * down.y)


func _on_overlay_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pointer_down = true
				_drag_moved = false
				_left_double_click = mb.double_click
				_down_pos = mb.position
				_last_pos = mb.position
				_drag_start_center = Vector2(_lat, _lon)
				var geo_basis: Dictionary = _drag_basis_at(_overlay.size * 0.5)
				var right_v: Variant = geo_basis.get("right", Vector2.ZERO)
				var down_v: Variant = geo_basis.get("down", Vector2.ZERO)
				_drag_geo_right = Vector2.ZERO
				_drag_geo_down = Vector2.ZERO
				if right_v is Vector2:
					_drag_geo_right = right_v as Vector2
				if down_v is Vector2:
					_drag_geo_down = down_v as Vector2
				_gesture.begin_pointer_pan()
				_last_pan_motion_ms = Time.get_ticks_msec()
				_overlay.accept_event()
			else:
				if _pointer_down and not _drag_moved:
					if _left_double_click:
						reset_pitch()
					else:
						_handle_click(mb.position)
				if _pointer_down:
					_gesture.end_pointer_pan()
				_pointer_down = false
				_drag_moved = false
				_left_double_click = false
				_overlay.accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_down = true
				_right_moved = false
				_right_down_pos = mb.position
				_right_last_pos = mb.position
				_overlay.accept_event()
			else:
				if _right_down and not _right_moved:
					reset_pitch()
				_right_down = false
				_right_moved = false
				_overlay.accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if mb.shift_pressed:
				pitch_by(6.0)
			else:
				zoom_by(0.55)
			_overlay.accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if mb.shift_pressed:
				pitch_by(-6.0)
			else:
				zoom_by(-0.55)
			_overlay.accept_event()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if _pointer_down:
			if not _drag_moved and mm.position.distance_to(_down_pos) > DRAG_THRESHOLD_PX:
				_drag_moved = true
			if _drag_moved:
				var delta: Vector2 = mm.position - _down_pos
				var dx: float = delta.x / 100.0
				var dy: float = delta.y / 100.0
				var lat: float = _drag_start_center.x - dx * _drag_geo_right.x - dy * _drag_geo_down.x
				var lon: float = _drag_start_center.y - dx * _drag_geo_right.y - dy * _drag_geo_down.y
				_lat = MapGestureScript.clamp_lat(lat)
				_lon = MapGestureScript.clamp_lon(lon)
				_apply_camera_now()
				var step: Vector2 = mm.position - _last_pos
				var now_ms: int = Time.get_ticks_msec()
				var dt: float = clampf(float(now_ms - _last_pan_motion_ms) / 1000.0, 0.001, 0.1)
				_last_pan_motion_ms = now_ms
				_gesture.update_pointer_drag(step, dt)
			_last_pos = mm.position
			_overlay.accept_event()
		elif _right_down:
			if not _right_moved and mm.position.distance_to(_right_down_pos) > DRAG_THRESHOLD_PX:
				_right_moved = true
			if _right_moved:
				var step_y: float = mm.position.y - _right_last_pos.y
				if not is_zero_approx(step_y):
					_pitch = MapGestureScript.snap_pitch(_pitch + MapGestureScript.pointer_pitch_delta(step_y))
					_apply_camera_now()
				_overlay.accept_event()
			_right_last_pos = mm.position
	elif event is InputEventMagnifyGesture:
		var mg: InputEventMagnifyGesture = event as InputEventMagnifyGesture
		zoom_by((mg.factor - 1.0) * 2.0)
		_overlay.accept_event()
	elif event is InputEventPanGesture:
		var pg: InputEventPanGesture = event as InputEventPanGesture
		pan_by_pixels(pg.delta * 4.0)
		_overlay.accept_event()


func _handle_click(local_pos: Vector2) -> void:
	# Custom pins first.
	var best_pin: String = ""
	var best_pin_dist: float = 18.0
	for pin in _custom_pins:
		var ppx: Vector2 = _to_screen({}, float(pin.get("lon", 0.0)), float(pin.get("lat", 0.0)))
		var pd: float = ppx.distance_to(local_pos)
		if pd < best_pin_dist:
			best_pin_dist = pd
			best_pin = String(pin.get("id", ""))
	if not best_pin.is_empty():
		custom_pin_clicked.emit(best_pin)
		return
	# Local pins next.
	var best_local: String = ""
	var best_dist: float = 26.0
	for l_v in _locals:
		if not (l_v is Dictionary):
			continue
		var loc: Dictionary = l_v as Dictionary
		var c_v: Variant = loc.get("coords", [])
		if not (c_v is Array) or (c_v as Array).size() < 2:
			continue
		var lon: float = float((c_v as Array)[0])
		var lat: float = float((c_v as Array)[1])
		var px: Vector2 = _to_screen({}, lon, lat)
		var d: float = px.distance_to(local_pos)
		if d < best_dist:
			best_dist = d
			best_local = String(loc.get("id", ""))
	if not best_local.is_empty():
		local_clicked.emit(best_local)
		return
	var geo: Dictionary = _screen_to_geo(local_pos)
	var pt := Vector2(float(geo.get("lon", _lon)), float(geo.get("lat", _lat)))
	for key_v in _features_by_key.keys():
		var key: String = String(key_v)
		var f: Dictionary = _features_by_key[key] as Dictionary
		if _feature_contains(f, pt):
			if key != _selected_key:
				_selected_key = key
				_request_host_redraw()
				barrio_clicked.emit(key)
			return


func _feature_contains(feature: Dictionary, pt_lonlat: Vector2) -> bool:
	var geom_v: Variant = feature.get("geometry", {})
	if not (geom_v is Dictionary):
		return false
	var geom: Dictionary = geom_v as Dictionary
	var gtype: String = String(geom.get("type", ""))
	var coords_v: Variant = geom.get("coordinates", [])
	if not (coords_v is Array):
		return false
	var coords: Array = coords_v as Array
	if gtype == "Polygon":
		return _polygon_contains(coords, pt_lonlat)
	if gtype == "MultiPolygon":
		for poly_v in coords:
			if poly_v is Array and _polygon_contains(poly_v as Array, pt_lonlat):
				return true
	return false


func _polygon_contains(rings: Array, pt: Vector2) -> bool:
	if rings.is_empty():
		return false
	var outer: Variant = rings[0]
	if not (outer is Array):
		return false
	var poly := PackedVector2Array()
	for c_v in (outer as Array):
		if c_v is Array and (c_v as Array).size() >= 2:
			poly.append(Vector2(float((c_v as Array)[0]), float((c_v as Array)[1])))
	if poly.size() < 3:
		return false
	return Geometry2D.is_point_in_polygon(pt, poly)


# --- Overlay drawing --------------------------------------------------------

func _on_overlay_draw() -> void:
	if _overlay == null:
		return
	var font: Font = ThemeDB.fallback_font
	var size: Vector2 = _overlay.size
	if not _native_ready:
		_overlay.draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.055, 0.1, 0.96))
		if font != null:
			_overlay.draw_string(font, size * 0.5 - Vector2(170.0, 8.0), "MapLibre native no disponible en esta plataforma", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.9, 1.0, 0.9))
		return
	# Selected barrio fill + outline.
	if not _selected_key.is_empty() and _features_by_key.has(_selected_key):
		var f: Dictionary = _features_by_key[_selected_key] as Dictionary
		var rings: Array = []
		var geom_v: Variant = f.get("geometry", {})
		if geom_v is Dictionary:
			var geom: Dictionary = geom_v as Dictionary
			var gtype: String = String(geom.get("type", ""))
			var coords_v: Variant = geom.get("coordinates", [])
			if gtype == "Polygon" and coords_v is Array:
				rings = [coords_v]
			elif gtype == "MultiPolygon" and coords_v is Array:
				rings = coords_v as Array
		for poly_v in rings:
			if not (poly_v is Array):
				continue
			var outer_v: Variant = (poly_v as Array)[0] if not (poly_v as Array).is_empty() else null
			if not (outer_v is Array):
				continue
			var pts := PackedVector2Array()
			for c_v in (outer_v as Array):
				if c_v is Array and (c_v as Array).size() >= 2:
					pts.append(_to_screen(f, float((c_v as Array)[0]), float((c_v as Array)[1])))
			if pts.size() < 3:
				continue
			_overlay.draw_colored_polygon(pts, Color(1.0, 1.0, 1.0, 0.10))
			var closed := PackedVector2Array(pts)
			closed.append(pts[0])
			_overlay.draw_polyline(closed, Color(1.0, 1.0, 1.0, 0.95), 2.6, true)
		# Selected label chip at centroid.
		var pv: Variant = f.get("properties", {})
		if pv is Dictionary and font != null:
			var props: Dictionary = pv as Dictionary
			var anchor: Vector2 = _to_screen(f, float(props.get("centroid_lon", _lon)), float(props.get("centroid_lat", _lat)))
			if anchor.x > -1000.0:
				var label_text: String = "%s · %d/100" % [String(props.get("name", _selected_key)), int(props.get("score", 0))]
				var tsize: Vector2 = font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
				var box := Rect2(anchor - Vector2(tsize.x * 0.5 + 7.0, 10.0), tsize + Vector2(14.0, 8.0))
				_overlay.draw_rect(box, Color(0.03, 0.07, 0.14, 0.86))
				_overlay.draw_rect(box, Color(0.42, 0.94, 0.84, 0.75), false, 1.0)
				_overlay.draw_string(font, box.position + Vector2(7.0, 13.0), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.98, 1.0, 1.0))

	# Local pins.
	if _zoom >= 9.5 or true:
		for l_v in _locals:
			if not (l_v is Dictionary):
				continue
			var loc: Dictionary = l_v as Dictionary
			var c_v: Variant = loc.get("coords", [])
			if not (c_v is Array) or (c_v as Array).size() < 2:
				continue
			var lon: float = float((c_v as Array)[0])
			var lat: float = float((c_v as Array)[1])
			var px: Vector2 = _to_screen({}, lon, lat)
			if px.x < -20.0 or px.y < -20.0 or px.x > size.x + 20.0 or px.y > size.y + 20.0:
				continue
			var lid: String = String(loc.get("id", ""))
			var is_hot: bool = lid == "cdp-3756"
			var col: Color = Color(0.98, 0.75, 0.14, 1.0) if is_hot else Color(0.22, 0.72, 0.98, 0.92)
			var r: float = 7.0 if is_hot else 4.5
			_overlay.draw_circle(px, r + 2.0, Color(0.02, 0.04, 0.08, 0.7))
			_overlay.draw_circle(px, r, col)
			_overlay.draw_arc(px, r + 2.0, 0.0, TAU, 20, Color(1, 1, 1, 0.85), 1.2, true)
			if is_hot and font != null:
				var pin_text: String = "CdP 3756 · $1.9M"
				var tsize2: Vector2 = font.get_string_size(pin_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
				var box2 := Rect2(px + Vector2(12.0, -9.0), tsize2 + Vector2(10.0, 6.0))
				_overlay.draw_rect(box2, Color(0.05, 0.09, 0.16, 0.88))
				_overlay.draw_rect(box2, Color(0.98, 0.75, 0.14, 0.8), false, 1.0)
				_overlay.draw_string(font, box2.position + Vector2(5.0, 11.0), pin_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.93, 0.75, 1.0))

	# Custom pins overlay.
	_draw_custom_pins()


func add_custom_pin(pin: Dictionary) -> bool:
	var res: Dictionary = PinService.validate_pin(pin)
	if not bool(res.get("ok", false)):
		printerr("[ProjectMapLibreView] Invalid pin: %s" % String(res.get("error", "")))
		return false
	var validated: Dictionary = res["pin"]
	# Avoid duplicates by id.
	for p in _custom_pins:
		if String(p.get("id", "")) == String(validated.get("id", "")):
			return false
	_custom_pins.append(validated)
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_redraw()
	_request_host_redraw()
	return true

func remove_custom_pin(pin_id: String) -> bool:
	var kept: Array[Dictionary] = []
	for p in _custom_pins:
		if String(p.get("id", "")) != pin_id:
			kept.append(p)
	if kept.size() == _custom_pins.size():
		return false
	_custom_pins = kept
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_redraw()
	_request_host_redraw()
	return true

func clear_custom_pins() -> void:
	if _custom_pins.is_empty():
		return
	_custom_pins.clear()
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_redraw()
	_request_host_redraw()

func get_custom_pins() -> Array[Dictionary]:
	return _custom_pins.duplicate(true)

func _draw_custom_pins() -> void:
	if _custom_pins.is_empty() or _overlay == null or not is_instance_valid(_overlay):
		return
	var font: Font = ThemeDB.fallback_font
	var size: Vector2 = _overlay.size
	for pin in _custom_pins:
		var lat: float = float(pin.get("lat", 0.0))
		var lon: float = float(pin.get("lon", 0.0))
		var px: Vector2 = _to_screen({}, lon, lat)
		if px.x < -20.0 or px.y < -20.0 or px.x > size.x + 20.0 or px.y > size.y + 20.0:
			continue
		var col: Color = pin.get("color", Color(0.98, 0.75, 0.14, 1.0))
		if not (col is Color):
			col = Color(0.98, 0.75, 0.14, 1.0)
		var r: float = 6.0
		_overlay.draw_circle(px, r + 2.0, Color(0.02, 0.04, 0.08, 0.7))
		_overlay.draw_circle(px, r, col)
		_overlay.draw_arc(px, r + 2.0, 0.0, TAU, 20, Color(1, 1, 1, 0.85), 1.2, true)
		if font != null:
			var label: String = String(pin.get("label", ""))
			if not label.is_empty():
				var tsize: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
				var box := Rect2(px + Vector2(10.0, -tsize.y * 0.5), tsize + Vector2(8.0, 4.0))
				_overlay.draw_rect(box, Color(0.03, 0.07, 0.14, 0.86))
				_overlay.draw_rect(box, col, false, 1.0)
				_overlay.draw_string(font, box.position + Vector2(4.0, tsize.y * 0.5 + 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 1.0, 1.0, 1.0))

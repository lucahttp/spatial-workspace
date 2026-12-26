class_name SpatialLauncherVolume
extends "res://scripts/ui/spatial_volume_root.gd"
## Interactive 3D desktop menu / app launcher rendered as a sleek visionOS
## frosted-glass Volume.
##
## Unlike SpatialVolume3D (which adds a circular tabletop pedestal, bounds
## cage and VolumeGrabArea box), SpatialLauncherVolume is built specifically
## for ergonomic 3D menu interaction:
##   - Clean dark frosted-glass backing chassis with luminous hairline frame.
##   - Raised 3D interactive app tiles with zero blocking colliders in front.
##   - Top-right "Avanzado" toggle pill to reveal/hide developer tools on demand.
##   - Shared visionOS bottom GrabBar + CloseOrb (SpatialSurfaceChrome) for
##     1-hand drag, 2-hand bimanual scale/rotate, and closing.

signal entry_activated(entry_id: String)
signal advanced_toggled(show_advanced: bool)
signal close_requested()
signal drag_ended()

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const FaceUserScript := preload("res://scripts/xr/spatial_face_user.gd")
const ManipulationMathScript := preload("res://scripts/ui/spatial_manipulation_math.gd")
const PicoErgonomicsScript := preload("res://scripts/ui/pico_ergonomics.gd")

const GRAB_COLLISION_LAYER := 2
const TILE_W := 0.228
const TILE_H := 0.072
const TILE_D := 0.012
const GAP_X := 0.014
const GAP_Y := 0.012
const COLS := 3
const HEADER_H := 0.058
const PAD_X := 0.026
const PAD_Y := 0.022
const BACKPLATE_D := 0.010

const PINCH_DRAG_THRESHOLD := 0.040
const SINGLE_DRAG_DEADZONE_M := 0.022
## PICO ergonomics: at 0.55 a 0.072 m tile subtends only ~1.9 deg at 1.18 m,
## below the 2.5 deg hard floor. 0.78 keeps the visual tile at ~2.7 deg and,
## with the taller hit area below, the touch target at ~3.3 deg.
const MIN_SCALE := 0.78
const MAX_SCALE := 1.85
## The tile hit Area3D is this much taller than the visual tile so the >= 3 deg
## target budget survives the minimum scale (vertical gap still clears
## neighbouring rows: 0.012 - 0.072 * 0.20 = 0.0048 m at scale 1).
const TILE_HIT_SCALE_Y := 1.20
## Distance used to reason about angular size: launcher rest pose
## (0, 1.24, -1.18) seen from the ~1.6 m eye height.
const ERGONOMIC_REFERENCE_DISTANCE_M := 1.18

const BACKPLATE_COLOR := Color(0.0471, 0.0392, 0.0549, 0.90)
const BORDER_COLOR := Color(0.9490, 0.9412, 0.9608, 0.14)
const TILE_WINDOW_COLOR := Color(0.1098, 0.0941, 0.1255, 0.94)
const TILE_VOLUME_COLOR := Color(0.1490, 0.1333, 0.1647, 0.94)
const TILE_SPACE_COLOR := Color(0.1294, 0.1569, 0.1412, 0.94)
const TILE_OPEN_COLOR := Color(0.26, 0.12, 0.16, 0.96)
const TILE_ADV_OFF_COLOR := Color(0.1098, 0.0941, 0.1255, 0.90)
const TILE_ADV_ON_COLOR := Color(0.9412, 0.9412, 0.9412, 0.96)

const ADVANCED_TOGGLE_ID := "__toggle_advanced__"

@export var auto_face_user := true

var _xr_manager: XRManagerScript = null
var _chassis_root: Node3D = null
var _backplate_mesh: MeshInstance3D = null
var _border_mesh: MeshInstance3D = null
var _header_label: Label3D = null
var _status_label: Label3D = null
var _tiles_root: Node3D = null
var _tile_records: Array[Dictionary] = []
var _entries: Array[Dictionary] = []
var _hover_id := ""
var _show_advanced := false
var _panel_width: float = 0.78
var _panel_height: float = 0.44
var _space_status_text: String = "Realidad mixta"

# Drag / bimanual state (mirrors SpatialVolume3D GrabBar ergonomics)
var _dragging := false
var _dragging_hand := -1
var _second_hand := -1
var _direct_grab := false
var _use_pinch := false
var _second_use_pinch := false
var _second_direct := false
var _pending_pinch_hand := -1
var _pending_pinch_start := Vector3.ZERO
var _pending_pinch_hit := Vector3.ZERO
var _pending_pinch_direct := false
var _pending_pinch_depth := 0.0
var _single_drag_unlocked := false
var _single_drag_start_point := Vector3.ZERO
var _drag_depth := 1.15
var _drag_offset := Vector3.ZERO
var _drag_start_hand_dist := 0.0
var _reel_start_depth := 1.15
var _bimanual_start_dist := 0.2
var _bimanual_start_angle := 0.0
var _bimanual_start_scale := Vector3.ONE
var _bimanual_start_rot := 0.0
var _bimanual_mid_offset := Vector3.ZERO
var _face_orbit_timer := 0.0
var _tile_trigger_consumed: Array[bool] = [false, false]


func _ready() -> void:
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_build_chassis()
	_rebuild_tiles()
	_sync_colliders_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_cancel_drag()


func set_entries(entries: Array) -> void:
	_entries.clear()
	for e_v in entries:
		if e_v is Dictionary:
			_entries.append((e_v as Dictionary).duplicate(true))
	if _chassis_root != null:
		_rebuild_tiles()
		_sync_colliders_enabled()


func set_space_mode_label(mode_text: String) -> void:
	_space_status_text = mode_text
	if _status_label != null and is_instance_valid(_status_label):
		_status_label.text = mode_text


func set_show_advanced(enabled: bool) -> void:
	if _show_advanced == enabled:
		return
	_show_advanced = enabled
	advanced_toggled.emit(_show_advanced)


func is_show_advanced() -> bool:
	return _show_advanced


func _build_chassis() -> void:
	if _chassis_root != null:
		return
	_chassis_root = Node3D.new()
	_chassis_root.name = "LauncherChassis"
	add_child(_chassis_root)

	_border_mesh = MeshInstance3D.new()
	_border_mesh.name = "GlassBorder"
	_border_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var b_mat := StandardMaterial3D.new()
	b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	b_mat.albedo_color = BORDER_COLOR
	b_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_border_mesh.material_override = b_mat
	_chassis_root.add_child(_border_mesh)

	_backplate_mesh = MeshInstance3D.new()
	_backplate_mesh.name = "GlassBackplate"
	_backplate_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var p_mat := StandardMaterial3D.new()
	p_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p_mat.albedo_color = BACKPLATE_COLOR
	p_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_backplate_mesh.material_override = p_mat
	_chassis_root.add_child(_backplate_mesh)

	_header_label = Label3D.new()
	_header_label.name = "HeaderTitle"
	_header_label.text = "Menú"
	_header_label.font_size = 46
	_header_label.pixel_size = 0.00052
	_header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header_label.modulate = Color(0.96, 0.98, 1.0, 0.96)
	_header_label.outline_size = 4
	_header_label.outline_modulate = Color(0.02, 0.03, 0.06, 0.70)
	_header_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chassis_root.add_child(_header_label)

	_status_label = Label3D.new()
	_status_label.name = "SpaceStatus"
	_status_label.text = _space_status_text
	_status_label.font_size = 28
	_status_label.pixel_size = 0.00046
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.modulate = Color(0.68, 0.84, 0.98, 0.90)
	_status_label.outline_size = 3
	_status_label.outline_modulate = Color(0.02, 0.03, 0.06, 0.65)
	_status_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chassis_root.add_child(_status_label)

	_update_chassis_geometry(4)


func _update_chassis_geometry(rows: int) -> void:
	var r_count: int = maxi(rows, 1)
	var grid_w: float = float(COLS) * TILE_W + float(COLS - 1) * GAP_X
	var grid_h: float = float(r_count) * TILE_H + float(maxi(r_count - 1, 0)) * GAP_Y
	_panel_width = grid_w + PAD_X * 2.0
	_panel_height = HEADER_H + grid_h + PAD_Y * 2.0

	if _backplate_mesh != null:
		var box := BoxMesh.new()
		box.size = Vector3(_panel_width, _panel_height, BACKPLATE_D)
		_backplate_mesh.mesh = box
		_backplate_mesh.position = Vector3(0.0, 0.0, -BACKPLATE_D * 0.5 - 0.002)
	if _border_mesh != null:
		var bq := QuadMesh.new()
		bq.size = Vector2(_panel_width + 0.008, _panel_height + 0.008)
		_border_mesh.mesh = bq
		_border_mesh.position = Vector3(0.0, 0.0, -BACKPLATE_D - 0.004)
	var header_y: float = _panel_height * 0.5 - PAD_Y - HEADER_H * 0.38
	if _header_label != null:
		_header_label.position = Vector3(-_panel_width * 0.5 + PAD_X + 0.004, header_y, 0.006)
	if _status_label != null:
		_status_label.position = Vector3(-0.02, header_y, 0.006)

	var bar_w: float = clampf(_panel_width * 0.34, 0.22, 0.30)
	var chrome := get_surface_chrome()
	chrome.attach(
		self,
		Vector3(0.0, -_panel_height * 0.5 - 0.044, 0.012),
		bar_w,
		bar_w + 0.08,
		true,
		0.0075,
		0.042
	)
	chrome.root.name = "GrabBar"


func _rebuild_tiles() -> void:
	if _chassis_root == null:
		return
	if _tiles_root != null and is_instance_valid(_tiles_root):
		for old_rec in _tile_records:
			var old_area: Area3D = old_rec.get("area") as Area3D
			if old_area != null and is_instance_valid(old_area):
				old_area.collision_layer = 0
				old_area.monitorable = false
		if _tiles_root.get_parent() != null:
			_tiles_root.get_parent().remove_child(_tiles_root)
		_tiles_root.queue_free()
	_tiles_root = null
	_tile_records.clear()
	_hover_id = ""

	_tiles_root = Node3D.new()
	_tiles_root.name = "LauncherTiles"
	_chassis_root.add_child(_tiles_root)

	var count: int = _entries.size()
	var rows: int = int(ceil(float(maxi(count, 1)) / float(COLS)))
	_update_chassis_geometry(rows)

	# Header "Avanzado" toggle button on the top-right corner of the chassis
	var header_y: float = _panel_height * 0.5 - PAD_Y - HEADER_H * 0.38
	var adv_w: float = 0.165
	var adv_h: float = 0.040
	var adv_pos := Vector3(_panel_width * 0.5 - PAD_X - adv_w * 0.5, header_y, TILE_D * 0.5 + 0.002)
	_create_tile_box(
		ADVANCED_TOGGLE_ID,
		"Avanzado",
		"",
		TILE_ADV_ON_COLOR if _show_advanced else TILE_ADV_OFF_COLOR,
		adv_pos,
		Vector2(adv_w, adv_h),
		32
	)

	var grid_w: float = float(COLS) * TILE_W + float(COLS - 1) * GAP_X
	var origin_x: float = -(grid_w - TILE_W) * 0.5
	var top_y: float = _panel_height * 0.5 - PAD_Y - HEADER_H - TILE_H * 0.5
	var idx: int = 0
	for entry in _entries:
		var col: int = idx % COLS
		var row: int = idx / COLS
		var pos := Vector3(
			origin_x + float(col) * (TILE_W + GAP_X),
			top_y - float(row) * (TILE_H + GAP_Y),
			TILE_D * 0.5 + 0.002
		)
		var entry_id: String = String(entry.get("id", ""))
		if entry_id.is_empty():
			idx += 1
			continue
		var is_open: bool = bool(entry.get("open", false))
		var kind: String = String(entry.get("kind", "Ventana"))
		var base_color := TILE_WINDOW_COLOR
		if kind == "Volumen":
			base_color = TILE_VOLUME_COLOR
		elif kind == "Espacio":
			base_color = TILE_SPACE_COLOR
		if is_open:
			base_color = TILE_OPEN_COLOR
		var open_label := "abierto"
		if kind == "Ventana":
			open_label = "abierta"
		var sub_text: String = ("%s %s" % [kind, open_label]) if is_open else kind
		_create_tile_box(
			entry_id,
			String(entry.get("title", entry_id)),
			sub_text,
			base_color,
			pos,
			Vector2(TILE_W, TILE_H),
			42
		)
		idx += 1


func _create_tile_box(
	entry_id: String,
	title: String,
	subtitle: String,
	base_color: Color,
	pos: Vector3,
	tile_size: Vector2,
	title_font_px: int
) -> void:
	var tile := MeshInstance3D.new()
	tile.name = "Tile_" + entry_id
	var box := BoxMesh.new()
	box.size = Vector3(tile_size.x, tile_size.y, TILE_D)
	tile.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = base_color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tile.material_override = mat
	tile.position = pos
	tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tiles_root.add_child(tile)

	var label := Label3D.new()
	label.name = "Label"
	label.text = title
	label.font_size = title_font_px
	label.pixel_size = 0.00046
	label.modulate = Color(0.96, 0.98, 1.0, 0.98)
	label.outline_size = 4
	label.outline_modulate = Color(0.02, 0.03, 0.06, 0.78)
	label.position = Vector3(0.0, 0.011 if not subtitle.is_empty() else 0.0, TILE_D * 0.5 + 0.003)
	label.no_depth_test = false
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile.add_child(label)

	if not subtitle.is_empty():
		var kind_label := Label3D.new()
		kind_label.name = "Subtitle"
		kind_label.text = subtitle
		kind_label.font_size = 24
		kind_label.pixel_size = 0.00038
		kind_label.modulate = Color(0.76, 0.85, 0.96, 0.88)
		kind_label.outline_size = 2
		kind_label.outline_modulate = Color(0.02, 0.03, 0.06, 0.70)
		kind_label.position = Vector3(0.0, -tile_size.y * 0.25, TILE_D * 0.5 + 0.003)
		kind_label.no_depth_test = false
		kind_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tile.add_child(kind_label)

	var area := Area3D.new()
	area.name = "TileCollider_" + entry_id
	area.collision_layer = GRAB_COLLISION_LAYER
	area.collision_mask = 0
	area.monitorable = true
	area.monitoring = false
	area.position = pos
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	# Taller hit area (same visual tile) keeps the 3 deg target budget at MIN_SCALE.
	shape.size = Vector3(tile_size.x, tile_size.y * TILE_HIT_SCALE_Y, TILE_D + 0.014)
	shape_node.shape = shape
	area.add_child(shape_node)
	_tiles_root.add_child(area)

	_tile_records.append({
		"id": entry_id,
		"title": title,
		"mesh": tile,
		"material": mat,
		"area": area,
		"base_color": base_color,
		"base_pos": pos,
	})


func _sync_colliders_enabled() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	get_surface_chrome().set_colliders_enabled(active)
	for rec in _tile_records:
		var area: Area3D = rec.get("area") as Area3D
		if area != null and is_instance_valid(area):
			area.collision_layer = GRAB_COLLISION_LAYER if active else 0
			area.monitorable = active


func _process(delta: float) -> void:
	if not visible or _chassis_root == null:
		return
	if not is_visible_in_tree():
		_cancel_drag()
		return
	_update_idle_facing(delta)
	if _xr_manager == null:
		return
	var chrome_state: Dictionary = get_surface_chrome().update_interaction(_xr_manager, self, _dragging, false)
	if bool(chrome_state.get("close_requested", false)):
		_cancel_drag()
		SpatialAudioScript.play_click(get_tree(), global_position)
		visible = false
		close_requested.emit()
		return
	_process_drag(delta)
	if not _dragging:
		_update_tile_interaction()


func _update_idle_facing(delta: float) -> void:
	if not auto_face_user or _dragging:
		return
	var cam := FaceUserScript.camera_for(self)
	if cam == null:
		return
	FaceUserScript.smooth_yaw(self, cam, delta, FaceUserScript.DEFAULT_FOLLOW_SPEED)
	_face_orbit_timer = FaceUserScript.keep_in_view(self, cam, delta, _face_orbit_timer, false)


func _update_tile_interaction() -> void:
	if get_world_3d() == null:
		return
	var space := get_world_3d().direct_space_state
	var hovered_id := ""
	var clicked_id := ""
	for hand: int in [0, 1]:
		if not _xr_manager.has_valid_aim(hand):
			if not _xr_manager.is_trigger_pressed(hand):
				_tile_trigger_consumed[hand] = false
			continue
		if _xr_manager.is_using_bare_hand(hand):
			if _xr_manager.has_method("is_hand_pointer_armed") and not bool(_xr_manager.call("is_hand_pointer_armed", hand)):
				if not _xr_manager.is_trigger_pressed(hand):
					_tile_trigger_consumed[hand] = false
				continue
		var origin: Vector3 = _xr_manager.get_aim_origin(hand)
		var dir: Vector3 = _xr_manager.get_aim_direction(hand)
		if dir.length_squared() < 0.0001:
			continue
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 6.0, GRAB_COLLISION_LAYER)
		query.collide_with_areas = true
		query.collide_with_bodies = false
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			if not _xr_manager.is_trigger_pressed(hand):
				_tile_trigger_consumed[hand] = false
			continue
		var collider: Object = hit.get("collider")
		var matched_id := ""
		for rec in _tile_records:
			if rec.get("area") == collider:
				matched_id = String(rec.get("id", ""))
				break
		if matched_id.is_empty():
			if not _xr_manager.is_trigger_pressed(hand):
				_tile_trigger_consumed[hand] = false
			continue
		hovered_id = matched_id
		if _xr_manager.has_method("set_hovered_collider_node"):
			_xr_manager.call(
				"set_hovered_collider_node",
				hand,
				collider,
				hit.get("position", global_position) as Vector3,
				hit.get("normal", Vector3.UP) as Vector3
			)
		if _xr_manager.is_trigger_just_pressed(hand) and not _tile_trigger_consumed[hand]:
			_tile_trigger_consumed[hand] = true
			clicked_id = matched_id
			break
		elif not _xr_manager.is_trigger_pressed(hand):
			_tile_trigger_consumed[hand] = false

	if hovered_id != _hover_id:
		_hover_id = hovered_id
		_refresh_tile_visuals()
		if not _hover_id.is_empty():
			SpatialAudioScript.play_hover_tick(get_tree(), global_position)
	if not clicked_id.is_empty():
		SpatialAudioScript.play_click(get_tree(), global_position)
		if clicked_id == ADVANCED_TOGGLE_ID:
			set_show_advanced(not _show_advanced)
		else:
			entry_activated.emit(clicked_id)


func _refresh_tile_visuals() -> void:
	for rec in _tile_records:
		var mat: StandardMaterial3D = rec.get("material") as StandardMaterial3D
		var mesh_node: MeshInstance3D = rec.get("mesh") as MeshInstance3D
		var base_pos: Vector3 = rec.get("base_pos", Vector3.ZERO) as Vector3
		var base: Color = rec.get("base_color", TILE_WINDOW_COLOR) as Color
		var is_hov: bool = String(rec.get("id", "")) == _hover_id
		if mat != null:
			if is_hov:
				mat.albedo_color = Color(minf(base.r + 0.24, 1.0), minf(base.g + 0.24, 1.0), minf(base.b + 0.24, 1.0), 0.99)
			else:
				mat.albedo_color = base
		if mesh_node != null and is_instance_valid(mesh_node):
			mesh_node.position = base_pos + (Vector3(0.0, 0.0, 0.012) if is_hov else Vector3.ZERO)


# --- GrabBar 1-hand drag & 2-hand bimanual scale/rotate --------------------

func _process_drag(delta: float) -> void:
	if not _dragging:
		for hand: int in [0, 1]:
			if _try_start_grab(hand):
				return
		return

	if _second_hand >= 0:
		var p_ok := _is_hand_holding(_dragging_hand, _use_pinch)
		var s_ok := _is_hand_holding(_second_hand, _second_use_pinch)
		if not p_ok and not s_ok:
			_end_drag()
			return
		if not p_ok and s_ok:
			_release_hand_claim(_dragging_hand, _use_pinch)
			_dragging_hand = _second_hand
			_use_pinch = _second_use_pinch
			_second_hand = -1
			_second_use_pinch = false
		elif p_ok and not s_ok:
			_release_hand_claim(_second_hand, _second_use_pinch)
			_second_hand = -1
			_second_use_pinch = false
		else:
			_update_bimanual()
			return

	if not _is_hand_holding(_dragging_hand, _use_pinch):
		_end_drag()
		return

	var other: int = 1 - _dragging_hand
	if _xr_manager.can_claim_grip(other, self):
		var gh := _hit_grab_bar(other)
		if not gh.is_empty() and _xr_manager.claim_grip(other, self):
			_attach_second_hand(other, false, bool(gh.get("direct", false)))
			return
	if _xr_manager.is_using_bare_hand(other) and _xr_manager.can_claim_pinch(other, self):
		var ph := _hit_grab_bar(other)
		if not ph.is_empty() and _xr_manager.claim_pinch(other, self):
			_attach_second_hand(other, true, bool(ph.get("direct", false)))
			return

	_update_single_drag(delta)


func _hit_grab_bar(hand: int) -> Dictionary:
	return get_surface_chrome().hit_grab_bar(_xr_manager, hand, self, false, 0.012, 0.036, 0.048)


func _try_start_grab(hand: int) -> bool:
	if _pending_pinch_hand >= 0:
		if hand != _pending_pinch_hand:
			return false
		if not _xr_manager.is_trigger_pressed(hand):
			_pending_pinch_hand = -1
			return false
		var cur_pt: Vector3 = _hand_or_ray_point(hand, _pending_pinch_direct, _pending_pinch_depth)
		if cur_pt.distance_to(_pending_pinch_start) >= PINCH_DRAG_THRESHOLD and _xr_manager.can_claim_pinch(hand, self):
			if _xr_manager.claim_pinch(hand, self):
				var p_hit := {"position": _pending_pinch_hit, "direct": _pending_pinch_direct}
				_pending_pinch_hand = -1
				_start_drag(hand, p_hit, _pending_pinch_direct, true)
				return true
		return false

	if _xr_manager.is_using_bare_hand(hand) and _xr_manager.can_claim_pinch_press(hand, self):
		var bar_hit := _hit_grab_bar(hand)
		if not bar_hit.is_empty():
			var p_direct: bool = bool(bar_hit.get("direct", false))
			var p_pos: Vector3 = bar_hit.get("position", global_position) as Vector3
			_pending_pinch_hand = hand
			_pending_pinch_direct = p_direct
			_pending_pinch_hit = p_pos
			_pending_pinch_depth = 0.0 if p_direct else maxf(_xr_manager.get_aim_origin(hand).distance_to(p_pos), 0.25)
			_pending_pinch_start = _hand_or_ray_point(hand, p_direct, _pending_pinch_depth)
			return false

	if _xr_manager.can_claim_grip_press(hand, self):
		var hit := _hit_grab_bar(hand)
		if not hit.is_empty() and _xr_manager.claim_grip(hand, self):
			_pending_pinch_hand = -1
			_start_drag(hand, hit, bool(hit.get("direct", false)), false)
			return true
	return false


func _start_drag(hand: int, hit: Dictionary, direct: bool, use_pinch: bool) -> void:
	var hit_pos: Vector3 = hit.get("position", global_position) as Vector3
	_dragging = true
	_dragging_hand = hand
	_second_hand = -1
	_direct_grab = direct
	_use_pinch = use_pinch
	_drag_depth = 0.0 if direct else maxf(_xr_manager.get_aim_origin(hand).distance_to(hit_pos), 0.30)
	_reel_start_depth = _drag_depth
	_drag_offset = global_position - hit_pos
	_single_drag_unlocked = direct or use_pinch
	_single_drag_start_point = _hand_or_ray_point(hand, direct, _drag_depth)
	var cam := FaceUserScript.camera_for(self)
	_drag_start_hand_dist = cam.global_position.distance_to(_xr_manager.get_aim_origin(hand)) if cam != null else 0.0
	SpatialAudioScript.play_grab(get_tree(), global_position)


func _update_single_drag(delta: float) -> void:
	if not _direct_grab and _xr_manager.is_physical_controller_active(_dragging_hand):
		var stick: Vector2 = _xr_manager.get_thumbstick(_dragging_hand)
		if absf(stick.y) > 0.2:
			_drag_depth = clampf(_drag_depth + stick.y * delta * 1.6, 0.55, 2.8)
			_reel_start_depth = _drag_depth
	elif not _direct_grab and _xr_manager.is_using_bare_hand(_dragging_hand):
		var cam := FaceUserScript.camera_for(self)
		if cam != null and _drag_start_hand_dist > 0.0:
			var cur_dist: float = cam.global_position.distance_to(_xr_manager.get_aim_origin(_dragging_hand))
			_drag_depth = ManipulationMathScript.compute_nonlinear_reel_depth(_reel_start_depth, cur_dist - _drag_start_hand_dist, 0.55, 2.8, 1.6)
	var pt: Vector3 = _hand_or_ray_point(_dragging_hand, _direct_grab, _drag_depth)
	if pt == Vector3.ZERO:
		return
	if not _single_drag_unlocked:
		if pt.distance_to(_single_drag_start_point) < SINGLE_DRAG_DEADZONE_M:
			return
		_single_drag_unlocked = true
		_drag_offset = global_position - pt
	var target: Vector3 = pt + _drag_offset
	global_position = global_position.lerp(target, clampf(1.0 - exp(-18.0 * delta), 0.0, 1.0))
	var cam_face := FaceUserScript.camera_for(self)
	if cam_face != null:
		FaceUserScript.smooth_yaw(self, cam_face, delta, 6.0)


func _attach_second_hand(hand: int, use_pinch: bool, direct: bool = false) -> void:
	_second_hand = hand
	_second_use_pinch = use_pinch
	_second_direct = direct
	var pa := _hand_or_ray_point(_dragging_hand, _direct_grab, _drag_depth)
	var pb := _hand_or_ray_point(_second_hand, _second_direct, _drag_depth)
	_bimanual_start_dist = maxf(pa.distance_to(pb), 0.08)
	_bimanual_start_angle = atan2(pa.x - pb.x, pa.z - pb.z)
	_bimanual_start_scale = scale
	_bimanual_start_rot = rotation.y
	_bimanual_mid_offset = global_position - (pa + pb) * 0.5


func _update_bimanual() -> void:
	var pa := _hand_or_ray_point(_dragging_hand, _direct_grab, _drag_depth)
	var pb := _hand_or_ray_point(_second_hand, _second_direct, _drag_depth)
	var dist := pa.distance_to(pb)
	if dist < 0.08:
		return
	var ratio := clampf(dist / maxf(_bimanual_start_dist, 0.08), MIN_SCALE, MAX_SCALE)
	var s := clampf(_bimanual_start_scale.x * ratio, MIN_SCALE, MAX_SCALE)
	scale = Vector3(s, s, s)
	var ang := atan2(pa.x - pb.x, pa.z - pb.z)
	rotation.y = _bimanual_start_rot + wrapf(ang - _bimanual_start_angle, -PI, PI)
	global_position = ((pa + pb) * 0.5) + _bimanual_mid_offset


func _end_drag() -> void:
	_release_hand_claim(_dragging_hand, _use_pinch)
	_release_hand_claim(_second_hand, _second_use_pinch)
	_dragging = false
	_dragging_hand = -1
	_second_hand = -1
	_direct_grab = false
	_use_pinch = false
	_second_use_pinch = false
	_pending_pinch_hand = -1
	SpatialAudioScript.play_release(get_tree(), global_position)
	drag_ended.emit()


func _cancel_drag() -> void:
	if _dragging:
		_end_drag()
	_pending_pinch_hand = -1


func _is_hand_holding(hand: int, use_pinch: bool) -> bool:
	if _xr_manager == null or hand < 0 or hand > 1:
		return false
	return _xr_manager.is_trigger_pressed(hand) if use_pinch else _xr_manager.is_grip_pressed(hand)


func _release_hand_claim(hand: int, use_pinch: bool) -> void:
	if _xr_manager == null or hand < 0:
		return
	if use_pinch:
		_xr_manager.release_pinch(hand, self)
	else:
		_xr_manager.release_grip(hand, self)


func _hand_or_ray_point(hand: int, direct: bool, depth: float) -> Vector3:
	if _xr_manager == null:
		return global_position
	if direct and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	var origin: Vector3 = _xr_manager.get_aim_origin(hand)
	var dir: Vector3 = _xr_manager.get_aim_direction(hand)
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * maxf(depth, 0.30)
	return origin


func get_tile_count() -> int:
	# Exclude the header Avanzado toggle pill from app tile count.
	var count := 0
	for rec in _tile_records:
		if String(rec.get("id", "")) != ADVANCED_TOGGLE_ID:
			count += 1
	return count


func get_tile_titles() -> Array[String]:
	var out: Array[String] = []
	for rec in _tile_records:
		if String(rec.get("id", "")) != ADVANCED_TOGGLE_ID:
			out.append(String(rec.get("title", "")))
	return out


# --- PICO ergonomics ---------------------------------------------------------

## Angular height (degrees) of a visual tile at [param scale_override]
## (defaults to the current volume scale) at the reference distance.
func get_tile_angular_height_deg(scale_override: float = -1.0) -> float:
	var s: float = scale.y if scale_override < 0.0 else scale_override
	var metrics: Dictionary = PicoErgonomicsScript.launcher_tile_metrics(
		s, TILE_W, TILE_H, ERGONOMIC_REFERENCE_DISTANCE_M, TILE_HIT_SCALE_Y
	)
	return float(metrics.get("angle_h_deg", 0.0))


## Angular height (degrees) of the (taller) tile hit area at [param scale_override].
func get_tile_hit_angular_height_deg(scale_override: float = -1.0) -> float:
	var s: float = scale.y if scale_override < 0.0 else scale_override
	var metrics: Dictionary = PicoErgonomicsScript.launcher_tile_metrics(
		s, TILE_W, TILE_H, ERGONOMIC_REFERENCE_DISTANCE_M, TILE_HIT_SCALE_Y
	)
	return float(metrics.get("hit_angle_h_deg", 0.0))


## Full ergonomic snapshot for tests/telemetry: current and minimum-scale tile
## angles plus the chassis panel FOV classification.
func get_ergonomics_report() -> Dictionary:
	var s: float = maxf(scale.y, 0.01)
	var current: Dictionary = PicoErgonomicsScript.launcher_tile_metrics(
		s, TILE_W, TILE_H, ERGONOMIC_REFERENCE_DISTANCE_M, TILE_HIT_SCALE_Y
	)
	var min_metrics: Dictionary = PicoErgonomicsScript.launcher_tile_metrics(
		MIN_SCALE, TILE_W, TILE_H, ERGONOMIC_REFERENCE_DISTANCE_M, TILE_HIT_SCALE_Y
	)
	var panel: Dictionary = PicoErgonomicsScript.panel_metrics(
		Vector2(_panel_width, _panel_height), ERGONOMIC_REFERENCE_DISTANCE_M
	)
	return {
		"min_scale": MIN_SCALE,
		"max_scale": MAX_SCALE,
		"current_scale": s,
		"reference_distance_m": ERGONOMIC_REFERENCE_DISTANCE_M,
		"tile_hit_scale_y": TILE_HIT_SCALE_Y,
		"current": current,
		"min_scale_metrics": min_metrics,
		"min_scale_visual_ok": bool(min_metrics.get("visual_ok", false)),
		"min_scale_hit_ok": bool(min_metrics.get("hit_ok", false)),
		"panel": panel,
	}

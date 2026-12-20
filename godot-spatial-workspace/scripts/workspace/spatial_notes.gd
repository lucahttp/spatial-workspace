class_name SpatialNote
extends Node3D
## Anchored spatial note: a small frosted visionOS glass card that carries a
## short text in the 3D workspace.
##
## The node is fully self-contained (no preloaded scripts, no external assets),
## so it can be spawned at runtime from any scene. Notes wear a compact bottom
## GrabBar (GrabBarCollider) + CloseOrb (CloseOrbCollider): pinch/grip the bar
## or grip the note body to move it; bare-hand pinch on the face never drags.

signal note_moved(note: Node3D)

const FaceUserScript := preload("res://scripts/xr/spatial_face_user.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const NOTE_WIDTH := 0.24
const NOTE_HEIGHT := 0.18
const DIRECT_GRAB_RADIUS := 0.14
const BORDER_SIZE := 0.012
const LABEL_DEPTH_OFFSET := 0.0015
const LABEL_WIDTH_PX := 220.0
const LABEL_FONT_SIZE := 64
const LABEL_PIXEL_SIZE := 0.0009
const LABEL_OUTLINE_SIZE := 5
const LABEL_TEXT_COLOR := Color(0.96, 0.97, 0.99, 0.96)
const LABEL_OUTLINE_COLOR := Color(0.05, 0.06, 0.08, 0.55)

const NOTE_GLASS_BASE := Color(0.11, 0.12, 0.15)
const NOTE_GLASS_TINT_MIX := 0.38
const NOTE_GLASS_ALPHA := 0.88
const NOTE_BORDER_COLOR := Color(0.95, 0.97, 1.0, 0.28)
const NOTE_BORDER_ACTIVE := Color(0.88, 0.93, 1.0, 0.74)

const GRAB_BAR_WIDTH := 0.16
const GRAB_BAR_POSITION := Vector3(0.0, -NOTE_HEIGHT * 0.5 - 0.028, 0.016)
const CLOSE_ORB_OFFSET := Vector3(-0.108, 0.0, 0.0)
const GRAB_BAR_COLOR_IDLE := Color(0.95, 0.96, 0.98, 0.56)
const GRAB_BAR_COLOR_HOVER := Color(0.95, 0.96, 0.98, 0.88)
const GRAB_BAR_COLOR_DRAG := Color(0.95, 0.96, 0.98, 1.0)
const CLOSE_ORB_COLOR_IDLE := Color(0.92, 0.94, 0.98, 0.34)
const CLOSE_ORB_COLOR_HOVER := Color(0.96, 0.42, 0.44, 0.88)

# Magnetic surface snap for notes: same dwell/hysteresis semantics as panels.
const SNAP_CAPTURE_M := 0.10
const SNAP_DETACH_M := 0.22
const SNAP_DWELL_SEC := 0.15
const SNAP_OFFSET_M := 0.018
const SNAP_DETACH_ANGLE_DEG := 30.0

@export var note_text: String = "":
	set(value):
		note_text = value
		_refresh_text()

@export var note_color: Color = Color("#fef3c7"):
	set(value):
		note_color = value
		_refresh_material()

const PINCH_DRAG_THRESHOLD_M := 0.024
const SINGLE_DRAG_DEADZONE_M := 0.024

var _card: MeshInstance3D
var _card_material: StandardMaterial3D
var _border: MeshInstance3D
var _border_material: StandardMaterial3D
var _label: Label3D
var _anchor: Node3D
var _collider: Area3D
var _xr_manager: Node = null
var _dragging := false
var _drag_hand := -1
var _drag_depth := 0.0
var _drag_offset := Vector3.ZERO
var _direct_grab := false
var _drag_via_pinch := false
var _pending_pinch_hand: int = -1
var _pending_pinch_start := Vector3.ZERO
var _pending_pinch_hit := {}
var _pending_pinch_direct := false
var _pending_pinch_depth := 0.0
var _single_drag_unlocked := false
var _single_drag_start_point := Vector3.ZERO
var _trigger_consumed: Array[bool] = [false, false]
var _close_consumed: Array[bool] = [false, false]

var _grab_bar_root: Node3D
var _grab_bar_mesh: MeshInstance3D
var _grab_bar_mat: StandardMaterial3D
var _grab_bar_area: Area3D
var _grab_bar_hovered := false
var _close_orb_mesh: MeshInstance3D
var _close_orb_mat: StandardMaterial3D
var _close_orb_area: Area3D
var _close_orb_hovered := false

var _face_orbit_timer := 0.0
var _surface_locked := false
var _snap_candidate := false
var _snap_dwell_timer := 0.0
var _snap_sound_armed := true
var _snap_suppress_until_ms := 0
var _locked_surface_pos := Vector3.ZERO
var _locked_surface_normal := Vector3.UP
var _locked_note_pos := Vector3.ZERO
var _locked_yaw := 0.0
var _locked_grab_dir := Vector3.ZERO


func _ready() -> void:
	_setup_card()
	_setup_label()
	_setup_collider()
	_setup_grab_bar()
	_refresh_material()
	_sync_collider_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_collider_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_cancel_note_drag()
			if _dragging:
				_dragging = false
				_highlight_border(false)


func _cancel_note_drag() -> void:
	var xr := _get_xr_manager()
	if _dragging and xr != null and _drag_hand >= 0:
		xr.call("release_pinch" if _drag_via_pinch else "release_grip", _drag_hand, self)
	_dragging = false
	_drag_hand = -1
	_direct_grab = false
	_drag_via_pinch = false
	_pending_pinch_hand = -1
	_pending_pinch_hit = {}
	_single_drag_unlocked = false
	_highlight_border(false)


func _sync_collider_enabled() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _collider != null and is_instance_valid(_collider):
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active
	if _grab_bar_area != null and is_instance_valid(_grab_bar_area):
		_grab_bar_area.collision_layer = 2 if active else 0
		_grab_bar_area.monitorable = active
	if _close_orb_area != null and is_instance_valid(_close_orb_area):
		_close_orb_area.collision_layer = 2 if active else 0
		_close_orb_area.monitorable = active


func _setup_collider() -> void:
	_collider = Area3D.new()
	_collider.name = "NoteCollider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(NOTE_WIDTH, NOTE_HEIGHT, 0.03)
	shape.shape = box
	_collider.add_child(shape)
	add_child(_collider)


func _make_unshaded_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat


func _setup_grab_bar() -> void:
	_grab_bar_root = Node3D.new()
	_grab_bar_root.name = "GrabBar"
	_grab_bar_root.position = GRAB_BAR_POSITION
	add_child(_grab_bar_root)

	_grab_bar_mesh = MeshInstance3D.new()
	_grab_bar_mesh.name = "GrabBarPill"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.006
	capsule.height = GRAB_BAR_WIDTH
	capsule.radial_segments = 12
	capsule.rings = 4
	_grab_bar_mesh.mesh = capsule
	_grab_bar_mesh.rotation = Vector3(0.0, 0.0, PI * 0.5)
	_grab_bar_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grab_bar_mat = _make_unshaded_mat(GRAB_BAR_COLOR_IDLE)
	_grab_bar_mesh.material_override = _grab_bar_mat
	_grab_bar_root.add_child(_grab_bar_mesh)

	_grab_bar_area = Area3D.new()
	_grab_bar_area.name = "GrabBarCollider"
	_grab_bar_area.collision_layer = 2
	_grab_bar_area.collision_mask = 0
	_grab_bar_area.monitorable = true
	_grab_bar_area.monitoring = false
	var bar_shape := CollisionShape3D.new()
	var bar_box := BoxShape3D.new()
	bar_box.size = Vector3(GRAB_BAR_WIDTH + 0.02, 0.034, 0.034)
	bar_shape.shape = bar_box
	_grab_bar_area.add_child(bar_shape)
	_grab_bar_root.add_child(_grab_bar_area)

	_close_orb_mesh = MeshInstance3D.new()
	_close_orb_mesh.name = "CloseOrb"
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.012
	sphere_mesh.height = 0.024
	sphere_mesh.radial_segments = 16
	sphere_mesh.rings = 8
	_close_orb_mesh.mesh = sphere_mesh
	_close_orb_mesh.position = CLOSE_ORB_OFFSET
	_close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)
	_close_orb_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_close_orb_mat = _make_unshaded_mat(CLOSE_ORB_COLOR_IDLE)
	_close_orb_mesh.material_override = _close_orb_mat
	_grab_bar_root.add_child(_close_orb_mesh)

	var glyph := Label3D.new()
	glyph.name = "CloseGlyph"
	glyph.text = "x"
	glyph.font_size = 24
	glyph.pixel_size = 0.00045
	glyph.position = CLOSE_ORB_OFFSET + Vector3(0.0, 0.0, 0.007)
	glyph.modulate = Color(0.96, 0.98, 1.0, 0.94)
	glyph.outline_size = 0
	glyph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grab_bar_root.add_child(glyph)

	_close_orb_area = Area3D.new()
	_close_orb_area.name = "CloseOrbCollider"
	_close_orb_area.position = CLOSE_ORB_OFFSET
	_close_orb_area.collision_layer = 2
	_close_orb_area.collision_mask = 0
	_close_orb_area.monitorable = true
	_close_orb_area.monitoring = false
	var orb_shape := CollisionShape3D.new()
	var orb_box := BoxShape3D.new()
	orb_box.size = Vector3(0.038, 0.038, 0.032)
	orb_shape.shape = orb_box
	_close_orb_area.add_child(orb_shape)
	_grab_bar_root.add_child(_close_orb_area)
	_update_grab_bar_visuals()


func _update_grab_bar_visuals() -> void:
	if _grab_bar_mat != null:
		if _dragging:
			_grab_bar_mat.albedo_color = GRAB_BAR_COLOR_DRAG
		elif _grab_bar_hovered:
			_grab_bar_mat.albedo_color = GRAB_BAR_COLOR_HOVER
		else:
			_grab_bar_mat.albedo_color = GRAB_BAR_COLOR_IDLE
	if _close_orb_mat != null:
		_close_orb_mat.albedo_color = CLOSE_ORB_COLOR_HOVER if _close_orb_hovered else CLOSE_ORB_COLOR_IDLE


func _is_hand_over_ui_surface(xr: Node, hand: int) -> bool:
	if xr != null and xr.has_method("is_hand_over_ui_surface"):
		return bool(xr.call("is_hand_over_ui_surface", hand))
	return false


func _hit_on_grab_bar(xr: Node, hand: int) -> Dictionary:
	if _grab_bar_root == null or xr == null:
		return {}
	var half_x: float = GRAB_BAR_WIDTH * 0.5 + 0.01
	if xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				var local_g: Vector3 = _grab_bar_root.to_local(gp)
				if absf(local_g.x) <= half_x and absf(local_g.y) <= 0.032 and absf(local_g.z) <= 0.046:
					return {"position": gp, "direct": true, "depth": 0.0}
	if xr.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = xr.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			var local_t: Vector3 = _grab_bar_root.to_local(tip_pos)
			if absf(local_t.x) <= half_x and absf(local_t.y) <= 0.032 and absf(local_t.z) <= 0.046:
				return {"position": tip_pos, "direct": true, "depth": 0.0}
	if _grab_bar_area == null or get_world_3d() == null:
		return {}
	if not xr.has_method("get_aim_origin") or not xr.has_method("get_aim_direction"):
		return {}
	var origin: Vector3 = xr.call("get_aim_origin", hand)
	var dir: Vector3 = xr.call("get_aim_direction", hand)
	if dir.length_squared() < 0.0001:
		return {}
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.get("collider") == _grab_bar_area:
		var hp: Vector3 = hit["position"] as Vector3
		return {"position": hp, "direct": false, "depth": origin.distance_to(hp)}
	return {}


func _hit_on_close_orb(xr: Node, hand: int) -> bool:
	if _close_orb_mesh == null or xr == null:
		return false
	# Ray only: no fingertip-proximity clicks.
	if _close_orb_area != null and get_world_3d() != null:
		if xr.has_method("get_aim_origin") and xr.has_method("get_aim_direction"):
			var origin: Vector3 = xr.call("get_aim_origin", hand)
			var dir: Vector3 = xr.call("get_aim_direction", hand)
			if dir.length_squared() > 0.0001:
				var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
				q.collide_with_areas = true
				q.collide_with_bodies = false
				var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
				if not hit.is_empty() and hit.get("collider") == _close_orb_area:
					return true
	return false


func _update_grab_bar_and_close(xr: Node) -> bool:
	_grab_bar_hovered = false
	_close_orb_hovered = false
	for hand: int in [0, 1]:
		if not _grab_bar_hovered and not _hit_on_grab_bar(xr, hand).is_empty():
			_grab_bar_hovered = true
		var on_close := _hit_on_close_orb(xr, hand)
		if on_close:
			_close_orb_hovered = true
			var close_armed := true
			if xr.has_method("is_using_bare_hand") and bool(xr.call("is_using_bare_hand", hand)) and xr.has_method("is_hand_pointer_armed"):
				close_armed = bool(xr.call("is_hand_pointer_armed", hand))
			var just: bool = close_armed and (bool(xr.call("is_trigger_just_pressed", hand)) if xr.has_method("is_trigger_just_pressed") else false)
			if just:
				if not _close_consumed[hand] and not _trigger_consumed[hand]:
					_close_consumed[hand] = true
					_trigger_consumed[hand] = true
					_close_note()
					return true
			elif xr.has_method("is_trigger_pressed") and not bool(xr.call("is_trigger_pressed", hand)):
				_close_consumed[hand] = false
		elif xr.has_method("is_trigger_pressed") and not bool(xr.call("is_trigger_pressed", hand)):
			_close_consumed[hand] = false
	_update_grab_bar_visuals()
	return false


func _close_note() -> void:
	_cancel_note_drag()
	visible = false
	_sync_collider_enabled()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# A note snapped to a wall or table pauses SpatialFaceUser: the surface
	# owns its orientation now.
	if not _dragging and not _surface_locked:
		var cam := FaceUserScript.camera_for(self)
		if cam != null:
			FaceUserScript.smooth_yaw(self, cam, delta, FaceUserScript.DEFAULT_FOLLOW_SPEED)
			_face_orbit_timer = FaceUserScript.keep_in_view(self, cam, delta, _face_orbit_timer, has_meta("face_orbit"))
	var xr := _get_xr_manager()
	if xr == null:
		return
	if _update_grab_bar_and_close(xr):
		return
	if not _dragging:
		for hand: int in [0, 1]:
			if xr.has_method("is_trigger_pressed") and not bool(xr.call("is_trigger_pressed", hand)):
				_trigger_consumed[hand] = false
		if _pending_pinch_hand >= 0:
			var ph: int = _pending_pinch_hand
			if not bool(xr.call("is_trigger_pressed", ph)):
				_pending_pinch_hand = -1
				_pending_pinch_hit = {}
				return
			var cur_pt: Vector3 = _current_note_pinch_point(xr, ph, _pending_pinch_direct, _pending_pinch_depth)
			var drag_thresh: float = PINCH_DRAG_THRESHOLD_M
			if xr.has_method("get_pinch_drag_threshold_m"):
				drag_thresh = maxf(PINCH_DRAG_THRESHOLD_M, float(xr.call("get_pinch_drag_threshold_m")))
			if cur_pt.distance_to(_pending_pinch_start) >= drag_thresh and bool(xr.call("can_claim_pinch", ph, self)):
				var pending_hit: Dictionary = _pending_pinch_hit.duplicate()
				if _begin_note_drag(xr, ph, pending_hit, true):
					_pending_pinch_hand = -1
					_pending_pinch_hit = {}
					return
			return
		for hand: int in [0, 1]:
			var via_grip: bool = xr.has_method("can_claim_grip_press") and bool(xr.call("can_claim_grip_press", hand, self))
			if via_grip:
				var bar_hit := _hit_on_grab_bar(xr, hand)
				var grip_hit := bar_hit
				if grip_hit.is_empty() and not _is_hand_over_ui_surface(xr, hand):
					grip_hit = _detect_grip_hit(xr, hand)
				if not grip_hit.is_empty() and _begin_note_drag(xr, hand, grip_hit, false):
					return
			if xr.has_method("can_claim_pinch_press") and bool(xr.call("is_trigger_just_pressed", hand)) and not _trigger_consumed[hand]:
				if not bool(xr.call("can_claim_pinch_press", hand, self)):
					continue
				var pinch_hit := _hit_on_grab_bar(xr, hand)
				if not pinch_hit.is_empty():
					_pending_pinch_hand = hand
					_pending_pinch_hit = pinch_hit
					_pending_pinch_direct = bool(pinch_hit.get("direct", false))
					_pending_pinch_depth = float(pinch_hit.get("depth", 0.0))
					_pending_pinch_start = _current_note_pinch_point(xr, hand, _pending_pinch_direct, _pending_pinch_depth)
					return
		return

	var holding := bool(xr.call("is_trigger_pressed", _drag_hand)) if _drag_via_pinch else bool(xr.call("is_grip_pressed", _drag_hand))
	if not holding:
		xr.call("release_pinch" if _drag_via_pinch else "release_grip", _drag_hand, self)
		_dragging = false
		_drag_hand = -1
		_direct_grab = false
		_drag_via_pinch = false
		_single_drag_unlocked = false
		_highlight_border(false)
		_update_grab_bar_visuals()
		if _snap_candidate or _surface_locked:
			_lock_note_surface()
		else:
			_surface_locked = false
			set_meta("surface_locked", false)
		set_meta("last_explicit_intent_ms", Time.get_ticks_msec())
		note_moved.emit(self)
		return

	var target_pos := global_position
	var raw_point := Vector3.ZERO
	if _direct_grab and xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", _drag_hand)
		if bool(grab_info.get("active", false)):
			raw_point = grab_info["position"] as Vector3
			target_pos = raw_point + _drag_offset
	else:
		var origin: Vector3 = xr.call("get_aim_origin", _drag_hand)
		var dir: Vector3 = xr.call("get_aim_direction", _drag_hand)
		if dir.length_squared() > 0.0001:
			raw_point = origin + dir.normalized() * _drag_depth
			target_pos = raw_point + _drag_offset

	if not _surface_locked and not _single_drag_unlocked and raw_point != Vector3.ZERO:
		if raw_point.distance_to(_single_drag_start_point) < SINGLE_DRAG_DEADZONE_M:
			return
		_single_drag_unlocked = true
		_drag_offset = global_position - raw_point
		target_pos = global_position

	# A locked note stays welded until the drag leaves the detach cone.
	if _surface_locked:
		if not _should_detach_note(target_pos):
			global_position = _locked_note_pos
			rotation.y = _locked_yaw
			return
		_unlock_surface_internal()

	var snapped := false
	if get_world_3d() != null and Time.get_ticks_msec() >= _snap_suppress_until_ms:
		var origin: Vector3 = xr.call("get_aim_origin", _drag_hand)
		var dir: Vector3 = xr.call("get_aim_direction", _drag_hand)
		if dir.length_squared() > 0.0001 and origin != Vector3.ZERO:
			var room_q := PhysicsRayQueryParameters3D.create(origin, target_pos + dir.normalized() * 0.05, 0x0001)
			room_q.collide_with_bodies = true
			room_q.collide_with_areas = false
			var room_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(room_q)
			if not room_hit.is_empty():
				var hp: Vector3 = room_hit["position"]
				var hn: Vector3 = (room_hit["normal"] as Vector3).normalized()
				var is_wall: bool = absf(hn.y) <= 0.5 and (hn.x * hn.x + hn.z * hn.z) > 0.01
				var is_table: bool = hn.y >= 0.85
				var plane_distance: float = absf((target_pos - hp).dot(hn))
				if (is_wall or is_table) and plane_distance <= SNAP_CAPTURE_M:
					_snap_dwell_timer += delta
					if _snap_dwell_timer >= SNAP_DWELL_SEC:
						_snap_candidate = true
						_locked_surface_pos = hp
						_locked_surface_normal = hn
						target_pos = hp + hn * SNAP_OFFSET_M
						if is_wall:
							_locked_yaw = atan2(hn.x, hn.z)
							rotation.y = _locked_yaw
							snapped = true
						else:
							rotation.x = 0.0
							rotation.z = 0.0
						if _snap_sound_armed:
							_snap_sound_armed = false
							_play_snap_sound(target_pos)
				else:
					_reset_snap_candidate()
			else:
				_reset_snap_candidate()

	global_position = target_pos
	if _snap_candidate:
		_locked_note_pos = global_position
		_locked_yaw = rotation.y
	if not snapped:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var to_cam := cam.global_position - global_position
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.02:
				rotation.y = lerp_angle(rotation.y, atan2(to_cam.x, to_cam.z), delta * 8.0)


## True once the dragged pose leaves the detach hysteresis of the anchored
## surface (0.22 m off the plane or more than 30 degrees of rotation).
func _should_detach_note(target_pos: Vector3) -> bool:
	var dist_from_plane: float = absf((target_pos - _locked_surface_pos).dot(_locked_surface_normal))
	if dist_from_plane > SNAP_DETACH_M:
		return true
	var dir_now: Vector3 = target_pos - _locked_note_pos
	var start_flat: Vector3 = _locked_grab_dir - _locked_surface_normal * _locked_grab_dir.dot(_locked_surface_normal)
	var now_flat: Vector3 = dir_now - _locked_surface_normal * dir_now.dot(_locked_surface_normal)
	if start_flat.length_squared() > 0.0004 and now_flat.length_squared() > 0.0004:
		var angle: float = start_flat.normalized().angle_to(now_flat.normalized())
		if angle > deg_to_rad(SNAP_DETACH_ANGLE_DEG):
			return true
	return false


func _lock_note_surface() -> void:
	_surface_locked = true
	_snap_candidate = true
	_locked_note_pos = global_position
	if _locked_surface_normal.y >= 0.85:
		rotation.x = 0.0
		rotation.z = 0.0
	_locked_yaw = rotation.y
	set_meta("surface_locked", true)
	set_meta("surface_locked_normal", _locked_surface_normal)
	set_meta("last_explicit_intent_ms", Time.get_ticks_msec())


func _unlock_surface_internal() -> void:
	_surface_locked = false
	_snap_candidate = false
	_snap_dwell_timer = 0.0
	_snap_sound_armed = true
	_snap_suppress_until_ms = Time.get_ticks_msec() + 400
	set_meta("surface_locked", false)


func _reset_snap_candidate() -> void:
	_snap_dwell_timer = 0.0
	_snap_candidate = false
	_snap_sound_armed = true


func _play_snap_sound(at_pos: Vector3) -> void:
	var audio: Object = SpatialAudioScript.new()
	if audio != null and audio.has_method("play_snap_lock"):
		audio.call("play_snap_lock", get_tree(), at_pos)
		if audio is Node:
			(audio as Node).free()
		return
	if audio is Node:
		(audio as Node).free()
	SpatialAudioScript.play_grab(get_tree(), at_pos)


## True while the note is welded to a wall or a table surface.
func is_surface_locked() -> bool:
	return _surface_locked


## Releases the surface lock so idle facing resumes.
func unlock_surface() -> void:
	if not _surface_locked:
		return
	_unlock_surface_internal()
	set_meta("last_explicit_intent_ms", Time.get_ticks_msec())


func is_dragging() -> bool:
	return _dragging


func _get_xr_manager() -> Node:
	if _xr_manager != null and is_instance_valid(_xr_manager):
		return _xr_manager
	if not is_inside_tree():
		return null
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	return _xr_manager


func _current_note_pinch_point(xr: Node, hand: int, direct: bool, depth: float) -> Vector3:
	if direct and xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	var origin: Vector3 = xr.call("get_aim_origin", hand)
	var dir: Vector3 = xr.call("get_aim_direction", hand)
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * depth
	return origin


func _begin_note_drag(xr: Node, hand: int, hit: Dictionary, via_pinch: bool) -> bool:
	var claimed := bool(xr.call("claim_pinch", hand, self)) if via_pinch else bool(xr.call("claim_grip", hand, self))
	if not claimed:
		return false
	_dragging = true
	_drag_hand = hand
	_drag_via_pinch = via_pinch
	_direct_grab = bool(hit.get("direct", false))
	_drag_depth = float(hit.get("depth", 0.0))
	var grab_pos: Vector3 = hit["position"]
	_drag_offset = global_position - grab_pos
	_single_drag_unlocked = _direct_grab or via_pinch or _surface_locked
	_single_drag_start_point = _current_note_pinch_point(xr, hand, _direct_grab, _drag_depth)
	if _single_drag_start_point == Vector3.ZERO:
		_single_drag_start_point = grab_pos
	_locked_grab_dir = grab_pos - global_position
	_locked_note_pos = global_position
	_snap_dwell_timer = 0.0
	_snap_candidate = _surface_locked
	_snap_sound_armed = true
	_highlight_border(true)
	_update_grab_bar_visuals()
	return true


func _detect_grip_hit(xr: Node, hand: int) -> Dictionary:
	if xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var radius: float = DIRECT_GRAB_RADIUS
			if xr.has_method("get_direct_grab_radius_m"):
				radius = float(xr.call("get_direct_grab_radius_m"))
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				var local_p: Vector3 = to_local(gp)
				if absf(local_p.x) <= NOTE_WIDTH * 0.5 + radius and absf(local_p.y) <= NOTE_HEIGHT * 0.5 + radius and absf(local_p.z) <= radius:
					return {"position": gp, "direct": true, "depth": 0.0}
	if xr.has_method("is_using_bare_hand") and bool(xr.call("is_using_bare_hand", hand)) and xr.has_method("get_interaction_mode") and String(xr.call("get_interaction_mode", hand)) == "direct":
		return {}
	if _collider == null or get_world_3d() == null:
		return {}
	var origin: Vector3 = xr.call("get_aim_origin", hand)
	var dir: Vector3 = xr.call("get_aim_direction", hand)
	if dir.length_squared() < 0.0001:
		return {}
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.get("collider") == _collider:
		var hp: Vector3 = hit["position"]
		return {"position": hp, "direct": false, "depth": origin.distance_to(hp)}
	return {}


func _highlight_border(active: bool) -> void:
	if not is_instance_valid(_border_material):
		return
	_border_material.albedo_color = NOTE_BORDER_ACTIVE if active else NOTE_BORDER_COLOR
	_border_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA


func _glass_color(c: Color) -> Color:
	var tint := Color(c.r, c.g, c.b)
	var r: float = lerpf(NOTE_GLASS_BASE.r, tint.r, NOTE_GLASS_TINT_MIX)
	var g: float = lerpf(NOTE_GLASS_BASE.g, tint.g, NOTE_GLASS_TINT_MIX)
	var b: float = lerpf(NOTE_GLASS_BASE.b, tint.b, NOTE_GLASS_TINT_MIX)
	return Color(r, g, b, NOTE_GLASS_ALPHA)


func _setup_card() -> void:
	_border_material = StandardMaterial3D.new()
	_border_material.albedo_color = NOTE_BORDER_COLOR
	_border_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_border_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_border_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var border_mesh := QuadMesh.new()
	border_mesh.size = Vector2(NOTE_WIDTH + BORDER_SIZE, NOTE_HEIGHT + BORDER_SIZE)
	border_mesh.material = _border_material

	_border = MeshInstance3D.new()
	_border.name = "NoteBorder"
	_border.mesh = border_mesh
	_border.position = Vector3(0.0, 0.0, -0.001)
	_border.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_border)

	_card_material = StandardMaterial3D.new()
	_card_material.albedo_color = _glass_color(note_color)
	_card_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_card_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_card_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var card_mesh := QuadMesh.new()
	card_mesh.size = Vector2(NOTE_WIDTH, NOTE_HEIGHT)
	card_mesh.material = _card_material

	_card = MeshInstance3D.new()
	_card.name = "NoteCard"
	_card.mesh = card_mesh
	_card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_card)


func _setup_label() -> void:
	_label = Label3D.new()
	_label.name = "NoteLabel"
	_label.text = note_text
	_label.font_size = LABEL_FONT_SIZE
	_label.pixel_size = LABEL_PIXEL_SIZE
	_label.outline_size = LABEL_OUTLINE_SIZE
	_label.outline_modulate = LABEL_OUTLINE_COLOR
	_label.modulate = LABEL_TEXT_COLOR
	_label.width = LABEL_WIDTH_PX
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.double_sided = false
	_label.no_depth_test = false
	_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_label.position = Vector3(0.0, 0.0, LABEL_DEPTH_OFFSET)
	_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_label)
	_refresh_text()


func _refresh_text() -> void:
	if not is_instance_valid(_label):
		return
	_label.text = note_text
	_label.visible = not note_text.is_empty()


func _refresh_material() -> void:
	if not is_instance_valid(_card_material):
		return
	_card_material.albedo_color = _glass_color(note_color)
	_card_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if is_instance_valid(_border_material):
		_border_material.albedo_color = NOTE_BORDER_ACTIVE if _dragging else NOTE_BORDER_COLOR
		_border_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if is_instance_valid(_label):
		_label.modulate = LABEL_TEXT_COLOR
		_label.outline_modulate = LABEL_OUTLINE_COLOR


## Replaces the text shown on the card.
func set_text(t: String) -> void:
	note_text = t
	_refresh_text()


## Retints the card (and its border).
func set_color(c: Color) -> void:
	note_color = c
	_refresh_material()


## Returns the data needed to restore this note later.
## Keys: "position" (Vector3), "rotation" (Vector3 euler), "text" (String),
## "color" (Color). The transform is world space when the note is inside the
## scene tree, local space otherwise.
func get_anchor_data() -> Dictionary:
	return {
		"position": _world_position(),
		"rotation": _world_rotation(),
		"text": note_text,
		"color": note_color,
	}


## Restores a note from the dictionary returned by [method get_anchor_data].
## Unknown or missing keys are ignored, and a dictionary without "text" or
## "color" keeps the current values.
func apply_anchor_data(d: Dictionary) -> void:
	if d.is_empty():
		return

	var pos: Variant = d.get("position", null)
	if pos is Vector3:
		var p: Vector3 = pos
		_set_world_position(p)
	elif pos is Array:
		var pos_values: Array = pos
		if pos_values.size() >= 3:
			_set_world_position(Vector3(float(pos_values[0]), float(pos_values[1]), float(pos_values[2])))

	var rot: Variant = d.get("rotation", null)
	if rot is Vector3:
		var r: Vector3 = rot
		_set_world_rotation(r)
	elif rot is Array:
		var rot_values: Array = rot
		if rot_values.size() >= 3:
			_set_world_rotation(Vector3(float(rot_values[0]), float(rot_values[1]), float(rot_values[2])))
	elif rot is Basis:
		var b: Basis = rot
		_set_world_basis(b)

	var text_value: Variant = d.get("text", null)
	if text_value is String:
		var t: String = text_value
		set_text(t)

	var color_value: Variant = d.get("color", null)
	if color_value is Color:
		var c: Color = color_value
		set_color(c)


## Parents the note to a tracked anchor node (for example an [XRAnchor3D]) so
## it follows a real-world location. The anchor is kept as a plain [Node3D]
## reference, so no XR class is required at parse time.
func attach_to_anchor(anchor: Node3D) -> void:
	if anchor == null or anchor == self:
		return
	var current_parent := get_parent()
	if current_parent == anchor:
		_anchor = anchor
		return
	if current_parent != null:
		current_parent.remove_child(self)
	anchor.add_child(self)
	_anchor = anchor


## Returns the anchor node the note is attached to, or null when it is free.
func get_anchor_node() -> Node3D:
	return _anchor


func _world_position() -> Vector3:
	if is_inside_tree():
		return global_position
	return position


func _world_rotation() -> Vector3:
	if is_inside_tree():
		return global_rotation
	return rotation


func _set_world_position(p: Vector3) -> void:
	if is_inside_tree():
		global_position = p
	else:
		position = p


func _set_world_rotation(r: Vector3) -> void:
	if is_inside_tree():
		global_rotation = r
	else:
		rotation = r


func _set_world_basis(b: Basis) -> void:
	if is_inside_tree():
		global_basis = b
	else:
		basis = b


func _darken(c: Color, amount: float) -> Color:
	var factor := 1.0 - amount
	return Color(c.r * factor, c.g * factor, c.b * factor, c.a)


## Returns the [BaseMaterial3D] transparency mode that matches the alpha value
## of the given color (alpha only when the color is not fully opaque).
func _transparency_for(c: Color) -> int:
	if c.a < 1.0:
		return BaseMaterial3D.TRANSPARENCY_ALPHA
	return BaseMaterial3D.TRANSPARENCY_DISABLED

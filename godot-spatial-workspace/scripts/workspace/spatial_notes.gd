class_name SpatialNote
extends Node3D
## Anchored spatial note: a small floating card that carries a short text in
## the 3D workspace.
##
## The node is fully self-contained (no preloaded scripts, no external assets),
## so it can be spawned at runtime from any scene:
##
## [codeblock]
## var note := SpatialNote.new()
## note.note_text = "Revisar ergonomia del tooltip"
## note.set_color(Color("#fef3c7"))
## add_child(note)
## note.global_position = Vector3(0.0, 1.15, -0.55)
## [/codeblock]
##
## Visual layout: a 0.24 x 0.18 [QuadMesh] card with a double-sided unshaded
## [StandardMaterial3D] tinted with [member note_color], plus a [Label3D] child
## that renders [member note_text] on top of the card.
##
## Persistence:
## [codeblock]
## var data := note.get_anchor_data()      # {position, rotation, text, color}
## save_note(data)
##
## var restored := SpatialNote.new()
## add_child(restored)
## restored.apply_anchor_data(load_note())
## [/codeblock]
##
## Optional XR anchors:
## Godot 4.3 ships [XRAnchor3D] (defined in [code]scene/3d/xr_nodes.h[/code]),
## but it only mirrors the pose reported by the OpenXR runtime: the
## [code]anchor_id[/code] property does not exist yet (it arrived in Godot
## 4.4). To keep a note pinned to a real-world location, parent it to an
## anchor node:
##
## [codeblock]
## var anchor := XRAnchor3D.new()
## add_child(anchor)
## var note := SpatialNote.new()
## note.attach_to_anchor(anchor)
## [/codeblock]
##
## The anchor is referenced as a plain [Node3D] so this script keeps working
## when the runtime (or a desktop preview) provides no anchor tracking.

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
const LABEL_OUTLINE_SIZE := 6
const LABEL_TEXT_COLOR := Color(0.13, 0.11, 0.07, 1.0)
const LABEL_OUTLINE_COLOR := Color(1.0, 0.98, 0.9, 1.0)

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

const PINCH_DRAG_THRESHOLD_M := 0.022
const SINGLE_DRAG_DEADZONE_M := 0.012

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
	_sync_collider_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_collider_enabled()
		if is_inside_tree() and not is_visible_in_tree() and _dragging:
			var xr := _get_xr_manager()
			if xr != null and _drag_hand >= 0:
				xr.call("release_pinch" if _drag_via_pinch else "release_grip", _drag_hand, self)
			_dragging = false
			_drag_hand = -1
			_direct_grab = false
			_drag_via_pinch = false
			_pending_pinch_hand = -1
			_single_drag_unlocked = false
			_highlight_border(false)


func _sync_collider_enabled() -> void:
	if _collider == null or not is_instance_valid(_collider):
		return
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	_collider.collision_layer = 2 if active else 0
	_collider.monitorable = active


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
	if not _dragging:
		if _pending_pinch_hand >= 0:
			var ph: int = _pending_pinch_hand
			if not bool(xr.call("is_trigger_pressed", ph)):
				_pending_pinch_hand = -1
			else:
				var cur_pt: Vector3 = _current_note_pinch_point(xr, ph, _pending_pinch_direct, _pending_pinch_depth)
				var drag_thresh: float = PINCH_DRAG_THRESHOLD_M
				if xr.has_method("get_pinch_drag_threshold_m"):
					drag_thresh = float(xr.call("get_pinch_drag_threshold_m"))
				if cur_pt.distance_to(_pending_pinch_start) >= drag_thresh and bool(xr.call("can_claim_pinch", ph, self)):
					_begin_note_drag(xr, ph, _pending_pinch_hit, true)
					_pending_pinch_hand = -1
					return
		else:
			for hand: int in [0, 1]:
				var via_grip: bool = xr.has_method("can_claim_grip_press") and bool(xr.call("can_claim_grip_press", hand, self))
				if via_grip:
					var grip_hit := _detect_grab_hit(xr, hand)
					if not grip_hit.is_empty() and _begin_note_drag(xr, hand, grip_hit, false):
						break
				var can_pinch: bool = xr.has_method("is_using_bare_hand") and bool(xr.call("is_using_bare_hand", hand)) and xr.has_method("can_claim_pinch_press") and bool(xr.call("can_claim_pinch_press", hand, self))
				if can_pinch:
					var pinch_hit := _detect_grab_hit(xr, hand)
					if not pinch_hit.is_empty():
						_pending_pinch_hand = hand
						_pending_pinch_hit = pinch_hit
						_pending_pinch_direct = bool(pinch_hit.get("direct", false))
						_pending_pinch_depth = float(pinch_hit.get("depth", 0.0))
						_pending_pinch_start = _current_note_pinch_point(xr, hand, _pending_pinch_direct, _pending_pinch_depth)
						break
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
	return true


func _detect_grab_hit(xr: Node, hand: int) -> Dictionary:
	if xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var radius: float = DIRECT_GRAB_RADIUS
			if xr.has_method("get_direct_grab_radius_m"):
				radius = float(xr.call("get_direct_grab_radius_m"))
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp.distance_to(global_position) <= radius:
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
	_border_material.albedo_color = Color("#38bdf8") if active else _darken(note_color, 0.35)


func _setup_card() -> void:
	_border_material = StandardMaterial3D.new()
	_border_material.albedo_color = _darken(note_color, 0.35)
	_border_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_border_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_border_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED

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
	_card_material.albedo_color = note_color
	_card_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_card_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_card_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED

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
	_card_material.albedo_color = note_color
	_card_material.transparency = _transparency_for(note_color)
	if is_instance_valid(_border_material):
		_border_material.albedo_color = _darken(note_color, 0.35)
		_border_material.transparency = _transparency_for(note_color)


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

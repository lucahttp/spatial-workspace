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

@export var note_text: String = "":
	set(value):
		note_text = value
		_refresh_text()

@export var note_color: Color = Color("#fef3c7"):
	set(value):
		note_color = value
		_refresh_material()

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
	var xr := _get_xr_manager()
	if xr == null:
		return
	if not is_visible_in_tree():
		return
	if not _dragging:
		for hand: int in [0, 1]:
			var via_grip := bool(xr.call("can_claim_grip", hand, self))
			var via_pinch := (not via_grip) and xr.has_method("is_using_bare_hand") and bool(xr.call("is_using_bare_hand", hand)) and xr.has_method("can_claim_pinch") and bool(xr.call("can_claim_pinch", hand, self))
			if via_grip or via_pinch:
				var hit := _detect_grab_hit(xr, hand)
				if not hit.is_empty():
					var claimed := bool(xr.call("claim_pinch", hand, self)) if via_pinch else bool(xr.call("claim_grip", hand, self))
					if claimed:
						_dragging = true
						_drag_hand = hand
						_drag_via_pinch = via_pinch
						_direct_grab = bool(hit.get("direct", false))
						_drag_depth = float(hit.get("depth", 0.0))
						var grab_pos: Vector3 = hit["position"]
						_drag_offset = global_position - grab_pos
						_highlight_border(true)
						break
		return

	var holding := bool(xr.call("is_trigger_pressed", _drag_hand)) if _drag_via_pinch else bool(xr.call("is_grip_pressed", _drag_hand))
	if not holding:
		xr.call("release_pinch" if _drag_via_pinch else "release_grip", _drag_hand, self)
		_dragging = false
		_drag_hand = -1
		_direct_grab = false
		_drag_via_pinch = false
		_highlight_border(false)
		note_moved.emit(self)
		return

	var target_pos := global_position
	if _direct_grab and xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", _drag_hand)
		if bool(grab_info.get("active", false)):
			target_pos = (grab_info["position"] as Vector3) + _drag_offset
	else:
		var origin: Vector3 = xr.call("get_aim_origin", _drag_hand)
		var dir: Vector3 = xr.call("get_aim_direction", _drag_hand)
		if dir.length_squared() > 0.0001:
			target_pos = origin + dir.normalized() * _drag_depth + _drag_offset

	var snapped := false
	if get_world_3d() != null:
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
				if origin.distance_to(hp) <= origin.distance_to(target_pos) + 0.03:
					target_pos = hp + hn * 0.02
					if absf(hn.y) < 0.35 and (hn.x * hn.x + hn.z * hn.z) > 0.01:
						rotation.y = lerp_angle(rotation.y, atan2(hn.x, hn.z), delta * 10.0)
						snapped = true

	global_position = target_pos
	if not snapped:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var to_cam := cam.global_position - global_position
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.02:
				rotation.y = lerp_angle(rotation.y, atan2(to_cam.x, to_cam.z), delta * 8.0)


func is_dragging() -> bool:
	return _dragging


func _get_xr_manager() -> Node:
	if _xr_manager != null and is_instance_valid(_xr_manager):
		return _xr_manager
	if not is_inside_tree():
		return null
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	return _xr_manager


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

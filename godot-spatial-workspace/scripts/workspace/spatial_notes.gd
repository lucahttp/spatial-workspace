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

const NOTE_WIDTH := 0.24
const NOTE_HEIGHT := 0.18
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


func _ready() -> void:
	_setup_card()
	_setup_label()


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

class_name RoomLayoutBuilder
extends Node3D
## Builds clean architectural Godot nodes (`walls`, `doors`, `windows`, `objects`)
## from SpatialLM JSON (`room_layout.json`) with offline persistence at
## `user://refined_room_layout.json`.

enum VisualMode {
	OCCLUSION = 0,
	WIREFRAME_DEBUG = 1,
	RESKIN = 2,
}

const SAVED_LAYOUT_PATH := "user://refined_room_layout.json"

@export var visual_mode: VisualMode = VisualMode.OCCLUSION
@export var reskin_material: Material = null
@export var auto_load_saved_layout := true

var _layout_root: Node3D = null
var _material_occlusion: ShaderMaterial = null
var _material_debug: StandardMaterial3D = null
var _material_opening: StandardMaterial3D = null
var _current_layout: Dictionary = {}


func _ready() -> void:
	_build_materials()
	if auto_load_saved_layout:
		load_saved_layout()


func build_from_layout(layout: Dictionary) -> void:
	clear_layout()
	_current_layout = layout.duplicate(true)

	_layout_root = Node3D.new()
	_layout_root.name = "RefinedRoomLayout"
	add_child(_layout_root)

	for wall in layout.get("walls", []):
		if wall is Dictionary:
			_add_wall(wall)

	for door in layout.get("doors", []):
		if door is Dictionary:
			_add_opening(door, "Door", _material_opening)

	for win in layout.get("windows", []):
		if win is Dictionary:
			_add_opening(win, "Window", _material_opening)

	for obj in layout.get("objects", []):
		if obj is Dictionary:
			_add_object(obj)


func save_layout(layout: Dictionary = _current_layout) -> Error:
	if layout.is_empty():
		return ERR_INVALID_DATA
	var f := FileAccess.open(SAVED_LAYOUT_PATH, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(layout, "\t"))
	return OK


func load_saved_layout() -> bool:
	if not FileAccess.file_exists(SAVED_LAYOUT_PATH):
		return false
	var text := FileAccess.get_file_as_string(SAVED_LAYOUT_PATH)
	if text.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		build_from_layout(parsed)
		return true
	return false


func clear_layout() -> void:
	if is_instance_valid(_layout_root):
		_layout_root.queue_free()
	_layout_root = null
	_current_layout.clear()


func set_visual_mode(mode: VisualMode) -> void:
	visual_mode = mode
	if not is_instance_valid(_layout_root):
		return
	var mat := _get_wall_material()
	for child in _layout_root.get_children():
		for sub in child.get_children():
			if sub is MeshInstance3D and not child.name.begins_with("Door") and not child.name.begins_with("Window"):
				sub.material_override = mat


func has_layout() -> bool:
	return is_instance_valid(_layout_root) and _layout_root.get_child_count() > 0


func _add_wall(w: Dictionary) -> void:
	var center := Vector3.ZERO
	var size := Vector3(1.0, 2.5, 0.12)
	var yaw_rad := deg_to_rad(float(w.get("yaw_deg", 0.0)))

	if w.has("start") and w.has("end"):
		var s := _arr_to_vec3(w["start"])
		var e := _arr_to_vec3(w["end"])
		var h := float(w.get("height", 2.5))
		var thick := float(w.get("thickness", 0.12))
		var delta := e - s
		var length := Vector2(delta.x, delta.z).length()
		if length < 0.05:
			return
		center = (s + e) * 0.5 + Vector3(0.0, h * 0.5, 0.0)
		size = Vector3(length, h, thick)
		yaw_rad = -atan2(delta.z, delta.x)
	else:
		center = _arr_to_vec3(w.get("center", [0, 1.25, 0]))
		size = _arr_to_vec3(w.get("size", [1.0, 2.5, 0.12]))

	_spawn_box("Wall", center, size, yaw_rad, _get_wall_material(), true)


func _add_opening(op: Dictionary, prefix: String, mat: Material) -> void:
	var center := _arr_to_vec3(op.get("center", [0, 1.2, 0]))
	var size := _arr_to_vec3(op.get("size", [0.9, 2.0, 0.08]))
	var yaw_rad := deg_to_rad(float(op.get("yaw_deg", 0.0)))
	_spawn_box(prefix, center, size, yaw_rad, mat, false)


func _add_object(obj: Dictionary) -> void:
	var label := String(obj.get("label", "Object"))
	var center := _arr_to_vec3(obj.get("center", [0, 0.5, 0]))
	var size := _arr_to_vec3(obj.get("size", [0.5, 0.5, 0.5]))
	var yaw_rad := deg_to_rad(float(obj.get("yaw_deg", 0.0)))
	_spawn_box("Obj_" + label, center, size, yaw_rad, _get_wall_material(), true)


func _spawn_box(node_prefix: String, center: Vector3, size: Vector3, yaw_rad: float, mat: Material, with_collision: bool) -> void:
	var box_mesh := BoxMesh.new()
	box_mesh.size = size

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = box_mesh
	mesh_inst.material_override = mat

	if with_collision:
		var body := StaticBody3D.new()
		body.name = "%s_%d" % [node_prefix, _layout_root.get_child_count()]
		body.position = center
		body.rotation = Vector3(0.0, yaw_rad, 0.0)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		body.add_child(mesh_inst)
		body.add_child(col)
		_layout_root.add_child(body)
	else:
		mesh_inst.name = "%s_%d" % [node_prefix, _layout_root.get_child_count()]
		mesh_inst.position = center
		mesh_inst.rotation = Vector3(0.0, yaw_rad, 0.0)
		_layout_root.add_child(mesh_inst)


func _get_wall_material() -> Material:
	match visual_mode:
		VisualMode.WIREFRAME_DEBUG:
			return _material_debug
		VisualMode.RESKIN:
			return reskin_material if reskin_material != null else _material_debug
		_:
			return _material_occlusion


func _build_materials() -> void:
	var occ_shader := Shader.new()
	occ_shader.code = """shader_type spatial;
render_mode unshaded, depth_draw_always, shadow_to_opacity;
void fragment() {
	ALBEDO = vec3(0.0);
}
"""
	_material_occlusion = ShaderMaterial.new()
	_material_occlusion.shader = occ_shader
	_material_occlusion.render_priority = -10

	_material_debug = StandardMaterial3D.new()
	_material_debug.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material_debug.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material_debug.albedo_color = Color(0.22, 0.65, 1.0, 0.25)

	_material_opening = StandardMaterial3D.new()
	_material_opening.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material_opening.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material_opening.albedo_color = Color(0.95, 0.72, 0.18, 0.22)


static func _arr_to_vec3(v: Variant) -> Vector3:
	if v is Array and v.size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO

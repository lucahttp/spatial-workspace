class_name SpatialLauncherVolume
extends "res://scripts/ui/spatial_volume_3d.gd"
## Interactive 3D launcher / desktop menu rendered as a bounded Volume.
##
## Tiles are real 3D boxes with colliders. Bare hands activate them with the
## armed pointing pointer + pinch; PICO controllers use trigger. The whole
## volume can still be grabbed, scaled and closed like any other volume.

signal entry_activated(entry_id: String)

const TILE_W := 0.205
const TILE_H := 0.062
const TILE_D := 0.014
const GAP_X := 0.014
const GAP_Y := 0.012
const COLS := 3

var _tiles_root: Node3D = null
var _tile_records: Array[Dictionary] = []
var _hover_id := ""
var _entries: Array[Dictionary] = []


func _ready() -> void:
	volume_id = "launcher"
	volume_title = "Menú"
	volume_bounds = Vector3(0.74, 0.52, 0.09)
	snap_to_tabletop = false
	auto_face_user = true
	super._ready()
	_rebuild_tiles()


func set_entries(entries: Array) -> void:
	_entries.clear()
	for e_v in entries:
		if e_v is Dictionary:
			_entries.append((e_v as Dictionary).duplicate(true))
	if _content_pivot != null:
		_rebuild_tiles()


func _rebuild_tiles() -> void:
	if _content_pivot == null:
		return
	if _tiles_root != null and is_instance_valid(_tiles_root):
		_tiles_root.queue_free()
	_tiles_root = null
	_tile_records.clear()
	_hover_id = ""
	_tiles_root = Node3D.new()
	_tiles_root.name = "LauncherTiles"
	var count: int = _entries.size()
	# Anchor box: base platter stays in place; tiles live inside the volume.
	_content_pivot.add_child(_tiles_root)
	var rows: int = int(ceil(float(count) / float(COLS)))
	var grid_w: float = float(COLS) * TILE_W + float(COLS - 1) * GAP_X
	var grid_h: float = float(maxi(rows, 1)) * TILE_H + float(maxi(rows - 1, 0)) * GAP_Y
	var origin_x: float = -(grid_w - TILE_W) * 0.5
	var top_y: float = volume_bounds.y - 0.075 - TILE_H * 0.5
	var idx: int = 0
	for entry in _entries:
		var col: int = idx % COLS
		var row: int = idx / COLS
		var pos := Vector3(origin_x + float(col) * (TILE_W + GAP_X), top_y - float(row) * (TILE_H + GAP_Y), 0.0)
		_create_tile(entry, pos)
		idx += 1


func _create_tile(entry: Dictionary, pos: Vector3) -> void:
	var entry_id: String = String(entry.get("id", ""))
	if entry_id.is_empty():
		return
	var is_open: bool = bool(entry.get("open", false))
	var kind: String = String(entry.get("kind", "Ventana"))
	var base_color := Color(0.20, 0.26, 0.34, 0.86) if kind == "Volumen" else Color(0.16, 0.19, 0.24, 0.86)
	if kind == "Espacio":
		base_color = Color(0.18, 0.28, 0.25, 0.86)
	if is_open:
		base_color = Color(0.22, 0.40, 0.62, 0.92)

	var tile := MeshInstance3D.new()
	tile.name = "Tile_" + entry_id
	var box := BoxMesh.new()
	box.size = Vector3(TILE_W, TILE_H, TILE_D)
	tile.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = base_color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tile.material_override = mat
	tile.position = pos
	_tiles_root.add_child(tile)

	var label := Label3D.new()
	label.name = "Label"
	label.text = String(entry.get("title", entry_id))
	label.font_size = 30
	label.pixel_size = 0.00032
	label.modulate = Color(0.95, 0.97, 1.0, 0.96)
	label.outline_size = 4
	label.outline_modulate = Color(0.02, 0.03, 0.05, 0.75)
	label.position = Vector3(0.0, 0.0, TILE_D * 0.5 + 0.002)
	label.no_depth_test = false
	tile.add_child(label)

	var kind_label := Label3D.new()
	kind_label.text = kind
	kind_label.font_size = 16
	kind_label.pixel_size = 0.00028
	kind_label.modulate = Color(0.72, 0.80, 0.92, 0.82)
	kind_label.outline_size = 2
	kind_label.outline_modulate = Color(0.02, 0.03, 0.05, 0.7)
	kind_label.position = Vector3(0.0, -TILE_H * 0.30, TILE_D * 0.5 + 0.003)
	tile.add_child(kind_label)

	var area := Area3D.new()
	area.name = "TileCollider_" + entry_id
	area.collision_layer = 2
	area.collision_mask = 0
	area.monitorable = true
	area.position = pos
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(TILE_W, TILE_H, TILE_D + 0.012)
	shape_node.shape = shape
	area.add_child(shape_node)
	_tiles_root.add_child(area)

	_tile_records.append({
		"id": entry_id,
		"title": String(entry.get("title", entry_id)),
		"mesh": tile,
		"material": mat,
		"area": area,
		"base_color": base_color,
	})


func _process(delta: float) -> void:
	super._process(delta)
	if not visible or _xr_manager == null or _tiles_root == null:
		return
	if not is_visible_in_tree():
		return
	_update_tile_interaction()


func _update_tile_interaction() -> void:
	if get_world_3d() == null:
		return
	var space := get_world_3d().direct_space_state
	var hovered_id := ""
	var clicked_id := ""
	for hand: int in [0, 1]:
		if not _xr_manager.has_valid_aim(hand):
			continue
		if _xr_manager.is_using_bare_hand(hand):
			if _xr_manager.has_method("is_hand_pointer_armed") and not bool(_xr_manager.call("is_hand_pointer_armed", hand)):
				continue
		var origin: Vector3 = _xr_manager.get_aim_origin(hand)
		var dir: Vector3 = _xr_manager.get_aim_direction(hand)
		if dir.length_squared() < 0.0001:
			continue
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 6.0, 0x0002)
		query.collide_with_areas = true
		query.collide_with_bodies = false
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			continue
		var collider: Object = hit.get("collider")
		var matched_id := ""
		for rec in _tile_records:
			if rec.get("area") == collider:
				matched_id = String(rec.get("id", ""))
				break
		if matched_id.is_empty():
			continue
		hovered_id = matched_id
		if _xr_manager.is_trigger_just_pressed(hand):
			clicked_id = matched_id
			break
	if hovered_id != _hover_id:
		_hover_id = hovered_id
		_refresh_tile_colors()
	if not clicked_id.is_empty():
		SpatialAudioScript.play_click(get_tree(), global_position)
		entry_activated.emit(clicked_id)


func _refresh_tile_colors() -> void:
	for rec in _tile_records:
		var mat: StandardMaterial3D = rec.get("material") as StandardMaterial3D
		if mat == null:
			continue
		var base: Color = rec.get("base_color", Color(0.2, 0.25, 0.3, 0.86)) as Color
		if String(rec.get("id", "")) == _hover_id:
			mat.albedo_color = Color(minf(base.r + 0.22, 1.0), minf(base.g + 0.22, 1.0), minf(base.b + 0.22, 1.0), 0.98)
		else:
			mat.albedo_color = base


func get_tile_count() -> int:
	return _tile_records.size()


func get_tile_titles() -> Array[String]:
	var out: Array[String] = []
	for rec in _tile_records:
		out.append(String(rec.get("title", "")))
	return out

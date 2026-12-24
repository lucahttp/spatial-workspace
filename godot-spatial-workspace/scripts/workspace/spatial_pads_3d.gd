class_name SpatialPads3D
extends Node3D
## Spatial Pads: Archive Pedestal and Trash Pedestal drop-zones ported from Pads.tsx.
##
## visionOS look & interaction:
## - Smoked frosted glass pedestals with subtle soft-sage / soft-coral rings.
## - Concise "Archivar" / "Descartar" labels.
## - Pedestals move only through an explicit grip (controller grip or direct
##   fist within 0.12 m); accidental bare-hand pinch-drag is disabled.

signal card_archived(card_data: Dictionary)
signal card_discarded(card_data: Dictionary)

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

const COLOR_ARCHIVE := Color(0.66, 0.80, 0.72, 1.0) # Soft sage
const COLOR_TRASH := Color(0.90, 0.64, 0.60, 1.0) # Soft coral
const PEDESTAL_GLASS := Color(0.1490, 0.1333, 0.1647, 0.84) # SURFACE_MENU @ 0.84
const GRIP_GRAB_RADIUS_M := 0.12

@export var idea_graph_path: NodePath

var _archive_node: Node3D
var _archive_paper: Node3D
var _archive_collider: Area3D

var _trash_node: Node3D
var _trash_ring: MeshInstance3D
var _trash_collider: Area3D

var _idea_graph: Node3D
var _xr: XRManagerScript
var _time := 0.0

# Active animated droplets flying towards IdeaGraph
var _droplets: Array[Dictionary] = []

# Drag state (explicit grip only)
var _dragging_node: Node3D = null
var _dragging_hand := -1
var _drag_depth := 0.0
var _drag_offset := Vector3.ZERO
var _direct_grab := false


func _ready() -> void:
	_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_idea_graph = get_node_or_null(idea_graph_path) as Node3D
	_setup_archive_pedestal()
	_setup_trash_pedestal()
	_sync_colliders_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_cancel_pad_drag()


func _set_area_enabled(area: Area3D, active: bool) -> void:
	if area == null or not is_instance_valid(area):
		return
	area.collision_layer = 2 if active else 0
	area.monitorable = active


func _sync_colliders_enabled() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	_set_area_enabled(_archive_collider, active)
	_set_area_enabled(_trash_collider, active)


func _cancel_pad_drag() -> void:
	if _dragging_node != null and _xr != null and _dragging_hand >= 0:
		_xr.release_grip(_dragging_hand, self)
	_dragging_node = null
	_dragging_hand = -1
	_direct_grab = false


func _make_glass_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.roughness = 0.34
	mat.metallic = 0.15
	return mat


func _make_soft_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat


func _setup_archive_pedestal() -> void:
	_archive_node = Node3D.new()
	_archive_node.name = "ArchivePedestal"
	_archive_node.position = Vector3(-0.42, 0.0, 0.0)
	_archive_node.rotation_degrees = Vector3(-24, 8, 0)
	add_child(_archive_node)

	# Smoked frosted-glass plinth.
	var plinth := MeshInstance3D.new()
	var plinth_mesh := BoxMesh.new()
	plinth_mesh.size = Vector3(0.28, 0.024, 0.18)
	plinth.mesh = plinth_mesh
	plinth.material_override = _make_glass_mat(PEDESTAL_GLASS)
	plinth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_archive_node.add_child(plinth)

	# Subtle soft-sage rim frame.
	var rim := MeshInstance3D.new()
	var rim_mesh := BoxMesh.new()
	rim_mesh.size = Vector3(0.284, 0.004, 0.184)
	rim.mesh = rim_mesh
	rim.position = Vector3(0, 0.014, 0)
	rim.material_override = _make_soft_mat(Color(COLOR_ARCHIVE.r, COLOR_ARCHIVE.g, COLOR_ARCHIVE.b, 0.38))
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_archive_node.add_child(rim)

	# Levitating frosted papers group.
	_archive_paper = Node3D.new()
	_archive_paper.name = "LevitatingPapers"
	_archive_paper.position = Vector3(0, 0.025, 0)

	var p1 := MeshInstance3D.new()
	var b1 := BoxMesh.new()
	b1.size = Vector3(0.20, 0.004, 0.12)
	p1.mesh = b1
	p1.material_override = _make_soft_mat(Color(0.86, 0.90, 0.88, 0.72))
	p1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_archive_paper.add_child(p1)

	var p2 := MeshInstance3D.new()
	var b2 := BoxMesh.new()
	b2.size = Vector3(0.18, 0.004, 0.11)
	p2.mesh = b2
	p2.position = Vector3(-0.01, 0.006, -0.01)
	p2.rotation_degrees = Vector3(0, 4, 0)
	p2.material_override = _make_soft_mat(Color(0.93, 0.95, 0.94, 0.84))
	p2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_archive_paper.add_child(p2)

	_archive_node.add_child(_archive_paper)

	var label := Label3D.new()
	label.text = "Archivar"
	label.font_size = 20
	label.pixel_size = 0.00035
	label.position = Vector3(0, 0.065, 0)
	label.modulate = Color(0.92, 0.94, 0.97, 0.95)
	label.outline_modulate = Color(0.05, 0.06, 0.08, 0.85)
	label.outline_size = 4
	_archive_node.add_child(label)

	# Drop & Grab Collider (Layer 2)
	_archive_collider = Area3D.new()
	_archive_collider.name = "ArchiveCollider"
	_archive_collider.collision_layer = 2
	_archive_collider.collision_mask = 0
	_archive_collider.monitorable = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.32, 0.16, 0.22)
	shape.shape = box
	_archive_collider.add_child(shape)
	_archive_node.add_child(_archive_collider)


func _setup_trash_pedestal() -> void:
	_trash_node = Node3D.new()
	_trash_node.name = "TrashPedestal"
	_trash_node.position = Vector3(0.42, 0.0, 0.0)
	_trash_node.rotation_degrees = Vector3(-24, -8, 0)
	add_child(_trash_node)

	# Smoked frosted-glass cylinder receptacle.
	var canister := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.09
	cyl.bottom_radius = 0.075
	cyl.height = 0.12
	cyl.radial_segments = 24
	canister.mesh = cyl
	canister.material_override = _make_glass_mat(PEDESTAL_GLASS)
	canister.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trash_node.add_child(canister)

	# Subtle spinning soft-coral rim ring.
	_trash_ring = MeshInstance3D.new()
	_trash_ring.name = "CoralRim"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.088
	torus.outer_radius = 0.096
	torus.rings = 24
	torus.ring_segments = 8
	_trash_ring.mesh = torus
	_trash_ring.position = Vector3(0, 0.062, 0)
	_trash_ring.material_override = _make_soft_mat(Color(COLOR_TRASH.r, COLOR_TRASH.g, COLOR_TRASH.b, 0.42))
	_trash_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trash_node.add_child(_trash_ring)

	var label := Label3D.new()
	label.text = "Descartar"
	label.font_size = 20
	label.pixel_size = 0.00035
	label.position = Vector3(0, 0.09, 0)
	label.modulate = Color(0.92, 0.94, 0.97, 0.95)
	label.outline_modulate = Color(0.05, 0.06, 0.08, 0.85)
	label.outline_size = 4
	_trash_node.add_child(label)

	# Drop & Grab Collider (Layer 2)
	_trash_collider = Area3D.new()
	_trash_collider.name = "TrashCollider"
	_trash_collider.collision_layer = 2
	_trash_collider.collision_mask = 0
	_trash_collider.monitorable = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.24, 0.18, 0.24)
	shape.shape = box
	_trash_collider.add_child(shape)
	_trash_node.add_child(_trash_collider)


func _process(delta: float) -> void:
	_time += delta
	_update_droplets(delta)
	if not is_visible_in_tree():
		_cancel_pad_drag()
		return
	# Levitating paper animation
	if _archive_paper != null:
		_archive_paper.position.y = 0.025 + sin(_time * 2.2) * 0.005
	# Spinning trash ring
	if _trash_ring != null:
		_trash_ring.rotation.y += delta * 0.8
	_handle_drag()


func _detect_near_pad(hand: int) -> Dictionary:
	if _xr == null or not _xr.has_method("get_hand_grab_point"):
		return {}
	var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
	if not bool(grab_info.get("active", false)):
		return {}
	var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
	if gp == Vector3.ZERO:
		return {}
	if _archive_node != null and gp.distance_to(_archive_node.global_position) <= GRIP_GRAB_RADIUS_M:
		return {"node": _archive_node, "position": gp, "direct": true}
	if _trash_node != null and gp.distance_to(_trash_node.global_position) <= GRIP_GRAB_RADIUS_M:
		return {"node": _trash_node, "position": gp, "direct": true}
	return {}


func _detect_pad_hit(hand: int) -> Dictionary:
	var near_hit := _detect_near_pad(hand)
	if not near_hit.is_empty():
		var np: Vector3 = near_hit["position"] as Vector3
		return {
			"node": near_hit["node"],
			"origin": np,
			"position": np,
			"direct": true,
		}
	# Bare hands only interact directly within 12 cm; never via far ray.
	if _xr.is_using_bare_hand(hand):
		return {}
	var origin := _xr.get_aim_origin(hand)
	var dir := _xr.get_aim_direction(hand)
	if dir != Vector3.ZERO and get_world_3d() != null:
		var hit := _raycast(origin, origin + dir.normalized() * 10.0)
		if not hit.is_empty():
			var col: Object = hit.get("collider")
			var target_node: Node3D = null
			if col == _archive_collider:
				target_node = _archive_node
			elif col == _trash_collider:
				target_node = _trash_node
			if target_node != null:
				return {
					"node": target_node,
					"origin": origin,
					"position": hit.get("position") as Vector3,
					"direct": false,
				}
	return {}


func _handle_drag() -> void:
	if _xr == null:
		return
	if _dragging_node == null:
		for hand: int in [0, 1]:
			if _xr.can_claim_grip_press(hand, self):
				var grip_hit := _detect_pad_hit(hand)
				if not grip_hit.is_empty() and _xr.claim_grip(hand, self):
					_start_drag(
						grip_hit["node"] as Node3D,
						hand,
						grip_hit["origin"] as Vector3,
						grip_hit["position"] as Vector3,
						bool(grip_hit.get("direct", false))
					)
					break
	else:
		var holding := _xr.is_grip_pressed(_dragging_hand)
		if not holding:
			_xr.release_grip(_dragging_hand, self)
			_dragging_node = null
			_dragging_hand = -1
			_direct_grab = false
			SpatialAudioScript.play_release(get_tree(), global_position)
		else:
			if _direct_grab and _xr.has_method("get_hand_grab_point"):
				var grab_info: Dictionary = _xr.call("get_hand_grab_point", _dragging_hand)
				if bool(grab_info.get("active", false)):
					var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
					if gp != Vector3.ZERO:
						_dragging_node.global_position = gp + _drag_offset
						return
			var origin := _xr.get_aim_origin(_dragging_hand)
			var dir := _xr.get_aim_direction(_dragging_hand)
			if dir != Vector3.ZERO:
				_dragging_node.global_position = origin + dir.normalized() * _drag_depth + _drag_offset


func _start_drag(node: Node3D, hand: int, origin: Vector3, hit_pos: Vector3, direct: bool = false) -> void:
	if node == null or not is_instance_valid(node):
		return
	_dragging_node = node
	_dragging_hand = hand
	_direct_grab = direct
	_drag_depth = 0.0 if direct else maxf(origin.distance_to(hit_pos), 0.12)
	_drag_offset = node.global_position - hit_pos
	SpatialAudioScript.play_grab(get_tree(), hit_pos)


func _raycast(from: Vector3, to: Vector3) -> Dictionary:
	if get_world_3d() == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, 0x0002)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	return get_world_3d().direct_space_state.intersect_ray(query)


## Drops and archives a card, triggering the flying bezier droplet to IdeaGraph.
func archive_card(card_data: Dictionary, from_pos: Vector3 = Vector3.ZERO) -> void:
	var start_pos := from_pos if from_pos != Vector3.ZERO else _archive_node.global_position
	var end_pos := _idea_graph.global_position if _idea_graph != null else global_position + Vector3(0, 0.4, 0)
	
	_spawn_droplet(start_pos, end_pos, card_data)
	SpatialAudioScript.play_archive(get_tree(), _archive_node.global_position)
	card_archived.emit(card_data)


## Discards a card into the trash pedestal.
func discard_card(card_data: Dictionary) -> void:
	SpatialAudioScript.play_trash(get_tree(), _trash_node.global_position)
	card_discarded.emit(card_data)


func _spawn_droplet(start_pos: Vector3, end_pos: Vector3, data: Dictionary) -> void:
	var droplet_mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.016
	sphere.height = 0.032
	droplet_mesh.mesh = sphere

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(COLOR_ARCHIVE.r, COLOR_ARCHIVE.g, COLOR_ARCHIVE.b, 0.78)
	droplet_mesh.material_override = mat

	var light := OmniLight3D.new()
	light.light_color = Color(0.86, 0.92, 0.90)
	light.light_energy = 0.35
	light.omni_range = 0.3
	droplet_mesh.add_child(light)

	add_child(droplet_mesh)
	droplet_mesh.global_position = start_pos

	_droplets.append({
		"mesh": droplet_mesh,
		"start": start_pos,
		"end": end_pos,
		"data": data,
		"progress": 0.0
	})


func _update_droplets(delta: float) -> void:
	var i := 0
	while i < _droplets.size():
		var d: Dictionary = _droplets[i]
		d["progress"] = float(d["progress"]) + delta * 1.5
		var t: float = d["progress"]
		var mesh: MeshInstance3D = d["mesh"]

		if t >= 1.0:
			if _idea_graph != null and _idea_graph.has_method("add_source"):
				var data: Dictionary = d["data"]
				_idea_graph.add_source(
					data.get("id", "src"),
					data.get("title", "Nueva Fuente"),
					data.get("badge", "DOC"),
					data.get("url", "")
				)
			mesh.queue_free()
			_droplets.remove_at(i)
		else:
			var p0: Vector3 = d["start"]
			var p2: Vector3 = d["end"]
			var mid_y := maxf(p0.y, p2.y) + 0.32
			var p1 := Vector3((p0.x + p2.x) * 0.5, mid_y, (p0.z + p2.z) * 0.5)

			var one_minus := 1.0 - t
			var cur_pos := (one_minus * one_minus) * p0 + (2.0 * one_minus * t) * p1 + (t * t) * p2
			mesh.global_position = cur_pos
			i += 1


## Returns true if the position is within the Archive drop-zone radius.
func is_near_archive(pos: Vector3, radius: float = 0.28) -> bool:
	return _archive_node != null and _archive_node.global_position.distance_to(pos) < radius


## Returns true if the position is within the Trash drop-zone radius.
func is_near_trash(pos: Vector3, radius: float = 0.28) -> bool:
	return _trash_node != null and _trash_node.global_position.distance_to(pos) < radius

class_name IdeaGraph3D
extends Node3D
## 3D Mind Map & Knowledge Graph ported from Three.js IdeaGraph.tsx.
##
## visionOS layout:
## - Frosted silver/slate central crystal with muted constellation links.
## - Satellite pearl nodes; pinch/trigger a pearl to open its source.
## - The whole graph moves only through its bottom GrabBar pill
##   (GrabBarCollider, pinch or grip) and closes via the CloseOrb.

signal source_selected(id: String, title: String, url: String)
signal graph_moved()

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

const COLOR_IDEA := Color(0.86, 0.90, 0.96)
const COLOR_ACCENT := Color(0.62, 0.68, 0.76)
const PINCH_DRAG_THRESHOLD := 0.022
const GRAB_BAR_WIDTH := 0.24
const GRAB_BAR_POSITION := Vector3(0.0, -0.265, 0.02)
const GRAB_BAR_COLOR_IDLE := Color(0.95, 0.96, 0.98, 0.56)
const GRAB_BAR_COLOR_HOVER := Color(0.95, 0.96, 0.98, 0.88)
const GRAB_BAR_COLOR_DRAG := Color(0.95, 0.96, 0.98, 1.0)
const CLOSE_ORB_COLOR_IDLE := Color(0.92, 0.94, 0.98, 0.34)
const CLOSE_ORB_COLOR_HOVER := Color(0.96, 0.42, 0.44, 0.88)
const CLOSE_ORB_OFFSET := Vector3(-0.15, 0.0, 0.0)

@export var affordance_path: NodePath = ^"Affordance"

var _crystal: MeshInstance3D
var _halo: MeshInstance3D
var _light: OmniLight3D
var _title_label: Label3D
var _satellites_root: Node3D
var _lines_mesh: MeshInstance3D
var _immediate_mesh: ImmediateMesh
var _affordance: Node3D
var _collider: Area3D
var _xr: XRManagerScript

var _grab_bar_root: Node3D
var _grab_bar_mesh: MeshInstance3D
var _grab_bar_mat: StandardMaterial3D
var _grab_bar_area: Area3D
var _grab_bar_hovered := false
var _close_orb_mesh: MeshInstance3D
var _close_orb_mat: StandardMaterial3D
var _close_orb_area: Area3D
var _close_orb_hovered := false
var _close_consumed: Array[bool] = [false, false]
var _trigger_consumed: Array[bool] = [false, false]

var _sources: Array[Dictionary] = [
	{
		"id": "doc-spatial",
		"title": "Diseño Spatial UI",
		"badge": "SPEC",
		"url": "https://docs.google.com/spatial-pico-spec"
	},
	{
		"id": "web-wolvic",
		"title": "Wolvic WebXR",
		"badge": "WEB",
		"url": "https://wolvic.com/webxr-layers"
	}
]

var _dragging := false
var _dragging_hand := -1
var _drag_depth := 0.0
var _drag_offset := Vector3.ZERO
var _drag_via_pinch := false
var _direct_grab := false


func _ready() -> void:
	_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_affordance = get_node_or_null(affordance_path) as Node3D
	if _affordance != null:
		_affordance.visible = false
		var label := _affordance.get_node_or_null("Label") as Label3D
		if label != null:
			label.text = ""
	_setup_nodes()
	_rebuild_satellites()
	_sync_colliders_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_cancel_graph_drag()


func _set_area_enabled(area: Area3D, active: bool) -> void:
	if area == null or not is_instance_valid(area):
		return
	area.collision_layer = 2 if active else 0
	area.monitorable = active


func _sync_colliders_enabled() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	_set_area_enabled(_collider, active)
	_set_area_enabled(_grab_bar_area, active)
	_set_area_enabled(_close_orb_area, active)
	if _satellites_root != null:
		for child in _satellites_root.get_children():
			_set_area_enabled(child.get_node_or_null("PearlCollider") as Area3D, active)


func _cancel_graph_drag() -> void:
	if _dragging and _xr != null and _dragging_hand >= 0:
		if _drag_via_pinch:
			_xr.release_pinch(_dragging_hand, self)
		else:
			_xr.release_grip(_dragging_hand, self)
	_dragging = false
	_dragging_hand = -1
	_drag_via_pinch = false
	_direct_grab = false
	_update_grab_bar_visuals()


func _make_unshaded_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat


func _setup_nodes() -> void:
	# Central Idea Crystal: frosted silver glass instead of neon.
	_crystal = MeshInstance3D.new()
	_crystal.name = "IdeaCrystal"
	var prism := PrismMesh.new()
	prism.size = Vector3(0.045, 0.055, 0.045)
	_crystal.mesh = prism

	var crystal_mat := StandardMaterial3D.new()
	crystal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	crystal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	crystal_mat.albedo_color = Color(0.82, 0.87, 0.94, 0.86)
	crystal_mat.metallic = 0.30
	crystal_mat.roughness = 0.22
	crystal_mat.emission_enabled = true
	crystal_mat.emission = COLOR_IDEA
	crystal_mat.emission_energy_multiplier = 0.18
	_crystal.material_override = crystal_mat
	_crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_crystal)

	# Soft neutral point light.
	_light = OmniLight3D.new()
	_light.light_color = Color(0.88, 0.92, 0.98)
	_light.light_energy = 0.45
	_light.omni_range = 0.7
	add_child(_light)

	# Rotating Orbital Halo Ring.
	_halo = MeshInstance3D.new()
	_halo.name = "Halo"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.048
	torus.outer_radius = 0.052
	torus.rings = 36
	torus.ring_segments = 8
	_halo.mesh = torus
	_halo.rotation_degrees = Vector3(55, 0, 0)
	_halo.material_override = _make_unshaded_mat(Color(0.86, 0.90, 0.96, 0.32))
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_halo)

	# Central Title Label.
	_title_label = Label3D.new()
	_title_label.name = "TitleLabel"
	_title_label.font_size = 26
	_title_label.pixel_size = 0.0004
	_title_label.position = Vector3(0, 0.075, 0)
	_title_label.modulate = Color(0.94, 0.96, 0.99, 0.95)
	_title_label.outline_modulate = Color(0.06, 0.07, 0.09, 0.85)
	_title_label.outline_size = 4
	add_child(_title_label)

	# Root for Satellite Pearls and Constellation Lines.
	_satellites_root = Node3D.new()
	_satellites_root.name = "Satellites"
	add_child(_satellites_root)

	_lines_mesh = MeshInstance3D.new()
	_lines_mesh.name = "ConstellationLines"
	_immediate_mesh = ImmediateMesh.new()
	_lines_mesh.mesh = _immediate_mesh
	var lines_mat := StandardMaterial3D.new()
	lines_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lines_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lines_mat.albedo_color = Color(0.74, 0.80, 0.88, 0.42)
	_lines_mesh.material_override = lines_mat
	_lines_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lines_mesh)

	# Base collider kept for scene-graph compatibility and ghost-collider checks.
	_collider = Area3D.new()
	_collider.name = "Collider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.24
	shape.shape = sphere
	_collider.add_child(shape)
	add_child(_collider)

	_build_grab_bar()
	if _affordance != null and _affordance.has_method("set_label"):
		_affordance.set_label("")


func _build_grab_bar() -> void:
	_grab_bar_root = Node3D.new()
	_grab_bar_root.name = "GrabBar"
	_grab_bar_root.position = GRAB_BAR_POSITION
	add_child(_grab_bar_root)

	_grab_bar_mesh = MeshInstance3D.new()
	_grab_bar_mesh.name = "GrabBarPill"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.007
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
	bar_box.size = Vector3(GRAB_BAR_WIDTH + 0.02, 0.036, 0.036)
	bar_shape.shape = bar_box
	_grab_bar_area.add_child(bar_shape)
	_grab_bar_root.add_child(_grab_bar_area)

	_close_orb_mesh = MeshInstance3D.new()
	_close_orb_mesh.name = "CloseOrb"
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.015
	sphere_mesh.height = 0.030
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
	glyph.font_size = 28
	glyph.pixel_size = 0.00055
	glyph.position = CLOSE_ORB_OFFSET + Vector3(0.0, 0.0, 0.008)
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
	orb_box.size = Vector3(0.044, 0.044, 0.036)
	orb_shape.shape = orb_box
	_close_orb_area.add_child(orb_shape)
	_grab_bar_root.add_child(_close_orb_area)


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


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_cancel_graph_drag()
		return
	if _crystal != null:
		_crystal.rotation.y += delta * 0.45
		_crystal.rotation.x += delta * 0.2
	if _halo != null:
		_halo.rotation.z -= delta * 0.25
	if _update_grab_bar_and_close():
		return
	_process_active_drag()
	_process_new_grabs()


func _update_grab_bar_and_close() -> bool:
	_grab_bar_hovered = false
	_close_orb_hovered = false
	if _xr == null:
		_update_grab_bar_visuals()
		return false
	for hand: int in [0, 1]:
		if not _grab_bar_hovered and not _hit_on_grab_bar(hand).is_empty():
			_grab_bar_hovered = true
		if _hit_on_close_orb(hand):
			_close_orb_hovered = true
			var close_armed := true
			if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
				close_armed = bool(_xr.call("is_hand_pointer_armed", hand))
			if close_armed and _xr.is_trigger_just_pressed(hand):
				if not _close_consumed[hand] and not _trigger_consumed[hand]:
					_close_consumed[hand] = true
					_trigger_consumed[hand] = true
					_close_graph()
					return true
			elif not _xr.is_trigger_pressed(hand):
				_close_consumed[hand] = false
		elif not _xr.is_trigger_pressed(hand):
			_close_consumed[hand] = false
	_update_grab_bar_visuals()
	return false


func _close_graph() -> void:
	_cancel_graph_drag()
	if _close_orb_mesh != null and is_instance_valid(_close_orb_mesh):
		SpatialAudioScript.play_click(get_tree(), _close_orb_mesh.global_position)
	visible = false
	_sync_colliders_enabled()


func _hit_on_grab_bar(hand: int) -> Dictionary:
	if _grab_bar_root == null or _xr == null:
		return {}
	var half_x: float = GRAB_BAR_WIDTH * 0.5 + 0.01
	if _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				var local_g: Vector3 = _grab_bar_root.to_local(gp)
				if absf(local_g.x) <= half_x and absf(local_g.y) <= 0.032 and absf(local_g.z) <= 0.048:
					return {"position": gp, "direct": true}
	if _xr.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			var local_t: Vector3 = _grab_bar_root.to_local(tip_pos)
			if absf(local_t.x) <= half_x and absf(local_t.y) <= 0.032 and absf(local_t.z) <= 0.048:
				return {"position": tip_pos, "direct": true}
	if _grab_bar_area != null and get_world_3d() != null:
		var origin: Vector3 = _xr.get_aim_origin(hand)
		var direction: Vector3 = _xr.get_aim_direction(hand)
		if direction.length_squared() > 0.0001:
			var hit := _raycast(origin, origin + direction.normalized() * 10.0)
			if not hit.is_empty() and hit.get("collider") == _grab_bar_area:
				return {"position": hit["position"] as Vector3, "direct": false}
	return {}


func _hit_on_close_orb(hand: int) -> bool:
	if _close_orb_mesh == null or _xr == null:
		return false
	# Ray only: no fingertip-proximity clicks.
	if _close_orb_area != null and get_world_3d() != null:
		var origin: Vector3 = _xr.get_aim_origin(hand)
		var direction: Vector3 = _xr.get_aim_direction(hand)
		if direction.length_squared() > 0.0001:
			var hit := _raycast(origin, origin + direction.normalized() * 10.0)
			if not hit.is_empty() and hit.get("collider") == _close_orb_area:
				return true
	return false


func _rebuild_satellites() -> void:
	for child in _satellites_root.get_children():
		child.queue_free()

	_title_label.text = "Ideas (%d)" % _sources.size()

	_immediate_mesh.clear_surfaces()
	_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var count := _sources.size()
	for i in range(count):
		var source: Dictionary = _sources[i]
		var angle := (float(i) / maxf(1.0, float(count))) * TAU + 0.4
		var dist := 0.20 + float(i % 2) * 0.04
		var pos := Vector3(cos(angle) * dist, sin(angle) * (dist * 0.7), sin(angle * 2.0) * 0.06)

		var pearl := Node3D.new()
		pearl.name = "Satellite_%s" % source.get("id", str(i))
		pearl.position = pos

		var mesh_inst := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.014
		sphere.height = 0.028
		mesh_inst.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.albedo_color = Color(0.72, 0.78, 0.86, 0.96)
		mat.emission_enabled = true
		mat.emission = COLOR_IDEA
		mat.emission_energy_multiplier = 0.14
		mat.roughness = 0.30
		mat.metallic = 0.35
		mesh_inst.material_override = mat
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pearl.add_child(mesh_inst)

		var label := Label3D.new()
		var title_str: String = source.get("title", "Fuente")
		label.text = title_str.substr(0, 18)
		label.font_size = 20
		label.pixel_size = 0.00035
		label.position = Vector3(0, 0.026, 0)
		label.modulate = Color(0.94, 0.96, 0.99, 0.95)
		label.outline_modulate = Color(0.06, 0.07, 0.09, 0.85)
		label.outline_size = 4
		pearl.add_child(label)

		var pearl_area := Area3D.new()
		pearl_area.name = "PearlCollider"
		pearl_area.collision_layer = 2
		pearl_area.collision_mask = 0
		pearl_area.monitorable = true
		var col_shape := CollisionShape3D.new()
		var col_sphere := SphereShape3D.new()
		col_sphere.radius = 0.028
		col_shape.shape = col_sphere
		pearl_area.add_child(col_shape)
		pearl.add_child(pearl_area)

		_satellites_root.add_child(pearl)

		_immediate_mesh.surface_add_vertex(Vector3.ZERO)
		_immediate_mesh.surface_add_vertex(pos)

	_immediate_mesh.surface_end()
	_sync_colliders_enabled()


func _current_graph_point(hand: int, direct: bool, depth: float) -> Vector3:
	if direct and _xr != null and _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	var origin: Vector3 = _xr.get_aim_origin(hand)
	var dir: Vector3 = _xr.get_aim_direction(hand)
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * depth
	return origin


func _select_pearl_at_hand(hand: int) -> bool:
	if _xr == null:
		return false
	var origin := _xr.get_aim_origin(hand)
	var dir := _xr.get_aim_direction(hand)
	if dir == Vector3.ZERO:
		return false
	var hit := _raycast(origin, origin + dir.normalized() * 10.0)
	if hit.is_empty():
		return false
	var col: Object = hit.get("collider")
	for i in range(_sources.size()):
		var node_name := "Satellite_%s" % _sources[i].get("id", str(i))
		var pearl := _satellites_root.get_node_or_null(node_name)
		if pearl != null and pearl.get_node_or_null("PearlCollider") == col:
			var src: Dictionary = _sources[i]
			source_selected.emit(src.get("id", ""), src.get("title", ""), src.get("url", ""))
			SpatialAudioScript.play_click(get_tree(), pearl.global_position)
			return true
	return false


func _begin_graph_drag(hand: int, hit_pos: Vector3, direct: bool, via_pinch: bool) -> void:
	_dragging = true
	_dragging_hand = hand
	_drag_via_pinch = via_pinch
	_direct_grab = direct
	_drag_depth = 0.0 if direct else maxf(_xr.get_aim_origin(hand).distance_to(hit_pos), 0.12)
	_drag_offset = global_position - hit_pos
	SpatialAudioScript.play_grab(get_tree(), global_position)
	_update_grab_bar_visuals()


func _process_active_drag() -> void:
	if not _dragging or _xr == null:
		return
	var holding: bool = _xr.is_trigger_pressed(_dragging_hand) if _drag_via_pinch else _xr.is_grip_pressed(_dragging_hand)
	if not holding:
		if _drag_via_pinch:
			_xr.release_pinch(_dragging_hand, self)
		else:
			_xr.release_grip(_dragging_hand, self)
		_dragging = false
		_dragging_hand = -1
		_drag_via_pinch = false
		_direct_grab = false
		SpatialAudioScript.play_release(get_tree(), global_position)
		_update_grab_bar_visuals()
		graph_moved.emit()
		return
	var pt := _current_graph_point(_dragging_hand, _direct_grab, _drag_depth)
	if pt != Vector3.ZERO:
		global_position = pt + _drag_offset


func _process_new_grabs() -> void:
	if _dragging or _xr == null:
		return
	for hand: int in [0, 1]:
		if not _xr.is_trigger_pressed(hand):
			_trigger_consumed[hand] = false
	# Tap/pinch pearls (or controller trigger) selects a source.
	for hand: int in [0, 1]:
		var armed: bool = true
		if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
			armed = bool(_xr.call("is_hand_pointer_armed", hand))
		if armed and _xr.is_trigger_just_pressed(hand):
			if _trigger_consumed[hand]:
				continue
			if _hit_on_grab_bar(hand).is_empty() and _hit_on_close_orb(hand) == false:
				if _select_pearl_at_hand(hand):
					_trigger_consumed[hand] = true
					return
	# Move the graph only through its bottom GrabBarCollider.
	for hand: int in [0, 1]:
		if _xr.can_claim_grip_press(hand, self):
			var bar_hit := _hit_on_grab_bar(hand)
			if not bar_hit.is_empty() and _xr.claim_grip(hand, self):
				_begin_graph_drag(hand, bar_hit["position"] as Vector3, bool(bar_hit.get("direct", false)), false)
				return
		if _xr.can_claim_pinch_press(hand, self):
			var pinch_hit := _hit_on_grab_bar(hand)
			if not pinch_hit.is_empty() and _xr.claim_pinch(hand, self):
				_begin_graph_drag(hand, pinch_hit["position"] as Vector3, bool(pinch_hit.get("direct", false)), true)
				return


func _raycast(from: Vector3, to: Vector3) -> Dictionary:
	if get_world_3d() == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, 0x0002)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	return get_world_3d().direct_space_state.intersect_ray(query)


## Adds a new source to the Mind Map and rebuilds links.
func add_source(id: String, title: String, badge: String, url: String) -> void:
	for src in _sources:
		if src.get("id") == id:
			return
	_sources.append({"id": id, "title": title, "badge": badge, "url": url})
	_rebuild_satellites()
	SpatialAudioScript.play_chime(get_tree(), global_position)


func get_sources() -> Array[Dictionary]:
	return _sources

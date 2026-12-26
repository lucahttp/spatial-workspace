class_name IdeaGraph3D
extends "res://scripts/ui/spatial_volume_root.gd"
## 3D Mind Map & Knowledge Graph ported from Three.js IdeaGraph.tsx.
##
## visionOS layout:
## - Frosted silver/slate central crystal with muted constellation links.
## - Satellite pearl nodes; pinch/trigger a pearl to open its source.
## - The whole graph moves only through its bottom GrabBar pill
##   (GrabBarCollider, pinch or grip) and closes via the CloseOrb.

signal source_selected(id: String, title: String, url: String)
signal source_hovered(id: String)
signal source_lock_changed(id: String)
signal graph_moved()

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const HoverDwellScript := preload("res://scripts/ui/spatial_hover_dwell.gd")
const ManipulationMathScript := preload("res://scripts/ui/spatial_manipulation_math.gd")

const COLOR_IDEA := Color(0.86, 0.90, 0.96)
const COLOR_ACCENT := Color(0.62, 0.68, 0.76)
const PINCH_DRAG_THRESHOLD := 0.022
const GRAB_BAR_WIDTH := 0.24
const GRAB_BAR_POSITION := Vector3(0.0, -0.268, 0.045)
const GRAB_BAR_COLOR_IDLE := Color(0.9490, 0.9412, 0.9608, 0.56)
const GRAB_BAR_COLOR_HOVER := Color(0.9490, 0.9412, 0.9608, 0.90)
const GRAB_BAR_COLOR_DRAG := Color(0.9412, 0.9412, 0.9412, 1.0)
const CLOSE_ORB_COLOR_IDLE := Color(0.1490, 0.1333, 0.1647, 0.86)
const CLOSE_ORB_COLOR_HOVER := Color(1.0, 0.1882, 0.2824, 0.96)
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
		"badge": "Especificación",
		"url": "https://docs.google.com/spatial-pico-spec"
	},
	{
		"id": "web-wolvic",
		"title": "Wolvic WebXR",
		"badge": "Web",
		"url": "https://wolvic.com/webxr-layers"
	}
]

var _dragging := false
var _dragging_hand := -1
var _drag_depth := 0.0
var _drag_offset := Vector3.ZERO
var _drag_start_hand_dist := 0.0
var _reel_start_depth := 0.0
var _drag_via_pinch := false
var _direct_grab := false

# Project mode: project-provided sources with hover/lock + target links.
var _project_mode := false
var _node_targets: Dictionary = {}
var _hovered_source_id: String = ""
var _locked_source_id: String = ""
var _highlighted_target: String = ""
var _highlight_until_ms: int = 0
var _source_pearls: Dictionary = {}
var _hover_dwell = HoverDwellScript.new()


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
	if _hover_dwell != null and not _hover_dwell.detail_expanded_changed.is_connected(_on_idea_dwell_changed):
		_hover_dwell.detail_expanded_changed.connect(_on_idea_dwell_changed)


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
	var chrome := get_surface_chrome()
	chrome.attach(self, GRAB_BAR_POSITION, GRAB_BAR_WIDTH, GRAB_BAR_WIDTH + 0.02, true, 0.007, 0.030)
	_grab_bar_root = chrome.root
	_grab_bar_root.name = "GrabBar"
	_grab_bar_mesh = chrome.grab_bar_mesh
	_grab_bar_mat = chrome.grab_bar_mat
	_grab_bar_area = chrome.grab_bar_area
	_close_orb_mesh = chrome.close_orb_mesh
	_close_orb_mat = chrome.close_orb_mat
	_close_orb_area = chrome.close_orb_area


func _update_grab_bar_visuals() -> void:
	get_surface_chrome().apply_visuals(_dragging)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_cancel_graph_drag()
		return
	if _crystal != null:
		_crystal.rotation.y += delta * 0.45
		_crystal.rotation.x += delta * 0.2
	if _halo != null:
		_halo.rotation.z -= delta * 0.25
	if _project_mode and not _hovered_source_id.is_empty() and _locked_source_id.is_empty() and _hover_dwell != null:
		_hover_dwell.step(delta)
	if _project_mode and not _highlighted_target.is_empty() and _highlight_until_ms > 0 and Time.get_ticks_msec() >= _highlight_until_ms:
		_highlighted_target = ""
		_highlight_until_ms = 0
		_update_project_highlight()
	if _xr == null:
		return
	if _update_grab_bar_and_close():
		return
	_process_active_drag()
	_process_new_grabs()
	if _project_mode:
		_update_project_hover()


func _update_grab_bar_and_close() -> bool:
	var state: Dictionary = get_surface_chrome().update_interaction(_xr, self, _dragging, false)
	_grab_bar_hovered = bool(state.get("hovered_bar", false))
	_close_orb_hovered = bool(state.get("hovered_close", false))
	if bool(state.get("close_requested", false)):
		_close_graph()
		return true
	return false


func _close_graph() -> void:
	_cancel_graph_drag()
	if _close_orb_mesh != null and is_instance_valid(_close_orb_mesh):
		SpatialAudioScript.play_click(get_tree(), _close_orb_mesh.global_position)
	visible = false
	_sync_colliders_enabled()


func _hit_on_grab_bar(hand: int) -> Dictionary:
	return get_surface_chrome().hit_grab_bar(_xr, hand, self, false, 0.010, 0.032, 0.048)


func _hit_on_close_orb(hand: int) -> bool:
	return get_surface_chrome().hit_close_orb(_xr, hand, self)


func _rebuild_satellites() -> void:
	for child in _satellites_root.get_children():
		_satellites_root.remove_child(child)
		child.queue_free()
	_source_pearls.clear()

	if _project_mode:
		_title_label.text = "IDEA Y FUENTES (%d)" % _sources.size()
	else:
		_title_label.text = "Ideas (%d)" % _sources.size()

	_immediate_mesh.clear_surfaces()
	_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var count := _sources.size()
	for i in range(count):
		var source: Dictionary = _sources[i]
		var source_id: String = String(source.get("id", str(i)))
		var angle := (float(i) / maxf(1.0, float(count))) * TAU + 0.4
		var dist := 0.20 + float(i % 2) * 0.04
		if _project_mode:
			dist = 0.23 + float(i % 2) * 0.03
		var pos := Vector3(cos(angle) * dist, sin(angle) * (dist * 0.7), sin(angle * 2.0) * 0.06)

		var pearl := Node3D.new()
		pearl.name = "Satellite_%s" % source_id
		pearl.position = pos

		var mesh_inst := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.015 if _project_mode else 0.014
		sphere.height = sphere.radius * 2.0
		mesh_inst.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		var accent: Color = COLOR_ACCENT
		if _project_mode:
			accent = Color.from_string(String(source.get("color", "")), Color(0.42, 0.78, 0.95, 1.0))
		mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.96)
		mat.emission_enabled = true
		mat.emission = accent
		mat.emission_energy_multiplier = 0.75 if _project_mode else 0.14
		mat.roughness = 0.30
		mat.metallic = 0.35
		mesh_inst.material_override = mat
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pearl.add_child(mesh_inst)

		var title_str: String = String(source.get("title", "Fuente"))
		if _project_mode:
			var title_lbl := Label3D.new()
			title_lbl.name = "Title"
			title_lbl.text = title_str.substr(0, 28)
			title_lbl.font_size = 26
			title_lbl.pixel_size = 0.00048
			title_lbl.position = Vector3(0, 0.040, 0)
			title_lbl.modulate = Color(0.96, 0.98, 1.0, 0.98)
			title_lbl.outline_modulate = Color(0.03, 0.05, 0.10, 0.88)
			title_lbl.outline_size = 6
			title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			pearl.add_child(title_lbl)
			var subtitle_str: String = String(source.get("subtitle", ""))
			if not subtitle_str.is_empty():
				var sub_lbl := Label3D.new()
				sub_lbl.name = "Subtitle"
				sub_lbl.text = subtitle_str.substr(0, 40)
				sub_lbl.font_size = 18
				sub_lbl.pixel_size = 0.00042
				sub_lbl.position = Vector3(0, -0.036, 0)
				sub_lbl.modulate = Color(0.72, 0.82, 0.96, 0.95)
				sub_lbl.outline_modulate = Color(0.03, 0.05, 0.10, 0.86)
				sub_lbl.outline_size = 5
				sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				pearl.add_child(sub_lbl)
		else:
			var label := Label3D.new()
			label.name = "Title"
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
		col_sphere.radius = 0.036 if _project_mode else 0.028
		col_shape.shape = col_sphere
		pearl_area.add_child(col_shape)
		pearl.add_child(pearl_area)

		_satellites_root.add_child(pearl)
		_source_pearls[source_id] = pearl

		_immediate_mesh.surface_add_vertex(Vector3.ZERO)
		_immediate_mesh.surface_add_vertex(pos)

	_immediate_mesh.surface_end()
	_sync_colliders_enabled()
	if _project_mode:
		_update_project_highlight()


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


func _select_pearl_by_id(source_id: String) -> bool:
	for i in range(_sources.size()):
		var src: Dictionary = _sources[i]
		var src_id: String = String(src.get("id", ""))
		if src_id != source_id:
			continue
		var node_name := "Satellite_%s" % src.get("id", str(i))
		var pearl := _satellites_root.get_node_or_null(node_name) as Node3D
		source_selected.emit(src_id, String(src.get("title", "")), String(src.get("url", "")))
		if _project_mode:
			if _locked_source_id == src_id:
				_locked_source_id = ""
			else:
				_locked_source_id = src_id
			source_lock_changed.emit(_locked_source_id)
			_update_project_highlight()
		SpatialAudioScript.play_click(get_tree(), pearl.global_position if pearl != null else global_position)
		return true
	return false


func _near_pearl_id(hand: int, radius: float = 0.055) -> String:
	if _xr == null or not _xr.is_using_bare_hand(hand):
		return ""
	if _xr.has_method("is_hand_in_rest_zone") and bool(_xr.call("is_hand_in_rest_zone", hand)):
		return ""
	if _xr.has_method("is_hand_occluded_by_other") and bool(_xr.call("is_hand_occluded_by_other", hand)):
		return ""
	var best_id: String = ""
	var best_dist: float = radius
	for method_name in ["get_hand_index_tip_position", "get_hand_grab_point"]:
		if not _xr.has_method(method_name):
			continue
		var info: Dictionary = _xr.call(method_name, hand)
		if not bool(info.get("active", false)):
			continue
		var pos: Vector3 = info.get("position", Vector3.ZERO) as Vector3
		if pos == Vector3.ZERO or not pos.is_finite():
			continue
		for sid_v in _source_pearls.keys():
			var sid: String = String(sid_v)
			var pearl_v: Variant = _source_pearls[sid]
			if not (pearl_v is Node3D) or not is_instance_valid(pearl_v):
				continue
			var d: float = (pearl_v as Node3D).global_position.distance_to(pos)
			if d <= best_dist:
				best_dist = d
				best_id = sid
	return best_id


func _select_pearl_at_hand(hand: int) -> bool:
	if _xr == null:
		return false
	var near_id: String = _near_pearl_id(hand)
	if not near_id.is_empty():
		return _select_pearl_by_id(near_id)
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
			return _select_pearl_by_id(String(_sources[i].get("id", "")))
	return false


func _begin_graph_drag(hand: int, hit_pos: Vector3, direct: bool, via_pinch: bool) -> void:
	_dragging = true
	_dragging_hand = hand
	_drag_via_pinch = via_pinch
	_direct_grab = direct
	_drag_depth = 0.0 if direct else maxf(_xr.get_aim_origin(hand).distance_to(hit_pos), 0.12)
	_reel_start_depth = _drag_depth
	_drag_start_hand_dist = 0.0
	if not direct and is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			_drag_start_hand_dist = cam.global_position.distance_to(_xr.get_aim_origin(hand))
	_drag_offset = global_position - hit_pos
	SpatialAudioScript.play_grab(get_tree(), global_position)
	_update_grab_bar_visuals()


func _process_active_drag() -> void:
	if not _dragging or _xr == null:
		return
	var dt: float = maxf(get_process_delta_time(), 0.004)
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
		_drag_start_hand_dist = 0.0
		_reel_start_depth = 0.0
		SpatialAudioScript.play_release(get_tree(), global_position)
		_update_grab_bar_visuals()
		graph_moved.emit()
		return
	if not _direct_grab and _xr.is_using_bare_hand(_dragging_hand) and is_inside_tree() and _drag_start_hand_dist > 0.0:
		var cam_r := get_viewport().get_camera_3d()
		if cam_r != null:
			var cur_hd: float = cam_r.global_position.distance_to(_xr.get_aim_origin(_dragging_hand))
			_drag_depth = ManipulationMathScript.compute_nonlinear_reel_depth(_reel_start_depth, cur_hd - _drag_start_hand_dist, 0.42, 3.0, 1.65)
	var pt := _current_graph_point(_dragging_hand, _direct_grab, _drag_depth)
	if pt != Vector3.ZERO:
		var target_pos: Vector3 = pt + _drag_offset
		global_position = global_position.lerp(target_pos, clampf(1.0 - exp(-20.0 * dt), 0.0, 1.0))
	if is_inside_tree():
		var cam_y := get_viewport().get_camera_3d()
		if cam_y != null:
			var to_cam := cam_y.global_position - global_position
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.04:
				rotation.y = lerp_angle(rotation.y, atan2(to_cam.x, to_cam.z), clampf(dt * 6.0, 0.0, 1.0))


func _process_new_grabs() -> void:
	if _dragging or _xr == null:
		return
	for hand: int in [0, 1]:
		if not _xr.is_trigger_pressed(hand):
			_trigger_consumed[hand] = false
	# Tap/pinch pearls (direct near-field fingertip OR armed ray) selects a source.
	for hand: int in [0, 1]:
		var near_id: String = _near_pearl_id(hand)
		var armed: bool = true
		if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
			armed = bool(_xr.call("is_hand_pointer_armed", hand)) or not near_id.is_empty()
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


# --- Project mode API -------------------------------------------------------

func set_project_nodes(nodes: Array, prefix_title: String = "") -> void:
	_project_mode = true
	_sources.clear()
	_node_targets.clear()
	_hovered_source_id = ""
	_locked_source_id = ""
	_highlighted_target = ""
	_highlight_until_ms = 0
	for node_v in nodes:
		if not (node_v is Dictionary):
			continue
		var node: Dictionary = node_v as Dictionary
		var sid: String = String(node.get("id", node.get("label", ""))).strip_edges()
		if sid.is_empty():
			continue
		var targets: Array = []
		var tv: Variant = node.get("targets", [])
		if tv is Array:
			for t in (tv as Array):
				var ts: String = String(t).strip_edges()
				if not ts.is_empty():
					targets.append(ts)
		_node_targets[sid] = targets
		_sources.append({
			"id": sid,
			"title": String(node.get("label", node.get("title", sid))),
			"subtitle": String(node.get("subtitle", "")),
			"badge": String(node.get("badge", "")),
			"url": String(node.get("url", "")),
			"color": _color_to_hex(node.get("color", "")),
			"core": bool(node.get("core", false)),
			"targets": targets,
		})
	if _satellites_root != null and is_instance_valid(_satellites_root) and _satellites_root.is_inside_tree():
		_rebuild_satellites()


func _color_to_hex(value: Variant) -> String:
	if value is Color:
		return "#" + (value as Color).to_html(false)
	if value == null:
		return ""
	return String(value)


## Adds or updates a single project node without dropping hover/lock state.
func upsert_project_node(node: Dictionary) -> bool:
	if not _project_mode:
		_project_mode = true
	var nid: String = String(node.get("id", node.get("label", ""))).strip_edges()
	if nid.is_empty():
		return false
	var targets: Array = []
	var tv: Variant = node.get("targets", [])
	if tv is Array:
		for t in (tv as Array):
			var ts: String = String(t).strip_edges()
			if not ts.is_empty():
				targets.append(ts)
	var entry: Dictionary = {
		"id": nid,
		"title": String(node.get("label", node.get("title", nid))),
		"subtitle": String(node.get("subtitle", "")),
		"badge": String(node.get("badge", "")),
		"url": String(node.get("url", "")),
		"color": _color_to_hex(node.get("color", "")),
		"core": bool(node.get("core", false)),
		"targets": targets,
	}
	_node_targets[nid] = targets
	var replaced: bool = false
	for i in range(_sources.size()):
		if String(_sources[i].get("id", "")) == nid:
			_sources[i] = entry
			replaced = true
			break
	if not replaced:
		_sources.append(entry)
	if _satellites_root != null and is_instance_valid(_satellites_root) and _satellites_root.is_inside_tree():
		_rebuild_satellites()
	return not replaced


func remove_project_node(node_id: String) -> bool:
	var clean: String = node_id.strip_edges()
	if clean.is_empty() or not _node_targets.has(clean):
		return false
	_node_targets.erase(clean)
	for i in range(_sources.size() - 1, -1, -1):
		if String(_sources[i].get("id", "")) == clean:
			_sources.remove_at(i)
	if _hovered_source_id == clean:
		_hovered_source_id = ""
	if _locked_source_id == clean:
		_locked_source_id = ""
	if _satellites_root != null and is_instance_valid(_satellites_root) and _satellites_root.is_inside_tree():
		_rebuild_satellites()
	return true


func update_project_node(node_id: String, title_text: String, subtitle_text: String = "") -> void:
	for i in range(_sources.size()):
		if String(_sources[i].get("id", "")) == node_id:
			_sources[i]["title"] = title_text
			_sources[i]["subtitle"] = subtitle_text
			break
	var pearl_v: Variant = _source_pearls.get(node_id, null)
	if pearl_v is Node3D and is_instance_valid(pearl_v):
		var pearl: Node3D = pearl_v as Node3D
		var title_lbl := pearl.get_node_or_null("Title") as Label3D
		if title_lbl != null:
			title_lbl.text = title_text.substr(0, 28)
		var sub_lbl := pearl.get_node_or_null("Subtitle") as Label3D
		if sub_lbl != null:
			sub_lbl.text = subtitle_text.substr(0, 40)


func _update_project_hover() -> void:
	if _xr == null or _dragging:
		return
	var best_id: String = ""
	var best_dist: float = 1.0e9
	for hand in [0, 1]:
		var near_id: String = _near_pearl_id(hand)
		if not near_id.is_empty():
			best_id = near_id
			best_dist = 0.0
			break
		var armed: bool = true
		if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
			armed = bool(_xr.call("is_hand_pointer_armed", hand))
		if not armed:
			continue
		var origin: Vector3 = _xr.get_aim_origin(hand)
		var direction: Vector3 = _xr.get_aim_direction(hand)
		if direction.length_squared() < 0.000001:
			continue
		var hit: Dictionary = _raycast(origin, origin + direction.normalized() * 8.0)
		if hit.is_empty():
			continue
		var col: Variant = hit.get("collider", null)
		if col == null:
			continue
		for sid_v in _source_pearls.keys():
			var sid: String = String(sid_v)
			var pearl_v: Variant = _source_pearls[sid]
			if not (pearl_v is Node3D) or not is_instance_valid(pearl_v):
				continue
			var pearl: Node3D = pearl_v as Node3D
			if pearl.get_node_or_null("PearlCollider") == col:
				var hit_pos_v: Variant = hit.get("position", origin)
				var hit_pos: Vector3 = hit_pos_v if hit_pos_v is Vector3 else origin
				var dist: float = origin.distance_to(hit_pos)
				if dist < best_dist:
					best_dist = dist
					best_id = sid
				break
	if best_id != _hovered_source_id:
		_hovered_source_id = best_id
		if _hover_dwell != null:
			_hover_dwell.set_hovering(false)
			if not _hovered_source_id.is_empty():
				_hover_dwell.set_hovering(true)
		_update_project_highlight()
		source_hovered.emit(_hovered_source_id)


func _on_idea_dwell_changed(_expanded: bool, _reason: String) -> void:
	_update_project_highlight()
	source_hovered.emit(_hovered_source_id)


func _is_highlight_active() -> bool:
	if _highlighted_target.is_empty():
		return false
	if _highlight_until_ms <= 0 or Time.get_ticks_msec() < _highlight_until_ms:
		return true
	_highlighted_target = ""
	_highlight_until_ms = 0
	return false


func _node_matches_highlight(sid: String) -> bool:
	if not _is_highlight_active():
		return false
	var tv: Variant = _node_targets.get(sid, [])
	if tv is Array:
		return (tv as Array).has(_highlighted_target)
	return false


func get_nodes_for_target(item_id: String) -> Array[String]:
	var out: Array[String] = []
	var clean: String = item_id.strip_edges()
	if clean.is_empty():
		return out
	for sid_v in _node_targets.keys():
		var sid: String = String(sid_v)
		var tv: Variant = _node_targets.get(sid, [])
		if tv is Array and (tv as Array).has(clean):
			out.append(sid)
	return out


## Reverse coupling: focusing/hovering a surface pulses every Idea Map node
## linked to that item. Returns the list of highlighted node ids.
func set_highlighted_target(item_id: String, hold_ms: int = 1600) -> Array[String]:
	var clean: String = item_id.strip_edges()
	var matched: Array[String] = get_nodes_for_target(clean)
	if matched.is_empty():
		_highlighted_target = ""
		_highlight_until_ms = 0
		_update_project_highlight()
		return matched
	_highlighted_target = clean
	_highlight_until_ms = Time.get_ticks_msec() + maxi(0, hold_ms) if hold_ms > 0 else 0
	_update_project_highlight()
	return matched


func get_highlighted_target() -> String:
	return _highlighted_target if _is_highlight_active() else ""


func _update_project_highlight() -> void:
	if not _project_mode:
		return
	var dwell_expanded: bool = _hover_dwell != null and _hover_dwell.is_detail_expanded()
	var brief_active: bool = _hover_dwell != null and _hover_dwell.is_brief_hover_active()
	var highlight_active: bool = _is_highlight_active()
	for sid_v in _source_pearls.keys():
		var sid: String = String(sid_v)
		var pearl_v: Variant = _source_pearls[sid]
		if not (pearl_v is Node3D) or not is_instance_valid(pearl_v):
			continue
		var pearl: Node3D = pearl_v as Node3D
		var is_locked: bool = sid == _locked_source_id
		var is_hovered: bool = sid == _hovered_source_id
		var is_highlighted: bool = highlight_active and _node_matches_highlight(sid)
		var show_detail: bool = is_locked or (is_hovered and dwell_expanded)
		if show_detail:
			pearl.scale = Vector3.ONE * 1.22
		elif is_highlighted or (is_hovered and brief_active):
			pearl.scale = Vector3.ONE * 1.12
		else:
			pearl.scale = Vector3.ONE
		var sub_lbl := pearl.get_node_or_null("Subtitle") as Label3D
		if sub_lbl != null:
			sub_lbl.modulate.a = 0.96 if show_detail else 0.0


func get_active_tether_node() -> String:
	if not _locked_source_id.is_empty():
		return _locked_source_id
	if not _hovered_source_id.is_empty() and _hover_dwell != null and _hover_dwell.is_detail_expanded():
		return _hovered_source_id
	if _is_highlight_active():
		var matched: Array[String] = get_nodes_for_target(_highlighted_target)
		if not matched.is_empty():
			return matched[0]
	return ""


func set_hover_dwell_delay_sec(sec: float) -> void:
	if _hover_dwell != null:
		_hover_dwell.set_detail_delay_sec(sec)


func set_hovered_node_for_test(node_id: String) -> void:
	var next: String = node_id.strip_edges()
	if not next.is_empty() and not _node_targets.has(next):
		next = ""
	if next != _hovered_source_id:
		_hovered_source_id = next
		if _hover_dwell != null:
			_hover_dwell.set_hovering(false)
			if not _hovered_source_id.is_empty():
				_hover_dwell.set_hovering(true)
		_update_project_highlight()
		source_hovered.emit(_hovered_source_id)


func advance_hover_dwell_for_test(delta: float) -> String:
	if _hover_dwell == null:
		return "rest"
	if not _hovered_source_id.is_empty() and not _hover_dwell.is_hovering():
		_hover_dwell.set_hovering(true)
	_hover_dwell.step(delta)
	_update_project_highlight()
	return _hover_dwell.get_state_name()


func is_hover_dwell_expanded() -> bool:
	return _hover_dwell != null and _hover_dwell.is_detail_expanded()


func get_dwell_state() -> String:
	return _hover_dwell.get_state_name() if _hover_dwell != null else "rest"


func set_locked_node(node_id: String) -> void:
	var next: String = node_id.strip_edges()
	if not next.is_empty() and not _node_targets.has(next):
		next = ""
	if next == _locked_source_id:
		return
	_locked_source_id = next
	_update_project_highlight()
	source_lock_changed.emit(_locked_source_id)


func get_node_targets(node_id: String) -> Array:
	var tv: Variant = _node_targets.get(node_id, [])
	if tv is Array:
		return (tv as Array).duplicate()
	return []


func get_node_world_position(node_id: String) -> Vector3:
	var pearl_v: Variant = _source_pearls.get(node_id, null)
	if pearl_v is Node3D and is_instance_valid(pearl_v):
		return (pearl_v as Node3D).global_position
	return global_position


func get_node_count() -> int:
	return _sources.size()


func get_hovered_source_id() -> String:
	return _hovered_source_id


func get_locked_source_id() -> String:
	return _locked_source_id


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

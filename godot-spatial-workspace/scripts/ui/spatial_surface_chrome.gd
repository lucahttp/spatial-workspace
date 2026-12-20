class_name SpatialSurfaceChrome
extends RefCounted
## Shared visionOS bottom-bar chrome (GrabBar pill + CloseOrb) used by every
## Window (SpatialWindow3D / SpatialPanel3D / SpatialNote) and Volume
## (SpatialVolumeRoot / SpatialVolume3D / ThinkingOrb / DocumentCarousel3D /
## IdeaGraph3D) so grab, hover, close and pointer-gating rules live in one place.

const GRAB_COLLISION_LAYER := 2

const GRAB_BAR_GLASS_IDLE := Color(0.95, 0.96, 0.98, 0.56)
const GRAB_BAR_GLASS_HOVER := Color(1.0, 1.0, 1.0, 0.88)
const GRAB_BAR_GLASS_DRAG := Color(1.0, 1.0, 1.0, 1.0)
const CLOSE_ORB_GLASS_IDLE := Color(0.92, 0.94, 0.98, 0.34)
const CLOSE_ORB_GLASS_HOVER := Color(0.96, 0.42, 0.44, 0.88)

var root: Node3D = null
var grab_bar_mesh: MeshInstance3D = null
var grab_bar_mat: StandardMaterial3D = null
var grab_bar_area: Area3D = null
var close_orb_mesh: MeshInstance3D = null
var close_orb_mat: StandardMaterial3D = null
var close_orb_area: Area3D = null
var close_glyph: Label3D = null

var half_width: float = 0.12
var bar_hovered: bool = false
var close_hovered: bool = false
var _close_trigger_consumed: Array[bool] = [false, false]


## Builds and attaches GrabBar + CloseOrb under [param parent] at [param local_pos].
func attach(
	parent: Node3D,
	local_pos: Vector3,
	bar_width: float = 0.24,
	collider_width: float = -1.0,
	show_close_orb: bool = true,
	bar_radius: float = 0.007,
	close_offset_x: float = 0.042
) -> Node3D:
	if parent == null:
		return null
	if root != null and is_instance_valid(root):
		root.queue_free()
	root = Node3D.new()
	root.name = "GrabBarRoot"
	root.position = local_pos
	parent.add_child(root)

	var clamped_w: float = maxf(bar_width, 0.10)
	half_width = clamped_w * 0.5

	grab_bar_mesh = MeshInstance3D.new()
	grab_bar_mesh.name = "GrabBar"
	var pill := CapsuleMesh.new()
	pill.radius = bar_radius
	pill.height = clamped_w
	pill.radial_segments = 12
	pill.rings = 4
	grab_bar_mesh.mesh = pill
	grab_bar_mesh.rotation.z = PI * 0.5
	grab_bar_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	grab_bar_mat = StandardMaterial3D.new()
	grab_bar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grab_bar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	grab_bar_mat.albedo_color = GRAB_BAR_GLASS_IDLE
	grab_bar_mesh.material_override = grab_bar_mat
	root.add_child(grab_bar_mesh)

	grab_bar_area = Area3D.new()
	grab_bar_area.name = "GrabBarCollider"
	grab_bar_area.collision_layer = GRAB_COLLISION_LAYER
	grab_bar_area.collision_mask = 0
	grab_bar_area.monitorable = true
	grab_bar_area.monitoring = false
	var bar_shape := CollisionShape3D.new()
	var bar_box := BoxShape3D.new()
	var col_w: float = collider_width if collider_width > 0.0 else (clamped_w + 0.06)
	bar_box.size = Vector3(col_w, 0.076, 0.055)
	bar_shape.shape = bar_box
	grab_bar_area.position = Vector3(0.0, -0.008, 0.0)
	grab_bar_area.add_child(bar_shape)
	root.add_child(grab_bar_area)

	close_orb_mesh = null
	close_orb_mat = null
	close_orb_area = null
	close_glyph = null
	if show_close_orb:
		var orb_x: float = -half_width - close_offset_x
		close_orb_mesh = MeshInstance3D.new()
		close_orb_mesh.name = "CloseOrb"
		var orb_sp := SphereMesh.new()
		orb_sp.radius = 0.015
		orb_sp.height = 0.030
		orb_sp.radial_segments = 16
		orb_sp.rings = 8
		close_orb_mesh.mesh = orb_sp
		close_orb_mesh.position = Vector3(orb_x, 0.0, 0.0)
		close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)
		close_orb_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		close_orb_mat = StandardMaterial3D.new()
		close_orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		close_orb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		close_orb_mat.albedo_color = CLOSE_ORB_GLASS_IDLE
		close_orb_mesh.material_override = close_orb_mat
		root.add_child(close_orb_mesh)

		close_glyph = Label3D.new()
		close_glyph.name = "CloseGlyph"
		close_glyph.text = "x"
		close_glyph.font_size = 32
		close_glyph.pixel_size = 0.00055
		close_glyph.position = Vector3(orb_x, 0.0, 0.008)
		close_glyph.modulate = Color(0.96, 0.98, 1.0, 0.94)
		close_glyph.outline_size = 0
		close_glyph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(close_glyph)

		close_orb_area = Area3D.new()
		close_orb_area.name = "CloseOrbCollider"
		close_orb_area.collision_layer = GRAB_COLLISION_LAYER
		close_orb_area.collision_mask = 0
		close_orb_area.monitorable = true
		close_orb_area.monitoring = false
		var orb_shape := CollisionShape3D.new()
		var orb_box := BoxShape3D.new()
		orb_box.size = Vector3(0.055, 0.055, 0.04)
		orb_shape.shape = orb_box
		close_orb_area.add_child(orb_shape)
		close_orb_area.position = Vector3(orb_x, 0.0, 0.0)
		root.add_child(close_orb_area)

	_close_trigger_consumed = [false, false]
	return root


func set_visible(vis: bool) -> void:
	if root != null and is_instance_valid(root):
		root.visible = vis
	set_colliders_enabled(vis)


func set_colliders_enabled(active: bool) -> void:
	if grab_bar_area != null and is_instance_valid(grab_bar_area):
		grab_bar_area.collision_layer = GRAB_COLLISION_LAYER if active else 0
		grab_bar_area.monitorable = active
	if close_orb_area != null and is_instance_valid(close_orb_area):
		close_orb_area.collision_layer = GRAB_COLLISION_LAYER if active else 0
		close_orb_area.monitorable = active


## Returns {"position": Vector3, "direct": bool} when [param hand] targets the
## bottom GrabBar (direct hand touch near pill or raycast hit on GrabBarCollider).
func hit_grab_bar(
	xr: Node,
	hand: int,
	owner: Node3D,
	block_when_poking: bool = false,
	direct_margin_x: float = 0.012,
	direct_margin_y: float = 0.032,
	direct_margin_z: float = 0.042
) -> Dictionary:
	if root == null or not is_instance_valid(root) or xr == null or owner == null:
		return {}
	if not root.visible:
		return {}
	if xr.has_method("has_valid_aim") and not bool(xr.call("has_valid_aim", hand)):
		return {}
	if block_when_poking:
		var bridge := owner.get_node_or_null("Bridge")
		if bridge != null and bridge.has_method("is_poking") and bool(bridge.call("is_poking")):
			return {}
	if xr.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = xr.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			var local_tip: Vector3 = root.to_local(tip_pos)
			if absf(local_tip.x) <= half_width + direct_margin_x and absf(local_tip.y) <= direct_margin_y and absf(local_tip.z) <= direct_margin_z:
				return {"position": tip_pos, "direct": true}
	if xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var g_pos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			var local_g: Vector3 = root.to_local(g_pos)
			if absf(local_g.x) <= half_width + direct_margin_x and absf(local_g.y) <= direct_margin_y and absf(local_g.z) <= direct_margin_z:
				return {"position": g_pos, "direct": true}
	if grab_bar_area != null and is_instance_valid(grab_bar_area) and owner.get_world_3d() != null:
		var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3
		var dir: Vector3 = xr.call("get_aim_direction", hand) as Vector3
		if dir.length_squared() > 0.0001:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, GRAB_COLLISION_LAYER)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			var hit: Dictionary = owner.get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and hit.get("collider") == grab_bar_area:
				return {"position": hit["position"] as Vector3, "direct": false}
	return {}


## Ray-only hit test against CloseOrbCollider (no accidental finger-proximity clicks).
func hit_close_orb(xr: Node, hand: int, owner: Node3D) -> bool:
	if close_orb_mesh == null or not is_instance_valid(close_orb_mesh) or xr == null or owner == null:
		return false
	if root == null or not is_instance_valid(root) or not root.visible:
		return false
	if xr.has_method("has_valid_aim") and not bool(xr.call("has_valid_aim", hand)):
		return false
	if close_orb_area != null and is_instance_valid(close_orb_area) and owner.get_world_3d() != null:
		var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3
		var dir: Vector3 = xr.call("get_aim_direction", hand) as Vector3
		if dir.length_squared() > 0.0001:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, GRAB_COLLISION_LAYER)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			var hit: Dictionary = owner.get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and hit.get("collider") == close_orb_area:
				return true
	return false


## Updates hover/drag glass feedback and evaluates CloseOrb activation (requiring
## armed pointing pointer in bare-hand mode). Returns:
##   {"hovered_bar": bool, "hovered_close": bool, "close_requested": bool}
func update_interaction(
	xr: Node,
	owner: Node3D,
	is_dragging: bool,
	block_when_poking: bool = false
) -> Dictionary:
	var result := {"hovered_bar": false, "hovered_close": false, "close_requested": false}
	if root == null or not is_instance_valid(root) or xr == null or owner == null:
		return result
	var hovered_bar := false
	var hovered_close := false
	for hand: int in [0, 1]:
		if not hovered_bar and not hit_grab_bar(xr, hand, owner, block_when_poking).is_empty():
			hovered_bar = true
		var on_close: bool = hit_close_orb(xr, hand, owner)
		var pointer_ok := true
		if xr.has_method("is_using_bare_hand") and bool(xr.call("is_using_bare_hand", hand)):
			if xr.has_method("is_hand_pointer_armed"):
				pointer_ok = bool(xr.call("is_hand_pointer_armed", hand))
		if on_close:
			hovered_close = true
			var trig_just: bool = bool(xr.call("is_trigger_just_pressed", hand)) if xr.has_method("is_trigger_just_pressed") else false
			var trig_down: bool = bool(xr.call("is_trigger_pressed", hand)) if xr.has_method("is_trigger_pressed") else false
			if pointer_ok and trig_just:
				if not _close_trigger_consumed[hand]:
					_close_trigger_consumed[hand] = true
					bar_hovered = hovered_bar
					close_hovered = hovered_close
					apply_visuals(is_dragging)
					result["hovered_bar"] = hovered_bar
					result["hovered_close"] = hovered_close
					result["close_requested"] = true
					return result
			elif not trig_down:
				_close_trigger_consumed[hand] = false
		else:
			var trig_down_else: bool = bool(xr.call("is_trigger_pressed", hand)) if xr.has_method("is_trigger_pressed") else false
			if not trig_down_else:
				_close_trigger_consumed[hand] = false

	bar_hovered = hovered_bar
	close_hovered = hovered_close
	apply_visuals(is_dragging)
	result["hovered_bar"] = hovered_bar
	result["hovered_close"] = hovered_close
	return result


func apply_visuals(is_dragging: bool) -> void:
	if grab_bar_mat != null and grab_bar_mesh != null and is_instance_valid(grab_bar_mesh):
		if is_dragging:
			grab_bar_mat.albedo_color = GRAB_BAR_GLASS_DRAG
			grab_bar_mesh.scale = Vector3(1.08, 1.15, 1.15)
		elif bar_hovered:
			grab_bar_mat.albedo_color = GRAB_BAR_GLASS_HOVER
			grab_bar_mesh.scale = Vector3(1.06, 1.12, 1.12)
		else:
			grab_bar_mat.albedo_color = GRAB_BAR_GLASS_IDLE
			grab_bar_mesh.scale = Vector3.ONE
	if close_orb_mat != null and close_orb_mesh != null and is_instance_valid(close_orb_mesh):
		if close_hovered:
			close_orb_mat.albedo_color = CLOSE_ORB_GLASS_HOVER
			close_orb_mesh.scale = Vector3(1.18, 1.18, 0.42)
		else:
			close_orb_mat.albedo_color = CLOSE_ORB_GLASS_IDLE
			close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)

class_name SpatialSurfaceChrome
extends RefCounted
## Shared visionOS bottom-bar chrome (GrabBar pill + CloseOrb) used by every
## Window (SpatialWindow3D / SpatialPanel3D / SpatialNote) and Volume
## (SpatialVolumeRoot / SpatialVolume3D / ThinkingOrb / DocumentCarousel3D /
## IdeaGraph3D) so grab, hover, close and pointer-gating rules live in one place.

const GRAB_COLLISION_LAYER := 2

# Unified Plum Obsidian / Aeri chrome tokens (same ladder as VisionOSTheme).
const GRAB_BAR_GLASS_IDLE := Color(0.9490, 0.9412, 0.9608, 0.42) # TEXT_PRIMARY @ 0.42
const GRAB_BAR_GLASS_HOVER := Color(0.9490, 0.9412, 0.9608, 0.90) # TEXT_PRIMARY @ 0.90
const GRAB_BAR_GLASS_DRAG := Color(0.9412, 0.9412, 0.9412, 1.0) # PRIMARY_PILL_BG (soft white)
const CLOSE_ORB_GLASS_IDLE := Color(0.1490, 0.1333, 0.1647, 0.86) # SURFACE_MENU @ 0.86
const CLOSE_ORB_GLASS_HOVER := Color(1.0, 0.1882, 0.2824, 0.96) # ACCENT_PRIMARY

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
## Local-space collider boxes used for cheap ray broad-phase rejection.
var _bar_col_center: Vector3 = Vector3(0.0, -0.008, 0.0)
var _bar_col_half: Vector3 = Vector3(0.1, 0.038, 0.0275)
var _close_col_center: Vector3 = Vector3.ZERO
var _close_col_half: Vector3 = Vector3(0.0275, 0.0275, 0.02)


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
	_bar_col_center = Vector3(0.0, -0.008, 0.0)
	_bar_col_half = bar_box.size * 0.5
	bar_shape.shape = bar_box
	grab_bar_area.position = _bar_col_center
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
		close_glyph.modulate = Color(0.9490, 0.9412, 0.9608, 0.94)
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
		_close_col_center = Vector3(orb_x, 0.0, 0.0)
		_close_col_half = orb_box.size * 0.5
		orb_shape.shape = orb_box
		close_orb_area.add_child(orb_shape)
		close_orb_area.position = _close_col_center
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


## Conservative local-space ray/AABB slab test (0..10 m). When false the aim
## ray cannot reach the collider, so the multi-hop piercing raycast is skipped.
## [param inv_xf] optional precomputed inverse of root.global_transform, to avoid
## recomputing it once per box test within a single update_interaction() call.
func _aim_can_hit_local_box(origin: Vector3, dir: Vector3, box_center: Vector3, box_half: Vector3, inv_xf: Variant = null, margin: float = 0.015) -> bool:
	if root == null or not is_instance_valid(root):
		return false
	if not origin.is_finite() or not dir.is_finite() or dir.length_squared() <= 0.0001:
		return false
	var effective_inv: Transform3D
	if inv_xf == null:
		effective_inv = root.global_transform.affine_inverse()
	else:
		effective_inv = inv_xf as Transform3D
	var lo: Vector3 = effective_inv * origin
	var ld: Vector3 = effective_inv.basis * dir.normalized()
	if ld.length_squared() <= 1e-10:
		return false
	var box_min: Vector3 = box_center - box_half - Vector3(margin, margin, margin)
	var box_max: Vector3 = box_center + box_half + Vector3(margin, margin, margin)
	var tmin: float = 0.0
	var tmax: float = 10.0
	for axis in 3:
		var o: float = lo[axis]
		var d: float = ld[axis]
		if absf(d) < 1e-9:
			if o < box_min[axis] or o > box_max[axis]:
				return false
			continue
		var t1: float = (box_min[axis] - o) / d
		var t2: float = (box_max[axis] - o) / d
		if t1 > t2:
			var tmp: float = t1
			t1 = t2
			t2 = tmp
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return false
	return tmax >= 0.0


## Piercing multi-hit raycast on GRAB_COLLISION_LAYER so an owner's own body
## collider (e.g. ThinkingOrb/IdeaGraph3D sphere) or a slightly-in-front panel
## edge never swallows hits aimed at its GrabBarCollider or CloseOrbCollider.
func _pierce_ray_for_area(
	owner: Node3D,
	origin: Vector3,
	dir: Vector3,
	target_area: Area3D,
	max_hops: int = 6
) -> Dictionary:
	if owner == null or target_area == null or not is_instance_valid(target_area) or owner.get_world_3d() == null:
		return {}
	if not origin.is_finite() or not dir.is_finite() or dir.length_squared() <= 0.0001:
		return {}
	var norm_dir := dir.normalized()
	var end_pos := origin + norm_dir * 10.0
	var space := owner.get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	var first_non_target_dist: float = -1.0
	for _hop in range(max_hops):
		var q := PhysicsRayQueryParameters3D.create(origin, end_pos, GRAB_COLLISION_LAYER)
		q.collide_with_areas = true
		q.collide_with_bodies = false
		q.exclude = exclude
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return {}
		var hit_col: Object = hit.get("collider", null)
		var hit_pos: Vector3 = hit.get("position", origin) as Vector3
		var hit_dist: float = origin.distance_to(hit_pos)
		if hit_col == target_area:
			if first_non_target_dist < 0.0 or hit_dist <= first_non_target_dist + 0.16:
				return hit
			return {}
		if hit_col is CollisionObject3D:
			exclude.append((hit_col as CollisionObject3D).get_rid())
			var is_own_collider: bool = (hit_col is Node) and owner.is_ancestor_of(hit_col as Node)
			if not is_own_collider and first_non_target_dist < 0.0:
				first_non_target_dist = hit_dist
		else:
			return {}
	return {}


## Returns {"position": Vector3, "direct": bool} when [param hand] targets the
## bottom GrabBar (direct hand touch near pill or raycast hit on GrabBarCollider).
func hit_grab_bar(
	xr: Node,
	hand: int,
	owner: Node3D,
	block_when_poking: bool = false,
	direct_margin_x: float = 0.036,
	direct_margin_y: float = 0.056,
	direct_margin_z: float = 0.072,
	inv_xf: Variant = null
) -> Dictionary:
	if root == null or not is_instance_valid(root) or xr == null or owner == null:
		return {}
	if not root.visible:
		return {}
	if block_when_poking:
		var bridge := owner.get_node_or_null("Bridge")
		if bridge != null and bridge.has_method("is_poking") and bool(bridge.call("is_poking")):
			return {}
	# Direct hand touch on the GrabBar must work without a valid aim ray:
	# lowering/close-reaching the hand can put it in the rest zone or before
	# the aim filter initialises, which previously made windows impossible to drag.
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
		if xr.has_method("has_valid_aim") and not bool(xr.call("has_valid_aim", hand)):
			return {}
		var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3
		var dir: Vector3 = xr.call("get_aim_direction", hand) as Vector3
		if not _aim_can_hit_local_box(origin, dir, _bar_col_center, _bar_col_half, inv_xf):
			return {}
		var hit: Dictionary = _pierce_ray_for_area(owner, origin, dir, grab_bar_area, 6)
		if not hit.is_empty():
			return {"position": hit["position"] as Vector3, "direct": false}
	return {}


## Ray-only hit test against CloseOrbCollider (no accidental finger-proximity clicks).
func hit_close_orb(xr: Node, hand: int, owner: Node3D, inv_xf: Variant = null) -> bool:
	if close_orb_mesh == null or not is_instance_valid(close_orb_mesh) or xr == null or owner == null:
		return false
	if root == null or not is_instance_valid(root) or not root.visible:
		return false
	if xr.has_method("has_valid_aim") and not bool(xr.call("has_valid_aim", hand)):
		return false
	if close_orb_area != null and is_instance_valid(close_orb_area) and owner.get_world_3d() != null:
		var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3
		var dir: Vector3 = xr.call("get_aim_direction", hand) as Vector3
		if not _aim_can_hit_local_box(origin, dir, _close_col_center, _close_col_half, inv_xf):
			return false
		var hit: Dictionary = _pierce_ray_for_area(owner, origin, dir, close_orb_area, 6)
		if not hit.is_empty():
			return true
	return false


## Direct near-field touch test against CloseOrb using the same 55x55x40 mm
## collider footprint (never shrunk) plus a small contact margin. Keeps the
## CloseOrb reachable with a direct index pinch when the ray-only path is not
## available (bare hands without an armed pointing pose).
func hit_close_orb_direct(xr: Node, hand: int, owner: Node3D) -> bool:
	if close_orb_mesh == null or not is_instance_valid(close_orb_mesh) or xr == null or owner == null:
		return false
	if root == null or not is_instance_valid(root) or not root.visible:
		return false
	if close_orb_area == null or not is_instance_valid(close_orb_area):
		return false
	var half_extents := Vector3(0.0275 + 0.008, 0.0275 + 0.008, 0.020 + 0.020)
	var p_world := Vector3.ZERO
	var has_point := false
	if xr.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = xr.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			p_world = tip_info.get("position", Vector3.ZERO) as Vector3
			has_point = true
	if not has_point and xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			p_world = grab_info.get("position", Vector3.ZERO) as Vector3
			has_point = true
	if not has_point or not p_world.is_finite() or p_world == Vector3.ZERO:
		return false
	var local_p: Vector3 = close_orb_area.to_local(p_world)
	return absf(local_p.x) <= half_extents.x and absf(local_p.y) <= half_extents.y and absf(local_p.z) <= half_extents.z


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
	# Compute the inverse root transform once per update call so every box test
	# reuses it instead of paying affine_inverse() per hand per box.
	var inv_xf := root.global_transform.affine_inverse()
	var hovered_bar := false
	var hovered_close := false
	for hand: int in [0, 1]:
		if not hovered_bar and not hit_grab_bar(xr, hand, owner, block_when_poking, 0.036, 0.056, 0.072, inv_xf).is_empty():
			hovered_bar = true
		var on_close_direct: bool = hit_close_orb_direct(xr, hand, owner)
		var on_close: bool = hit_close_orb(xr, hand, owner, inv_xf) or on_close_direct
		var pointer_ok := true
		if xr.has_method("is_using_bare_hand") and bool(xr.call("is_using_bare_hand", hand)):
			if xr.has_method("is_hand_pointer_armed"):
				pointer_ok = bool(xr.call("is_hand_pointer_armed", hand)) or on_close_direct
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
			grab_bar_mesh.scale = Vector3(1.06, 1.10, 1.10)
		elif bar_hovered:
			# Hover changes luminance only: do not move/resize the target under gaze/ray.
			grab_bar_mat.albedo_color = GRAB_BAR_GLASS_HOVER
			grab_bar_mesh.scale = Vector3.ONE
		else:
			grab_bar_mat.albedo_color = GRAB_BAR_GLASS_IDLE
			grab_bar_mesh.scale = Vector3.ONE
	if close_orb_mat != null and close_orb_mesh != null and is_instance_valid(close_orb_mesh):
		if close_hovered:
			# Color-only hover; the coral fill plus glyph is the danger affordance.
			close_orb_mat.albedo_color = CLOSE_ORB_GLASS_HOVER
			close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)
		else:
			close_orb_mat.albedo_color = CLOSE_ORB_GLASS_IDLE
			close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)

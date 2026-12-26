class_name SpatialControllerPointer
extends Node3D
## Visual controller model, laser pointer ray and targeting reticle for VR.
##
## Attaches to an XRController3D. Renders:
## 1. A physical controller grip proxy so the hand is visible in 6DoF.
## 2. A directional laser ray that dynamically adjusts length to physics hits.
## 3. A reticle dot/ring that projects onto panels, affordances and the orb.

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")

@export var hand: int = 0 # 0 = Left, 1 = Right
@export var beam_color: Color = Color(0.92, 0.95, 1.0, 0.28)
@export var reticle_color: Color = Color(1.0, 1.0, 1.0, 0.82)
@export var max_length: float = 10.0

var _controller: XRController3D
var _xr_manager: XRManagerScript = null
var _beam: MeshInstance3D
var _reticle: MeshInstance3D
var _reticle_ring: MeshInstance3D
var _body: MeshInstance3D
var _beam_material: StandardMaterial3D
var _reticle_material: StandardMaterial3D
var _beam_mesh: CylinderMesh


func _ready() -> void:
	_controller = get_parent() as XRController3D
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_setup_visuals()


func _setup_visuals() -> void:
	# 1. Controller Body Proxy (Sleek handheld capsule)
	_body = MeshInstance3D.new()
	_body.name = "ControllerBody"
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.018
	body_mesh.height = 0.09
	body_mesh.radial_segments = 16
	_body.mesh = body_mesh
	
	var body_mat := StandardMaterial3D.new()
	body_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	body_mat.albedo_color = Color(0.08, 0.09, 0.12, 0.9)
	body_mat.metallic = 0.4
	body_mat.roughness = 0.3
	body_mat.emission_enabled = false
	_body.material_override = body_mat
	_body.transform.origin = Vector3(0, -0.015, 0.03)
	add_child(_body)

	# 2. Laser Beam
	_beam = MeshInstance3D.new()
	_beam.name = "LaserBeam"
	_beam_mesh = CylinderMesh.new()
	_beam_mesh.top_radius = 0.0012
	_beam_mesh.bottom_radius = 0.0018
	_beam_mesh.height = 1.0
	_beam_mesh.radial_segments = 8
	_beam.mesh = _beam_mesh

	_beam_material = StandardMaterial3D.new()
	_beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_beam_material.albedo_color = beam_color
	_beam.material_override = _beam_material
	_beam.top_level = true
	add_child(_beam)

	# 3. Reticle Dot
	_reticle = MeshInstance3D.new()
	_reticle.name = "Reticle"
	var reticle_mesh := SphereMesh.new()
	reticle_mesh.radius = 0.008
	reticle_mesh.height = 0.016
	reticle_mesh.radial_segments = 12
	reticle_mesh.rings = 6
	_reticle.mesh = reticle_mesh

	_reticle_material = StandardMaterial3D.new()
	_reticle_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_reticle_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reticle_material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_reticle_material.albedo_color = reticle_color
	_reticle.material_override = _reticle_material
	_reticle.top_level = true
	add_child(_reticle)

	# 4. Reticle Outer Glow Ring
	_reticle_ring = MeshInstance3D.new()
	_reticle_ring.name = "ReticleRing"
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.012
	ring_mesh.outer_radius = 0.015
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 6
	_reticle_ring.mesh = ring_mesh
	_reticle_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_reticle_ring.material_override = _reticle_material
	_reticle.add_child(_reticle_ring)


func _process(delta: float) -> void:
	if _xr_manager == null:
		_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript

	var bare_hand_active := _xr_manager != null and _xr_manager.is_using_bare_hand(hand)
	var controller_active := _xr_manager != null and _xr_manager.is_physical_controller_active(hand)
	var valid_aim := _xr_manager != null and _xr_manager.has_method("has_valid_aim") and bool(_xr_manager.call("has_valid_aim", hand))
	# Bare hands only show the full pointer after the pointing gesture arms it;
	# unarmed bare hands with valid aim still get a soft dot over interactive
	# chrome, map surfaces, or when pinch-ready over UI.
	var pointer_armed := true
	if _xr_manager != null and bare_hand_active and _xr_manager.has_method("is_hand_pointer_armed"):
		pointer_armed = bool(_xr_manager.call("is_hand_pointer_armed", hand))
	var soft_grab_preview := false
	if bare_hand_active and valid_aim and not pointer_armed:
		var in_rest_p: bool = _xr_manager.has_method("is_hand_in_rest_zone") and bool(_xr_manager.call("is_hand_in_rest_zone", hand))
		var occluded_p: bool = _xr_manager.has_method("is_hand_occluded_by_other") and bool(_xr_manager.call("is_hand_occluded_by_other", hand))
		if not in_rest_p and not occluded_p:
			var preview_origin: Vector3 = _xr_manager.get_aim_origin(hand)
			var preview_dir: Vector3 = _xr_manager.get_aim_direction(hand)
			var cam_p := get_viewport().get_camera_3d()
			var dist_ok := cam_p == null or preview_origin.distance_to(cam_p.global_position) <= 1.35
			if dist_ok and preview_origin.is_finite() and preview_dir.is_finite() and preview_dir.length_squared() > 0.0001 and get_world_3d() != null:
				var pq := PhysicsRayQueryParameters3D.create(preview_origin, preview_origin + preview_dir.normalized() * 6.0, 0x0002)
				pq.collide_with_areas = true
				pq.collide_with_bodies = false
				var phit: Dictionary = get_world_3d().direct_space_state.intersect_ray(pq)
				var pcol: Object = phit.get("collider", null)
				var preview_readiness: float = maxf(_xr_manager.get_hand_pre_pinch_factor(hand), _xr_manager.get_hand_pinch_strength(hand))
				if pcol != null and (_is_soft_hover_collider(pcol) or preview_readiness > 0.22):
					soft_grab_preview = true
					pointer_armed = true
	if (not controller_active and not bare_hand_active) or not valid_aim or not pointer_armed:
		visible = false
		if _body != null:
			_body.visible = false
		if _beam != null:
			_beam.visible = false
		if _reticle != null:
			_reticle.visible = false
		if _xr_manager != null:
			_xr_manager.set_hovered_collider_node(hand, null, Vector3.ZERO, Vector3.UP)
		return

	visible = true
	if _body != null:
		_body.visible = controller_active
	if _beam_mesh != null:
		_beam_mesh.top_radius = 0.0008 if bare_hand_active else 0.0012
		_beam_mesh.bottom_radius = 0.0014 if bare_hand_active else 0.0018

	var show_ray := true
	var show_reticle := true
	if _xr_manager != null:
		if _xr_manager.has_method("is_ray_visible"):
			show_ray = _xr_manager.is_ray_visible()
		if _xr_manager.has_method("is_reticle_visible"):
			show_reticle = _xr_manager.is_reticle_visible()

	var hide_for_direct: bool = false
	if _xr_manager != null:
		if bare_hand_active and _xr_manager.has_method("is_hand_pointer_armed"):
			# An armed pointing hand keeps its ray visible even at close range;
			# only grabbing something (claimed hand) hides it.
			var pinch_owner: Variant = _xr_manager.call("get_pinch_owner", hand) if _xr_manager.has_method("get_pinch_owner") else null
			hide_for_direct = _xr_manager.get_grip_owner(hand) != null or pinch_owner != null
		else:
			hide_for_direct = _xr_manager.is_near_field_interaction(hand) or _xr_manager.get_interaction_mode(hand) == "direct" or _xr_manager.get_grip_owner(hand) != null
	if hide_for_direct:
		show_ray = false
		show_reticle = false

	var origin: Vector3 = _xr_manager.get_aim_origin(hand)
	var forward: Vector3 = _xr_manager.get_aim_direction(hand)
	var active_cam := get_viewport().get_camera_3d()
	var origin_ok := origin.is_finite() and origin.length_squared() > 1e-6 and (not bare_hand_active or active_cam == null or origin.distance_to(active_cam.global_position) <= 1.35)
	if not origin_ok or not forward.is_finite() or forward.length_squared() <= 0.0001:
		if _beam != null:
			_beam.visible = false
		if _reticle != null:
			_reticle.visible = false
		_xr_manager.set_hovered_collider_node(hand, null, Vector3.ZERO, Vector3.UP)
		return
	forward = forward.normalized()
	if soft_grab_preview:
		show_ray = false

	if _reticle != null:
		_reticle.visible = show_reticle
	if _reticle_ring != null and show_reticle:
		_reticle_ring.rotation.y += delta * 2.0

	var trigger_down := false
	var grip_down := false
	var pose_name := "idle"
	if _xr_manager != null:
		trigger_down = _xr_manager.is_trigger_pressed(hand)
		grip_down = _xr_manager.is_grip_pressed(hand)
		pose_name = _xr_manager.get_hand_pose_name(hand)
	elif controller_active:
		trigger_down = _controller.get_float("trigger") > 0.5 or _controller.is_button_pressed("trigger_click") or _controller.is_button_pressed("trigger")
		grip_down = _controller.get_float("grip") > 0.5 or _controller.is_button_pressed("grip_click") or _controller.is_button_pressed("grip")

	# Raycast UI layer (0x0002) first, then physical room mesh layer (0x0001)
	var space := get_world_3d().direct_space_state
	var target := origin + forward * max_length

	var ui_query := PhysicsRayQueryParameters3D.create(origin, target, 0x0002)
	ui_query.collide_with_areas = true
	ui_query.collide_with_bodies = true
	var hit: Dictionary = space.intersect_ray(ui_query)
	var hit_ui := not hit.is_empty()
	var hit_room := false

	if not hit_ui:
		var room_query := PhysicsRayQueryParameters3D.create(origin, target, 0x0001)
		room_query.collide_with_areas = false
		room_query.collide_with_bodies = true
		hit = space.intersect_ray(room_query)
		hit_room = not hit.is_empty()

	# The bare-hand beam only reaches this point when the pointing gesture has
	# armed the pointer, so it can stay visible for the whole pointing session.
	if _beam != null:
		_beam.visible = show_ray

	# Pinch readiness + aim latch feedback for the reticle.
	var pinch_readiness: float = 0.0
	var aim_latched: bool = false
	if _xr_manager != null:
		pinch_readiness = maxf(_xr_manager.get_hand_pre_pinch_factor(hand), _xr_manager.get_hand_pinch_strength(hand))
		aim_latched = _xr_manager.is_aim_latched(hand)
	pinch_readiness = clampf(pinch_readiness, 0.0, 1.0)

	# Update materials based on state, pose & hit target
	if grip_down:
		_beam_material.albedo_color = Color(0.86, 0.91, 0.97, 0.46)
		_reticle_material.albedo_color = Color(0.86, 0.93, 1.0, 0.96)
	elif trigger_down:
		_beam_material.albedo_color = Color(0.80, 0.89, 0.97, 0.44)
		_reticle_material.albedo_color = Color(0.84, 0.93, 1.0, 0.96)
	elif hit_ui:
		_beam_material.albedo_color = Color(beam_color.r, beam_color.g, beam_color.b, minf(beam_color.a * 1.6, 0.55))
		var soft_alpha: float = lerpf(0.45, 0.78, pinch_readiness)
		_reticle_material.albedo_color = Color(reticle_color.r, reticle_color.g, reticle_color.b, soft_alpha if soft_grab_preview else 0.95)
	elif pose_name == "palm_up":
		_beam_material.albedo_color = Color(0.82, 0.86, 0.94, 0.24)
		_reticle_material.albedo_color = Color(0.90, 0.94, 1.0, 0.78)
	elif hit_room:
		_beam_material.albedo_color = Color(0.80, 0.84, 0.90, 0.26 if not bare_hand_active else 0.20)
		_reticle_material.albedo_color = Color(0.90, 0.93, 0.97, 0.72)
	else:
		_beam_material.albedo_color = Color(beam_color.r, beam_color.g, beam_color.b, 0.28 if bare_hand_active else beam_color.a)
		_reticle_material.albedo_color = Color(reticle_color.r, reticle_color.g, reticle_color.b, 0.55 if bare_hand_active else reticle_color.a)

	if aim_latched:
		_reticle_material.albedo_color = Color(0.90, 0.95, 1.0, 0.94)

	if _reticle_ring != null:
		_reticle_ring.visible = show_reticle and (trigger_down or grip_down or aim_latched)

	var hit_distance := max_length
	var hit_normal := -forward

	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		hit_normal = (hit["normal"] as Vector3).normalized()
		if hit_normal.length_squared() < 0.01:
			hit_normal = -forward
		hit_distance = clampf(origin.distance_to(hit_pos), 0.05, max_length)
		_reticle.global_position = hit_pos + hit_normal * 0.003
		_reticle.global_basis = _basis_from_normal(hit_normal)
		if _xr_manager != null and hit.has("collider"):
			_xr_manager.set_hovered_collider_node(hand, hit["collider"], hit_pos, hit_normal)
	else:
		_reticle.global_position = target
		_reticle.global_basis = _basis_from_normal(-forward)
		if _xr_manager != null:
			_xr_manager.set_hovered_collider_node(hand, null, Vector3.ZERO, Vector3.UP)

	# Align world-space CylinderMesh along filtered forward vector
	_beam_mesh.height = hit_distance
	_beam.global_position = origin + forward * (hit_distance * 0.5)
	_beam.global_basis = _basis_along_y(forward)

	# Scale reticle slightly based on hit distance for consistent visual angular size
	var reticle_scale := clampf(hit_distance * 0.8, 0.5, 2.5)
	reticle_scale *= lerpf(1.0, 0.83, pinch_readiness)
	_reticle.scale = Vector3.ONE * reticle_scale


static func _is_soft_hover_collider(col: Object) -> bool:
	if not (col is Node):
		return false
	var n: Node = col as Node
	var cname: String = String(n.name)
	if cname in ["GrabBarCollider", "CloseOrbCollider", "TiltOrbCollider", "PearlCollider", "VolumeGrabArea", "OrbCollider"] or cname.begins_with("CornerArea"):
		return true
	var curr: Node = n.get_parent()
	var hops: int = 0
	while curr != null and hops < 3:
		if curr.has_meta("project_item_type") and String(curr.get_meta("project_item_type")).strip_edges().to_lower() == "map":
			return true
		if curr.has_method("handle_map_gesture") or curr.has_signal("diorama_requested"):
			return true
		var bridge: Node = curr.get_node_or_null("Bridge")
		if bridge != null and bridge.has_method("_is_map_target_available") and bool(bridge.call("_is_map_target_available")):
			return true
		curr = curr.get_parent()
		hops += 1
	return false


static func _basis_along_y(up_axis: Vector3) -> Basis:
	var y_axis := up_axis.normalized()
	var ref_up := Vector3.UP if absf(y_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis := ref_up.cross(y_axis).normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	return Basis(x_axis, y_axis, z_axis).orthonormalized()


static func _basis_from_normal(normal: Vector3) -> Basis:
	var z_axis := normal.normalized()
	var ref_up := Vector3.UP if absf(z_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis := ref_up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Basis(x_axis, y_axis, z_axis).orthonormalized()

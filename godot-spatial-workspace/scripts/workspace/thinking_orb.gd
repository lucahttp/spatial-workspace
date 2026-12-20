extends Node3D
## Spline-Inspired Tech Reactive 3D Orb for Godot VR.
##
## Recreates the iconic tech orb from the Spline tutorial by Vlad Kolokolnikov:
## - Multi-layer architecture: Fresnel core, dual counter-rotating gyro rings,
##   and an outer spherical cloner matrix (72 instances via MultiMeshInstance3D).
## - Reactive Follow & Distance events: magnetically tilts toward the active
##   VR pointer, expands outer nodule matrix outward on proximity, and flares emission.
## - Damped spring recoil physics on cognitive state transitions.
## - Full 6DoF grip drag & trigger cognitive state cycling for OpenXR / PICO 4 Ultra.

signal state_changed(new_state: int, state_name: String)
signal voice_trigger_requested()
signal tapped()

enum State {
	BREATHING,
	LISTENING,
	WORKING,
	SEARCHING,
	SOLVING,
	CONNECTING,
	COMPOSING,
	WEAVING,
	SHAPING,
}

const STATE_NAMES := {
	State.BREATHING: "breathing",
	State.LISTENING: "listening",
	State.WORKING: "working",
	State.SEARCHING: "searching",
	State.SOLVING: "solving",
	State.CONNECTING: "connecting",
	State.COMPOSING: "composing",
	State.WEAVING: "weaving",
	State.SHAPING: "shaping",
}

const STATE_LOOK := {
	State.BREATHING: {
		"color": Color(0.88, 0.91, 0.96),
		"rim": Color(0.96, 0.98, 1.0),
		"energy": 0.65,
		"speed": 0.35,
		"spread": 1.0,
	},
	State.LISTENING: {
		"color": Color(0.66, 0.82, 0.96), # Soft ice-blue
		"rim": Color(0.92, 0.97, 1.0),
		"energy": 0.90,
		"speed": 0.50,
		"spread": 1.15,
	},
	State.WORKING: {
		"color": Color(0.80, 0.84, 0.92),
		"rim": Color(0.95, 0.97, 1.0),
		"energy": 0.85,
		"speed": 0.65,
		"spread": 1.05,
	},
	State.SEARCHING: {
		"color": Color(0.94, 0.90, 0.82),
		"rim": Color(1.0, 0.98, 0.94),
		"energy": 0.90,
		"speed": 0.90,
		"spread": 1.15,
	},
	State.SOLVING: {
		"color": Color(0.78, 0.90, 0.88),
		"rim": Color(0.94, 0.99, 0.97),
		"energy": 0.90,
		"speed": 0.80,
		"spread": 1.0,
	},
	State.CONNECTING: {
		"color": Color(0.86, 0.84, 0.94),
		"rim": Color(0.97, 0.96, 1.0),
		"energy": 0.90,
		"speed": 0.95,
		"spread": 1.15,
	},
	State.COMPOSING: {
		"color": Color(0.96, 0.93, 0.88), # Soft warm-white speaking
		"rim": Color(1.0, 0.98, 0.95),
		"energy": 0.85,
		"speed": 0.60,
		"spread": 1.05,
	},
	State.WEAVING: {
		"color": Color(0.82, 0.82, 0.94),
		"rim": Color(0.95, 0.95, 1.0),
		"energy": 0.85,
		"speed": 0.80,
		"spread": 1.05,
	},
	State.SHAPING: {
		"color": Color(0.95, 0.91, 0.86),
		"rim": Color(1.0, 0.98, 0.95),
		"energy": 0.90,
		"speed": 1.0,
		"spread": 1.05,
	},
}

const CLONE_COUNT := 72
const BASE_CLONE_RADIUS := 0.064
const MAX_CLONE_EXPANSION := 0.038
const INTERACTION_DISTANCE := 0.75
const MAX_TILT_RAD := 0.65
const PINCH_DRAG_THRESHOLD := 0.018
const GRIP_DRAG_DEADZONE := 0.018
const DIRECT_GRIP_RADIUS := 0.15
const GRAB_BAR_OFFSET_Y := -0.118
const GRAB_BAR_WIDTH := 0.13
const VOICE_MIX_RATE := 24000.0
const VOICE_MAX_QUEUED_FRAMES := 720000

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const ManipulationMathScript := preload("res://scripts/ui/spatial_manipulation_math.gd")

@export var affordance_path: NodePath
@export var collider_path: NodePath = ^"Collider"

var state: State = State.BREATHING

var _visuals: Node3D
var _core: MeshInstance3D
var _projected_rings: Node3D
var _inner_ring: MeshInstance3D
var _outer_ring: MeshInstance3D
var _cloner: MultiMeshInstance3D
var _particles: CPUParticles3D
var _light: OmniLight3D
var _affordance: Node3D
var _collider: Area3D
var _grab_bar_root: Node3D
var _grab_bar_mesh: MeshInstance3D
var _grab_bar_mat: StandardMaterial3D
var _grab_bar_area: Area3D
var _grab_bar_hovered := false
var _xr: XRManagerScript

# Materials
var _core_material: StandardMaterial3D
var _ring_contour_material: StandardMaterial3D
var _ring_material_inner: StandardMaterial3D
var _ring_material_outer: StandardMaterial3D
var _cloner_material: StandardMaterial3D
var _particle_material: StandardMaterial3D

# Cloner base distribution
var _base_dirs: Array[Vector3] = []

# Spring dynamics for recoil
var _bounce_scale := 1.0
var _bounce_velocity := 0.0
var _bounce_spring := 180.0
var _bounce_damping := 14.0

# Target transition values
var _target_color := Color(0.88, 0.91, 0.96)
var _target_rim := Color(0.96, 0.98, 1.0)
var _target_energy := 0.65
var _target_speed := 0.35
var _target_spread := 1.0
var _pulse := 0.0

# Interaction state
var _proximity := 0.0
var _target_pointer_local := Vector3.FORWARD
var _dragging := false
var _dragging_hand := -1
var _drag_via_pinch := false
var _drag_depth := 0.0
var _reel_start_depth := 0.0
var _drag_start_hand_dist := 0.0
var _drag_offset := Vector3.ZERO
var _direct_grab := false
var _drag_unlocked := false
var _drag_start_point := Vector3.ZERO
var _trigger_consumed: Array[bool] = [false, false]
var _poke_consumed: Array[bool] = [false, false]
var _voice_energy := 0.0
var _voice_player: AudioStreamPlayer3D
var _voice_stream: AudioStreamGenerator
var _voice_queue: PackedVector2Array = PackedVector2Array()
var _voice_queue_head: int = 0
var _voice_was_playing: bool = false


## Sets the live microphone voice volume level (0.0 to 1.0) from AudioCaptureService
## Creates an organic fluid radial deformation and luminous bloom inspired by Bloub.
func set_voice_level(level: float) -> void:
	_voice_energy = lerpf(_voice_energy, clampf(level, 0.0, 1.0), 0.45)


func _ready() -> void:
	if is_inside_tree():
		_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_setup_nodes()
	_setup_fibonacci_cloner()
	_setup_materials()
	_apply_state(State.BREATHING, true)
	_sync_collider_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_collider_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_cancel_orb_drag()


func _sync_collider_enabled() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _collider != null and is_instance_valid(_collider):
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active
	if _grab_bar_area != null and is_instance_valid(_grab_bar_area):
		_grab_bar_area.collision_layer = 2 if active else 0
		_grab_bar_area.monitorable = active


func _cancel_orb_drag() -> void:
	if _dragging and _xr != null and _dragging_hand >= 0:
		if _drag_via_pinch:
			_xr.release_pinch(_dragging_hand, self)
		else:
			_xr.release_grip(_dragging_hand, self)
	_dragging = false
	_dragging_hand = -1
	_drag_via_pinch = false
	_direct_grab = false
	_drag_unlocked = false
	if _affordance != null and _affordance.has_method("set_dragging"):
		_affordance.set_dragging(false)


func _setup_nodes() -> void:
	_visuals = get_node_or_null("OrbVisuals") as Node3D
	if _visuals == null:
		_visuals = Node3D.new()
		_visuals.name = "OrbVisuals"
		add_child(_visuals)

	_collider = get_node_or_null(collider_path) as Area3D
	if _collider == null:
		_collider = Area3D.new()
		_collider.name = "Collider"
		_collider.collision_layer = 2
		_collider.collision_mask = 0
		_collider.monitorable = true
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.14
		shape.shape = sphere
		_collider.add_child(shape)
		add_child(_collider)

	_affordance = get_node_or_null(affordance_path) as Node3D
	if _affordance != null and _affordance.has_method("set_label"):
		_affordance.set_label("Orbe")

	_setup_core_mesh()
	_setup_projected_rings()
	_setup_rings()
	_setup_particles()
	_setup_light()
	_setup_grab_bar()
	_setup_voice_player()


func _setup_grab_bar() -> void:
	_grab_bar_root = get_node_or_null("GrabBar") as Node3D
	if _grab_bar_root == null:
		_grab_bar_root = Node3D.new()
		_grab_bar_root.name = "GrabBar"
		_grab_bar_root.position = Vector3(0.0, GRAB_BAR_OFFSET_Y, 0.0)
		add_child(_grab_bar_root)

	_grab_bar_mesh = _grab_bar_root.get_node_or_null("GrabBarPill") as MeshInstance3D
	if _grab_bar_mesh == null:
		_grab_bar_mesh = MeshInstance3D.new()
		_grab_bar_mesh.name = "GrabBarPill"
		var pill := CapsuleMesh.new()
		pill.radius = 0.0055
		pill.height = GRAB_BAR_WIDTH
		pill.radial_segments = 12
		pill.rings = 4
		_grab_bar_mesh.mesh = pill
		_grab_bar_mesh.rotation = Vector3(0.0, 0.0, PI * 0.5)
		_grab_bar_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_grab_bar_mat = StandardMaterial3D.new()
		_grab_bar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_grab_bar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_grab_bar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_grab_bar_mat.albedo_color = Color(0.95, 0.96, 0.98, 0.56)
		_grab_bar_mesh.material_override = _grab_bar_mat
		_grab_bar_root.add_child(_grab_bar_mesh)

	_grab_bar_area = _grab_bar_root.get_node_or_null("GrabBarCollider") as Area3D
	if _grab_bar_area == null:
		_grab_bar_area = Area3D.new()
		_grab_bar_area.name = "GrabBarCollider"
		_grab_bar_area.collision_layer = 2
		_grab_bar_area.collision_mask = 0
		_grab_bar_area.monitorable = true
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.17, 0.058, 0.055)
		shape.shape = box
		_grab_bar_area.add_child(shape)
		_grab_bar_root.add_child(_grab_bar_area)


func _setup_voice_player() -> void:
	_voice_player = get_node_or_null("VoicePlayer3D") as AudioStreamPlayer3D
	if _voice_player == null:
		_voice_player = AudioStreamPlayer3D.new()
		_voice_player.name = "VoicePlayer3D"
		_voice_player.unit_size = 2.0
		_voice_player.max_distance = 10.0
		_voice_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(_voice_player)
	_voice_stream = AudioStreamGenerator.new()
	_voice_stream.mix_rate = VOICE_MIX_RATE
	_voice_stream.buffer_length = 0.8
	_voice_player.volume_db = -3.0
	_voice_player.stream = _voice_stream


func _setup_projected_rings() -> void:
	_projected_rings = _visuals.get_node_or_null("ProjectedRings") as Node3D
	if _projected_rings == null:
		_projected_rings = Node3D.new()
		_projected_rings.name = "ProjectedRings"
		_visuals.add_child(_projected_rings)

	# 5 nested latitude contour rings inspired by 2025_09_15_blender_projected_circles.blend
	# (Array of concentric circles projected with Shrinkwrap onto the sphere)
	var latitudes := [
		{"y": 0.0, "r_in": 0.046, "r_out": 0.0485},
		{"y": 0.018, "r_in": 0.042, "r_out": 0.0442},
		{"y": -0.018, "r_in": 0.042, "r_out": 0.0442},
		{"y": 0.030, "r_in": 0.032, "r_out": 0.0338},
		{"y": -0.030, "r_in": 0.032, "r_out": 0.0338},
	]
	for i in range(latitudes.size()):
		var data: Dictionary = latitudes[i]
		var ring_node := _projected_rings.get_node_or_null("Ring_%d" % i) as MeshInstance3D
		if ring_node == null:
			ring_node = MeshInstance3D.new()
			ring_node.name = "Ring_%d" % i
			var torus := TorusMesh.new()
			torus.inner_radius = data["r_in"]
			torus.outer_radius = data["r_out"]
			torus.rings = 36
			torus.ring_segments = 10
			ring_node.mesh = torus
			ring_node.position.y = data["y"]
			_projected_rings.add_child(ring_node)


func _setup_core_mesh() -> void:
	_core = _visuals.get_node_or_null("Core") as MeshInstance3D
	if _core == null:
		_core = MeshInstance3D.new()
		_core.name = "Core"
		var sphere := SphereMesh.new()
		sphere.radius = 0.034
		sphere.height = 0.068
		sphere.radial_segments = 32
		sphere.rings = 16
		_core.mesh = sphere
		_visuals.add_child(_core)


func _setup_rings() -> void:
	_inner_ring = _visuals.get_node_or_null("InnerRing") as MeshInstance3D
	if _inner_ring == null:
		_inner_ring = MeshInstance3D.new()
		_inner_ring.name = "InnerRing"
		var torus := TorusMesh.new()
		torus.inner_radius = 0.051
		torus.outer_radius = 0.056
		torus.rings = 48
		torus.ring_segments = 12
		_inner_ring.mesh = torus
		_inner_ring.rotation_degrees = Vector3(35.0, 20.0, 0.0)
		_visuals.add_child(_inner_ring)

	_outer_ring = _visuals.get_node_or_null("OuterRing") as MeshInstance3D
	if _outer_ring == null:
		_outer_ring = MeshInstance3D.new()
		_outer_ring.name = "OuterRing"
		var torus := TorusMesh.new()
		torus.inner_radius = 0.075
		torus.outer_radius = 0.081
		torus.rings = 48
		torus.ring_segments = 12
		_outer_ring.mesh = torus
		_outer_ring.rotation_degrees = Vector3(-45.0, -25.0, 30.0)
		_visuals.add_child(_outer_ring)


func _setup_fibonacci_cloner() -> void:
	_cloner = _visuals.get_node_or_null("TechCloner") as MultiMeshInstance3D
	if _cloner == null:
		_cloner = MultiMeshInstance3D.new()
		_cloner.name = "TechCloner"
		_visuals.add_child(_cloner)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = CLONE_COUNT

	var capsule := CapsuleMesh.new()
	capsule.radius = 0.0032
	capsule.height = 0.013
	capsule.radial_segments = 12
	capsule.rings = 4
	mm.mesh = capsule

	_base_dirs.clear()
	var phi := (1.0 + sqrt(5.0)) / 2.0
	var golden_angle := 2.0 * PI * (1.0 - 1.0 / phi)

	for i in range(CLONE_COUNT):
		var y := 1.0 - (float(i) / float(CLONE_COUNT - 1)) * 2.0
		var radius_at_y := sqrt(maxf(0.0, 1.0 - y * y))
		var theta := golden_angle * float(i)
		var x := cos(theta) * radius_at_y
		var z := sin(theta) * radius_at_y
		var dir := Vector3(x, y, z).normalized()
		_base_dirs.append(dir)

		var basis := _basis_from_up(dir)
		var t := Transform3D(basis, dir * BASE_CLONE_RADIUS)
		mm.set_instance_transform(i, t)
		mm.set_instance_color(i, _target_color)

	_cloner.multimesh = mm


func _setup_particles() -> void:
	_particles = _visuals.get_node_or_null("Particles") as CPUParticles3D
	if _particles == null:
		_particles = CPUParticles3D.new()
		_particles.name = "Particles"
		_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_particles.emission_sphere_radius = 0.04
		_particles.spread = 180.0
		_particles.gravity = Vector3(0.0, 0.02, 0.0)
		_particles.initial_velocity_min = 0.02
		_particles.initial_velocity_max = 0.06
		_particles.scale_amount_min = 0.6
		_particles.scale_amount_max = 1.2
		_particles.lifetime = 2.4
		_particles.amount = 64
		_particles.local_coords = true
		_visuals.add_child(_particles)


func _setup_light() -> void:
	_light = _visuals.get_node_or_null("Light") as OmniLight3D
	if _light == null:
		_light = OmniLight3D.new()
		_light.name = "Light"
		_light.light_color = _target_color
		_light.light_energy = 0.45
		_light.omni_range = 1.1
		_visuals.add_child(_light)


func _setup_materials() -> void:
	# Understated pearl / frosted-glass core instead of neon plasma.
	_core_material = StandardMaterial3D.new()
	_core_material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_core_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_core_material.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.82)
	_core_material.metallic = 0.22
	_core_material.roughness = 0.20
	_core_material.emission_enabled = true
	_core_material.emission = _target_color
	_core_material.emission_energy_multiplier = 0.28
	_core.material_override = _core_material

	_ring_contour_material = StandardMaterial3D.new()
	_ring_contour_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_contour_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_contour_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_contour_material.albedo_color = Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.34)
	_ring_contour_material.emission_enabled = true
	_ring_contour_material.emission = _target_color
	_ring_contour_material.emission_energy_multiplier = 0.10
	if _projected_rings != null:
		for child in _projected_rings.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).material_override = _ring_contour_material

	_ring_material_inner = StandardMaterial3D.new()
	_ring_material_inner.metallic = 0.30
	_ring_material_inner.roughness = 0.25
	_ring_material_inner.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material_inner.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_material_inner.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.68)
	_ring_material_inner.emission_enabled = true
	_ring_material_inner.emission = _target_color
	_ring_material_inner.emission_energy_multiplier = 0.12
	_inner_ring.material_override = _ring_material_inner

	_ring_material_outer = StandardMaterial3D.new()
	_ring_material_outer.metallic = 0.30
	_ring_material_outer.roughness = 0.28
	_ring_material_outer.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material_outer.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_material_outer.albedo_color = Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.52)
	_ring_material_outer.emission_enabled = true
	_ring_material_outer.emission = _target_color
	_ring_material_outer.emission_energy_multiplier = 0.08
	_outer_ring.material_override = _ring_material_outer

	_cloner_material = StandardMaterial3D.new()
	_cloner_material.vertex_color_use_as_albedo = true
	_cloner_material.metallic = 0.32
	_cloner_material.roughness = 0.28
	_cloner_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cloner_material.emission_enabled = true
	_cloner_material.emission = _target_rim
	_cloner_material.emission_energy_multiplier = 0.16
	_cloner_material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	_cloner.material_override = _cloner_material

	var quad := QuadMesh.new()
	quad.size = Vector2(0.0035, 0.0035)
	_particle_material = StandardMaterial3D.new()
	_particle_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_particle_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_particle_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_particle_material.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.55)
	_particle_material.emission_enabled = false
	quad.material = _particle_material
	_particles.mesh = quad


func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	_pump_voice_playback(delta)
	_update_physics_spring(delta)
	if not is_visible_in_tree():
		_cancel_orb_drag()
		return
	_update_proximity_and_pointer()
	_update_visuals(delta)
	_update_cloner(delta)
	_update_grab_bar_facing(delta)
	_handle_interaction(delta)


func _update_physics_spring(delta: float) -> void:
	var force := -_bounce_spring * (_bounce_scale - 1.0) - _bounce_damping * _bounce_velocity
	_bounce_velocity += force * delta
	_bounce_scale += _bounce_velocity * delta


func _update_proximity_and_pointer() -> void:
	var min_dist := 999.0
	var pointer_world := global_position + Vector3.FORWARD

	if _xr != null:
		for hand: int in [0, 1]:
			if not _xr.is_controller_active(hand):
				continue
			if _xr.is_using_bare_hand(hand):
				var tip_info: Dictionary = _xr.call("get_hand_index_tip_position", hand)
				if bool(tip_info.get("active", false)):
					var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
					var tip_dist := global_position.distance_to(tip_pos)
					if tip_dist < min_dist:
						min_dist = tip_dist
						pointer_world = tip_pos
				var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
				if bool(grab_info.get("active", false)):
					var g_pos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
					var g_dist := global_position.distance_to(g_pos)
					if g_dist < min_dist:
						min_dist = g_dist
						pointer_world = g_pos

			var origin := _xr.get_aim_origin(hand)
			var dir := _xr.get_aim_direction(hand)
			var hand_dist := global_position.distance_to(origin)

			if dir != Vector3.ZERO:
				var to_orb := global_position - origin
				var proj := to_orb.dot(dir)
				if proj > 0.0:
					var closest_ray := origin + dir * proj
					var ray_dist := global_position.distance_to(closest_ray)
					var effective := minf(hand_dist, ray_dist * 1.4)
					if effective < min_dist:
						min_dist = effective
						pointer_world = closest_ray
				else:
					if hand_dist < min_dist:
						min_dist = hand_dist
						pointer_world = origin
			else:
				if hand_dist < min_dist:
					min_dist = hand_dist
					pointer_world = origin

	if min_dist < INTERACTION_DISTANCE:
		var target_prox := 1.0 - (min_dist / INTERACTION_DISTANCE)
		_proximity = lerpf(_proximity, target_prox, 0.15)
		_target_pointer_local = _visuals.to_local(pointer_world)
	else:
		_proximity = lerpf(_proximity, 0.0, 0.08)
		_target_pointer_local = Vector3.FORWARD


func _update_visuals(delta: float) -> void:
	var speed_factor := _target_speed * (1.0 + _proximity * 1.6)
	_pulse += delta * (1.5 + speed_factor)

	# 1. Follow / Look-At Tilt (Spline Pointer Tracking)
	if _proximity > 0.02 and _target_pointer_local.length_squared() > 0.001:
		var target_dir := _target_pointer_local.normalized()
		var forward := Vector3.FORWARD
		var angle := forward.angle_to(target_dir)
		if angle > MAX_TILT_RAD:
			var axis := forward.cross(target_dir).normalized()
			if axis.length_squared() > 0.001:
				target_dir = forward.rotated(axis, MAX_TILT_RAD)
		var target_basis := Basis.looking_at(target_dir, Vector3.UP)
		var q_cur := _visuals.basis.get_rotation_quaternion()
		var q_target := target_basis.get_rotation_quaternion()
		_visuals.basis = Basis(q_cur.slerp(q_target, minf(delta * 5.0, 1.0)))
	else:
		var q_cur := _visuals.basis.get_rotation_quaternion()
		_visuals.basis = Basis(q_cur.slerp(Quaternion.IDENTITY, minf(delta * 3.0, 1.0)))

	# 2. Concentric Projected Rings & Gyro Rotation
	var breathe := 1.0 + sin(_pulse * 2.5) * 0.05 + _proximity * 0.12
	if _projected_rings != null:
		_projected_rings.rotate_y(delta * 0.45 * (1.0 + _proximity * 1.5))
		_projected_rings.scale = Vector3.ONE * breathe * _bounce_scale

	if _inner_ring != null:
		_inner_ring.rotate_object_local(Vector3(0.5, 1.0, 0.2).normalized(), delta * (0.7 + _proximity * 1.5))
	if _outer_ring != null:
		_outer_ring.rotate_object_local(Vector3(-0.3, 0.4, 0.9).normalized(), delta * (0.5 + _proximity * 1.2))

	# 3. Understated pearl/frosted-glass material modulation
	if _core != null:
		_core.scale = Vector3.ONE * breathe * _bounce_scale
	if _core_material != null:
		_core_material.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.82)
		_core_material.emission = _target_color
		_core_material.emission_energy_multiplier = 0.24 + _proximity * 0.12 + _voice_energy * 0.22

	if _light != null:
		_light.light_color = _light.light_color.lerp(_target_color, clampf(delta * 4.0, 0.0, 1.0))
		_light.light_energy = (_target_energy * 0.5 + _voice_energy * 0.8) * (0.9 + _proximity * 0.4)

	if _ring_contour_material != null:
		_ring_contour_material.albedo_color = Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.34)
		_ring_contour_material.emission = _target_color
		_ring_contour_material.emission_energy_multiplier = 0.10 + _proximity * 0.08 + _voice_energy * 0.12
	if _ring_material_inner != null:
		_ring_material_inner.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.68)
		_ring_material_inner.emission = _target_color
		_ring_material_inner.emission_energy_multiplier = 0.12 + _proximity * 0.10
	if _ring_material_outer != null:
		_ring_material_outer.albedo_color = Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.52)
		_ring_material_outer.emission = _target_color
		_ring_material_outer.emission_energy_multiplier = 0.08 + _proximity * 0.08
	if _cloner_material != null:
		_cloner_material.emission_energy_multiplier = 0.14 + _proximity * 0.10 + _voice_energy * 0.12


func _update_cloner(delta: float) -> void:
	if _cloner == null or _cloner.multimesh == null:
		return

	var mm := _cloner.multimesh
	var breathe_wave := sin(_pulse * 2.8) * 0.003
	var voice_swell := _voice_energy * 0.024
	var total_spread := _target_spread * (1.0 + _proximity * 0.5)

	for i in range(CLONE_COUNT):
		var dir := _base_dirs[i]
		var harmonic := sin(_pulse * 2.2 + float(i) * 0.4) * (0.0035 + _voice_energy * 0.008)

		# Localized distance bloom from the pointer
		var base_pos := dir * BASE_CLONE_RADIUS
		var local_dist := base_pos.distance_to(_target_pointer_local)
		var local_infl := clampf(1.0 - (local_dist / 0.22), 0.0, 1.0)
		var infl := maxf(local_infl, _proximity * 0.4)

		var r := (BASE_CLONE_RADIUS + infl * MAX_CLONE_EXPANSION * total_spread + harmonic + breathe_wave + voice_swell) * _bounce_scale
		var scale_rad := (1.0 + infl * 0.6 + _voice_energy * 0.7) * _bounce_scale
		var scale_len := (1.0 + infl * 1.3 + _voice_energy * 1.4) * _bounce_scale

		var basis := _basis_from_up(dir)
		basis = basis.scaled(Vector3(scale_rad, scale_len, scale_rad))
		var xform := Transform3D(basis, dir * r)
		mm.set_instance_transform(i, xform)

		var clone_color := _target_color.lerp(_target_rim, clampf(infl * 0.8 + _voice_energy * 0.6, 0.0, 1.0))
		mm.set_instance_color(i, clone_color)


func _basis_from_up(up_dir: Vector3) -> Basis:
	var up := up_dir.normalized()
	var forward := Vector3.UP.cross(up)
	if forward.length_squared() < 0.001:
		forward = Vector3.RIGHT.cross(up)
	forward = forward.normalized()
	var right := up.cross(forward).normalized()
	return Basis(right, up, forward)


func _current_orb_point(hand: int, direct: bool, depth: float) -> Vector3:
	if direct and _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	var origin := _xr.get_aim_origin(hand)
	var dir := _xr.get_aim_direction(hand)
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * depth
	return origin


func _near_orb_hit(hand: int, radius: float = DIRECT_GRIP_RADIUS) -> Dictionary:
	if _xr == null or not _xr.has_method("get_hand_grab_point"):
		return {}
	var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
	if not bool(grab_info.get("active", false)):
		return {}
	var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
	if gp != Vector3.ZERO and gp.distance_to(global_position) <= radius:
		return {"position": gp, "direct": true}
	return {}


func _trigger_voice(tree: SceneTree) -> void:
	voice_trigger_requested.emit()
	tapped.emit()
	cycle_state()
	SpatialAudioScript.play_chime(tree, global_position)


func _update_grab_bar_facing(delta: float) -> void:
	if _grab_bar_root == null or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to_cam := cam.global_position - _grab_bar_root.global_position
	to_cam.y = 0.0
	if to_cam.length_squared() < 0.0001:
		return
	var target_yaw := atan2(to_cam.x, to_cam.z)
	_grab_bar_root.rotation.y = lerp_angle(_grab_bar_root.rotation.y, target_yaw, clampf(delta * 8.0, 0.0, 1.0))


func _hit_on_grab_bar(hand: int) -> Dictionary:
	if _grab_bar_root == null or _xr == null:
		return {}
	if _xr.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			var local_tip := _grab_bar_root.to_local(tip_pos)
			if absf(local_tip.x) <= 0.095 and absf(local_tip.y) <= 0.036 and absf(local_tip.z) <= 0.045:
				return {"position": tip_pos, "direct": true}
	if _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var g_pos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			var local_g := _grab_bar_root.to_local(g_pos)
			if absf(local_g.x) <= 0.095 and absf(local_g.y) <= 0.036 and absf(local_g.z) <= 0.045:
				return {"position": g_pos, "direct": true}
	if _grab_bar_area != null and get_world_3d() != null:
		var origin := _xr.get_aim_origin(hand)
		var dir := _xr.get_aim_direction(hand)
		if dir.length_squared() > 0.0001:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and hit.get("collider") == _grab_bar_area:
				return {"position": hit["position"] as Vector3, "direct": false}
	return {}


func _begin_orb_drag(hand: int, hit_pos: Vector3, direct: bool, via_pinch: bool, tree: SceneTree) -> void:
	_dragging = true
	_dragging_hand = hand
	_drag_via_pinch = via_pinch
	_direct_grab = direct
	_drag_unlocked = false
	_drag_depth = 0.0 if direct else maxf(_xr.get_aim_origin(hand).distance_to(hit_pos), 0.25)
	_reel_start_depth = _drag_depth
	_drag_start_hand_dist = 0.0
	if not direct and is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			_drag_start_hand_dist = cam.global_position.distance_to(_xr.get_aim_origin(hand))
	_drag_offset = global_position - hit_pos
	_drag_start_point = _current_orb_point(hand, direct, _drag_depth)
	SpatialAudioScript.play_grab(tree, global_position)
	if _affordance != null and _affordance.has_method("set_dragging"):
		_affordance.set_dragging(true)


func _hand_blocked(hand: int) -> bool:
	if _xr == null:
		return false
	if _xr.has_method("has_valid_aim") and not bool(_xr.call("has_valid_aim", hand)):
		return true
	if _xr.has_method("is_hand_occluded_by_other") and bool(_xr.call("is_hand_occluded_by_other", hand)):
		return true
	if _xr.has_method("is_hand_in_rest_zone") and bool(_xr.call("is_hand_in_rest_zone", hand)):
		return true
	return false


func _handle_interaction(delta: float = 0.016) -> void:
	if _xr == null or _collider == null:
		return
	var tree := get_tree()
	if tree == null:
		return

	# Refresh GrabBar hover feedback
	_grab_bar_hovered = false
	if not _dragging:
		for hand: int in [0, 1]:
			if not _hand_blocked(hand) and not _hit_on_grab_bar(hand).is_empty():
				_grab_bar_hovered = true
				break
	if _grab_bar_mat != null and _grab_bar_mesh != null:
		if _dragging:
			_grab_bar_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
			_grab_bar_mesh.scale = Vector3(1.08, 1.15, 1.15)
		elif _grab_bar_hovered:
			_grab_bar_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.88)
			_grab_bar_mesh.scale = Vector3(1.05, 1.10, 1.10)
		else:
			_grab_bar_mat.albedo_color = Color(0.95, 0.96, 0.98, 0.56)
			_grab_bar_mesh.scale = Vector3.ONE

	# 1. Direct finger poke on the Orb sphere is disabled: tapping the orb with
	# a finger no longer fires voice. Use the armed pointer + pinch instead.

	# 2. GrabBar drag (pinch or grip from any distance, bare hand or controller)
	if not _dragging:
		for hand: int in [0, 1]:
			if _hand_blocked(hand):
				continue
			var can_pinch := _xr.can_claim_pinch_press(hand, self)
			var can_grip := _xr.can_claim_grip_press(hand, self)
			if can_pinch or can_grip:
				var bar_hit := _hit_on_grab_bar(hand)
				if not bar_hit.is_empty():
					if can_pinch and _xr.claim_pinch(hand, self):
						_begin_orb_drag(hand, bar_hit["position"] as Vector3, bool(bar_hit.get("direct", false)), true, tree)
						return
					elif can_grip and _xr.claim_grip(hand, self):
						_begin_orb_drag(hand, bar_hit["position"] as Vector3, bool(bar_hit.get("direct", false)), false, tree)
						return

	# 3. Pointer pinch on the orb sphere (bare hand must have the pointing pointer armed).
	if not _dragging:
		for hand: int in [0, 1]:
			if _hand_blocked(hand):
				continue
			var armed: bool = true
			if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
				armed = bool(_xr.call("is_hand_pointer_armed", hand))
			if armed and _xr.is_trigger_just_pressed(hand):
				if _trigger_consumed[hand]:
					continue
				if not _hit_on_grab_bar(hand).is_empty():
					continue
				var hit := _raycast_hit(hand)
				if not hit.is_empty():
					_trigger_consumed[hand] = true
					_trigger_voice(tree)
			elif not _xr.is_trigger_pressed(hand):
				_trigger_consumed[hand] = false

	# 4. Close-range direct fist grip fallback on the orb sphere (<= 0.15 m)
	if not _dragging:
		for hand: int in [0, 1]:
			if _hand_blocked(hand):
				continue
			if _xr.can_claim_grip_press(hand, self):
				var hit := _near_orb_hit(hand, DIRECT_GRIP_RADIUS)
				if hit.is_empty() and not _xr.is_using_bare_hand(hand):
					hit = _raycast_hit(hand)
				if not hit.is_empty() and _xr.claim_grip(hand, self):
					_begin_orb_drag(hand, hit["position"] as Vector3, bool(hit.get("direct", false)), false, tree)
					break
	else:
		var holding := _xr.is_trigger_pressed(_dragging_hand) if _drag_via_pinch else _xr.is_grip_pressed(_dragging_hand)
		if not holding:
			if _drag_via_pinch:
				_xr.release_pinch(_dragging_hand, self)
			else:
				_xr.release_grip(_dragging_hand, self)
			_dragging = false
			_dragging_hand = -1
			_drag_via_pinch = false
			_direct_grab = false
			_drag_unlocked = false
			SpatialAudioScript.play_release(tree, global_position)
			if _affordance != null and _affordance.has_method("set_dragging"):
				_affordance.set_dragging(false)
		else:
			if not _direct_grab and _xr.has_method("get_thumbstick") and _xr.is_physical_controller_active(_dragging_hand):
				var stick: Vector2 = _xr.call("get_thumbstick", _dragging_hand)
				if absf(stick.y) > 0.2:
					_drag_depth = clampf(_drag_depth + stick.y * delta * 1.6, 0.42, 3.2)
					_reel_start_depth = _drag_depth
			if not _direct_grab and _xr.is_using_bare_hand(_dragging_hand) and is_inside_tree():
				var cam := get_viewport().get_camera_3d()
				if cam != null and _drag_start_hand_dist > 0.0:
					var cur_hand_dist: float = cam.global_position.distance_to(_xr.get_aim_origin(_dragging_hand))
					_drag_depth = ManipulationMathScript.compute_nonlinear_reel_depth(_reel_start_depth, cur_hand_dist - _drag_start_hand_dist, 0.42, 3.0, 1.8)
			var point := _current_orb_point(_dragging_hand, _direct_grab, _drag_depth)
			if point != Vector3.ZERO:
				if not _drag_unlocked:
					var dz: float = PINCH_DRAG_THRESHOLD if _drag_via_pinch else GRIP_DRAG_DEADZONE
					if point.distance_to(_drag_start_point) >= dz:
						_drag_unlocked = true
						_drag_offset = global_position - point
					else:
						return
				var target_pos: Vector3 = point + _drag_offset
				global_position = global_position.lerp(target_pos, clampf(1.0 - exp(-18.0 * delta), 0.0, 1.0))


func _raycast_hit(hand: int) -> Dictionary:
	var origin := _xr.get_aim_origin(hand)
	var dir := _xr.get_aim_direction(hand)
	if dir == Vector3.ZERO:
		return {}
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 10.0, 0x0002)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit["collider"] != _collider:
		return {}
	return hit


## Cycles cognitive states in sequence.
func cycle_state() -> void:
	var next_val := (int(state) + 1) % (State.SHAPING + 1)
	set_state(next_val as State)


## Switches the orb to a cognitive state.
func set_state(new_state: State) -> void:
	if new_state == state:
		return
	state = new_state
	_apply_state(new_state, false)
	# Trigger elastic spring recoil on state transition
	_bounce_velocity = -1.9
	state_changed.emit(int(state), get_state_name())
	if _affordance != null and _affordance.has_method("set_label"):
		var label_str := "Orbe"
		match state:
			State.LISTENING:
				label_str = "Escuchando"
			State.WORKING:
				label_str = "Pensando"
			State.SOLVING:
				label_str = "Resolviendo"
			State.COMPOSING:
				label_str = "Hablando"
			State.CONNECTING:
				label_str = "Conectando"
		_affordance.set_label(label_str)


func get_state_name() -> String:
	return STATE_NAMES.get(state, "breathing")


func _apply_state(target: State, immediate: bool) -> void:
	var look: Dictionary = STATE_LOOK.get(target, STATE_LOOK[State.BREATHING])
	_target_color = look.get("color", Color(0.88, 0.91, 0.96)) as Color
	_target_rim = look.get("rim", Color(0.96, 0.98, 1.0)) as Color
	_target_energy = float(look.get("energy", 0.65))
	_target_speed = float(look.get("speed", 0.35))
	_target_spread = float(look.get("spread", 1.0))

	if _affordance != null and _affordance.has_method("set_accent"):
		_affordance.set_accent(_target_color)

	if _particle_material != null:
		_particle_material.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.55)
	if _core_material != null:
		_core_material.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.82)
		_core_material.emission = _target_color
	if _ring_contour_material != null:
		_ring_contour_material.albedo_color = Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.34)
		_ring_contour_material.emission = _target_color
	if _ring_material_inner != null:
		_ring_material_inner.albedo_color = Color(_target_color.r, _target_color.g, _target_color.b, 0.68)
		_ring_material_inner.emission = _target_color
	if _ring_material_outer != null:
		_ring_material_outer.albedo_color = Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.52)
		_ring_material_outer.emission = _target_color
	if _cloner_material != null:
		_cloner_material.emission = _target_rim

	if immediate:
		_bounce_scale = 1.0
		_bounce_velocity = 0.0


## Queues mono PCM16 24kHz little-endian audio bytes from GPT Live into the 3D spatial speaker.
func push_pcm16_audio(pcm16_24khz: PackedByteArray) -> int:
	var byte_len: int = pcm16_24khz.size()
	var sample_count: int = int(byte_len / 2)
	if sample_count <= 0:
		return 0

	var old_avail: int = _voice_queue.size() - _voice_queue_head
	if old_avail + sample_count > VOICE_MAX_QUEUED_FRAMES:
		_voice_queue.clear()
		_voice_queue_head = 0
		old_avail = 0

	var write_offset: int = _voice_queue.size()
	_voice_queue.resize(write_offset + sample_count)
	for i in range(sample_count):
		var lo: int = pcm16_24khz[i * 2]
		var hi: int = pcm16_24khz[i * 2 + 1]
		var raw_s: int = lo | (hi << 8)
		if raw_s >= 32768:
			raw_s -= 65536
		var val: float = clampf(float(raw_s) / 32768.0, -1.0, 1.0)
		_voice_queue[write_offset + i] = Vector2(val, val)

	if _voice_player != null and is_inside_tree() and not _voice_player.playing:
		_voice_player.play()
	return sample_count


## Immediately stops spatial voice playback and clears buffered audio (used for barge-in).
func stop_voice_playback() -> void:
	_voice_queue.clear()
	_voice_queue_head = 0
	_voice_was_playing = false
	_voice_energy = 0.0
	if _voice_player != null and _voice_player.playing:
		_voice_player.stop()


func get_queued_voice_frames() -> int:
	return maxi(0, _voice_queue.size() - _voice_queue_head)


func is_voice_playing() -> bool:
	return get_queued_voice_frames() > 0 or (_voice_player != null and _voice_player.playing)


func _pump_voice_playback(delta: float) -> void:
	var pending: int = _voice_queue.size() - _voice_queue_head
	if pending > 0 and _voice_player != null:
		if not _voice_player.playing:
			_voice_player.play()
		var playback: AudioStreamGeneratorPlayback = _voice_player.get_stream_playback() as AudioStreamGeneratorPlayback
		if playback != null:
			var avail_frames: int = playback.get_frames_available()
			var to_push: int = mini(avail_frames, pending)
			if to_push > 0:
				var end_idx: int = _voice_queue_head + to_push
				var chunk: PackedVector2Array = _voice_queue.slice(_voice_queue_head, end_idx)
				playback.push_buffer(chunk)
				_voice_queue_head = end_idx
				var sum_sq: float = 0.0
				for frame: Vector2 in chunk:
					sum_sq += frame.x * frame.x
				var rms: float = sqrt(sum_sq / float(to_push))
				set_voice_level(clampf(rms * 4.2, 0.0, 1.0))
				_voice_was_playing = true
		if _voice_queue_head >= _voice_queue.size():
			_voice_queue.clear()
			_voice_queue_head = 0
		elif _voice_queue_head >= 4800:
			_voice_queue = _voice_queue.slice(_voice_queue_head)
			_voice_queue_head = 0
	elif _voice_was_playing:
		_voice_energy = lerpf(_voice_energy, 0.0, clampf(delta * 6.0, 0.0, 1.0))
		if _voice_energy < 0.01:
			_voice_energy = 0.0
			_voice_was_playing = false

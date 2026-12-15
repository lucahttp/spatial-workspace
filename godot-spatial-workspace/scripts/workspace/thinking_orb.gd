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
		"color": Color(0.24, 0.65, 1.0),
		"rim": Color(0.85, 0.95, 1.0),
		"energy": 1.4,
		"speed": 0.45,
		"spread": 1.0,
	},
	State.LISTENING: {
		"color": Color(0.12, 0.94, 0.58), # Vlad Kolokolnikov's cyber green
		"rim": Color(0.9, 1.0, 0.92),
		"energy": 1.8,
		"speed": 0.65,
		"spread": 1.2,
	},
	State.WORKING: {
		"color": Color(0.68, 0.42, 1.0),
		"rim": Color(0.95, 0.88, 1.0),
		"energy": 2.1,
		"speed": 0.95,
		"spread": 1.05,
	},
	State.SEARCHING: {
		"color": Color(1.0, 0.82, 0.18),
		"rim": Color(1.0, 0.98, 0.85),
		"energy": 2.3,
		"speed": 1.35,
		"spread": 1.35,
	},
	State.SOLVING: {
		"color": Color(0.15, 0.98, 0.78),
		"rim": Color(0.88, 1.0, 0.96),
		"energy": 2.4,
		"speed": 1.1,
		"spread": 0.95,
	},
	State.CONNECTING: {
		"color": Color(1.0, 0.38, 0.76),
		"rim": Color(1.0, 0.9, 0.96),
		"energy": 2.3,
		"speed": 1.4,
		"spread": 1.25,
	},
	State.COMPOSING: {
		"color": Color(0.16, 0.88, 0.95),
		"rim": Color(0.9, 1.0, 1.0),
		"energy": 2.0,
		"speed": 0.8,
		"spread": 1.1,
	},
	State.WEAVING: {
		"color": Color(0.56, 0.52, 1.0),
		"rim": Color(0.92, 0.90, 1.0),
		"energy": 2.2,
		"speed": 1.15,
		"spread": 1.15,
	},
	State.SHAPING: {
		"color": Color(1.0, 0.58, 0.16),
		"rim": Color(1.0, 0.94, 0.86),
		"energy": 2.5,
		"speed": 1.5,
		"spread": 1.05,
	},
}

const CLONE_COUNT := 72
const BASE_CLONE_RADIUS := 0.064
const MAX_CLONE_EXPANSION := 0.038
const INTERACTION_DISTANCE := 0.75
const MAX_TILT_RAD := 0.65
const PINCH_DRAG_THRESHOLD := 0.025
const VOICE_MIX_RATE := 24000.0
const VOICE_MAX_QUEUED_FRAMES := 720000

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const FresnelShader := preload("res://shaders/tech_orb_fresnel.gdshader")
const ProjectedCirclesShader := preload("res://shaders/projected_circles_orb.gdshader")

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
var _xr: XRManagerScript

# Materials
var _core_material: ShaderMaterial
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
var _target_color := Color(0.24, 0.65, 1.0)
var _target_rim := Color(0.85, 0.95, 1.0)
var _target_energy := 1.4
var _target_speed := 0.45
var _target_spread := 1.0
var _pulse := 0.0

# Interaction state
var _proximity := 0.0
var _target_pointer_local := Vector3.FORWARD
var _dragging := false
var _dragging_hand := -1
var _drag_depth := 0.0
var _drag_offset := Vector3.ZERO
var _drag_via_pinch := false
var _direct_grab := false
var _trigger_consumed := [false, false]
var _poke_consumed: Array[bool] = [false, false]
var _pending_pinch_hand := -1
var _pending_pinch_start := Vector3.ZERO
var _pending_pinch_hit := Vector3.ZERO
var _pending_pinch_direct := false
var _pending_pinch_depth := 0.0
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
	if _collider == null or not is_instance_valid(_collider):
		return
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	_collider.collision_layer = 2 if active else 0
	_collider.monitorable = active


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
	_pending_pinch_hand = -1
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
		_affordance.set_label("ORBE: %s" % get_state_name().to_upper())

	_setup_core_mesh()
	_setup_projected_rings()
	_setup_rings()
	_setup_particles()
	_setup_light()
	_setup_voice_player()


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
		_light.light_energy = 1.2
		_light.omni_range = 1.3
		_visuals.add_child(_light)


func _setup_materials() -> void:
	_core_material = ShaderMaterial.new()
	_core_material.shader = ProjectedCirclesShader
	_core_material.set_shader_parameter("base_color", Color(0.02, 0.04, 0.07))
	_core_material.set_shader_parameter("ring_color", _target_color)
	_core_material.set_shader_parameter("rim_color", _target_rim)
	_core_material.set_shader_parameter("ring_glow", 3.6)
	_core.material_override = _core_material

	_ring_contour_material = StandardMaterial3D.new()
	_ring_contour_material.metallic = 0.95
	_ring_contour_material.roughness = 0.15
	_ring_contour_material.emission_enabled = true
	_ring_contour_material.emission = _target_color
	_ring_contour_material.emission_energy_multiplier = 1.2
	if _projected_rings != null:
		for child in _projected_rings.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).material_override = _ring_contour_material

	_ring_material_inner = StandardMaterial3D.new()
	_ring_material_inner.metallic = 0.95
	_ring_material_inner.roughness = 0.15
	_ring_material_inner.emission_enabled = true
	_ring_material_inner.emission = _target_color
	_ring_material_inner.emission_energy_multiplier = 0.9
	_inner_ring.material_override = _ring_material_inner

	_ring_material_outer = StandardMaterial3D.new()
	_ring_material_outer.metallic = 0.92
	_ring_material_outer.roughness = 0.2
	_ring_material_outer.emission_enabled = true
	_ring_material_outer.emission = _target_color
	_ring_material_outer.emission_energy_multiplier = 0.6
	_outer_ring.material_override = _ring_material_outer

	_cloner_material = StandardMaterial3D.new()
	_cloner_material.vertex_color_use_as_albedo = true
	_cloner_material.metallic = 0.92
	_cloner_material.roughness = 0.18
	_cloner_material.emission_enabled = true
	_cloner_material.emission = Color.WHITE
	_cloner_material.emission_energy_multiplier = 0.65
	_cloner_material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	_cloner.material_override = _cloner_material

	var quad := QuadMesh.new()
	quad.size = Vector2(0.0035, 0.0035)
	_particle_material = StandardMaterial3D.new()
	_particle_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_particle_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_particle_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_particle_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_particle_material.albedo_color = _target_color
	_particle_material.emission_enabled = true
	_particle_material.emission = _target_color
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
	_handle_interaction()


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

	# 3. Dynamic Material Shading & Emission Modulation
	if _core != null:
		_core.scale = Vector3.ONE * breathe * _bounce_scale
		if _core_material != null:
			_core_material.set_shader_parameter("pulse_phase", _pulse)
			_core_material.set_shader_parameter("proximity_infl", _proximity)
			_core_material.set_shader_parameter("pointer_local", _target_pointer_local)
			_core_material.set_shader_parameter("ring_color", _target_color)
			_core_material.set_shader_parameter("rim_color", _target_rim)

	if _light != null:
		_light.light_color = _light.light_color.lerp(_target_color, delta * 4.0)
		_light.light_energy = (_target_energy + _voice_energy * 2.4) * (0.9 + _proximity * 0.8)

	if _core_material != null:
		var fresnel_boost: float = 2.4 - (_voice_energy * 0.8)
		_core_material.set_shader_parameter("rim_power", fresnel_boost)

	if _ring_contour_material != null:
		_ring_contour_material.emission = _target_color
		_ring_contour_material.emission_energy_multiplier = 1.2 + _proximity * 1.6 + _voice_energy * 2.0
	if _ring_material_inner != null:
		_ring_material_inner.emission = _target_color
		_ring_material_inner.emission_energy_multiplier = 0.9 + _proximity * 1.2
	if _ring_material_outer != null:
		_ring_material_outer.emission = _target_color
		_ring_material_outer.emission_energy_multiplier = 0.6 + _proximity * 0.9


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


func _near_orb_hit(hand: int) -> Dictionary:
	if _xr == null or not _xr.has_method("get_hand_grab_point"):
		return {}
	var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
	if not bool(grab_info.get("active", false)):
		return {}
	var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
	if gp != Vector3.ZERO and gp.distance_to(global_position) <= 0.17:
		return {"position": gp, "direct": true}
	return {}


func _begin_orb_drag(hand: int, hit_pos: Vector3, direct: bool, via_pinch: bool, tree: SceneTree) -> void:
	_dragging = true
	_dragging_hand = hand
	_drag_via_pinch = via_pinch
	_direct_grab = direct
	_drag_depth = 0.0 if direct else maxf(_xr.get_aim_origin(hand).distance_to(hit_pos), 0.12)
	_drag_offset = global_position - hit_pos
	SpatialAudioScript.play_grab(tree, global_position)
	if _affordance != null and _affordance.has_method("set_dragging"):
		_affordance.set_dragging(true)


func _handle_interaction() -> void:
	if _xr == null or _collider == null:
		return
	var tree := get_tree()
	if tree == null:
		return

	# 1. Near-field direct finger poke on the Orb (require pointing / near-field pose)
	if not _dragging and _pending_pinch_hand < 0:
		for hand: int in [0, 1]:
			var point_ok: bool = _xr.is_near_field_interaction(hand) or (_xr.has_method("is_index_extended") and bool(_xr.call("is_index_extended", hand)))
			if not _xr.is_using_bare_hand(hand) or _xr.is_trigger_pressed(hand) or _xr.is_grip_pressed(hand) or not point_ok:
				_poke_consumed[hand] = false
				continue
			var tip_info: Dictionary = _xr.call("get_hand_index_tip_position", hand)
			if not bool(tip_info.get("active", false)):
				_poke_consumed[hand] = false
				continue
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			var d := tip_pos.distance_to(global_position)
			if not _poke_consumed[hand] and d <= 0.11:
				_poke_consumed[hand] = true
				voice_trigger_requested.emit()
				cycle_state()
				SpatialAudioScript.play_chime(tree, global_position)
			elif _poke_consumed[hand] and d >= 0.16:
				_poke_consumed[hand] = false

	# 2. Bare-hand Pinch click-vs-drag disambiguation + controller trigger click
	if not _dragging:
		if _pending_pinch_hand >= 0:
			var h := _pending_pinch_hand
			if not _xr.is_trigger_pressed(h):
				_trigger_consumed[h] = false
				_pending_pinch_hand = -1
				voice_trigger_requested.emit()
				cycle_state()
				SpatialAudioScript.play_chime(tree, global_position)
			else:
				var cur := _current_orb_point(h, _pending_pinch_direct, _pending_pinch_depth)
				var drag_thresh: float = PINCH_DRAG_THRESHOLD
				if _xr != null and _xr.has_method("get_pinch_drag_threshold_m"):
					drag_thresh = float(_xr.call("get_pinch_drag_threshold_m"))
				if cur.distance_to(_pending_pinch_start) >= drag_thresh and _xr.can_claim_pinch(h, self):
					if _xr.claim_pinch(h, self):
						_begin_orb_drag(h, _pending_pinch_hit, _pending_pinch_direct, true, tree)
						_pending_pinch_hand = -1
						return
		else:
			for hand: int in [0, 1]:
				if _xr.is_trigger_just_pressed(hand):
					if _trigger_consumed[hand]:
						continue
					if _xr.is_using_bare_hand(hand):
						if not _xr.can_claim_pinch_press(hand, self):
							continue
						var near_hit := _near_orb_hit(hand)
						var hit := near_hit if not near_hit.is_empty() else _raycast_hit(hand)
						if not hit.is_empty():
							_pending_pinch_hand = hand
							_pending_pinch_direct = bool(hit.get("direct", false))
							_pending_pinch_hit = hit["position"] as Vector3
							_pending_pinch_depth = 0.0 if _pending_pinch_direct else maxf(_xr.get_aim_origin(hand).distance_to(_pending_pinch_hit), 0.12)
							_pending_pinch_start = _current_orb_point(hand, _pending_pinch_direct, _pending_pinch_depth)
							break
					else:
						var hit := _raycast_hit(hand)
						if not hit.is_empty():
							_trigger_consumed[hand] = true
							voice_trigger_requested.emit()
							cycle_state()
							SpatialAudioScript.play_chime(tree, global_position)
				elif not _xr.is_trigger_pressed(hand):
					_trigger_consumed[hand] = false

	# 3. Grip or active Pinch drag: Translates the orb in 3D space
	if not _dragging:
		for hand: int in [0, 1]:
			if _xr.can_claim_grip_press(hand, self):
				var hit := _near_orb_hit(hand)
				if hit.is_empty():
					hit = _raycast_hit(hand)
				if not hit.is_empty() and _xr.claim_grip(hand, self):
					_pending_pinch_hand = -1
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
			SpatialAudioScript.play_release(tree, global_position)
			if _affordance != null and _affordance.has_method("set_dragging"):
				_affordance.set_dragging(false)
		else:
			var point := _current_orb_point(_dragging_hand, _direct_grab, _drag_depth)
			if point != Vector3.ZERO:
				global_position = point + _drag_offset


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
		var label_str := "✨ HEY BUDDY · GPT-LIVE"
		match state:
			State.LISTENING:
				label_str = "🎙️ ESCUCHANDO..."
			State.WORKING:
				label_str = "🧠 GPT-LIVE PENSANDO"
			State.SOLVING:
				label_str = "⚙️ MINIMAX RESOLVIENDO"
			State.COMPOSING:
				label_str = "🔊 GPT-LIVE HABLANDO"
			State.CONNECTING:
				label_str = "⚡ DELEGANDO A MINIMAX"
		_affordance.set_label(label_str)


func get_state_name() -> String:
	return STATE_NAMES.get(state, "breathing")


func _apply_state(target: State, immediate: bool) -> void:
	var look: Dictionary = STATE_LOOK.get(target, STATE_LOOK[State.BREATHING])
	_target_color = look["color"]
	_target_rim = look["rim"]
	_target_energy = look["energy"]
	_target_speed = look["speed"]
	_target_spread = look["spread"]

	if _affordance != null and _affordance.has_method("set_accent"):
		_affordance.set_accent(_target_color)

	if _particle_material != null:
		_particle_material.albedo_color = _target_color
		_particle_material.emission = _target_color
	if _core_material != null:
		_core_material.set_shader_parameter("ring_color", _target_color)
		_core_material.set_shader_parameter("rim_color", _target_rim)
	if _ring_contour_material != null:
		_ring_contour_material.emission = _target_color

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

extends "res://scripts/ui/spatial_volume_root.gd"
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
	MUTED,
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
	State.MUTED: "muted",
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
	State.MUTED: {
		"color": Color(0.84, 0.44, 0.46), # Calm muted coral
		"rim": Color(0.68, 0.74, 0.82), # Quiet slate rim
		"energy": 0.30,
		"speed": 0.12,
		"spread": 0.82,
		"pulse_amp": 0.35, # Lower pulse amplitude: calm, restrained motion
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
const GRAB_BAR_OFFSET_Y := -0.155
const GRAB_BAR_OFFSET_Z := 0.048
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
var _reply_bubble: Node3D = null
var _reply_bubble_bg: MeshInstance3D = null
var _reply_bubble_label: Label3D = null
var _reply_bubble_text: String = ""
var _reply_bubble_seq: int = 0
var _context_lbl: Label3D = null
var _context_text: String = ""
var _xr: XRManagerScript

# Materials
var _core_material: StandardMaterial3D
var _ring_contour_material: StandardMaterial3D
var _ring_material_inner: StandardMaterial3D
var _ring_material_outer: StandardMaterial3D
var _cloner_material: StandardMaterial3D
var _particle_material: StandardMaterial3D

# Constant spin axes (normalized once instead of every frame).
var _inner_ring_axis := Vector3(0.5, 1.0, 0.2).normalized()
var _outer_ring_axis := Vector3(-0.3, 0.4, 0.9).normalized()

# Cloner base distribution
var _base_dirs: Array[Vector3] = []
var _base_bases: Array[Basis] = []
var _last_clone_colors: Array[Color] = []
# Last applied GrabBar look (0 drag, 1 hover, 2 idle) to skip redundant writes.
var _grab_bar_visual_state := -1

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
var _target_pulse_amp := 1.0
var _pulse := 0.0
var _mic_muted := false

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
var _pending_tap_hand: int = -1
var _pending_tap_start := Vector3.ZERO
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


## Toggles the calm muted presentation (coral/slate accent, lower pulse).
## Muted switches the orb to State.MUTED; unmuted restores BREATHING only when
## the orb is currently in State.MUTED, leaving any other cognitive state alone.
func set_mic_muted(muted: bool) -> void:
	_mic_muted = muted
	if muted:
		if state != State.MUTED:
			set_state(State.MUTED)
		else:
			_apply_state(State.MUTED, false)
			_refresh_state_label()
	else:
		if state == State.MUTED:
			set_state(State.BREATHING)
		else:
			_refresh_state_label()


func is_mic_muted() -> bool:
	return _mic_muted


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
	_setup_reply_bubble()
	_setup_context_label()
	_setup_voice_player()


func _setup_grab_bar() -> void:
	var existing := get_node_or_null("GrabBar") as Node3D
	if existing != null:
		existing.queue_free()
	var chrome := get_surface_chrome()
	chrome.attach(self, Vector3(0.0, GRAB_BAR_OFFSET_Y, GRAB_BAR_OFFSET_Z), GRAB_BAR_WIDTH, 0.17, false, 0.0055, 0.042)
	chrome.half_width = 0.085
	_grab_bar_root = chrome.root
	_grab_bar_root.name = "GrabBar"
	_grab_bar_mesh = chrome.grab_bar_mesh
	_grab_bar_mat = chrome.grab_bar_mat
	_grab_bar_area = chrome.grab_bar_area
	_grab_bar_visual_state = -1


func _setup_reply_bubble() -> void:
	if _reply_bubble != null and is_instance_valid(_reply_bubble):
		return
	_reply_bubble = Node3D.new()
	_reply_bubble.name = "ReplyBubble"
	_reply_bubble.position = Vector3(0.165, 0.015, 0.025)
	_reply_bubble.visible = false
	add_child(_reply_bubble)

	_reply_bubble_bg = MeshInstance3D.new()
	_reply_bubble_bg.name = "BubbleBg"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.12, 0.056)
	_reply_bubble_bg.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.047, 0.039, 0.055, 0.94)
	_reply_bubble_bg.material_override = mat
	_reply_bubble_bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reply_bubble.add_child(_reply_bubble_bg)

	_reply_bubble_label = Label3D.new()
	_reply_bubble_label.name = "BubbleLabel"
	_reply_bubble_label.text = ""
	_reply_bubble_label.font_size = 38
	_reply_bubble_label.pixel_size = 0.00075
	_reply_bubble_label.modulate = Color(0.95, 0.94, 0.96, 1.0)
	_reply_bubble_label.outline_size = 3
	_reply_bubble_label.outline_modulate = Color(0.04, 0.03, 0.05, 0.85)
	_reply_bubble_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reply_bubble_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_reply_bubble_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_reply_bubble_label.position = Vector3(0.0, 0.0, 0.004)
	_reply_bubble_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reply_bubble.add_child(_reply_bubble_label)


func show_reply_bubble(text: String = "Dale", duration_sec: float = 3.2) -> void:
	_setup_reply_bubble()
	var clean := text.strip_edges()
	if clean.is_empty():
		hide_reply_bubble()
		return
	_reply_bubble_seq += 1
	var my_seq := _reply_bubble_seq
	_reply_bubble_text = clean
	if _reply_bubble_label != null:
		_reply_bubble_label.text = clean
	if _reply_bubble_bg != null and _reply_bubble_bg.mesh is QuadMesh:
		var w := clampf(0.068 + float(clean.length()) * 0.014, 0.115, 0.34)
		(_reply_bubble_bg.mesh as QuadMesh).size = Vector2(w, 0.056)
	if _reply_bubble != null:
		_reply_bubble.visible = true
		_reply_bubble.scale = Vector3.ONE * 0.85
		if is_inside_tree():
			var tw := create_tween()
			tw.set_trans(Tween.TRANS_BACK)
			tw.set_ease(Tween.EASE_OUT)
			tw.tween_property(_reply_bubble, "scale", Vector3.ONE, 0.18)
			if duration_sec > 0.0:
				get_tree().create_timer(duration_sec).timeout.connect(func() -> void:
					if is_instance_valid(self) and _reply_bubble_seq == my_seq:
						hide_reply_bubble()
				)
		else:
			_reply_bubble.scale = Vector3.ONE


func hide_reply_bubble() -> void:
	_reply_bubble_text = ""
	if _reply_bubble != null and is_instance_valid(_reply_bubble):
		_reply_bubble.visible = false


func get_reply_bubble_text() -> String:
	return _reply_bubble_text


func _setup_context_label() -> void:
	if _context_lbl != null and is_instance_valid(_context_lbl):
		return
	_context_lbl = Label3D.new()
	_context_lbl.name = "ContextLabel"
	_context_lbl.text = ""
	_context_lbl.font_size = 22
	_context_lbl.pixel_size = 0.00045
	_context_lbl.modulate = Color(0.82, 0.90, 0.98, 0.86)
	_context_lbl.outline_size = 5
	_context_lbl.outline_modulate = Color(0.03, 0.04, 0.07, 0.82)
	_context_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_context_lbl.position = Vector3(0.0, 0.185, 0.02)
	_context_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_context_lbl.visible = false
	add_child(_context_lbl)


## Shows the active project/selection context above the Orb. Empty hides it.
func set_context_text(text: String) -> void:
	_setup_context_label()
	_context_text = text.strip_edges()
	if _context_text.length() > 64:
		_context_text = _context_text.substr(0, 61) + "..."
	if _context_lbl != null:
		_context_lbl.text = _context_text
		_context_lbl.visible = not _context_text.is_empty()


func get_context_text() -> String:
	return _context_text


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
	_base_bases.clear()
	_last_clone_colors.clear()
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
		_base_bases.append(basis)
		var t := Transform3D(basis, dir * BASE_CLONE_RADIUS)
		mm.set_instance_transform(i, t)
		mm.set_instance_color(i, _target_color)
		_last_clone_colors.append(_target_color)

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
	# Audio drains and the recoil spring settle even while hidden so playback and
	# state transitions stay coherent; visuals/interaction are skipped.
	_pump_voice_playback(delta)
	_update_physics_spring(delta)
	if not is_visible_in_tree():
		if _dragging:
			_cancel_orb_drag()
		return
	_update_proximity_and_pointer()
	_update_visuals(delta)
	_update_cloner(delta)
	_update_grab_bar_facing(delta)
	_handle_interaction(delta)


func _update_physics_spring(delta: float) -> void:
	if absf(_bounce_scale - 1.0) < 0.0001 and absf(_bounce_velocity) < 0.0001:
		_bounce_scale = 1.0
		_bounce_velocity = 0.0
		return
	var force := -_bounce_spring * (_bounce_scale - 1.0) - _bounce_damping * _bounce_velocity
	_bounce_velocity += force * delta
	_bounce_scale += _bounce_velocity * delta


func _update_proximity_and_pointer() -> void:
	var min_dist := 999.0
	var pointer_world := global_position + Vector3.FORWARD

	if _xr != null:
		for hand in 2:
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
	elif not _visuals.basis.is_equal_approx(Basis.IDENTITY):
		# Skip the write once the idle slerp has converged back to rest.
		var q_cur := _visuals.basis.get_rotation_quaternion()
		_visuals.basis = Basis(q_cur.slerp(Quaternion.IDENTITY, minf(delta * 3.0, 1.0)))

	# 2. Concentric Projected Rings & Gyro Rotation
	var pulse_amp: float = clampf(_target_pulse_amp, 0.0, 1.5)
	var breathe := 1.0 + sin(_pulse * 2.5) * 0.05 * pulse_amp + _proximity * 0.12
	if _projected_rings != null:
		_projected_rings.rotate_y(delta * 0.45 * (1.0 + _proximity * 1.5))
		_projected_rings.scale = Vector3.ONE * breathe * _bounce_scale

	if _inner_ring != null:
		_inner_ring.rotate_object_local(_inner_ring_axis, delta * (0.7 + _proximity * 1.5))
	if _outer_ring != null:
		_outer_ring.rotate_object_local(_outer_ring_axis, delta * (0.5 + _proximity * 1.2))

	# 3. Understated pearl/frosted-glass material modulation. Material writes go
	# through change-guarded setters: a write re-uploads the material to the
	# RenderingServer, while the colors only change on state transitions.
	if _core != null:
		_core.scale = Vector3.ONE * breathe * _bounce_scale
	_set_material_albedo(_core_material, Color(_target_color.r, _target_color.g, _target_color.b, 0.82))
	_set_material_emission(_core_material, _target_color)
	_set_material_emission_energy(_core_material, 0.24 + _proximity * 0.12 + _voice_energy * 0.22)

	if _light != null:
		var target_light_color := _light.light_color.lerp(_target_color, clampf(delta * 4.0, 0.0, 1.0))
		if not _light.light_color.is_equal_approx(target_light_color):
			_light.light_color = target_light_color
		var target_light_energy := (_target_energy * 0.5 + _voice_energy * 0.8) * (0.9 + _proximity * 0.4)
		if not is_equal_approx(_light.light_energy, target_light_energy):
			_light.light_energy = target_light_energy

	_set_material_albedo(_ring_contour_material, Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.34))
	_set_material_emission(_ring_contour_material, _target_color)
	_set_material_emission_energy(_ring_contour_material, 0.10 + _proximity * 0.08 + _voice_energy * 0.12)
	_set_material_albedo(_ring_material_inner, Color(_target_color.r, _target_color.g, _target_color.b, 0.68))
	_set_material_emission(_ring_material_inner, _target_color)
	_set_material_emission_energy(_ring_material_inner, 0.12 + _proximity * 0.10)
	_set_material_albedo(_ring_material_outer, Color(_target_rim.r, _target_rim.g, _target_rim.b, 0.52))
	_set_material_emission(_ring_material_outer, _target_color)
	_set_material_emission_energy(_ring_material_outer, 0.08 + _proximity * 0.08)
	_set_material_emission_energy(_cloner_material, 0.14 + _proximity * 0.10 + _voice_energy * 0.12)


## Change-guarded material writes for the per-frame orb modulation.
func _set_material_albedo(mat: StandardMaterial3D, color: Color) -> void:
	if mat != null and mat.albedo_color != color:
		mat.albedo_color = color


func _set_material_emission(mat: StandardMaterial3D, color: Color) -> void:
	if mat != null and mat.emission != color:
		mat.emission = color


func _set_material_emission_energy(mat: StandardMaterial3D, energy: float) -> void:
	if mat != null and not is_equal_approx(mat.emission_energy_multiplier, energy):
		mat.emission_energy_multiplier = energy


func _update_cloner(delta: float) -> void:
	if _cloner == null or _cloner.multimesh == null:
		return
	if _base_dirs.size() < CLONE_COUNT or _base_bases.size() < CLONE_COUNT or _last_clone_colors.size() < CLONE_COUNT:
		return

	var mm := _cloner.multimesh
	var pulse_amp: float = clampf(_target_pulse_amp, 0.0, 1.5)
	var breathe_wave := sin(_pulse * 2.8) * 0.003 * pulse_amp
	var voice_swell := _voice_energy * 0.024
	var total_spread := _target_spread * (1.0 + _proximity * 0.5)
	var harmonic_amp := (0.0035 + _voice_energy * 0.008) * pulse_amp

	for i in CLONE_COUNT:
		var dir: Vector3 = _base_dirs[i]
		var harmonic := sin(_pulse * 2.2 + float(i) * 0.4) * harmonic_amp

		# Localized distance bloom from the pointer
		var base_pos := dir * BASE_CLONE_RADIUS
		var local_dist := base_pos.distance_to(_target_pointer_local)
		var local_infl := clampf(1.0 - (local_dist / 0.22), 0.0, 1.0)
		var infl := maxf(local_infl, _proximity * 0.4)

		var r := (BASE_CLONE_RADIUS + infl * MAX_CLONE_EXPANSION * total_spread + harmonic + breathe_wave + voice_swell) * _bounce_scale
		var scale_rad := (1.0 + infl * 0.6 + _voice_energy * 0.7) * _bounce_scale
		var scale_len := (1.0 + infl * 1.3 + _voice_energy * 1.4) * _bounce_scale

		# Base orientation is fixed per clone; only the non-uniform scale varies.
		var basis: Basis = _base_bases[i].scaled(Vector3(scale_rad, scale_len, scale_rad))
		mm.set_instance_transform(i, Transform3D(basis, dir * r))

		var clone_color := _target_color.lerp(_target_rim, clampf(infl * 0.8 + _voice_energy * 0.6, 0.0, 1.0))
		if clone_color != _last_clone_colors[i]:
			_last_clone_colors[i] = clone_color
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


## Applies the GrabBar look for the current interaction state. The state only
## changes on hover/drag transitions, so repeated identical writes are skipped.
func _update_grab_bar_visual() -> void:
	if _grab_bar_mat == null or _grab_bar_mesh == null:
		return
	var next_state: int = 0 if _dragging else (1 if _grab_bar_hovered else 2)
	if next_state == _grab_bar_visual_state:
		return
	_grab_bar_visual_state = next_state
	match next_state:
		0:
			_grab_bar_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
			_grab_bar_mesh.scale = Vector3(1.08, 1.15, 1.15)
		1:
			_grab_bar_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.88)
			_grab_bar_mesh.scale = Vector3(1.05, 1.10, 1.10)
		_:
			_grab_bar_mat.albedo_color = Color(0.9490, 0.9412, 0.9608, 0.56)
			_grab_bar_mesh.scale = Vector3.ONE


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
	return get_surface_chrome().hit_grab_bar(_xr, hand, self, false, 0.032, 0.055, 0.070)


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

	# Per-frame cache: hand blocking and GrabBar hits are queried by several
	# interaction passes below and cannot change within one frame.
	var blocked: Array[bool] = [false, false]
	var bar_hits: Array[Dictionary] = [{}, {}]
	if not _dragging:
		for hand in 2:
			blocked[hand] = _hand_blocked(hand)
			if not blocked[hand]:
				bar_hits[hand] = _hit_on_grab_bar(hand)

	# Refresh GrabBar hover feedback
	_grab_bar_hovered = false
	if not _dragging:
		for hand in 2:
			if not blocked[hand] and not bar_hits[hand].is_empty():
				_grab_bar_hovered = true
				break
	_update_grab_bar_visual()

	# 1. Direct finger poke on the Orb sphere is disabled: tapping the orb with
	# a finger no longer fires voice. Use the armed pointer + pinch instead.

	# 2. GrabBar drag (pinch or grip from any distance, bare hand or controller)
	if not _dragging:
		for hand in 2:
			if blocked[hand]:
				continue
			var can_pinch := _xr.can_claim_pinch_press(hand, self)
			var can_grip := _xr.can_claim_grip_press(hand, self)
			if can_pinch or can_grip:
				var bar_hit: Dictionary = bar_hits[hand]
				if not bar_hit.is_empty():
					if can_pinch and _xr.claim_pinch(hand, self):
						_begin_orb_drag(hand, bar_hit["position"] as Vector3, bool(bar_hit.get("direct", false)), true, tree)
						return
					elif can_grip and _xr.claim_grip(hand, self):
						_begin_orb_drag(hand, bar_hit["position"] as Vector3, bool(bar_hit.get("direct", false)), false, tree)
						return

	# 3. Pointer pinch on the orb sphere (armed ray OR near-field intentional pinch-tap).
	if not _dragging:
		if _pending_tap_hand >= 0:
			var tap_h: int = _pending_tap_hand
			var near_now: Dictionary = _near_orb_hit(tap_h, DIRECT_GRIP_RADIUS + 0.04)
			var cur_pos: Vector3 = near_now.get("position", _pending_tap_start) as Vector3
			if cur_pos.distance_to(_pending_tap_start) >= PINCH_DRAG_THRESHOLD:
				_pending_tap_hand = -1
			elif not _xr.is_trigger_pressed(tap_h):
				_pending_tap_hand = -1
				_trigger_consumed[tap_h] = false
				_trigger_voice(tree)
				return
		for hand in 2:
			if blocked[hand]:
				continue
			var armed: bool = true
			if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
				armed = bool(_xr.call("is_hand_pointer_armed", hand))
			if _xr.is_trigger_just_pressed(hand):
				if _trigger_consumed[hand]:
					continue
				if not bar_hits[hand].is_empty():
					continue
				if armed:
					var hit := _raycast_hit(hand)
					if not hit.is_empty():
						_trigger_consumed[hand] = true
						_pending_tap_hand = -1
						_trigger_voice(tree)
						continue
				if _xr.is_using_bare_hand(hand):
					var near_hit := _near_orb_hit(hand, DIRECT_GRIP_RADIUS)
					if not near_hit.is_empty():
						_pending_tap_hand = hand
						_pending_tap_start = near_hit["position"] as Vector3
						_trigger_consumed[hand] = true
			elif not _xr.is_trigger_pressed(hand):
				_trigger_consumed[hand] = false

	# 4. Close-range direct fist grip fallback on the orb sphere (<= 0.15 m)
	if not _dragging:
		for hand in 2:
			if blocked[hand]:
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
	# Trigger elastic spring recoil on state transition (gentler when muting)
	_bounce_velocity = -0.9 if new_state == State.MUTED else -1.9
	state_changed.emit(int(state), get_state_name())
	_refresh_state_label()


func _state_label_text(for_state: State) -> String:
	match for_state:
		State.LISTENING:
			return "Escuchando"
		State.WORKING:
			return "Pensando"
		State.SOLVING:
			return "Resolviendo"
		State.COMPOSING:
			return "Hablando"
		State.CONNECTING:
			return "Conectando"
		State.MUTED:
			return "Micrófono apagado"
		_:
			return "Orbe"


func _refresh_state_label() -> void:
	if _affordance != null and _affordance.has_method("set_label"):
		_affordance.set_label(_state_label_text(state))


func get_state_name() -> String:
	return STATE_NAMES.get(state, "breathing")


func _apply_state(target: State, immediate: bool) -> void:
	var look: Dictionary = STATE_LOOK.get(target, STATE_LOOK[State.BREATHING])
	_target_color = look.get("color", Color(0.88, 0.91, 0.96)) as Color
	_target_rim = look.get("rim", Color(0.96, 0.98, 1.0)) as Color
	_target_energy = float(look.get("energy", 0.65))
	_target_speed = float(look.get("speed", 0.35))
	_target_spread = float(look.get("spread", 1.0))
	_target_pulse_amp = float(look.get("pulse_amp", 1.0))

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

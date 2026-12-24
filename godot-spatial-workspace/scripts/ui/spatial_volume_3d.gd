class_name SpatialVolume3D
extends "res://scripts/ui/spatial_volume_root.gd"

signal close_requested()
signal drag_ended()
signal volume_focused(volume: Node3D)
signal pin_toggled(pinned: bool)
signal ornament_action_pressed(action_id: String)

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const FaceUserScript := preload("res://scripts/xr/spatial_face_user.gd")
const ManipulationMathScript := preload("res://scripts/ui/spatial_manipulation_math.gd")
const HoverStateScript := preload("res://scripts/ui/spatial_hover_state.gd")

const GRAB_COLLISION_LAYER := 2
const ROOM_COLLISION_MASK := 0x0001
const GRIP_MIN_DISTANCE := 0.05
const DIRECT_GRAB_MARGIN := 0.12
const SNAP_CLEARANCE := 0.012
const TABLETOP_NORMAL_THRESHOLD := 0.85
const ORNAMENT_VIEWPORT_SIZE := Vector2i(520, 72)
const ORNAMENT_WORLD_WIDTH := 0.34
const ORNAMENT_WORLD_HEIGHT := 0.047
const BOUNDS_BAR_THICKNESS := 0.006
const BOUNDS_BAR_INSET := 0.006
const CONTENT_FIT_FACTOR := 0.84
const MIN_VOLUME_SCALE := 0.35
const MAX_VOLUME_SCALE := 2.6
## Two-hand gestures ignore the first centimetre/degree of motion.
const BIMANUAL_SCALE_DEADZONE_M := 0.01
const BIMANUAL_SCALE_DEADZONE_RATIO := 0.03
const BIMANUAL_ROTATE_DEADZONE_DEG := 3.0
## PRISM / Scaled HOMER reel and PD-spring soft collision tuning.
const REEL_MIN_DEPTH := 0.55
const REEL_MAX_DEPTH := 3.6
const REEL_GAIN := 1.8
const PD_SPRING_OMEGA := 22.0
const PD_SPRING_MAX_ACCEL := 45.0
const PD_TETHER_MAX_M := 0.65
const ROOM_COLLISION_MARGIN := 0.012

# Momentum Poke + hover feedback (PICO emulator / OS 6 interaction insights).
const POKE_HOVER_MARGIN_M := 0.065
const POKE_CONTACT_SPEED_MIN := 0.05
const POKE_PUSH_GAIN := 1.0
const POKE_DAMPING := 2.0
const POKE_BRAKE_DAMPING := 12.0
const POKE_BLEND_TAU_SEC := 0.06
const MOMENTUM_MAX_SPEED := 6.0
const MOMENTUM_STOP_SPEED := 0.05
const HOVER_FADE_IN_SEC := 0.07
const HOVER_FADE_OUT_SEC := 0.14
# PICO OS 6 momentum poke details: accumulate while touching, inject on release.
const POKE_TRAVEL_THRESHOLD_M := 0.02
const POKE_FOLLOW_FRACTION := 0.25
const POKE_REST_DECAY := 8.0
const POKE_SWIPE_RESUME_SPEED := 0.16

@export var volume_id := ""
@export var volume_title := "Volumen 3D"
@export var volume_bounds := Vector3(0.55, 0.42, 0.55)
@export var snap_to_tabletop := true
@export var turntable_enabled := false
@export var turntable_speed_deg := 18.0
@export var show_bounds_always := false
@export var accent_color: Color = Color(0.86, 0.90, 0.96, 1.0)
@export var auto_face_user := true

var _content_pivot: Node3D
var _base_platter: MeshInstance3D
var _contact_shadow: MeshInstance3D
var _bounds_frame: Node3D
var _grab_area: Area3D
var _ornament_bar: Node3D
var _ornament_viewport: SubViewport
var _ornament_surface: MeshInstance3D
var _ornament_collider: Area3D
var _ornament_bridge: Node3D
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

const PINCH_DRAG_THRESHOLD := 0.045
const DIRECT_PINCH_DRAG_THRESHOLD := 0.020
const SINGLE_DRAG_DEADZONE_M := 0.024
const GRAB_BAR_WIDTH := 0.24
const GRAB_BAR_GLASS_IDLE := Color(0.9490, 0.9412, 0.9608, 0.56)
const GRAB_BAR_GLASS_HOVER := Color(0.9490, 0.9412, 0.9608, 0.90)
const GRAB_BAR_GLASS_DRAG := Color(0.9412, 0.9412, 0.9412, 1.0)
const CLOSE_ORB_GLASS_IDLE := Color(0.1490, 0.1333, 0.1647, 0.86)
const CLOSE_ORB_GLASS_HOVER := Color(1.0, 0.1882, 0.2824, 0.96)
const VOLUME_BASE_GLASS := Color(0.0902, 0.0745, 0.1137, 0.90) # SURFACE_CARD @ 0.90

var _xr_manager: XRManagerScript
var _dragging := false
var _dragging_hand := -1
var _second_hand := -1
var _direct_grab_mode := false
var _use_pinch := false
var _second_use_pinch := false
var _pending_pinch_hand: int = -1
var _pending_pinch_start := Vector3.ZERO
var _pending_pinch_hit := Vector3.ZERO
var _pending_pinch_direct := false
var _pending_pinch_depth := 0.0
var _direct_grab_start_hand_yaw: float = 0.0
var _direct_grab_start_vol_yaw: float = 0.0
var _single_drag_unlocked := false
var _single_drag_start_point := Vector3.ZERO
var _grab_mode := "move"
var _pinned := false
var _volume_visible := true
var _hovered := false
var _focus_dimmed := false
var _turntable_angle := 0.0
var _content_root: Node3D
var _content_auto_fit := true
var _custom_actions: Array = []
var _back_button: Button
var _pin_button: Button
var _rotate_button: Button
var _fit_button: Button
var _close_button: Button
var _title_label: Label
var _action_buttons: Array[Button] = []
var _bimanual_scale_enabled := true
var _bimanual_rotate_enabled := true
var _bimanual_start_distance := 0.0
var _bimanual_start_angle := 0.0
var _bimanual_start_scale := Vector3.ONE
var _bimanual_start_rotation := 0.0
var _bimanual_mid_offset := Vector3.ZERO
var _bimanual_scale_unlocked := false
var _bimanual_rot_unlocked := false
var _bimanual_rebaseline_needed := false
var _face_orbit_timer := 0.0
var _depth := {}
var _offset := {}
var _turntable_saved_angle := 0.0

# PRISM / Scaled HOMER indirect reel state.
var _drag_start_hand_dist := 0.0
var _reel_start_depth := 0.0

# PD-spring soft physical collision state.
var _pd_pos := Vector3.ZERO
var _pd_velocity := Vector3.ZERO
var _pd_active := false

# Virtual arcball rotation state (rotate grab mode).
var _arcball_prev_pt := Vector3.ZERO
var _arcball_has_prev := false

# Force-pull tween and tabletop snap preview disc.
var _force_pull_tween: Tween = null
var _tabletop_preview_mesh: MeshInstance3D = null

# Hover feedback (body hover in addition to the ornament bar).
var _body_hovered := false
var _hover_mix := 0.0
var _focus_alpha := 1.0
var _plate_mat: StandardMaterial3D = null
var _rim_mat: StandardMaterial3D = null
var _rim_inst: MeshInstance3D = null
var _hover_state = HoverStateScript.new()

# Momentum Poke state: finger flick spin with inertia.
var _momentum_angular := Vector3.ZERO
var _poke_prev_tip: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _poke_has_prev: Array[bool] = [false, false]
var _poke_prev_time: Array[float] = [0.0, 0.0]
var _poke_contact_active := false
var _poke_contact_hand := -1
var _poke_accum_omega := Vector3.ZERO
var _poke_braking := false
var _poke_travel_m := 0.0
var _poke_sensitivity := 1.0
var _poke_damping := POKE_DAMPING
var _poke_max_speed := MOMENTUM_MAX_SPEED
var _interaction_profile := "balanced"
var _arcball_sensitivity := 1.0
var _rotation_snap_deg := 0.0


func _ready() -> void:
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_build_volume()
	_sync_colliders_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_hide_tabletop_preview()
			_cancel_poke_contact()
			if _dragging:
				_end_drag()


func _process(delta: float) -> void:
	if _content_pivot == null:
		return
	if visible:
		_update_idle_facing(delta)
	if turntable_enabled and not _dragging and visible:
		_turntable_angle = fmod(_turntable_angle + delta * deg_to_rad(turntable_speed_deg), TAU)
		_content_pivot.rotation.y = _turntable_angle
	_process_interaction(delta)
	_update_momentum(delta)
	_update_hover_visual(delta)
	_update_bounds_visibility()


## Idle "aimbot": yaws the volume toward the headset and brings it back into
## the field of view when it was spawned in the ambient arc.
func _update_idle_facing(delta: float) -> void:
	if not auto_face_user or _dragging or _momentum_angular.length() > 0.02 or FaceUserScript.is_suspended(self):
		return
	var cam := FaceUserScript.camera_for(self)
	if cam == null:
		return
	FaceUserScript.smooth_yaw(self, cam, delta, FaceUserScript.DEFAULT_FOLLOW_SPEED)
	var orbit: bool = has_meta("face_orbit") and not _pinned
	_face_orbit_timer = FaceUserScript.keep_in_view(self, cam, delta, _face_orbit_timer, orbit)


# --- Construction ----------------------------------------------------------

func _build_volume() -> void:
	if _content_pivot != null:
		return
	
	var base_y: float = -volume_bounds.y * 0.5 + 0.02
	
	_content_pivot = Node3D.new()
	_content_pivot.name = "ContentPivot"
	_content_pivot.position = Vector3(0.0, base_y, 0.0)
	add_child(_content_pivot)
	
	_build_base_platter(base_y)
	_build_bounds_frame()
	_build_grab_area()
	_build_ornament_bar()
	_build_grab_bar()
	_build_tabletop_preview()


func _build_base_platter(base_y: float) -> void:
	var platter_radius: float = maxf(volume_bounds.x, volume_bounds.z) * 0.5 + 0.045
	
	var disc := CylinderMesh.new()
	disc.top_radius = platter_radius
	disc.bottom_radius = platter_radius * 0.94
	disc.height = 0.012
	disc.radial_segments = 48
	disc.rings = 1
	
	_base_platter = MeshInstance3D.new()
	_base_platter.name = "BasePlatter"
	_base_platter.mesh = disc
	_base_platter.position = Vector3(0.0, base_y - 0.006, 0.0)
	add_child(_base_platter)
	
	var rim := TorusMesh.new()
	rim.inner_radius = platter_radius * 0.93
	rim.outer_radius = platter_radius * 0.98
	rim.rings = 48
	rim.ring_segments = 12
	var rim_inst := MeshInstance3D.new()
	rim_inst.name = "BaseRim"
	rim_inst.mesh = rim
	rim_inst.position = Vector3(0.0, base_y - 0.006, 0.0)
	add_child(rim_inst)
	
	var plate_mat := StandardMaterial3D.new()
	plate_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	plate_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plate_mat.albedo_color = VOLUME_BASE_GLASS
	plate_mat.metallic = 0.18
	plate_mat.roughness = 0.32
	_base_platter.material_override = plate_mat

	var rim_mat := StandardMaterial3D.new()
	rim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rim_mat.albedo_color = Color(0.94, 0.96, 0.99, 0.28)
	rim_inst.material_override = rim_mat
	_plate_mat = plate_mat
	_rim_mat = rim_mat
	_rim_inst = rim_inst
	
	var shadow := QuadMesh.new()
	shadow.size = Vector2(platter_radius * 2.35, platter_radius * 2.35)
	_contact_shadow = MeshInstance3D.new()
	_contact_shadow.name = "ContactShadow"
	_contact_shadow.mesh = shadow
	_contact_shadow.position = Vector3(0.0, base_y - 0.013, 0.0)
	_contact_shadow.rotation.x = -PI * 0.5
	_contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_contact_shadow)
	
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	shadow_mat.albedo_color = Color(0.0, 0.02, 0.06, 0.34)
	_contact_shadow.material_override = shadow_mat


func _build_tabletop_preview() -> void:
	if _tabletop_preview_mesh != null:
		return
	var radius: float = maxf(volume_bounds.x, volume_bounds.z) * 0.5 + 0.06
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.004
	disc.radial_segments = 48
	disc.rings = 1
	_tabletop_preview_mesh = MeshInstance3D.new()
	_tabletop_preview_mesh.name = "TabletopSnapPreview"
	_tabletop_preview_mesh.mesh = disc
	_tabletop_preview_mesh.top_level = true
	_tabletop_preview_mesh.visible = false
	_tabletop_preview_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(0.86, 0.90, 0.96, 0.28)
	_tabletop_preview_mesh.material_override = mat
	add_child(_tabletop_preview_mesh)


func _build_bounds_frame() -> void:
	_bounds_frame = Node3D.new()
	_bounds_frame.name = "BoundsFrame"
	add_child(_bounds_frame)
	
	var half := volume_bounds * 0.5
	var bar_mat := StandardMaterial3D.new()
	bar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bar_mat.albedo_color = Color(0.94, 0.96, 0.99, 0.36)
	bar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	
	# Eight corner bars: three per corner, forming a corner bracket.
	for sx: int in [-1, 1]:
		for sy: int in [-1, 1]:
			for sz: int in [-1, 1]:
				var corner := Vector3(
					sx * (half.x - BOUNDS_BAR_INSET),
					sy * (half.y - BOUNDS_BAR_INSET),
					sz * (half.z - BOUNDS_BAR_INSET)
				)
				var leg_x := _make_bounds_bar(Vector3(BOUNDS_BAR_THICKNESS, BOUNDS_BAR_THICKNESS, BOUNDS_BAR_THICKNESS * 3.2), bar_mat)
				leg_x.position = corner + Vector3(-sx * BOUNDS_BAR_THICKNESS * 1.6, 0.0, 0.0)
				_bounds_frame.add_child(leg_x)
				
				var leg_y := _make_bounds_bar(Vector3(BOUNDS_BAR_THICKNESS, BOUNDS_BAR_THICKNESS * 3.2, BOUNDS_BAR_THICKNESS), bar_mat)
				leg_y.position = corner + Vector3(0.0, -sy * BOUNDS_BAR_THICKNESS * 1.6, 0.0)
				_bounds_frame.add_child(leg_y)
				
				var leg_z := _make_bounds_bar(Vector3(BOUNDS_BAR_THICKNESS * 3.2, BOUNDS_BAR_THICKNESS, BOUNDS_BAR_THICKNESS), bar_mat)
				leg_z.position = corner + Vector3(0.0, 0.0, -sz * BOUNDS_BAR_THICKNESS * 1.6)
				_bounds_frame.add_child(leg_z)
	
	_bounds_frame.visible = show_bounds_always


func _make_bounds_bar(size: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var inst := MeshInstance3D.new()
	inst.mesh = box
	inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return inst


func _build_grab_area() -> void:
	_grab_area = Area3D.new()
	_grab_area.name = "VolumeGrabArea"
	_grab_area.collision_layer = GRAB_COLLISION_LAYER
	_grab_area.collision_mask = 0
	_grab_area.monitorable = true
	_grab_area.monitoring = false
	add_child(_grab_area)
	
	var shape := BoxShape3D.new()
	shape.size = Vector3(
		maxf(volume_bounds.x, 0.12),
		maxf(volume_bounds.y, 0.12),
		maxf(volume_bounds.z, 0.12)
	)
	var col := CollisionShape3D.new()
	col.shape = shape
	_grab_area.add_child(col)
	
	_grab_area.position = Vector3.ZERO


func _build_ornament_bar() -> void:
	var half := volume_bounds * 0.5
	
	_ornament_bar = Node3D.new()
	_ornament_bar.name = "OrnamentBar"
	_ornament_bar.position = Vector3(0.0, -half.y - 0.055, half.z + 0.03)
	add_child(_ornament_bar)
	
	_ornament_viewport = SubViewport.new()
	_ornament_viewport.name = "OrnamentViewport"
	_ornament_viewport.size = ORNAMENT_VIEWPORT_SIZE
	_ornament_viewport.transparent_bg = true
	_ornament_viewport.handle_input_locally = true
	_ornament_viewport.msaa_2d = Viewport.MSAA_DISABLED
	_ornament_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_ornament_bar.add_child(_ornament_viewport)
	
	var quad := QuadMesh.new()
	quad.size = Vector2(ORNAMENT_WORLD_WIDTH, ORNAMENT_WORLD_HEIGHT)
	_ornament_surface = MeshInstance3D.new()
	_ornament_surface.name = "OrnamentSurface"
	_ornament_surface.mesh = quad
	_ornament_bar.add_child(_ornament_surface)
	
	var surf_mat := StandardMaterial3D.new()
	surf_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	surf_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	surf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	surf_mat.albedo_texture = _ornament_viewport.get_texture()
	_ornament_surface.material_override = surf_mat
	
	_ornament_collider = Area3D.new()
	_ornament_collider.name = "OrnamentCollider"
	_ornament_collider.collision_layer = GRAB_COLLISION_LAYER
	_ornament_collider.collision_mask = 0
	_ornament_collider.monitorable = true
	_ornament_collider.monitoring = false
	_ornament_bar.add_child(_ornament_collider)
	
	var orn_shape := BoxShape3D.new()
	orn_shape.size = Vector3(ORNAMENT_WORLD_WIDTH, ORNAMENT_WORLD_HEIGHT, 0.012)
	var orn_col := CollisionShape3D.new()
	orn_col.shape = orn_shape
	_ornament_collider.add_child(orn_col)
	
	_build_ornament_ui()
	
	_ornament_bridge = SpatialViewportBridgeScript.new()
	_ornament_bridge.name = "SpatialViewportBridge"
	_ornament_bridge.sub_viewport_path = ^"../OrnamentViewport"
	_ornament_bridge.surface_path = ^"../OrnamentSurface"
	_ornament_bridge.collider_path = ^"../OrnamentCollider"
	_ornament_bar.add_child(_ornament_bridge)
	
	if _ornament_bridge.has_signal("hover_changed"):
		_ornament_bridge.connect("hover_changed", _on_ornament_hover_changed)
	if _ornament_bridge.has_signal("clicked"):
		_ornament_bridge.connect("clicked", _on_ornament_clicked)


func _build_ornament_ui() -> void:
	var root := PanelContainer.new()
	root.name = "OrnamentRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_stylebox_override("panel", VisionOSThemeScript.make_glass_style(VisionOSThemeScript.SURFACE_CARD, 0.92, 20))
	_ornament_viewport.add_child(root)
	
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	root.add_child(margin)
	
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(row)
	
	var btn_theme: Theme = VisionOSThemeScript.make_button_theme(accent_color)
	
	_title_label = Label.new()
	_title_label.name = "VolumeTitle"
	_title_label.text = volume_title
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_label.custom_minimum_size = Vector2(120, 30)
	_title_label.clip_text = true
	_title_label.add_theme_font_size_override("font_size", 14)
	_title_label.add_theme_color_override("font_color", Color(0.94, 0.96, 0.99, 0.95))
	row.add_child(_title_label)
	
	_rotate_button = _make_ornament_button("Rotar", btn_theme, Vector2(76, 30))
	_rotate_button.pressed.connect(_on_rotate_pressed)
	row.add_child(_rotate_button)
	
	_pin_button = _make_ornament_button("Pin", btn_theme, Vector2(58, 30))
	_pin_button.pressed.connect(_on_pin_pressed)
	row.add_child(_pin_button)
	
	_fit_button = _make_ornament_button("Ajustar", btn_theme, Vector2(82, 30))
	_fit_button.pressed.connect(_on_fit_pressed)
	row.add_child(_fit_button)
	
	_back_button = _make_ornament_button("◀", btn_theme, Vector2(40, 30))
	_back_button.pressed.connect(_on_back_pressed)
	_back_button.visible = false
	row.add_child(_back_button)
	
	_close_button = _make_ornament_button("✕", btn_theme, Vector2(40, 30))
	_close_button.pressed.connect(_on_close_pressed)
	row.add_child(_close_button)
	
	_rebuild_custom_action_buttons(row, btn_theme)


func _build_grab_bar() -> void:
	if _grab_bar_root != null:
		return
	var half := volume_bounds * 0.5
	var chrome := get_surface_chrome()
	chrome.attach(self, Vector3(0.0, -half.y - 0.114, half.z + 0.03), GRAB_BAR_WIDTH, GRAB_BAR_WIDTH + 0.02, true, 0.007, 0.030)
	_grab_bar_root = chrome.root
	_grab_bar_root.name = "GrabBar"
	_grab_bar_mesh = chrome.grab_bar_mesh
	_grab_bar_mat = chrome.grab_bar_mat
	_grab_bar_area = chrome.grab_bar_area
	_close_orb_mesh = chrome.close_orb_mesh
	_close_orb_mat = chrome.close_orb_mat
	_close_orb_area = chrome.close_orb_area


func _is_hand_over_ui_surface(hand: int) -> bool:
	if _xr_manager != null and _xr_manager.has_method("is_hand_over_ui_surface"):
		return bool(_xr_manager.call("is_hand_over_ui_surface", hand))
	return false


func _is_ornament_hovered(hand: int) -> bool:
	if _ornament_collider == null or _xr_manager == null:
		return false
	if not _hit_on_ornament(hand).is_empty():
		return true
	if _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				var lp: Vector3 = _ornament_collider.to_local(gp)
				if absf(lp.x) <= ORNAMENT_WORLD_WIDTH * 0.5 + 0.02 and absf(lp.y) <= ORNAMENT_WORLD_HEIGHT * 0.5 + 0.02 and absf(lp.z) <= 0.045:
					return true
	return false


func _hit_on_grab_bar(hand: int) -> Dictionary:
	return get_surface_chrome().hit_grab_bar(_xr_manager, hand, self, false, 0.032, 0.055, 0.070)


func _hit_on_close_orb(hand: int) -> bool:
	return get_surface_chrome().hit_close_orb(_xr_manager, hand, self)


func _update_grab_bar_and_close() -> bool:
	var state: Dictionary = get_surface_chrome().update_interaction(_xr_manager, self, _dragging, false)
	_grab_bar_hovered = bool(state.get("hovered_bar", false))
	_close_orb_hovered = bool(state.get("hovered_close", false))
	if bool(state.get("close_requested", false)):
		_on_close_pressed()
		return true
	return false


func _make_ornament_button(text: String, btn_theme: Theme, min_size: Vector2) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.theme = btn_theme
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 13)
	return btn


func _rebuild_custom_action_buttons(row: HBoxContainer, btn_theme: Theme) -> void:
	for existing in _action_buttons:
		if is_instance_valid(existing):
			existing.get_parent().remove_child(existing)
			existing.queue_free()
	_action_buttons.clear()
	
	for action in _custom_actions:
		if not (action is Dictionary):
			continue
		var data: Dictionary = action
		var action_id: String = str(data.get("id", ""))
		var label: String = str(data.get("label", action_id))
		if action_id.is_empty():
			continue
		var btn := _make_ornament_button(label, btn_theme, Vector2(maxf(64.0, 18.0 * float(label.length())), 30))
		btn.pressed.connect(_on_custom_action_pressed.bind(action_id))
		row.add_child(btn)
		_action_buttons.append(btn)


# --- Public API ------------------------------------------------------------

func set_title(title: String) -> void:
	volume_title = title
	if _title_label != null and is_instance_valid(_title_label):
		_title_label.text = title


func set_content_node(content: Node3D, auto_fit: bool = true) -> void:
	if _content_pivot == null:
		return
	clear_content()
	if content == null or not is_instance_valid(content):
		_content_root = null
		return
	if content.get_parent() != null:
		content.get_parent().remove_child(content)
	_content_root = content
	_content_auto_fit = auto_fit
	_content_pivot.add_child(content)
	if auto_fit:
		auto_fit_content()


func clear_content() -> void:
	if _content_root != null and is_instance_valid(_content_root):
		_content_root.get_parent().remove_child(_content_root)
		_content_root.queue_free()
	_content_root = null


func get_content_root() -> Node3D:
	if _content_root != null and is_instance_valid(_content_root):
		return _content_root
	return null


func auto_fit_content() -> void:
	if _content_pivot == null:
		return
	var root := get_content_root()
	if root == null:
		return
	
	var combined := _compute_combined_aabb(root)
	if combined.size.length_squared() <= 0.000001:
		return
	
	var target := volume_bounds * CONTENT_FIT_FACTOR
	var longest: float = maxf(maxf(combined.size.x, combined.size.y), combined.size.z)
	if longest <= 0.0001:
		return
	var fit_scale: float = minf(target.x / maxf(combined.size.x, 0.0001), target.y / maxf(combined.size.y, 0.0001))
	fit_scale = minf(fit_scale, target.z / maxf(combined.size.z, 0.0001))
	fit_scale = clampf(fit_scale, 0.0001, 1000.0)
	
	var base_y: float = -volume_bounds.y * 0.5 + 0.02
	var pivot_scale: float = _content_pivot.scale.x
	if pivot_scale <= 0.0001:
		pivot_scale = 1.0
	
	root.scale = Vector3.ONE * (fit_scale / pivot_scale)
	root.position = Vector3(
		-(combined.position.x + combined.size.x * 0.5) * fit_scale,
		-(combined.position.y) * fit_scale + 0.004,
		-(combined.position.z + combined.size.z * 0.5) * fit_scale
	)
	root.rotation = Vector3.ZERO
	_content_pivot.position = Vector3(0.0, base_y, 0.0)


func _compute_combined_aabb(root: Node3D) -> AABB:
	var combined := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is VisualInstance3D:
			var visual := current as VisualInstance3D
			var box := visual.get_aabb()
			if box.size.length_squared() <= 0.000001:
				continue
			if first:
				combined = box
				first = false
			else:
				combined = combined.merge(box)
		for child in current.get_children():
			stack.push_back(child)
	if first:
		return AABB()
	return combined


func set_pinned(pinned: bool) -> void:
	if _pinned == pinned:
		return
	_pinned = pinned
	if _pin_button != null and is_instance_valid(_pin_button):
		_pin_button.text = "Pin"
	pin_toggled.emit(_pinned)


func is_pinned() -> bool:
	return _pinned


func set_turntable(enabled: bool) -> void:
	turntable_enabled = enabled
	if not enabled:
		_turntable_angle = 0.0
		if _content_pivot != null:
			_content_pivot.rotation.y = 0.0


func is_turntable_enabled() -> bool:
	return turntable_enabled


func set_ornament_actions(actions: Array) -> void:
	_custom_actions = actions.duplicate()
	if _ornament_viewport == null or not is_instance_valid(_ornament_viewport):
		return
	var row := _ornament_viewport.get_node_or_null("OrnamentRoot/MarginContainer/HBoxContainer") as HBoxContainer
	if row == null:
		return
	var btn_theme: Theme = VisionOSThemeScript.make_button_theme(accent_color)
	_rebuild_custom_action_buttons(row, btn_theme)


func set_back_button_visible(show_back: bool) -> void:
	if _back_button != null and is_instance_valid(_back_button):
		_back_button.visible = show_back


func is_dragging() -> bool:
	return _dragging


func set_focus_dim(dimmed: bool) -> void:
	_focus_dimmed = dimmed
	var target_alpha: float = 0.55 if dimmed else 1.0
	_focus_alpha = target_alpha
	_apply_hover_visuals()
	if _ornament_surface != null and is_instance_valid(_ornament_surface):
		var surf_mat := _ornament_surface.material_override as StandardMaterial3D
		if surf_mat != null:
			surf_mat.albedo_color = Color(1.0, 1.0, 1.0, target_alpha)


func set_volume_visible(show: bool) -> void:
	_volume_visible = show
	visible = show
	_sync_colliders_enabled()


func apply_spatial_settings(settings: Dictionary) -> void:
	if settings.has("panel_auto_face_user"):
		auto_face_user = bool(settings.get("panel_auto_face_user", true))
	if settings.has("volume_snap_to_tabletop"):
		snap_to_tabletop = bool(settings.get("volume_snap_to_tabletop", true))
	if settings.has("turntable_enabled"):
		set_turntable(bool(settings.get("turntable_enabled", false)))
	if settings.has("turntable_speed_deg"):
		turntable_speed_deg = clampf(float(settings.get("turntable_speed_deg", 18.0)), 0.0, 180.0)
	if settings.has("volume_bounds"):
		var bounds: Vector3 = settings.get("volume_bounds", volume_bounds)
		volume_bounds = Vector3(
			maxf(bounds.x, 0.05),
			maxf(bounds.y, 0.05),
			maxf(bounds.z, 0.05)
		)
	apply_interaction_rules(settings)


func apply_interaction_rules(rules: Dictionary) -> void:
	if rules.has("bimanual_scale_enabled"):
		_bimanual_scale_enabled = bool(rules.get("bimanual_scale_enabled", true))
	if rules.has("bimanual_rotate_enabled"):
		_bimanual_rotate_enabled = bool(rules.get("bimanual_rotate_enabled", true))
	if rules.has("interaction_profile"):
		var prof: String = String(rules.get("interaction_profile", "balanced")).strip_edges().to_lower()
		if prof == "showcase":
			_interaction_profile = "showcase"
			_poke_sensitivity = 1.25
			_poke_damping = 1.4
			_poke_max_speed = 7.0
			_arcball_sensitivity = 1.1
			_rotation_snap_deg = 0.0
		elif prof == "editing":
			_interaction_profile = "editing"
			_poke_sensitivity = 0.75
			_poke_damping = 2.5
			_poke_max_speed = 4.5
			_arcball_sensitivity = 0.9
			_rotation_snap_deg = 15.0
		else:
			_interaction_profile = "balanced"
			_poke_sensitivity = 1.0
			_poke_damping = POKE_DAMPING
			_poke_max_speed = MOMENTUM_MAX_SPEED
			_arcball_sensitivity = 1.0
			_rotation_snap_deg = 0.0
	if rules.has("poke_sensitivity"):
		_poke_sensitivity = clampf(float(rules.get("poke_sensitivity", _poke_sensitivity)), 0.25, 3.0)
	if rules.has("poke_damping"):
		_poke_damping = clampf(float(rules.get("poke_damping", _poke_damping)), 0.2, 12.0)
	if rules.has("poke_max_speed"):
		_poke_max_speed = clampf(float(rules.get("poke_max_speed", _poke_max_speed)), 0.5, 12.0)
	if rules.has("rotation_snap_deg"):
		_rotation_snap_deg = clampf(float(rules.get("rotation_snap_deg", _rotation_snap_deg)), 0.0, 45.0)
	if rules.has("arcball_sensitivity"):
		_arcball_sensitivity = clampf(float(rules.get("arcball_sensitivity", _arcball_sensitivity)), 0.3, 2.0)


# --- Ornament callbacks ----------------------------------------------------

func _on_rotate_pressed() -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	set_turntable(not turntable_enabled)


func _on_pin_pressed() -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	set_pinned(not _pinned)


func _on_fit_pressed() -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	auto_fit_content()


func _on_back_pressed() -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	close_requested.emit()


func _on_close_pressed() -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	close_requested.emit()


func _on_custom_action_pressed(action_id: String) -> void:
	SpatialAudioScript.play_click(get_tree(), global_position)
	ornament_action_pressed.emit(action_id)


func _on_ornament_hover_changed(hovering: bool) -> void:
	_hovered = hovering
	if hovering:
		volume_focused.emit(self)


func _on_ornament_clicked() -> void:
	volume_focused.emit(self)


# --- Collider hygiene ------------------------------------------------------

func _sync_colliders_enabled() -> void:
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	var active: bool = vis and _volume_visible
	_set_area_enabled(_grab_area, active)
	_set_area_enabled(_ornament_collider, active)
	_set_area_enabled(_grab_bar_area, active)
	_set_area_enabled(_close_orb_area, active)


func _set_area_enabled(area: Area3D, active: bool) -> void:
	if area == null or not is_instance_valid(area):
		return
	area.collision_layer = GRAB_COLLISION_LAYER if active else 0
	area.monitorable = active


func _update_bounds_visibility() -> void:
	if _bounds_frame == null or not is_instance_valid(_bounds_frame):
		return
	var should_show: bool = show_bounds_always or _hovered or _body_hovered or _hover_mix > 0.02 or _dragging
	if _bounds_frame.visible != should_show:
		_bounds_frame.visible = should_show


func _update_hover_visual(delta: float) -> void:
	var score: float = 1.0 if (_body_hovered or _hovered or _dragging) else 0.0
	var prev_mix: float = _hover_mix
	_hover_mix = _hover_state.update(score, delta)
	if absf(_hover_mix - prev_mix) > 0.0001:
		_apply_hover_visuals()


func _apply_hover_visuals() -> void:
	if _plate_mat != null:
		var hover_col := Color(
			minf(VOLUME_BASE_GLASS.r + 0.08, 1.0),
			minf(VOLUME_BASE_GLASS.g + 0.10, 1.0),
			minf(VOLUME_BASE_GLASS.b + 0.14, 1.0),
			0.92
		)
		var plate_col: Color = VOLUME_BASE_GLASS.lerp(hover_col, _hover_mix)
		plate_col.a *= _focus_alpha
		_plate_mat.albedo_color = plate_col
		_plate_mat.emission_enabled = _hover_mix > 0.01
		_plate_mat.emission = accent_color * 0.35
		_plate_mat.emission_energy_multiplier = _hover_mix * 0.45
	if _rim_mat != null:
		var rim_idle := Color(0.94, 0.96, 0.99, 0.28)
		var rim_hover := Color(
			minf(accent_color.r + 0.05, 1.0),
			minf(accent_color.g + 0.05, 1.0),
			minf(accent_color.b + 0.05, 1.0),
			0.86
		)
		_rim_mat.albedo_color = rim_idle.lerp(rim_hover, _hover_mix)
	if _rim_inst != null and is_instance_valid(_rim_inst):
		_rim_inst.scale = Vector3.ONE * (1.0 + 0.018 * _hover_mix)


# --- Interaction ------------------------------------------------------------

func _process_interaction(delta: float) -> void:
	if _xr_manager == null:
		return
	if not is_visible_in_tree():
		if _dragging:
			_end_drag()
		return
	if _update_grab_bar_and_close():
		_body_hovered = false
		return
	_update_body_hover()
	
	if not _dragging:
		_update_poke_interaction(delta)
		for hand: int in [0, 1]:
			if _try_start_grab(hand):
				return
		return
	
	if _second_hand >= 0:
		var primary_active := _is_hand_holding(_dragging_hand, _use_pinch)
		var secondary_active := _is_hand_holding(_second_hand, _second_use_pinch)
		if not primary_active and not secondary_active:
			_end_drag()
			return
		if not primary_active and secondary_active:
			_transition_to_single(_second_hand)
			_update_single(_dragging_hand, delta)
			return
		if primary_active and not secondary_active:
			_transition_to_single(_dragging_hand)
			_update_single(_dragging_hand, delta)
			return
		_update_bimanual()
		return
	
	if not _is_hand_holding(_dragging_hand, _use_pinch):
		_end_drag()
		return
	
	# Second hand joins for bimanual scale/rotate: level-based so a pinch/grip
	# that started before the first hand's grab is not missed, and accepted on
	# the grab bar or the volume body.
	var candidate_second: int = 1 - _dragging_hand
	if _xr_manager.can_claim_grip(candidate_second, self):
		var second_hit := _hit_on_grab_bar(candidate_second)
		if second_hit.is_empty() and not _is_ornament_hovered(candidate_second):
			second_hit = _hit_on_grab_area(candidate_second)
		if not second_hit.is_empty() and _xr_manager.claim_grip(candidate_second, self):
			_attach_second_hand(candidate_second, false, second_hit)
			return
	if _xr_manager.is_using_bare_hand(candidate_second) and _xr_manager.can_claim_pinch(candidate_second, self):
		var second_pinch_hit := _hit_on_grab_bar(candidate_second)
		if second_pinch_hit.is_empty() and not _is_ornament_hovered(candidate_second):
			second_pinch_hit = _hit_on_grab_area(candidate_second)
		if not second_pinch_hit.is_empty() and _xr_manager.claim_pinch(candidate_second, self):
			_attach_second_hand(candidate_second, true, second_pinch_hit)
			return
	
	_update_single(_dragging_hand, delta)


## Hover feedback on the volume body (PICO HoverEffectComponent analogue):
## true when a hand hovers the body collider, pinches near it or points at it.
func _update_body_hover() -> void:
	var was_hovered: bool = _body_hovered
	_body_hovered = false
	if _dragging or _xr_manager == null:
		return
	for hand: int in [0, 1]:
		if _is_ornament_hovered(hand) or _is_hand_over_ui_surface(hand):
			continue
		if _is_body_hovered_by_hand(hand):
			_body_hovered = true
			break
	if _body_hovered and not was_hovered:
		volume_focused.emit(self)


func _is_body_hovered_by_hand(hand: int) -> bool:
	if _grab_area == null or _xr_manager == null:
		return false
	if not _hit_on_grab_area(hand).is_empty():
		return true
	var half_bounds: Vector3 = Vector3(maxf(volume_bounds.x, 0.12), maxf(volume_bounds.y, 0.12), maxf(volume_bounds.z, 0.12)) * 0.5
	var margin: float = POKE_HOVER_MARGIN_M
	if _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				var lp: Vector3 = to_local(gp)
				if absf(lp.x) <= half_bounds.x + margin and absf(lp.y) <= half_bounds.y + margin and absf(lp.z) <= half_bounds.z + margin:
					return true
	if _xr_manager.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			if tip.is_finite():
				var lt: Vector3 = to_local(tip)
				if absf(lt.x) <= half_bounds.x + margin and absf(lt.y) <= half_bounds.y + margin and absf(lt.z) <= half_bounds.z + margin:
					return true
	return false


## Returns true when the hand is in pointing/poke InteractionKind (PICO OS 6
## parity: Poke rotates, DirectPinch/RayBasedPinch move).
func _is_poke_ready(hand: int) -> bool:
	if _xr_manager == null:
		return false
	if _xr_manager.has_method("is_poke_interaction"):
		return bool(_xr_manager.call("is_poke_interaction", hand))
	var pointing: bool = false
	if _xr_manager.has_method("is_index_extended"):
		pointing = bool(_xr_manager.call("is_index_extended", hand))
	if not pointing and _xr_manager.has_method("is_hand_pointing_pose"):
		pointing = bool(_xr_manager.call("is_hand_pointing_pose", hand))
	return pointing


## Releases poke ownership and injects the accumulated flick angular velocity
## (PICO momentum rotation: inject at interaction end, damped afterwards).
func _end_poke_contact() -> void:
	if not _poke_contact_active:
		return
	var hand: int = _poke_contact_hand
	if _xr_manager != null and hand >= 0 and _xr_manager.has_method("release_poke"):
		_xr_manager.call("release_poke", hand, self)
	if _poke_braking:
		# Touch acted as a brake: settle any residual spin.
		if _momentum_angular.length() < POKE_SWIPE_RESUME_SPEED:
			_momentum_angular = Vector3.ZERO
	else:
		_momentum_angular = ManipulationMathScript.finalize_poke_release(_poke_accum_omega, _poke_max_speed, MOMENTUM_STOP_SPEED)
	_poke_contact_active = false
	_poke_contact_hand = -1
	_poke_accum_omega = Vector3.ZERO
	_poke_braking = false
	_poke_travel_m = 0.0


## Aborts an active poke contact without injecting momentum (grab/close/hide).
func _cancel_poke_contact() -> void:
	if _poke_contact_active and _xr_manager != null and _poke_contact_hand >= 0 and _xr_manager.has_method("release_poke"):
		_xr_manager.call("release_poke", _poke_contact_hand, self)
	_poke_contact_active = false
	_poke_contact_hand = -1
	_poke_accum_omega = Vector3.ZERO
	_poke_braking = false
	_poke_travel_m = 0.0


func _apply_poke_follow(dt_s: float) -> void:
	# Small immediate follow so dragging feels connected; the rest is released
	# as inertia when the finger lifts.
	var follow: Vector3 = _poke_accum_omega * POKE_FOLLOW_FRACTION
	if snap_to_tabletop:
		rotation.y = wrapf(rotation.y + follow.y * dt_s, -PI, PI)
	else:
		rotation.y = wrapf(rotation.y + follow.y * dt_s, -PI, PI)
		rotation.x = clampf(rotation.x + follow.x * dt_s, deg_to_rad(-80.0), deg_to_rad(80.0))
		rotation.z = wrapf(rotation.z + follow.z * dt_s, -PI, PI)


## Momentum Poke: tangential index-finger pushes are accumulated during contact
## (after a 2 cm travel threshold so poke-clicks never spin) and injected as
## angular velocity on release. Re-touching slowly brakes; pinching stops it.
func _update_poke_interaction(_delta: float) -> void:
	if _xr_manager == null:
		_poke_has_prev = [false, false]
		_end_poke_contact()
		return
	var half_bounds: Vector3 = volume_bounds * 0.5
	var margin: float = POKE_HOVER_MARGIN_M
	var now_ms: int = Time.get_ticks_msec()
	var contact_valid_now: bool = false
	for hand: int in [0, 1]:
		if not _is_poke_ready(hand):
			_poke_has_prev[hand] = false
			continue
		if not _xr_manager.has_method("get_hand_index_tip_position"):
			_poke_has_prev[hand] = false
			continue
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if not bool(tip_info.get("active", false)):
			_poke_has_prev[hand] = false
			continue
		var tip_world: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
		if not tip_world.is_finite():
			_poke_has_prev[hand] = false
			continue
		var local_tip: Vector3 = to_local(tip_world)
		var near: bool = absf(local_tip.x) <= half_bounds.x + margin and absf(local_tip.y) <= half_bounds.y + margin and absf(local_tip.z) <= half_bounds.z + margin
		if not near:
			_poke_has_prev[hand] = false
			continue
		# Another hand already owns the poke: keep tracking its tip but ignore.
		if _poke_contact_active and _poke_contact_hand != hand:
			_poke_prev_tip[hand] = tip_world
			_poke_prev_time[hand] = float(now_ms)
			_poke_has_prev[hand] = true
			continue
		if not _poke_has_prev[hand]:
			_poke_prev_tip[hand] = tip_world
			_poke_prev_time[hand] = float(now_ms)
			_poke_has_prev[hand] = true
			continue
		var local_clamped := Vector3(
			clampf(local_tip.x, -half_bounds.x, half_bounds.x),
			clampf(local_tip.y, -half_bounds.y, half_bounds.y),
			clampf(local_tip.z, -half_bounds.z, half_bounds.z)
		)
		var outside_vec: Vector3 = local_tip - local_clamped
		var local_normal := Vector3.ZERO
		if outside_vec.length_squared() > 1e-8:
			local_normal = outside_vec.normalized()
		else:
			var ax: float = absf(local_tip.x) / maxf(half_bounds.x, 0.001)
			var ay: float = absf(local_tip.y) / maxf(half_bounds.y, 0.001)
			var az: float = absf(local_tip.z) / maxf(half_bounds.z, 0.001)
			if ax >= ay and ax >= az:
				local_normal = Vector3(signf(local_tip.x), 0.0, 0.0)
			elif ay >= az:
				local_normal = Vector3(0.0, signf(local_tip.y), 0.0)
			else:
				local_normal = Vector3(0.0, 0.0, signf(local_tip.z))
		if local_normal.length_squared() < 1e-8:
			local_normal = Vector3.UP
		var world_normal: Vector3 = (global_basis * local_normal).normalized()
		var dt_s: float = clampf((float(now_ms) - _poke_prev_time[hand]) * 0.001, 0.004, 0.08)
		var delta_pos: Vector3 = tip_world - _poke_prev_tip[hand]
		_poke_prev_tip[hand] = tip_world
		_poke_prev_time[hand] = float(now_ms)
		_poke_has_prev[hand] = true
		var v_t: Vector3 = ManipulationMathScript.compute_tangential_velocity(delta_pos, dt_s, world_normal)
		var speed_t: float = v_t.length()
		contact_valid_now = true
		if not _poke_contact_active:
			if _xr_manager.has_method("claim_poke") and not bool(_xr_manager.call("claim_poke", hand, self)):
				contact_valid_now = false
				continue
			_poke_contact_active = true
			_poke_contact_hand = hand
			_poke_accum_omega = Vector3.ZERO
			_poke_travel_m = 0.0
			_poke_braking = ManipulationMathScript.poke_contact_should_brake(_momentum_angular.length(), speed_t, 0.15, POKE_SWIPE_RESUME_SPEED)
			if not _poke_braking:
				# Clear stale velocity when a new interaction starts (PICO note).
				_momentum_angular = Vector3.ZERO
		_poke_travel_m += speed_t * dt_s
		var contact_world: Vector3 = global_transform * local_clamped
		var r_world: Vector3 = contact_world - global_position
		var world_scale: float = maxf(absf(scale.x), maxf(absf(scale.y), absf(scale.z)))
		var radius: float = maxf(volume_bounds.x, maxf(volume_bounds.y, volume_bounds.z)) * 0.5 * world_scale
		if _poke_braking:
			_momentum_angular = _momentum_angular * exp(-POKE_BRAKE_DAMPING * dt_s)
			if speed_t >= POKE_SWIPE_RESUME_SPEED:
				# Real swipe after a braking touch: start a fresh accumulation.
				_poke_braking = false
				_momentum_angular = Vector3.ZERO
				_poke_accum_omega = Vector3.ZERO
				_poke_travel_m = 0.0
			elif _momentum_angular.length() < MOMENTUM_STOP_SPEED:
				_momentum_angular = Vector3.ZERO
		elif speed_t >= POKE_CONTACT_SPEED_MIN and _poke_travel_m >= POKE_TRAVEL_THRESHOLD_M:
			var omega_target: Vector3 = ManipulationMathScript.compute_poke_angular_velocity(r_world, v_t, radius, 0.18, _poke_max_speed) * POKE_PUSH_GAIN * _poke_sensitivity
			_poke_accum_omega = ManipulationMathScript.accumulate_poke_angular_velocity(_poke_accum_omega, omega_target, dt_s, POKE_BLEND_TAU_SEC)
			_apply_poke_follow(dt_s)
			FaceUserScript.mark_explicit_intent(self)
		elif speed_t < POKE_CONTACT_SPEED_MIN:
			# Finger resting on the surface: friction decays the accumulated flick.
			_poke_accum_omega = _poke_accum_omega * exp(-POKE_REST_DECAY * dt_s)
			if _poke_accum_omega.length() < MOMENTUM_STOP_SPEED:
				_poke_accum_omega = Vector3.ZERO
	if _poke_contact_active and not contact_valid_now:
		_end_poke_contact()


func _update_momentum(delta: float) -> void:
	if _dragging:
		_momentum_angular = Vector3.ZERO
		return
	if _poke_contact_active and not _poke_braking:
		# Spin is still being accumulated; only partial follow applies now.
		return
	if _momentum_angular.length_squared() <= 1e-8:
		_momentum_angular = Vector3.ZERO
		return
	_momentum_angular = ManipulationMathScript.step_angular_momentum(_momentum_angular, delta, _poke_damping, MOMENTUM_STOP_SPEED)
	if _momentum_angular.length_squared() <= 1e-8:
		_momentum_angular = Vector3.ZERO
		return
	if snap_to_tabletop:
		# Keep the platter level: only yaw spin (globe-like) survives while the
		# volume rests on a tabletop; tilt decays back to level.
		rotation.y = wrapf(rotation.y + _momentum_angular.y * delta, -PI, PI)
		rotation.x = lerp_angle(rotation.x, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		rotation.z = lerp_angle(rotation.z, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		_momentum_angular.x *= exp(-POKE_BRAKE_DAMPING * delta)
		_momentum_angular.z *= exp(-POKE_BRAKE_DAMPING * delta)
	else:
		rotation.y = wrapf(rotation.y + _momentum_angular.y * delta, -PI, PI)
		rotation.x = clampf(rotation.x + _momentum_angular.x * delta, deg_to_rad(-80.0), deg_to_rad(80.0))
		rotation.z = wrapf(rotation.z + _momentum_angular.z * delta, -PI, PI)
	FaceUserScript.mark_explicit_intent(self)


func is_body_hovered() -> bool:
	return _body_hovered


func get_hover_mix() -> float:
	return _hover_mix


func get_momentum_angular_velocity() -> Vector3:
	return _momentum_angular


func get_momentum_speed() -> float:
	return _momentum_angular.length()


func get_interaction_profile() -> String:
	return _interaction_profile


func get_poke_sensitivity() -> float:
	return _poke_sensitivity


func get_poke_damping() -> float:
	return _poke_damping


func get_poke_max_speed() -> float:
	return _poke_max_speed


func get_arcball_sensitivity() -> float:
	return _arcball_sensitivity


func get_rotation_snap_deg() -> float:
	return _rotation_snap_deg


## Links the second hand to the current drag and starts bimanual tracking.
func _attach_second_hand(second_hand: int, use_pinch: bool, hit: Dictionary) -> void:
	_second_hand = second_hand
	_second_use_pinch = use_pinch
	_direct_grab_mode = false
	var hit_pos: Vector3 = hit.get("position", global_position) as Vector3
	var sec_depth: float = _xr_manager.get_aim_origin(second_hand).distance_to(hit_pos)
	_depth[second_hand] = maxf(sec_depth, 0.2)
	_offset[second_hand] = Vector3.ZERO
	_begin_bimanual()


func _current_pinch_point(hand: int, direct: bool, depth: float) -> Vector3:
	if direct and _xr_manager != null and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	if _xr_manager == null:
		return global_position
	var origin: Vector3 = _xr_manager.get_aim_origin(hand)
	var dir: Vector3 = _xr_manager.get_aim_direction(hand)
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * depth
	return origin


func _try_start_grab(hand: int) -> bool:
	if _xr_manager == null:
		return false

	# Pinch-drag is only allowed through the GrabBarCollider, with a 4.5 cm
	# deadzone so a tap on the bar never yanks the volume.
	if _pending_pinch_hand >= 0:
		if hand != _pending_pinch_hand:
			return false
		if not _xr_manager.is_trigger_pressed(hand):
			_pending_pinch_hand = -1
			return false
		var cur_pt: Vector3 = _current_pinch_point(hand, _pending_pinch_direct, _pending_pinch_depth)
		var drag_thresh: float = DIRECT_PINCH_DRAG_THRESHOLD if _pending_pinch_direct else PINCH_DRAG_THRESHOLD
		if not _pending_pinch_direct and _xr_manager.has_method("get_pinch_drag_threshold_m"):
			drag_thresh = maxf(PINCH_DRAG_THRESHOLD, float(_xr_manager.call("get_pinch_drag_threshold_m")))
		if cur_pt.distance_to(_pending_pinch_start) >= drag_thresh and _xr_manager.can_claim_pinch(hand, self):
			if _xr_manager.claim_pinch(hand, self):
				var p_hit := {"position": _pending_pinch_hit, "direct": _pending_pinch_direct}
				_pending_pinch_hand = -1
				_start_drag(hand, p_hit, _pending_pinch_direct, true)
				return true
		return false

	# Bare-hand pinch starts a drag via GrabBarCollider OR directly inside the
	# 3D volume body (near-field reach), avoiding ornament clicks.
	if _xr_manager.is_using_bare_hand(hand) and _xr_manager.can_claim_pinch_press(hand, self):
		var pinch_hit := _hit_on_grab_bar(hand)
		if pinch_hit.is_empty() and not _is_ornament_hovered(hand):
			var area_hit := _hit_on_grab_area(hand)
			if bool(area_hit.get("direct", false)):
				pinch_hit = area_hit
		if not pinch_hit.is_empty():
			var p_direct: bool = bool(pinch_hit.get("direct", false))
			var p_pos: Vector3 = pinch_hit.get("position", global_position) as Vector3
			_pending_pinch_hand = hand
			_pending_pinch_direct = p_direct
			_pending_pinch_hit = p_pos
			_pending_pinch_depth = 0.0 if p_direct else maxf(_xr_manager.get_aim_origin(hand).distance_to(p_pos), 0.15)
			_pending_pinch_start = _current_pinch_point(hand, p_direct, _pending_pinch_depth)
			return false

	# Explicit grip: bottom bar first, then the volume body unless the hand is
	# interacting with the ornament UI bar above it.
	if _xr_manager.can_claim_grip_press(hand, self):
		var hit := _hit_on_grab_bar(hand)
		if hit.is_empty() and not _is_ornament_hovered(hand):
			hit = _hit_on_grab_area(hand)
		if not hit.is_empty() and _xr_manager.claim_grip(hand, self):
			_pending_pinch_hand = -1
			_start_drag(hand, hit, bool(hit.get("direct", false)), false)
			return true
	return false


func _is_hand_holding(hand: int, use_pinch: bool) -> bool:
	if _xr_manager == null or hand < 0 or hand > 1:
		return false
	return _xr_manager.is_trigger_pressed(hand) if use_pinch else _xr_manager.is_grip_pressed(hand)


func _release_hand_claim(hand: int, use_pinch: bool) -> void:
	if _xr_manager == null or hand < 0:
		return
	if use_pinch:
		_xr_manager.release_pinch(hand, self)
	else:
		_xr_manager.release_grip(hand, self)


func _start_drag(hand: int, hit: Dictionary = {}, direct: bool = false, use_pinch: bool = false) -> void:
	if hit.is_empty():
		hit = _hit_on_grab_area(hand)
	if hit.is_empty():
		return
	var hit_position: Vector3 = hit["position"]
	_dragging = true
	_dragging_hand = hand
	_second_hand = -1
	_second_use_pinch = false
	_direct_grab_mode = direct
	_use_pinch = use_pinch
	_depth[hand] = 0.0 if direct else maxf(_xr_manager.get_aim_origin(hand).distance_to(hit_position), 0.15)
	_offset[hand] = global_position - hit_position
	_single_drag_unlocked = direct or use_pinch
	_single_drag_start_point = hit_position
	if not direct and not use_pinch:
		var init_pt := _point_on_drag_plane(hand)
		if not init_pt.is_empty():
			_single_drag_start_point = init_pt.get("position", hit_position) as Vector3
	_initialize_pd_from_current()
	_arcball_has_prev = false
	_drag_start_hand_dist = _hand_distance_from_camera(hand)
	_reel_start_depth = float(_depth.get(hand, 0.0))
	if _reel_start_depth <= 0.0:
		_reel_start_depth = maxf(_drag_start_hand_dist, 0.3)
	_direct_grab_start_vol_yaw = rotation.y
	if direct and _xr_manager != null and _xr_manager.has_method("get_hand_palm_transform"):
		var start_palm: Dictionary = _xr_manager.call("get_hand_palm_transform", hand)
		if bool(start_palm.get("active", false)):
			var s_xf: Transform3D = start_palm.get("transform", Transform3D.IDENTITY) as Transform3D
			_direct_grab_start_hand_yaw = atan2(s_xf.basis.z.x, s_xf.basis.z.z)
	_hide_tabletop_preview()
	_cancel_poke_contact()
	_momentum_angular = Vector3.ZERO
	_poke_has_prev = [false, false]
	volume_focused.emit(self)
	_update_bounds_visibility()
	if _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", hand, 110.0, 0.28, 0.045)
	SpatialAudioScript.play_grab(get_tree(), global_position)


func _transition_to_single(surviving_hand: int) -> void:
	if _second_hand >= 0:
		if surviving_hand == _second_hand:
			_release_hand_claim(_dragging_hand, _use_pinch)
			_use_pinch = _second_use_pinch
		else:
			_release_hand_claim(_second_hand, _second_use_pinch)
	_dragging_hand = surviving_hand
	_second_hand = -1
	_second_use_pinch = false
	_direct_grab_mode = false
	var point := _point_on_drag_plane(surviving_hand)
	if not point.is_empty():
		var point_position: Vector3 = point["position"]
		_offset[surviving_hand] = global_position - point_position
	_initialize_pd_from_current()
	_arcball_has_prev = false
	_drag_start_hand_dist = _hand_distance_from_camera(surviving_hand)
	_reel_start_depth = float(_depth.get(surviving_hand, 0.0))
	if _reel_start_depth <= 0.0:
		_reel_start_depth = maxf(_drag_start_hand_dist, 0.3)


func _end_drag() -> void:
	var ended_hand := _dragging_hand
	if _dragging_hand >= 0:
		_release_hand_claim(_dragging_hand, _use_pinch)
	if _second_hand >= 0:
		_release_hand_claim(_second_hand, _second_use_pinch)
	_dragging = false
	_dragging_hand = -1
	_second_hand = -1
	_direct_grab_mode = false
	_use_pinch = false
	_second_use_pinch = false
	_pending_pinch_hand = -1
	_single_drag_unlocked = false
	_depth.clear()
	_offset.clear()
	_pd_active = false
	_pd_velocity = Vector3.ZERO
	_arcball_has_prev = false
	_drag_start_hand_dist = 0.0
	_reel_start_depth = 0.0
	_hide_tabletop_preview()
	_cancel_poke_contact()
	_poke_has_prev = [false, false]
	if _rotation_snap_deg > 0.0:
		var snap_step: float = deg_to_rad(_rotation_snap_deg)
		rotation.y = wrapf(roundf(rotation.y / snap_step) * snap_step, -PI, PI)
		rotation.x = clampf(roundf(rotation.x / snap_step) * snap_step, deg_to_rad(-80.0), deg_to_rad(80.0))
	_update_bounds_visibility()
	if ended_hand >= 0 and _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", ended_hand, 110.0, 0.14, 0.028)
	SpatialAudioScript.play_release(get_tree(), global_position)
	if snap_to_tabletop:
		# Resting on a table: keep the platter level and remember the lock so
		# idle auto-facing leaves the volume alone.
		rotation.x = 0.0
		rotation.z = 0.0
		set_meta("surface_locked", snap_to_tabletop_surface())
	else:
		set_meta("surface_locked", false)
	set_meta("last_explicit_intent_ms", Time.get_ticks_msec())
	drag_ended.emit()


func _update_single(hand: int, delta: float = 0.016) -> void:
	if not _direct_grab_mode:
		_apply_indirect_reel(hand, delta)
	var point := Vector3.ZERO
	if _direct_grab_mode and _xr_manager != null and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			point = grab_info.get("position", Vector3.ZERO)
	var plane_hit := _point_on_drag_plane(hand) if point == Vector3.ZERO else {"position": point}
	if point == Vector3.ZERO:
		if plane_hit.is_empty():
			return
		point = plane_hit["position"]
	if not _single_drag_unlocked:
		if point.distance_to(_single_drag_start_point) < SINGLE_DRAG_DEADZONE_M:
			return
		_single_drag_unlocked = true
		_offset[hand] = global_position - point
	var offset: Vector3 = _offset.get(hand, Vector3.ZERO)
	var target_pos: Vector3 = point + offset
	_apply_pd_spring_motion(target_pos, delta)

	# 1:1 hand wrist yaw rotation while holding the volume directly.
	if _direct_grab_mode and _xr_manager != null and _xr_manager.has_method("get_hand_palm_transform"):
		var cur_palm: Dictionary = _xr_manager.call("get_hand_palm_transform", hand)
		if bool(cur_palm.get("active", false)):
			var c_xf: Transform3D = cur_palm.get("transform", Transform3D.IDENTITY) as Transform3D
			var hand_yaw: float = atan2(c_xf.basis.z.x, c_xf.basis.z.z)
			var yaw_delta: float = wrapf(hand_yaw - _direct_grab_start_hand_yaw, -PI, PI)
			if absf(yaw_delta) > deg_to_rad(1.5):
				rotation.y = lerp_angle(rotation.y, _direct_grab_start_vol_yaw + yaw_delta, clampf(delta * 18.0, 0.0, 1.0))
				FaceUserScript.mark_explicit_intent(self)

	# Virtual arcball rotation while in rotate grab mode.
	if _grab_mode == "rotate":
		if not _arcball_has_prev:
			_arcball_prev_pt = point
			_arcball_has_prev = true
		else:
			var arc_radius: float = maxf(0.18, maxf(volume_bounds.x, maxf(volume_bounds.y, volume_bounds.z)) * 0.5 * maxf(absf(scale.x), 0.1))
			var rot_delta: Vector2 = ManipulationMathScript.compute_arcball_yaw_pitch(
				global_position, arc_radius, _arcball_prev_pt, point, 15.0)
			rot_delta *= _arcball_sensitivity
			_arcball_prev_pt = point
			rotation.y = wrapf(rotation.y + rot_delta.x, -PI, PI)
			rotation.x = clampf(rotation.x + rot_delta.y, deg_to_rad(-85.0), deg_to_rad(85.0))

	# Right thumbstick X spins the volume (turntable style) while held.
	if _grab_mode == "rotate" or (hand == 1 and _xr_manager != null and _xr_manager.has_method("get_thumbstick")):
		var stick: Vector2 = _xr_manager.call("get_thumbstick", hand)
		if absf(stick.x) > 0.25:
			_turntable_angle += stick.x * delta * 2.4
			if _content_pivot != null:
				_content_pivot.rotation.y = _turntable_angle
		if _grab_mode == "rotate" and absf(stick.y) > 0.2:
			_depth[hand] = clampf(float(_depth.get(hand, 1.2)) + stick.y * delta * 1.2, 0.3, 4.0)
	_update_tabletop_preview()


## Keeps the indirect drag depth in sync with the hand's radial distance from
## the camera using PRISM / Scaled HOMER nonlinear reel scaling.
func _apply_indirect_reel(hand: int, delta: float) -> void:
	if _xr_manager == null:
		return
	var cam := _camera_3d()
	if cam == null:
		return
	var hand_point: Vector3 = _hand_radial_point(hand)
	var current_dist: float = cam.global_position.distance_to(hand_point)
	if _drag_start_hand_dist <= 0.0001:
		_drag_start_hand_dist = current_dist
		var old_start_depth: float = float(_depth.get(hand, _reel_start_depth))
		if old_start_depth > 0.0:
			_reel_start_depth = old_start_depth
		return
	var radial_delta: float = current_dist - _drag_start_hand_dist
	var target_depth: float = ManipulationMathScript.compute_nonlinear_reel_depth(
		_reel_start_depth, radial_delta, REEL_MIN_DEPTH, REEL_MAX_DEPTH, REEL_GAIN)
	var old_depth: float = float(_depth.get(hand, target_depth))
	var blend: float = clampf(delta * 16.0, 0.0, 1.0)
	_depth[hand] = lerpf(old_depth, target_depth, blend)


func _initialize_pd_from_current() -> void:
	_pd_pos = global_position
	_pd_velocity = Vector3.ZERO
	_pd_active = true


## Moves the volume toward the hand target through a critically damped
## PD-spring and resolves soft collisions against room geometry (layer 0x0001).
func _apply_pd_spring_motion(target_pos: Vector3, delta: float) -> void:
	if not _pd_active:
		_initialize_pd_from_current()
	var dt: float = delta if delta > 0.0 else 0.016
	var step: Dictionary = ManipulationMathScript.step_pd_spring_velocity(
		_pd_pos, _pd_velocity, target_pos, dt, PD_SPRING_OMEGA, PD_SPRING_MAX_ACCEL, PD_TETHER_MAX_M)
	var detached: bool = bool(step.get("detached", false))
	if detached:
		_pd_pos = target_pos
		_pd_velocity = Vector3.ZERO
	else:
		_pd_velocity = step.get("velocity", Vector3.ZERO) as Vector3
		_pd_pos = step.get("next_pos", _pd_pos) as Vector3
	_pd_pos = _resolve_room_penetration(_pd_pos)
	global_position = _pd_pos


## Pushes the volume out of physical tables/walls with short world raycasts and
## cancels any inward spring velocity so it rests cleanly on surfaces.
func _resolve_room_penetration(candidate: Vector3) -> Vector3:
	if get_world_3d() == null:
		return candidate
	var space := get_world_3d().direct_space_state
	var scale_abs := Vector3(absf(scale.x), absf(scale.y), absf(scale.z))
	var half: Vector3 = volume_bounds * 0.5 * scale_abs
	var margin: float = maxf(ROOM_COLLISION_MARGIN, 0.008)
	var dirs: Array[Vector3] = [
		Vector3.DOWN, Vector3.UP,
		Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),
	]
	var extents: Array[float] = [half.y, half.y, half.x, half.x, half.z, half.z]
	var pos: Vector3 = candidate
	for _pass in 2:
		var moved := false
		for i in dirs.size():
			var dir: Vector3 = dirs[i]
			var reach: float = extents[i] + margin
			var query := PhysicsRayQueryParameters3D.create(pos, pos + dir * reach, ROOM_COLLISION_MASK)
			query.collide_with_bodies = true
			query.collide_with_areas = false
			var hit: Dictionary = space.intersect_ray(query)
			if hit.is_empty():
				continue
			var hit_pos: Vector3 = hit["position"] as Vector3
			var normal: Vector3 = (hit["normal"] as Vector3).normalized()
			var dist: float = pos.distance_to(hit_pos)
			var penetration: float = reach - dist
			if penetration > 0.0005:
				pos += normal * penetration
				var inward: float = _pd_velocity.dot(normal)
				if inward < 0.0:
					_pd_velocity -= normal * inward
				moved = true
		if not moved:
			break
	return pos


func _camera_3d() -> Camera3D:
	if not is_inside_tree():
		return null
	var cam := FaceUserScript.camera_for(self)
	if cam != null:
		return cam
	return get_viewport().get_camera_3d()


func _hand_radial_point(hand: int) -> Vector3:
	if _xr_manager == null:
		return global_position
	if _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	return _xr_manager.get_aim_origin(hand)


func _hand_distance_from_camera(hand: int) -> float:
	var cam := _camera_3d()
	if cam == null or _xr_manager == null:
		return 0.0
	return cam.global_position.distance_to(_hand_radial_point(hand))


func _hide_tabletop_preview() -> void:
	if _tabletop_preview_mesh != null:
		_tabletop_preview_mesh.visible = false


## Shows a snap preview disc beneath the volume while hovering a horizontal
## table/floor surface (layer 0x0001) during a drag.
func _update_tabletop_preview() -> void:
	if not _dragging or not snap_to_tabletop or _tabletop_preview_mesh == null:
		_hide_tabletop_preview()
		return
	var half: Vector3 = volume_bounds * 0.5
	var base_y: float = -half.y + 0.02
	var origin: Vector3 = global_position + global_basis * Vector3(0.0, base_y, 0.0)
	var snap: Dictionary = evaluate_space_tabletop_snap(origin, 6.0, SNAP_CLEARANCE, TABLETOP_NORMAL_THRESHOLD)
	if not bool(snap.get("matched", false)):
		_hide_tabletop_preview()
		return
	var xform: Transform3D = snap.get("preview_transform", Transform3D.IDENTITY) as Transform3D
	if is_inside_tree():
		_tabletop_preview_mesh.global_transform = xform
	else:
		_tabletop_preview_mesh.transform = xform
	_tabletop_preview_mesh.visible = true


## Smoothly pulls the volume to a comfortable direct-reach pose in front of the
## hand, facing the head (Force Pull / Scaled HOMER ergonomic pose).
func force_pull_to_hand(hand_pos: Vector3, hand_fwd: Vector3) -> void:
	var cam := _camera_3d()
	var head_pos: Vector3 = Vector3.ZERO
	if cam != null:
		head_pos = cam.global_position
	else:
		var fallback_dir: Vector3 = hand_fwd
		if fallback_dir.length_squared() < 0.000001:
			fallback_dir = Vector3(0.0, 0.0, -1.0)
		head_pos = hand_pos - fallback_dir.normalized() * 0.45
	var target: Dictionary = ManipulationMathScript.compute_force_pull_target(head_pos, hand_pos, hand_fwd)
	var target_pos: Vector3 = target.get("position", hand_pos) as Vector3
	var target_yaw: float = float(target.get("yaw", rotation.y))
	if _force_pull_tween != null and _force_pull_tween.is_valid():
		_force_pull_tween.kill()
	_force_pull_tween = null
	_pd_pos = target_pos
	_pd_velocity = Vector3.ZERO
	if not is_inside_tree():
		global_position = target_pos
		rotation = Vector3(0.0, target_yaw, 0.0)
		return
	_force_pull_tween = create_tween()
	_force_pull_tween.set_parallel(true)
	_force_pull_tween.tween_property(self, "global_position", target_pos, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_force_pull_tween.tween_property(self, "rotation", Vector3(0.0, target_yaw, 0.0), 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	set_meta("last_explicit_intent_ms", Time.get_ticks_msec())


func _begin_bimanual() -> void:
	var a := _bimanual_point(_dragging_hand)
	var b := _bimanual_point(_second_hand)
	if a.is_empty() or b.is_empty():
		return
	var pa: Vector3 = a["position"]
	var pb: Vector3 = b["position"]
	_bimanual_start_distance = maxf(pa.distance_to(pb), GRIP_MIN_DISTANCE)
	_bimanual_start_angle = _yaw_between(pa, pb)
	_bimanual_start_scale = scale
	_bimanual_start_rotation = rotation.y
	_bimanual_mid_offset = global_position - (pa + pb) * 0.5
	_bimanual_scale_unlocked = false
	_bimanual_rot_unlocked = false
	_bimanual_rebaseline_needed = false
	_pd_active = false
	_arcball_has_prev = false
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", _dragging_hand, 120.0, 0.22, 0.04)
		_xr_manager.call("pulse_haptic", _second_hand, 120.0, 0.22, 0.04)


func _update_bimanual() -> void:
	var a := _bimanual_point(_dragging_hand)
	var b := _bimanual_point(_second_hand)
	if a.is_empty() or b.is_empty():
		return
	var pa: Vector3 = a["position"]
	var pb: Vector3 = b["position"]
	var span_m: float = pa.distance_to(pb)
	if span_m < 0.13:
		_bimanual_rebaseline_needed = true
		return
	if _bimanual_rebaseline_needed:
		if span_m < 0.15:
			return
		_begin_bimanual()
		return
	if _bimanual_scale_enabled:
		var distance := span_m
		var ratio := distance / maxf(_bimanual_start_distance, GRIP_MIN_DISTANCE)
		if not _bimanual_scale_unlocked:
			_bimanual_scale_unlocked = absf(distance - _bimanual_start_distance) >= BIMANUAL_SCALE_DEADZONE_M \
				or absf(ratio - 1.0) >= BIMANUAL_SCALE_DEADZONE_RATIO
		if _bimanual_scale_unlocked:
			var next_scale: Vector3 = _bimanual_start_scale * clampf(ratio, MIN_VOLUME_SCALE, MAX_VOLUME_SCALE)
			scale = Vector3(
				clampf(next_scale.x, MIN_VOLUME_SCALE, MAX_VOLUME_SCALE),
				clampf(next_scale.y, MIN_VOLUME_SCALE, MAX_VOLUME_SCALE),
				clampf(next_scale.z, MIN_VOLUME_SCALE, MAX_VOLUME_SCALE)
			)
	if _bimanual_rotate_enabled:
		var angle := _yaw_between(pa, pb)
		var angle_delta: float = wrapf(angle - _bimanual_start_angle, -PI, PI)
		if not _bimanual_rot_unlocked:
			_bimanual_rot_unlocked = absf(angle_delta) >= deg_to_rad(BIMANUAL_ROTATE_DEADZONE_DEG)
		if _bimanual_rot_unlocked:
			rotation.y = _bimanual_start_rotation + angle_delta
	global_position = ((pa + pb) * 0.5) + _bimanual_mid_offset
	_update_tabletop_preview()


func _yaw_between(a: Vector3, b: Vector3) -> float:
	return atan2(a.x - b.x, a.z - b.z)


# --- Grip geometry ---------------------------------------------------------

func _hit_on_grab_area(hand: int) -> Dictionary:
	if _grab_area == null or not is_instance_valid(_grab_area) or _xr_manager == null:
		return {}
	if _is_ornament_hovered(hand):
		return {}
	# Direct close-hand box check (within direct_grab_radius_m of bounds)
	if _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				var margin: float = 0.14
				if _xr_manager.has_method("get_direct_grab_radius_m"):
					margin = float(_xr_manager.call("get_direct_grab_radius_m"))
				var local_p: Vector3 = _grab_area.to_local(gp)
				var half_bounds: Vector3 = Vector3(maxf(volume_bounds.x, 0.12), maxf(volume_bounds.y, 0.12), maxf(volume_bounds.z, 0.12)) * 0.5
				if absf(local_p.x) <= half_bounds.x + margin and absf(local_p.y) <= half_bounds.y + margin and absf(local_p.z) <= margin + half_bounds.z:
					return {"position": gp, "direct": true}
	if _xr_manager.is_using_bare_hand(hand) and _xr_manager.get_interaction_mode(hand) == "direct":
		return {}
	return _raycast_area(_grab_area, hand)


func _hit_on_ornament(hand: int) -> Dictionary:
	return _raycast_area(_ornament_collider, hand)


func _raycast_area(area: Area3D, hand: int) -> Dictionary:
	if area == null or not is_instance_valid(area) or _xr_manager == null:
		return {}
	if not is_inside_tree() or get_world_3d() == null:
		return {}
	var origin := _xr_manager.get_aim_origin(hand)
	var direction := _xr_manager.get_aim_direction(hand)
	if direction == Vector3.ZERO:
		return {}
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 10.0, GRAB_COLLISION_LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	if hit["collider"] != area:
		return {}
	return {"position": hit["position"], "direct": false}


func _grab_depth_for_hand(hand: int) -> float:
	if _xr_manager == null:
		return 1.0
	return maxf(_xr_manager.get_aim_origin(hand).distance_to(global_position), 0.2)


func _point_on_drag_plane(hand: int) -> Dictionary:
	if _xr_manager == null:
		return {}
	var origin := _xr_manager.get_aim_origin(hand)
	var direction := _xr_manager.get_aim_direction(hand)
	if direction.length_squared() < 0.0001:
		return {}
	var depth: float = float(_depth.get(hand, 0.0))
	if depth <= 0.0:
		var bar_hit := _hit_on_grab_bar(hand)
		if not bar_hit.is_empty():
			return bar_hit
		return _hit_on_grab_area(hand)
	return {"position": origin + direction.normalized() * depth}


func _bimanual_point(hand: int) -> Dictionary:
	var d: float = float(_depth.get(hand, 0.0))
	if d <= 0.0 and _xr_manager != null and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO)
			if gp != Vector3.ZERO:
				return {"position": gp}
	return _point_on_drag_plane(hand)


# --- Tabletop snapping -----------------------------------------------------

## Casts a ray straight down from the bottom of the volume and rests the
## platter just above the surface it finds. Returns true when a snap happened.
func snap_to_tabletop_surface() -> bool:
	var half := volume_bounds * 0.5
	var base_local_y: float = -half.y + 0.02
	var origin := global_position + global_basis * Vector3(0.0, base_local_y, 0.0)
	var snap: Dictionary = evaluate_space_tabletop_snap(origin, 6.0, SNAP_CLEARANCE, TABLETOP_NORMAL_THRESHOLD)
	if not bool(snap.get("matched", false)):
		return false
	var target_base: Vector3 = snap.get("target_base", origin) as Vector3
	global_position += (target_base - origin)
	var space_ctrl := get_space_controller()
	if space_ctrl != null and space_ctrl.has_method("notify_surface_snapped"):
		space_ctrl.call("notify_surface_snapped", name, "table", global_position)
	return true


# --- Grab mode -------------------------------------------------------------

func set_grab_mode(mode: String) -> void:
	_grab_mode = mode


func get_grab_mode() -> String:
	return _grab_mode

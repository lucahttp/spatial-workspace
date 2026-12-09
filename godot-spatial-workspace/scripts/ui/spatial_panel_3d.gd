extends Node3D
## A spatial panel: a QuadMesh textured with a SubViewport, plus the
## visionOS-style floating bottom bar.
##
## Interaction model (same contract as the WebXR port):
##
##   GRIP    -> grab the panel and move it in 3D
##   TRIGGER -> activate the 2D Controls inside the SubViewport
##
## Bimanual manipulation: when a second controller grips the same panel, the
## distance between both grips drives the scale and the angle between them
## drives the yaw, exactly like the two-handed handle in the web version.
##
## The drag uses a stable drag plane: the depth of the grip along the ray is
## recorded on grab, so moving the panel never makes the grip "fall off".
##
## The panel also wears the visionOS look and feel:
##
##   * its buttons use VisionOSTheme
##   * hovering or focusing one of them lifts the panel a few millimetres
##   * showing and hiding fades the content in and out
##   * the window traffic lights live in the panel's own SubViewport

signal close_requested()
signal drag_ended()
signal panel_focused(panel: Node3D)

const GRIP_MIN_DISTANCE := 0.05
const DIRECT_GRAB_MARGIN := 0.14
const BAR_PINCH_RADIUS := 0.09
const CORNER_HIT_RADIUS := 0.055

# Preloaded (not referenced by global class name) so the script also parses in
# a headless run without the editor's class cache.
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const VisionOSWindowControlsScript := preload("res://scripts/ui/window_controls.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")

## Accent shared by the buttons and the window traffic lights.
const ACCENT_COLOR := Color("#0ea5e9")
## Height (meters) the panel rises while a control is hovered or focused.
const HOVER_ELEVATION := 0.008
## Scale applied by the resize traffic light.
const RESIZE_SCALE := 1.12

const WINDOW_CONTROLS_MARGIN := 12.0
## Traffic light size in SubViewport pixels. The panel viewport maps 940 px to
## 0.94 m, so 56 px is a ~5.6 cm target: safe to hit with a controller.
const WINDOW_CONTROLS_BUTTON := 56.0
const WINDOW_CONTROLS_HEIGHT := 56.0
const WINDOW_CONTROLS_WIDTH := 184.0

# Internal meta keys used by VisionOSMotion to remember the resting height.
const _ELEVATION_BASE_META := "_visionos_motion_base_y"
const _ELEVATION_TWEEN_META := "_visionos_motion_tween_elevate"

@export var panel_size := Vector2(0.94, 0.58)
@export var surface_path: NodePath
@export var collider_path: NodePath
@export var bottom_bar_path: NodePath
@export var affordance_path: NodePath
@export var viewport_path: NodePath = ^"PanelViewport"
## 2D scene rendered inside the panel. Empty keeps the built-in demo content.
@export var content_scene: PackedScene
## When set, the content shows only that view (used by detached panels).
@export var content_solo_view := ""
@export var snap_to_room_surfaces := true
@export var auto_face_user := true

var _surface: MeshInstance3D
var _collider: Area3D
var _bottom_bar: Node3D
var _xr_manager: XRManagerScript
var _affordance: Node3D

# visionOS integration
var _panel_root: Control
var _content_root: Control
var _bar_root: Control
var _window_controls: VisionOSWindowControlsScript
var _hovered_buttons: Array[Button] = []
var _focused_buttons: Array[Button] = []
var _bound_buttons: Array[Button] = []
var _elevation_amount := 0.0
var _bottom_bar_visible := true
var _grab_bar_enabled := true
var _panel_visible := true
var _bimanual_scale_enabled: bool = true
var _bimanual_rotate_enabled: bool = true
var _thumbstick_depth_speed: float = 1.6
var _panel_drag_yaw_follow_speed: float = 6.0
var _panel_wall_snap_offset_m: float = 0.045
var _hover_elevation_m: float = HOVER_ELEVATION
var _focus_dim_alpha: float = 0.82
var _resize_base_scale := Vector3.ZERO
var _visionos_ui_ready := false

var _dragging := false
var _dragging_hand := -1
var _second_hand := -1
var _direct_grab_mode := false
var _pinch_bar_drag := false
var _second_use_pinch := false

# Always-visible VisionOS bottom Grab Bar + Close Orb
var _grab_bar_root: Node3D = null
var _grab_bar_mesh: MeshInstance3D = null
var _grab_bar_mat: StandardMaterial3D = null
var _grab_bar_area: Area3D = null
var _grab_bar_half_w := 0.16
var _grab_bar_hovered := false
var _close_orb_mesh: MeshInstance3D = null
var _close_orb_mat: StandardMaterial3D = null
var _close_orb_area: Area3D = null
var _close_orb_hovered := false
var _close_trigger_consumed: Array[bool] = [false, false]

# VisionOS glass surface, SDF shadow, focus dimming & corner resizers
var _glass_material: ShaderMaterial = null
var _shadow_mesh: MeshInstance3D = null
var _panel_hovered := false
var _corner_handles: Array[MeshInstance3D] = []
var _corner_areas: Array[Area3D] = []
var _resizing_corner := false
var _resize_hand := -1
var _resize_use_trigger := false
var _resize_start_dist := 0.25
var _resize_start_scale := Vector3.ONE
var _hover_mix_tween: Tween = null
var _focus_tween: Tween = null

static var _shadow_texture: ImageTexture = null

# Grab frame: for each gripping hand we keep the depth along the ray and the
# offset between the grip point and the panel origin.
var _depth := {}
var _offset := {}

# Bimanual reference frame
var _bimanual_start_distance := 0.0
var _bimanual_start_angle := 0.0
var _bimanual_start_scale := Vector3.ONE
var _bimanual_start_rotation := 0.0
var _bimanual_mid_offset := Vector3.ZERO


func _ready() -> void:
	_surface = get_node_or_null(surface_path) as MeshInstance3D
	_collider = get_node_or_null(collider_path) as Area3D
	_bottom_bar = get_node_or_null(bottom_bar_path) as Node3D
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_affordance = get_node_or_null(affordance_path) as Node3D
	if _surface != null:
		_apply_surface_size()
		_bind_viewport_texture()
		_setup_drop_shadow()
		_setup_corner_resizers()
		_setup_grab_bar()
	if _affordance != null:
		_affordance.position.y = minf(_affordance.position.y, -panel_size.y * 0.5 - 0.092)
		_affordance.position.z = maxf(_affordance.position.z, 0.024)
	_build_content()
	if _bottom_bar != null:
		var close_btn := _bottom_bar.get_node_or_null("BarViewport/BarRoot/BarRow/CloseButton") as Button
		if close_btn != null:
			close_btn.pressed.connect(request_close)
	var bridge := get_node_or_null("Bridge")
	if bridge != null:
		if bridge.has_signal("hover_changed"):
			bridge.connect("hover_changed", _on_bridge_hover_changed)
		if bridge.has_signal("clicked"):
			bridge.connect("clicked", _on_bridge_clicked)
	_setup_visionos_ui()
	_sync_viewport_update_mode()
	_sync_colliders_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_viewport_update_mode()
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			if _dragging:
				_end_drag()
			if _resizing_corner:
				if _resize_use_trigger and _xr_manager != null and _resize_hand >= 0:
					_xr_manager.release_pinch(_resize_hand, self)
				elif _xr_manager != null and _resize_hand >= 0:
					_xr_manager.release_grip(_resize_hand, self)
				_resizing_corner = false
				_resize_hand = -1
				_resize_use_trigger = false


func _sync_viewport_update_mode() -> void:
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	var mode: SubViewport.UpdateMode = SubViewport.UPDATE_ALWAYS if vis else SubViewport.UPDATE_DISABLED
	var vp := get_node_or_null(viewport_path) as SubViewport
	if vp != null:
		vp.render_target_update_mode = mode
	if _bottom_bar != null:
		var bar_vp := _bottom_bar.get_node_or_null(^"BarViewport") as SubViewport
		if bar_vp != null:
			bar_vp.render_target_update_mode = mode


## Instantiates the 2D content inside the panel viewport when one is set.
func _build_content() -> void:
	if content_scene == null:
		return
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return
	var demo := viewport.get_node_or_null("Demo")
	if demo != null:
		demo.visible = false
	var content := content_scene.instantiate()
	host.add_child(content)
	if content_solo_view != "" and content.has_method("set_solo_view"):
		content.set_solo_view(content_solo_view)


## The ViewportTexture of a hand written .tscn cannot resolve its viewport
## at runtime, so the live texture is bound here.
func _bind_viewport_texture() -> void:
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return
	viewport.msaa_2d = Viewport.MSAA_2X
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var mat := ShaderMaterial.new()
	mat.shader = VisionOSGlassShader
	mat.set_shader_parameter("content_tex", viewport.get_texture())
	mat.set_shader_parameter("aspect_ratio", panel_size.x / maxf(panel_size.y, 0.01))
	mat.set_shader_parameter("hover_mix", 0.0)
	mat.set_shader_parameter("focus_dim", 1.0)
	mat.set_shader_parameter("panel_alpha", 1.0)
	_surface.material_override = mat
	_glass_material = mat


func _process(delta: float) -> void:
	if _xr_manager == null:
		return
	if not is_visible_in_tree():
		if _dragging:
			_end_drag()
		return

	_update_grab_bar_and_close()

	if _resizing_corner:
		_update_corner_resize(delta)
		return

	if not _dragging:
		for hand: int in [0, 1]:
			if _try_start_corner_resize(hand):
				return
			var can_pinch_grab := _xr_manager.can_claim_pinch(hand, self)
			var can_grip_grab := _xr_manager.can_claim_grip(hand, self)
			if can_pinch_grab or can_grip_grab:
				var bar_hit := _hit_on_grab_bar(hand)
				if not bar_hit.is_empty():
					if can_pinch_grab and _xr_manager.claim_pinch(hand, self):
						_start_drag(hand, bar_hit, bool(bar_hit.get("direct", false)), true)
						return
					elif can_grip_grab and _xr_manager.claim_grip(hand, self):
						_start_drag(hand, bar_hit, bool(bar_hit.get("direct", false)), false)
						return
			if can_grip_grab:
				var near_hit := _near_hand_grab_hit(hand)
				if not near_hit.is_empty() and _xr_manager.claim_grip(hand, self):
					_start_drag(hand, near_hit, true, false)
					return
				var ray_hit := _hit_on_panel(hand)
				if not ray_hit.is_empty() and _xr_manager.claim_grip(hand, self):
					_start_drag(hand, ray_hit, false, false)
					return
		return

	if _second_hand >= 0:
		var primary_active := _is_hand_holding(_dragging_hand, _pinch_bar_drag)
		var secondary_active := _is_hand_holding(_second_hand, _second_use_pinch)

		if not primary_active and not secondary_active:
			_end_drag()
			return
		elif not primary_active and secondary_active:
			_transition_to_single(_second_hand)
			_update_single(_dragging_hand, delta)
			return
		elif primary_active and not secondary_active:
			_transition_to_single(_dragging_hand)
			_update_single(_dragging_hand, delta)
			return
		else:
			_update_bimanual()
			return

	# Single-hand dragging
	if not _is_hand_holding(_dragging_hand, _pinch_bar_drag):
		var other_hand: int = 1 - _dragging_hand
		if _xr_manager.can_claim_grip(other_hand, self):
			var hit := _hit_on_panel(other_hand)
			if hit.is_empty():
				hit = _hit_on_grab_bar(other_hand)
			if not hit.is_empty() and _xr_manager.claim_grip(other_hand, self):
				_release_hand_claim(_dragging_hand, _pinch_bar_drag)
				_start_drag(other_hand, hit, bool(hit.get("direct", false)), false)
				return
		_end_drag()
		return

	# Check if other hand joins for bimanual manipulation (grip OR bare-hand pinch)
	var candidate_second: int = 1 - _dragging_hand
	if _xr_manager.can_claim_grip(candidate_second, self) and _xr_manager.claim_grip(candidate_second, self):
		_second_hand = candidate_second
		_second_use_pinch = false
		_direct_grab_mode = false
		_depth[candidate_second] = float(_depth.get(_dragging_hand, _xr_manager.get_aim_origin(candidate_second).distance_to(global_position)))
		if float(_depth[candidate_second]) <= 0.0:
			_depth[candidate_second] = _xr_manager.get_aim_origin(candidate_second).distance_to(global_position)
		_offset[candidate_second] = Vector3.ZERO
		_begin_bimanual()
		return
	elif _xr_manager.is_using_bare_hand(candidate_second) and _xr_manager.can_claim_pinch(candidate_second, self) and _xr_manager.claim_pinch(candidate_second, self):
		_second_hand = candidate_second
		_second_use_pinch = true
		_direct_grab_mode = false
		_depth[candidate_second] = float(_depth.get(_dragging_hand, _xr_manager.get_aim_origin(candidate_second).distance_to(global_position)))
		if float(_depth[candidate_second]) <= 0.0:
			_depth[candidate_second] = _xr_manager.get_aim_origin(candidate_second).distance_to(global_position)
		_offset[candidate_second] = Vector3.ZERO
		_begin_bimanual()
		return

	_update_single(_dragging_hand, delta)


# --- Dragging --------------------------------------------------------------

func _is_hand_holding(hand: int, use_pinch: bool) -> bool:
	if _xr_manager == null or hand < 0 or hand > 1:
		return false
	return _xr_manager.is_trigger_pressed(hand) if use_pinch else _xr_manager.is_grip_pressed(hand)


func _release_hand_claim(hand: int, use_pinch: bool) -> void:
	if _xr_manager == null or hand < 0 or hand > 1:
		return
	if use_pinch:
		_xr_manager.release_pinch(hand, self)
	else:
		_xr_manager.release_grip(hand, self)


func _start_drag(hand: int, hit: Dictionary = {}, direct: bool = false, pinch_bar: bool = false) -> void:
	if hit.is_empty():
		hit = _hit_on_panel(hand)
	if hit.is_empty():
		return
	# The grip/pinch owns the panel height while it is dragged.
	_cancel_elevation()
	var hit_position: Vector3 = hit["position"]
	_dragging = true
	_dragging_hand = hand
	_second_hand = -1
	_second_use_pinch = false
	_direct_grab_mode = direct
	_pinch_bar_drag = pinch_bar
	_depth[hand] = 0.0 if direct else maxf(_xr_manager.get_aim_origin(hand).distance_to(hit_position), 0.15)
	_offset[hand] = global_position - hit_position
	_set_affordance_dragging(true)
	_update_corner_visibility()
	panel_focused.emit(self)
	if _shadow_mesh != null:
		_shadow_mesh.position.z = -0.024
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", hand, 110.0, 0.28, 0.045)
	SpatialAudioScript.play_grab(get_tree(), global_position)


func _transition_to_single(surviving_hand: int) -> void:
	if _second_hand >= 0:
		if surviving_hand == _second_hand:
			_release_hand_claim(_dragging_hand, _pinch_bar_drag)
			_pinch_bar_drag = _second_use_pinch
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


func _end_drag() -> void:
	var ended_hand := _dragging_hand
	if _dragging_hand >= 0:
		_release_hand_claim(_dragging_hand, _pinch_bar_drag)
	if _second_hand >= 0:
		_release_hand_claim(_second_hand, _second_use_pinch)
	_dragging = false
	_dragging_hand = -1
	_second_hand = -1
	_direct_grab_mode = false
	_pinch_bar_drag = false
	_second_use_pinch = false
	_depth.clear()
	_offset.clear()
	_set_affordance_dragging(false)
	_update_corner_visibility()
	if _shadow_mesh != null:
		_shadow_mesh.position.z = -0.014
	if ended_hand >= 0 and _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", ended_hand, 110.0, 0.14, 0.028)
	SpatialAudioScript.play_release(get_tree(), global_position)
	# The pointer may still rest on a control: lift the panel again.
	_update_elevation()
	drag_ended.emit()


## Smoothly rotates the panel so its normal faces directly toward the user's headset.
func face_user() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to_cam := cam.global_position - global_position
	to_cam.y = 0.0
	if to_cam.length_squared() > 0.001:
		var target_yaw := atan2(to_cam.x, to_cam.z)
		var target_basis := Basis(Vector3.UP, target_yaw)
		var tween := create_tween()
		tween.tween_property(self, "basis", target_basis, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		SpatialAudioScript.play_chime(get_tree(), global_position)


## Tells the affordance pill whether the panel is being held.
func _set_affordance_dragging(value: bool) -> void:
	if _affordance != null and _affordance.has_method("set_dragging"):
		_affordance.set_dragging(value)


## Moves the panel so the grip keeps its relative position on the panel,
## while smoothly orienting around yaw so it faces the user.
func _update_single(hand: int, delta: float = 0.016) -> void:
	if not _direct_grab_mode and _xr_manager != null and _xr_manager.has_method("get_thumbstick"):
		var stick: Vector2 = _xr_manager.call("get_thumbstick", hand)
		if absf(stick.y) > 0.2:
			_depth[hand] = clampf(float(_depth.get(hand, 1.2)) + stick.y * delta * _thumbstick_depth_speed, 0.42, 3.6)

	var point := Vector3.ZERO
	if _direct_grab_mode and _xr_manager != null and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			point = grab_info.get("position", Vector3.ZERO) as Vector3
	if point == Vector3.ZERO:
		var plane_hit := _point_on_drag_plane(hand)
		if plane_hit.is_empty():
			return
		point = plane_hit["position"] as Vector3
	var offset: Vector3 = _offset.get(hand, Vector3.ZERO)
	var target_pos: Vector3 = point + offset
	var snapped_to_wall := false

	if snap_to_room_surfaces and _xr_manager != null:
		var origin := _xr_manager.get_aim_origin(hand)
		var dir := _xr_manager.get_aim_direction(hand)
		if dir.length_squared() > 0.0001 and get_world_3d() != null:
			var room_q := PhysicsRayQueryParameters3D.create(origin, target_pos + dir.normalized() * 0.06, 0x0001)
			room_q.collide_with_bodies = true
			room_q.collide_with_areas = false
			var room_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(room_q)
			if not room_hit.is_empty():
				var hit_pos: Vector3 = room_hit["position"]
				var hit_normal: Vector3 = (room_hit["normal"] as Vector3).normalized()
				if origin.distance_to(hit_pos) <= origin.distance_to(target_pos) + 0.04:
					target_pos = hit_pos + hit_normal * _panel_wall_snap_offset_m
					if absf(hit_normal.y) < 0.35 and (hit_normal.x * hit_normal.x + hit_normal.z * hit_normal.z) > 0.01:
						var wall_yaw := atan2(hit_normal.x, hit_normal.z)
						rotation.y = lerp_angle(rotation.y, wall_yaw, delta * 8.0)
						snapped_to_wall = true

	global_position = target_pos

	if not snapped_to_wall and auto_face_user:
		# Natural arc: panel smoothly turns towards user as you move it around your space
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var to_cam := cam.global_position - global_position
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.04:
				var target_yaw := atan2(to_cam.x, to_cam.z)
				rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * _panel_drag_yaw_follow_speed, 0.0, 1.0))


# --- Bimanual manipulation -------------------------------------------------

func _bimanual_point(hand: int) -> Dictionary:
	var d: float = float(_depth.get(hand, 0.0))
	if d <= 0.0 and _xr_manager != null and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return {"position": gp}
	return _point_on_drag_plane(hand)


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
	if _bimanual_scale_enabled:
		var distance := pa.distance_to(pb)
		var ratio := distance / maxf(_bimanual_start_distance, GRIP_MIN_DISTANCE)
		scale = _bimanual_start_scale * clampf(ratio, 0.45, 2.5)
	if _bimanual_rotate_enabled:
		var angle := _yaw_between(pa, pb)
		rotation.y = _bimanual_start_rotation + (angle - _bimanual_start_angle)
	# The panel follows the midpoint of both grips seamlessly without popping.
	global_position = ((pa + pb) * 0.5) + _bimanual_mid_offset


## Signed yaw angle of the vector between two grip points.
func _yaw_between(a: Vector3, b: Vector3) -> float:
	return atan2(a.x - b.x, a.z - b.z)


# --- Grip geometry ---------------------------------------------------------

## Raycast against this panel's collider. Returns an empty Dictionary on a miss.
func _hit_on_panel(hand: int) -> Dictionary:
	var origin := _xr_manager.get_aim_origin(hand)
	var direction := _xr_manager.get_aim_direction(hand)
	if direction == Vector3.ZERO:
		return {}
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 10.0, 0x0002)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	# intersect_ray returns the hit as a Dictionary (empty when nothing was hit).
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	if hit["collider"] != _collider:
		return {}
	return hit


## Distance from the controller origin to the panel along the ray.
func _ray_depth(hand: int) -> float:
	var hit := _hit_on_panel(hand)
	if hit.is_empty():
		return 0.0
	var position: Vector3 = hit["position"]
	return _xr_manager.get_aim_origin(hand).distance_to(position)


## Point where the ray crosses the drag plane at the recorded depth.
func _point_on_drag_plane(hand: int) -> Dictionary:
	var origin := _xr_manager.get_aim_origin(hand)
	var direction := _xr_manager.get_aim_direction(hand)
	if direction.length_squared() < 0.0001:
		return {}
	var depth: float = _depth.get(hand, 0.0)
	if depth <= 0.0:
		return _hit_on_panel(hand)
	return {"position": origin + direction.normalized() * depth}


# --- Bottom bar ------------------------------------------------------------

## Shows or hides the floating bottom bar (visionOS style).
func set_bottom_bar_visible(value: bool) -> void:
	if _bottom_bar == null:
		return
	_bottom_bar_visible = value
	if value:
		_bottom_bar.visible = true
		if _bar_root != null:
			_bar_root.visible = true
			VisionOSMotionScript.fade_in(_bar_root)
		return
	if _bar_root == null:
		_bottom_bar.visible = false
		return
	var tween := VisionOSMotionScript.fade_out(_bar_root)
	if tween == null:
		_bottom_bar.visible = false
		return
	tween.finished.connect(_on_bottom_bar_fade_out_finished)


func _on_bottom_bar_fade_out_finished() -> void:
	if _bottom_bar_visible:
		return
	if _bottom_bar != null:
		_bottom_bar.visible = false


## Emits close_requested; the workspace decides what to do with it.
func request_close() -> void:
	SpatialAudioScript.play_chime(get_tree(), global_position)
	close_requested.emit()


func _apply_surface_size() -> void:
	var mesh := _surface.mesh
	if mesh is QuadMesh:
		(mesh as QuadMesh).size = panel_size


## True while the panel is being dragged with grip or pinch.
func is_dragging() -> bool:
	return _dragging


## True while a corner handle is actively resizing the panel.
func is_resizing() -> bool:
	return _resizing_corner


# --- visionOS integration ---------------------------------------------------

## Wires the visionOS helpers into the panel: button theme, hover elevation,
## fades and the window traffic lights. Safe to call when the scene has no
## SubViewport: every step is optional.
func _setup_visionos_ui() -> void:
	if _visionos_ui_ready:
		return
	_visionos_ui_ready = true
	_panel_root = _find_viewport_root()
	_content_root = _find_content_root()
	_bar_root = _find_bar_root()
	_apply_visionos_theme()
	_bind_control_feedback()
	_mount_window_controls()


## Root Control of the panel SubViewport, when the scene exposes one.
func _find_viewport_root() -> Control:
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return null
	var named := viewport.get_node_or_null("PanelRoot") as Control
	if named != null:
		return named
	for child in viewport.get_children():
		if child is Control:
			return child as Control
	return null


## Host of the 2D content inside the panel SubViewport, when one is used.
func _find_content_root() -> Control:
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return null
	return viewport.get_node_or_null("Content") as Control


## Root Control of the bottom bar SubViewport, when the scene exposes one.
func _find_bar_root() -> Control:
	if _bottom_bar == null:
		return null
	var viewport := _bottom_bar.get_node_or_null("BarViewport") as SubViewport
	if viewport == null:
		return null
	var named := viewport.get_node_or_null("BarRoot") as Control
	if named != null:
		return named
	for child in viewport.get_children():
		if child is Control:
			return child as Control
	return null


## Gives every button of the panel and of the bottom bar the visionOS theme.
func _apply_visionos_theme() -> void:
	var theme := VisionOSThemeScript.make_button_theme(ACCENT_COLOR)
	if theme == null:
		return
	for button in _panel_buttons():
		button.theme = theme


## Every button of the panel and of the bottom bar.
func _panel_buttons() -> Array[Button]:
	var out: Array[Button] = []
	_collect_buttons(_panel_root, out)
	_collect_buttons(_bar_root, out)
	return out


## Every button rendered inside the panel: the panel chrome and the optional
## content scene.
func _viewport_buttons() -> Array[Button]:
	var out: Array[Button] = []
	_collect_buttons(_panel_root, out)
	_collect_buttons(_content_root, out)
	_collect_buttons(_bar_root, out)
	return out


## Collects the buttons under a node. The window controls are skipped: they
## carry their own traffic light styling.
func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node == null or node == _window_controls:
		return
	for child in node.get_children():
		if child is Button:
			out.append(child as Button)
		_collect_buttons(child, out)


## Hovering or focusing any panel control lifts the panel a little.
func _bind_control_feedback() -> void:
	for button in _viewport_buttons():
		_bind_button_feedback(button)


func _bind_button_feedback(button: Button) -> void:
	if button == null or _bound_buttons.has(button):
		return
	_bound_buttons.append(button)
	button.mouse_entered.connect(_on_control_hover_entered.bind(button))
	button.mouse_exited.connect(_on_control_hover_exited.bind(button))
	button.focus_entered.connect(_on_control_focus_entered.bind(button))
	button.focus_exited.connect(_on_control_focus_exited.bind(button))


func _on_control_hover_entered(button: Button) -> void:
	if button == null or _hovered_buttons.has(button):
		return
	_hovered_buttons.append(button)
	_update_elevation()


func _on_control_hover_exited(button: Button) -> void:
	_hovered_buttons.erase(button)
	_update_elevation()


func _on_control_focus_entered(button: Button) -> void:
	if button == null or _focused_buttons.has(button):
		return
	_focused_buttons.append(button)
	_update_elevation()


func _on_control_focus_exited(button: Button) -> void:
	_focused_buttons.erase(button)
	_update_elevation()


## Raises the panel while a control is hovered or focused, lowers it again
## when the interaction ends. VisionOSMotion keeps the animation calm when
## reduced motion is requested.
func _update_elevation() -> void:
	if _dragging:
		return
	var target := 0.0
	if not _hovered_buttons.is_empty() or not _focused_buttons.is_empty():
		target = _hover_elevation_m
	if is_equal_approx(target, _elevation_amount):
		return
	_set_elevation(target)


func _set_elevation(amount: float) -> void:
	_elevation_amount = amount
	if amount > 0.0:
		# Keep the resting height in sync with the panel after a drag.
		var base := position.y
		if has_meta(_ELEVATION_BASE_META):
			var stored: Variant = get_meta(_ELEVATION_BASE_META)
			if stored is float or stored is int:
				base = float(stored)
		set_meta(_ELEVATION_BASE_META, base)
	VisionOSMotionScript.elevate(self, amount)


## Drops the lift immediately: while the panel is dragged the grip owns its
## height and no animation may fight with it.
func _cancel_elevation() -> void:
	_elevation_amount = 0.0
	var tween := get_meta(_ELEVATION_TWEEN_META, null) as Tween
	if tween != null and tween.is_valid():
		tween.kill()
	if has_meta(_ELEVATION_BASE_META):
		var stored: Variant = get_meta(_ELEVATION_BASE_META)
		if stored is float or stored is int:
			position.y = float(stored)
	if has_meta(_ELEVATION_BASE_META):
		remove_meta(_ELEVATION_BASE_META)
	if has_meta(_ELEVATION_TWEEN_META):
		remove_meta(_ELEVATION_TWEEN_META)


## Mounts the visionOS traffic lights on top of the panel content and wires
## them to the panel actions.
func _mount_window_controls() -> void:
	if _panel_root == null:
		return
	if _window_controls != null and is_instance_valid(_window_controls):
		return
	var controls: VisionOSWindowControlsScript = VisionOSWindowControlsScript.new()
	if controls == null:
		return
	controls.name = "WindowControls"
	controls.set_accent(ACCENT_COLOR)
	controls.button_size = Vector2(WINDOW_CONTROLS_BUTTON, WINDOW_CONTROLS_BUTTON)
	controls.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel_root.add_child(controls)
	var width := controls.get_combined_minimum_size().x
	if width <= 0.0:
		width = WINDOW_CONTROLS_WIDTH
	controls.offset_left = -width - WINDOW_CONTROLS_MARGIN
	controls.offset_right = -WINDOW_CONTROLS_MARGIN
	controls.offset_top = WINDOW_CONTROLS_MARGIN
	controls.offset_bottom = WINDOW_CONTROLS_MARGIN + WINDOW_CONTROLS_HEIGHT
	controls.z_index = 100
	_window_controls = controls
	controls.close_pressed.connect(_on_window_close_pressed)
	controls.minimize_pressed.connect(_on_window_minimize_pressed)
	controls.resize_started.connect(_begin_resize)
	# The traffic lights lift the panel too when the pointer reaches them.
	_bind_button_feedback(controls.get_close_button())
	_bind_button_feedback(controls.get_minimize_button())
	_bind_button_feedback(controls.get_resize_button())


func _on_window_close_pressed() -> void:
	request_close()


## The panel has no separate window: minimizing folds its floating bar away.
## Pressing it again brings the bar back.
func _on_window_minimize_pressed() -> void:
	set_bottom_bar_visible(not _bottom_bar_visible)


## Simple resize: the traffic light grows (or restores) the panel.
func _begin_resize() -> void:
	if _resize_base_scale == Vector3.ZERO:
		_resize_base_scale = scale
	var grown := _resize_base_scale * RESIZE_SCALE
	var target := _resize_base_scale
	if not scale.is_equal_approx(grown):
		target = grown
	VisionOSMotionScript.spring_to(self, "scale", target, 0.28)


## Shows or hides the whole panel with a soft fade.
func set_panel_visible(value: bool) -> void:
	_panel_visible = value
	if value:
		_set_surface_shown(true)
		if _panel_root != null:
			_panel_root.visible = true
			VisionOSMotionScript.fade_in(_panel_root)
		return
	if _panel_root == null:
		_set_surface_shown(false)
		return
	var tween := VisionOSMotionScript.fade_out(_panel_root)
	if tween == null:
		_set_surface_shown(false)
		return
	tween.finished.connect(_on_panel_fade_out_finished)


func _on_panel_fade_out_finished() -> void:
	if _panel_visible:
		return
	_set_surface_shown(false)


## Shows or hides the quad, grab bar and colliders together.
func _set_surface_shown(value: bool) -> void:
	if _surface != null:
		_surface.visible = value
	if _shadow_mesh != null:
		_shadow_mesh.visible = value
	if _grab_bar_root != null:
		_grab_bar_root.visible = value and _grab_bar_enabled
	if _collider != null:
		_collider.visible = value
	if not value:
		for h in _corner_handles:
			h.visible = false
	_sync_colliders_enabled()


func _set_area_enabled(area: Area3D, active: bool) -> void:
	if area == null or not is_instance_valid(area):
		return
	area.collision_layer = 2 if active else 0
	area.monitorable = active


func _sync_colliders_enabled() -> void:
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	var active: bool = vis and _panel_visible
	_set_area_enabled(_collider, active)
	_set_area_enabled(_grab_bar_area, active and _grab_bar_enabled)
	_set_area_enabled(_close_orb_area, active and _grab_bar_enabled)
	var corners_active := active and (_panel_hovered or _resizing_corner) and not _dragging
	for area: Area3D in _corner_areas:
		_set_area_enabled(area, corners_active)


func set_grab_bar_visible(show: bool) -> void:
	_grab_bar_enabled = show
	if _grab_bar_root != null:
		_grab_bar_root.visible = show and _panel_visible
	_sync_colliders_enabled()


func apply_spatial_settings(settings: Dictionary) -> void:
	if settings.has("panel_wall_snap"):
		snap_to_room_surfaces = bool(settings.get("panel_wall_snap", true))
	if settings.has("panel_auto_face_user"):
		auto_face_user = bool(settings.get("panel_auto_face_user", true))
	if settings.has("grab_bar_visible"):
		set_grab_bar_visible(bool(settings.get("grab_bar_visible", true)))
	apply_interaction_rules(settings)


func apply_interaction_rules(rules: Dictionary) -> void:
	if rules.has("bimanual_scale_enabled"):
		_bimanual_scale_enabled = bool(rules.get("bimanual_scale_enabled", true))
	if rules.has("bimanual_rotate_enabled"):
		_bimanual_rotate_enabled = bool(rules.get("bimanual_rotate_enabled", true))
	if rules.has("thumbstick_depth_speed"):
		_thumbstick_depth_speed = clampf(float(rules.get("thumbstick_depth_speed", 1.6)), 0.4, 4.0)
	if rules.has("panel_drag_yaw_follow_speed"):
		_panel_drag_yaw_follow_speed = clampf(float(rules.get("panel_drag_yaw_follow_speed", 6.0)), 1.0, 14.0)
	if rules.has("panel_wall_snap_offset_cm"):
		_panel_wall_snap_offset_m = clampf(float(rules.get("panel_wall_snap_offset_cm", 4.5)) * 0.01, 0.015, 0.12)
	if rules.has("hover_elevation_mm"):
		_hover_elevation_m = clampf(float(rules.get("hover_elevation_mm", 8.0)) * 0.001, 0.0, 0.020)
	if rules.has("focus_dim_alpha"):
		_focus_dim_alpha = clampf(float(rules.get("focus_dim_alpha", 0.82)), 0.45, 1.0)


# --- VisionOS Glass Surface, SDF Shadow, Near-Field Grab & Corner Resize ---

func set_focus_dim(dimmed: bool) -> void:
	if _glass_material == null:
		return
	var target := _focus_dim_alpha if dimmed else 1.0
	if _focus_tween != null and _focus_tween.is_valid():
		_focus_tween.kill()
	if not is_inside_tree():
		_glass_material.set_shader_parameter("focus_dim", target)
		return
	var cur: float = float(_glass_material.get_shader_parameter("focus_dim"))
	_focus_tween = create_tween()
	_focus_tween.tween_method(
		func(v: float) -> void:
			if _glass_material != null:
				_glass_material.set_shader_parameter("focus_dim", v),
		cur,
		target,
		0.18
	)


func get_glass_material() -> ShaderMaterial:
	return _glass_material


func _on_bridge_hover_changed(hovering: bool) -> void:
	_panel_hovered = hovering
	_update_corner_visibility()
	if hovering:
		panel_focused.emit(self)
	if _glass_material == null:
		return
	var target := 1.0 if hovering else 0.0
	if _hover_mix_tween != null and _hover_mix_tween.is_valid():
		_hover_mix_tween.kill()
	if _shadow_mesh != null:
		_shadow_mesh.position.z = -0.022 if (hovering or _dragging) else -0.014
	if not is_inside_tree():
		_glass_material.set_shader_parameter("hover_mix", target)
		return
	var cur: float = float(_glass_material.get_shader_parameter("hover_mix"))
	_hover_mix_tween = create_tween()
	_hover_mix_tween.tween_method(
		func(v: float) -> void:
			if _glass_material != null:
				_glass_material.set_shader_parameter("hover_mix", v),
		cur,
		target,
		0.16
	)


func _on_bridge_clicked() -> void:
	panel_focused.emit(self)


func _setup_drop_shadow() -> void:
	if _surface == null or _shadow_mesh != null:
		return
	var shadow := MeshInstance3D.new()
	shadow.name = "DropShadow"
	var q := QuadMesh.new()
	q.size = panel_size + Vector2(0.08, 0.08)
	shadow.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = _get_shadow_texture()
	mat.albedo_color = Color(0.0, 0.02, 0.06, 0.42)
	shadow.material_override = mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.position = Vector3(0.0, -0.008, -0.014)
	add_child(shadow)
	_shadow_mesh = shadow


static func _get_shadow_texture() -> ImageTexture:
	if _shadow_texture != null:
		return _shadow_texture
	var sz := 64
	var img := Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	var half := Vector2(float(sz) * 0.5, float(sz) * 0.5)
	var inner := half * 0.68
	var rad := float(sz) * 0.14
	for y in sz:
		for x in sz:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - half
			var q := Vector2(maxf(absf(p.x) - (inner.x - rad), 0.0), maxf(absf(p.y) - (inner.y - rad), 0.0))
			var d := q.length() + minf(maxf(absf(p.x) - (inner.x - rad), absf(p.y) - (inner.y - rad)), 0.0) - rad
			var t := clampf(1.0 - (d / (float(sz) * 0.28)), 0.0, 1.0)
			var alpha := t * t * 0.85
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_shadow_texture = ImageTexture.create_from_image(img)
	return _shadow_texture


func _setup_corner_resizers() -> void:
	if not _corner_handles.is_empty():
		return
	var positions := [
		Vector3(-panel_size.x * 0.5, -panel_size.y * 0.5, 0.016),
		Vector3(panel_size.x * 0.5, -panel_size.y * 0.5, 0.016),
	]
	for idx in positions.size():
		var dot := MeshInstance3D.new()
		dot.name = "CornerResizer%d" % idx
		var sp := SphereMesh.new()
		sp.radius = 0.012
		sp.height = 0.024
		sp.radial_segments = 12
		sp.rings = 6
		dot.mesh = sp
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.75, 0.92, 1.0, 0.85)
		dot.material_override = mat
		dot.position = positions[idx]
		dot.visible = false
		add_child(dot)
		_corner_handles.append(dot)

		var area := Area3D.new()
		area.name = "CornerArea%d" % idx
		area.collision_layer = 2
		area.collision_mask = 0
		area.monitorable = true
		var sh := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(0.055, 0.055, 0.025)
		sh.shape = bx
		area.add_child(sh)
		dot.add_child(area)
		_corner_areas.append(area)


func _update_corner_visibility() -> void:
	var show_handles := (_panel_hovered or _resizing_corner) and not _dragging and _panel_visible
	for h in _corner_handles:
		h.visible = show_handles
	_sync_colliders_enabled()


func _setup_grab_bar() -> void:
	if _grab_bar_root != null:
		return
	var bar_w := clampf(panel_size.x * 0.34, 0.18, 0.34)
	_grab_bar_half_w = clampf(panel_size.x * 0.24, 0.14, 0.23)

	_grab_bar_root = Node3D.new()
	_grab_bar_root.name = "GrabBar"
	_grab_bar_root.position = Vector3(0.0, -panel_size.y * 0.5 - 0.044, 0.016)
	add_child(_grab_bar_root)

	_grab_bar_mesh = MeshInstance3D.new()
	_grab_bar_mesh.name = "GrabBarPill"
	var pill := CapsuleMesh.new()
	pill.radius = 0.0075
	pill.height = bar_w
	pill.radial_segments = 12
	pill.rings = 4
	_grab_bar_mesh.mesh = pill
	_grab_bar_mesh.rotation = Vector3(0.0, 0.0, PI * 0.5)
	_grab_bar_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_grab_bar_mat = StandardMaterial3D.new()
	_grab_bar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_grab_bar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grab_bar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_grab_bar_mat.albedo_color = Color(0.88, 0.94, 1.0, 0.68)
	_grab_bar_mesh.material_override = _grab_bar_mat
	_grab_bar_root.add_child(_grab_bar_mesh)

	_grab_bar_area = Area3D.new()
	_grab_bar_area.name = "GrabBarCollider"
	_grab_bar_area.collision_layer = 2
	_grab_bar_area.collision_mask = 0
	_grab_bar_area.monitorable = true
	var bar_shape := CollisionShape3D.new()
	var bar_box := BoxShape3D.new()
	bar_box.size = Vector3(clampf(panel_size.x * 0.48, 0.28, 0.46), 0.072, 0.048)
	bar_shape.shape = bar_box
	_grab_bar_area.add_child(bar_shape)
	_grab_bar_root.add_child(_grab_bar_area)

	_close_orb_mesh = MeshInstance3D.new()
	_close_orb_mesh.name = "CloseOrb"
	var orb_sp := SphereMesh.new()
	orb_sp.radius = 0.015
	orb_sp.height = 0.030
	orb_sp.radial_segments = 16
	orb_sp.rings = 8
	_close_orb_mesh.mesh = orb_sp
	_close_orb_mesh.position = Vector3(-bar_w * 0.5 - 0.042, 0.0, 0.0)
	_close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)
	_close_orb_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_close_orb_mat = StandardMaterial3D.new()
	_close_orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_close_orb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_close_orb_mat.albedo_color = Color(0.92, 0.32, 0.35, 0.72)
	_close_orb_mesh.material_override = _close_orb_mat
	_grab_bar_root.add_child(_close_orb_mesh)

	var x_lbl := Label3D.new()
	x_lbl.name = "CloseGlyph"
	x_lbl.text = "x"
	x_lbl.font_size = 32
	x_lbl.pixel_size = 0.00055
	x_lbl.position = Vector3(-bar_w * 0.5 - 0.042, 0.0, 0.008)
	x_lbl.modulate = Color(0.96, 0.98, 1.0, 0.94)
	x_lbl.outline_size = 0
	x_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grab_bar_root.add_child(x_lbl)

	_close_orb_area = Area3D.new()
	_close_orb_area.name = "CloseOrbCollider"
	_close_orb_area.collision_layer = 2
	_close_orb_area.collision_mask = 0
	_close_orb_area.monitorable = true
	var orb_shape := CollisionShape3D.new()
	var orb_box := BoxShape3D.new()
	orb_box.size = Vector3(0.055, 0.055, 0.04)
	orb_shape.shape = orb_box
	_close_orb_area.add_child(orb_shape)
	_close_orb_area.position = Vector3(-bar_w * 0.5 - 0.042, 0.0, 0.0)
	_grab_bar_root.add_child(_close_orb_area)


func _update_grab_bar_and_close() -> void:
	if _grab_bar_root == null or _xr_manager == null:
		return
	var hovered_bar := false
	var hovered_close := false
	for hand: int in [0, 1]:
		if not hovered_bar and not _hit_on_grab_bar(hand).is_empty():
			hovered_bar = true
		var on_close := _hit_on_close_orb(hand)
		if on_close:
			hovered_close = true
			if _xr_manager.is_trigger_pressed(hand):
				if not _close_trigger_consumed[hand]:
					_close_trigger_consumed[hand] = true
					request_close()
					return
			else:
				_close_trigger_consumed[hand] = false
		else:
			if not _xr_manager.is_trigger_pressed(hand):
				_close_trigger_consumed[hand] = false

	_grab_bar_hovered = hovered_bar
	_close_orb_hovered = hovered_close

	if _grab_bar_mat != null and _grab_bar_mesh != null:
		if _dragging and _pinch_bar_drag:
			_grab_bar_mat.albedo_color = Color(0.30, 1.0, 0.65, 1.0)
			_grab_bar_mesh.scale = Vector3(1.10, 1.15, 1.15)
		elif _dragging:
			_grab_bar_mat.albedo_color = Color(1.0, 0.78, 0.25, 1.0)
			_grab_bar_mesh.scale = Vector3(1.10, 1.15, 1.15)
		elif _grab_bar_hovered:
			_grab_bar_mat.albedo_color = Color(0.45, 0.96, 1.0, 0.98)
			_grab_bar_mesh.scale = Vector3(1.08, 1.12, 1.12)
		else:
			_grab_bar_mat.albedo_color = Color(0.88, 0.94, 1.0, 0.68)
			_grab_bar_mesh.scale = Vector3.ONE

	if _close_orb_mat != null and _close_orb_mesh != null:
		if _close_orb_hovered:
			_close_orb_mat.albedo_color = Color(1.0, 0.36, 0.38, 0.98)
			_close_orb_mesh.scale = Vector3(1.18, 1.18, 0.42)
		else:
			_close_orb_mat.albedo_color = Color(0.92, 0.32, 0.35, 0.72)
			_close_orb_mesh.scale = Vector3(1.0, 1.0, 0.35)


func _hit_on_grab_bar(hand: int) -> Dictionary:
	if _grab_bar_root != null:
		if _xr_manager.has_method("get_hand_index_tip_position"):
			var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
			if bool(tip_info.get("active", false)):
				var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
				var local_tip := _grab_bar_root.to_local(tip_pos)
				if absf(local_tip.x) <= _grab_bar_half_w and absf(local_tip.y) <= 0.048 and absf(local_tip.z) <= 0.065:
					return {"position": tip_pos, "direct": true}
		if _xr_manager.has_method("get_hand_grab_point"):
			var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
			if bool(grab_info.get("active", false)):
				var g_pos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
				var local_g := _grab_bar_root.to_local(g_pos)
				if absf(local_g.x) <= _grab_bar_half_w and absf(local_g.y) <= 0.055 and absf(local_g.z) <= 0.075:
					return {"position": g_pos, "direct": true}
		if _grab_bar_area != null and get_world_3d() != null:
			var origin := _xr_manager.get_aim_origin(hand)
			var dir := _xr_manager.get_aim_direction(hand)
			if dir.length_squared() > 0.0001:
				var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
				q.collide_with_areas = true
				q.collide_with_bodies = false
				var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
				if not hit.is_empty() and hit.get("collider") == _grab_bar_area:
					return {"position": hit["position"] as Vector3, "direct": false}
	return _is_pinch_on_bottom_bar(hand)


func _hit_on_close_orb(hand: int) -> bool:
	if _close_orb_mesh == null or _xr_manager == null:
		return false
	if _xr_manager.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			if tip_pos.distance_to(_close_orb_mesh.global_position) <= 0.038:
				return true
	if _close_orb_area != null and get_world_3d() != null:
		var origin := _xr_manager.get_aim_origin(hand)
		var dir := _xr_manager.get_aim_direction(hand)
		if dir.length_squared() > 0.0001:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and hit.get("collider") == _close_orb_area:
				return true
	return false


func _near_hand_grab_hit(hand: int) -> Dictionary:
	if _xr_manager == null or not _xr_manager.has_method("get_hand_grab_point"):
		return {}
	var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
	if not bool(grab_info.get("active", false)):
		return {}
	var margin: float = DIRECT_GRAB_MARGIN
	if _xr_manager.has_method("get_direct_grab_radius_m"):
		margin = float(_xr_manager.call("get_direct_grab_radius_m"))
	var world_pos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
	var local := to_local(world_pos)
	var half_x := (panel_size.x * 0.5) + margin
	var half_y := (panel_size.y * 0.5) + margin
	if absf(local.x) <= half_x and absf(local.y) <= half_y and absf(local.z) <= margin:
		return {"position": world_pos, "direct": true}
	return {}


func _is_pinch_on_bottom_bar(hand: int) -> Dictionary:
	if _affordance == null or not is_instance_valid(_affordance):
		return {}
	if _xr_manager.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			if tip_pos.distance_to(_affordance.global_position) <= BAR_PINCH_RADIUS:
				return {"position": tip_pos, "direct": true}
	var origin := _xr_manager.get_aim_origin(hand)
	var dir := _xr_manager.get_aim_direction(hand)
	if dir.length_squared() > 0.0001:
		var bar_pos := _affordance.global_position
		var dist := origin.distance_to(bar_pos)
		var closest := origin + dir.normalized() * dist
		if closest.distance_to(bar_pos) <= BAR_PINCH_RADIUS:
			return {"position": bar_pos, "direct": false}
	return {}


func _try_start_corner_resize(hand: int) -> bool:
	if _corner_handles.is_empty():
		return false
	var use_grip := _xr_manager.can_claim_grip(hand, self)
	var use_trigger := (not use_grip) and _xr_manager.has_method("is_using_bare_hand") and bool(_xr_manager.call("is_using_bare_hand", hand)) and _xr_manager.can_claim_pinch(hand, self)
	if not use_grip and not use_trigger:
		return false

	var matched := false
	if _xr_manager.has_method("get_hand_grab_point"):
		var pt_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand) if use_trigger else _xr_manager.call("get_hand_grab_point", hand)
		if bool(pt_info.get("active", false)):
			var wp: Vector3 = pt_info.get("position", Vector3.ZERO) as Vector3
			for h in _corner_handles:
				if h.visible and wp.distance_to(h.global_position) <= CORNER_HIT_RADIUS:
					matched = true
					break
	if not matched and get_world_3d() != null:
		var origin := _xr_manager.get_aim_origin(hand)
		var dir := _xr_manager.get_aim_direction(hand)
		if dir.length_squared() > 0.0001:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				var col: Object = hit.get("collider")
				for area in _corner_areas:
					if area == col:
						matched = true
						break
	if not matched:
		return false
	if use_grip and not _xr_manager.claim_grip(hand, self):
		return false
	if use_trigger and not _xr_manager.claim_pinch(hand, self):
		return false
	_resizing_corner = true
	_resize_hand = hand
	_resize_use_trigger = use_trigger
	var p_world := _resize_pointer_point(hand)
	_resize_start_dist = maxf(global_position.distance_to(p_world), 0.12)
	_resize_start_scale = scale
	_update_corner_visibility()
	panel_focused.emit(self)
	SpatialAudioScript.play_grab(get_tree(), global_position)
	return true


func _update_corner_resize(_delta: float) -> void:
	var still_held := _xr_manager.is_trigger_pressed(_resize_hand) if _resize_use_trigger else _xr_manager.is_grip_pressed(_resize_hand)
	if not still_held:
		if _resize_use_trigger and _resize_hand >= 0:
			_xr_manager.release_pinch(_resize_hand, self)
		elif _resize_hand >= 0:
			_xr_manager.release_grip(_resize_hand, self)
		_resizing_corner = false
		_resize_hand = -1
		_resize_use_trigger = false
		_update_corner_visibility()
		drag_ended.emit()
		return
	var p_world := _resize_pointer_point(_resize_hand)
	var cur_dist := maxf(global_position.distance_to(p_world), 0.12)
	var ratio := clampf(cur_dist / _resize_start_dist, 0.55, 2.0)
	scale = _resize_start_scale * ratio


func _resize_pointer_point(hand: int) -> Vector3:
	if _resize_use_trigger and _xr_manager.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			return tip_info.get("position", Vector3.ZERO) as Vector3
	if _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp.distance_to(global_position) < 0.7:
				return gp
	var origin := _xr_manager.get_aim_origin(hand)
	var dir := _xr_manager.get_aim_direction(hand)
	var depth := maxf(origin.distance_to(global_position), 0.4)
	return origin + dir.normalized() * depth if dir.length_squared() > 0.0001 else global_position

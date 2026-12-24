extends Node3D
## Turns 3D controller rays into 2D GUI events inside a SubViewport.
##
## A spatial panel is a QuadMesh textured with a SubViewport. Any Control/Theme
## authored in 2D therefore works in 3D for free — we only have to translate the
## controller ray into viewport pixels and feed the resulting mouse events to the
## SubViewport.
##
## The interaction split matches the WebXR port:
##
##   TRIGGER -> forwarded as a mouse click, so 2D Controls activate
##   GRIP    -> handled by spatial_panel_3d.gd, never forwarded as a click
##
## The mouse is also supported so the scene can be tested on the desktop.

signal hover_changed(hovering: bool)
signal clicked()

# Index-only poke with hysteresis: enter at 8 mm, leave at 20 mm, so tracking
# jitter around the glass never chatters the button.
const POKE_CONTACT_M := 0.008
const POKE_RELEASE_M := 0.020
const BUTTON_TRAVEL_M := 0.007
# Poke only counts within arm's reach of the headset (or of the panel).
const POKE_MAX_DISTANCE_M := 0.55
# Touch limiting kicks in this close to the glass.
const POKE_HOVER_M := 0.03

# Preloaded (not referenced by global class name) so the script also parses in
# a headless run without the editor's class cache.
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const MapGestureControllerScript := preload("res://scripts/ui/project/map_gesture_controller.gd")

@export var sub_viewport_path: NodePath
@export var surface_path: NodePath
@export var collider_path: NodePath

var _viewport: SubViewport
var _surface: MeshInstance3D
var _collider: Area3D
var _xr_manager: XRManagerScript
var _hovering := false
var _last_position := Vector2.ZERO
var _trigger_down := false
var _poke_down := false
var _poke_hand := -1
var _active_hand := -1
var _scroll_cooldown := 0.0
var _poke_contact_world := Vector3.ZERO
var _touch_limit_hand := -1
var _press_travel_active := false
var _press_base_surface_pos := Vector3.ZERO

# Map gestures (native ProjectMapLibreView inside the SubViewport, or a WebView
# map panel whose parent exposes eval_js()).
var _map_gesture_controller = null
var _map_gesture_active := false
var _map_gesture_hands: Array[int] = [-1, -1]
var _map_gesture_claimed: Array[bool] = [false, false]
var _map_native_target: Control = null
var _map_web_target: Node = null
var _map_target_lookup_cooldown := 0.0
var _map_tap_active := false
var _map_tap_moved := false
var _map_tap_started_ms := 0
var _map_tap_start_pos := Vector2.ZERO
var _last_map_tap_ms := 0
var _last_map_tap_pos := Vector2(-9999.0, -9999.0)
var _poke_armed_from_front: Array[bool] = [false, false]
var _poke_last_px := Vector2.ZERO
var _poke_has_last_px := false
## Last viewport pixel actually pushed as a motion event, used to coalesce
## duplicate InputEventMouseMotion when the pointer pixel did not move.
var _last_pushed_px: Vector2 = Vector2(-9999.0, -9999.0)
var _web_pan_velocity_px := Vector2.ZERO
var _web_pan_dragging := false
const WEB_PAN_INERTIA_DECAY := 7.5

## Cached availability of parent dragging/resizing methods, resolved once at
## ready instead of via has_method() every frame.
var _parent_can_drag: bool = false
var _parent_can_resize: bool = false

@onready var _camera: Camera3D = get_viewport().get_camera_3d()


func _ready() -> void:
	# Run before the owning panel so two-hand map gestures can claim both
	# pinches before SpatialPanel3D / SpatialWebPanel3D see the trigger edges.
	process_priority = -10
	_viewport = get_node_or_null(sub_viewport_path) as SubViewport
	_surface = get_node_or_null(surface_path) as MeshInstance3D
	_collider = get_node_or_null(collider_path) as Area3D
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_cache_parent_methods()
	if _viewport == null:
		push_warning("SpatialViewportBridge: no SubViewport assigned.")


func _cache_parent_methods() -> void:
	var parent := get_parent()
	_parent_can_drag = parent != null and parent.has_method("is_dragging")
	_parent_can_resize = parent != null and parent.has_method("is_resizing")


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		_cancel_map_hand_gesture()


func _process(delta: float) -> void:
	if _viewport == null or _surface == null:
		return
	if not is_visible_in_tree():
		_cancel_map_hand_gesture()
		_active_hand = -1
		_sync_trigger(-1)
		_clear_poke_state()
		_set_hovering(false)
		return
	var parent_node := get_parent()
	if parent_node != null:
		var p_dragging: bool = _parent_can_drag and bool(parent_node.call("is_dragging"))
		var p_resizing: bool = _parent_can_resize and bool(parent_node.call("is_resizing"))
		if p_dragging or p_resizing:
			_cancel_map_hand_gesture()
			_active_hand = -1
			_sync_trigger(-1)
			_clear_poke_state()
			_set_hovering(false)
			return
	if _scroll_cooldown > 0.0:
		_scroll_cooldown = maxf(0.0, _scroll_cooldown - delta)
	if _map_target_lookup_cooldown > 0.0:
		_map_target_lookup_cooldown = maxf(0.0, _map_target_lookup_cooldown - delta)

	_refresh_map_targets()
	var poke_allowed: bool = _xr_manager != null \
		and (not _xr_manager.has_method("is_near_field_enabled") or bool(_xr_manager.call("is_near_field_enabled"))) \
		and (not _xr_manager.has_method("is_direct_poke_priority") or bool(_xr_manager.call("is_direct_poke_priority")))
	var parent_flat: bool = parent_node != null and bool(parent_node.get_meta("horizontal_flat", false))
	if poke_allowed and _try_finger_poke_step(_is_map_target_available() or parent_flat):
		return
	if not poke_allowed:
		_clear_poke_state()
	if _try_map_hand_gesture(delta):
		return
	_try_ray_pointer_step()
	_step_web_map_inertia(delta)


func _step_web_map_inertia(delta: float) -> void:
	if _map_web_target == null or not is_instance_valid(_map_web_target):
		_web_pan_velocity_px = Vector2.ZERO
		_web_pan_dragging = false
		return
	if _map_gesture_active or _poke_down or _trigger_down:
		return
	if _web_pan_dragging:
		_web_pan_dragging = false
		if _web_pan_velocity_px.length() < 35.0:
			_web_pan_velocity_px = Vector2.ZERO
			return
	if _web_pan_velocity_px.length_squared() < 16.0:
		_web_pan_velocity_px = Vector2.ZERO
		return
	var dt: float = clampf(delta, 0.001, 0.05)
	_dispatch_map_gesture({"pan": _web_pan_velocity_px * dt})
	_web_pan_velocity_px *= exp(-WEB_PAN_INERTIA_DECAY * dt)


func _clear_poke_state() -> void:
	var was_down := _poke_down
	var hand := _poke_hand
	if was_down:
		_release_press_travel()
		_poke_down = false
		_poke_has_last_px = false
		_push_button(_last_position, false)
		_play_release_sound(_poke_sound_position())
	if hand >= 0:
		_release_touch_limit(hand)
		if _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
			_xr_manager.call("set_near_field_interaction", hand, false)
	_poke_hand = -1
	_poke_contact_world = Vector3.ZERO


func _try_finger_poke_step(_prefer_touch: bool = false) -> bool:
	var poke := _resolve_finger_poke()
	if poke.is_empty():
		_clear_poke_state()
		return false
	var poke_px: Vector2 = poke["pixels"]
	var poke_hand := int(poke["hand"])
	var contact_world: Vector3 = poke["world_position"]
	if _poke_hand >= 0 and _poke_hand != poke_hand:
		_release_touch_limit(_poke_hand)
		_release_press_travel()
		if _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
			_xr_manager.call("set_near_field_interaction", _poke_hand, false)
	_poke_hand = poke_hand
	_poke_contact_world = contact_world
	_active_hand = poke_hand
	if _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
		_xr_manager.call("set_near_field_interaction", poke_hand, true)
	if bool(poke.get("near", false)):
		_apply_touch_limit(poke_hand, contact_world)
	else:
		_release_touch_limit(poke_hand)
	_set_hovering(true)
	var pressed: bool = bool(poke["pressed"])
	var is_web_map: bool = _map_web_target != null and is_instance_valid(_map_web_target)
	if pressed and _poke_down and is_web_map and _poke_has_last_px:
		var delta_px: Vector2 = poke_px - _poke_last_px
		_poke_last_px = poke_px
		if delta_px.length_squared() > 0.25:
			_dispatch_map_gesture({"pan": -delta_px})
			var dt_p: float = maxf(get_process_delta_time(), 0.004)
			_web_pan_velocity_px = _web_pan_velocity_px.lerp(-delta_px / dt_p, 0.45)
	_push_motion(poke_px)
	if pressed != _poke_down:
		_poke_down = pressed
		_push_button(_last_position, pressed)
		if pressed:
			_poke_last_px = poke_px
			_poke_has_last_px = true
			_web_pan_velocity_px = Vector2.ZERO
			_apply_press_travel(true)
			_play_contact_sound(contact_world)
			if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
				_xr_manager.call("pulse_haptic", _active_hand, 140.0, 0.22, 0.035)
			clicked.emit()
		else:
			_poke_has_last_px = false
			_release_press_travel()
			_play_release_sound(contact_world)
	return true


## Index-only poke gate: the hand must report the pointing pose or expose an
## explicit extended-index query. Grips/triggers are rejected by the caller.
func _is_index_poking(hand: int) -> bool:
	if _xr_manager == null:
		return false
	if _xr_manager.has_method("is_index_extended") and bool(_xr_manager.call("is_index_extended", hand)):
		return true
	if _xr_manager.has_method("get_hand_pose_name"):
		var pose: String = String(_xr_manager.call("get_hand_pose_name", hand))
		return pose == "point"
	return false


func _try_ray_pointer_step() -> bool:
	var hit := _resolve_pointer()
	if hit.is_empty():
		_active_hand = -1
		_set_hovering(false)
		return false
	var world_position: Vector3 = hit["position"]
	var local := _surface.to_local(world_position)
	var size := _surface_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return false
	var uv := Vector2(
		(local.x / size.x) + 0.5,
		0.5 - (local.y / size.y)
	)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		_active_hand = -1
		_set_hovering(false)
		return false
	_set_hovering(true)
	_push_motion(Vector2(uv.x * _viewport.size.x, uv.y * _viewport.size.y))
	if _active_hand >= 0:
		if _is_hand_claimed_by_other_owner(_active_hand):
			if _trigger_down:
				_sync_trigger(-1)
		else:
			_sync_trigger(_active_hand, world_position)
	_process_thumbstick_scroll()
	return true


func _unhandled_input(event: InputEvent) -> void:
	# Desktop fallback: only if no XR manager is bound and this specific panel is hovered.
	if _xr_manager == null and _hovering and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_trigger_down = mb.pressed
			_push_button(_last_position, mb.pressed)
			var at_pos := _world_at_pixels(_last_position)
			if mb.pressed:
				_apply_press_travel(true)
				SpatialAudioScript.play_click(get_tree(), at_pos)
				clicked.emit()
			else:
				_release_press_travel()
				_play_release_sound(at_pos)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_push_wheel(mb.button_index, mb.factor if mb.factor > 0.0 else 1.0)


# --- Pointer resolution ----------------------------------------------------

func _resolve_finger_poke() -> Dictionary:
	if _xr_manager == null or not _xr_manager.has_method("get_hand_index_tip_position"):
		return {}
	if _xr_manager.has_method("is_near_field_enabled") and not bool(_xr_manager.call("is_near_field_enabled")):
		return {}
	var size := _surface_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return {}
	var cam := get_viewport().get_camera_3d()
	for hand: int in [1, 0]:
		if _xr_manager.has_method("is_using_bare_hand") and not bool(_xr_manager.call("is_using_bare_hand", hand)):
			continue
		if _xr_manager.has_method("is_hand_in_rest_zone") and bool(_xr_manager.call("is_hand_in_rest_zone", hand)):
			_poke_armed_from_front[hand] = false
			continue
		if _xr_manager.has_method("is_hand_occluded_by_other") and bool(_xr_manager.call("is_hand_occluded_by_other", hand)):
			_poke_armed_from_front[hand] = false
			continue
		# Index only: a grip, a trigger or a non-pointing hand must never poke,
		# otherwise the palm or the other fingers would ghost-click (Midas touch).
		if _xr_manager.is_grip_pressed(hand) or _xr_manager.is_trigger_pressed(hand):
			_poke_armed_from_front[hand] = false
			continue
		if not _is_index_poking(hand):
			_poke_armed_from_front[hand] = false
			continue
		if _xr_manager.has_method("get_pinch_owner") and _xr_manager.call("get_pinch_owner", hand) != null:
			_poke_armed_from_front[hand] = false
			continue
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if not bool(tip_info.get("active", false)):
			_poke_armed_from_front[hand] = false
			continue
		var world_pos: Vector3 = tip_info.get("position", Vector3.ZERO)
		if cam != null:
			if cam.global_position.distance_to(world_pos) > POKE_MAX_DISTANCE_M:
				_poke_armed_from_front[hand] = false
				continue
		elif world_pos.distance_to(global_position) > POKE_MAX_DISTANCE_M:
			_poke_armed_from_front[hand] = false
			continue
		var local := _surface.to_local(world_pos)
		if local.z < -0.035 or local.z > 0.075:
			_poke_armed_from_front[hand] = false
			continue
		var uv := Vector2((local.x / size.x) + 0.5, 0.5 - (local.y / size.y))
		if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
			_poke_armed_from_front[hand] = false
			continue
		# Require entering from the front hover band before triggering a press
		# so passing behind or spawning inside the glass never ghost-clicks.
		if local.z > POKE_CONTACT_M:
			_poke_armed_from_front[hand] = true
		var pressed: bool = _poke_down and _poke_hand == hand
		if pressed:
			if local.z > POKE_RELEASE_M:
				pressed = false
		elif local.z <= POKE_CONTACT_M and _poke_armed_from_front[hand]:
			pressed = true
		return {
			"hand": hand,
			"pixels": Vector2(uv.x * _viewport.size.x, uv.y * _viewport.size.y),
			"pressed": pressed,
			"near": local.z <= POKE_HOVER_M,
			"world_position": _surface.to_global(Vector3(local.x, local.y, 0.0)),
		}
	return {}


## Returns the raycast hit on this panel, or an empty Dictionary.
func _resolve_pointer() -> Dictionary:
	# The XR controller ray wins over the mouse.
	if _xr_manager != null:
		var candidate_hits := {}
		for hand: int in [0, 1]:
			if _xr_manager.has_method("has_valid_aim") and not bool(_xr_manager.call("has_valid_aim", hand)):
				continue
			var allow_map_unarmed: bool = _is_map_target_available() \
				and _xr_manager.is_trigger_pressed(hand) \
				and _hand_can_interact_with_map(hand) \
				and not _is_hand_claimed_by_other_owner(hand)
			if _xr_manager.has_method("is_hand_pointer_armed") and not bool(_xr_manager.call("is_hand_pointer_armed", hand)) and not allow_map_unarmed:
				continue
			var origin := _xr_manager.get_aim_origin(hand)
			var direction := _xr_manager.get_aim_direction(hand)
			if direction == Vector3.ZERO:
				continue
			var hit := _raycast(origin, origin + direction * 10.0)
			if not hit.is_empty():
				candidate_hits[hand] = hit

		if not candidate_hits.is_empty():
			# If any candidate hand is actively pressing the trigger, prioritize it!
			var chosen_hand := -1
			for hand: int in candidate_hits.keys():
				if _xr_manager.is_trigger_pressed(hand):
					chosen_hand = hand
					break
			# Otherwise prefer right hand (1) if it hit, else left hand (0)
			if chosen_hand < 0:
				chosen_hand = 1 if candidate_hits.has(1) else candidate_hits.keys()[0]
			_active_hand = chosen_hand
			var chosen_hit: Dictionary = candidate_hits[chosen_hand]
			return chosen_hit

		# During an active XR session, never fall back to the desktop mouse ray
		# (that created a phantom pointer hitting the center when hands vanished).
		if _xr_manager.runtime != XRManagerScript.Runtime.NONE:
			_active_hand = -1
			_sync_trigger(-1)
			return {}

	# No controller is pointing at the panel: drop any pending click.
	_active_hand = -1
	_sync_trigger(-1)
	if _camera == null:
		return {}
	var mouse := get_viewport().get_mouse_position()
	var from := _camera.project_ray_origin(mouse)
	var to := from + _camera.project_ray_normal(mouse) * 10.0
	return _raycast(from, to)


## Mirrors the XR trigger state into the 2D viewport as a mouse button.
## Only starts a press on a rising edge while already hovering (anti-sweep-click).
## [param at_pos] is the world-space hit point, used for the click sound so the
## audio comes from the control and not from the panel centre.
func _sync_trigger(hand: int, at_pos: Vector3 = Vector3.ZERO) -> void:
	if _xr_manager == null:
		return
	var pressed := false
	if hand >= 0:
		var owned: bool = _is_hand_claimed_by_other_owner(hand)
		if not owned:
			if _trigger_down:
				pressed = _xr_manager.is_trigger_pressed(hand)
			elif _xr_manager.has_method("is_trigger_just_pressed"):
				pressed = bool(_xr_manager.call("is_trigger_just_pressed", hand))
			else:
				pressed = _xr_manager.is_trigger_pressed(hand)
	if pressed == _trigger_down:
		return
	_trigger_down = pressed
	_push_button(_last_position, pressed)
	if pressed:
		_begin_map_tap_tracking()
	else:
		_finish_map_tap_tracking()
	var sound_pos: Vector3 = at_pos if at_pos != Vector3.ZERO else global_position
	if pressed:
		_apply_press_travel(true)
		SpatialAudioScript.play_click(get_tree(), sound_pos)
		if hand >= 0 and _xr_manager.has_method("pulse_haptic"):
			_xr_manager.call("pulse_haptic", hand, 140.0, 0.22, 0.035)
		clicked.emit()
	else:
		_release_press_travel()
		_play_release_sound(sound_pos)


func _process_thumbstick_scroll() -> void:
	if _xr_manager == null or _active_hand < 0 or _scroll_cooldown > 0.0:
		return
	if not _xr_manager.has_method("get_thumbstick"):
		return
	var stick: Vector2 = _xr_manager.call("get_thumbstick", _active_hand)
	if absf(stick.y) <= 0.25:
		return
	_scroll_cooldown = 0.06
	var btn_idx := MOUSE_BUTTON_WHEEL_UP if stick.y > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
	var factor := clampf(absf(stick.y) * 1.4, 0.4, 2.0)
	_push_wheel(btn_idx, factor)


func _push_wheel(button_idx: MouseButton, factor: float) -> void:
	var wheel_press := InputEventMouseButton.new()
	wheel_press.button_index = button_idx
	wheel_press.pressed = true
	wheel_press.factor = factor
	wheel_press.position = _last_position
	wheel_press.global_position = _last_position
	_viewport.push_input(wheel_press, true)

	var wheel_release := InputEventMouseButton.new()
	wheel_release.button_index = button_idx
	wheel_release.pressed = false
	wheel_release.factor = factor
	wheel_release.position = _last_position
	wheel_release.global_position = _last_position
	_viewport.push_input(wheel_release, true)

	# WebView map panels do not receive SubViewport wheel events, so forward
	# thumbstick/mouse wheel zoom as a map gesture to the page.
	_refresh_map_targets()
	if _map_web_target != null and is_instance_valid(_map_web_target):
		var dz: float = (0.45 * factor) if button_idx == MOUSE_BUTTON_WHEEL_UP else (-0.45 * factor)
		_dispatch_map_gesture({"zoom": dz})


## Cheap local-space slab test against the panel quad before paying for a
## physics raycast. A ray that cannot cross the quad rectangle + margin can
## never hit this panel's collider, so other visible panels stay free.
func _ray_may_hit_surface(from: Vector3, to: Vector3) -> bool:
	if _surface == null or not is_instance_valid(_surface):
		return true
	var size := _surface_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return true
	var inv_xf := _surface.global_transform.affine_inverse()
	var lo: Vector3 = inv_xf * from
	var ld: Vector3 = inv_xf.basis * (to - from)
	var half_x: float = size.x * 0.5 + 0.04
	var half_y: float = size.y * 0.5 + 0.04
	var half_z: float = 0.25
	var tmin: float = 0.0
	var tmax: float = 1.0
	var mins: Array[float] = [-half_x - lo.x, -half_y - lo.y, -half_z - lo.z]
	var maxs: Array[float] = [half_x - lo.x, half_y - lo.y, half_z - lo.z]
	var dirs: Array[float] = [ld.x, ld.y, ld.z]
	for axis in 3:
		var d: float = dirs[axis]
		if absf(d) < 1e-9:
			if mins[axis] > 0.0 or maxs[axis] < 0.0:
				return false
			continue
		var t1: float = mins[axis] / d
		var t2: float = maxs[axis] / d
		if t1 > t2:
			var tmp: float = t1
			t1 = t2
			t2 = tmp
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return false
	return tmax >= 0.0


## Raycast against this panel's collider. Returns an empty Dictionary on a miss.
func _raycast(from: Vector3, to: Vector3) -> Dictionary:
	if not _ray_may_hit_surface(from, to):
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, 0x0002)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	# intersect_ray returns the hit as a Dictionary (empty when nothing was hit).
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	if hit["collider"] != _collider:
		return {}
	return hit


# --- 2D event forwarding ---------------------------------------------------

func _push_motion(pixels: Vector2, force: bool = false) -> void:
	if _map_tap_active and pixels.distance_to(_map_tap_start_pos) > 16.0:
		_map_tap_moved = true
	var rel_px: Vector2 = pixels - _last_position
	if _trigger_down and _map_web_target != null and is_instance_valid(_map_web_target) and not _map_gesture_active:
		var dt_m: float = maxf(get_process_delta_time(), 0.004)
		_web_pan_velocity_px = _web_pan_velocity_px.lerp(-rel_px / dt_m, 0.35)
		_web_pan_dragging = true
	# Coalesce duplicate motion events: when the pointer pixel did not move
	# meaningfully, skip pushing a new InputEventMouseMotion. Press/release and
	# hover-state changes should pass force=true to guarantee delivery.
	if not force and pixels.distance_squared_to(_last_pushed_px) < 0.0625:
		_last_position = pixels
		return
	var motion := InputEventMouseMotion.new()
	motion.position = pixels
	motion.global_position = pixels
	motion.relative = rel_px
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if (_trigger_down or _poke_down) else 0
	_last_position = pixels
	_last_pushed_px = pixels
	_viewport.push_input(motion, true)


func _push_button(pixels: Vector2, pressed: bool) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = pressed
	button.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	button.position = pixels
	button.global_position = pixels
	_viewport.push_input(button, true)


# --- Contact feedback, touch limiting & audio -------------------------------

## Pushes the quad 7 mm into the glass while a control is pressed, like a
## physical button travel. The collider does not move, so poke geometry and
## pointer mapping stay stable.
func _apply_press_travel(pressed: bool) -> void:
	if not pressed:
		_release_press_travel()
		return
	if _surface == null or not is_instance_valid(_surface):
		return
	if not _press_travel_active:
		_press_travel_active = true
		_press_base_surface_pos = _surface.position
	_surface.position = _press_base_surface_pos + Vector3(0.0, 0.0, -BUTTON_TRAVEL_M)


func _release_press_travel() -> void:
	if not _press_travel_active:
		return
	_press_travel_active = false
	if _surface != null and is_instance_valid(_surface):
		_surface.position = _press_base_surface_pos


## Tells XRManager to clamp the physical hand to the glass while poking, so the
## fingertip cannot pass through the panel.
func _apply_touch_limit(hand: int, contact_world: Vector3) -> void:
	if _xr_manager == null or not _xr_manager.has_method("set_hand_touch_limit"):
		return
	if _surface == null or not is_instance_valid(_surface):
		return
	var surface_normal: Vector3 = _surface.global_basis.z.normalized()
	_xr_manager.call("set_hand_touch_limit", hand, true, contact_world, surface_normal)
	_touch_limit_hand = hand


func _release_touch_limit(hand: int) -> void:
	if hand < 0:
		_touch_limit_hand = -1
		return
	if _touch_limit_hand == hand and _xr_manager != null and _xr_manager.has_method("set_hand_touch_limit"):
		_xr_manager.call("set_hand_touch_limit", hand, false, Vector3.ZERO, Vector3.ZERO)
	_touch_limit_hand = -1


func _poke_sound_position() -> Vector3:
	if _poke_contact_world != Vector3.ZERO:
		return _poke_contact_world
	if _surface != null:
		return _surface.to_global(Vector3.ZERO)
	return global_position


func _world_at_pixels(pixels: Vector2) -> Vector3:
	if _surface == null or _viewport == null:
		return global_position
	var size := _surface_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return global_position
	var local := Vector3(
		(pixels.x / maxf(float(_viewport.size.x), 1.0) - 0.5) * size.x,
		(0.5 - pixels.y / maxf(float(_viewport.size.y), 1.0)) * size.y,
		0.0
	)
	return _surface.to_global(local)


func _play_contact_sound(at_pos: Vector3) -> void:
	var audio: Object = SpatialAudioScript.new()
	if audio != null and audio.has_method("play_poke_contact"):
		audio.call("play_poke_contact", get_tree(), at_pos)
		if audio is Node:
			(audio as Node).free()
		return
	if audio is Node:
		(audio as Node).free()
	SpatialAudioScript.play_click(get_tree(), at_pos)


func _play_release_sound(at_pos: Vector3) -> void:
	SpatialAudioScript.play_release(get_tree(), at_pos)


func _set_hovering(value: bool) -> void:
	if value == _hovering:
		return
	_hovering = value
	# The SubViewport needs to be told about the pointer entering or leaving,
	# otherwise the Controls never get a hover state.
	if value:
		_viewport.notify_mouse_entered()
		if _xr_manager != null and _active_hand >= 0 and _xr_manager.has_method("pulse_haptic"):
			_xr_manager.call("pulse_haptic", _active_hand, 160.0, 0.07, 0.02)
	else:
		_viewport.notify_mouse_exited()
	hover_changed.emit(value)


func _surface_size() -> Vector2:
	var mesh := _surface.mesh
	if mesh is QuadMesh:
		return (mesh as QuadMesh).size
	return Vector2.ZERO


## True when the pointer is currently over the panel.
func is_hovering() -> bool:
	return _hovering


## True while a fingertip poke is pressing the panel surface.
func is_poking() -> bool: return _poke_down


## True when another owner (panel drag, resize, etc.) already claimed the hand.
func _is_hand_claimed_by_other_owner(hand: int) -> bool:
	if _xr_manager == null or hand < 0 or hand > 1:
		return false
	if _xr_manager.has_method("get_pinch_owner") and _xr_manager.call("get_pinch_owner", hand) != null:
		return true
	if _xr_manager.has_method("get_grip_owner") and _xr_manager.call("get_grip_owner", hand) != null:
		return true
	return false


## Viewport pixel position of the last pointer sample.
func get_pointer_position() -> Vector2:
	return _last_position


# --- Map gestures -----------------------------------------------------------
#
# Gestures over a map surface (never the GrabBar/window chrome):
#   Pan   : single pinch/drag already reaches the map as a pointer drag.
#   Zoom  : two-hand pinch distance (spread apart = zoom in).
#   Pitch : two-hand pair rotation (clockwise = tilt up); snaps to 0 at flat.
#   Reset : quick double pinch on the map (or toolbar 2D/3D button).
# With both hands pinching the bridge claims both pinches so the panel cannot
# start dragging its window from the map content.

func _is_web_map_panel(node: Node) -> bool:
	if node == null or not node.has_method("eval_js"):
		return false
	if node.has_meta("project_item_type") and String(node.get_meta("project_item_type")).strip_edges().to_lower() == "map":
		return true
	if node.has_signal("diorama_requested") or node.has_method("build_maplibre_html"):
		return true
	if node.has_method("handle_map_gesture"):
		return true
	return false


func _find_map_native_target(node: Node) -> Control:
	if node != _viewport and node is Control and node.has_method("supports_map_gesture") and node.has_method("handle_map_gesture"):
		return node as Control
	for child in node.get_children():
		var found: Control = _find_map_native_target(child)
		if found != null:
			return found
	return null


func _refresh_map_targets() -> void:
	if _map_native_target != null and not is_instance_valid(_map_native_target):
		_map_native_target = null
	if _map_web_target != null and not is_instance_valid(_map_web_target):
		_map_web_target = null
	if _map_web_target == null:
		var parent_node := get_parent()
		if parent_node != null and _is_web_map_panel(parent_node):
			_map_web_target = parent_node
	if _map_native_target == null and _map_web_target == null and _map_target_lookup_cooldown <= 0.0:
		_map_target_lookup_cooldown = 0.25
		if _viewport != null:
			_map_native_target = _find_map_native_target(_viewport)


func _is_map_target_available() -> bool:
	return _map_web_target != null or _map_native_target != null


func _world_to_viewport_pixels(world_position: Vector3) -> Vector2:
	if _surface == null or _viewport == null:
		return Vector2(-1.0, -1.0)
	var surface_dim: Vector2 = _surface_size()
	if surface_dim.x <= 0.0 or surface_dim.y <= 0.0:
		return Vector2(-1.0, -1.0)
	var local: Vector3 = _surface.to_local(world_position)
	var uv: Vector2 = Vector2(
		(local.x / surface_dim.x) + 0.5,
		0.5 - (local.y / surface_dim.y)
	)
	if uv.x < -0.05 or uv.x > 1.05 or uv.y < -0.05 or uv.y > 1.05:
		return Vector2(-1.0, -1.0)
	return Vector2(
		clampf(uv.x, 0.0, 1.0) * float(_viewport.size.x),
		clampf(uv.y, 0.0, 1.0) * float(_viewport.size.y)
	)


func _hand_can_interact_with_map(hand: int) -> bool:
	if _xr_manager == null or hand < 0 or hand > 1:
		return false
	if _xr_manager.has_method("has_valid_aim") and not bool(_xr_manager.call("has_valid_aim", hand)):
		return false
	if _xr_manager.has_method("is_hand_in_rest_zone") and bool(_xr_manager.call("is_hand_in_rest_zone", hand)):
		return false
	if _xr_manager.has_method("is_hand_occluded_by_other") and bool(_xr_manager.call("is_hand_occluded_by_other", hand)):
		return false
	if _xr_manager.has_method("is_using_bare_hand") and bool(_xr_manager.call("is_using_bare_hand", hand)):
		if _xr_manager.has_method("is_hand_pointer_armed") and bool(_xr_manager.call("is_hand_pointer_armed", hand)):
			return true
		if _xr_manager.is_trigger_pressed(hand):
			return true
		if _xr_manager.has_method("get_hand_pre_pinch_factor") and float(_xr_manager.call("get_hand_pre_pinch_factor", hand)) > 0.20:
			return true
		return false
	return true


func _hand_hit_pixels(hand: int) -> Dictionary:
	if not _hand_can_interact_with_map(hand):
		return {}
	var direction: Vector3 = _xr_manager.get_aim_direction(hand)
	if direction.length_squared() < 0.0001:
		return {}
	var origin: Vector3 = _xr_manager.get_aim_origin(hand)
	var hit: Dictionary = _raycast(origin, origin + direction.normalized() * 10.0)
	if hit.is_empty():
		return {}
	var world_position: Vector3 = hit["position"]
	var pixels: Vector2 = _world_to_viewport_pixels(world_position)
	if pixels.x < 0.0:
		return {}
	return {"pixels": pixels, "world": world_position}


func _can_claim_pinch_for_map(hand: int) -> bool:
	if _xr_manager == null:
		return false
	if _xr_manager.has_method("get_pinch_owner"):
		var owner_v: Variant = _xr_manager.call("get_pinch_owner", hand)
		if owner_v != null and owner_v != self:
			return false
	if _xr_manager.has_method("get_grip_owner"):
		var grip_owner_v: Variant = _xr_manager.call("get_grip_owner", hand)
		if grip_owner_v != null and grip_owner_v != self:
			return false
	return true


func _map_gesture_holds_claim(hand: int) -> bool:
	if _xr_manager == null:
		return false
	if _xr_manager.has_method("get_pinch_owner"):
		var owner_v: Variant = _xr_manager.call("get_pinch_owner", hand)
		return owner_v == self
	return true


func _dispatch_map_gesture(gesture: Dictionary) -> void:
	if gesture.is_empty():
		return
	if _map_native_target != null and is_instance_valid(_map_native_target):
		if _map_native_target.has_method("handle_map_gesture"):
			_map_native_target.call("handle_map_gesture", gesture)
			return
	if _map_web_target != null and is_instance_valid(_map_web_target):
		if _map_web_target.has_method("handle_map_gesture"):
			_map_web_target.call("handle_map_gesture", gesture)
		else:
			_dispatch_web_map_gesture_js(gesture)


func _dispatch_web_map_gesture_js(gesture: Dictionary) -> void:
	if _map_web_target == null or not is_instance_valid(_map_web_target) or not _map_web_target.has_method("eval_js"):
		return
	var payload: Dictionary = {}
	if bool(gesture.get("reset_pitch", false)):
		payload["reset_pitch"] = true
	if gesture.has("zoom"):
		var z_v: Variant = gesture.get("zoom")
		if z_v is float or z_v is int:
			var dz: float = float(z_v)
			if not is_zero_approx(dz):
				payload["zoom"] = dz
	if gesture.has("pitch") or gesture.has("pitch_deg"):
		var p_v: Variant = gesture.get("pitch", gesture.get("pitch_deg", 0.0))
		if p_v is float or p_v is int:
			var dp: float = float(p_v)
			if not is_zero_approx(dp):
				payload["pitch"] = dp
	if gesture.has("pan"):
		var pan_v: Variant = gesture.get("pan")
		if pan_v is Vector2:
			var pd: Vector2 = pan_v as Vector2
			if pd.length_squared() > 0.0001:
				payload["pan"] = {"x": pd.x, "y": pd.y}
	if payload.is_empty():
		return
	var js: String = """(function(){try{
var g=__GESTURE__;
if(window.spatialMapHandleGesture){window.spatialMapHandleGesture(g);return;}
var m=(window.spatialMap&&window.spatialMap._map)||(typeof state!=="undefined"&&state&&state.map)||null;
if(!m)return;
if(g.reset_pitch){m.easeTo({pitch:0,duration:180});return;}
if(typeof g.zoom==="number"&&g.zoom!==0){m.easeTo({zoom:Math.max(__MIN_ZOOM__,Math.min(__MAX_ZOOM__,m.getZoom()+g.zoom)),duration:0});}
if(typeof g.pitch==="number"&&g.pitch!==0){var np=Math.max(__MIN_PITCH__,Math.min(__MAX_PITCH__,m.getPitch()+g.pitch));if(np<__SNAP_PITCH__)np=0;m.easeTo({pitch:np,duration:0});}
if(g.pan&&(g.pan.x||g.pan.y)){m.panBy([g.pan.x,g.pan.y],{duration:0});}
}catch(e){}})();"""
	js = js.replace("__GESTURE__", JSON.stringify(payload))
	js = js.replace("__MIN_ZOOM__", str(MapGestureControllerScript.MIN_ZOOM))
	js = js.replace("__MAX_ZOOM__", str(MapGestureControllerScript.MAX_ZOOM))
	js = js.replace("__MIN_PITCH__", str(MapGestureControllerScript.MIN_PITCH))
	js = js.replace("__MAX_PITCH__", str(MapGestureControllerScript.MAX_PITCH))
	js = js.replace("__SNAP_PITCH__", str(MapGestureControllerScript.PITCH_SNAP_TO_FLAT_DEG))
	_map_web_target.call("eval_js", js)


func _dispatch_two_hand_deltas(res: Dictionary) -> void:
	var gesture: Dictionary = {"phase": "update"}
	var pan_v: Variant = res.get("pan", Vector2.ZERO)
	if pan_v is Vector2:
		var pan: Vector2 = pan_v as Vector2
		if pan.length_squared() > 0.0001:
			gesture["pan"] = pan
	var zoom_delta: float = float(res.get("zoom", 0.0))
	if absf(zoom_delta) > 0.00001:
		gesture["zoom"] = zoom_delta
	var pitch_delta: float = float(res.get("pitch_deg", 0.0))
	if absf(pitch_delta) > 0.00001:
		gesture["pitch"] = pitch_delta
	if gesture.size() <= 1:
		return
	_dispatch_map_gesture(gesture)


func _try_map_hand_gesture(_delta: float) -> bool:
	if _xr_manager == null:
		return false
	_refresh_map_targets()
	if not _is_map_target_available():
		return false
	if _map_gesture_controller == null:
		_map_gesture_controller = MapGestureControllerScript.new()
	if _map_gesture_active:
		var h0: int = _map_gesture_hands[0]
		var h1: int = _map_gesture_hands[1]
		var still: bool = _xr_manager.is_trigger_pressed(h0) and _xr_manager.is_trigger_pressed(h1)
		if still:
			for hand: int in [h0, h1]:
				if not _map_gesture_claimed[hand] or not _map_gesture_holds_claim(hand):
					still = false
					break
		if still:
			var hp0: Dictionary = _hand_hit_pixels(h0)
			var hp1: Dictionary = _hand_hit_pixels(h1)
			if not hp0.is_empty() and not hp1.is_empty():
				var p0_v: Variant = hp0.get("pixels", Vector2.ZERO)
				var p1_v: Variant = hp1.get("pixels", Vector2.ZERO)
				var p0: Vector2 = Vector2.ZERO
				var p1: Vector2 = Vector2.ZERO
				if p0_v is Vector2:
					p0 = p0_v as Vector2
				if p1_v is Vector2:
					p1 = p1_v as Vector2
				var res: Dictionary = _map_gesture_controller.update_two_hand(p0, p1)
				_dispatch_two_hand_deltas(res)
				if _trigger_down:
					_trigger_down = false
					_map_tap_active = false
					_map_tap_moved = false
					_push_button(_last_position, false)
				return true
		_end_map_hand_gesture()
		return true

	var hits: Dictionary = {}
	for hand: int in [0, 1]:
		if not _xr_manager.is_trigger_pressed(hand):
			continue
		if not _can_claim_pinch_for_map(hand):
			continue
		var hp: Dictionary = _hand_hit_pixels(hand)
		if hp.is_empty():
			continue
		hits[hand] = hp
	if not hits.has(0) or not hits.has(1):
		return false
	if not _xr_manager.claim_pinch(0, self):
		return false
	if not _xr_manager.claim_pinch(1, self):
		_xr_manager.release_pinch(0, self)
		return false
	_map_gesture_claimed[0] = true
	_map_gesture_claimed[1] = true
	_map_gesture_active = true
	_map_gesture_hands[0] = 0
	_map_gesture_hands[1] = 1
	var q0_v: Variant = (hits[0] as Dictionary).get("pixels", Vector2.ZERO)
	var q1_v: Variant = (hits[1] as Dictionary).get("pixels", Vector2.ZERO)
	var q0: Vector2 = Vector2.ZERO
	var q1: Vector2 = Vector2.ZERO
	if q0_v is Vector2:
		q0 = q0_v as Vector2
	if q1_v is Vector2:
		q1 = q1_v as Vector2
	_map_gesture_controller.begin_two_hand(q0, q1)
	_dispatch_map_gesture({"phase": "begin"})
	if _trigger_down:
		_trigger_down = false
		_map_tap_active = false
		_map_tap_moved = false
		_push_button(_last_position, false)
	for hand: int in [0, 1]:
		if _xr_manager.has_method("pulse_haptic"):
			_xr_manager.call("pulse_haptic", hand, 130.0, 0.22, 0.03)
	return true


func _release_map_gesture_claims() -> void:
	if _xr_manager != null:
		for hand: int in [0, 1]:
			if _map_gesture_claimed[hand]:
				_xr_manager.release_pinch(hand, self)
	_map_gesture_claimed[0] = false
	_map_gesture_claimed[1] = false


func _end_map_hand_gesture() -> void:
	if _map_gesture_active:
		_map_gesture_active = false
		_dispatch_map_gesture({"phase": "end"})
		if _map_gesture_controller != null:
			_map_gesture_controller.end_two_hand()
	_map_gesture_hands[0] = -1
	_map_gesture_hands[1] = -1
	_release_map_gesture_claims()


func _cancel_map_hand_gesture() -> void:
	if _map_gesture_active:
		_end_map_hand_gesture()
	else:
		_release_map_gesture_claims()
	_map_tap_active = false
	_map_tap_moved = false


func _is_map_pointer_position(pixels: Vector2) -> bool:
	if _map_native_target != null and is_instance_valid(_map_native_target):
		return _map_native_target.get_global_rect().grow(4.0).has_point(pixels)
	if _map_web_target != null and is_instance_valid(_map_web_target):
		if _viewport != null and _viewport.size.x > 0 and _viewport.size.y > 0:
			return pixels.x >= 0.0 and pixels.y >= 0.0 and pixels.x <= float(_viewport.size.x) and pixels.y <= float(_viewport.size.y)
		return true
	return false


func _begin_map_tap_tracking() -> void:
	_map_tap_active = false
	_map_tap_moved = false
	_refresh_map_targets()
	if not _is_map_target_available():
		return
	if not _is_map_pointer_position(_last_position):
		return
	_map_tap_active = true
	_map_tap_started_ms = Time.get_ticks_msec()
	_map_tap_start_pos = _last_position


func _finish_map_tap_tracking() -> void:
	if not _map_tap_active:
		return
	_map_tap_active = false
	if _map_tap_moved:
		_last_map_tap_ms = 0
		return
	if not _is_map_pointer_position(_last_position):
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _map_tap_started_ms > 320:
		return
	if _last_map_tap_ms > 0 and now_ms - _last_map_tap_ms <= 380 and _last_map_tap_pos.distance_to(_last_position) <= 64.0:
		_last_map_tap_ms = 0
		_dispatch_map_gesture({"reset_pitch": true})
		return
	_last_map_tap_ms = now_ms
	_last_map_tap_pos = _last_position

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

@onready var _camera: Camera3D = get_viewport().get_camera_3d()


func _ready() -> void:
	_viewport = get_node_or_null(sub_viewport_path) as SubViewport
	_surface = get_node_or_null(surface_path) as MeshInstance3D
	_collider = get_node_or_null(collider_path) as Area3D
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	if _viewport == null:
		push_warning("SpatialViewportBridge: no SubViewport assigned.")


func _process(delta: float) -> void:
	if _viewport == null or _surface == null:
		return
	if not is_visible_in_tree():
		_active_hand = -1
		_sync_trigger(-1)
		_clear_poke_state()
		_set_hovering(false)
		return
	var parent_node := get_parent()
	if parent_node != null:
		var p_dragging: bool = parent_node.has_method("is_dragging") and bool(parent_node.call("is_dragging"))
		var p_resizing: bool = parent_node.has_method("is_resizing") and bool(parent_node.call("is_resizing"))
		if p_dragging or p_resizing:
			_active_hand = -1
			_sync_trigger(-1)
			_clear_poke_state()
			_set_hovering(false)
			return
	if _scroll_cooldown > 0.0:
		_scroll_cooldown = maxf(0.0, _scroll_cooldown - delta)

	# Direct finger poke no longer clicks panels: putting a finger on the glass
	# must not activate controls. Clicks come only from the armed hand pointer
	# (pointing gesture to arm, pinch to click) or from controller rays/mouse.
	_clear_poke_state()
	_try_ray_pointer_step()


func _clear_poke_state() -> void:
	var was_down := _poke_down
	var hand := _poke_hand
	if was_down:
		_release_press_travel()
		_poke_down = false
		_push_button(_last_position, false)
		_play_release_sound(_poke_sound_position())
	if hand >= 0:
		_release_touch_limit(hand)
		if _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
			_xr_manager.call("set_near_field_interaction", hand, false)
	_poke_hand = -1
	_poke_contact_world = Vector3.ZERO


func _try_finger_poke_step() -> bool:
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
	_push_motion(poke_px)
	var pressed: bool = bool(poke["pressed"])
	if pressed != _poke_down:
		_poke_down = pressed
		_push_button(_last_position, pressed)
		if pressed:
			_apply_press_travel(true)
			_play_contact_sound(contact_world)
			if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
				_xr_manager.call("pulse_haptic", _active_hand, 140.0, 0.22, 0.035)
			clicked.emit()
		else:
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
		# Index only: a grip, a trigger or a non-pointing hand must never poke,
		# otherwise the palm or the other fingers would ghost-click (Midas touch).
		if _xr_manager.is_grip_pressed(hand) or _xr_manager.is_trigger_pressed(hand):
			continue
		if not _is_index_poking(hand):
			continue
		if _xr_manager.has_method("get_pinch_owner") and _xr_manager.call("get_pinch_owner", hand) != null:
			continue
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if not bool(tip_info.get("active", false)):
			continue
		var world_pos: Vector3 = tip_info.get("position", Vector3.ZERO)
		if cam != null:
			if cam.global_position.distance_to(world_pos) > POKE_MAX_DISTANCE_M:
				continue
		elif world_pos.distance_to(global_position) > POKE_MAX_DISTANCE_M:
			continue
		var local := _surface.to_local(world_pos)
		if local.z < -0.035 or local.z > 0.065:
			continue
		var uv := Vector2((local.x / size.x) + 0.5, 0.5 - (local.y / size.y))
		if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
			continue
		var pressed: bool = _poke_down and _poke_hand == hand
		if pressed:
			if local.z > POKE_RELEASE_M:
				pressed = false
		elif local.z <= POKE_CONTACT_M:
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
			if _xr_manager.has_method("is_hand_pointer_armed") and not bool(_xr_manager.call("is_hand_pointer_armed", hand)):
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


## Raycast against this panel's collider. Returns an empty Dictionary on a miss.
func _raycast(from: Vector3, to: Vector3) -> Dictionary:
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

func _push_motion(pixels: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pixels
	motion.global_position = pixels
	motion.relative = pixels - _last_position
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if (_trigger_down or _poke_down) else 0
	_last_position = pixels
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

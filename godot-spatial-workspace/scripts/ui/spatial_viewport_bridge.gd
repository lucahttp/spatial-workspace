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
		_set_hovering(false)
		return
	var parent_node := get_parent()
	if parent_node != null:
		var p_dragging: bool = parent_node.has_method("is_dragging") and bool(parent_node.call("is_dragging"))
		var p_resizing: bool = parent_node.has_method("is_resizing") and bool(parent_node.call("is_resizing"))
		if p_dragging or p_resizing:
			_active_hand = -1
			_sync_trigger(-1)
			if _poke_down:
				_poke_down = false
				_push_button(_last_position, false)
			if _poke_hand >= 0 and _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
				_xr_manager.call("set_near_field_interaction", _poke_hand, false)
			_poke_hand = -1
			_set_hovering(false)
			return
	if _scroll_cooldown > 0.0:
		_scroll_cooldown = maxf(0.0, _scroll_cooldown - delta)

	var poke_priority: bool = true
	if _xr_manager != null and _xr_manager.has_method("is_direct_poke_priority"):
		poke_priority = bool(_xr_manager.call("is_direct_poke_priority"))

	if poke_priority:
		if _try_finger_poke_step():
			return
		_try_ray_pointer_step()
	else:
		if _try_ray_pointer_step():
			_clear_poke_state()
			return
		_try_finger_poke_step()


func _clear_poke_state() -> void:
	if _poke_down or _poke_hand >= 0:
		if _poke_down:
			_poke_down = false
			_push_button(_last_position, false)
		if _poke_hand >= 0 and _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
			_xr_manager.call("set_near_field_interaction", _poke_hand, false)
		_poke_hand = -1


func _try_finger_poke_step() -> bool:
	var poke := _resolve_finger_poke()
	if not poke.is_empty():
		var poke_px: Vector2 = poke["pixels"]
		var poke_hand := int(poke["hand"])
		if _poke_hand >= 0 and _poke_hand != poke_hand and _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
			_xr_manager.call("set_near_field_interaction", _poke_hand, false)
		_poke_hand = poke_hand
		_active_hand = poke_hand
		if _xr_manager != null and _xr_manager.has_method("set_near_field_interaction"):
			_xr_manager.call("set_near_field_interaction", _poke_hand, true)
		_set_hovering(true)
		_push_motion(poke_px)
		var pressed: bool = bool(poke["pressed"])
		if pressed != _poke_down:
			_poke_down = pressed
			_push_button(_last_position, pressed)
			if pressed:
				SpatialAudioScript.play_click(get_tree(), global_position)
				if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
					_xr_manager.call("pulse_haptic", _active_hand, 140.0, 0.22, 0.035)
				clicked.emit()
		return true
	_clear_poke_state()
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
	_process_thumbstick_scroll()
	return true


func _unhandled_input(event: InputEvent) -> void:
	# Desktop fallback: only if no XR manager is bound and this specific panel is hovered.
	if _xr_manager == null and _hovering and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_trigger_down = mb.pressed
			_push_button(_last_position, mb.pressed)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_push_wheel(mb.button_index, mb.factor if mb.factor > 0.0 else 1.0)


# --- Pointer resolution ----------------------------------------------------

func _resolve_finger_poke() -> Dictionary:
	if _xr_manager == null or not _xr_manager.has_method("get_hand_index_tip_position"):
		return {}
	if _xr_manager.has_method("is_near_field_enabled") and not bool(_xr_manager.call("is_near_field_enabled")):
		return {}
	var poke_depth: float = 0.012
	if _xr_manager.has_method("get_near_field_poke_depth_m"):
		poke_depth = float(_xr_manager.call("get_near_field_poke_depth_m"))
	var size := _surface_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return {}
	for hand: int in [1, 0]:
		if _xr_manager.has_method("is_using_bare_hand") and not bool(_xr_manager.call("is_using_bare_hand", hand)):
			continue
		if _xr_manager.is_grip_pressed(hand):
			continue
		if _xr_manager.has_method("get_pinch_owner") and _xr_manager.call("get_pinch_owner", hand) != null:
			continue
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if not bool(tip_info.get("active", false)):
			continue
		var world_pos: Vector3 = tip_info.get("position", Vector3.ZERO)
		var local := _surface.to_local(world_pos)
		if local.z < -0.035 or local.z > 0.065:
			continue
		var uv := Vector2((local.x / size.x) + 0.5, 0.5 - (local.y / size.y))
		if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
			continue
		var pressed := _poke_down
		if not pressed and local.z <= poke_depth:
			pressed = true
		elif pressed and local.z > poke_depth + 0.013:
			pressed = false
		return {
			"hand": hand,
			"pixels": Vector2(uv.x * _viewport.size.x, uv.y * _viewport.size.y),
			"pressed": pressed,
		}
	return {}


## Returns the raycast hit on this panel, or an empty Dictionary.
func _resolve_pointer() -> Dictionary:
	# The XR controller ray wins over the mouse.
	if _xr_manager != null:
		var candidate_hits := {}
		for hand: int in [0, 1]:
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
			_sync_trigger(chosen_hand)
			return candidate_hits[chosen_hand]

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
func _sync_trigger(hand: int) -> void:
	if _xr_manager == null:
		return
	var pressed := false
	if hand >= 0:
		var owned := _xr_manager.has_method("get_pinch_owner") and _xr_manager.call("get_pinch_owner", hand) != null
		if not owned:
			pressed = _xr_manager.is_trigger_pressed(hand)
	if pressed == _trigger_down:
		return
	_trigger_down = pressed
	_push_button(_last_position, pressed)
	if pressed:
		SpatialAudioScript.play_click(get_tree(), global_position)
		if hand >= 0 and _xr_manager.has_method("pulse_haptic"):
			_xr_manager.call("pulse_haptic", hand, 140.0, 0.22, 0.035)
		clicked.emit()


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


## Viewport pixel position of the last pointer sample.
func get_pointer_position() -> Vector2:
	return _last_position

class_name SpatialWindow3D
extends Node3D
## Base class for visionOS-model 2D Windows (SpatialPanel3D, SpatialWebPanel3D,
## SensorLabPanel3D, SpatialNote, etc.).
##
## Owns the shared spatial-kind contract, reusable bottom GrabBar/CloseOrb
## chrome (SpatialSurfaceChrome), and SpaceController snap/detach delegation so
## individual windows never reimplement surface snapping or bottom-bar chrome.

const SurfaceChromeScript := preload("res://scripts/ui/spatial_surface_chrome.gd")
const _WindowAudioScript := preload("res://scripts/audio/spatial_audio.gd")

var _surface_chrome: SurfaceChromeScript = null
var _cached_space_controller: Node = null

var _win_dragging: bool = false
var _win_drag_hand: int = -1
var _win_drag_via_pinch: bool = false
var _win_drag_direct: bool = false
var _win_drag_depth: float = 0.0
var _win_drag_offset: Vector3 = Vector3.ZERO
var _win_drag_start_pos: Vector3 = Vector3.ZERO


func get_spatial_kind() -> String:
	return "window"


func get_surface_chrome() -> SurfaceChromeScript:
	if _surface_chrome == null:
		_surface_chrome = SurfaceChromeScript.new()
	return _surface_chrome


func setup_window_chrome(
	local_pos: Vector3,
	bar_width: float,
	collider_width: float = -1.0,
	show_close_orb: bool = true
) -> Node3D:
	return get_surface_chrome().attach(self, local_pos, bar_width, collider_width, show_close_orb)


func is_window_dragging() -> bool:
	return _win_dragging


func release_window_drag(xr: Node) -> void:
	if _win_dragging and _win_drag_hand >= 0 and xr != null and is_instance_valid(xr):
		var release_fn := "release_pinch" if _win_drag_via_pinch else "release_grip"
		if xr.has_method(release_fn):
			xr.call(release_fn, _win_drag_hand, self)
	_win_dragging = false
	_win_drag_hand = -1
	_win_drag_via_pinch = false
	_win_drag_direct = false


## Shared 1-hand pinch + grip + direct/ray GrabBar drag helper used by all
## SpatialWindow3D subclasses so bare-hand pinch dragging works identically.
func update_chrome_and_window_drag(
	xr: Node,
	close_cb: Callable = Callable(),
	bar_margin_x: float = 0.016,
	bar_margin_y: float = 0.042,
	bar_margin_z: float = 0.055
) -> bool:
	var chrome := get_surface_chrome()
	if _win_dragging:
		var hold_fn := "is_trigger_pressed" if _win_drag_via_pinch else "is_grip_pressed"
		var held: bool = bool(xr.call(hold_fn, _win_drag_hand)) if xr.has_method(hold_fn) else false
		if not held:
			release_window_drag(xr)
		else:
			var moved := false
			if _win_drag_direct and xr.has_method("get_hand_grab_point"):
				var ginfo: Dictionary = xr.call("get_hand_grab_point", _win_drag_hand)
				if bool(ginfo.get("active", false)):
					var gp: Vector3 = ginfo.get("position", Vector3.ZERO) as Vector3
					if gp != Vector3.ZERO:
						global_position = gp + _win_drag_offset
						moved = true
			if not moved and xr.has_method("get_aim_origin") and xr.has_method("get_aim_direction"):
				var origin: Vector3 = xr.call("get_aim_origin", _win_drag_hand) as Vector3
				var dir: Vector3 = xr.call("get_aim_direction", _win_drag_hand) as Vector3
				if dir.length_squared() > 0.0001:
					global_position = origin + dir.normalized() * _win_drag_depth + _win_drag_offset
					moved = true
			if moved and is_inside_tree():
				var cam := get_viewport().get_camera_3d()
				if cam != null:
					var to_cam := cam.global_position - global_position
					if Vector2(to_cam.x, to_cam.z).length_squared() > 0.01:
						var target_yaw := atan2(to_cam.x, to_cam.z)
						rotation.y = lerp_angle(rotation.y, target_yaw, 0.14)
	else:
		for hand: int in [0, 1]:
			var can_pinch: bool = xr.has_method("can_claim_pinch_press") and bool(xr.call("can_claim_pinch_press", hand, self))
			var can_grip: bool = xr.has_method("can_claim_grip_press") and bool(xr.call("can_claim_grip_press", hand, self))
			if not can_pinch and not can_grip:
				continue
			var hit: Dictionary = chrome.hit_grab_bar(xr, hand, self, false, bar_margin_x, bar_margin_y, bar_margin_z)
			if hit.is_empty():
				continue
			var use_pinch := false
			var claimed := false
			if can_pinch and xr.has_method("claim_pinch"):
				claimed = bool(xr.call("claim_pinch", hand, self))
				use_pinch = claimed
			if not claimed and can_grip and xr.has_method("claim_grip"):
				claimed = bool(xr.call("claim_grip", hand, self))
				use_pinch = false
			if not claimed:
				continue
			var hit_pos: Vector3 = hit.get("position", global_position) as Vector3
			var origin: Vector3 = global_position
			if xr.has_method("get_aim_origin"):
				origin = xr.call("get_aim_origin", hand) as Vector3
			_win_dragging = true
			_win_drag_hand = hand
			_win_drag_via_pinch = use_pinch
			_win_drag_direct = bool(hit.get("direct", false))
			_win_drag_depth = maxf(origin.distance_to(hit_pos), 0.25)
			_win_drag_offset = global_position - hit_pos
			_win_drag_start_pos = global_position
			if is_inside_tree():
				_WindowAudioScript.play_grab(get_tree(), global_position)
			if xr.has_method("pulse_haptic"):
				xr.call("pulse_haptic", hand, 110.0, 0.22, 0.035)
			break
	var state: Dictionary = chrome.update_interaction(xr, self, _win_dragging, false)
	if bool(state.get("close_requested", false)) and close_cb.is_valid():
		close_cb.call()
	return _win_dragging


func get_space_controller() -> Node:
	if _cached_space_controller != null and is_instance_valid(_cached_space_controller):
		return _cached_space_controller
	if not is_inside_tree():
		return null
	_cached_space_controller = get_tree().get_first_node_in_group("space_controller")
	return _cached_space_controller


## Delegates wall/table magnetic snap evaluation to SpaceController when mounted,
## with a clean physics-raycast fallback for isolated headless tests.
func evaluate_space_wall_table_snap(
	origin: Vector3,
	dir: Vector3,
	target_pos: Vector3,
	capture_m: float = 0.10,
	wall_offset_m: float = 0.04,
	table_offset_m: float = 0.015
) -> Dictionary:
	var space_ctrl := get_space_controller()
	if space_ctrl != null and space_ctrl.has_method("evaluate_wall_table_snap"):
		var res_v: Variant = space_ctrl.call(
			"evaluate_wall_table_snap",
			get_world_3d(),
			origin,
			dir,
			target_pos,
			capture_m,
			wall_offset_m,
			table_offset_m
		)
		if res_v is Dictionary:
			return res_v as Dictionary
	return _fallback_wall_table_snap(origin, dir, target_pos, capture_m, wall_offset_m, table_offset_m)


func should_detach_locked_surface(
	target_pos: Vector3,
	locked_surface_pos: Vector3,
	locked_surface_normal: Vector3,
	locked_panel_pos: Vector3,
	locked_grab_dir: Vector3,
	locked_aim_dir: Vector3,
	current_aim_dir: Vector3,
	detach_m: float = 0.22,
	detach_angle_deg: float = 30.0
) -> bool:
	var space_ctrl := get_space_controller()
	if space_ctrl != null and space_ctrl.has_method("should_detach_surface"):
		return bool(space_ctrl.call(
			"should_detach_surface",
			target_pos,
			locked_surface_pos,
			locked_surface_normal,
			locked_panel_pos,
			locked_grab_dir,
			locked_aim_dir,
			current_aim_dir,
			detach_m,
			detach_angle_deg
		))
	var dist_from_plane: float = absf((target_pos - locked_surface_pos).dot(locked_surface_normal))
	if dist_from_plane > detach_m:
		return true
	if locked_aim_dir.length_squared() > 0.0001 and current_aim_dir.length_squared() > 0.0001:
		if locked_aim_dir.normalized().angle_to(current_aim_dir.normalized()) > deg_to_rad(detach_angle_deg):
			return true
	var dir_now: Vector3 = target_pos - locked_panel_pos
	var start_flat: Vector3 = locked_grab_dir - locked_surface_normal * locked_grab_dir.dot(locked_surface_normal)
	var now_flat: Vector3 = dir_now - locked_surface_normal * dir_now.dot(locked_surface_normal)
	if start_flat.length_squared() > 0.0004 and now_flat.length_squared() > 0.0004:
		if start_flat.normalized().angle_to(now_flat.normalized()) > deg_to_rad(detach_angle_deg):
			return true
	return false


func _fallback_wall_table_snap(
	origin: Vector3,
	dir: Vector3,
	target_pos: Vector3,
	capture_m: float,
	wall_offset_m: float,
	table_offset_m: float
) -> Dictionary:
	if dir.length_squared() <= 0.0001 or get_world_3d() == null:
		return {"matched": false}
	var room_q := PhysicsRayQueryParameters3D.create(origin, target_pos + dir.normalized() * 0.06, 0x0001)
	room_q.collide_with_bodies = true
	room_q.collide_with_areas = false
	var room_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(room_q)
	if room_hit.is_empty():
		return {"matched": false}
	var hit_pos: Vector3 = room_hit["position"] as Vector3
	var hit_normal: Vector3 = (room_hit["normal"] as Vector3).normalized()
	var is_wall: bool = absf(hit_normal.y) <= 0.5 and (hit_normal.x * hit_normal.x + hit_normal.z * hit_normal.z) > 0.01
	var is_table: bool = hit_normal.y >= 0.85
	var plane_distance: float = absf((target_pos - hit_pos).dot(hit_normal))
	if not (is_wall or is_table) or plane_distance > capture_m:
		return {"matched": false}
	var offset: float = wall_offset_m if is_wall else table_offset_m
	return {
		"matched": true,
		"kind": "wall" if is_wall else "table",
		"hit_pos": hit_pos,
		"normal": hit_normal,
		"snap_pos": hit_pos + hit_normal * offset,
		"yaw": atan2(hit_normal.x, hit_normal.z) if is_wall else 0.0,
		"plane_distance": plane_distance,
	}

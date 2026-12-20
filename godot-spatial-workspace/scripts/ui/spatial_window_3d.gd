class_name SpatialWindow3D
extends Node3D
## Base class for visionOS-model 2D Windows (SpatialPanel3D, SpatialWebPanel3D,
## SensorLabPanel3D, SpatialNote, etc.).
##
## Owns the shared spatial-kind contract, reusable bottom GrabBar/CloseOrb
## chrome (SpatialSurfaceChrome), and SpaceController snap/detach delegation so
## individual windows never reimplement surface snapping or bottom-bar chrome.

const SurfaceChromeScript := preload("res://scripts/ui/spatial_surface_chrome.gd")

var _surface_chrome: SurfaceChromeScript = null
var _cached_space_controller: Node = null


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

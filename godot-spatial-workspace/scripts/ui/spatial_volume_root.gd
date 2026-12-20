class_name SpatialVolumeRoot
extends Node3D
## Base class for visionOS-model bounded 3D Volumes (SpatialVolume3D,
## LauncherVolume, ThinkingOrb, DocumentCarousel3D, IdeaGraph3D, etc.).
##
## Centralizes the spatial-kind contract, shared visionOS bottom GrabBar +
## CloseOrb chrome (SpatialSurfaceChrome), and tabletop snapping via
## SpaceController so every 3D volume moves and closes consistently.

const SurfaceChromeScript := preload("res://scripts/ui/spatial_surface_chrome.gd")

var _surface_chrome: SurfaceChromeScript = null
var _cached_space_controller: Node = null


func get_spatial_kind() -> String:
	return "volume"


func get_surface_chrome() -> SurfaceChromeScript:
	if _surface_chrome == null:
		_surface_chrome = SurfaceChromeScript.new()
	return _surface_chrome


func setup_volume_chrome(
	local_pos: Vector3,
	bar_width: float = 0.24,
	collider_width: float = -1.0,
	show_close_orb: bool = true,
	bar_radius: float = 0.007,
	close_offset_x: float = 0.042
) -> Node3D:
	return get_surface_chrome().attach(
		self,
		local_pos,
		bar_width,
		collider_width,
		show_close_orb,
		bar_radius,
		close_offset_x
	)


func get_space_controller() -> Node:
	if _cached_space_controller != null and is_instance_valid(_cached_space_controller):
		return _cached_space_controller
	if not is_inside_tree():
		return null
	_cached_space_controller = get_tree().get_first_node_in_group("space_controller")
	return _cached_space_controller


## Delegates tabletop raycast snapping to SpaceController (single owner of
## surface snapping), falling back cleanly when running in isolated tests.
func evaluate_space_tabletop_snap(
	base_origin: Vector3,
	max_drop_m: float = 6.0,
	clearance_m: float = 0.012,
	normal_threshold: float = 0.85
) -> Dictionary:
	var space_ctrl := get_space_controller()
	if space_ctrl != null and space_ctrl.has_method("evaluate_tabletop_snap"):
		var res_v: Variant = space_ctrl.call(
			"evaluate_tabletop_snap",
			get_world_3d(),
			base_origin,
			max_drop_m,
			clearance_m,
			normal_threshold
		)
		if res_v is Dictionary:
			return res_v as Dictionary
	if get_world_3d() == null:
		return {"matched": false}
	var query := PhysicsRayQueryParameters3D.create(base_origin, base_origin + Vector3.DOWN * max_drop_m, 0x0001)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {"matched": false}
	var hit_normal: Vector3 = (hit["normal"] as Vector3).normalized()
	if hit_normal.y < normal_threshold:
		return {"matched": false}
	var hit_pos: Vector3 = hit["position"] as Vector3
	var basis_out: Basis = Basis.IDENTITY
	if hit_normal.y < 0.9995:
		basis_out = Basis(Quaternion(Vector3.UP, hit_normal))
	return {
		"matched": true,
		"hit_pos": hit_pos,
		"normal": hit_normal,
		"target_base": hit_pos + hit_normal * clearance_m,
		"preview_transform": Transform3D(basis_out, hit_pos + hit_normal * 0.004),
	}

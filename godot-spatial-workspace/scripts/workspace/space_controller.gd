class_name SpatialSpaceController
extends Node
## Owns the "Space" layer of the visionOS model: Shared Space vs Full Space,
## the room scan lifecycle (mesh/planes/semantics), single-owner surface
## snapping for Windows & Volumes, and surface anchors.
##
## It is a thin facade over SpatialEnvironment + PicoSpatialMeshManager so the
## rest of the workspace talks to one concept instead of scattering scan, snap,
## and anchor logic across panels, volumes and the workspace.

signal space_mode_changed(mode: String)
signal scan_state_changed(state: String, coverage: float)
signal surface_snapped(node_name: String, surface_kind: String, world_pos: Vector3)

enum SpaceMode { SHARED_SPACE, FULL_SPACE }

const ROOM_COLLISION_MASK := 0x0001
const DEFAULT_SNAP_CAPTURE_M := 0.10
const DEFAULT_SNAP_DETACH_M := 0.22
const DEFAULT_SNAP_DETACH_ANGLE_DEG := 30.0
const DEFAULT_WALL_OFFSET_M := 0.04
const DEFAULT_TABLE_OFFSET_M := 0.015
const DEFAULT_TABLETOP_NORMAL_THRESHOLD := 0.85

var mode: SpaceMode = SpaceMode.SHARED_SPACE
var _workspace: Node = null
var _xr_manager: Node = null


func _ready() -> void:
	if not is_in_group("space_controller"):
		add_to_group("space_controller")


func setup(workspace: Node, xr_manager: Node) -> void:
	_workspace = workspace
	_xr_manager = xr_manager
	if not is_in_group("space_controller"):
		add_to_group("space_controller")


func get_mode_name() -> String:
	return "shared" if mode == SpaceMode.SHARED_SPACE else "full"


func is_shared_space() -> bool:
	return mode == SpaceMode.SHARED_SPACE


func is_full_space() -> bool:
	return mode == SpaceMode.FULL_SPACE


## Switches between Shared Space (MR passthrough) and Full Space (immersive).
func set_mode(new_mode: SpaceMode) -> bool:
	if new_mode == mode:
		return true
	var want_passthrough: bool = new_mode == SpaceMode.SHARED_SPACE
	if _xr_manager != null and _xr_manager.has_method("set_passthrough"):
		if _xr_manager.is_session_active() if _xr_manager.has_method("is_session_active") else true:
			_xr_manager.call("set_passthrough", want_passthrough)
		# When the XR runtime is absent (desktop/demo) keep the mode state anyway.
	mode = new_mode
	space_mode_changed.emit(get_mode_name())
	return true


func toggle_mode() -> bool:
	return set_mode(SpaceMode.FULL_SPACE if mode == SpaceMode.SHARED_SPACE else SpaceMode.SHARED_SPACE)


# --- Environment access -----------------------------------------------------

func get_environment() -> Node3D:
	if _workspace != null and _workspace.has_method("_get_spatial_environment"):
		var env_v: Variant = _workspace.call("_get_spatial_environment")
		if env_v is Node3D and is_instance_valid(env_v as Node3D):
			return env_v as Node3D
	var env := get_tree().get_first_node_in_group("spatial_environment") as Node3D if is_inside_tree() else null
	return env


func get_mesh_manager() -> Node3D:
	if _workspace != null and _workspace.has_method("_get_pico_mesh_manager"):
		var mgr_v: Variant = _workspace.call("_get_pico_mesh_manager")
		if mgr_v is Node3D and is_instance_valid(mgr_v as Node3D):
			return mgr_v as Node3D
	return null


# --- Scan lifecycle ---------------------------------------------------------

func start_scan(duration_sec: float = -1.0) -> Dictionary:
	var mesh := get_mesh_manager()
	if mesh == null or not mesh.has_method("start_quick_scan"):
		return {"ok": false, "scan_state": "unavailable", "duration_sec": duration_sec}
	var duration: float = duration_sec
	if duration < 0.0:
		duration = 10.0
		if _workspace != null and _workspace.has_method("get_settings_manager"):
			var smgr: Variant = _workspace.call("get_settings_manager")
			if smgr != null and smgr.has_method("get_all_rules"):
				var rules: Dictionary = smgr.call("get_all_rules")
				var raw: Variant = rules.get("mesh_auto_freeze_sec", 10.0)
				if raw is float or raw is int:
					duration = float(raw)
	if duration <= 0.0:
		duration = 10.0
	mesh.call("start_quick_scan", duration)
	var state: String = str(mesh.call("get_scan_state")) if mesh.has_method("get_scan_state") else "scanning"
	scan_state_changed.emit(state, get_scan_coverage())
	return {"ok": state != "degraded", "duration_sec": duration, "scan_state": state}


func freeze_scan() -> Dictionary:
	var mesh := get_mesh_manager()
	if mesh == null or not mesh.has_method("freeze_scanning"):
		return {"ok": false, "scan_state": "unavailable", "coverage_ratio": 0.0}
	mesh.call("freeze_scanning")
	var state: String = str(mesh.call("get_scan_state")) if mesh.has_method("get_scan_state") else ""
	var coverage: float = get_scan_coverage()
	scan_state_changed.emit(state, coverage)
	return {"ok": state != "degraded", "scan_state": state, "coverage_ratio": coverage}


func get_scan_state() -> String:
	var mesh := get_mesh_manager()
	if mesh != null and mesh.has_method("get_scan_state"):
		return str(mesh.call("get_scan_state"))
	return "unavailable"


func get_scan_coverage() -> float:
	var mesh := get_mesh_manager()
	if mesh != null and mesh.has_method("get_scan_coverage"):
		var raw: Variant = mesh.call("get_scan_coverage")
		if raw is float or raw is int:
			return float(raw)
	return 0.0


# --- Single-owner surface snapping ------------------------------------------

## Evaluates magnetic wall/table snapping for Windows (SpatialWindow3D /
## SpatialPanel3D / SpatialNote). First tests the room physics layer (0x0001),
## then falls back to semantic surfaces registered in SpatialEnvironment.
func evaluate_wall_table_snap(
	world: World3D,
	origin: Vector3,
	dir: Vector3,
	target_pos: Vector3,
	capture_m: float = DEFAULT_SNAP_CAPTURE_M,
	wall_offset_m: float = DEFAULT_WALL_OFFSET_M,
	table_offset_m: float = DEFAULT_TABLE_OFFSET_M
) -> Dictionary:
	if world != null and dir.length_squared() > 0.0001:
		var room_q := PhysicsRayQueryParameters3D.create(origin, target_pos + dir.normalized() * 0.06, ROOM_COLLISION_MASK)
		room_q.collide_with_bodies = true
		room_q.collide_with_areas = false
		var room_hit: Dictionary = world.direct_space_state.intersect_ray(room_q)
		if not room_hit.is_empty():
			var hit_pos: Vector3 = room_hit["position"] as Vector3
			var hit_normal: Vector3 = (room_hit["normal"] as Vector3).normalized()
			var classified := classify_snap_plane(hit_pos, hit_normal, target_pos, capture_m, wall_offset_m, table_offset_m)
			if bool(classified.get("matched", false)):
				return classified
	# Semantic surface fallback when physics mesh has a gap.
	var nearest: Dictionary = find_nearest_surface(target_pos, capture_m * 1.25, "")
	if not nearest.is_empty():
		var s_pos: Variant = nearest.get("position", null)
		var s_normal: Variant = nearest.get("normal", null)
		if s_pos is Vector3 and s_normal is Vector3:
			var classified_sem := classify_snap_plane(
				s_pos as Vector3,
				(s_normal as Vector3).normalized(),
				target_pos,
				capture_m,
				wall_offset_m,
				table_offset_m
			)
			if bool(classified_sem.get("matched", false)):
				return classified_sem
	return {"matched": false}


## Pure geometric wall/table classifier so unit tests can validate snap math
## without needing a physics world.
static func classify_snap_plane(
	hit_pos: Vector3,
	hit_normal: Vector3,
	target_pos: Vector3,
	capture_m: float = DEFAULT_SNAP_CAPTURE_M,
	wall_offset_m: float = DEFAULT_WALL_OFFSET_M,
	table_offset_m: float = DEFAULT_TABLE_OFFSET_M
) -> Dictionary:
	var n: Vector3 = hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else Vector3.UP
	var is_wall: bool = absf(n.y) <= 0.5 and (n.x * n.x + n.z * n.z) > 0.01
	var is_table: bool = n.y >= DEFAULT_TABLETOP_NORMAL_THRESHOLD
	var plane_distance: float = absf((target_pos - hit_pos).dot(n))
	if not (is_wall or is_table) or plane_distance > capture_m:
		return {"matched": false, "plane_distance": plane_distance}
	var snap_offset: float = wall_offset_m if is_wall else table_offset_m
	return {
		"matched": true,
		"kind": "wall" if is_wall else "table",
		"hit_pos": hit_pos,
		"normal": n,
		"snap_pos": hit_pos + n * snap_offset,
		"yaw": atan2(n.x, n.z) if is_wall else 0.0,
		"plane_distance": plane_distance,
	}


## Pure hysteresis check for detaching a locked Window from its wall/table.
static func should_detach_surface(
	target_pos: Vector3,
	locked_surface_pos: Vector3,
	locked_surface_normal: Vector3,
	locked_panel_pos: Vector3,
	locked_grab_dir: Vector3,
	locked_aim_dir: Vector3,
	current_aim_dir: Vector3,
	detach_m: float = DEFAULT_SNAP_DETACH_M,
	detach_angle_deg: float = DEFAULT_SNAP_DETACH_ANGLE_DEG
) -> bool:
	var dist_from_plane: float = absf((target_pos - locked_surface_pos).dot(locked_surface_normal))
	if dist_from_plane > detach_m:
		return true
	if locked_aim_dir.length_squared() > 0.0001 and current_aim_dir.length_squared() > 0.0001:
		var aim_angle: float = locked_aim_dir.normalized().angle_to(current_aim_dir.normalized())
		if aim_angle > deg_to_rad(detach_angle_deg):
			return true
	var dir_now: Vector3 = target_pos - locked_panel_pos
	var start_flat: Vector3 = locked_grab_dir - locked_surface_normal * locked_grab_dir.dot(locked_surface_normal)
	var now_flat: Vector3 = dir_now - locked_surface_normal * dir_now.dot(locked_surface_normal)
	if start_flat.length_squared() > 0.0004 and now_flat.length_squared() > 0.0004:
		var angle: float = start_flat.normalized().angle_to(now_flat.normalized())
		if angle > deg_to_rad(detach_angle_deg):
			return true
	return false


## Evaluates downward tabletop/floor snapping for Volumes (SpatialVolumeRoot /
## SpatialVolume3D). Returns match info + preview disc transform.
func evaluate_tabletop_snap(
	world: World3D,
	base_origin: Vector3,
	max_drop_m: float = 6.0,
	clearance_m: float = 0.012,
	normal_threshold: float = DEFAULT_TABLETOP_NORMAL_THRESHOLD
) -> Dictionary:
	if world == null:
		return {"matched": false}
	var query := PhysicsRayQueryParameters3D.create(base_origin, base_origin + Vector3.DOWN * max_drop_m, ROOM_COLLISION_MASK)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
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


func notify_surface_snapped(node_name: String, surface_kind: String, world_pos: Vector3) -> void:
	surface_snapped.emit(node_name, surface_kind, world_pos)


# --- Surfaces, semantics and anchors ---------------------------------------

func get_semantic_surfaces() -> Array:
	var env := get_environment()
	if env != null and env.has_method("get_semantic_surfaces"):
		var res: Variant = env.call("get_semantic_surfaces")
		if res is Array:
			return res as Array
	return []


func find_nearest_surface(point: Vector3, max_distance: float = 2.0, kind: String = "") -> Dictionary:
	var env := get_environment()
	if env != null and env.has_method("find_nearest_surface"):
		var res: Variant = env.call("find_nearest_surface", point, kind, max_distance)
		if res is Dictionary:
			return res as Dictionary
	return {}


func save_anchors(anchors: Dictionary) -> bool:
	var env := get_environment()
	if env == null or not env.has_method("save_surface_anchors"):
		return false
	return bool(env.call("save_surface_anchors", anchors))


func load_anchors() -> Dictionary:
	var env := get_environment()
	if env == null or not env.has_method("load_surface_anchors"):
		return {}
	var res: Variant = env.call("load_surface_anchors")
	return res as Dictionary if res is Dictionary else {}


func probe_anchor_extensions() -> Dictionary:
	var env := get_environment()
	if env != null and env.has_method("probe_anchor_extensions"):
		var res: Variant = env.call("probe_anchor_extensions")
		if res is Dictionary:
			return res as Dictionary
	return {}


func get_status() -> Dictionary:
	return {
		"mode": get_mode_name(),
		"scan_state": get_scan_state(),
		"coverage": get_scan_coverage(),
		"surfaces": get_semantic_surfaces().size(),
		"anchors": load_anchors().size(),
		"demo": bool(get_environment().call("is_demo_mode")) if get_environment() != null and get_environment().has_method("is_demo_mode") else false,
	}

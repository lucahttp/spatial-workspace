class_name SpatialSpaceController
extends Node
## Owns the “Space” layer of the visionOS model: Shared Space vs Full Space,
## the room scan lifecycle (mesh/planes/semantics) and surface anchors.
##
## It is a thin facade over SpatialEnvironment + PicoSpatialMeshManager so the
## rest of the workspace talks to one concept instead of scattering scan and
## anchor logic across panels, volumes and the workspace.

signal space_mode_changed(mode: String)
signal scan_state_changed(state: String, coverage: float)

enum SpaceMode { SHARED_SPACE, FULL_SPACE }

var mode: SpaceMode = SpaceMode.SHARED_SPACE
var _workspace: Node = null
var _xr_manager: Node = null


func setup(workspace: Node, xr_manager: Node) -> void:
	_workspace = workspace
	_xr_manager = xr_manager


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
		var res: Variant = env.call("find_nearest_surface", point, max_distance, kind)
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

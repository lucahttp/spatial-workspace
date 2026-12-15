class_name PicoSpatialMeshManager
extends Node3D
## Manages live in-app PICO 4 Ultra Spatial Mesh chunks (`XR_BD_spatial_mesh`)
## via the `pico_openxr_spatial` GDExtension without requiring a prior
## Room Capture step.
##
## Intentionally avoids static type annotations to `OpenXRBdSpatialSensingExtension`
## so Desktop, Meta Quest, and visionOS builds parse cleanly when the PICO
## extension is not loaded.
##
## The live path never rebuilds the scene on the main thread in bursts: block
## updates are queued, sorted by camera distance and applied under a strict
## per-frame budget (<= 2 ms, at most 2 blocks per frame). Collision starts as a
## cheap `BoxShape3D` proxy while scanning and is upgraded to a
## `ConcavePolygonShape3D` only after the scan is frozen, one block per frame.

signal mesh_started()
signal first_mesh_received()
signal snapshot_updated(total_blocks: int, updated_blocks: int, removed_blocks: int)
signal error_reported(message: String)

enum VisualMode {
	OCCLUSION = 0,
	SEMANTIC_DEBUG = 1,
	RESKIN = 2,
}

## Lifecycle of the live room scan.
enum ScanState {
	IDLE,
	SCANNING,
	FROZEN,
	PARTIAL,
	DEGRADED,
}

const SPATIAL_DATA_PERMISSION := "com.picovr.permission.SPATIAL_DATA"

# --- Frame budgets & quick-scan policy -------------------------------------
## Wall-clock budget for mesh block application per frame.
const FRAME_MESH_BUDGET_MS := 2.0
## Hard cap of mesh blocks rebuilt in a single frame.
const MAX_BLOCKS_PER_FRAME := 2
## Blocks above this triangle count never get a concave collision shape.
const MAX_COLLISION_TRIS := 5000
## Only blocks closer than this (metres, to the active camera) get real colliders.
const MAX_COLLISION_DIST_M := 1.5
## Mesh query cadence while actively scanning.
const DEFAULT_SCAN_QUERY_INTERVAL_MS := 300
## Mesh query cadence once the room is frozen.
const DEFAULT_IDLE_QUERY_INTERVAL_MS := 500
## Coverage at which a running scan freezes automatically.
const AUTO_FREEZE_COVERAGE := 0.70
## Minimum room blocks expected by `get_scan_coverage()`.
const SCAN_TARGET_BLOCKS := 12
## LOD forced while quick scanning (LOD_COARSE = 80 tris/m²).
const SCAN_QUICK_LOD := 0
## Wall-clock budget for the deferred concave collision build.
const COLLISION_FRAME_BUDGET_MS := 1.5
## Vertex inflation (metres) of the occlusion shader to kill Z-fighting.
const OCCLUSION_INFLATE_M := 0.012

## Offline demo generator. It replaces the PICO extension with a procedural
## semantic room so the whole pipeline can be exercised on a Desktop build.
const DemoSimulator := preload("res://scripts/spatial_ai/spatial_demo_simulator.gd")

@export var visual_mode: VisualMode = VisualMode.OCCLUSION
@export_range(0, 2, 1) var mesh_lod: int = 0
@export var enable_semantics: bool = true
@export var align_semantic_with_vertex: bool = true
@export var enable_collision: bool = true
@export var keep_out_of_range_blocks: bool = false
## Live scanning starts on explicit intent (`start_quick_scan`, panel button or
## the demo room), never on session boot.
@export var auto_start: bool = false
@export var reskin_material: Material = null

var _ext: Object = null
var _blocks: Dictionary = {}
var _material_occlusion: ShaderMaterial = null
var _material_semantic: ShaderMaterial = null
var _material_reskin_fallback: ShaderMaterial = null
var _start_requested := false
var _mesh_active := false
var _first_mesh_emitted := false
var _waiting_for_permission := false
var _retry_timer: Timer = null
var _demo_mode := false
var _scan_state: ScanState = ScanState.IDLE
var _scan_timer: Timer = null
var _pending_mesh_queue: Dictionary = {}
var _pending_collision_queue: Dictionary = {}
var _mesh_signature_cache: Dictionary = {}
var _last_mesh_ms := 0.0
var _last_collision_ms := 0.0
var _peak_frame_ms := 0.0


func _ready() -> void:
	_build_materials()
	if _demo_mode:
		start_demo_mesh()
		return
	if not Engine.has_singleton("OpenXRBdSpatialSensingExtension"):
		return
	_ext = Engine.get_singleton("OpenXRBdSpatialSensingExtension")
	if _ext == null:
		return

	_ext.call("set_keep_out_of_range_blocks", keep_out_of_range_blocks)
	_connect_extension_signals()

	if _ext.call("is_session_ready"):
		_on_xr_session_ready()


func _exit_tree() -> void:
	if _ext != null:
		_disconnect_extension_signals()
		if _mesh_active:
			_ext.call("stop_spatial_mesh")
			_mesh_active = false
	_stop_scan_timer()
	_pending_mesh_queue.clear()
	_pending_collision_queue.clear()


func _process(_delta: float) -> void:
	if _demo_mode:
		return
	_process_mesh_queue()
	_process_collision_queue()
	if _scan_state == ScanState.SCANNING and get_scan_coverage() >= AUTO_FREEZE_COVERAGE:
		freeze_scanning()


func is_supported() -> bool:
	if _demo_mode:
		return true
	return _ext != null and bool(_ext.call("is_spatial_mesh_supported"))


## True when the manager serves the procedural demo room instead of the live
## PICO spatial mesh.
func is_demo_mode() -> bool:
	return _demo_mode


## Switches the manager between the live PICO mesh and the offline demo room.
func set_demo_mode(enabled: bool) -> void:
	if _demo_mode == enabled:
		return
	_demo_mode = enabled
	if _demo_mode:
		if _ext != null and (_mesh_active or _start_requested):
			_ext.call("stop_spatial_mesh")
		_mesh_active = false
		_start_requested = false
		clear_meshes()
		mesh_lod = SCAN_QUICK_LOD
		visual_mode = VisualMode.SEMANTIC_DEBUG
		start_demo_mesh()
	else:
		clear_meshes()
		_mesh_active = false
		_start_requested = false
		_scan_state = ScanState.IDLE
		visual_mode = VisualMode.OCCLUSION
		if _ext != null and auto_start and is_supported():
			_try_start_spatial_mesh()


## Builds the procedural demo room and feeds it through the regular block
## pipeline, so the resulting scene graph is identical to a live capture.
## The demo blocks are applied synchronously: tests and the demo tour rely on
## the scene tree containing every block right after this call returns.
func start_demo_mesh(lod: int = -1) -> void:
	if not _demo_mode:
		return
	if lod >= 0:
		mesh_lod = clampi(lod, 0, 2)
	_stop_scan_timer()
	clear_meshes()
	var blocks: Array[Dictionary] = DemoSimulator.generate_demo_mesh_blocks(mesh_lod)
	for i in range(blocks.size()):
		var block: Dictionary = blocks[i]
		_on_mesh_block_updated(String(block["uuid"]), block)
	_mesh_active = true
	_scan_state = ScanState.FROZEN if _has_sufficient_blocks() else ScanState.PARTIAL
	mesh_started.emit()
	snapshot_updated.emit(blocks.size(), blocks.size(), 0)


## Removes the procedural demo room.
func stop_demo_mesh() -> void:
	if not _demo_mode:
		return
	clear_meshes()
	_mesh_active = false
	_scan_state = ScanState.IDLE


func is_active() -> bool:
	return _mesh_active and not _blocks.is_empty()


func has_mesh_blocks() -> bool:
	return not _blocks.is_empty()


func get_visual_mode() -> VisualMode:
	return visual_mode


func get_lod() -> int:
	return mesh_lod


func is_scanning_active() -> bool:
	return _mesh_active


## `"idle"`, `"scanning"`, `"frozen"`, `"partial"` or `"degraded"`.
func get_scan_state() -> String:
	match _scan_state:
		ScanState.SCANNING:
			return "scanning"
		ScanState.FROZEN:
			return "frozen"
		ScanState.PARTIAL:
			return "partial"
		ScanState.DEGRADED:
			return "degraded"
		_:
			return "idle"


## Room coverage in the `0.0 .. 1.0` range: active blocks against the ~12 block
## target plus presence of floor, walls and a table.
func get_scan_coverage() -> float:
	var room_blocks := 0
	var has_floor := false
	var has_walls := false
	var has_table := false
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		if bool(entry.get("is_human", false)):
			continue
		room_blocks += 1
		var label := String(entry.get("dominant_semantic_name", "")).to_lower()
		if label.contains("floor"):
			has_floor = true
		if label.contains("wall"):
			has_walls = true
		if label.contains("table"):
			has_table = true
	var presence := 0.0
	if has_floor:
		presence += 1.0
	if has_walls:
		presence += 1.0
	if has_table:
		presence += 1.0
	presence /= 3.0
	var count_ratio := clampf(float(room_blocks) / float(SCAN_TARGET_BLOCKS), 0.0, 1.0)
	return clampf(count_ratio * 0.8 + presence * 0.2, 0.0, 1.0)


## Starts a guided quick scan: LOD_COARSE, 300 ms queries, cheap box colliders
## and an automatic freeze after `duration_sec` (or sooner when coverage >= 70%).
func start_quick_scan(duration_sec: float = 10.0) -> void:
	if _demo_mode:
		start_demo_mesh(SCAN_QUICK_LOD)
		return
	if _ext == null:
		_scan_state = ScanState.DEGRADED
		return
	mesh_lod = SCAN_QUICK_LOD
	_pending_collision_queue.clear()
	set_query_interval_ms(DEFAULT_SCAN_QUERY_INTERVAL_MS)
	_ext.call("set_keep_out_of_range_blocks", keep_out_of_range_blocks)
	_start_requested = false
	_scan_state = ScanState.SCANNING
	_try_start_spatial_mesh()
	_start_scan_timer(duration_sec)


## Sets the minimum interval between PICO mesh queries, when the extension is
## loaded. It is a no-op on Desktop.
func set_query_interval_ms(ms: int) -> void:
	if _ext == null:
		return
	_ext.call("set_min_query_interval_ms", clampi(ms, 16, 5000))


func set_lod(lod: int) -> void:
	var clamped := clampi(lod, 0, 2)
	if clamped == mesh_lod and _mesh_active:
		return
	mesh_lod = clamped
	if _demo_mode:
		start_demo_mesh()
		return
	if _ext != null and is_supported() and (_mesh_active or _start_requested):
		_ext.call("stop_spatial_mesh")
		_mesh_active = false
		_start_requested = false
		_try_start_spatial_mesh()


func start_scanning() -> void:
	if _demo_mode:
		start_demo_mesh()
		return
	if _ext == null or not is_supported():
		return
	_start_requested = false
	_scan_state = ScanState.SCANNING
	_try_start_spatial_mesh()


func set_visual_mode(mode: VisualMode) -> void:
	visual_mode = mode
	var mat := _get_active_material()
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		var mesh_inst: MeshInstance3D = entry["mesh_instance"]
		if is_instance_valid(mesh_inst):
			mesh_inst.material_override = mat
		_apply_block_visibility(entry, bool(entry.get("is_human", false)))


## Freezes the live scan: stops the provider, keeps out-of-range blocks, drops
## the query cadence to the idle interval and defers real colliders to the
## frame budget queue.
func freeze_scanning() -> void:
	_stop_scan_timer()
	if _demo_mode:
		_scan_state = ScanState.FROZEN if _has_sufficient_blocks() else ScanState.PARTIAL
		return
	if _ext != null:
		_ext.call("set_keep_out_of_range_blocks", true)
		_ext.call("stop_spatial_mesh")
		set_query_interval_ms(DEFAULT_IDLE_QUERY_INTERVAL_MS)
	_mesh_active = false
	_start_requested = false
	_scan_state = ScanState.FROZEN if _has_sufficient_blocks() else ScanState.PARTIAL
	_queue_frozen_collisions()


func resume_scanning() -> void:
	if _demo_mode:
		start_demo_mesh()
		return
	if _ext == null:
		return
	_pending_collision_queue.clear()
	set_query_interval_ms(DEFAULT_SCAN_QUERY_INTERVAL_MS)
	_ext.call("set_keep_out_of_range_blocks", keep_out_of_range_blocks)
	_start_requested = false
	_scan_state = ScanState.SCANNING
	_try_start_spatial_mesh()


func clear_meshes() -> void:
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		var root_node: Node3D = entry["root"]
		if is_instance_valid(root_node):
			root_node.queue_free()
	_blocks.clear()
	_pending_mesh_queue.clear()
	_pending_collision_queue.clear()
	_mesh_signature_cache.clear()
	_first_mesh_emitted = false
	if _ext != null and not _demo_mode:
		_ext.call("clear_mesh_cache")


func trigger_room_capture() -> bool:
	if _demo_mode:
		return true
	if _ext == null or not bool(_ext.call("is_spatial_scene_supported")):
		return false
	if int(_ext.call("get_scene_provider_state")) != 1:
		_ext.call("start_spatial_scene")
	return bool(_ext.call("request_scene_capture"))


func get_mesh_blocks_snapshot() -> Array[Dictionary]:
	var snapshot: Array[Dictionary] = []
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		var root_node: Node3D = entry.get("root", null)
		var mesh_inst: MeshInstance3D = entry.get("mesh_instance", null)
		if not is_instance_valid(root_node) or not is_instance_valid(mesh_inst) or mesh_inst.mesh == null:
			continue
		snapshot.append({
			"uuid": String(uuid),
			"transform": root_node.transform,
			"mesh": mesh_inst.mesh,
			"dominant_semantic_name": String(entry.get("dominant_semantic_name", "unknown")),
			"vertex_count": int(entry.get("vertex_count", 0)),
			"triangle_count": int(entry.get("triangle_count", 0)),
		})
	return snapshot


func get_stats() -> Dictionary:
	var verts := 0
	var tris := 0
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		verts += int(entry.get("vertex_count", 0))
		tris += int(entry.get("triangle_count", 0))
	var diag: Dictionary = {}
	if _ext != null:
		diag = _ext.call("get_diagnostics")
	return {
		"active_blocks": _blocks.size(),
		"vertices": verts,
		"triangles": tris,
		"mesh_active": _mesh_active,
		"extension": diag,
		"demo_mode": _demo_mode,
		"last_mesh_ms": _last_mesh_ms,
		"last_collision_ms": _last_collision_ms,
		"peak_frame_ms": _peak_frame_ms,
		"queued_blocks": _pending_mesh_queue.size(),
		"pending_collisions": _pending_collision_queue.size(),
		"scan_state": get_scan_state(),
		"coverage_ratio": get_scan_coverage(),
	}


func _connect_extension_signals() -> void:
	if not _ext.is_connected("session_ready", _on_xr_session_ready):
		_ext.connect("session_ready", _on_xr_session_ready)
	if not _ext.is_connected("provider_started", _on_provider_started):
		_ext.connect("provider_started", _on_provider_started)
	if not _ext.is_connected("mesh_block_updated", _on_ext_mesh_block_updated):
		_ext.connect("mesh_block_updated", _on_ext_mesh_block_updated)
	if not _ext.is_connected("mesh_block_removed", _on_ext_mesh_block_removed):
		_ext.connect("mesh_block_removed", _on_ext_mesh_block_removed)
	if not _ext.is_connected("mesh_snapshot_completed", _on_ext_mesh_snapshot_completed):
		_ext.connect("mesh_snapshot_completed", _on_ext_mesh_snapshot_completed)


func _disconnect_extension_signals() -> void:
	if _ext.is_connected("session_ready", _on_xr_session_ready):
		_ext.disconnect("session_ready", _on_xr_session_ready)
	if _ext.is_connected("provider_started", _on_provider_started):
		_ext.disconnect("provider_started", _on_provider_started)
	if _ext.is_connected("mesh_block_updated", _on_ext_mesh_block_updated):
		_ext.disconnect("mesh_block_updated", _on_ext_mesh_block_updated)
	if _ext.is_connected("mesh_block_removed", _on_ext_mesh_block_removed):
		_ext.disconnect("mesh_block_removed", _on_ext_mesh_block_removed)
	if _ext.is_connected("mesh_snapshot_completed", _on_ext_mesh_snapshot_completed):
		_ext.disconnect("mesh_snapshot_completed", _on_ext_mesh_snapshot_completed)


func _on_ext_mesh_block_updated(uuid: String, block_data: Dictionary) -> void:
	if _demo_mode:
		return
	if not _mesh_block_changed(uuid, block_data):
		return
	# Never rebuild the scene graph on the extension callback: the snapshot may
	# contain dozens of blocks and would blow the frame budget.
	_pending_mesh_queue[uuid] = block_data


func _on_ext_mesh_block_removed(uuid: String) -> void:
	if _demo_mode:
		return
	_on_mesh_block_removed(uuid)


func _on_ext_mesh_snapshot_completed(total_blocks: int, updated_blocks: int, removed_blocks: int) -> void:
	if _demo_mode:
		return
	_on_mesh_snapshot_completed(total_blocks, updated_blocks, removed_blocks)


func _on_xr_session_ready() -> void:
	if _demo_mode:
		return
	if auto_start and is_supported():
		set_query_interval_ms(DEFAULT_SCAN_QUERY_INTERVAL_MS)
		_try_start_spatial_mesh()
	else:
		set_query_interval_ms(DEFAULT_IDLE_QUERY_INTERVAL_MS)


func _try_start_spatial_mesh() -> void:
	if _ext == null or _start_requested:
		return
	if not is_supported():
		_scan_state = ScanState.DEGRADED
		return

	if OS.has_feature("android") and not _has_spatial_data_permission():
		_request_spatial_data_permission()
		return

	_start_requested = true
	var ok := bool(_ext.call("start_spatial_mesh", mesh_lod, enable_semantics, align_semantic_with_vertex))
	if not ok:
		_start_requested = false
		_scan_state = ScanState.DEGRADED
		var err_msg := String(_ext.call("get_last_error"))
		push_warning("PicoSpatialMeshManager: " + err_msg)
		error_reported.emit(err_msg)
	elif _scan_state != ScanState.FROZEN and _scan_state != ScanState.PARTIAL:
		_scan_state = ScanState.SCANNING


func _has_spatial_data_permission() -> bool:
	var granted := OS.get_granted_permissions()
	return SPATIAL_DATA_PERMISSION in granted


func _request_spatial_data_permission() -> void:
	if _waiting_for_permission:
		return
	_waiting_for_permission = true
	var tree := get_tree()
	if tree != null and tree.has_signal("on_request_permissions_result"):
		if not tree.is_connected("on_request_permissions_result", _on_android_permission_result):
			tree.connect("on_request_permissions_result", _on_android_permission_result)
	OS.request_permission(SPATIAL_DATA_PERMISSION)
	# Poll briefly in case the OS dialog completes without emitting the tree signal on custom runtimes.
	if _retry_timer == null:
		_retry_timer = Timer.new()
		_retry_timer.wait_time = 1.0
		_retry_timer.timeout.connect(_on_permission_poll_timeout)
		add_child(_retry_timer)
	_retry_timer.start()


func _on_android_permission_result(permission: String, granted: bool) -> void:
	if permission != SPATIAL_DATA_PERMISSION:
		return
	_waiting_for_permission = false
	if _retry_timer != null:
		_retry_timer.stop()
	if granted:
		_try_start_spatial_mesh()
	else:
		var msg := "User denied com.picovr.permission.SPATIAL_DATA; PICO live spatial mesh disabled."
		push_warning("PicoSpatialMeshManager: " + msg)
		_scan_state = ScanState.DEGRADED
		error_reported.emit(msg)


func _on_permission_poll_timeout() -> void:
	if _has_spatial_data_permission():
		_waiting_for_permission = false
		if _retry_timer != null:
			_retry_timer.stop()
		_try_start_spatial_mesh()


func _on_provider_started(provider_kind: String, success: bool, xr_result: int) -> void:
	if provider_kind != "mesh":
		return
	if success:
		_mesh_active = true
		if _scan_state != ScanState.FROZEN and _scan_state != ScanState.PARTIAL:
			_scan_state = ScanState.SCANNING
		mesh_started.emit()
	else:
		_start_requested = false
		_mesh_active = false
		_scan_state = ScanState.DEGRADED
		var msg := "Failed to start PICO mesh provider (XrResult=%d): %s" % [xr_result, String(_ext.call("get_last_error"))]
		push_warning("PicoSpatialMeshManager: " + msg)
		error_reported.emit(msg)


func _on_mesh_block_updated(uuid: String, block_data: Dictionary) -> void:
	var entry: Dictionary
	var mesh_instance: MeshInstance3D
	var body: StaticBody3D
	var collision: CollisionShape3D

	if _blocks.has(uuid):
		entry = _blocks[uuid]
		body = entry["root"]
		mesh_instance = entry["mesh_instance"]
		collision = entry["collision"]
	else:
		body = StaticBody3D.new()
		body.name = "MeshBlock_" + uuid.left(12)
		body.collision_layer = 1
		body.collision_mask = 0
		body.add_to_group("physical_room_mesh")
		mesh_instance = MeshInstance3D.new()
		mesh_instance.material_override = _get_active_material()
		collision = CollisionShape3D.new()
		body.add_child(mesh_instance)
		body.add_child(collision)
		add_child(body)

		entry = {
			"root": body,
			"mesh_instance": mesh_instance,
			"collision": collision,
		}
		_blocks[uuid] = entry

	if block_data.has("transform"):
		body.transform = block_data["transform"]

	var mesh: Mesh = block_data.get("mesh", null)
	if mesh != null:
		mesh_instance.mesh = mesh

	var semantic_name := String(block_data.get("dominant_semantic_name", "unknown"))
	var is_human := semantic_name.to_lower() == "human"
	entry["vertex_count"] = int(block_data.get("vertex_count", 0))
	entry["triangle_count"] = int(block_data.get("triangle_count", 0))
	entry["dominant_semantic_name"] = semantic_name
	entry["is_human"] = is_human
	entry["last_block_data"] = block_data

	_apply_block_collision(uuid, entry, block_data, is_human)
	_apply_block_visibility(entry, is_human)

	if not _first_mesh_emitted:
		_first_mesh_emitted = true
		first_mesh_received.emit()


func _on_mesh_block_removed(uuid: String) -> void:
	_pending_mesh_queue.erase(uuid)
	_pending_collision_queue.erase(uuid)
	_mesh_signature_cache.erase(uuid)
	if not _blocks.has(uuid):
		return
	var entry: Dictionary = _blocks[uuid]
	var root_node: Node3D = entry["root"]
	if is_instance_valid(root_node):
		root_node.queue_free()
	_blocks.erase(uuid)


func _on_mesh_snapshot_completed(total_blocks: int, updated_blocks: int, removed_blocks: int) -> void:
	snapshot_updated.emit(total_blocks, updated_blocks, removed_blocks)


# --- Budgeted frame queues -------------------------------------------------

func _process_mesh_queue() -> void:
	if _pending_mesh_queue.is_empty():
		return
	var cam_pos := _get_camera_position()
	var candidates: Array[Dictionary] = []
	for uuid in _pending_mesh_queue.keys():
		var block_data: Dictionary = _pending_mesh_queue[uuid]
		var block_pos := Vector3.ZERO
		var xf: Variant = block_data.get("transform", null)
		if xf is Transform3D:
			block_pos = (xf as Transform3D).origin
		candidates.append({
			"uuid": String(uuid),
			"dist": block_pos.distance_squared_to(cam_pos),
		})
	candidates.sort_custom(_sort_candidates_by_distance)

	var start_usec := Time.get_ticks_usec()
	var processed := 0
	for candidate in candidates:
		if processed >= MAX_BLOCKS_PER_FRAME:
			break
		var elapsed_ms := float(Time.get_ticks_usec() - start_usec) / 1000.0
		if processed > 0 and elapsed_ms > FRAME_MESH_BUDGET_MS:
			break
		var uuid := String(candidate.get("uuid", ""))
		if not _pending_mesh_queue.has(uuid):
			continue
		var data: Dictionary = _pending_mesh_queue[uuid]
		_pending_mesh_queue.erase(uuid)
		_on_mesh_block_updated(uuid, data)
		processed += 1

	_last_mesh_ms = float(Time.get_ticks_usec() - start_usec) / 1000.0
	_peak_frame_ms = maxf(_peak_frame_ms, _last_mesh_ms)


func _process_collision_queue() -> void:
	if _pending_collision_queue.is_empty():
		return
	if _scan_state != ScanState.FROZEN and _scan_state != ScanState.PARTIAL:
		return
	var uuid := String(_pending_collision_queue.keys()[0])
	var block_data: Dictionary = _pending_collision_queue[uuid]
	_pending_collision_queue.erase(uuid)
	var start_usec := Time.get_ticks_usec()
	_apply_concave_collision(uuid, block_data)
	_last_collision_ms = float(Time.get_ticks_usec() - start_usec) / 1000.0


func _sort_candidates_by_distance(a: Dictionary, b: Dictionary) -> bool:
	return float(a.get("dist", 0.0)) < float(b.get("dist", 0.0))


func _get_camera_position() -> Vector3:
	var viewport := get_viewport()
	if viewport != null:
		var camera := viewport.get_camera_3d()
		if camera != null and is_instance_valid(camera):
			return camera.global_position
	return Vector3.ZERO


# --- Block update signature & collision policy -----------------------------

func _mesh_block_changed(uuid: String, block_data: Dictionary) -> bool:
	var origin := Vector3.ZERO
	var xf: Variant = block_data.get("transform", null)
	if xf is Transform3D:
		origin = (xf as Transform3D).origin
	var last_update := int(block_data.get("last_update_time", 0))
	var vertex_count := int(block_data.get("vertex_count", 0))
	if _mesh_signature_cache.has(uuid):
		var previous: Dictionary = _mesh_signature_cache[uuid]
		var prev_origin: Vector3 = previous.get("origin", Vector3.ZERO)
		if int(previous.get("last_update_time", -1)) == last_update \
				and int(previous.get("vertex_count", -1)) == vertex_count \
				and prev_origin.is_equal_approx(origin):
			return false
	_mesh_signature_cache[uuid] = {
		"last_update_time": last_update,
		"vertex_count": vertex_count,
		"origin": origin,
	}
	return true


func _apply_block_collision(uuid: String, entry: Dictionary, block_data: Dictionary, is_human: bool) -> void:
	var collision: CollisionShape3D = entry.get("collision", null)
	if not is_instance_valid(collision):
		return
	if is_human or not enable_collision:
		# Never bake a static ghost of a human into the room colliders.
		collision.shape = null
		collision.disabled = true
		return
	collision.disabled = false
	if _demo_mode:
		_apply_concave_collision(uuid, block_data)
		return
	if _scan_state == ScanState.SCANNING or _scan_state == ScanState.IDLE or _scan_state == ScanState.DEGRADED:
		# Cheap proxy while scanning: real triangle colliders are deferred.
		_apply_proxy_collision(entry, block_data)
		return

	# FROZEN / PARTIAL: only near, low-poly blocks get a concave shape, one per frame.
	var faces: Variant = block_data.get("collision_faces", null)
	var has_faces := faces is PackedVector3Array and not (faces as PackedVector3Array).is_empty()
	var triangle_count := int(block_data.get("triangle_count", 0))
	if has_faces and triangle_count <= MAX_COLLISION_TRIS and _is_block_near_camera(block_data):
		_pending_collision_queue[uuid] = block_data
	_apply_proxy_collision(entry, block_data)


func _apply_proxy_collision(entry: Dictionary, block_data: Dictionary) -> void:
	var collision: CollisionShape3D = entry.get("collision", null)
	var body: Node3D = entry.get("root", null)
	if not is_instance_valid(collision) or not is_instance_valid(body):
		return
	var extents: Variant = block_data.get("bounding_box_extents", null)
	if not (extents is Vector3):
		collision.shape = null
		collision.disabled = true
		return
	var size: Vector3 = extents
	var shape := collision.shape as BoxShape3D
	if shape == null:
		shape = BoxShape3D.new()
		collision.shape = shape
	shape.size = Vector3(maxf(size.x, 0.02), maxf(size.y, 0.02), maxf(size.z, 0.02))
	var box_xf: Variant = block_data.get("bounding_box_center", null)
	if box_xf is Transform3D:
		collision.transform = body.transform.affine_inverse() * (box_xf as Transform3D)
	else:
		collision.transform = Transform3D.IDENTITY
	collision.disabled = false


func _apply_concave_collision(uuid: String, block_data: Dictionary) -> void:
	if not _blocks.has(uuid):
		return
	var entry: Dictionary = _blocks[uuid]
	if bool(entry.get("is_human", false)):
		return
	var faces: PackedVector3Array = block_data.get("collision_faces", PackedVector3Array())
	if faces.is_empty():
		return
	var collision: CollisionShape3D = entry.get("collision", null)
	if not is_instance_valid(collision):
		return
	var shape := collision.shape as ConcavePolygonShape3D
	if shape == null:
		shape = ConcavePolygonShape3D.new()
		collision.shape = shape
	collision.transform = Transform3D.IDENTITY
	shape.set_faces(faces)
	collision.disabled = false


func _is_block_near_camera(block_data: Dictionary) -> bool:
	var pos := Vector3.ZERO
	var box_xf: Variant = block_data.get("bounding_box_center", null)
	if box_xf is Transform3D:
		pos = (box_xf as Transform3D).origin
	else:
		var xf: Variant = block_data.get("transform", null)
		if xf is Transform3D:
			pos = (xf as Transform3D).origin
	return pos.distance_to(_get_camera_position()) < MAX_COLLISION_DIST_M


func _queue_frozen_collisions() -> void:
	var cam_pos := _get_camera_position()
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		if bool(entry.get("is_human", false)):
			continue
		var cached: Variant = entry.get("last_block_data", null)
		if not (cached is Dictionary):
			continue
		var data: Dictionary = cached
		var faces: Variant = data.get("collision_faces", null)
		if not (faces is PackedVector3Array) or (faces as PackedVector3Array).is_empty():
			continue
		if int(data.get("triangle_count", 0)) > MAX_COLLISION_TRIS:
			continue
		var pos := Vector3.ZERO
		var xf: Variant = data.get("transform", null)
		if xf is Transform3D:
			pos = (xf as Transform3D).origin
		if pos.distance_to(cam_pos) >= MAX_COLLISION_DIST_M:
			continue
		_pending_collision_queue[uuid] = data


func _apply_block_visibility(entry: Dictionary, is_human: bool) -> void:
	var mesh_instance: MeshInstance3D = entry.get("mesh_instance", null)
	if not is_instance_valid(mesh_instance):
		return
	mesh_instance.visible = not (is_human and visual_mode == VisualMode.OCCLUSION)


func _has_sufficient_blocks() -> bool:
	return _blocks.size() >= 3


func _start_scan_timer(duration_sec: float) -> void:
	_stop_scan_timer()
	if _scan_timer == null:
		_scan_timer = Timer.new()
		_scan_timer.one_shot = true
		_scan_timer.timeout.connect(_on_scan_duration_elapsed)
		add_child(_scan_timer)
	_scan_timer.wait_time = maxf(1.0, duration_sec)
	_scan_timer.start()


func _stop_scan_timer() -> void:
	if _scan_timer != null and is_instance_valid(_scan_timer):
		_scan_timer.stop()


func _on_scan_duration_elapsed() -> void:
	if _scan_state == ScanState.SCANNING:
		freeze_scanning()


func _get_active_material() -> Material:
	match visual_mode:
		VisualMode.SEMANTIC_DEBUG:
			return _material_semantic
		VisualMode.RESKIN:
			return reskin_material if reskin_material != null else _material_reskin_fallback
		_:
			return _material_occlusion


func _build_materials() -> void:
	var occ_shader := Shader.new()
	occ_shader.code = """shader_type spatial;
render_mode unshaded, depth_draw_always, shadow_to_opacity;
void vertex() {
	VERTEX += NORMAL * 0.012;
}
void fragment() {
	ALBEDO = vec3(0.0);
}
"""
	_material_occlusion = ShaderMaterial.new()
	_material_occlusion.shader = occ_shader

	var sem_shader := Shader.new()
	sem_shader.code = """shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 semantic_palette(int id) {
	if (id == 1) return vec3(0.18, 0.72, 0.48); // floor
	if (id == 2) return vec3(0.32, 0.56, 0.92); // ceiling
	if (id == 3 || id == 18) return vec3(0.25, 0.42, 0.85); // wall
	if (id == 4 || id == 5 || id == 6) return vec3(0.95, 0.72, 0.22); // door/window/opening
	if (id == 7) return vec3(0.92, 0.46, 0.18); // table
	if (id == 8 || id == 9 || id == 15) return vec3(0.82, 0.32, 0.78); // sofa/chair/bed
	if (id == 17 || id == 25 || id == 26 || id == 27) return vec3(0.20, 0.90, 0.95); // screen/keyboard/mouse/laptop
	if (id == 10) return vec3(0.96, 0.24, 0.30); // human
	if (id == 16) return vec3(0.38, 0.86, 0.28); // plant
	return vec3(0.62, 0.66, 0.74); // unknown / other furniture
}

void fragment() {
	int label = int(round(COLOR.r * 255.0));
	vec3 base = semantic_palette(label);
	vec3 grid = abs(fract(world_pos * 4.0 - 0.5) - 0.5) / fwidth(world_pos * 4.0);
	float line = clamp((1.0 - min(min(grid.x, grid.y), grid.z)) * 0.7, 0.0, 1.0);
	ALBEDO = mix(base * 0.65, base * 1.25, line);
	ALPHA = mix(0.22, 0.50, line);
}
"""
	_material_semantic = ShaderMaterial.new()
	_material_semantic.shader = sem_shader

	var reskin_shader := Shader.new()
	reskin_shader.code = """shader_type spatial;
render_mode cull_back, depth_draw_opaque;
varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 cell = abs(fract(world_pos * 2.0 - 0.5) - 0.5) / fwidth(world_pos * 2.0);
	float wire = 1.0 - clamp(min(min(cell.x, cell.y), cell.z), 0.0, 1.0);
	vec3 base = vec3(0.05, 0.08, 0.16) + abs(world_nrm) * vec3(0.06, 0.10, 0.18);
	vec3 neon = vec3(0.20, 0.80, 1.00);
	ALBEDO = base;
	EMISSION = neon * wire * 0.95;
	ROUGHNESS = 0.6;
}
"""
	_material_reskin_fallback = ShaderMaterial.new()
	_material_reskin_fallback.shader = reskin_shader

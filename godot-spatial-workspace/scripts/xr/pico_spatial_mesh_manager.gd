class_name PicoSpatialMeshManager
extends Node3D
## Manages live in-app PICO 4 Ultra Spatial Mesh chunks (`XR_BD_spatial_mesh`)
## via the `pico_openxr_spatial` GDExtension without requiring a prior
## Room Capture step.
##
## Intentionally avoids static type annotations to `OpenXRBdSpatialSensingExtension`
## so Desktop, Meta Quest, and visionOS builds parse cleanly when the PICO
## extension is not loaded.

signal mesh_started()
signal first_mesh_received()
signal snapshot_updated(total_blocks: int, updated_blocks: int, removed_blocks: int)
signal error_reported(message: String)

enum VisualMode {
	OCCLUSION = 0,
	SEMANTIC_DEBUG = 1,
	RESKIN = 2,
}

const SPATIAL_DATA_PERMISSION := "com.picovr.permission.SPATIAL_DATA"

## Offline demo generator. It replaces the PICO extension with a procedural
## semantic room so the whole pipeline can be exercised on a Desktop build.
const DemoSimulator := preload("res://scripts/spatial_ai/spatial_demo_simulator.gd")

@export var visual_mode: VisualMode = VisualMode.OCCLUSION
@export_range(0, 2, 1) var mesh_lod: int = 1
@export var enable_semantics: bool = true
@export var align_semantic_with_vertex: bool = true
@export var enable_collision: bool = true
@export var keep_out_of_range_blocks: bool = false
@export var auto_start: bool = true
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
		mesh_lod = 0
		visual_mode = VisualMode.SEMANTIC_DEBUG
		start_demo_mesh()
	else:
		clear_meshes()
		_mesh_active = false
		_start_requested = false
		visual_mode = VisualMode.OCCLUSION
		if _ext != null and auto_start and is_supported():
			_try_start_spatial_mesh()


## Builds the procedural demo room and feeds it through the regular block
## pipeline, so the resulting scene graph is identical to a live capture.
func start_demo_mesh(lod: int = -1) -> void:
	if not _demo_mode:
		return
	if lod >= 0:
		mesh_lod = clampi(lod, 0, 2)
	clear_meshes()
	var blocks: Array[Dictionary] = DemoSimulator.generate_demo_mesh_blocks(mesh_lod)
	for i in range(blocks.size()):
		var block: Dictionary = blocks[i]
		_on_mesh_block_updated(String(block["uuid"]), block)
	_mesh_active = true
	mesh_started.emit()
	snapshot_updated.emit(blocks.size(), blocks.size(), 0)


## Removes the procedural demo room.
func stop_demo_mesh() -> void:
	if not _demo_mode:
		return
	clear_meshes()
	_mesh_active = false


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
	_try_start_spatial_mesh()


func set_visual_mode(mode: VisualMode) -> void:
	visual_mode = mode
	var mat := _get_active_material()
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		var mesh_inst: MeshInstance3D = entry["mesh_instance"]
		if is_instance_valid(mesh_inst):
			mesh_inst.material_override = mat


func freeze_scanning() -> void:
	if _demo_mode:
		return
	if _ext == null:
		return
	_ext.call("set_keep_out_of_range_blocks", true)
	_ext.call("stop_spatial_mesh")
	_mesh_active = false


func resume_scanning() -> void:
	if _demo_mode:
		start_demo_mesh()
		return
	if _ext == null:
		return
	_ext.call("set_keep_out_of_range_blocks", keep_out_of_range_blocks)
	_start_requested = false
	_try_start_spatial_mesh()


func clear_meshes() -> void:
	for uuid in _blocks.keys():
		var entry: Dictionary = _blocks[uuid]
		var root_node: Node3D = entry["root"]
		if is_instance_valid(root_node):
			root_node.queue_free()
	_blocks.clear()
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
	_on_mesh_block_updated(uuid, block_data)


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
		_try_start_spatial_mesh()


func _try_start_spatial_mesh() -> void:
	if _ext == null or _start_requested:
		return
	if not is_supported():
		return

	if OS.has_feature("android") and not _has_spatial_data_permission():
		_request_spatial_data_permission()
		return

	_start_requested = true
	var ok := bool(_ext.call("start_spatial_mesh", mesh_lod, enable_semantics, align_semantic_with_vertex))
	if not ok:
		_start_requested = false
		var err_msg := String(_ext.call("get_last_error"))
		push_warning("PicoSpatialMeshManager: " + err_msg)
		error_reported.emit(err_msg)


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
		mesh_started.emit()
	else:
		_start_requested = false
		_mesh_active = false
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

	if enable_collision and block_data.has("collision_faces"):
		var faces: PackedVector3Array = block_data["collision_faces"]
		if not faces.is_empty():
			var shape := collision.shape as ConcavePolygonShape3D
			if shape == null:
				shape = ConcavePolygonShape3D.new()
				collision.shape = shape
			shape.set_faces(faces)

	entry["vertex_count"] = int(block_data.get("vertex_count", 0))
	entry["triangle_count"] = int(block_data.get("triangle_count", 0))
	entry["dominant_semantic_name"] = String(block_data.get("dominant_semantic_name", "unknown"))

	if not _first_mesh_emitted:
		_first_mesh_emitted = true
		first_mesh_received.emit()


func _on_mesh_block_removed(uuid: String) -> void:
	if not _blocks.has(uuid):
		return
	var entry: Dictionary = _blocks[uuid]
	var root_node: Node3D = entry["root"]
	if is_instance_valid(root_node):
		root_node.queue_free()
	_blocks.erase(uuid)


func _on_mesh_snapshot_completed(total_blocks: int, updated_blocks: int, removed_blocks: int) -> void:
	snapshot_updated.emit(total_blocks, updated_blocks, removed_blocks)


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
void fragment() {
	ALBEDO = vec3(0.0);
}
"""
	_material_occlusion = ShaderMaterial.new()
	_material_occlusion.shader = occ_shader
	_material_occlusion.render_priority = -10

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

class_name SpatialEnvironment
extends Node3D
## Turns OpenXR plane trackers (floor, walls, ceiling, tables) and live PICO
## Spatial Mesh (`XR_BD_spatial_mesh`) into scene meshes and colliders so the
## workspace can occlude virtual objects behind real surfaces and interact with
## room geometry.
##
## Attach this node under XROrigin3D.
##
## In offline demo mode the same pipeline runs without any PICO extension:
## a procedural semantic room, a simulated calibrated camera, simulated depth
## and YOLO tensors, and simulated SpatialLM / NVIDIA NIM answers.
##
## OpenXR plane colliders stay enabled even after the live 3D mesh arrives:
## they are the cheapest collision source in the room. Only their visual mesh
## is hidden once the spatial mesh has enough coverage.

const PicoSpatialMeshManagerScript := preload("res://scripts/xr/pico_spatial_mesh_manager.gd")
const PicoOnDeviceAiManagerScript := preload("res://scripts/xr/pico_ondevice_ai_manager.gd")
const RoomLayoutBuilderScript := preload("res://scripts/spatial_ai/room_layout_builder.gd")
const CloudSpatialApiClientScript := preload("res://scripts/spatial_ai/cloud_spatial_api_client.gd")
const RoomMeshExporterScript := preload("res://scripts/spatial_ai/room_mesh_exporter.gd")

## Anchors are persisted atomically here so a crash never truncates the file.
const ANCHORS_SAVE_PATH := "user://spatial_anchors.json"
## Minimum spatial-mesh blocks before the coarse plane visuals are hidden.
const PLANE_HIDE_MIN_BLOCKS := 3
## Provider state value that means "running" (`OpenXRBdSpatialSensingExtension`).
const PROVIDER_STATE_RUNNING := 1

signal demo_mode_changed(enabled: bool)
signal demo_pipeline_changed(active: bool)
signal demo_room_refined(layout: Dictionary)
signal demo_nim_analysis_ready(text: String)

@export var prefer_pico_spatial_mesh := true
## Starts the offline demo pipeline as soon as the environment is ready.
@export var demo_mode := false
## Simulated camera resolution used by the demo pipeline.
@export var demo_camera_width := 128
@export var demo_camera_height := 96
@export var demo_camera_fps := 4

var _planes: Dictionary = {}
var _pico_mesh_manager: Node3D = null
var _ondevice_ai_manager: Node3D = null
var _room_layout_builder: Node3D = null
var _cloud_api_client: Node = null
var _demo_mode: bool = false
var _demo_pipeline_active: bool = false
var _demo_layout_active: bool = false
var _sensing_ext: Object = null
var _semantic_entities: Dictionary = {}
var _spatial_ai_tier: String = "hybrid_lan"


func _ready() -> void:
	add_to_group("spatial_environment")
	_setup_pico_mesh_manager()
	_setup_spatial_ai_stack()
	_setup_sensing_extension()
	XRServer.tracker_added.connect(_on_tracker_added)
	XRServer.tracker_removed.connect(_on_tracker_removed)
	for tracker_name in XRServer.get_trackers(XRServer.TRACKER_ANCHOR):
		_add_plane(tracker_name)
	if demo_mode:
		enable_demo_mode(true)


func _setup_pico_mesh_manager() -> void:
	if has_node("PicoSpatialMeshManager"):
		_pico_mesh_manager = get_node("PicoSpatialMeshManager") as Node3D
	else:
		var mgr := PicoSpatialMeshManagerScript.new()
		mgr.name = "PicoSpatialMeshManager"
		add_child(mgr)
		_pico_mesh_manager = mgr
	if _pico_mesh_manager == null:
		return
	if _pico_mesh_manager.has_signal("first_mesh_received") and not _pico_mesh_manager.is_connected("first_mesh_received", _on_pico_first_mesh_received):
		_pico_mesh_manager.connect("first_mesh_received", _on_pico_first_mesh_received)
	if _pico_mesh_manager.has_signal("snapshot_updated") and not _pico_mesh_manager.is_connected("snapshot_updated", _on_pico_mesh_snapshot):
		_pico_mesh_manager.connect("snapshot_updated", _on_pico_mesh_snapshot)


func _setup_spatial_ai_stack() -> void:
	if not has_node("RoomLayoutBuilder"):
		var builder := RoomLayoutBuilderScript.new()
		builder.name = "RoomLayoutBuilder"
		add_child(builder)
		_room_layout_builder = builder
	else:
		_room_layout_builder = get_node("RoomLayoutBuilder") as Node3D

	if not has_node("PicoOnDeviceAiManager"):
		var ondev := PicoOnDeviceAiManagerScript.new()
		ondev.name = "PicoOnDeviceAiManager"
		add_child(ondev)
		_ondevice_ai_manager = ondev
	else:
		_ondevice_ai_manager = get_node("PicoOnDeviceAiManager") as Node3D

	if not has_node("CloudSpatialApiClient"):
		var cloud := CloudSpatialApiClientScript.new()
		cloud.name = "CloudSpatialApiClient"
		add_child(cloud)
		_cloud_api_client = cloud
	else:
		_cloud_api_client = get_node("CloudSpatialApiClient")

	if _cloud_api_client != null and not _cloud_api_client.is_connected("room_layout_received", _on_cloud_room_layout_received):
		_cloud_api_client.connect("room_layout_received", _on_cloud_room_layout_received)
	if _cloud_api_client != null and not _cloud_api_client.is_connected("vlm_analysis_received", _on_cloud_vlm_analysis_received):
		_cloud_api_client.connect("vlm_analysis_received", _on_cloud_vlm_analysis_received)
	if _cloud_api_client != null and _cloud_api_client.has_signal("spatial_grounding_received") and not _cloud_api_client.is_connected("spatial_grounding_received", _on_cloud_spatial_grounding_received):
		_cloud_api_client.connect("spatial_grounding_received", _on_cloud_spatial_grounding_received)
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_signal("semantic_tracks_updated") and not _ondevice_ai_manager.is_connected("semantic_tracks_updated", _on_semantic_tracks_updated):
		_ondevice_ai_manager.connect("semantic_tracks_updated", _on_semantic_tracks_updated)


func get_pico_mesh_manager() -> Node3D:
	return _pico_mesh_manager


func get_ondevice_ai_manager() -> Node3D:
	return _ondevice_ai_manager


func get_room_layout_builder() -> Node3D:
	return _room_layout_builder


func get_cloud_ai_client() -> Node:
	return _cloud_api_client


# --- PICO Spatial Scene & Planes (semantic room surfaces) -------------------

func _setup_sensing_extension() -> void:
	if not Engine.has_singleton("OpenXRBdSpatialSensingExtension"):
		return
	_sensing_ext = Engine.get_singleton("OpenXRBdSpatialSensingExtension")
	if _sensing_ext == null:
		return
	_connect_sensing_signals()
	if bool(_sensing_ext.call("is_session_ready")):
		_on_sensing_session_ready()


func _connect_sensing_signals() -> void:
	if _sensing_ext == null:
		return
	if _sensing_ext.has_signal("session_ready") and not _sensing_ext.is_connected("session_ready", _on_sensing_session_ready):
		_sensing_ext.connect("session_ready", _on_sensing_session_ready)
	if _sensing_ext.has_signal("scene_entity_updated") and not _sensing_ext.is_connected("scene_entity_updated", _on_scene_entity_updated):
		_sensing_ext.connect("scene_entity_updated", _on_scene_entity_updated)
	if _sensing_ext.has_signal("scene_entity_removed") and not _sensing_ext.is_connected("scene_entity_removed", _on_scene_entity_removed):
		_sensing_ext.connect("scene_entity_removed", _on_scene_entity_removed)
	if _sensing_ext.has_signal("plane_entity_updated") and not _sensing_ext.is_connected("plane_entity_updated", _on_plane_entity_updated):
		_sensing_ext.connect("plane_entity_updated", _on_plane_entity_updated)
	if _sensing_ext.has_signal("plane_entity_removed") and not _sensing_ext.is_connected("plane_entity_removed", _on_plane_entity_removed):
		_sensing_ext.connect("plane_entity_removed", _on_plane_entity_removed)


func _disconnect_sensing_signals() -> void:
	if _sensing_ext == null:
		return
	if _sensing_ext.has_signal("session_ready") and _sensing_ext.is_connected("session_ready", _on_sensing_session_ready):
		_sensing_ext.disconnect("session_ready", _on_sensing_session_ready)
	if _sensing_ext.has_signal("scene_entity_updated") and _sensing_ext.is_connected("scene_entity_updated", _on_scene_entity_updated):
		_sensing_ext.disconnect("scene_entity_updated", _on_scene_entity_updated)
	if _sensing_ext.has_signal("scene_entity_removed") and _sensing_ext.is_connected("scene_entity_removed", _on_scene_entity_removed):
		_sensing_ext.disconnect("scene_entity_removed", _on_scene_entity_removed)
	if _sensing_ext.has_signal("plane_entity_updated") and _sensing_ext.is_connected("plane_entity_updated", _on_plane_entity_updated):
		_sensing_ext.disconnect("plane_entity_updated", _on_plane_entity_updated)
	if _sensing_ext.has_signal("plane_entity_removed") and _sensing_ext.is_connected("plane_entity_removed", _on_plane_entity_removed):
		_sensing_ext.disconnect("plane_entity_removed", _on_plane_entity_removed)


func _on_sensing_session_ready() -> void:
	if _sensing_ext == null:
		return
	if bool(_sensing_ext.call("is_spatial_scene_supported")):
		if int(_sensing_ext.call("get_scene_provider_state")) != PROVIDER_STATE_RUNNING:
			_sensing_ext.call("start_spatial_scene")
	# When Godot's OpenXR spatial entities plane tracking is enabled, the core
	# OpenXRPlaneTracker path is authoritative; keep the BD plane provider as a
	# fallback only so planes are not duplicated in the scene.
	if bool(_sensing_ext.call("is_spatial_plane_supported")) and not _core_spatial_planes_enabled():
		if int(_sensing_ext.call("get_plane_provider_state")) != PROVIDER_STATE_RUNNING:
			_sensing_ext.call("start_spatial_plane")


func _core_spatial_planes_enabled() -> bool:
	return bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enabled", false)) \
		and bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enable_plane_tracking", false))


func _on_scene_entity_updated(uuid: String, entity_data: Dictionary) -> void:
	_register_semantic_entity(uuid, entity_data, "scene")


func _on_scene_entity_removed(uuid: String) -> void:
	_remove_semantic_entity(uuid)


func _on_plane_entity_updated(uuid: String, plane_data: Dictionary) -> void:
	_register_semantic_entity(uuid, plane_data, "plane")


func _on_plane_entity_removed(uuid: String) -> void:
	_remove_semantic_entity(uuid)


## Creates or refreshes a lightweight semantic proxy for a Scene Capture or
## Spatial Plane entity. Humans become a mobile keep-out zone instead of static
## furniture colliders. Also callable directly from tests and the demo.
func _register_semantic_entity(uuid: String, data: Dictionary, surface_kind: String = "") -> void:
	var key := String(uuid)
	if key.is_empty():
		key = String(data.get("uuid", ""))
	if key.is_empty():
		return

	var label := _semantic_label_from_data(data)
	var kind := surface_kind
	if kind.is_empty():
		kind = "plane" if data.has("bounding_box_2d") or data.has("polygon") else "scene"
	var is_human := label == "human"

	var xform := Transform3D.IDENTITY
	var extents := Vector3(0.5, 0.5, 0.5)
	var has_box := false
	var box_center: Variant = data.get("bounding_box_center", null)
	var box_extents: Variant = data.get("bounding_box_extents", null)
	if box_center is Transform3D and box_extents is Vector3:
		xform = box_center
		extents = box_extents
		has_box = true
	elif data.has("transform"):
		var base_xf: Variant = data.get("transform", null)
		if base_xf is Transform3D:
			xform = base_xf
	if not has_box and data.has("bounding_box_2d"):
		var rect: Rect2 = data.get("bounding_box_2d", Rect2())
		extents = Vector3(maxf(rect.size.x, 0.05), maxf(rect.size.y, 0.05), 0.02)
		xform = xform * Transform3D(Basis.IDENTITY, Vector3(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, 0.0))
	if extents == Vector3.ZERO:
		extents = Vector3(0.2, 0.2, 0.2)

	if _semantic_entities.has(key):
		_update_semantic_entity_node(key, label, kind, xform, extents)
		return

	var root: Node3D
	if is_human:
		var area := Area3D.new()
		area.collision_layer = 0
		area.collision_mask = 0
		area.monitoring = true
		area.monitorable = true
		root = area
	else:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		root = body

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	if is_human:
		# Mobile 0.6 x 2.0 m keep-out column; no permanent furniture collider.
		shape.size = Vector3(0.6, 2.0, 0.6)
	else:
		shape.size = Vector3(maxf(extents.x, 0.02), maxf(extents.y, 0.02), maxf(extents.z, 0.02))
	collision.shape = shape
	root.add_child(collision)
	root.name = "Semantic_" + key.left(12)
	root.transform = xform
	root.add_to_group("semantic_room_surface")
	root.set_meta("semantic_label", label)
	root.set_meta("surface_kind", "keep_out" if is_human else kind)
	root.set_meta("uuid", key)
	root.set_meta("extents", extents)
	add_child(root)

	_semantic_entities[key] = {
		"root": root,
		"collision": collision,
		"label": label,
		"kind": "keep_out" if is_human else kind,
		"extents": extents,
		"is_human": is_human,
	}


func _update_semantic_entity_node(key: String, label: String, kind: String, xform: Transform3D, extents: Vector3) -> void:
	var entry: Dictionary = _semantic_entities[key]
	var root: Node3D = entry.get("root", null)
	var collision: CollisionShape3D = entry.get("collision", null)
	if not is_instance_valid(root) or not is_instance_valid(collision):
		_semantic_entities.erase(key)
		return
	var is_human := label == "human"
	root.transform = xform
	var shape := collision.shape as BoxShape3D
	if shape == null:
		shape = BoxShape3D.new()
		collision.shape = shape
	if is_human:
		shape.size = Vector3(0.6, 2.0, 0.6)
	else:
		shape.size = Vector3(maxf(extents.x, 0.02), maxf(extents.y, 0.02), maxf(extents.z, 0.02))
	root.set_meta("semantic_label", label)
	root.set_meta("surface_kind", "keep_out" if is_human else kind)
	root.set_meta("extents", extents)
	entry["label"] = label
	entry["kind"] = "keep_out" if is_human else kind
	entry["extents"] = extents
	entry["is_human"] = is_human


func _remove_semantic_entity(uuid: String) -> void:
	var key := String(uuid)
	if not _semantic_entities.has(key):
		return
	var entry: Dictionary = _semantic_entities[key]
	var root: Node3D = entry.get("root", null)
	if is_instance_valid(root):
		root.queue_free()
	_semantic_entities.erase(key)


func _semantic_label_from_data(data: Dictionary) -> String:
	var names: Variant = data.get("semantic_names", null)
	if names is PackedStringArray and not (names as PackedStringArray).is_empty():
		return String((names as PackedStringArray)[0]).to_lower()
	if names is Array and not (names as Array).is_empty():
		return String((names as Array)[0]).to_lower()
	return String(data.get("dominant_semantic_name", "unknown")).to_lower()


# --- Semantic surface queries ----------------------------------------------

## Every semantic proxy registered from Scene Capture / Spatial Planes.
func get_semantic_surfaces(kind_filter: String = "") -> Array[Dictionary]:
	var surfaces: Array[Dictionary] = []
	var filter := kind_filter.to_lower()
	for uuid in _semantic_entities.keys():
		var entry: Dictionary = _semantic_entities[uuid]
		var root: Node3D = entry.get("root", null)
		if not is_instance_valid(root):
			continue
		var label := String(entry.get("label", "unknown"))
		var kind := String(entry.get("kind", "scene"))
		if not filter.is_empty() and not label.contains(filter) and not kind.contains(filter):
			continue
		var extents: Vector3 = entry.get("extents", Vector3(0.5, 0.5, 0.5))
		surfaces.append({
			"ok": true,
			"uuid": String(uuid),
			"kind": kind,
			"label": label,
			"position": root.global_position,
			"normal": _surface_normal_from_transform(root.global_transform, extents),
			"extents": extents,
			"is_human": bool(entry.get("is_human", false)),
		})
	return surfaces


## Nearest semantic surface or OpenXR plane to `world_pos`.
## Returns `{ok, uuid, kind, position, normal, extents, distance}`.
func find_nearest_surface(world_pos: Vector3, kind_filter: String = "", max_dist: float = 2.5) -> Dictionary:
	var best := {
		"ok": false,
		"uuid": "",
		"kind": "",
		"label": "",
		"position": Vector3.ZERO,
		"normal": Vector3.UP,
		"extents": Vector3.ZERO,
		"distance": INF,
		"is_human": false,
	}
	var best_dist := maxf(max_dist, 0.0)
	var filter := kind_filter.to_lower()
	var include_planes := filter.is_empty() or "plane".find(filter) >= 0

	for surface in get_semantic_surfaces(kind_filter):
		var surface_pos: Vector3 = surface.get("position", Vector3.ZERO)
		var surface_dist := world_pos.distance_to(surface_pos)
		if surface_dist > best_dist:
			continue
		best_dist = surface_dist
		best = surface.duplicate(true)

	if not include_planes:
		if bool(best.get("ok", false)):
			best["distance"] = best_dist
		return best

	for tracker_name in _planes.keys():
		var entry: Dictionary = _planes[tracker_name]
		var anchor: Node3D = entry.get("anchor", null)
		if not is_instance_valid(anchor):
			continue
		var plane_pos := anchor.global_position
		var plane_dist := world_pos.distance_to(plane_pos)
		if plane_dist > best_dist:
			continue
		var extents := Vector3.ONE
		var collision: CollisionShape3D = entry.get("collision", null)
		if is_instance_valid(collision) and collision.shape is BoxShape3D:
			extents = (collision.shape as BoxShape3D).size
		best_dist = plane_dist
		best = {
			"ok": true,
			"uuid": String(tracker_name),
			"kind": "plane",
			"label": "plane",
			"position": plane_pos,
			"normal": _surface_normal_from_transform(anchor.global_transform, extents),
			"extents": extents,
			"distance": plane_dist,
			"is_human": false,
		}

	if bool(best.get("ok", false)):
		best["distance"] = best_dist
	return best


func _surface_normal_from_transform(xform: Transform3D, extents: Vector3) -> Vector3:
	var axis := 2
	if extents.y <= extents.x and extents.y <= extents.z:
		axis = 1
	elif extents.x <= extents.y and extents.x <= extents.z:
		axis = 0
	var normal := xform.basis[axis]
	if normal.length_squared() < 0.000001:
		return Vector3.UP
	return normal.normalized()


## Consolidated mesh manager stats plus plane / semantic surface counters.
func get_scan_diagnostics() -> Dictionary:
	var stats: Dictionary = {}
	if _pico_mesh_manager != null and is_instance_valid(_pico_mesh_manager):
		stats = _pico_mesh_manager.call("get_stats")
	var diagnostics: Dictionary = stats.duplicate(true)
	diagnostics["planes"] = _planes.size()
	diagnostics["semantic_surfaces"] = _semantic_entities.size()
	diagnostics["demo_mode"] = _demo_mode
	diagnostics["tracks_count"] = _get_semantic_tracks_count()
	diagnostics["spatial_ai_tier"] = _spatial_ai_tier
	diagnostics["mesh_stats"] = stats
	return diagnostics


# --- Hybrid spatial AI (local tracks + LAN broker + Gemini grounding) -------

## Applies the spatial AI rules coming from the Live JSON profile.
func apply_spatial_ai_rules(rules: Dictionary) -> void:
	if rules.is_empty():
		return
	if rules.has("spatial_ai_tier"):
		var tier_raw: String = String(rules.get("spatial_ai_tier", "hybrid_lan")).strip_edges().to_lower()
		if not tier_raw.is_empty():
			_spatial_ai_tier = tier_raw
	if rules.has("spatial_lan_url") and _cloud_api_client != null:
		var lan_url: String = String(rules.get("spatial_lan_url", "")).strip_edges()
		if not lan_url.is_empty():
			lan_url = lan_url.rstrip("/")
			if _cloud_api_client.has_method("set_lan_server_url"):
				_cloud_api_client.call("set_lan_server_url", lan_url)
			else:
				_cloud_api_client.set("lan_server_url", lan_url)


func get_spatial_ai_tier() -> String:
	return _spatial_ai_tier


## Unified semantic scene graph merging local 3D tracks, the RoomLayoutBuilder
## semantic boxes and the OS semantic surfaces.
func get_unified_semantic_scene_graph() -> Dictionary:
	var graph: Dictionary = {}
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("get_semantic_scene_graph"):
		var graph_var: Variant = _ondevice_ai_manager.call("get_semantic_scene_graph")
		if graph_var is Dictionary:
			graph = graph_var as Dictionary

	var nodes: Array = []
	var graph_nodes_var: Variant = graph.get("nodes", [])
	if graph_nodes_var is Array:
		for node_var in (graph_nodes_var as Array):
			if node_var is Dictionary:
				var node_d: Dictionary = (node_var as Dictionary).duplicate(true)
				if not node_d.has("source"):
					node_d["source"] = "local_tracks"
				nodes.append(node_d)

	var relations: Array = []
	var relations_var: Variant = graph.get("relations", [])
	if relations_var is Array:
		relations = (relations_var as Array).duplicate(true)

	var boxes_snapshot: Array[Dictionary] = []
	if _room_layout_builder != null and _room_layout_builder.has_method("get_semantic_boxes_snapshot"):
		var boxes_var: Variant = _room_layout_builder.call("get_semantic_boxes_snapshot")
		if boxes_var is Array:
			for box_var in (boxes_var as Array):
				if box_var is Dictionary:
					boxes_snapshot.append(box_var as Dictionary)
	for box in boxes_snapshot:
		var box_d: Dictionary = box.duplicate(true)
		box_d["node_kind"] = "semantic_box"
		nodes.append(box_d)

	var surfaces: Array[Dictionary] = get_semantic_surfaces()
	for surface in surfaces:
		var surface_d: Dictionary = surface.duplicate(true)
		surface_d["node_kind"] = "os_surface"
		nodes.append(surface_d)

	return {
		"nodes": nodes,
		"relations": relations,
		"surfaces_count": surfaces.size(),
		"tracks_count": _get_semantic_tracks_count(),
		"tier": _spatial_ai_tier,
		"lan_configured": _is_lan_configured(),
		"gemini_configured": _is_gemini_configured(),
	}


func _get_semantic_tracks_count() -> int:
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("get_tracked_3d_objects"):
		var tracks_var: Variant = _ondevice_ai_manager.call("get_tracked_3d_objects")
		if tracks_var is Array:
			return (tracks_var as Array).size()
	return 0


func _is_lan_configured() -> bool:
	if _cloud_api_client == null:
		return false
	if _cloud_api_client.has_method("is_lan_server_configured"):
		return bool(_cloud_api_client.call("is_lan_server_configured"))
	var url_var: Variant = _cloud_api_client.get("lan_server_url")
	return url_var is String and not String(url_var).strip_edges().is_empty()


func _is_gemini_configured() -> bool:
	if _cloud_api_client == null:
		return false
	if _cloud_api_client.has_method("is_gemini_configured"):
		return bool(_cloud_api_client.call("is_gemini_configured"))
	var key_var: Variant = _cloud_api_client.get("gemini_api_key")
	return key_var is String and not String(key_var).strip_edges().is_empty()


func _is_cloud_demo_mode() -> bool:
	if _demo_mode:
		return true
	if _cloud_api_client == null:
		return false
	if _cloud_api_client.has_method("is_demo_mode"):
		return bool(_cloud_api_client.call("is_demo_mode"))
	return false


## Builds an `xr.observation.v1` envelope and dispatches the semantic inspection
## to the configured tier (hybrid LAN broker or Gemini Robotics ER 2 grounding),
## falling back cleanly to the local unified scene graph when unavailable.
func trigger_hybrid_environment_inspect(prompt: String = "", tier: String = "") -> Dictionary:
	var resolved_tier: String = tier.strip_edges().to_lower()
	if resolved_tier.is_empty():
		resolved_tier = _spatial_ai_tier
	var envelope: Dictionary = {}
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("build_observation_envelope"):
		var env_var: Variant = _ondevice_ai_manager.call("build_observation_envelope", prompt)
		if env_var is Dictionary:
			envelope = env_var

	var dispatched_async: bool = false
	var in_demo: bool = _is_cloud_demo_mode()
	if _cloud_api_client != null and resolved_tier == "hybrid_lan":
		if _is_lan_configured() or in_demo:
			if _cloud_api_client.has_method("submit_lan_observation"):
				var submitted_var: Variant = _cloud_api_client.call("submit_lan_observation", envelope)
				if submitted_var is bool:
					dispatched_async = bool(submitted_var)
	elif _cloud_api_client != null and resolved_tier == "cloud_gemini":
		if _is_gemini_configured() or in_demo:
			var jpeg_bytes: PackedByteArray = PackedByteArray()
			var jpeg_b64: String = String(envelope.get("keyframe_jpeg_base64", ""))
			if not jpeg_b64.is_empty():
				jpeg_bytes = Marshalls.base64_to_raw(jpeg_b64)
			if jpeg_bytes.is_empty() and _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("capture_keyframe"):
				var captured_var: Variant = _ondevice_ai_manager.call("capture_keyframe")
				if captured_var is Dictionary:
					var captured: Dictionary = captured_var as Dictionary
					var image: Image = captured.get("image", null) as Image
					if image != null and not image.is_empty():
						jpeg_bytes = image.save_jpg_to_buffer(0.8)
			if not jpeg_bytes.is_empty() or in_demo:
				if _cloud_api_client.has_method("query_gemini_spatial_grounding"):
					var gem_var: Variant = _cloud_api_client.call("query_gemini_spatial_grounding", jpeg_bytes, prompt)
					if gem_var is bool:
						dispatched_async = bool(gem_var)

	return {
		"ok": true,
		"tier": resolved_tier,
		"dispatched_async": dispatched_async,
		"scene_graph": get_unified_semantic_scene_graph(),
	}


func _on_semantic_tracks_updated(tracks: Array, _scene_graph: Dictionary) -> void:
	if _room_layout_builder != null and _room_layout_builder.has_method("apply_tracked_objects"):
		_room_layout_builder.call("apply_tracked_objects", tracks, true)


func _on_cloud_spatial_grounding_received(result: Dictionary) -> void:
	if result.is_empty():
		return
	var objects: Array = _extract_grounding_objects(result)
	if objects.is_empty():
		return
	var source: String = String(result.get("source", result.get("provider", "lan_vlm"))).strip_edges()
	if source.is_empty():
		source = "lan_vlm"
	var positioned: Array = []
	for item_var in objects:
		if item_var is Dictionary:
			var item: Dictionary = item_var as Dictionary
			if item.has("center") or item.has("position") or item.has("world_position") or item.has("location"):
				positioned.append(item)
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("reconcile_cloud_objects"):
		_ondevice_ai_manager.call("reconcile_cloud_objects", objects, source)
	if not positioned.is_empty() and _room_layout_builder != null and _room_layout_builder.has_method("apply_tracked_objects"):
		_room_layout_builder.call("apply_tracked_objects", positioned, true)


func _extract_grounding_objects(result: Dictionary) -> Array:
	for key in ["objects_3d", "objects", "detections_3d", "tracks"]:
		var list_var: Variant = result.get(key, null)
		if list_var is Array and not (list_var as Array).is_empty():
			return list_var as Array
	var graph_var: Variant = result.get("scene_graph", null)
	if graph_var is Dictionary:
		var nodes_var: Variant = (graph_var as Dictionary).get("nodes", [])
		if nodes_var is Array and not (nodes_var as Array).is_empty():
			return nodes_var as Array
	var det_var: Variant = result.get("detections", null)
	if det_var is Array:
		return det_var as Array
	return []


## Procedural radial contact shadow: a soft alpha gradient drawn on an `Image`,
## so no external texture is needed and there is no banding or hard edge.
func create_contact_shadow_decal(radius: float = 0.25, alpha: float = 0.32) -> MeshInstance3D:
	var safe_radius := maxf(radius, 0.02)
	var safe_alpha := clampf(alpha, 0.0, 1.0)
	var tex_size := 64
	var image := Image.create(tex_size, tex_size, false, Image.FORMAT_RGBA8)
	var center := float(tex_size - 1) * 0.5
	for y in range(tex_size):
		for x in range(tex_size):
			var dx := (float(x) - center) / center
			var dy := (float(y) - center) / center
			var dist := sqrt(dx * dx + dy * dy)
			var falloff := clampf(1.0 - dist, 0.0, 1.0)
			var pixel_alpha := safe_alpha * falloff * falloff * (3.0 - 2.0 * falloff)
			image.set_pixel(x, y, Color(0.0, 0.0, 0.0, pixel_alpha))

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true

	var quad := QuadMesh.new()
	quad.size = Vector2(safe_radius * 2.0, safe_radius * 2.0)
	var decal := MeshInstance3D.new()
	decal.name = "ContactShadowDecal"
	decal.mesh = quad
	decal.material_override = material
	decal.rotation.x = -PI * 0.5
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return decal


## Reports which spatial anchor / scene / plane extensions the runtime exposes.
## Purely diagnostic: it never enables static OpenXR flags.
func probe_anchor_extensions() -> Dictionary:
	var extensions := PackedStringArray()
	var xr_interface := XRServer.find_interface("OpenXR")
	if xr_interface != null and xr_interface.has_method("get_available_extensions"):
		var raw: Variant = xr_interface.call("get_available_extensions")
		if raw is PackedStringArray:
			extensions = raw
		elif raw is Array:
			extensions = PackedStringArray(raw)
	var joined := "|".join(extensions)
	var has_bd := joined.find("BD_") >= 0 or joined.find("PICO") >= 0
	var persistent_uuids := get_persistent_anchor_uuids()
	return {
		"xr_ext_spatial_anchor": joined.find("XR_EXT_spatial_anchor") >= 0,
		"xr_bd_spatial_anchor": joined.find("XR_BD_spatial_anchor") >= 0,
		"xr_bd_spatial_scene": joined.find("XR_BD_spatial_scene") >= 0,
		"xr_bd_spatial_plane": joined.find("XR_BD_spatial_plane") >= 0,
		"pico_runtime": has_bd or Engine.has_singleton("OpenXRBdSpatialSensingExtension"),
		"spatial_entity_enabled": bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enabled", false)),
		"persistent_anchors_enabled": bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enable_persistent_anchors", false)),
		"openxr_anchor_trackers": persistent_uuids.size(),
		"persistent_anchor_uuids": persistent_uuids,
		"extensions": extensions,
	}


## UUIDs of the `OpenXRAnchorTracker` instances currently tracked by XRServer
## (empty on Desktop or when no persistent anchors were restored/created yet).
func get_persistent_anchor_uuids() -> PackedStringArray:
	var uuids := PackedStringArray()
	for tracker_name in XRServer.get_trackers(XRServer.TRACKER_ANCHOR):
		var tracker: Variant = XRServer.get_tracker(tracker_name)
		if tracker == null:
			continue
		if tracker.get_class() != "OpenXRAnchorTracker":
			continue
		var uuid := ""
		if tracker.has_method("has_uuid") and bool(tracker.call("has_uuid")):
			uuid = String(tracker.get("uuid"))
		elif tracker.get("uuid") != null:
			uuid = String(tracker.get("uuid"))
		if not uuid.is_empty():
			uuids.append(uuid)
	return uuids


## Clears the persisted room scan data (mesh snapshot, refined layout and
## surface anchors) without touching live workspace state.
func clear_saved_room_data() -> bool:
	var ok := false
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("clear_saved_snapshot"):
		ok = bool(_pico_mesh_manager.call("clear_saved_snapshot")) or ok
	if _room_layout_builder != null and _room_layout_builder.has_method("clear_saved_layout"):
		ok = bool(_room_layout_builder.call("clear_saved_layout")) or ok
	if FileAccess.file_exists(ANCHORS_SAVE_PATH):
		if DirAccess.remove_absolute(ProjectSettings.globalize_path(ANCHORS_SAVE_PATH)) == OK:
			ok = true
	return ok


## Atomically persists the surface anchors dictionary.
## Writes `user://spatial_anchors.json.tmp`, flushes it and renames it over the
## destination so a crash can never leave a truncated JSON file.
func save_surface_anchors(anchors: Dictionary) -> bool:
	var payload := {
		"version": 1,
		"updated_at": Time.get_datetime_string_from_system(true),
		"anchors": anchors,
	}
	var tmp_path := ANCHORS_SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "  "))
	file.flush()
	file = null

	var abs_tmp := ProjectSettings.globalize_path(tmp_path)
	var abs_dest := ProjectSettings.globalize_path(ANCHORS_SAVE_PATH)
	var err := DirAccess.rename_absolute(abs_tmp, abs_dest)
	if err == OK:
		return true
	# Windows cannot always rename over an existing file; retry once after
	# removing the stale destination.
	if FileAccess.file_exists(ANCHORS_SAVE_PATH):
		DirAccess.remove_absolute(abs_dest)
	err = DirAccess.rename_absolute(abs_tmp, abs_dest)
	return err == OK


## Loads the persisted anchors, validating the `version == 1` schema.
func load_surface_anchors() -> Dictionary:
	if not FileAccess.file_exists(ANCHORS_SAVE_PATH):
		return {}
	var raw := FileAccess.get_file_as_string(ANCHORS_SAVE_PATH)
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return {}
	var document: Dictionary = parsed
	if int(document.get("version", 0)) != 1:
		return {}
	var anchors: Variant = document.get("anchors", null)
	if not (anchors is Dictionary):
		return {}
	return anchors


# --- Offline demo mode ------------------------------------------------------
## True while the environment serves the procedural demo room.
func is_demo_mode() -> bool:
	return _demo_mode


## Alias kept for callers that use the `set_*` naming convention.
func set_demo_mode(enabled: bool) -> void:
	enable_demo_mode(enabled)


## Switches the whole spatial stack between the live PICO pipeline and the
## offline demo pipeline. The demo pipeline feeds the very same consumers:
## scene mesh, camera frames, NPU tensors and cloud answers.
func enable_demo_mode(enabled: bool) -> void:
	if _demo_mode == enabled:
		return
	_demo_mode = enabled
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("set_demo_mode"):
		_pico_mesh_manager.call("set_demo_mode", enabled)
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("set_demo_mode"):
		_ondevice_ai_manager.call("set_demo_mode", enabled)
	if _cloud_api_client != null and _cloud_api_client.has_method("set_demo_mode"):
		_cloud_api_client.call("set_demo_mode", enabled)
	demo_mode_changed.emit(enabled)
	if enabled:
		start_demo_pipeline()
	else:
		stop_demo_pipeline()


## Starts the simulated camera, the simulated NPU and the demo room mesh.
func start_demo_pipeline() -> bool:
	if not _demo_mode:
		enable_demo_mode(true)
		if not _demo_mode:
			return false
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("start_demo_mesh"):
		if not (_pico_mesh_manager.has_method("has_mesh_blocks") and bool(_pico_mesh_manager.call("has_mesh_blocks"))):
			_pico_mesh_manager.call("start_demo_mesh")
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("start_camera_stream"):
		_ondevice_ai_manager.call("start_camera_stream", 2, demo_camera_width, demo_camera_height, demo_camera_fps, true)
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("start_yolo_npu"):
		_ondevice_ai_manager.call("start_yolo_npu")
	_demo_pipeline_active = true
	demo_pipeline_changed.emit(true)
	return true


## Stops the simulated camera and NPU.
func stop_demo_pipeline() -> void:
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("stop_npu"):
		_ondevice_ai_manager.call("stop_npu")
	if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("stop_camera_stream"):
		_ondevice_ai_manager.call("stop_camera_stream")
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("stop_demo_mesh"):
		_pico_mesh_manager.call("stop_demo_mesh")
	if _demo_layout_active and _room_layout_builder != null and _room_layout_builder.has_method("clear_layout"):
		_room_layout_builder.call("clear_layout")
	_demo_layout_active = false
	_demo_pipeline_active = false
	demo_pipeline_changed.emit(false)


## Runs the simulated SpatialLM refinement over the demo room mesh and returns
## the refined layout to the RoomLayoutBuilder.
func trigger_demo_room_refinement() -> bool:
	if not _demo_mode:
		enable_demo_mode(true)
	if _pico_mesh_manager == null or _cloud_api_client == null:
		return false
	if _pico_mesh_manager.has_method("start_demo_mesh"):
		_pico_mesh_manager.call("start_demo_mesh")
	var blocks: Array[Dictionary] = _pico_mesh_manager.call("get_mesh_blocks_snapshot")
	if blocks.is_empty():
		return false
	var ply_bytes: PackedByteArray = RoomMeshExporterScript.export_blocks_to_ply(blocks)
	if ply_bytes.is_empty():
		return false
	return bool(_cloud_api_client.call("refine_room_layout_from_ply", ply_bytes, "demo"))


## Runs the simulated NVIDIA NIM VLM analysis over the latest demo keyframe.
func trigger_demo_nim_analysis() -> bool:
	if not _demo_mode:
		enable_demo_mode(true)
	if _ondevice_ai_manager == null or _cloud_api_client == null:
		return false
	var frame: Dictionary = {}
	if _ondevice_ai_manager.has_method("capture_keyframe"):
		var captured: Variant = _ondevice_ai_manager.call("capture_keyframe")
		if captured is Dictionary:
			frame = captured
	var image: Image = frame.get("image", null) as Image
	if image == null or image.is_empty():
		return false
	var jpeg := image.save_jpg_to_buffer(0.8)
	if jpeg.is_empty():
		return false
	return bool(_cloud_api_client.call("analyze_view_with_nim", jpeg, "Describe this indoor room for a spatial computing demo."))


## Visual mode of the refined room layout (0 semantic, 1 debug, 2 boxes).
func set_refined_layout_mode(mode: int) -> void:
	if _room_layout_builder != null and _room_layout_builder.has_method("set_visual_mode"):
		_room_layout_builder.call("set_visual_mode", mode)
	if _pico_mesh_manager != null and _pico_mesh_manager.has_method("set_visual_mode"):
		# Layout modes: 0 Occlusion MR, 1 Wireframe, 2 Neon reskin.
		var mesh_mode := 0
		match mode:
			1:
				mesh_mode = 3 # PicoSpatialMeshManager.VisualMode.WIREFRAME
			2:
				mesh_mode = 2 # PicoSpatialMeshManager.VisualMode.RESKIN
			_:
				mesh_mode = 0 # PicoSpatialMeshManager.VisualMode.OCCLUSION
		_pico_mesh_manager.call("set_visual_mode", mesh_mode)


## Summary of the offline demo state, for the diagnostics panel.
func get_demo_diagnostics() -> Dictionary:
	return {
		"demo_mode": _demo_mode,
		"pipeline_active": _demo_pipeline_active,
		"layout_active": _demo_layout_active,
		"camera": {
			"capturing": _ondevice_ai_manager != null and bool(_ondevice_ai_manager.call("is_camera_capturing")),
		},
		"npu_mode": String(_ondevice_ai_manager.call("get_active_npu_mode")) if _ondevice_ai_manager != null and _ondevice_ai_manager.has_method("get_active_npu_mode") else "",
	}


func request_cloud_room_refinement(prompt_hint: String = "") -> bool:
	if _pico_mesh_manager == null or _cloud_api_client == null:
		return false
	var blocks: Array[Dictionary] = _pico_mesh_manager.call("get_mesh_blocks_snapshot")
	var ply_bytes: PackedByteArray = RoomMeshExporterScript.export_blocks_to_ply(blocks)
	if ply_bytes.is_empty():
		return false
	return bool(_cloud_api_client.call("refine_room_layout_from_ply", ply_bytes, prompt_hint))


func export_local_room_ply(filename: String = "room_scan.ply") -> Dictionary:
	if _pico_mesh_manager == null:
		return {"ok": false, "error": "PicoSpatialMeshManager no inicializado."}
	var blocks: Array[Dictionary] = _pico_mesh_manager.call("get_mesh_blocks_snapshot")
	if blocks.is_empty():
		return {"ok": false, "error": "Sin bloques de mesh escaneados todavía."}
	var ply_bytes: PackedByteArray = RoomMeshExporterScript.export_blocks_to_ply(blocks)
	if ply_bytes.is_empty():
		return {"ok": false, "error": "No se pudieron extraer vértices del mesh."}

	var clean_name := filename.get_file()
	if clean_name.is_empty():
		clean_name = "room_scan.ply"

	var target_dirs: PackedStringArray = PackedStringArray(["user://exports"])
	if OS.has_feature("android"):
		target_dirs = PackedStringArray([
			PicoOnDeviceAiManagerScript.ANDROID_EXT_EXPORTS_DIR,
			"user://exports",
		])

	for dir_path in target_dirs:
		var mk_err := DirAccess.make_dir_recursive_absolute(dir_path)
		if mk_err != OK and not DirAccess.dir_exists_absolute(dir_path):
			continue
		var full_path := dir_path.path_join(clean_name)
		var f := FileAccess.open(full_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(ply_bytes)
			f.flush()
			return {
				"ok": true,
				"path": full_path,
				"bytes": ply_bytes.size(),
				"blocks": blocks.size(),
			}

	return {"ok": false, "error": "No se pudo escribir el archivo .ply en almacenamiento local."}


func _on_cloud_room_layout_received(layout: Dictionary) -> void:
	if _room_layout_builder != null:
		_room_layout_builder.call("build_from_layout", layout)
		if _demo_mode:
			if _room_layout_builder.has_method("set_visual_mode"):
				_room_layout_builder.call("set_visual_mode", 1)
		else:
			_room_layout_builder.call("save_layout", layout)
	_demo_layout_active = _demo_mode
	demo_room_refined.emit(layout)


func _on_cloud_vlm_analysis_received(text: String, _raw: Dictionary) -> void:
	demo_nim_analysis_ready.emit(text)


func _on_pico_first_mesh_received() -> void:
	_sync_plane_visibility()


func _on_pico_mesh_snapshot(_total_blocks: int, _updated_blocks: int, _removed_blocks: int) -> void:
	_sync_plane_visibility()


## Hides only the coarse plane *visuals* once the live mesh has enough coverage.
## Plane colliders always stay enabled: they are the cheapest room collision.
func _sync_plane_visibility() -> void:
	var hide_plane_visuals := prefer_pico_spatial_mesh and _pico_mesh_block_count() >= PLANE_HIDE_MIN_BLOCKS
	for tracker_name in _planes.keys():
		var entry: Dictionary = _planes[tracker_name]
		var mesh_instance: MeshInstance3D = entry.get("mesh", null)
		if is_instance_valid(mesh_instance):
			mesh_instance.visible = not hide_plane_visuals
		var collision: CollisionShape3D = entry.get("collision", null)
		if is_instance_valid(collision):
			collision.disabled = false


func _pico_mesh_block_count() -> int:
	if _pico_mesh_manager == null or not is_instance_valid(_pico_mesh_manager):
		return 0
	var stats: Dictionary = _pico_mesh_manager.call("get_stats")
	return int(stats.get("active_blocks", 0))


func _exit_tree() -> void:
	_disconnect_sensing_signals()
	if XRServer.tracker_added.is_connected(_on_tracker_added):
		XRServer.tracker_added.disconnect(_on_tracker_added)
	if XRServer.tracker_removed.is_connected(_on_tracker_removed):
		XRServer.tracker_removed.disconnect(_on_tracker_removed)


func _on_tracker_added(tracker_name: StringName, type: int) -> void:
	if type == XRServer.TRACKER_ANCHOR:
		_add_plane(tracker_name)


func _on_tracker_removed(tracker_name: StringName, type: int) -> void:
	if type != XRServer.TRACKER_ANCHOR or not _planes.has(tracker_name):
		return
	var entry: Dictionary = _planes[tracker_name]
	var anchor: Node3D = entry["anchor"]
	if is_instance_valid(anchor):
		anchor.queue_free()
	_planes.erase(tracker_name)


func _add_plane(tracker_name: StringName) -> void:
	if _planes.has(tracker_name):
		return
	var tracker: Variant = XRServer.get_tracker(tracker_name)
	if tracker == null or tracker.get_class() != "OpenXRPlaneTracker":
		return

	var anchor := XRAnchor3D.new()
	anchor.name = "Plane_" + String(tracker_name).replace("/", "_")
	anchor.tracker = tracker_name
	anchor.pose = "default"

	var body := StaticBody3D.new()
	var mesh_instance := MeshInstance3D.new()
	var collision := CollisionShape3D.new()
	body.add_child(mesh_instance)
	body.add_child(collision)
	anchor.add_child(body)
	add_child(anchor)

	var material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = "shader_type spatial;\nrender_mode unshaded, depth_draw_always, cull_disabled;\nvoid fragment() { ALBEDO = vec3(0.0); ALPHA = 0.0; }\n"
	material.shader = shader
	mesh_instance.material_override = material

	# Plane colliders are always active; only the visual mesh may be hidden.
	collision.disabled = false
	if prefer_pico_spatial_mesh and _pico_mesh_block_count() >= PLANE_HIDE_MIN_BLOCKS:
		mesh_instance.visible = false

	_planes[tracker_name] = {
		"anchor": anchor,
		"body": body,
		"mesh": mesh_instance,
		"collision": collision,
	}

	if tracker.has_signal("mesh_changed"):
		tracker.mesh_changed.connect(_update_plane.bind(tracker_name))
	_update_plane(tracker_name)


func _update_plane(tracker_name: StringName) -> void:
	if not _planes.has(tracker_name):
		return
	var tracker: Variant = XRServer.get_tracker(tracker_name)
	if tracker == null:
		return
	var entry: Dictionary = _planes[tracker_name]
	var body: StaticBody3D = entry["body"]
	var mesh_instance: MeshInstance3D = entry["mesh"]
	var collision: CollisionShape3D = entry["collision"]

	if tracker.has_method("get_mesh_offset"):
		body.transform = tracker.get_mesh_offset()
	if tracker.has_method("get_mesh"):
		mesh_instance.mesh = tracker.get_mesh()
	if tracker.has_method("get_shape"):
		collision.shape = tracker.get_shape()
	collision.disabled = false
	_sync_plane_visibility()

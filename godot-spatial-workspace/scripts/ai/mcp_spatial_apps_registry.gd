class_name McpSpatialAppsRegistry
extends Node3D
## Maps MCP App outputs (`cost_telemetry`, `github_pr_board`, `spatial_room_twin`,
## `docs_knowledge_graph`, `terminal_task_runner`) into floating 3D Spatial
## Artifacts inside the Godot workspace and triggers linked workspace views.

signal artifact_spawned(artifact: Dictionary)
signal artifacts_cleared()

const MCP_APPS := {
	"mcp.cost_telemetry.hud": {
		"title": "Cost & Revolver Telemetry",
		"accent": Color(0.18, 0.92, 0.65, 1.0),
	},
	"mcp.github.pr_board": {
		"title": "OpenCode / GitHub PR Board",
		"accent": Color(0.22, 0.80, 1.00, 1.0),
	},
	"mcp.spatial_room.twin": {
		"title": "Orca Room Twin MCP",
		"accent": Color(0.96, 0.45, 0.82, 1.0),
	},
	"mcp.docs.knowledge_graph": {
		"title": "T3Code Research MCP",
		"accent": Color(0.68, 0.45, 0.98, 1.0),
	},
	"mcp.terminal.task_runner": {
		"title": "Agent Ops Task Pod",
		"accent": Color(0.98, 0.72, 0.22, 1.0),
	},
}

var _coordinator: Node = null
var _artifacts_root: Node3D = null
var _artifact_nodes: Dictionary = {}
var _artifact_records: Array[Dictionary] = []
var _time: float = 0.0


func _ready() -> void:
	_ensure_root()


func _process(delta: float) -> void:
	_time += delta
	var idx := 0
	for rec in _artifact_records:
		var node := rec.get("node", null) as Node3D
		if node != null and is_instance_valid(node):
			var base_y := float(rec.get("base_y", node.position.y))
			node.position.y = base_y + sin(_time * 1.8 + float(idx) * 0.9) * 0.012
			idx += 1


func set_coordinator(coord: Node) -> void:
	_coordinator = coord


func populate_from_agent_task(task: Dictionary) -> Array[Dictionary]:
	var spawned: Array[Dictionary] = []
	var artifacts: Variant = task.get("artifacts", [])
	if not (artifacts is Array):
		return spawned
	for item in artifacts:
		if item is Dictionary:
			var app_id := String(item.get("app_id", "mcp.terminal.task_runner"))
			var out := populate_artifact(app_id, item)
			if not out.is_empty():
				spawned.append(out)
	return spawned


func populate_artifact(app_id: String, payload: Dictionary = {}) -> Dictionary:
	_ensure_root()
	var meta: Dictionary = MCP_APPS.get(app_id, MCP_APPS["mcp.terminal.task_runner"])
	var accent: Color = meta.get("accent", Color(0.22, 0.80, 1.00, 1.0))
	var title := String(payload.get("title", meta.get("title", "MCP Spatial Artifact")))
	var subtitle := String(payload.get("subtitle", app_id))
	var body := String(payload.get("body", "MCP App lista y sincronizada en el espacio 3D."))

	var existing_rec: Dictionary = _artifact_nodes.get(app_id, {})
	var artifact_node: Node3D = existing_rec.get("node", null) as Node3D
	var slot_idx := int(existing_rec.get("slot_idx", _artifact_records.size()))

	if artifact_node == null or not is_instance_valid(artifact_node):
		artifact_node = _create_artifact_node(app_id, accent)
		var pos := _slot_position(slot_idx)
		artifact_node.position = pos
		artifact_node.rotation = _slot_rotation(pos)
		_artifacts_root.add_child(artifact_node)

		var rec := {
			"id": app_id,
			"app_id": app_id,
			"title": title,
			"node_name": artifact_node.name,
			"slot_idx": slot_idx,
			"base_y": pos.y,
			"position": pos,
			"node": artifact_node,
		}
		_artifact_nodes[app_id] = rec
		_artifact_records.append(rec)
		existing_rec = rec
	else:
		existing_rec["title"] = title

	_update_artifact_contents(artifact_node, accent, title, subtitle, body, payload)
	_apply_workspace_side_effects(app_id, payload)
	_apply_generative_side_effects(app_id, payload)

	var result := {
		"id": String(existing_rec["id"]),
		"app_id": app_id,
		"title": title,
		"node_name": String(existing_rec["node_name"]),
		"position": existing_rec["position"],
	}
	artifact_spawned.emit(result)
	return result


func clear_artifacts() -> void:
	_artifact_nodes.clear()
	_artifact_records.clear()
	if _artifacts_root != null and is_instance_valid(_artifacts_root):
		for child in _artifacts_root.get_children():
			child.queue_free()
	artifacts_cleared.emit()


func get_artifacts_count() -> int:
	return _artifact_records.size()


func get_artifact_summaries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rec in _artifact_records:
		out.append({
			"id": String(rec.get("id", "")),
			"app_id": String(rec.get("app_id", "")),
			"title": String(rec.get("title", "")),
			"node_name": String(rec.get("node_name", "")),
			"position": rec.get("position", Vector3.ZERO),
		})
	return out


func _ensure_root() -> void:
	if _artifacts_root != null and is_instance_valid(_artifacts_root):
		return
	_artifacts_root = Node3D.new()
	_artifacts_root.name = "McpSpatialArtifacts"
	add_child(_artifacts_root)


func _create_artifact_node(app_id: String, accent: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Artifact_" + app_id.replace(".", "_")

	var plate := MeshInstance3D.new()
	plate.name = "GlassPlate"
	var box := BoxMesh.new()
	box.size = Vector3(0.42, 0.25, 0.012)
	plate.mesh = box
	var plate_mat := StandardMaterial3D.new()
	plate_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plate_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plate_mat.albedo_color = Color(0.09, 0.05, 0.19, 0.88)
	plate.material_override = plate_mat
	root.add_child(plate)

	var rim := MeshInstance3D.new()
	rim.name = "AccentRim"
	var rim_box := BoxMesh.new()
	rim_box.size = Vector3(0.42, 0.018, 0.016)
	rim.mesh = rim_box
	rim.position = Vector3(0.0, 0.125, 0.0)
	var rim_mat := StandardMaterial3D.new()
	rim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim_mat.albedo_color = accent
	rim.material_override = rim_mat
	root.add_child(rim)

	var header_lbl := Label3D.new()
	header_lbl.name = "HeaderLabel"
	header_lbl.position = Vector3(-0.185, 0.092, 0.012)
	header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	header_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	header_lbl.pixel_size = 0.0012
	header_lbl.font_size = 24
	header_lbl.outline_size = 6
	header_lbl.modulate = accent
	header_lbl.outline_modulate = Color(0.03, 0.02, 0.08, 1.0)
	header_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_lbl.width = 320.0
	root.add_child(header_lbl)

	var sub_lbl := Label3D.new()
	sub_lbl.name = "SubtitleLabel"
	sub_lbl.position = Vector3(-0.185, 0.052, 0.012)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	sub_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	sub_lbl.pixel_size = 0.00105
	sub_lbl.font_size = 18
	sub_lbl.outline_size = 4
	sub_lbl.modulate = Color(0.80, 0.90, 1.0, 0.92)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.width = 340.0
	root.add_child(sub_lbl)

	var body_lbl := Label3D.new()
	body_lbl.name = "BodyLabel"
	body_lbl.position = Vector3(-0.185, 0.012, 0.012)
	body_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	body_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	body_lbl.pixel_size = 0.0010
	body_lbl.font_size = 18
	body_lbl.outline_size = 4
	body_lbl.modulate = Color(0.95, 0.97, 1.0, 1.0)
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_lbl.width = 360.0
	root.add_child(body_lbl)

	var bars_root := Node3D.new()
	bars_root.name = "TelemetryBars"
	bars_root.position = Vector3(-0.12, -0.095, 0.018)
	bars_root.visible = false
	for i in range(4):
		var bar := MeshInstance3D.new()
		bar.name = "Bar_%d" % i
		var bar_mesh := BoxMesh.new()
		bar_mesh.size = Vector3(0.042, 0.06, 0.012)
		bar.mesh = bar_mesh
		bar.position = Vector3(float(i) * 0.075, 0.03, 0.0)
		var bmat := StandardMaterial3D.new()
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bmat.albedo_color = accent.lerp(Color.WHITE, float(i) * 0.14)
		bar.material_override = bmat
		bars_root.add_child(bar)
	root.add_child(bars_root)

	return root


func _update_artifact_contents(
	node: Node3D,
	accent: Color,
	title: String,
	subtitle: String,
	body: String,
	payload: Dictionary
) -> void:
	var h := node.get_node_or_null("HeaderLabel") as Label3D
	if h != null:
		h.text = title
		h.modulate = accent
	var s := node.get_node_or_null("SubtitleLabel") as Label3D
	if s != null:
		s.text = subtitle
	var b := node.get_node_or_null("BodyLabel") as Label3D
	if b != null:
		b.text = body

	var bars_root := node.get_node_or_null("TelemetryBars") as Node3D
	if bars_root != null:
		var raw_bars: Variant = payload.get("bars", [])
		var has_bars: bool = (raw_bars is Array) and not (raw_bars as Array).is_empty()
		bars_root.visible = has_bars
		if has_bars:
			var arr: Array = raw_bars
			for i in range(mini(4, arr.size())):
				var bar := bars_root.get_node_or_null("Bar_%d" % i) as MeshInstance3D
				if bar != null:
					var norm := clampf(float(arr[i]), 0.15, 1.0)
					var height := 0.065 * norm
					bar.scale = Vector3(1.0, norm, 1.0)
					bar.position.y = height * 0.5


func _apply_workspace_side_effects(app_id: String, payload: Dictionary) -> void:
	if _coordinator == null or not is_instance_valid(_coordinator):
		return
	match app_id:
		"mcp.github.pr_board":
			if _coordinator.has_method("_on_run_requested"):
				_coordinator.call("_on_run_requested", String(payload.get("run_file", "index.js")))
		"mcp.docs.knowledge_graph":
			if _coordinator.has_method("add_reference_card"):
				_coordinator.call(
					"add_reference_card",
					String(payload.get("card_title", "MCP Knowledge")),
					String(payload.get("card_badge", "MCP APP")),
					String(payload.get("card_summary", "Artifact poblado desde MCP Docs Graph."))
				)
			var graph := _coordinator.get("_graph") as Node3D
			if graph != null:
				graph.visible = true
		"mcp.spatial_room.twin":
			var tree := get_tree()
			if tree != null:
				var env := tree.get_first_node_in_group("spatial_environment") as Node3D
				if env != null and env.has_method("enable_demo_mode") and env.has_method("is_demo_mode"):
					if not bool(env.call("is_demo_mode")):
						env.call("enable_demo_mode", true)
			if payload.has("spawn_note") and _coordinator.has_method("spawn_spatial_note"):
				_coordinator.call("spawn_spatial_note", String(payload["spawn_note"]), Color("#e0f2fe"))


func _slot_position(idx: int) -> Vector3:
	var positions := [
		Vector3(-0.78, 1.82, -0.94),
		Vector3(-0.26, 1.88, -1.04),
		Vector3(0.26, 1.88, -1.04),
		Vector3(0.78, 1.82, -0.94),
		Vector3(0.0, 1.02, -0.88),
	]
	if idx < positions.size():
		return positions[idx]
	var extra := idx - positions.size()
	return Vector3(-0.6 + float(extra % 4) * 0.40, 1.02 - float(extra / 4) * 0.28, -0.88)


func _slot_rotation(pos: Vector3) -> Vector3:
	var target := Vector3(0.0, 1.48, 0.1)
	var delta := target - pos
	delta.y = 0.0
	if delta.length_squared() < 0.001:
		return Vector3.ZERO
	return Vector3(0.0, atan2(delta.x, delta.z), 0.0)


func _apply_generative_side_effects(app_id: String, payload: Dictionary) -> void:
	if _coordinator == null or not is_instance_valid(_coordinator):
		return
	var spec_v: Variant = payload.get("spatial_ui", payload.get("volume_spec", payload.get("generative_part", null)))
	if (spec_v is Dictionary and not (spec_v as Dictionary).is_empty()) or (spec_v is String and not String(spec_v).strip_edges().is_empty()):
		if _coordinator.has_method("render_spatial_part"):
			_coordinator.call("render_spatial_part", spec_v, payload)
	var file_path: String = str(payload.get("file_path", payload.get("preview_file", ""))).strip_edges()
	if not file_path.is_empty() and _coordinator.has_method("preview_any_file"):
		_coordinator.call("preview_any_file", file_path, payload)
	var app_lower: String = app_id.to_lower()
	var web_url: String = str(payload.get("web_url", payload.get("url", "") if (app_lower.contains("web") or app_lower.contains("browser")) else "")).strip_edges()
	if not web_url.is_empty() and _coordinator.has_method("open_web_url"):
		_coordinator.call("open_web_url", web_url, str(payload.get("title", "")))
	var map_query: String = str(payload.get("map_query", "")).strip_edges()
	if not map_query.is_empty() and _coordinator.has_method("show_spatial_map"):
		_coordinator.call("show_spatial_map", map_query, payload)

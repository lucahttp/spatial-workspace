class_name McpSpatialAppsRegistry
extends Node3D
## Maps MCP App outputs (`cost_telemetry`, `github_pr_board`, `spatial_room_twin`,
## `docs_knowledge_graph`, `terminal_task_runner`) into floating 3D Spatial
## Artifacts inside the Godot workspace and triggers linked workspace views.
##
## Artifacts wear the visionOS frosted-glass card look with a bottom GrabBar
## (GrabBarCollider) and CloseOrb (CloseOrbCollider): pinch or grip the bar to
## move the card anywhere, click the close orb to dismiss it.

signal artifact_spawned(artifact: Dictionary)
signal artifacts_cleared()

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

const GRAB_COLLISION_LAYER := 2
const CARD_WIDTH := 0.42
const CARD_HEIGHT := 0.25
const CARD_GLASS_COLOR := Color(0.11, 0.12, 0.15, 0.84)
const CARD_BORDER_COLOR := Color(0.95, 0.97, 1.0, 0.18)
const CARD_BAR_WIDTH := 0.22
const GRAB_BAR_COLOR_IDLE := Color(0.95, 0.96, 0.98, 0.56)
const GRAB_BAR_COLOR_HOVER := Color(0.95, 0.96, 0.98, 0.88)
const GRAB_BAR_COLOR_DRAG := Color(0.95, 0.96, 0.98, 1.0)
const CLOSE_ORB_COLOR_IDLE := Color(0.92, 0.94, 0.98, 0.34)
const CLOSE_ORB_COLOR_HOVER := Color(0.96, 0.42, 0.44, 0.88)
const GRAB_BAR_LOCAL_Y := -0.162
const CLOSE_ORB_LOCAL_X := -0.15

const MCP_APPS := {
	"mcp.cost_telemetry.hud": {
		"title": "Cost & Revolver Telemetry",
		"accent": Color(0.78, 0.86, 0.84, 1.0),
	},
	"mcp.github.pr_board": {
		"title": "OpenCode / GitHub PR Board",
		"accent": Color(0.80, 0.86, 0.94, 1.0),
	},
	"mcp.spatial_room.twin": {
		"title": "Orca Room Twin MCP",
		"accent": Color(0.92, 0.82, 0.86, 1.0),
	},
	"mcp.docs.knowledge_graph": {
		"title": "T3Code Research MCP",
		"accent": Color(0.86, 0.84, 0.94, 1.0),
	},
	"mcp.terminal.task_runner": {
		"title": "Agent Ops Task Pod",
		"accent": Color(0.92, 0.88, 0.80, 1.0),
	},
}

var _coordinator: Node = null
var _artifacts_root: Node3D = null
var _artifact_nodes: Dictionary = {}
var _artifact_records: Array[Dictionary] = []
var _time: float = 0.0
var _xr: XRManagerScript = null

# Active drag state (one card at a time).
var _drag_rec: Dictionary = {}
var _drag_node: Node3D = null
var _drag_hand := -1
var _drag_via_pinch := false
var _drag_direct := false
var _drag_depth := 0.0
var _drag_offset := Vector3.ZERO
var _trigger_consumed: Array[bool] = [false, false]
var _close_consumed: Array[bool] = [false, false]


func _ready() -> void:
	_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_ensure_root()


func _process(delta: float) -> void:
	_time += delta
	if _xr == null and is_inside_tree():
		_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_process_active_drag(delta)
	if _xr != null:
		if _process_close_orb_clicks():
			return
		_process_grab_starts()
	_process_hover_styles()
	var idx := 0
	for rec in _artifact_records:
		var node := rec.get("node", null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		_sync_artifact_colliders(node)
		if node == _drag_node:
			rec["position"] = node.position
			continue
		var base_y := float(rec.get("base_y", node.position.y))
		node.position.y = base_y + sin(_time * 1.8 + float(idx) * 0.9) * 0.012
		rec["position"] = node.position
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
	var accent: Color = meta.get("accent", Color(0.86, 0.90, 0.96, 1.0))
	var title := String(payload.get("title", meta.get("title", "MCP Artifact")))
	var subtitle := String(payload.get("subtitle", app_id))
	var body := String(payload.get("body", "MCP listo"))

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
	_reset_drag()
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


func _make_unshaded_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat


func _create_artifact_node(app_id: String, accent: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Artifact_" + app_id.replace(".", "_")

	var border := MeshInstance3D.new()
	border.name = "GlassBorder"
	var border_box := BoxMesh.new()
	border_box.size = Vector3(CARD_WIDTH + 0.008, CARD_HEIGHT + 0.008, 0.008)
	border.mesh = border_box
	border.position = Vector3(0.0, 0.0, -0.004)
	border.material_override = _make_unshaded_mat(CARD_BORDER_COLOR)
	border.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(border)

	var plate := MeshInstance3D.new()
	plate.name = "GlassPlate"
	var box := BoxMesh.new()
	box.size = Vector3(CARD_WIDTH, CARD_HEIGHT, 0.012)
	plate.mesh = box
	var plate_mat := StandardMaterial3D.new()
	plate_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plate_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plate_mat.albedo_color = CARD_GLASS_COLOR
	plate.material_override = plate_mat
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(plate)

	var rim := MeshInstance3D.new()
	rim.name = "AccentRim"
	var rim_box := BoxMesh.new()
	rim_box.size = Vector3(CARD_WIDTH, 0.003, 0.014)
	rim.mesh = rim_box
	rim.position = Vector3(0.0, CARD_HEIGHT * 0.5 - 0.002, 0.0)
	var hairline := accent.lerp(Color(0.95, 0.97, 1.0, 1.0), 0.45)
	hairline.a = 0.55
	rim.material_override = _make_unshaded_mat(hairline)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rim)

	var header_lbl := Label3D.new()
	header_lbl.name = "HeaderLabel"
	header_lbl.position = Vector3(-0.185, 0.092, 0.012)
	header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	header_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	header_lbl.pixel_size = 0.0012
	header_lbl.font_size = 24
	header_lbl.outline_size = 6
	header_lbl.modulate = Color(0.96, 0.97, 0.99, 0.98)
	header_lbl.outline_modulate = Color(0.05, 0.06, 0.08, 0.9)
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
	sub_lbl.modulate = Color(0.74, 0.78, 0.85, 0.92)
	sub_lbl.outline_modulate = Color(0.05, 0.06, 0.08, 0.75)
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
	body_lbl.modulate = Color(0.94, 0.96, 0.99, 0.96)
	body_lbl.outline_modulate = Color(0.05, 0.06, 0.08, 0.75)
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
		var bmat := _make_unshaded_mat(accent.lerp(Color(0.95, 0.97, 1.0, 1.0), 0.25 + float(i) * 0.12))
		bar.material_override = bmat
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bars_root.add_child(bar)
	root.add_child(bars_root)

	_build_artifact_grab_bar(root)
	return root


func _build_artifact_grab_bar(root: Node3D) -> void:
	var bar_root := Node3D.new()
	bar_root.name = "GrabBar"
	bar_root.position = Vector3(0.0, GRAB_BAR_LOCAL_Y, 0.020)
	root.add_child(bar_root)

	var pill_mesh := MeshInstance3D.new()
	pill_mesh.name = "GrabBarPill"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.007
	capsule.height = CARD_BAR_WIDTH
	capsule.radial_segments = 12
	capsule.rings = 4
	pill_mesh.mesh = capsule
	pill_mesh.rotation = Vector3(0.0, 0.0, PI * 0.5)
	pill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pill_mat := _make_unshaded_mat(GRAB_BAR_COLOR_IDLE)
	pill_mesh.material_override = pill_mat
	bar_root.add_child(pill_mesh)

	var bar_area := Area3D.new()
	bar_area.name = "GrabBarCollider"
	bar_area.collision_layer = GRAB_COLLISION_LAYER
	bar_area.collision_mask = 0
	bar_area.monitorable = true
	bar_area.monitoring = false
	var bar_shape := CollisionShape3D.new()
	var bar_box := BoxShape3D.new()
	bar_box.size = Vector3(CARD_BAR_WIDTH + 0.02, 0.036, 0.036)
	bar_shape.shape = bar_box
	bar_area.add_child(bar_shape)
	bar_root.add_child(bar_area)

	var orb_mesh := MeshInstance3D.new()
	orb_mesh.name = "CloseOrb"
	var sphere := SphereMesh.new()
	sphere.radius = 0.015
	sphere.height = 0.030
	sphere.radial_segments = 16
	sphere.rings = 8
	orb_mesh.mesh = sphere
	orb_mesh.position = Vector3(CLOSE_ORB_LOCAL_X, 0.0, 0.0)
	orb_mesh.scale = Vector3(1.0, 1.0, 0.35)
	orb_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var orb_mat := _make_unshaded_mat(CLOSE_ORB_COLOR_IDLE)
	orb_mesh.material_override = orb_mat
	bar_root.add_child(orb_mesh)

	var glyph := Label3D.new()
	glyph.name = "CloseGlyph"
	glyph.text = "x"
	glyph.font_size = 28
	glyph.pixel_size = 0.00055
	glyph.position = Vector3(CLOSE_ORB_LOCAL_X, 0.0, 0.008)
	glyph.modulate = Color(0.96, 0.98, 1.0, 0.94)
	glyph.outline_size = 0
	glyph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar_root.add_child(glyph)

	var orb_area := Area3D.new()
	orb_area.name = "CloseOrbCollider"
	orb_area.position = Vector3(CLOSE_ORB_LOCAL_X, 0.0, 0.0)
	orb_area.collision_layer = GRAB_COLLISION_LAYER
	orb_area.collision_mask = 0
	orb_area.monitorable = true
	orb_area.monitoring = false
	var orb_shape := CollisionShape3D.new()
	var orb_box := BoxShape3D.new()
	orb_box.size = Vector3(0.044, 0.044, 0.036)
	orb_shape.shape = orb_box
	orb_area.add_child(orb_shape)
	bar_root.add_child(orb_area)


func _sync_artifact_colliders(node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var active: bool = node.is_visible_in_tree() if node.is_inside_tree() else node.visible
	for path in ["GrabBar/GrabBarCollider", "GrabBar/CloseOrbCollider"]:
		var area := node.get_node_or_null(path) as Area3D
		if area != null:
			area.collision_layer = GRAB_COLLISION_LAYER if active else 0
			area.monitorable = active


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
		h.modulate = Color(0.96, 0.97, 0.99, 0.98)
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
	var rim := node.get_node_or_null("AccentRim") as MeshInstance3D
	if rim != null:
		var rim_mat := rim.material_override as StandardMaterial3D
		if rim_mat != null:
			var hairline := accent.lerp(Color(0.95, 0.97, 1.0, 1.0), 0.45)
			hairline.a = 0.55
			rim_mat.albedo_color = hairline


# --- Artifact GrabBar / CloseOrb interaction -------------------------------

func _hit_artifact_grab_bar(node: Node3D, hand: int) -> Dictionary:
	if _xr == null or node == null:
		return {}
	var bar_root := node.get_node_or_null("GrabBar") as Node3D
	if bar_root == null:
		return {}
	var half_x: float = CARD_BAR_WIDTH * 0.5 + 0.01
	if _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				var local_g: Vector3 = bar_root.to_local(gp)
				if absf(local_g.x) <= half_x and absf(local_g.y) <= 0.032 and absf(local_g.z) <= 0.048:
					return {"position": gp, "direct": true}
	if _xr.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			var tip_pos: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
			var local_t: Vector3 = bar_root.to_local(tip_pos)
			if absf(local_t.x) <= half_x and absf(local_t.y) <= 0.032 and absf(local_t.z) <= 0.048:
				return {"position": tip_pos, "direct": true}
	var bar_area := node.get_node_or_null("GrabBar/GrabBarCollider") as Area3D
	if bar_area != null and get_world_3d() != null:
		var origin: Vector3 = _xr.get_aim_origin(hand)
		var direction: Vector3 = _xr.get_aim_direction(hand)
		if direction.length_squared() > 0.0001:
			var query := PhysicsRayQueryParameters3D.create(origin, origin + direction.normalized() * 10.0, GRAB_COLLISION_LAYER)
			query.collide_with_areas = true
			query.collide_with_bodies = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty() and hit.get("collider") == bar_area:
				return {"position": hit["position"] as Vector3, "direct": false}
	return {}


func _hit_artifact_close(node: Node3D, hand: int) -> bool:
	if _xr == null or node == null:
		return false
	var orb_mesh := node.get_node_or_null("GrabBar/CloseOrb") as MeshInstance3D
	if orb_mesh == null:
		return false
	# Ray only: no fingertip-proximity clicks.
	var orb_area := node.get_node_or_null("GrabBar/CloseOrbCollider") as Area3D
	if orb_area != null and get_world_3d() != null:
		var origin: Vector3 = _xr.get_aim_origin(hand)
		var direction: Vector3 = _xr.get_aim_direction(hand)
		if direction.length_squared() > 0.0001:
			var query := PhysicsRayQueryParameters3D.create(origin, origin + direction.normalized() * 10.0, GRAB_COLLISION_LAYER)
			query.collide_with_areas = true
			query.collide_with_bodies = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty() and hit.get("collider") == orb_area:
				return true
	return false


func _process_hover_styles() -> void:
	if _xr == null:
		return
	for rec in _artifact_records:
		var node := rec.get("node", null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var hovered_bar := false
		var hovered_close := false
		for hand: int in [0, 1]:
			if not hovered_bar and not _hit_artifact_grab_bar(node, hand).is_empty():
				hovered_bar = true
			if _hit_artifact_close(node, hand):
				hovered_close = true
		var pill := node.get_node_or_null("GrabBar/GrabBarPill") as MeshInstance3D
		if pill != null:
			var pill_mat := pill.material_override as StandardMaterial3D
			if pill_mat != null:
				if node == _drag_node:
					pill_mat.albedo_color = GRAB_BAR_COLOR_DRAG
				elif hovered_bar:
					pill_mat.albedo_color = GRAB_BAR_COLOR_HOVER
				else:
					pill_mat.albedo_color = GRAB_BAR_COLOR_IDLE
		var orb := node.get_node_or_null("GrabBar/CloseOrb") as MeshInstance3D
		if orb != null:
			var orb_mat := orb.material_override as StandardMaterial3D
			if orb_mat != null:
				orb_mat.albedo_color = CLOSE_ORB_COLOR_HOVER if hovered_close else CLOSE_ORB_COLOR_IDLE


func _process_close_orb_clicks() -> bool:
	var rec_to_close: Dictionary = {}
	for rec in _artifact_records:
		var node := rec.get("node", null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		for hand: int in [0, 1]:
			var on_orb: bool = _hit_artifact_close(node, hand)
			var close_armed := true
			if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
				close_armed = bool(_xr.call("is_hand_pointer_armed", hand))
			if on_orb and close_armed and _xr.is_trigger_just_pressed(hand):
				if not _close_consumed[hand] and not _trigger_consumed[hand]:
					_close_consumed[hand] = true
					_trigger_consumed[hand] = true
					rec_to_close = rec
					break
			elif not _xr.is_trigger_pressed(hand):
				_close_consumed[hand] = false
		if not rec_to_close.is_empty():
			break
	if rec_to_close.is_empty():
		for hand: int in [0, 1]:
			if not _xr.is_trigger_pressed(hand):
				_close_consumed[hand] = false
		return false
	_close_artifact(rec_to_close)
	return true


func _close_artifact(rec: Dictionary) -> void:
	var node := rec.get("node", null) as Node3D
	if node != null and node == _drag_node:
		_reset_drag()
	var app_id := String(rec.get("id", ""))
	_artifact_nodes.erase(app_id)
	for i in range(_artifact_records.size()):
		if _artifact_records[i].get("node") == node or String(_artifact_records[i].get("id", "")) == app_id:
			_artifact_records.remove_at(i)
			break
	if node != null and is_instance_valid(node):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()


func _find_artifact_grab_hit(hand: int) -> Dictionary:
	for rec in _artifact_records:
		var node := rec.get("node", null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var hit := _hit_artifact_grab_bar(node, hand)
		if not hit.is_empty():
			return {
				"rec": rec,
				"node": node,
				"position": hit["position"],
				"direct": bool(hit.get("direct", false)),
			}
	return {}


func _process_grab_starts() -> void:
	if _drag_node != null:
		return
	for hand: int in [0, 1]:
		if not _xr.is_trigger_pressed(hand):
			_trigger_consumed[hand] = false
	for hand: int in [0, 1]:
		if _xr.can_claim_grip_press(hand, self):
			var grip_hit := _find_artifact_grab_hit(hand)
			if not grip_hit.is_empty() and _xr.claim_grip(hand, self):
				_begin_artifact_drag(hand, grip_hit, false)
				return
		if _xr.can_claim_pinch_press(hand, self):
			var pinch_hit := _find_artifact_grab_hit(hand)
			if not pinch_hit.is_empty() and _xr.claim_pinch(hand, self):
				_begin_artifact_drag(hand, pinch_hit, true)
				return


func _begin_artifact_drag(hand: int, hit: Dictionary, via_pinch: bool) -> void:
	var node := hit.get("node", null) as Node3D
	if node == null or not is_instance_valid(node):
		return
	var rec: Dictionary = hit.get("rec", {}) as Dictionary
	var pos: Vector3 = hit.get("position", node.global_position) as Vector3
	_drag_node = node
	_drag_rec = rec
	_drag_hand = hand
	_drag_via_pinch = via_pinch
	_drag_direct = bool(hit.get("direct", false))
	_drag_depth = 0.0 if _drag_direct else maxf(_xr.get_aim_origin(hand).distance_to(pos), 0.12)
	_drag_offset = node.global_position - pos
	rec["position"] = node.position
	rec["base_y"] = node.position.y
	SpatialAudioScript.play_grab(get_tree(), pos)


func _point_for_hand(hand: int, direct: bool, depth: float) -> Vector3:
	if direct and _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	var origin: Vector3 = _xr.get_aim_origin(hand)
	var direction: Vector3 = _xr.get_aim_direction(hand)
	if direction.length_squared() > 0.0001:
		return origin + direction.normalized() * depth
	return origin


func _process_active_drag(_delta: float) -> void:
	if _drag_node == null or not is_instance_valid(_drag_node):
		_reset_drag()
		return
	if _xr == null:
		_reset_drag()
		return
	var holding: bool = _xr.is_trigger_pressed(_drag_hand) if _drag_via_pinch else _xr.is_grip_pressed(_drag_hand)
	if not holding:
		if _drag_via_pinch:
			_xr.release_pinch(_drag_hand, self)
		else:
			_xr.release_grip(_drag_hand, self)
		if not _drag_rec.is_empty():
			_drag_rec["base_y"] = _drag_node.position.y
			_drag_rec["position"] = _drag_node.position
		SpatialAudioScript.play_release(get_tree(), _drag_node.global_position)
		_reset_drag()
		return
	var point: Vector3 = _point_for_hand(_drag_hand, _drag_direct, _drag_depth)
	if point != Vector3.ZERO:
		_drag_node.global_position = point + _drag_offset
		if not _drag_rec.is_empty():
			_drag_rec["position"] = _drag_node.position


func _reset_drag() -> void:
	_drag_rec = {}
	_drag_node = null
	_drag_hand = -1
	_drag_via_pinch = false
	_drag_direct = false
	_drag_depth = 0.0
	_drag_offset = Vector3.ZERO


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
					String(payload.get("card_summary", "Fuente MCP."))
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
				_coordinator.call("spawn_spatial_note", String(payload["spawn_note"]), Color("#eef2f7"))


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

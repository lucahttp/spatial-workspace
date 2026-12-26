class_name SpatialWorkspaceLayout
extends RefCounted
## Owns XR layout persistence, responsive device profiles, and locked
## surface anchor save/restore via SpaceController.

const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

func _xr_layout_panels(ws: Node) -> Dictionary:
	return {
		"studio": ws._studio,
		"preview": ws._preview,
		"transcript": ws._transcript,
		"spatial_lab": ws._spatial_lab,
		"orchestrator_hub": ws._orchestrator_hub,
	}


func _on_panel_drag_ended(ws: Node) -> void:
	if ws.current_profile == ws.DeviceProfile.MR_XR_VR:
		save_xr_layout(ws)
	save_locked_surface_anchors(ws)


## Auto-saves the surface anchor as soon as a panel welds itself to a wall or
## table, so a restart can restore the same placement.
func _on_panel_placement_state_changed(ws: Node, state: String, _surface_meta: Dictionary) -> void:
	if state == "surface_locked":
		save_locked_surface_anchors(ws)


func save_xr_layout(ws: Node) -> bool:
	var data := {}
	var panels := _xr_layout_panels(ws)
	for key: String in panels.keys():
		var panel := panels[key] as Node3D
		if panel == null:
			continue
		data[key] = {
			"pos": [panel.position.x, panel.position.y, panel.position.z],
			"rot": [panel.rotation.x, panel.rotation.y, panel.rotation.z],
			"scale": [panel.scale.x, panel.scale.y, panel.scale.z],
			"visible": panel.visible,
		}
	var f := FileAccess.open(ws.XR_LAYOUT_SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.flush()
	return true


func load_xr_layout(ws: Node) -> bool:
	if not FileAccess.file_exists(ws.XR_LAYOUT_SAVE_PATH):
		return false
	var raw_txt := FileAccess.get_file_as_string(ws.XR_LAYOUT_SAVE_PATH)
	if raw_txt.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed
	var panels := _xr_layout_panels(ws)
	for key: String in panels.keys():
		var panel := panels[key] as Node3D
		if panel == null or not data.has(key):
			continue
		var entry_var: Variant = data[key]
		if not (entry_var is Dictionary):
			continue
		var entry: Dictionary = entry_var
		var pos_arr: Variant = entry.get("pos", null)
		var rot_arr: Variant = entry.get("rot", null)
		var scl_arr: Variant = entry.get("scale", null)
		if pos_arr is Array and (pos_arr as Array).size() == 3:
			var p: Array = pos_arr
			panel.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		if rot_arr is Array and (rot_arr as Array).size() == 3:
			var r: Array = rot_arr
			panel.rotation = Vector3(float(r[0]), float(r[1]), float(r[2]))
		if scl_arr is Array and (scl_arr as Array).size() == 3:
			var s: Array = scl_arr
			panel.scale = Vector3(float(s[0]), float(s[1]), float(s[2]))
		if entry.has("visible"):
			panel.visible = bool(entry["visible"])
	return true


func reset_xr_layout(ws: Node) -> void:
	if FileAccess.file_exists(ws.XR_LAYOUT_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ws.XR_LAYOUT_SAVE_PATH))
	for node in [ws._studio, ws._preview, ws._carousel, ws._orb, ws._graph, ws._pads, ws._transcript, ws._spatial_lab, ws._orchestrator_hub, ws._bars]:
		if node != null and ws._initial_transforms.has(node):
			node.transform = ws._initial_transforms[node]
	if ws._studio != null:
		ws._studio.visible = false
	if ws._preview != null:
		ws._preview.visible = false
	if ws._transcript != null:
		ws._transcript.visible = true
	if ws._orchestrator_hub != null:
		ws._orchestrator_hub.visible = true
	if ws._help_window != null and is_instance_valid(ws._help_window):
		ws._help_window.visible = false
	if ws._launcher != null:
		ws._launcher.visible = true
	if ws._orb != null:
		ws._orb.position = Vector3(0.0, 1.56, -0.96)
		ws._orb.rotation = Vector3.ZERO
		ws._orb.scale = Vector3.ONE
		ws._orb.visible = true
	ws._launcher_signature = ""
	ws._refresh_launcher_entries()
	SpatialAudioScript.play_chime(ws.get_tree())

func _panel_anchor_key(ws: Node, panel: Node3D) -> String:
	if panel == null or not is_instance_valid(panel):
		return ""
	var key: String = ""
	if ws._scene_registry != null:
		key = ws._scene_registry.get_node_id(panel)
	if not key.is_empty():
		return key
	return "%s%s" % [ws.ANCHOR_PANEL_KEY_PREFIX, String(panel.name)]


## Every panel/volume currently owned by the workspace, including detached
## panels and generative parts.
func _anchorable_spatial_nodes(ws: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for panel_node in [ws._studio, ws._preview, ws._transcript, ws._spatial_lab, ws._orchestrator_hub, ws._carousel, ws._graph, ws._pads]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d):
			out.append(p3d)
	for det_var in ws._detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d):
			out.append(det_p3d)
	for rec_v in ws._generative_parts.values():
		if rec_v is Dictionary:
			var gn_var: Variant = (rec_v as Dictionary).get("node", null)
			if gn_var is Node3D and is_instance_valid(gn_var as Node3D):
				out.append(gn_var as Node3D)
	return out


## Finds an active panel by its persistence key.
func _find_anchor_panel(ws: Node, key: String) -> Node3D:
	if key.is_empty():
		return null
	for node in _anchorable_spatial_nodes(ws):
		if _panel_anchor_key(ws, node) == key:
			return node
	return null


## Persists the anchors of every panel or note currently welded to a surface.
func save_locked_surface_anchors(ws: Node) -> bool:
	var env: Node3D = ws._get_spatial_environment()
	if env == null or not env.has_method("save_surface_anchors"):
		return false
	var anchors: Dictionary = {}
	for node in _anchorable_spatial_nodes(ws):
		if not node.has_method("get_placement_state") or not node.has_method("get_surface_anchor_record"):
			continue
		var state: String = str(node.call("get_placement_state"))
		if state != "surface_locked":
			continue
		var rec_var: Variant = node.call("get_surface_anchor_record")
		if not (rec_var is Dictionary):
			continue
		var rec: Dictionary = rec_var
		if rec.is_empty():
			continue
		var key: String = _panel_anchor_key(ws, node)
		if key.is_empty():
			continue
		anchors[key] = {
			"type": "panel",
			"panel_id": key,
			"panel_name": String(node.name),
			"record": rec,
		}
	for note in ws._spatial_notes:
		if not is_instance_valid(note):
			continue
		if not note.has_method("is_surface_locked") or not bool(note.call("is_surface_locked")):
			continue
		if not note.has_method("get_anchor_data"):
			continue
		var note_rec_var: Variant = note.call("get_anchor_data")
		if not (note_rec_var is Dictionary):
			continue
		var note_rec: Dictionary = note_rec_var
		var note_key: String = "%s%s" % [ws.ANCHOR_NOTE_KEY_PREFIX, String(note.name)]
		anchors[note_key] = {
			"type": "note",
			"note_id": String(note.name),
			"record": note_rec,
		}
	if anchors.is_empty():
		return false
	if ws._space != null:
		return ws._space.save_anchors(anchors)
	return bool(env.call("save_surface_anchors", anchors))


## Restores every persisted locked surface anchor that matches an active panel
## or note. Unmatched records stay queued until their panel is recreated.
func restore_locked_surface_anchors(ws: Node) -> int:
	var anchors: Dictionary = {}
	if ws._space != null:
		anchors = ws._space.load_anchors()
	else:
		var env: Node3D = ws._get_spatial_environment()
		if env == null or not env.has_method("load_surface_anchors"):
			return 0
		var anchors_var: Variant = env.call("load_surface_anchors")
		if not (anchors_var is Dictionary):
			return 0
		anchors = anchors_var as Dictionary
	var restored: int = 0
	for key_v in anchors.keys():
		var key: String = str(key_v)
		var entry_var: Variant = anchors[key_v]
		if not (entry_var is Dictionary):
			continue
		var entry: Dictionary = entry_var
		var rec_var: Variant = entry.get("record", null)
		if not (rec_var is Dictionary):
			continue
		var rec: Dictionary = rec_var
		if rec.is_empty():
			continue
		var kind: String = str(entry.get("type", "panel"))
		if kind == "note":
			if _apply_note_anchor_record(ws, key, rec):
				restored += 1
			else:
				ws._pending_surface_anchors[key] = entry.duplicate(true)
			continue
		var panel: Node3D = _find_anchor_panel(ws, key)
		if panel != null and panel.has_method("apply_surface_anchor_record"):
			panel.call("apply_surface_anchor_record", rec)
			restored += 1
		else:
			ws._pending_surface_anchors[key] = entry.duplicate(true)
	return restored


## Applies a queued anchor record once its panel exists again.
func _apply_pending_surface_anchor(ws: Node, panel: Node3D) -> void:
	if panel == null or not is_instance_valid(panel) or ws._pending_surface_anchors.is_empty():
		return
	var key: String = _panel_anchor_key(ws, panel)
	if key.is_empty() or not ws._pending_surface_anchors.has(key):
		return
	var entry_var: Variant = ws._pending_surface_anchors.get(key, null)
	ws._pending_surface_anchors.erase(key)
	if not (entry_var is Dictionary):
		return
	var rec_var: Variant = (entry_var as Dictionary).get("record", null)
	if rec_var is Dictionary and panel.has_method("apply_surface_anchor_record"):
		panel.call("apply_surface_anchor_record", rec_var as Dictionary)


func _apply_note_anchor_record(ws: Node, note_key: String, rec: Dictionary) -> bool:
	var note_id: String = note_key.trim_prefix(ws.ANCHOR_NOTE_KEY_PREFIX)
	for note in ws._spatial_notes:
		if not is_instance_valid(note):
			continue
		if String(note.name) != note_id:
			continue
		if note.has_method("apply_anchor_data"):
			note.call("apply_anchor_data", rec)
			return true
	return false


func _restore_surface_anchors_startup(ws: Node) -> void:
	if not ws.is_inside_tree():
		return
	restore_locked_surface_anchors(ws)


## Propagates mesh scanning cadence rules to the PICO spatial mesh manager.

func apply_device_profile(ws: Node, profile: int, animated: bool = true) -> void:
	ws.current_profile = profile
	var tween: Tween = null
	if animated and ws.is_inside_tree():
		tween = ws.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	
	match profile:
		ws.DeviceProfile.MR_XR_VR:
			_apply_xr_layout(ws, tween)
			ws._status("Layout: XR 6DoF")
		ws.DeviceProfile.DESKTOP:
			_apply_desktop_layout(ws, tween)
			ws._status("Layout: Desktop")
		ws.DeviceProfile.TABLET:
			_apply_tablet_layout(ws, tween)
			ws._status("Layout: Tablet")
		ws.DeviceProfile.MOBILE:
			_apply_mobile_layout(ws, tween)
			ws._status("Layout: Mobile")
		ws.DeviceProfile.TV:
			_apply_tv_layout(ws, tween)
			ws._status("Layout: TV")


func _apply_desktop_layout(ws: Node, tween: Tween) -> void:
	_animate_node(ws, tween, ws._preview, Vector3(0.0, 1.48, -1.65), Vector3.ZERO, Vector3.ONE)
	_animate_node(ws, tween, ws._studio, Vector3(-1.35, 1.48, -1.65), Vector3(0, deg_to_rad(18), 0), Vector3.ONE)
	_animate_node(ws, tween, ws._transcript, Vector3(-1.05, 1.48, -1.28), Vector3(0, deg_to_rad(16), 0), Vector3.ONE)
	_animate_node(ws, tween, ws._orchestrator_hub, Vector3(0.0, 1.48, -1.25), Vector3.ZERO, Vector3.ONE)
	_animate_node(ws, tween, ws._spatial_lab, Vector3(1.05, 1.48, -1.28), Vector3(0, deg_to_rad(-16), 0), Vector3.ONE)
	_animate_node(ws, tween, ws._orb, Vector3(0.0, 1.98, -1.25), Vector3.ZERO, Vector3.ONE)
	_animate_node(ws, tween, ws._carousel, Vector3(0.0, 0.96, -1.35), Vector3.ZERO, Vector3.ONE)
	_animate_node(ws, tween, ws._bars, Vector3(0.0, 0.90, -1.15), Vector3.ZERO, Vector3.ONE)
	if ws._studio != null: ws._studio.visible = false
	if ws._preview != null: ws._preview.visible = false
	if ws._transcript != null: ws._transcript.visible = true
	if ws._orchestrator_hub != null: ws._orchestrator_hub.visible = true
	if ws._spatial_lab != null: ws._spatial_lab.visible = true
	if ws._graph != null: ws._graph.visible = false
	if ws._pads != null: ws._pads.visible = false


func _apply_tablet_layout(ws: Node, tween: Tween) -> void:
	var s := Vector3(0.85, 0.85, 0.85)
	_animate_node(ws, tween, ws._preview, Vector3(0.0, 1.44, -1.45), Vector3.ZERO, s)
	_animate_node(ws, tween, ws._studio, Vector3(-0.78, 1.44, -1.45), Vector3(0, deg_to_rad(22), 0), s)
	_animate_node(ws, tween, ws._transcript, Vector3(-0.78, 1.44, -1.30), Vector3(0, deg_to_rad(22), 0), s)
	_animate_node(ws, tween, ws._orchestrator_hub, Vector3(0.0, 1.44, -1.30), Vector3.ZERO, s)
	_animate_node(ws, tween, ws._spatial_lab, Vector3(0.78, 1.44, -1.30), Vector3(0, deg_to_rad(-22), 0), s)
	_animate_node(ws, tween, ws._orb, Vector3(0.0, 1.88, -1.30), Vector3.ZERO, Vector3(0.9, 0.9, 0.9))
	_animate_node(ws, tween, ws._carousel, Vector3(0.0, 0.96, -1.25), Vector3.ZERO, s)
	_animate_node(ws, tween, ws._bars, Vector3(0.0, 0.90, -1.15), Vector3.ZERO, s)
	if ws._studio != null: ws._studio.visible = false
	if ws._preview != null: ws._preview.visible = false
	if ws._transcript != null: ws._transcript.visible = true
	if ws._orchestrator_hub != null: ws._orchestrator_hub.visible = true
	if ws._spatial_lab != null: ws._spatial_lab.visible = true


func _apply_mobile_layout(ws: Node, tween: Tween) -> void:
	var s_prev := Vector3(0.72, 0.72, 0.72)
	var s_trans := Vector3(0.65, 0.65, 0.65)
	_animate_node(ws, tween, ws._orb, Vector3(0.0, 1.95, -1.15), Vector3.ZERO, Vector3(0.8, 0.8, 0.8))
	_animate_node(ws, tween, ws._orchestrator_hub, Vector3(0.0, 1.55, -1.18), Vector3.ZERO, s_prev)
	_animate_node(ws, tween, ws._preview, Vector3(0.0, 1.55, -1.28), Vector3.ZERO, s_prev)
	_animate_node(ws, tween, ws._transcript, Vector3(0.0, 1.08, -1.18), Vector3.ZERO, s_trans)
	_animate_node(ws, tween, ws._studio, Vector3(-1.3, 1.45, -1.3), Vector3(0, deg_to_rad(30), 0), Vector3(0.6, 0.6, 0.6))
	_animate_node(ws, tween, ws._bars, Vector3(0.0, 0.72, -1.10), Vector3.ZERO, Vector3(0.75, 0.75, 0.75))
	_animate_node(ws, tween, ws._spatial_lab, Vector3(0.0, 1.32, -1.28), Vector3.ZERO, s_prev)
	if ws._preview != null: ws._preview.visible = false
	if ws._orchestrator_hub != null: ws._orchestrator_hub.visible = true
	if ws._transcript != null: ws._transcript.visible = true
	if ws._spatial_lab != null: ws._spatial_lab.visible = false


func _apply_tv_layout(ws: Node, tween: Tween) -> void:
	var s := Vector3(1.35, 1.35, 1.35)
	_animate_node(ws, tween, ws._preview, Vector3(0.0, 1.55, -2.45), Vector3.ZERO, s)
	_animate_node(ws, tween, ws._studio, Vector3(-1.85, 1.55, -2.35), Vector3(0, deg_to_rad(24), 0), s)
	_animate_node(ws, tween, ws._transcript, Vector3(-1.55, 1.55, -2.15), Vector3(0, deg_to_rad(24), 0), s)
	_animate_node(ws, tween, ws._orchestrator_hub, Vector3(0.0, 1.55, -2.15), Vector3.ZERO, s)
	_animate_node(ws, tween, ws._spatial_lab, Vector3(1.55, 1.55, -2.15), Vector3(0, deg_to_rad(-24), 0), s)
	_animate_node(ws, tween, ws._orb, Vector3(0.0, 2.30, -2.15), Vector3.ZERO, Vector3(1.4, 1.4, 1.4))
	_animate_node(ws, tween, ws._carousel, Vector3(0.0, 0.95, -2.10), Vector3.ZERO, s)
	_animate_node(ws, tween, ws._bars, Vector3(0.0, 0.85, -1.95), Vector3.ZERO, Vector3(1.3, 1.3, 1.3))
	if ws._studio != null: ws._studio.visible = false
	if ws._preview != null: ws._preview.visible = false
	if ws._transcript != null: ws._transcript.visible = true
	if ws._orchestrator_hub != null: ws._orchestrator_hub.visible = true
	if ws._spatial_lab != null: ws._spatial_lab.visible = true


func _apply_xr_layout(ws: Node, tween: Tween) -> void:
	for node in [ws._studio, ws._preview, ws._carousel, ws._orb, ws._graph, ws._pads, ws._transcript, ws._spatial_lab, ws._orchestrator_hub, ws._bars]:
		if node != null and ws._initial_transforms.has(node):
			var initial_t: Transform3D = ws._initial_transforms[node]
			_animate_node(ws, tween, node, initial_t.origin, initial_t.basis.get_euler(), initial_t.basis.get_scale())
	if ws._studio != null:
		ws._studio.visible = false
	if ws._preview != null:
		ws._preview.visible = false
	if ws._transcript != null:
		ws._transcript.visible = false
	if ws._orchestrator_hub != null:
		ws._orchestrator_hub.visible = false
	if ws._spatial_lab != null:
		ws._spatial_lab.visible = false
	if ws._carousel != null:
		ws._carousel.visible = false
	if ws._graph != null:
		ws._graph.visible = false
	if ws._pads != null:
		ws._pads.visible = false
	if ws._bars != null:
		ws._bars.visible = false
	if ws._orb != null:
		_animate_node(ws, tween, ws._orb, Vector3(0.0, 1.56, -0.96), Vector3.ZERO, Vector3.ONE)
	# Desktop shell: saved layout only restores positions of the apps that the
	# user opens explicitly from the Menu (never forces dev panels on screen).
	if tween == null and FileAccess.file_exists(ws.XR_LAYOUT_SAVE_PATH):
		load_xr_layout(ws)
	ws.call_deferred("_apply_clean_desktop_state")


func _animate_node(ws: Node, tween: Tween, node: Node3D, target_pos: Vector3, target_rot: Vector3, target_scale: Vector3) -> void:
	if node == null:
		return
	if tween != null:
		tween.tween_property(node, "position", target_pos, 0.45)
		tween.tween_property(node, "rotation", target_rot, 0.45)
		tween.tween_property(node, "scale", target_scale, 0.45)
	else:
		node.position = target_pos
		node.rotation = target_rot
		node.scale = target_scale


# --- Comfort, Passthrough and Space Recenter -------------------------------

## Turns the global reduced-motion preference on or off for the spatial UI.


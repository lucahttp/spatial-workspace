extends "res://scripts/workspace/idea_graph_3d.gd"
## Project-mode adapter for the legacy IdeaGraph3D ("IDEA Y FUENTES").
##
## Keeps the original crystal/halo/pearls with constellation links + GrabBar
## and close orb, but feeds it the project's nodes/targets. Hovering a pearl
## exposes `source_hovered`, clicking locks/unlocks `source_lock_changed`; the
## workspace draws dashed 3D tethers only while a node is hovered or locked.

const ProjectDataScript := preload("res://scripts/projects/project_data.gd")

var _data: Dictionary = {}
var _selected_barrio: String = ""


func configure(idea_def: Dictionary, data: Dictionary, selected_key: String = "") -> void:
	_data = data
	_selected_barrio = selected_key.strip_edges().to_lower()
	var tr_v: Variant = idea_def.get("transform", {})
	if tr_v is Dictionary:
		var tr: Dictionary = tr_v as Dictionary
		position = ProjectDataScript.vec3_from_array(tr.get("pos", null), position)
		rotation_degrees = ProjectDataScript.vec3_from_array(tr.get("rot", null), rotation_degrees)
		var sc_v: Variant = tr.get("scale", null)
		if sc_v is Array and (sc_v as Array).size() >= 3:
			var sa: Array = sc_v as Array
			scale = Vector3(float(sa[0]), float(sa[1]), float(sa[2]))
	var nodes: Array = []
	var b: Dictionary = ProjectDataScript.find_barrio(_data, _selected_barrio)
	var nodes_v: Variant = idea_def.get("nodes", [])
	if nodes_v is Array:
		for node_v in (nodes_v as Array):
			if not (node_v is Dictionary):
				continue
			var def: Dictionary = (node_v as Dictionary).duplicate(true)
			var nid: String = String(def.get("id", ""))
			if nid == "n_barrio" and not b.is_empty():
				def["label"] = String(b.get("n", def.get("label", "")))
				def["subtitle"] = "Puntaje %d, %d locales" % [int(b.get("sn", 0)), int(b.get("cnt", 0))]
			nodes.append(def)
	set_project_nodes(nodes)
	if _satellites_root != null and is_instance_valid(_satellites_root) and _satellites_root.is_inside_tree():
		_update_project_highlight()


func set_barrio_selection(key: String, barrio: Dictionary) -> void:
	_selected_barrio = key.strip_edges().to_lower()
	update_project_node(
		"n_barrio",
		String(barrio.get("n", _selected_barrio)),
		"Puntaje %d, %d locales" % [int(barrio.get("sn", 0)), int(barrio.get("cnt", 0))]
	)

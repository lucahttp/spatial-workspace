extends RefCounted
class_name MRSafeguardVisualApplier

## Helper to apply MR Safeguard translucency alpha to spatial panels
## without touching passthrough. Used by workspace.gd _update_mr_safeguard.

static func effective_panel_alpha(controller_alpha: float) -> float:
	"""Clamp the controller alpha to the valid range [0.05, 1.0]."""
	return clampf(controller_alpha, 0.05, 1.0)


static func apply_alpha(workspace: Node, alpha: float) -> int:
	"""
	Apply the MR safeguard alpha to all relevant spatial panels in the workspace.
	
	Parameters:
	- workspace: The Workspace node (or any node containing the relevant children)
	- alpha: Target alpha from MRSafeguardController (typically 0.35 when translucent)
	
	Returns: Number of panels that received the alpha update.
	"""
	if workspace == null or not is_instance_valid(workspace):
		return 0
	
	var clamped_alpha = effective_panel_alpha(alpha)
	var count = 0
	
	## Collect all shell nodes that are SpatialPanel3D or derivatives
	var shell_nodes: Array[Node] = []
	
	## Direct child panels referenced in workspace.gd
	var shell_names = [
		"_studio",
		"_preview",
		"_transcript",
		"_spatial_lab",
		"_orchestrator_hub",
		"_help_window",
		"_sensor_lab_panel",
		"_gesture_lab_window",
		"_launcher",
		"_bars",
	]
	
	for name in shell_names:
		if workspace.has_node(name):
			var node = workspace.get_node(name)
			if node != null and is_instance_valid(node) and node.has_method("set_mr_safeguard_alpha"):
				node.call("set_mr_safeguard_alpha", clamped_alpha)
				count += 1
	
	## _project_workspace.get_all_panels() - panels from the project workspace
	if workspace.has_node("_project_workspace"):
		var proj_ws = workspace.get_node("_project_workspace")
		if proj_ws != null and is_instance_valid(proj_ws) and proj_ws.has_method("get_all_panels"):
			var panels: Array = proj_ws.call("get_all_panels")
			if panels != null:
				for panel in panels:
					if panel != null and is_instance_valid(panel) and panel.has_method("set_mr_safeguard_alpha"):
						panel.call("set_mr_safeguard_alpha", clamped_alpha)
						count += 1
	
	## _generative_parts - Dictionary values with "node" key
	if workspace.has_node("_generative_parts") or workspace.has_meta("_generative_parts"):
		## _generative_parts is a Dictionary member, not a node
		## Access via workspace._generative_parts directly (but we can't from outside)
		## Use get() since it's a member variable
		var gen_parts = workspace.get("_generative_parts")
		if gen_parts != null and gen_parts is Dictionary:
			for rec_v in gen_parts.values():
				if rec_v is Dictionary:
					var node_v = rec_v.get("node", null)
					if node_v is Node3D and is_instance_valid(node_v) and node_v.has_method("set_mr_safeguard_alpha"):
						node_v.call("set_mr_safeguard_alpha", clamped_alpha)
						count += 1
	
	return count


static func collect_targets(workspace: Node) -> Array:
	"""Collect all nodes that would receive the MR safeguard alpha (for test/telemetry)."""
	if workspace == null or not is_instance_valid(workspace):
		return []
	
	var targets: Array = []
	var shell_names = [
		"_studio",
		"_preview",
		"_transcript",
		"_spatial_lab",
		"_orchestrator_hub",
		"_help_window",
		"_sensor_lab_panel",
		"_gesture_lab_window",
		"_launcher",
		"_bars",
	]
	
	for name in shell_names:
		if workspace.has_node(name):
			var node = workspace.get_node(name)
			if node != null and is_instance_valid(node) and node.has_method("set_mr_safeguard_alpha"):
				targets.append(node)
	
	if workspace.has_node("_project_workspace"):
		var proj_ws = workspace.get_node("_project_workspace")
		if proj_ws != null and is_instance_valid(proj_ws) and proj_ws.has_method("get_all_panels"):
			var panels: Array = proj_ws.call("get_all_panels")
			if panels != null:
				for panel in panels:
					if panel != null and is_instance_valid(panel) and panel.has_method("set_mr_safeguard_alpha"):
						targets.append(panel)
	
	var gen_parts = workspace.get("_generative_parts")
	if gen_parts != null and gen_parts is Dictionary:
		for rec_v in gen_parts.values():
			if rec_v is Dictionary:
				var node_v = rec_v.get("node", null)
				if node_v is Node3D and is_instance_valid(node_v) and node_v.has_method("set_mr_safeguard_alpha"):
					targets.append(node_v)
	
	return targets
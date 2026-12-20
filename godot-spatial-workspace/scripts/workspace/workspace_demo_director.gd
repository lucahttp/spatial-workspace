class_name SpatialWorkspaceDemoDirector
extends RefCounted
## Owns the interactive MR demo showcase tour and orchestrator showcase.

func run_full_demo_showcase(ws: Node) -> void:
	if ws._demo_tour_running:
		ws._status("Demo Tour en curso")
		return
	if not ws.is_inside_tree() or ws._demo_tour_timer == null:
		return
	if ws._spatial_lab != null and is_instance_valid(ws._spatial_lab):
		ws._spatial_lab.visible = true
	ws._demo_tour_running = true
	ws._demo_tour_step = 0
	ws._demo_tour_timer.start()
	ws._status("Demo Tour iniciado (F9)")


## One step of the demo showcase, driven by the tour timer.
func _on_demo_tour_tick(ws: Node) -> void:
	match ws._demo_tour_step:
		0:
			_tour_step_demo_mode(ws)
		1:
			_tour_step_refinement(ws)
		2:
			_tour_step_layout_mode(ws, 1)
		3:
			_tour_step_layout_mode(ws, 2)
		4:
			_tour_step_nim(ws)
		5:
			_tour_step_ply(ws)
		6:
			_tour_step_note(ws)
		7:
			_tour_step_layout_mode(ws, 0)
			_tour_finish(ws)
			return
		_:
			_tour_finish(ws)
			return
	ws._demo_tour_step += 1


## Ends the demo showcase and leaves the workspace in occlusion mode.
func _tour_finish(ws: Node) -> void:
	ws._demo_tour_running = false
	if ws._demo_tour_timer != null:
		ws._demo_tour_timer.stop()
	var counts := Vector2i.ZERO
	var panel: Variant = ws._find_spatial_lab_panel()
	if panel != null and panel.has_method("capability_count"):
		var raw = panel.call("capability_count")
		if raw is Vector2i:
			counts = raw
	if counts.y > 0:
		ws._status("Demo completado: %d/%d" % [counts.x, counts.y])
	else:
		ws._status("Demo completado")

func run_orchestrator_full_demo(ws: Node) -> void:
	if ws._showcase_running or ws._showcase_timer == null or not ws.is_inside_tree():
		return
	if ws._orchestrator_hub != null:
		ws._orchestrator_hub.visible = true
	if ws._transcript != null:
		ws._transcript.visible = true
	if ws._spatial_lab != null:
		ws._spatial_lab.visible = true
	ws._showcase_running = true
	ws._showcase_step = 0
	_on_orchestrator_showcase_tick(ws)
	ws._showcase_timer.start()


func _on_orchestrator_showcase_tick(ws: Node) -> void:
	var env: Variant = ws._find_spatial_environment()
	match ws._showcase_step:
		0:
			if ws._provider_revolver != null:
				ws._provider_revolver.set_routing_mode("free_revolver")
				ws._provider_revolver.set_budget_cap(1.00, true)
			if env != null and env.has_method("enable_demo_mode"):
				env.call("enable_demo_mode", true)
			ws._status("Showcase 1/7 · Revolver + Room Twin")
		1:
			ws.trigger_voice_demo_command("Hey Buddy, simula un limite 429 en el free revolver")
			ws._status("Showcase 2/7 · Failover 429")
		2:
			if ws._agent_bridge != null:
				ws._agent_bridge.dispatch_expert_task("opencode", "spatial_coder", "Optimizar SpatialPanel3D & OpenXR shaders", ws._provider_revolver)
			ws._status("Showcase 3/7 · OpenCode -> PR Board")
		3:
			if ws._agent_bridge != null:
				ws._agent_bridge.dispatch_expert_task("t3code", "mcp_researcher", "Mapear MCP Apps y Spatial Artifacts 3D", ws._provider_revolver)
			ws._status("Showcase 4/7 · T3Code -> Mapa + Carrusel")
		4:
			if ws._agent_bridge != null:
				ws._agent_bridge.dispatch_expert_task("orca", "scene_architect", "Construir Room Twin 3D con SpatialLM", ws._provider_revolver)
			ws.spawn_spatial_note("MCP Spatial Artifact + Nota 3D activos", Color("#e0f2fe"))
			ws._status("Showcase 5/7 · Orca -> Room Twin + Nota")
		5:
			if ws._agent_bridge != null:
				ws._agent_bridge.dispatch_expert_task("orca", "cost_analyst", "Verificar ahorro Free Tier & Budget Cap", ws._provider_revolver)
			ws._status("Showcase 6/7 · Auditoría de costos")
		6:
			ws._showcase_running = false
			if ws._showcase_timer != null:
				ws._showcase_timer.stop()
			if ws._mcp_registry != null:
				ws._status("Showcase 7/7 · %d artifacts 3D" % ws._mcp_registry.get_artifacts_count())
			else:
				ws._status("Showcase 7/7 completado")
			return
		_:
			ws._showcase_running = false
			if ws._showcase_timer != null:
				ws._showcase_timer.stop()
			return
	ws._showcase_step += 1


## Step 1: switches the spatial environment into demo mode.
func _tour_step_demo_mode(ws: Node) -> void:
	var panel: Variant = ws._find_spatial_lab_panel()
	if panel != null and panel.has_method("enable_demo_mode"):
		panel.call("enable_demo_mode", true)
	else:
		var env: Variant = ws._find_spatial_environment()
		if env != null:
			if env.has_method("enable_demo_mode"):
				env.call("enable_demo_mode", true)
			elif env.has_method("get_pico_mesh_manager"):
				var mgr := env.call("get_pico_mesh_manager") as Node3D
				if mgr != null and mgr.has_method("set_demo_mode"):
					mgr.call("set_demo_mode", true)
	ws._status("Demo 1/8 · Modo demo")


## Step 2: asks the environment for a refined room layout (SpatialLM).
func _tour_step_refinement(ws: Node) -> void:
	var env: Variant = ws._find_spatial_environment()
	if env == null:
		ws._status("Demo 2/8 · Sin entorno")
		return
	if env.has_method("trigger_demo_room_refinement"):
		env.call("trigger_demo_room_refinement")
		_tour_mark_capability(ws, "Layout")
		ws._status("Demo 2/8 · Layout refinado")
		return
	ws._status("Demo 2/8 · Refinado no disponible")


## Steps 3, 4 and 8: switches the layout visual mode and mirrors it in the panel.
func _tour_step_layout_mode(ws: Node, mode: int) -> void:
	_tour_apply_layout_mode(ws, mode)
	var panel: Variant = ws._find_spatial_lab_panel()
	if panel != null and panel.has_method("set_layout_mode_display"):
		panel.call("set_layout_mode_display", mode)
	_tour_mark_capability(ws, "Layout")
	var names := ["Oclusión MR", "Wireframe Debug", "Reskin Neón"]
	var label := "Oclusión MR"
	if mode >= 0 and mode < names.size():
		label = names[mode]
	ws._status("Demo · Layout: %s" % label)


## Step 5: runs the NIM VLM analysis of the current view.
func _tour_step_nim(ws: Node) -> void:
	var env: Variant = ws._find_spatial_environment()
	if env == null:
		ws._status("Demo 5/8 · No disponible")
		return
	if env.has_method("trigger_demo_nim_analysis"):
		env.call("trigger_demo_nim_analysis")
		_tour_mark_capability(ws, "NIM")
		ws._status("Demo 5/8 · NIM VLM")
		return
	ws._status("Demo 5/8 · No disponible")


## Step 6: exports the local room mesh as PLY.
func _tour_step_ply(ws: Node) -> void:
	var env: Variant = ws._find_spatial_environment()
	if env == null or not env.has_method("export_local_room_ply"):
		ws._status("Demo 6/8 · PLY no disponible")
		return
	var result: Dictionary = env.call("export_local_room_ply", "room_scan.ply")
	if bool(result.get("ok", false)):
		_tour_mark_capability(ws, "PLY")
		ws._status("Demo 6/8 · PLY (%d bytes)" % int(result.get("bytes", 0)))
	else:
		ws._status("Demo 6/8 · PLY: %s" % String(result.get("error", "sin mesh local")))


## Step 7: anchors a spatial note in the room.
func _tour_step_note(ws: Node) -> void:
	var note: Variant = ws.spawn_spatial_note()
	if note == null:
		ws._status("Demo 7/8 · Sin nota")
		return
	_tour_mark_capability(ws, "Nota3D")
	ws._status("Demo 7/8 · Nota anclada")


## Applies a layout visual mode on the environment or on the layout builder.
func _tour_apply_layout_mode(ws: Node, mode: int) -> void:
	var env: Variant = ws._find_spatial_environment()
	if env == null:
		return
	if env.has_method("set_refined_layout_mode"):
		env.call("set_refined_layout_mode", mode)
		return
	if not env.has_method("get_room_layout_builder"):
		return
	var builder := env.call("get_room_layout_builder") as Node3D
	if builder != null and builder.has_method("set_visual_mode"):
		builder.call("set_visual_mode", mode)


## Marks a capability in the Spatial Lab panel, when the panel is loaded.
func _tour_mark_capability(ws: Node, cap_name: String) -> void:
	var panel: Variant = ws._find_spatial_lab_panel()
	if panel != null and panel.has_method("mark_capability"):
		panel.call("mark_capability", cap_name)


## The 2D Spatial Lab panel hosted by the 3D panel, when it is loaded.


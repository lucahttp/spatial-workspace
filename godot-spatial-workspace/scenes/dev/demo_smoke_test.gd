extends SceneTree
## Headless SceneTree smoke test verifying all Spatial Orchestrator demo features:
##   1. Full `main.tscn` load & deferred panel/service bindings
##   2. `ProviderRevolver` (Gemini, Model Ark, MiniMax, Free Revolver, HTTP 429 failover, Hard Cap)
##   3. `AgentOrchestratorBridge` (Orca, OpenCode, T3Code -> completion + MCP artifacts)
##   4. `McpSpatialAppsRegistry` (all 5 MCP Apps -> live 3D Spatial Artifacts in scene tree)
##   5. `RealtimeAgentOrchestrator` (Voice Realtime -> Revolver / Delegation / MCP)
##   6. `SpatialEnvironment` + `SpatialNote` + local PLY export

var _failures: PackedStringArray = PackedStringArray()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[SMOKE FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	var main_scene := load("res://scenes/main.tscn") as PackedScene
	_assert(main_scene != null, "Failed to load res://scenes/main.tscn")
	if main_scene == null:
		quit(1)
		return

	var main_inst := main_scene.instantiate()
	_assert(main_inst != null, "Failed to instantiate main.tscn")
	if main_inst == null:
		quit(1)
		return

	root.add_child(main_inst)
	for _i in range(5):
		await process_frame

	var coord := main_inst.get_node_or_null("Coordinator")
	_assert(coord != null, "Missing Coordinator node")
	if coord == null:
		quit(1)
		return

	var spatial_env := get_first_node_in_group("spatial_environment") as Node3D
	if spatial_env == null:
		spatial_env = main_inst.find_child("SpatialEnvironment", true, false) as Node3D
	_assert(spatial_env != null, "Missing SpatialEnvironment in Desktop demo mode")

	var revolver: Object = coord.call("get_provider_revolver")
	var bridge: Node = coord.call("get_agent_bridge")
	var mcp: Node3D = coord.call("get_mcp_registry")
	var orch: Object = coord.call("get_transcript_orchestrator")
	var hub_panel: Node3D = coord.call("get_orchestrator_hub_panel")

	_assert(revolver != null, "ProviderRevolver missing")
	_assert(bridge != null, "AgentOrchestratorBridge missing")
	_assert(mcp != null, "McpSpatialAppsRegistry missing")
	_assert(orch != null, "RealtimeAgentOrchestrator missing")
	_assert(hub_panel != null, "OrchestratorHubPanel missing")

	if not _failures.is_empty():
		quit(1)
		return

	# 1. Provider Revolver + HTTP 429 Failover + Cost Control Hard Cap
	revolver.call("set_routing_mode", "free_revolver")
	var slot_a: Dictionary = revolver.call("acquire_slot", "smoke_a", 1200)
	var slot_b: Dictionary = revolver.call("acquire_slot", "smoke_b", 1200)
	_assert(not slot_a.is_empty() and not slot_b.is_empty(), "acquire_slot returned empty slot")
	_assert(String(slot_a.get("id", "")) != String(slot_b.get("id", "")), "Free revolver should rotate across free slots")

	var before_id := String(revolver.call("get_active_slot").get("id", ""))
	var fail_slot: Dictionary = revolver.call("simulate_rate_limit_failover")
	_assert(int(revolver.get("failover_count")) >= 1, "simulate_rate_limit_failover did not increment failover_count")
	_assert(String(fail_slot.get("id", "")) != before_id, "HTTP 429 failover did not switch away from limited slot")

	revolver.set("prefer_free_tier", false)
	revolver.call("set_budget_cap", 0.0, true)
	revolver.call("set_routing_mode", "gemini")
	var capped_slot: Dictionary = revolver.call("acquire_slot", "paid_blocked_test", 1500)
	_assert(bool(capped_slot.get("free_tier", false)), "Hard Cap ($0.00) failed to block paid slot")
	revolver.set("prefer_free_tier", true)
	revolver.call("set_budget_cap", 1.00, true)
	revolver.call("reset_cooldowns")
	revolver.call("set_routing_mode", "free_revolver")

	# 2. Agent Orchestrator Bridge (Orca, OpenCode, T3Code)
	var completed_tasks: Array[Dictionary] = []
	bridge.connect("task_completed", func(t: Dictionary) -> void:
		completed_tasks.append(t)
	)
	bridge.call("dispatch_expert_task", "orca", "scene_architect", "Smoke Room Twin", revolver)
	bridge.call("dispatch_expert_task", "opencode", "spatial_coder", "Smoke Shader PR", revolver)
	bridge.call("dispatch_expert_task", "t3code", "mcp_researcher", "Smoke MCP Research", revolver)
	bridge.call("complete_demo_tasks_immediately")
	await process_frame

	_assert(completed_tasks.size() == 3, "Expected 3 completed agent tasks, got %d" % completed_tasks.size())
	var cost_summary: Dictionary = revolver.call("get_cost_summary")
	_assert(is_zero_approx(float(cost_summary.get("session_spent_usd", 0.0))), "Free tier tasks should spend $0.00")
	_assert(float(cost_summary.get("estimated_saved_usd", 0.0)) > 0.0, "Free tier tasks should report >$0 estimated savings")

	# 3. MCP Apps -> 3D Spatial Artifacts
	for app_id: String in [
		"mcp.cost_telemetry.hud",
		"mcp.github.pr_board",
		"mcp.spatial_room.twin",
		"mcp.docs.knowledge_graph",
		"mcp.terminal.task_runner",
	]:
		var art: Dictionary = mcp.call("populate_artifact", app_id, {"bars": [0.8, 0.6, 0.9, 1.0]})
		_assert(not art.is_empty(), "populate_artifact failed for %s" % app_id)
	_assert(int(mcp.call("get_artifacts_count")) == 5, "Expected 5 3D MCP Spatial Artifacts in scene")

	# 4. Voice Realtime Orchestrator
	var f_before := int(revolver.get("failover_count"))
	_assert(bool(coord.call("trigger_voice_demo_command", "Hey Buddy, simula un limite 429 en el free revolver")), "Voice 429 command failed")
	await process_frame
	_assert(int(revolver.get("failover_count")) > f_before, "Voice command did not trigger Revolver 429 failover")

	_assert(bool(coord.call("trigger_voice_demo_command", "Hey Buddy, delega a opencode revisar el shader espacial y poblar artifact")), "Voice delegation failed")
	bridge.call("complete_demo_tasks_immediately")
	await process_frame
	_assert(completed_tasks.size() == 4, "Expected 4th task completed via Voice Realtime")

	# 5. SpatialEnvironment Demo Mode, Layout, NIM VLM, SpatialNote & PLY Export
	spatial_env.call("enable_demo_mode", true)
	await process_frame
	_assert(bool(spatial_env.call("trigger_demo_room_refinement")), "trigger_demo_room_refinement returned false")
	_assert(bool(spatial_env.call("trigger_demo_nim_analysis")), "trigger_demo_nim_analysis returned false")
	var note := coord.call("spawn_spatial_note", "Smoke Test Nota 3D") as Node3D
	_assert(note != null, "spawn_spatial_note returned null")
	var ply_res: Dictionary = spatial_env.call("export_local_room_ply", "smoke_demo_scan.ply")
	_assert(bool(ply_res.get("ok", false)) and int(ply_res.get("bytes", 0)) > 0, "export_local_room_ply failed: %s" % str(ply_res))

	# 6. Core XR Manipulation, Haptics, Hand Tip & Persistent XR Layout
	var xr_mgr := main_inst.get_node_or_null("XRManager")
	_assert(xr_mgr != null, "Missing XRManager node")
	if xr_mgr != null:
		_assert(xr_mgr.has_method("get_thumbstick"), "XRManager missing get_thumbstick")
		_assert(xr_mgr.has_method("pulse_haptic"), "XRManager missing pulse_haptic")
		_assert(xr_mgr.has_method("get_hand_index_tip_position"), "XRManager missing get_hand_index_tip_position")
		var tip_info: Dictionary = xr_mgr.call("get_hand_index_tip_position", 1)
		_assert(tip_info.has("active") and tip_info.has("position"), "get_hand_index_tip_position malformed")
		var stick_val: Vector2 = xr_mgr.call("get_thumbstick", 1)
		_assert(stick_val == Vector2.ZERO, "Inactive controller thumbstick should be ZERO")
		xr_mgr.call("set_passthrough", false)

	_assert(hub_panel.has_signal("drag_ended"), "SpatialPanel3D missing drag_ended signal")
	_assert(bool(hub_panel.get("snap_to_room_surfaces")), "SpatialPanel3D snap_to_room_surfaces should default true")
	_assert(bool(coord.call("save_xr_layout")), "Coordinator.save_xr_layout failed")
	_assert(bool(coord.call("load_xr_layout")), "Coordinator.load_xr_layout failed")
	coord.call("reset_xr_layout")

	main_inst.queue_free()
	for _j in range(3):
		await process_frame

	if _failures.is_empty():
		print("GODOT_DEMO_SMOKE_TEST_OK")
		quit(0)
	else:
		printerr("GODOT_DEMO_SMOKE_TEST_FAILED (%d failures)" % _failures.size())
		quit(1)

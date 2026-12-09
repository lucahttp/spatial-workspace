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

		_assert(xr_mgr.has_method("get_passthrough_backend"), "XRManager missing get_passthrough_backend")
		_assert(xr_mgr.has_method("set_pcvr_chroma_preset"), "XRManager missing set_pcvr_chroma_preset")
		_assert(xr_mgr.has_method("cycle_pcvr_chroma_preset"), "XRManager missing cycle_pcvr_chroma_preset")
		_assert(xr_mgr.has_method("apply_pcvr_chroma_passthrough"), "XRManager missing apply_pcvr_chroma_passthrough")
		_assert(bool(xr_mgr.call("set_pcvr_chroma_preset", "green")), "set_pcvr_chroma_preset('green') failed")
		_assert(String(xr_mgr.call("get_pcvr_chroma_hex")) == "#00FF00", "Expected green chroma hex #00FF00")
		var world_env := main_inst.find_child("WorldEnvironment", true, false) as WorldEnvironment
		var floor_node := main_inst.find_child("FloorHorizon", true, false) as Node3D
		_assert(bool(xr_mgr.call("apply_pcvr_chroma_passthrough", true)), "apply_pcvr_chroma_passthrough(true) failed")
		_assert(bool(xr_mgr.call("is_passthrough_enabled")), "PCVR chroma should mark passthrough enabled")
		_assert(String(xr_mgr.call("get_passthrough_backend")) == "pcvr_chroma", "Expected passthrough backend pcvr_chroma")
		if world_env != null and world_env.environment != null:
			_assert(world_env.environment.tonemap_mode == Environment.TONE_MAPPER_LINEAR, "PCVR chroma should set Linear tonemap")
			_assert(world_env.environment.background_color.is_equal_approx(Color(0.0, 1.0, 0.0, 1.0)), "PCVR chroma background should be #00FF00")
		if floor_node != null:
			_assert(not floor_node.visible, "PCVR chroma should hide FloorHorizon")
		var next_preset: String = String(xr_mgr.call("cycle_pcvr_chroma_preset"))
		_assert(next_preset == "black", "Expected cycled chroma preset 'black', got %s" % next_preset)
		if world_env != null and world_env.environment != null:
			_assert(world_env.environment.background_color.is_equal_approx(Color(0.0, 0.0, 0.0, 1.0)), "PCVR chroma cycled black should update background_color")
		_assert(bool(xr_mgr.call("apply_pcvr_chroma_passthrough", false)), "apply_pcvr_chroma_passthrough(false) failed")
		_assert(not bool(xr_mgr.call("is_passthrough_enabled")), "PCVR chroma off should disable passthrough")
		_assert(String(xr_mgr.call("get_passthrough_backend")) == "off", "Expected passthrough backend off")
		if floor_node != null:
			_assert(floor_node.visible, "Disabling passthrough should restore FloorHorizon visibility")
		if world_env != null and world_env.environment != null:
			_assert(world_env.environment.tonemap_mode == Environment.TONE_MAPPER_ACES, "Disabling passthrough should restore ACES tonemap")
		xr_mgr.call("set_pcvr_chroma_preset", "green")

	_assert(hub_panel.has_signal("drag_ended"), "SpatialPanel3D missing drag_ended signal")
	_assert(bool(hub_panel.get("snap_to_room_surfaces")), "SpatialPanel3D snap_to_room_surfaces should default true")
	_assert(bool(coord.call("save_xr_layout")), "Coordinator.save_xr_layout failed")
	_assert(bool(coord.call("load_xr_layout")), "Coordinator.load_xr_layout failed")
	coord.call("reset_xr_layout")

	# 7. GPT Live Direct + Audio Resampling + ThinkingOrb 3D Spatial Voice Playback
	var AudioCaptureScript := load("res://scripts/audio/audio_capture_service.gd")
	var stereo_buf := PackedVector2Array()
	stereo_buf.resize(480)
	for s_i in range(480):
		stereo_buf[s_i] = Vector2(0.25, 0.25)
	var pcm_24k: PackedByteArray = AudioCaptureScript.resample_stereo_to_pcm16_24k(stereo_buf, 48000.0)
	_assert(pcm_24k.size() == 480, "Expected 480 bytes (240 mono Int16 frames at 24kHz), got %d" % pcm_24k.size())

	var orb := main_inst.find_child("ThinkingOrb", true, false) as Node3D
	_assert(orb != null and orb.has_method("push_pcm16_audio"), "ThinkingOrb missing push_pcm16_audio")
	if orb != null:
		orb.call("stop_voice_playback")
		var pushed: int = int(orb.call("push_pcm16_audio", pcm_24k))
		_assert(pushed == 240, "Expected 240 pushed PCM16 frames, got %d" % pushed)
		orb.call("stop_voice_playback")
		_assert(int(orb.call("get_queued_voice_frames")) == 0, "stop_voice_playback should clear queued voice frames")

	var transcript_2d: Node = (coord.call("_get_transcript_2d") as Node) if coord.has_method("_get_transcript_2d") else null
	if transcript_2d == null:
		var t_panel := main_inst.find_child("TranscriptPanel", true, false)
		if t_panel != null:
			var t_vp := t_panel.get_node_or_null("PanelViewport")
			if t_vp != null:
				var t_host := t_vp.get_node_or_null("Content")
				if t_host != null and t_host.get_child_count() > 0:
					transcript_2d = t_host.get_child(0)
	_assert(transcript_2d != null and transcript_2d.has_method("get_gpt_live_client"), "TranscriptPanel2D missing get_gpt_live_client")
	if transcript_2d != null:
		var gpt_client: Node = transcript_2d.call("get_gpt_live_client")
		_assert(gpt_client != null, "GptLiveClient missing")
		if gpt_client != null:
			var session_cfg: Dictionary = gpt_client.call("build_session_update_payload")
			var sess_inner: Dictionary = session_cfg.get("session", {})
			_assert(String(sess_inner.get("input_audio_format", "")) == "pcm16", "GPT Live input_audio_format must be pcm16")
			var got_turns: Array[String] = []
			gpt_client.connect("assistant_turn_finished", func(t: String) -> void: got_turns.append(t))
			var b64_audio: String = Marshalls.raw_to_base64(pcm_24k)
			gpt_client.call("handle_server_event", {"type": "response.audio.delta", "delta": b64_audio})
			gpt_client.call("handle_server_event", {"type": "response.output_audio_transcript.delta", "delta": "Hola PICO!"})
			gpt_client.call("handle_server_event", {"type": "response.done"})
			await process_frame
			_assert(got_turns.size() == 1 and got_turns[0] == "Hola PICO!", "GPT Live synthetic transcript assembly failed")

			# Verify Microsoft Foundry gpt-live-1 LIVE_SESSIONS protocol mode
			gpt_client.call("configure", "test-foundry-placeholder", "gpt-live-1", "marin", "", "https://example-foundry.services.ai.azure.com")
			_assert(String(gpt_client.call("get_protocol_mode_name")) == "live_sessions", "gpt-live-1 should select live_sessions protocol mode")
			_assert(String(gpt_client.call("get_target_url")) == "wss://example-foundry.services.ai.azure.com/openai/v1/live/sessions", "Foundry URL conversion failed")
			var hdrs: PackedStringArray = gpt_client.call("build_handshake_headers")
			_assert(hdrs.size() == 1 and hdrs[0] == "api-key: test-foundry-placeholder", "Azure Foundry handshake header must use api-key")
			var start_payload: Dictionary = gpt_client.call("build_session_start_payload")
			var start_sess: Dictionary = start_payload.get("session", {})
			_assert(String(start_payload.get("type", "")) == "session.start" and String(start_sess.get("model", "")) == "gpt-live-1", "session.start payload invalid")
			var got_delegations: Array[String] = []
			gpt_client.connect("tool_call_received", func(cid: String, _n: String, _a: Dictionary) -> void: got_delegations.append(cid))
			gpt_client.call("handle_server_event", {"type": "session.started", "session": {"id": "live_test"}})
			_assert(bool(gpt_client.call("is_session_ready")), "session.started should mark session ready")
			gpt_client.call("handle_server_event", {"type": "session.output_audio.delta", "delta": b64_audio})
			gpt_client.call("handle_server_event", {"type": "session.output_transcript.delta", "delta": "Hola Foundry"})
			gpt_client.call("handle_server_event", {"type": "session.output_transcript.done"})
			gpt_client.call("handle_server_event", {"type": "session.delegation.created", "delegation": {"id": "dlg_test_1", "prompt": "Auditar workspace"}})
			await process_frame
			_assert(got_turns.size() == 2 and got_turns[1] == "Hola Foundry", "Foundry session.output_transcript failed")
			_assert(got_delegations.has("dlg_test_1"), "session.delegation.created should trigger tool_call_received")

			if orb != null:
				orb.call("stop_voice_playback")

	# 8. Live Provider API Parsers + File Viewer (CodeStudio) + Preview Viewer (WebPreview)
	var BridgeScript := load("res://scripts/ai/agent_orchestrator_bridge.gd")
	bridge.call("_apply_config_dict", {"backends": {"orca": {"base_url": "http://192.168.1.99:4100", "token": null}}})
	bridge.call("configure_backend", "opencode", "http://192.168.1.99:4096/session", "demo-token")
	var b_cfg: Dictionary = bridge.call("get_backend_config", "opencode")
	_assert(String(b_cfg.get("base_url", "")) == "http://192.168.1.99:4096", "configure_backend failed to normalize base_url")
	var parsed_task: Dictionary = BridgeScript.parse_live_task_response(
		"opencode",
		'{"parts":[{"type":"text","text":"Refactor listo"}],"files":["scripts/workspace/thinking_orb.gd"]}',
		{"backend_name": "OpenCode"}
	)
	_assert(String(parsed_task.get("summary", "")) == "Refactor listo", "parse_live_task_response failed")
	_assert((parsed_task.get("files", []) as Array).has("scripts/workspace/thinking_orb.gd"), "parse_live_task_response files missing")

	var studio_2d: Node = coord.call("_find_code_studio_panel")
	var preview_2d: Node = coord.call("_find_web_preview_panel")
	_assert(studio_2d != null, "CodeStudio 2D panel missing")
	_assert(preview_2d != null, "WebPreview 2D panel missing")
	coord.call("open_provider_file_viewer", "opencode")
	bridge.call("fetch_remote_file_content", "opencode", "scripts/workspace/thinking_orb.gd")
	await process_frame
	if studio_2d != null:
		var loaded_paths: Array[String] = studio_2d.call("get_loaded_file_paths")
		_assert(loaded_paths.has("scripts/workspace/thinking_orb.gd"), "CodeStudio failed to open local/provider file")
	if preview_2d != null:
		var last_prev: Dictionary = preview_2d.call("get_last_provider_preview")
		_assert(not last_prev.is_empty(), "WebPreview last_provider_preview should be populated after tasks")

	main_inst.queue_free()
	for _j in range(3):
		await process_frame

	if _failures.is_empty():
		print("GODOT_DEMO_SMOKE_TEST_OK")
		quit(0)
	else:
		printerr("GODOT_DEMO_SMOKE_TEST_FAILED (%d failures)" % _failures.size())
		quit(1)

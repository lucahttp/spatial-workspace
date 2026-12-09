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
	var prev_demo_mode: bool = bool(bridge.get("demo_mode"))
	bridge.set("demo_mode", true)
	coord.call("open_provider_file_viewer", "opencode")
	bridge.call("fetch_remote_file_content", "opencode", "scripts/workspace/thinking_orb.gd")
	bridge.set("demo_mode", prev_demo_mode)
	await process_frame
	if studio_2d != null:
		var loaded_paths: Array[String] = studio_2d.call("get_loaded_file_paths")
		_assert(loaded_paths.has("scripts/workspace/thinking_orb.gd"), "CodeStudio failed to open local/provider file")
	if preview_2d != null:
		var last_prev: Dictionary = preview_2d.call("get_last_provider_preview")
		_assert(not last_prev.is_empty(), "WebPreview last_provider_preview should be populated after tasks")

	# 9. Hand Pose Engine, One-Euro Filter, Palm Menu, Direct Grab & VisionOS Glass
	var OneEuroScript := load("res://scripts/xr/one_euro_filter.gd")
	var euro: RefCounted = OneEuroScript.new()
	var filtered_x_list: Array[float] = []
	for s_idx in range(10):
		var jitter_x := 1.0 + (0.04 if s_idx % 2 == 0 else -0.04)
		var out_v: Vector3 = euro.call("filter", Vector3(jitter_x, 1.0, -1.0), 0.016, 0.35)
		filtered_x_list.append(out_v.x)
	var deviation_after_filter := absf(filtered_x_list[9] - 1.0)
	_assert(deviation_after_filter < 0.025, "OneEuroFilter3D should damp micro-jitter (<0.025, got %.4f)" % deviation_after_filter)
	var step_v := Vector3(1.0, 1.0, -1.0)
	for _k in range(15):
		step_v = euro.call("filter", Vector3(2.0, 1.0, -1.0), 0.016, 1.0)
	_assert(step_v.x > 1.75, "OneEuroFilter3D should converge fast on quick step move (got %.3f)" % step_v.x)

	var PoseEngineScript := load("res://scripts/xr/hand_pose_engine.gd")
	var pose_engine: RefCounted = PoseEngineScript.new()
	var head_pos := Vector3(0.0, 1.65, 0.0)

	var right_pinch := _make_synthetic_hand(true, "pinch")
	var pinch_res: Dictionary = pose_engine.call("update_hand", 1, right_pinch, head_pos, 0.02)
	_assert(bool(pinch_res.get("is_pinch_index", false)), "Expected synthetic pinch_index true")
	_assert(float(pinch_res.get("pinch_strength", 0.0)) > 0.7, "Expected pinch_strength > 0.7")
	_assert(bool(pinch_res.get("trigger", false)), "Expected pinch trigger true")

	pose_engine.call("reset_hand", 1)
	var right_fist := _make_synthetic_hand(true, "fist_grip")
	var fist_res: Dictionary = pose_engine.call("update_hand", 1, right_fist, head_pos, 0.02)
	_assert(bool(fist_res.get("is_fist_grip", false)), "Expected Godot-XR-AH style fist_grip true")
	_assert(bool(fist_res.get("grip", false)), "Expected fist grip true")
	_assert(float(fist_res.get("index_curl", 1.0)) < 0.35, "Expected free index during fist_grip (<0.35)")

	pose_engine.call("reset_hand", 0)
	pose_engine.call("reset_hand", 1)
	var left_open := _make_synthetic_hand(false, "open")
	var right_open := _make_synthetic_hand(true, "open")
	var left_snap: Dictionary = PoseEngineScript.call("evaluate_pose_snapshot", left_open, head_pos, false)
	var right_snap: Dictionary = PoseEngineScript.call("evaluate_pose_snapshot", right_open, head_pos, true)
	_assert((left_snap.get("palm_normal", Vector3.ZERO) as Vector3).y > 0.8, "Left palm_up normal must face +Y")
	_assert((right_snap.get("palm_normal", Vector3.ZERO) as Vector3).y > 0.8, "Right palm_up normal must face +Y")
	_assert(bool(left_snap.get("is_palm_up", false)), "Expected left open palm to detect is_palm_up")

	var palm_res := {}
	var bi_cmd := ""
	for _t in range(7):
		palm_res = pose_engine.call("update_hand", 0, left_open, head_pos, 0.2)
		pose_engine.call("update_hand", 1, right_open, head_pos, 0.2)
		var step_bi: String = String(pose_engine.call("update_bimanual", 0.2))
		if not step_bi.is_empty():
			bi_cmd = step_bi
	_assert(bool(palm_res.get("palm_up_held", false)), "Left palm_up hold >= 0.45s should set palm_up_held")
	_assert(bi_cmd == "bimanual_recenter", "Bimanual palms >= 1.25s should trigger bimanual_recenter (got '%s')" % bi_cmd)

	# Keeping both palms up while latched must NOT fire again after cooldown
	var repeat_cmd := ""
	for _r in range(32):
		pose_engine.call("update_hand", 0, left_open, head_pos, 0.2)
		pose_engine.call("update_hand", 1, right_open, head_pos, 0.2)
		var step_rep: String = String(pose_engine.call("update_bimanual", 0.2))
		if not step_rep.is_empty():
			repeat_cmd = step_rep
	_assert(repeat_cmd.is_empty(), "Latched bimanual palms must NOT re-trigger while held (got '%s')" % repeat_cmd)

	# Open palms facing down must NOT trigger bimanual_recenter
	pose_engine.call("reset_hand", 0)
	pose_engine.call("reset_hand", 1)
	var bi_down_cmd := ""
	for _d in range(8):
		pose_engine.call("update_hand", 0, right_open, head_pos, 0.2)
		pose_engine.call("update_hand", 1, left_open, head_pos, 0.2)
		var step_down: String = String(pose_engine.call("update_bimanual", 0.2))
		if not step_down.is_empty():
			bi_down_cmd = step_down
	_assert(bi_down_cmd.is_empty(), "Palms facing down must NOT trigger bimanual_recenter (got '%s')" % bi_down_cmd)

	if xr_mgr != null:
		_assert(xr_mgr.has_method("is_using_bare_hand"), "XRManager missing is_using_bare_hand")
		_assert(xr_mgr.has_method("is_physical_controller_active"), "XRManager missing is_physical_controller_active")
		_assert(xr_mgr.has_method("claim_pinch"), "XRManager missing claim_pinch")
		_assert(xr_mgr.has_method("release_pinch"), "XRManager missing release_pinch")
		_assert(xr_mgr.has_method("can_claim_pinch"), "XRManager missing can_claim_pinch")
		_assert(xr_mgr.has_method("get_pinch_owner"), "XRManager missing get_pinch_owner")
		_assert(xr_mgr.has_method("get_hand_debug_summary"), "XRManager missing get_hand_debug_summary")
		_assert(xr_mgr.has_method("get_hand_grab_point"), "XRManager missing get_hand_grab_point")
		_assert(xr_mgr.has_method("get_hand_pose_name"), "XRManager missing get_hand_pose_name")
		_assert(xr_mgr.has_method("is_near_field_interaction"), "XRManager missing is_near_field_interaction")
		xr_mgr.call("set_near_field_interaction", 1, true)
		_assert(bool(xr_mgr.call("is_near_field_interaction", 1)), "set_near_field_interaction(1, true) failed")
		xr_mgr.call("set_near_field_interaction", 1, false)

	var glass_mat: Variant = hub_panel.call("get_glass_material")
	_assert(glass_mat is ShaderMaterial, "SpatialPanel3D should bind ShaderMaterial glass shader")
	_assert(hub_panel.find_child("DropShadow", true, false) != null, "SpatialPanel3D missing DropShadow mesh")
	_assert(hub_panel.find_child("CornerResizer0", true, false) != null, "SpatialPanel3D missing CornerResizer0")
	var grab_bar_area := hub_panel.find_child("GrabBarCollider", true, false) as Area3D
	_assert(grab_bar_area != null, "SpatialPanel3D missing GrabBarCollider Area3D")
	if grab_bar_area != null:
		_assert(grab_bar_area.collision_layer == 2, "Visible panel GrabBarCollider must have collision_layer=2")
	var close_orb_area := hub_panel.find_child("CloseOrbCollider", true, false) as Area3D
	_assert(close_orb_area != null, "SpatialPanel3D missing CloseOrbCollider Area3D")
	_assert(hub_panel.has_signal("panel_focused"), "SpatialPanel3D missing panel_focused signal")
	hub_panel.call("set_focus_dim", true)
	await create_timer(0.22).timeout
	if glass_mat is ShaderMaterial:
		_assert(float((glass_mat as ShaderMaterial).get_shader_parameter("focus_dim")) < 1.0, "set_focus_dim(true) should dim focus_dim")
	hub_panel.call("set_focus_dim", false)

	# Verify hidden spatial nodes disable their colliders (no ghost colliders blocking rays!)
	var graph_node := main_inst.find_child("IdeaGraph3D", true, false) as Node3D
	if graph_node != null and not graph_node.visible:
		var graph_col := graph_node.get_node_or_null("Collider") as Area3D
		_assert(graph_col != null and graph_col.collision_layer == 0, "Hidden IdeaGraph3D Collider must have collision_layer=0")
	var pads_node := main_inst.find_child("SpatialPads3D", true, false) as Node3D
	if pads_node != null and not pads_node.visible:
		var arch_col := pads_node.find_child("ArchiveCollider", true, false) as Area3D
		var trash_col := pads_node.find_child("TrashCollider", true, false) as Area3D
		_assert(arch_col != null and arch_col.collision_layer == 0, "Hidden ArchiveCollider must have collision_layer=0")
		_assert(trash_col != null and trash_col.collision_layer == 0, "Hidden TrashCollider must have collision_layer=0")
	var studio_node := main_inst.find_child("CodeStudioPanel", true, false) as Node3D
	if studio_node != null and not studio_node.visible:
		var studio_col := studio_node.get_node_or_null("Collider") as Area3D
		_assert(studio_col != null and studio_col.collision_layer == 0, "Hidden CodeStudioPanel Collider must have collision_layer=0")

	_assert(note.get_node_or_null("NoteCollider") is Area3D, "SpatialNote missing NoteCollider Area3D")
	_assert(note.has_method("is_dragging"), "SpatialNote missing is_dragging")

	var PalmMenuScript := load("res://scripts/xr/hand_palm_menu.gd")
	var palm_menu: Node3D = PalmMenuScript.new()
	main_inst.add_child(palm_menu)
	await process_frame
	var menu_col := palm_menu.get_node_or_null("MenuCollider") as Area3D
	_assert(menu_col != null and menu_col.collision_layer == 0, "Closed HandPalmMenu3D MenuCollider must have collision_layer=0")
	palm_menu.call("set_menu_open", true, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.3, -0.5)))
	_assert(bool(palm_menu.call("is_menu_open")), "HandPalmMenu3D failed to open")
	_assert(menu_col != null and menu_col.collision_layer == 2, "Open HandPalmMenu3D MenuCollider must have collision_layer=2")
	palm_menu.call("set_menu_open", false)

	# 10. Voice-Controlled Sensitivity & Full XR/Workspace Settings
	var SettingsScript := load("res://scripts/xr/spatial_settings_manager.gd")
	var SpatialAudioScr := load("res://scripts/audio/spatial_audio.gd")
	var sm: RefCounted = SettingsScript.new(false)

	var r_inc: Dictionary = sm.call("parse_and_apply_voice_command", "subí la sensibilidad de pinza", false)
	_assert(bool(r_inc.get("handled", false)), "Voice command 'subí la sensibilidad de pinza' should be handled")
	_assert(absf(float(sm.call("get_float", "pinch_sensitivity")) - 1.20) < 0.01, "pinch_sensitivity should increment to 1.20 (got %.2f)" % float(sm.call("get_float", "pinch_sensitivity")))

	var r_dec_big: Dictionary = sm.call("parse_and_apply_voice_command", "bajá mucho la sensibilidad de agarre", false)
	_assert(bool(r_dec_big.get("handled", false)), "Voice command 'bajá mucho sensibilidad de agarre' should be handled")
	_assert(absf(float(sm.call("get_float", "grip_sensitivity")) - 0.60) < 0.01, "grip_sensitivity should decrement by 2 steps to 0.60 (got %.2f)" % float(sm.call("get_float", "grip_sensitivity")))

	sm.call("parse_and_apply_voice_command", "poné la sensibilidad de pinza al 80%", false)
	_assert(absf(float(sm.call("get_float", "pinch_sensitivity")) - 0.80) < 0.01, "80% pinch should set 0.80")
	sm.call("parse_and_apply_voice_command", "sensibilidad de agarre en 1.5", false)
	_assert(absf(float(sm.call("get_float", "grip_sensitivity")) - 1.50) < 0.01, "1.5 grip should set 1.50")
	sm.call("parse_and_apply_voice_command", "umbral de arrastre a 3.5 cm", false)
	_assert(absf(float(sm.call("get_float", "pinch_drag_threshold_cm")) - 3.5) < 0.05, "drag threshold should set 3.5 cm")

	var smooth_before: float = float(sm.call("get_float", "pointer_smoothing"))
	sm.call("parse_and_apply_voice_command", "puntero más rápido", false)
	_assert(float(sm.call("get_float", "pointer_smoothing")) < smooth_before, "'puntero más rápido' should lower pointer_smoothing")
	sm.call("parse_and_apply_voice_command", "puntero más estable", false)
	_assert(absf(float(sm.call("get_float", "pointer_smoothing")) - smooth_before) < 0.01, "'puntero más estable' should raise pointer_smoothing")

	var vad_before: float = float(sm.call("get_float", "mic_vad_threshold"))
	sm.call("parse_and_apply_voice_command", "micrófono más sensible", false)
	_assert(float(sm.call("get_float", "mic_vad_threshold")) < vad_before, "'micrófono más sensible' should lower mic_vad_threshold")

	sm.call("parse_and_apply_voice_command", "ocultá el rayo", false)
	_assert(not bool(sm.call("get_bool", "ray_visible")), "'ocultá el rayo' should disable ray_visible")
	sm.call("parse_and_apply_voice_command", "oculta las manos", false)
	_assert(absf(float(sm.call("get_float", "hand_skeleton_opacity"))) < 0.01, "'oculta las manos' should set hand_skeleton_opacity=0")
	sm.call("parse_and_apply_voice_command", "muestra las manos", false)
	_assert(absf(float(sm.call("get_float", "hand_skeleton_opacity")) - 1.0) < 0.01, "'muestra las manos' should restore hand_skeleton_opacity=1")
	sm.call("parse_and_apply_voice_command", "desactiva snap a paredes", false)
	_assert(not bool(sm.call("get_bool", "panel_wall_snap")), "'desactiva snap a paredes' should set false")
	sm.call("parse_and_apply_voice_command", "activa recentrado bimanual", false)
	_assert(bool(sm.call("get_bool", "bimanual_auto_recenter")), "'activa recentrado bimanual' should set true")
	sm.call("parse_and_apply_voice_command", "modo vr", false)
	_assert(not bool(sm.call("get_bool", "passthrough_enabled")), "'modo vr' should disable passthrough_enabled")
	sm.call("parse_and_apply_voice_command", "malla wireframe", false)
	_assert(String(sm.call("get_string", "room_mesh_mode")) == "wireframe", "'malla wireframe' should set wireframe")

	var r_comp: Dictionary = sm.call("parse_and_apply_voice_command", "subí pinza y baja el suavizado", false)
	_assert(bool(r_comp.get("handled", false)) and (r_comp.get("changed_keys", []) as Array).size() >= 2, "Compound voice command should apply multiple keys")

	sm.call("parse_and_apply_voice_command", "modo preciso", false)
	_assert(absf(float(sm.call("get_float", "pinch_sensitivity")) - 0.78) < 0.01, "'modo preciso' should apply pinch=0.78")
	_assert(absf(float(sm.call("get_float", "pointer_smoothing")) - 0.82) < 0.01, "'modo preciso' should apply smoothing=0.82")

	var r_q: Dictionary = sm.call("parse_and_apply_voice_command", "qué ajustes tengo", false)
	_assert(bool(r_q.get("handled", false)) and bool(r_q.get("is_query", false)), "Query command should return is_query=true")
	var r_open: Dictionary = sm.call("parse_and_apply_voice_command", "abrir ajustes", false)
	_assert(String(r_open.get("ui_action", "")) == "open_settings", "'abrir ajustes' should return ui_action=open_settings")
	var r_close: Dictionary = sm.call("parse_and_apply_voice_command", "cerrar ajustes", false)
	_assert(String(r_close.get("ui_action", "")) == "close_settings", "'cerrar ajustes' should return ui_action=close_settings")
	sm.call("parse_and_apply_voice_command", "restaurar ajustes", false)
	_assert(absf(float(sm.call("get_float", "pinch_sensitivity")) - 1.0) < 0.01, "'restaurar ajustes' should reset pinch_sensitivity=1.0")

	for fp_phrase: String in ["Hey Buddy, busca WebXR", "corre wZed", "Recentra el espacio", "oculta el editor", "silencia el micrófono", "simula un limite 429 en el free revolver"]:
		_assert(not bool(SettingsScript.call("looks_like_settings_command", fp_phrase)), "False-positive guard failed on: %s" % fp_phrase)

	# Persistence round-trip
	var tmp_settings_path := "user://test_spatial_settings_roundtrip.json"
	sm.call("set_setting", "pinch_sensitivity", 1.45, false)
	_assert(bool(sm.call("save_settings", tmp_settings_path)), "save_settings should succeed")
	var sm2: RefCounted = SettingsScript.new(false)
	_assert(bool(sm2.call("load_settings", tmp_settings_path)), "load_settings should succeed")
	_assert(absf(float(sm2.call("get_float", "pinch_sensitivity")) - 1.45) < 0.01, "Persisted pinch_sensitivity mismatch")
	if FileAccess.file_exists(tmp_settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_settings_path))

	# Live Workspace propagation checks
	var prev_settings_existed: bool = FileAccess.file_exists("user://spatial_settings.json")
	var prev_settings_raw: String = FileAccess.get_file_as_string("user://spatial_settings.json") if prev_settings_existed else ""
	var prev_live_json_existed: bool = FileAccess.file_exists(SettingsScript.LIVE_JSON_PATH)
	var prev_live_json_raw: String = FileAccess.get_file_as_string(SettingsScript.LIVE_JSON_PATH) if prev_live_json_existed else ""
	var live_mgr: RefCounted = coord.call("get_settings_manager")
	_assert(live_mgr != null, "Workspace.get_settings_manager() must not be null")
	coord.call("apply_voice_settings_command", "poné la sensibilidad de pinza al 160%")
	if xr_mgr != null:
		_assert(float(xr_mgr.get("_trigger_threshold")) < 0.55, "XRManager _trigger_threshold should lower when pinch_sensitivity=1.60")
		var pe: Variant = xr_mgr.get("_pose_engine")
		if pe != null:
			_assert(float(pe.get("pinch_abs_press_m")) > 0.028, "XRHandPoseEngine pinch_abs_press_m should widen when pinch_sensitivity=1.60")
	coord.call("apply_voice_settings_command", "desactiva toque directo")
	if xr_mgr != null:
		_assert(not bool(xr_mgr.call("is_near_field_enabled")), "XRManager is_near_field_enabled should become false")
	coord.call("apply_voice_settings_command", "desactiva snap a paredes")
	_assert(not bool(hub_panel.get("snap_to_room_surfaces")), "SpatialPanel3D snap_to_room_surfaces should become false")
	coord.call("apply_voice_settings_command", "apaga sonido")
	_assert(bool(SpatialAudioScr.call("is_sfx_muted")), "SpatialAudio.sfx_muted should become true")
	coord.call("apply_voice_settings_command", "activa el sonido")
	_assert(not bool(SpatialAudioScr.call("is_sfx_muted")), "SpatialAudio.sfx_muted should become false after 'activa el sonido'")

	var t2d: Node = coord.call("_find_transcript_2d")
	_assert(t2d != null, "TranscriptPanel2D not found for live voice test")
	if t2d != null:
		var ac_node: Variant = t2d.call("get_audio_capture")
		var old_vad: float = float(ac_node.get("speech_threshold"))
		coord.call("apply_voice_settings_command", "micrófono más sensible")
		_assert(float(ac_node.get("speech_threshold")) < old_vad, "AudioCaptureService speech_threshold should decrease")
		coord.call("apply_voice_settings_command", "abrir ajustes")
		await process_frame
		var xr_scroll: Variant = t2d.get("_xr_settings_scroll")
		_assert(xr_scroll != null and bool((xr_scroll as Control).visible), "Opening settings should display XR settings tab")

		# 4-second transcript + tool dedup test
		live_mgr.call("set_setting", "pinch_sensitivity", 1.0, false)
		coord.call("_on_gpt_live_user_transcript", "subí la sensibilidad de pinza", t2d)
		var after_tr: float = float(live_mgr.call("get_float", "pinch_sensitivity"))
		_assert(absf(after_tr - 1.20) < 0.01, "Transcript settings command should advance pinch_sensitivity to 1.20 (got %.2f)" % after_tr)
		coord.call("_on_gpt_live_tool_call", "call_dedup_test", "adjust_settings", {"command": "subí la sensibilidad de pinza"}, t2d)
		var after_tool: float = float(live_mgr.call("get_float", "pinch_sensitivity"))
		_assert(absf(after_tool - 1.20) < 0.01, "Dedup guard should prevent double-increment (got %.2f)" % after_tool)

	# GptLiveClient payload + LIVE_SESSIONS delegation routing tests
	var GptLiveScript := load("res://scripts/ai/gpt_live_client.gd")
	var test_live: Node = GptLiveScript.new()
	main_inst.add_child(test_live)
	test_live.call("configure", "test-key", "gpt-4o-realtime-preview", "alloy", "", "")
	var upd_payload: Dictionary = test_live.call("build_session_update_payload")
	var upd_sess: Dictionary = upd_payload.get("session", {})
	var tool_names: Array[String] = []
	for t_def in (upd_sess.get("tools", []) as Array):
		if t_def is Dictionary:
			tool_names.append(String((t_def as Dictionary).get("name", "")))
	_assert(tool_names.has("adjust_settings") and tool_names.has("get_settings"), "REALTIME_V1 tools must include adjust_settings & get_settings")

	test_live.call("configure", "azure-test-key", "gpt-live-1", "marin", "", "https://example.services.ai.azure.com")
	var emitted_tools: Array[Dictionary] = []
	test_live.connect("tool_call_received", func(_cid: String, tname: String, targs: Dictionary) -> void:
		emitted_tools.append({"name": tname, "args": targs})
	)
	test_live.call("handle_server_event", {
		"type": "session.delegation.created",
		"delegation_id": "dlg_set_1",
		"delegation": {"prompt": "subí la sensibilidad de pinza"},
	})
	test_live.call("handle_server_event", {
		"type": "session.delegation.created",
		"delegation_id": "dlg_code_1",
		"delegation": {"prompt": "refactoriza thinking_orb.gd"},
	})
	_assert(emitted_tools.size() == 2 and emitted_tools[0]["name"] == "adjust_settings" and emitted_tools[1]["name"] == "delegate_agent_task", "LIVE_SESSIONS delegation should route settings to adjust_settings and coding to delegate_agent_task")

	# 11. Live JSON Interaction Engine & Right-Hand Radial Gauges Bar tests
	live_mgr.call("reset_defaults", false)
	var live_doc_0: Dictionary = live_mgr.call("get_live_document")
	_assert(int(live_doc_0.get("schema_version", 0)) == 1, "Live JSON schema_version should be 1")
	_assert(live_doc_0.has("settings") and live_doc_0.has("interaction_rules") and live_doc_0.has("adaptive_model"), "Live JSON must contain settings, interaction_rules, and adaptive_model")

	var patch_dict_res: Dictionary = live_mgr.call("apply_live_json_patch", {
		"preset": "precise",
		"settings": {"pinch_sensitivity": 1.25},
		"interaction_rules": {"bimanual_scale_enabled": false, "palm_menu_grace_sec": 0.65},
		"right_hand_gauges": ["pinch_sensitivity", "grip_sensitivity", "pointer_smoothing", "audio_volume", "direct_grab_radius_cm"],
		"reason": "smoke_dict_patch",
	}, false, "model")
	_assert(bool(patch_dict_res.get("ok", false)), "apply_live_json_patch with Dictionary must succeed")
	var live_doc_1: Dictionary = live_mgr.call("get_live_document")
	_assert(String(live_doc_1.get("profile_name", "")) == "preciso", "English alias 'precise' should resolve to 'preciso'")
	_assert(absf(float(live_mgr.call("get_float", "pinch_sensitivity")) - 1.25) < 0.01, "Live JSON Dict patch should set pinch_sensitivity=1.25")
	_assert(not bool(live_mgr.call("get_rule", "bimanual_scale_enabled", true)), "Live JSON Dict patch should set bimanual_scale_enabled=false")
	var gauges_after_patch: Array = live_mgr.call("get_right_hand_gauges")
	_assert(gauges_after_patch.size() == 5 and gauges_after_patch.has("audio_volume"), "Live JSON Dict patch should update right_hand_gauges")
	var hist_1: Array = (live_doc_1.get("adaptive_model", {}) as Dictionary).get("history", [])
	_assert(not hist_1.is_empty(), "adaptive_model.history should record Live JSON patch")

	var patch_str_res: Dictionary = live_mgr.call("apply_live_json_patch", '{"settings":{"pointer_smoothing":0.42},"reason":"test_str"}', false, "model")
	_assert(bool(patch_str_res.get("ok", false)) and absf(float(live_mgr.call("get_float", "pointer_smoothing")) - 0.42) < 0.01, "apply_live_json_patch should parse JSON strings")

	# External file hot-reload polling (poll_external_live_json)
	var tmp_live_path := "user://test_live_profile_reload.json"
	var sm_hot: RefCounted = SettingsScript.new(false)
	sm_hot.call("set_setting", "pinch_sensitivity", 1.0, false)
	var hot_doc: Dictionary = sm_hot.call("get_live_document")
	var hot_settings: Dictionary = (hot_doc.get("settings", {}) as Dictionary).duplicate()
	var hot_rules: Dictionary = (hot_doc.get("interaction_rules", {}) as Dictionary).duplicate()
	hot_settings["pinch_sensitivity"] = 1.77
	hot_rules["bimanual_scale_enabled"] = false
	hot_doc["settings"] = hot_settings
	hot_doc["interaction_rules"] = hot_rules
	var hf_w: FileAccess = FileAccess.open(tmp_live_path, FileAccess.WRITE)
	if hf_w != null:
		hf_w.store_string(JSON.stringify(hot_doc, "  "))
		hf_w.flush()
	var poll_res: Dictionary = sm_hot.call("poll_external_live_json", tmp_live_path)
	_assert(bool(poll_res.get("reloaded", false)), "poll_external_live_json should reload external changes")
	_assert(absf(float(sm_hot.call("get_float", "pinch_sensitivity")) - 1.77) < 0.01, "Hot-reloaded pinch_sensitivity should be 1.77")
	_assert(not bool(sm_hot.call("get_rule", "bimanual_scale_enabled", true)), "Hot-reloaded bimanual_scale_enabled should be false")
	var hot_loaded_doc: Dictionary = sm_hot.call("get_live_document")
	_assert(String(hot_loaded_doc.get("updated_by", "")) == "live_json_file", "Hot-reloaded updated_by should be 'live_json_file'")
	if FileAccess.file_exists(tmp_live_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_live_path))

	# Qualitative comfort, rules & right-hand gauge voice commands
	var sm_q: RefCounted = SettingsScript.new(false)
	var pre_smooth: float = float(sm_q.call("get_float", "pointer_smoothing"))
	sm_q.call("parse_and_apply_voice_command", "se mueve muy rápido y tiembla", false)
	_assert(float(sm_q.call("get_float", "pointer_smoothing")) > pre_smooth, "'se mueve muy rápido y tiembla' should increase pointer_smoothing")

	var pre_grip: float = float(sm_q.call("get_float", "grip_sensitivity"))
	var pre_grab_r: float = float(sm_q.call("get_float", "direct_grab_radius_cm"))
	sm_q.call("parse_and_apply_voice_command", "cuesta agarrar las ventanas", false)
	_assert(float(sm_q.call("get_float", "grip_sensitivity")) > pre_grip or float(sm_q.call("get_float", "direct_grab_radius_cm")) > pre_grab_r, "'cuesta agarrar las ventanas' should boost grip sensitivity or direct grab radius")

	sm_q.call("parse_and_apply_voice_command", "desactiva escala bimanual", false)
	_assert(not bool(sm_q.call("get_rule", "bimanual_scale_enabled", true)), "'desactiva escala bimanual' should disable bimanual_scale_enabled")

	_assert(String(sm_q.call("parse_and_apply_voice_command", "abrir gauges", false).get("ui_action", "")) == "open_gauges", "'abrir gauges' -> open_gauges")
	_assert(String(sm_q.call("parse_and_apply_voice_command", "fijar gauges", false).get("ui_action", "")) == "pin_gauges", "'fijar gauges' -> pin_gauges")
	_assert(String(sm_q.call("parse_and_apply_voice_command", "soltar gauges", false).get("ui_action", "")) == "unpin_gauges", "'soltar gauges' -> unpin_gauges")
	_assert(String(sm_q.call("parse_and_apply_voice_command", "cerrar gauges", false).get("ui_action", "")) == "close_gauges", "'cerrar gauges' -> close_gauges")

	sm_q.call("set_right_hand_gauges", ["pinch_sensitivity", "grip_sensitivity", "pointer_smoothing", "direct_grab_radius_cm"], false, "test")
	sm_q.call("parse_and_apply_voice_command", "poné volumen en mano derecha", false)
	_assert((sm_q.call("get_right_hand_gauges") as Array).has("audio_volume"), "'poné volumen en mano derecha' should add audio_volume to right_hand_gauges")

	# HandGaugeMenu3D collider, paging & pin-in-space checks
	live_mgr.call("reset_defaults", false)
	if xr_mgr != null:
		var gmenu: Variant = xr_mgr.call("get_right_hand_gauge_menu")
		_assert(gmenu != null and is_instance_valid(gmenu), "XRManager.get_right_hand_gauge_menu() must not be null")
		if gmenu != null:
			var g_col: Area3D = (gmenu as Node).get_node_or_null("MenuCollider") as Area3D
			_assert(g_col != null and g_col.collision_layer == 0, "Closed HandGaugeMenu3D collider must have collision_layer=0")
			gmenu.call("set_menu_open", true, Transform3D.IDENTITY)
			_assert(bool(gmenu.call("is_menu_open")), "HandGaugeMenu3D should open")
			_assert(g_col != null and g_col.collision_layer == 2, "Open HandGaugeMenu3D collider must have collision_layer=2")
			var page0_keys: Array = gmenu.call("get_active_gauge_keys")
			_assert(page0_keys.size() == 4, "HandGaugeMenu3D page 0 should have 4 active gauges")
			gmenu.call("next_page")
			var page1_keys: Array = gmenu.call("get_active_gauge_keys")
			_assert(not page1_keys.is_empty() and page1_keys[0] != page0_keys[0], "HandGaugeMenu3D next_page() should switch active gauge keys")
			gmenu.call("prev_page")
			_assert(gmenu.call("get_active_gauge_keys") == page0_keys, "HandGaugeMenu3D prev_page() should restore page 0 keys")
			gmenu.call("set_pinned", true)
			gmenu.call("set_menu_open", false, Transform3D.IDENTITY)
			_assert(bool(gmenu.call("is_menu_open")), "Pinned HandGaugeMenu3D must stay open across set_menu_open(false)")
			gmenu.call("set_pinned", false)
			gmenu.call("set_menu_open", false, Transform3D.IDENTITY, true)
			_assert(not bool(gmenu.call("is_menu_open")) and g_col.collision_layer == 0, "Force-closed HandGaugeMenu3D must close and disable collider")

	# Rule propagation to SpatialPanel3D & XRManager + GPT Live Live-JSON tools/delegation
	coord.call("patch_live_interaction_json", {
		"interaction_rules": {
			"bimanual_scale_enabled": false,
			"direct_poke_priority": false,
			"palm_menu_grace_sec": 0.75,
		},
	}, "model", "smoke_rules")
	_assert(not bool(hub_panel.get("_bimanual_scale_enabled")), "SpatialPanel3D _bimanual_scale_enabled should update via patch_live_interaction_json")
	if xr_mgr != null:
		_assert(not bool(xr_mgr.call("is_direct_poke_priority")), "XRManager is_direct_poke_priority should become false")
		_assert(absf(float(xr_mgr.call("get_palm_menu_grace_sec")) - 0.75) < 0.01, "XRManager palm_menu_grace_sec should become 0.75")

	_assert(tool_names.has("get_live_interaction_json") and tool_names.has("patch_live_interaction_json"), "REALTIME_V1 tools must include get_live_interaction_json & patch_live_interaction_json")
	emitted_tools.clear()
	test_live.call("handle_server_event", {
		"type": "session.delegation.created",
		"delegation_id": "dlg_json_inline_1",
		"delegation": {"prompt": 'Aplica este ajuste {"settings":{"pinch_sensitivity":1.35},"reason":"inline_test"}'},
	})
	_assert(emitted_tools.size() == 1 and emitted_tools[0]["name"] == "patch_live_interaction_json", "Inline JSON delegation should route to patch_live_interaction_json")

	if t2d != null:
		coord.call("_on_gpt_live_tool_call", "cid_json_1", "patch_live_interaction_json", {
			"settings": {"grip_sensitivity": 1.35},
			"reason": "tool_test",
		}, t2d)
		_assert(absf(float(live_mgr.call("get_float", "grip_sensitivity")) - 1.35) < 0.01, "GPT Live patch_live_interaction_json tool should set grip_sensitivity=1.35")

	# Restore clean settings & Live JSON state after test
	if prev_settings_existed and not prev_settings_raw.is_empty():
		var rf: FileAccess = FileAccess.open("user://spatial_settings.json", FileAccess.WRITE)
		if rf != null:
			rf.store_string(prev_settings_raw)
			rf.flush()
		live_mgr.call("load_settings")
		live_mgr.call("apply_settings_patch", live_mgr.call("get_all_settings"), false)
	else:
		live_mgr.call("reset_defaults", false)
		if FileAccess.file_exists("user://spatial_settings.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://spatial_settings.json"))

	if prev_live_json_existed and not prev_live_json_raw.is_empty():
		var lf_r: FileAccess = FileAccess.open(SettingsScript.LIVE_JSON_PATH, FileAccess.WRITE)
		if lf_r != null:
			lf_r.store_string(prev_live_json_raw)
			lf_r.flush()
		live_mgr.call("poll_external_live_json")
	else:
		if FileAccess.file_exists(SettingsScript.LIVE_JSON_PATH):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsScript.LIVE_JSON_PATH))

	main_inst.queue_free()
	for _j in range(3):
		await process_frame

	if _failures.is_empty():
		print("GODOT_DEMO_SMOKE_TEST_OK")
		quit(0)
	else:
		printerr("GODOT_DEMO_SMOKE_TEST_FAILED (%d failures)" % _failures.size())
		quit(1)


func _make_synthetic_hand(is_right: bool, mode: String) -> Array[Vector3]:
	var j: Array[Vector3] = []
	j.resize(26)
	var x_sign := 1.0 if is_right else -1.0
	var wrist := Vector3(x_sign * 0.20, 1.32, -0.35)
	j[XRHandTracker.HAND_JOINT_WRIST] = wrist
	j[XRHandTracker.HAND_JOINT_PALM] = wrist + Vector3(0.0, 0.0, -0.055)

	# Anatomically accurate palm-up hand: thumb/index side is +X on right hand, -X on left hand
	var idx_x := 0.025 if is_right else -0.025
	j[XRHandTracker.HAND_JOINT_THUMB_METACARPAL] = wrist + Vector3(idx_x * 0.9, 0.005, -0.025)
	j[XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL] = wrist + Vector3(idx_x * 1.5, 0.008, -0.050)
	j[XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL] = wrist + Vector3(idx_x * 1.9, 0.010, -0.075)
	j[XRHandTracker.HAND_JOINT_THUMB_TIP] = wrist + Vector3(idx_x * 2.2, 0.010, -0.100)

	var finger_metas := [
		XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL,
		XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL,
	]
	var finger_xs := [idx_x, 0.0, -idx_x * 0.72, -idx_x * 1.40]
	for f_idx in range(4):
		var meta_pos := wrist + Vector3(finger_xs[f_idx], 0.0, -0.035 if f_idx == 1 else -0.032)
		var base: int = int(finger_metas[f_idx])
		j[base] = meta_pos
		var curl_this := (mode == "fist_grip" and f_idx >= 1)
		if curl_this:
			j[base + 1] = meta_pos + Vector3(0.0, 0.0, -0.053)
			j[base + 2] = meta_pos + Vector3(0.0, 0.035, -0.053)
			j[base + 3] = meta_pos + Vector3(0.0, 0.042, -0.025)
			j[base + 4] = meta_pos + Vector3(0.0, 0.025, -0.012)
		else:
			j[base + 1] = meta_pos + Vector3(0.0, 0.0, -0.053)
			j[base + 2] = meta_pos + Vector3(0.0, 0.0, -0.088)
			j[base + 3] = meta_pos + Vector3(0.0, 0.0, -0.112)
			j[base + 4] = meta_pos + Vector3(0.0, 0.0, -0.130)

	if mode == "pinch":
		j[XRHandTracker.HAND_JOINT_THUMB_TIP] = j[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] + Vector3(0.004, 0.0, 0.0)
	return j

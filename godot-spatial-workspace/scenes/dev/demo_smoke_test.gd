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
	_assert(bool(fist_res.get("is_fist_grip", false)), "Expected 4-finger fist_grip true")
	_assert(bool(fist_res.get("grip", false)), "Expected fist grip true")
	_assert(float(fist_res.get("index_curl", 0.0)) > 0.45, "Expected curled index during full fist_grip (>0.45)")

	pose_engine.call("reset_hand", 1)
	var right_point := _make_synthetic_hand(true, "point")
	var point_res: Dictionary = pose_engine.call("update_hand", 1, right_point, head_pos, 0.02)
	_assert(bool(point_res.get("is_point_poke", false)), "Expected synthetic point pose is_point_poke=true")
	_assert(not bool(point_res.get("is_fist_grip", true)) and not bool(point_res.get("grip", true)), "Pointing pose must NEVER trigger grip")
	_assert(String(point_res.get("pose_name", "")) == "point", "Expected point pose_name == 'point'")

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
		hub_panel.visible = false
		_assert(grab_bar_area.collision_layer == 0, "Hidden SpatialPanel3D GrabBarCollider must have collision_layer=0")
		hub_panel.visible = true
		_assert(grab_bar_area.collision_layer == 2, "Restored SpatialPanel3D GrabBarCollider must have collision_layer=2")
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

	# DocumentCarousel unified GrabBar/anti-grab contract: collider follows visibility
	# and a passive swipe must never auto-open a hidden carousel.
	var carousel_node := coord.get("_carousel") as Node3D
	_assert(carousel_node != null and is_instance_valid(carousel_node), "Workspace _carousel missing")
	if carousel_node != null:
		var carousel_grab_bar := carousel_node.find_child("GrabBarCollider", true, false) as Area3D
		_assert(carousel_grab_bar != null, "DocumentCarousel missing GrabBarCollider Area3D")
		var carousel_was_visible: bool = carousel_node.visible
		carousel_node.visible = true
		if carousel_grab_bar != null:
			_assert(carousel_grab_bar.collision_layer == 2, "Visible DocumentCarousel GrabBarCollider must have collision_layer=2")
		carousel_node.visible = false
		if carousel_grab_bar != null:
			_assert(carousel_grab_bar.collision_layer == 0, "Hidden DocumentCarousel GrabBarCollider must have collision_layer=0")
		coord.call("_step_carousel_card", 1)
		_assert(not carousel_node.visible, "Passive _step_carousel_card(1) must not reveal a hidden DocumentCarousel")
		carousel_node.visible = carousel_was_visible

	# ThinkingOrb unified GrabBar + XR rest-zone & overlap arbitration contracts
	if orb != null:
		var orb_grab_bar := orb.find_child("GrabBarCollider", true, false) as Area3D
		_assert(orb_grab_bar != null, "ThinkingOrb missing GrabBarCollider Area3D")
		var orb_was_visible: bool = orb.visible
		orb.visible = true
		if orb_grab_bar != null:
			_assert(orb_grab_bar.collision_layer == 2, "Visible ThinkingOrb GrabBarCollider must have collision_layer=2")
		orb.visible = false
		if orb_grab_bar != null:
			_assert(orb_grab_bar.collision_layer == 0, "Hidden ThinkingOrb GrabBarCollider must have collision_layer=0")
		orb.visible = orb_was_visible

	if xr_mgr != null:
		var test_head := Vector3(0.0, 1.6, 0.0)
		_assert(bool(xr_mgr.call("evaluate_hand_rest_zone", Vector3(0.2, 1.0, -0.35), test_head, Vector3.FORWARD, false)), "Lowered hand must enter rest zone")
		_assert(not bool(xr_mgr.call("evaluate_hand_rest_zone", Vector3(0.2, 1.4, -0.45), test_head, Vector3.FORWARD, false)), "Raised forward hand must not enter rest zone")
		_assert(not bool(xr_mgr.call("evaluate_hand_rest_zone", Vector3(0.2, 1.0, -0.35), test_head, Vector3.FORWARD, true)), "Actively holding hand must never enter rest zone")
		var ovl_prox: Dictionary = xr_mgr.call("evaluate_hand_overlap", Vector3(-0.04, 1.4, -0.45), Vector3(0.04, 1.4, -0.48), test_head, false, false, false, 1)
		_assert(bool(ovl_prox.get("overlapping", false)), "Hands 8.5 cm apart must trigger overlap")
		_assert(int(ovl_prox.get("primary_hand", -1)) == 0 and int(ovl_prox.get("occluded_hand", -1)) == 1, "Closer-to-HMD hand must win overlap arbitration")
		var ovl_hold: Dictionary = xr_mgr.call("evaluate_hand_overlap", Vector3(-0.04, 1.4, -0.52), Vector3(0.04, 1.4, -0.42), test_head, true, true, false, 1)
		_assert(int(ovl_hold.get("primary_hand", -1)) == 0, "Holding hand must retain priority during overlap")
		var ovl_far: Dictionary = xr_mgr.call("evaluate_hand_overlap", Vector3(-0.30, 1.4, -0.45), Vector3(0.30, 1.4, -0.45), test_head, false, false, false, 1)
		_assert(not bool(ovl_far.get("overlapping", true)), "Separated hands must not trigger overlap")
		var ovl_side: Dictionary = xr_mgr.call("evaluate_hand_overlap", Vector3(-0.10, 1.4, -1.0), Vector3(0.10, 1.4, -1.0), test_head, false, false, false, 1)
		_assert(not bool(ovl_side.get("overlapping", true)), "Side-by-side hands at the same depth must not trigger self-occlusion (bimanual)")
		# Untracked-hand phantom pointer & PICO controller mode arbitration
		_assert(String(xr_mgr.call("classify_input_mode", "/interaction_profiles/bytedance/pico4_controller", true, true, XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED)) == "controller", "Tracked PICO 4 controller must win over stale hand tracker")
		_assert(String(xr_mgr.call("classify_input_mode", "/interaction_profiles/ext/hand_interaction_ext", false, false, 0)) == "none", "Untracked hand_interaction_ext must return none (no phantom pointer)")
		_assert(String(xr_mgr.call("classify_input_mode", "/interaction_profiles/ext/hand_interaction_ext", false, true, XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED)) == "bare_hand", "Tracked bare hand must return bare_hand")
		_assert(String(xr_mgr.call("classify_input_mode", "/interaction_profiles/bytedance/pico4_controller", false, false, 0)) == "none", "Untracked controller must return none")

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
	# Pilar 2 (room anchors) persists surface anchors to user://spatial_anchors.json
	var anchors_path: String = "user://spatial_anchors.json"
	var prev_anchors_existed: bool = FileAccess.file_exists(anchors_path)
	var prev_anchors_raw: String = FileAccess.get_file_as_string(anchors_path) if prev_anchors_existed else ""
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
			_assert(gmenu.has_signal("undo_requested") and gmenu.has_signal("redo_requested"), "Right-hand History Dock must expose undo/redo signals")
			_assert(gmenu.has_method("update_history_view"), "Right-hand History Dock must expose update_history_view")
			gmenu.call("update_history_view", 2, 1, [{"actor": "opencode_mcp", "label": "Abrir Browser", "stack": "undo"}])
			gmenu.call("set_pinned", true)
			gmenu.call("set_menu_open", false, Transform3D.IDENTITY)
			_assert(bool(gmenu.call("is_menu_open")), "Pinned HandGaugeMenu3D must stay open across set_menu_open(false)")
			gmenu.call("set_pinned", false)
			gmenu.call("set_menu_open", false, Transform3D.IDENTITY, true)
			_assert(not bool(gmenu.call("is_menu_open")) and g_col.collision_layer == 0, "Force-closed HandGaugeMenu3D must close and disable collider")

			# Sensor Lab access on demand (no radial dials on right hand)
			_assert(coord.get("_sensor_lab_panel") == null, "Launcher/state polling must not eagerly create Sensor Lab")
			var lab_panel: Node3D = coord.call("get_sensor_lab_panel") as Node3D
			_assert(lab_panel != null and is_instance_valid(lab_panel), "Workspace must create SensorLabPanel3D on demand")
			if lab_panel != null:
				_assert(lab_panel.has_method("is_dragging"), "SensorLabPanel3D must inherit SpatialPanel3D.is_dragging")
				_assert(lab_panel.has_method("get_glass_material"), "SensorLabPanel3D must inherit SpatialPanel3D.get_glass_material")
				var lab_grab_bar: Area3D = lab_panel.find_child("GrabBarCollider", true, false) as Area3D
				_assert(lab_grab_bar != null, "SensorLabPanel3D missing GrabBarCollider Area3D")
				if lab_grab_bar != null:
					_assert(lab_grab_bar.collision_layer == 0, "Closed Sensor Lab GrabBarCollider must have collision_layer=0")
				var lab_col: Area3D = lab_panel.get_node_or_null("SensorLabCollider") as Area3D
				_assert(lab_col != null and lab_col.collision_layer == 0, "Closed Sensor Lab collider must have collision_layer=0")
				var sensor_btn: Button = gmenu.call("get_sensor_lab_button") as Button
				_assert(sensor_btn != null and sensor_btn.text.contains("Sensor Lab"), "Right hand dock must expose a labeled Sensor Lab button")
				if sensor_btn != null:
					sensor_btn.emit_signal("pressed")
				else:
					gmenu.call("request_sensor_lab")
				await process_frame
				_assert(bool(lab_panel.call("is_panel_open")), "HandGaugeMenu3D Sensor Lab button must open Sensor Lab")
				_assert(bool(coord.call("is_sensor_lab_open")), "Workspace reports Sensor Lab open for hand-menu state sync")
				_assert(lab_col != null and lab_col.collision_layer == 2, "Open Sensor Lab collider must have collision_layer=2")
				if lab_grab_bar != null:
					_assert(lab_grab_bar.collision_layer == 2, "Open Sensor Lab GrabBarCollider must have collision_layer=2")
				var test_ids: Array = lab_panel.call("get_test_ids")
				_assert(test_ids.size() == 10, "Sensor Lab must expose 10 tests including stereo (got %d)" % test_ids.size())
				_assert(test_ids.has("stereo"), "Sensor Lab tests must include stereo L+R")
				_assert(test_ids.has("body"), "Sensor Lab tests must include body tracking")
				for tid in test_ids:
					lab_panel.call("select_test", String(tid))
					await process_frame
					if String(tid) == "stereo":
						# Let the demo stereo pair emit both tagged frames and exercise
						# the side-by-side preview + quality metrics path.
						await create_timer(1.15).timeout
						await process_frame
				_assert(String(lab_panel.call("get_selected_test")) == "anchors", "Sensor Lab select_test should switch the active test")
				lab_panel.call("_set_footer", "No se pudo iniciar cámara", Color(1.0, 0.5, 0.5))
				lab_panel.call("select_test", "mesh")
				await process_frame
				var lab_footer: Label = lab_panel.get("_footer_lbl") as Label
				_assert(lab_footer != null and not lab_footer.text.contains("cámara"), "Selecting Malla clears stale camera error from the footer")
				lab_panel.call("set_open", false)
				await process_frame
				_assert(not bool(lab_panel.call("is_panel_open")), "Sensor Lab must close with set_open(false)")
				_assert(lab_col != null and lab_col.collision_layer == 0, "Closed Sensor Lab collider must return collision_layer=0")
				if lab_grab_bar != null:
					_assert(lab_grab_bar.collision_layer == 0, "Closed Sensor Lab GrabBarCollider must return collision_layer=0")
				coord.call("_on_palm_menu_action", "sensor_lab")
				await process_frame
				_assert(bool(lab_panel.call("is_panel_open")), "Left palm Sensor Lab action must open Sensor Lab")
				coord.call("_on_palm_menu_action", "sensor_lab")
				await process_frame
				_assert(not bool(lab_panel.call("is_panel_open")), "Left palm Sensor Lab action toggles Sensor Lab closed")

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

	# 12. Pilar 1 & 2 — Generative Spatial AI: scene graph registry, hand-first object
	#     controller, declarative spatial-ui, quick look, volumes, runtime meshes,
	#     map dioramas and the web composition layers.
	var SceneRegistryScript: Variant = load("res://scripts/workspace/spatial_scene_registry.gd")
	var ObjectControllerScript: Variant = load("res://scripts/workspace/spatial_object_controller.gd")
	var UiParserScript: Variant = load("res://scripts/ui/spatial_ui_parser.gd")
	var UiRenderer2DScript: Variant = load("res://scripts/ui/spatial_ui_renderer_2d.gd")
	var VolumeRendererScript: Variant = load("res://scripts/ui/spatial_volume_renderer_3d.gd")
	var QuickLookScript: Variant = load("res://scripts/ui/spatial_quick_look.gd")
	var VolumeScript: Variant = load("res://scripts/ui/spatial_volume_3d.gd")
	var MeshLoaderScript: Variant = load("res://scripts/ui/runtime_mesh_loader.gd")
	var DioramaScript: Variant = load("res://scripts/ui/spatial_map_diorama.gd")
	var WebPanelScript: Variant = load("res://scripts/ui/spatial_web_panel_3d.gd")
	var SpatialNoteScript: Variant = load("res://scripts/workspace/spatial_notes.gd")

	var engine_snapshot: Dictionary = coord.call("get_spatial_scene_snapshot", true)
	_assert(not engine_snapshot.is_empty(), "Workspace.get_spatial_scene_snapshot returned empty")
	var registry: RefCounted = coord.call("get_scene_registry")
	_assert(registry != null, "Workspace.get_scene_registry() must not be null")
	if registry == null:
		printerr("[SMOKE FAIL] Spatial Pilar 1/2 registry unavailable")
		quit(1)
		return
	var controller: RefCounted = ObjectControllerScript.new()
	controller.call("configure", registry, main_inst, xr_mgr)

	var scene_consts: Dictionary = SceneRegistryScript.get_script_constant_map()
	_assert(is_equal_approx(float(scene_consts.get("DIVERGENCE_THRESHOLD_DEG", 0.0)), 18.0), "SpatialSceneGraphRegistry DIVERGENCE_THRESHOLD_DEG must be 18 deg")

	var smoke_cam := Camera3D.new()
	smoke_cam.name = "SmokePilarCamera"
	main_inst.add_child(smoke_cam)
	smoke_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.4, 0.0))

	var smoke_note := Node3D.new()
	smoke_note.name = "SmokePilarNote"
	main_inst.add_child(smoke_note)
	smoke_note.global_position = Vector3(0.0, 1.4, -1.0)

	registry.call("register_object", "smoke_pilar_alpha", smoke_note, "note", "Nota Smoke Pilar", ["nota pilar"], {"dynamic": true})
	_assert(bool(registry.call("has_object", "smoke_pilar_alpha")), "SpatialSceneGraphRegistry.register_object failed")
	var ego_snapshot: Dictionary = registry.call("build_egocentric_snapshot", smoke_cam)
	_assert(int(ego_snapshot.get("count", 0)) >= 1 and not (ego_snapshot.get("objects", []) as Array).is_empty(), "build_egocentric_snapshot should list the registered object")
	_assert(ego_snapshot.has("focused_id") and ego_snapshot.has("hovered_id") and ego_snapshot.has("gaze_id"), "build_egocentric_snapshot missing focus/hover/gaze ids")

	registry.call("record_pointer_sample", 1, smoke_note, smoke_note.global_position, Vector3(0.0, 0.0, 1.0), Time.get_ticks_msec())
	_assert(int(registry.call("get_pointer_sample_count")) >= 1, "record_pointer_sample did not store the pointer sample")
	registry.call("set_hovered", "smoke_pilar_alpha")
	var deictic_res: Dictionary = registry.call("resolve_deictic_target", smoke_cam)
	_assert(bool(deictic_res.get("ok", false)), "resolve_deictic_target failed to resolve the pointed object")
	_assert(bool(deictic_res.get("ok", false)) and ["auto", "preview"].has(String(deictic_res.get("confidence_tier", ""))), "Pointed deictic target should reach auto/preview tier (got '%s')" % String(deictic_res.get("confidence_tier", "")))
	_assert(float(deictic_res.get("score", 0.0)) >= 0.45, "Pointed deictic target score should be >= 0.45 (got %.2f)" % float(deictic_res.get("score", 0.0)))
	var divergent_res: Dictionary = registry.call("resolve_deictic_target", smoke_cam, Vector3(0.0, 1.4, 0.0), Vector3(0.0, 0.0, 1.0))
	_assert(bool(divergent_res.get("divergent", false)), "Hand ray opposed to gaze must set divergent=true (>18 deg)")
	var compact_ctx: Dictionary = registry.call("build_compact_llm_context", smoke_cam, [{"kind": "wall", "position": Vector3(0.0, 1.0, -2.0)}])
	_assert(compact_ctx.has("objects") and compact_ctx.has("surfaces") and compact_ctx.has("text"), "build_compact_llm_context missing objects/surfaces/text")
	_assert(int(compact_ctx.get("surface_count", 0)) >= 1, "build_compact_llm_context should summarize semantic surfaces")

	_assert(bool(controller.call("looks_like_spatial_command", "abre la ventana de codigo")), "looks_like_spatial_command should accept object manipulation")
	_assert(not bool(controller.call("looks_like_spatial_command", "subi la sensibilidad de pinza")), "looks_like_spatial_command must reject settings commands")

	var scale_res: Dictionary = controller.call("manipulate", {"target": "smoke_pilar_alpha", "action": "scale", "scale": 1.4, "animate": false}, smoke_cam)
	_assert(bool(scale_res.get("ok", false)) and (scale_res.get("affected_ids", []) as Array).has("smoke_pilar_alpha"), "SpatialObjectController.manipulate(scale) failed")
	_assert(absf(smoke_note.scale.length() - 1.4) < 0.05, "manipulate(scale) should apply scale 1.4 (got %.3f)" % smoke_note.scale.length())
	_assert(smoke_note.has_meta("last_explicit_intent_ms"), "manipulate should stamp last_explicit_intent_ms meta")
	var undo_res: Dictionary = controller.call("undo")
	_assert(bool(undo_res.get("ok", false)) and smoke_note.scale.is_equal_approx(Vector3.ONE), "SpatialObjectController.undo failed to restore the previous transform")
	var redo_res: Dictionary = controller.call("redo")
	_assert(bool(redo_res.get("ok", false)) and absf(smoke_note.scale.length() - 1.4) < 0.05, "SpatialObjectController.redo failed to reapply the transform")

	var wall_res: Dictionary = controller.call("manipulate", {"target": "smoke_pilar_alpha", "action": "move", "place": "wall", "animate": false}, smoke_cam)
	_assert(bool(wall_res.get("ok", false)), "manipulate(move -> wall) failed")
	_assert(bool(smoke_note.get_meta("surface_locked", false)), "placing on a wall must set surface_locked meta")

	var drag_note: Node3D = SpatialNoteScript.new()
	drag_note.name = "SmokePilarDragNote"
	drag_note.process_mode = Node.PROCESS_MODE_DISABLED
	main_inst.add_child(drag_note)
	drag_note.set("_dragging", true)
	registry.call("register_object", "smoke_pilar_beta", drag_note, "note", "Nota Deferred", [])
	var deferred_res: Dictionary = controller.call("manipulate", {"target": "smoke_pilar_beta", "action": "close", "animate": false}, smoke_cam)
	_assert(bool(deferred_res.get("deferred_to_hand", false)) and int(controller.call("get_deferred_count")) == 1, "Voice actions on a dragging object must be deferred to the hand")
	drag_note.set("_dragging", false)
	var first_pass: Array = controller.call("process_deferred_queue", smoke_cam)
	_assert(first_pass.is_empty(), "process_deferred_queue must arm the release grace before applying")
	var deferred_entries: Array = controller.get("_deferred_queue")
	if not deferred_entries.is_empty():
		(deferred_entries[0] as Dictionary)["release_ms"] = Time.get_ticks_msec() - 1000
	var second_pass: Array = controller.call("process_deferred_queue", smoke_cam)
	_assert(second_pass.size() == 1 and bool((second_pass[0] as Dictionary).get("deferred_applied", false)), "process_deferred_queue failed to apply the deferred action")
	_assert(not bool(drag_note.visible) and int(controller.call("get_deferred_count")) == 0, "Deferred close should hide the note and drain the queue")

	var ui_answer: String = '```spatial-ui\n{"schema_version":1,"title":"Smoke UI","container":"window","root":{"type":"column","children":[{"type":"text","style":"body","value":"Hola"},]}}\n```'
	var kai_answer: String = '```kai-ui\n{"schema_version":1,"root":{"type":"text","value":"Kai"}}\n```'
	var spatial_fences: Array = UiParserScript.call("extract_fences", ui_answer)
	_assert(spatial_fences.size() == 1, "SpatialUiParser.extract_fences should extract a ```spatial-ui block")
	var kai_fences: Array = UiParserScript.call("extract_fences", kai_answer)
	_assert(kai_fences.size() == 1, "SpatialUiParser.extract_fences should extract a ```kai-ui block")
	var sanitized_ui: String = String(UiParserScript.call("sanitize_json", '{ "a": 1, // trailing comment\n }'))
	_assert(not sanitized_ui.contains("//") and sanitized_ui.contains("\"a\""), "SpatialUiParser.sanitize_json should strip comments")
	var parsed_ui: Dictionary = UiParserScript.call("parse_spec", ui_answer)
	_assert(bool(parsed_ui.get("ok", false)), "SpatialUiParser.parse_spec failed on a valid spatial-ui fence")
	var ui_spec: Dictionary = parsed_ui.get("spec", {})
	_assert(String(ui_spec.get("container", "")) == "window" and ui_spec.has("root"), "parse_spec should normalize container/root")
	var ui_2d: Control = UiRenderer2DScript.new()
	ui_2d.name = "SmokeUiRenderer2D"
	main_inst.add_child(ui_2d)
	_assert(bool(ui_2d.call("render_spec", ui_spec)), "SpatialUiRenderer2D.render_spec failed")
	_assert(not String(ui_2d.call("get_part_id")).is_empty(), "SpatialUiRenderer2D.get_part_id returned empty")
	var volume_answer: String = '{"schema_version":1,"title":"Smoke Volume","container":"volume","root":{"type":"group","id":"smoke_root","children":[{"type":"box","id":"smoke_box","size":[0.2,0.2,0.2]}]}}'
	var parsed_volume: Dictionary = UiParserScript.call("parse_spec", volume_answer)
	_assert(bool(parsed_volume.get("ok", false)) and String((parsed_volume.get("spec", {}) as Dictionary).get("container", "")) == "volume", "parse_spec should normalize a volume container")
	var ui_3d: Node3D = VolumeRendererScript.new()
	ui_3d.name = "SmokeVolumeRenderer3D"
	main_inst.add_child(ui_3d)
	_assert(bool(ui_3d.call("render_spec", parsed_volume.get("spec", {}))), "SpatialVolumeRenderer3D.render_spec failed")
	_assert(int(ui_3d.call("get_rendered_node_count")) >= 1, "SpatialVolumeRenderer3D should build at least one 3D node")

	_assert(String(QuickLookScript.call("classify_file", "foto.png")) == "image", "SpatialQuickLook.classify_file should detect images")
	_assert(String(QuickLookScript.call("classify_file", "modelo.glb")) == "3d_model", "SpatialQuickLook.classify_file should detect 3D models")
	var md_bbcode: String = String(QuickLookScript.call("markdown_to_bbcode", "# Titulo\n\n- item"))
	_assert(md_bbcode.contains("[b]") or md_bbcode.contains("[font_size"), "SpatialQuickLook.markdown_to_bbcode should emit BBCode")
	var csv_rows: Array = QuickLookScript.call("parse_csv_rows", "a,b\n1,2\n3,4")
	_assert(csv_rows.size() >= 2 and (csv_rows[0] as Array).size() == 2, "SpatialQuickLook.parse_csv_rows should parse a table")

	var volume_node: Node3D = VolumeScript.new()
	_assert(volume_node != null, "SpatialVolume3D failed to instantiate")
	_assert(volume_node.has_method("set_title") and volume_node.has_method("set_content_node") and volume_node.has_method("set_pinned") and volume_node.has_method("is_pinned") and volume_node.has_method("apply_interaction_rules") and volume_node.has_method("snap_to_tabletop_surface"), "SpatialVolume3D missing key public methods")
	volume_node.free()

	var mesh_loader: RefCounted = MeshLoaderScript.new()
	_assert(mesh_loader != null and mesh_loader.has_method("load_glb_from_file") and mesh_loader.has_method("parse_obj_from_text") and mesh_loader.has_method("parse_stl_from_buffer"), "RuntimeMeshLoader missing key public methods")
	var mesh_inst: Node3D = mesh_loader.call("make_visionos_mesh_node", BoxMesh.new())
	_assert(mesh_inst is MeshInstance3D, "RuntimeMeshLoader.make_visionos_mesh_node should return a MeshInstance3D")
	if mesh_inst != null:
		mesh_inst.free()

	var diorama: Node3D = DioramaScript.new()
	diorama.name = "SmokeMapDiorama"
	diorama.set("auto_load_on_ready", false)
	main_inst.add_child(diorama)
	diorama.call("build_offline_demo_diorama")
	var map_size: Vector2 = diorama.call("get_map_size")
	_assert(map_size.x > 0.05 and map_size.y > 0.05, "SpatialMapDiorama.get_map_size should report the relief size")
	var pin_node: Node3D = diorama.call("add_pin", Vector3(0.0, 0.02, 0.0), "Smoke")
	_assert(pin_node != null, "SpatialMapDiorama.add_pin failed")
	var map_tile: Vector2i = DioramaScript.call("lat_lon_to_tile", 21.0182, -99.4022, 14)
	_assert(map_tile.x != 0 and map_tile.y != 0, "SpatialMapDiorama.lat_lon_to_tile returned an invalid tile")

	var web_consts: Dictionary = WebPanelScript.get_script_constant_map()
	var comp_modes: Dictionary = web_consts.get("CompositionMode", {})
	_assert(int(comp_modes.get("ALPHA_OVERLAY", -1)) == 0 and int(comp_modes.get("HOLE_PUNCH", -1)) == 1, "SpatialWebPanel3D.CompositionMode must define ALPHA_OVERLAY=0 and HOLE_PUNCH=1")
	var web_panel: Node3D = WebPanelScript.new()
	web_panel.call("set_composition_mode", 0)
	_assert(int(web_panel.call("get_composition_mode")) == 0, "SpatialWebPanel3D.set_composition_mode(ALPHA_OVERLAY) failed")
	web_panel.call("apply_interaction_rules", {"web_composition_mode": "hole_punch"})
	_assert(int(web_panel.call("get_composition_mode")) == 1, "apply_interaction_rules(web_composition_mode=hole_punch) failed")
	web_panel.call("apply_interaction_rules", {"web_composition_mode": "alpha_overlay"})
	_assert(int(web_panel.call("get_composition_mode")) == 0, "apply_interaction_rules(web_composition_mode=alpha_overlay) failed")
	web_panel.free()

	# 13. Gesture robustness, hybrid direct/indirect arbitrage, touch limiting,
	#     interaction audio and visionOS ergonomics.
	var PoseEngine2Script: Variant = load("res://scripts/xr/hand_pose_engine.gd")
	var pose2: RefCounted = PoseEngine2Script.new()
	var pose_consts: Dictionary = PoseEngine2Script.get_script_constant_map()
	_assert(is_equal_approx(float(pose_consts.get("PINCH_RADIUS_MULT_PRESS", 0.0)), 2.2), "XRHandPoseEngine PINCH_RADIUS_MULT_PRESS must be 2.2")
	_assert(is_equal_approx(float(pose_consts.get("PINCH_RADIUS_MULT_RELEASE", 0.0)), 3.4), "XRHandPoseEngine PINCH_RADIUS_MULT_RELEASE must be 3.4")
	_assert(is_equal_approx(float(pose_consts.get("PINCH_RELEASE_DEBOUNCE_SEC", 0.0)), 0.075), "XRHandPoseEngine PINCH_RELEASE_DEBOUNCE_SEC must be 0.075 s")
	_assert(is_equal_approx(float(pose_consts.get("TRACKING_RECOVERY_GRACE_SEC", 0.0)), 0.015), "XRHandPoseEngine TRACKING_RECOVERY_GRACE_SEC must be 0.015 s")

	var joint_radii := PackedFloat32Array()
	joint_radii.resize(26)
	for r_i in range(26):
		joint_radii[r_i] = 0.008
	pose2.call("reset_hand", 1)
	var radius_res: Dictionary = pose2.call("update_hand", 1, right_pinch, head_pos, 0.02, joint_radii)
	_assert(bool(radius_res.get("is_pinch_index", false)) and float(radius_res.get("pinch_press_threshold_m", 0.0)) > 0.030, "XRHandPoseEngine must derive relative pinch thresholds from joint radii (press > 30 mm)")

	pose2.call("reset_hand", 1)
	var global_fist := _make_synthetic_hand(true, "fist_grip")
	var global_fist_res: Dictionary = pose2.call("update_hand", 1, global_fist, head_pos, 0.02)
	_assert(bool(global_fist_res.get("grip", false)) and bool(global_fist_res.get("is_fist_grip", false)), "Fist grip must drive grip=true via is_fist_grip")
	_assert(not bool(global_fist_res.get("is_pinch_middle", false)), "XRHandPoseEngine.is_pinch_middle must stay false")

	pose2.call("reset_hand", 1)
	var press_res: Dictionary = pose2.call("update_hand", 1, right_pinch, head_pos, 0.02)
	_assert(bool(press_res.get("trigger", false)), "Synthetic pinch should press the trigger")
	var hold_res: Dictionary = pose2.call("update_hand", 1, right_open, head_pos, 0.05)
	_assert(bool(hold_res.get("trigger", true)), "Pinch release must be debounced (~75 ms): a 50 ms dropout keeps the trigger held")
	var release_res: Dictionary = pose2.call("update_hand", 1, right_open, head_pos, 0.03)
	_assert(not bool(release_res.get("trigger", true)), "Pinch should release after the 75 ms debounce window")

	pose2.call("reset_hand", 0)
	pose2.call("reset_hand", 1)
	pose2.call("update_hand", 0, left_open, head_pos, 0.2)
	pose2.call("update_hand", 1, right_open, head_pos, 0.2)
	pose2.call("update_bimanual", 0.2)
	var bimanual_progress: float = float(pose2.call("get_bimanual_progress"))
	_assert(bimanual_progress > 0.0 and bimanual_progress <= 1.0, "get_bimanual_progress should report the bimanual hold progress (got %.2f)" % bimanual_progress)

	pose2.call("apply_settings", {"dominant_hand": "left", "one_handed_mode": true})
	_assert(int(pose2.call("get_dominant_hand_index")) == 0, "apply_settings(dominant_hand=left) should report hand index 0")
	_assert(bool(pose2.call("is_one_handed_mode")), "apply_settings(one_handed_mode=true) should be reported")
	_assert(String(pose2.call("update_bimanual", 0.5)).is_empty() and is_zero_approx(float(pose2.call("get_bimanual_progress"))), "Bimanual must be disabled in one-handed mode")

	pose2.call("reset_hand", 1)
	pose2.call("apply_settings", {"dominant_hand": "right", "one_handed_mode": false})
	var lost_press: Dictionary = pose2.call("update_hand", 1, right_pinch, head_pos, 0.02)
	_assert(bool(lost_press.get("trigger", false)), "Pinch should be held before the tracking dropout")
	var lost_short: Dictionary = pose2.call("on_tracking_lost", 1, 0.02)
	_assert(not bool(lost_short.get("tracking_valid", true)), "on_tracking_lost must report tracking_valid=false")
	_assert(bool((pose2.get("_trigger_down") as Array)[1]), "on_tracking_lost must freeze trigger/grip for the first 75 ms")
	pose2.call("on_tracking_lost", 1, 0.06)
	_assert(not bool((pose2.get("_trigger_down") as Array)[1]), "on_tracking_lost must release cleanly past the 75 ms window")
	_assert(is_equal_approx(float(pose2.get("_recovery_grace_timer")[1]), 0.015), "on_tracking_lost must arm the 15 ms recovery grace")

	pose2.call("reset_hand", 1)
	for preset_sens in [1.30, 1.40]:
		pose2.call("apply_settings", {"grip_sensitivity": preset_sens})
		var p_fist: Dictionary = pose2.call("update_hand", 1, global_fist, head_pos, 0.02)
		_assert(bool(p_fist.get("grip", false)), "Fist should engage grip under grip_sensitivity=%.2f" % preset_sens)
		var p_rel: Dictionary = pose2.call("update_hand", 1, right_open, head_pos, 0.09)
		_assert(not bool(p_rel.get("grip", true)), "Open hand must cleanly release grip under grip_sensitivity=%.2f (no latch)" % preset_sens)
	pose2.call("apply_settings", {"grip_sensitivity": 1.00})

	pose2.call("reset_hand", 1)
	pose2.call("update_hand", 1, global_fist, head_pos, 0.02)
	var fist_to_point: Dictionary = pose2.call("update_hand", 1, right_point, head_pos, 0.09)
	_assert(not bool(fist_to_point.get("grip", true)) and String(fist_to_point.get("pose_name", "")) == "point", "Transitioning fist -> point must release grip and enter 'point'")

	if xr_mgr != null:
		_assert(xr_mgr.has_method("is_grip_just_pressed") and xr_mgr.has_method("is_trigger_just_pressed") and xr_mgr.has_method("can_claim_grip_press") and xr_mgr.has_method("can_claim_pinch_press") and xr_mgr.has_method("is_index_extended"), "XRManager missing rising-edge/index API")
		var stale_probe := Node.new()
		_assert(bool(xr_mgr.call("claim_grip", 1, stale_probe)), "claim_grip should accept a valid Node owner")
		stale_probe.free()
		_assert(xr_mgr.call("get_grip_owner", 1) == null, "get_grip_owner must auto-clear freed stale owners")
		xr_mgr.call("update_hand_target_distance", 1, 0.40)
		_assert(String(xr_mgr.call("get_interaction_mode", 1)) == "direct", "<=0.55 m must arbitrate the hand as 'direct'")
		xr_mgr.call("update_hand_target_distance", 1, 0.70)
		_assert(String(xr_mgr.call("get_interaction_mode", 1)) == "direct", "0.70 m must stay 'direct' (0.55-0.80 m hysteresis band)")
		xr_mgr.call("update_hand_target_distance", 1, 0.85)
		_assert(String(xr_mgr.call("get_interaction_mode", 1)) == "indirect", ">=0.80 m must arbitrate the hand as 'indirect'")
		xr_mgr.call("set_hand_touch_limit", 1, true, Vector3(0.1, 1.2, -0.3), Vector3(0.0, 0.0, 1.0))
		var touch_limit: Dictionary = xr_mgr.call("get_hand_touch_limit", 1)
		_assert(bool(touch_limit.get("active", false)) and (touch_limit.get("contact_point", Vector3.ZERO) as Vector3).is_equal_approx(Vector3(0.1, 1.2, -0.3)), "set/get_hand_touch_limit round-trip failed")
		xr_mgr.call("set_hand_touch_limit", 1, false)
		_assert(xr_mgr.call("get_hovered_hit", 1) is Dictionary, "get_hovered_hit must return a Dictionary")
		_assert(xr_mgr.call("get_primary_hovered_hit") is Dictionary, "get_primary_hovered_hit must return a Dictionary")
		_assert((xr_mgr.call("get_aim_cone_thresholds") as Vector2).is_equal_approx(Vector2(7.0, 13.0)), "get_aim_cone_thresholds must be Vector2(7, 13)")
		_assert(xr_mgr.call("get_available_openxr_extensions") is PackedStringArray, "get_available_openxr_extensions must return a PackedStringArray")

	var audio_consts: Dictionary = SpatialAudioScr.get_script_constant_map()
	var non_spatial: Vector3 = audio_consts.get("NON_SPATIAL", Vector3.ZERO)
	_assert(not non_spatial.is_finite(), "SpatialAudio.NON_SPATIAL must be a non-finite sentinel")
	_assert(not bool(SpatialAudioScr.get("hover_audio_enabled")), "SpatialAudio.hover_audio_enabled must default to false")
	SpatialAudioScr.call("play_poke_contact", self, Vector3.ZERO)
	SpatialAudioScr.call("play_mode_switch", self, Vector3.ZERO)
	SpatialAudioScr.call("play_invalid", self, Vector3.ZERO)
	SpatialAudioScr.call("play_snap_lock", self, Vector3.ZERO)
	SpatialAudioScr.call("play_hover_tick", self, Vector3.ZERO)

	var ThemeScript: Variant = load("res://scripts/ui/visionos_theme.gd")
	var theme_consts: Dictionary = ThemeScript.get_script_constant_map()
	_assert(int(theme_consts.get("GAZE_TARGET_MIN_PX", 0)) == 66, "VisionOSTheme.GAZE_TARGET_MIN_PX must be 66 px")
	_assert(int(theme_consts.get("TARGET_SPACING_MIN_PX", 0)) == 22, "VisionOSTheme.TARGET_SPACING_MIN_PX must be 22 px")
	_assert(int(ThemeScript.call("recommended_font_px_for_distance", 2.5)) == 26, "recommended_font_px_for_distance(2.5) must be 26 px")
	var FaceUserScript: Variant = load("res://scripts/xr/spatial_face_user.gd")
	var face_probe := Node3D.new()
	face_probe.name = "SmokeFaceUserProbe"
	main_inst.add_child(face_probe)
	FaceUserScript.call("mark_explicit_intent", face_probe)
	_assert(bool(FaceUserScript.call("is_suspended", face_probe)), "mark_explicit_intent must suspend auto-facing (is_suspended == true)")

	# 14. Fast room mapping, semantic surfaces, snap hysteresis, live MR rules and
	#     surface-anchor persistence.
	var mesh_mgr: Node3D = spatial_env.call("get_pico_mesh_manager")
	_assert(mesh_mgr != null, "SpatialEnvironment.get_pico_mesh_manager() must not be null")
	if mesh_mgr != null:
		_assert(mesh_mgr.has_method("start_quick_scan") and mesh_mgr.has_method("set_query_interval_ms") and mesh_mgr.has_method("get_scan_state") and mesh_mgr.has_method("get_stats") and mesh_mgr.has_method("freeze_scanning"), "PicoSpatialMeshManager missing quick-scan API")
		_assert(not bool(mesh_mgr.get("auto_start")), "PicoSpatialMeshManager.auto_start must default to false")
		_assert(int(mesh_mgr.get("mesh_lod")) == 0, "PicoSpatialMeshManager.mesh_lod must default to 0")
		mesh_mgr.call("start_quick_scan", 1.0)
		_assert(["scanning", "degraded", "partial", "frozen", "idle"].has(String(mesh_mgr.call("get_scan_state"))), "start_quick_scan should report a known scan state")
		mesh_mgr.call("set_query_interval_ms", 400)
		var mesh_stats: Dictionary = mesh_mgr.call("get_stats")
		for stat_key in ["last_mesh_ms", "last_collision_ms", "peak_frame_ms", "queued_blocks", "scan_state", "coverage_ratio"]:
			_assert(mesh_stats.has(stat_key), "PicoSpatialMeshManager.get_stats missing '%s'" % stat_key)
		mesh_mgr.call("freeze_scanning")
		_assert(["frozen", "partial", "degraded"].has(String(mesh_mgr.call("get_scan_state"))), "freeze_scanning should report frozen/partial/degraded")

	var semantic_surfaces: Array = spatial_env.call("get_semantic_surfaces")
	_assert(semantic_surfaces is Array, "SpatialEnvironment.get_semantic_surfaces must return an Array")
	var nearest_surface: Dictionary = spatial_env.call("find_nearest_surface", Vector3(0.0, 1.0, -1.0))
	_assert(nearest_surface.has("ok") and nearest_surface.has("distance"), "SpatialEnvironment.find_nearest_surface must return an ok/distance record")
	var scan_diag: Dictionary = spatial_env.call("get_scan_diagnostics")
	_assert(scan_diag.has("planes") and scan_diag.has("semantic_surfaces") and scan_diag.has("mesh_stats"), "SpatialEnvironment.get_scan_diagnostics missing keys")
	var decal: MeshInstance3D = spatial_env.call("create_contact_shadow_decal", 0.2, 0.3)
	_assert(decal != null and decal.mesh is QuadMesh, "SpatialEnvironment.create_contact_shadow_decal should build a QuadMesh decal")
	if decal != null:
		decal.free()
	var ext_probe: Dictionary = spatial_env.call("probe_anchor_extensions")
	_assert(ext_probe.has("xr_bd_spatial_anchor") and ext_probe.has("pico_runtime") and ext_probe.has("extensions"), "SpatialEnvironment.probe_anchor_extensions missing keys")

	var anchors_payload: Dictionary = {"smoke_panel": {"type": "panel", "record": {"placement_state": "surface_locked", "surface_locked": true, "kind": "wall"}}}
	_assert(bool(spatial_env.call("save_surface_anchors", anchors_payload)), "save_surface_anchors should write user://spatial_anchors.json atomically")
	var loaded_anchors: Dictionary = spatial_env.call("load_surface_anchors")
	_assert(loaded_anchors.has("smoke_panel"), "load_surface_anchors should round-trip the saved anchor")

	_assert(hub_panel.has_method("get_placement_state") and hub_panel.has_method("unlock_surface") and hub_panel.has_method("get_surface_anchor_record") and hub_panel.has_method("apply_surface_anchor_record"), "SpatialPanel3D missing surface placement API")
	var panel_state: String = String(hub_panel.call("get_placement_state"))
	_assert(["floating_auto_face", "dragging", "surface_locked", "anchored_fallback"].has(panel_state), "SpatialPanel3D.get_placement_state returned '%s'" % panel_state)
	var panel_record: Dictionary = hub_panel.call("get_surface_anchor_record")
	_assert(panel_record.has("placement_state") and panel_record.has("surface_normal") and panel_record.has("capture_m") and panel_record.has("detach_m"), "SpatialPanel3D.get_surface_anchor_record missing keys")
	var locked_record: Dictionary = panel_record.duplicate(true)
	locked_record["placement_state"] = "surface_locked"
	locked_record["surface_locked"] = true
	locked_record["kind"] = "wall"
	hub_panel.call("apply_surface_anchor_record", locked_record)
	_assert(String(hub_panel.call("get_placement_state")) == "surface_locked", "apply_surface_anchor_record should restore the surface lock")
	hub_panel.call("unlock_surface")
	_assert(String(hub_panel.call("get_placement_state")) != "surface_locked", "SpatialPanel3D.unlock_surface should release the surface lock")

	_assert(note.has_method("is_surface_locked") and note.has_method("unlock_surface") and note.has_method("get_anchor_data") and note.has_method("apply_anchor_data"), "SpatialNote missing surface/anchor API")
	_assert(not bool(note.call("is_surface_locked")), "Fresh SpatialNote should not be surface locked")
	note.call("unlock_surface")
	var note_anchor: Dictionary = note.call("get_anchor_data")
	_assert(note_anchor.has("position") and note_anchor.has("text"), "SpatialNote.get_anchor_data missing position/text")
	note.call("apply_anchor_data", note_anchor)

	var live_snapshot: Dictionary = coord.call("get_spatial_scene_snapshot", true)
	for snapshot_key in ["compact_context", "semantic_surfaces_count", "interaction_modes", "room_scan"]:
		_assert(live_snapshot.has(snapshot_key), "get_spatial_scene_snapshot missing '%s'" % snapshot_key)
	_assert((live_snapshot.get("compact_context", {}) as Dictionary).has("text"), "get_spatial_scene_snapshot.compact_context missing text")
	_assert((live_snapshot.get("interaction_modes", {}) as Dictionary).has("dominant_hand"), "get_spatial_scene_snapshot.interaction_modes missing dominant_hand")

	sm.call("reset_defaults", false)
	_assert(String(sm.call("get_rule", "dominant_hand", "")) == "right", "default dominant_hand must be 'right'")
	_assert(not bool(sm.call("get_rule", "one_handed_mode", true)), "default one_handed_mode must be false")
	_assert(String(sm.call("get_rule", "targeting_priority", "")) == "pointer", "default targeting_priority must be 'pointer'")
	_assert(int(sm.call("get_rule", "mesh_scan_query_ms", 0)) == 300, "default mesh_scan_query_ms must be 300")
	_assert(absf(float(sm.call("get_rule", "mesh_auto_freeze_sec", 0.0)) - 12.0) < 0.01, "default mesh_auto_freeze_sec must be 12.0")
	_assert(int(sm.call("get_rule", "pinch_release_debounce_ms", 0)) == 75, "default pinch_release_debounce_ms must be 75")
	_assert(absf(float(sm.call("get_rule", "snap_capture_cm", 0.0)) - 10.0) < 0.01, "default snap_capture_cm must be 10.0")
	_assert(absf(float(sm.call("get_rule", "snap_detach_cm", 0.0)) - 22.0) < 0.01, "default snap_detach_cm must be 22.0")
	_assert(String(sm.call("get_rule", "web_composition_mode", "")) == "hole_punch", "default web_composition_mode must be 'hole_punch'")

	var r_dom: Dictionary = sm.call("parse_and_apply_voice_command", "mano dominante izquierda", false)
	_assert(bool(r_dom.get("handled", false)) and String(sm.call("get_rule", "dominant_hand", "")) == "left", "'mano dominante izquierda' should set dominant_hand=left")
	var r_one: Dictionary = sm.call("parse_and_apply_voice_command", "modo una mano", false)
	_assert(bool(r_one.get("handled", false)) and bool(sm.call("get_rule", "one_handed_mode", false)), "'modo una mano' should enable one_handed_mode")
	var r_gaze: Dictionary = sm.call("parse_and_apply_voice_command", "prioridad mirada", false)
	_assert(bool(r_gaze.get("handled", false)) and String(sm.call("get_rule", "targeting_priority", "")) == "gaze", "'prioridad mirada' should set targeting_priority=gaze")
	var r_alpha: Dictionary = sm.call("parse_and_apply_voice_command", "composicion overlay", false)
	_assert(bool(r_alpha.get("handled", false)) and String(sm.call("get_rule", "web_composition_mode", "")) == "alpha_overlay", "'composicion overlay' should set web_composition_mode=alpha_overlay")
	var r_query: Dictionary = sm.call("parse_and_apply_voice_command", "intervalo query mesh 400", false)
	_assert(bool(r_query.get("handled", false)) and int(sm.call("get_rule", "mesh_scan_query_ms", 0)) == 400, "mesh query voice rule should set 400 ms")
	var r_freeze: Dictionary = sm.call("parse_and_apply_voice_command", "auto freeze 15", false)
	_assert(bool(r_freeze.get("handled", false)) and absf(float(sm.call("get_rule", "mesh_auto_freeze_sec", 0.0)) - 15.0) < 0.1, "auto-freeze voice rule should set 15 s")
	var r_debounce: Dictionary = sm.call("parse_and_apply_voice_command", "debounce pinza 90", false)
	_assert(bool(r_debounce.get("handled", false)) and int(sm.call("get_rule", "pinch_release_debounce_ms", 0)) == 90, "pinch debounce voice rule should set 90 ms")
	var r_capture: Dictionary = sm.call("parse_and_apply_voice_command", "snap captura 12", false)
	_assert(bool(r_capture.get("handled", false)) and absf(float(sm.call("get_rule", "snap_capture_cm", 0.0)) - 12.0) < 0.1, "snap capture voice rule should set 12 cm")
	var r_detach: Dictionary = sm.call("parse_and_apply_voice_command", "snap despegue 26", false)
	_assert(bool(r_detach.get("handled", false)) and absf(float(sm.call("get_rule", "snap_detach_cm", 0.0)) - 26.0) < 0.1, "snap detach voice rule should set 26 cm")
	var before_grip_sens: float = float(sm.call("get_float", "grip_sensitivity"))
	var r_sticky: Dictionary = sm.call("parse_and_apply_voice_command", "se me quedan pegadas cosas", false)
	_assert(bool(r_sticky.get("handled", false)) and float(sm.call("get_float", "grip_sensitivity")) < before_grip_sens, "Sticky-grab voice phrase must lower grip_sensitivity")

	_assert(coord.has_method("start_quick_room_scan") and coord.has_method("freeze_room_scan") and coord.has_method("save_locked_surface_anchors") and coord.has_method("restore_locked_surface_anchors"), "Workspace missing room-scan/anchor API")
	var scan_res: Dictionary = coord.call("start_quick_room_scan", 1.0)
	_assert(scan_res.has("scan_state"), "start_quick_room_scan must report scan_state")
	var freeze_res: Dictionary = coord.call("freeze_room_scan")
	_assert(freeze_res.has("scan_state") and freeze_res.has("coverage_ratio"), "freeze_room_scan must report scan_state/coverage_ratio")

	hub_panel.call("apply_surface_anchor_record", locked_record)
	_assert(bool(coord.call("save_locked_surface_anchors")), "save_locked_surface_anchors should persist the locked panel")
	hub_panel.call("unlock_surface")
	var restored_anchors: int = int(coord.call("restore_locked_surface_anchors"))
	_assert(restored_anchors >= 1 and String(hub_panel.call("get_placement_state")) == "surface_locked", "restore_locked_surface_anchors should re-apply the locked panel (restored=%d)" % restored_anchors)
	hub_panel.call("unlock_surface")

	var live_payload: Dictionary = test_live.call("build_session_update_payload")
	var live_tools: Array = (live_payload.get("session", {}) as Dictionary).get("tools", [])
	var workspace_tool_found: bool = false
	for tool_def in live_tools:
		if not (tool_def is Dictionary):
			continue
		var tool_dict: Dictionary = tool_def as Dictionary
		if String(tool_dict.get("name", "")) != "control_workspace":
			continue
		workspace_tool_found = true
		var tool_props: Dictionary = (tool_dict.get("parameters", {}) as Dictionary).get("properties", {})
		var action_spec: Dictionary = tool_props.get("action", {})
		var action_enum: Array = action_spec.get("enum", [])
		_assert(action_enum.has("scan_room_quick") and action_enum.has("freeze_room_scan"), "GptLiveClient control_workspace enum must include scan_room_quick & freeze_room_scan")
	_assert(workspace_tool_found, "GptLiveClient must expose a control_workspace tool")

	# 15. 2026 Cross-Platform Environment AI & Hand/Manipulation Upgrades
	var section15_temp_nodes: Array[Node] = []
	var AimStabilizerScript: Variant = load("res://scripts/xr/hand_aim_stabilizer.gd")
	var MicrogestureScript: Variant = load("res://scripts/xr/hand_microgesture_engine.gd")
	var ManipulationMathScript: Variant = load("res://scripts/ui/spatial_manipulation_math.gd")
	var TrackerScript: Variant = load("res://scripts/spatial_ai/semantic_object_tracker_3d.gd")
	var TensorDecodersScript: Variant = load("res://scripts/spatial_ai/ondevice_tensor_decoders.gd")
	var CloudClientScript: Variant = load("res://scripts/spatial_ai/cloud_spatial_api_client.gd")
	var LayoutBuilderScript: Variant = load("res://scripts/spatial_ai/room_layout_builder.gd")
	var DemoSimulatorScript: Variant = load("res://scripts/spatial_ai/spatial_demo_simulator.gd")
	_assert(AimStabilizerScript != null and MicrogestureScript != null and ManipulationMathScript != null, "Failed to load Wave 3 hand/manipulation scripts")
	_assert(TrackerScript != null and TensorDecodersScript != null and CloudClientScript != null and LayoutBuilderScript != null and DemoSimulatorScript != null, "Failed to load Wave 3 environment AI scripts")

	# 15.1 XRHandAimStabilizer: pinch-onset latch, cone hysteresis & T2I ray cap
	var aim_stab: RefCounted = AimStabilizerScript.new()
	_assert(aim_stab != null, "XRHandAimStabilizer failed to instantiate")
	if aim_stab != null:
		_assert(bool(aim_stab.call("is_pinch_latch_enabled")), "XRHandAimStabilizer pinch latch must default enabled")
		aim_stab.call("set_enabled", true)
		aim_stab.call("reset_hand", 1)
		var aim_a: Vector3 = Vector3(0.0, 0.0, -1.0)
		var aim_b: Vector3 = Vector3(sin(deg_to_rad(35.0)), 0.0, -cos(deg_to_rad(35.0)))
		var pre_res: Dictionary = aim_stab.call("stabilize_aim", 1, Vector3(0.0, 1.4, 0.0), aim_a, false, 0.20, 0.05)
		var pre_dir: Vector3 = pre_res.get("direction", Vector3.ZERO) as Vector3
		_assert(not bool(pre_res.get("latched", true)), "stabilize_aim must not latch while not pinching")
		var latch_res: Dictionary = aim_stab.call("stabilize_aim", 1, Vector3(0.0, 1.4, 0.0), aim_b, true, 0.015, 0.05)
		var latch_dir: Vector3 = latch_res.get("direction", Vector3.ZERO) as Vector3
		var latch_angle: float = rad_to_deg(pre_dir.angle_to(latch_dir))
		_assert(bool(latch_res.get("latched", false)), "stabilize_aim must report latched=true during pinch onset")
		_assert(latch_angle < 1.5, "Pinch-onset latch must hold aim direction despite raw direction jump (drift %.2f deg)" % latch_angle)
		var hold_worst: float = 0.0
		for hi in range(4):
			var hold_raw: Vector3 = Vector3(sin(deg_to_rad(35.0 + float(hi) * 12.0)), 0.0, -cos(deg_to_rad(35.0 + float(hi) * 12.0)))
			var hold_res_15: Dictionary = aim_stab.call("stabilize_aim", 1, Vector3(0.03, 1.44, -0.02), hold_raw, true, 0.012, 0.05)
			var hold_dir: Vector3 = hold_res_15.get("direction", Vector3.ZERO) as Vector3
			var hold_angle: float = rad_to_deg(pre_dir.angle_to(hold_dir))
			if hold_angle > hold_worst:
				hold_worst = hold_angle
			_assert(bool(hold_res_15.get("latched", false)), "stabilize_aim must stay latched while pinching")
		_assert(hold_worst < 1.5, "Latched aim must stay frozen across pinch (max drift %.2f deg)" % hold_worst)
		var release_res_15: Dictionary = {}
		for _ri in range(5):
			release_res_15 = aim_stab.call("stabilize_aim", 1, Vector3(0.0, 1.4, 0.0), aim_b, false, 0.045, 0.05)
			_assert(not bool(release_res_15.get("latched", true)), "stabilize_aim must clear latched after pinch release")
		var released_dir: Vector3 = release_res_15.get("direction", Vector3.ZERO) as Vector3
		var released_err: float = rad_to_deg(released_dir.angle_to(aim_b))
		_assert(released_err < 15.0, "Released aim must blend back toward live direction (err %.2f deg)" % released_err)

		aim_stab.call("reset_hand", 0)
		var origin_t: Vector3 = Vector3(0.0, 1.4, 0.0)
		var aim_fwd: Vector3 = Vector3(0.0, 0.0, -1.0)
		var cand_pos: Vector3 = origin_t + Vector3(0.0, 0.0, -2.0)
		var cands: Array = [{"id": "alpha", "position": cand_pos, "radius": 0.25, "priority": 1.0}]
		var sel_enter: Dictionary = aim_stab.call("score_and_select_target", 0, origin_t, aim_fwd, cands, 0.02)
		_assert(String(sel_enter.get("selected_id", "")) == "alpha", "score_and_select_target must enter target inside 10 deg cone")
		var aim_15: Vector3 = Vector3(sin(deg_to_rad(15.0)), 0.0, -cos(deg_to_rad(15.0)))
		var sel_hold: Dictionary = aim_stab.call("score_and_select_target", 0, origin_t, aim_15, cands, 0.02)
		_assert(String(sel_hold.get("selected_id", "")) == "alpha", "score_and_select_target must hold previous target in 10-20 deg hysteresis band")
		_assert(bool(sel_hold.get("locked_by_hysteresis", false)), "score_and_select_target must report locked_by_hysteresis in 10-20 deg band")
		var aim_25: Vector3 = Vector3(sin(deg_to_rad(25.0)), 0.0, -cos(deg_to_rad(25.0)))
		var sel_exit: Dictionary = aim_stab.call("score_and_select_target", 0, origin_t, aim_25, cands, 0.02)
		_assert(sel_exit.get("selected_id", "placeholder") == null, "score_and_select_target must drop target beyond 20 deg exit cone")

		aim_stab.call("reset_hand", 1)
		var head_pos_r: Vector3 = Vector3(0.0, 1.6, 0.0)
		var head_fwd_r: Vector3 = Vector3(0.0, 0.0, -1.0)
		var hand_side: Vector3 = Vector3(1.0, 0.0, 0.0)
		var ray_res: Dictionary = aim_stab.call("compute_head_hand_ray", 1, head_pos_r, head_fwd_r, head_pos_r + Vector3(0.3, -0.2, -0.4), hand_side, 0.016)
		var ray_dir: Vector3 = ray_res.get("direction", Vector3.ZERO) as Vector3
		var ray_origin: Vector3 = ray_res.get("origin", Vector3.ZERO) as Vector3
		var ray_offset: float = float(ray_res.get("head_offset_deg", 999.0))
		var ray_dir_dev: float = rad_to_deg(head_fwd_r.angle_to(ray_dir))
		_assert(ray_origin.is_equal_approx(head_pos_r), "compute_head_hand_ray origin must stay at head position")
		_assert(ray_offset <= 30.001 and ray_dir_dev <= 30.001, "compute_head_hand_ray must clamp angular deviation <= 30 deg (reported %.2f, actual %.2f)" % [ray_offset, ray_dir_dev])
		_assert(ray_offset > 15.0, "compute_head_hand_ray should boost large hand deviations near the 30 deg cap (got %.2f)" % ray_offset)

	# 15.2 XRHandMicrogestureEngine & XRHandPoseEngine
	var micro_engine: RefCounted = MicrogestureScript.new()
	var open_hand: Array[Vector3] = _make_synthetic_hand(true, "open")
	var features: PackedFloat32Array = MicrogestureScript.call("extract_features", open_hand, 0.088)
	_assert(features.size() == 8, "XRHandMicrogestureEngine.extract_features must return 8 features (got %d)" % features.size())
	var features_finite: bool = true
	for fi in range(features.size()):
		if not is_finite(features[fi]):
			features_finite = false
	_assert(features_finite, "XRHandMicrogestureEngine.extract_features must return finite normalized floats")
	_assert(not bool(micro_engine.call("has_ml_weights")), "XRHandMicrogestureEngine.has_ml_weights must default false")
	var ml_weights: Dictionary = {
		"mean": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"std": [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0],
		"weights": [[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]],
		"bias": [0.0],
		"activation": "linear",
		"labels": ["", "thumb_tap"],
	}
	_assert(bool(micro_engine.call("load_classifier_weights", ml_weights)), "XRHandMicrogestureEngine.load_classifier_weights should accept a valid linear classifier")
	_assert(bool(micro_engine.call("has_ml_weights")), "XRHandMicrogestureEngine.has_ml_weights should be true after load_classifier_weights")
	var pred: Dictionary = micro_engine.call("classify_features", features)
	_assert(String(pred.get("label", "")) == "thumb_tap", "classify_features should return the configured label")
	_assert(pred.has("confidence") and pred.has("scores"), "classify_features missing confidence/scores keys")
	_assert(float(pred.get("confidence", -1.0)) >= 0.0 and float(pred.get("confidence", -1.0)) <= 1.0, "classify_features confidence out of range")
	micro_engine.call("reset_hand", 1)
	var mg_update: Dictionary = micro_engine.call("update_hand", 1, open_hand, 0.02, true, 0.088)
	for mk in ["event", "scroll_rate", "contact_active", "features"]:
		_assert(mg_update.has(mk), "XRHandMicrogestureEngine.update_hand missing key '%s'" % mk)
	_assert(String(mg_update.get("event", "invalid")) == "", "Open hand microgesture update should not emit an event")
	var mg_features_v: Variant = mg_update.get("features", null)
	_assert(mg_features_v is PackedFloat32Array and (mg_features_v as PackedFloat32Array).size() == 8, "update_hand.features must be a PackedFloat32Array of 8 values")

	var pose3: RefCounted = PoseEngineScript.new()
	var snap_open: Dictionary = PoseEngineScript.call("evaluate_pose_snapshot", open_hand, head_pos, true)
	_assert(snap_open.has("pinch_gap_m") and snap_open.has("pre_pinch_factor"), "XRHandPoseEngine snapshot must include pinch_gap_m and pre_pinch_factor")
	_assert(float(snap_open.get("pinch_gap_m", -1.0)) >= 0.0, "XRHandPoseEngine pinch_gap_m must be non-negative")
	var pre_pinch_snap: float = float(snap_open.get("pre_pinch_factor", -1.0))
	_assert(pre_pinch_snap >= 0.0 and pre_pinch_snap <= 1.0, "XRHandPoseEngine pre_pinch_factor must be in 0..1")
	pose3.call("reset_hand", 1)
	var loss_short: Dictionary = pose3.call("on_tracking_lost", 1, 0.07)
	_assert(not bool(loss_short.get("tracking_cancelled", true)), "tracking_cancelled must stay false before 0.12 s of tracking loss")
	var loss_cancelled: Dictionary = pose3.call("on_tracking_lost", 1, 0.06)
	_assert(bool(loss_cancelled.get("tracking_cancelled", false)), "on_tracking_lost >= 0.12 s must set tracking_cancelled=true")

	# 15.3 SpatialManipulationMath, SpatialPanel3D & SpatialVolume3D
	var orbit_res: Dictionary = ManipulationMathScript.call("compute_spherical_orbit_pose", Vector3(0.0, 1.6, 0.0), Vector3(0.0, 1.6, -0.2), 0.2)
	_assert(is_equal_approx(float(orbit_res.get("radius", 0.0)), 0.85), "compute_spherical_orbit_pose must enforce radius >= 0.85 (got %.3f)" % float(orbit_res.get("radius", 0.0)))
	var orbit_pos: Vector3 = orbit_res.get("position", Vector3.ZERO) as Vector3
	_assert(orbit_pos.distance_to(Vector3(0.0, 1.6, 0.0)) >= 0.849, "compute_spherical_orbit_pose position must sit outside the 0.85 m gap")
	_assert(orbit_res.has("yaw"), "compute_spherical_orbit_pose missing yaw")
	var scale_far: float = float(ManipulationMathScript.call("compute_dynamic_angular_scale", 2.5))
	var scale_ref: float = float(ManipulationMathScript.call("compute_dynamic_angular_scale", 1.25))
	_assert(scale_far > scale_ref, "compute_dynamic_angular_scale(2.5) must exceed compute_dynamic_angular_scale(1.25)")
	var reel_small: float = float(ManipulationMathScript.call("compute_nonlinear_reel_depth", 1.5, 0.02))
	_assert(absf((reel_small - 1.5) - 0.02) < 0.0005, "compute_nonlinear_reel_depth must stay linear below 0.04 m")
	var reel_large: float = float(ManipulationMathScript.call("compute_nonlinear_reel_depth", 1.5, 0.08))
	_assert((reel_large - 1.5) > 0.0805, "compute_nonlinear_reel_depth must accelerate beyond 0.04 m")
	var pull_res: Dictionary = ManipulationMathScript.call("compute_force_pull_target", Vector3(0.0, 1.6, 0.0), Vector3(0.1, 1.2, -0.4), Vector3(0.0, 0.0, -1.0), 0.18)
	_assert(pull_res.has("position") and pull_res.has("yaw"), "compute_force_pull_target missing position/yaw")
	var pull_pos: Vector3 = pull_res.get("position", Vector3.ZERO) as Vector3
	var pull_reach: float = pull_pos.distance_to(Vector3(0.1, 1.2, -0.4))
	_assert(pull_reach >= 0.36 and pull_reach <= 0.70, "compute_force_pull_target reach out of ergonomic range (%.3f)" % pull_reach)
	var bim_res: Dictionary = ManipulationMathScript.call("compute_anchor_bimanual", Vector3(0.0, 0.0, 0.0), Vector3(0.5, 0.0, 0.0), Vector3(1.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0), Vector3(0.2, 1.2, -1.0), 0.3, Vector3.ONE)
	_assert(bim_res.has("position") and bim_res.has("yaw") and bim_res.has("scale"), "compute_anchor_bimanual missing transform keys")
	var bim_scale: Vector3 = bim_res.get("scale", Vector3.ZERO) as Vector3
	_assert(absf(float(bim_res.get("span_ratio", 0.0)) - 2.0) < 0.001 and absf(bim_scale.x - 2.0) < 0.001, "compute_anchor_bimanual span scaling mismatch")
	var bim_pos: Vector3 = bim_res.get("position", Vector3.ZERO) as Vector3
	_assert(bim_pos.is_equal_approx(Vector3(1.45, 1.2, -1.0)), "compute_anchor_bimanual midpoint translation mismatch (got %s)" % str(bim_pos))
	var arc_yaw: Vector2 = ManipulationMathScript.call("compute_arcball_yaw_pitch", Vector3.ZERO, 1.0, Vector3(0.0, 0.0, 1.0), Vector3(0.5, 0.0, 0.8660254), 15.0)
	_assert(float(arc_yaw.x) > 0.3 and absf(float(arc_yaw.y)) < 0.05, "compute_arcball_yaw_pitch must report yaw arc motion")
	var arc_pitch: Vector2 = ManipulationMathScript.call("compute_arcball_yaw_pitch", Vector3.ZERO, 1.0, Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.5, 0.8660254), 15.0)
	_assert(float(arc_pitch.y) > 0.3 and absf(float(arc_pitch.x)) < 0.05, "compute_arcball_yaw_pitch must report pitch arc motion")
	var spring_step: Dictionary = ManipulationMathScript.call("step_pd_spring_velocity", Vector3.ZERO, Vector3.ZERO, Vector3(0.2, 0.0, 0.0), 0.016)
	var spring_vel: Vector3 = spring_step.get("velocity", Vector3.ZERO) as Vector3
	_assert(spring_vel.x > 0.0 and not bool(spring_step.get("detached", true)), "step_pd_spring_velocity normal step should accelerate without detaching")
	var tether_step: Dictionary = ManipulationMathScript.call("step_pd_spring_velocity", Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.0, 0.0), 0.016, 22.0, 45.0, 0.65)
	_assert(bool(tether_step.get("detached", false)), "step_pd_spring_velocity must report detached=true past tether_max_m")

	var orig_orbit_shell: bool = bool(hub_panel.get("orbit_shell_drag"))
	hub_panel.call("apply_interaction_rules", {"orbit_shell_windows": false})
	_assert(not bool(hub_panel.get("orbit_shell_drag")), "SpatialPanel3D.apply_interaction_rules({'orbit_shell_windows': false}) must disable orbit_shell_drag")
	hub_panel.call("apply_interaction_rules", {"orbit_shell_windows": true})
	_assert(bool(hub_panel.get("orbit_shell_drag")), "SpatialPanel3D.apply_interaction_rules({'orbit_shell_windows': true}) must enable orbit_shell_drag")
	hub_panel.set("orbit_shell_drag", orig_orbit_shell)
	var vol_probe: Node3D = VolumeScript.new()
	_assert(vol_probe.has_method("force_pull_to_hand"), "SpatialVolume3D missing force_pull_to_hand")
	vol_probe.call("apply_interaction_rules", {"bimanual_scale_enabled": false})
	vol_probe.free()

	# 15.4 SemanticObjectTracker3D, OnDeviceTensorDecoders, CloudSpatialApiClient,
	#      RoomLayoutBuilder & SpatialDemoSimulator
	var deq_signed: PackedFloat32Array = TensorDecodersScript.call("dequantize_tensor_to_floats", PackedByteArray([0, 1, 255]), 0.5, 0, true)
	_assert(deq_signed.size() == 3 and absf(deq_signed[0]) < 0.00001 and absf(deq_signed[1] - 0.5) < 0.00001 and absf(deq_signed[2] + 0.5) < 0.00001, "dequantize_tensor_to_floats signed int8 math mismatch")
	var deq_unsigned: PackedFloat32Array = TensorDecodersScript.call("dequantize_tensor_to_floats", PackedByteArray([255]), 0.25, 10, false)
	_assert(deq_unsigned.size() == 1 and absf(deq_unsigned[0] - 61.25) < 0.0001, "dequantize_tensor_to_floats unsigned uint8 math mismatch")
	var mask: PackedFloat32Array = PackedFloat32Array()
	mask.resize(16)
	for mi in range(16):
		mask[mi] = 0.0
	mask[1 * 4 + 1] = 0.9
	mask[1 * 4 + 2] = 0.9
	mask[2 * 4 + 1] = 0.9
	mask[2 * 4 + 2] = 0.9
	var mask_res: Dictionary = TensorDecodersScript.call("decode_mask_centroid_and_bbox", mask, 4, 4, 0.5)
	_assert(bool(mask_res.get("valid", false)), "decode_mask_centroid_and_bbox must detect foreground pixels")
	var mask_bbox: Array = mask_res.get("bbox_norm", [])
	_assert(mask_bbox.size() == 4 and absf(float(mask_bbox[0]) - 0.25) < 0.001 and absf(float(mask_bbox[1]) - 0.25) < 0.001 and absf(float(mask_bbox[2]) - 0.75) < 0.001 and absf(float(mask_bbox[3]) - 0.75) < 0.001, "decode_mask_centroid_and_bbox bbox mismatch (got %s)" % str(mask_bbox))
	var mask_centroid: Vector2 = mask_res.get("centroid_norm", Vector2.ZERO) as Vector2
	_assert(mask_centroid.is_equal_approx(Vector2(0.5, 0.5)), "decode_mask_centroid_and_bbox centroid mismatch")
	_assert(absf(float(mask_res.get("area_ratio", 0.0)) - 0.25) < 0.001, "decode_mask_centroid_and_bbox area_ratio mismatch")

	var tracker: RefCounted = TrackerScript.new()
	var intr_15: Dictionary = {"width": 640, "height": 480, "fx": 640.0, "fy": 640.0, "cx": 320.0, "cy": 240.0}
	var cam_xform_15: Transform3D = Transform3D.IDENTITY
	var depth_sampler_15: Callable = func(_origin: Vector3, _ray_dir: Vector3) -> float:
		return 1.5
	var dets2d_15: Array = [{"label": "bottle", "bbox_norm": [0.45, 0.4, 0.55, 0.6], "confidence": 0.9, "source": "local_yolo"}]
	var lifted_res: Variant = tracker.call("lift_2d_detections_to_3d", dets2d_15, cam_xform_15, intr_15, depth_sampler_15, 5.0)
	var lifted: Array = []
	if lifted_res is Array:
		lifted = lifted_res as Array
	_assert(lifted.size() == 1, "lift_2d_detections_to_3d should lift one 2D detection")
	var first_lift: Dictionary = {}
	if not lifted.is_empty() and lifted[0] is Dictionary:
		first_lift = lifted[0] as Dictionary
	_assert(not first_lift.is_empty() and first_lift.has("center") and first_lift.has("size") and first_lift.has("label"), "lift_2d_detections_to_3d missing expected keys")
	var lifted_center: Vector3 = first_lift.get("center", Vector3.ZERO) as Vector3
	_assert(absf(lifted_center.z + 1.5) < 0.05, "lift_2d_detections_to_3d center should back-project at sampled depth (got %s)" % str(lifted_center))
	tracker.call("update_tracks", lifted, 0.1)
	var frame2: Array = tracker.call("update_tracks", lifted, 0.1)
	_assert(frame2.size() == 1, "update_tracks must confirm a track after 2 frames (got %d)" % frame2.size())
	var confirmed_tracks: Array = tracker.call("get_confirmed_tracks")
	_assert(confirmed_tracks.size() == 1, "get_confirmed_tracks should expose the confirmed track")
	var track_id_15: int = 1
	if not confirmed_tracks.is_empty() and confirmed_tracks[0] is Dictionary:
		track_id_15 = int((confirmed_tracks[0] as Dictionary).get("id", 1))
	var ext_objects_15: Array = [
		{"track_id": track_id_15, "label": "bottle", "confidence": 0.95, "relations": [{"subject": "bottle", "relation": "on", "object": "table"}], "attributes": {"smoke": true}},
		{"id": "ext_table_smoke", "label": "table", "center": [0.0, -0.30, -1.5], "size": [1.2, 0.6, 0.8], "confidence": 0.92, "source": "lan_vlm"},
	]
	var reconcile_res: Dictionary = tracker.call("reconcile_external_objects", ext_objects_15, "lan_vlm")
	_assert(int(reconcile_res.get("reconciled_count", 0)) >= 2 and int(reconcile_res.get("updated_count", 0)) >= 1 and int(reconcile_res.get("added_count", 0)) >= 1, "reconcile_external_objects counts invalid: %s" % str(reconcile_res))
	var graph_15: Dictionary = tracker.call("build_scene_graph")
	var graph_nodes: Array = []
	if graph_15.get("nodes", null) is Array:
		graph_nodes = graph_15.get("nodes", []) as Array
	var graph_relations: Array = []
	if graph_15.get("relations", null) is Array:
		graph_relations = graph_15.get("relations", []) as Array
	_assert(graph_nodes.size() == 2, "build_scene_graph should contain 2 nodes (got %d)" % graph_nodes.size())
	_assert(not graph_relations.is_empty(), "build_scene_graph must emit spatial relations between tracked objects")
	var rel_predicates: Array[String] = []
	for rel_var in graph_relations:
		if rel_var is Dictionary:
			rel_predicates.append(String((rel_var as Dictionary).get("predicate", "")))
	_assert(rel_predicates.has("on_top_of") and rel_predicates.has("under"), "build_scene_graph expected on_top_of/under relations (got %s)" % str(rel_predicates))
	var bottle_matches: Array = tracker.call("query_objects", "bottle")
	_assert(bottle_matches.size() == 1, "query_objects('bottle') should find the tracked bottle (got %d)" % bottle_matches.size())
	var serialized_15: Dictionary = tracker.call("serialize_tracks")
	var serialized_tracks: Array = serialized_15.get("tracks", [])
	_assert(serialized_tracks.size() == 2 and serialized_15.has("next_track_id"), "serialize_tracks should serialize all 2 tracks")
	var tracker_restored: RefCounted = TrackerScript.new()
	tracker_restored.call("deserialize_tracks", serialized_15)
	var restored_tracks: Array = tracker_restored.call("get_all_tracks")
	_assert(restored_tracks.size() == 2, "deserialize_tracks should restore serialized tracks (got %d)" % restored_tracks.size())

	var env_res_15: Dictionary = CloudClientScript.call("build_observation_envelope", PackedByteArray([1, 2, 3]), Transform3D.IDENTITY, intr_15.duplicate(true), [{"id": 1, "label": "bottle"}], "smoke prompt", ["detect_3d"])
	_assert(String(env_res_15.get("schema", "")) == "xr.observation.v1", "CloudSpatialApiClient.build_observation_envelope schema must be xr.observation.v1")
	_assert(env_res_15.has("camera_pose") and env_res_15.has("intrinsics") and env_res_15.has("local_tracks") and String(env_res_15.get("image_jpeg_base64", "")) == Marshalls.raw_to_base64(PackedByteArray([1, 2, 3])), "build_observation_envelope missing canonical keys")
	var gemini_text_15: String = '[{"label":"chair","box_2d":[100,200,500,600],"point":[300,400],"confidence":0.8}]'
	var gemini_dets_15: Array = CloudClientScript.call("parse_normalized_boxes_1000", gemini_text_15)
	_assert(gemini_dets_15.size() == 1, "parse_normalized_boxes_1000 should parse Gemini box_2d list")
	var gdet: Dictionary = {}
	if not gemini_dets_15.is_empty() and gemini_dets_15[0] is Dictionary:
		gdet = gemini_dets_15[0] as Dictionary
	var gbox: Array = gdet.get("bbox_norm", [])
	_assert(String(gdet.get("label", "")) == "chair" and gbox.size() == 4, "Gemini parse missing label/bbox")
	_assert(absf(float(gbox[0]) - 0.2) < 0.001 and absf(float(gbox[1]) - 0.1) < 0.001 and absf(float(gbox[2]) - 0.6) < 0.001 and absf(float(gbox[3]) - 0.5) < 0.001, "Gemini [ymin,xmin,ymax,xmax] normalization mismatch (got %s)" % str(gbox))
	var gpoint: Array = gdet.get("point_norm", [])
	_assert(gpoint.size() == 2 and absf(float(gpoint[0]) - 0.4) < 0.001 and absf(float(gpoint[1]) - 0.3) < 0.001, "Gemini point [y,x] must normalize to [x,y]")
	var qwen_input_15: Dictionary = {"detections": [{"label": "table", "bbox_2d": [100, 200, 600, 700], "point_2d": [300, 400], "bbox_3d": [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]}]}
	var qwen_dets_15: Array = CloudClientScript.call("parse_normalized_boxes_1000", qwen_input_15)
	_assert(qwen_dets_15.size() == 1, "parse_normalized_boxes_1000 should parse Qwen3-VL bbox_2d/bbox_3d")
	var qdet: Dictionary = {}
	if not qwen_dets_15.is_empty() and qwen_dets_15[0] is Dictionary:
		qdet = qwen_dets_15[0] as Dictionary
	var qbox: Array = qdet.get("bbox_norm", [])
	_assert(String(qdet.get("label", "")) == "table" and qbox.size() == 4, "Qwen parse missing label/bbox")
	_assert(absf(float(qbox[0]) - 0.1) < 0.001 and absf(float(qbox[1]) - 0.2) < 0.001 and absf(float(qbox[2]) - 0.6) < 0.001 and absf(float(qbox[3]) - 0.7) < 0.001, "Qwen bbox_2d [x1,y1,x2,y2] normalization mismatch (got %s)" % str(qbox))
	var qbox3d: Variant = qdet.get("box_3d", null)
	_assert(qbox3d is Array and (qbox3d as Array).size() == 6, "Qwen bbox_3d must be preserved in box_3d")
	var qpoint: Array = qdet.get("point_norm", [])
	_assert(qpoint.size() == 2 and absf(float(qpoint[0]) - 0.3) < 0.001 and absf(float(qpoint[1]) - 0.4) < 0.001, "Qwen point_2d normalization mismatch")
	var demo_grounding: Dictionary = DemoSimulatorScript.call("generate_demo_spatial_grounding")
	_assert(bool(demo_grounding.get("ok", false)) and String(demo_grounding.get("schema", "")) == "xr.observation.v1", "SpatialDemoSimulator.generate_demo_spatial_grounding ok/schema invalid")
	var demo_dets2d: Array = demo_grounding.get("detections_2d", [])
	var demo_objs3d: Array = demo_grounding.get("objects_3d", [])
	var demo_points: Array = demo_grounding.get("points", [])
	var demo_relations: Array = demo_grounding.get("relations", [])
	_assert(not demo_dets2d.is_empty() and not demo_objs3d.is_empty() and not demo_points.is_empty() and not demo_relations.is_empty(), "generate_demo_spatial_grounding missing detections/objects/points/relations")

	var layout_builder: Node3D = LayoutBuilderScript.new()
	layout_builder.set("auto_load_saved_layout", false)
	main_inst.add_child(layout_builder)
	section15_temp_nodes.append(layout_builder)
	var applied_boxes: int = int(layout_builder.call("apply_tracked_objects", [{"id": "smoke_bottle", "label": "bottle", "center": [0.1, 1.0, -1.2], "size": [0.1, 0.24, 0.1], "confidence": 0.9, "source": "lan_vlm"}], true))
	_assert(applied_boxes == 1, "RoomLayoutBuilder.apply_tracked_objects should report 1 applied proxy (got %d)" % applied_boxes)
	var boxes_snapshot: Array = layout_builder.call("get_semantic_boxes_snapshot")
	_assert(boxes_snapshot.size() == 1, "RoomLayoutBuilder.get_semantic_boxes_snapshot should return 1 semantic box (got %d)" % boxes_snapshot.size())
	var box0: Dictionary = {}
	if not boxes_snapshot.is_empty() and boxes_snapshot[0] is Dictionary:
		box0 = boxes_snapshot[0] as Dictionary
	_assert(String(box0.get("label", "")) == "bottle" and box0.has("center") and box0.has("size") and box0.has("surface_kind"), "RoomLayoutBuilder semantic box snapshot malformed")

	# 15.5 XRManager, SpatialAudio, Live JSON rules, SpatialEnvironment, Workspace & GptLiveClient
	if xr_mgr != null:
		_assert(xr_mgr.has_signal("microgesture_triggered"), "XRManager missing microgesture_triggered signal")
		_assert(xr_mgr.has_signal("microgesture_scroll"), "XRManager missing microgesture_scroll signal")
		var xr_wave3_methods: Array[String] = [
			"get_aim_stabilizer",
			"get_microgesture_engine",
			"get_indirect_aim_mode",
			"is_pinch_aim_latch_enabled",
			"is_microgestures_enabled",
			"get_hand_pre_pinch_factor",
			"is_aim_latched",
		]
		for xm in xr_wave3_methods:
			_assert(xr_mgr.has_method(xm), "XRManager missing %s" % xm)
		var xr_aim_stab: Variant = xr_mgr.call("get_aim_stabilizer")
		var xr_micro_engine: Variant = xr_mgr.call("get_microgesture_engine")
		_assert(xr_aim_stab != null, "XRManager.get_aim_stabilizer() must not be null")
		_assert(xr_micro_engine != null, "XRManager.get_microgesture_engine() must not be null")
		var xr_aim_mode: String = String(xr_mgr.call("get_indirect_aim_mode"))
		_assert(xr_aim_mode == "hand_ray" or xr_aim_mode == "head_hand_t2i", "XRManager.get_indirect_aim_mode invalid: %s" % xr_aim_mode)
		_assert(bool(xr_mgr.call("is_pinch_aim_latch_enabled")), "XRManager pinch aim latch should default enabled")
		_assert(bool(xr_mgr.call("is_microgestures_enabled")), "XRManager microgestures should default enabled")
		var xr_pre_pinch: float = float(xr_mgr.call("get_hand_pre_pinch_factor", 1))
		_assert(xr_pre_pinch >= 0.0 and xr_pre_pinch <= 1.0, "XRManager.get_hand_pre_pinch_factor out of range (%.3f)" % xr_pre_pinch)
		_assert(xr_mgr.call("is_aim_latched", 1) is bool, "XRManager.is_aim_latched must return bool")

	SpatialAudioScr.call("play_microgesture_tap", self, Vector3.ZERO)
	SpatialAudioScr.call("play_microgesture_swipe", self, Vector3.ZERO)
	SpatialAudioScr.call("play_force_pull", self, Vector3.ZERO)
	SpatialAudioScr.call("play_snap_preview", self, Vector3.ZERO)

	var sm15: RefCounted = SettingsScript.new(false)
	sm15.call("reset_defaults", false)
	_assert(bool(sm15.call("get_rule", "pinch_aim_latch_enabled", false)), "default pinch_aim_latch_enabled must be true")
	_assert(String(sm15.call("get_rule", "indirect_aim_mode", "")) == "hand_ray", "default indirect_aim_mode must be 'hand_ray'")
	_assert(bool(sm15.call("get_rule", "microgestures_enabled", false)), "default microgestures_enabled must be true")
	_assert(bool(sm15.call("get_rule", "orbit_shell_windows", false)), "default orbit_shell_windows must be true")
	_assert(String(sm15.call("get_rule", "spatial_ai_tier", "")) == "hybrid_lan", "default spatial_ai_tier must be 'hybrid_lan'")
	_assert(String(sm15.call("get_rule", "spatial_lan_url", "missing")) == "", "default spatial_lan_url must be empty")
	var r15_t2i: Dictionary = sm15.call("parse_and_apply_voice_command", "modo cabeza y mano", false)
	_assert(bool(r15_t2i.get("handled", false)) and String(sm15.call("get_rule", "indirect_aim_mode", "")) == "head_hand_t2i", "'modo cabeza y mano' should set indirect_aim_mode=head_hand_t2i")
	var r15_micro_off: Dictionary = sm15.call("parse_and_apply_voice_command", "desactivar microgestos", false)
	_assert(bool(r15_micro_off.get("handled", false)) and not bool(sm15.call("get_rule", "microgestures_enabled", true)), "'desactivar microgestos' must disable microgestures_enabled")
	var r15_micro_on: Dictionary = sm15.call("parse_and_apply_voice_command", "activar microgestos", false)
	_assert(bool(r15_micro_on.get("handled", false)) and bool(sm15.call("get_rule", "microgestures_enabled", false)), "'activar microgestos' must re-enable microgestures_enabled")
	var r15_latch_off: Dictionary = sm15.call("parse_and_apply_voice_command", "desactivar bloqueo pinza", false)
	_assert(bool(r15_latch_off.get("handled", false)) and not bool(sm15.call("get_rule", "pinch_aim_latch_enabled", true)), "'desactivar bloqueo pinza' must disable pinch_aim_latch_enabled")
	var r15_latch_on: Dictionary = sm15.call("parse_and_apply_voice_command", "activar bloqueo pinza", false)
	_assert(bool(r15_latch_on.get("handled", false)) and bool(sm15.call("get_rule", "pinch_aim_latch_enabled", false)), "'activar bloqueo pinza' must re-enable pinch_aim_latch_enabled")
	var r15_cloud: Dictionary = sm15.call("parse_and_apply_voice_command", "ia espacial nube", false)
	_assert(bool(r15_cloud.get("handled", false)) and String(sm15.call("get_rule", "spatial_ai_tier", "")) == "cloud_gemini", "'ia espacial nube' should set spatial_ai_tier=cloud_gemini")
	var r15_orbit_off: Dictionary = sm15.call("parse_and_apply_voice_command", "desactivar orbita", false)
	_assert(bool(r15_orbit_off.get("handled", false)) and not bool(sm15.call("get_rule", "orbit_shell_windows", true)), "'desactivar orbita' must disable orbit_shell_windows")
	var r15_orbit_on: Dictionary = sm15.call("parse_and_apply_voice_command", "activar orbita", false)
	_assert(bool(r15_orbit_on.get("handled", false)) and bool(sm15.call("get_rule", "orbit_shell_windows", false)), "'activar orbita' must re-enable orbit_shell_windows")

	var unified_graph_15: Dictionary = spatial_env.call("get_unified_semantic_scene_graph")
	_assert(unified_graph_15.has("nodes") and unified_graph_15.has("relations") and unified_graph_15.has("surfaces_count") and unified_graph_15.has("tracks_count") and unified_graph_15.has("tier"), "SpatialEnvironment.get_unified_semantic_scene_graph missing keys")
	var hybrid_inspect_15: Dictionary = spatial_env.call("trigger_hybrid_environment_inspect", "", "local_npu")
	_assert(bool(hybrid_inspect_15.get("ok", false)) and String(hybrid_inspect_15.get("tier", "")) == "local_npu" and hybrid_inspect_15.has("dispatched_async") and hybrid_inspect_15.get("scene_graph", null) is Dictionary, "trigger_hybrid_environment_inspect('', 'local_npu') malformed: %s" % str(hybrid_inspect_15))
	spatial_env.call("enable_demo_mode", false)
	var coord_inspect_15: Dictionary = coord.call("inspect_environment_ai")
	_assert(bool(coord_inspect_15.get("ok", false)) and coord_inspect_15.get("scene_graph", null) is Dictionary, "Workspace.inspect_environment_ai failed: %s" % str(coord_inspect_15))
	var coord_query_15: Dictionary = coord.call("query_room_objects")
	_assert(bool(coord_query_15.get("ok", false)) and coord_query_15.has("count") and coord_query_15.has("total") and coord_query_15.get("objects", null) is Array, "Workspace.query_room_objects missing keys")
	var query_graph_v: Variant = coord_query_15.get("semantic_scene_graph", null)
	_assert(query_graph_v is Dictionary and (query_graph_v as Dictionary).has("relations"), "Workspace.query_room_objects.semantic_scene_graph missing relations")
	var snap15: Dictionary = coord.call("get_spatial_scene_snapshot", true)
	_assert(snap15.has("semantic_scene_graph") and snap15.has("indirect_aim_mode") and snap15.has("microgestures_enabled"), "get_spatial_scene_snapshot missing semantic_scene_graph/indirect_aim_mode/microgestures_enabled")
	_assert(snap15.get("semantic_scene_graph", null) is Dictionary, "get_spatial_scene_snapshot.semantic_scene_graph must be a Dictionary")
	var snap15_aim: String = String(snap15.get("indirect_aim_mode", ""))
	_assert(snap15_aim == "hand_ray" or snap15_aim == "head_hand_t2i", "get_spatial_scene_snapshot.indirect_aim_mode invalid: %s" % snap15_aim)
	_assert(snap15.get("microgestures_enabled", null) is bool, "get_spatial_scene_snapshot.microgestures_enabled must be bool")

	var s15_payload: Dictionary = test_live.call("build_session_update_payload")
	var s15_session: Dictionary = s15_payload.get("session", {})
	var s15_tools: Array = s15_session.get("tools", [])
	var cw_found_15: bool = false
	for tool_def15 in s15_tools:
		if not (tool_def15 is Dictionary):
			continue
		var tool_dict15: Dictionary = tool_def15 as Dictionary
		if String(tool_dict15.get("name", "")) != "control_workspace":
			continue
		cw_found_15 = true
		var tool_props15: Dictionary = (tool_dict15.get("parameters", {}) as Dictionary).get("properties", {})
		var action_spec15: Dictionary = tool_props15.get("action", {})
		var action_enum15: Array = action_spec15.get("enum", [])
		_assert(action_enum15.has("inspect_environment") and action_enum15.has("query_room_objects"), "GptLiveClient control_workspace enum must include inspect_environment & query_room_objects")
		_assert(tool_props15.has("query") and tool_props15.has("tier"), "GptLiveClient control_workspace must expose query/tier properties")
	_assert(cw_found_15, "GptLiveClient must expose a control_workspace tool for environment AI actions")

	# Free every temporary node created by Sections 12-15 before exiting.
	registry.call("unregister_object", "smoke_pilar_alpha")
	registry.call("unregister_object", "smoke_pilar_beta")
	for temp_node in [ui_2d, ui_3d, diorama, drag_note, smoke_note, smoke_cam, face_probe]:
		var temp_ref: Node = temp_node as Node
		if temp_ref != null and is_instance_valid(temp_ref):
			temp_ref.queue_free()
	for sec15_node in section15_temp_nodes:
		var sec15_ref: Node = sec15_node as Node
		if sec15_ref != null and is_instance_valid(sec15_ref):
			sec15_ref.queue_free()
	await process_frame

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

	if prev_anchors_existed and not prev_anchors_raw.is_empty():
		var anchors_restore: FileAccess = FileAccess.open(anchors_path, FileAccess.WRITE)
		if anchors_restore != null:
			anchors_restore.store_string(prev_anchors_raw)
			anchors_restore.flush()
	else:
		if FileAccess.file_exists(anchors_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(anchors_path))
	if FileAccess.file_exists(anchors_path + ".tmp"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(anchors_path + ".tmp"))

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
		var curl_this := (mode == "fist_grip") or (mode == "point" and f_idx >= 1)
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

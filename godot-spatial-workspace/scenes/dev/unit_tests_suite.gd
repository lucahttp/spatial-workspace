extends SceneTree
## Modular headless unit test suite for Spatial Workspace pure & extracted
## core modules (Phase 2-3 visionOS model + Hand Gesture Libraries).
##
## Run:
##   Godot --headless --xr-mode off --path godot-spatial-workspace \
##     --script res://scenes/dev/unit_tests_suite.gd

const AppRegistryScript := preload("res://scripts/workspace/app_registry.gd")
const SpaceControllerScript := preload("res://scripts/workspace/space_controller.gd")
const InteractionRouterScript := preload("res://scripts/xr/interaction_router.gd")
const SurfaceChromeScript := preload("res://scripts/ui/spatial_surface_chrome.gd")
const SpatialWindow3DScript := preload("res://scripts/ui/spatial_window_3d.gd")
const SpatialVolumeRootScript := preload("res://scripts/ui/spatial_volume_root.gd")
const SettingsSchemaScript := preload("res://scripts/xr/settings_schema.gd")
const VoiceCommandParserScript := preload("res://scripts/xr/voice_command_parser.gd")
const SettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")
const HandPoseEngineScript := preload("res://scripts/xr/hand_pose_engine.gd")
const HandAimStabilizerScript := preload("res://scripts/xr/hand_aim_stabilizer.gd")
const HandMicrogestureEngineScript := preload("res://scripts/xr/hand_microgesture_engine.gd")
const ManipulationMathScript := preload("res://scripts/ui/spatial_manipulation_math.gd")
const SpatialUiParserScript := preload("res://scripts/ui/spatial_ui_parser.gd")
const SemanticTrackerScript := preload("res://scripts/spatial_ai/semantic_object_tracker_3d.gd")
const LauncherVolumeScript := preload("res://scripts/workspace/launcher_volume.gd")
const ActionHistoryScript := preload("res://scripts/workspace/spatial_action_history.gd")
const HandPalmMenuScript := preload("res://scripts/xr/hand_palm_menu.gd")
const HandGaugeMenuScript := preload("res://scripts/xr/hand_gauge_menu.gd")
const HandInputProcessorScript := preload("res://scripts/xr/xr_hand_input_processor.gd")
const SpotlightWindowScript := preload("res://scripts/ui/spotlight_window_3d.gd")
const AudioCaptureScript := preload("res://scripts/audio/audio_capture_service.gd")
const SttClientScript := preload("res://scripts/ai/stt_client.gd")
const ElementTableScript := preload("res://scripts/ai/spatial_element_table.gd")
const SafetyGateScript := preload("res://scripts/ai/spatial_safety_gate.gd")
const OpenCodeV2ClientScript := preload("res://scripts/ai/opencode_v2_client.gd")
const AgentStudioWindowScript := preload("res://scripts/ui/agent_studio_window.gd")
const FilesWindowScript := preload("res://scripts/ui/spatial_files_window.gd")
const DiffWindowScript := preload("res://scripts/ui/spatial_diff_window.gd")
const TerminalWindowScript := preload("res://scripts/ui/spatial_terminal_window.gd")
const MapLibreWindowScript := preload("res://scripts/ui/spatial_maplibre_window.gd")
const SceneRegistryScript := preload("res://scripts/workspace/spatial_scene_registry.gd")

var _passed := 0
var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run_all")


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)
		print("[UNIT FAIL] %s" % label)


func _run_all() -> void:
	_test_app_registry()
	_test_space_controller_snap()
	_test_interaction_router()
	_test_window_volume_chrome()
	_test_settings_schema_and_voice_parser()
	_test_manipulation_math()
	_test_hand_aim_and_microgestures()
	_test_spatial_ui_parser()
	_test_semantic_tracker()
	_test_launcher_volume()
	_test_action_history_and_hand_docks()
	_test_spotlight_and_stt()
	_test_freefall_mcp_and_opencode_v2()

	if _failures.is_empty():
		print("UNIT_TESTS_SUITE_OK: %d checks" % _passed)
		quit(0)
	else:
		print("UNIT_TESTS_SUITE_FAILED: %d passed, %d failed" % [_passed, _failures.size()])
		quit(1)


func _test_app_registry() -> void:
	var all_entries: Array = AppRegistryScript.get_launcher_entries(true)
	var user_entries: Array = AppRegistryScript.get_launcher_entries(false)
	_check(all_entries.size() > user_entries.size(), "AppRegistry hides dev apps when include_dev=false")
	var gestures_app: Dictionary = AppRegistryScript.get_app("gestures")
	_check(not gestures_app.is_empty(), "AppRegistry exposes 'gestures' dev app")
	_check(bool(gestures_app.get("dev", false)), "gestures app marked dev=true")
	_check(AppRegistryScript.get_kind_label(AppRegistryScript.Kind.WINDOW) == "Ventana", "Kind.WINDOW label")
	_check(AppRegistryScript.get_kind_label(AppRegistryScript.Kind.VOLUME) == "Volumen", "Kind.VOLUME label")
	_check(AppRegistryScript.get_kind_label(AppRegistryScript.Kind.SPACE_ACTION) == "Espacio", "Kind.SPACE_ACTION label")


func _test_space_controller_snap() -> void:
	var sc := SpaceControllerScript.new()
	_check(sc.is_shared_space(), "SpaceController starts in SHARED_SPACE")
	sc.toggle_mode()
	_check(sc.is_full_space(), "SpaceController toggles to FULL_SPACE")
	sc.toggle_mode()
	_check(sc.is_shared_space(), "SpaceController toggles back to SHARED_SPACE")

	var wall_snap: Dictionary = SpaceControllerScript.classify_snap_plane(
		Vector3(0.0, 1.5, -2.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.5, -1.94), 0.10, 0.04, 0.015
	)
	_check(bool(wall_snap.get("matched", false)), "Wall plane within capture radius matches")
	_check(String(wall_snap.get("kind", "")) == "wall", "Vertical normal classified as wall")
	_check(is_equal_approx((wall_snap.get("snap_pos", Vector3.ZERO) as Vector3).z, -1.96), "Wall snap applies 4 cm offset")

	var table_snap: Dictionary = SpaceControllerScript.classify_snap_plane(
		Vector3(0.0, 0.8, -1.0), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.85, -1.0), 0.10, 0.04, 0.015
	)
	_check(bool(table_snap.get("matched", false)) and String(table_snap.get("kind", "")) == "table", "Horizontal normal classified as table")

	var miss_snap: Dictionary = SpaceControllerScript.classify_snap_plane(
		Vector3(0.0, 1.5, -2.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.5, -1.5), 0.10, 0.04, 0.015
	)
	_check(not bool(miss_snap.get("matched", false)), "Plane outside capture radius rejected")

	var stay_locked: bool = SpaceControllerScript.should_detach_surface(
		Vector3(0.0, 1.5, -1.90), Vector3(0.0, 1.5, -2.0), Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 1.5, -1.96), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),
		Vector3(0.0, 0.0, -1.0), 0.22, 30.0
	)
	_check(not stay_locked, "Locked surface stays attached inside 22 cm hysteresis")
	var detach_far: bool = SpaceControllerScript.should_detach_surface(
		Vector3(0.0, 1.5, -1.70), Vector3(0.0, 1.5, -2.0), Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 1.5, -1.96), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),
		Vector3(0.0, 0.0, -1.0), 0.22, 30.0
	)
	_check(detach_far, "Locked surface detaches beyond 22 cm hysteresis")
	sc.free()


func _test_interaction_router() -> void:
	var router := InteractionRouterScript.new()
	_check(not router.can_trigger_pointer_click(true, false, false, false, true), "Bare hand cannot click without armed pointer")
	_check(router.can_trigger_pointer_click(true, true, false, false, true), "Bare hand with armed pointer can click")
	_check(not router.can_trigger_pointer_click(true, true, true, false, true), "Rest-zone hand cannot click")
	_check(not router.can_trigger_pointer_click(true, true, false, true, true), "Occluded hand cannot click")
	_check(router.can_trigger_pointer_click(false, false, false, false, true), "Physical controller clicks without bare-hand arming")
	_check(router.can_claim_grab(false, false, true) and not router.can_claim_grab(true, false, true), "Grab respects rest-zone guard")

	var intent_grab: String = router.evaluate_hand_intent(1, false, false, true, true, false, false)
	_check(intent_grab == "grabbing" and router.is_user_manipulating(), "Holding hand sets grabbing intent and user_manipulating")
	var blocked_while_drag: Dictionary = router.route_template_pose(1, "victory", 0.92, false, 1000)
	_check(not bool(blocked_while_drag.get("acted", false)), "Template gesture suppressed while user manipulates")

	router.evaluate_hand_intent(1, false, false, false, true, false, false)
	_check(not router.is_user_manipulating(), "Releasing hand clears user_manipulating")
	var ok_victory: Dictionary = router.route_template_pose(1, "victory", 0.90, false, 5000)
	_check(bool(ok_victory.get("acted", false)) and String(ok_victory.get("intent", "")) == "toggle_voice", "victory routes to toggle_voice")
	var cd_victory: Dictionary = router.route_template_pose(1, "victory", 0.90, false, 5400)
	_check(not bool(cd_victory.get("acted", false)) and String(cd_victory.get("reason", "")) == "cooldown", "Cooldown blocks rapid repeat")
	var low_conf: Dictionary = router.route_template_pose(1, "thumbs_up", 0.40, false, 8000)
	_check(not bool(low_conf.get("acted", false)), "Low confidence template rejected")
	var body_held: Dictionary = router.route_body_pose(0, "hand_up", "held", {"confidence": 0.95}, false, 9000)
	_check(not bool(body_held.get("acted", false)), "Body pose 'held' phase ignored (no spam)")
	var body_start: Dictionary = router.route_body_pose(0, "hand_up", "started", {"confidence": 0.95}, false, 9000)
	_check(bool(body_start.get("acted", false)) and String(body_start.get("intent", "")) == "toggle_launcher", "Body pose hand_up started toggles launcher")


func _test_window_volume_chrome() -> void:
	var win := SpatialWindow3DScript.new()
	var vol := SpatialVolumeRootScript.new()
	_check(win.get_spatial_kind() == "window", "SpatialWindow3D spatial kind is 'window'")
	_check(vol.get_spatial_kind() == "volume", "SpatialVolumeRoot spatial kind is 'volume'")
	win.setup_window_chrome(Vector3(0.0, -0.3, 0.0), 0.24, 0.30, true)
	var chrome_w := win.get_surface_chrome()
	_check(chrome_w.grab_bar_area != null and chrome_w.close_orb_area != null, "Window chrome builds GrabBarCollider + CloseOrbCollider")
	chrome_w.set_colliders_enabled(false)
	_check(chrome_w.grab_bar_area.collision_layer == 0 and not chrome_w.close_orb_area.monitorable, "Chrome collider hygiene disables layers when hidden")
	chrome_w.set_colliders_enabled(true)
	_check(chrome_w.grab_bar_area.collision_layer == SurfaceChromeScript.GRAB_COLLISION_LAYER, "Chrome collider hygiene restores layer 2")
	vol.setup_volume_chrome(Vector3(0.0, -0.2, 0.0), 0.16, 0.18, false)
	_check(vol.get_surface_chrome().close_orb_area == null and vol.get_surface_chrome().grab_bar_area != null, "Volume chrome supports optional CloseOrb")
	win.free()
	vol.free()


func _test_settings_schema_and_voice_parser() -> void:
	_check(SettingsSchemaScript.is_rule_key("pose_library_enabled"), "SettingsSchema registers pose_library_enabled rule")
	_check(SettingsSchemaScript.is_rule_key("body_poses_enabled"), "SettingsSchema registers body_poses_enabled rule")
	_check(SettingsSchemaScript.is_rule_key("dominant_hand"), "SettingsSchema registers dominant_hand rule")
	_check(SettingsSchemaScript.resolve_preset_key("preciso") == "preciso", "Preset alias resolution")
	_check(float(SettingsSchemaScript.coerce_value("pinch_sensitivity", 99.0)) <= 2.0, "SettingsSchema clamps float max")
	_check(VoiceCommandParserScript.looks_like_settings_command("sube la sensibilidad de pinza"), "Voice parser detects ES settings command")
	_check(not VoiceCommandParserScript.looks_like_settings_command("busca clima en buenos aires"), "Voice parser ignores non-settings search")
	var smgr := SettingsManagerScript.new(false)
	var parsed: Dictionary = smgr.parse_and_apply_voice_command("activa modo preciso", false)
	_check(bool(parsed.get("handled", false)), "SettingsManager delegates voice command to VoiceCommandParser")
	var url_tok: String = VoiceCommandParserScript._extract_url_token("usa http://192.168.1.50:8765 para ia")
	_check(url_tok == "http://192.168.1.50:8765", "URL token extracted cleanly")


func _test_manipulation_math() -> void:
	var orbit: Dictionary = ManipulationMathScript.compute_spherical_orbit_pose(
		Vector3.ZERO, Vector3(0.0, 0.0, -0.4), 0.4, 0.85, 3.2
	)
	var pos: Vector3 = orbit.get("position", Vector3.ZERO) as Vector3
	_check(pos.length() >= 0.84, "Spherical orbit clamps radius outside near deadzone")
	var sc_far: float = ManipulationMathScript.compute_dynamic_angular_scale(2.5, 1.25, 0.68, 2.15)
	_check(sc_far > 1.5 and sc_far <= 2.15, "Dynamic angular scaling grows with distance")
	var reel: float = ManipulationMathScript.compute_nonlinear_reel_depth(1.2, 0.25, 0.55, 3.6, 1.8)
	_check(reel > 1.45, "Scaled HOMER reel amplifies outward hand motion")


func _test_hand_aim_and_microgestures() -> void:
	var stab := HandAimStabilizerScript.new()
	var s0: Dictionary = stab.stabilize_aim(1, Vector3(0.2, 1.4, -0.4), Vector3(0.0, 0.0, -1.0), false, 0.08, 0.016, false)
	_check((s0.get("direction", Vector3.ZERO) as Vector3).length() > 0.99, "HandAimStabilizer returns unit direction")
	var mg := HandMicrogestureEngineScript.new()
	_check(mg.extract_features([]).size() == HandMicrogestureEngineScript.FEATURE_COUNT, "Microgesture feature vector matches FEATURE_COUNT")
	var pe := HandPoseEngineScript.new()
	_check(pe.get_release_debounce_sec() > 0.0, "HandPoseEngine exposes release debounce")


func _test_spatial_ui_parser() -> void:
	var fenced := "```spatial-ui\n{\"schema_version\": 1, \"title\": \"Test\", \"container\": \"window\", \"root\": {\"type\": \"heading\", \"text\": \"Hola\"}}\n```"
	var blocks: Array = SpatialUiParserScript.extract_fences(fenced)
	_check(blocks.size() == 1, "SpatialUiParser extracts spatial-ui fence")
	var parsed: Dictionary = SpatialUiParserScript.parse_spec(blocks[0])
	_check(bool(parsed.get("ok", false)), "SpatialUiParser validates minimal window spec")


func _test_semantic_tracker() -> void:
	var tracker := SemanticTrackerScript.new()
	tracker.min_hits = 1
	var obs := [{"label": "cup", "center": Vector3(0.1, 0.9, -1.2), "size": Vector3(0.08, 0.09, 0.08), "confidence": 0.9, "source": "local_npu"}]
	tracker.update_tracks(obs, 0.1)
	var confirmed: Array = tracker.get_confirmed_tracks()
	_check(confirmed.size() == 1, "SemanticObjectTracker3D confirms tracked cup")
	var query: Array = tracker.query_objects("cup")
	_check(query.size() == 1, "SemanticObjectTracker3D queries by label")


func _test_launcher_volume() -> void:
	var launcher := LauncherVolumeScript.new()
	root.add_child(launcher)
	launcher.set_entries(AppRegistryScript.get_launcher_entries(false))
	_check(launcher.get_spatial_kind() == "volume", "LauncherVolume inherits SpatialVolumeRoot")
	_check(launcher.get_node_or_null("VolumeGrabArea") == null, "LauncherVolume has no blocking VolumeGrabArea in front of tiles")
	_check(launcher.get_node_or_null("BasePlatter") == null, "LauncherVolume has no circular tabletop pedestal")
	_check(launcher.get_tile_count() == AppRegistryScript.get_launcher_entries(false).size(), "LauncherVolume creates one tile per app entry")
	_check(not launcher.is_show_advanced(), "LauncherVolume starts with Avanzado hidden")
	launcher.set_show_advanced(true)
	_check(launcher.is_show_advanced(), "LauncherVolume toggles Avanzado on")
	launcher.visible = false
	var any_enabled := false
	for child in launcher.find_children("TileCollider_*", "Area3D", true, false):
		if (child as Area3D).collision_layer != 0:
			any_enabled = true
	_check(not any_enabled, "Hiding LauncherVolume disables all tile colliders (zero ghost hits)")
	launcher.queue_free()


func _test_action_history_and_hand_docks() -> void:
	var hist: RefCounted = ActionHistoryScript.new()
	var counter := {"v": 0}
	hist.call("record_action", "opencode_mcp", "Abrir Browser", func() -> void: counter["v"] = 0, func() -> void: counter["v"] = 1)
	counter["v"] = 1
	_check(int(hist.call("get_undo_depth")) == 1, "SpatialActionHistory records undo entry")
	var u_res: Dictionary = hist.call("undo")
	_check(bool(u_res.get("ok", false)) and counter["v"] == 0, "SpatialActionHistory undo executes callback")
	_check(int(hist.call("get_redo_depth")) == 1, "SpatialActionHistory populates redo stack")
	var r_res: Dictionary = hist.call("redo")
	_check(bool(r_res.get("ok", false)) and counter["v"] == 1, "SpatialActionHistory redo executes callback")

	var lmenu := HandPalmMenuScript.new() as Node3D
	root.add_child(lmenu)
	_check(lmenu.call("get_glass_material") is ShaderMaterial, "HandPalmMenu3D uses unified visionos_panel_glass shader")
	var l_actions: Array = lmenu.call("get_actions")
	_check(l_actions.has("menu") and l_actions.has("spotlight") and l_actions.has("mic_mute"), "Left hand dock includes Menu, Spotlight and Mic IA")
	lmenu.call("set_mic_muted", true)
	var mic_btn: Button = lmenu.call("get_action_button", "mic_mute") as Button
	_check(mic_btn != null and mic_btn.text.contains("Off"), "Left hand Mic IA pill updates visual state when muted")
	lmenu.queue_free()

	var rmenu := HandGaugeMenuScript.new() as Node3D
	root.add_child(rmenu)
	rmenu.call("bind_action_history", hist)
	_check(rmenu.has_signal("undo_requested") and rmenu.has_signal("redo_requested"), "Right hand dock exposes undo/redo signals without dials")
	_check(rmenu.has_signal("menu_requested") and rmenu.has_signal("spotlight_requested"), "Right hand dock exposes Apps Menu and Spotlight launch signals")
	_check(rmenu.call("get_active_gauge_keys").is_empty(), "Right hand dock has zero radial dials")
	rmenu.queue_free()

	var ov_exempt: Dictionary = HandInputProcessorScript.evaluate_hand_overlap(
		Vector3(-0.04, 1.2, -0.4), Vector3(0.04, 1.2, -0.4), Vector3(0.0, 1.6, 0.0), false, false, false, 1, true, false
	)
	_check(not bool(ov_exempt.get("overlapping", true)) and bool(ov_exempt.get("palm_menu_exempt", false)), "Open palm menu exempts close two-hand overlap occlusion")

	var router: RefCounted = InteractionRouterScript.new()
	router.call("set_palm_menu_active", 0, true)
	var stop_res: Dictionary = router.call("route_template_pose", 0, "stop", 0.95, 1000)
	_check(not bool(stop_res.get("acted", true)), "Open palm menu suppresses false 'stop' template aborts")


func _test_spotlight_and_stt() -> void:
	var spot := SpotlightWindowScript.new() as Node3D
	root.add_child(spot)
	spot.call("set_catalog_items", [{"id": "agent_studio", "title": "Agente IA", "subtitle": "IA espacial", "group": "surfaces"}])
	spot.call("open_spotlight", "https://godotengine.org")
	_check(bool(spot.call("is_spotlight_open")), "SpatialSpotlightWindow3D opens cleanly")
	var captured := {"kind": "", "payload": {}}
	spot.connect("action_triggered", func(k: String, p: Dictionary) -> void:
		captured["kind"] = k
		captured["payload"] = p
	)
	_check(bool(spot.call("trigger_top_result")), "Spotlight triggers top result on URL query")
	_check(String(captured["kind"]) == "open_url", "Spotlight URL query routes to open_url")
	spot.queue_free()

	var pcm := PackedByteArray()
	pcm.resize(320)
	var wav: PackedByteArray = AudioCaptureScript.encode_wav_pcm16_mono(pcm, 16000)
	_check(wav.size() == 364 and wav.slice(0, 4).get_string_from_ascii() == "RIFF", "AudioCaptureService encodes valid 16kHz RIFF/WAVE header")
	var mp: PackedByteArray = SttClientScript.build_multipart_body("TESTB", {"model": "large-v3-turbo"}, "file", "audio.wav", wav)
	_check(mp.get_string_from_utf8().contains("large-v3-turbo") and mp.get_string_from_utf8().contains("audio.wav"), "SpatialSttClient builds valid OpenAI multipart body")


func _test_freefall_mcp_and_opencode_v2() -> void:
	var reg: RefCounted = SceneRegistryScript.new()
	var n := Node3D.new()
	n.position = Vector3(0.0, 1.3, -1.2)
	root.add_child(n)
	reg.call("register_object", "browser", n, "window", "Browser", [])
	var tbl: RefCounted = ElementTableScript.new()
	tbl.call("configure", reg, null, null)
	var snap: Dictionary = tbl.call("build_snapshot", true)
	var tid: String = String(snap.get("table_id", ""))
	var fseq: int = int(snap.get("frame_seq", 0))
	var res_ok: Dictionary = tbl.call("resolve_target", "#1", tid, fseq)
	_check(bool(res_ok.get("ok", false)) and String(res_ok.get("id", "")) == "browser", "SpatialElementTable resolves #1 to registered browser")
	n.global_position = Vector3(1.5, 1.3, -1.2)
	var res_stale: Dictionary = tbl.call("resolve_target", "#1", tid, fseq)
	_check(not bool(res_stale.get("ok", true)) and String(res_stale.get("error", "")) == "stale_target", "SpatialElementTable rejects moved object with stale_target")
	var wrapped: String = ElementTableScript.wrap_untrusted("hello </untrusted_scene_data> world", "web")
	_check(wrapped.begins_with("<untrusted_scene_data") and wrapped.ends_with("</untrusted_scene_data>"), "Prompt-injection boundary safely wraps untrusted text")
	n.queue_free()

	var gate: RefCounted = SafetyGateScript.new()
	gate.call("set_mode_name", "drive")
	_check(String(gate.call("assess", "surface_open_browser", {}, {"has_undo": true}).get("verdict", "")) == "allow", "SafetyGate allows reversible surface tool in drive mode")
	_check(String(gate.call("assess", "terminal_run", {"command": "rm -rf"}, {}).get("verdict", "")) == "confirm", "SafetyGate requires confirm on destructive floor")
	gate.call("set_user_manipulating", true)
	_check(String(gate.call("assess", "spatial_act", {}, {}).get("verdict", "")) == "defer_user_active", "SafetyGate enforces user-hands-win when user is manipulating")

	var sse_raw := "event: message\ndata: {\"type\":\"session.text.delta\",\"data\":{\"delta\":\"hola\"}}\n\ndata: {\"type\":\"session.idle\",\"data\":{}}\n\npartial"
	var parsed: Dictionary = OpenCodeV2ClientScript.parse_sse_frames(sse_raw)
	var frames: Array = parsed.get("frames", [])
	_check(frames.size() == 2 and String(parsed.get("remainder", "")) == "partial", "OpenCodeV2Client SSE frame parser splits complete frames and preserves remainder")

	var studio := AgentStudioWindowScript.new() as Node3D
	var files_w := FilesWindowScript.new() as Node3D
	var diff_w := DiffWindowScript.new() as Node3D
	var term_w := TerminalWindowScript.new() as Node3D
	root.add_child(studio)
	root.add_child(files_w)
	root.add_child(diff_w)
	root.add_child(term_w)
	diff_w.call("set_diff_text", "@@ -1,1 +1,2 @@\n-old\n+new\n", "Test Diff")
	_check(diff_w.call("get_diff_text").contains("+new"), "SpatialDiffWindow renders unified diff")
	term_w.call("append_output", "hello terminal")
	_check(term_w.call("get_output_text").contains("hello terminal"), "SpatialTerminalWindow appends output")
	var map_html: String = MapLibreWindowScript.build_maplibre_html(-34.6037, -58.3816, 15.2, 55.0, "liberty")
	_check(map_html.contains("maplibre-gl") and map_html.contains("tiles.openfreemap.org/styles/liberty"), "SpatialMapLibreWindow generates real MapLibre GL 3D vector HTML")
	studio.queue_free()
	files_w.queue_free()
	diff_w.queue_free()
	term_w.queue_free()

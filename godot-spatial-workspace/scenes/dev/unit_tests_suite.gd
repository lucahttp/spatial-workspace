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
const ProjectStoreScript := preload("res://scripts/projects/spatial_project_store.gd")
const ProjectDataScript := preload("res://scripts/projects/project_data.gd")
const ProjectTetherScript := preload("res://scripts/projects/idea_map_tether_layer.gd")
const ProjectIdeaMapScript := preload("res://scripts/projects/project_idea_map.gd")
const CabaMapScript := preload("res://scripts/ui/project/caba_barrios_map.gd")
const ProjectMapPanelScript := preload("res://scripts/ui/project/project_map_panel.gd")
const ProjectInsightsPanelScript := preload("res://scripts/ui/project/project_insights_panel.gd")
const ProjectListingPanelScript := preload("res://scripts/ui/project/project_listing_panel.gd")
const ProjectChatPanelScript := preload("res://scripts/ui/project/project_chat_panel.gd")
const ProjectDocPanelScript := preload("res://scripts/ui/project/project_doc_panel.gd")
const HoverDwellScript := preload("res://scripts/ui/spatial_hover_dwell.gd")
const SpatialWebPanel3DScript := preload("res://scripts/ui/spatial_web_panel_3d.gd")
const OrganizerShelfScript := preload("res://scripts/workspace/spatial_organizer_shelf_3d.gd")
const PicoSpatialMeshManagerScript := preload("res://scripts/xr/pico_spatial_mesh_manager.gd")
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const OrbSessionScript := preload("res://scripts/projects/spatial_project_session.gd")
const OrbParserScript := preload("res://scripts/workspace/orb_intent_parser.gd")
const OrbCardScript := preload("res://scripts/workspace/orb_proposal_card.gd")
const ActionRegistryScript := preload("res://scripts/workspace/spatial_action_registry.gd")

class FakeHandXR extends Node:
	var tip_position: Vector3 = Vector3.ZERO
	var valid_aim: bool = false
	var trigger_just: bool = true
	var trigger_down: bool = true
	var pointer_armed: bool = false
	var bare_hand: bool = true

	func has_valid_aim(_hand: int) -> bool:
		return valid_aim

	func get_hand_index_tip_position(_hand: int) -> Dictionary:
		return {"active": true, "position": tip_position}

	func get_hand_grab_point(_hand: int) -> Dictionary:
		return {"active": true, "position": tip_position}

	func get_aim_origin(_hand: int) -> Vector3:
		return Vector3.ZERO

	func get_aim_direction(_hand: int) -> Vector3:
		return Vector3.FORWARD

	func is_using_bare_hand(_hand: int) -> bool:
		return bare_hand

	func is_hand_pointer_armed(_hand: int) -> bool:
		return pointer_armed

	func is_trigger_just_pressed(_hand: int) -> bool:
		return trigger_just

	func is_trigger_pressed(_hand: int) -> bool:
		return trigger_down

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
	await _test_action_history_and_hand_docks()
	_test_spotlight_and_stt()
	await _test_orb_session_parser_and_registry()
	_test_freefall_mcp_and_opencode_v2()
	_test_native_project_workspace()
	_test_aim_drag_and_aeri_regressions()
	_test_hover_dwell_progressive_disclosure()
	_test_openxr_extension_compat()
	_test_browser_mode_wolvic_fixes()
	_test_organizer_shelf_contract()
	_test_spatial_mesh_modes_and_snapshot()
	_test_hand_interaction_stability_regressions()
	_test_hand_tracking_reliability_helpers()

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
	var sensor_app: Dictionary = AppRegistryScript.get_app("sensors")
	_check(String(sensor_app.get("title", "")) == "Sensor Lab", "AppRegistry names the sensor bench 'Sensor Lab'")
	_check(not bool(sensor_app.get("dev", true)), "Sensor Lab is available in the user-facing launcher")
	_check(AppRegistryScript.get_kind_label(AppRegistryScript.Kind.WINDOW) == "Ventana", "Kind.WINDOW label")
	_check(AppRegistryScript.get_kind_label(AppRegistryScript.Kind.VOLUME) == "Volumen", "Kind.VOLUME label")
	_check(AppRegistryScript.get_kind_label(AppRegistryScript.Kind.SPACE_ACTION) == "Espacio", "Kind.SPACE_ACTION label")


func _test_spatial_mesh_modes_and_snapshot() -> void:
	var mgr: Node3D = PicoSpatialMeshManagerScript.new()
	mgr.name = "UnitSpatialMeshManager"
	root.add_child(mgr)
	mgr.call("set_demo_mode", true)
	_check(bool(mgr.call("is_demo_mode")), "PicoSpatialMeshManager demo mode enables procedural room")
	var stats0: Dictionary = mgr.call("get_stats")
	_check(int(stats0.get("active_blocks", 0)) > 0, "PicoSpatialMeshManager demo room has blocks")
	for mode_id in [0, 1, 2, 3, 4]:
		mgr.call("set_visual_mode", mode_id)
		_check(int((mgr.call("get_stats") as Dictionary).get("visual_mode", -1)) == mode_id, "set_visual_mode accepts mode %d" % mode_id)
	# Wireframe material uses the wireframe render mode and keeps mesh visible.
	mgr.call("set_visual_mode", 3)
	_check(String(mgr.call("get_visual_mode_name")) == "wireframe", "get_visual_mode_name reports wireframe")
	var wire_visible := true
	var wire_shader_ok := true
	for child in mgr.get_children():
		if child is StaticBody3D:
			for sub in child.get_children():
				if sub is MeshInstance3D:
					wire_visible = wire_visible and (sub as MeshInstance3D).visible
					var mat := (sub as MeshInstance3D).material_override as ShaderMaterial
					if mat == null or mat.shader == null or not mat.shader.code.contains("wireframe"):
						wire_shader_ok = false
	_check(wire_visible, "Wireframe mode keeps mesh instances visible")
	_check(wire_shader_ok, "Wireframe mode assigns a wireframe ShaderMaterial")
	# Collision-only hides every mesh but keeps collision shapes enabled.
	mgr.call("set_visual_mode", 4)
	_check(String(mgr.call("get_visual_mode_name")) == "collision_only", "get_visual_mode_name reports collision_only")
	var meshes_hidden := true
	var colliders_enabled := true
	var collider_count := 0
	for child in mgr.get_children():
		if child is StaticBody3D:
			for sub in child.get_children():
				if sub is MeshInstance3D:
					meshes_hidden = meshes_hidden and not (sub as MeshInstance3D).visible
				elif sub is CollisionShape3D:
					collider_count += 1
					var cs := sub as CollisionShape3D
					colliders_enabled = colliders_enabled and (not cs.disabled) and cs.shape != null
	_check(meshes_hidden, "Collision-only mode hides all mesh visuals")
	_check(collider_count > 0 and colliders_enabled, "Collision-only mode keeps colliders enabled")
	# Provider state + Room Capture feedback events.
	var provider_events: Array[int] = []
	var capture_events: Array = []
	mgr.connect("mesh_provider_state_changed", func(s: int) -> void: provider_events.append(s))
	mgr.connect("room_capture_finished", func(success: bool, xr_result: int) -> void: capture_events.append([success, xr_result]))
	mgr.call("simulate_provider_state_change", "mesh", 2)
	mgr.call("simulate_provider_state_change", "mesh", 1)
	_check(provider_events == [2, 1], "provider state changes emit mesh_provider_state_changed")
	_check(int((mgr.call("get_stats") as Dictionary).get("provider_state", -1)) == 1, "get_stats reports provider_state")
	mgr.call("simulate_room_capture_result", false, -7)
	_check(capture_events.size() == 1 and capture_events[0][0] == false and int(capture_events[0][1]) == -7, "room_capture_finished relays success/result")
	var last_capture: Dictionary = (mgr.call("get_stats") as Dictionary).get("last_room_capture", {})
	_check(not bool(last_capture.get("success", true)) and int(last_capture.get("xr_result", 0)) == -7, "get_stats stores last_room_capture result")
	# Snapshot save / clear / restore round-trip.
	var snapshot_path := "user://unit_test_spatial_mesh_snapshot.dat"
	mgr.call("clear_saved_snapshot", snapshot_path)
	var blocks_before := int((mgr.call("get_stats") as Dictionary).get("active_blocks", 0))
	_check(bool(mgr.call("save_mesh_snapshot", snapshot_path)), "save_mesh_snapshot writes a snapshot")
	_check(bool(mgr.call("has_saved_snapshot", snapshot_path)), "has_saved_snapshot detects the snapshot")
	mgr.call("clear_meshes")
	_check(int((mgr.call("get_stats") as Dictionary).get("active_blocks", 0)) == 0, "clear_meshes removes live blocks")
	_check(bool(mgr.call("load_mesh_snapshot", snapshot_path)), "load_mesh_snapshot restores the snapshot")
	var restored_stats: Dictionary = mgr.call("get_stats")
	_check(int(restored_stats.get("active_blocks", 0)) == blocks_before, "load_mesh_snapshot restores every block")
	_check(bool(restored_stats.get("snapshot_restored", false)), "load_mesh_snapshot marks snapshot_restored")
	_check(String(restored_stats.get("scan_state", "")) == "frozen", "restored snapshot uses frozen scan state")
	_check(bool(mgr.call("clear_saved_snapshot", snapshot_path)), "clear_saved_snapshot deletes the snapshot")
	_check(bool(stats0.has("extension_present")) and bool(stats0.has("supported")), "get_stats exposes extension_present and supported")
	_check(bool(mgr.call("get_stats").get("supported", false)), "demo manager reports spatial mesh supported")
	root.remove_child(mgr)
	mgr.free()


func _test_hand_interaction_stability_regressions() -> void:
	# 1. Rest zone must not swallow hands that reach forward past the old 1.05 m
	# cutoff or sit slightly off-axis (dot 0.12..0.34) while still flagging a
	# genuinely lowered hand.
	var head := Vector3(0.0, 1.6, 0.0)
	var fwd := Vector3(0.0, 0.0, -1.0)
	_check(not XRManagerScript.evaluate_hand_rest_zone(Vector3(0.0, 1.55, -1.15), head, fwd, false), "Forward hand at 1.15 m is not in rest zone")
	_check(not XRManagerScript.evaluate_hand_rest_zone(Vector3(0.35, 1.5, -0.07), head, fwd, false), "Slightly off-axis hand is not in rest zone")
	_check(XRManagerScript.evaluate_hand_rest_zone(Vector3(0.2, 1.0, -0.35), head, fwd, false), "Lowered hand enters rest zone")
	_check(not XRManagerScript.evaluate_hand_rest_zone(Vector3(0.2, 1.0, -0.35), head, fwd, true), "Holding hand never enters rest zone")

	_check(not HandInputProcessorScript.is_palm_menu_controller_active(true, false), "hand_interaction_ext bare hands do not block the palm menu")
	_check(HandInputProcessorScript.is_palm_menu_controller_active(false, true), "Physical controller still blocks the palm menu")

	# 2. Direct GrabBar touch must work even when the aim ray is invalid
	# (hand lowered to the bar, rest zone or first frames before aim filtering).
	var owner := Node3D.new()
	owner.name = "ChromeTestOwner"
	root.add_child(owner)
	var chrome := SurfaceChromeScript.new()
	chrome.attach(owner, Vector3.ZERO, 0.24, -1.0, true, 0.007, 0.042)
	var fake := FakeHandXR.new()
	root.add_child(fake)
	fake.tip_position = Vector3(0.05, 0.01, 0.02)
	var bar_hit: Dictionary = chrome.hit_grab_bar(fake, 0, owner, false)
	_check(not bar_hit.is_empty() and bool(bar_hit.get("direct", false)), "Direct GrabBar hit works without valid aim")
	_check(not bool(fake.has_valid_aim(0)), "Fake hand aim stays invalid for direct GrabBar test")

	# 3. Direct CloseOrb touch closes with a fresh pinch even when the pointer
	# is not armed and the ray path is unavailable.
	fake.tip_position = Vector3(-0.162, 0.0, 0.0)
	_check(chrome.hit_close_orb(fake, 0, owner) == false, "Ray CloseOrb hit still requires valid aim")
	_check(chrome.hit_close_orb_direct(fake, 0, owner), "Direct CloseOrb touch is detected without aim")
	var close_state: Dictionary = chrome.update_interaction(fake, owner, false, false)
	_check(bool(close_state.get("close_requested", false)), "Unarmed direct CloseOrb touch requests close on trigger press")

	owner.queue_free()
	fake.queue_free()


func _test_hand_tracking_reliability_helpers() -> void:
	# Tracking-loss grace must cover real PICO dropout gaps (observed 0.1-1.5 s
	# when the hand leaves FOV / is occluded), freezing held drags before release.
	_check(float(XRManagerScript.BARE_HAND_MODE_HOLD_SEC) >= 0.4, "Bare-hand tracking-loss grace covers PICO dropout gaps (~0.45 s)")
	var flags := PackedInt64Array()
	flags.resize(26)
	_check(HandPoseEngineScript._validate_joint_tracking(flags), "Unknown (zero) joint flags keep the hand valid")
	flags[XRHandTracker.HAND_JOINT_PALM] = XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	flags[XRHandTracker.HAND_JOINT_WRIST] = XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_VALID
	_check(HandPoseEngineScript._validate_joint_tracking(flags), "Palm position tracked keeps hand valid even if wrist flags lack position")
	flags[XRHandTracker.HAND_JOINT_PALM] = XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_VALID
	_check(not HandPoseEngineScript._validate_joint_tracking(flags), "Both wrist and palm explicitly lacking position flags reports tracking loss")
	flags[XRHandTracker.HAND_JOINT_WRIST] = XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID
	_check(HandPoseEngineScript._validate_joint_tracking(flags), "Wrist position valid alone keeps hand valid")
	# Rest-zone engagement + hysteresis (reaching bottom chrome must stay active).
	var head := Vector3(0.0, 1.6, 0.0)
	var fwd := Vector3(0.0, 0.0, -1.0)
	var low_hysteresis := Vector3(0.15, 1.14, -0.35) # 0.46 m drop: between exit 0.40 and enter 0.48
	_check(not XRManagerScript.evaluate_hand_rest_zone(low_hysteresis, head, fwd, false, false, false), "Hand 0.46 m below head does not enter rest freshly")
	_check(XRManagerScript.evaluate_hand_rest_zone(low_hysteresis, head, fwd, false, true, false), "Hand 0.46 m below head stays resting through exit hysteresis")
	_check(not XRManagerScript.evaluate_hand_rest_zone(Vector3(0.15, 1.22, -0.35), head, fwd, false, true, false), "Rest exits once the palm rises past hysteresis")
	_check(not XRManagerScript.evaluate_hand_rest_zone(Vector3(0.15, 1.00, -0.35), head, fwd, false, false, true), "Engaged/pointing hand reaching low is never rest")
	_check(XRManagerScript.evaluate_hand_rest_zone(Vector3(0.15, 0.70, -0.35), head, fwd, false, false, true), "Far lowered hand is rest even when engaged")
	_check(XRManagerScript.evaluate_hand_rest_zone(Vector3(0.15, 1.15, 0.35), head, fwd, false, false, true), "Hand far behind the head is rest even when engaged")
	var mgr_probe = XRManagerScript.new()
	var hand_diag: Dictionary = mgr_probe.call("get_hand_tracking_diagnostics", 1)
	_check(hand_diag.has("raw_mode") and hand_diag.has("pointer_armed") and hand_diag.has("tracking_grace_active"), "XRManager.get_hand_tracking_diagnostics exposes expected keys")
	mgr_probe.free()
	# Every explicit scan entry switches the invisible occlusion mode to wireframe.
	var mgr: Node3D = PicoSpatialMeshManagerScript.new()
	mgr.name = "UnitMeshVisibilityManager"
	root.add_child(mgr)
	mgr.call("set_demo_mode", true)
	mgr.call("set_visual_mode", 0)
	mgr.call("start_quick_scan", 1.0)
	_check(int((mgr.call("get_stats") as Dictionary).get("visual_mode", -1)) == 3, "start_quick_scan switches occlusion to visible wireframe")
	mgr.call("set_visual_mode", 0)
	mgr.call("resume_scanning")
	_check(int((mgr.call("get_stats") as Dictionary).get("visual_mode", -1)) == 3, "resume_scanning switches occlusion to visible wireframe")
	root.remove_child(mgr)
	mgr.free()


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
	_check(l_actions.has("sensor_lab") and l_actions.has("mic_mute") and l_actions.has("agent_studio") and l_actions.has("toggle_mr") and l_actions.has("desktop") and l_actions.has("recenter") and l_actions.has("spawn_note") and l_actions.has("spotlight"), "Left hand 4x2 Aeri dock exposes one-tap Sensor Lab and quick actions")
	_check(l_actions.size() == 8, "Left hand Aeri dock defaults to 8 actions")
	var l_grid: GridContainer = lmenu.get("_row") as GridContainer
	_check(l_grid != null and l_grid.columns == 4, "Left hand default 8-action dock uses a 4x2 grid")
	var l_sensor_btn: Button = lmenu.call("get_action_button", "sensor_lab") as Button
	_check(l_sensor_btn != null and l_sensor_btn.text == "Sensor Lab", "Left hand dock exposes a labeled Sensor Lab button")
	if l_sensor_btn != null:
		var plain_bg: Color = (l_sensor_btn.get_theme_stylebox("normal") as StyleBoxFlat).bg_color if l_sensor_btn.get_theme_stylebox("normal") is StyleBoxFlat else Color(0, 0, 0, 0)
		lmenu.call("set_sensor_lab_open", true)
		var open_bg: Color = (l_sensor_btn.get_theme_stylebox("normal") as StyleBoxFlat).bg_color if l_sensor_btn.get_theme_stylebox("normal") is StyleBoxFlat else Color(0, 0, 0, 0)
		_check(open_bg.r > 0.9 and open_bg.g > 0.9 and open_bg != plain_bg, "Left hand Sensor Lab pill highlights while open")
		lmenu.call("set_sensor_lab_open", false)
	lmenu.call("rebuild_from_actions", ["menu", "spotlight"])
	var l_custom: Array = lmenu.call("get_actions")
	_check(l_custom.has("menu") and l_custom.has("spotlight"), "Left hand dock still supports custom menu/spotlight config")
	_check(l_grid != null and l_grid.columns == 3, "Compact custom left hand dock uses 3 columns")
	lmenu.call("rebuild_from_actions", ["mic_mute", "agent_studio", "toggle_mr", "desktop", "recenter", "spawn_note"])
	lmenu.call("set_mic_muted", true)
	var mic_btn: Button = lmenu.call("get_action_button", "mic_mute") as Button
	_check(mic_btn != null and mic_btn.text.contains("Off"), "Left hand Mic IA pill updates visual state when muted")
	lmenu.queue_free()

	var rmenu := HandGaugeMenuScript.new() as Node3D
	root.add_child(rmenu)
	rmenu.call("bind_action_history", hist)
	await process_frame
	await process_frame
	_check(rmenu.has_signal("undo_requested") and rmenu.has_signal("redo_requested"), "Right hand dock exposes undo/redo signals without dials")
	_check(rmenu.has_signal("menu_requested") and rmenu.has_signal("spotlight_requested"), "Right hand dock exposes Apps Menu and Spotlight launch signals")
	_check(rmenu.call("get_active_gauge_keys").is_empty(), "Right hand dock has zero radial dials")
	var r_poke := {"menu": false, "spotlight": false, "sensor_lab": false}
	rmenu.connect("menu_requested", func() -> void: r_poke["menu"] = true)
	rmenu.connect("spotlight_requested", func() -> void: r_poke["spotlight"] = true)
	rmenu.connect("sensor_lab_requested", func() -> void: r_poke["sensor_lab"] = true)
	var r_menu_btn: Button = rmenu.get("_menu_btn") as Button
	var r_spot_btn: Button = rmenu.get("_spotlight_btn") as Button
	var r_sensor_btn: Button = rmenu.call("get_sensor_lab_button") as Button
	_check(r_sensor_btn != null and r_sensor_btn == rmenu.get("_sensor_btn") and r_sensor_btn.text.contains("Sensor Lab"), "Right hand dock exposes a one-tap Sensor Lab button")
	if r_menu_btn != null:
		var m_px: Vector2 = r_menu_btn.get_global_rect().get_center()
		_check(rmenu.call("_button_at_pixel", m_px) == r_menu_btn, "Right hand _button_at_pixel resolves Apps button")
		rmenu.call("_trigger_poke_at_pixel", m_px, 0)
	if r_spot_btn != null:
		var s_px: Vector2 = r_spot_btn.get_global_rect().get_center()
		_check(rmenu.call("_button_at_pixel", s_px) == r_spot_btn, "Right hand _button_at_pixel resolves Spotlight button")
		rmenu.call("_trigger_poke_at_pixel", s_px, 0)
	if r_sensor_btn != null:
		var lab_px: Vector2 = r_sensor_btn.get_global_rect().get_center()
		_check(rmenu.call("_button_at_pixel", lab_px) == r_sensor_btn, "Right hand _button_at_pixel resolves Sensor Lab button")
		rmenu.call("_trigger_poke_at_pixel", lab_px, 0)
	_check(bool(r_poke["menu"]) and bool(r_poke["spotlight"]) and bool(r_poke["sensor_lab"]), "Right hand poke triggers Apps, Spotlight and Sensor Lab signals")
	if r_sensor_btn != null:
		rmenu.call("set_sensor_lab_open", true)
		var lab_active_style: StyleBoxFlat = r_sensor_btn.get_theme_stylebox("normal") as StyleBoxFlat
		_check(lab_active_style != null and lab_active_style.bg_color.r > 0.9 and lab_active_style.bg_color.g > 0.9, "Right hand Sensor Lab button shows active state")
		rmenu.call("set_sensor_lab_open", false)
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
	var spot_scroll: ScrollContainer = spot.get("_results_scroll") as ScrollContainer
	_check(spot_scroll != null and spot_scroll.follow_focus, "Spotlight results scroll follows keyboard/gaze focus")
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
	var all_objs_v: Variant = reg.call("get_all_objects")
	_check(all_objs_v is Array and (all_objs_v as Array).size() == 1, "SpatialSceneGraphRegistry.get_all_objects lists registered objects")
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
	for stow_action in ["stow", "dock_to_shelf", "unstow", "undock_from_shelf"]:
		var stow_verdict: Dictionary = gate.call("assess", "spatial_act", {"action": stow_action}, {})
		_check(String(stow_verdict.get("verdict", "")) == "allow" and float(stow_verdict.get("risk", 1.0)) <= 0.10, "SafetyGate allows reversible shelf action '%s' at low risk" % stow_action)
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
	term_w.call("submit_command", "ls")
	_check(String(term_w.call("get_output_text")).contains("OpenCode sin conexión"), "Terminal shows explicit offline feedback when no client is bound")
	var map_html: String = MapLibreWindowScript.build_maplibre_html(-34.6037, -58.3816, 15.2, 55.0, "liberty")
	_check(map_html.contains("maplibre-gl") and map_html.contains("tiles.openfreemap.org/styles/liberty"), "SpatialMapLibreWindow generates real MapLibre GL 3D vector HTML")
	_check(map_html.contains("spatialMapHandleGesture") and not map_html.contains("NavigationControl"), "SpatialMapLibreWindow uses gesture map without duplicate NavigationControl")
	var MapGestureCtlScript := load("res://scripts/ui/project/map_gesture_controller.gd") as GDScript
	var gesture_ctl: RefCounted = MapGestureCtlScript.new()
	gesture_ctl.call("begin_two_hand", Vector2(0.0, 0.0), Vector2(100.0, 0.0))
	var spread: Dictionary = gesture_ctl.call("update_two_hand", Vector2(-50.0, 0.0), Vector2(150.0, 0.0))
	_check(absf(float(spread.get("zoom", 0.0)) - 1.0) < 0.05, "MapGestureController two-hand spread zooms in")
	gesture_ctl.call("begin_two_hand", Vector2(0.0, 0.0), Vector2(100.0, 0.0))
	var twist: Dictionary = gesture_ctl.call("update_two_hand", Vector2(0.0, 0.0), Vector2(0.0, 100.0))
	_check(float(twist.get("pitch_deg", 0.0)) > 1.0, "MapGestureController two-hand rotation tilts pitch")
	gesture_ctl.call("begin_two_hand", Vector2(100.0, 0.0), Vector2(100.0, 100.0))
	var spread_tiny: Dictionary = gesture_ctl.call("update_two_hand", Vector2(100.0, 0.0), Vector2(100.0, 101.0))
	_check(absf(float(spread_tiny.get("zoom", 0.0))) < 0.0001, "MapGestureController zoom deadzone ignores jitter")
	var ProjectMapViewScript := load("res://scripts/ui/project/project_maplibre_map.gd") as GDScript
	var map_view: Control = ProjectMapViewScript.new() as Control
	map_view.size = Vector2(640.0, 640.0)
	root.add_child(map_view)
	map_view.call("configure", {"geojson": {"type": "FeatureCollection", "features": []}, "locals": [], "style_urls": {}}, "villa crespo", "nuestra")
	var cam_before: Dictionary = map_view.call("get_camera_state")
	map_view.call("handle_map_gesture", {"pan": Vector2(120.0, 0.0), "phase": "begin"})
	map_view.call("handle_map_gesture", {"phase": "end"})
	var cam_pan: Dictionary = map_view.call("get_camera_state")
	_check(absf(float(cam_pan.get("lon", 0.0)) - float(cam_before.get("lon", 0.0))) > 0.0001, "ProjectMapLibreView handle_map_gesture pans camera")
	map_view.call("handle_map_gesture", {"zoom": 1.25})
	map_view.call("handle_map_gesture", {"pitch": 24.0})
	var cam_zoom_pitch: Dictionary = map_view.call("get_camera_state")
	_check(float(cam_zoom_pitch.get("zoom", 0.0)) > float(cam_before.get("zoom", 0.0)) + 1.2 and absf(float(cam_zoom_pitch.get("pitch", 0.0)) - 46.0) < 0.1, "ProjectMapLibreView handle_map_gesture applies zoom and pitch")
	map_view.call("handle_map_gesture", {"reset_pitch": true})
	var cam_reset: Dictionary = map_view.call("get_camera_state")
	_check(is_zero_approx(float(cam_reset.get("pitch", 1.0))), "ProjectMapLibreView handle_map_gesture resets pitch")
	map_view.queue_free()
	studio.queue_free()
	files_w.queue_free()
	diff_w.queue_free()
	term_w.queue_free()


func _test_native_project_workspace() -> void:
	var test_user_root := "user://spatial_unit_test_projects_tmp"
	var abs_test_root: String = ProjectSettings.globalize_path(test_user_root)
	_rm_tree_abs(abs_test_root)
	var store: RefCounted = ProjectStoreScript.new("res://projects", test_user_root)
	_check(ProjectStoreScript.is_valid_project_id("caba-locales") and not ProjectStoreScript.is_valid_project_id("../evil"), "ProjectStore validates project ids")
	var listed: Array = store.call("list_projects")
	_check(listed.size() >= 1, "ProjectStore lists seed projects")
	var res: Dictionary = store.call("load_project", "caba-locales")
	_check(bool(res.get("ok", false)), "ProjectStore loads seeded caba-locales project")
	var project: Dictionary = res.get("project", {}) as Dictionary
	_check(String(project.get("schema", "")) == ProjectStoreScript.SCHEMA, "Project manifest uses spatial-workspace/v1 schema")
	var loaded_sources: Dictionary = store.call("load_project_data", project)
	_check(loaded_sources.has("barrios"), "Project data source extracts full-data from explorer HTML")
	var data: Dictionary = {}
	if loaded_sources.get("barrios", null) is Dictionary:
		data = loaded_sources["barrios"] as Dictionary
	var barrios: Array = []
	if data.get("barrios", null) is Array:
		barrios = data["barrios"] as Array
	_check(barrios.size() == 48, "Project full-data contains 48 barrios")
	var models: Dictionary = ProjectDataScript.models_dict(data)
	_check(models.size() == 7, "Project full-data contains 7 business models")
	var vc: Dictionary = ProjectDataScript.find_barrio(data, "villa crespo")
	_check(int(vc.get("sn", 0)) == 87 and int(vc.get("cnt", 0)) == 31, "Villa Crespo has score 87 and 31 locales")
	_check(int(ProjectDataScript.stats(data).get("kept", 0)) == 254, "Project stats kept=254 locales")
	var html: String = String(store.call("read_asset_text", "caba-locales", "assets/caba_48_barrios_oportunidades.html"))
	_check(ProjectStoreScript.extract_full_data(html).has("barrios"), "extract_full_data parses embedded script JSON")
	_check(not ProjectStoreScript.is_safe_relative_path("../evil") and not ProjectStoreScript.is_safe_relative_path("C:/x"), "ProjectStore rejects unsafe asset paths")
	_check(ProjectStoreScript.is_safe_relative_path("assets/x.html"), "ProjectStore accepts relative asset paths")
	var photo_bytes: PackedByteArray = store.call("read_asset_bytes", "caba-locales", "assets/cdp-3756-01.photo")
	_check(photo_bytes.size() > 1000, "ProjectStore reads seeded local photo bytes")
	var sel: Dictionary = {}
	if project.get("selection", null) is Dictionary:
		sel = project["selection"] as Dictionary
	sel["barrio_key"] = "belgrano"
	project["selection"] = sel
	var save_res: Dictionary = store.call("save_project", project)
	_check(bool(save_res.get("ok", false)), "ProjectStore saves manifest atomically")
	var reloaded: Dictionary = store.call("load_project", "caba-locales")
	var reloaded_key: String = ""
	if bool(reloaded.get("ok", false)):
		var rp: Dictionary = reloaded.get("project", {}) as Dictionary
		if rp.get("selection", null) is Dictionary:
			reloaded_key = String((rp["selection"] as Dictionary).get("barrio_key", ""))
	_check(reloaded_key == "belgrano", "ProjectStore roundtrips selection")
	# Simulate an older seed revision (missing gallery/web assets) and verify
	# ensure_seeded upgrades the manifest while preserving the selection.
	var old_project: Dictionary = project.duplicate(true)
	old_project["revision"] = 1
	var old_items: Array = []
	for item_v in (old_project.get("items", []) as Array):
		if item_v is Dictionary and String((item_v as Dictionary).get("id", "")) != "gallery_tabs":
			old_items.append(item_v)
	old_project["items"] = old_items
	var old_manifest_path: String = String(store.call("user_dir", "caba-locales")).path_join("workspace.spatial.json")
	var old_f := FileAccess.open(old_manifest_path, FileAccess.WRITE)
	if old_f != null:
		old_f.store_string(JSON.stringify(old_project, "  "))
		old_f.close()
	var stale_asset_path: String = String(store.call("user_dir", "caba-locales")).path_join("assets").path_join("map_style_nuestra.json")
	var stale_f := FileAccess.open(stale_asset_path, FileAccess.WRITE)
	if stale_f != null:
		stale_f.store_string("{\"stale\":true}")
		stale_f.close()
	var migrated_res: Dictionary = store.call("load_project", "caba-locales")
	var migrated: Dictionary = migrated_res.get("project", {}) as Dictionary
	var migrated_has_gallery: bool = false
	for item_v in (migrated.get("items", []) as Array):
		if item_v is Dictionary and String((item_v as Dictionary).get("id", "")) == "gallery_tabs":
			migrated_has_gallery = true
	var migrated_sel: String = String((migrated.get("selection", {}) as Dictionary).get("barrio_key", "")) if migrated.get("selection", null) is Dictionary else ""
	var seed_revision: int = int(project.get("revision", 0))
	_check(bool(migrated_res.get("ok", false)) and seed_revision >= 3 and int(migrated.get("revision", 0)) == seed_revision and migrated_sel == "belgrano" and migrated_has_gallery, "ProjectStore upgrades older seed revisions preserving selection")
	var refreshed_style: String = FileAccess.get_file_as_string(stale_asset_path)
	_check(not refreshed_style.contains("stale") and refreshed_style.contains("caba-barrios-fill"), "ProjectStore refreshes bundled assets on seed revision upgrade")
	var poly: PackedVector2Array = ProjectDataScript.parse_svg_polygon("M0,0L10,0L10,10L0,10Z")
	_check(poly.size() == 4, "SVG polygon parser parses M/L/Z paths")
	_check(ProjectDataScript.fold_text("Núñez") == "nunez" and ProjectDataScript.fold_text("Villa Crespo") == "villa crespo", "ProjectData folds Spanish accents")
	_check(ProjectDataScript.score_color(87).is_equal_approx(Color.from_string("#15803d", Color.WHITE)), "ProjectData score ramp matches explorer")

	var map: Control = CabaMapScript.new() as Control
	map.size = Vector2(480.0, 480.0)
	root.add_child(map)
	map.call("configure", data, "nuestra")
	_check(int(map.call("get_barrio_count")) == 48, "CabaBarriosMap configures all 48 barrios")
	_check(int(map.call("get_clipped_polygon_count")) > 40, "CabaBarriosMap clips polygons to circular disc")
	map.call("set_selected", "villa crespo")
	var vc_px_v: Variant = map.call("map_to_local", Vector2(239.7, 204.9))
	var vc_hit: String = ""
	if vc_px_v is Vector2:
		vc_hit = String(map.call("hit_test", vc_px_v))
	_check(vc_hit == "villa crespo", "CabaBarriosMap hit-test finds Villa Crespo centroid (got %s)" % vc_hit)
	map.queue_free()

	var map_panel: Control = ProjectMapPanelScript.new() as Control
	map_panel.call("configure", data, "villa crespo", {"title": "Mapa prueba"})
	map_panel.size = Vector2(680.0, 680.0)
	root.add_child(map_panel)
	_check(String(map_panel.call("get_selected_barrio")) == "villa crespo", "ProjectMapPanel builds with selected barrio")
	map_panel.call("set_selected_barrio", "belgrano")
	_check(String(map_panel.call("get_selected_barrio")) == "belgrano", "ProjectMapPanel updates selection")
	map_panel.queue_free()

	var dyn_cfg: Dictionary = {}
	var listing_cfg: Dictionary = {}
	var chat_cfg: Dictionary = {}
	var doc_cfg: Dictionary = {}
	for item_v in (project.get("items", []) as Array):
		if not (item_v is Dictionary):
			continue
		var item: Dictionary = item_v as Dictionary
		var iid: String = String(item.get("id", ""))
		var cfg_d: Dictionary = item.get("data", {}) as Dictionary if item.get("data", null) is Dictionary else {}
		match iid:
			"dynui_insights":
				dyn_cfg = cfg_d
			"listing_cdp":
				listing_cfg = cfg_d
			"chat_inmo":
				chat_cfg = cfg_d
			"doc_hab":
				doc_cfg = cfg_d

	var insights: Control = ProjectInsightsPanelScript.new() as Control
	insights.call("configure", data, "villa crespo", dyn_cfg)
	insights.size = Vector2(520.0, 520.0)
	root.add_child(insights)
	_check(String(insights.call("get_selected_barrio")) == "villa crespo", "ProjectInsightsPanel builds native DynUI")
	insights.call("set_selected_barrio", "almagro")
	_check(String(insights.call("get_selected_barrio")) == "almagro", "ProjectInsightsPanel follows selection")
	insights.queue_free()

	var listing: Control = ProjectListingPanelScript.new() as Control
	listing.call("configure", listing_cfg)
	listing.size = Vector2(440.0, 340.0)
	root.add_child(listing)
	_check(listing.get_child_count() > 0 and int(listing.call("get_loaded_photo_count")) == 0, "ProjectListingPanel builds without a texture loader")
	listing.queue_free()

	var chat: Control = ProjectChatPanelScript.new() as Control
	chat.call("configure", chat_cfg)
	chat.size = Vector2(420.0, 270.0)
	root.add_child(chat)
	_check(int(chat.call("get_message_count")) == 3, "ProjectChatPanel loads manifest messages")
	var chat_sent := {"n": 0}
	chat.connect("message_added", func(_role: String, _text: String) -> void: chat_sent["n"] += 1)
	chat.call("send_message", "me", "¿Hay expensas?")
	_check(int(chat.call("get_message_count")) == 4 and int(chat_sent["n"]) == 1, "ProjectChatPanel appends and emits new messages")
	chat.queue_free()

	var doc: Control = ProjectDocPanelScript.new() as Control
	doc.call("configure", doc_cfg)
	doc.size = Vector2(420.0, 260.0)
	root.add_child(doc)
	_check(doc.get_child_count() > 0, "ProjectDocPanel builds habilitación checklist")
	doc.queue_free()

	var idea_def: Dictionary = project.get("idea_map", {}) as Dictionary
	var idea: Node3D = ProjectIdeaMapScript.new() as Node3D
	root.add_child(idea)
	idea.call("configure", idea_def, data, "villa crespo")
	_check(int(idea.call("get_node_count")) == 5, "ProjectIdeaMap3D builds nodes from manifest")
	var local_targets: Array = []
	var lt_v: Variant = idea.call("get_node_targets", "n_local")
	if lt_v is Array:
		local_targets = lt_v as Array
	_check(local_targets.has("listing_cdp"), "Idea Map node targets resolve item ids")
	idea.call("set_locked_node", "n_local")
	_check(String(idea.call("get_active_tether_node")) == "n_local", "Idea Map locked node stays active for tethers")
	idea.call("set_locked_node", "")
	_check(String(idea.call("get_active_tether_node")) == "", "Idea Map releases locked node")
	idea.queue_free()

	var segs: PackedVector3Array = ProjectTetherScript.build_dashed_segments(Vector3.ZERO, Vector3(0.0, 0.1, -0.2), Vector3(0.3, 0.0, -0.8), 0.04, 0.02, 60)
	_check(segs.size() > 0 and segs.size() % 2 == 0, "Tether layer builds dashed line pairs")
	var tether: Node3D = ProjectTetherScript.new() as Node3D
	root.add_child(tether)
	tether.call("show_tethers", Vector3(0.0, 1.8, -1.3), [Vector3(0.8, 1.6, -1.1), Vector3(-0.6, 1.0, -1.1)])
	_check(bool(tether.call("is_showing")) and int(tether.call("get_active_target_count")) == 2, "Tether layer shows only active target tethers")
	tether.call("clear_tethers")
	_check(not bool(tether.call("is_showing")), "Tether layer clears when no node is hovered or locked")
	tether.queue_free()

	var gate: RefCounted = SafetyGateScript.new()
	gate.call("set_mode_name", "drive")
	_check(String(gate.call("assess", "project_get_state", {}, {}).get("verdict", "")) == "allow", "SafetyGate allows project_get_state read-only")
	_check(String(gate.call("assess", "project_select_barrio", {"barrio_key": "belgrano"}, {}).get("verdict", "")) == "allow", "SafetyGate allows reversible project_select_barrio")

	_rm_tree_abs(abs_test_root)


func _rm_tree_abs(abs_path: String) -> void:
	var dir := DirAccess.open(abs_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var p: String = abs_path.path_join(entry)
			if dir.current_is_dir():
				_rm_tree_abs(p)
			else:
				DirAccess.remove_absolute(p)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_path)


func _test_aim_drag_and_aeri_regressions() -> void:
	# 1. XRHandAimStabilizer: frame 1 never parks; stationary pinch latches; moving hand >= 1.6 cm unlatches.
	var stab := HandAimStabilizerScript.new()
	stab.stabilize_aim(1, Vector3(0.1, 1.4, -0.4), Vector3(0.0, 0.0, -1.0), false, 0.10, 0.016, false)
	_check(not bool((stab.get("_parked") as Array)[1]), "AimStabilizer frame 1 must not park stillness")
	var l1: Dictionary = stab.stabilize_aim(1, Vector3(0.1, 1.4, -0.4), Vector3(0.0, -0.4, -0.9).normalized(), true, 0.015, 0.016, false)
	_check(bool(l1.get("latched", false)), "AimStabilizer stationary pinch stays latched")
	var l2: Dictionary = stab.stabilize_aim(1, Vector3(0.18, 1.4, -0.4), Vector3(0.2, 0.0, -0.98).normalized(), true, 0.015, 0.016, false)
	_check(not bool(l2.get("latched", true)), "AimStabilizer unlatches when hand translates >= 6 cm for drag")

	# 2. HandPoseEngine._validate_joint_tracking: tolerant with unknown (0)
	# flags and single joint flag drops, but both wrist+palm lacking any position
	# flag is a real tracking loss. Empty array stays valid for synthetic tests.
	var PoseEngine := load("res://scripts/xr/hand_pose_engine.gd")
	var zero_flags := PackedInt64Array()
	zero_flags.resize(26)
	_check(bool(PoseEngine.call("_validate_joint_tracking", zero_flags)), "HandPoseEngine treats unknown (zero) flags as valid")
	_check(bool(PoseEngine.call("_validate_joint_tracking", PackedInt64Array())), "HandPoseEngine allows empty joint_flags for synthetic tests")
	# Pinch self-occlusion: wrist/palm tracked while both fingertips lose their
	# tracking flags must NOT cancel the hand or drop a held drag/click.
	var pinch_flags := PackedInt64Array()
	pinch_flags.resize(26)
	for j in range(26):
		pinch_flags[j] = 0
	pinch_flags[XRHandTracker.HAND_JOINT_WRIST] = XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	pinch_flags[XRHandTracker.HAND_JOINT_PALM] = XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	_check(bool(PoseEngine.call("_validate_joint_tracking", pinch_flags)), "HandPoseEngine keeps hand valid when fingertips lose tracking flags during pinch")
	pinch_flags[XRHandTracker.HAND_JOINT_PALM] = XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID
	_check(bool(PoseEngine.call("_validate_joint_tracking", pinch_flags)), "HandPoseEngine accepts POSITION_VALID-only palm during pinch")
	pinch_flags[XRHandTracker.HAND_JOINT_PALM] = XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_VALID
	_check(bool(PoseEngine.call("_validate_joint_tracking", pinch_flags)), "HandPoseEngine tolerates one core joint losing position flags")
	pinch_flags[XRHandTracker.HAND_JOINT_WRIST] = XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_VALID
	_check(not bool(PoseEngine.call("_validate_joint_tracking", pinch_flags)), "HandPoseEngine reports loss when both wrist and palm lack position flags")

	# 3. SpatialWindow3D + all 4 T3 windows expose shared pinch+grip drag helper.
	for sp_path in [
		"res://scripts/ui/agent_studio_window.gd",
		"res://scripts/ui/spatial_files_window.gd",
		"res://scripts/ui/spatial_diff_window.gd",
		"res://scripts/ui/spatial_terminal_window.gd",
	]:
		var s := load(sp_path) as GDScript
		var w := s.new() as Node3D
		_check(w.has_method("update_chrome_and_window_drag"), "%s exposes shared pinch+grip window drag" % sp_path.get_file())
		w.free()

	# 4. SpatialPanel3D creates per-instance QuadMesh, resizes BoxShape3D, and bakes scale without pop.
	var panel_scene := load("res://scenes/ui/spatial_panel_3d.tscn") as PackedScene
	var p1 := panel_scene.instantiate() as Node3D
	var p2 := panel_scene.instantiate() as Node3D
	p1.set("panel_size", Vector2(0.62, 0.40))
	p2.set("panel_size", Vector2(1.20, 0.72))
	root.add_child(p1)
	root.add_child(p2)
	var m1 := (p1.get_node("Surface") as MeshInstance3D).mesh as QuadMesh
	var m2 := (p2.get_node("Surface") as MeshInstance3D).mesh as QuadMesh
	var c1 := (p1.get_node("Collider").get_child(0) as CollisionShape3D).shape as BoxShape3D
	var c2 := (p2.get_node("Collider").get_child(0) as CollisionShape3D).shape as BoxShape3D
	_check(m1 != m2 and is_equal_approx(m1.size.x, 0.62) and is_equal_approx(m2.size.x, 1.20), "SpatialPanel3D duplicates QuadMesh per instance")
	_check(c1 != c2 and is_equal_approx(c1.size.x, 0.62) and is_equal_approx(c2.size.x, 1.20), "SpatialPanel3D resizes BoxShape3D per instance")
	p1.set("_user_scale_mult", 1.0)
	p1.set("_dynamic_scale_mult", 1.25)
	p1.call("_apply_total_scale")
	p1.call("_restore_user_scale_after_drag")
	_check(is_equal_approx(p1.scale.x, 1.25) and is_equal_approx(float(p1.get("_user_scale_mult")), 1.25) and is_equal_approx(float(p1.get("_dynamic_scale_mult")), 1.0), "SpatialPanel3D release bakes dynamic scale with zero pop")
	var map_html_res := _read_text_file("res://projects/caba-locales.spatialworkspace/assets/web/map.html")
	var map_html_and := _read_text_file("res://android/build/src/main/assets/projects/caba-locales.spatialworkspace/assets/web/map.html")
	_check(map_html_res.contains("spatialMapHandleGesture") and map_html_and.contains("spatialMapHandleGesture"), "Seeded & Android map.html expose spatialMapHandleGesture")
	p1.queue_free()
	p2.queue_free()

	# 5. SpatialMapLibreWindow preserves preconfigured size.
	var MapLibreScript := load("res://scripts/ui/spatial_maplibre_window.gd") as GDScript
	var ml := MapLibreScript.new() as Node3D
	_check(bool(ml.get("respect_preconfigured_size")), "SpatialMapLibreWindow sets respect_preconfigured_size=true")
	ml.free()

	# 6. VisionOSTheme Aeri tokens and helpers.
	var ThemeS := load("res://scripts/ui/visionos_theme.gd")
	_check(ThemeS.BG_OBSIDIAN.r < 0.08 and ThemeS.ACCENT_PRIMARY.r > 0.95, "VisionOSTheme exposes Aeri obsidian & #FF3048 accent tokens")
	_check(ThemeS.call("make_primary_pill_style") is StyleBoxFlat and ThemeS.call("make_chip_style", true) is StyleBoxFlat, "VisionOSTheme Aeri pill/chip helpers return StyleBoxFlat")

	# 7. SafetyGate allows read-only xr_test_* in guide, dry_run, and drive modes.
	var gate: RefCounted = SafetyGateScript.new()
	for m_name in ["guide", "dry_run", "drive"]:
		gate.call("set_mode_name", m_name)
		for t_name in ["xr_test_capture", "xr_test_scene_dump", "xr_test_telemetry"]:
			_check(String(gate.call("assess", t_name, {}, {}).get("verdict", "")) == "allow", "SafetyGate allows %s in %s mode" % [t_name, m_name])


func _test_hover_dwell_progressive_disclosure() -> void:
	HoverDwellScript.clear_active_dwell_for_tests()
	var d1 = HoverDwellScript.new()
	var d2 = HoverDwellScript.new()

	# 1. Rest -> brief hover (0.25s) -> prolonged dwell (8.0s).
	_check(d1.get_state_name() == "rest" and not d1.is_detail_expanded(), "HoverDwell starts in rest")
	d1.set_hovering(true, Vector2(200.0, 200.0))
	d1.step(0.10, Vector2(200.0, 200.0))
	_check(d1.get_state_name() == "rest" and not d1.is_brief_hover_active(), "HoverDwell stays rest before 0.25s")
	d1.step(0.20, Vector2(205.0, 200.0))
	_check(d1.get_state_name() == "brief_hover" and d1.is_brief_hover_active() and not d1.is_detail_expanded(), "HoverDwell enters brief_hover at 0.25s without expanding detail")
	d1.step(7.20, Vector2(250.0, 240.0))
	_check(d1.get_state_name() == "brief_hover" and not d1.is_detail_expanded(), "HoverDwell stays brief_hover before 8.0s and tolerates <= 120px jitter")
	d1.step(0.60, Vector2(260.0, 240.0))
	_check(d1.get_state_name() == "prolonged_dwell" and d1.is_detail_expanded(), "HoverDwell expands detail at 8.0s")

	# 2. Pointer move > 120px cancels prolonged dwell back to brief_hover.
	var cancel_reasons: Array[String] = []
	d1.detail_expanded_changed.connect(func(_exp: bool, reason: String) -> void: cancel_reasons.append(reason))
	d1.step(0.05, Vector2(400.0, 200.0))
	_check(d1.get_state_name() == "brief_hover" and not d1.is_detail_expanded() and cancel_reasons.has("move_cancel"), "HoverDwell cancels on >120px move")

	# 3. Single active dwell exclusion (preemption).
	d1.set_detail_delay_sec(3.0)
	_check(is_equal_approx(d1.get_detail_delay_sec(), 5.0), "HoverDwell clamps min delay to 5.0s")
	d1.set_detail_delay_sec(15.0)
	_check(is_equal_approx(d1.get_detail_delay_sec(), 10.0), "HoverDwell clamps max delay to 10.0s")
	d1.set_detail_delay_sec(6.0)
	d1.set_hovering(false)
	d1.set_hovering(true, Vector2(10.0, 10.0))
	d1.step(6.1, Vector2(10.0, 10.0))
	_check(d1.is_detail_expanded(), "HoverDwell honors configured 6.0s delay")
	var preempt_reasons: Array[String] = []
	d1.detail_expanded_changed.connect(func(_exp: bool, reason: String) -> void: preempt_reasons.append(reason))
	d2.set_hovering(true, Vector2(10.0, 10.0))
	d2.step(8.1, Vector2(10.0, 10.0))
	_check(d2.is_detail_expanded() and not d1.is_detail_expanded() and preempt_reasons.has("preempted"), "HoverDwell enforces single active dwell across surfaces")

	# 4. Focused toggle survives pointer leave; collapse returns cleanly.
	var toggled: bool = d1.toggle_focused_detail("overflow")
	_check(toggled and d1.get_state_name() == "focused" and not d2.is_detail_expanded(), "Focused toggle expands and preempts")
	d1.set_hovering(false)
	_check(d1.is_detail_expanded() and d1.get_state_name() == "focused", "Focused detail survives pointer leave")
	d1.set_focused_detail(false, "overflow")
	_check(not d1.is_detail_expanded() and d1.get_state_name() == "rest", "Collapsing focused detail returns to rest")

	# 5. Exempt surface (Spotlight) never enters prolonged dwell.
	var exempt_d = HoverDwellScript.new()
	exempt_d.set_exempt(true)
	exempt_d.set_hovering(true, Vector2(10.0, 10.0))
	exempt_d.step(12.0, Vector2(10.0, 10.0))
	_check(exempt_d.get_state_name() == "rest" and not exempt_d.is_detail_expanded(), "Exempt HoverDwell never expands")

	# 6. Settings schema includes hover_dwell_detail_sec (default 8.0, 5..10).
	var spec: Dictionary = SettingsSchemaScript.RULE_SPECS.get("hover_dwell_detail_sec", {}) as Dictionary
	_check(not spec.is_empty() and is_equal_approx(float(spec.get("default", 0.0)), 8.0) and is_equal_approx(float(spec.get("min", 0.0)), 5.0) and is_equal_approx(float(spec.get("max", 0.0)), 10.0), "SettingsSchema exposes hover_dwell_detail_sec 5..10 default 8.0")

	# 7. ProjectInsightsPanel starts in rest and toggles cleanly.
	var sample_data := {"barrios": [{"k": "villa crespo", "n": "Villa Crespo", "sn": 87, "s_all": 18, "s_caja": 16, "s_tren": 18, "s_4v": 16, "cnt": 31, "alq": "$1.2M–$2.5M"}]}
	var insights := ProjectInsightsPanelScript.new() as Control
	insights.call("configure", sample_data, "villa crespo", {"title": "DynUI", "timeline": []})
	root.add_child(insights)
	_check(not bool(insights.call("is_detail_expanded")), "ProjectInsightsPanel starts collapsed in rest state")
	insights.call("set_detail_expanded", true)
	_check(bool(insights.call("is_detail_expanded")) and String(insights.call("get_selected_barrio")) == "villa crespo", "ProjectInsightsPanel expands while preserving selection")
	insights.queue_free()

	# 8. IdeaGraph3D pearl hover shows NO tethers in rest/brief_hover, shows at +8s dwell, and immediate on lock.
	var idea := ProjectIdeaMapScript.new() as Node3D
	idea.call("set_project_nodes", [{"id": "n_local", "label": "Local", "subtitle": "sub", "targets": ["listing_cdp"]}])
	root.add_child(idea)
	idea.call("set_hovered_node_for_test", "n_local")
	_check(String(idea.call("get_active_tether_node")) == "", "IdeaGraph3D hides tethers on immediate hover")
	idea.call("advance_hover_dwell_for_test", 0.3)
	_check(String(idea.call("get_active_tether_node")) == "" and String(idea.call("get_dwell_state")) == "brief_hover", "IdeaGraph3D hides tethers on brief hover")
	idea.call("advance_hover_dwell_for_test", 7.8)
	_check(String(idea.call("get_active_tether_node")) == "n_local" and bool(idea.call("is_hover_dwell_expanded")), "IdeaGraph3D shows tethers after +8s hover dwell")
	idea.call("set_hovered_node_for_test", "")
	_check(String(idea.call("get_active_tether_node")) == "", "IdeaGraph3D hides tethers when hover leaves")
	idea.call("set_locked_node", "n_local")
	_check(String(idea.call("get_active_tether_node")) == "n_local", "IdeaGraph3D keeps immediate tethers on explicit lock")
	idea.queue_free()
	HoverDwellScript.clear_active_dwell_for_tests()


func _read_text_file(res_path: String) -> String:
	var f := FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return ""
	var txt := f.get_as_text()
	f.close()
	return txt


func _test_openxr_extension_compat() -> void:
	_check(bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enabled", false)), "OpenXR spatial entity extension enabled for anchors")
	_check(bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enable_spatial_anchors", false)), "OpenXR spatial anchors enabled")
	_check(bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enable_persistent_anchors", false)), "OpenXR persistent anchors enabled")
	_check(not bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enable_plane_tracking", true)), "PICO OS 5.15.7 guard: core plane tracking stays disabled")
	_check(not bool(ProjectSettings.get_setting("xr/openxr/extensions/spatial_entity/enable_builtin_plane_detection", true)), "PICO OS 5.15.7 guard: builtin plane detection stays disabled")


func _test_browser_mode_wolvic_fixes() -> void:
	# 1. Diagnostics contract + _comp_layer visibility gating.
	var panel := SpatialWebPanel3DScript.new() as Node3D
	panel.set("enable_native_surface", false)
	root.add_child(panel)
	panel.visible = true
	var fake_comp := Node3D.new()
	fake_comp.name = "FakeCompLayer"
	panel.add_child(fake_comp)
	panel.set("_comp_layer", fake_comp)
	panel.set("_native_attached", true)
	panel.call("load_url", "https://github.com/rome-os/rome", "Rome")
	panel.call("_sync_comp_layer_visibility_and_rect")
	_check(fake_comp.visible == true, "Browser _comp_layer visible in URL mode when native attached")
	var diag: Dictionary = panel.call("get_browser_diagnostics")
	for k in ["surface_id", "mode", "url", "native_attached", "comp_layer_visible", "kotlin_state", "kotlin_error", "desktop_frame_ready", "desktop_last_error", "url_editing", "overflow_open"]:
		_check(diag.has(k), "Browser diagnostics exposes key '%s'" % k)
	_check(bool(diag.get("comp_layer_visible", false)) == true, "Diagnostics reports comp_layer_visible=true")

	panel.call("_begin_url_edit")
	_check(fake_comp.visible == false, "Browser _comp_layer hides during URL edit")
	panel.call("_finish_url_edit")
	_check(fake_comp.visible == true, "Browser _comp_layer restores after URL edit")

	var ov: Object = panel.get("_overflow_menu")
	if ov != null and ov.has_method("open"):
		ov.call("open")
		_check(fake_comp.visible == false, "Browser _comp_layer hides while overflow menu is open")
		ov.call("close")
		_check(fake_comp.visible == true, "Browser _comp_layer restores after overflow menu closes")
	_check(ov != null and ov.has_method("has_item") and bool(ov.call("has_item", "stow")), "Web overflow menu exposes 'stow' action")
	var stow_emitted := {"n": 0}
	panel.connect("stow_requested", func() -> void: stow_emitted["n"] += 1)
	if ov != null and ov.has_method("get_item_button"):
		var stow_btn: Button = ov.call("get_item_button", "stow") as Button
		if stow_btn != null:
			stow_btn.pressed.emit()
	_check(int(stow_emitted["n"]) == 1, "Web overflow stow action emits stow_requested")

	panel.call("set_detail_expanded", true, "overflow")
	_check(fake_comp.visible == false, "Browser _comp_layer hides when non-inpage DwellDetailCard opens")
	panel.call("set_detail_expanded", false, "overflow")
	_check(fake_comp.visible == true, "Browser _comp_layer restores when DwellDetailCard closes")

	panel.call("open_pdf", "res://dummy.pdf", "Dummy PDF")
	_check(fake_comp.visible == false, "Browser _comp_layer hides in PDF mode")
	_check(ov != null and ov.has_method("has_item") and bool(ov.call("has_item", "stow")), "PDF overflow menu exposes 'stow' action")
	panel.queue_free()

	# Compact project web surface (560x300) folds header/URL to protect content.
	var compact := SpatialWebPanel3DScript.new() as Node3D
	compact.set("respect_preconfigured_size", true)
	compact.set("panel_size", Vector2(0.56, 0.30))
	compact.set("native_surface_size", Vector2i(560, 300))
	compact.set("enable_native_surface", false)
	root.add_child(compact)
	compact.call("load_html", "<h1>compact</h1>", "Compact")
	var compact_margin := compact.get("_content_margin") as MarginContainer
	var compact_header := compact.get("_header_row") as HBoxContainer
	var compact_url_row := compact.get("_url_row") as HBoxContainer
	_check(compact_margin != null and compact_margin.get_theme_constant("margin_bottom") <= 84, "Compact web panel bottom reserve <= 84 px")
	_check(compact_header != null and not compact_header.visible, "Compact web panel folds header")
	_check(compact_url_row != null and not compact_url_row.visible, "Compact web panel folds URL row")
	compact.queue_free()

	# 2. Static invariants on Kotlin/Java/Manifest/routing fixes.
	var godot_app := _read_text_file("res://android/build/src/main/java/com/godot/game/GodotApp.java")
	_check(godot_app.contains("setActivity(this)"), "GodotApp registers Activity with bridge")
	_check(godot_app.contains("onActivityPause()"), "GodotApp forwards onPause")
	_check(godot_app.contains("onActivityResume()"), "GodotApp forwards onResume")
	_check(godot_app.contains("onActivityDestroy()"), "GodotApp forwards onDestroy")

	var manifest := _read_text_file("res://android/build/src/main/AndroidManifest.xml")
	_check(manifest.contains("android:hardwareAccelerated=\"true\""), "AndroidManifest enables hardwareAccelerated")

	var bridge_kt := _read_text_file("res://addons/spatial_android_surface/SpatialAndroidSurfaceBridge.kt")
	_check(not bridge_kt.contains("if (!flipY)"), "Kotlin bridge no longer blocks VirtualDisplay on flipY")
	_check(bridge_kt.contains("SpatialWebPresentation"), "Kotlin bridge uses SpatialWebPresentation")
	_check(bridge_kt.contains("ACTION_HOVER_MOVE"), "Kotlin bridge forwards hover events")
	_check(bridge_kt.contains("ACTION_CANCEL"), "Kotlin bridge emits ACTION_CANCEL")
	_check(bridge_kt.contains("ACTION_SCROLL"), "Kotlin bridge emits ACTION_SCROLL")
	_check(bridge_kt.contains("onRenderProcessGone"), "Kotlin bridge handles onRenderProcessGone")
	_check(bridge_kt.contains("fun getLastError"), "Kotlin bridge exposes getLastError")
	_check(bridge_kt.contains("fun dispatchTextInputById"), "Kotlin bridge exposes dispatchTextInputById")
	_check(bridge_kt.contains("fun dispatchKeyEventById"), "Kotlin bridge exposes dispatchKeyEventById")

	var agent_rt := _read_text_file("res://scripts/workspace/workspace_agent_runtime.gd")
	_check(agent_rt.contains("\"load_html\", html, title,"), "open_real_browser passes load_html(html, title, base_url) in order")
	var ws_gd := _read_text_file("res://scripts/workspace/workspace.gd")
	_check(ws_gd.contains("open_real_browser"), "workspace routes _on_open_browser_requested to open_real_browser")


func _test_orb_session_parser_and_registry() -> void:
	# --- Orb intent parser (offline, deterministic) -------------------------
	var p_search: Dictionary = OrbParserScript.parse("Buscame modelos 3D en internet")
	_check(String(p_search.get("intent", "")) == "search_3d_models", "Parser: 'Buscame modelos 3D en internet' -> search_3d_models")
	var p_chair: Dictionary = OrbParserScript.parse("Armame una silla en 3D")
	_check(String(p_chair.get("intent", "")) == "create_object_3d", "Parser: 'Armame una silla en 3D' -> create_object_3d")
	var p_table: Dictionary = OrbParserScript.parse("Haceme una mesa")
	_check(String(p_table.get("intent", "")) == "create_object_3d", "Parser: 'Haceme una mesa' -> create_object_3d")
	var p_search_obj: Dictionary = OrbParserScript.parse("Buscame una silla 3D")
	_check(String(p_search_obj.get("intent", "")) == "search_3d_models", "Parser: search verb wins over build for 'Buscame una silla 3D'")
	var p_dale: Dictionary = OrbParserScript.parse("¡Dale!")
	_check(String(p_dale.get("intent", "")) == "confirm", "Parser: '¡Dale!' -> confirm")
	var p_cancel: Dictionary = OrbParserScript.parse("cancelá")
	_check(String(p_cancel.get("intent", "")) == "cancel", "Parser: 'cancelá' -> cancel")
	var p_none: Dictionary = OrbParserScript.parse("mostrame el mapa")
	_check(String(p_none.get("intent", "")) == "none", "Parser: navigation phrase is not hijacked by 3D intents")
	var p_search_count: Dictionary = OrbParserScript.parse("Buscame un modelo 3D en internet")
	_check(int((p_search_count.get("args", {}) as Dictionary).get("count", 3)) == 1, "Parser: 'un modelo' requests one model")

	# --- Session state machine + PendingProposal lifecycle -----------------
	var session: RefCounted = OrbSessionScript.new()
	var sel_changes := {"n": 0}
	session.connect("selection_changed", func(_b: String, _l: String, _s: String) -> void: sel_changes["n"] += 1)
	session.reset("caba-locales", {"barrio_key": "villa crespo", "local_id": "cdp-3756"}, {"revision": 11})
	_check(String(session.get("barrio_key")) == "villa crespo" and String(session.get("local_id")) == "cdp-3756", "Session.reset stores project selection")
	_check(int(session.get("seq")) == 1 and int(sel_changes["n"]) == 1, "Session.reset bumps seq and emits selection_changed")
	var prop_a: Dictionary = session.propose("search_3d_models", {"query": "modelos 3D", "count": 3}, "Buscar 3 modelos 3D abiertos (CC0).", {"title": "Buscar modelos 3D", "origin": "orb_voice"})
	_check(bool(session.has_pending_proposal()) and String(prop_a.get("status", "")) == "pending", "Session.propose creates pending proposal")
	_check(int(prop_a.get("context_seq", -1)) == int(session.get("seq")), "Proposal binds to current context_seq")
	var confirm_a: Dictionary = session.confirm_pending(int(prop_a.get("created_at_ms", 0)) + 10, "voice")
	_check(bool(confirm_a.get("ok", false)) and String((confirm_a.get("proposal", {}) as Dictionary).get("intent", "")) == "search_3d_models", "confirm_pending returns exact intent/args")
	_check(not bool(session.has_pending_proposal()), "confirm_pending clears pending state")
	var confirm_again: Dictionary = session.confirm_pending(-1, "voice")
	_check(not bool(confirm_again.get("ok", true)) and String(confirm_again.get("reason", "")) == "no_pending", "Double confirm is rejected (no double execution)")
	var prop_b: Dictionary = session.propose("create_object_3d", {"description": "silla en 3D"}, "Armar Silla 3D.", {"title": "Crear Silla 3D"})
	_check(bool(session.set_selection("belgrano", "cdp-3756", "voice")), "Session.set_selection changes barrio")
	_check(not bool(session.has_pending_proposal()), "Selection change invalidates pending proposal")
	var stale_confirm: Dictionary = session.confirm_pending(int(prop_b.get("created_at_ms", 0)) + 10, "button")
	_check(not bool(stale_confirm.get("ok", true)) and String(stale_confirm.get("reason", "")) == "no_pending", "Invalidated proposal cannot be confirmed")
	var prop_c: Dictionary = session.propose("search_3d_models", {"query": "silla"}, "Buscar.", {})
	session.set_focus("listing_cdp", "voice")
	_check(bool(session.has_pending_proposal()), "Focus change keeps pending proposal valid")
	var focus_confirm: Dictionary = session.confirm_pending(int(prop_c.get("created_at_ms", 0)) + 10, "button")
	_check(bool(focus_confirm.get("ok", false)) and String((focus_confirm.get("proposal", {}) as Dictionary).get("intent", "")) == "search_3d_models", "Proposal still confirms after focus change")
	var prop_d: Dictionary = session.propose("create_object_3d", {"description": "mesa"}, "Armar Mesa 3D.", {"ttl_sec": 3.0})
	var exp_res: Dictionary = session.expire_if_needed(int(prop_d.get("expires_at_ms", 0)) + 1)
	_check(not bool(exp_res.get("ok", true)) and String((exp_res.get("proposal", {}) as Dictionary).get("status", "")) == "expired", "Proposal expires after ttl")
	var prop_e: Dictionary = session.propose("search_3d_models", {"query": "a"}, "Buscar A.", {})
	var prop_f: Dictionary = session.propose("search_3d_models", {"query": "b"}, "Buscar B.", {})
	_check(String(prop_f.get("id", "")) != String(prop_e.get("id", "")) and String(session.get_pending_proposal().get("args", {}).get("query", "")) == "b", "New proposal supersedes previous one")
	var cancel_res: Dictionary = session.cancel_pending("user", "voice")
	_check(bool(cancel_res.get("ok", false)) and not bool(session.has_pending_proposal()), "cancel_pending clears pending state")
	var packet: Dictionary = session.build_context_packet({"title": "CABA Locales", "selection": {"barrio_name": "Belgrano", "score": 80, "locales": 12, "rent": "$2M"}, "items": [{"id": "listing_cdp", "title": "Website", "type": "web", "open": true}]}, [{"label": "Seleccionar barrio: Belgrano"}])
	var block: String = session.format_context_block(packet)
	_check(block.contains("CONTEXTO_XR") and block.contains("Belgrano") and block.contains("listing_cdp"), "Context packet/block includes selection, focus and items")
	_check(block.length() < 2000, "Context block stays compact (<2000 chars)")

	# --- Action registry ----------------------------------------------------
	for qa in ["recenter", "show_desktop", "scan_room", "toggle_space_mode", "undo", "redo", "new_thread", "toggle_mic_mute", "search_3d_models", "create_3d_chair"]:
		_check(bool((ActionRegistryScript.resolve_quick_action(qa) as Dictionary).get("ok", false)), "ActionRegistry resolves quick action '%s'" % qa)
	_check(not bool((ActionRegistryScript.resolve_quick_action("nope_unknown") as Dictionary).get("ok", true)), "ActionRegistry rejects unknown quick action")
	_check(String(ActionRegistryScript.get_action_for_palm_action("spotlight").get("handler", "")) == "toggle_spotlight", "ActionRegistry maps palm 'spotlight' -> toggle_spotlight")
	_check(String(ActionRegistryScript.get_action_for_intent("confirm").get("quick_action_id", "x")) == "", "ActionRegistry maps confirm intent without quick action")
	_check(bool((ActionRegistryScript.get_action("orb.create_object_3d") as Dictionary).get("needs_confirm_by_voice", false)), "Gen action declares voice confirmation requirement")

	# --- Orb proposal card (3D card UI contract) ---------------------------
	var card: Node3D = OrbCardScript.new() as Node3D
	root.add_child(card)
	await process_frame
	var card_signals := {"confirm": "", "cancel": "", "change": ""}
	card.connect("confirmed", func(pid: String) -> void: card_signals["confirm"] = pid)
	card.connect("cancelled", func(pid: String) -> void: card_signals["cancel"] = pid)
	card.connect("change_requested", func(pid: String) -> void: card_signals["change"] = pid)
	_check(not bool(card.call("is_showing")), "Proposal card starts hidden")
	card.call("show_proposal", {"id": "prop_test_1", "title": "Crear Silla 3D", "summary": "Armar Silla 3D procedural.", "confirm_label": "Dale", "cancel_label": "Cancelar", "change_label": "Elegir objeto"})
	_check(bool(card.call("is_showing")) and String(card.call("get_proposal_id")) == "prop_test_1", "Proposal card shows pending proposal")
	_check(String(card.call("get_summary_text")).contains("Silla 3D"), "Proposal card exposes summary text")
	var btn_ok: Button = card.call("get_confirm_button") as Button
	var btn_cancel: Button = card.call("get_cancel_button") as Button
	var btn_change: Button = card.call("get_change_button") as Button
	_check(btn_ok != null and btn_ok.text == "Dale" and btn_cancel != null and btn_change != null and btn_change.visible, "Proposal card builds Dale/Cancel/Change buttons")
	btn_ok.emit_signal("pressed")
	_check(String(card_signals["confirm"]) == "prop_test_1", "Dale button emits confirmed with proposal id")
	btn_cancel.emit_signal("pressed")
	_check(String(card_signals["cancel"]) == "prop_test_1", "Cancel button emits cancelled with proposal id")
	btn_change.emit_signal("pressed")
	_check(String(card_signals["change"]) == "prop_test_1", "Change button emits change_requested with proposal id")
	card.call("hide_card")
	_check(not bool(card.call("is_showing")), "Proposal card hides cleanly")
	card.queue_free()


func _test_organizer_shelf_contract() -> void:
	var shelf := OrganizerShelfScript.new() as Node3D
	_check(shelf != null, "SpatialOrganizerShelf3D instantiates")
	if shelf == null:
		return
	root.add_child(shelf)
	var psize_v: Variant = shelf.get("panel_size")
	_check(psize_v is Vector2 and (psize_v as Vector2).x > 0.05 and (psize_v as Vector2).y > 0.05, "SpatialOrganizerShelf3D exposes positive panel_size")
	var gb := shelf.find_child("GrabBarCollider", true, false) as Area3D
	var co := shelf.find_child("CloseOrbCollider", true, false) as Area3D
	_check(gb != null and co != null, "SpatialOrganizerShelf3D builds GrabBarCollider + CloseOrbCollider")
	shelf.visible = true
	_check(gb != null and gb.collision_layer == 2, "Shelf GrabBarCollider uses layer 2 when visible")
	_check(co != null and co.collision_layer == 2, "Shelf CloseOrbCollider uses layer 2 when visible")
	shelf.visible = false
	_check(gb != null and gb.collision_layer == 0, "Shelf GrabBarCollider disables layer when hidden")
	shelf.visible = true
	var cards: Array = [
		{"id": "map_main", "title": "Mapa CABA", "kind": "map", "badge": "MAPA · 48 BARRIOS", "summary": "Mapa navegable MapLibre"},
		{"id": "listing_cdp", "title": "Website", "kind": "web", "badge": "INMOBILIARIA", "summary": "Ficha web"},
		{"id": "doc_hab", "title": "PDF", "kind": "pdf", "badge": "HABILITACION", "summary": "Planos"},
	]
	shelf.call("set_project_cards", cards, true)
	_check(int(shelf.call("get_card_count")) == 3, "SpatialOrganizerShelf3D renders project cards")
	var shelf_entries: Array[Dictionary] = [
		{"id": "map_main", "title": "Mapa CABA", "kind": "map", "badge": "MAPA · 48 BARRIOS", "summary": "Mapa navegable MapLibre", "stowed": false},
		{"id": "listing_cdp", "title": "Website", "kind": "web", "badge": "INMOBILIARIA", "summary": "Ficha web", "stowed": false},
		{"id": "doc_hab", "title": "PDF", "kind": "pdf", "badge": "HABILITACION", "summary": "Planos", "stowed": false},
	]
	shelf.call("sync_entries", shelf_entries)
	_check(int(shelf.call("get_card_count")) == 3, "SpatialOrganizerShelf3D sync_entries keeps project entries")
	_check(bool(shelf.call("is_point_in_drop_zone", shelf.global_position)), "Shelf drop zone includes its center")
	_check(not bool(shelf.call("is_point_in_drop_zone", shelf.global_position + Vector3(0.0, 25.0, 0.0))), "Shelf drop zone rejects points far above")
	shelf.call("set_drop_hover_target", "Website", true)
	shelf.call("set_drop_hover_target", "", false)
	shelf.call("stow_entry", "listing_cdp", {"title": "Website", "kind": "web"})
	_check(bool(shelf.call("is_stowed", "listing_cdp")), "Shelf stow_entry marks item stowed")
	var stowed_ids_v: Variant = shelf.call("get_stowed_ids")
	_check(stowed_ids_v is Array and (stowed_ids_v as Array).has("listing_cdp"), "Shelf get_stowed_ids reports stowed item")
	for fmode in ["all", "stowed", "active", "volumes"]:
		shelf.call("set_filter", fmode)
		_check(String(shelf.call("get_filter")) == fmode, "Shelf set_filter(%s) roundtrips via get_filter" % fmode)
	shelf.call("set_filter", "all")
	var shelf_state_v: Variant = shelf.call("get_shelf_state")
	_check(shelf_state_v is Dictionary and not (shelf_state_v as Dictionary).is_empty(), "Shelf get_shelf_state returns state dictionary")
	shelf.call("unstow_entry", "listing_cdp", Vector3.INF)
	_check(not bool(shelf.call("is_stowed", "listing_cdp")), "Shelf unstow_entry clears stowed state")
	shelf.call("remove_entry", "doc_hab")
	var has_doc_entry: bool = false
	var entries_after_v: Variant = shelf.call("get_entries")
	if entries_after_v is Array:
		for entry_v in (entries_after_v as Array):
			if entry_v is Dictionary and String((entry_v as Dictionary).get("id", "")) == "doc_hab":
				has_doc_entry = true
	_check(entries_after_v is Array and not has_doc_entry, "Shelf remove_entry removes entry and get_entries returns array")
	shelf.queue_free()


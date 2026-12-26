#!/usr/bin/env python3
"""Comprehensive static & build verification suite for all Demo Mode features."""

from __future__ import annotations

import json
import os
import py_compile
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "godot-spatial-workspace"

FAILURES: list[str] = []


def fail(msg: str) -> None:
    FAILURES.append(msg)
    print(f"[FAIL] {msg}")


def check_suite1_godot_safety() -> None:
    print("\n=== Suite 1: Godot GDScript static safety & syntax ===")
    gd_files = sorted(GODOT_DIR.rglob("*.gd"))
    if not gd_files:
        fail("Suite 1: No .gd files found.")
        return

    from gdtoolkit.parser import parser
    import lark.exceptions as lark_exc

    static_ext_re = re.compile(r"(?::|\bas\b|\bis\b)\s*OpenXR(?:Bd|Pico)\w*")
    secret_re = re.compile(r"(?:nvapi-[A-Za-z0-9]{10,}|hf_[A-Za-z0-9]{10,}|sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{16,})")

    ok = True
    for gd in gd_files:
        text = gd.read_text(encoding="utf-8")
        if static_ext_re.search(text):
            fail(f"Suite 1: Forbidden static OpenXRBd/OpenXRPico type annotation in {gd.relative_to(ROOT)}")
            ok = False
        if secret_re.search(text):
            fail(f"Suite 1: Potential hardcoded secret in {gd.relative_to(ROOT)}")
            ok = False
        try:
            parser.parse(text)
        except (lark_exc.ParseError, lark_exc.LexError) as exc:
            fail(f"Suite 1: GDScript parse error in {gd.relative_to(ROOT)}: {exc}")
            ok = False

    if ok:
        print(f"[PASS] Suite 1: {len(gd_files)}/{len(gd_files)} .gd files parsed cleanly; 0 static PICO types; 0 secrets")


def check_suite2_godot_contracts() -> None:
    print("\n=== Suite 2: Godot cross-script Demo API contracts ===")
    contracts = {
        "scripts/xr/xr_manager.gd": [
            "start_session",
            "set_passthrough",
            "apply_pcvr_chroma_passthrough",
            "get_passthrough_backend",
            "set_pcvr_chroma_preset",
            "cycle_pcvr_chroma_preset",
            "get_pcvr_chroma_hex",
            "is_using_bare_hand",
            "is_physical_controller_active",
            "claim_pinch",
            "release_pinch",
            "can_claim_pinch",
            "get_hand_debug_summary",
            "get_hand_grab_point",
            "get_hand_pose_name",
            "get_hand_pinch_strength",
            "is_near_field_interaction",
            "set_near_field_interaction",
            "get_settings_manager",
            "apply_spatial_settings",
            "is_ray_visible",
            "is_near_field_enabled",
            "get_hand_skeleton_opacity",
            "is_direct_poke_priority",
            "get_palm_menu_grace_sec",
            "get_live_interaction_document",
            "get_right_hand_gauge_menu",
        ],
        "scripts/xr/spatial_settings_manager.gd": [
            "load_settings",
            "save_settings",
            "set_setting",
            "step_setting",
            "apply_preset",
            "reset_defaults",
            "looks_like_settings_command",
            "parse_and_apply_voice_command",
            "apply_structured_tool_call",
            "get_live_document",
            "get_live_json_string",
            "apply_live_json_patch",
            "poll_external_live_json",
            "get_all_rules",
            "set_rule",
            "get_right_hand_gauges",
            "set_right_hand_gauges",
            "extract_json_patch_from_text",
        ],
        "scripts/xr/one_euro_filter.gd": [
            "filter",
            "reset",
        ],
        "scripts/xr/hand_pose_engine.gd": [
            "compute_palm_span",
            "compute_finger_curl",
            "compute_palm_normal",
            "evaluate_pose_snapshot",
            "apply_settings",
            "update_hand",
            "update_bimanual",
        ],
        "scripts/xr/hand_palm_menu.gd": [
            "set_menu_open",
            "is_menu_open",
        ],
        "scripts/xr/hand_gauge_menu.gd": [
            "bind_settings_manager",
            "set_menu_open",
            "is_menu_open",
            "set_pinned",
            "is_pinned",
            "next_page",
            "prev_page",
            "cycle_preset",
            "get_active_gauge_keys",
        ],
        "scripts/ui/spatial_panel_3d.gd": [
            "set_focus_dim",
            "get_glass_material",
            "is_dragging",
            "is_resizing",
            "apply_spatial_settings",
            "apply_interaction_rules",
        ],
        "scripts/xr/spatial_environment.gd": [
            "is_demo_mode",
            "enable_demo_mode",
            "trigger_demo_room_refinement",
            "trigger_demo_nim_analysis",
            "set_refined_layout_mode",
            "export_local_room_ply",
            "get_pico_mesh_manager",
            "get_ondevice_ai_manager",
            "get_room_layout_builder",
            "get_cloud_ai_client",
        ],
        "scripts/xr/pico_spatial_mesh_manager.gd": [
            "is_demo_mode",
            "set_demo_mode",
            "start_demo_mesh",
            "stop_demo_mesh",
            "set_lod",
            "freeze_scanning",
            "resume_scanning",
            "set_visual_mode",
            "clear_meshes",
            "trigger_room_capture",
            "save_mesh_snapshot",
            "load_mesh_snapshot",
            "clear_saved_snapshot",
            "simulate_provider_state_change",
            "simulate_room_capture_result",
            "get_visual_mode_name",
        ],
        "scripts/xr/pico_ondevice_ai_manager.gd": [
            "is_demo_mode",
            "set_demo_mode",
            "start_camera_stream",
            "stop_camera_stream",
            "start_depth_anything_npu",
            "start_yolo_npu",
            "stop_npu",
            "get_diagnostics",
            "list_available_models",
        ],
        "scripts/spatial_ai/cloud_spatial_api_client.gd": [
            "is_demo_mode",
            "set_demo_mode",
            "signal room_layout_received",
            "signal vlm_analysis_received",
        ],
        "scripts/spatial_ai/spatial_demo_simulator.gd": [
            "generate_demo_mesh_blocks",
            "generate_demo_camera_frame",
            "generate_demo_depth_tensor",
            "generate_demo_yolo_tensor",
            "generate_demo_room_layout",
            "generate_demo_nim_analysis",
        ],
        "scripts/workspace/spatial_notes.gd": [
            "var note_text",
            "func set_color",
            "is_dragging",
        ],
        "scripts/ui/spatial_lab_panel.gd": [
            "enable_demo_mode",
            "capability_count",
        ],
        "scripts/ui/orchestrator_hub_panel.gd": [
            "bind_services",
        ],
        "scripts/ai/provider_revolver.gd": [
            "set_routing_mode",
            "set_budget_cap",
            "acquire_slot",
            "simulate_rate_limit_failover",
            "record_usage",
            "get_cost_summary",
        ],
        "scripts/ai/agent_orchestrator_bridge.gd": [
            "dispatch_expert_task",
            "complete_demo_tasks_immediately",
            "resolve_backend",
            "load_api_config",
            "check_backend_health",
            "fetch_remote_files",
            "fetch_remote_file_content",
            "parse_live_task_response",
        ],
        "scripts/ai/gpt_live_client.gd": [
            "configure",
            "connect_live",
            "disconnect_live",
            "send_pcm_chunk",
            "send_text_turn",
            "send_tool_output",
            "build_session_start_payload",
            "build_session_update_payload",
            "build_handshake_headers",
            "handle_server_event",
        ],
        "scripts/audio/audio_capture_service.gd": [
            "set_pcm_streaming",
            "resample_stereo_to_pcm16_24k",
            "apply_settings",
        ],
        "scripts/audio/spatial_audio.gd": [
            "apply_settings",
            "play_click",
        ],
        "scripts/ui/system_bars.gd": [
            "show_status_toast",
            "sync_passthrough_state",
        ],
        "scripts/workspace/thinking_orb.gd": [
            "push_pcm16_audio",
            "stop_voice_playback",
            "get_queued_voice_frames",
        ],
        "scripts/ui/code_studio.gd": [
            "set_remote_files",
            "open_remote_file",
            "append_provider_log",
            "get_loaded_file_paths",
        ],
        "scripts/ui/web_preview.gd": [
            "display_provider_preview",
            "set_provider_files",
            "get_last_provider_preview",
        ],
        "scripts/ai/mcp_spatial_apps_registry.gd": [
            "populate_artifact",
            "populate_from_agent_task",
            "clear_artifacts",
            "get_artifacts_count",
        ],
        "scripts/ai/realtime_agent_orchestrator.gd": [
            "attach_runtime_services",
            "submit_user_utterance",
        ],
        "scripts/workspace/workspace.gd": [
            "run_full_demo_showcase",
            "run_orchestrator_full_demo",
            "trigger_voice_demo_command",
            "get_provider_revolver",
            "get_agent_bridge",
            "get_mcp_registry",
            "spawn_spatial_note",
            "clear_spatial_notes",
            "get_settings_manager",
            "apply_voice_settings_command",
            "apply_structured_settings_tool",
            "get_live_interaction_json",
            "patch_live_interaction_json",
        ],
    }

    # Wave 1 + Wave 2 (MR rules / gesture robustness) and Pilar 1 + Pilar 2
    # (generative spatial AI, fast room mapping, semantic surfaces, live MR).
    # Symbols are verified against the real .gd files: functions match
    # `[static ]func name(`, and entries prefixed with `signal ` / `var ` /
    # `const ` / `enum ` are matched literally. Entries wrapped in double
    # quotes are literal substrings (JSON rule keys, enum members).
    extra_contracts = {
        "scripts/workspace/spatial_scene_registry.gd": [
            "const VALID_KINDS",
            "const DIVERGENCE_THRESHOLD_DEG",
            "const DEICTIC_HARD_WINDOW_MS",
            "const SCORE_AUTO_THRESHOLD",
            "register_object",
            "unregister_object",
            "get_object",
            "get_node_id",
            "has_object",
            "list_objects",
            "set_focused",
            "set_hovered",
            "build_egocentric_snapshot",
            "record_pointer_sample",
            "get_pointer_sample_count",
            "clear_pointer_samples",
            "resolve_deictic_target",
            "resolve_target_ids",
            "compute_gaze_target",
            "build_compact_llm_context",
            "normalize_text",
        ],
        "scripts/workspace/spatial_object_controller.gd": [
            "const LAST_INTENT_META",
            "const SURFACE_LOCKED_META",
            "const DEFERRED_EXPIRE_MS",
            "const VOICE_DEFER_GRACE_MS",
            "const AUTO_SUSPEND_AFTER_INTENT_MS",
            "const UNDO_WINDOW_SEC",
            "looks_like_spatial_command",
            "normalize_text",
            "configure",
            "get_registry",
            "is_auto_suspended",
            "manipulate",
            "undo",
            "redo",
            "get_undo_depth",
            "get_redo_depth",
            "get_deferred_count",
            "process_deferred_queue",
            "arrange_workspace",
            "parse_and_execute_voice",
        ],
        "scripts/ui/spatial_volume_3d.gd": [
            "const GRAB_COLLISION_LAYER",
            "const DIRECT_GRAB_MARGIN",
            "const BIMANUAL_SCALE_DEADZONE_M",
            "signal close_requested",
            "signal drag_ended",
            "signal pin_toggled",
            "set_title",
            "set_content_node",
            "clear_content",
            "get_content_root",
            "set_pinned",
            "is_pinned",
            "is_dragging",
            "set_focus_dim",
            "apply_interaction_rules",
            "apply_spatial_settings",
            "snap_to_tabletop_surface",
            "set_grab_mode",
            "get_grab_mode",
        ],
        "scripts/ui/runtime_mesh_loader.gd": [
            "load_glb_from_buffer",
            "load_glb_from_file",
            "parse_stl_from_buffer",
            "load_stl_from_file",
            "parse_obj_from_text",
            "load_obj_from_file",
            "make_visionos_mesh_node",
            "load_mesh_node_from_file",
            "load_mesh_node_from_buffer",
            "request_openscad_compile",
        ],
        "scripts/ui/spatial_map_diorama.gd": [
            "const GRID_RESOLUTION",
            "const DEFAULT_ZOOM",
            "signal map_loaded",
            "signal map_error",
            "lat_lon_to_tile",
            "tile_to_lat_lon",
            "decode_terrarium_height",
            "build_relief_mesh",
            "load_place",
            "load_coordinates",
            "build_offline_demo_diorama",
            "add_pin",
            "clear_pins",
            "set_map_size",
            "get_map_size",
            "sample_elevation_at",
        ],
        "scripts/ui/spatial_quick_look.gd": [
            "const MIME_CATEGORY_MARKDOWN",
            "const MIME_CATEGORY_3D_MODEL",
            "signal preview_spawned",
            "signal preview_closed",
            "signal pop_out_requested",
            "classify_file",
            "markdown_to_bbcode",
            "parse_csv_rows",
            "configure",
            "set_sidecar_url",
            "preview_file",
            "preview_buffer",
            "preview_folder",
            "search_web_images",
            "get_active_previews",
            "close_preview",
        ],
        "scripts/ui/spatial_ui_parser.gd": [
            "const SCHEMA_VERSION",
            "const CATALOG_PROMPT_SNIPPET",
            "extract_fences",
            "sanitize_json",
            "parse_spec",
        ],
        "scripts/ui/spatial_ui_renderer_2d.gd": [
            "signal action_triggered",
            "signal history_changed",
            "signal edit_requested",
            "render_spec",
            "collect_form_values",
            "set_in_flight",
            "freeze_snapshot",
            "unfreeze",
            "go_back",
            "can_go_back",
            "get_history_depth",
            "get_part_id",
            "get_current_spec",
            "is_in_flight",
        ],
        "scripts/ui/spatial_volume_renderer_3d.gd": [
            "signal callout_clicked",
            "signal sub_action_triggered",
            "render_spec",
            "get_node_by_id",
            "get_rendered_node_count",
            "get_part_id",
            "get_current_spec",
            "clear",
            "set_volume",
            "get_volume",
            "trigger_action",
            "get_action_ids",
        ],
        "scripts/ui/spatial_web_panel_3d.gd": [
            "enum CompositionMode",
            "text:ALPHA_OVERLAY = 0",
            "text:HOLE_PUNCH = 1",
            "signal web_event_received",
            "set_composition_mode",
            "get_composition_mode",
            "apply_interaction_rules",
            "load_url",
            "load_html",
            "play_video",
            "open_pdf",
            "go_back",
            "go_forward",
            "can_go_back",
            "reload",
            "eval_js",
            "set_pinned",
            "is_pinned",
            "set_panel_visible",
            "get_current_mode",
            "get_current_url",
            "get_current_title",
            "is_android_surface_active",
        ],
        "scripts/xr/spatial_face_user.gd": [
            "const ARC_DEG",
            "const EXPLICIT_INTENT_SUSPEND_MS",
            "mark_explicit_intent",
            "is_suspended",
            "camera_for",
            "yaw_toward_camera",
            "smooth_yaw",
            "keep_in_view",
        ],
        "scripts/xr/hand_pose_engine.gd": [
            "const PINCH_RADIUS_MULT_PRESS",
            "const PINCH_RADIUS_MULT_RELEASE",
            "const PINCH_RELEASE_DEBOUNCE_SEC",
            "const TRACKING_RECOVERY_GRACE_SEC",
            "const JOINT_COUNT",
            "var pinch_abs_press_m",
            "var pinch_abs_release_m",
            "compute_palm_span",
            "compute_finger_curl",
            "compute_palm_normal",
            "evaluate_pose_snapshot",
            "apply_settings",
            "update_hand",
            "update_bimanual",
            "on_tracking_lost",
            "get_bimanual_progress",
            "get_dominant_hand_index",
            "is_one_handed_mode",
            "get_release_debounce_sec",
            "reset_hand",
        ],
        "scripts/xr/xr_manager.gd": [
            "const DIRECT_MODE_MAX_M",
            "const INDIRECT_MODE_MIN_M",
            "const AIM_CONE_ENTER_DEG",
            "const AIM_CONE_EXIT_DEG",
            "signal interaction_mode_changed",
            "update_hand_target_distance",
            "get_interaction_mode",
            "get_aim_cone_thresholds",
            "get_hand_aim_state",
            "set_hand_touch_limit",
            "get_hand_touch_limit",
            "get_hovered_hit",
            "get_primary_hovered_hit",
            "get_primary_hovered_collider",
            "get_available_openxr_extensions",
            "get_dominant_hand",
            "get_targeting_priority",
            "is_one_handed_mode",
            "is_grip_just_pressed",
            "is_trigger_just_pressed",
            "can_claim_grip_press",
            "can_claim_pinch_press",
            "is_index_extended",
        ],
        "scripts/xr/hand_visuals.gd": [
            "const JOINT_COUNT",
            "const HAND_PATHS",
            "const BONE_PAIRS",
            "_update_hand",
            "_read_touch_limit",
            "_read_aim_distance",
            "_touch_clamped_tip",
        ],
        "scripts/xr/pico_spatial_mesh_manager.gd": [
            "const DEFAULT_SCAN_QUERY_INTERVAL_MS",
            "const DEFAULT_IDLE_QUERY_INTERVAL_MS",
            "const SCAN_QUICK_LOD",
            "const AUTO_FREEZE_COVERAGE",
            "var auto_start",
            "var mesh_lod",
            "start_quick_scan",
            "set_query_interval_ms",
            "get_scan_state",
            "get_scan_coverage",
            "get_stats",
            "get_mesh_blocks_snapshot",
            "is_scanning_active",
            "const VISUAL_MODE_NAMES",
            "signal mesh_provider_state_changed",
            "signal room_capture_finished",
            "var snapshot_path",
        ],
        "scripts/xr/spatial_environment.gd": [
            "const ANCHORS_SAVE_PATH",
            "get_semantic_surfaces",
            "find_nearest_surface",
            "get_scan_diagnostics",
            "create_contact_shadow_decal",
            "probe_anchor_extensions",
            "save_surface_anchors",
            "load_surface_anchors",
        ],
        "scripts/ui/spatial_panel_3d.gd": [
            "enum PlacementState",
            "signal placement_state_changed",
            "const SNAP_CAPTURE_DEFAULT_M",
            "const SNAP_DETACH_DEFAULT_M",
            "const SNAP_DWELL_SEC",
            "get_placement_state",
            "unlock_surface",
            "get_surface_anchor_record",
            "apply_surface_anchor_record",
            "face_user",
            "set_panel_visible",
            "set_grab_bar_visible",
        ],
        "scripts/ui/spatial_viewport_bridge.gd": [
            "const POKE_CONTACT_M",
            "const POKE_RELEASE_M",
            "const POKE_MAX_DISTANCE_M",
            "signal hover_changed",
            "signal clicked",
            "is_hovering",
            "get_pointer_position",
            "_resolve_finger_poke",
            "_resolve_pointer",
            "_apply_touch_limit",
            "_release_touch_limit",
        ],
        "scripts/workspace/spatial_notes.gd": [
            "signal note_moved",
            "is_surface_locked",
            "unlock_surface",
            "get_anchor_data",
            "apply_anchor_data",
            "attach_to_anchor",
            "get_anchor_node",
        ],
        "scripts/audio/spatial_audio.gd": [
            "const NON_SPATIAL",
            "var hover_audio_enabled",
            "apply_settings",
            "is_sfx_muted",
            "get_sfx_volume",
            "play_click",
            "play_grab",
            "play_release",
            "play_voice_response",
            "play_poke_contact",
            "play_mode_switch",
            "play_invalid",
            "play_snap_lock",
            "play_hover_tick",
        ],
        "scripts/ui/visionos_theme.gd": [
            "const GAZE_TARGET_MIN_PX",
            "const TARGET_SPACING_MIN_PX",
            "const BODY_FONT_WALL_25M_PX",
            "recommended_font_px_for_distance",
            "enforce_button_ergonomics",
            "make_platter_style",
            "make_glass_style",
            "make_button_theme",
            "make_slider_theme",
            "make_toggle_theme",
        ],
        "scripts/xr/spatial_settings_manager.gd": [
            "const RULE_SPECS",
            "const SETTING_SPECS",
            "const PRESETS",
            "get_rule",
            "get_rule_float",
            "get_rule_bool",
            "get_all_rules",
            "set_rule",
            "get_live_document",
            "apply_live_json_patch",
            "poll_external_live_json",
            "parse_and_apply_voice_command",
        ],
        "scripts/xr/settings_schema.gd": [
            "const RULE_SPECS",
            "const SETTING_SPECS",
            "const PRESETS",
            '"dominant_hand"',
            '"one_handed_mode"',
            '"targeting_priority"',
            '"mesh_scan_query_ms"',
            '"mesh_auto_freeze_sec"',
            '"pinch_release_debounce_ms"',
            '"snap_capture_cm"',
            '"snap_detach_cm"',
            '"web_composition_mode"',
            '"pinch_aim_latch_enabled"',
            '"indirect_aim_mode"',
            '"microgestures_enabled"',
            '"orbit_shell_windows"',
            '"spatial_ai_tier"',
            '"spatial_lan_url"',
            '"pose_library_enabled"',
            '"body_poses_enabled"',
            "get_spec",
            "coerce_value",
            "values_differ",
        ],
        "scripts/xr/voice_command_parser.gd": [
            "normalize_text",
            "looks_like_settings_command",
            "parse_and_apply_voice_command",
            "_try_xr_rule_phrase",
            "_rule_phrase_result",
            "_rule_phrase_numeric",
            "_extract_url_token",
        ],
        "scripts/workspace/workspace.gd": [
            "get_scene_registry",
            "get_object_controller",
            "get_quick_look",
            "get_spatial_scene_snapshot",
            "manipulate_spatial_object",
            "arrange_spatial_workspace",
            "undo_spatial_action",
            "redo_spatial_action",
            "start_quick_room_scan",
            "freeze_room_scan",
            "save_locked_surface_anchors",
            "restore_locked_surface_anchors",
            "render_spatial_part",
            "preview_any_file",
            "show_spatial_map",
            "open_web_url",
            "compile_openscad_part",
            "get_spatial_ui_parser",
            "get_spatial_ui_renderer_script",
            "get_spatial_volume_renderer_script",
            "get_runtime_mesh_loader_script",
            "get_spatial_map_diorama_script",
        ],
        "scripts/ai/gpt_live_client.gd": [
            '"control_workspace"',
            '"scan_room_quick"',
            '"freeze_room_scan"',
            "get_protocol_mode_name",
            "get_target_url",
            "is_session_ready",
            "build_session_start_payload",
            "build_session_update_payload",
            "build_handshake_headers",
        ],
    }

    # Wave 3 & Pilar 3: 2026 cross-platform environment AI, hand-aim
    # stabilization, thumb-index microgestures, spatial manipulation math,
    # semantic 3D object tracking and hybrid LAN/cloud grounding.
    wave3_extra_contracts = {
        "scripts/xr/hand_aim_stabilizer.gd": [
            "const FC_MIN_HZ",
            "const BETA_OMEGA",
            "const STILL_DEG_PER_SEC",
            "const PRE_PINCH_GAP_M",
            "const RELEASE_BLEND_SEC",
            "const CONE_ENTER_DEG",
            "const CONE_EXIT_DEG",
            "const DWELL_SEC",
            "const EQUAL_DIST_WINDOW_M",
            "const MAX_HEAD_OFFSET_DEG",
            "var _pinch_latch_enabled",
            "set_enabled",
            "is_pinch_latch_enabled",
            "reset_hand",
            "get_angular_speed_deg",
            "_safe_direction",
            "stabilize_aim",
            "_candidate_better",
            "score_and_select_target",
            "compute_head_hand_ray",
        ],
        "scripts/xr/hand_microgesture_engine.gd": [
            "const JOINT_COUNT",
            "const FEATURE_COUNT",
            "const DEFAULT_PALM_SPAN",
            "const CONTACT_ENTER_M",
            "const CONTACT_EXIT_M",
            "const TAP_MIN_SEC",
            "const TAP_MAX_SEC",
            "const TAP_MAX_TRAVEL_M",
            "const DOUBLE_TAP_WINDOW_SEC",
            "const DOUBLE_TAP_MIN_GAP_SEC",
            "const SWIPE_DIST_M",
            "const SWIPE_MAX_SEC",
            "const SWIPE_MIN_SPEED_MPS",
            "const TAP_COOLDOWN_SEC",
            "const DOUBLE_TAP_COOLDOWN_SEC",
            "const SWIPE_COOLDOWN_SEC",
            "const ML_CONFIDENCE_MIN",
            "const ML_COOLDOWN_SEC",
            "const VELOCITY_TAU_SEC",
            "const SCROLL_TAU_SEC",
            "const HISTORY_SIZE",
            "_zeros_features",
            "_parse_float_vector",
            "load_classifier_weights",
            "_clear_ml",
            "has_ml_weights",
            "_activate_layer",
            "classify_features",
            "_compute_geometry",
            "extract_features",
            "reset_hand",
            "update_hand",
        ],
        "scripts/ui/spatial_manipulation_math.gd": [
            "const REEL_LINEAR_ZONE_M",
            "compute_spherical_orbit_pose",
            "compute_dynamic_angular_scale",
            "compute_nonlinear_reel_depth",
            "compute_force_pull_target",
            "compute_anchor_bimanual",
            "compute_arcball_yaw_pitch",
            "step_pd_spring_velocity",
        ],
        "scripts/spatial_ai/semantic_object_tracker_3d.gd": [
            "const DEFAULT_MIN_HITS",
            "const DEFAULT_MAX_AGE_SEC",
            "const STATIC_MAX_AGE_SEC",
            "const DEFAULT_IMAGE_WIDTH",
            "const DEFAULT_IMAGE_HEIGHT",
            "const DEFAULT_FOV_DEG",
            "const ASSOC_IOU_WEIGHT",
            "const ASSOC_DIST_WEIGHT",
            "const ASSOC_LABEL_WEIGHT",
            "const ASSOC_MIN_SCORE",
            "const GATE_MIN_IOU",
            "const CENTER_GAIN_BASE",
            "const CENTER_GAIN_CONF",
            "const SIZE_GAIN",
            "const CONFIDENCE_GAIN",
            "const YAW_GAIN",
            "const VELOCITY_GAIN",
            "const STATIC_LABELS",
            "const LABEL_ALIASES",
            "const LABEL_CATEGORIES",
            "const CLASS_PRIORS",
            "var min_hits",
            "var max_age_sec",
            "var static_max_age_sec",
            "lift_2d_detections_to_3d",
            "update_tracks",
            "reconcile_external_objects",
            "_find_reconcile_match",
            "_reconcile_track_semantics",
            "build_scene_graph",
            "_append_pair_relations",
            "_add_relation",
            "query_objects",
            "get_confirmed_tracks",
            "get_all_tracks",
            "serialize_tracks",
            "deserialize_tracks",
            "clear",
            "_box3d_iou",
            "_extract_bbox",
            "_parse_intrinsics",
            "_sample_depth",
            "_estimate_depth_from_prior",
            "_label_similarity",
            "_source_priority_rank",
        ],
        "scripts/xr/hand_pose_engine.gd": [
            "const PRE_PINCH_GAP_M",
            "const TRACKING_CANCEL_SEC",
            "compute_pre_pinch_factor",
            "on_tracking_lost",
        ],
        "scripts/xr/xr_manager.gd": [
            "const HandAimStabilizerScript",
            "const HandMicrogestureEngineScript",
            "signal microgesture_triggered",
            "signal microgesture_scroll",
            "var _aim_stabilizer",
            "var _microgesture_engine",
            "var _hand_pre_pinch_factor",
            "var _aim_latched",
            "var _last_microgesture_scroll",
            "var _pinch_aim_latch_enabled",
            "var _indirect_aim_mode",
            "var _microgestures_enabled",
            "get_aim_stabilizer",
            "get_microgesture_engine",
            "get_indirect_aim_mode",
            "is_pinch_aim_latch_enabled",
            "is_microgestures_enabled",
            "get_hand_pre_pinch_factor",
            "is_aim_latched",
            "get_last_microgesture_scroll",
            "get_dominant_hand",
            "is_one_handed_mode",
            "get_targeting_priority",
            "set_hovered_collider_node",
            "get_hovered_collider_node",
            "ray_hit",
        ],
        "scripts/xr/hand_visuals.gd": [
            "const GHOST_PENETRATION_THRESHOLD",
            "const PINCH_RING_TRIGGER_SCALE",
            "const MICROGESTURE_PULSE_SEC",
            "var _ghost_tip_spheres",
            "var _pinch_rings",
            "var _depth_proxies",
            "_make_ghost_sphere",
            "_make_hand_depth_proxy_mesh",
            "trigger_microgesture_pulse",
            "_update_depth_proxy",
            "_surface_ring_transform",
        ],
        "scripts/audio/spatial_audio.gd": [
            "play_microgesture_tap",
            "play_microgesture_swipe",
            "play_force_pull",
            "play_snap_preview",
            "_play_stream",
        ],
        "scripts/xr/spatial_settings_manager.gd": [
            "apply_rules_patch",
            "_try_xr_rule_phrase",
            "_rule_phrase_result",
            "_rule_phrase_numeric",
            "_extract_url_token",
        ],
        "scripts/ui/spatial_surface_chrome.gd": [
            "attach",
            "set_visible",
            "set_colliders_enabled",
            "hit_grab_bar",
            "hit_close_orb",
            "update_interaction",
            "apply_visuals",
        ],
        "scripts/ui/spatial_window_3d.gd": [
            "get_spatial_kind",
            "get_surface_chrome",
            "setup_window_chrome",
            "get_space_controller",
            "evaluate_space_wall_table_snap",
            "should_detach_locked_surface",
        ],
        "scripts/ui/spatial_volume_root.gd": [
            "get_spatial_kind",
            "get_surface_chrome",
            "setup_volume_chrome",
            "get_space_controller",
            "evaluate_space_tabletop_snap",
        ],
        "scripts/workspace/space_controller.gd": [
            "set_mode",
            "toggle_mode",
            "start_scan",
            "freeze_scan",
            "evaluate_wall_table_snap",
            "classify_snap_plane",
            "should_detach_surface",
            "evaluate_tabletop_snap",
            "save_anchors",
            "load_anchors",
        ],
        "scripts/workspace/app_registry.gd": [
            "get_app",
            "get_kind_label",
            "get_launcher_entries",
        ],
        "scripts/workspace/launcher_volume.gd": [
            "signal entry_activated",
            "set_entries",
            "get_tile_count",
            "get_tile_titles",
        ],
        "scripts/xr/interaction_router.gd": [
            "evaluate_hand_intent",
            "can_trigger_pointer_click",
            "can_claim_grab",
            "route_template_pose",
            "route_body_pose",
            "is_user_manipulating",
        ],
        "scripts/xr/xr_session_controller.gd": [
            "detect_runtime",
            "start_session",
            "stop_session",
            "set_passthrough",
            "apply_pcvr_chroma_passthrough",
            "reset_origin_to_camera",
        ],
        "scripts/xr/xr_hand_input_processor.gd": [
            "process_bare_hand_pinch",
            "process_hand_gesture_modules",
            "reset_bare_hand_state",
            "update_hand_pointer_state",
            "evaluate_hand_rest_zone",
            "evaluate_hand_overlap",
            "update_aim_smoothing",
        ],
        "scripts/xr/hand_geometry.gd": [
            "compute_palm_span",
            "compute_palm_normal",
            "compute_finger_curls",
            "compute_feature_geometry",
        ],
        "scripts/xr/hand_pose_library.gd": [
            "load_from_file",
            "save_to_file",
            "match_pose",
            "make_default_library",
        ],
        "scripts/xr/hand_body_pose_detector.gd": [
            "make_default_definitions",
            "evaluate_all",
            "reset_hand",
            "get_definition_count",
        ],
        "scripts/xr/hand_action_bridge.gd": [
            "update_hand",
            "reset_hand",
        ],
        "scripts/workspace/workspace_layout.gd": [
            "save_xr_layout",
            "load_xr_layout",
            "save_locked_surface_anchors",
            "restore_locked_surface_anchors",
            "apply_device_profile",
        ],
        "scripts/workspace/workspace_generative_host.gd": [
            "render_spatial_part",
            "preview_any_file",
            "show_spatial_map",
            "open_web_url",
            "compile_openscad_part",
        ],
        "scripts/workspace/workspace_voice_tools.gd": [
            "_on_gpt_live_tool_call",
            "apply_voice_settings_command",
            "handle_gesture_intent",
        ],
        "scripts/workspace/workspace_demo_director.gd": [
            "run_full_demo_showcase",
            "run_orchestrator_full_demo",
        ],
        "scripts/ui/spatial_panel_3d.gd": [
            "const SNAP_DETACH_ANGLE_DEG",
            "const WALL_SNAP_OFFSET_M",
            "const TABLE_SNAP_OFFSET_M",
            "const BIMANUAL_SCALE_DEADZONE_M",
            "const BIMANUAL_SCALE_DEADZONE_RATIO",
            "const BIMANUAL_ROTATE_DEADZONE_DEG",
            "var orbit_shell_drag",
            "var dynamic_angular_scaling",
            "_update_idle_facing",
            "_should_detach_surface",
            "_detach_surface",
            "_play_detach_pop",
            "_apply_total_scale",
            "_restore_user_scale_after_drag",
            "_show_snap_preview",
            "_hide_snap_preview",
            "_play_snap_preview_sound",
            "_setup_snap_preview",
            "_lock_current_surface",
            "_reset_snap_candidate",
            "_play_snap_lock_sound",
            "_set_placement_state",
        ],
        "scripts/ui/spatial_volume_3d.gd": [
            "const ManipulationMathScript",
            "const BIMANUAL_SCALE_DEADZONE_RATIO",
            "const BIMANUAL_ROTATE_DEADZONE_DEG",
            "const REEL_MIN_DEPTH",
            "const REEL_MAX_DEPTH",
            "const PD_SPRING_OMEGA",
            "const PD_SPRING_MAX_ACCEL",
            "const PD_TETHER_MAX_M",
            "var _force_pull_tween",
            "set_turntable",
            "is_turntable_enabled",
            "set_ornament_actions",
            "auto_fit_content",
            "set_volume_visible",
            "_apply_indirect_reel",
            "_apply_pd_spring_motion",
            "_begin_bimanual",
            "_update_bimanual",
            "force_pull_to_hand",
        ],
        "scripts/spatial_ai/ondevice_tensor_decoders.gd": [
            "const COCO_LABELS",
            "decode_depth_to_heatmap",
            "decode_yolo_detections",
            "dequantize_tensor_to_floats",
            "decode_mask_centroid_and_bbox",
        ],
        "scripts/xr/pico_ondevice_ai_manager.gd": [
            "const Tracker3DScript",
            "const ROOM_COLLISION_MASK",
            "const TRACK_MAX_DEPTH_M",
            "signal semantic_tracks_updated",
            "var _tracker_3d",
            "get_tracked_3d_objects",
            "get_semantic_scene_graph",
            "reconcile_cloud_objects",
            "build_observation_envelope",
            "_emit_semantic_update",
            "_update_semantic_tracking",
            "_store_depth_tensor",
            "_sample_world_depth",
            "_sample_latest_npu_depth",
            "_camera_transform_for_frame",
            "_intrinsics_for_frame",
            "_get_latest_keyframe_jpeg_base64",
        ],
        "scripts/spatial_ai/cloud_spatial_api_client.gd": [
            "signal spatial_grounding_received",
            "signal lan_health_checked",
            "var lan_server_url",
            "var lan_api_token",
            "var gemini_api_key",
            "var gemini_model",
            "is_lan_server_configured",
            "is_gemini_configured",
            "build_observation_envelope",
            "parse_normalized_boxes_1000",
            "check_lan_server_health",
            "submit_lan_observation",
            "query_gemini_spatial_grounding",
            "_emit_demo_spatial_grounding",
            "_emit_demo_lan_health",
            "_on_lan_observe_response",
            "_on_gemini_grounding_response",
        ],
        "scripts/spatial_ai/room_layout_builder.gd": [
            "const SAVED_LAYOUT_PATH",
            "enum VisualMode",
            "var auto_load_saved_layout",
            "build_from_layout",
            "save_layout",
            "load_saved_layout",
            "clear_layout",
            "set_visual_mode",
            "has_layout",
            "apply_tracked_objects",
            "get_semantic_boxes_snapshot",
            "_clear_tracked_objects",
            "_tracked_vec3",
        ],
        "scripts/spatial_ai/spatial_demo_simulator.gd": [
            "generate_demo_spatial_grounding",
            "demo_object_world_positions",
            "coco_class_name",
        ],
        "scripts/xr/spatial_environment.gd": [
            "const PLANE_HIDE_MIN_BLOCKS",
            "signal demo_mode_changed",
            "signal demo_pipeline_changed",
            "signal demo_room_refined",
            "signal demo_nim_analysis_ready",
            "var _spatial_ai_tier",
            "apply_spatial_ai_rules",
            "get_spatial_ai_tier",
            "get_unified_semantic_scene_graph",
            "trigger_hybrid_environment_inspect",
            "_on_semantic_tracks_updated",
            "_on_cloud_spatial_grounding_received",
            "_extract_grounding_objects",
            "get_pico_mesh_manager",
            "get_ondevice_ai_manager",
            "get_room_layout_builder",
            "get_cloud_ai_client",
            "start_demo_pipeline",
            "stop_demo_pipeline",
            "get_demo_diagnostics",
            "request_cloud_room_refinement",
        ],
        "scripts/workspace/workspace.gd": [
            "const GENERATIVE_PLACE_DEFAULT_M",
            "const GENERATIVE_PLACE_MIN_M",
            "const GENERATIVE_PLACE_DIRECT_M",
            "const ANCHOR_PANEL_KEY_PREFIX",
            "const ANCHOR_NOTE_KEY_PREFIX",
            "var _last_microgesture_scroll_ms",
            "var _spatial_engines_initialized",
            "_on_xr_interaction_mode_changed",
            "_hand_reference_position",
            "_on_xr_microgesture_triggered",
            "_handle_microgesture_tap",
            "_handle_microgesture_double_tap",
            "_on_xr_microgesture_scroll",
            "_find_ancestor_spatial_volume",
            "_find_ancestor_spatial_panel",
            "_sync_pointer_hover_samples",
            "_primary_hovered_hit",
            "_init_spatial_ai_engines",
            "start_quick_room_scan",
            "freeze_room_scan",
            "save_locked_surface_anchors",
            "restore_locked_surface_anchors",
            "_propagate_spatial_ai_rules",
            "get_spatial_scene_snapshot",
            "inspect_environment_ai",
            "query_room_objects",
            "_room_node_matches",
        ],
        "scripts/ai/gpt_live_client.gd": [
            '"inspect_environment"',
            '"query_room_objects"',
            '"tier"',
            "const SpatialUiParserScript",
            "const SpatialObjectControllerScript",
        ],
    }
    for rel, symbols in wave3_extra_contracts.items():
        extra_contracts.setdefault(rel, []).extend(symbols)

    for rel, symbols in extra_contracts.items():
        contracts.setdefault(rel, []).extend(symbols)

    ok = True
    for rel, symbols in contracts.items():
        path = GODOT_DIR / rel
        if not path.exists():
            fail(f"Suite 2: Missing script {rel}")
            ok = False
            continue
        txt = path.read_text(encoding="utf-8")
        for sym in symbols:
            if sym.startswith(("signal ", "var ", "func ", "const ", "enum ")):
                found = sym in txt
            elif sym.startswith("text:"):
                # Explicit literal substring contract (enum members, docs).
                found = sym[len("text:") :] in txt
            elif sym.startswith('"'):
                # Literal substring contract (JSON rule keys quoted in source).
                found = sym in txt
            else:
                found = re.search(rf"\b(?:static\s+)?func\s+{re.escape(sym)}\s*\(", txt) is not None
            if not found:
                fail(f"Suite 2: Missing symbol '{sym}' in {rel}")
                ok = False

    if ok:
        print(f"[PASS] Suite 2: All {len(contracts)} Godot demo API contracts verified")


def check_suite3_scene_integrity() -> None:
    print("\n=== Suite 3: Godot .tscn integrity & %UniqueName resolution ===")
    targets = [
        GODOT_DIR / "scenes/main.tscn",
        GODOT_DIR / "scenes/ui/system_bars.tscn",
        GODOT_DIR / "scenes/ui/spatial_lab_panel_2d.tscn",
        GODOT_DIR / "scenes/ui/orchestrator_hub_2d.tscn",
    ]
    ok = True
    for tscn in targets:
        if not tscn.exists():
            fail(f"Suite 3: Missing scene {tscn.relative_to(ROOT)}")
            ok = False
            continue
        txt = tscn.read_text(encoding="utf-8")
        ext_defs = set(re.findall(r'^\[ext_resource[^\]]*id="([^"]+)"', txt, re.M))
        sub_defs = set(re.findall(r'^\[sub_resource[^\]]*id="([^"]+)"', txt, re.M))
        ext_paths = re.findall(r'^\[ext_resource[^\]]*path="(res://[^"]+)"', txt, re.M)
        for rp in ext_paths:
            disk = GODOT_DIR / rp[len("res://") :]
            if not disk.exists():
                fail(f"Suite 3: Missing resource '{rp}' referenced in {tscn.name}")
                ok = False
        ext_refs = set(re.findall(r'ExtResource\("([^"]+)"\)', txt))
        sub_refs = set(re.findall(r'SubResource\("([^"]+)"\)', txt))
        if ext_refs - ext_defs:
            fail(f"Suite 3: Undefined ExtResource {ext_refs - ext_defs} in {tscn.name}")
            ok = False
        if sub_refs - sub_defs:
            fail(f"Suite 3: Undefined SubResource {sub_refs - sub_defs} in {tscn.name}")
            ok = False
        ls_m = re.search(r"load_steps=(\d+)", txt)
        res_count = len(re.findall(r"^\[(?:ext|sub)_resource ", txt, re.M))
        if not ls_m or int(ls_m.group(1)) < res_count + 1:
            fail(f"Suite 3: Invalid load_steps in {tscn.name} (got {ls_m.group(1) if ls_m else None}, resources={res_count})")
            ok = False

    unique_pairs = [
        ("scripts/ui/spatial_lab_panel.gd", "scenes/ui/spatial_lab_panel_2d.tscn"),
        ("scripts/ui/orchestrator_hub_panel.gd", "scenes/ui/orchestrator_hub_2d.tscn"),
    ]
    total_unique_refs = 0
    for gd_rel, tscn_rel in unique_pairs:
        gd_txt = (GODOT_DIR / gd_rel).read_text(encoding="utf-8")
        tscn_txt = (GODOT_DIR / tscn_rel).read_text(encoding="utf-8")
        refs = set(re.findall(r"^\s*@onready\s+var\s+[^=]+=\s*%([A-Za-z0-9_]+)", gd_txt, re.M))
        nodes = set(re.findall(r'^\[node name="([^"]+)"[^\n]*\nunique_name_in_owner = true', tscn_txt, re.M))
        if not refs:
            fail(f"Suite 3: Found 0 @onready %UniqueName bindings in {gd_rel}")
            ok = False
        missing_uniques = refs - nodes
        if missing_uniques:
            fail(f"Suite 3: Missing unique nodes in {tscn_rel}: {sorted(missing_uniques)}")
            ok = False
        total_unique_refs += len(refs)

    if ok:
        print(f"[PASS] Suite 3: {len(targets)}/{len(targets)} .tscn scenes valid; {total_unique_refs}/{total_unique_refs} %UniqueName refs resolved")


def check_suite4_python_powershell() -> None:
    print("\n=== Suite 4: Python (tempdir), Spatial AI sidecar tests & PowerShell syntax checks ===")
    sidecar_dir = ROOT / "tools/spatial-ai-sidecar"
    sidecar_server = sidecar_dir / "server.py"
    sidecar_test = sidecar_dir / "test_sidecar.py"
    py_files = (
        sorted((ROOT / "cloud-spatial-ai").rglob("*.py"))
        + sorted((ROOT / "scripts").rglob("*.py"))
        + sorted((ROOT / "tools/hand_gesture_ml").rglob("*.py"))
        + [sidecar_server, sidecar_test]
    )
    ps1_files = sorted((ROOT / "cloud-spatial-ai").rglob("*.ps1")) + sorted((ROOT / "scripts").rglob("*.ps1")) + sorted(GODOT_DIR.glob("*.ps1"))

    ok = True
    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        for py in py_files:
            try:
                py_compile.compile(str(py), cfile=str(tmp / (py.name + ".pyc")), doraise=True)
            except py_compile.PyCompileError as exc:
                fail(f"Suite 4: Python syntax error in {py.relative_to(ROOT)}: {exc}")
                ok = False

    sidecar_ok = False
    if sidecar_test.exists() and sidecar_server.exists():
        env = dict(os.environ)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        try:
            res_sidecar = subprocess.run(
                [sys.executable, "-B", str(sidecar_test)],
                cwd=str(sidecar_dir),
                env=env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            sidecar_out = (res_sidecar.stdout or "") + (res_sidecar.stderr or "")
            if res_sidecar.returncode != 0:
                fail(f"Suite 4: spatial-ai-sidecar tests failed (exit {res_sidecar.returncode}):\n{sidecar_out}")
                ok = False
            elif "SPATIAL_SIDECAR_TESTS_OK" not in sidecar_out:
                fail(f"Suite 4: spatial-ai-sidecar tests did not print SPATIAL_SIDECAR_TESTS_OK:\n{sidecar_out}")
                ok = False
            else:
                sidecar_ok = True
        except subprocess.TimeoutExpired as exc:
            fail(f"Suite 4: spatial-ai-sidecar tests timed out: {exc}")
            ok = False
        finally:
            cache_dir = sidecar_dir / "__pycache__"
            if cache_dir.exists():
                shutil.rmtree(cache_dir, ignore_errors=True)
    else:
        fail("Suite 4: Missing tools/spatial-ai-sidecar/server.py or test_sidecar.py")
        ok = False

    for ps1 in ps1_files:
        cmd = (
            "$e = $null; "
            f"[System.Management.Automation.Language.Parser]::ParseFile('{ps1}', [ref]$null, [ref]$e) | Out-Null; "
            "if ($e.Count -gt 0) { $e; exit 1 }"
        )
        res = subprocess.run(["pwsh", "-NoProfile", "-Command", cmd], capture_output=True, text=True, timeout=30)
        if res.returncode != 0:
            fail(f"Suite 4: PowerShell parse error in {ps1.relative_to(ROOT)}: {res.stderr or res.stdout}")
            ok = False

    gesture_ml_dir = ROOT / "tools/hand_gesture_ml"
    gesture_ml_ok = False
    if (gesture_ml_dir / "tests/test_pipeline.py").exists():
        env_ml = dict(os.environ)
        env_ml["PYTHONDONTWRITEBYTECODE"] = "1"
        try:
            res_ml = subprocess.run(
                [sys.executable, "-B", "-m", "unittest", "discover", "-s", str(gesture_ml_dir / "tests")],
                cwd=str(gesture_ml_dir),
                env=env_ml,
                capture_output=True,
                text=True,
                timeout=60,
            )
            ml_out = (res_ml.stdout or "") + (res_ml.stderr or "")
            if res_ml.returncode != 0:
                fail(f"Suite 4: hand_gesture_ml tests failed (exit {res_ml.returncode}):\n{ml_out}")
                ok = False
            else:
                gesture_ml_ok = True
        except subprocess.TimeoutExpired as exc:
            fail(f"Suite 4: hand_gesture_ml tests timed out: {exc}")
            ok = False

    if ok:
        print(
            f"[PASS] Suite 4: {len(py_files)} Python file(s) & {len(ps1_files)} PowerShell file(s) "
            + ("compiled/parsed cleanly; spatial-ai-sidecar & hand_gesture_ml tests OK" if (sidecar_ok and gesture_ml_ok) else "compiled/parsed cleanly")
        )


def check_suite5_webxr_and_build() -> None:
    print("\n=== Suite 5: Browser/WebXR invariants, 14 demo keys, and Vite/TS build ===")
    app_txt = (ROOT / "src/App.tsx").read_text(encoding="utf-8")
    ws_txt = (ROOT / "src/components/Workspace.tsx").read_text(encoding="utf-8")
    hud_txt = (ROOT / "src/components/SpatialLabDemoHud.tsx").read_text(encoding="utf-8")
    store_txt = (ROOT / "src/store.ts").read_text(encoding="utf-8")

    ok = True
    header_m = re.search(r'<header className="top-hud">(.*?)</header>', app_txt, re.S)
    if not header_m:
        fail("Suite 5: Could not find <header className=\"top-hud\"> in src/App.tsx")
        ok = False
    else:
        header_block = header_m.group(1)
        actions_m = re.search(r'<div className="actions"[^>]*>(.*?)</div>\s*</div>\s*</BorderBeam>', header_block, re.S)
        if not actions_m:
            fail("Suite 5: Could not isolate .actions block inside top header in src/App.tsx")
            ok = False
        else:
            actions_block = actions_m.group(1)
            # In JSX ternary (`inXR ? <button.../> : <button.../>`) + Settings `<button.../>`: 3 JSX tags -> 2 rendered buttons
            btn_count = len(re.findall(r"<button\b", actions_block))
            has_xr_ternary = "{inXR ?" in actions_block and "xr-exit" in actions_block and "xr-ar" in actions_block
            has_settings = "⚙️ Configuración" in actions_block
            if not (btn_count == 3 and has_xr_ternary and has_settings):
                fail(f"Suite 5: Top header actions invariant broken (button tags={btn_count}, ternary={has_xr_ternary}, settings={has_settings})")
                ok = False

    if "<SpatialLabDemoHud" not in app_txt:
        fail("Suite 5: <SpatialLabDemoHud /> not mounted in src/App.tsx")
        ok = False
    if "<SpatialLabRoom3D" not in ws_txt:
        fail("Suite 5: <SpatialLabRoom3D /> not mounted in src/components/Workspace.tsx")
        ok = False

    demo_keys = [
        "scene_mesh", "mesh_lod", "ply_export", "camera_feed",
        "depth_npu", "yolo_3d", "spatiallm_layout", "nim_vlm",
        "spatial_notes", "code_studio", "undock_views", "web_preview",
        "carousel_graph_pads", "voice_orb",
    ]
    for k in demo_keys:
        if k not in hud_txt:
            fail(f"Suite 5: Demo key '{k}' missing from src/components/SpatialLabDemoHud.tsx")
            ok = False

    for action in [
        "setDemoMode", "setMeshMode", "setMeshLod", "toggleMeshFrozen",
        "setCameraOn", "setNpuMode", "setRefinedLayoutMode",
        "triggerNimDemo", "spawnSpatialNote", "clearSpatialNotes",
        "markFeatureTested", "setDemoTourRunning", "resetDemoState",
    ]:
        if action not in store_txt:
            fail(f"Suite 5: Store action '{action}' missing from src/store.ts")
            ok = False

    if ok:
        npm_cmd = "npm.cmd" if sys.platform == "win32" else "npm"
        res = subprocess.run([npm_cmd, "run", "build"], cwd=ROOT, capture_output=True, text=True, timeout=300, shell=(sys.platform == "win32"))
        if res.returncode != 0:
            fail(f"Suite 5: npm run build failed (exit {res.returncode}):\n{res.stdout}\n{res.stderr}")
            ok = False
        else:
            print("[PASS] Suite 5: Top header=2 rendered buttons, SpatialLab mounted, 14/14 demo keys verified, npm run build OK")


def main() -> int:
    print("Running full Demo Mode verification...")
    check_suite1_godot_safety()
    check_suite2_godot_contracts()
    check_suite3_scene_integrity()
    check_suite4_python_powershell()
    # Suite 5 (legacy WebXR/Vite app) moved to the `deprecated/webxr` branch.
    print("\n=== Suite 5: Legacy web app ===")
    print("[SKIP] Legacy WebXR/Vite app archived on branch deprecated/webxr")
    print("\n" + ("ALL VERIFICATION SUITES PASSED" if not FAILURES else f"FAILED ({len(FAILURES)} issues)"))
    return 0 if not FAILURES else 1


if __name__ == "__main__":
    raise SystemExit(main())

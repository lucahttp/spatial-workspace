#!/usr/bin/env python3
"""Comprehensive static & build verification suite for all Demo Mode features."""

from __future__ import annotations

import json
import py_compile
import re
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

    ok = True
    for rel, symbols in contracts.items():
        path = GODOT_DIR / rel
        if not path.exists():
            fail(f"Suite 2: Missing script {rel}")
            ok = False
            continue
        txt = path.read_text(encoding="utf-8")
        for sym in symbols:
            if sym.startswith("signal ") or sym.startswith("var ") or sym.startswith("func "):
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
    print("\n=== Suite 4: Python (tempdir) & PowerShell syntax checks ===")
    py_files = sorted((ROOT / "cloud-spatial-ai").rglob("*.py")) + sorted((ROOT / "scripts").rglob("*.py"))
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

    if ok:
        print(f"[PASS] Suite 4: {len(py_files)} Python file(s) & {len(ps1_files)} PowerShell file(s) compiled/parsed cleanly")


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
    check_suite5_webxr_and_build()
    print("\n" + ("ALL VERIFICATION SUITES PASSED" if not FAILURES else f"FAILED ({len(FAILURES)} issues)"))
    return 0 if not FAILURES else 1


if __name__ == "__main__":
    raise SystemExit(main())

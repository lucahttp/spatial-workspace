# Plan de Implementación: Interacción Ambiente MR + Gestos de Manos (Godot 4.7.2 + PICO 4 Ultra)

**Fecha:** 2026-12-14  
**Modelo de ejecución delegado:** `opencode` / `opencode-go/deepseek-v4.1-flash`  
**Basado en:**
- [guia-interaccion-ambiente-mr.md](file:///C:/Users/lucas/spatial-workspace/reports/interaction/guia-interaccion-ambiente-mr.md) (Sprints S1–S4)
- [08-gestos-manipulacion-mr.md](file:///C:/Users/lucas/spatial-workspace/reports/interaction/08-gestos-manipulacion-mr.md) (Prioridades P0–P3)

---

## Arquitectura por Olas (Cero Solapamiento de Archivos)

### Ola 1 — 6 Workers Paralelos (`opencode/opencode-go/deepseek-v4.1-flash`)

| Worker ID | Responsabilidad | Archivos Exclusivos |
|---|---|---|
| `w1_hand_robustness` | Umbrales relativos (`get_hand_joint_radius` / palm span), validación `get_hand_joint_flags`, debounce release 75 ms, tracking freeze 75 ms + gracia 15 ms, vocabulario 6 gestos (sin middle-pinch grip), arbitraje directo ≤0,55 m / indirecto >0,80 m, cono 6–8°/12–14°, proxy depth-only de manos + predicción 1 frame + touch limiting ≤2 mm | `scripts/xr/hand_pose_engine.gd`, `scripts/xr/xr_manager.gd`, `scripts/xr/hand_visuals.gd` |
| `w1_fast_room_mapping` | `auto_start=false`, `LOD_COARSE`, query 300/500 ms, cola presupuestada ≤2 ms/frame (máx. 2 bloques/frame), colisión OBB en scan y `ConcavePolygonShape3D` diferida en freeze (<1.5 m, ≤5000 tris), escaneo guiado 10 s + auto-freeze ≥70 %, oclusión inflada 1.2 cm excluyendo `human` y sin `render_priority=-10`, planos activos sin ocultarse al primer bloque, consumo de `scene_entity_updated` / `plane_entity_updated`, decals de sombra, `probe_anchor_extensions()`, persistencia atómica `user://spatial_anchors.json`, telemetría en `SpatialLab` | `scripts/xr/pico_spatial_mesh_manager.gd`, `scripts/xr/spatial_environment.gd`, `scripts/ui/spatial_lab_panel.gd` |
| `w1_snap_poke_manipulation` | Máquina `PlacementState` (`FLOATING_AUTO_FACE`, `DRAGGING`, `SURFACE_LOCKED`, `ANCHORED_FALLBACK`), snap magnético captura 8–12 cm + dwell 150 ms + histéresis despegue 18–25 cm / >30° + pop 0.3 s, `surface_locked` pausando auto-face, deadzone bimanual 1 cm/3% y 3°, no mover layout en hover, poke solo índice con histéresis 8/20 mm + recorrido 7 mm + touch limiting, audio en `hit_world_pos`, snap/lock en notas | `scripts/ui/spatial_panel_3d.gd`, `scripts/ui/spatial_volume_3d.gd`, `scripts/ui/spatial_viewport_bridge.gd`, `scripts/workspace/spatial_notes.gd` |
| `w1_deixis_multimodal` | Buffer temporal de muestras de puntero (1500 ms), fusión deíctica `object`/`surface`/`point` (`-350..+350 ms`, prórroga `-700..+900 ms` ×0.8), fórmula `S = 0.50*mano + 0.30*mirada + 0.20*contexto`, conos 6°/12° y 8°/14°, tiers `auto`/`preview`/`ask` + divergencia >18°, contexto LLM compacto ≤400 tokens, colocación por voz priorizando rayo de mano + superficies semánticas + keep-out `DOOR/WINDOW/HUMAN`, cola diferida 200 ms si mano arrastra, `last_explicit_intent_ms` + undo 6 s | `scripts/workspace/spatial_scene_registry.gd`, `scripts/workspace/spatial_object_controller.gd` |
| `w1_occlusion_web_audio_ui` | `OpenXRCompositionLayerQuad` Modo A (`alpha_blend=true, sort_order=1` + fade proximidad) y Modo B (`enable_hole_punch=true, sort_order=-1, alpha_blend=false`), botones de scroll Web/PDF, eliminación de centinela `Vector3.ZERO` en `SpatialAudio` (`NON_SPATIAL = INF`) + feedback `play_poke_contact`/`play_mode_switch`/`play_invalid`/`play_snap_lock`, constantes ergonómicas 66 px gaze / 22 px spacing / 26–34 px pared, recorrido 7 mm en menús de mano, suspensión 800 ms + `surface_locked` en `SpatialFaceUser` | `scripts/ui/spatial_web_panel_3d.gd`, `scripts/audio/spatial_audio.gd`, `scripts/ui/visionos_theme.gd`, `scripts/xr/hand_palm_menu.gd`, `scripts/xr/hand_gauge_menu.gd`, `scripts/xr/spatial_face_user.gd` |
| `w1_settings_physics_config` | Reglas Live JSON: `dominant_hand`, `one_handed_mode`, `targeting_priority`, `mesh_scan_query_ms`, `mesh_auto_freeze_sec`, `pinch_release_debounce_ms`, `snap_capture_cm`, `snap_detach_cm`, `web_composition_mode`; habilitar `Jolt Physics` en `[physics]` manteniendo `spatial_entity/enabled=false` | `scripts/xr/spatial_settings_manager.gd`, `project.godot` |

### Ola 2 — Integración Workspace & GPT Live (`opencode/opencode-go/deepseek-v4.1-flash`)
- `w2_workspace_integration`: `scripts/workspace/workspace.gd`, `scripts/ai/gpt_live_client.gd`
  - Conectar `interaction_mode_changed`, alimentar `record_pointer_sample`, propagar nuevas reglas a XR/Mesh/Paneles/WebPanel, usar `build_compact_llm_context`, acciones `scan_room_quick` / `freeze_room_scan`, persistir/restaurar `user://spatial_anchors.json`, evitar franja `0.50–0.80 m` al spawnear UI.

### Ola 3 — Smoke Tests & API Contracts (`opencode/opencode-go/deepseek-v4.1-flash`)
- `w3_smoke_tests_contracts`: `scenes/dev/demo_smoke_test.gd`, `scripts/verify_demo_features.py`
  - Pruebas automatizadas headless de todas las métricas, máquinas de estado, persistencia y contratos de Suite 2.

### Ola 4 — Verificación Total + Build & Deploy PICO 4 Ultra Standalone
- `demo_smoke_test.gd` -> `GODOT_DEMO_SMOKE_TEST_OK` (`exit 0`, 0 `SCRIPT ERROR`)
- `verify_demo_features.py` -> `ALL VERIFICATION SUITES PASSED` (`exit 0`)
- `build_and_install_pico.ps1` -> APK instalado en PICO 4 Ultra (`adb logcat` limpio, OpenXR + passthrough activos)

---

## Criterios de Aceptación Cuantitativos
- Presupuesto de reconstrucción de malla MR: **≤2.0 ms/frame** (pico ≤4 ms), **máx. 2 bloques/frame**, `LOD_COARSE` durante escaneo, auto-freeze al ≥70 % o 10–15 s.
- Planos OpenXR activos para colisión aunque llegue la malla; sin bloques `human` en oclusión estática; sin `render_priority = -10`.
- Gestos robustos: 6 gestos principales (sin middle-pinch grip), debounce de suelta **75 ms**, gracia post-tracking **15 ms**, arbitraje directo `≤0.55 m` / indirecto `>0.80 m`, touch limiting visual `≤2 mm`.
- Deixis multimodal: ventana temporal `-350..+350 ms`, score `0.50*mano + 0.30*mirada + 0.20*contexto`, mano > voz > automatismos (suspensión 800 ms, cola 200 ms).
- Ergonomía: gaze targets `>=66 px` (`~3° @1.25 m`), spacing `>=22 px`, recorrido botón `7 mm`.

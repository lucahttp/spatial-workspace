# Estado de implementación PICO UI/UX (22 dic 2026)

Implementación del backlog PICO derivado de [00-sintesis-aplicabilidad-uiux.md](../reports/pico-ux-research-2026-12/00-sintesis-aplicabilidad-uiux.md) y [checklist-uiux-pico.md](../reports/pico-ux-research-2026-12/checklist-uiux-pico.md), ejecutada por un ejército de 8 subagentes de implementación + 2 revisores, con integración y pruebas locales.

## 1. Mapa de paquetes implementados

| WP | Subagente | Módulos / archivos | Qué resuelve |
|---|---|---|---|
| **WP1** | Tokens PICO | `scripts/ui/pico_ui_tokens.gd`, `visionos_theme.gd`, `visionos_motion.gd`, fixes en `spatial_ui_renderer_2d.gd` y `spatial_web_panel_3d.gd` | Escala tipográfica PICO 12/14/16/20/24/32/40, mínimo 12 px, line-heights, hot-spot 56, motion <300 ms / 300–800 ms, Snack/augment/toolbar, ventana planar 1280×720×640 a 1.75 m, volumétrica 960³, audio default 0.5; corrige las 3 excepciones <12 px; `reduced_motion` acorta transiciones grandes. |
| **WP2** | Ergonomía + launcher/carrusel | `scripts/ui/pico_ergonomics.gd`, `launcher_volume.gd`, `document_carousel_3d.gd` | Helpers angulares/FOV/hit-target/banda de distancia; `MIN_SCALE` del launcher 0.55→0.78 + hit collider 20 % más alto (tile ~3.3° a 1.18 m); carrusel radio 0.42→0.78 m, paso 0.38→0.28 rad, snap/reduced motion y reporte de confort. |
| **WP3** | Tarjeta de resultado 3D | `scripts/workspace/orb_result_card.gd` + integración en `workspace.gd` | Tarjeta 3D tras ejecutar 3D: Guardar en bandeja / Anclar al proyecto / Otra variante / Descartar; señal `action_selected`; acciones reales en Workspace con historial/undo. |
| **WP4** | Pines de proyecto | `scripts/projects/project_pin_service.gd`, `project_map_panel.gd`, `project_maplibre_map.gd`, `caba_barrios_map.gd` + integración | Validación CABA, barrio por lat/lon, pin normalizado, nodo Idea Map, merge/remove, overlay custom en mapa nativo/fallback y hit-test; `project_add_pin` en Workspace, runtime, MCP y safety gate. |
| **WP5** | Palma + gesto de sistema PICO | `scripts/xr/pico_system_gesture_guard.gd` + integración en `xr_hand_input_processor.gd` y `xr_manager.gd` | Invocación de palma deliberada (hold 0.38 s, altura ≥ head−0.45 m, orientación, cooldown, gracia); durante gesto de sistema (mirar palma + pinza = Home) se cierran menús y se pausan puntero/trigger/grip/microgestos con gracia de reanudación (350 ms). Hook `set_system_gesture_active`. |
| **WP6** | Snack + Coach Mark | `scripts/ui/pico_snack_bar.gd`, `pico_coach_mark.gd` | Componentes 2D reutilizables: Snack abajo a 32 px, máx 480 px, auto-cierre 4 s sin acción, uno a la vez, no roba foco; Coach Mark no bloqueante, máx 2 acciones, no pausa el árbol. |
| **WP7** | Capabilities + MR Safeguard | `scripts/xr/pico_capability_provider.gd`, `scripts/ui/mr_safeguard_controller.gd` + integración en `workspace.gd` | Perfiles PICO 4 Ultra / 4 Pro / Enterprise / Space Pro / OpenXR genérico; gaze-pinch solo si hay eye tracking; fallbacks; recomendación `hand_ray`; controller MR: passthrough siempre visible, translúcido si el usuario se aleja >1 m del origen, histéresis 0.85 m + delay 1 s, audio default 0.5; Workspace expone `get_xr_capabilities()`, `get_pointer_mode_recommendation()`, `get_mr_safeguard_state()`. |
| **WP8** | Agent Studio / Side Chat PICO | `agent_studio_window.gd` | Send/Stop excluyentes en idle/streaming/error, estilos Primary/Danger, hit areas 56/48 px, tooltips, fonts ≥12, getter `get_side_chat_context()`; se preservó el contexto real ya inyectado. |

## 2. Integración en Workspace / ProjectWorkspace

- **Propuesta + resultado 3D:** `SpatialProjectSession` (estado único, PendingProposal con TTL/invalidación/idempotencia), `OrbIntentParser`, `OrbProposalCard` (Dale/Cancelar/Cambiar), `OrbResultCard` (post-ejecución) y `SpatialActionRegistry`.
- **Voz:** el Orbe usa STT 3-tier + parser local; GPT Live como fallback. `confirm_action` (pulgar arriba) solo confirma propuesta activa. Quick actions explícitas ejecutan directo.
- **Proyecto:** señales conectadas, foco real en campo cómodo, Idea Map bidireccional + tethers, context strip nativo en Website/Chat/PDF, historial undo/redo de selección/local/foco, y comandos `project_add_web`, `project_add_pdf`, `project_add_pin`, `project_add_dynui`, `project_link_idea` con manifest, Idea Map, Bandeja/Spotlight y safety gate.
- **3D:** procedencia honesta (catálogo CC0 vs procedural/OpenSCAD), anclaje persistente (`anchor_generated_part`, `_spawn_3d_item`) y guardado/descarte/variante desde la tarjeta de resultado.
- **Contexto de agente:** bloque `CONTEXTO_XR` inyectado en Agent Studio/Side Chat; Side Chat usa contexto real de proyecto/foco.
- **PICO:** tokens, ergonomía, política de palma/guard de sistema, capability provider, MR safeguard state, Snack/Coach Mark y Agent Studio PICO UX.

## 3. Pruebas (headless, 22 dic 2026)

| Suite | Resultado |
|---|---|
| `scenes/dev/unit_tests_suite.gd` | **356 checks OK** |
| `scenes/dev/gesture_suite_test.gd` | **118 checks OK** |
| `scenes/dev/pico_ux_test.gd` | **296 checks OK** |
| `scenes/dev/demo_smoke_test.gd` | **OK** |
| `scenes/dev/project_workspace_smoke_test.gd` | **OK** |
| `scenes/dev/orb_coupling_test.gd` | **OK** (incluye resultado 3D, pins, dynui, web/PDF, contexto, capabilities) |
| `scenes/dev/pico_design_tokens_test.gd` | **OK (130 checks)** |
| `scenes/dev/pico_ergonomics_test.gd` | **OK** |
| `scenes/dev/orb_result_card_test.gd` | **OK** |
| `scenes/dev/project_pin_service_test.gd` | **OK (42 checks)** |
| `scenes/dev/pico_palm_policy_test.gd` | **OK (84 checks)** |
| `scenes/dev/pico_components_test.gd` | **OK** |
| `scenes/dev/pico_capability_safeguard_test.gd` | **OK (88 checks)** |
| `scenes/dev/agent_studio_pico_ux_test.gd` | **OK (39 checks)** |
| `scripts/verify_demo_features.py` | **ALL VERIFICATION SUITES PASSED** (158 `.gd` parseados al cierre de WP1–WP8; 167 en la verificación final de la sección 6) |
| `tools/spatial-mcp-bridge/test_bridge.mjs` | **15/15 OK** |
| APK PICO | reconstruido con `build_and_install_pico.ps1 -BuildOnly` OK — `builds/pico/SpatialWorkspace-Pico4Ultra.apk` |

> Resultados finales tras la segunda ronda (WP11–WP15) y el rebuild del APK: ver sección 6.

## 4. Checklist PICO: qué queda cubierto y qué no (actualizado tras WP11–WP15)

**Cubierto:**
- FOV/ventana/targets/tipografía mínima/motion tokens: **cubierto a nivel tokens, helpers y tests**; los 3 overrides <12 px corregidos; launcher y carrusel ajustados.
- Palma/gesto de sistema: **política y guard implementados e integrados en el pipeline de manos**, más el hook `set_system_gesture_active` y el tool de harness/MCP `xr_test_set_system_gesture`; falta prueba física en visor OS 5/OS 6.
- MR Safeguard: **controller + estado/telemetría + passthrough siempre visible + aplicación visual de alpha** (`MRSafeguardVisualApplier` sobre paneles 3D y web/escena); falta validar legibilidad real en passthrough claro/oscuro en visor.
- Agent Studio/Side Chat: **Send/Stop, targets, tooltips, contexto real**.
- Snack/Coach Mark: **componentes listos y testeados**; Captions: `PicoCaptionOverlay` + `PicoCaptionCard` integrados en Workspace (transcripciones GPT Live/STT y respuestas cortas del Orbe), configurables por `captions_enabled`/`captions_font_scale`, con `audio_volume` default 0.50.
- Pines, DynUI, web, PDF, link idea y comparación (`project_compare`) agregables/consultables: **cubierto con undo/redo, MCP y safety gate**.
- 3D anclado: metadatos `description`/`scad_code`/`source_url`/`from_part_id`; recarga GLB CC0 u OpenSCAD con fallback procedural; undo re-adopta el nodo como parte generativa efímera y redo consume esa copia para no duplicar.

**Pendiente / fuera de esta iteración:**
- Validación en PICO 4 Ultra y PICO Space Pro/OS 6 (ADB sigue sin dispositivo): conflicto real de palma, legibilidad de captions/translucidez MR en passthrough claro/oscuro, SSQ, Performance Tuner 72 vs 90 Hz, MR Safeguard visual al caminar >1 m.
- Gesto de sistema en PICO 4 Ultra/OS 5: no hay evento de sistema expuesto; hoy se activa por harness/MCP y queda listo para conectar la fuente real en OS 6.
- Tool Bar/Augment unificados en todas las ventanas (se mantiene el chrome mínimo previo GrabBar + CloseOrb + ornamento/overflow; no se hizo una pasada completa de consolidación de botones Web/PDF/Mapa).
- Modo accesible completo (flujo de una mano, perfil de posturas) más allá de captions/volumen 50%/reduced motion ya cubiertos.
- `project_add_pin` no crea interactions en el mapa nativo sobre dispositivos con MapLibre nativo sin validar en visor (overlay probado en headless/fallback; el código nativo fue revisado por API, no ejecutado en PICO).
- Overrides tipográficos 12–17 px que cumplen PICO pero no el piso 18 del theme: quedan como deuda de tokenización (no se cambió el theme global para no romper usos existentes).


## 5. Review de integración y fixes aplicados (23 dic 2026)

- **Foco vs propuesta “Dale”:** un cambio de foco ya no invalida la propuesta pendiente (solo cambia `seq` y actualiza `context_seq`); los cambios de selección de barrio/local siguen invalidando. Test unitario actualizado.
- **3D anclado de catálogo web:** al recargar/redo, `_spawn_3d_item` reconstruye el placeholder procedural y vuelve a pedir el GLB público si `provenance == catalogo_cc0` y hay `source_url`.
- **Variante 3D:** `create_object_3d` devuelve `description` y la tarjeta de resultado la conserva para “Otra variante”.
- **Mensajes de propuesta:** `_confirm_pending_proposal` ahora compara los reasons reales (`timeout`, `context_changed`).
- **Capabilities:** `detect_profile` recibe `runtime_name`/`os_version` (Android→PICO 4 Ultra; override por `SPATIAL_XR_PROFILE`).
- **MR Safeguard:** ~~el estado se registra sin anunciar una translucidez visual que todavía no se aplica al render~~ → resuelto en WP11 (ver sección 6): `MRSafeguardVisualApplier` aplica alpha por escena/panel.
- **Gesto de sistema:** el hook `set_system_gesture_active` está integrado en `XRManager`/procesador de manos; en PICO 4 Ultra/OS 5 no hay evento de sistema expuesto, así que la fuente debe conectarse en OS 6 o por el test harness/MCP (WP13).
- **Deuda conocida (actualizada en sección 6):** undo/redo de 3D anclado, `project_compare`, captions/accesibilidad y MR Safeguard visual quedaron resueltos en WP11–WP15; permanecen Tool Bar/Augment unificados, validación física en visor por ADB desconectado y OpenSCAD refinado sin recompilar en headless/sin sidecar.


## 6. Segunda ronda 23 dic 2026 — WP11–WP15 (mrmeseeks + implementación)

Se ejecutaron los tres mrmeseeks pedidos con consignas públicas y genéricas (sin acceso a archivos/rutas/código/datos): Beam (diseño), Iceman (QA) y Savant (comparativa de plataformas). Salida en [MRMESEEKS-PUBLIC-RESEARCH-2026-12-23.md](MRMESEEKS-PUBLIC-RESEARCH-2026-12-23.md). A partir de ello se implementó:

| WP | Archivos principales | Qué resuelve | Prueba propia |
|---|---|---|---|
| **WP11** | `scripts/ui/mr_safeguard_visual_applier.gd`; `spatial_panel_3d.gd`, `spatial_web_panel_3d.gd`, `workspace.gd` | Aplica `scene_alpha` del `MRSafeguardController` a paneles 3D/web y escena; restauran estado y status (“MR Safeguard: escena translúcida (>1 m del origen)” / “escena restaurada”); passthrough nunca se oculta. | `scenes/dev/mr_safeguard_visual_test.gd`: **32 checks OK** |
| **WP12** | `scripts/workspace/workspace_generative_host.gd`, `scripts/projects/project_workspace.gd`, `scripts/workspace/workspace.gd` | Persiste `description`/`scad_code`/`source_url`/`from_part_id`; al recargar re-solicita GLB CC0 o compila OpenSCAD (no headless) con placeholder procedural; undo re-adopta el nodo anclado a generativos efímeros y redo consume la copia restaurada. | `scenes/dev/anchor_fidelity_test.gd`: **OK**; `orb_coupling_test.gd` (undo/redo restore+consume) |
| **WP13** | `scripts/ai/spatial_xr_test_harness.gd`, `scripts/ai/spatial_safety_gate.gd`, `tools/spatial-mcp-bridge/server.mjs`, `test_bridge.mjs` | Tool `xr_test_set_system_gesture` (safety gate: XR_TEST_INPUT_TOOLS) que activa/desactiva `XRManager.set_system_gesture_active`; scene dump y telemetría exponen `system_gesture`; `_clear_overrides` lo desactiva. | `scenes/dev/system_gesture_harness_test.gd`: **38 checks OK**; bridge **15/15** |
| **WP14** | `scripts/ui/pico_caption_overlay.gd`, `pico_caption_card.gd`, `scripts/xr/settings_schema.gd`, `workspace.gd`, `workspace_voice_tools.gd`, `workspace_agent_runtime.gd` | Captions/subtítulos espaciales no interactivos (tarjeta 3D 0.56×0.135 m a 1.4 m, viewport apagado oculta); muestra transcripción de usuario (GPT Live/STT) y respuestas del Orbe (“¿Dale para…?”, “Listo: …”, “Propuesta cancelada”); `captions_enabled` default true, `captions_font_scale` 0.8–1.5 y `audio_volume` default 0.50. | `scenes/dev/pico_accessibility_test.gd`: **OK**; `orb_coupling_test.gd` (captions) |
| **WP15** | `scripts/projects/project_compare_service.gd`, `project_workspace.gd`, `workspace.gd`, `workspace_agent_runtime.gd`, `spatial_safety_gate.gd`, `server.mjs`, `test_bridge.mjs` | Comparación de barrios/locales/mixto con resumen y context line; `project_compare` en Workspace, voz (“compará …”), Spotlight y MCP; safety gate READ_ONLY/NON_MUTATING/GUIDE_ALLOWED; tool MCP `project_compare`. | `scenes/dev/project_compare_service_test.gd`: **98 checks OK**; `orb_coupling_test.gd` (API/voz/MCP/Spotlight) |

### Pruebas finales (23 dic 2026, post-integración y rebuild)

| Suite | Resultado |
|---|---|
| `scenes/dev/unit_tests_suite.gd` | **356 checks OK** |
| `scenes/dev/gesture_suite_test.gd` | **118 checks OK** |
| `scenes/dev/pico_ux_test.gd` | **296 checks OK** |
| `scenes/dev/demo_smoke_test.gd` | **OK** |
| `scenes/dev/project_workspace_smoke_test.gd` | **OK** |
| `scenes/dev/orb_coupling_test.gd` | **OK** (150 aserciones en código; incluye compare API/voz/MCP/Spotlight, captions, undo/redo 3D anclado, gesto de sistema sobre el `XRManager` real) |
| `scenes/dev/pico_design_tokens_test.gd` | **130 checks OK** |
| `scenes/dev/pico_ergonomics_test.gd` | **OK** |
| `scenes/dev/orb_result_card_test.gd` | **OK** |
| `scenes/dev/project_pin_service_test.gd` | **42 checks OK** |
| `scenes/dev/pico_palm_policy_test.gd` | **84 checks OK** |
| `scenes/dev/pico_components_test.gd` | **OK** |
| `scenes/dev/pico_capability_safeguard_test.gd` | **88 checks OK** |
| `scenes/dev/agent_studio_pico_ux_test.gd` | **39 checks OK** |
| `scenes/dev/anchor_fidelity_test.gd` | **OK** |
| `scenes/dev/mr_safeguard_visual_test.gd` | **32 checks OK** |
| `scenes/dev/pico_accessibility_test.gd` | **OK** |
| `scenes/dev/project_compare_service_test.gd` | **98 checks OK** |
| `scenes/dev/system_gesture_harness_test.gd` | **38 checks OK** |
| `scripts/verify_demo_features.py` | **ALL VERIFICATION SUITES PASSED** (167/167 `.gd`, 66 contratos, 4/4 `.tscn`, 58/58 `%UniqueName`, sidecar/tests OK) |
| `tools/spatial-mcp-bridge/test_bridge.mjs` | **15/15 OK** |
| APK PICO | reconstruido con `build_and_install_pico.ps1 -BuildOnly` OK — `builds/pico/SpatialWorkspace-Pico4Ultra.apk`, 121,342,728 bytes, 23/12/2026 08:28:20 |

### Límites vigentes al cierre

- **Validación física bloqueada:** `adb devices` vacío al inicio/fin de la ronda; el APK se reconstruyó y firmó pero no se instaló ni probó en PICO 4 Ultra. Quedan por validar en visor: conflicto real de palma/gesto de sistema, legibilidad de captions y alpha MR en passthrough claro/oscuro, SSQ, Performance Tuner 72 vs 90 Hz y pines nativos MapLibre.
- **Gesto de sistema:** PICO 4 Ultra/OS 5 no expone evento de sistema; el hook se opera por harness/MCP (`xr_test_set_system_gesture`) y queda listo para OS 6.
- **OpenSCAD al recargar/redo:** en headless o sin sidecar/runtime no se recompila; se conserva el placeholder procedural con `scad_code` y procedencia.
- **Refinamientos posteriores:** Tool Bar/Augment unificados en todas las ventanas, modo accesible completo/perfil de posturas, revisión de handlers de palma y P2 de gestos (momentum poke, `TargetEntity`/`claim_poke`, perfiles de sensibilidad).

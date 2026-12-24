# Estado de implementación — acoplamiento e interacción (22 dic 2026)

Complementa a [WORKSPACE-COUPLING-INTERACTION-RESEARCH.md](WORKSPACE-COUPLING-INTERACTION-RESEARCH.md) y [MRMESEEKS-PUBLIC-RESEARCH-2026-12-22.md](MRMESEEKS-PUBLIC-RESEARCH-2026-12-22.md).

## Implementado en esta iteración

### 1. Sesión de proyecto única y señales conectadas
- **Nuevo:** `scripts/projects/spatial_project_session.gd` (`SpatialProjectSession`): selección barrio/local, foco, Idea Map, modalidad activa, `seq` de frescura, `PendingProposal` con TTL, confirmación idempotente, cancelación, expiración e invalidación por cambio de contexto, snapshot y packet de contexto compacto.
- `SpatialProjectWorkspace` recibe la sesión compartida en `setup(workspace, session)`; `Workspace` la crea y la comparte.
- `workspace.gd` conecta `project_loaded`, `project_closed`, `barrio_selection_changed`, `local_selection_changed` e `item_focused` y actualiza el contexto del Orbe.
- `ProjectWorkspace` expone `get_session()`, `get_context_text()`, `get_context_snapshot()` y `get_all_panels()`.

### 2. “Dale” real y flujo de voz del Orbe
- **Nuevo:** `scripts/workspace/orb_intent_parser.gd`: parser ES/EN offline para `search_3d_models`, `create_object_3d`, `confirm`, `cancel` (con variantes “dale”, “cancelá”, “hacelo”, conteo “un/dos/tres/cuatro”).
- **Nuevo:** `scripts/workspace/orb_proposal_card.gd`: tarjeta 3D anclada al Orbe con SubViewport, QuadMesh, `SpatialViewportBridge` y botones **Dale / Cancelar / Cambiar**; funciona con rayo+pinch, poke directo y controlador; emite `confirmed`, `cancelled`, `change_requested`.
- `workspace.gd`:
  - `submit_voice_command` ahora crea una propuesta pendiente para frases 3D; solo ejecuta al confirmar.
  - `confirm_pending_proposal` / `cancel_pending_proposal` públicos; `has_pending_proposal()`, `get_pending_proposal()`, `get_last_proposal_result()`, `get_proposal_card()`, `get_session()`.
  - `_tick_pending_proposal()` en `_process` expira propuestas vencidas.
  - `execute_orb_action()` ejecuta directo quick actions explícitas; `_propose_orb_action()` arma la propuesta con copy honesto (catálogo CC0 / procedural).
  - `anchor_generated_part()` ancla un 3D generado al proyecto (ver punto 5); voz “anclar al proyecto”.
- Orbe: nueva etiqueta de contexto (`set_context_text/get_context_text`) sobre el orbe; la burbuja “¿Dale?” acompaña a la tarjeta y se reemplaza por “Dale” al ejecutar.
- `workspace_agent_runtime.gd`:
  - `start_dictation_for(target) -> bool`, con cambio de target y toggle.
  - `open_controller_voice_pressed` del Orbe intenta primero STT 3-tier + parser local; GPT Live queda como fallback.
  - `_on_stt_transcription_ready` enruta target `orb` (rama que antes era inalcanzable) y Spotlight 3D hacia `submit_voice_command`.
- `workspace_voice_tools.gd`: `confirm_action` (pulgar arriba) solo confirma una propuesta pendiente; sin propuesta no guarda anclas ni ejecuta nada.
- Quick actions de Spotlight: “Buscar modelos 3D” y “Armar silla” ejecutan directo vía `SpatialActionRegistry` y `execute_orb_action` (el clic explícito es consentimiento; no hay doble confirmación).

### 3. Foco real, Idea Map bidireccional, contexto y contexto de agente
- `focus_item(item_id, record_history=false)`:
  - despierta/abre/saca de bandeja; si el panel quedó fuera de ±35° H / ±22° V o fuera de rango 0,65–2,40 m, lo reubica en el campo cómodo (~1,15–1,45 m) mirando al usuario; si ya está cómodo no lo mueve;
  - actualiza la sesión, emite `item_focused`, pulsa el/los nodos del Idea Map vinculados y los tethers punteados (camino inverso);
  - se registra en historial con undo/redo cuando se invoca desde voz/Spotlight/MCP (`project_focus_item`).
- `workspace.gd` conecta `panel_clicked`/foco de paneles de proyecto y los incluye en `_on_panel_focused` para dim de foco.
- `idea_graph_3d.gd`: `set_highlighted_target(item_id, hold_ms)`, `get_highlighted_target()`, `get_nodes_for_target()`, `upsert_project_node()`, `remove_project_node()`; `get_active_tether_node()` prioriza lock → hover → highlight inverso.
- `spatial_web_panel_3d.gd`: **context strip nativo** (`set_project_context`, `get_project_context`) para Website, Chat y PDF; `_send_web_state` ya no inyecta JS en páginas cross-origin (`mode != html`).
- Selección de barrio/local: registrada en `SpatialActionHistory` con undo/redo; undo de barrio y de local probado; `select_barrio` no duplica historia si el valor no cambió.
- `agent_studio_window.gd`: `set_context_prefix()` inyecta el bloque `CONTEXTO_XR` en cada prompt (Agent Studio y Side Chat); `open_side_chat()` usa el contexto real del proyecto/foco en el encabezado en vez de un título display-only; `build_agent_context_block()` en Workspace arma el packet con proyecto, selección, foco, Idea Map, acciones recientes y frescura.

### 4. “Agregar al proyecto” desde Spotlight/agente/MCP
- `ProjectWorkspace.add_project_web(url, title, options)`: crea ítem web, panel, carga URL, nodo fuente en Idea Map, guarda en manifest, registra undo/redo.
- `ProjectWorkspace.add_project_pdf(rel_path, title, options)`: valida asset relativo existente, crea ítem PDF y nodo; rechaza assets inexistentes.
- `ProjectWorkspace.link_project_idea(item_id, label, options)` y `remove_project_idea_link(node_id)`.
- `ProjectWorkspace.anchor_generated_node(...)` + `_spawn_3d_item(...)`: ítems `type:"3d"` persistentes en manifest; reconstruyen el objeto procedural al recargar.
- Wrappers en Workspace: `project_add_web`, `project_add_pdf`, `project_link_idea`.
- Runtime: `_on_spotlight_action("project_add_web"/"project_add_pdf"/"project_link_idea")`, `execute_mcp_tool` con los mismos nombres.
- Spotlight: al escribir una URL agrega el resultado **“Agregar al proyecto”** además de “Abrir en Browser”.
- MCP bridge (`tools/spatial-mcp-bridge/server.mjs`): nuevas tools `project_add_web`, `project_add_pdf`, `project_link_idea`; `test_bridge.mjs` actualizado.
- `SpatialSafetyGate`: las tres acciones son reversibles de bajo riesgo (0,18 / 0,16 / 0,12) en modo drive; siguen bloqueadas en guide/dry-run según corresponda.

### 5. 3D honesto, procedencia y anclaje
- `web_3d_model_fetcher`/`workspace_generative_host`: búsqueda etiquetada como **catálogo CC0 (Khronos glTF-Sample-Assets)**, con `provider`, `provenance`, `source` por modelo y en el resultado; toast “Catálogo 3D CC0”.
- Creación procedural reporta `generator:"procedural"` y `provenance:"Procedural multiparte (+ OpenSCAD)"`; metadatos en el volumen.
- `anchor_generated_part(part_id, options)`: re-parenta el volumen generado al proyecto, le asigna ítem persistente, nodo de Idea Map, tarjeta en Bandeja/Spotlight, metadatos de procedencia, foco y entrada de historial; undo lo quita, redo lo reconstruye desde el manifest.
- Los 3D no anclados siguen siendo efímeros (no ensucian el manifest).

### 6. Registro de acciones
- **Nuevo:** `scripts/workspace/spatial_action_registry.gd`: registro declarativo de acciones con label, riesgo, necesidad de confirmación por voz, intención, quick action, binding de voz/gesto/controlador y handler.
- `workspace_agent_runtime._execute_registered_quick_action(qid)` centraliza todas las quick actions de Spotlight (recenter, desktop, scan, space mode, undo/redo, new thread, mic mute, 3D).
- Incluye mapeos de palma (`action_for_palm_action`) y de intenciones (`get_action_for_intent`).

## Pruebas y verificación (headless, 22 dic 2026)

| Suite | Resultado |
|---|---|
| `scenes/dev/unit_tests_suite.gd` | **356 checks OK** (incluye parser, sesión/propuesta, registro de acciones, tarjeta 3D, contexto) |
| `scenes/dev/gesture_suite_test.gd` | **118 checks OK** |
| `scenes/dev/pico_ux_test.gd` | **296 checks OK** |
| `scenes/dev/demo_smoke_test.gd` | **OK** |
| `scenes/dev/project_workspace_smoke_test.gd` | **OK** |
| `scenes/dev/orb_coupling_test.gd` (nuevo) | **OK** — señales, sesión, context strip, historial, foco real, reverse tethers, propuesta/Dale por voz/botón/gesto/STT, cancelación, doble Dale, quick actions, agent context, add web/PDF, link idea, anchor 3D y persistencia |
| `scripts/verify_demo_features.py` | **ALL VERIFICATION SUITES PASSED** (141 `.gd` parseados, 66 contratos, 4 `.tscn`) |
| `tools/spatial-mcp-bridge/test_bridge.mjs` | **15/15 OK** (incluye las nuevas tools) |

## Pendiente / límites

- **Validación en PICO 4 Ultra:** `adb devices` sigue vacío; el APK se reconstruyó (`builds/pico/SpatialWorkspace-Pico4Ultra.apk`, build `-BuildOnly` OK) pero no se instaló ni probó en dispositivo en esta iteración. Los umbrales finos de la tarjeta (tamaño, TTL 18 s) y la ergonomía real de manos/controlador deben validarse con el dispositivo conectado.
- **UI de resultado 3D:** ~~falta exponer “Anclar al proyecto” como botón~~ → resuelto en la actualización del 23 dic: `OrbResultCard` (Guardar/Anclar/Variante/Descartar).
- **Pines y DynUI dinámicos:** ~~`project_add_pin`, `project_add_dynui` y `project_compare` siguen sin implementarse~~ → `project_add_pin`/`project_add_dynui` quedaron implementados en la ronda PICO UI/UX y `project_compare` en WP15 (ver actualización final).
- **Migración completa de menús:** el registro ya centraliza quick actions y mapea acciones de palma, pero `_on_palm_menu_action` y `_on_right_hand_*` todavía tienen handlers propios; no se añadieron Spotlight/Voz a la palma izquierda por defecto para no romper el layout 2×3 y sus pruebas existentes.
- **P2 de gestos:** momentum poke al soltar, `TargetEntity`/`claim_poke` y perfiles de sensibilidad por escenario quedan como refinamiento posterior; la base de hover/claims/rest-zone ya estaba y no se regresionó.
- **Suite PICO device:** los umbrales finos de la tarjeta (tamaño, TTL 18 s) deben ajustarse con pruebas reales de manos/controlador en PICO.

---

## Actualización 23 dic 2026 — ejército de 8 subagentes + revisión

Se implementó además el backlog PICO UI/UX y se cerraron los pendientes anteriores. Detalle completo y checklist en [PICO-UIUX-IMPLEMENTATION-STATUS.md](PICO-UIUX-IMPLEMENTATION-STATUS.md).

- **Tarjeta de resultado 3D:** `orb_result_card.gd` + integración en Workspace (Guardar en bandeja / Anclar al proyecto / Otra variante / Descartar).
- **Pines y DynUI:** `project_add_pin` (PinService + overlay en mapa + Idea Map + MCP) y `project_add_dynui` implementados; `project_compare` implementado en WP15 (ver actualización final).
- **PICO tokens/ergonomía:** `PicoUiTokens`, `PicoErgonomics`, fixes <12 px, launcher `MIN_SCALE=0.78`, carrusel radio 0.78/paso 0.28/reduced motion.
- **Palma / gesto de sistema:** `PicoSystemGestureGuard` integrado en `xr_hand_input_processor.gd` y `xr_manager.gd`.
- **Capabilities / MR Safeguard:** `PicoCapabilityProvider` + `MRSafeguardController` integrados en Workspace (estado/telemetría; alpha visual de escena incorporado en WP11, ver actualización final).
- **Snack/Coach Mark:** `pico_snack_bar.gd` y `pico_coach_mark.gd` listos y testeados (adopción por panel pendiente).
- **Agent Studio / Side Chat:** Send/Stop excluyentes, hit targets ≥48–56 px, tooltips y contexto real.
- **Nuevas suites:** `pico_design_tokens_test` (130), `pico_ergonomics_test`, `orb_result_card_test`, `project_pin_service_test` (42), `pico_palm_policy_test` (84), `pico_components_test`, `pico_capability_safeguard_test` (88), `agent_studio_pico_ux_test` (39); `orb_coupling_test` ampliado con reload de web/PDF/DynUI/3D/pin.
- **Suites existentes:** `unit_tests_suite` 356, `gesture_suite_test` 118, `pico_ux_test` 296, `demo_smoke_test`, `project_workspace_smoke_test` y `verify_demo_features.py` (158 `.gd`), bridge MCP 15/15: todo OK.

---

## Actualización final 23 dic 2026 — cierre WP11–WP15 (mrmeseeks + integración)

Los tres mrmeseeks pedidos (`beam-contributor`, `iceman-contributor-free`, `subq-savant-1.4-free`) trabajaron con consignas públicas sin acceso a archivos/rutas/código/datos; su salida está en [MRMESEEKS-PUBLIC-RESEARCH-2026-12-23.md](MRMESEEKS-PUBLIC-RESEARCH-2026-12-23.md). Se implementó y probó:

- **WP11 · MR Safeguard visual:** nuevo `scripts/ui/mr_safeguard_visual_applier.gd`; `SpatialPanel3D` y `SpatialWebPanel3D` exponen `set_mr_safeguard_alpha`; `workspace.gd` aplica `scene_alpha` en `_update_mr_safeguard` (registra `_mr_last_applied_alpha` y muestra “MR Safeguard: escena translúcida (>1 m del origen)” / “MR Safeguard: escena restaurada”). El passthrough sigue siempre visible. Test `scenes/dev/mr_safeguard_visual_test.gd`: **32 checks OK**.
- **WP12 · Fidelidad 3D anclado y undo/redo:** `workspace_generative_host.gd` guarda/devuelve `scad_code` y `source_url`/`glb_url`; `ProjectWorkspace.anchor_generated_node` persiste `description`/`scad_code`/`source_url`/`generator`/`provenance`/`bounds`/`from_part_id`; `_spawn_3d_item` re-solicita el GLB CC0 o compila OpenSCAD (no headless) con fallback procedural. Al deshacer un ítem `type:"3d"`, `_remove_custom_item` llama a `_restore_anchored_part_to_generative` (el nodo vuelve a generativos efímeros sin liberarse); el redo consume esa copia con `_consume_restored_generative_for_item` para no duplicar. Test `scenes/dev/anchor_fidelity_test.gd`: **OK**; `orb_coupling_test.gd` verifica nodo restaurado vivo/reparentado y copia consumida.
- **WP13 · Gesto de sistema por harness/MCP:** `xr_test_set_system_gesture` en `spatial_xr_test_harness.gd` y `spatial_safety_gate.gd` (`XR_TEST_INPUT_TOOLS`), tool MCP en `server.mjs`/`test_bridge.mjs`; scene dump y telemetría exponen `system_gesture {active, paused}`; `_clear_overrides` lo desactiva. Test `scenes/dev/system_gesture_harness_test.gd`: **38 checks OK**; bridge **15/15**; `orb_coupling_test.gd` lo valida sobre el `XRManager` real (pausa y reanudación tras gracia de 350 ms).
- **WP14 · Captions/accesibilidad/audio 50%:** `pico_caption_overlay.gd` + `pico_caption_card.gd` (tarjeta 3D no interactiva, 0.56×0.135 m a 1.4 m, sin collider, viewport deshabilitado oculta); `settings_schema.gd` con `audio_volume` default `0.50`, `captions_enabled` default `true` y `captions_font_scale` 0.8–1.5. `workspace.gd` integra `get_caption_card`/`show_caption`/`hide_caption`/`_sync_caption_settings` y muestra transcripciones (GPT Live, STT) y respuestas del Orbe (“¿Dale para…?”, “Listo: …”, “Propuesta cancelada”); `workspace_voice_tools.gd` propaga settings. Test `scenes/dev/pico_accessibility_test.gd`: **OK**; `orb_coupling_test.gd` verifica captions de propuesta/resultado/cancelación.
- **WP15 · Comparación de proyecto:** nuevo `scripts/projects/project_compare_service.gd` (barrios/locales/mixto, `format_summary`, `format_context_line`); `ProjectWorkspace.compare_project/compare_from_text`; `Workspace.project_compare`; voz con “compar…” en `_try_handle_project_voice_command`; runtime `execute_mcp_tool("project_compare")` y `_on_spotlight_action("project_compare")`; safety gate READ_ONLY/NON_MUTATING/GUIDE_ALLOWED; tool MCP `project_compare` en `server.mjs`/`test_bridge.mjs`. Test `scenes/dev/project_compare_service_test.gd`: **98 checks OK**; `orb_coupling_test.gd` valida API, voz, MCP y Spotlight.

### Verificación final (headless, 23 dic 2026, post-integración)

| Suite | Resultado |
|---|---|
| `unit_tests_suite.gd` | **356 checks OK** |
| `gesture_suite_test.gd` | **118 checks OK** |
| `pico_ux_test.gd` | **296 checks OK** |
| `demo_smoke_test.gd` | **OK** |
| `project_workspace_smoke_test.gd` | **OK** |
| `orb_coupling_test.gd` | **OK** (150 aserciones en código; incluye compare API/voz/MCP/Spotlight, captions, undo/redo restore+consume de 3D anclado y gesto de sistema real) |
| `pico_design_tokens_test.gd` | **130 checks OK** |
| `pico_ergonomics_test.gd` | **OK** |
| `orb_result_card_test.gd` | **OK** |
| `project_pin_service_test.gd` | **42 checks OK** |
| `pico_palm_policy_test.gd` | **84 checks OK** |
| `pico_components_test.gd` | **OK** |
| `pico_capability_safeguard_test.gd` | **88 checks OK** |
| `agent_studio_pico_ux_test.gd` | **39 checks OK** |
| `anchor_fidelity_test.gd` | **OK** |
| `mr_safeguard_visual_test.gd` | **32 checks OK** |
| `pico_accessibility_test.gd` | **OK** |
| `project_compare_service_test.gd` | **98 checks OK** |
| `system_gesture_harness_test.gd` | **38 checks OK** |
| `scripts/verify_demo_features.py` | **ALL VERIFICATION SUITES PASSED** (167/167 `.gd`, 66 contratos, 4/4 `.tscn`, 58/58 `%UniqueName`) |
| `tools/spatial-mcp-bridge/test_bridge.mjs` | **15/15 OK** |
| APK PICO | `build_and_install_pico.ps1 -BuildOnly` OK — `builds/pico/SpatialWorkspace-Pico4Ultra.apk`, 121,342,728 bytes, 23/12/2026 08:28:20 |

### Límites vigentes

- **Validación física en PICO 4 Ultra:** `adb devices` sigue vacío; el APK se reconstruyó/firmó pero no se instaló ni probó en visor. Queda por validar en dispositivo: umbrales de tarjeta/TTL 18 s, conflicto real de palma/gesto de sistema, legibilidad de captions y alpha MR en passthrough claro/oscuro, SSQ, Performance Tuner y pines nativos MapLibre.
- **Gesto de sistema:** PICO 4 Ultra/OS 5 no expone evento de sistema; se opera vía harness/MCP y queda listo para conectar la fuente real en OS 6.
- **OpenSCAD:** al recargar/redo sin runtime/sidecar (o en headless) no se recompila; se preserva el placeholder procedural con `scad_code` y procedencia.
- **Refinamientos posteriores:** Tool Bar/Augment unificados en todas las ventanas, modo accesible completo/perfil de posturas, handlers de palma propios y P2 de gestos (momentum poke, `TargetEntity`/`claim_poke`, perfiles de sensibilidad).

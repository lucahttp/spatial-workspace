# Assessment profundo — Spatial Workspace XR (diciembre 2026)

**Método:** índice `codebase-memory-mcp` del repo `C:/Users/lucas/spatial-workspace` (5.424 nodos, 15.027 aristas; 62 `.gd`, 57 `.md`, 26 `.ts`, 19 `.tsx`, 17 `.py`, 5 `.cpp`, 8 `.h`), consultas Cypher de complejidad/fan-in, outlines por archivo, y `context` MCP (`godot@latest`: `XRHandTracker`, `OpenXRCompositionLayerQuad`) para contrastar contratos de API. Complementado con lectura puntual de los archivos núcleo y `git status`.

---

## 1. Qué es este proyecto

Un **workspace espacial de realidad mixta** para PICO 4 Ultra (y con presets para Meta Quest, Apple Vision Pro y escritorio) que mezcla:

1. **Ventanas y objetos 3D flotantes** (estilo visionOS frosted glass) con paneles 2D interactivos, volúmenes 3D, notas, carrusel de documentos, grafo de ideas, orbe de voz, mapa-diorama y visor web/PDF.
2. **Interacción XR de manos y controles**: pinza, puño, poke, palma arriba, microgestos, bimanual, rayos estabilizados, puntero armado por gesto de señalar y controles PICO.
3. **Agente de voz y orquestación de IA**: GPT Live / Realtime por WebSocket, tool calling que crea UI, mueve objetos, escanea la habitación, ajusta reglas y delega tareas de código a otros agentes; router multi-proveedor con failover y control de costo.
4. **Comprensión del entorno real**: malla espacial PICO, planos OpenXR, captura de escena semántica, cámara + NPU SecureMR en el visor, tracker 3D de objetos, cliente híbrido LAN/nube (sidecar Python con Qwen3-VL / Gemini Robotics ER / SpatialLM) y modo demo offline.
5. **Generative UI declarativa** (`spatial-ui/v1`): un LLM responde un JSON tolerante que se renderiza como panel 2D, volumen 3D, web o mapa.
6. **Un segundo producto legado en el mismo repo**: la app web WebXR/React (`src/`, `index.html`, `package.json`) y su despliegue en GitHub Pages / Copilot Managed Runtime.

En una frase: **es un prototipo avanzado de “sistema operativo espacial” voice-first para PICO 4 Ultra**, con un motor de interacción propio y un stack de IA híbrido on-device/LAN/nube, todavía en fase de integración intensiva.

---

## 2. Inventario y tamaño

| Área | Ruta | Tamaño | Rol |
|---|---|---:|---|
| App nativa Godot | `godot-spatial-workspace/scripts/**` | ~42.000 líneas `.gd` (62 archivos) | Producto principal |
| — xr | `scripts/xr/` | 10.817 líneas / 14 archivos | Runtime XR, manos, settings, entorno, malla |
| — workspace | `scripts/workspace/` | 9.608 líneas / 8 archivos | Coordinador, objetos, registro semántico, controller |
| — ui | `scripts/ui/` | 15.054 líneas / 22 archivos | Paneles, renderers, QuickLook, diorama, temas |
| — ai | `scripts/ai/` | 4.148 líneas / 8 archivos | GPT Live, orquestador, modelos, MCP |
| — spatial_ai | `scripts/spatial_ai/` | 3.799 líneas / 6 archivos | Tracker 3D, nube, layout, simulador |
| — audio | `scripts/audio/` | 392 líneas / 2 archivos | Captura y SFX procedurales |
| Escenas | `godot-spatial-workspace/scenes/` | `main.tscn` + 15 escenas | Árbol de nodos y escenas UI/workspace |
| GDExtension PICO | `addons/pico_openxr_spatial/` | ~5 C++ (sensing, cámara, SecureMR, body tracking) | Extensiones OpenXR BD/PICO |
| Bridge Android | `addons/spatial_android_surface/` | Kotlin | WebView/MediaPlayer/PdfRenderer nativos |
| App web legada | `src/` + `package.json` | ~11.900 líneas TS/TSX | WebXR/Three.js (legacy, aún construida) |
| Herramientas | `tools/spatial-ai-sidecar` (2.574 líneas), `tools/model-bench` (1.688), `tools/map-anything-camera` (1.821), `tools/openscad-sidecar` (313) | Python/Node | Sidecars LAN, benchmark de modelos, cámara USB, OpenSCAD |
| Documentación | `docs/` (22) + `reports/` (25, incl. `reports/interaction/` 14) | Markdown | Investigación, guías, planes |
| CI/CD | `.github/workflows/build-xr.yml` (501 líneas), `deploy.yml` | GitHub Actions | APKs PICO/Quest, Xcode visionOS, Pages web |

**Estado Git:** rama `feat/pico-sensor-lab-3d-bench`, últimos commits `438b3d7` (sensor lab + reconstrucción 3D), `423aa78` (grafo semántico + spatial-ui), `07ff0cd` (hito PICO). Hay **muchos cambios sin commitear** (C++ body tracking, escenas, scripts, settings) → árbol de trabajo en plena iteración.

---

## 3. Arquitectura de la app nativa (Godot 4.7.2)

### 3.1 Arranque y árbol de escena

`scenes/main.tscn` es un `Node3D` con:

```
Main
├─ WorldEnvironment, DirectionalLight
├─ XRManager (xr_manager.gd, auto_start_session=true, start_in_ar=true)
├─ Coordinator
├─ XROrigin3D
│  ├─ XRCamera3D
│  ├─ LeftController / RightController (XRController3D + Pointer)
│  ├─ Workspace (workspace.gd)
│  │  ├─ ThinkingOrb (thinking_orb.tscn)
│  │  ├─ CodeStudioPanel, WebPreviewPanel, TranscriptPanel,
│  │  │  SpatialLabPanel, OrchestratorHubPanel (Node3D + Surface +
│  │  │  SubViewport + Collider Area3D + Bridge)
│  │  ├─ DocumentCarousel, IdeaGraph3D, SpatialPads3D
│  ├─ FloorHorizon, SystemBars
└─ Overlay/CanvasLayer/DebugLabel
```

- `XRManager._ready()` (`xr_manager.gd:227`) detecta runtime (`Runtime.NONE/OPENXR/REALITYKIT`), carga el `SpatialSettingsManager` persistido, aplica settings y arranca sesión si corresponde. Si no hay runtime y `enable_spatial_demo_on_desktop=true`, levanta el **entorno espacial en modo demo**.
- `Workspace._ready()` (`workspace.gd:132`) conecta señales de paneles, carrusel, orbe, pads, barras del sistema, gestor XR (voz, menús, passthrough, settings, live JSON, microgestos), inicializa servicios de orquestación y motores de IA espacial, e inicia los timers del tour demo.
- No hay autoloads: todo se conecta por grupos (`xr_manager`, `spatial_environment`, `physical_room_mesh`) y `preload` directos.

### 3.2 Capa XR e interacción (`scripts/xr/`)

**`SpatialXRManager` (2.032 líneas)** es el hub de entrada:
- Detecta runtime y controladores (`_detect_runtime`, `_collect_controllers`), maneja sesión OpenXR y passthrough (`set_passthrough`, `apply_pcvr_chroma_passthrough`).
- **Pipeline de manos** por frame (`_process_bare_hand_pinch`, complejidad 40):
  `XRHandTracker` (26 joints, flags, radios) → `HandPoseEngine` (pinch/puño/point/palm/bimanual con histéresis y debounce 75 ms) → `HandAimStabilizer` (One-Euro + latch de pinza + T2IRay cabeza-mano) → `HandMicrogestureEngine` (thumb tap/swipe/scroll) → arbitraje de puntero.
- **Arbitraje de interacción**: modo híbrido directo/indirecto con histéresis 0.55/0.80 m, conos de apuntado 7°/13°, zona de reposo (manos bajas o fuera de vista), solapamiento/auto-oclusión entre manos (con exención cuando ambas sostienen el mismo objeto), **puntero armado por gesto de señalar** (`HAND_POINTER_ARM_DWELL_SEC=0.05`, `DISARM=0.22`) y bloqueo de click si no está armado.
- **Controles PICO**: trigger = click; grip = agarrar/mover; A/X = voz; B/Y/Menu = menús; click de stick = recentrar; Y del stick = profundidad. Acciones en `openxr_action_map.tres`.
- Expone estado de aim/hover (`get_aim_origin`, `get_aim_direction`, `get_hovered_hit`, `is_hand_pointer_armed`, `has_valid_aim`) y ownership de gestos (`claim_pinch`, `claim_grip`) para que cada objeto reclamado no entre en conflicto.

**`SpatialControllerPointer`** dibuja rayo/retícula y hace raycast UI; solo se muestra en manos desnudas si el puntero está armado. **`SpatialViewportBridge`** traduce el rayo 3D a eventos 2D (`SubViewport.push_input`): hover, click por pinch/botón, rueda con thumbstick, arrastre de botones; ya no hace click por poke de dedo.

**Manipulación en objetos**:
- `SpatialPanel3D` (1.736 líneas): arrastre desde `GrabBar` o cuerpo con controlador, bimanual (escala/rotación), snap a pared/mesa con histéresis, anclaje `SurfaceLocked`, auto-face/billboard con `SpatialFaceUser` (“aimbot” + órbita si queda fuera de vista), resize por esquinas, sombra/glass shader, cierre por orbe.
- `SpatialVolume3D` (1.441): plató 3D con contenido, turntable, snap a mesa, HOMER escalado, force-pull, colisión blanda, bimanual.
- `SpatialNote`, `DocumentCarousel3D`, `IdeaGraph3D`, `ThinkingOrb`, `SpatialPads3D`, `McpSpatialAppsRegistry`: todos comparten barra inferior + orbe de cierre y reglas anti-agarre accidental.
- `SpatialManipulationMath` concentra matemática pura testeable (órbita esférica, HOMER, bimanual).

### 3.3 Entorno MR y mapeo (`scripts/xr/`, `scripts/spatial_ai/`)

- **`PicoSpatialMeshManager` (813 líneas)**: wrapper de `XR_BD_spatial_mesh`. `auto_start=false`, `mesh_lod=0` (COARSE), cola de bloques con presupuesto **2 ms/frame y máx. 2 bloques/frame**, proxies `BoxShape3D` durante scan y colisión cóncava diferida al congelar, exclusión de bloques `human`, shader de oclusión inflado 1,2 cm, estados `ScanState` y escaneo rápido congelable.
- **`SpatialEnvironment` (902 líneas)**: crea `PicoSpatialMeshManager`, `PicoOnDeviceAiManager`, `RoomLayoutBuilder` y `CloudSpatialApiClient`; escucha planos `OpenXRPlaneTracker` y eventos `scene_entity_updated`/`plane_entity_updated` del GDExtension; mantiene colisionadores de planos, oculta solo su visual cuando hay cobertura de malla; genera sombras de contacto; expone superficies semánticas, anchors JSON y diagnóstico; integra modo demo offline y grounding híbrido LAN/Gemini.
- **`PicoOnDeviceAiManager` (1.155 líneas)**: cámara PICO (`XR_BD_camera_image`) mono/estéreo, captura de keyframes, SecureMR (`XR_PICO_secure_mixed_reality` + readback), inferencia NPU QNN (Depth-Anything-V2, YOLOv11), proyección 2D→3D, marcadores 3D, `get_semantic_scene_graph` y `build_observation_envelope`.
- **`SemanticObjectTracker3D` (1.258)**: tracker AB3DMOT en 3D (2D→3D por intrínsecos + profundidad, asociación IoU/centroide/etiqueta, reconciliación de semántica externa manteniendo geometría local autoritativa, grafo de relaciones).
- **`CloudSpatialApiClient` (768)**: endpoints SpatialLM/MapAnything, NVIDIA NIM VLM, sidecar LAN (`xr.observation.v1`) y Gemini Robotics ER; configuración desde `user://cloud_ai_config.json`, modo demo.
- **Demo offline**: `SpatialDemoSimulator` (1.023) genera malla, RGB, depth y YOLO coherentes para probar todo sin visor.

### 3.4 Workspace, UI y Generative UI (`scripts/workspace/`, `scripts/ui/`)

- `Workspace` (3.273 líneas, 199 funciones) coordina layout responsivo por perfil (`MR_XR_VR`, `DESKTOP`, `TABLET`, `MOBILE`, `TV`), recentrado, passthrough, docking de vistas, guardado de layout, anclas, demo tour, hover sampling y el registro de “partes generativas”.
- **Pipeline generative UI**: `SpatialUiParser.parse_spec` acepta texto/JSON imperfecto (fences, comentarios, comas colgantes, JSON cortado) → spec normalizado → según `container`:
  - `window`: `SpatialUiRenderer2DScript` (1.038) construye `Control` tree visionOS (platters, pills, sliders, formularios).
  - `volume`: `SpatialVolumeRenderer3DScript` (686) construye primitivas, conectores, grafos, charts, callouts, terreno, glTF, partes OpenSCAD.
  - `web`: `open_web_url` → `SpatialWebPanel3D` (CompositionLayerQuad nativo en PICO con fallback SubViewport).
  - Límite de partes (`max_generative_parts`, default 8), eviction, colocación en arco evitando la banda 0.50–0.80 m, y auto-face.
- **Contenido visual**: `SpatialQuickLook` (1.383) previsualiza imágenes/audio/modelos/texto/OpenSCAD/URL/folders con sidecar; `RuntimeMeshLoader` (511) parsea OBJ/STL/GLTF/PLY; `SpatialMapDiorama` (476) mapa OSM + elevación Terrarium con fallback offline; `SensorLabPanel3D` (2.013) banco de cámaras/estero/profundidad/body tracking; `TranscriptPanel`, `OrchestratorHubPanel`, `SpatialLabPanel`, `CodeStudio`, `WebPreview`, `SystemBars`.
- **Tema**: `visionos_theme.gd`, `visionos_panel_glass.gdshader`, `visionos_motion.gd`, `window_controls.gd`, `spatial_affordance_pill.gd`.

### 3.5 IA, voz y orquestación (`scripts/ai/`)

- **`GptLiveClient` (784)**: WebSocket bidireccional a `/openai/v1/live/sessions` o `/v1/realtime`; handshake, PCM16 24 kHz, eventos de servidor (transcripciones, deltas de audio, tool calls), envío de resultados de herramientas.
- **`TranscriptPanel`** captura voz, muestra transcripción, botones rápidos y llama a `GptLiveClient.handle_server_event` → señal `live_tool_call_requested` → `Workspace._on_gpt_live_tool_call` (`workspace.gd:3254`), que despacha ~20 herramientas: `delegate_agent_task`, `list_provider_files`, `open_file_viewer`, `control_workspace` (recenter/reset/toggle/scan_room_quick/freeze/inspect/query), `adjust_settings`, `get_settings`, `get_live_interaction_json`, `patch_live_interaction_json`, `get_spatial_scene`, `manipulate_spatial_object`, `arrange_workspace`, `render_spatial_part`, `preview_file`, `show_map`, `open_web_url`, `compile_openscad`.
- **`AgentOrchestratorBridge` (840)**: puente a orchestrators externos (Orca, OpenCode, T3Code, Auto) por HTTP LAN/Tailscale, cola de tareas, streaming de archivos/diffs/previews; `ProviderRevolver` (328) failover 429 entre slots (Gemini, Model Ark, MiniMax, Edge) con presupuesto; `LiveModelManager` (610) descubre `/v1/models`, persiste config y secretos externos; `DecisionRouter` (206) y `NeedleToolEngine` (327) son implementaciones de enrutamiento rápido/tool-calling on-device (algunas rutas son demo/simuladas); `RealtimeAgentOrchestrator` (386) describe la cascada conceptual; `McpSpatialAppsRegistry` (667) convierte salidas MCP en tarjetas 3D.
- **Lenguaje natural espacial**: `SpatialSceneRegistry` (957) mantiene objetos registrados, foco/hover/grab, muestras de puntero, resolución deíctica (`resolve_deictic_target`), contexto compacto para LLM; `SpatialObjectController` (1.853) parsea comandos (“mové la ventana a la pared”, “ordenar arco”, “poné esto en la mesa”), aplica manipulación, undo/redo, keep-outs, cola diferida mano>voz.

### 3.6 Settings y Live JSON (`spatial_settings_manager.gd`, 2.110 líneas)

- **≈60 claves** de configuración/reglas (tipos bool/float/string/color/array) en `RULE_SPECS`/defaults, con etiquetas en español y categorías.
- Persiste `user://spatial_settings.json` y **`user://live_interaction_profile.json`**; hot-reload por polling de mtime/hash, `apply_live_json_patch` atómico, y parser de voz bilingüe (`parse_and_apply_voice_command`) con ~16 acciones; `apply_structured_tool_call` para que el LLM parchee reglas.
- Las reglas fusionan en `XRManager` al boot (`boot_settings.merge(get_all_rules())`, `xr_manager.gd:245`) y se propagan a paneles/volúmenes/entorno.

### 3.7 Addons nativos y sidecars

- **`addons/pico_openxr_spatial`** (C++/godot-cpp): singletons `OpenXRBdSpatialSensingExtension` (malla/escena/planos), `OpenXRBdCameraImageExtension` (RGB estéreo), `OpenXRPicoSecureMrExtension` (SecureMR/NPU), `OpenXRBdBodyTrackingExtension` (cuerpo 24 joints, añadido recientemente). El `.so` arm64 se compila por CI/local; en Windows headless no existe DLL (errores esperados de import).
- **`addons/spatial_android_surface/`**: `SpatialAndroidSurfaceBridge.kt` da WebView/MediaPlayer/PdfRenderer con `Surface` para el `CompositionLayerQuad` en PICO.
- **`tools/spatial-ai-sidecar/server.py`** (2.379 líneas, Python 3.12 sin dependencias): HTTP LAN `0.0.0.0:8765`, `/health`, `/v1/observe` (dedupe por pose <0.15 m/<8° en 2 s, cascada LAN VLM → Gemini ER o viceversa según tarea, lifting 2D→3D con profundidad de `local_tracks`, fusión autoritativa local, grafo versionado con lock), `/v1/scene-graph`, `/v1/spatiallm`, `/v1/reconstruct`, CORS abierto, token Bearer opcional (`SPATIAL_LAN_TOKEN`), body limit 10 MB.
- `tools/model-bench` (benchmarks DA3/MapAnything/Pi3/VGGT/WorldMirror), `tools/map-anything-camera` (reconstrucción en vivo con cámara USB/ROCm), `tools/openscad-sidecar` (render OpenSCAD).

### 3.8 Persistencia

Archivos en `user://`: `spatial_settings.json`, `live_interaction_profile.json`, `live_model_config.json`, `cloud_ai_config.json`, `workspace_layout_xr.json`, `spatial_anchors.json`, `refined_room_layout.json`; secretos externos vía env o `/sdcard/spatial_workspace_secrets.json`.

---

## 4. Flujos end-to-end

1. **Arranque XR:** `Main` → `XRManager._ready` → settings + runtime → `start_session` → `SpatialEnvironment` (malla/planos/IA) → `Workspace` conecta UI → passthrough AR o VR.
2. **Click en UI:** mano/control → `XRManager` (aim estabilizado, puntero armado) → `ControllerPointer` (raycast UI) → `SpatialViewportBridge` (3D→2D) → `SubViewport` control → acción del panel.
3. **Voz → acción:** micrófono → `TranscriptPanel`/`GptLiveClient` → tool call → `Workspace._on_gpt_live_tool_call` → objeto/render/ajuste → `send_tool_output` de vuelta al modelo.
4. **Entorno → IA:** cámara/NPU y malla/planos → `PicoOnDeviceAiManager`/`SpatialEnvironment` → `SemanticObjectTracker3D` o sidecar LAN/Gemini → `RoomLayoutBuilder`/grafo semántico → objetos y escenas consultables por voz (`inspect_environment_ai`, `query_room_objects`).
5. **Generative UI:** LLM responde bloque `spatial-ui` → `SpatialUiParser` → renderer 2D/3D/web → `SpatialPanel3D`/`SpatialVolume3D` colocado en arco frente al usuario.

---

## 5. Hallazgos de codebase-memory

- **Hubs de llamadas (mayor fan-in en `.gd`)**: `get_aim_origin` (55 callers), `_status` (52), `SpatialAudio.play_click` (44), `get_aim_direction` (39), `clear` (28), `is_using_bare_hand` (28), `is_trigger_pressed` (28), `get_settings_manager` (23). El diseño depende mucho de `XRManager` y del gestor de settings como servicios globales.
- **Funciones más grandes**: `_run_checks` (test, 1.619 líneas, complejidad 117), `build_session_update_payload` (~296), `_setup_xr_settings_ui` (~267), `_build_menu_nodes` (~252), `_process_bare_hand_pinch` (221), `_apply_manipulation` (216), `_update_hand` (205), `_build_body` (198), `_render_scene` (197).
- **Mayor complejidad ciclomática**: `_apply_manipulation` (52), `_detect_setting_targets` (50), `arrange_workspace` (50), `_ready` de workspace (41), `_process_bare_hand_pinch` (40), `_process` de notas (40), `_handle_interaction` del orbe (37).
- **Nodos/aristas**: 2.485 `Function`, 977 `Section`, 433 `Variable`, 369 `Method`, 335 `Field`, 210 `File`, 205 `Module`, 128 `Class`; 4.689 `CALLS`, 2.913 `USAGE`, 457 `WRITES`. Cobertura del índice: 11 archivos con parseo parcial (probablemente C++/escenas); el resto completo.

---

## 6. Fortalezas

- **Amplitud funcional excepcional** para un prototipo: cubre interacción, entorno, IA de voz, generative UI, sidecars y build multi-plataforma.
- **Diseño de interacción pensado con evidencia**: umbrales por radio articular, debounce 75 ms, histeresis directo/indirecto, zona de reposo, solapamiento, puntero armado por señalar, snap con histéresis, manipulación bimanual con deadzone.
- **Pipeline MR con presupuesto**: cola de malla con 2 ms/frame, proxies de colisión, freeze, modo demo offline determinista para desarrollar sin visor.
- **Robustez de integración**: `verify_demo_features.py` (5 suites, 47 contratos de API, 67 `.gd`, validación de escenas, Python/PS/sidecar y build web) + `demo_smoke_test.gd` headless (~1.619 líneas) + workflow CI que compila la GDExtension y exporta PICO/Quest/visionOS.
- **Degradación y portabilidad**: carga dinámica de singletons PICO, fallbacks para desktop/headless, `SpatialDemoSimulator`, tokens/secretos fuera del repo.
- **Documentación de investigación**: 14 reportes en `reports/interaction/` con guía consolidada y plan de implementación.

---

## 7. Riesgos y deuda técnica

| Sev. | Hallazgo | Evidencia |
|---|---|---|
| Alta | **Monolitos y acoplamiento**: 5 archivos concentran >10k líneas y el workspace coordina 18+ subsistemas con `preload`; funciones de 200+ líneas y complejidad 40–52 | `workspace.gd` 3.273, `spatial_settings_manager.gd` 2.110, `xr_manager.gd` 2.032, `sensor_lab_panel_3d.gd` 2.013, `spatial_object_controller.gd` 1.853 |
| Alta | **Dos productos y docs desincronizados**: el `README.md` raíz describe la app WebXR/React con tema pastel/vaporwave y features WebXR; `memory-bank.md` habla de deploy a Copilot Managed Runtime (nov-2026); `godot-spatial-workspace/README.md` sigue mencionando wake word/Needle/vaporwave cuando la UI real es visionOS frosted glass y la orquestación es GPT Live + sidecar | README raíz líneas 1–180; `memory-bank.md`; README Godot líneas 1–117 |
| Alta | **Árbol de trabajo sucio y en refactor**: 20+ archivos modificados + nuevos sin commitear (C++ body tracking, escenas, scripts, settings); el APK actual refleja el working tree, no un commit reproducible | `git status` / últimos commits |
| Media | **Complejidad de entrada**: manos + controllers + pointer + bridge + panel/volume/notes/carousel/orb/registry cada uno reimplementa claims, raycast, poke/grab/close; riesgo de regresiones cruzadas (ya ocurrió con bimanual y poke) | `xr_manager.gd`, `spatial_panel_3d.gd`, `spatial_volume_3d.gd`, `document_carousel_3d.gd`, `spatial_notes.gd`, `idea_graph_3d.gd`, `thinking_orb.gd`, `mcp_spatial_apps_registry.gd` |
| Media | **Testing dependiente de un smoke test gigante**: `demo_smoke_test.gd:_run_checks` tiene 1.619 líneas y complejidad 117; no hay tests unitarios por módulo (aunque la matemática pura y sidecar sí tienen tests) | codebase-memory + `verify_demo_features.py` |
| Media | **Superficie de red del sidecar**: bind por defecto `0.0.0.0:8765`, CORS `*`, auth Bearer solo si se define `SPATIAL_LAN_TOKEN`; pensado para LAN confiable, no exponer a Internet | `tools/spatial-ai-sidecar/README.md` |
| Media | **Dependencias nativas y de dispositivo**: varias features sólo viven en PICO OS/OpenXR vendor (malla, SecureMR, cuerpo, cámaras, anchors); en Windows/headless no hay `.so` y los `.gd` usan llamadas dinámicas; los flags `spatial_entity/*` están en `false` | `project.godot`, `addons/pico_openxr_spatial`, `pico_ondevice_ai_manager.gd` |
| Baja | **Deuda de CI**: el workflow compila PICO/Quest/visionOS pero el camino real de instalación en PICO es manual (`build_and_install_pico.ps1` + ADB); los binarios de la GDExtension se versionan/compilan por separado | `.github/workflows/build-xr.yml`, `build_and_install_pico.ps1` |
| Baja | **Duplicación conceptual**: `src/` web sigue viva y testada en Suite 5 pese a que el foco es Godot; `RealtimeAgentOrchestrator`/`NeedleToolEngine`/`DecisionRouter` describen integraciones cuyo respaldo real es parcial/demo | `scripts/ai/`, `verify_demo_features.py` |

---

## 8. Recomendaciones priorizadas

**P0 (esta semana)**
1. **Commit estable + etiqueta**: congelar el working tree actual tras una pasada verde de smoke+verify; no acumular refactors sin commit.
2. **Actualizar README(s) y `memory-bank.md`** para reflejar la app Godot nativa real (visión OS frosted glass, GPT Live + sidecar, mando/gestos actuales, comandos de build/instalación) y archivar la sección WebXR como legado.
3. **Documento de arquitectura vivo** (este assessment) + diagrama de módulos; enlazarlo desde README.

**P1 (próximas 2 semanas)**
4. **Partir hotspots**: extraer de `workspace.gd` al menos (a) orquestación de voz/tool calls, (b) generative UI host, (c) anchors/layout; de `xr_manager.gd` separar input de manos vs sesión/passthrough; de `spatial_settings_manager.gd` separar definición de claves, parser de voz y persistencia.
5. **Tests unitarios por módulo** (GDScript `--script` o GUT): pose engine, aim stabilizer, overlap/rest, snap/bimanual math, parser de settings, spatial-ui parser, tracker 3D. Mantener el smoke como integración.
6. **Contrato común de “objeto espacial”** (interfaz/base para grab bar, close orb, surface lock, face-user, pointer arming) para eliminar la lógica duplicada en 8 scripts.

**P2 (mes siguiente)**
7. **Endurecer sidecar**: auth obligatoria o bind loopback por defecto con opt-in LAN, rate limit y validación de esquema `xr.observation.v1`.
8. **Observabilidad en visor**: HUD de frame budget real (mesh queue ms, collision ms, input ms, draw calls), ya hay `_diag_label` y `get_stats()` como base.
9. **Feature flags por plataforma** documentados (PICO vs Quest vs Vision Pro) y degradación explícita en UI; revisar si `spatial_entity/*` debe activarse en PICO OS 6.
10. **Decidir el destino de `src/` web**: archivar en carpeta `legacy/` o mantener como demo publicada, pero sacarla del flujo de verificación principal si ya no es producto.

---

## 9. Cómo correr y verificar

```powershell
# Smoke test headless (sin visor)
& 'D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off `
  --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace `
  --script res://scenes/dev/demo_smoke_test.gd

# Suites estáticas + contratos + sidecar + build web
python -B C:\Users\lucas\spatial-workspace\scripts\verify_demo_features.py

# APK PICO (compila, firma, instala si hay ADB)
.\godot-spatial-workspace\build_and_install_pico.ps1

# Sidecar IA LAN (opcional)
python -B tools\spatial-ai-sidecar\server.py --host 0.0.0.0 --port 8765
```

---

## 10. Conclusión

El proyecto está **muy por delante de un prototipo típico en funcionalidad** y ya tiene una arquitectura reconocible por capas (XR/entrada, workspace/UI, entorno MR, IA/voz, sidecars), con buenas prácticas puntuales (presupuestos de frame, degradación desktop, validación estática y de contratos). Su principal riesgo no es falta de features sino **densidad y dispersión**: demasiadas responsabilidades en pocos archivos, documentación histórica que ya no describe el producto, y un flujo de validación que depende de un smoke test monolítico y de pruebas manuales en el visor. Consolidar commits, actualizar la documentación, partir los hotspots y ampliar tests unitarios daría el mayor retorno para seguir iterando sin romper lo que ya funciona.

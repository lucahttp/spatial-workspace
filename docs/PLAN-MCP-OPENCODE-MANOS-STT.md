# Plan Maestro: Menús de Manos Frosted Glass, Entorno Espacial MCP, Cliente OpenCode v2, Superficies T3 Code y STT Bilingüe ES/EN

**Fecha:** 2026-12-20  
**Estado:** Aprobado con ajustes del usuario — En ejecución vía enjambre `opencode/opencode-go/deepseek-v4.1-flash`
**Diagrama visual interactivo:** [architecture-and-userflow.html](architecture-and-userflow.html)
**Decisiones confirmadas:**
1. **Spotlight Search & Actions (Apple-style):** botón `Spotlight` en Mano Izquierda (`Menú · Spotlight · Mic IA · Escritorio · Recentrar`), búsqueda instantánea de apps/superficies/archivos/ventanas abiertas/acciones + dictado STT + fallback "Preguntar a OpenCode".
2. **Mano Derecha sin diales:** eliminar por completo los diales de `HandGaugeMenu3D`; dock frosted glass dedicado exclusivamente a **Historial de Acciones (`↶ Atrás`, `↷ Adelante`, mini-timeline con actor y `Pin`)**.
3. **STT ES/EN en 3 niveles (Open ASR Leaderboard v1.20.0):** Tier 1 On-Device PICO (**Parakeet TDT 0.6B v3 INT8** vía Sherpa-ONNX bridge en Android) → Tier 2 LAN PC (`whisper-server` Vulkan RX 6800 XT / `Parakeet v3` ONNX / `CohereLabs/cohere-transcribe-2.0-nano`) → Tier 3 Cloud (`gpt-4o-mini-transcribe` / Groq).
4. **Ejecución paralela:** enjambre de subagentes sobre `opencode/opencode-go/deepseek-v4.1-flash`.  
**Referencias:**
- [ASSESSMENT-PROYECTO-2026-12.md](ASSESSMENT-PROYECTO-2026-12.md)
- [MODELO-VENTANAS-VOLUMENES-ESPACIOS.md](MODELO-VENTANAS-VOLUMENES-ESPACIOS.md)
- [ARQUITECTURA-AGENTE-ESPACIAL-FREEFALL.md](ARQUITECTURA-AGENTE-ESPACIAL-FREEFALL.md)
- Hilo de referencia Freefall: `Skydive alternative learninns` (`c0803573-efba-4aeb-a7d3-9037210d004f`)

---

## 1. Resumen Ejecutivo y Hallazgos Clave del Relevamiento

Cinco subagentes auditaron en paralelo el código Godot, los sidecars, el entorno Windows local, OpenCode v2 y las opciones de STT ES/EN. Hallazgos determinantes que condicionan el diseño:

| Área | Lo que ya existe y funciona | Bugs / Gaps críticos detectados |
|---|---|---|
| **Menú Mano Izquierda** (`hand_palm_menu.gd`) | Aparece 8 cm sobre la palma izquierda abierta. | Usa `StandardMaterial3D` plano sin `visionos_panel_glass.gdshader` ni sombra, tira de `36×7.6 cm` apretada, botones hardcodeados sin estado vivo e ignora `DEFAULT_LEFT_PALM_ACTIONS`. **Trampa XR:** `evaluate_hand_overlap()` (<12–16.5 cm) marca oclusión al acercar la mano derecha y cierra el menú o bloquea el click; además la pose template `"stop"` dispara sobre palma abierta. |
| **Menú Mano Derecha & Historial** (`hand_gauge_menu.gd`, `spatial_object_controller.gd`) | Existe `HandGaugeMenu3D` en palma derecha y existe `_undo_stack`/`_redo_stack` (`MAX_HISTORY=20`) en `SpatialObjectController`. | `_push_undo()` **solo** se llama en comandos de voz (`_apply_manipulation`); arrastres manuales con GrabBar, cierres, `open_app`, `show_desktop` y `arrange_workspace` **no se registran**. No hay señal `history_changed`. |
| **Mic Mute IA** (`audio_capture_service.gd`, `transcript_panel.gd`, `gpt_live_client.gd`) | `AudioCaptureService` ya captura PCM16 24kHz con `RECORD_AUDIO` en PICO 4 Ultra, y `GptLiveClient` envía silencio cada 80 ms cuando el mic se silencia (la sesión no cae). | `TranscriptPanel2D` no tiene API `set_mic_muted()`/`toggle_mic_mute()`, `mic_toggled` nunca se emite, y `voice_trigger` fuerza abrir el panel de transcripción. `ThinkingOrb` no tiene estado visual `MUTED`. |
| **OpenCode Server Local** (`opencode v2.6.5`) | `opencode v2.6.5` está **instalado** (`C:\Users\lucas\.bun\bin\opencode.exe`) y soporta **`opencode-go/deepseek-v4.1-flash`** (+ `deepseek-v4.1-flash-fast`, `deepseek-v4-pro`). | **Breaking bug:** `agent_orchestrator_bridge.gd` usa rutas de **OpenCode v1** (`/session`, `/global/health`, `/file`) que devuelven 404 en v2.6.5. En v2 son `/api/info`, `/api/session`, `/api/session/{id}/prompt`, `/api/session/{id}/interrupt`, `/api/event` (SSE), `/api/fs/*`, `/api/session/{id}/diff`, Basic Auth `opencode:<OPENCODE_PASSWORD>`. |
| **Superficies T3 Code & 3D** | **WebView Android real** (`SpatialWebPanel3D` + `SpatialAndroidSurfaceBridge.kt` sobre `OpenXRCompositionLayerQuad`), **PdfRenderer Android**, **OpenSCAD sidecar** (`:4120` WASM Manifold + `openscad.exe` instalado), `SpatialQuickLook`, `SpatialVolume3D`, `CodeStudio`. | 1) `app_registry.gd` `"web"` abre el mock `WebPreviewPanel` en vez de `SpatialWebPanel3D`. 2) `SpatialQuickLook.preview_file()` no delega PDF ni Video a `SpatialWebPanel3D`. 3) `SpatialVolumeRenderer3D._on_openscad_ready()` tiene callback vacío y no adjunta el mesh. 4) Falta `networkSecurityConfig`/`usesCleartextTraffic` para LAN en WebView y falta teclado/IME en `SpatialAndroidSurfaceBridge.kt`. 5) No existe Terminal PTY, Diff Viewer real, árbol de Files ni Side Chat. |
| **Hardware Host & STT ES/EN** | PC con **AMD Radeon RX 6800 XT (16 GB VRAM)** + **AMD Ryzen 9 9900X (12C/24T, AVX-512)** + 32 GB RAM. **Sin CUDA.** | `transcript_panel.gd:228` devuelve string hardcodeado cuando GPT Live no está conectado; `gpt_live_client.gd:301` usa `"whisper-1"` en vez de `"gpt-4o-mini-transcribe"`. Solución local óptima: **`whisper.cpp` (`whisper-server.exe` Vulkan en RX 6800 XT)** con `large-v3-turbo-q8_0` (~300–550 ms, $0/min, API OpenAI `/v1/audio/transcriptions`), con failover automático a **OpenAI `gpt-4o-mini-transcribe`** / **Groq `whisper-large-v3-turbo`**. |
| **Conectividad PICO ↔ PC** | `adb.exe` instalado; sidecars en `8765`, `4120`, `4096`. | `build_and_install_pico.ps1` no ejecuta `adb reverse`, por lo que `127.0.0.1` falla en el visor si no se configura a mano. |

---

## 2. Arquitectura Objetivo

```mermaid
flowchart LR
    subgraph PICO["PICO 4 Ultra (Godot 4.3+ OpenXR)"]
        LH["Mano Izquierda (Frosted Glass)<br/>Menú · Mic IA · Escritorio · Recentrar"]
        RH["Mano Derecha (Frosted Glass)<br/>↶ Atrás · ↷ Adelante · Historial · Diales"]
        UI["AgentStudioWindow + Superficies T3<br/>Browser · Files · Diff · Terminal · 3D · SideChat"]
        CORE["SpatialElementTable + SafetyGate<br/>+ SpatialActionHistory + GuideOverlay 3D"]
        AUDIO["AudioCaptureService (16kHz WAV PTT/VAD)<br/>+ SttClient"]
        OC_CLI["OpenCodeV2Client<br/>(HTTPRequest REST + HTTPClient SSE)"]
        WS_CLI["SpatialMcpWsClient (WebSocketPeer)"]
    end

    subgraph PC["Host Windows PC (RX 6800 XT + Ryzen 9900X)"]
        OC["opencode serve :4096<br/>(v2.6.5 · opencode-go/deepseek-v4.1-flash)"]
        BRIDGE["Spatial MCP Bridge :4130<br/>North: /mcp (Streamable-HTTP)<br/>South: /ws/godot (WS) + PTY/Files"]
        SCAD["OpenSCAD Sidecar :4120<br/>(WASM Manifold + openscad.exe)"]
        STT["whisper-server (Vulkan) :8178<br/>/v1/audio/transcriptions"]
        VLM["Spatial AI Sidecar :8765<br/>(VLM / Scene Graph / SpatialLM)"]
    end

    CLOUD["Cloud Fallback (opcional)<br/>OpenAI gpt-4o-mini-transcribe / Groq / Deepgram Nova-3"]

    OC_CLI <-->|"REST + SSE /api/event<br/>(adb reverse o LAN + Basic Auth)"| OC
    OC <-->|"MCP Streamable-HTTP<br/>http://127.0.0.1:4130/mcp"| BRIDGE
    WS_CLI <-->|"WebSocket bidireccional<br/>(ElementTable + tool dispatch)"| BRIDGE
    BRIDGE <-->|"POST /compile → STL"| SCAD
    AUDIO -->|"POST /v1/audio/transcriptions"| STT
    AUDIO -.->|"Failover automático"| CLOUD
    CORE <--> LH
    CORE <--> RH
    CORE <--> UI
    CORE <--> WS_CLI
    UI <--> OC_CLI
    UI <--> AUDIO
```

**Por qué este diseño es robusto:**
1. **Un solo protocolo MCP real (`Streamable-HTTP` en `:4130/mcp`):** cualquier cliente MCP (OpenCode con DeepSeek Flash, T3 Code, Claude, o cualquier agente OpenAI-compatible) puede observar y controlar el workspace espacial sin cambios en Godot.
2. **Conexión saliente desde el PICO (`WebSocketPeer`):** Godot nunca abre un servidor TCP dentro de Android; se conecta a `ws://127.0.0.1:4130/ws/godot` (vía `adb reverse` por USB o IP LAN por Wi-Fi) y reconecta solo si el visor se suspende.
3. **Mismo contrato OpenAI para STT:** `whisper-server` local, `speaches`, Groq y OpenAI comparten exactamente `POST /v1/audio/transcriptions`, reduciendo Godot a un solo `SttClient` con failover ordenado.
4. **Patrones Freefall embebidos en el núcleo:** todo comando de voz o tool call MCP de OpenCode pasa por `SpatialElementTable` (`#N` + `stale_target`), `SpatialSafetyGate` (`dry_run` / `guide` / `drive` + *user-hands-win*), frontera `<untrusted_scene_data>` y `SpatialActionHistory` (deshacer con un toque en la mano derecha).

---

## 3. Diseño Detallado por Pilar

### Pilar 1 — Menús de Mano Izquierda y Derecha (Estilo Frosted Glass Unificado)

#### 1.1 Unificación Visual (mismo lenguaje que `SpatialPanel3D` y `LauncherVolume`)
- Reemplazar el `StandardMaterial3D` plano de `HandPalmMenu3D` y `HandGaugeMenu3D` por **`visionos_panel_glass.gdshader`** + **`DropShadow`** suave + tokens de **`VisionOSTheme`** (`GLASS_BASE`, pills `radius=18`, `BODY_FONT_MID_PX=18`, borde especular blanco sin neón, `hover_mix` glass lift y `7 mm` de press recoil con `SpatialAudio`).
- Tamaño ergonómico compacto (no barra gigante de escritorio):
  - **Mano izquierda:** `~0.26 × 0.082 m` (`520 × 164 px`), 4–5 pills claras con icono + etiqueta corta + indicador de estado vivo (punto/tinte sutil).
  - **Mano derecha:** `~0.28 × 0.115 m` (`560 × 230 px`), compacta en modo **Historial** (expandible a **Diales** si el usuario toca la pestaña `Diales`).

#### 1.2 Contenido de Mano Izquierda (`HandPalmMenu3D` renovado)
Configurable vía `left_palm_actions` en `settings_schema.gd` (que hoy existe pero no se lee). Por defecto:
1. **`Menú`**: alterna `LauncherVolume` (tinte activo azul suave si está abierto).
2. **`Mic IA`**: mute/unmute real del micrófono para la IA/STT sin desconectar la sesión ni abrir la ventana de transcripción. Muestra estado vivo: **Activo** (celeste/pulso), **Muteado** (coral suave + ícono tachado) o **Hablando IA**. Sincroniza con un nuevo estado `MUTED` en `ThinkingOrb`.
3. **`Escritorio`** *(boludez súper útil #1)*: alterna "Mostrar escritorio" (oculta/restaura ventanas abiertas dejando solo el Orbe y el Menú).
4. **`Recentrar`** *(boludez súper útil #2)*: recentra el workspace frente a la cabeza en 1 toque.
5. *(Opcional 5º slot / configurable)*: **`Agente`** (trae/abre `AgentStudioWindow` y dispara dictado) o **`MR / VR`** (alterna Shared Space / Full Space).

#### 1.3 Contenido de Mano Derecha (`HandHistoryMenu3D` / evolución de `HandGaugeMenu3D`)
- **Vista principal — Historial de Acciones:**
  - Fila superior: **`↶ Atrás` (Undo)** con contador `(N)`, **`↷ Adelante` (Redo)** con contador `(M)`, botón **`Diales`** (cambia a la vista clásica de 4 gauges de settings) y **`Pin`** (fija el dock en el aire usando `SpatialSurfaceChrome`).
  - Tira inferior (2–3 filas compactas): últimas acciones registradas con badge de actor:
    - `🤖 OpenCode: Abrir WebView (docs.godot...)`
    - `✋ Mano: Mover Notas → Pared`
    - `🎙️ Voz: Organizar en arco`
  - Feedback inmediato al pulsar `↶` / `↷`: audio, háptica y toast breve de qué acción se deshizo/rehízo.

#### 1.4 Historial Unificado (`SpatialActionHistory`)
- Extraer/promover `_undo_stack` / `_redo_stack` de `SpatialObjectController` a un `SpatialActionHistory` compartido (`MAX_HISTORY = 40`, señal `history_changed(undo_depth, redo_depth, recent_entries)`).
- Cada entrada registra `{ id, timestamp_ms, actor: "hand"|"voice"|"opencode_mcp"|"system", label, undo_callable_or_snapshot, redo_callable_or_snapshot }`.
- Conectar **todos** los mutadores que hoy faltan:
  - `SpatialPanel3D`, `SpatialVolume3D`, `SpatialLauncherVolume`, `ThinkingOrb`: al empezar drag (`_start_drag`) y al cerrar (`request_close`).
  - `Workspace`: `open_app()`, `show_desktop()`, `reset_layout()`, `spawn_spatial_note()`, `render_spatial_part()`.
  - `SpatialObjectController`: `arrange_workspace()` y `_apply_manipulation()`.
  - `SpaceController`: cambios de modo `Shared/Full` y anclajes.
  - **MCP Bridge**: toda ejecución de `spatial_act`, `surface_open_*`, `surface_create_3d_openscad`.

#### 1.5 Fixes Críticos de Tracking e Interacción en Manos
- **Exención de oclusión bimanual (`xr_hand_input_processor.gd:evaluate_hand_overlap`):** cuando `HandPalmMenu3D` o `HandHistoryMenu3D` está abierto y la mano opuesta entra a <22 cm de su collider, **no** marcar oclusión ni cerrar el menú.
- **Supresión de gesto `"stop"`:** mientras un menú de palma esté abierto en esa mano, `SpatialInteractionRouter` suprime el disparo del template `"stop"` para evitar falsos aborts.
- **Interacción dual sin Midas-touch global:** los menús de mano responden a **puntero armado + pinch** (estándar actual) **y** a un **toque directo dedicado** con la punta del índice opuesto (detector local solo en el collider del menú de mano con histéresis de entrada/salida y cooldown de 220 ms, manteniendo el poke desactivado en paneles del mundo).

---

### Pilar 2 — Entorno Espacial como Servidor MCP + Patrones Freefall

#### 2.1 `tools/spatial-mcp-bridge/` (Servicio Dual en PC `:4130`)
- **Northbound (MCP Streamable-HTTP):** `POST/GET http://127.0.0.1:4130/mcp` (compatible con `opencode.json` `type: "remote", oauth: false`; autenticación Bearer obligatoria si se expone fuera de `127.0.0.1`).
- **Southbound (WebSocket hacia Godot):** `ws://127.0.0.1:4130/ws/godot` con autenticación por token y reconexión automática desde Godot.
- **Caché de estado + ejecución:** Godot envía snapshots incrementales de `SpatialElementTable` cuando cambia algo (o en heartbeat cada 2 s). Las lecturas responden en `<2 ms`; las acciones se despachan por JSON-RPC sobre WS a Godot con timeout configurable y devuelven el resultado post-settle.

#### 2.2 Patrones de Freefall Integrados al Protocolo MCP
1. **`SpatialElementTable` + Resolver en 3 niveles + `stale_target`:**
   - `SpatialSceneGraphRegistry` asigna índices efímeros `#1..#N` + `table_id` + `frame_seq` a cada Window, Volume, controles clave y superficies semánticas de `SpaceController`.
   - El agente nunca inventa coordenadas `(x, y, z)`; pasa `target: "#4"` o `target: "browser"` junto con `table_id`/`frame_seq`. Si el usuario movió o cerró el objeto, Godot rechaza con `error: "stale_target"` y adjunta la nueva tabla.
2. **`SpatialSafetyGate` (Modos `dry_run` | `guide` | `drive`) + Pisos Deterministas:**
   - **Vía rápida reversible (`drive`):** abrir/mover/escalar/cerrar ventanas, compilar OpenSCAD, abrir previews → se ejecuta al instante porque queda en `SpatialActionHistory` (Undo en 1 toque en mano derecha).
   - **Pisos deterministas (siempre confirmación):** ejecutar comandos destructivos en Terminal, borrar archivos/anclas, enviar requests externos sensibles → requiere aprobación explícita en UI (`Once / Always / Reject`) o gesto `thumbs_up`.
   - **Modo `guide`:** el agente solo coloca anotaciones 3D efímeras (`SpatialGuideOverlay`: flecha/caja/círculo desde `ThinkingOrb`) sin mutar el workspace.
3. **User-Hands-Win + Kill-Switch:**
   - Si `SpatialInteractionRouter.is_user_manipulating()` es `true`, las mutaciones MCP esperan o devuelven `paused_user_active` (nunca pelean con la mano del usuario).
   - El gesto `stop` (o botón Stop en UI) dispara `POST /api/session/{id}/interrupt` en OpenCode y cancela la cola MCP pendiente.
4. **Frontera Anti Prompt-Injection:**
   - Todo texto extraído de WebView, archivos, terminal, diffs o VLM/OCR devuelto por `spatial_observe` / `spatial_inspect` se envuelve en `<untrusted_scene_data>...</untrusted_scene_data>` con instrucción de sistema de tratarlo solo como dato.

#### 2.3 Catálogo de Tools MCP del Workspace
| Categoría | Tool MCP | Qué hace en el PICO 4 Ultra |
|---|---|---|
| **Observación (Freefall)** | `spatial_observe` | Devuelve `SpatialElementTable` (`#N`, `table_id`, `frame_seq`, foco, mirada, modo Space, historial undo/redo). |
| | `spatial_inspect` | Devuelve estado detallado / contenido acotado / zoom de `#N` (marcado `<untrusted_scene_data>`). |
| **Superficies T3 Code** | `surface_open_browser` | Abre `SpatialWebPanel3D` real (Android WebView) con `url` o `html` y título. |
| | `surface_open_file_preview` | Abre `SpatialQuickLook` (código, MD, imagen, CSV/JSON, audio) o `SpatialWebPanel3D` (PDF/video) para un archivo del PC o URL. |
| | `surface_create_3d_openscad` | Compila código `.scad` vía `openscad-sidecar` (`:4120`) y spawnea un `SpatialVolume3D` manipulable en 3D. |
| | `surface_open_files` | Abre la ventana **Files** apuntando a un directorio del proyecto. |
| | `surface_open_diff` | Abre la ventana **Diff** con el diff actual de la sesión OpenCode o `git diff`. |
| | `surface_open_terminal` | Abre la ventana **Terminal** (PTY real en PC host; comandos mutantes pasan por `SafetyGate`). |
| | `surface_open_side_chat` | Abre una ventana **Side Chat** secundaria anclada junto a `#N`. |
| | `surface_open_subagents` | Abre el monitor de sesiones/subagentes activos de OpenCode. |
| | `surface_open_device` / `surface_open_pr` / `surface_open_linked` | Abre telemetría de dispositivo (PICO+PC), tablero PR o grafo de ítems vinculados (`IdeaGraph3D`). |
| **Manipulación y Guía** | `spatial_act` | `move`, `resize`, `snap_surface` (`wall`/`table`/`floor`), `focus`, `close`, `arrange` (`arc`/`grid`/`focus`), `pin` sobre `#N` con check `stale_target`. |
| | `spatial_guide` | Muestra flecha/caja/círculo/paso 3D efímero sobre `#N` (Guide Mode). |
| | `spatial_set_mode` | Cambia modo de agente (`dry_run`/`guide`/`drive`) o modo de espacio (`shared_mr`/`full_vr`). |
| | `spatial_undo` / `spatial_redo` | Deshace o rehace sobre `SpatialActionHistory` (sincronizado con mano derecha). |

---

### Pilar 3 — OpenCode v2.6.5 Server + UI Cliente en MR (Estilo T3 Code)

#### 3.1 Contrato Verificado con `opencode serve` (v2.6.5)
- **Arranque en PC:**
  ```powershell
  $env:OPENCODE_PASSWORD = "<token>"
  opencode serve --hostname 0.0.0.0 --port 4096
  ```
- **Configuración `opencode.jsonc` del proyecto:**
  ```jsonc
  {
    "$schema": "https://opencode.ai/config.json",
    "model": "opencode-go/deepseek-v4.1-flash",
    "mcp": {
      "servers": {
        "spatial-workspace": {
          "type": "remote",
          "url": "http://127.0.0.1:4130/mcp",
          "oauth": false,
          "disabled": false
        }
      }
    }
  }
  ```
- **Cliente Godot `OpenCodeV2Client` (`scripts/ai/opencode_v2_client.gd`):**
  - Autenticación: `Authorization: Basic <base64("opencode:" + password)>`.
  - **REST (`HTTPRequest`):** `GET /api/info`, `GET/POST /api/session`, `GET /api/session/{id}/message`, `POST /api/session/{id}/prompt` (`delivery: "steer"|"queue"`), `POST /api/session/{id}/interrupt`, `GET /api/permission/request`, `POST /api/session/{id}/permission/{req}/reply` (`once|always|reject`), `GET /api/model`, `POST /api/session/{id}/model`, `GET /api/fs/list`, `GET /api/fs/read/*`, `GET /api/session/{id}/diff`.
  - **Streaming SSE (`HTTPClient` no bloqueante en `_process`):** `GET /api/event?types=session.text.delta&types=session.tool.called&types=session.tool.progress&types=session.tool.success&types=session.tool.failed&types=session.idle&types=session.execution.failed&types=permission.asked` con parser de frames `\n\n`, watchdog 45 s y reconciliación tras reconectar.
  - **Compatibilidad OpenAI genérica:** cualquier otro agente compatible con OpenAI/MCP puede conectarse al mismo `:4130/mcp` o elegirse como provider/model dentro de OpenCode (`/api/provider` + `/api/model`).

#### 3.2 UI de Agente y Superficies T3 Code en MR (`AgentStudioWindow`)
Basado directamente en las dos capturas de T3 Code:
- **Ventana principal `AgentStudioWindow` (`SpatialWindow3D` frosted glass):**
  - **Sidebar colapsable de hilos:** lista de sesiones de `GET /api/session`, botón `+ Nuevo hilo`, estado activo/idle.
  - **Stream de conversación:** mensajes del usuario y del asistente en streaming incremental (`session.text.delta`), píldoras colapsables de tool calls (`spatial_observe`, `surface_create_3d_openscad`, etc.), y **tarjetas inline de permiso** (`Permitir una vez` · `Siempre` · `Rechazar`) cuando llega `permission.asked`.
  - **Composer inferior:**
    - Selector de modelo (`deepseek-v4.1-flash`, `deepseek-v4.1-flash-fast`, etc. vía `/api/model`).
    - **Botón grande de Micrófono STT ES/EN** (dictado por voz directo al cuadro de texto, con vista previa editable y opción "Auto-enviar al terminar").
    - Campo de texto editable + botón **Enviar** + botón **Stop** (`/interrupt`).
- **Paleta "Abrir una superficie" (integrada en `AgentStudioWindow` y en `LauncherVolume`):**
  Mapeo exacto a la lista de T3 Code + 3D espacial:

| Superficie T3 Code | Implementación en Spatial Workspace MR | Tipo visionOS | Fase |
|---|---|---|---|
| **Browser** | `SpatialWebPanel3D` real (Android `WebView` + barra URL/Atrás/Adelante/Recargar + inyección teclado/dictado) | Window | C |
| **Files** | Nuevo `SpatialFilesWindow` (árbol/breadcrumbs sobre `/api/fs/list` + click abre `SpatialQuickLook` o PDF/Video/3D) | Window | D |
| **Diff** | Nuevo `SpatialDiffWindow` (diff coloreado `+/-` sobre `/api/session/{id}/diff` y `git diff`) | Window | D |
| **Terminal** | Nuevo `SpatialTerminalWindow` (PTY streaming vía WS en `:4130` con historial y comandos rápidos + dictado) | Window | D |
| **3D / OpenSCAD** | `SpatialVolume3D` + `openscad-sidecar` (`:4120`, con fix de `_on_openscad_ready`) | Volume | C |
| **Side chat** | Instancia secundaria compacta de `AgentStudioWindow` anclada junto a una ventana/archivo | Window | D |
| **Subagents** | Evolución de `OrchestratorHubPanel` conectado a sesiones/sub-tareas reales de OpenCode | Window | D |
| **Device** | Evolución de `SensorLabPanel3D` + panel de estado de servicios PC (`:4096`, `:4130`, `:4120`, `:8178`, `:8765`) | Window | E |
| **Pull request** | Nueva ventana ligera conectada a `gh` / API vía bridge `:4130` | Window | E |
| **Linked items** | `IdeaGraph3D` enlazando sesiones, archivos, diffs, previews y notas | Volume | E |

---

### Pilar 4 — STT Bilingüe ES/EN de Alta Calidad (con Code-Switching y Español Rioplatense)

#### 4.1 Por qué Utterance PTT/VAD + Contrato OpenAI `/v1/audio/transcriptions`
Al dictar instrucciones técnicas en español argentino mezclado con inglés (*"abrí un webview con la doc de OpenXR y creame un soporte en OpenSCAD de 40 milímetros"*), la captura por **utterance completa** (mantener botón PTT o tap + VAD 0.9 s de silencio) logra mucho mejor code-switching y puntuación que un streaming palabra por palabra sin contexto, y además usa un único cliente HTTP en Godot para local y cloud.

#### 4.2 Stack STT Recomendado (verificado para tu PC AMD RX 6800 XT + Ryzen 9 9900X)
1. **Primario — Local en PC Host (`$0/min`, privado, ~300–550 ms):**
   - **`whisper.cpp` (`whisper-server.exe` con `ggml-vulkan` en RX 6800 XT)** + modelo **`ggml-large-v3-turbo-q8_0`** (~1.6 GB VRAM), escuchando en `:8178` con `--inference-path /v1/audio/transcriptions --language auto`.
   - **Prompt de biasing bilingüe por defecto:** `"Godot, GDScript, OpenXR, PICO 4 Ultra, OpenCode, DeepSeek, MCP, WebView, OpenSCAD, diff, commit, branch, terminal, chequeá, abrí, cerrá, mové, escalá."`
   - **Modo CPU alternativo (sin usar GPU):** `speaches` (`faster-whisper` `large-v3-turbo` INT8 en Ryzen 9 9900X AVX-512), exactamente el mismo endpoint.
2. **Fallback Automático #1 — Cloud (si el PC no responde o estás fuera de LAN):**
   - **OpenAI `gpt-4o-mini-transcribe`** (`$0.003/min`, máxima calidad en ES/EN y puntuación) o **Groq `whisper-large-v3-turbo`** (`$0.04/hr`, ~300 ms).
   - Ambos usan exactamente el mismo `SttClient` multipart `/v1/audio/transcriptions`.
3. **Upgrade Opcional — Streaming en Vivo (<250 ms):**
   - **Deepgram Nova-3 Multilingual (`language=multi`)** por `WebSocketPeer` binario (solo si en Fase E querés subtítulos apareciendo en vivo mientras hablás).
4. **Pipeline de Audio en Godot (`AudioCaptureService` + nuevo `SttClient`):**
   - Agregar resampling a **16 kHz mono PCM16** (con filtro box-average simple 48k→16k para evitar aliasing) + encoder WAV en memoria (`~32 KB/s`, 10 s = `320 KB`).
   - Puerta anti-alucinación Whisper: descartar clips `<0.3 s` o por debajo de umbral RMS; tope `45 s`.
   - **Quick wins inmediatos:** actualizar `gpt_live_client.gd:301` de `"whisper-1"` a `"gpt-4o-mini-transcribe"`, y conectar `transcript_panel.gd:228` al nuevo `SttClient` en lugar del texto hardcodeado.

---

## 4. Plan de Implementación por Fases

Cada fase termina con tests headless (`unit_tests_suite.gd`, `demo_smoke_test.gd`, `verify_demo_features.py`) y prueba real en el PICO 4 Ultra.

### Fase A — Manos Frosted Glass, Mic Mute Real e Historial Undo/Redo (2–3 días)
- [ ] **A1. `SpatialActionHistory` unificado:** extraer/promover historial de `SpatialObjectController`, sumar actor/label/timestamp + señal `history_changed`, y conectar drags manuales, cierres, `open_app`, `show_desktop`, `arrange_workspace`, `render_spatial_part` y cambios de `SpaceController`.
- [ ] **A2. API real de `Mic Mute`:** exponer `set_mic_muted` / `toggle_mic_mute` / `mic_mute_changed` en `Workspace` y `TranscriptPanel2D` (sin abrir transcripción ni cortar sesión Live), + estado visual `MUTED` en `ThinkingOrb`.
- [ ] **A3. Rediseño Frosted Glass Mano Izquierda (`HandPalmMenu3D`):** aplicar `visionos_panel_glass.gdshader` + `DropShadow` + `VisionOSTheme`, leer `left_palm_actions`, botones por defecto **`Menú · Mic IA · Escritorio · Recentrar`** con estado vivo.
- [ ] **A4. Rediseño Frosted Glass Mano Derecha (`HandHistoryMenu3D` / `HandGaugeMenu3D`):** modo principal **`↶ Atrás · ↷ Adelante` + mini-timeline con actor**, más toggle `Diales` y `Pin` usando `SpatialSurfaceChrome`.
- [ ] **A5. Ergonomía XR sin falsos disparos:** exención de `evaluate_hand_overlap()` para menú de palma activo, supresión de template `"stop"` con palma abierta, y toque directo dedicado con índice opuesto (sin re-activar poke en paneles del mundo).
- **Criterio de éxito:** en el PICO, mirar la mano izquierda muestra el dock frosted glass igual al resto de la app, `Mic IA` mutea visualmente y en audio, y mover/cerrar cualquier ventana se deshace/rehace desde la mano derecha.

### Fase B — STT Bilingüe ES/EN Real y Dictado en UI (1–2 días)
- [ ] **B1. `AudioCaptureService` 16 kHz WAV + modo Dictado PTT/VAD** (gate anti-silencio y tope 45 s).
- [ ] **B2. `SttClient` (`scripts/ai/stt_client.gd`):** cliente único multipart `POST /v1/audio/transcriptions` con failover ordenado (`LAN whisper-server → OpenAI gpt-4o-mini-transcribe / Groq`), configuración en `settings_schema.gd`.
- [ ] **B3. Launcher local `tools/stt-sidecar/`:** script PowerShell/config para levantar `whisper-server.exe` (Vulkan en RX 6800 XT) o `speaches` (AVX-512 CPU) con `ggml-large-v3-turbo-q8_0` y prompt bilingüe ES/EN.
- [ ] **B4. Quick wins:** `gpt_live_client.gd` → `gpt-4o-mini-transcribe`; `transcript_panel.gd` conectado a `SttClient`.
- **Criterio de éxito:** dictar una frase en español argentino mezclado con términos de código en inglés produce texto limpio en `<1 s` listo para enviar al agente.

### Fase C — Entorno Espacial como Servidor MCP (`:4130`) + Núcleo Freefall + Fixes de Superficies (2–3 días)
- [ ] **C1. `tools/spatial-mcp-bridge/`:** servidor dual Streamable-HTTP (`/mcp`) + WebSocket Godot (`/ws/godot`) con auth Bearer para LAN y bridge directo a `openscad-sidecar` (`:4120`, agregándole auth).
- [ ] **C2. `SpatialElementTable` + `SpatialSafetyGate` + `<untrusted_scene_data>` en Godot:** IDs `#N`, `table_id`, `frame_seq`, rechazo `stale_target`, modos `dry_run`/`guide`/`drive`, *user-hands-win* y registro en `SpatialActionHistory`.
- [ ] **C3. Tools MCP núcleo:** `spatial_observe`, `spatial_inspect`, `spatial_act`, `spatial_undo`/`redo`, `surface_open_browser`, `surface_open_file_preview`, `surface_create_3d_openscad`, `spatial_set_mode`.
- [ ] **C4. Fixes críticos de superficies y red:**
  - `app_registry.gd` `"web"` → `SpatialWebPanel3D` real.
  - `SpatialQuickLook.preview_file()` delegando PDF y Video a `SpatialWebPanel3D`.
  - Fix de `SpatialVolumeRenderer3D._on_openscad_ready()` adjuntando el mesh al host.
  - `AndroidManifest.xml` / `network_security_config.xml` permitiendo tráfico LAN para `WebView`.
  - `adb reverse` automático en `build_and_install_pico.ps1` (`4096`, `4130`, `4120`, `8178`, `8765`) + script `tools/start_spatial_stack.ps1`.
- **Criterio de éxito:** conectando `opencode` (o cualquier cliente MCP) al bridge `:4130/mcp` y pidiéndole *"abrí un browser en godotengine.org, generame un soporte de auriculares en OpenSCAD y abrí el README"*, las 3 superficies aparecen en el PICO y se pueden deshacer con la mano derecha.

### Fase D — Cliente OpenCode v2.6.5 en Godot + `AgentStudioWindow` + Superficies T3 Code (3–4 días)
- [ ] **D1. `OpenCodeV2Client` (`scripts/ai/opencode_v2_client.gd`):** REST v2.6.5 (`/api/info`, `/api/session`, `/prompt`, `/interrupt`, `/permission/{id}/reply`, `/model`, `/fs/*`, `/diff`) + SSE streaming no bloqueante vía `HTTPClient` (`/api/event?types=...`) + reconexión. Configurar `opencode.jsonc` con `opencode-go/deepseek-v4.1-flash` + MCP `spatial-workspace`.
- [ ] **D2. `AgentStudioWindow` (`SpatialWindow3D`):** UI estilo T3 Code con lista de sesiones, stream de respuestas y tool calls, cards de aprobación de permisos (`Once/Always/Reject`), selector de modelo, composer con **botón grande de Dictado STT ES/EN** y paleta **"Abrir una superficie"**.
- [ ] **D3. Superficies T3 Code prioritarias:**
  - **Files (`SpatialFilesWindow`):** árbol/breadcrumbs de `/api/fs/list` + click abre preview en `SpatialQuickLook` / `SpatialWebPanel3D` / `SpatialVolume3D`.
  - **Diff (`SpatialDiffWindow`):** visor `+/-` coloreado desde `/api/session/{id}/diff`.
  - **Terminal (`SpatialTerminalWindow`):** PTY interactivo vía WS del bridge `:4130` (con confirmación en `SafetyGate` para comandos destructivos).
  - **Side Chat & Subagents:** instancia secundaria anclable y monitor real de sesiones de OpenCode.
- **Criterio de éxito:** desde el PICO sin tocar la PC, dictás en español/inglés en `AgentStudioWindow`, DeepSeek Flash responde en streaming, llama al MCP espacial para abrir Browser/OpenSCAD/Files/Diff/Terminal, aprobás permisos si aplica, y podés interrumpir (`stop`) o deshacer (`↶` mano derecha).

### Fase E — Guide Mode 3D, Superficies Restantes y Pulido (2–3 días)
- [ ] **E1. Guide Mode 3D (`SpatialGuideOverlay`):** `ThinkingOrb` dibuja flechas/cajas/círculos 3D anclados a `#N` cuando el agente usa `spatial_guide` sin mutar la escena.
- [ ] **E2. `SpatialVerifier` (`step_done`) + Observabilidad "6 relojes" JSONL.**
- [ ] **E3. Superficies restantes de T3 Code:** **Device** (PICO + estado servicios PC), **Pull Request** y **Linked items** (`IdeaGraph3D` persistente).
- [ ] **E4. Mejoras de calidad de vida:** inyección de texto/dictado directo al `WebView` Android (`SpatialAndroidSurfaceBridge.kt`), y soporte opcional de **Deepgram Nova-3** WebSocket si querés subtítulos palabra por palabra en vivo.

---

## 5. Decisiones Abiertas para Confirmar Antes de Arrancar

1. **Botones de la Mano Izquierda:** ¿Te cierra la fila de 4 botones **`Menú` · `Mic IA` · `Escritorio` · `Recentrar`** (o preferís cambiar alguno por **`Dictar/Agente`** o **`MR/VR`**)?
2. **Mano Derecha:** ¿Preferís que abra directo en **Historial (`↶ Atrás` / `↷ Adelante` + últimas acciones)** con pestaña secundaria **`Diales`** para no perder los ajustes rápidos, o reemplazar los diales por completo?
3. **Motor STT primario:** ¿Arrancamos con **`whisper-server` local (Vulkan en tu RX 6800 XT, $0/min)** + fallback cloud (**OpenAI `gpt-4o-mini-transcribe` / Groq**), o preferís ir directo a cloud primero para probar más rápido y sumar local después?
4. **Orden de ejecución:** ¿Arrancamos en orden **Fase A (Manos + Mic + Undo/Redo) → Fase B (STT ES/EN) → Fase C (MCP + OpenSCAD/WebView/Preview) → Fase D (OpenCode v2 + UI T3 Code)**, o querés priorizar **Fase C+D (MCP + OpenCode)** antes que las manos?

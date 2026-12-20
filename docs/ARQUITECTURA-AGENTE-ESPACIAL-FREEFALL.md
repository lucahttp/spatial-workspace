# Arquitectura futura: Agente Espacial Confiable (patrones de Freefall en Spatial Workspace XR)

> **Origen:** síntesis arquitectónica basada en el análisis del repositorio `walidboulanouar/freefall` (v0.3.0, MIT) del hilo *Skydive alternative learninns*, adaptada al modelo visionOS (**Windows · Volumes · Spaces**), a las bibliotecas de gestos manuales (`XRHandPoseLibrary`, `XRHandBodyPoseDetector`, `SpatialInteractionRouter`) y al hardware PICO 4 Ultra.

---

## 1. Problema actual y por qué encajan los patrones de Freefall

Hoy `GptLiveClient` recibe voz/frames y llama directamente a ~20 herramientas en `WorkspaceVoiceTools` (`_on_gpt_live_tool_call`). Funciona bien para comandos simples, pero en sesiones largas tiene cinco debilidades estructurales que **Freefall** resuelve con un contrato limpio:

1. **Grounding frágil / coordenadas inventadas:** el modelo a veces adivina posiciones o falla en deícticos (“esto”, “la segunda ventana”) cuando la escena cambió entre el frame y la ejecución.
2. **Un solo modelo decide todo:** `gpt-live-1` planifica, evalúa riesgo, resuelve deícticos y declara “listo” sin verificación independiente.
3. **Riesgo de prompt-injection en MR:** contenido de `SpatialWebPanel3D`, PDFs, tarjetas MCP (`McpSpatialAppsRegistry`), OCR o etiquetas semánticas del sidecar puede contener texto no confiable.
4. **Sin verificación de efecto ni pausa por usuario:** si el usuario agarra una ventana mientras el agente actúa, o si un comando no surtió efecto, el agente no frena ni replanifica con evidencia.
5. **Streaming de frames sin change-gate:** enviar fotogramas periódicos enteros consume tokens y ancho de banda incluso con la escena quieta.

---

## 2. Mapa de integración sobre el modelo Windows · Volumes · Spaces

| Pieza nueva (patrón Freefall) | Rol en Spatial Workspace XR | Dónde se monta sobre la arquitectura actual |
|---|---|---|
| **`SpatialElementTable` + Resolver 3 niveles + `stale_target`** | Snapshot numerado `#N` de todos los **Windows**, **Volumes**, controles 2D visibles en `SubViewport` y objetos semánticos del **Space** (`table_id`, `frame_seq`, `role`, `label`, `pose`, `enabled`). El agente **nunca inventa coordenadas**: emite `@"botón Cerrar de Notas"` o `@#12`. Antes de actuar se revalida el objetivo; si se movió o cerró → `stale_target`. | Extiende `SpatialSceneRegistry` (`scripts/workspace/spatial_scene_registry.gd`) + `SpatialSpaceController` + `SpatialViewportBridge`. |
| **`SpatialGrammar` + `LineParser` con `StreamGuard`** | Gramática estricta de una línea por comando (`open notas`, `move @#3 wall`, `arrange arc`, `inspect @#2`, `render spatial-ui ...`, `say "..."`, `done "..."`). Ejecución streaming línea a línea con guardia anti-duplicados y corte si una línea es rechazada o truncada por tokens. | Nuevo `scripts/ai/spatial_grammar.gd` conectado a `WorkspaceVoiceTools`. |
| **`SpatialSafetyGate` (reglas + riesgo + pisos + modos)** | Combina: (1) reglas deterministas duras, (2) *fast path* para acciones reversibles conocidas, (3) score de riesgo 0..1 del `DecisionRouter`, (4) **pisos deterministas** para verbos destructivos (`delete`, `send`, `pay`, `reset`, `exec`, `share`) donde la incertidumbre siempre pide confirmación. Modos explícitos: **Dry-run** (ghost 3D), **Guide** (anotaciones 3D del orbe, cero mutación), **Background** (ventanas no enfocadas), **Drive** (control total). | Nuevo `scripts/ai/spatial_safety_gate.gd`, integrado con `SpatialInteractionRouter.is_user_manipulating()`. |
| **“User hands win” + Kill-switch gestual** | Si `SpatialInteractionRouter.is_user_manipulating()` es `true` (el usuario agarró o está apuntando/interactuando) el agente entra en pausa inmediata; el gesto `stop` (o doble `fist`) de `XRHandPoseLibrary` aborta toda tarea agéntica en curso. | Ya preparado en `SpatialInteractionRouter` + `WorkspaceVoiceTools.handle_gesture_intent`. |
| **Frontera anti prompt-injection** | Todo texto proveniente de `SpatialWebPanel3D`, `SpatialQuickLook`, `McpSpatialAppsRegistry`, OCR/VLM del sidecar y transcripciones se encapsula como datos no confiables (`<untrusted_scene_data>`) y el prompt del sistema prohíbe obedecer instrucciones contenidas en datos de escena. | `GptLiveClient` + `WorkspaceVoiceTools` + `tools/spatial-ai-sidecar/server.py`. |
| **`SpatialDecisionRouter` (5 preguntas tipadas) + `SpatialVerifier`** | Reemplaza el `DecisionRouter` demo por un juez rápido con 5 predicados (`addressed_to_agent`, `target`, `step_done`, `risk`, `needs_replan`) + fallback heurístico offline testeable headless. Tras cada acción, espera asentamiento (`settle`) y verifica `step_done` antes de aceptar `done`. | Evoluciona `scripts/ai/decision_router.gd` + nuevo `scripts/ai/spatial_verifier.gd`. |
| **Change-gate + crops en cámara / NPU** | Diff por thumbnail luma (p. ej. 96×60) + heartbeat cada 2 s sobre los keyframes de `PicoOnDeviceAiManager` / `tools/spatial-ai-sidecar/server.py`; si cambió solo una región, enviar el recorte (`crop`) + `inspect` bajo demanda para `GptLiveClient`. | `PicoOnDeviceAiManager` + `CloudSpatialApiClient` + `tools/spatial-ai-sidecar/server.py`. |
| **Guide Mode como onboarding 3D** | El `ThinkingOrb` dibuja primitivas efímeras (`box`, `arrow`, `circle`, `step`) ancladas a un Window/Volume real (“señalá y pinchá acá para abrir”, “agarrá la barra inferior”) sin modificar la escena. | Nuevo `scripts/ui/spatial_guide_overlay.gd` anclado a `ThinkingOrb` / `SpaceController`. |
| **MCP bidireccional seguro (`127.0.0.1` + token)** | (a) Desde el PICO, delegar tareas de escritorio a Mac/PC ejecutando `freefall mcp` (`freefall_run_task`, `freefall_act`, `freefall_point`); (b) exponer el propio Spatial Workspace vía sidecar local (`127.0.0.1` + Bearer token obligatorio en LAN, ya endurecido en Fase 3) como servidor MCP (`workspace_observe`, `workspace_act`, `workspace_set_mode`). | `AgentOrchestratorBridge` + `McpSpatialAppsRegistry` + `tools/spatial-ai-sidecar/server.py`. |
| **Observabilidad “seis relojes” JSONL** | Log local por acción (`observation_ms`, `transport_ms`, `inference_ms`, `dispatch_ms`, `settle_ms`, `feedback_ms`) sin telemetría externa, para medir p50/p95 entre GPT Live directo vs. planner+decider+gate. | Nuevo `scripts/ai/agent_clock_logger.gd` + vista opcional en `Avanzado → Diagnóstico`. |

---

## 3. Fases recomendadas de implementación futura

### Iteración F1 — Grounding y seguridad base (1–2 semanas)
1. Implementar **`SpatialElementTable`** sobre `SpatialSceneRegistry` + `SpaceController` (snapshot con `table_id`, `frame_seq`, revalidación `stale_target`).
2. Implementar **`SpatialSafetyGate`** (reglas + pisos + modos `dry_run` / `guide` / `drive` + pausa automática cuando `SpatialInteractionRouter.is_user_manipulating()` es `true` + abort por gesto `stop`).
3. Añadir la frontera explícita **anti prompt-injection** en `GptLiveClient` y `WorkspaceVoiceTools`.

### Iteración F2 — Decider tipado, verificación y gramática (1–2 semanas)
1. Implementar **`SpatialGrammar` + `LineParser`** con `StreamGuard` y comando `inspect` (zoom/crop sobre un panel o región).
2. Activar las 5 preguntas tipadas en `DecisionRouter` (`addressed_to_agent`, `target`, `step_done`, `risk`, `needs_replan`) con fallback heurístico offline cubierto por `unit_tests_suite.gd`.
3. Añadir **`SpatialVerifier`** (espera `settle` de layout/render antes de confirmar `done`).

### Iteración F3 — Change-gate, Guide Mode 3D y MCP bidireccional (2 semanas)
1. Change-gate luma + heartbeat 2 s + crops en `PicoOnDeviceAiManager` y `spatial-ai-sidecar`.
2. **Guide Mode** (`spatial_guide_overlay.gd`) para onboarding interactivo de los 3 gestos base desde el `ThinkingOrb`.
3. Cliente MCP hacia `freefall mcp` en PC/Mac + endpoints MCP locales autenticados en `spatial-ai-sidecar` + logger JSONL de “seis relojes”.

---

## 4. Qué NO importar de Freefall

- No acoplar el código a árboles AX 2D de macOS ni importar los monolitos `brain/loop.py` / `safety/gate.py` como librería: en XR la verdad geométrica es `SpatialSceneRegistry` + `SpaceController` + `SpatialSurfaceChrome`.
- No comprometer el presupuesto de frame del PICO 4 Ultra (malla ≤ 2 ms/frame, hand tracking 60 Hz): toda inferencia pesada del planner/VLM vive en `GptLiveClient` o en `tools/spatial-ai-sidecar` en PC-LAN, nunca bloqueando el hilo de render de Godot.

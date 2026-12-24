# Contexto para el agente flotante — investigación NVIDIA/NOCA + Freefall

> **Fecha:** 2026-12-22
> **Objetivo:** entender por qué el agente flotante de Spatial Workspace "no entiende el contexto de lo que estamos haciendo" y extraer patrones concretos de dos agentes open-source de referencia: [NVIDIA/NOCA](https://github.com/NVIDIA/NOCA) y [walidboulanouar/freefall](https://github.com/walidboulanouar/freefall).
> **Herramientas:** paquetes de documentación cargados con `context-without-pretext` (`context add` → `noca@local`, `freefall@local` → `context query`), lectura directa de los repos públicos clonados en temporal, y 6 subagentes "pasantes" con modelos Contributor/free usados solo con información pública (sin archivos ni datos privados del proyecto).

---

## 1. Resumen ejecutivo

1. **El problema no es el modelo del agente flotante, es la falta de un contrato de contexto.** En el código actual, Agent Studio/OpenCode recibe solo el texto crudo del usuario (`send_prompt(session_id, text, delivery)`), y al crear sesión solo se manda título, modelo y `location.directory`. Side Chat recibe un `context_title` que únicamente cambia el encabezado de la UI. El orquestador de voz pasa al router de decisión solo `{active_model}`. Todo el estado rico que ya existe en el workspace (`compact_context`, tabla de elementos con `table_id/frame_seq`, historial de acciones, snapshot de escena, proyecto activo, estado del mesh) queda desconectado de esas superficies o solo se obtiene si el modelo decide llamar una tool.
2. **NOCA aporta el modelo de "estado propiedad del orquestador + ledger compacto + compactación recuperable".** Los pasos no reciben salidas crudas de otros pasos: reciben un ledger por rol (outcome, state, facts, evidencia citada acotada), pueden pedir detalle paginado (`step_details` / `recall_context`), el historial se archiva antes de resumirse en un handoff de 5 secciones, y el éxito se valida contra evidencia. Además: catálogo de tools/skills con carga diferida, aprobaciones exactas por acción/argumentos, presupuestos y trazas de auditoría.
3. **Freefall aporta el modelo de "contexto por turno compacto, orientado a cambios y con seguridad en el pipeline".** Un bloque de contexto explícito por turno (`Task`, `User said`, `Tasks`, `Notes`, `Per-app notes`, snapshot con timestamp, elementos de accesibilidad `#N`, `Held modifiers`, `Confirmed commands`, `Feedback`, modo), captura de pantalla change-gated con `seq`, despacho de comandos línea por línea, un modelo de decisión barato para preguntas cerradas, gramática instantánea sin modelo, safety gate por capas con fail-closed, notas por app acotadas, MCP con loopback+token y las mismas reglas, y observabilidad por "seis relojes".
4. **Aplicación inmediata al agente flotante:** crear un `SpatialContextPacket` (paquete compacto, sanitizado y con frescura) que se inyecte al inicio/por turno en Agent Studio, Side Chat y el agente de voz, compartido con un ledger de tarea persistente y una tool MCP `spatial_context`. Luego sumar compactación con archivos, catálogo de tools con carga diferida, aprobaciones ligadas a `table_id/frame_seq` y auditoría.

---

## 2. Cómo se investigó

- **Repos públicos clonados en temporal** (solo lectura): `NVIDIA/NOCA` (commit `ae9ed5d`) y `walidboulanouar/freefall` (commit `296e5fd`).
- **context-without-pretext:** se instalaron ambos repos como paquetes de documentación locales:
  - `context add <ruta>/noca --name noca --pkg-version local` → 14 archivos, 109 secciones.
  - `context add <ruta>/freefall --name freefall --pkg-version local` → 11 archivos, 63 secciones.
  - Consultas con `context query noca@local <topic>` y `context query freefall@local <topic>` (planner, context, compaction, approval, MCP, guardrails, Lite, budgets; brain, planner, protocol, safety, screen, decision, voice) y con la tool MCP `context.get_docs` (`noca@local`, `freefall@local`).
- **Subagentes pasantes** (solo información pública, prohibido leer archivos locales o datos privados del workspace):
  - `opencode-go/beam-contributor` × 2: arquitectura NOCA; MCP/aprobaciones/auditoría NOCA.
  - `free/opencode-go:subq-savant-1.4-free` × 2: brain/streaming Freefall; seguridad/voz/MCP Freefall.
  - `opencode-go/iceman-contributor-free` × 2: checklist de contexto para agente flotante; análisis de context-without-pretext.
  - Sus resúmenes se usaron como material de apoyo; los datos de este informe se verificaron contra los repos y el código público.

---

## 3. NVIDIA/NOCA — qué hace y qué copiar

### 3.1 Arquitectura

Fuente principal: `agent/docs/architecture.md`, `README.md`, `docs/architecture.md`.

| Pieza | Responsabilidad |
|---|---|
| **CLI / host** | Crea y enlaza sandbox OpenShell con VM objetivo, gestiona aprobaciones, relay MCP, credenciales y ciclo de vida. |
| **Orchestrator** | Único dueño del estado de la tarea: planificación, scheduling, pause/stop/resume/replan, aprobaciones, presupuestos y resultado final. Los modelos proponen; nunca marcan éxito solos. |
| **Planner** | Convierte la query en un plan tipado (pasos con descripción, toolset/perfil y dependencias). El orchestrator valida referencias y ciclos. |
| **Executors** | Ejecutan un paso con un perfil (`computer_use`, `browser_use`, `terminal_use`), un modelo y tools. |
| **Assessor** | Sin tools; juzga si cada requisito está respaldado por evidencia registrada. |
| **Store** | SQLite con tarea, plan, resultados, requests humanas, eventos, uso; archivos para artefactos grandes (screenshots, historial archivado). |
| **Servicios del target** | HTTPS en la VM: computer, browser y terminal. El agente vive en un sandbox separado. |

Estados explícitos: `planning → running → ... → succeeded/failed/stopped`, con `pausing/paused/awaiting_input/interrupted`; el store valida transiciones y un stop/pause registrado primero siempre se respeta.

### 3.2 Contexto entre pasos (lo más relevante para el agente flotante)

- **Ledger compacto por rol en vez de outputs crudos.** El store es la fuente de verdad; cada rol ve una vista distinta:
  - Executor: outcome, estado dejado en el target y facts de cada paso; para pasos de los que depende, evidencia citada ≤ 2.000 caracteres + últimas 3 observaciones recortadas a 240; para el resto, evidencia ≤ 240.
  - Planner: outcome, state, facts y evidencia breve de todos.
  - Assessor: observaciones completas de pasos del plan actual; anteriores compactas.
- **State + facts + evidencia citable.** Al cerrar un paso el executor registra qué dejó en el target, valores exactos que los pasos siguientes necesitan, citando observaciones. `step_details` permite leer observaciones completas paginadas (6.000 caracteres), pero lo recuperado es historia y no evidencia propia.
- **Context compaction (guía `agent/docs/guides/context-compaction.md`).** Off por defecto; al superar un umbral (fracción del `context_window` reservando `max_output_tokens`, o tokens absolutos) se resume la parte vieja en un handoff de 5 secciones:
  1. objetivo y restricciones (incluidas correcciones posteriores);
  2. progreso verificado con observation IDs;
  3. working state (foco, selección, estado de guardado);
  4. detalles sin resolver (valores exactos, paths, evidencia conflictiva);
  5. trabajo restante, incluidos enfoques fallidos.
  El historial original se archiva antes de reemplazarlo; `recall_context` lee un mensaje por página (6.000 chars, offsets) desde el directorio de artefactos, rechazando traversal/symlinks. Un handoff describe solo el pasado; exchanges posteriores tienen prioridad. Si el resumen falla 3 veces se detienen los intentos; si las imágenes superan el límite se reemplazan screenshots viejos por placeholders. Solo se compacta el historial del **executor**; planner y assessor no se compactan.
- **Skills como catálogo diferido.** Skill = carpeta con `SKILL.md` (frontmatter YAML + Markdown, `kind: planning|execution`, perfiles). El planner ve solo nombre/descripción/kind/perfiles; el executor recibe las asignadas (máximo 3) y puede cargar otras con `load_capability`; el assessor recibe las secciones `## Verification`. `NOCA_SKILLS_DIR` permite skills externas.
- **Host context / execution_context.** Un programa embebido puede pasar un `execution_context` (qué permite/prohíbe el entorno) separado de la request, a planner/executor/assessor; debe ser consistente al reanudar. La configuración con la que arrancó la tarea es parte de la tarea: reanudar con otro modelo/servicio/skill/MCP se rechaza; solo `[limits]` puede cambiar (y se toma el más estricto).

### 3.3 MCP, aprobaciones, seguridad y auditoría

Fuentes: `docs/mcp-support.md`, `agent/docs/guides/mcp.md`, `agent/docs/guides/budgets-and-audit.md`, `docs/router-guardrails.md`, `docs/architecture.md`.

- **Descubrimiento diferido de tools MCP.** Registro por nombre + resumen corto; el agente busca con `search_tools` (BM25 local) y revela solo 1 tool por defecto (configurable 1–10) con esquema/descripción; las reveladas quedan disponibles para el paso, continuaciones, aprobaciones y compactación. El catálogo completo no se envía al modelo.
- **Aprobación exacta por acción.** Todo lo que puede mutar el target requiere aprobación humana (lecturas como screenshots, accessibility, zoom, waits no). La aprobación se ata a instancia/tarea/registro/esquema/argumentos exactos; una aprobación denegada o desactualizada no autoriza nada más. `--approve-tools` pre-aprueba la tarea pero se pierde tras crash/cambio de target (salvo overwrite de transferencias, que siempre requiere aprobación explícita). Resultados inciertos → `uncertain_call_id` y reconciliación en lugar de replay ciego.
- **Relay MCP en el host.** OAuth y credenciales quedan en el host; el sandbox solo ve un socket Unix privado sin credenciales; cada llamada se firma con clave en memoria y se valida PID/UID de kernel, nonce, generación y argumentos. La imagen del agente se verifica con firma; el proceso corre aislado y sin capabilities.
- **Lite mode.** Control directo sin modelo de los servicios (screenshot + acciones deterministas), con allowlist de rutas, validación de paths, `state_id` obligatorio para actuar sobre pantalla y SQLite local para sesiones/requests redactadas.
- **Budgets y audit traces.** Límites `max_steps`, `max_substeps` por executor, `max_model_requests` global; los contadores sobreviven pausa/resume/crash. Cada intercambio modelo/tool se escribe como evento `audit` con timestamp UTC, fase, step ID, request ID, turn number, mensajes/instrucciones, respuestas, uso, inicios/resultados de tools y errores; paginado por `seq`; credenciales/bearer/URLs redactadas; bodies de error no se loguean.
- **Router de modelos + guardrails.** Router OpenAI-compatible stateless con aliases, credenciales inyectadas y traducción de protocolos; guardrails NeMo opcionales para texto de entrada, fail-closed (`blocked` → 403, `modified`/falla → 503) y solo input de texto.

---

## 4. walidboulanouar/freefall — qué hace y qué copiar

### 4.1 Arquitectura

Fuentes: `README.md`, `protocol/README.md`, `protocol/freefall-protocol.v1.json`, `docs/llms.txt`, `src/freefall/brain/*`, `src/freefall/server/*`, `src/freefall/safety/gate.py`, `src/freefall/instant.py`.

```
Cliente nativo (captura pantalla/voz/accesibilidad, ejecuta input)
        │ WebSocket ws://127.0.0.1:8765/v1/session (JSON Schema v1)
        ▼
Brain (Python): planner + decision model + safety gate + tareas + memoria
        │ comandos línea por línea
        ▼
Cliente: ejecuta y acusa resultado (con frame_seq / seq)
```

- **Brain y cliente separados.** Un solo WebSocket por sesión; frames JSON `{type,id,session,ts,data}` validados contra JSON Schema (`additionalProperties: false`) y frames binarios de media con header de 13 bytes (`kind`, `ts`, `seq`). El protocolo v1 tiene ejemplos y tests cruzados en Python, Swift y Rust; cambios incompatibles exigen v2.
- **Roles de modelo separados:** planner (modelo grande, cualquier proveedor `vendor:model`), decision model (preguntas acotadas: ¿esto es para mí?, ¿el paso está hecho?, ¿es riesgoso?, ¿el plan quedó viejo?), STT (cloud o local), Live model opcional, grounder opcional y pointer lane opcional.
- **Modos:** `dry-run` (default programático; planea sin postear), `background` (default de la app; actúa dentro de una app sin mover el puntero), `drive` (mouse/teclado reales, opt-in), `guide` (explica/señala/dibuja y nunca actúa; el cliente rechaza líneas de input).

### 4.2 Cómo maneja el contexto

- **Bloque de contexto por turno (`src/freefall/brain/prompt.py → build_context`).** Se arma con secciones explícitas:
  - `Task:` / `User asks:`
  - `User said (latest last):` últimas 5 transcripciones
  - `Tasks:` resumen de la lista de tareas internas (`task add/activate/done`)
  - `Notes:` últimas 5 notas de la sesión (`note "..."`)
  - notas por app (máx. 10 apps × 5 notas; sanitizadas con `plain_note` para que no puedan inyectar roles/markdown; solo se envían cuando esa app es el target y **nunca** anulan las reglas de seguridad)
  - snapshot con timestamp y tamaño; cursor; elementos de accesibilidad `#N` marcados como texto no confiable; `Held modifiers`; `Confirmed commands` (últimas 12); `Feedback` (últimos 6); hints de modo; `Turn X of Y`.
- **Frame más reciente, no historial de screenshots.** Captura change-gated, con timestamp; `frame_seq` ata cada comando al frame que el modelo estaba viendo, y `captured` permite detectar frames viejos. El elemento `#N` se re-verifica justo antes de actuar y se rechaza si cambió (`stale_target`).
- **Memoria acotada.** Lista de tareas, notas de sesión y notas por app; memoria local vía `memory.set` (máx. 2000 chars, solo sesión, fuera de logs); rutinas guardadas (`routines.set`) sin coordenadas/valores de campos.
- **Despacho línea por línea.** El planner escribe una línea por comando; cada línea se parsea y ejecuta mientras el modelo sigue escribiendo. El decision model evalúa riesgo en paralelo; el orden de confirmación sigue el orden de comandos.
- **Comandos instantáneos sin modelo (`src/freefall/instant.py`).** Gramática inglesa/española acotada (scroll, tabs, zoom, click, type, open, atajos de navegador, "again"/"a little more") que evita el modelo para intents frecuentes y pasa por el mismo safety gate/modo.
- **Protocolo de sesión y rutinas.** `session.create`, `input.text.append` (con `replay`, `spoken`, `routine_only`), `frame_seq`, eventos de tarea (`task.updated` con estados active/queued/done/stopped), `routine` candidates solo para tareas exitosas iniciadas por usuario en Private mode, `routines.set`/`run <name>`.

### 4.3 Seguridad, privacidad y MCP

- **Safety gate por capas (`safety/gate.py`):**
  1. hard deny determinista (comandos destructivos, pipes a shell/intérprete, PowerShell encoded, ofuscaciones, marcas Unicode);
  2. confirmaciones estructurales (atajos que borran, cierran ventana/pestaña, envían; texto multilínea; pegar);
  3. score de riesgo del decider (timeout 2,5 s, umbral 0,6; fallback a heurística offline; si no hay score usable, se pregunta);
  4. piso por nombre del objetivo ("Delete selected", "Send", "Submit", "Pay", diálogos riesgosos): se pregunta aunque el score sea bajo.
- **Fail-closed:** sin respuesta = no (60 s), cliente sin UI = no, foco desconocido = pregunta, elemento cambiado = rechaza, frame viejo = pausa/detiene, confirmación no puede autoaprobarse. **Esc ×2** detiene todo y libera teclas/botones; el input humano gana.
- **Privacidad:** divulgación antes del primer frame (por servicio, consentimiento persistido); Private mode ata la captura a una app (pid + hora de inicio) y falla cerrado; campos password nunca se leen ni listan; FrameGuard verifica píxeles fuera del rectángulo objetivo con falla cerrado; sin telemetría; claves desde env/Keychain y redactadas de errores.
- **Voz local:** loopback literal (`127.0.0.1`/`::1`), sin redirects/proxies/claves; modelos ONNX pinneados por revisión + SHA-256; mientras se usa STT local, Live mode se deshabilita (porque Live transmite micrófono).
- **Live mode:** un modelo realtime con tools `act`, `find`, `check`, `say`, `task`, siempre por el mismo gate/modos; barge-in full-duplex opt-in; coordenadas crudas solo cerca de algo devuelto por `find`; privacidad equivalente a Private mode.
- **MCP server (`freefall mcp`):** stdio o HTTP solo `127.0.0.1` con bearer token obligatorio (comparación `hmac.compare_digest`); tools `freefall_observe` (último frame + label/modo/tareas), `freefall_run_task`, `freefall_task_status/tasks` (outcome `needs_input/completed/stopped`), `freefall_act`, `freefall_decide` (no actúa), `freefall_point`, `freefall_stop`, `freefall_set_mode` (solo idle; solo la app concede Drive). Es un cliente privilegiado más, no un bypass.
- **Observabilidad:** seis relojes por acción (observación, transporte, inferencia, despacho, respuesta de app, feedback) a JSONL local; replay/bench; benchmarks crudos commiteados y reportados con comando, runs, seed, hardware y versión; CI offline sin red ni input real.

---

## 5. Comparativa rápida

| Dimensión | NOCA | Freefall | Qué falta hoy en el agente flotante de Spatial Workspace |
|---|---|---|---|
| **Contexto entre turnos** | Ledger compacto por rol + state/facts/evidence; `step_details` paginado | `build_context` por turno con secciones explícitas; frame reciente + `transcript[-5]`, `notes[-5]`, `confirmed[-12]`, `feedback[-6]` | Agent Studio/Side Chat mandan solo el texto del usuario; el contexto rico existe pero no se inyecta |
| **Compactación** | Handoff de 5 secciones + archivos + `recall_context` paginado, solo executor | Historial acotado por diseño (frame más reciente, listas cortas) | Sin compactación ni archivo de historial; el contexto de OpenCode queda librado a la sesión |
| **Estado de tarea** | SQLite, estados validados, plan, budgets, recuperación de crash | Lista de tareas (`task add/activate/done`) en el prompt + `task.updated` | `SpatialActionHistory` es undo/redo, no ledger de objetivo/estado/facts/evidencia |
| **Tools/MCP** | Catálogo con resumen + `search_tools` BM25 y carga diferida de esquemas | MCP server con observe/run/act/decide/stop y mismas reglas | `execute_mcp_tool` ya tiene tools ricas, pero el agente flotante no las ve resumidas ni recibe su estado |
| **Aprobaciones/seguridad** | Aprobación exacta (args/esquema), reconciliación de inciertos, sandbox | Gate por capas, fail-closed, confirmación transaccional, modos, kill switch | SafetyGate se aplica al MCP bridge; el modo de Agent Studio es display; no hay binding de aprobación a `table_id/frame_seq` |
| **Frescura / staleness** | Revalida target al reanudar; evidencia citada | `frame_seq` por comando, re-chequeo de elemento antes de actuar | La tabla de elementos ya tiene `table_id/frame_seq`, pero no se pasa ni se exige en prompts del agente flotante |
| **Notas/preferencias** | Skills (catálogo + `load_capability`), execution_context | Notas por app acotadas y sanitizadas | No hay notas por app/superficie para el agente flotante |
| **Observabilidad** | Eventos `audit` paginados por `seq`, phases/IDs | Seis relojes JSONL, replay, benchmarks reproducibles | Hay historial de acciones/undo, no un log de eventos de agente ni métricas por turno |

---

## 6. Diagnóstico del agente flotante actual (código del workspace)

Evidencia en el repo (solo lectura):

1. **Agent Studio / OpenCode**
   - `godot-spatial-workspace/scripts/ai/opencode_v2_client.gd`:
     - `create_session(title)` envía `{title, model, location.directory}`.
     - `send_prompt(session_id, text, delivery)` envía solo `{text, delivery}`.
   - `godot-spatial-workspace/scripts/ui/agent_studio_window.gd`:
     - `submit_prompt_text()` agrega la burbuja local y llama `_client.send_prompt(_active_session_id, clean, "steer")`.
     - `configure_compact_side_chat(context_title)` solo guarda `_side_chat_context` y lo muestra en el encabezado; **no** lo incluye en el prompt.
2. **Lo que el workspace ya sabe y no se usa**
   - `spatial_scene_registry.gd`: `build_compact_llm_context()` (objetos, superficies semánticas, objetivo deíctico resumido) y `resolve_deictic_target()`.
   - `workspace_generative_host.gd → get_spatial_scene_snapshot()`: snapshot egocéntrico + `compact_context` + `interaction_modes` + `indirect_aim_mode` + `microgestures_enabled` + `room_scan` + `generative_count`.
   - `spatial_element_table.gd`: snapshot de elementos `#N`/`S#n`, `table_id`, `frame_seq`, `wrap_untrusted()` y `resolve_target(target, expected_table_id, expected_frame_seq)` que detecta `table_id_changed`/`moved`/`visibility_changed`/`removed`.
   - `spatial_action_history.gd`: entradas recientes con actor/etiqueta/meta + undo/redo.
   - `workspace_agent_runtime.gd`: `build_element_table_snapshot()`, `execute_mcp_tool()` con tools `spatial_observe`, `spatial_inspect`, `spatial_act`, `spatial_history`, `spatial_undo/redo`, `surface_open_*`, `project_*`, etc.; `open_side_chat()` y `open_agent_studio()` no adjuntan contexto.
3. **Voz / orbe**
   - `realtime_agent_orchestrator.gd` pasa a `decision_router.evaluate()` solo `{"active_model": ...}`; `_reply_live_chat()` y `_evaluate_route()` son heurísticas por palabras clave.
   - `gpt_live_client.gd` tiene un system prompt largo con herramientas (incluida `get_spatial_scene → compact_context`), pero el contexto es **pull-only**: el modelo debe decidir llamar la tool; no hay inyección proactiva de tarea en curso, selección, proyecto activo, acciones recientes ni notas.
4. **Conclusión del diagnóstico:** hay buenos ladrillos (snapshot, tabla con frescura, deíctico, historial, safety gate, MCP bridge), pero no hay un **broker de contexto** que los una, ni un **ledger de tarea** compartido entre voz, Agent Studio, Side Chat y MCP. Por eso el agente "no entiende nada de lo que estamos haciendo": literalmente no recibe esa información.

---

## 7. Plan de implementación propuesto (priorizado)

### P0 — Contexto compartido mínimo (mayor impacto)

1. **`SpatialContextPacket` / `SpatialAgentContextBroker`** (en `workspace_agent_runtime.gd` o módulo nuevo `scripts/ai/spatial_agent_context.gd`):
   - Armar un diccionario compacto y determinista con:
     - `task`: objetivo actual, estado, siguiente paso, `execution_context` (modo de seguridad/permisos).
     - `surface`: proyecto activo (`project_get_state`), app/ventana/pestaña activa, `context_title` real de Side Chat.
     - `scene`: `get_spatial_scene_snapshot()` (o su `compact_context`) + `room_scan` resumido.
     - `elements`: resumen + `table_id`/`frame_seq` + top-N elementos relevantes (focus/hover/deíctico) envueltos con `wrap_untrusted`.
     - `recent_actions`: últimas 5–10 entradas de `SpatialActionHistory` (actor, etiqueta, resultado).
     - `notes`: notas de tarea/superficie/app acotadas y sanitizadas (como `plain_note` de Freefall).
     - `freshness`: `timestamp_ms`, `table_id`, `frame_seq`, `scan_state`.
   - Tests unitarios: incluye objetivo deíctico correcto, respeta `include_hidden`, no filtra nodos fuera de rango, no rompe con labels maliciosos, y produce un tamaño acotado (< ~4 KB).
2. **Inyectarlo en las tres superficies:**
   - **Agent Studio / Side Chat:** al crear sesión y/o en el primer prompt, enviar un bloque de contexto estilo Freefall (secciones `Task:`, `Context:`, `Recent actions:`, `Notes:`, `Scene (untrusted):`, `Rules:`), y en Side Chat hacer que `context_title` sea contexto real (superficie/proyecto/ítem). Para sesiones existentes, enviar un delta compacto solo cuando cambie el estado relevante (evitar ruido por frame).
   - **Voz/GPT Live:** agregar el packet al inicio de sesión y en cada cambio de tarea/superficie; mantener `get_spatial_scene` como fallback de refresh.
   - **MCP:** nueva tool `spatial_context` (o `get_agent_context`) que devuelva el mismo packet y `spatial_context_search` para detalles; el agente flotante la usa como pull cuando necesita precisión.
3. **Ledger de tarea persistente compartido** (`user://agent_task_state.json` o SQLite):
   - Guardar `task_id`, `goal`, `status`, `constraints`, `facts` (valores exactos citando evidencia), `state` (qué quedó en el workspace), `recent_events`, `approvals`.
   - Exponer `spatial_task_get/update/complete` al agente flotante; todas las superficies leen el mismo ledger; `complete` requiere evidencia (no solo que el modelo diga "listo").
   - Primer paso de compactación: cuando el historial supere un umbral, generar handoff de 5 secciones (objetivo/restricciones/progreso verificado/working state/pendientes) con archivo crudo en `user://agent_context_archive/` y tool `spatial_recall_context` paginada (6.000 chars) — patrón NOCA.

### P1 — Herramientas, seguridad y decisión

4. **Catálogo de tools con carga diferida** (patrón NOCA): publicar al agente flotante solo `nombre + resumen corto + categoría` de las tools `spatial_*`, `surface_*`, `project_*`; exponer `search_tools`/`tool_schema` para traer el esquema completo bajo demanda. Evitar inyectar 30+ esquemas en cada prompt.
5. **Aprobaciones ligadas a frescura y args exactos** (NOCA + Freefall):
   - Clasificar tools en lectura vs mutantes en `SpatialSafetyGate` (ya existe base); aprobar solo lecturas automáticamente.
   - Exigir `table_id`/`frame_seq` en `spatial_act`/`surface_*` y revalidar antes de ejecutar (`resolve_target` ya lo soporta); si cambió, devolver `fresh_table` y pedir nueva acción en vez de actuar sobre estado viejo.
   - Resultados inciertos → reconciliar (re-observar) en vez de reintentar a ciegas.
   - Sincronizar de verdad el modo de seguridad mostrado en Agent Studio con el gate que aplica el workspace (hoy el pill es principalmente display).
6. **Router de decisión barato + comandos instantáneos** (Freefall):
   - Usar un decider tipado/offline para preguntas cerradas: ¿el usuario le habla al agente?, ¿la tarea está hecha?, ¿la acción es riesgosa?, ¿el plan quedó obsoleto?
   - Resolver localmente (sin modelo) intents frecuentes y deterministas sobre el workspace: abrir app/superficie, enfocar/cerrar/mover ventana, iniciar/detener escaneo, abrir mapa/barrio, undo/redo, "de nuevo"/"un poco más"; siempre por el mismo safety gate y modo.

### P2 — Observabilidad, presupuestos y protocolo

7. **Event log de agente** (`user://agent_events.jsonl`): eventos tipados con `seq`, `ts`, `phase`, `request_id`, `surface`, tool/args resumidos, resultado, latencia; redacción de secretos; base para replay/bench y para depurar por qué el agente "no entendió".
8. **Presupuestos y recuperación**: `max_steps`, `max_tool_calls`, `max_model_requests` por tarea; contadores persistentes; pausa/stop cooperativo; retries diferenciados (lectura vs mutación); recuperación tras reinicio del workspace.
9. **Notas por app/superficie**: máximo acotado (p. ej. 10 superficies × 5 notas), sanitizadas con la misma disciplina que `plain_note`, enviadas solo cuando esa superficie está activa y sin poder anular reglas de seguridad.
10. **Protocolo versionado**: si el agente flotante y el workspace se comunican por WebSocket/MCP, definir envelope + JSON Schema versionado con tests de contrato (como `freefall-protocol.v1.json`), y medir latencias por reloj (observación → contexto → inferencia → despacho → feedback).

---

## 8. Criterios de aceptación sugeridos

- Dada una tarea en curso ("estoy armando el layout de CABA locales"), el agente flotante responde correctamente sobre el proyecto activo, el barrio seleccionado, la ventana enfocada y la última acción, sin que el usuario repita nada.
- "Cerrá esto" / "movela a la pared" / "¿qué estoy viendo?" resuelven el objetivo deíctico actual usando `table_id/frame_seq` y el packet, con evidencia y sin actuar si el estado cambió.
- Un Side Chat abierto desde un panel incluye el contexto de ese panel/ítem, no solo el título.
- Al superar el umbral de contexto, se genera un handoff de 5 secciones, se archiva el historial y `recall_context` devuelve páginas correctas sin romper la tarea.
- Ninguna tool mutante del agente flotante actúa sin aprobación cuando corresponde, y un intento con estado viejo devuelve `stale`/`fresh_table` en vez de mutar el objeto equivocado.
- Tests offline cubren: packet de contexto, sanitización de notas/labels, ledger/compactación/recall, aprobaciones y frescura.

---

## 9. Referencias y transparencia

### Fuentes públicas principales
- NOCA: `README.md`; `agent/docs/architecture.md`; `agent/docs/guides/context-compaction.md`; `agent/docs/guides/budgets-and-audit.md`; `agent/docs/guides/mcp.md`; `agent/docs/configuration.md`; `docs/mcp-support.md`; `docs/architecture.md`; `docs/router-guardrails.md`; `agent_skills/`; `agent/src/noca_agent/skill_library.py`.
- Freefall: `README.md`; `protocol/README.md`; `protocol/freefall-protocol.v1.json`; `docs/llms.txt`; `docs/release-notes/v0.2.0.md` y `v0.3.0.md`; `src/freefall/brain/prompt.py`; `src/freefall/brain/loop.py`; `src/freefall/instant.py`; `src/freefall/safety/gate.py`; `src/freefall/privacy.py`; `src/freefall/mcp/__init__.py`; `BENCHMARKS.md`; `SECURITY.md`.
- Context Without Pretext: [lucahttp/context-without-pretext](https://github.com/lucahttp/context-without-pretext) — `README`, `context.index.yaml`, `skills/context-without-pretext/SKILL.md`, `src/cli/index.ts`.

### Uso de context-without-pretext en esta investigación
- Paquetes instalados en el store local: `noca@local` (109 secciones) y `freefall@local` (63 secciones), consultados con `context query` y con la tool MCP `get_docs` de `context-without-pretext`. Justo después de `context add`, el enum de librerías de la tool MCP seguía cacheado; se refrescó al consultar nuevamente.

### Límites
- Investigación documental y de código público (no se ejecutaron NOCA ni Freefall). Las afirmaciones sobre rendimiento/seguridad de Freefall provienen de su documentación y benchmarks públicos; las de NOCA, de su documentación pública y código citado.
- Los subagentes pasantes solo recibieron información pública de ambos repos y devolvieron resúmenes de apoyo; se usaron como material de contraste, no como fuente única.

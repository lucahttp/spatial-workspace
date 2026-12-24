# Acoplamiento del workspace espacial, interacción multimodal y gestos entre plataformas

**Fecha:** 22 dic 2026
**Alcance:** bocetos `IMG_3731.jpg` (Proyecto CABA / workspace) e `IMG_3732.jpg` (Orbe → buscar modelos 3D / armar silla), código Godot actual en `godot-spatial-workspace/`, y documentación pública de Apple Vision Pro, Meta Quest / Horizon OS, PICO OS 6 / PICO 4 Ultra, Magic Leap 2, HoloLens 2 / MRTK y Android XR.
**Estado:** investigación y diseño. No se modificó código de producción en esta etapa.
**Contexto previo:** [AGENT-CONTEXT-RESEARCH-NOCA-FREEFALL.md](AGENT-CONTEXT-RESEARCH-NOCA-FREEFALL.md), [DISENO-CABA-LOCALES-ESPACIAL.md](DISENO-CABA-LOCALES-ESPACIAL.md), [SPEC-SPATIALWORKSPACE-PROJECT.md](SPEC-SPATIALWORKSPACE-PROJECT.md) y [05-pico-os6-interaction-ux.md](../reports/research-2026/05-pico-os6-interaction-ux.md).

---

## 0. Resumen ejecutivo

1. **Casi todas las piezas de ambos bocetos ya existen como nodos y pantallas.** Lo que falta no es “construir la demo”, sino **acoplar el estado y las acciones** para que seleccionar, enfocar, confirmar, generar, guardar y deshacer se comporten como un solo sistema.
2. **El mayor agujero de acoplamiento es de estado:** `SpatialProjectWorkspace` emite `item_focused`, `barrio_selection_changed`, `project_loaded` y `project_closed` (`project_workspace.gd:9-12`), pero `workspace.gd` **no conecta ninguno**. El foco de una ventana no actualiza el contexto del Orbe/agente, no resalta el Idea Map y no trae realmente la ventana al frente.
3. **“Dale” hoy es una burbuja decorativa, no una confirmación.** `submit_voice_command` muestra `show_reply_bubble("Dale", 3.4)` **antes** de ejecutar la búsqueda o creación 3D (`workspace.gd:848-867`). No hay propuesta pendiente, botón, cancelación, expiración ni invalidación por cambio de contexto.
4. **El Orbe no usa hoy la ruta local determinística para 3D.** El tap/pinch en el Orbe abre GPT Live (`workspace.gd:994`); `submit_voice_command` se usa desde texto, quick actions y una heurística de Spotlight. La rama `_dictation_target == "orb"` existe (`workspace_agent_runtime.gd:681`) pero `start_dictation_for("orb")` nunca se llama. Si no hay credenciales/red del modelo Live, el flujo “Buscame modelos 3D…” no está garantizado.
5. **“Buscar modelos 3D en internet” no busca en internet.** Puntúa por palabras clave un catálogo fijo de 10 modelos CC0 de Khronos y luego descarga el `.glb` por HTTPS, con placeholder procedural inmediato y fallback (`web_3d_model_fetcher.gd:12,97,155`). “Armame una silla en 3D” es un constructor procedural por palabras clave de 9 tipos (`procedural_3d_builder.gd:10,56`), con refinamiento OpenSCAD opcional. La UX debe decir la verdad y el proveedor debe ser reemplazable.
6. **Los objetos 3D generados viven fuera del proyecto.** Se registran en `_generative_parts` y en el scene registry, tienen undo en memoria, pero no se guardan en `workspace.spatial.json`, no entran al Idea Map ni a la Bandeja persistente, y se evictan al superar `max_generative_parts` (8 por defecto). Recargar el proyecto los pierde.
7. **La selección solo llega a Mapa, DynUI e Idea Map.** `select_barrio` actualiza mapa nativo, DynUI y el nodo `n_barrio` (`project_workspace.gd:1408,1454,1522`), y persiste. No actualiza Website, Chat, PDF, Orbe ni el Spotlight; además Website y Chat son WebViews de otro origen (Zonaprop/WhatsApp), así que no se puede depender de `eval_js` para pintar el contexto.
8. **La interacción manual ya tiene buenos cimientos** (pointer armado con dwell 50 ms, gracia 0,55 s / 0,85 s sobre UI, rest-zone, freeze de aim, `claim_pinch/claim_grip`, chrome compartido GrabBar + CloseOrb, hover dwell, microgestos, palm/gauge menus, controladores). El problema es de **semántica y arbitraje**: varias puertas de entrada a las mismas acciones, significados duplicados y gestos simbólicos que no están ligados a una acción visible.
9. **La arquitectura recomendada es una sola sesión de proyecto + un solo router de intenciones + un registro único de acciones + propuestas confirmables.** El Orbe, Spotlight, palmas, controlador, gestos y teclado deben emitir las mismas intenciones y pasar por el mismo servicio de comandos, historia y safety gate.
10. **Para PICO 4 Ultra no hay eye tracking:** no se puede copiar “look + pinch” de Vision Pro literalmente. Se porta la ergonomía (hover explícito, pinch directo/rayo, dos manos, palma como Home, manipulación directa, bajo esfuerzo), reemplazando la mirada por puntero/rayo con hover y por voz contextual.

---

## 1. Qué existe ya en el repo (realidad vs. boceto)

### 1.1 Boceto `IMG_3731.jpg` — Proyecto CABA / workspace

| Pieza del boceto | Implementación actual | Evidencia | Estado de acoplamiento |
|---|---|---|---|
| **Orbe** arriba a la izquierda | `ThinkingOrb` compartido con el shell; se reposiciona al slot `orbe` del manifest | `thinking_orb.gd`; `project_workspace.gd:139-145` | 🟡 Visual y drag OK. No recibe selección ni foco; “Dale” es burbuja temporal; voz ↔ proyecto solo por frases sueltas. |
| **Idea Map** arriba al centro | `ProjectIdeaMap3D` extiende `IdeaGraph3D`; 5 nodos, perlas, cristal, GrabBar/CloseOrb; `IdeaMapTetherLayer` dibuja líneas punteadas al hover/lock | `project_idea_map.gd`; `idea_graph_3d.gd`; `project_workspace.gd:813-830,1704-1718,1790-1813` | 🟡 Hover/lock → enfoca targets y actualiza `n_barrio`. Falta el camino inverso (ventana enfocada → nodo resaltado), nodos dinámicos y tethers con selección. |
| **Mapa circular** centro | `ProjectMapPanel` + `MapLibreMap` nativo (Android/escritorio) con fallback WebView/estático; shape `circle`, tilt horizontal | `project_workspace.gd:353-386`; `scripts/ui/project/project_map_panel.gd` | ✅ Selección de barrio, pin de locales, modos de color, dos manos pan/zoom/rotación, tilt. |
| **DynUI “Habilitación 2023 / historial”** abajo izquierda | `SpatialWebPanel3D` con `assets/web/dynui.html` local; hooks `setSelectedBarrio`, `setDwellExpanded` | manifest `dynui_insights`; `project_workspace.gd:516,1470-1483` | ✅ Selección y dwell funcionan. No cruza foco desde una fila del timeline al PDF/documento. |
| **Website inmobiliaria** derecha | WebView real a Zonaprop (`listing_cdp`) + toolbar contextual | manifest `listing_cdp`; `project_workspace.gd:536-579` | 🟡 Abre, navega, guarda bookmark/pose. No reacciona a barrio/local; `set_selected_barrio` nativo no aplica a este ítem. |
| **Web Chat** arriba derecha | WebView real a WhatsApp Web (`chat_inmo`), mensajes persistidos si llegan eventos | manifest `chat_inmo`; `project_workspace.gd:1485-1556` | 🟡 Abre y persiste pose/URL. No se prefija contexto del local/barrio; `eval_js` a otro origen no es fiable. |
| **PDF habilitación** abajo derecha | `SpatialWebPanel3D` en modo PDF (`doc_hab`), paginador, dwell, marcador, stow | manifest `doc_hab`; `project_workspace.gd:581-605` | 🟡 Visible y persistido. Sin vínculo bidireccional con nodo “Habilitación + 4v” ni con la selección. |
| **“Spotlight - buscar más”** debajo del mapa | `ProjectSpotlightDock` (barra de vidrio) + `SpatialSpotlightWindow3D` | `project_spotlight_dock.gd`; `spotlight_window_3d.gd`; `workspace_agent_runtime.gd:421,728,808` | 🟡 Abre Spotlight y dictado. `search_requested`/`mic_requested` se emiten pero nadie los conecta; el dock llama directo a `toggle_spotlight`. Busca apps/items/archivos, pero **no agrega** webs/PDFs/pines al proyecto. |
| **Bandeja / Organizador espacial** izquierda arriba | `SpatialOrganizerShelf3D` como `gallery_tabs`; stow/unstow de paneles propios y externos; filtros, drop zone, undo/redo | `project_workspace.gd:607-790,1101-1294`; `spatial_organizer_shelf_3d.gd` | 🟡 Funciona y persiste ítems del proyecto. No integra 3D generados; los externos son efímeros. |
| **Foco de ventana / chrome mínimo** | `SpatialPanel3D` / `SpatialWebPanel3D` con GrabBar + CloseOrb compartidos, hover dwell (+8 s), dim de foco | `spatial_surface_chrome.gd`; `spatial_panel_3d.gd`; `workspace.gd:1844-1862` | 🟡 Mover/cerrar/enfocar dim OK. `focus_item` solo hace visible y emite señal; no trae al frente ni acerca si quedó fuera de la zona cómoda. |
| **Historial / deshacer** | `SpatialActionHistory` en runtime; dock de mano derecha (Undo/Redo/Spotlight/timeline) | `hand_gauge_menu.gd`; `workspace_agent_runtime.gd:154-170,895-907` | 🟡 Registra stow/unstow y acciones de workspace/generativas. **No** registra `select_barrio`, foco ni creación persistente de ítems. |
| **Autosave de proyecto** | `workspace.spatial.json` revisión 11, debounce 0.85 s, flush al cerrar | `project_workspace.gd:27,63-78,271-287` | ✅ Layout, selección, stow, URL/página se guardan. Falta versión/undo a nivel proyecto. |
| **Agente contextual** | Agent Studio/Side Chat/OpenCode v2 + MCP Bridge + safety gate | `workspace_agent_runtime.gd`; `tools/spatial-mcp-bridge/server.mjs` | 🔴 Agent Studio/Side Chat envían solo el prompt; `context_title` de Side Chat es display. MCP tiene `project_get_state/open/focus_item/select_barrio`, pero no `project_add_*`. |

### 1.2 Boceto `IMG_3732.jpg` — Orbe / 3D

| Pieza | Implementación actual | Evidencia | Estado |
|---|---|---|---|
| Tap/pinch en Orbe → escuchar | `_trigger_voice` emite `voice_trigger_requested`; workspace abre Transcript y llama `trigger_voice_session()` (GPT Live o fallback) | `thinking_orb.gd:851`; `workspace.gd:272,994`; `transcript_panel.gd:1335` | 🟡 Depende de GPT Live/credenciales; no usa STT 3-tier directo del proyecto. |
| “Buscame modelos 3D en internet” | Keyword match en `submit_voice_command`; muestra “Dale”; `search_3d_models_web` crea 1–3 `SpatialVolume3D` en arco a ~1.25 m, placeholder procedural + descarga GLB | `workspace.gd:839-856`; `workspace_generative_host.gd:543-627`; `web_3d_model_fetcher.gd` | 🟡 Funciona y se ve en capturas de dispositivo. Catálogo fijo, no búsqueda web; “Dale” no confirma; efímero. |
| “Armame una silla en 3D” | Keyword match; muestra “Dale”; `create_3d_object` construye silla multiparte procedural; OpenSCAD opcional por sidecar | `workspace.gd:858-868`; `workspace_generative_host.gd:631-725`; `procedural_3d_builder.gd:56-87,161` | 🟡 Funciona visualmente. No es generativo por IA; sin parámetros/variantes; efímero; “Dale” no confirma. |
| Burbuja “Dale” | `Label3D` + quad con tween y timer | `thinking_orb.gd:372-405` | 🔴 Solo texto temporal; no clickeable, sin estado pendiente. |
| Confirmación por gesto | `thumbs_up` → `confirm_action` → `save_locked_surface_anchors()`; `victory` → voz; `thumbs_down` → undo; `stop` → pausa | `interaction_router.gd:62-79`; `workspace_voice_tools.gd:446-476` | 🔴 El gesto “confirmar” no confirma la propuesta del Orbe: guarda anclas. Es simbólico y poco descubrible. |
| Quick actions 3D en Spotlight | “Buscar modelos 3D en internet” / “Armar una silla en 3D” llaman `submit_voice_command` con frase fija | `spotlight_window_3d.gd:59-115`; `workspace_agent_runtime.gd:887-891` | 🟡 Ejecuta directo (el clic ya es intención explícita), pero salta la semántica de propuesta/confirmación y duplica texto mágico. |
| Bandeja / persistencia de 3D | `_track_generative_part` registra en scene registry y `_generative_parts`; undo oculta/muestra; sin manifest | `workspace_generative_host.gd:797-820` | 🔴 Recargar proyecto elimina los 3D. No hay “guardar/anclar al proyecto”. |

### 1.3 Señales y flujos que hoy quedan “sueltos”

- `project_workspace.gd:9-12` declara `project_loaded`, `project_closed`, `barrio_selection_changed`, `item_focused`: ninguno se conecta en `workspace.gd`.
- `focus_item()` (`project_workspace.gd:1649-1691`) hace `visible = true`, abre si estaba cerrado, saca de bandeja si estaba guardado, emite `item_focused` y muestra status. No cambia profundidad/posición, no resalta Idea Map, no actualiza el Orbe.
- `ProjectSpotlightDock` emite `search_requested` / `mic_requested` (`project_spotlight_dock.gd:6-7,187-206`) sin consumidores; funciona porque el propio dock llama a `_ws.toggle_spotlight()`.
- `ProjectWorkspace` tiene paneles nativos (`dynui`, `listing`, `chat`, `doc`) con `set_selected_barrio` (`project_workspace.gd:414-468`) pero el manifest actual usa `web`/`pdf` para esas piezas. Es código de otra iteración que convive con el actual; conviene definir un solo camino o mantener el nativo como fallback explícito.
- `DEFAULT_RIGHT_HAND_GAUGES` sigue listando 8 sliders técnicos (`pinch_sensitivity`, etc., `settings_schema.gd:7-16`), pero `HandGaugeMenu3D` hoy es el dock de Undo/Redo/Spotlight/timeline. La configuración y los comandos de voz quedaron con nombres de la UI anterior.
- `DEFAULT_LEFT_PALM_ACTIONS` (`settings_schema.gd:18-25`) no incluye `spotlight` ni `voice`, aunque `_on_palm_menu_action` sí los soporta (`workspace.gd:1810-1835`).
- `get_spotlight_items()` (`project_workspace.gd:1871-1925`) expone proyecto, ítems y **solo los 5 barrios top**; no expone “agregar web/PDF/pin/3D” ni “vincular idea”.
- `workspace_agent_runtime._on_stt_transcription_ready` (`:675-692`) solo enruta a `submit_voice_command` si el target es `orb` (inalcanzable) o si es Spotlight y la frase contiene a la vez (`3d|silla|modelo`) y (`busc|arm|crea|hace|trae`). El resto de frases 3D no entran.

---

## 2. Diagnóstico de acoplamiento: qué impide que se sienta como un solo workspace

| # | Brecha | Efecto para el usuario | Evidencia |
|---|---|---|---|
| 1 | **No hay estado de sesión único ni listeners de proyecto** | Seleccionar un barrio o enfocar una ventana no cambia lo que saben el Orbe, el agente, el mapa o el Idea Map a la vez; cada componente consulta por llamadas dispersas. | `project_workspace.gd:9-12`; `workspace.gd:2329-2396` |
| 2 | **“Enfocar” no enfoca** | Desde Spotlight/Idea Map/voz la ventana puede “abrirse” detrás de otra o fuera del campo cómodo, sin traerla al arco de trabajo ni resaltar su nodo. | `project_workspace.gd:1649-1691` |
| 3 | **Selección unidireccional y parcial** | El barrio cambia Mapa/DynUI/Idea Map, pero Website/Chat/PDF/Orbe no muestran contexto; el usuario tiene que repetir “Villa Crespo” al agente. | `project_workspace.gd:1408-1431,1454-1483,1522` |
| 4 | **Idea Map solo empuja, no escucha** | Tocar una ventana o pin del mapa no ilumina su nodo; agregar una fuente nueva no crea nodo; “Habilitación 2023” no salta al PDF. | `project_workspace.gd:1704-1718,1790-1813` |
| 5 | **“Dale” no es una transacción** | No se puede aceptar, cancelar, corregir ni expirar; la acción ya ocurrió cuando aparece el texto. Si el contexto cambia, la confirmación no se invalida. | `workspace.gd:848-867`; `thinking_orb.gd:372-405` |
| 6 | **Dos rutas de voz compiten y la principal no llega al 3D local** | GPT Live puede llamar tools, pero el parser local determinístico no corre desde el Orbe; sin red/credenciales el flujo prometido falla o cae en heurísticas. | `workspace.gd:994`; `workspace_agent_runtime.gd:675-692,808-893`; `gpt_live_client.gd` |
| 7 | **Búsqueda 3D “de internet” y generación “IA” son heurísticas locales** | Expectativa vs. realidad: el usuario cree que busca/genera en web cuando hay 10 modelos fijos y 9 plantillas. Además el resultado es efímero. | `web_3d_model_fetcher.gd:12,97`; `procedural_3d_builder.gd:10,56`; `workspace_generative_host.gd:797` |
| 8 | **Faltan comandos de “agregar al proyecto”** | Spotlight solo abre/focusea lo existente. No puede cumplir “buscá otro local en Belgrano y agregalo al mapa/Idea Map” del diseño original. | `project_workspace.gd:1871`; `tools/spatial-mcp-bridge/server.mjs:358-385` (solo get/open/focus/select) |
| 9 | **Historia y persistencia no cubren lo mismo** | Undo no revierte selección de barrio, foco, “Dale” ni creación 3D persistida; al recargar se pierden 3D y historial. | `project_workspace.gd:1101-1294` (solo stow/unstow registra); `workspace_agent_runtime.gd:154-170` |
| 10 | **Puertas de entrada duplicadas sin registro común** | Palma izquierda, palma derecha, quick actions de Spotlight, voz, gestos, teclado y MCP implementan la misma acción por separado; aparecen acciones “muertas” o distintas según la puerta. | `workspace.gd:1810-1835`; `spotlight_window_3d.gd:59-115`; `workspace_agent_runtime.gd:808-893`; `interaction_router.gd:62-79` |
| 11 | **Agente sin paquete de contexto** | El agente flotante/OpenCode no recibe automáticamente proyecto, barrio, local, foco, última acción ni frescura; se lo debe pedir con tools. | `workspace_agent_runtime.gd:477-524,1004+`; `agent_studio_window.gd:865-870`; ver `AGENT-CONTEXT-RESEARCH-NOCA-FREEFALL.md` |
| 12 | **Website/Chat son orígenes externos** | `_send_web_state` hace `eval_js("window.setSelectedBarrio(...)")` sobre todas las web; en Zonaprop/WhatsApp no hay tal hook y el WebView puede estar aislado. | `project_workspace.gd:1459-1483,516-534` |

---

## 3. Arquitectura de acoplamiento propuesta

### 3.1 Principios

1. **Un dueño del estado del proyecto:** `SpatialProjectWorkspace` + un objeto de sesión (`SpatialProjectSession` / `SpatialSessionState`) que guarda y notifica. El shell (`workspace.gd`) es dueño del espacio, no de los detalles del proyecto; `WorkspaceAgentRuntime` es ejecutor de comandos, no un segundo estado.
2. **Las superficies son vistas:** Mapa, DynUI, Website, Chat, PDF, Idea Map, Bandeja, Orbe, Spotlight y menús de mano reaccionan a señales de estado; no se llaman entre sí ni guardan copias divergentes.
3. **Toda mutación es un comando:** `select_barrio`, `select_local`, `focus_item`, `close_item`, `stow/unstow`, `add_item`, `add_pin`, `link_idea`, `spawn_3d`, `confirm_proposal`, `cancel_proposal`, `undo/redo`. Cada comando produce estado nuevo + efecto visual + entrada de historial + (si aplica) autosave.
4. **Persistencia explícita en dos capas:** sesión efímera (hover, foco, propuesta pendiente, modelos 3D no guardados) vs. proyecto persistente (`workspace.spatial.json`). “Guardar en bandeja” es de sesión; “Anclar al proyecto” persiste.
5. **Una sola intención multimodal:** manos, controlador, voz, teclado y MCP se normalizan a las mismas intenciones y al mismo registro de acciones. Un clic explícito en “Crear silla” ya es consentimiento; una frase ambigua del Orbe requiere confirmación.

### 3.2 Diagrama de flujo

```text
Manos (poke / pinch directo / rayo+pinch / microgestos / palmas)
Controlador (trigger / grip / stick / A-X / B-Y / menú)
Voz (Orbe push-to-talk, dictado Spotlight, confirmación "dale")
Teclado/ratón, MCP/OpenCode
                     │
                     ▼
        SpatialIntentRouter  (normaliza + arbitra: última entrada gana,
        respeta claims, foco, riesgo, disponibilidad por modalidad)
                     │  intención {id, source, hand, target, context_seq}
                     ▼
        SpatialActionRegistry  (id, label, handler, riesgo, atajos,
        bindings de gesto/voz/controlador, disponibilidad)
                     │
          ┌──────────┴───────────┐
          ▼                      ▼
  ¿Requiere propuesta?     Comando directo
  (voz generativa,         (navegación, foco,
   mutación dudosa)         clic explícito)
          │                      │
          ▼                      │
  PendingProposal  ◄─────────────┘
  (id, args exactos, contexto, expira, riesgo)
          │  confirmar / cancelar / expirar / invalidar por cambio
          ▼
   ProjectSession / CommandBus
   ├── ProjectWorkspace (paneles, IdeaMap, Bandeja, manifest)
   ├── SpatialActionHistory (undo/redo de todo lo mutable)
   ├── Orb / Spotlight / Menús (feedback y estado)
   ├── AgentContextBroker (packet compacto para Orbe/Agent Studio/Side Chat/MCP)
   └── SafetyGate (aprobaciones exactas, frescura table_id/frame_seq)
```

### 3.3 Estado de sesión mínimo

```gdscript
# scripts/projects/spatial_project_session.gd (nuevo, RefCounted + señales)
project_id, project_revision
selection: { barrio_key, local_id }
focused_item_id: String          # ventana/volumen/orbe/idea_map
hovered_item_id: String          # efímero
idea: { hovered_node, locked_node, highlight_targets: Array[String] }
pending_proposal: Dictionary     # vacío si no hay
active_modality: { left, right, last_used }
freshness: { seq, table_id, frame_seq, changed_at_ms }
```

- `bump_seq()` cada vez que cambia selección, foco, ítems o propuesta.
- `pending_proposal` guarda `proposal_id`, `intent`, `args`, `summary`, `risk`, `origin`, `created_at`, `expires_at`, `context_seq`, `preview_items`.
- Cualquier cambio de `project_id`, `selection` o `focused_item_id` que altere el objetivo incrementa `context_seq` e **invalida** la propuesta (se muestra “El contexto cambió; pedime de nuevo”).
- El paquete de contexto para agentes se arma desde este estado + `get_state_summary()` + `SpatialSceneRegistry.build_compact_llm_context()` (patrón del informe NOCA/Freefall).

### 3.4 Matriz de acoplamiento del boceto 2

| Evento / comando | Mapa | DynUI | Website | Chat | PDF | Idea Map + tethers | Orbe / Contexto | Bandeja | Persistencia / Historia |
|---|---|---|---|---|---|---|---|---|---|
| `select_barrio(key, source)` | Resalta polígono, KPI, hace fly-to suave | `setSelectedBarrio`, scores y timeline | Context strip nativo “Villa Crespo · 87/100 · $…” (sin `eval_js` cross-origin) | Context strip + sugerencia de mensaje editable (no autosend) | Contador/estado de habilitación si aplica | Actualiza `n_barrio`, etiqueta/subtítulo; pulso breve de tethers | Chip de contexto y prefill de próxima frase | Sin cambio | Persistente; entrada de historial + undo |
| `select_local(local_id)` | Centra pin correspondiente | Filtra/expande timeline del local si hay dato | Resalta ficha; si es nativo `set_selected_local` | Prefill de consulta con local | Salta a página si está mapeada | Actualiza `n_local`, resalta nodos que lo incluyen | Chip “Local CdP 3756” | Sin cambio | Persistente; historial |
| Foco de ventana (`panel_focused`) | Si hay vínculo, resalta barrio/pin | Idem | Context strip visible | Idem | Idem | **Camino inverso:** resalta nodos que tengan ese `item_id` en `targets`; tethers tenues 1.5 s | Actualiza `focused_item_id`; próxima frase “cerrá esto” resuelve la ventana | Tarjeta activa | Efímero; opcionalmente entrar en historial si viene de comando explícito |
| Hover/lock de nodo Idea Map | Fly-to si el nodo tiene barrio/pin | Dwell si comparte target | Pulso de foco en la ventana | Pulso | Pulso | Hover: tethers dashed; lock: tethers persistentes + foco de targets | Contexto del nodo | — | Lock efímero salvo si se guarda como vista |
| `focus_item(id)` | — | — | — | — | — | Resalta nodos vinculados y pulsa tether | Actualiza foco y contexto | Pasa tarjeta a activa | Historial si se pidió por voz/agente |
| `open_spotlight("project")` | — | — | — | — | — | — | Prefill con selección actual | — | — |
| `project_add_web/pdf/item(url, título)` | — | — | Nueva ventana en pose cómoda | — | — | Nuevo nodo “Fuente” con target al nuevo ítem | Toast + “Dale” de resultado | Nueva tarjeta | Persistente; historial + undo (cierra y quita) |
| `project_add_pin(lat, lon, barrio, local)` | Pin nuevo en mapa + vínculo | Timeline si trae datos | Ficha si trae URL | — | — | Nodo/local vinculado | Chip del local | — | Persistente; historial |
| `stow_surface` / `unstow_surface` | — | — | — | — | — | — | Status | Oculta/muestra + tarjeta | Persistente si es ítem del proyecto; historial ya existe |
| `spawn_3d(kind/prompt)` (confirmado) | — | — | — | — | — | Nodo opcional si se ancla | “Dale” real + resultado | “Guardar en bandeja” / “Anclar al proyecto” | Efímero por defecto; al anclar, persistente e historial |
| `undo` / `redo` | Revierte selección si aplica | Idem | Idem | Idem | Idem | Revierte nodos/links | Toast de qué se deshizo | Revierte stow/unstow | `flush_save()` si toca el manifest |

**Notas clave de implementación de esta matriz:**

- **Website/Chat cross-origin:** no depender de JS inyectado. Agregar un “context strip” nativo superpuesto en el chrome de `SpatialWebPanel3D` (debajo del título/URL) con el barrio/local activo y un botón “Copiar contexto”/“Usar en consulta”. Si más adelante hay bridge de origen propio (página local o WebView con preload), ahí sí propagar el estado.
- **Website/Chat/PDF en el manifiesto** son ítems `web`/`pdf`; los paneles nativos `project_listing_panel`, `project_chat_panel`, `project_doc_panel`, `project_insights_panel` no se usan en CABA. Recomendación: mantener las superficies reales (WebView/PDF) como camino principal y convertir los paneles nativos en fallback/desktop offline o retirarlos del árbol de decisión para evitar dos semánticas.
- **Foco real:** `focus_item` debe (a) sacar de bandeja / abrir si estaba cerrado, (b) si está fuera del campo cómodo (±~35° H, ±~20° V; ver PICO) mover suavemente a pose de foco **sin** destruir su pose guardada de layout, o al menos traerla delante en el eje Z; (c) `panel_focused` + dim del resto; (d) resaltar nodos vinculados. Si el usuario ya la acomodó a propósito, no moverla si está dentro del campo cómodo.
- **Idea Map dinámico:** extender `idea_map` del manifest con nodos tipo `source`/`local`/`doc`/`custom` y `targets: [item_id]`; `ProjectIdeaMap3D` necesita `sync_nodes(defs)` y `set_highlighted_target(item_id)`. Los nodos existentes pueden seguir siendo datos, pero el estado `n_barrio`/`n_local` debe derivarse de `selection`, no quedar hardcodeado en el seed.

### 3.5 Modelo de “propuesta + Dale” (Sketch 1)

```text
Usuario: "Buscame modelos 3D en internet" (o "Armame una silla en 3D")
   │
   ├─► ASR (STT 3-tier o GPT Live transcript) + parser local determinístico
   │      intent = search_models_3d(query, count) | create_object_3d(kind, prompt)
   │
   ├─► ¿La frase vino de clic explícito en quick action? ──sí──► ejecutar directo
   │
   └─► no ─► ProjectSession.create_proposal(intent, args, preview, risk=low)
                │
                ├─ Orbe: estado LISTENING → PROPOSING; tarjeta 3D anclada
                │   "Buscar 3 modelos 3D abiertos (CC0) y traerlos a tu arco"
                │   [ Dale ]  [ Cancelar ]  [ Cambiar búsqueda ]
                ├─ Voz: "dale" / "confirmá" / "listo" (solo con propuesta activa)
                ├─ Gesto: pulgar arriba mantenido / pinch en el botón Dale
                ├─ Controlador: trigger sobre Dale
                └─ Timer / cambio de contexto / "cancelá" / "pará" → cancelar
                         │
                         ▼ confirmada
             SpatialActionRegistry.execute("spawn_3d", ...)
               ├─ Orbe: PROPOSING → SEARCHING / SHAPING
               ├─ Objetos: placeholder inmediato (<300 ms feedback) → GLB/OpenSCAD si carga
               ├─ Resultado: "Dale · 3 modelos" o "Dale · Silla 3D" + acciones
               │   [Guardar en bandeja] [Anclar al proyecto] [Otra variante] [Descartar]
               └─ Historial: una entrada "Buscar modelos 3D (3)" / "Crear Silla 3D"
```

**Reglas semánticas de “Dale”:**

1. Se muestra **antes** de ejecutar y representa una acción futura, no un resultado.
2. “Dale” por voz solo es válido si hay `pending_proposal` activa, originada por el mismo usuario en los últimos segundos y con `context_seq` vigente. Sin propuesta, “dale” no dispara nada.
3. El botón “Dale” debe ser un control real en un panel/insignia 3D (collider capa 2 + `SpatialViewportBridge`), alcanzable por pinch directo, rayo+pinch, poke y trigger; tamaño de impacto generoso; texto grande; sin depender de visión fina.
4. **No duplicar confirmación:** un clic/pinch explícito sobre el botón de quick action “Buscar modelos 3D” o “Armar una silla” ejecuta directo. La confirmación existe para la frase de voz, que es más ambigua, y para acciones costosas/irreversibles.
5. La propuesta expira (p. ej. 15–20 s) y se invalida si cambia proyecto, barrio, local, foco o la selección del modelo; se avisa con un sonido suave y el Orbe vuelve a reposo.
6. “Dale” nunca debe ser la única señal de éxito: el resultado muestra qué se creó, origen (catálogo CC0 / procedural / OpenSCAD / fallback), y ofrece deshacer.

**Sobre la honestidad del 3D:**

- Etiquetar la búsqueda como **“Catálogo 3D abierto (CC0)”** por defecto; si se agrega un proveedor web real (API externa o índice propio), mostrarlo como `provider: "web"` y su procedencia. El contrato `search_models(query, count) -> [{id,title,source,url,thumbnail?}]` debe quedar detrás de una interfaz, no dentro de una constante de 10 entradas.
- Etiquetar la creación como **“Silla procedural”** vs **“Silla OpenSCAD”** (si el sidecar respondió) vs **“Modelo IA”** si algún día se integra un generador real. No prometer “generado por IA” con una plantilla.
- Cada volumen 3D debería tener acciones de resultado: **Guardar en bandeja** (sesión), **Anclar al proyecto** (persistente en manifest, aparece en Bandeja/Spotlight/Idea Map), **Otra variante**, **Abrir en OpenSCAD**, **Descartar**. Anclar crea un ítem `type: "3d"` con `{generator, kind, prompt, provider, source_url, pinned, transform, bounds}`; los no anclados siguen efímeros y se evictan.
- Los modelos 3D generados deben nacer dentro del campo cómodo y sin tapar el Orbe, el mapa ni la tarjeta de propuesta: usar un “spawn slot” reservado (p. ej. arco a 1,25–1,45 m, ±25°, ligeramente por debajo del horizonte) y comprobar colisiones con el layout del proyecto activo.

---

## 4. Modelo de interacción: manos + voz + controladores

### 4.1 Gramática de entrada (qué hace cada modalidad)

| Modalidad | Gesto / entrada | Semántica | Implementación actual / ajuste |
|---|---|---|---|
| **Mano cerca (directo)** | Índice extiende y toca botón/panel (poke) | Click en UI; en volumen 3D, rotar con inercia (momentum poke) | `xr_hand_input_processor` near-field + `SpatialViewportBridge`; hysteresis 1,8/3,2 cm en menús de palma; `SpatialVolume3D` momentum poke. |
| **Mano cerca (directo)** | Pinch índice-pulgar o puño (grip) | Agarrar y arrastrar objeto/asa; pinza directa en botón/asa | `claim_pinch` / `claim_grip`; `SpatialSurfaceChrome.hit_grab_bar` / `hit_close_orb_direct`; umbral de arrastre 1,8 cm en Orbe. |
| **Mano media/lejana** | Rayo de mano + pinch | Seleccionar, arrastrar ventana, activar botón; hover reticle visible | Pointer armado tras 50 ms de pointing; gracia 0,55 s (0,85 s sobre UI); aim congelado durante pinch; `pinch_aim_latch_enabled=true`. |
| **Microgestos** | Thumb tap / double tap / swipe izq-der / swipe arriba-abajo | Tap = click en hovered; swipe = navegar tarjetas; scroll = scroll/zoom del hovered | `hand_microgesture_engine.gd`; `workspace.gd:1217-1360`. Útil sentado y con brazos apoyados. |
| **Palma abierta** | Palma arriba sostenida 0,24 s (izq: Home; der: Historial/Spotlight) | Abre menú de palma; el gesto “stop” se suprime mientras el menú está activo | `hand_pose_engine.gd:616-641`; `hand_palm_menu.gd`; `hand_gauge_menu.gd`. Gracia 0,35 s. |
| **Posturas simbólicas** | Victory / thumbs up / thumbs down / stop; mano arriba | Voz, confirmar, deshacer, pausa; menú | `interaction_router.gd:62-79`; **ajustar**: thumbs-up solo confirma propuesta activa; no guardar anclas por sorpresa. No usarlas como camino primario. |
| **Controlador** | Trigger = click/pinch; Grip = agarrar; Stick = profundidad/scroll; **A/X** = voz; **B/Y o Menú** = palma izq / dock der; **click stick** = recentrar | Igual semántica que manos + atajos | `xr_manager.gd:388-402`; `controller_pointer.gd`; háptica en `trigger_haptic_pulse`. |
| **Voz** | Push-to-talk (Orbe, palma, A/X) o sesión Live; confirmación “dale”; cancelar “cancelá/pará” | Intención → parser local → propuesta/ejecución; navegación directa; generación con confirmación | `thinking_orb`, `workspace.submit_voice_command`, `workspace_agent_runtime.start_dictation_for`, `gpt_live_client`. Unificar en el router. |
| **Teclado/ratón** | Click/arrastrar; atajos actuales 1–5 perfiles, F6 Sensor Lab, F7 MR, F9/F10 demos, N nota, M palma, J dock, Ctrl+K Spotlight | Fallback de escritorio y pruebas | `workspace.gd:1652-1684`; útil para desarrollo, no para usuario XR. |

### 4.2 Reglas de arbitraje y fiabilidad

1. **La última entrada humana gana** y `claim_pinch` / `claim_grip` garantizan un solo dueño por gesto. Extender el patrón con `claim_poke(owner)` y `TargetEntity` para que un poke no active a la vez un botón y un volumen.
2. **Hover antes de actuar:** el rayo/puntero debe mostrar objetivo y estado (`idle → hover → armed → pressed → dragging`) con histéresis y feedback en <300 ms. No usar sonido automático de hover; reservar audio espacial para agarre, snap, error y confirmación.
3. **Zona de descanso y oclusión:** manos relajadas (p. ej. bajo 0,48 m respecto al pecho/cabeza, `xr_hand_input_processor.gd:15-26`) no deben disparar clicks ni Midas touch. Manos ocluidas pueden mantener un grip 1–2 frames, pero no iniciar acciones nuevas.
4. **Pérdida de tracking:** congelar puntero y drag durante la gracia; no soltar el objeto en el primer frame perdido; mostrar un anillo tenue “manos no visibles” y mantener voces/controlador disponibles. La mano recuperada no debe disparar un click fantasma.
5. **Un gesto, un dueño, una acción:** no anidar detectores (PICO OS 6); el mismo `InteractionKind` (`direct_pinch`, `poke`, `ray_based_pinch`, `pointer`, `gaze_pinch`) decide semántica. En PICO 4 Ultra `gaze_pinch` no se emite.
6. **Tolerancias generosas:** targets de botón ≥ 44 px lógicos y ~2,5–3 cm físicos a distancia de uso; deadzones y cooldowns (p. ej. cooldown 1,6 s en gestos de plantilla, 220 ms en poke de menús); nunca exigir precisión de dedos en gestos simbólicos.
7. **Fallback permanente:** cualquier acción debe poder hacerse por al menos dos modalidades (p. ej. mover ventana: mano/controlador; confirmar: botón/voz/controlador; abrir Spotlight: dock/palma/atajo/voz). Si una modalidad falla o se desactiva, las demás siguen.
8. **Cambio de modalidad sin menú:** al tomar el controlador, la mano se desactiva para esa mano; al soltarlo, la mano vuelve tras la gracia. El HUD debe indicar la modalidad activa (mano izq/der, controlador, voz) sin invadir el campo visual.

### 4.3 Menús de palma: propuesta concreta

| Menú | Gesto | Estado actual | Propuesta |
|---|---|---|---|
| **Palma izquierda = Home** | Palma abierta 0,24 s | `DEFAULT_LEFT_PALM_ACTIONS`: Mic IA, Agente, MR/VR, Escritorio, Recentrar, +Nota | Añadir **Spotlight** y **Voz** a los defaults (ya soportados por el handler). Mantener máximo 6–8 acciones; incluir estado visible (mic muteado, MR/VR, Spotlight abierto). En proyecto, primera fila: “Proyecto / Idea Map / Bandeja”. |
| **Palma derecha = Historial y foco** | Palma abierta 0,24 s | `HandGaugeMenu3D`: Apps, Spotlight, Atrás, Adelante, Pin, Cerrar + timeline 2 filas | Mantener Undo/Redo/Spotlight/timeline. Renombrar en schema y voz lo que quedó como “gauges” técnicas; exponer “Pin” como “Fijar dock”. La timeline debe mostrar también selección/foco si se registran en historia. |
| **Dock Spotlight del proyecto** | Botón “Spotlight - buscar más” / mic | Abre Spotlight / dictado | Pasarlo a modo proyecto: placeholder “Buscar en el proyecto o pedir algo…”, mostrar chips de selección actual, y ofrecer acciones “Agregar al proyecto” cuando corresponda. |

### 4.4 Flujos detallados del boceto 1

#### Flujo A — “Buscame modelos 3D en internet”

1. **Inicio:** usuario mira el Orbe y hace pinch (rayo o pinza cerca) o pulsa A/X del controlador o toca el botón Voz de la palma. No se activa por un simple roce de dedo (el poke directo al Orbe está deshabilitado a propósito, `thinking_orb.gd:933`).
2. **Escucha:** el Orbe pasa a `LISTENING`; aparece un chip de escucha (“Escuchando…” + nivel de voz + “Cancelar”). Si hay proyecto abierto, el chip muestra “Proyecto: CABA Locales · Villa Crespo”.
3. **Transcripción:** ASR local (STT 3-tier) o GPT Live transcript. El parser local corre **primero** y reconoce `search_3d_models(query="modelos 3D", count=3)` aunque no haya red/LLM. Si la frase es más libre (“traeme algo lindo para la mesa”), cae al LLM con contexto.
4. **Propuesta:** tarjeta “Buscar modelos 3D abiertos (CC0)” con resumen, cantidad, proveedor visible y botones `[Dale] [Cancelar] [Cambiar]`. El Orbe pasa a `PROPOSING` (o `LISTENING` con acento ámbar).
5. **Confirmación:** botón Dale (pinch directo, rayo+pinch, poke o trigger), voz “dale/confirmá/lista”, o pulgar arriba **sostenido** con la tarjeta visible. Cualquier otra acción (seleccionar barrio, cerrar ventana, cambiar de proyecto) invalida la propuesta.
6. **Ejecución:** `SEARCHING`; se crean los volúmenes con placeholder procedural inmediato y se descarga el GLB; si falla la red se queda el placeholder con badge “Sin conexión · modelo de reemplazo”. Al terminar, el Orbe pasa a `IDLE` y muestra “Dale · 3 modelos” con acciones de resultado.
7. **Alternativas sin manos:** controlador con trigger en Dale; voz; si no hay credenciales Live, el flujo sigue funcionando por STT + parser local. Si no hay micrófono, el botón de Spotlight quick action ejecuta directo.

#### Flujo B — “Armame una silla en 3D”

1. **Inicio** igual que A, o el usuario dice la frase mientras el Orbe está en escucha.
2. **Propuesta:** “Crear Silla 3D procedural (escritorio, 4 patas, respaldo). ¿Dale?” con `[Dale] [Cancelar] [Elegir objeto]`. “Elegir objeto” permite cambiar a mesa/lámpara/estantería sin repetir la frase (o dictar “una mesa”).
3. **Confirmación** igual que A (un solo `confirm` compartido).
4. **Ejecución:** `SHAPING`; `Procedural3DBuilder` genera la silla en <15 ms; si `use_openscad=true` y hay sidecar, se reemplaza suavemente al llegar el STL (sin parpadeo). Etiqueta de origen: “Silla procedural” o “Silla OpenSCAD”.
5. **Post-acción:** el volumen queda seleccionado con un anillo tenue; acciones espaciales: mover con GrabBar/gesto, escalar, **girar con poke + inercia** (PICO momentum poke), guardar en bandeja, anclar al proyecto, variante, descartar. “Otra variante” no requiere nueva confirmación de voz si se pidió por botón; si se pidió por voz, muestra propuesta corta.

### 4.5 Flujos detallados del boceto 2

- **Elegir barrio con la mano:** el usuario toca un polígono del mapa circular (rayo+pinch o poke directo) → `select_barrio(key, "map")` → mapa resalta, DynUI actualiza timeline/scores, Idea Map actualiza `n_barrio`, Website/Chat/PDF muestran context strip, Orbe actualiza chip y el agente recibe el nuevo contexto. La acción se registra en historial y autosave.
- **Elegir barrio con voz:** “Seleccioná Belgrano” o “Mostrame Belgrano” con el Orbe/Spotlight → mismo comando. Si hay más de un barrio con nombre parecido, el Orbe muestra propuesta “¿Belgrano o Belgrano Chico?”. `select_barrio_from_text` ya existe (`project_workspace.gd:1433`); debe aceptar prefijo “mostrame” y no depender de que el texto contenga solo el nombre.
- **Idea Map → fuentes:** hover sobre una perla muestra tethers punteados y etiquetas de targets; pinch/tap bloquea el nodo, enfoca y trae al frente cada target con foco real; un segundo pinch lo desbloquea. Al enfocar una ventana, sus nodos vinculados se iluminan y los tethers aparecen 1,5 s aunque no haya hover (camino inverso).
- **Mover / cerrar ventanas con fiabilidad:** agarrar la GrabBar (pinch/grip, rayo o directo) y arrastrar; al soltar, la ventana se autoguarda y queda en su sitio. El CloseOrb requiere intención clara (rayo+pinch, pinza directa o trigger; no proximidad pasiva) y se resalta en rojo al hover. Si la mano se pierde durante el arrastre, el objeto queda congelado y no se suelta hasta que vuelva o se cancele con B/Y/“cancelá”.
- **Spotlight “buscar más”:** abrir desde el dock, palma o Ctrl+K. Con query:
  - items/barrios/acciones existentes → resultados instantáneos y directos;
  - archivos remotos → búsqueda de archivos OpenCode (ya existe);
  - URL/ruta reconocible → acción “Agregar Website/PDF al proyecto” con preview;
  - frase libre → “Pedir al agente” (abre Agent Studio/OpenCode con paquete de contexto) o “Dictar consulta”; si el agente propone cambios, pasan por el mismo `PendingProposal`/SafetyGate.
- **“Habilitación 2023” → PDF:** la fila/timeline de DynUI y el nodo `n_doc` deben poder enfocar `doc_hab` y resaltar la página correspondiente. La bidireccionalidad puede empezar siendo un mapeo explícito en el manifest (`targets`, `focus_page`) antes de intentar leer el DOM de un WebView.
- **Preguntar al agente:** “¿qué barrio me conviene?” desde Orbe o Side Chat debe incluir en el prompt el paquete compacto: proyecto, barrio/local, foco, acciones recientes, elementos relevantes envueltos como no confiables, y `seq/frame_seq`. El agente no debe pedir “¿de qué proyecto hablás?”.

### 4.6 Ergonomía, accesibilidad y estados de error

- **Sentado / brazos apoyados:** el rest-zone y los microgestos permiten operar sin levantar los brazos; las acciones primarias deben estar a ≤ ~35° horizontales y ≤ ~20° verticales del centro de visión (PICO Spatial Design), con paneles a ~1,2–1,8 m o volúmenes a escala real.
- **Una mano / mano dominante:** `dominant_hand` y `one_handed_mode` ya existen en schema; la UI debe poder operar todo con una mano (p. ej. menú de palma de la mano activa o botón Spotlight).
- **Sin eye tracking:** no usar “mirar para seleccionar” como mecanismo primario en PICO 4 Ultra. Modo opcional `head_hand_t2i` (ya en schema) puede servir para apuntar con cabeza+mano, pero el valor por defecto debe ser `hand_ray`/puntero con hover visible.
- **Estados de error:**
  - red/GLB → placeholder visible + badge “sin conexión / fallback”; reintentar desde la tarjeta de resultado;
  - OpenSCAD sidecar ausente → versión procedural + badge “OpenSCAD no disponible”; sin bloquear;
  - GPT Live sin credenciales → STT 3-tier + parser local + comandos de navegación; avisar “Modo local” en el chip de voz;
  - Website/Chat cross-origin no responde a JS → context strip nativo, sin errores en consola;
  - dos manos compiten → gana el claim activo; la otra mano ve el hover pero no dispara;
  - cambio de foco/barrio durante una propuesta → se invalida y se pide de nuevo.
- **Movimiento y feedback:** feedback/recordatorio <300 ms; transiciones grandes 300–800 ms con easing; evitar animaciones en Z que mareen; respetar `reduced_motion`; no mover la cámara sin intención explícita.
- **Medición:** tiempo a primera acción, activaciones accidentales, tasa de clicks fantasma, abandonos de propuesta, tiempo de recuperación tras pérdida de tracking, latencia de confirmación, SUS/NASA-TLX breve y SSQ. Validar en PICO 4 Ultra cuando vuelva ADB (hoy `adb devices` vacío).

---

## 5. Investigación de gestos y controles por plataforma

### 5.1 Comparativa

| Plataforma | Selección / activación | Interacción directa (cerca) | Manipulación | Sistema / Home / navegación | Voz | Lección para nuestro workspace |
|---|---|---|---|---|---|---|
| **Apple Vision Pro (visionOS)** | Mirar + pinch (look-and-pinch); pinch-and-hold para opciones; pinchar y arrastrar | Tocar directamente elementos; usar manos a la distancia natural; ventanas con barra de ventana y esquinas de redimensionar | Pinch-drag; dos manos para zoom/rotar; scroll con gesto de muñeca; pinchar y mantener para opciones | Mirar palma y girarla para Home/Control Center; Digital Crown/top button para volumen/immersión; Siri | Siri y dictado | La mirada es un cursor gratuito que PICO 4 Ultra no tiene: reemplazar por hover explícito + puntero; sí copiar la palma como Home, el chrome mínimo, dos manos para precisión y manipulación directa. |
| **Meta Quest / Horizon OS** | Raycast + pinch con manos; trigger en controlador; touch directo cerca; microgestos de pulgar | Toque directo, pinza/agarre; rayos con retícula; alternar manos/controlador sin fricción | Direct drag; dos manos para escalar/rotar; sinergia manos+controlador | Ray + botones del controlador, gesture system, teclado; microgestos para atajos sentado | Voz del sistema/IA | Input hierarchy y multimodality: última modalidad usada gana; ofrecer ray para lejos y toque para cerca; microgestos para bajo esfuerzo; tolerancias y mitigaciones para limitaciones de tracking; nunca gestos simbólicos como única vía. |
| **PICO OS 6 / PICO 4 Ultra** | `InteractionKind`: DirectPinch, Poke, GazePinch, RayBasedPinch, Pointer; hover effect; condiciones de colisión + interactuable | DirectPinch/Poke cerca; ray-based pinch lejos | Drag/escala/rotación; dos manos; momentum poke al soltar; escala ↔ sensibilidad | Sistema PICO; acá no hay SO 6 completo en 4 Ultra (OS 5.15.7), sin eye tracking | Voz del sistema + micrófono de apps | Es nuestro modelo primario: `InteractionKind` ya está en `interaction_router.gd`; aplicar hover consistente, un gesto por scope, TargetEntity/claim por entidad, momentum poke fiel (acumular e inyectar al soltar), métricas ±33,5°H/±20°V y motion 300–800 ms. |
| **Magic Leap 2** | Near-field: poke/pinch directo; far-field: rayo + botón/gesto | Interacción directa precisa en campo cercano | Pinch/grab; manipulación con dos manos | Controlador/gestos; sistema de menús de mano | Voz | Diseñar explícitamente **dos campos**: cerca (dedos/poke/pinza directa) y lejos (rayo+pinch). No mezclar semántica de poke (click en botón) con poke (rotar volumen) sin reglas de contexto. |
| **HoloLens 2 / MRTK** | Hand ray + air tap; gaze + commit como fallback; botones con affordance | Direct manipulation: tocar, agarrar, mover como objetos reales; fingertips colisionables | Grab/move; dos manos; near manipulation | Start menu, hand rays, gaze; voces del sistema | Voz / dictado | Affordance primero: botones y asas visibles, nada de gestos simbólicos que haya que aprender; el rayo de mano debe verse y tener hover; cerca = tocar/agarrar, lejos = rayo; la voz es un canal paralelo, no un modo aparte. |
| **Android XR** | Gestos naturales (pinch select/hold), puntero/controlador, teclado/ratón, multimodal | Toque/pinch; compatibilidad con móviles y controles | Gestos de sistema para Home/Overview/Back; apps espaciales en Home Space/Full Space | Gesture nav + botones de sistema; múltiples apps | Gemini / voz | Multimodal desde el día uno; separar **Home Space** (convivencia) de **Full Space** (inmersión); definir un gesto/acción “atrás/home” consistente (en nuestro caso palma + `Esc`/B-Y) y no depender de un único sensor. |
| **Base escritorio / teclado-ratón** | Click/arrastrar | Mouse | Teclas/rueda | Atajos actuales | Dictado | Debe seguir funcionando para desarrollo y accesibilidad; el layout de datos/acciones no debe bifurcarse por plataforma. |

### 5.2 Patrones que conviene adoptar (y cuáles no)

**Adoptar:**

- **Hover explícito + objetivo claro** en todo lo apuntable (paneles, mapa, perlas, volúmenes, Orbe, botones de propuesta, asas); sin hover no hay confianza en interacción remota.
- **Dos campos:** directo/cerca (poke, pinch directo, grab) vs. rayado/lejano (rayo visible + pinch, trigger); la distancia y la modalidad deciden, no menús.
- **Palma como Home/Control Center:** izquierda = acciones rápidas/estado; derecha = historial/undo/Spotlight; siempre con la misma posición y gesto, con gracia para evitar parpadeo.
- **Microgestos para sentado:** thumb tap para click sobre hovered; swipe lateral para navegar; scroll de pulgar para scroll/zoom; no requieren levantar el brazo.
- **Dos manos para precisión:** mapa (pan/zoom/rotar), ventanas grandes, volumen 3D seleccionado; una mano para navegación y consumo.
- **Manipulación directa con física:** agarrar asas visibles, arrastrar con inercia controlada, rotación con poke + momentum al soltar, snapping opcional.
- **Confirmación visible para acciones generativas:** botón grande + voz + controlador + gesto opcional, con cancelación/expiración.
- **Fallbacks honestos:** si falla red/LLM/tracking, la acción sigue disponible por otra modalidad y se dice claramente qué pasó.

**Evitar / adaptar:**

- **Look-and-pinch literal en PICO 4 Ultra:** no hay eye tracking; no prometer “mirá y pinzá”. Si en el futuro hay PICO con eye tracking, `gaze_pinch` ya está en el enum y se puede activar sin cambiar la semántica.
- **Wrist flick / gestos de muñeca como scroll principal:** útiles en Vision Pro por su sensor, pero en PICO son menos fiables y cansadores; preferir microgesto de pulgar + stick/scroll.
- **Air tap simbólico sin affordance:** evitar thumbs-up/victory como camino primario; si se conservan, solo como atajos opcionales, con hold/confianza y acción visible.
- **Siempre escuchando:** sin wake word fiable, la voz debe ser push-to-talk o sesión explícita; “dale” solo cuenta si hay propuesta pendiente.
- **Botones chicos o gestos de precisión milimétrica:** ampliar targets, usar histéresis/deadzones; nunca exigir dos gestos simultáneos para una acción básica.
- **Mover ventanas sin que el usuario lo pida:** el foco debe acercar solo si está fuera del campo cómodo, y nunca cambiar la pose guardada sin posibilidad de deshacer.

### 5.3 Mapa de gestos recomendado para nuestro workspace

| Acción del workspace | Mano (primario) | Controlador | Voz | Alternativa / nota |
|---|---|---|---|---|
| Activar botón / fila / chip | Rayo+pinch o poke directo; thumb tap sobre hover | Trigger | — | Hover reticle + estado pressed; target ≥ 44 px. |
| Mover ventana / Orbe / dock | GrabBar: pinch directo, rayo+pinch o grip | Grip | “mové esto a la izquierda” (opcional) | Cerca: dedos; lejos: rayo; el objeto no se suelta en dropout. |
| Cerrar ventana | CloseOrb: rayo+pinch, pinza directa o trigger | Trigger sobre CloseOrb | “cerrá esto” | CloseOrb rojo en hover; nunca por proximidad pasiva. |
| Redimensionar | Esquinas de resize en hover o dos manos | Grip + stick/segundo controlador | — | No bloquear si una mano se pierde; cancelar con B/Y. |
| Seleccionar barrio / pin | Tocar mapa / pin | Trigger | “seleccioná Belgrano” | Feedback inmediato en mapa + DynUI + Idea Map + chip de contexto. |
| Enfocar fuente del Idea Map | Rayo+pinch / poke en perla | Trigger | “mostrame la habilitación” | Camino inverso: foco de ventana ilumina perla; tethers con pulso. |
| Explorar Idea Map | Hover (dwell) sobre perla | Rayo | “¿qué fuentes tengo?” | Hover: tethers breves; lock: fijos; escape/segundo tap desbloquea. |
| Abrir Home / acciones rápidas | Palma izquierda abierta 0,24 s | B/Y o Menú (mano izq) | “menú” / “inicio” | Tocar opción con dedo opuesto (poke) o rayo+pinch. |
| Historial / Undo / Spotlight | Palma derecha abierta 0,24 s | B/Y o Menú (mano der) | “deshacé” / “spotlight” | Dock pinnable; timeline 2 filas; nombres técnicos fuera de la UI. |
| Scroll / zoom de mapa o web | Microgesto de pulgar (scroll) sobre hovered; dos manos en mapa | Stick | “acercá el mapa” | En mapa: pan/zoom/rotación bimanual ya implementados. |
| Dictar / hablar al Orbe | Botón Voz de palma o A/X; luego hablar | A/X | — | Push-to-talk; barra de nivel; cancelar con “cancelá”/B/Y. |
| Confirmar propuesta “Dale” | Botón Dale: pinch directo / rayo+pinch / poke; pulgar arriba sostenido (opcional) | Trigger sobre Dale | “dale” / “confirmá” / “listo” | Solo con propuesta activa; expira y se invalida por cambio de contexto. |
| Cancelar propuesta / pausar | Botón Cancelar; palma abierta mientras se muestra | B/Y | “cancelá” / “pará” / “stop” | `stop` se suprime si el menú de palma está activo (ya implementado). |
| Generar / buscar 3D | Botón quick action (directo) o propuesta de voz | Trigger | “buscame modelos 3D…” / “armame una silla…” | Propuesta → Dale; resultado con acciones de guardar/anclar/variante. |

---

## 6. Plan de implementación priorizado

### P0 — Hacer que el flujo se sienta real y confiable

1. **Sesión de proyecto + señales**
   - Crear `SpatialProjectSession` (o estado equivalente en `project_workspace.gd`) con `selection`, `focused_item_id`, `pending_proposal`, `seq`.
   - Conectar en `workspace.open_project()` (`workspace.gd:2329`) `project_loaded`, `project_closed`, `barrio_selection_changed`, `item_focused` a handlers del shell.
   - Propagar contexto al Orbe (chip), Spotlight (prefill) y `AgentContextBroker` (packet).
   - Tests: señales emitidas y recibidas una sola vez; contexto actualizado en <1 frame.
2. **“Dale” real + ruta de voz del Orbe**
   - `OrbProposalCard` 3D anclado al Orbe (botones Dale/Cancelar/Cambiar) + `PendingProposal` en sesión + expiración/invalidación por `seq`.
   - Hacer que el tap del Orbe abra una sesión de voz que use STT 3-tier + parser local determinístico para comandos del workspace, con GPT Live como fallback/enriquecimiento (no como único camino).
   - Eliminar la rama muerta `_dictation_target == "orb"` o conectar de verdad `start_dictation_for("orb")`; unificar `_on_stt_transcription_ready` con el parser.
   - Mapear `confirm_action` a `pending_proposal.confirm()`; si no hay propuesta, el gesto no guarda anclas sorpresivamente.
   - Tests: propuesta creada, confirmada por botón/voz/trigger, cancelada, expirada, invalidada por cambio de barrio; sin doble ejecución.
3. **Acoplamiento mínimo del boceto 2**
   - `focus_item` con foco real (despertar + traer al frente si está fuera de campo cómodo + dim + reverse idea highlight).
   - Reverse highlight en `IdeaGraph3D`: `set_highlighted_target(item_id)` y pulso de tethers.
   - Context strip nativo en Website/Chat/PDF (sin `eval_js` cross-origin).
   - Registrar `select_barrio`, `select_local` y `focus_item` en `SpatialActionHistory` con undo/redo; `flush_save()` en cambios de selección.
   - Tests: `project_workspace_smoke_test` ampliado; unit tests de `focus_item`, selección e historia.

### P1 — Completar la visión del boceto

4. **Registro de acciones + unificación de menús**
   - `SpatialActionRegistry` con bindings por modalidad; migrar `_on_palm_menu_action`, `_on_spotlight_action`, quick actions, atajos y voz.
   - Conectar o eliminar `search_requested`/`mic_requested` de `ProjectSpotlightDock`; pasar `source="project"` a Spotlight.
   - Añadir Spotlight y Voz a la palma izquierda; limpiar los nombres legacy `right_hand_gauges` (o separar “gauges de ajuste” de “dock de historial”).
   - Tests: cada acción es alcanzable por ≥2 modalidades; no hay handlers duplicados.
5. **“Agregar al proyecto” desde Spotlight/agente**
   - Implementar `project_add_item` (web/pdf), `project_add_pin`, `project_link_idea`, `project_remove_item` en `ProjectWorkspace`, runtime y MCP bridge, con safety gate y undo.
   - Hacer dinámico el Idea Map (nuevo nodo fuente/local ligado a targets); actualizar `n_barrio`/`n_local` desde `selection`.
   - Spotlight: detectar URL/ruta → acción “Agregar al proyecto” con preview; “Pedir al agente” adjunta paquete de contexto.
   - Tests: agregar URL crea panel + nodo + target y persiste; undo lo quita; reload lo restaura.
6. **3D honesto, guardable y acoplado**
   - Interfaz `ModelSearchProvider` (catálogo CC0 por defecto; proveedor web opcional); badge de origen en la UI.
   - Resultado 3D con acciones “Guardar en bandeja” (sesión) y “Anclar al proyecto” (ítem `type:"3d"` persistente); agregar a Spotlight/Bandeja/Idea Map.
   - `spawn_3d` en el registro de acciones; variantes; integración de `SpatialActionHistory` con cleanup correcto (no solo ocultar).
   - Tests: reload restaura 3D anclado; no anclado se evapora; fallback offline visible; sin doble spawn por doble confirmación.

### P2 — Pulido, ergonomía y medición

7. **Refinar interacción 3D**
   - Momentum poke al soltar (ya esbozado en informe PICO OS 6), escala ↔ sensibilidad, `TargetEntity`/`claim_poke`, hover unificado, dos manos para editar ventana/volumen.
   - Perfiles de sensibilidad (`showcase | editing | browsing`) y modo sentado/una mano.
   - Estado de tracking perdido visible y recuperación sin clicks fantasma.
8. **Observabilidad y validación en dispositivo**
   - Event log de comandos/confirmaciones (`seq`, `proposal_id`, latencia, modalidad, resultado) para depurar.
   - Pruebas en PICO 4 Ultra con `tools/pico-agentic-tools` y skill `pico-xr-testing` cuando ADB esté conectado; métricas de la sección 4.6.
   - Mantener suites headless actuales en verde (base: `unit_tests_suite` 294, `pico_ux_test` 296, `gesture_suite_test` 118, `demo_smoke_test`, `project_workspace_smoke_test`, `verify_demo_features.py`).

### Archivos que tocaría la primera iteración (P0)

| Archivo | Cambio |
|---|---|
| `scripts/projects/project_workspace.gd` | Emitir sesión/estado; `focus_item` real; reverse highlight; registrar selección/foco en historia; contexto para web externas. |
| `scripts/workspace/workspace.gd` | Conectar señales al abrir proyecto; unificar voz/Orbe con parser local; handler de propuesta; chip de contexto. |
| `scripts/workspace/thinking_orb.gd` | Estado `PROPOSING` + tarjeta/botones Dale/Cancelar; `show_reply_bubble` queda para acuses breves. |
| `scripts/workspace/workspace_agent_runtime.gd` | STT del Orbe real; contexto en Agent Studio/Side Chat; quick actions vía ActionRegistry; `_on_stt_transcription_ready` sin heurística frágil. |
| `scripts/xr/interaction_router.gd` / `workspace_voice_tools.gd` | `confirm_action` ligado a propuesta; `cancel_action`; claims de poke. |
| `scripts/workspace/idea_graph_3d.gd` / `scripts/projects/project_idea_map.gd` | `set_highlighted_target`, pulso de tethers, sincronización dinámica de nodos. |
| `scripts/ui/spatial_web_panel_3d.gd` | Context strip nativo para superficies cross-origin. |
| `scripts/projects/project_spotlight_dock.gd` / `scripts/ui/spotlight_window_3d.gd` | Modo proyecto, quitar señales muertas, acciones “agregar”. |
| Tests (`unit_tests_suite.gd`, `gesture_suite_test.gd`, `project_workspace_smoke_test.gd`, `pico_ux_test.gd`) | Cobertura de sesión, propuesta, confirmación por modalidades, foco, reverse highlight, add item, 3D anclado. |

---

## 7. Decisiones que conviene cerrar antes de codificar

1. **Alcance de la confirmación:** recomendación → confirmar por voz toda acción del Orbe que cree/modifique algo (buscar 3D, armar objeto, agregar al proyecto); ejecutar directo navegación, foco, cerrar, seleccionar barrio y clicks explícitos en quick actions. ¿Se acepta esta asimetría?
2. **Proveedor 3D “internet”:** opciones → (a) catálogo CC0 local + descarga real, etiquetado honestamente (rápido, offline-friendly, sin API keys); (b) integrar un proveedor web real (API de modelos) con costos/latencia/claves; (c) ambos detrás de la misma interfaz. Recomendación: (c) empezando por (a).
3. **Website/Chat:** recomendación → mantener WebViews reales y sumar context strip nativo; no intentar inyectar JS en orígenes ajenos. Si se quiere que la página reaccione, usar una página puente propia o el panel nativo.
4. **Persistencia de 3D:** recomendación → efímero por defecto (sesión), persistente solo al “Anclar al proyecto”; así el manifest no crece con pruebas y el usuario decide qué queda.

---

## 8. Fuentes y transparencia

### Fuentes públicas de investigación de gestos

- Apple — *Use gestures with Apple Vision Pro*: <https://support.apple.com/en-us/117741>
- Apple — *Learn basic gestures and controls on Apple Vision Pro* (User Guide): <https://support.apple.com/guide/apple-vision-pro/basic-gestures-and-controls-tan1e2a29e00/visionos>
- Meta — *Hands Best Practices*: <https://developers.meta.com/vr/design/hands-best-practices/>
- Meta — *Hands Gesture Design*: <https://developers.meta.com/vr/design/hands-gesture-design/>
- Meta — *Hands*: <https://developers.meta.com/vr/design/hands/>
- Meta — *Hands Limitations & Mitigations*: <https://developers.meta.com/vr/design/hands-limitations-mitigations/>
- Meta — *Design Microgestures*: <https://developers.meta.com/vr/design/design-microgestures/>
- Meta — *Interactions Input Mappings*: <https://developers.meta.com/vr/design/interactions-input-mappings/>
- Meta — *Interactions Input Hierarchy*: <https://developers.meta.com/vr/design/interactions-input-hierarchy/>
- Meta — *Interactions Multimodality*: <https://developers.meta.com/vr/design/interactions-multimodality/>
- Meta — *Touch*: <https://developers.meta.com/vr/design/touch_usage/>
- Meta — *Ray casting*: <https://developers.meta.com/vr/design/raycasting_usage/>
- PICO — *A New 3D Interaction Paradigm for Spatial Applications*: <https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/>
- PICO — *Spatial Design* (documentación y métricas citadas en el informe local): <https://developer.picoxr.com/document/spatial-design/>
- Magic Leap 2 — *Hand Tracking Design*: <https://developer-docs.magicleap.cloud/docs/guides/features/hand-tracking/hand-tracking-design/>
- Microsoft Learn — *Direct manipulation with hands*: <https://learn.microsoft.com/en-us/windows/mixed-reality/design/direct-manipulation>
- Microsoft Learn — *HoloLens 2 gestures for authoring and navigating*: <https://learn.microsoft.com/en-us/dynamics365/mixed-reality/guides/authoring-gestures-hl2>
- Android Developers — *Android XR foundations*: <https://developer.android.com/design/ui/xr/guides/foundations>
- Informe interno previo: [05-pico-os6-interaction-ux.md](../reports/research-2026/05-pico-os6-interaction-ux.md)

### Evidencia de código (solo lectura)

- `godot-spatial-workspace/scripts/projects/project_workspace.gd`
- `godot-spatial-workspace/scripts/workspace/workspace.gd`
- `godot-spatial-workspace/scripts/workspace/thinking_orb.gd`
- `godot-spatial-workspace/scripts/workspace/workspace_generative_host.gd`
- `godot-spatial-workspace/scripts/workspace/workspace_agent_runtime.gd`
- `godot-spatial-workspace/scripts/workspace/workspace_voice_tools.gd`
- `godot-spatial-workspace/scripts/ui/spotlight_window_3d.gd`
- `godot-spatial-workspace/scripts/projects/project_spotlight_dock.gd`
- `godot-spatial-workspace/scripts/ui/web_3d_model_fetcher.gd`
- `godot-spatial-workspace/scripts/ui/procedural_3d_builder.gd`
- `godot-spatial-workspace/scripts/xr/interaction_router.gd`
- `godot-spatial-workspace/scripts/xr/xr_manager.gd`
- `godot-spatial-workspace/scripts/xr/xr_hand_input_processor.gd`
- `godot-spatial-workspace/scripts/xr/hand_palm_menu.gd`
- `godot-spatial-workspace/scripts/xr/hand_gauge_menu.gd`
- `godot-spatial-workspace/scripts/xr/settings_schema.gd`
- `godot-spatial-workspace/projects/caba-locales.spatialworkspace/workspace.spatial.json`
- `tools/spatial-mcp-bridge/server.mjs`

### Límites

- No hubo validación en PICO 4 Ultra en esta etapa: `adb devices` no listó dispositivo conectado. Las conclusiones de interacción son de código y documentación; los umbrales finos (tamaños, gracia, tiempos de propuesta) deben ajustarse con pruebas en dispositivo.
- La investigación de plataformas se hizo sobre documentación pública de los fabricantes; Meta, Apple y PICO actualizan estas guías con frecuencia (las páginas de Meta consultadas están fechadas en 2026).

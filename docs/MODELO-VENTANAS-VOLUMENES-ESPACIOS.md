# Revisión del proyecto con el modelo visionOS: Windows · Volumes · Spaces

**Referencia:** [imclab/Apple-Vision-PRO-AR-VR-XR-AI](https://github.com/imclab/Apple-Vision-PRO-AR-VR-XR-AI#features) (sección visionOS Features) y el esquema visual de Apple:
- **Windows:** superficies 2D con controles y contenido plano (en visionOS: SwiftUI + contenido 3D embebido). Son la “app” clásica dentro del espacio.
- **Volumes:** contenedores 3D *bounded* (acotados) con profundidad real (RealityKit / Unity); se ubican como objetos en el espacio, tienen tamaño finito y no te sumergen.
- **Spaces:** el entorno mismo. **Shared Space** = apps/ventanas/volúmenes conviven lado a lado sobre tu habitación real (passthrough); **Full Space** = experiencia inmersiva que controla todo el entorno (p. ej. Happy Beam, Diorama, Swift Splash).

La idea del usuario:
- **Volúmenes interactivos:** orbe de voz, menú/lanzador, gestor de artículos giratorio (carrusel).
- **Ventanas:** settings, preview de cosas, browser/PDF, etc.
- **Espacios:** escaneo de la habitación y anclaje de contenido a superficies reales.

---

## 1. Mapa completo del proyecto actual → Windows / Volumes / Spaces

### 1.1 Windows (superficies 2D)

| Elemento actual | Implementación | Contenido | Acción propuesta |
|---|---|---|---|
| `SpatialPanel3D` (base) | `scripts/ui/spatial_panel_3d.gd` | Cualquier `SubViewport` 2D | Pasa a ser la **base de Window** (`SpatialWindow3D`) |
| `SpatialWebPanel3D` (Web/PDF/video) | `scripts/ui/spatial_web_panel_3d.gd` | WebView/MediaPlayer/PdfRenderer nativo o fallback | Window (hereda de la base) |
| `CodeStudioPanel` | `scenes/main.tscn` + `code_studio.gd` | Editor de código / VFS | Window (app “Código”, opcional) |
| `WebPreviewPanel` | `web_preview.gd` | Navegador / resumen | Window (app “Web / Preview”) |
| `TranscriptPanel` | `transcript_panel.gd` | Voz, transcripción, ajustes de IA | Window “Voz / Transcripción”; la burbuja breve vive en el orbe (Volume) |
| `SpatialLabPanel` | `spatial_lab_panel.gd` | Telemetría: FPS, estado MR, bloques, superficies | Window “Diagnóstico” (o dentro de Ajustes → Avanzado) |
| `OrchestratorHubPanel` | `orchestrator_hub_panel.gd` | Tareas/agentes, artefactos MCP | Window “Agentes” (Avanzado) |
| `SensorLabPanel3D` | `sensor_lab_panel_3d.gd` (2.013 líneas) | Cámaras estéreo, depth, body tracking | Window “Sensores” (Avanzado/IA), mover lógica a `scripts/dev/` |
| **Settings** (hoy parte de Ajustes/gauges) | `spatial_settings_manager.gd` | Opciones de app | **Window “Ajustes”** (4 secciones + Avanzado) |
| **Ayuda / Cómo usar** | nuevo | 3 gestos + botones | Window “Ayuda” |
| `SpatialNote` | `spatial_notes.gd` | Tarjeta 2D con texto | **Window pequeña** (nota adhesiva) con barra/orbe |
| `SpatialQuickLook` — imagen/texto/audio/PDF/URL | `spatial_quick_look.gd` | Preview 2D | Window “Vista previa” |
| Artefactos MCP 2D (`cost_telemetry`, `github_pr_board`, `terminal_task_runner`, `docs_knowledge_graph`) | `mcp_spatial_apps_registry.gd` | Tarjetas informativas | Window (o Volume si el contenido es 3D) |
| Generative UI `container="window"` o `"web"` | `spatial_ui_parser.gd` + `spatial_ui_renderer_2d.gd` | Formularios, listas, gráficos 2D | Window |
| `WindowControls` / barra inferior actual | `window_controls.gd`, `spatial_panel_3d.gd` | Cerrar/minimizar/agarrar | Chrome estándar de Window |

### 1.2 Volumes (objetos 3D acotados e interactivos)

| Elemento actual | Implementación | Contenido | Acción propuesta |
|---|---|---|---|
| `ThinkingOrb` (orbe de voz) | `scripts/workspace/thinking_orb.gd` | Orbe de estados + burbuja de voz | **Volume “Voz”** interactivo, siempre presente en Shared Space |
| **Menú / Lanzador / “Inicio”** | nuevo (`LauncherVolume`) | Grilla/anillo de apps + tira de ventanas abiertas | **Volume interactivo** (reemplaza barras 2D/hub) |
| `DocumentCarousel3D` (“gestor de artículos giratorio”) | `scripts/workspace/document_carousel_3d.gd` | Tarjetas/artículos en arco 3D | **Volume “Artículos”** (mantener giro/paginación; sin chrome de panel) |
| `IdeaGraph3D` | `idea_graph_3d.gd` | Grafo de ideas/satélites | **Volume “Ideas”** |
| `SpatialVolume3D` (genérico) | `spatial_volume_3d.gd` | Modelos 3D, charts, callouts, terreno, OpenSCAD, glTF | **Base de Volume** (`SpatialVolumeRoot`); su renderer `spatial_volume_renderer_3d.gd` |
| `SpatialMapDiorama` | `spatial_map_diorama.gd` | Diorama OSM + relieve | **Volume “Mapa 3D”** (tabletop) |
| QuickLook 3D (modelos, OpenSCAD) | `runtime_mesh_loader.gd`, `spatial_quick_look.gd` | Modelo 3D / parte OpenSCAD | **Volume “Modelo 3D”** |
| Generative UI `container="volume"` | `spatial_ui_renderer_2d.gd`/`spatial_volume_renderer_3d.gd` | Escenas 3D generadas por IA | Volume |
| `SpatialPads3D` (Archivar/Descartar) | `spatial_pads_3d.gd` | Bandejas 3D con física decorativa | Volume “Bandejas” (posible retiro: es más un gesto de UI de escritorio que una app) |
| `McpSpatialAppsRegistry` 3D (`spatial_room_twin`) | `mcp_spatial_apps_registry.gd` | Gemelo de sala / grafo 3D | Volume |
| Ornamento de UI (`container="ornament"`) | `spatial_ui_parser.gd` | Controles flotantes anclados a Window/Volume | Ornamento de Window/Volume, no un tipo nuevo |

### 1.3 Spaces (el entorno y el marco de todo)

| Elemento actual | Implementación | Rol | Acción propuesta |
|---|---|---|---|
| **Shared Space** (modo por defecto) | `XROrigin3D` + `WorldEnvironment` + passthrough `alpha_blend` | MR: ventanas y volúmenes flotan sobre la habitación real | Estado por defecto; orbe + menú (Volumes) + Windows que abras |
| **Full Space** (modo inmersivo) | `set_passthrough(false)` / entorno VR + sky/env | Inmersión total, foco, escaneo | Modo explícito desde Menú/Ajustes (p. ej. “Espacio completo”), con vuelta clara a Shared Space |
| **Escaneo / Malla / Planos / Semántica** | `pico_spatial_mesh_manager.gd`, `spatial_environment.gd`, `OpenXRBdSpatialSensingExtension` | Geometría de la habitación para ocluir, colisionar y anclar | **Servicio de Space** (`SpaceController`): estados `idle → escaneando → congelado`, cobertura, LOD, presupuesto 2 ms |
| **Anclas / Snap a superficies** | `spatial_panel_3d.gd` (surface lock), `spatial_environment.gd` (`spatial_anchors.json`), pared/mesa | Pegar Window/Volume a paredes, mesas, piso | Regla de **Space**: los objetos se anclan al Space; el dueño del snap es `SpaceController` |
| **Escena semántica / cajas** | `_on_scene_entity_updated`, `RoomLayoutBuilder` | Mesas, paredes, puertas, ventanas, humanos | Etiquetas de Space consultables por UI y voz |
| **Cámara/NPU/IA de entorno** | `pico_ondevice_ai_manager.gd`, `semantic_object_tracker_3d.gd`, `cloud_spatial_api_client.gd`, sidecar LAN | Percepción del entorno real | Servicio de Space (opcional, on-demand) |
| **Simulador demo** | `spatial_demo_simulator.gd` | Habitación sintética para desktop/headless | Fallback de Space en desktop/CI |
| **Persistencia de escritorio** | `workspace_layout_xr.json` | Posiciones de ventanas/volúmenes | Estado del Space por sesión |
| **Pointer / manos / rayos** | `xr_manager.gd`, `controller_pointer.gd` | Cómo interactuás *dentro* del Space | Sistema de entrada del Space (transversal a Window/Volume) |
| **Barras del sistema / debug / demo tour** | `system_bars.gd`, `DebugLabel`, `_demo_tour_*` | Chrome de sistema actual | Se reemplaza por el **Menú Volume**; debug/tour solo en modo desarrollador |

---

## 2. Diagnóstico: qué encaja y qué no

### Encaja bien
- `SpatialPanel3D` ya es prácticamente una **Window** visionOS (SubViewport + superficie + barra + orbe de cierre + resize + snap).
- `ThinkingOrb`, `DocumentCarousel3D`, `IdeaGraph3D`, `SpatialVolume3D`, `SpatialMapDiorama` ya son **Volumes** de hecho (3D, acotados, movibles).
- `SpatialEnvironment` + `PicoSpatialMeshManager` + anclas + snap ya son el **Space** (aunque repartidos en 4 scripts).

### Inconsistencias actuales respecto del modelo
1. **No existe el tipo**: todo cuelga de `Node3D`/`SpatialPanel3D` sin una distinción explícita Window/Volume/Space; el menú y las barras son “paneles” 2D, no un Volume de sistema.
2. **La entrada no es un escritorio**: arranca con 9+ nodos visibles (paneles, carrusel, orbe, sensores, hub, barras) en vez de **orbe + menú**.
3. **Space implícito**: no hay estados de Space (Shared/Full), ni un dueño único del escaneo/anclaje; el snap vive en cada panel/volumen y el escaneo en el manager.
4. **Mezcla de apps y chrome**: `SystemBars`, `SpatialPads`, `SensorLab`, `OrchestratorHub`, `DebugLabel` conviven como si fueran apps.
5. **Tipos híbridos**: `SpatialWebPanel3D` es Window (correcto) pero `SpatialQuickLook` decide entre panel/volumen según archivo (correcto si se explicita); `McpSpatialAppsRegistry` mezcla tarjetas 2D y 3D.
6. **Nomenclatura**: “panel”, “volume”, “window”, “orb”, “carousel”, “space” se usan sin regla; conviene un enum y nombres consistentes en código y UI.

---

## 3. Arquitectura objetivo (simple y alineada a visionOS)

```
SPACE (SpaceController)
├─ Modo: SHARED_SPACE (MR passthrough) | FULL_SPACE (inmersivo) | DEV_SPACE
├─ Servicios: room mesh / planes / semántica / anchors / snap / scan lifecycle
├─ Chrome de sistema:
│   ├─ VOLUME "Voz"   (ThinkingOrb + burbuja)
│   └─ VOLUME "Menú"  (lanzador + lista de ventanas/volúmenes abiertos)
└─ Contenido abierto (administrado por WindowManager dentro del Space)
    ├─ WINDOWS  (SpatialWindow3D: panel 2D interactivo)
    │   ├─ Ajustes · Ayuda · Notas · Web/PDF · Preview 2D · Voz/Transcripción
    │   ├─ Diagnóstico · Agentes · Sensores · Código (según modo)
    │   └─ Generative UI container=window/web
    └─ VOLUMES  (SpatialVolumeRoot: contenedor 3D acotado)
        ├─ Artículos (carrusel) · Ideas (grafo) · Mapa 3D · Modelo 3D
        ├─ Generative UI container=volume · Gemelo de sala
        └─ Bandejas (si se conserva)
```

### 3.1 Reglas por tipo

| | **Window** | **Volume** | **Space** |
|---|---|---|---|
| Qué es | Superficie 2D con controles | Objeto 3D acotado | Entorno que contiene todo |
| Tamaño | ~0.4–1.4 m de ancho, angular 30–45°, 16:10 | Caja acotada 0.25–0.9 m (tabletop) | Sin límite (habitación / mundo) |
| Posición | 1.25 m frente al usuario o anclada a pared/mesa | A la mesa, al aire o anclado a superficie | Origen del usuario + mundo real |
| Rotación | Yaw hacia el usuario; sin cabeceo/roll libre | 6DoF (rotar/escalar con dos manos) | No rota; recentrar sí |
| Interacción | Pointer (señalar→pinchar), botones, scroll, resize | Pinch/grab/palm, dos manos escala/rotación, órbitas | Cambiar Shared/Full, escanear, anclar, recentrar |
| Persistencia | Layout + superficie/anchor | Layout + superficie/anchor | Anclas, malla/planos, layout de sesión |
| Ejemplos | Ajustes, Web/PDF, Notas, Preview | Orbe, Menú, Artículos, Ideas, Mapa, Modelo | Habitación real, escaneo, anclas |

### 3.2 Entrada (Shared Space por defecto)
1. Solo se ve el **Volume “Voz”** (orbe) y el **Volume “Menú”** (un dock/lanzador 3D discreto, no una barra 2D).
2. Apuntar + pinchar en el Menú lo expande (o gira sus categorías): Productividad · IA espacial · Sistema · Avanzado.
3. Elegir una app:
   - Si es Window → se abre una `SpatialWindow3D` a 1.25 m en el arco y se agrega a la lista del Menú.
   - Si es Volume → aparece un `SpatialVolumeRoot` en mesa/aire y se agrega a la lista.
4. El Menú permite enfocar/minimizar/cerrar lo abierto, cambiar layout (arco/cuadrícula), “Mostrar escritorio” (vuelve a orbe+menú) y cambiar a **Full Space** o lanzar **Escaneo**.
5. La IA/voz puede abrir apps y operar el escritorio, pero siempre con preview/undo.

### 3.3 Space (escaneo y pegado)
- `SpaceController` (nuevo) envuelve lo que hoy está en `SpatialEnvironment` + `PicoSpatialMeshManager` + partes de `Workspace`:
  - `mode`: `SHARED_SPACE` / `FULL_SPACE` (equivale al toggle passthrough actual, pero explícito y con UI propia).
  - `scan_state`: `idle → scanning → frozen`, cobertura, LOD, presupuesto 2 ms, y UI de escaneo como **Window “Escaneo”** (progreso, cobertura, botón Congelar/Re-escanear) + overlay 3D efímero.
  - `surface_registry`: superficies semánticas (pared/mesa/piso/techo) y anchors; **único dueño** del snap y la persistencia (`spatial_anchors.json`).
  - `semantic_scene`: objetos reales consultables (voz/IA).
- **Anclar** (desde el Menú o automático al soltar cerca de una superficie): la Window/Volume pasa de flotante a “anclada al Space” (pared/mesa), deja de seguir la mirada y queda persistida.

---

## 4. Cambios concretos por archivo (para que el modelo sea real en código)

| Archivo | Cambio |
|---|---|
| `scripts/workspace/app_registry.gd` (nuevo) | Catálogo de apps con `kind: WINDOW | VOLUME`, categoría, factory, placement, singleton, `dev_only` |
| `scripts/ui/spatial_window_3d.gd` (nuevo/rename) | Base Window extraída de `spatial_panel_3d.gd`; chrome común |
| `scripts/ui/spatial_volume_root.gd` (nuevo) | Base Volume común con barra/orbe/claim/reglas (hoy duplicado en 5 scripts) |
| `scripts/workspace/space_controller.gd` (nuevo) | Fachada de Space: modo Shared/Full, scan lifecycle, superficies, anchors, snap, persistencia |
| `scripts/workspace/launcher_volume.gd` (nuevo) | Menú Volume 3D + lista de ventanas/volúmenes abiertos + acciones de escritorio |
| `scripts/workspace/thinking_orb.gd` | Queda como Volume “Voz” con burbuja efímera; quitar dependencias de panel/notas |
| `scripts/workspace/workspace.gd` | Deja de crear/ocultar 9 nodos fijos; pasa a abrir apps vía `AppRegistry` y `WindowManager`; recibe layout/anchors desde `SpaceController` |
| `scripts/ui/system_bars.gd` + nodos `SystemBars` | Retirar del arranque; reemplazado por `LauncherVolume` (dejar como legacy/advanced) |
| `scenes/main.tscn` | Solo `XRManager`, `XROrigin3D`, `XRCamera3D`, controladores, `SpaceController`/`SpatialEnvironment`, `Workspace`; sin paneles fijos ni sensores/carrusel/grafo/pads visibles |
| `scripts/ui/spatial_panel_3d.gd` / `spatial_web_panel_3d.gd` | Heredan de `SpatialWindow3D`; conservan snap pero lo delegan a `SpaceController` |
| `scripts/ui/spatial_volume_3d.gd`, `spatial_map_diorama.gd`, `document_carousel_3d.gd`, `idea_graph_3d.gd`, `thinking_orb.gd` | Heredan/componen `SpatialVolumeRoot`; foco en 6DoF, no en chrome de panel |
| `scripts/xr/spatial_environment.gd` / `pico_spatial_mesh_manager.gd` | Se mantienen como backend; `SpaceController` los orquesta |
| `scripts/ui/spatial_ui_parser.gd` | Mantiene `window | volume | web`; `ornament` pasa a ser propiedad de Window/Volume |
| `scripts/workspace/spatial_object_controller.gd` / `spatial_scene_registry.gd` | Vocabulario de tipos (`window`/`volume`/`space`) y comandos de escritorio (“abrí”, “cerrá”, “mostrá escritorio”, “escaneá”) |

---

## 5. Qué se oculta / mueve a “Avanzado”

- **No visibles al inicio:** `CodeStudioPanel`, `WebPreviewPanel`, `TranscriptPanel`, `SpatialLabPanel`, `OrchestratorHubPanel`, `SensorLabPanel3D`, `DocumentCarousel3D`, `IdeaGraph3D`, `SpatialPads3D`, `SystemBars`, `DebugLabel`, tour demo.
- **Se abren desde el Menú:** Notas, Archivos/Preview, Web/PDF, Ajustes, Ayuda, Artículos (Volume), Mapa 3D (Volume), Voz/Transcripción, Generar UI.
- **Avanzado / desarrollador:** Sensores, Agentes/MCP, Diagnóstico, Código, Grafo de ideas, Bandejas, Demo tour, `DebugLabel`, panel de escaneo técnico.

---

## 6. Fases actualizadas

| Fase | Qué incluye | Criterio |
|---|---|---|
| **0. Base** | commit+tag verde, rama `deprecated/webxr`, READMEs nuevos, `ARCHITECTURE.md` | `git status` limpio; build sin Node |
| **1. Taxonomía y escritorio** | `AppRegistry` (Window/Volume), `DesktopShell`, `LauncherVolume` (Menú como Volume), orbe único visible + Menú; `main.tscn` limpio; apps se abren desde el Menú | Al entrar solo orbe + menú; abrir/cerrar/enfocar Window y Volume; “Mostrar escritorio” |
| **2. Window/Volume bases** | `SpatialWindow3D` (de `SpatialPanel3D`) y `SpatialVolumeRoot` (de `SpatialVolume3D` + orb/carousel/graph/diorama); migrar herencias y eliminar duplicados | Archivos núcleo sin lógica duplicada de grab/close; ambos tipos comparten contrato |
| **3. Space real** | `SpaceController` (Shared/Full, scan states, superficies, anchors, snap único, persistencia); Window “Escaneo” y anclaje desde Menú | Escanear, congelar, anclar Window/Volume a pared/mesa, cambiar Shared/Full y volver |
| **4. Limpieza y confianza** | Partir monolitos (`workspace`, `xr_manager`, `settings`), sacar dev a `scripts/dev/`, tests unitarios, checklist visor, IA/sidecar on-demand | Archivos <1.200 líneas; tests por módulo; APK validada en PICO |

---

## 7. Resumen

La idea de **Windows / Volumes / Spaces** no solo encaja: ordena casi todo lo que ya existe. El proyecto ya tiene piezas de los tres tipos, pero hoy están **sin etiqueta común** y **todas visibles a la vez**. Formalizar el tipo (`Window` = panel 2D, `Volume` = objeto 3D acotado, `Space` = entorno + escaneo + anclas), hacer del **orbe y el menú dos Volumes de sistema**, y convertir el escaneo/anclaje en un **SpaceController** único convierte la app en un escritorio espacial comprensible sin tirar nada de lo construido.

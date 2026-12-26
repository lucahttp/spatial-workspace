# PICO Spatial Mesh + Mixed Reality Sample aplicados a Spatial Workspace

> **Fecha:** 2026-12-21
> **Alcance:** investigar las guías oficiales de PICO y cruzarlas con el código real de este repo para el hilo [3D/XR Codebase and Design Research](t3-thread://v2/693400de-e053-41f7-bc07-d62f58223d67/a8d4c6c6-2827-46b3-a3d4-dbaa0b7f3b76).
>
> **Fuentes PICO:**
> - [Unity OpenXR — Spatial Mesh](https://developer.picoxr.com/document/unity-openxr/spatial-mesh/)
> - [Unreal — Spatial Mesh](https://developer.picoxr.com/document/unreal/spatial-mesh/)
> - [Unity — Mixed reality sample](https://developer.picoxr.com/document/unity/mixed-reality-sample/)
>
> **Método:** las 3 páginas son Next.js y `webfetch` solo devolvió el shell de navegación; se extrajo el payload RSC embebido en el HTML (9.585 / 14.792 / 13.605 caracteres de artículo). Se usó el MCP `codebase-memory` (proyecto `C-Users-lucas-spatial-workspace`: 8.493 nodos, 22.167 aristas, rama `feat/pico-sensor-lab-3d-bench`, indexado `2026-12-21T23:51:16Z`) con `search_code`, `search_graph`, `trace_path`, `get_file_outline`, `get_code_snippet` y `get_architecture`, más lectura directa de `.gd`/`.cpp`/config. Se usó el MCP `context` (`godot@latest`) para contrastar las APIs Godot de plane tracking, anchors, spatial entities y passthrough.

---

## 1. Resumen ejecutivo

**El repo ya implementa la mayor parte de lo que describen las dos guías de Spatial Mesh** (vía GDExtension propia `pico_openxr_spatial` + `PicoSpatialMeshManager`): escaneo en vivo con LOD, semántica, eventos Added/Updated/Removed, freeze con desconexión del provider, colisiones diferidas, oclusión y modos visuales, además de Room Capture (`XR_BD_spatial_scene`). En varios puntos el diseño actual va **más allá** que las guías (presupuesto de 2 ms/frame, proxy de colisión durante scan, colisión cóncava diferida, exclusión de bloques `human`, modo demo offline).

Lo que **sí aportan** los documentos y todavía no está cerrado en el proyecto:

1. **Ciclo de vida del provider y feedback de Room Capture**: el GDExtension emite `provider_state_changed` y `scene_capture_completed`, pero `PicoSpatialMeshManager` no los escucha. Un stop/error iniciado por el runtime deja el estado interno (`_mesh_active`, `_scan_state`) y la UI desactualizados.
2. **Anclas persistentes / relocalizables**: el sample guarda anclas y las recupera al reabrir la app y al mirar alrededor. Las anclas locales siguen en JSON (`user://spatial_anchors.json`) y en `project.godot` quedaron activados `spatial_entity/enabled` + `enable_spatial_anchors` + `enable_persistent_anchors` + `enable_builtin_anchor_detection` (ver nota de compatibilidad PICO OS 5.15.7 al final). Los docs de `godot@latest` en `context` dan la ruta exacta (`OpenXRAnchorTracker.uuid`, `OpenXRSpatialAnchorCapability.persist_anchor/unpersist_anchor`, settings `enable_spatial_anchors`, `enable_persistent_anchors`, `enable_builtin_anchor_detection`).
3. **Persistencia automática del mesh/room scan**: el sample guarda datos de decoración + anclas y los recupera al reiniciar. El repo autoguarda el layout semántico (`user://refined_room_layout.json`) y permite exportar PLY manual, pero **no autoguarda/recarga los bloques del mesh** al congelar/reabrir. Las guías recomiendan justamente guardar el mesh, apagar el provider y bajar LOD (radio en vivo ~5 m).
4. **Modo “solo colisionadores”**: nota de Unreal: tras escanear, si solo se necesitan colisiones se pueden ocultar todas las mallas y ahorrar GPU. El repo tiene `OCCLUSION` (dibuja oclusores negros con `depth_draw_always`), `SEMANTIC_DEBUG` y `RESKIN`, pero no un modo que oculte todo manteniendo colliders.
5. **Shared Spatial Anchors**: el sample documenta el flujo completo (PICO Platform → Matchmaking pool → access token → app ID → `PXR_SharedAnchorManager.poolKeyName/maxUsers` → login PICO). Es **PXR SDK (Unity), no OpenXR**; el propio `PICO-NATIVE-GUIDE.md` advierte que no está disponible en modo OpenXR. Deferir/Fase 2; si se hace, el token no debe viajar embebido en la app.
6. **Detalles de borde**: alineación semántica vértice/triángulo (Unreal expone ambas; el GDExtension solo setea el flag de vértice y detecta por conteos), LOD forzado a COARSE en `start_quick_scan()`, cobertura de dispositivos/OS (PICO 4 Ultra + OS 5.11/5.12; PICO 4 serie solo con SDK ≤ 3.1.0), y verificación del shader oclusor sobre passthrough (`ALPHA = 0.0` vs `ALBEDO` negro).

---

## 2. Qué dicen los tres documentos (síntesis operativa)

### 2.1 Unity OpenXR — Spatial Mesh

- **Qué es:** escaneo en tiempo real del entorno → mallas triangulares con **bounding box** y **clasificación semántica**; permite colisión/interacción virtual-real y oclusión junto con depth sensing. El provider integra información delante del FOV del usuario; se actualiza al cambiar la zona escaneada.
- **Límites:** en lectura en vivo solo se cargan mallas en un **radio ~5 m alrededor del HMD**. Si la app necesita más área, debe **guardar los datos**.
- **Entorno:** PICO 4 Ultra series, PICO OS **5.11.0+**.
- **Habilitación en Unity:** `Edit > Project Settings > XR Plug-in Management > OpenXR > All Features > PICO Spatial Mesh` + LOD en el ícono de settings.
- **LOD:** High = **250 tri/m²**, Medium = **125 tri/m²**, Low = **80 tri/m²**.
- **Ciclo de vida:** `XRMeshSubsystem.Start()/Stop()` o componente `PXR_Spatial Mesh Manager`; eventos `MeshAdded/MeshUpdated/MeshRemoved` y evento `SpatialMeshDataUpdated(List<PxrSpatialMeshInfo>)`.
- **Datos por bloque (`PxrSpatialMeshInfo`):** `uuid`, `state` (`Added/Updated/Removed/Unchanged`), `position`, `rotation`, `indices`, `vertices`, `labels` (`PxrSemanticLabel[]`).
- **Recomendaciones:** guiar al usuario a mirar alrededor para completar el cuarto antes de seguir; si no se necesita actualización en vivo, guardar el mesh y **apagar el provider**; usar LOD bajo. El código de ejemplo además muestra **object pooling** (`meshObjectsPool`) para `Removed`.

### 2.2 Unreal — Spatial Mesh

- **Entorno:** PICO 4 Ultra series, PICO OS **5.12.0+** (en PICO 4 serie solo con SDK **3.1.0 o anterior**).
- **Settings:** `Project Settings > Plugins > PICOXR Settings > Mixed Reality`: `Enable Spatial Mesh`; `Enable Semantics Align With Triangle` y `Enable Semantics Align With Vertex` (si no se marca ninguna, **no hay semántica**); `Spatial Mesh Lod` (default **Low**).
- **Escaneo:** `PXR_LaunchSpatialMeshScanningAsync` (async, `OnSuccess/OnFailure`), `PXR_CloseSpatialMeshScanning`, `PXR_GetSpatialMeshScanningState` (`Initialized/Running/Stopped`), `MeshScanningStateUpdatedDelegate`.
- **LOD en runtime:** `PXR_GetSpatialMeshLodSetting`, `PXR_ChangeSpatialMeshLodSetting` (**cierra el scan actual**; hay que relanzarlo).
- **Obtención de datos:** `PXR_RequestSpatialMeshInfosAsync` + `MeshDataUpdatedDelegate`. Cada request devuelve el **snapshot completo más reciente** con estados secuenciales respecto al request anterior (`Added`, `Stable`, `Updated`, `Removed`); `PXR_ResetSpatialMeshInfosState` resetea esa secuencia. **No** hay que consultar por frame: esperar el callback de actualización.
- **Actor integrado `PICO XR Spatial Mesh Actor`:** `DrawOnBeginPlay`, `SpatialMeshMaterial` (incluye `Mat_WireframeMaterial`), `Collision Type`, `Spatial Mesh Visible`, `Semantic to Colors`; APIs `StartDraw/PauseDraw/SetMeshVisibility/ClearMesh/SetSemanticToColors`; line trace para leer semántica. **No combinar** con el flujo manual de datos porque el Actor consume el mesh en cada update.
- **Notas de rendimiento/uso:**
  - En espacios cerrados: escanear completo y luego cerrar el scan para ahorrar recursos.
  - Si solo se necesitan los cuerpos de colisión: **ocultar todas las mallas** (`SetMeshVisibility`) tras confirmar el scan → ahorro significativo de GPU.
  - OpenGLES no soporta modo wireframe.
  - Al cambiar LOD, si el Actor está activo: `ClearMesh` antes, y relanzar scanning después.

### 2.3 Unity — Mixed Reality Sample

- **Qué es:** proyecto de ejemplo `MRSample-Unity` (PICO Unity Integration SDK **3.0.0+**, PICO 4/4 Ultra, OS 5.11+). Cubre **video passthrough, scene calibration (Room Capture), spatial mesh, spatial anchors, shared spatial anchors**.
- **Escenas demo:** `Ball Drop`, `Video Seethrough`, `Spatial Anchor`, `Scene Capture`, `Spatial Mesh` (solo PICO 4 Ultra), `Shared Spatial Anchor` (solo PICO 4 Ultra). Escenas de juego/uso: Decorate Room, Doodle Wall, Virtual World, Shoot Balloons, Ball Drop, Paintball, Virtual Pet.
- **Room Capture / calibración:** la primera vez pide calibrar piso, paredes y muebles; en entradas posteriores intenta recuperar el espacio previo mirando alrededor; si no está disponible, hay que recalibrar. `Spatial Mesh` tiene un switch **Use Mesh Scanning**: al terminar se apaga y se sigue usando el resto de la app (coincide con la recomendación de guardar/apagar provider).
- **Persistencia de datos:** `Save Data` guarda decoración y anclas y se **recupera automáticamente la próxima vez**; `Clear Data` borra todo.
- **Render config del sample:** Stereo Rendering **Multiview**, URP Render Scale **1x**, **MSAA 4x**, **un Directional Light con sombra + un SpotLight sin sombra**, **HDR Off**, **Vulkan**.
- **Interacción:** Grip = agarrar/soltar, Trigger = click/disparar/activar, X/A = panel de operación, Y/B = acciones de objeto (doodle). Log panel en la esquina superior derecha.
- **Shared Spatial Anchors (requiere red):** crear app en PICO Developer Platform → `Platform Service > Matchmaking` → habilitar y crear pool → `Platform Service > API Test` → `Authorization management` → **Get Access Token** → en Unity `PXR_SDK > PC Debug Settings`: región + access token; `PXR_SDK > Platform Settings`: app ID; en `PXR_SharedAnchorManager.cs` (script del sample) completar `poolKeyName` y `maxUsers`; build/instalar; login con cuenta PICO; `Connect To Other Player`. Anchor local: `SaveToLocal` / `Load Local Anchors`; nube: `Save&ShareToCloud`, `AlignForCloud` para mejorar precisión.

---

## 3. Mapa documento → código actual

| Documento / concepto | Estado en el repo | Evidencia | Acción sugerida |
|---|---|---|---|
| Unity: habilitar capacidad + LOD | **Cubierto**: el GDExtension pide `XR_EXT_future`, `XR_BD_spatial_sensing`, `XR_BD_spatial_mesh`, `XR_BD_spatial_scene`, `XR_BD_spatial_plane`, `XR_BD_future_progress`; manifest con `SPATIAL_DATA` | `addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.cpp:25-36`; `godot-spatial-workspace/android/build/src/main/AndroidManifest.xml:19`; `export_presets.cfg:30-33` | Documentar en la guía de paridad que el checkbox de Unity equivale a `request_extensions` + permiso (no hay flag en `export_presets.cfg`) |
| Unity: LOD 250/125/80 tri/m² | **Cubierto**: `LOD_COARSE/MEDIUM/FINE`, default `mesh_lod=0`, quick scan fuerza `SCAN_QUICK_LOD=0` (80 tri/m²) | `pico_spatial_mesh_manager.gd:56-57,68`; C++ `start_spatial_mesh:412-469` | OK; decidir si `start_quick_scan` debe pisar el LOD elegido por el usuario (`:278`) |
| Unity: eventos Added/Updated/Removed + `PxrSpatialMeshInfo` | **Cubierto**: `mesh_block_updated/removed/snapshot_completed`; `block_data` incluye uuid, transform, mesh, collision_faces, vertex/triangle_count, labels, semantic name, bbox, last_update_time; dedupe por `lastUpdateTime` | C++ `_process_mesh_snapshot:839-1008`; manager `:436-481,580-648`; contrato en `docs/XR-FUNCTION-PARALLELISM-MAP.md:60-74` | OK |
| Unity: object pooling en Removed | **Parcial**: `root_node.queue_free()` al remover | `pico_spatial_mesh_manager.gd:634-644` | P2: pool opcional si el churn de bloques genera spikes |
| Unity/Unreal: radio ~5 m y guardar para áreas mayores | **Parcial**: `keep_out_of_range_blocks` + cache en extensión; `get_mesh_blocks_snapshot()` y `export_local_room_ply()` manual; `MAX_COLLISION_DIST_M=1.5` solo para colliders cóncavos cercanos | manager `:46-48,336-348,390-406`; `spatial_environment.gd:895-932`; C++ `:982-1004` | P1: autosnapshot del mesh al congelar + recarga (ver §4.3) |
| Unity: guiar a mirar alrededor, congelar y apagar provider | **Cubierto**: `start_quick_scan(10 s)` → scan, auto-freeze a cobertura ≥ 0.70 o timer; `freeze_scanning()` apaga provider y mantiene bloques; UI Pausar/Reanudar/Limpiar | manager `:240-285,336-362`; `sensor_lab_panel_3d.gd:1987-2044,2155-2180`; `spatial_lab_panel.gd:279-337` | P2: copy explícito “Malla lista / podés dejar de mirar alrededor” y estado de cobertura más visible |
| Unreal: estados Initialized/Running/Stopped + `MeshScanningStateUpdatedDelegate` | **Parcial**: la extensión los emite (`provider_state_changed`) y `get_mesh_provider_state()`, pero el manager **no conecta** `provider_state_changed`; solo usa `provider_started` y su propio `_scan_state` | C++ `_bind_methods:133-143`, `_on_event_polled:242-255`; manager `_connect_extension_signals:436-446` | **P1**: conectar `provider_state_changed` y reflejar stops/errores del runtime en `_mesh_active`/`_scan_state`/UI |
| Unreal: consultar solo tras callback de update + snapshot secuencial | **Cubierto**: evento `SENSE_DATA_UPDATED` marca `mesh_dirty`; query throttled (`min_query_interval_ms` 300 ms scan / 500 ms idle); estados por `lastUpdateTime` + seen UUIDs; `clear_mesh_cache` resetea | C++ `_on_event_polled:258-268`, `_on_process:328-360`; manager `:290-293,365-377` | OK; documentar equivalencia con `PXR_ResetSpatialMeshInfosState` |
| Unreal: no mezclar Actor integrado con consulta manual | **Cubierto**: único consumidor (`PicoSpatialMeshManager`) | manager `:436-481` | OK |
| Unreal: `Semantics Align With Triangle` / `Vertex` | **Parcial**: `start_spatial_mesh(..., align_semantic_with_vertex)` solo setea `ALIGN_SEMANTIC_WITH_VERTEX_BIT_BD`; el mapeo real se infiere por `labelCountOutput` vs vértices/triángulos/entidades | C++ `:412-469`; `docs/PICO-OPENXR-UNITY-GODOT-PARITY.md:43` | P2: test en visor con `align_semantic_with_vertex` true/false y documentar; evaluar flag triangle si el header lo expone |
| Unreal: `SetMeshVisibility` / ocultar todo si solo hay colliders | **No cubierto**: 3 modos visuales, todos renderizan (`OCCLUSION`, `SEMANTIC_DEBUG`, `RESKIN`) | manager `:22-26,322-330,880-960` | P1/P2: agregar modo “solo colisión” que oculte `MeshInstance3D` y mantenga colliders |
| Unreal: cambiar LOD cierra scan y hay que relanzar | **Cubierto**: `set_lod()` hace `stop_spatial_mesh()` + `_try_start_spatial_mesh()` si está activo; `start_spatial_mesh` recrea provider | manager `:296-308`; C++ `:434-440` | OK |
| Unreal: wireframe no en OpenGLES; Vulkan/HDR off/luces | **Parcial**: mobile renderer + `foveation_level=2` + `msaa_3d.mobile=0`; sample Unity usa Vulkan, HDR off, MSAA 4x, 2 luces | `project.godot:29-52`; sample §2.3 | P2: usar como baseline de perf a medir en visor (no copiar MSAA a ciegas) |
| Sample: Video Seethrough | **Cubierto**: `ALPHA_BLEND` + `transparent_bg=true` + `Environment` fondo `Color(0,0,0,0)` + `AMBIENT_SOURCE_COLOR`; coincide con doc `godot@latest` | `xr_session_controller.gd:89-130,205-218`; `context` `godot@latest` tutorial AR/Passthrough | OK |
| Sample: Scene Capture / Room Capture | **Cubierto en API**: `trigger_room_capture()` + `XR_BD_spatial_scene`; auto-start del scene provider en sesión; entidades semánticas → `SpatialEnvironment` | manager `:380-387`; `spatial_environment.gd:139-205`; C++ `:524-589` | P1: conectar `scene_capture_completed` para éxito/error y feedback en UI |
| Sample: Spatial Anchors persistentes + Save/Load al reiniciar | **Parcial / local**: anclas = records de pose/offset en `user://spatial_anchors.json` (panel) y poses de nota; `project.godot` tiene **todo `spatial_entity/*` en false**; no hay `OpenXRAnchorTracker` | `spatial_environment.gd:24-25,692-761`; `workspace_layout.gd:157-247`; `spatial_panel_3d.gd:1094-1143`; `spatial_notes.gd:649-657`; `project.godot:47-52` | **P1**: activar flags EXT + migrar/hibridar con `OpenXRAnchorTracker` persistente (ver §4.2) |
| Sample: auto-recuperar datos de sala al reabrir | **Parcial**: `RoomLayoutBuilder` autoguarda/recarga layout `user://refined_room_layout.json`; mesh solo PLY manual | `room_layout_builder.gd:13-81`; `spatial_environment.gd:895-932` | P1: snapshot automático del mesh + restauración o re-scan guiado |
| Sample: Shared Spatial Anchors (Matchmaking + token + app ID + login) | **No cubierto**: sharing BD es Fase 2; guía nativa dice que no está en modo OpenXR | `docs/PICO-OPENXR-UNITY-GODOT-PARITY.md:29`; `docs/PICO-NATIVE-GUIDE.md:147,158` | P3 / Fase 2: diseñar aparte; nunca embeber access token en el cliente |
| Sample: interacción Grip/Trigger/X/A/Y/B + Log panel | **Cubierto** (contrato de input ya alineado en el workspace) | `docs/ASSESSMENT-PROYECTO-2026-12.md:80-83`; `docs/XR-FUNCTION-PARALLELISM-MAP.md:116` | OK |
| Sample: Save Data / Clear Data | **Parcial**: JSON de anclas + `refined_room_layout.json` + proyecto `workspace.spatial.json`; falta “Limpiar datos de sala” unificado | `workspace_layout.gd`, `room_layout_builder.gd`, `spatial_environment.gd` | P2: acción única de borrado (anclas + layout + snapshot) con confirmación |

---

## 4. Gaps priorizados y cómo cerrarlos

### 4.1 P1 — Ciclo de vida del provider y feedback de Room Capture

Las guías de Unity/Unreal hacen del estado del provider y del resultado de captura parte del contrato observable. La extensión ya emite:

- `provider_state_changed(provider_kind, new_state)` (`openxr_bd_spatial_sensing_extension.cpp:255`)
- `scene_capture_completed(success, xr_result)` (`:803`)
- `provider_started(...)` (ya conectado por el manager)

Pero `PicoSpatialMeshManager._connect_extension_signals()` (`pico_spatial_mesh_manager.gd:436-446`) solo conecta `session_ready`, `provider_started`, `mesh_block_updated`, `mesh_block_removed`, `mesh_snapshot_completed`; y `SpatialEnvironment._connect_sensing_signals()` (`spatial_environment.gd:150-162`) no conecta `scene_capture_completed`.

**Cambio concreto sugerido:**
- En el manager: conectar `provider_state_changed`; si `provider_kind == "mesh"` y `new_state == STATE_STOPPED` (o distinto de RUNNING) actualizar `_mesh_active=false` (sin pisar `FROZEN/PARTIAL` si el stop fue intencional), emitir señal de estado y loguear error si corresponde. Exponer `mesh_provider_state` en `get_stats()` (hoy está dentro de `extension`).
- En manager/entorno: conectar `scene_capture_completed` y emitir `room_capture_finished(success, xr_result)` para que `sensor_lab_panel_3d.gd:2170-2178` / `spatial_lab_panel.gd:322-336` muestren éxito/fallo real en vez de asumir éxito al aceptar el request.

### 4.2 P1 — Anclas persistentes/relocalizables (el hueco funcional más grande frente al sample)

El sample demuestra que las anclas deben sobrevivir reinicios y recolocarse al reconocer el espacio. Hoy:

- Las anclas de paneles son `panel_position`, `surface_position/normal`, etc. en `user://spatial_anchors.json` (`spatial_panel_3d.gd:1094-1143`, `spatial_environment.gd:718-761`).
- Las notas guardan pose y texto (`spatial_notes.gd:649-657`).
- `project.godot:47-52` tiene `spatial_entity/enabled=false` y todos los sub-flags en `false`; por lo tanto los trackers `OpenXRPlaneTracker`/`OpenXRAnchorTracker` no se activan (la ruta de planos actual usada es `XR_BD_spatial_plane` dentro del GDExtension, que sí funciona, pero no da persistencia real).
- La línea 29 de `docs/PICO-OPENXR-UNITY-GODOT-PARITY.md` (“Core Khronos ya activo en project.godot”) está desactualizada; `docs/XR-FUNCTION-PARALLELISM-MAP.md:29,167` ya señala los flags en `false`.

**Evidencia del MCP `context` (`godot@latest`):**
- `OpenXRSpatialAnchorCapability`: `create_new_anchor`, `persist_anchor`, `unpersist_anchor`, `remove_anchor`, `is_spatial_anchor_supported`, `is_spatial_persistence_supported`; `PersistenceScope` incluye `PERSISTENCE_SCOPE_SYSTEM_MANAGED` y `PERSISTENCE_SCOPE_LOCAL_ANCHORS`.
- `OpenXRAnchorTracker` (experimental): propiedad `uuid: String`, señal `uuid_changed`; `OpenXRSpatialEntityExtension.COMPONENT_TYPE_ANCHOR` y `COMPONENT_TYPE_PERSISTENCE` (UUID persistido).
- ProjectSettings: `xr/openxr/extensions/spatial_entity/enabled`, `enable_plane_tracking`, `enable_spatial_anchors`, `enable_persistent_anchors`, `enable_builtin_anchor_detection`, `enable_builtin_plane_detection`; con built-in detection activo Godot gestiona `OpenXRAnchorTracker`/`OpenXRPlaneTracker` automáticamente.
- `OpenXRPlaneTracker`: `mesh_changed`, `plane_label`, `get_mesh()/get_shape()/get_mesh_offset()` (esto valida el patrón que ya usa `spatial_environment.gd:_add_plane:1003-1064`).

**Cambio concreto sugerido:**
1. Activar `spatial_entity/enabled` + anclas/persistencia EXT y **mantener `enable_plane_tracking`/`enable_builtin_plane_detection` en `false` en PICO OS 5.15.7** (el runtime rechaza la instancia OpenXR con `enabledExtensionNames[4] conflict`; los planos usan el provider `XR_BD_spatial_plane`).
2. Persistir en el JSON de anclas el **UUID de persistencia** (`OpenXRAnchorTracker.uuid`) + transform relativo al ancla, en vez de solo pose mundo. Al iniciar sesión, recrear/cargar anclas persistentes y aplicar el offset local del panel/nota; si el espacio no se reconoce, degradar a pose guardada / pedir recalibración (flujo del sample: mirar alrededor → recuperar o recalibrar).
3. Respetar límites PICO ya documentados en `docs/PICO-NATIVE-GUIDE.md:156-158`: crear anclas a ≤ 3 m, recuperación ≤ 5 m, solo anclas propias, `UnPersistSpatialAnchorAsync`/`unpersist_anchor` antes de destruir. (Verificar disponibilidad de estas clases en la versión Godot fijada, 4.7.2/4.8; `context` está generado desde 4.8 y las marca experimentales.)

### 4.3 P1 — Persistencia automática del mesh/room scan

- El sample guarda datos y los recupera al abrir; las guías de Spatial Mesh recomiendan guardar el mesh si no se necesita actualización en vivo y apagar el provider.
- El repo ya tiene `RoomMeshExporter.export_blocks_to_ply()` y `export_local_room_ply()` (`spatial_environment.gd:895-932`), y `keep_out_of_range_blocks` para no borrar bloques fuera de rango (`pico_spatial_mesh_manager.gd:336-348`; C++ `_process_mesh_snapshot:982-1004`), pero el guardado es manual (botón `PLY` en `SpatialLabPanel`) y no se recarga al inicio.
- **Sugerencia:** en `freeze_scanning()` (o al alcanzar `FROZEN`), ofrecer/autoguardar un snapshot compacto del mesh + layout en los datos del proyecto (similar a `gallery_tabs.data` / `workspace.spatial.json` o `user://room_scan/`), con versión y timestamp; al iniciar, cargar el snapshot como geometría estática/colisión (sin provider activo) y permitir “Volver a escanear” si el cuarto cambió. Mostrar en UI “Malla guardada · fecha”.
- Añadir una acción “Limpiar datos de sala” que borre snapshot + `refined_room_layout.json` + anclas (equivalente a `Clear Data` del sample), con confirmación.

### 4.4 P1/P2 — Modo “solo colisionadores” y validación del oclusor

- **Solo colisión:** añadir `VisualMode.COLLISION_ONLY` (o un bool) que ponga `mesh_instance.visible = false` en todos los bloques (incluidos los no-humanos) manteniendo colliders; útil tras `FROZEN` cuando solo interesa física/raycast, tal como sugiere la nota de Unreal (`SetMeshVisibility`).
- **Oclusor sobre passthrough:** el tutorial de `godot@latest` para “hole punch” usa `shader_type spatial; render_mode unshaded, shadow_to_opacity; void fragment(){ ALBEDO = vec3(0.0); }`; `PICO-NATIVE-GUIDE.md:213-220` advierte que en `ALPHA_BLEND` hay que escribir depth manteniendo `ALPHA = 0.0` (o `color_mask` nulo en prepass) para no tapar el passthrough con negro. Los shaders actuales (`pico_spatial_mesh_manager.gd:892-900` y `spatial_environment.gd:1023-1027`) usan `ALBEDO = vec3(0.0)` + `depth_draw_always` + `shadow_to_opacity`, sin `ALPHA = 0.0`. **Verificar en visor**; si los oclusores se ven negros, aplicar la receta de `PICO-NATIVE-GUIDE` (`ALPHA = 0.0;`) y ajustar `render_priority`.

### 4.5 P2 — Robustez y UX restantes

- **Device/OS gating:** las guías exigen PICO 4 Ultra + OS 5.11/5.12; PICO 4 serie solo con SDK ≤ 3.1.0. El manifest declara `pico_4_ultra|pico_4|pico_neo3|pico_g3` (`android/build/src/main/AndroidManifest.xml:67`). El manager degrada bien (`is_supported()` → `degraded`), pero conviene mensaje claro en UI y/o gating de manifest para no prometer mesh en dispositivos no soportados.
- **LOD:** `start_quick_scan()` fuerza `mesh_lod = SCAN_QUICK_LOD` (`pico_spatial_mesh_manager.gd:278`) y pisa el LOD que el usuario eligió con `set_lod()` en `spatial_lab_panel.gd:288-298`. Decidir si el quick scan debe respetar el LOD elegido (o mostrar “LOD bajo automático para escaneo rápido”).
- **Semántica:** probar `enable_semantics` + `align_semantic_with_vertex` en true/false y los 3 modos de alineación que infiere `_build_godot_mesh_and_faces` (`semantic_alignment` en `block_data`); documentar en la guía de paridad que Unreal expone Triangle/Vertex y nuestra extensión solo pide el bit de vértice + fallback por conteos.
- **Pool de bloques:** opcional; si `mesh_block_removed/updated` es frecuente, reusar nodos en vez de `queue_free()` (patrón del ejemplo Unity `meshObjectsPool`).
- **QA/demo:** usar la lista de escenas del sample como matriz de aceptación en visor: (1) Video Seethrough, (2) Scene Capture/Room Capture, (3) Spatial Mesh con `Use Mesh Scanning` on→off, (4) colisiones/raycast sobre mesh (Ball Drop/Shoot), (5) anclas persistentes tras reiniciar y re-mirar el espacio, (6) reskin semántico (Decorate Room). Los tests actuales solo validan API/contrato y round-trip del JSON de anclas (`scenes/dev/demo_smoke_test.gd:1076-1104`), no comportamiento en visor.

---

## 5. Evidencia de los MCPs

### 5.1 `context` MCP

- Librería instalada útil: **`godot@latest`**. Consultas hechas: `OpenXR spatial entities`, `OpenXRAnchorTracker`, `OpenXRSpatialAnchorCapability`, `OpenXRPlaneTracker`, `OpenXRSpatialEntityExtension`, `AR / Passthrough`, `environment_blend_mode`, `spatial mesh` y settings de `ProjectSettings`.
- Hallazgos clave usados en este informe:
  - `OpenXRSpatialEntityExtension.ComponentType`: `MESH_3D=4`, `MESH_2D`, `POLYGON_2D`, `PLANE_SEMANTIC_LABEL`, `ANCHOR=1000762000`, `PERSISTENCE=1000763000`.
  - `OpenXRSpatialAnchorCapability` + `OpenXRAnchorTracker.uuid` + settings `spatial_entity/*` (ver §4.2).
  - `OpenXRPlaneTracker` (`plane_label`, `mesh_changed`, `get_mesh_offset/get_mesh/get_shape`) y tutorial de “hole punch” (ver §4.4).
  - Receta de passthrough Godot: `get_supported_environment_blend_modes()` → `environment_blend_mode = XR_ENV_BLEND_MODE_ALPHA_BLEND`, `viewport.transparent_bg = true`, `Environment.BG_COLOR` con alfa 0, `ambient_light_source = AMBIENT_SOURCE_COLOR`; coincide con `xr_session_controller.gd:89-130,205-218`.
- **Limitación:** `search_packages` no encontró paquete de documentación PICO en el registry (`pico`, `openxr` → 0 resultados). Si se quiere búsqueda offline de docs PICO con `context`, habría que agregarlas con `context add` (acción manual del usuario). Por eso se extrajo el contenido directamente del HTML de las 3 URLs.

### 5.2 `codebase-memory` MCP

- Proyecto: `C-Users-lucas-spatial-workspace` (`C:/Users/lucas/spatial-workspace`, rama `feat/pico-sensor-lab-3d-bench`).
- Estadísticas: **8.493 nodos / 22.167 aristas**; etiquetas principales Function 4.357, Variable 1.178, Section 1.165, Method 419, Field 359, File 289, Module 283, Class 151; `index_status` = `ready`, `watched=true` (strategy git, poll 5 s).
- Consultas que ubicaron el código de este informe:
  - `search_code("spatial[ _-]?mesh")`: 69 resultados / 192 matches, 36 en `godot-spatial-workspace/` (manager, `spatial_environment.gd`, C++ `openxr_bd_spatial_sensing_extension.*`, tests y docs).
  - `search_graph("spatial mesh scanning passthrough anchors")`: top symbols `start_scanning`, `resume_scanning`, `freeze_scanning`, `get_scan_state`, `_try_start_spatial_mesh`, `set_passthrough`, `save_surface_anchors`, `load_surface_anchors`, etc.
  - `get_file_outline` de `pico_spatial_mesh_manager.gd` (60 símbolos) y del `.cpp` (60 métodos), `get_code_snippet` de `start_spatial_mesh`, `stop_spatial_mesh`, `request_mesh_query`; `trace_path(start_scanning)` → `_try_start_spatial_mesh`, `start_demo_mesh`, `_request_spatial_data_permission`, etc.
  - `get_architecture`: paquetes `scripts` (3.881 nodos), `addons` (351), `spatial-mcp-bridge`, `spatial-ai-sidecar`, etc.; rutas HTTP del sidecar y entry points; notebooks de hotspots (`xr_manager.get_aim_origin`, etc.).
- **Cuidado:** la sección `languages` de `get_architecture` no lista GDScript entre los lenguajes (sí C/C++/Python/Kotlin/…); los símbolos GDScript se obtuvieron con `search_code`/`get_file_outline` y se verificaron leyendo los archivos directamente. Las llamadas por `call("...")` dinámico no generan aristas `CALLS` en el grafo (p. ej. `trace_path(start_scanning)` reportó 0 callers aunque la UI lo invoca vía `call`).

---

## 5.3 Implementación aplicada (2026-12-21)

- **`PicoSpatialMeshManager`**: nuevos modos `WIREFRAME` (shader `render_mode wireframe` cian) y `COLLISION_ONLY` (oculta todas las mallas y conserva colliders); shader de oclusión depth-only con `ALPHA = 0.0` + `depth_draw_always`; callbacks `provider_state_changed` y `scene_capture_completed` conectados con señales `mesh_provider_state_changed` / `room_capture_finished`; snapshot compacto del mesh (`save_mesh_snapshot` / `load_mesh_snapshot` / `clear_saved_snapshot`) con autoguardado al congelar y autorecuperación al iniciar sesión; hooks de test (`start_demo_blocks`, `simulate_provider_state_change`, `simulate_room_capture_result`).
- **`SpatialEnvironment`**: `spatial_entity/enabled` + anclas/persistencia EXT activados en `project.godot`; `enable_plane_tracking` y `enable_builtin_plane_detection` quedan en `false` por el conflicto de extensiones de PICO OS 5.15.7, por lo que los planos usan el provider `XR_BD_spatial_plane`; `set_refined_layout_mode()` sincroniza el modo visual del mesh; `probe_anchor_extensions()` expone settings y UUIDs de `OpenXRAnchorTracker`; `clear_saved_room_data()`.
- **UX**: `SpatialLabPanel` con botones `Wireframe` y `Solo colisión`, resumen con modo/snapshot y feedback de provider, Room Capture y snapshot; `sensor_lab_panel_3d` muestra modo/provider/snapshot; voz y settings aceptan `collision_only` y `"malla wireframe"` ahora aplica el modo real al mesh; el tour de demo sincroniza el mesh con el modo de layout.
- **Modo test visual**: [spatial_mesh_showcase.tscn](../godot-spatial-workspace/scenes/dev/spatial_mesh_showcase.tscn) recrea una sala pastel con malla wireframe cian (salón real, wireframe overlay, wireframe solo, semántico, reskin neón, solo colisión). Teclas `1–6`, `Espacio` (simula stop/resume del provider), `C` (simula Room Capture), `P` (guarda/recupera snapshot). Captura automática: `Godot --path godot-spatial-workspace res://scenes/dev/spatial_mesh_showcase.tscn -- --showcase-capture` → `tools/pico-agentic-tools/out/mesh_showcase_*.png`.
- **Validación**: `unit_tests_suite.gd` 275 checks OK (`_test_spatial_mesh_modes_and_snapshot`), `demo_smoke_test.gd` OK, `verify_demo_features.py` all suites passed, `project_workspace_smoke_test.gd` OK, smoke scenario Desktop OK.
- **Pendiente de visor**: creación/persistencia real de anclas con `OpenXRSpatialAnchorCapability.create_new_anchor/persist_anchor/unpersist_anchor` (los flags y el probe de trackers ya están listos) y validación en PICO 4 Ultra de la oclusión depth-only con `ALPHA = 0.0`.

## 6. Fuentes y archivos citados

- Docs PICO: [Unity OpenXR Spatial Mesh](https://developer.picoxr.com/document/unity-openxr/spatial-mesh/), [Unreal Spatial Mesh](https://developer.picoxr.com/document/unreal/spatial-mesh/), [Unity Mixed Reality Sample](https://developer.picoxr.com/document/unity/mixed-reality-sample/).
- Código: `godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd`, `godot-spatial-workspace/scripts/xr/spatial_environment.gd`, `godot-spatial-workspace/scripts/xr/xr_session_controller.gd`, `godot-spatial-workspace/scripts/workspace/workspace_layout.gd`, `godot-spatial-workspace/scripts/ui/sensor_lab_panel_3d.gd`, `godot-spatial-workspace/scripts/ui/spatial_lab_panel.gd`, `godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd`, `godot-spatial-workspace/scripts/workspace/spatial_notes.gd`, `godot-spatial-workspace/scripts/spatial_ai/room_layout_builder.gd`, `godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.cpp`, `godot-spatial-workspace/project.godot`, `godot-spatial-workspace/export_presets.cfg`, `godot-spatial-workspace/android/build/src/main/AndroidManifest.xml`, `godot-spatial-workspace/scenes/dev/demo_smoke_test.gd`.
- Docs internos: `docs/PICO-OPENXR-UNITY-GODOT-PARITY.md`, `docs/PICO-NATIVE-GUIDE.md`, `docs/XR-FUNCTION-PARALLELISM-MAP.md`, `docs/ASSESSMENT-PROYECTO-2026-12.md`.
- MCP: `context` (`godot@latest`), `codebase-memory` (proyecto `C-Users-lucas-spatial-workspace`).

## Nota de compatibilidad PICO OS 5.15.7 (fix de arranque)

- **Causa raíz del fallo de apertura:** con `xr/openxr/extensions/spatial_entity/enabled=true` y `enable_plane_tracking=true`, el runtime PICO rechaza `xrCreateInstance` con `APxrRuntime: (createInfo->enabledExtensionNames[4]) conflict`. Godot cae a modo normal, la actividad se pausa y el hilo Vulkan termina en `SIGSEGV`/tombstone: la app no abre en VR.
- **Configuración válida en PICO 4 Ultra (OS 5.15.7):**
  - `spatial_entity/enabled=true`
  - `enable_spatial_anchors=true`, `enable_persistent_anchors=true`, `enable_builtin_anchor_detection=true`
  - `enable_plane_tracking=false`, `enable_builtin_plane_detection=false`
- Los planos siguen viniendo de `XR_BD_spatial_plane` (GDExtension `pico_openxr_spatial`), que `SpatialEnvironment` ya usa como fuente cuando el plane tracking core está apagado.
- Al habilitar plane tracking en el futuro, validar primero en el visor que `OpenXR: Created instance` y `oxr_session_create` aparezcan en logcat antes de dar por buena la build.

## Estabilidad de manos / puntero y prueba de malla en visor (2026-12-21)

### Por qué se perdían manos, puntero y gestos de mover/cerrar
La tanda anterior de validación estricta hacía flapear el modo `bare_hand` a `none`:
- `_hand_tracker_has_valid_pose()` exigía `POSITION_VALID + POSITION_TRACKED + ORIENTATION_TRACKED` en palma y muñeca, flags en el proximal del índice y distancias estrictas; PICO puede soltar flags por articulación sin dejar de trackear la mano.
- `_validate_joint_tracking()` exigía `POSITION_VALID + POSITION_TRACKED` en pulgar e índice (justo cuando se auto-ocultan al pinzar), cancelando el tracking y soltando el arrastre/click.
- `hand_visuals.gd` ocultaba el esqueleto entero si fallaba esa validación o si la palma no tenía ambos flags.
- `has_valid_aim()` y la arming del puntero exigían `_hand_reacquire_frames >= 2` y `_hand_tracking_valid`, y el `GrabBar`/`CloseOrb` directo exigían `has_valid_aim` (la mano baja hasta la barra entra en zona de reposo y el rayo se invalidaba).
- La zona de reposo se había estrechado (`REST_ZONE_MIN_FWD_DOT=0.34`, `MAX_DIST=1.05 m`), marcando como reposo manos que alcanzan paneles lejanos o ligeramente fuera de eje.

### Fix aplicado
- Validación de tracking tolerante: palma con `POSITION_VALID` **o** `POSITION_TRACKED` (o flags 0); pose engine solo exige muñeca/palma; dedos sin flag no cancelan la mano.
- `XRManager` mantiene el modo `bare_hand` 160 ms (`BARE_HAND_MODE_HOLD_SEC`) durante dropouts de 1–2 frames; el puntero/aim y el esqueleto se congelan en el último pose válido durante esa gracia en vez de desaparecer.
- Al perder tracking, el estado completo de puntero/mano solo se resetea pasados los 120 ms de `tracking_cancelled`; el trigger/grip sigue el freeze de 75 ms existente.
- `hit_grab_bar()` permite toque directo sin rayo válido; `hit_close_orb_direct()` sigue disponible sin puntero armado. El raycast de `GrabBar`/`CloseOrb` mantiene el requisito de `has_valid_aim`.
- Zona de reposo restaurada a `MIN_FWD_DOT=0.12`, `MAX_DIST=1.80 m`, `MIN_DIST=0.05 m`.
- `_controller_has_valid_pose()` vuelve a aceptar cualquier confianza distinta de `NONE` para perfiles `hand_interaction` (sin exigir `HIGH`).
- Tests nuevos en `scenes/dev/unit_tests_suite.gd` (`_test_hand_interaction_stability_regressions`): flags de dedos caídos durante pinch, rest zone a 1.15 m / fuera de eje, GrabBar directo sin aim, CloseOrb directo sin puntero armado.

### Prueba de la malla espacial en PICO
- `PicoSpatialMeshManager` ahora recuerda el pedido de escaneo si la sesión OpenXR aún no está `READY`, loguea `SpatialMesh: ...` con diagnóstico de la extensión/sesión/provider, confirma el permiso `SPATIAL_DATA` sin re-abrir el diálogo y resetea `_start_requested` al arrancar el provider (permite reiniciar escaneos).
- **Sensor Lab 3D → Malla**: `Escanear` inicia quick scan y cambia automáticamente a `Wireframe` si estaba en `Oclusión` (la oclusión depth-only es invisible sobre passthrough); `Modo: ...` cicla `Oclusión → Wireframe → Semántico → Reskin → Solo colisión`; `Limpiar` borra malla y snapshot. La pestaña muestra `Ext: OK/no`, sesión y último error del GDExtension.
- La app de launcher **Escaneo** abre Spatial Lab y pone la malla en wireframe antes del quick scan para que el escaneo se vea de inmediato.
- Para diagnosticar en visor: `adb logcat | Select-String "SpatialMesh|OpenXR"` y luego abrir `Sensores → Malla`. El APK debe recompilarse con `build_and_install_pico.ps1` para incluir estos cambios.

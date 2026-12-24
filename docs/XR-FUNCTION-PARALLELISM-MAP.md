# Mapa de paralelismos de funciones XR — PICO 4 Ultra → Meta Quest 3 / Apple Vision Pro

> Revisión v3 (dic-2026): cruce completo de la documentación oficial de **Meta Horizon OS / Godot OpenXR Vendors 5.2.0** y de **Godot 4.8 para visionOS** contra la implementación PICO actual, contrastado con el **código fuente de Godot 4.7.2/4.8** (`modules/openxr`, `modules/camera`) y con **Khronos OpenXR-Inventory** (extensiones reales de Quest 3, Quest 3S y PICO 4 Ultra).
>
> **Corrección importante v3**: varias features que la v2 marcaba como "trabajo nativo" ya vienen OOTB en Godot 4.7+ (pasan en 4.7.2 y 4.8): planos/anclas vía `XR_EXT_spatial_entity` (soportado por Quest 3/3S **y** PICO 4 Ultra), cámara vía `CameraServer`/`CameraFeed` Android (NDK Camera2), body tracking vía `XRBodyTracker`, y passthrough/space warp vía `XR_FB_passthrough`/`XR_FB_space_warp` (soportados también por PICO 4 Ultra). Ver **§0**.
> Código: grafo `codebase-memory` (8.341 nodos / 21.475 aristas) + lectura directa de `.gd` y de `addons/pico_openxr_spatial`. GDScript no entra al grafo, se verificó con `search_code`/lectura.
> Fuentes externas listadas en la sección 14.

---

## 0. Features OOTB verificadas en Godot 4.7.2 / 4.8 (lo que ya "hace lo mismo")

Contrastado con el inventario oficial de extensiones OpenXR por runtime (Khronos OpenXR-Inventory, **Horizon OS 205.206.0** para Quest 3/3S y ficha de **PICO 4 Ultra**) y con el código de Godot 4.7.2/4.8:

| Feature | Godot core (4.7.2 y 4.8) | Quest 3 / 3S (runtime) | PICO 4 Ultra (runtime) | Plugins vendors |
|---|---|---|---|---|
| **Planos 2D + tracking en vivo** | `OpenXRSpatialEntityExtension` + `OpenXRSpatialPlaneTrackingCapability` + `OpenXRPlaneTracker`; settings `xr/openxr/extensions/spatial_entity/{enabled,enable_plane_tracking,enable_builtin_plane_detection}` | ✅ `XR_EXT_spatial_entity` + `XR_EXT_spatial_plane_tracking` | ✅ `XR_EXT_spatial_entity` + `XR_EXT_spatial_plane_tracking` | Solo hay que activar los settings; `pico_export_plugin` agrega `SPATIAL_DATA`; `meta_export_plugin` agrega `USE_ANCHOR_API`+`USE_SCENE` |
| **Anclas espaciales + persistencia** | `OpenXRSpatialAnchorCapability` (`create_new_anchor`, `persist_anchor`, `unpersist_anchor`, `remove_anchor`, `is_spatial_anchor_supported`, `is_spatial_persistence_supported`) + `OpenXRAnchorTracker` (UUID, `uuid_changed`, `spatial_tracking_state_changed`); settings `enable_spatial_anchors`, `enable_persistent_anchors`, `enable_builtin_anchor_detection` | ✅ `XR_EXT_spatial_anchor` + `XR_EXT_spatial_persistence(_operations)`; además `XR_FB_spatial_entity` (Meta: nube/compartir vía `OpenXRFbSpatialAnchorManager`) | ✅ `XR_EXT_spatial_anchor` + `XR_EXT_spatial_persistence(_operations)`; además `XR_BD_spatial_anchor(_sharing)` (no envuelto por vendors) | OOTB ambos para EXT; Meta extra FB anchors |
| **Marker tracking** (QR/Aruco/AprilTag) | `OpenXRSpatialMarkerTrackingCapability` + `OpenXRMarkerTracker`; setting `spatial_entity/marker_tracking/enable` | ✅ `XR_EXT_spatial_marker_tracking` | ❌ PICO 4 Ultra no lo lista | OOTB en Quest |
| **Cámara RGB** | `CameraServer` + `CameraFeed` Android por **NDK Camera2** (`CameraAndroid`/`CameraFeedAndroid`, desde 4.5; presente en 4.7.2/4.8): `CameraServer.monitoring_feeds=true` → `feeds()`, formatos YUV/RGBA, `frame_changed`, `CameraTexture` | ✅ vía Camera2/NDK (Passthrough Camera API); requiere permiso `CAMERA` o `HEADSET_CAMERA` (el export plugin Meta agrega `HEADSET_CAMERA` si está `permissions/camera`) | ⚠️ cámaras Android estándar sí; la cámara calibrada PICO (`XR_BD_camera_image`) es propietaria y va por la GDExtension | OOTB en Quest para el feed crudo (sin intrínsecos/extrínsecos) |
| **Body tracking** | `XRBodyTracker` + `XRBodyModifier3D` (Humanoid) | ✅ `XR_FB_body_tracking`, `XR_META_body_tracking_full_body`, `_calibration`, `_fidelity` → implementado por `OpenXRFbBodyTrackingExtension` | ✅ runtime `XR_BD_body_tracking` (no lo implementa vendors; lo expone la GDExtension propia) | Meta OOTB; PICO se puede volcar al mismo `XRBodyTracker` |
| **Passthrough + filtros/LUT/geometría proyectada** | `XRInterface.environment_blend_mode = ALPHA_BLEND` + `transparent_bg` (estándar) | ✅ `XR_FB_passthrough` + `XR_META_passthrough_color_lut` + `XR_META_passthrough_preferences` | ✅ **PICO 4 Ultra también lista `XR_FB_passthrough`** | `OpenXRFbPassthroughExtension`/`OpenXRFbPassthroughGeometry` sirven en ambos (el wizard de vendors recomienda `xr/openxr/extensions/meta/passthrough` para Pico MR) |
| **Space Warp** | setting `xr/openxr/extensions/meta/application_space_warp` | ✅ `XR_FB_space_warp` | ✅ `XR_FB_space_warp` | `OpenXRFbSpaceWarpExtension` aplica a ambos |
| **Hand tracking / hand interaction** | `XRHandTracker` + `XR_EXT_hand_interaction` | ✅ (+ `XR_FB_hand_tracking_mesh/aim/capsules`) | ✅ `XR_EXT_hand_tracking` + `XR_EXT_hand_interaction` (sin mesh/aim/capsules FB) | Extras FB solo Meta |
| **Foveación eye-tracked / render models / composition layers** | Foveación y `OpenXRCompositionLayer*` core | ✅ | ✅ `XR_META_foveation_eye_tracked`, `XR_FB_space_warp` | Core + vendors |
| **Spatial Containers** (4.8) | `OpenXRSpatialContainerExtension` | ❌ no listado en Horizon OS 205 | ❌ no listado | Solo Android XR por ahora |

**Consecuencias directas sobre el repo:**
1. `project.godot` final: `spatial_entity/enabled=true` + `enable_spatial_anchors`/`enable_persistent_anchors`/`enable_builtin_anchor_detection=true` (anclas EXT OOTB en PICO 4 Ultra y Quest 3/3S). En **PICO OS 5.15.7** `enable_plane_tracking`/`enable_builtin_plane_detection` deben quedar en `false`: el runtime rechaza la instancia con `enabledExtensionNames[4] conflict`; los planos siguen usando `XR_BD_spatial_plane` del GDExtension PICO. En Quest/otros runtimes que sí acepten `XR_EXT_spatial_plane_tracking` se pueden activar para usar `OpenXRPlaneTracker` (`SpatialEnvironment._add_plane()` / `_update_plane()`).
2. El `pico_openxr_spatial` propio sigue haciendo falta solo para lo que EXT no cubre: **malla 3D en streaming y escena semántica 3D (`XR_BD_spatial_mesh/scene`)**, cámara calibrada PICO, SecureMR. En Quest el equivalente de la malla 3D es `OpenXRFbSceneManager` + `OpenXRMetaSpatialEntityMeshExtension` (Global Mesh) / `OpenXRMetaSpatialEntityMeshExtension`.
3. La cámara en Quest no exige escribir un puente Kotlin desde cero para el feed: `CameraServer`/`CameraFeed` ya usa NDK Camera2 (probado en Quest 3 en el issue godotengine/godot#114468, incluso bajo OpenXR). Sí sigue haciendo falta trabajo para **intrínsecos/extrínsecos/pose** (no están en `CameraFeed`; `frame_data` los requiere) y para elegir la cámara correcta (el código actual de Godot descarta cámaras con `LENS_FACING` distinto de FRONT/BACK y tiene un bug conocido al cambiar de feed, #114468).
4. `pico_export_plugin.cpp` de vendors 5.2.0/5.2.1 ya agrega `pvr.app.type=vr`, `pvr.sdk.version=OpenXR`, `pvr.display.orientation=180`, `pxr.sdk.version_code=5800`, `handtracking=1` (+ `Hand_Tracking_HighFrequency` si `pico_xr_features/hand_tracking=2`) y `com.picovr.permission.SPATIAL_DATA` cuando `xr/openxr/extensions/spatial_entity/enabled=true`. La inyección manual de `pvr.*`/`SPATIAL_DATA` en `build_and_install_pico.ps1` y `build-xr.yml` duplica (y pisa) lo que hace el plugin; y el `android.hardware.vr.headtracking required=true` de Meta tampoco lo agrega el plugin.

---

## 1. Resumen ejecutivo

| Área funcional | PICO 4 Ultra (hoy) | Meta Quest 3 / 3S (Godot 4.7 + vendors 5.2.0) | Apple Vision Pro (Godot 4.8) |
|---|---|---|---|
| Sesión XR / input / manos | OpenXR + plugin PICO | **= OpenXR + plugin Meta** (casi 1:1) | Interfaz `"visionOS"` (distinta, nativa 4.8) |
| Passthrough | `ALPHA_BLEND` estándar | **= estándar** + `OpenXRFbPassthroughExtension` (filtros, LUT, geometría proyectada) — el mismo plugin sirve en PICO (`XR_FB_passthrough`) | `interface.immersion_style` (Full / Mixed / Progressive) |
| Planos 2D y anclas | API EXT de Godot (`OpenXRPlaneTracker`/`OpenXRSpatialAnchorCapability`) **OOTB** + escena PICO propia | **OOTB por la misma API EXT** (`XR_EXT_spatial_entity` + plane tracking) — o `OpenXRFbSceneManager`/`OpenXRFbSpatialAnchorManager` para datos FB (nube, compartir) | ❌ No expuesto por Godot 4.8 |
| Malla 3D / escena semántica | `OpenXRBdSpatialSensingExtension` (streaming por bloques) | **`OpenXRFbSceneManager` + `OpenXRFbSpatialEntity`** (captura de sala, estática) + `OpenXRMetaSpatialEntityMeshExtension` (Global Mesh) | ❌ No expuesto por Godot 4.8 |
| Oclusión / profundidad | Malla + Depth Anything en NPU | **`OpenXRMetaEnvironmentDepth`** (sensor de profundidad, tiempo real; Quest 3 con sensor; 3S: extensión listada pero sin sensor según tabla de dispositivos, verificar) | ❌ No expuesto |
| Cámara RGB | `OpenXRBdCameraImageExtension` (calibrada, propietaria) | **`CameraServer`/`CameraFeed` Android OOTB (NDK Camera2)** para el feed + permisos `CAMERA`/`HEADSET_CAMERA`; intrínsecos/extrínsecos requieren Camera2 propio o calibración | ❌ En Godot 4.8 no; ARKit nativo solo con entitlement enterprise |
| Inferencia NPU (YOLO/DA2) | `OpenXRPicoSecureMrExtension` | ❌ Sin equivalente SecureMR → Environment Depth para profundidad; LiteRT/ONNX+NNAPI o LAN/cloud para YOLO | ❌ Solo LAN/cloud |
| Body tracking | `OpenXRBdBodyTrackingExtension` (GDExtension propia) | **`OpenXRFbBodyTrackingExtension`** + `XRBodyTracker`/`XRBodyModifier3D` (OOTB) | ❌ No expuesto (ARKit BodyTracking no está en el módulo Godot) |
| Superficie Android (WebView/video/PDF) | Kotlin bridge + composition layer | **= igual** (Android genérico) | ❌ |
| STT on-device / configs | Kotlin bridge + rutas `com.spatialworkspace.pico` | Funciona el bridge; **des-hardcodear el package** | ❌ (solo STT por red) |
| Extras | Space Warp + `XR_FB_passthrough` ya disponibles vía vendors | Color space, dynamic resolution, hybrid app, filtros de composition layer, boundary visibility, colocation, hand mesh/capsules/aim, manos+mandos simultáneos, Meta VR Glasses | Spatial events (look + pinch), PSVR2 Sense/gamepads, GodotRealityKit para ventanas volumétricas |

**Conclusión**: el usuario tiene razón: **casi todo lo que hace PICO tiene un equivalente OOTB en Godot 4.7+**, y la mayoría de las veces es literalmente la misma clase de Godot o el mismo plugin de vendors (planos/anclas EXT, cámara NDK, body tracking `XRBodyTracker`, passthrough/space warp, manos, composición). El trabajo real es sobre todo **mapear datos al contrato GDScript existente** (adaptadores finos), activar settings, y quedan solo tres huecos nativos reales: malla 3D/escena semántica de Meta (ya resuelta por vendors OOTB, solo adaptar), intrínsecos/extrínsecos de cámara y la inferencia tipo SecureMR/NPU. En visionOS el núcleo input/render/UI/IA por red es viable con Godot 4.8, pero cámara/malla/planos/profundidad/body tracking no están expuestos por Godot (habría que escribir plugins nativos Swift/ObjC++).

---

## 2. Contratos de datos que ya consume el GDScript (lo que cada adaptador debe emitir)

Si un backend Meta/visionOS emite estos mismos diccionarios, **no hay que tocar** `SpatialEnvironment`, `SensorLabPanel3D`, `space_controller.gd` ni `workspace.gd`.

### 2.1 `block_data` (malla espacial — `pico_spatial_mesh_manager.gd`)
Emitido por `mesh_block_updated(uuid, block_data)`:

| Clave | Tipo | Consumido en |
|---|---|---|
| `uuid` | String | `_mesh_block_changed` |
| `transform` | Transform3D | nodo mesh / colisión |
| `mesh` | ArrayMesh | `_apply_block_visibility` |
| `collision_faces` | PackedVector3Array | `_apply_concave_collision` |
| `vertex_count`, `triangle_count` | int | stats / Sensor Lab |
| `semantic_labels` | Array | UI |
| `dominant_semantic_name` | String (`floor`, `wall`, …) | `_apply_block_visibility`, `get_stats` |
| `bounding_box_center`, `bounding_box_extents` | Transform3D / Vector3 | colisión proxy |
| `last_update_time` | int | dedupe |

### 2.2 `entity_data` / `plane_data` (escena y planos — `spatial_environment.gd`)
Emitido por `scene_entity_updated` / `plane_entity_updated`:

| Clave | Tipo | Consumido en |
|---|---|---|
| `uuid` | String | `_register_semantic_entity` |
| `transform` | Transform3D | nodo proxy |
| `semantic_names` | PackedStringArray/Array | `_semantic_label_from_data` (lowercase) |
| `bounding_box_center` + `bounding_box_extents` | Transform3D + Vector3 | proxy box |
| `bounding_box_2d` | Rect2 | proxy plano |
| `polygon` | PackedVector2Array | proxy plano |
| `plane_orientation` | int | orientación |
| `mesh` | ArrayMesh | escena con malla |
| `collision_faces` | PackedVector3Array | colisión |

### 2.3 `frame_data` (cámara — `pico_ondevice_ai_manager.gd`)
`frame_received(frame_data)`:

| Clave | Tipo | Uso |
|---|---|---|
| `image` | Image (RGBA8) | preview, keyframes, VLM |
| `width`, `height` | int | métricas |
| `valid` | bool | guardas |
| `focal_length`, `principal_point` | Vector2 | `unproject_pixel_to_world_hit`, `pixel_to_ray_local` |
| `extrinsics` | Transform3D | proyección a mundo |
| `capture_time` | int | timing |

### 2.4 Tensor de inferencia
`tensor_readback_ready(tensor_name, data:PackedByteArray, meta:Dictionary)` con nombres `"depth_map"` y `"yolo_out"` → `_handle_tensor` → señales `depth_map_ready(image, stats)` y `detections_ready(detections)`.

---

## 3. Tabla 1 — Sesión, input, manos, passthrough

| Función en el repo | PICO 4 Ultra (implementación actual) | Meta Quest 3 (equivalente) | visionOS (Godot 4.8) | Acción |
|---|---|---|---|---|
| `SpatialXRSessionController.detect_runtime()` (`xr_session_controller.gd`) | `XRServer.find_interface("OpenXR")` | Igual (`"OpenXR"` vía plugin Meta) | `XRServer.find_interface("visionOS")` (**no** `"RealityKit"`, **no** `"OpenXR"`) | Agregar `Runtime.VISIONOS` |
| `start_session()` | `initialize()` + `viewport.use_xr = true` | Igual | `initialize()` en `_ready()` (no en `_process`) + `use_xr=true` + `use_hdr_2d=true` + `vrs_mode=Viewport.VRS_XR`; **solo Mobile + Metal**; `app_role=Immersive` | Ramificar por runtime |
| `set_passthrough()` | `environment_blend_mode = ALPHA_BLEND` + `transparent_bg = true` + env alfa 0 | Igual (estándar; `OpenXRFbPassthroughExtension` arranca solo con `ALPHA_BLEND`). Extras: filtros/LUT/geometría proyectada, `is_passthrough_preferred()` | No usa blend modes: `interface.immersion_style = MIXED` ↔ `FULL`; fondo exacto `Color(0,0,0,0)`; cualquier otro color se ve aditivo aunque alpha=0; sky shader no escribe depth → quad full-screen depth-writer en VR | `XRCapabilities.passthrough_mode` |
| `_set_floor_visible()` | oculta `FloorHorizon` | Igual | Igual | — |
| `reset_origin_to_camera()` | `XRServer.center_on_hmd(RESET_BUT_KEEP_TILT, true)` | Igual | Play area solo `ROOMSCALE` (`supports_play_area_mode`); comportamiento de `center_on_hmd` no verificado | Probar en dispositivo |
| `_collect_controllers()`, `_read_grip()`, `_read_trigger()`, `get_thumbstick()`, `_raw_aim_ray()` | `XRController3D` trackers `"left_hand"`/`"right_hand"` (main.tscn), acciones `grip`, `trigger`, `primary`, `haptic` | **Idéntico** (`Touch Plus`: grip, trigger, thumbstick, haptic) | Mismos trackers `"left_hand"`/`"right_hand"` (shared controller: spatial events + PSVR2 Sense/gamepads). **Pinch espacial** → setea poses `default`/`aim` + `trigger_click=true` e invalida `grip`/`palm`; `_read_trigger()` ya acepta `trigger_click` ✅; `_read_grip()` queda falso → sintetizar grip por puño/pinch | `_read_grip` sintético en visionOS; rayo de mirada desde `/user/eyes_ext` |
| `pulse_haptic()` | `controller.trigger_haptic_pulse(...)` | Igual (Touch Plus) | Solo con spatial controllers (PSVR2/gamepads vía `GCDeviceHaptics`); sin hápticos en pinch espacial | No-op en manos |
| `_hand_tracker()`, `_hand_joint_world_xf()`, `hand_visuals.gd`, `hand_pose_engine.gd`, microgestos | `XRHandTracker` `/user/hand_tracker/left|right` (26 joints) | **Idéntico**; extras: `OpenXRFbHandTrackingMesh` (+`XRHandModifier3D`), `OpenXRFbHandTrackingCapsulesExtension`, `OpenXRFbHandTrackingAimExtension` (`/user/fbhandaim/left|right`; `input_float_changed`: `index_pinch_strength`, `middle_pinch_strength`, `ring_pinch_strength`, `little_pinch_strength`; botones `index_pinch`, `middle_pinch`, `ring_pinch`, `little_pinch`, `system_gesture`, `menu_gesture`, `menu_pressed`) | `XRHandTracker` `/user/hand_tracker/left|right` desde ARKit si `xr/visionos/enable_hand_tracking=true` (prompt `NSHandsTrackingUsageDescription`) | Ya portable |
| `hand_tracking_source()` / manos XOR mandos | `XRHandTracker.hand_tracking_source` | `OpenXRMetaSimultaneousHandsAndControllersExtension`: `is_simultaneous_hands_and_controllers_supported()`, `pause/resume_simultaneous_hands_and_controllers_tracking()` → manos y mandos **a la vez** en Quest 3 | Manos + spatial controllers (GCController) coexisten; `hand_tracking_source` no aplica igual | `XRCapabilities.supports_simultaneous_hands_controllers` |
| `is_android_surface_supported()` | `OS.get_name()=="Android" and ClassDB.class_exists("OpenXRCompositionLayerQuad")` | `true` | `false` | Ya portable |

**visionOS — detalles finos del módulo `visionos_xr` (Godot 4.8, código fuente):**
- Trackers registrados: `left_hand` / `right_hand` (shared controller + spatial events; descripción "visionOS left/right controller and spatial event"), `/user/hand_tracker/left|right`, `/user/eyes_ext` (`"visionOS eyes selection ray"`, pose `"default"`).
- El rayo `/user/eyes_ext` **solo se actualiza al iniciar un pinch espacial** (`has_ray`, una vez por gesto) y se resetea al soltar: no es mirada continua. Al pinch: `controller.source = SpatialEvent`, `trigger_click = true`, poses `default`/`aim` = pose de la mano; al soltar: `source = None`, `trigger_click = false`.
- Spatial controllers (GCController: PSVR2 Sense / gamepads): mapeo `grip` (float) + `grip_click`, `trigger` (float) + `trigger_click`, `ax_button` (A), `by_button` (B), `menu_button`, `primary_click`, `primary` (Vector2 thumbstick); poses `grip`, `palm`, etc.; `trigger_haptic_pulse` implementado.
- `xr/visionos/enable_controller_tracking=true` agrega `NSAccessoryTrackingUsageDescription`; `xr/visionos/enable_hand_tracking=true` agrega `NSHandsTrackingUsageDescription`. También `xr/visionos/persistent_system_overlays` y `xr/visionos/upper_limb_visibility` (automatic/visible/hidden).

---

## 4. Tabla 2 — Entorno: malla, planos, escena, anclas, profundidad

### 4.1 Capa nativa (`addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.*`)

| Función PICO | Meta Quest 3 (Godot 4.7 + vendors 5.2.0) | visionOS |
|---|---|---|
| `is_spatial_sensing_supported()` | `OpenXRFbSceneManager` (activar `xr/openxr/extensions/meta/scene_api=true` → agrega permisos `USE_ANCHOR_API` + `USE_SCENE`) + `OpenXRMetaSpatialEntityMeshExtension` (`is_spatial_entity_mesh_supported()`) | ❌ |
| `is_spatial_mesh_supported()` | Global Mesh de la captura de sala (Quest 3) vía `OpenXRFbSpatialEntity` con `COMPONENT_TYPE_TRIANGLE_MESH` / `get_triangle_mesh()` | ❌ |
| `start_spatial_mesh(lod, semantics)` / `stop_spatial_mesh()` | No hay stream por LOD: la malla viene de la **captura de sala** (`create_scene_anchors()`); por entidad `get_triangle_mesh()` / `create_mesh_instance()` / `create_collision_shape()` | ❌ |
| `request_mesh_query()`, `set_min_query_interval_ms()`, `get_mesh_provider_state()` | Sin equivalente directo: eventos `openxr_fb_scene_anchor_created(scene_node, entity)` y `entity.track()` | ❌ |
| `mesh_block_updated`, `mesh_block_removed`, `mesh_snapshot_completed` | Adaptar `openxr_fb_scene_anchor_created` → emitir `block_data` sintético por entidad | ❌ |
| `is_spatial_scene_supported()`, `start_spatial_scene()`, `stop_spatial_scene()` | `OpenXRFbSceneManager` (`auto_create=true` llama `create_scene_anchors()` al iniciar sesión OpenXR) | ❌ |
| `request_scene_capture()` | `OpenXRFbSceneManager.request_scene_capture(request="")`; señales `openxr_fb_scene_capture_completed(success)`, `openxr_fb_scene_data_missing()` | ❌ |
| `request_scene_query(filter)` | `OpenXRFbSpatialEntity.get_contained_uuids()` + `get_room_layout()` (`{floor, ceiling, walls}`) + `OpenXRFbSpatialEntityQuery` | ❌ |
| `scene_entity_updated`, `scene_entity_removed`, `plane_entity_updated`, `plane_entity_removed` | `openxr_fb_scene_anchor_created` + `OpenXRFbSpatialEntity.get_semantic_labels()` (labels string tipo `WALL_FACE`, `FLOOR`, `CEILING`, `TABLE`, etc.) | ❌ |
| `is_spatial_plane_supported()`, `start_spatial_plane()` | Entidades de plano dentro de los scene anchors: `get_bounding_box_2d()`, `get_boundary_2d()`, `get_bounding_box_3d()` | ❌ |
| `is_future_progress_supported()`, `async_operation_progress` | Señales propias de los managers Meta | ❌ |
| `semantic_label_to_name()` | `get_semantic_labels()` devuelve `PackedStringArray`; mapear a los nombres lowercase que usa `SpatialEnvironment` | ❌ |

### 4.2 `OpenXRFbSceneManager` / `OpenXRFbSpatialEntity` — API completa relevante

- **`OpenXRFbSceneManager` (Node)**: props `auto_create` (true), `default_scene`, `scene_setup_method` (&"setup_scene"), `visible` (true). Métodos: `are_scene_anchors_created()`, `create_scene_anchors()`, `get_anchor_node(uuid)`, `get_anchor_uuids()`, `get_spatial_entity(uuid)`, `hide()`, `show()`, `is_scene_capture_enabled()`, `is_scene_capture_supported()`, `remove_scene_anchors()`, `request_scene_capture(request="")`. Señales: `openxr_fb_scene_anchor_created(scene_node, spatial_entity)`, `openxr_fb_scene_capture_completed(success)`, `openxr_fb_scene_data_missing()`.
- **`OpenXRFbSpatialEntity` (RefCounted)**: `uuid`, `custom_data`; `get_semantic_labels()`, `get_supported_components()`, `is_component_enabled/supported(ComponentType)`, `set_component_enabled(type, enabled)`, `get_triangle_mesh()`, `create_mesh_instance()`, `create_collision_shape()`, `get_bounding_box_2d()`, `get_boundary_2d()`, `get_bounding_box_3d()`, `get_room_layout()`, `get_contained_uuids()`, `track()`, `untrack()`, `is_tracked()`, `save_to_storage(location)`, `erase_from_storage(location)`, `share_with_users(users)`, `destroy()`, `create_spatial_anchor(transform)` (static).
  - `ComponentType`: `LOCATABLE`, `STORABLE`, `SHARABLE`, `BOUNDED_2D`, `BOUNDED_3D`, `SEMANTIC_LABELS`, `ROOM_LAYOUT`, `CONTAINER`, `TRIANGLE_MESH`.
  - `StorageLocation`: `STORAGE_LOCAL`, `STORAGE_CLOUD`.

### 4.3 Capa GDScript (`pico_spatial_mesh_manager.gd`, `spatial_environment.gd`)

| Función GDScript | PICO actual | Meta Quest 3 (traducción) | visionOS |
|---|---|---|---|
| `PicoSpatialMeshManager.is_supported()` / `_try_start_spatial_mesh()` | `Engine.has_singleton("OpenXRBdSpatialSensingExtension")` | `OpenXRFbSceneManager` presente + escena capturada (`are_scene_anchors_created()`) | `false` |
| `start_quick_scan()`, `start_scanning()`, `freeze_scanning()`, `resume_scanning()`, `get_scan_state()`, `get_scan_coverage()` | Timer local + queries al provider PICO | `request_scene_capture()` / `create_scene_anchors()`; cobertura = entidades recibidas | Modo demo |
| `_on_mesh_block_updated(uuid, block_data)` → `_mesh_block_changed()` | Bloque PICO → `MeshInstance3D` + colisión | `OpenXRFbSpatialEntity` → mismo `block_data` (`mesh`, `collision_faces`/bbox, `dominant_semantic_name`) | — |
| `_apply_block_visibility()`, `_apply_block_collision()`, `_apply_proxy_collision()` | por bloque | **Reutilizar tal cual** si el adapter emite el mismo `block_data` | — |
| `_has_spatial_data_permission()`, `_request_spatial_data_permission()` | `com.picovr.permission.SPATIAL_DATA` | No existe ese permiso: el plugin Meta agrega `USE_SCENE`/`USE_ANCHOR_API`; el scene capture lo gestiona el sistema | — |
| `SpatialEnvironment._setup_sensing_extension()` / `_on_sensing_session_ready()` | `OpenXRBdSpatialSensingExtension` | Instanciar `OpenXRFbSceneManager` + `OpenXRMetaSpatialEntityMeshExtension` (hijos de `XROrigin3D`); `create_scene_anchors()` al `session_begun` | No-op |
| `_register_semantic_entity()`, `_update_semantic_entity_node()`, `get_semantic_surfaces()`, `find_nearest_surface()` | `entity_data` PICO | Emitir `entity_data` desde scene anchors (`transform` = `XRAnchor3D`, `semantic_names = get_semantic_labels()`, bbox 2D/3D, `polygon = get_boundary_2d()`, `mesh = get_triangle_mesh()`) | Solo demo |
| `_add_plane()`, `_update_plane()` | `OpenXRPlaneTracker` (hoy `spatial_entity/enabled=false`) | **OOTB en ambos**: activar `spatial_entity/enabled` + `enable_plane_tracking` + `enable_builtin_plane_detection` y Godot registra `OpenXRPlaneTracker` por `XR_EXT_spatial_plane_tracking` (soportado por Quest 3/3S y PICO 4 Ultra). Para planos FB (room layout, bounding boxes, scene capture) usar además scene anchors de Meta | — |
| `probe_anchor_extensions()` | busca strings `BD_`/`PICO` | Buscar `XR_FB_scene`, `XR_META_spatial_entity_mesh`, `XR_FB_spatial_entity`, `XR_META_environment_depth` | `{}` |
| `save_surface_anchors()` / `load_surface_anchors()` | JSON local | **`OpenXRFbSpatialAnchorManager`**: `create_anchor(transform, custom_data)`, `load_anchor(uuid, custom_data, location)`, `load_anchors(uuids, all_custom_data, location, erase_unknown_anchors)`, `untrack_anchor(entity_or_uuid)`, `track_anchor(entity)`, `get_anchor_node(uuid)`, `get_anchor_uuids()`, `get_spatial_entity(uuid)`, `hide()/show()`; señales `openxr_fb_spatial_anchor_tracked(anchor_node, spatial_entity, is_new)`, `..._untracked`, `..._create_failed`, `..._load_failed`, `..._track_failed`. El visor guarda UUID+posición; el `custom_data` lo guarda la app (mismo JSON `user://`); llamar `load_anchors` tras `OpenXRInterface.session_begun` | JSON local (sin tracking de mundo) |
| `request_cloud_room_refinement()`, `trigger_hybrid_environment_inspect()` | HTTP LAN/cloud | **Igual** (agnóstico) | **Igual** |
| `export_local_room_ply()` | exporta bloques PICO | Exportar scene anchors (`get_triangle_mesh()`) | Demo |

Proyecto: `xr/openxr/extensions/meta/scene_api`, `anchor_api`, `anchor_sharing` (→ `IMPORT_EXPORT_IOT_MAP_DATA`), `colocation_discovery` (→ `USE_COLOCATION_DISCOVERY_API`), `environment_depth` (→ `USE_SCENE`).

### 4.4 Profundidad y oclusión (paralelo clave)

| Necesidad | PICO (hoy) | Meta Quest 3 (equivalente Godot) |
|---|---|---|
| Oclusión de objetos virtuales detrás del mundo real | `PicoSpatialMeshManager` (malla) | `OpenXRMetaEnvironmentDepthExtension.is_environment_depth_supported()` → `start_environment_depth()` / `stop_environment_depth()` / `is_environment_depth_started()`; nodo **`OpenXRMetaEnvironmentDepth`** (hijo de `XRCamera3D`, hereda `VisualInstance3D`): `bilinear_filtering` (true), `render_priority` (-50), `reprojection_offset_exponent` (1.0), `reprojection_offset_scale` (0.005) |
| Oclusión por shader propio | — | Global uniforms: `META_ENVIRONMENT_DEPTH_AVAILABLE`, `META_ENVIRONMENT_DEPTH_TEXTURE` (`sampler2DArray`), `META_ENVIRONMENT_DEPTH_TEXEL_SIZE`, `META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_LEFT/RIGHT`, `..._INV_PROJECTION_VIEW_LEFT/RIGHT`, `..._FROM_CAMERA_PROJECTION_LEFT/RIGHT`, `..._TO_CAMERA_PROJECTION_LEFT/RIGHT` |
| Mapa de profundidad para IA/raycast | `PicoOnDeviceAiManager.start_depth_anything_npu()` → `depth_map_ready(image, stats)` | `OpenXRMetaEnvironmentDepthExtension.get_environment_depth_map_async(callback)` → `Array` de 2 diccionarios (ojo izq/der) con `image` (Image), `depth_projection_view` (Projection), `depth_inverse_projection_view` (Projection). **Reemplaza directamente a Depth Anything** (no hace falta NPU para profundidad) |
| Frecuencia / costo | NPU ~4 Hz | Profundidad de hardware; el mapa se actualiza cada ~2–4 frames; descargarlo a CPU es caro → pedir con timer (~1 s), no por frame. Para render usar shaders |
| Manos en el depth map | — | `set_hand_removal_enabled(true)` / `is_hand_removal_supported()` (solo si hand tracking activo y sin mandos) |
| Señales | — | `openxr_meta_environment_depth_started`, `openxr_meta_environment_depth_stopped` |
| Disponibilidad | — | **Solo Quest 3** (tiene sensor de profundidad); Quest 3S no lo tiene. Quest 2/Pro tampoco |

> La profundidad de Meta es relativa/al sensor y de baja resolución (más imprecisa a distancia); para distancias métricas seguir usando la malla de escena o calibración propia. `project.godot` debe activar `xr/openxr/extensions/meta/environment_depth=true`.

---

## 5. Tabla 3 — Cámara, NPU y AI on-device

### 5.1 Passthrough Camera API (PCA) — fuente oficial Meta (últ. act. 2026-10-30)

- **Disponibilidad**: Quest 3, Quest 3S y **Meta VR Glasses**, Horizon OS **v74+**. Requiere **passthrough activado**.
- **Base**: Android **Camera2** (no es extensión OpenXR). Acceso a cámaras frontales izquierda/derecha.
- **Permisos**: `android.permission.CAMERA` **o** `horizonos.permission.HEADSET_CAMERA`; `CAMERA` da passthrough + avatar camera, `HEADSET_CAMERA` solo passthrough. Ambos son **review-requiring** en la revisión de Meta. En el preset Meta, `permissions/camera=true` hace que el export plugin de vendors agregue `horizonos.permission.HEADSET_CAMERA` + `<uses-feature android:name="android.hardware.camera2.any" android:required="false"/>` (no agrega `CAMERA`). Pedir el permiso en runtime.
- **Vendor tags** en `CameraCharacteristics`: `com.meta.extra_metadata.camera_source` = `'0'` (siempre para passthrough RGB) y `com.meta.extra_metadata.position` = `0` (cámara más a la izquierda) / `1` (más a la derecha), desde la perspectiva de quien usa el visor.
- **Resoluciones**: 1280×960 (4:3), 1280×1280 (v83+, 1:1), 1728×1728 (v209+ en Quest 3/3S; máx 1280×1280 en VR Glasses). No elegir siempre la máxima: fijar una resolución probada (p. ej. 1280×960) o filtrar por aspect ratio.
- **Formato**: YUV420 interno. **Rendimiento**: latencia 20–40 ms, ~1–2 % GPU por stream, ~45 MB RAM, 60 Hz.
- **Known issues**: tras la primera instalación en v74 (flasheo de OS) los canales RGB pueden salir invertidos → reiniciar el visor; la textura cubre un área menor que la vista de passthrough.
- **Privacidad**: los frames de cámara son "Device User Data" bajo la Developer Data Use Policy.
- **OOTB en Godot (4.5+, incluye 4.7.2 y 4.8): `CameraServer` + `CameraFeed` Android** (`modules/camera/camera_android.cpp`, NDK Camera2 `ACameraManager`/`AImageReader`). Con `CameraServer.monitoring_feeds = true` se enumeran los `CameraFeed` (id/nombre, `FEED_FRONT`/`FEED_BACK`, formatos YUV_420_888/RGBA/RGB) y se obtienen frames (`frame_changed`, `CameraTexture`, imágenes Y/UV). Probado en Quest 3 (issue godotengine/godot#114468, app 2D y OpenXR). Lo que **no** da `CameraFeed`: intrínsecos, extrínsecos/pose, selección por vendor tag; además `update_feeds()` descarta cámaras con `LENS_FACING` distinto de FRONT/BACK y hay un bug al cambiar de feed (#114468). Para el contrato `frame_data` completo (focal, principal point, extrínsecos) sigue haciendo falta Camera2/CameraCharacteristics propio (puente Kotlin o extensión) o calibrar/estimar.
- **No hay singleton Godot** en vendors 5.2.0 para PCA → si se necesita calibración completa, puente Kotlin/Java (Camera2 `CameraManager` + `CaptureSession` + `ImageReader`, YUV_420_888 → RGBA; intrínsecos con `LENS_INFO_AVAILABLE_FOCAL_LENGTHS` / `SENSOR_INFO_PHYSICAL_SIZE`, pose extrínseca del runtime o tags de LensPose) que exponga el mismo contrato `frame_data` que `OpenXRBdCameraImageExtension`.

| Función repo | PICO (hoy) | Meta Quest 3 (equivalente) | visionOS |
|---|---|---|---|
| `OpenXRBdCameraImageExtension.is_camera_image_supported()` | `XR_BD_camera_image` / `XR_PICO_camera_image` | `MetaCameraBridge.is_camera_supported()` (Camera2 + permiso + passthrough activo) | ❌ |
| `enumerate_cameras()` | enumera cámaras PICO | `CameraManager.getCameraIdList()` filtrado por vendor tag `camera_source == 0`, `position` 0/1 + `CameraCharacteristics` | ❌ |
| `start_camera(pos, w, h, fps)`, `stop_camera()` | sesión `XR_BD_camera_image` | `CameraDevice` + `CaptureSession` + `ImageReader`; permiso runtime | ❌ |
| `acquire_latest_frame()` / señal `frame_received` | frame dict (`image`, `width`, `height`, `capture_time`, `focal_length`, `principal_point`, `extrinsics`, `valid`) | Mismo dict armado en el bridge | ❌ |
| `start_stereo_stream()` / `is_stereo_capturing()` | dos slots de cámara (izq/der) | Abrir las dos cámaras (pos 0/1); validar simultaneidad y sincronía real | ❌ |
| `pixel_to_ray_local()` | cálculo local | Misma matemática en GDScript con `focal_length`/`principal_point` | ❌ |
| `_on_frame_received()`, `capture_keyframe()`, `unproject_pixel_to_world_hit()`, `build_observation_envelope()` | frame PICO | **Reutilizar tal cual** con el contrato `frame_data` | Demo / sin cámara |
| `OpenXRPicoSecureMrExtension.*` (`initialize_framework`, `create_vst_model_pipeline`, `execute_model_pipeline`, `request_tensor_readback`) | SecureMR + QNN `.serialized.bin` en Hexagon NPU | ❌ Sin equivalente público. Opciones: LiteRT/TFLite con NNAPI u ONNX Runtime NNAPI/XNNPACK desde Kotlin; QNN/AI Engine Direct vía NDK; o LAN/cloud | ❌ Solo LAN/cloud |
| `start_depth_anything_npu()`, `_handle_tensor("depth_map")` | Depth Anything V2 Small en NPU | **No correr modelo**: usar Environment Depth (hardware) | ❌ |
| `start_yolo_npu()`, `_handle_tensor("yolo_out")`, `_update_yolo_3d_markers()`, `get_tracked_3d_objects()`, `get_semantic_scene_graph()` | YOLOv11 en NPU | Mismo post-proceso si el backend de inferencia emite `tensor_readback_ready("yolo_out", ...)`; o VLM LAN/cloud | ❌ (LAN/cloud) |
| `SpatialLabPanel3D._refresh_camera_test()`, `_refresh_stereo_test()`, `_refresh_depth_test()`, `_save_camera_sample()` | UI tests PICO | Funciona con backend cámara/profundidad compatible; estados "no soportado" | Deshabilitar |

---

## 6. Tabla 4 — Body tracking

| Función repo / extensión | PICO (`OpenXRBdBodyTrackingExtension`) | Meta Quest 3 (`OpenXRFbBodyTrackingExtension` + Godot `XRBodyTracker`) | visionOS |
|---|---|---|---|
| `is_body_tracking_supported()` | `XR_BD_body_tracking` | Activar `xr/openxr/extensions/meta/body_tracking=true` (agrega `com.oculus.permission.BODY_TRACKING` + feature `com.oculus.software.body_tracking`); preset `meta_xr_features/body_tracking=1/2` (Optional/Required). El plugin expone `OpenXRFbBodyTrackingExtension` | ❌ |
| `ensure_tracker()` / `is_tracker_created()` | tracker PICO | `XRBodyTracker` de Godot + nodo `XRBodyModifier3D` (retarget a Godot Humanoid: `body_update` upper/lower/hands, `bone_update`) | ❌ |
| `set_streaming_enabled(enabled)` | streaming PICO | No hay start/stop manual: el tracker corre con la extensión activa; fidelidad con `request_body_tracking_fidelity(BODY_TRACKING_FIDELITY_LOW/HIGH)` (`is_body_tracking_fidelity_supported()`, `get_body_tracking_fidelity_status()`) | ❌ |
| `get_latest_joints()` / señal `joints_updated(joints, all_tracked, timestamp_ns)` | joints propios PICO | `XRBodyTracker` (joints Humanoid); `XR_FB_body_tracking` = tren superior; `XR_META_body_tracking_full_body` = piernas (`is_full_body_tracking_supported()`); calibración: `get_body_tracking_calibration_state()`, `reset_body_tracking_calibration()`, `suggest_body_tracking_height_override(m)` (0.5–3.0 m, `is_body_tracking_height_override_supported()`) | ❌ |
| `get_joint_count()`, `get_joint_names()` | 24 joints PICO | Mapear nombres PICO → joints Humanoid/`XRBodyTracker` para el canvas del Sensor Lab | ❌ |
| `SpatialLabPanel3D._set_body_streaming()`, `_on_body_joints_updated()`, `_on_body_canvas_draw()`, `_refresh_body_test()` | lee singleton PICO | Emitir `joints_updated` desde el adapter con el mismo formato, o usar `XRBodyModifier3D` para el avatar | Deshabilitado |

Body tracking Meta está soportado en Quest 2, Quest 3 y Quest Pro (muestra oficial `body-tracking-sample`); no requiere hardware extra para tren superior; full body es generativo/opcional.

**Paralelismo real**: Godot core define `XRBodyTracker` + `XRBodyModifier3D` (retarget Humanoid) como bus común. El plugin vendors Meta traduce `XR_FB_body_tracking`/`XR_META_body_tracking_full_body` a `XRBodyTracker` (tabla de joints en `openxr_fb_body_tracking_extension.cpp`). Para PICO 4 Ultra (runtime `XR_BD_body_tracking`) la GDExtension propia puede volcar los joints al mismo `XRBodyTracker`/`XRBodyModifier3D` en vez de exponer un singleton con formato propio; así Sensor Lab y cualquier avatar usan el mismo camino en ambos visores.

---

## 7. Tabla 5 — Plumbing Android / archivos / config

| Punto | Estado actual | Quest 3 | visionOS |
|---|---|---|---|
| `SpatialAndroidSurfaceBridge.kt` (WebView, MediaPlayer, PDF → `OpenXRCompositionLayerQuad`) | addon Kotlin | **Funciona igual** (README declara PICO 4 Ultra / Meta Quest; sin imports PICO) | ❌ |
| `addons/maplibre_native_godot` | binario Android arm64 release presente | **Funciona** | ❌ |
| `stt_client.gd` Tier 1 (Sherpa-ONNX) vía `SpatialAndroidSurfaceBridge.transcribePcm16` | bridge Android/PICO | Funciona en Quest si se empaqueta el AAR/modelos; validar ruta de modelos | Solo Tier red/cloud |
| Rutas `"/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/..."` | 12 ocurrencias en 7 archivos (`spatial_settings_manager.gd`, `cloud_spatial_api_client.gd`, `agent_orchestrator_bridge.gd`, `stt_client.gd`, `live_model_manager.gd`, `pico_ondevice_ai_manager.gd`, `sensor_lab_panel_3d.gd`) | **Rompen en Quest** (package `com.spatialworkspace.quest`) → derivar de `OS.get_user_data_dir()` | No existe |
| Firma de APK / CI | `build-xr.yml` inyecta `pvr.*` y `SPATIAL_DATA` en manifest compartido | Sacar esa inyección del build Quest; preset Meta corregido (ver sección 9) | Preset visionOS 4.8 (ver sección 10) |

---

## 8. Extras de Meta que no existen en PICO (aprovechables en el port)

| Feature | Clase / setting Godot (vendors 5.2.0) | Uso en el proyecto |
|---|---|---|
| **Passthrough filtros/LUT** | `OpenXRFbPassthroughExtension`: `is_passthrough_supported()`, `has_passthrough_capability()`, `has_color_passthrough_capability()`, `has_layer_depth_passthrough_capability()`, `is_passthrough_started()`, `is_passthrough_preferred()`, `set_texture_opacity_factor()`, `set_edge_color()`, filtros (`set_color_map`, `set_mono_map`, `set_brightness_contrast_saturation`, `set_color_lut`, `set_interpolated_color_lut`, `set_passthrough_filter`, `get_current_passthrough_filter`), `get_max_color_lut_resolution()`; señales `openxr_fb_passthrough_state_changed`, `openxr_fb_passthrough_stopped`, `openxr_fb_projected_passthrough_layer_created`. Setting `xr/openxr/extensions/meta/passthrough=true` | Arranca solo al poner `ALPHA_BLEND`; sirve para `system_bars.gd` (MR/VR) y para el look del workspace |
| **Passthrough proyectado** | Nodo `OpenXRFbPassthroughGeometry` (hijo de `XROrigin3D`, prop `mesh`, `enable_hole_punch`) | Portales/ventanas recortadas sobre geometría |
| **Boundary visibility** | `OpenXRMetaBoundaryVisibilityExtension.set_boundary_visible()` / `is_boundary_visible`; setting `meta/boundary_visibility` | Ocultar boundary en MR |
| **Application Space Warp** | `xr/openxr/extensions/meta/application_space_warp` (setting, sin API GDScript) | Rendir a mitad de FPS en Quest 3/3S (también existe en PICO) |
| **Color Space** | `OpenXRFbColorSpaceExtension`; Godot solo renderiza **Rec.709** (usar ese) | Default |
| **Dynamic Resolution** | `OpenXRMetaRecommendedLayerResolutionExtension` (activo por defecto) | Ayuda de performance |
| **Composition layers** | Extensions Meta sobre `OpenXRCompositionLayer`: secure content (`external_output`: display/exclude/replace), filter settings (supersampling/sharpening normal/quality/auto), alpha blend, depth test, image layout | Mejorar `SpatialAndroidSurfaceBridge` / paneles |
| **Hybrid app** | `OpenXRHybridApp.is_hybrid_app()`, `get_mode()`, `switch_mode(HYBRID_MODE_SPATIAL/PANEL, data)`, `get_launch_data()`; setting `xr/hybrid_app/*` | Alternar workspace 3D ↔ panel 2D; normalmente reinicia la app y pasa estado por string JSON |
| **Hand mesh / capsules / aim** | `OpenXRFbHandTrackingMesh` + `XRHandModifier3D`; `OpenXRFbHandTrackingCapsulesExtension`; `OpenXRFbHandTrackingAimExtension` | Reemplazar/mejorar `hand_visuals.gd` y el pinch |
| **Manos + mandos simultáneos** | `OpenXRMetaSimultaneousHandsAndControllersExtension` | `XRCapabilities` |
| **Meta VR Glasses** | Misma plataforma/SDK; input principal ojos+manos, sin mandos por defecto; FOV 70°×66°, 37 PPD, 12 GB, Reality Elite, 2412×2288/ojo, 120 Hz, color passthrough 26 PPD con depth sensing, Android 14; PCA soportada (máx 1280×1280) | Target futuro (el plugin 5.2.0 aún no tiene opción `vrglasses` en `supportedDevices`; agregar a mano en manifest si se apunta) |

**OJO — features que también están OOTB en PICO 4 Ultra** (inventario Khronos): `XR_FB_passthrough` y `XR_FB_space_warp` figuran como soportadas por el runtime PICO 4 Ultra. Es decir, las clases de vendors Meta para passthrough (filtros, LUT, geometría proyectada, loading screen) y Space Warp pueden usarse también en PICO 4 sin código propio; el propio wizard de vendors recomienda activar `xr/openxr/extensions/meta/passthrough` para proyectos Pico MR.

---

## 9. Requisitos de publicación Meta verificados en doc oficial (dic-2026)

### 9.1 Manifest para release (VRC.Quest.Packaging.1 / public manifest)

| Requisito | Estado del proyecto (preset Meta) | Acción |
|---|---|---|
| `minSdkVersion`: recomendado **32**, aceptado **29–34** | `gradle_build/min_sdk=24` ❌ | `min_sdk=32` |
| `targetSdkVersion`: recomendado **34**, aceptado **34** (34–37 solo apps 2D); apps creadas antes del 15-ene-2027 pueden conservar el que ya usan | `gradle_build/target_sdk=35` ❌ para app nueva | `target_sdk=34` |
| `compileSdkVersion` ≥ targetSdk | Gradle template compileSdk 36 ✔ | OK |
| `installLocation=auto` | ✔ | OK |
| `<uses-feature android:name="android.hardware.vr.headtracking" android:required="true" android:version="1"/>` (inmersivas) | El manifest del AAR Meta lo trae con `required="false"`; el export plugin solo lo fuerza a true si `boundary_mode=Disabled` | Añadir override `tools:node="replace"` `required="true"` en el manifest de la app si el validador lo exige |
| `android:label` nombre único | `package/name="Spatial Workspace Quest"` ✔ | OK |
| `android:debuggable=false` (release) | Hoy CI exporta debug ❌ | `--export-release` + keystore release |
| Activity launcher: `MAIN` + `<category android:name="com.oculus.intent.category.VR"/>` + `org.khronos.openxr.intent.category.IMMERSIVE_HMD` | Lo agrega automáticamente el export plugin Meta ✔ | OK |
| Activity launcher: `android:excludeFromRecents="true"` | `main.tscn` manifest base tiene `false`; opción Godot `package/exclude_from_recents` (default `false`) | Setear `package/exclude_from_recents=true` en el preset Quest |
| `com.oculus.supportedDevices` canonical (`quest2|questpro|quest3|quest3s|vrglasses`) | Lo agrega el export plugin según `meta_xr_features/quest_*_support` (`quest_3_support` → `quest3|quest3s`); no hay switch para `vrglasses` | OK para Quest 3/3S; para VR Glasses parchear manifest |
| Firma APK v2, 64-bit ARM64, APK ≤ 1 GB, OBB ≤ 4 GB | arm64 ✔; firma debug ❌; APK 87 MB ✔ | Release keystore v2+ |
| No meter permisos/metadatos PICO en el APK Quest (`pvr.*`, `com.picovr.permission.SPATIAL_DATA`, `CAMERA` inyectado) | ❌ hoy el manifest compartido los tiene | Limpiar `android/build` y dejar que cada export plugin agregue lo suyo |

### 9.2 Permisos que requieren justificación en revisión (doc `permissions-review-required`)

- `CAMERA` (ej.: WebcamTexture en Unity), `HEADSET_CAMERA` (ej.: identificar objetos), `RECORD_AUDIO` (VOIP/features de micrófono), `MODIFY_AUDIO_SETTINGS` ("apps should not change OS-level volume settings"; controles de volumen propios no lo necesitan), `POST_NOTIFICATIONS`, `READ_PHONE_STATE`, `ACCESS_MEDIA_LOCATION`, `BLUETOOTH_*`, `MANAGE_EXTERNAL_STORAGE`, `READ_EXTERNAL_STORAGE`, `READ_MEDIA_*`, `WRITE_EXTERNAL_STORAGE`, `AVATAR_CAMERA`, `WAKE_LOCK`, etc.
- El preset Meta actual declara `permissions/modify_audio_settings=true` → **quitarlo** salvo justificación; `record_audio` se mantiene solo si el asistente de voz lo usa (justificar).

### 9.3 Config del preset Meta (opciones reales del export plugin, `meta_export_plugin.cpp`)

- `meta_xr_features/hand_tracking` y `meta_xr_features/passthrough`: enum `Optional:1, Required:2`. Hoy `hand_tracking=1`, `passthrough=true` (interpretado como 1). El `meta_export_plugin` además escribe `com.oculus.handtracking.frequency` (`hand_tracking_frequency`: `Low:0, High:1`) y `com.oculus.handtracking.version=V2.0` si `xr/openxr/extensions/hand_tracking=true`.
- `meta_xr_features/body_tracking`, `eye_tracking`, `face_tracking`: `Optional:1, Required:2`; requieren `xr/openxr/extensions/meta/body_tracking` etc.
- `meta_xr_features/render_model`: `Optional:1, Required:2` (permiso `RENDER_MODEL`).
- `meta_xr_features/boundary_mode`: `Enabled:0, Disabled:1`.
- `meta_xr_features/instant_splash_screen` (bool), `use_overlay_keyboard`, `use_experimental_features`.
- `meta_xr_features/quest_1_support`, `quest_2_support`, `quest_3_support` (agrega quest3+quest3s), `quest_pro_support`.
- `permissions/camera=true` → agrega `horizonos.permission.HEADSET_CAMERA` + `android.hardware.camera2.any required=false` (y en runtime pedir el permiso).
- Settings de proyecto que habilitan extensiones: `xr/openxr/extensions/hand_tracking`, `xr/openxr/extensions/meta/passthrough`, `.../scene_api`, `.../anchor_api`, `.../anchor_sharing`, `.../environment_depth`, `.../body_tracking`, `.../render_model`, `.../colocation_discovery`, `.../boundary_visibility`, `xr/openxr/extensions/spatial_entity/enabled`.

### 9.4 Test / Early Access / updates

- Canales **ALPHA / BETA / RC** privados (invitación, 200 por defecto, hasta 2.500 en configuración del canal; builds deben cumplir requisitos de release incluso en alpha). **Production** requiere revisión (1–2 semanas). Updates de binario en Production se despliegan al subir con `versionCode` mayor (re-revisión ocasional); metadata sí requiere revisión.
- **Early Access** (doc actualizada 2026-12-10): etiqueta para apps nuevas publicadas en Store; debe elegirse en el **primer** submit; no se puede pasar a Pre-order/Coming Soon; al desactivarla no se puede reactivar; al desactivarla la app pasa a "newly released".

---

## 10. visionOS con Godot 4.8 (documentación oficial + fuente del módulo)

### 10.1 Qué trae Godot 4.8 (dic-2026)

- **Soporte XR nativo para Apple Vision Pro** (M2 y M5) vía módulo `modules/visionos_xr`: render inmersivo con **CompositorServices**, **hand tracking** (ARKit) y **spatial controllers** (ARKit + GCController). Interfaz `XRServer.find_interface("visionOS")`.
- **Renderer**: solo **Mobile** y driver **Metal** (Forward+ hace fallback silencioso a Mobile). **C# no soportado en visionOS**.
- **Modos de export (`application/app_role`)**: `Window` (2D plana, default) o `Immersive` (XR). `application/immersion_style`: `Full` (0), `Mixed` (1, default del export plugin), `Progressive` (2). `application/min_visionos_version`, `application/app_store_team_id`, `application/export_method_release`, `application/export_project_only`, `icons/*`, `shader_baker/enabled`, `privacy/hand_tracking_usage_description` → `NSHandsTrackingUsageDescription`, `privacy/accessory_tracking_usage_description` → `NSAccessoryTrackingUsageDescription`, `modules/camera` (agrega CameraServer), `entitlements/additional`, `capabilities/additional`, `privacy/*`.
- **Settings de proyecto**: `xr/visionos/enable_hand_tracking`, `xr/visionos/enable_controller_tracking`, `xr/visionos/persistent_system_overlays` (automatic/visible/hidden), `xr/visionos/upper_limb_visibility` (automatic/visible/hidden).
- **Trackers**: `/user/hand_tracker/left|right` (hand tracking 26 joints), `"left_hand"`/`"right_hand"` (spatial events + PSVR2 Sense/gamepads), `/user/eyes_ext` (ray de selección ocular, pose `"default"`, solo al iniciar pinch).
- **Input**: spatial events (mirar + pinchar/arrastrar), PSVR2 Sense controllers (botones, sticks, **hápticos** vía `trigger_haptic_pulse`), gamepads Bluetooth, teclado/clásico.
- **Render/immersión**:
  - `Mixed`: contenido compuesto en alpha premultiplicado sobre passthrough. Fondo transparente real solo con `Color(0,0,0,0)`; cualquier otro color se ve aditivo aunque alpha=0. Con sky/color de fondo hay que escribir depth (quad full-screen con `depth_draw_always`, `DEPTH_BIAS 0.00000001`; docs dan el shader) o los bordes salen en bloques.
  - `Full`/`Progressive`: fondo opaco + boundary de 1.5 m alrededor del jugador; el usuario controla el nivel con Digital Crown en Progressive.
  - **Depth re-projection**: escribir depth en opacos, no en transparentes (los transparentes sobre passthrough pueden descartarse si ningún layer escribe depth).
  - **Near plane ≥ 0.1 m** en `XRCamera3D` (ajustar por world scale; la cámara actual del viewport debe ser la XRCamera3D) o no renderiza.
  - **Kill a los 2 s** si se congela el render thread compilando shaders (solo standalone, no bajo Xcode) → precargar shaders/materiales en la primera escena; `shader_baker/enabled=true` compila/embebe shaders al exportar.
  - **Play area**: solo `ROOMSCALE`.
- **No expuesto por el módulo `visionos_xr` de Godot 4.8**: planos, scene reconstruction/malla, room tracking, world anchors, body tracking, face tracking, cámara (CameraServer es para iOS-style; la cámara principal de visionOS requiere entitlement enterprise y `ARKit.CameraFrameProvider` en Swift). `get_supported_environment_blend_modes()` no está implementado para blend modes tipo OpenXR.
- **ARKit nativo en visionOS (fuera de Godot, para futuros plugins Swift/ObjC++)**: `WorldTrackingProvider`, `HandTrackingProvider`, `PlaneDetectionProvider`, `SceneReconstructionProvider`, `RoomTrackingProvider`, `ImageTrackingProvider`, `ObjectTrackingProvider`, `AccessoryTrackingProvider`, `CameraFrameProvider` (cámara principal solo con entitlement `com.apple.developer.arkit.main-camera-access.allow`, enterprise).
- **GodotRealityKit (Apple, plugin oficial para Godot)**: renderiza con RealityKit y agrega **ventanas volumétricas** (shared space junto a otras apps), inmersión, hand tracking, spatial controllers y spatial gestures; alternativa a CompositorServices cuando se quiere volumen en vez de espacio inmersivo. **PHASE** plugin para audio espacial nativo.

### 10.2 Brechas del repo para visionOS (verificadas en código)

| # | Punto | Estado actual en el repo | Acción |
|---|---|---|---|
| V1 | Interfaz XR | `xr_session_controller.gd` busca `"RealityKit"` y `"OpenXR"`; nunca `"visionOS"` | `XRServer.find_interface("visionOS")` + `Runtime.VISIONOS` |
| V2 | Init de sesión | `initialize()` + `use_xr=true` | Agregar `use_hdr_2d=true`, `vrs_mode=Viewport.VRS_XR`; solo Mobile/Metal; export `app_role=Immersive` |
| V3 | Project settings | No existen `xr/visionos/enable_hand_tracking` ni `enable_controller_tracking` | Agregarlos (`enable_hand_tracking=true`, `enable_controller_tracking=true` si se usan PSVR2/gamepads) |
| V4 | Passthrough | `set_passthrough()` usa `environment_blend_mode` | En visionOS mapear a `interface.immersion_style = MIXED/FULL`; `system_bars.gd` botón MR/VR |
| V5 | Fondo | `main.tscn` `background_color = Color(0.05, 0.06, 0.08, 1)` | En Mixed usar `Color(0,0,0,0)` exacto; en Full agregar quad depth-writer si hay sky |
| V6 | Cámara | `XRCamera3D.near` default (=0.05) | `near >= 0.1` (por world scale) |
| V7 | Shaders | Sin precarga | Precargar shaders/materiales en la primera escena (o `shader_baker/enabled`); probar standalone sin Xcode |
| V8 | Grip | `_read_grip()` lee `grip`/`grip_click`; el pinch espacial invalida `grip`/`palm` | Sintetizar grip por puño/pinch desde los joints (`hand_pose_engine.gd` ya detecta fist/curl) |
| V9 | Trigger | `_read_trigger()` ya acepta `trigger_click` ✅ | Pinch espacial activa controles sin cambios |
| V10 | Rayo | `_raw_aim_ray()`/`get_aim_origin/direction` usan pose de mano/controlador | Soportar tracker `/user/eyes_ext` pose `"default"` cuando exista (rayo válido solo al iniciar pinch; no hay mirada continua); `controller_pointer.gd` ya consume `get_aim_origin/direction` |
| V11 | Hápticos | `pulse_haptic()` genérico | En visionOS solo funciona con PSVR2/spatial controllers; no-op con spatial events |
| V12 | Sensorial | `PicoSpatialMeshManager`, `SpatialEnvironment`, `PicoOnDeviceAiManager`, Sensor Lab | No-op / demo / tests deshabilitados en visionOS (sin malla, planos, anclas, profundidad, cámara, body) |
| V13 | Android | Kotlin bridge, `JavaClassWrapper`, `/storage/emulated/0/...`, MapLibre Android | Gatear con `OS.get_name()=="Android"`/`OS.has_feature("android")`; en visionOS STT/IA solo por red y `user://` |
| V14 | Preset/CI | Preset `Apple Vision Pro` con claves muertas (`xr/realitykit`, `capabilities/*`); CI fabrica `visionos.zip` renombrando `ios.zip`; requiere macOS + Xcode 26 + SDK visionOS 26 | Migrar a Godot 4.8: `platform="visionOS"`, `application/app_role=Immersive`, `application/immersion_style`, `privacy/hand_tracking_usage_description`, `privacy/accessory_tracking_usage_description`, quitar claves muertas y hack de CI |

> Nota: la guía vieja `CROSS-PLATFORM-GODOT-XR-GUIDE.md` decía que `/user/eyes_ext` no existía en visionOS; el módulo 4.8 **sí** registra `/user/eyes_ext`, pero solo como rayo de selección en el instante del pinch (no mirada continua). Y `pinch` → `trigger_click` ya encaja con `_read_trigger()`.

---

## 11. Arquitectura objetivo ("que quede pipí cucú")

No duplicar escenas ni lógica. Mantener la API pública de `SpatialXRManager` y meter la variación de plataforma detrás de **capacidades + backends** que emiten los contratos de la sección 2.

```text
scripts/xr/platform/
  xr_capabilities.gd          # runtime, device_family, passthrough_mode, has_scene_mesh,
                              # has_env_depth, has_camera, has_body, has_eye_ray, has_immersive_style...
  spatial_backend.gd          # interfaz estilo OpenXRBdSpatialSensingExtension
  pico_spatial_backend.gd     # Engine.get_singleton("OpenXRBdSpatialSensingExtension")
  meta_scene_backend.gd       # OpenXRFbSceneManager + OpenXRFbSpatialEntity + OpenXRMetaSpatialEntityMeshExtension
  null_spatial_backend.gd     # visionOS / desktop (demo)
  camera_backend.gd           # contrato frame_data
  pico_camera_backend.gd      # OpenXRBdCameraImageExtension
  meta_camera_backend.gd      # MetaCameraBridge (Kotlin Camera2)
  depth_backend.gd            # PICO: NPU Depth Anything | Meta: OpenXRMetaEnvironmentDepthExtension | Null
  body_backend.gd             # PICO: OpenXRBdBodyTrackingExtension | Meta: OpenXRFbBodyTrackingExtension/XRBodyTracker
  visionos_input_adapter.gd   # pinch→grip sintético, /user/eyes_ext, immersion_style
```

Reglas:

1. **Un solo contrato de datos**: `meta_scene_backend.gd` traduce `OpenXRFbSpatialEntity` → `block_data` / `entity_data` de la sección 2. Con eso `SpatialEnvironment` y `PicoSpatialMeshManager` (renombrado `SpatialMeshManager`) no cambian sus consumidores.
2. **Elegir adapter por `XRCapabilities`**, nunca por strings de visor en la UI.
3. **Managers actuales pasan a fachadas**: `PicoOnDeviceAiManager` → `OnDeviceAiManager` con `_camera_backend` + `_depth_backend` + `_inference_backend`; `PicoSpatialMeshManager` → `SpatialMeshManager` con `_spatial_backend`.
4. **Fallback explícito** (`demo_mode` / "no soportado") para visionOS y Desktop.

### Mapeo de nombres propuesto

| Hoy (PICO) | Genérico | Backend PICO | Backend Meta | Backend visionOS |
|---|---|---|---|---|
| `PicoSpatialMeshManager` | `SpatialMeshManager` | `OpenXRBdSpatialSensingExtension` | `OpenXRFbSceneManager` / `OpenXRFbSpatialEntity` | demo |
| `PicoOnDeviceAiManager` | `OnDeviceAiManager` | `OpenXRBdCameraImageExtension` + `OpenXRPicoSecureMrExtension` | `MetaCameraBridge` (Camera2) + `OpenXRMetaEnvironmentDepthExtension` + inferencia NNAPI/LAN | LAN/demo |
| `OpenXRBdBodyTrackingExtension` | `BodyTrackingBackend` | idem | `OpenXRFbBodyTrackingExtension` / `XRBodyTracker` | null |
| `OpenXRPlaneTracker` (`_add_plane`) | `SpatialSurfaceBackend` | plane provider PICO | scene anchors 2D de Meta | demo |
| — | `VisionOSInputAdapter` | — | — | `immersion_style`, `/user/eyes_ext`, grip sintético |

---

## 12. Gaps sin equivalente (decisiones)

| Gap | Plataforma | Decisión recomendada |
|---|---|---|
| SecureMR / tensores NPU con `.serialized.bin` | Quest | No portar QNN directo: Environment Depth para profundidad; LiteRT/ONNX Runtime NNAPI o LAN/cloud para YOLO. Mantener `tensor_readback_ready` como interfaz para reutilizar `_handle_tensor` |
| Malla 3D en streaming por bloques con LOD / escena semántica 3D | Quest | Sin equivalente EXT: la malla de Meta es por captura de sala (Global Mesh vía `OpenXRFbSceneManager` + `OpenXRMetaSpatialEntityMeshExtension`) + Environment Depth para oclusión dinámica. El "quick scan" pasa a "scene capture". Los planos 2D y anclas NO son gap: ya son OOTB con la API EXT de Godot en ambos visores |
| Depth sensor | Quest 3S / Quest 2 / Pro | Environment Depth: Quest 3 tiene sensor de profundidad; el 3S no lo tiene según la tabla oficial de dispositivos (aunque el runtime liste la extensión, verificar en dispositivo): oclusión por malla de escena o sin oclusión |
| Intrínsecos/extrínsecos de cámara | Quest | El feed crudo es OOTB con `CameraServer`/`CameraFeed` (NDK Camera2); focal/principal point/pose no están en `CameraFeed` → obtenerlos con Camera2 (puente Kotlin) o estimar/calibrar; validar 2 cámaras izq/der y el bug #114468 al cambiar de feed |
| Cámara RGB | visionOS | No disponible en Godot 4.8 ni para apps normales de App Store (solo enterprise ARKit `main-camera-access`); features de cámara/VLM-con-imagen deshabilitadas o vía companion |
| Malla / planos / anclas / profundidad | visionOS | No expuesto por `modules/visionos_xr`: workspace fijo al origen + demo room; opción futura plugin Swift/ObjC++ con `SceneReconstructionProvider`/`PlaneDetectionProvider`/`WorldTrackingProvider` |
| Body tracking | visionOS | No expuesto; deshabilitar test (ARKit `BodyTrackingProvider` requeriría plugin nativo) |
| Hápticos en manos | visionOS | Solo PSVR2 Sense/spatial controllers; no-op en pinch espacial |
| Eye tracking continuo | visionOS | No hay: `/user/eyes_ext` solo se actualiza al iniciar pinch (ray de selección), no hover por mirada |
| Superficies Android / Kotlin / MapLibre | visionOS | Deshabilitar por `OS.get_name()`; vistas nativas o web si se necesita |
| `camara_source`/`HEADSET_CAMERA` en revisión | Quest | Justificar uso (identificación de objetos) y declarar solo los permisos usados (sin `CAMERA` si no hace falta, sin `MODIFY_AUDIO_SETTINGS`); quitar `CAMERA`/`SPATIAL_DATA`/`pvr.*` del build Quest |

---

## 13. Orden de implementación sugerido

1. **Capabilities + contrato de datos** (`xr_capabilities.gd`, interfaces de backend) y managers a fachadas.
2. **Meta Scene Backend** (`OpenXRFbSceneManager` + `OpenXRFbSpatialEntity` + `OpenXRMetaSpatialEntityMeshExtension`): traducir a `block_data`/`entity_data`; probar Sensor Lab (mesh, planes, anchors).
3. **Meta Depth Backend** (`OpenXRMetaEnvironmentDepthExtension` + nodo `OpenXRMetaEnvironmentDepth`): reemplaza Depth Anything; conectar a `depth_map_ready` y oclusión (solo Quest 3).
4. **Meta Camera Bridge** (Kotlin Camera2, resolución fija probada, YUV420→RGBA, vendor tags, permisos) con el contrato `frame_data`; test camera/stereo + keyframes.
5. **Meta Body Backend** (`OpenXRFbBodyTrackingExtension` + `XRBodyTracker`/`XRBodyModifier3D`) con mapeo de joints para el canvas del Sensor Lab.
6. **Inferencia**: YOLO vía LiteRT/ONNX NNAPI o dejar LAN/cloud; medir latencia en Quest 3.
7. **Preset Meta + CI**: `min_sdk=32`, `target_sdk=34`, `package/exclude_from_recents=true`, `meta_xr_features` corregidos, `permissions/camera=true` solo si hay bridge de cámara, quitar `modify_audio_settings`, limpiar manifest PICO del build Quest, `version/code`, `--export-release` con keystore release, compilar GDExtension PICO en `template_release` (si se mantiene).
8. **visionOS (Godot 4.8, macOS + Xcode)**: `"visionOS"` + `Runtime.VISIONOS`, `use_hdr_2d` + VRS, `app_role=Immersive`, `immersion_style`, `Color(0,0,0,0)` en Mixed, `near>=0.1`, preload de shaders / shader baker, settings `xr/visionos/*`, usage descriptions, mapeo pinch→`trigger_click` (ya funciona) + grip sintético + `/user/eyes_ext`; todo lo sensorial a fallback.

---

## 14. Fuentes

**Meta Horizon / Godot OpenXR Vendors 5.2.0**
- Manual Meta: <https://godotvr.github.io/godot_openxr_vendors/manual/meta/index.html> — `scene_manager.html`, `environment_depth.html`, `hand_tracking.html`, `passthrough.html`, `spatial_anchors.html`, `application_space_warp.html`, `color_space.html`, `composition_layers.html`, `dynamic_resolution.html`; `manual/body_tracking.html`, `manual/hybrid_apps.html`.
- API (XML en repo `GodotVR/godot_openxr_vendors@master/doc_classes/`): `OpenXRFbSceneManager`, `OpenXRFbSpatialEntity`, `OpenXRFbSpatialAnchorManager`, `OpenXRMetaEnvironmentDepth`, `OpenXRMetaEnvironmentDepthExtension`, `OpenXRFbBodyTrackingExtension`, `OpenXRFbHandTrackingAimExtension`, `OpenXRMetaSimultaneousHandsAndControllersExtension`, `OpenXRMetaSpatialEntityMeshExtension`, `OpenXRFbPassthroughExtension`, `OpenXRHybridApp`, `OpenXRFbSceneExtension`.
- Export plugin (código): `plugin/src/main/cpp/export/meta_export_plugin.cpp`, `plugin/src/meta/AndroidManifest.xml`, `plugin/src/main/AndroidManifest.xml`.
- Meta Developer Center (llms.txt, dic-2026): `resources/mr-overview.md`, `resources/compare-devices.md`, `documentation/native/android/pca-native-overview`, `resources/publish-mobile-manifest.md`, `resources/vrc-quest-packaging-1.md`, `resources/permissions-review-required.md`, `resources/early-access.md`, `resources/publish-content-updating.md`, `resources/publish-release-channels/`, `resources/publish-submit.md`.
- Android manifest/signing: `resources/publish-mobile-manifest.md` (min/target SDK, headtracking feature, `com.oculus.intent.category.VR`, `excludeFromRecents`, `supportedDevices`), `resources/publish-mobile-app-signing.md` (v2).

**Godot 4.8 visionOS**
- Blog oficial "Godot for Apple Vision Pro" (1-dic-2026): <https://godotengine.org/article/godot-apple-vision-pro/>.
- Docs: <https://docs.godotengine.org/en/4.8/tutorials/xr/visionos_intro.html>, `class_visionosxrinterface.html`, `tutorials/export/exporting_for_visionos.html`, `class_editorexportplatformvisionos.html`.
- Código fuente `godotengine/godot@4.8-stable`: `modules/visionos_xr/{visionos_xr_interface,visionos_hand_tracking,visionos_controller_tracking,visionos_spatial_events}.{h,mm}`, `platform/visionos/export/export_plugin.cpp`.
- Apple: ARKit in visionOS (<https://developer.apple.com/documentation/arkit/arkit-in-visionos>), `CameraFrameProvider` + entitlement `com.apple.developer.arkit.main-camera-access.allow`, GodotRealityKit plugin (<https://github.com/apple/plugins-for-godot/tree/main/godotrealitykit>), PHASE plugin.

**Godot core + inventario de extensiones por runtime (v3)**
- Khronos OpenXR-Inventory, runtimes `meta_quest_3_mobile.json` (Horizon OS 205.206.0), `meta_quest_3s_mobile.json`, `bytedance_pico_4_ultra.json`, `android_xr.json`: <https://github.com/KhronosGroup/OpenXR-Inventory/tree/main/runtimes> y tabla <https://github.khronos.org/OpenXR-Inventory/runtime_extension_support.html>.
- Godot `4.7.2-stable` / `4.8-stable` (código): `modules/openxr/extensions/spatial_entities/*` (`openxr_spatial_entity_extension.cpp`, `openxr_spatial_plane_tracking.cpp`, `openxr_spatial_anchor.cpp`, `openxr_spatial_marker_tracking.cpp`), `modules/camera/{camera_android.cpp,register_types.cpp,config.py}`, `modules/visionos_xr/*`, `platform/android/export/export_plugin.cpp`.
- Docs Godot 4.8: `tutorials/xr/openxr_spatial_entities.html`, `classes/class_cameraserver.html`, `class_camerafeed.html`, `tutorials/xr/openxr_body_tracking.html`, `tutorials/xr/visionos_intro.html`, `classes/class_visionosxrinterface.html`.
- Issues Godot: #106094 (CameraFeed Android, mayo 2025), #114468 (CameraFeed en Quest 3, bug al cambiar de feed).
- `godot_openxr_vendors` master/5.2.0/5.2.1: `plugin/src/main/cpp/export/{meta_export_plugin.cpp,pico_export_plugin.cpp}`, `plugin/src/main/cpp/extensions/openxr_fb_body_tracking_extension.cpp`, `plugin/src/main/cpp/extensions/openxr_fb_scene_extension.cpp`, `plugin/src/main/cpp/extensions/openxr_meta_environment_depth_extension.cpp`, `plugin/src/pico/AndroidManifest.xml`.

**Repo**
- `godot-spatial-workspace/addons/pico_openxr_spatial/src/*`, `godot-spatial-workspace/scripts/xr/*.gd`, `scripts/ui/sensor_lab_panel_3d.gd`, `scripts/ui/system_bars.gd`, `scenes/main.tscn`, `project.godot`, `export_presets.cfg`, `.github/workflows/build-xr.yml`, `docs/CROSS-PLATFORM-GODOT-XR-GUIDE.md`.

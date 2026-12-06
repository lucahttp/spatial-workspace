# Paridad 1:1 PICO Unity/Native OpenXR → Godot 4 (y Ruta SpatialML / OpenCV / YOLO)

Guía técnica verificada contra el inventario oficial de Khronos ([`bytedance_pico_4_ultra.json`](https://raw.githubusercontent.com/KhronosGroup/OpenXR-Inventory/main/runtimes/bytedance_pico_4_ultra.json), `bytedance_project_swan.json`), las especificaciones `XR_BD_*` de `KhronosGroup/OpenXR-Docs` / `openxr.h` (`release-1.1.63`), los ejemplos oficiales [`Pico-Developer/SpatialML-Samples`](https://github.com/Pico-Developer/SpatialML-Samples), [`godot@4.7.2-stable`](https://github.com/godotengine/godot/tree/4.7.2-stable) y [`godot_openxr_vendors@5.2.0-stable`](https://github.com/GodotVR/godot_openxr_vendors/tree/5.2.0-stable).

---

## 1. Respuesta directa: ¿El Scene Mesh sale de dentro de la app sin pre-escanear?

**Sí.** PICO expone **dos** sistemas separados en OpenXR (equivalentes a los docs de Unity OpenXR y Unreal que compartiste):

| Sistema | Extensión OpenXR (`XR_BD_*`) | ¿Requiere salir al asistente Room Capture? | Cómo funciona |
|---|---|---|---|
| **Spatial Mesh (en vivo)** | `XR_BD_spatial_sensing` + **`XR_BD_spatial_mesh`** | **No (100% dentro de tu app)** | Reconstruye una malla triangular 3D en tiempo real (~5 m alrededor del visor con cámaras + iToF). Configurable en LOD (`COARSE` / `MEDIUM` / `FINE`) y etiquetas semánticas (`28` clases en `XrSemanticLabelBD`). Puedes congelarla/cachearla con `stop_spatial_mesh()` + `keep_out_of_range_blocks`. |
| **Scene Capture (Room Capture)** | `XR_BD_spatial_sensing` + **`XR_BD_spatial_scene`** | **Sí** (opcional, lanza UI del sistema) | Pausa o pasa temporalmente a la app del sistema (`xrCaptureSceneAsyncBD`) para calibrar manualmente paredes, piso, techo, ventanas, puertas y muebles como cajas 3D/planos semánticos guardados. |

Nuestro addon nativo [addons/pico_openxr_spatial](file:///C:/Users/lucas/spatial-workspace/godot-spatial-workspace/addons/pico_openxr_spatial/README.md) soporta **ambos** (plus `XR_BD_spatial_plane`) y arranca por defecto el **Spatial Mesh en vivo dentro de la app** vía [pico_spatial_mesh_manager.gd](file:///C:/Users/lucas/spatial-workspace/godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd).

---

## 2. Paridad 1:1 PICO Unity OpenXR SDK / Native SDK → Godot 4.7.2

Todas las capacidades expuestas en [`developer.picoxr.com/document/unity-openxr/`](https://developer.picoxr.com/document/unity-openxr/) y [`developer.picoxr.com/document/native/`](https://developer.picoxr.com/document/native/) mapeadas contra lo que existe hoy en el runtime del PICO 4 Ultra (`conformance_submission: 39` + PICO OS >= `5.15.0`):

| Categoría | Feature Unity OpenXR / PICO Native | Extensión OpenXR en PICO 4 Ultra | Estado en Godot 4.7.2 + repo | Notas técnicas / gaps |
|---|---|---|---|---|
| **Sense Pack: Mesh** | Spatial Mesh (`XRMeshSubsystem` / LOD / Semantics) | `XR_BD_spatial_sensing`, `XR_BD_spatial_mesh`, `XR_EXT_future`, `XR_BD_future_progress` | **Implementado ahora (C++ GDExtension)** en `OpenXRBdSpatialSensingExtension` + `PicoSpatialMeshManager` | Triángulos OpenXR llegan CCW → se invierte winding a CW para Godot, se calculan normales y se codifica etiqueta semántica en `ARRAY_COLOR.r` (`label / 255.0`). Requiere `SPATIAL_DATA`. |
| **Sense Pack: Scene Capture** | Scene Capture (`PXR_MixedReality` / `xrCaptureSceneAsyncBD`) | `XR_BD_spatial_scene` | **Implementado ahora** en `OpenXRBdSpatialSensingExtension` | `request_scene_capture()` + `request_scene_query()` devuelven `LOCATION`, `SEMANTIC`, `BOUNDING_BOX_3D`, `BOUNDING_BOX_2D`, `POLYGON`, `TRIANGLE_MESH`, `SPHERE`. |
| **Sense Pack: Planes** | Plane Detection (`ARPlaneManager` / orientaciones) | `XR_EXT_spatial_entity` + `XR_EXT_spatial_plane_tracking` **y** `XR_BD_spatial_plane` | **Ambos**: Godot 4.7 core (`OpenXRPlaneTracker` en `SpatialEnvironment`) + wrapper directo `XR_BD_spatial_plane` | Filtro por orientación (`HORIZONTAL_UPWARD`, `HORIZONTAL_DOWNWARD`, `VERTICAL`, `ARBITRARY`). |
| **Sense Pack: Anchors & Sharing** | Spatial Anchor + Shared Spatial Anchor | `XR_EXT_spatial_anchor` + `XR_EXT_spatial_persistence*` **y** `XR_BD_spatial_anchor` + `XR_BD_spatial_anchor_sharing` | Core Khronos ya activo en [project.godot](file:///C:/Users/lucas/spatial-workspace/godot-spatial-workspace/project.godot); sharing BD queda para Fase 2 | Khronos anchors locales/persistentes funcionan en Godot 4.7 sin código C++ extra. Sharing cloud PICO requiere `XR_BD_spatial_anchor_sharing`. |
| **Passthrough** | VST / Underlay / Blend | `ALPHA_BLEND` (`env_blend_mode`), `XR_FB_passthrough`, `XR_FB_triangle_mesh` | **Core**: `ALPHA_BLEND` + `viewport.transparent_bg` ya en `xr_manager.gd`; FB Passthrough disponible en `godot_openxr_vendors` 5.2.0 | En PICO 4 Ultra usar `ALPHA_BLEND` + `Color(0,0,0,0)`. Evitar HDR 2D o post-proceso opaco que pinte alpha `1.0`. |
| **Hand Tracking & Interaction** | Hands 26 joints + pinch/aim + render model | `XR_EXT_hand_tracking`, `XR_EXT_hand_interaction`, `XR_EXT_palm_pose`, `XR_BD_controller_interaction`, `XR_EXT_render_model` | **Core Godot 4.7** + [hand_visuals.gd](file:///C:/Users/lucas/spatial-workspace/godot-spatial-workspace/scripts/xr/hand_visuals.gd) | Activar `pico_xr_features/hand_tracking=1` (o 2) en [export_presets.cfg](file:///C:/Users/lucas/spatial-workspace/godot-spatial-workspace/export_presets.cfg). |
| **Eye Tracking** | Eye Gaze + Eye Tracked Foveation | `XR_EXT_eye_gaze_interaction`, `XR_META_foveation_eye_tracked` | Core Godot 4.7 (`openxr/extensions/eye_gaze_interaction`) | Solo hardware con eye-tracking (PICO 4 Pro / Enterprise / Swan; **no** PICO 4 Ultra consumer). |
| **Body Tracking** | Motion Trackers (24 joints) | `XR_BD_body_tracking` | Pendiente Fase 2 (GDExtension o futuro Khronos body tracking) | `xrCreateBodyTrackerBD` + `xrLocateBodyJointsBD`. |
| **Dynamic Object Tracking** | Keyboard / Mouse / Dynamic Objects | `XR_BD_dynamic_object_tracking` *(no figura en JSON conformance #39; según OS)* | Pendiente Fase 2 | Útil para teclados/ratones físicos en espacio de trabajo. |
| **Environment Depth (pixel depth)** | Depth Texture por ojo en tiempo real | `XR_META_environment_depth` (**SÍ en Project Swan**, **NO en PICO 4 Ultra**) | **No existe en PICO 4 Ultra** (`bytedance_pico_4_ultra.json` no la expone) | En PICO 4 Ultra la oclusión de Build 06 se logra 100% con **`XR_BD_spatial_mesh` + `depth_draw_always`**. |
| **Rendering / Performance** | Refresh rate, Foveation, SpaceWarp, Composition Layers | `XR_FB_display_refresh_rate`, `XR_FB_foveation*`, `XR_FB_space_warp`, `XR_FB_composition_layer_*`, `XR_KHR_composition_layer_depth`, `XR_EXT_performance_settings` | Core OpenXR (foveation/swapchain depth) + `godot_openxr_vendors` 5.2.0 (`composition_layer_*`, `space_warp`) | Conviene subir `openxr/foveation_level` en [project.godot](file:///C:/Users/lucas/spatial-workspace/godot-spatial-workspace/project.godot) para ganar margen GPU con shaders Build 09. |

### 2.1 Todas las `XrSemanticLabelBD` soportadas (`openxr.h` @ `release-1.1.63`)

Las 28 etiquetas oficiales expuestas por `OpenXRBdSpatialSensingExtension.SemanticLabel`:
`UNKNOWN (0)`, `FLOOR (1)`, `CEILING (2)`, `WALL (3)`, `DOOR (4)`, `WINDOW (5)`, `OPENING (6)`, `TABLE (7)`, `SOFA (8)`, `CHAIR (9)`, `HUMAN (10)`, `BEAM (11)`, `COLUMN (12)`, `CURTAIN (13)`, `CABINET (14)`, `BED (15)`, `PLANT (16)`, `SCREEN (17)`, `VIRTUAL_WALL (18)`, `REFRIGERATOR (19)`, `WASHING_MACHINE (20)`, `AIR_CONDITIONER (21)`, `LAMP (22)`, `WALL_ART (23)`, `STAIRWAY (24)`, `KEYBOARD (25)`, `MOUSE (26)`, `LAPTOP (27)`.

> **Nota sobre alineación semántica en `XR_BD_spatial_mesh`:** En `xr.xml` (`XrSpatialMeshConfigFlagBitsBD`) la bandera `XR_SPATIAL_MESH_CONFIG_ALIGN_SEMANTIC_WITH_VERTEX_BIT_BD` alinea por vértice, mientras que `bd_spatial_mesh.adoc` describe el sentido inverso. Para evitar asumir cualquiera de los dos, nuestra GDExtension inspecciona en runtime `labelCountOutput` frente a `vertexCountOutput` y `indexCountOutput / 3` y mapea por vértice, por triángulo o por entidad de forma segura.

---

## 3. SpatialML / SecureMR + OpenCV + YOLO (v7 / v8 / v11) en PICO 4 Ultra

Verificado directamente en [`Pico-Developer/SpatialML-Samples`](https://github.com/Pico-Developer/SpatialML-Samples) (`openxr.h` propio de PICO, `Docker/convert_model.sh`, `samples/yolo_det`, `samples/readback`): **todo esto SÍ es nativo en PICO 4 Ultra con PICO OS >= `5.15.0`**.

Tienes **dos arquitecturas** para integrarlo con Godot 4 (sin Unity/Unreal):

### Ruta 1 (Nativa Hardware / NPU): `XR_PICO_secure_mixed_reality` + `XR_PICO_readback_tensor` *(Recomendada para 60–90 FPS)*

PICO OS >= `5.15.0` incorpora el runtime **SecureMR** que ejecuta redes neuronales y visión por computadora directamente en la **NPU/DSP Hexagon de Qualcomm (QNN)** sin copiar frames de video completos a la CPU de la app:

1. **Conversión de tu modelo YOLO v7 / v8 / YOLOX / v11 / MediaPipe (`.onnx`, `.tflite`, `.pt`):**
   - PICO provee el contenedor oficial [`ghcr.io/pico-developer/securemr_tool:v0`](https://github.com/Pico-Developer/SpatialML-Samples/blob/main/Docker/convert_model.sh) basado en **Qualcomm QNN `2.29.0.241129`**, que compila el modelo a `.serialized.bin` optimizado para NPU.
   - También admite `.tflite` / LiteRT directo en versiones recientes según `developer.picoxr.com/document/pico-native-spatialml/`.
2. **Pipeline de operadores nativos verificados en `openxr.h` (`SpatialML-Samples`):**
   - Captura VST rectificada estéreo: `XR_SECURE_MR_OPERATOR_TYPE_RECTIFIED_VST_ACCESS_PICO (23)`
   - Conversión de color / normalización / layout: `CONVERT_COLOR_PICO (25)`, `NORMALIZE_PICO (21)`, `SWAP_HWC_CHW_PICO (36)`
   - Inferencia en NPU: `RUN_MODEL_INFERENCE_PICO (19)`
   - Post-procesado integrado en C/NPU: `NMS_PICO (12)`, `ARGMAX_PICO (24)`
   - **Proyección estéreo 2D → 3D nativa (¡sin necesitar raycast externo!)**: `UV_TO_3D_IN_CAM_SPACE_PICO (17)` + `CAMERA_SPACE_TO_WORLD_PICO (22)` (y PnP `SOLVE_P_N_P_PICO (13)` / lógica custom `JAVASCRIPT_PICO (39)`).
3. **Integración con Godot 4 (`SpatialWorkspace`):**
   - En `AndroidManifest.xml`: añadir `<meta-data android:name="pvr.app.secure_mr" android:value="1" />` y `<meta-data android:name="enable_mr_safeguard" android:value="1" />` (ver `samples/yolo_det/AndroidManifest.xml`).
   - Para traer únicamente los bounding boxes 3D / scores hacia GDScript (y dibujar UI/anclas/efectos con tu motor de escena Godot), usar **`XR_PICO_readback_tensor`** (`xrCreateBufferFromGlobalTensorAsyncPICO`) — requiere `<uses-permission android:name="android.permission.CAMERA" />` si lees buffers VST o tensores restringidos, o solo leer los tensores numéricos de salida si cumple la política RelaxMR/Safeguard.

### Ruta 2 (Control Total en C++): `XR_BD_camera_image` / `XR_PICO_camera_image` + OpenCV + ONNX Runtime (YOLOv7)

Verificado en `KhronosGroup/OpenXR-Docs/specification/sources/chapters/extensions/bd/bd_camera_image.adoc` y `openxr.h` (`release-1.1.63`): desde **PICO OS `5.15.0`+** en PICO 4 Ultra (y Project Swan) puedes acceder directamente a las cámaras RGB perspectiva/estéreo mediante OpenXR estándar + permiso Android estándar `android.permission.CAMERA`:

1. **Secuencia OpenXR exacta (`XR_BD_camera_image`):**
   - `xrEnumerateAvailableCamerasBD` → obtener `XrCameraIdBD` de cámara color perspectiva.
   - `xrCreateCameraDeviceAsyncBD` / `Complete` (requiere `android.permission.CAMERA` concedido).
   - `xrCreateCameraCaptureSessionAsyncBD` / `Complete` → `xrBeginCameraCaptureSessionBD`.
   - Por frame/ciclo: `xrAcquireCameraImageBD` (entrega buffer + intrinsics + extrinsics) → `xrReleaseCameraImageBD`.
   - Alternativa Vulkan zero-copy si usas `readback`: `xrCreateTextureFromGlobalTensorAsyncPICO` (`XR_PICO_readback_tensor`) entrega un `VkImage` directo en GPU (ver `samples/readback/cpp/readback_vulkan.cpp`).
2. **Stack OpenCV + YOLOv7 / v8 / v11 en Android `arm64-v8a` dentro de un GDExtension C++:**
   - Enlazar `libopencv_core` / `libopencv_imgproc` (OpenCV Android SDK) + `onnxruntime` (con Execution Provider **NNAPI** o **QNN HTP**, o `libtensorflowlite_gpu_delegate.so`).
   - En un hilo worker C++ (nunca en el hilo de render XR a 90 Hz): tomar el frame de `xrAcquireCameraImageBD`, correr preproceso OpenCV (`cv::resize` + letterbox a `640x640` / `320x320`) + inferencia YOLO (v7-tiny / YOLOX / v11n cuantizado INT8/FP16) → emitir señal GDScript con `[class_id, score, bbox_2d, cam_intrinsics, cam_world_pose]`.
3. **Conexión directa con nuestro Scene Mesh (`XR_BD_spatial_mesh`):**
   - Desde GDScript (usando `intrinsics` y `cam_world_pose`), lanzas un `PhysicsRayQueryParameters3D` contra los `StaticBody3D` generados por [pico_spatial_mesh_manager.gd](file:///C:/Users/lucas/spatial-workspace/godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd) → obtienes la **posición 3D exacta en el mundo real** donde está la silla, teclado, monitor o taza detectada por YOLO, sin triangulación estéreo manual!

---

## 4. Comparativa rápida: cuándo usar cada pieza

| Necesidad en AETHER / Spatial Workspace | Tecnología a usar en PICO 4 Ultra |
|---|---|
| Oclusión real detrás de muebles / paredes (Build 06) | **`XR_BD_spatial_mesh`** (`VisualMode.OCCLUSION` con `depth_draw_always`) |
| Colisiones físicas en vivo sobre toda la habitación (pelotas, chispas, avatares) | **`XR_BD_spatial_mesh`** (`ConcavePolygonShape3D` en `PicoSpatialMeshManager`) |
| Reskin / Transformación visual de tu habitación (Build 09) | **`XR_BD_spatial_mesh`** + `XrSemanticLabelBD` en `COLOR.r` + shader triplanar |
| Detección de objetos YOLO v7/v8/v11 a 60–90 FPS sin cargar CPU | **SecureMR** (`XR_PICO_secure_mixed_reality` + QNN `.serialized.bin` + `XR_PICO_readback_tensor`) |
| Pipeline custom OpenCV (ArUco, OCR, tracking custom, modelos PyTorch/ONNX arbitrarios) | **`XR_BD_camera_image`** (`android.permission.CAMERA`) + OpenCV C++ + raycast sobre `XR_BD_spatial_mesh` |

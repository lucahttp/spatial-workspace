# PICO 4 Ultra: acceso a cámaras y sensores

> Investigación enfocada en **PICO 4 Ultra** (consumer y Enterprise).
> Fecha: 2026-12-19.
> Convención: **[DOC]** = confirmado en documentación oficial de PICO/Khronos; **[REPO]** = estado verificado en este repositorio; **[VALIDAR]** = requiere prueba en visor con el firmware y stack concretos.

---

## 1. Veredicto corto

**No existe una API pública para abrir “todas” las cámaras y sensores crudos del PICO 4 Ultra.** El visor tiene 7 sensores visuales:

- **2 cámaras RGB de passthrough (32 MP)** → **SÍ** accesibles como frames crudos desde apps propias en el dispositivo.
- **1 cámara de profundidad iToF** → **NO** como frames crudos; sí hay **mapas de profundidad** a través del servicio **SecureMR/SpatialML** y en la app oficial **SpatialML Capture**.
- **4 cámaras de tracking ambiental (SLAM, monocromo fisheye)** → **NO** accesibles a apps de terceros; quedan reservadas al runtime de tracking. Solo se exponen sus **salidas fusionadas** (pose 6DoF, malla espacial, planos, escena, anclas, manos).
- **No tiene cámaras de eye tracking ni face tracking** (el PICO 4 Pro / 4 Enterprise anteriores sí; el 4 Ultra y el 4 Ultra Enterprise no).

Requisitos mínimos para frames RGB crudos en PICO 4 Ultra **[DOC]**:

| Requisito | Valor |
|---|---|
| Modelo | PICO 4 Ultra / PICO 4 Ultra Enterprise |
| Sistema | **PICO OS 5.15.0 o superior** |
| Permiso | `android.permission.CAMERA` declarado y concedido en runtime |
| API oficial | `PXR_CameraImage` (Unity SDK 3.4.0+), `UPICOCameraFunctionLibrary` (Unreal OpenXR), o directamente la extensión OpenXR **`XR_PICO_camera_image`** + `XR_EXT_future` |
| Cámara IDs | `XR_CAMERA_ID_RGB_LEFT_PICO = 1`, `XR_CAMERA_ID_RGB_RIGHT_PICO = 2` |
| Formato/transferencia | RGBA8888, raw buffer; modelo pinhole; FPS 30 y 60 según enums **[DOC]**. Resolución/FPS reales se consultan con las funciones de capacidades **[VALIDAR]** |

> **Importante:** la API **de usuario** (`PXR_CameraImage` / `XR_PICO_camera_image`) y la **empresarial** (`PXR_Enterprise`) son rutas mutuamente excluyentes. En una PICO 4 Ultra consumer se usa la primera; la segunda es solo para PICO 4 Ultra Enterprise **[DOC]**.

---

## 2. Matriz hardware → acceso real

| Sensor / capacidad | ¿Accesible desde app propia? | Cómo | Límites |
|---|---|---|---|
| **2 × RGB passthrough 32 MP** | **Sí (frames crudos)** | `PXR_CameraImage` / `XR_PICO_camera_image` (OS ≥ 5.15 + `CAMERA`); alternativa dentro de SecureMR: `rectifiedVSTAccess`; app oficial SpatialML Capture | No asumir 32 MP por frame: la API entrega la resolución/FPS soportados que reporte el runtime. Cámaras estéreo con intrínsecos/extrínsecos y timestamp. |
| **1 × iToF depth** | **Parcial (mapa de profundidad, no crudo)** | SecureMR/SpatialML `getDepthMap` (tensor float en metros); SpatialML Capture lo graba a SpatialMP4; malla/planos/escena del sistema | Sin frames iToF crudos. `getDepthMap` documentado en PICO Spatial SDK Kotlin (PICO OS 6) y en captura oficial para PICO 4 Ultra; **[VALIDAR]** el operador de depth en SecureMR nativo C++ sobre OS 5.15. |
| **4 × tracking ambiental** | **No** | Solo salidas fusionadas: `XR_BD_spatial_mesh`, `XR_BD_spatial_scene`, `XR_BD_spatial_plane`, anclas, pose 6DoF | Sin API pública de imagen, ni siquiera en Enterprise. No aparecen por Camera2 estándar para apps de usuario. |
| **IMU del visor (acelerómetro/giroscopio)** | **Sí (vía Android)** | `android.hardware.SensorManager` / APIs Android estándar | No es API PICO de cámara. Verificar tasas y ejes en el visor **[VALIDAR]**. |
| **Pose 6DoF de cabeza y mandos** | **Sí** | OpenXR (`XR_KHR` / `XR_BD_controller_interaction`), `XRNode3D`/trackers en Godot | Ya usado por el stack XR. |
| **Hand tracking (26 joints/mano)** | **Sí** | `XR_EXT_hand_tracking` + `XR_EXT_hand_interaction` | Óptico; excluyente con controladores activos en PICO 4 Ultra. |
| **Body tracking (24 joints)** | **Sí, con PICO Motion Trackers** | `XR_BD_body_tracking` / `XR_PICO_body_tracking`; 2–5 trackers según configuración | Requiere trackers físicos calibrados. En **WebXR** el feature `body-tracking` puede requerir activación enterprise; en nativo funciona con Motion Trackers **[VALIDAR en el firmware actual]**. |
| **Eye / face tracking** | **No aplica** | — | El PICO 4 Ultra no tiene cámaras de ojos ni de rostro. |
| **Comprensión del entorno** | **Sí (salidas fusionadas)** | Malla espacial en vivo, planos, Room Capture, anclas, etiquetas semánticas | No son píxeles de cámara; radio ~5 m de malla, anclas limitadas. Ya integrado en la GDExtension del repo **[REPO]**. |
| **Audio / micrófonos (4 MEMS)** | **Sí** | APIs Android de audio; SpatialML Capture graba audio | No relacionado con cámaras. |

---

## 3. Rutas concretas

### 3.1 App propia nativa / Godot: frames RGB crudos

**Vía oficial documentada [DOC]:**

1. Declarar `<uses-permission android:name="android.permission.CAMERA" />` y pedir el permiso en runtime.
2. Crear la instancia OpenXR habilitando `XR_PICO_camera_image` (y `XR_EXT_future`). La doc de Unity 3.4.0 indica además que **ningún feature del SDK PICO solicita la extensión por defecto**: hay que habilitarla explícitamente.
3. Enumerar cámaras disponibles (`GetAvailableCameras` / `xrEnumerateAvailableCamerasPICO`).
4. Consultar capacidades por cámara: resoluciones, formatos, FPS, modelo, tipo de transferencia, propiedades (posición/facing/tipo).
5. Crear dispositivo de cámara y sesión de captura **asíncronos** (`CreateCameraDeviceAsync`, `CreateCameraCaptureSessionAsync`; en C: `xrCreateCameraDeviceAsyncPICO`, `xrCreateCameraCaptureSessionAsyncPICO` con `XR_EXT_future`).
6. `BeginCameraCapture` → en bucle `AcquireCameraImage` → `GetCameraImageData` → **`ReleaseCameraImage` siempre** (si no hay frame nuevo, el runtime puede devolver `XR_CAMERA_IMAGE_NO_UPDATE_PICO`, que es un estado normal).
7. Leer intrínsecos (`GetCameraIntrinsics`: focal, principal point, FOV) y extrínsecos (`GetCameraExtrinsics`: pose relativa al visor) para visión estéreo/CV.
8. Al salir: `EndCameraCapture` → `DestroyCameraCaptureSession` → `DestroyCameraDevice`.

**Estado actual en el repo [REPO]:**

- `godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_camera_image_extension.cpp` ya solicita `XR_EXT_future`, **`XR_BD_camera_image`** y **`XR_PICO_camera_image`** con feature-detect (prefiere PICO, fallback BD), implementa **slots independientes L/R** para estéreo simultáneo y conserva la API single-camera. `openxr_pico_camera_defs.h` contiene los tipos/entry points de `XR_PICO_camera_image` (PICO Native SDK 3.0.0).
- La validación en visor sigue siendo **[VALIDAR]** con `adb logcat`, permisos y consulta de capacidades; el smoke test headless valida la UI/demo y el binario compila para Android arm64.
- La doc interna `PICO-OPENXR-UNITY-GODOT-PARITY.md` habla de `XR_BD_camera_image` con “640×480@30”; eso parece ser la configuración pedida por el addon, no un límite del hardware. La resolución y FPS reales deben consultarse en el dispositivo.

**Rendimiento y límites prácticos:**

- EgoKit (trabajo académico de 2026 sobre PICO 4 Ultra con `PXR_CameraImage`) reporta un stream app-accessible de **1280×960 a ~89 fps**; el sensor es de 32 MP, pero la app recibe un stream menor. No prometer 32 MP por API.
- Tras obtener el frame, el procesamiento pesado (CV/ML) debe ir en hilo worker, nunca en el hilo de render a 90 Hz.
- Las cámaras RGB son solo las de passthrough frontal; no cubren 360° ni sustituyen a las 4 de tracking.

**Riesgo de stack Godot [DOC/issue]:** si una build Godot 4.7.2 + vendors 5.1 crashea al arrancar en PICO 4 Ultra con firmware 5.15.7 (`SIGSEGV` en `xrGetSystemProperties`, issue `GodotVR/godot_openxr_vendors#525`), probar desactivar `XR → OpenXR → Foveation Eye Tracked` (workaround sugerido por el mantenedor), actualizar a vendors 5.2.1 y validar antes de sumar la extensión de cámara.

### 3.2 SecureMR / SpatialML: profundidad y procesamiento con privacidad

**Qué es [DOC]:** SecureMR ejecuta operadores de cámara y modelos (TFLite o QNN/NPU Hexagon) dentro de un servicio aislado; la app normalmente no lee píxeles intermedios, salvo que use explícitamente **readback** habilitado con permisos de cámara/datos espaciales.

**Operadores relevantes [DOC]:**

- `rectifiedVSTAccess` / `RectifiedVstAccessOperator`: devuelve imágenes VST izquierda y derecha rectificadas, timestamp y matriz intrínseca, dentro del sandbox SecureMR.
- `getDepthMap`: llena un tensor con el **mapa de profundidad del sensor de profundidad**. Documentación oficial:
  - salida cruda del sensor: **128 (alto) × 160 (ancho)**;
  - FOV fijo: **90° vertical × 109° horizontal**;
  - valores `FLOAT32`/`FLOAT64` en **metros** desde el centro del visor;
  - si se pide otra forma, el runtime interpola linealmente;
  - recomendado usar tensor `(128, 160)` para evitar interpolación.
- `uvTo3DInCameraSpace`: combina profundidad + imágenes estéreo + matriz de cámara para estimar coordenadas 3D.
- **Readback** (`Tensor.ReadbackBufferAsync<T>()` / `ReadbackTextureAsync()` en Unity; `XR_PICO_readback_tensor` en nativo): única vía explícita para que la app lea tensores globales; requiere permisos y debe usarse solo cuando de verdad se necesiten los datos en la app.

**Matiz PICO 4 Ultra [DOC + VALIDAR]:**

- La doc de `getDepthMap` que aparece en la referencia pública está en **PICO Spatial SDK (Kotlin, orientado a PICO OS 6 / PICO Space Pro)**. PICO 4 Ultra permanece en PICO OS 5, por lo que no se debe asumir que el SDK Kotlin de SpatialML sea ejecutable en 4 Ultra.
- Aun así, el **SecureMR nativo C++/OpenXR** y el **Unity SecureMR** sí están soportados en PICO 4 Ultra con OS ≥ 5.15, y la app oficial **SpatialML Capture** graba profundidad en PICO 4 Ultra desde OS 5.14. Por lo tanto, el dato de profundidad existe en el servicio; **[VALIDAR]** si el operador `getDepthMap` está expuesto en la práctica en SecureMR nativo C++ de 4 Ultra (el header revisado por el repo no mostraba un operador público de depth; el reporte `reports/interaction/03-oclusion-registro.md` ya lo marcaba como no expuesto al stack).

**Cuándo elegirlo:** cuando se necesite profundidad iToF en tiempo real, o cuando se quiera hacer CV/ML on-device sin sacar frames crudos a la app. En el stack Godot actual no está integrado; requeriría una GDExtension C++ sobre la C-API OpenXR de SecureMR (los samples oficiales `Pico-Developer/SpatialML-Samples` ya son C++/NDK y exigen PICO 4 Ultra OS ≥ 5.15.0).

### 3.3 SpatialML Capture + SpatialMP4: dataset multimodal sin escribir captura

**Qué hace [DOC]:** app oficial gratuita para PICO 4 Ultra (OS ≥ 5.14.0) que graba y sincroniza en un solo archivo `SpatialMP4`:

- video **RGB estéreo** (izquierda y derecha),
- **información de profundidad**,
- **pose 6DoF** en tiempo real,
- audio (según el repo SpatialMP4, que lee RGB, depth, pose y audio).

Detalles útiles:

- Permisos: cámara, micrófono, datos espaciales.
- Grabación: gatillo del controlador o botón `Volumen +`.
- Archivos: `/sdcard/Movies/SpatialMP4/`; exportar por `adb pull`.
- Parseo: SDK open-source C++/Python `Pico-Developer/SpatialMP4` (lectura de RGB, depth, pose, intrínsecos/extrínsecos, modos RGB-only / Depth-only / Depth-first, point clouds, visualizador). El README declara soporte completo Linux/macOS; en Windows conviene WSL/contenedor o leer el MP4 con herramientas propias.
- Limitación: es una **app de captura**, no una API en tiempo real para dentro de tu app. Sirve para datasets, ground truth, calibración y validación de algoritmos; para tiempo real hay que usar 3.1 y/o 3.2.

**Recomendación:** usarla primero para obtener en pocas horas un dataset real de PICO 4 Ultra (RGB estéreo + depth + pose + calibración) y validar calidad/alineación antes de invertir en SecureMR nativo.

### 3.4 Otras plataformas y rutas

| Ruta | Qué permite | Notas para PICO 4 Ultra |
|---|---|---|
| **Unity (PICO Integration SDK 3.4.0+ / OpenXR)** | `PXR_CameraImage` (ruta usuario) o `PXR_Enterprise` (solo 4 Ultra Enterprise: `OpenCameraAsyncfor4U`, `Configurefor4U`, `StartPreviewfor4U`, `SetCameraFrameBufferfor4U`, `StartGetImageDatafor4U`, `CloseCamerafor4U`, intrínsecos/extrínsecos) | Si se hace una app companion en Unity, es la vía más directa y mejor documentada. Las dos rutas no se mezclan. |
| **Unreal Engine (PICO OpenXR)** | `UPICOCameraFunctionLibrary` / equivalentes C++ para enumerar cámaras, filtrar, consultar intrínsecos/extrínsecos, iniciar captura y leer frames | Buena opción si el equipo ya usa Unreal. |
| **PICO 4 Enterprise anterior (no Ultra)** | `GetCameraFrame` / `AcquireVSTCameraFrameAntiDistortion` mediante programa Enterprise autorizado; el package name se vincula al SN del dispositivo autorizado | **No aplica** a PICO 4 Ultra consumer. No confundir con el flujo de usuario de 4 Ultra. |
| **WebXR / navegador PICO** | La app web actual ya usa WebXR para passthrough, manos, planos y anclas | **No hay acceso documentado a píxeles del passthrough** para WebXR en PICO: `camera-access` de WebXR y `getUserMedia` no están documentados como fuente del feed de passthrough; **no asumir** que funcionan. Para frames de cámara hace falta APK nativo/GDExtension o app companion. |
| **Root / modding / V4L2 / kernel** | En PICO 4 (no Ultra) existen experimentos comunitarios con V4L2/CAMSS para sensores OV7251 en Linux | **Fuera de alcance**: rompe garantías, no es ruta soportada, no aplica a builds de usuario y no resuelve el acceso a las 4 cámaras de tracking en el runtime de PICO OS. No recomendado. |

---

## 4. Lo que no se puede conseguir (ni siquiera con permisos)

1. **Frames de las 4 cámaras de tracking/SLAM.** No hay extensión pública de OpenXR ni API PICO documentada que las exponga como imágenes a apps de usuario. Aunque se pida `CAMERA`, el HAL de Camera2 estándar no las entrega al runtime de la app.
2. **Frames crudos del sensor iToF.** Solo mapas de profundidad procesados (SecureMR/SpatialML) o la malla/planos/escena derivados.
3. **Eye tracking / face tracking.** El hardware no existe en PICO 4 Ultra ni en 4 Ultra Enterprise.
4. **“Todos los sensores crudos” como webcams USB.** El modelo de seguridad de PICO solo abre el subconjunto documentado y con permisos explícitos; el resto es salida fusionada del sistema.
5. **Píxeles del compositor de passthrough.** Que la app muestre passthrough (capa VST/`ALPHA_BLEND`) no implica que pueda leer esos píxeles; para leerlos hay que usar la API de cámara o SecureMR.

---

## 5. Plan recomendado para Spatial Workspace (Godot 4.7.2, PICO 4 Ultra)

1. **Ahora — cerrar la ruta RGB en la GDExtension propia**
   - Soportar `XR_PICO_camera_image` y `XR_BD_camera_image` con feature-detect y logs claros; preferir la PICO.
   - Declarar `android.permission.CAMERA` en el manifest de export y pedir el permiso en runtime antes de crear la sesión.
   - Exponer a GDScript un `probe_camera_capabilities()` que devuelva IDs, resoluciones, FPS, formatos, intrínsecos y extrínsecos; guardarlo como JSON de diagnóstico.
   - Validar en visor: arranque sin crash (workaround foveation si aplica), permiso concedido/denegado, captura simultánea izquierda+derecha, timestamps, liberación de frames, cierre de sesión.
   - Si el objetivo es solo luz ambiente/color, el frame RGB ya alcanza; no hace falta iToF.

2. **Para profundidad o CV on-device — SecureMR/SpatialML**
   - Empezar con **SpatialML Capture + SpatialMP4** para obtener dataset real y ground truth de depth en 4 Ultra.
   - En paralelo, evaluar el sample nativo `Pico-Developer/SpatialML-Samples` (`readback`, `yolo_det`) y verificar si el operador de depth está disponible para 4 Ultra; si no lo está, usar `rectifiedVSTAccess` + estimación estéreo propia o la malla espacial como proxy de profundidad.
   - Exponer a Godot solo lo necesario (bounding boxes, máscaras, depth tensor reducido) mediante readback, no frames completos si no hacen falta.

3. **Sensores que ya tenemos o son de bajo costo**
   - Mantener la GDExtension `pico_openxr_spatial` para malla, planos, escena, anclas y manos.
   - Añadir body tracking (`XR_BD_body_tracking`) solo si el caso de uso justifica PICO Motion Trackers.
   - IMU: plugin Android mínimo con `SensorManager` si se necesita acelerómetro/giroscopio crudo; documentar tasas reales medidas en el visor.

4. **Evitar**
   - Depender de `getUserMedia`/WebXR `camera-access` para frames de passthrough en PICO Browser sin probarlo primero.
   - Prometer “todas las cámaras”: las 4 de tracking y el raw iToF quedan fuera del contrato del SDK.
   - Confundir la ruta `PXR_Enterprise` (solo 4 Ultra Enterprise) con `PXR_CameraImage` (usuario, OS ≥ 5.15).

---

## 5.1 Sensor Lab en la app (acceso desde el menú de la mano derecha)

Implementado en `godot-spatial-workspace`:

- **Acceso:** botón **`🔬 Sensores`** en el menú de gauges de la mano derecha (`HandGaugeMenu3D`); en Desktop también `F6`.
- **Panel:** `scripts/ui/sensor_lab_panel_3d.gd` (`SensorLabPanel3D`), creado bajo demanda por `workspace.gd` y abierto a ~0.82 m frente al usuario.
- **Pruebas por sensor:**
  - `RGB Izquierda` / `RGB Derecha`: inicia una cámara real vía `PicoOnDeviceAiManager` (backend con feature-detect `XR_PICO_camera_image` → fallback `XR_BD_camera_image`, 640×480 @ 15 fps pedidos, permiso `CAMERA`), muestra preview en vivo, FPS medido, target real del runtime, brillo/contraste/nitidez (Laplaciano), intrínsecos, pose de cámara y veredicto orientativo. **`Guardar muestra`** exporta JPG + JSON de métricas a `sensor_lab/` (en Android, `Android/data/com.spatialworkspace.pico/files/sensor_lab`).
  - `Estéreo L+R`: abre **izquierda y derecha a la vez** (cada ojo con su propio `XrCameraDevice`, `XrCameraCaptureSession` y cola async); muestra previews lado a lado, FPS por ojo, `Δts L-R` entre timestamps de captura, brillo/nitidez por ojo y veredicto de utilidad. **`Guardar muestras L+R`** guarda `*_left.jpg`, `*_right.jpg` y JSON con métricas/sincronía. En Desktop usa dos frames demo simulados claramente marcados `DEMO`.
  - `Profundidad (iToF)`: informa que el iToF directo no está accesible en PICO 4 Ultra OS 5.15 (SecureMR nativo 3.0.0 no expone operador depth; `getDepthMap` es de PICO Spatial SDK Kotlin para OS 6); permite probar **Depth IA local (NPU/SecureMR)** si hay modelo QNN o en modo demo, etiquetado explícitamente como **no iToF**; muestra rutas oficiales (SpatialML Capture / `getDepthMap`).
  - `Manos`: estado por mano (activa, fuente óptica/controlador, pose, pinza) en vivo.
  - `Cuerpo / Trackers`: **body tracking real** vía `OpenXRBdBodyTrackingExtension` (`XR_BD_body_tracking`): crea `XrBodyTrackerBD`, lee 24 joints a 30 Hz en play-space, muestra estado/validez por joint, `all_tracked`, FPS/edad y un monito 2D en vivo; botón **Reintentar tracker** si no se creó. Si el runtime no soporta la extensión lo indica claramente.
  - `Pose 6DoF / IMU`: pose de cabeza, velocidad estimada, mandos físicos, FPS y nota de IMU crudo no expuesto.
  - `Malla espacial`: iniciar/pausar/reanudar escaneo, limpiar, bloques, triángulos, cobertura, LOD y tiempos.
  - `Planos / Escena`: contadores de planos/superficies/tracks, extensiones y lanzamiento de Room Capture.
  - `Anclas`: trackers de ancla activos, anclas persistidas y extensiones.
- **Desktop / sin visor:** usa el modo demo existente; la UI marca `DEMO` para no confundir frames simulados con cámara real.
- **Permisos:** `permissions/camera=true` agregado al preset PICO y el script `build_and_install_pico.ps1` inyecta `android.permission.CAMERA` en el manifest si falta.

### 5.2 Estado de la GDExtension nativa (`pico_openxr_spatial`)

- `OpenXRBdCameraImageExtension`: solicita `XR_EXT_future`, `XR_BD_camera_image` y `XR_PICO_camera_image`; elige PICO si está disponible y cae a BD si no. Soporta **dos slots independientes** (L y R) con devices/sesiones/futuros async/frames por ojo, `frame_received` etiqueta `position`/`slot`, `is_stereo_capturing()` y diagnóstico por ojo (`left`/`right`, `backend`). Se conserva la API single-camera previa (`start_camera`, `stop_camera`, `acquire_latest_frame`, etc.).
- `OpenXRBdBodyTrackingExtension` (nueva, singleton `OpenXRBdBodyTrackingExtension`): envuelve `XR_BD_body_tracking` (`xrCreateBodyTrackerBD`, `xrLocateBodyJointsBD`), expone `set_streaming_enabled`, `get_latest_joints`, `get_joint_names`, diagnóstico y señal `joints_updated(joints, all_tracked, timestamp_ns)`.
- `PicoOnDeviceAiManager`: agrega `start_stereo_stream` / `stop_stereo_stream` / `is_stereo_capturing`, señal `camera_started_at`, frames demo etiquetados L/R y mantiene la ruta single-camera.
- **iToF directo:** bloqueado por plataforma en PICO 4 Ultra OS 5.15; no existe operador depth público en `XR_PICO_secure_mixed_reality` 3.0.0 ni cámara depth en `XR_PICO_camera_image`. Las rutas reales siguen siendo SpatialML Capture (dataset) y PICO Spatial SDK `getDepthMap` en OS 6 / Project Swan.

---

## 6. Fuentes principales

- PICO Developer — *Camera image data (user device)* (`PXR_CameraImage`, `XR_PICO_camera_image`, requisitos OS 5.15, flujo y permisos): https://developer.picoxr.com/document/unity/camera-image-data-management
- PICO Developer — *Access camera data* (Unreal OpenXR): https://developer.picoxr.com/document/unreal-openxr/camera-access
- PICO Developer — *PICO devices* (especificaciones PICO 4 Ultra: 2 RGB 32 MP, 1 iToF, 4 tracking): https://developer.picoxr.com/document/discover/xr-devices/
- PICO Developer — *SpatialML Capture* (app de captura multimodal para PICO 4 Ultra): https://developer.picoxr.com/blog/spatialml-capture y https://developer.picoxr.com/document/unity/spatialmlcapture
- Pico-Developer/SpatialMP4 (SDK C++/Python): https://github.com/Pico-Developer/SpatialMP4
- PICO Spatial SDK — `getDepthMap` (128×160 crudo, FOV 90°×109°, float en metros): https://developer.picoxr.com/spatial-api/6.3.4/spatialml/securemr/com.pico.spatial.ml.securemr/-pipeline/get-depth-map.html
- PICO Developer — *rectifiedVSTAccess*: https://developer.picoxr.com/spatial-api/6.3.4/spatialml/securemr/com.pico.spatial.ml.securemr/-pipeline/rectified-v-s-t-access.html
- PICO Developer — *SecureMR overview* y *Privacy and data boundaries* (readback): https://developer.picoxr.com/document/pico-unity-pico-xr-guide/securemr-overview/ y https://developer.picoxr.com/document/pico-unity-spatialml/concepts-privacy-and-data-boundaries/
- Pico-Developer/SpatialML-Samples (SecureMR nativo C++/OpenXR, readback, YOLO): https://github.com/Pico-Developer/SpatialML-Samples
- PICO Native SDK 3.0.0 — especificación OpenXR con `XR_PICO_camera_image`: https://lf3-static.bytednsdoc.com/obj/eden-cn/sliheh7phbozbps/NativeSDK/3.0.0/NativeSdkSpec.html
- Khronos OpenXR — `XR_BD_camera_image` (nombre registrado): https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_camera_image.html
- PICO 4 Ultra Enterprise — specs (sensores, sin eye/face tracking): https://business.picoxr.com/global/products/pico4-ultra-enterprise/specs
- PICO Motion Tracker — specs (IMU + 12 IR, 200 Hz, 24 joints): https://business.picoxr.com/global/products/pico-motion-tracker/specs
- NVIDIA Isaac Teleop — Body Tracking en PICO 4 Ultra (nota sobre WebXR body-tracking enterprise): https://nvidia.github.io/IsaacCapture/main/device/body_tracking.html
- EgoKit / arXiv 2605.16797 — medición de stream RGB app-accessible 1280×960 ~89 fps con `PXR_CameraImage`: https://arxiv.org/html/2605.16797v1
- Godot OpenXR Vendors issue #525 (crash PICO 4 Ultra / foveation eye tracked): https://github.com/GodotVR/godot_openxr_vendors/issues/525

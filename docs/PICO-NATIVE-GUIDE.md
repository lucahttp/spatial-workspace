# Guía Técnica Nativa: Mixed Reality en PICO 4 Ultra (Godot 4 / Android OpenXR)

> Consolidación técnica para desarrollo nativo de realidad mixta (MR) en **PICO 4 Ultra** **sin Unity ni Unreal**, orientada al proyecto [`godot-spatial-workspace`](../godot-spatial-workspace/README.md).
>
> Todo el contenido distingue explícitamente hechos verificados en documentación oficial, código del repositorio y reportes del proyecto frente a puntos marcados como *(no verificado)*.

---

## 1. Resumen ejecutivo y especificaciones PICO 4 Ultra

### Hardware y plataforma verificada

| Especificación | Valor verificado | Fuente / nota |
|---|---|---|
| SoC | **Qualcomm Snapdragon XR2 Gen 2** | [picoxr.com/global/products/pico4-ultra](https://www.picoxr.com/global/products/pico4-ultra) |
| Memoria RAM | **12 GB** (compartida CPU/GPU) | [picoxr.com/.../pico4-ultra/specs](https://www.picoxr.com/global/products/pico4-ultra/specs) |
| GPU | +250 % rendimiento gráfico frente a XR2 Gen 1 (arquitectura tile-based) | [picoxr.com/.../pico4-ultra](https://www.picoxr.com/global/products/pico4-ultra) |
| Pantalla y render target | Panel **2160×2160 por ojo**; render por defecto **1920×1920 por ojo** | [picoxr.com/.../pico4-ultra/specs](https://www.picoxr.com/global/products/pico4-ultra/specs) |
| Frecuencias de refresco | **90 Hz** (VR); **72 Hz** en modo MR (alineación de frames del compositor VST) | [picoxr.com/.../pico4-ultra](https://www.picoxr.com/global/products/pico4-ultra) |
| Presupuesto de frame | **11,11 ms** @ 90 Hz · **13,89 ms** @ 72 Hz | Derivado de 1000 / Hz |
| Color Seethrough (VST) | Cámaras 8 MP, **22,5 PPD** en el centro, 72 Hz MR | [picoxr.com/.../pico4-ultra](https://www.picoxr.com/global/products/pico4-ultra) |
| Tracking corporal / Wi-Fi | Wi-Fi 7 (3 Gbps, ~5 ms streaming); full-body 20 ms / 200 Hz (24 puntos) | [picoxr.com/.../pico4-ultra](https://www.picoxr.com/global/products/pico4-ultra) |
| Sistema operativo y loader | **PICO OS 5.x** (base Android API 31+); **OpenXR 1.1** conforme desde **5.12.0U**; loader genérico Khronos desde **5.9.0**; Quickstart SDK nativo pide sistema **5.13.0+** | [Khronos Inventory](https://github.khronos.org/OpenXR-Inventory/extension_support.html#bytedance_pico_4_ultra) · [OpenXR 1.1](https://developer.picoxr.com/news/openxr-standard-1point1/) · [Quickstart](https://developer.picoxr.com/document/native/openxr-sdk-quickstart/) |
| Arquitectura ABI | **Solo 64-bit (`arm64-v8a`)** | Obligatorio para Sense Pack y PICO Store desde 20-10-2025 |

### Decisión de stack para `godot-spatial-workspace`

1. **Vía principal recomendada — seguir en Godot 4 (`4.7.2`) + `godot_openxr_vendors`:** el workspace ya compila APK ARM64 por CI ([`build-xr.yml`](../.github/workflows/build-xr.yml)), y tiene operativos passthrough AR, render de 26 joints de mano y detección de planos (`OpenXRPlaneTracker` tras conceder `com.picovr.permission.SPATIAL_DATA`). Cambiar ahora a C++/Kotlin reescribiría desde cero toda la UI estilo visionOS (`SubViewport`, `VisionOSTheme`, `VisionOSMotion`), el sistema de nodos 3D y el loop de iteración rápida.
2. **Vía complementaria — Android nativo C/C++ + PICO OpenXR Mobile SDK v2 (o GDExtension puntual):** solo conviene si se vuelven imprescindibles APIs propietarias de PICO no expuestas en Godot (por ejemplo: `XR_BD_spatial_mesh` completo de habitación, `XR_PICO_adaptive_resolution`, LUTs avanzadas de VST, `XR_FB_space_warp`, o **Shared Spatial Anchors** —que además solo existen en Unity/PICO XR, ni siquiera en modo OpenXR estándar—).

---

## 2. Comparativa de stacks nativos (sin Unity ni Unreal)

| Stack | Madurez en PICO 4 Ultra | Acceso a PICO Sense Pack | Rendimiento | Velocidad de dev / UI 3D | Riesgo de bloqueo por API | Recomendación |
|---|---|---|---|---|---|---|
| **Godot 4 + `godot_openxr_vendors`** | **Intermedia-Alta** | Parcial (OpenXR estándar: passthrough `ALPHA_BLEND`, hand tracking/interaction, spatial entities core; Sense Pack específico *no documentado*) | Muy bueno (`Mobile` Vulkan / `Compatibility` GLES) | **Muy alta** (UI 2D en `SubViewport`, shaders, GDScript) | Medio si necesitas mesh semántico completo o Shared Anchors | **Principal para este proyecto** |
| **Android nativo C/C++ + Kotlin (`OpenXR Mobile SDK v2`)** | **Alta (Oficial PICO)** | **Completo OpenXR** (`XR_PICO_*`, `XR_BD_*`, `XR_FB_*`, excepto Shared Anchors) | **Máximo** (sin overhead de engine) | Baja (sin motor UI 3D ni editor visual propio; mucho boilerplate) | Mínimo en OpenXR | **Vía alternativa / GDExtension** si Godot queda corto en Sense Pack |
| **PICO Spatial SDK (Kotlin)** | Orientado a **PICO OS 6** *(no verificado en PICO OS 5.x)* | APIs Kotlin propias (`HandTrackingProvider`, etc.) | Alto | Media (ecosistema Android/Kotlin) | Alto en PICO OS 5.x | Vigilar para PICO OS 6 |
| **WebXR (Three.js / R3F en navegador PICO)** | Intermedia | **Muy limitado** (sin spatial mesh/anchors avanzados de Sense Pack; input natural eye+hand planeado en PICO OS 6) | Limitado vs nativo | Muy alta (hot reload, PWA) | Alto para MR room-aware | Solo prototipos web |
| **Bevy (Rust) + `bevy_mod_openxr` (0.6)** | Baja (comunidad) | Solo OpenXR básico (`handtracking`, `overlay`); **sin wrappers PICO** | Alto (ECS nativo) | Baja-Media (sin editor maduro ni kits UI XR) | **Muy alto** | No recomendado aquí |

**Qué se gana y qué se pierde al salir de Godot hacia Android C/C++ puro:**
- **Se gana:** control directo de `xrCreateInstance` / `xrGetInstanceProcAddr` para habilitar `XR_PICO_passthrough`, `XR_BD_spatial_mesh`, `XR_PICO_adaptive_resolution`, `XR_FB_space_warp` y perfilado GPU sin capas intermedias.
- **Se pierde:** todo el ecosistema Godot (`SubViewport` UI visionOS, shaders `.gdshader`, `OpenXRPlaneTracker`, `XRHandModifier3D`, `AnimationTree`, exportación multiplataforma PICO/Quest/visionOS/Desktop).

---

## 3. Vía 1 (Principal): Godot 4 + `godot_openxr_vendors` en PICO 4 Ultra

### Referencia de configuración y APIs

| Concepto | Setting / API exacta en Godot 4 | URL |
|---|---|---|
| Versión Godot recomendada | **4.7.2-stable** (std, no .NET) | [godotengine.org/download](https://godotengine.org/download) |
| Plugin OpenXR Vendors | **v5.2.0-stable** (requiere Godot 4.6+; CI actual usa 5.1.0-stable) | [releases/tag/v5.2.0-stable](https://github.com/GodotVR/godot_openxr_vendors/releases/tag/v5.2.0-stable) |
| Instalación del plugin | *Install Android Build Templates* → copiar `addons/godotopenxrvendors` | [getting-started/installation](https://godotvr.github.io/godot_openxr_vendors/getting-started/installation.html) |
| Manifest PICO en plugin | `pvr.app.type=vr`, `pvr.sdk.version=OpenXR`, `pxr.sdk.version_code=5800` *(valor 5800: comunidad/plugin, no verificado en doc oficial PICO)* | [pico/AndroidManifest.xml](https://github.com/GodotVR/godot_openxr_vendors/blob/master/plugin/src/pico/AndroidManifest.xml) |
| Renderer XR móvil | **Discrepancia documentada:** wizard del plugin sugiere **Mobile** (Vulkan) en 4.7+; doc de Godot sugiere **Compatibility** (OpenGL) para Android XR → medir ambos en visor | [v5.2.0-stable](https://github.com/GodotVR/godot_openxr_vendors/releases/tag/v5.2.0-stable) |
| Export Gradle & XR | `Use Gradle Build` + `XR Mode: OpenXR` + `Pico XR Features` + `arm64-v8a` | [deploying_to_android](https://docs.godotengine.org/en/stable/tutorials/xr/deploying_to_android.html) |
| Passthrough (AR) | `XRServer.find_interface("OpenXR")` → `environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND` + `viewport.transparent_bg = true` | [ar_passthrough](https://docs.godotengine.org/en/stable/tutorials/xr/ar_passthrough.html) |
| Hand Tracking OpenXR | `Project Settings → XR → OpenXR → Hand Tracking` + `XR_EXT_hand_interaction` | [openxr_hand_tracking](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html) |
| Nodos mano por lado | `XRNode3D(tracker="/user/hand_tracker/left|right", pose="default")` → `Skeleton3D` → `XRHandModifier3D` | [openxr_hand_tracking#hand-tracking-node](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html#hand-tracking-node) |
| Spatial Entities core | `Project Settings → OpenXR → Spatial Entities`: Enabled, Anchors, Persistent, Plane Tracking | [openxr_spatial_entities](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_spatial_entities.html) |
| AndroidXR Trackables / Mesh *(opcional)* | `Trackables`, `Raycast`, `Anchor Persistence`, `Scene Meshing` (`SCENE_UNDERSTANDING_FINE`) | [androidxr/trackables](https://godotvr.github.io/godot_openxr_vendors/manual/androidxr/trackables.html) · [scene_meshing](https://godotvr.github.io/godot_openxr_vendors/manual/androidxr/scene_meshing.html) |

### Setup, build Gradle y deploy por ADB

1. **Requisitos locales:** Godot **4.7.2** (estándar), **OpenJDK 17**, Android Studio (SDK + NDK), y `Project → Install Android Build Templates` (crea `android/build` con Gradle).
2. **Preset dedicado (`export_presets.cfg`):**
   - `Use Gradle Build = true`, `XR Mode = OpenXR`, `Enable Pico Plugin = true` (y **no** activar Meta/HTC en el mismo preset).
   - `Architectures`: solo `arm64-v8a = true`.
   - Permisos: `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS` + `<uses-permission android:name="com.picovr.permission.SPATIAL_DATA" />` si se usan planos/anchors.
3. **Permisos espaciales en runtime / ADB:**
   - Al reinstalar un APK por ADB, Android/PICO resetea permisos runtime como `SPATIAL_DATA` (en pruebas previas del proyecto provocó `start context fail, ret = -1000710000, errorCode = 13` hasta otorgarlo).
   - Flujo en app: solicitar permisos con `OS.request_permissions()` y reaccionar a `SceneTree.on_request_permissions_result`.
   - Comandos ADB esenciales:

```powershell
# Instalar / actualizar APK por USB o Wi-Fi
adb install -r spatial_workspace_pico.apk

# Otorgar permiso espacial en pruebas (evita errorCode = 13 en plane detection)
adb shell pm grant com.spatialworkspace.pico com.picovr.permission.SPATIAL_DATA

# Ver logs filtrando Godot, OpenXR y errores PICO
adb logcat -s godot OpenXR PXRRuntime *:E
```

### Riesgos y mitigaciones en Godot

| Riesgo | Detalle | Mitigación |
|---|---|---|
| **Sin GDExtension PICO dedicada** | El plugin de vendors aporta `AndroidManifest.xml` para PICO, no wrappers GDExtension para Sense Pack específico *(no documentado por PICO)* | Apoyarse en OpenXR Spatial Entities core (`OpenXRPlaneTracker`, `XRAnchor3D`); validar runtime con `get_supported_environment_blend_modes()` |
| **`AndroidXR` ≠ PICO garantizado** | `XR_ANDROID_trackables` / `XR_ANDROID_scene_meshing` son extensiones Google/AndroidXR | Tratar AndroidXR como opcional y probar en el dispositivo antes de depender de ellas |
| **Permisos espaciales reseteados** | Cada reinstalación limpia puede revocar `SPATIAL_DATA` | Solicitar al arranque (`on_request_permissions_result`) y documentar `adb shell pm grant` |
| **Mezcla de vendors en export** | Activar PICO y Meta en el mismo preset genera conflictos de manifest/loader | Mantener presets separados (`PICO 4 Ultra` vs `Meta Quest`) |

---

## 4. Vía 2 (Nativa pura): Android C/C++ + Kotlin con OpenXR Mobile SDK v2

Si en algún momento necesitas acceso directo a las extensiones propietarias de PICO sin pasar por un motor completo, la vía oficial nativa es **Android NDK (C/C++) + OpenXR 1.1**.

### Componentes y APIs clave

| Componente | API / SDK | URL |
|---|---|---|
| SDK nativo oficial | **PICO OpenXR Mobile SDK v2** (loader, headers `openxr_pico.h`, samples) *(doc web expone v2.0.1; paquetes descargables v2.1.0+)* | [OpenXRMobileSDKv2/chapter_four](https://sdk.picovr.com/docs/OpenXRMobileSDKv2/en/chapter_four.html) |
| Inventario de extensiones PICO 4 Ultra | Lista por categoría (`KHR`, `EXT`, `FB`, `BD`, `PICO`) | [pico.crx.moe/supported-extensions](https://pico.crx.moe/docs/pico-openxr/supported-extensions/) |
| Demos oficiales en GitHub | `picoxr/support` (`OpenXR_VideoPlayer_Demo`, `OpenXR_CloudXR_Client_Demo`) | [github.com/picoxr/support](https://github.com/picoxr/support) |
| Conformancia Khronos | PICO 4 Ultra listado como conforme **OpenXR 1.1** | [Khronos OpenXR-Inventory](https://github.khronos.org/OpenXR-Inventory/extension_support.html#bytedance_pico_4_ultra) |
| Jetpack XR (AndroidX) | `androidx.xr.runtime` / `xr.compose` / `xr.scenecore` 1.0.0 — **sin soporte de runtime PICO** | [developer.android.com/.../xr-runtime](https://developer.android.com/jetpack/androidx/releases/xr-runtime.md.txt) |

### Reglas críticas de inicialización y compilación nativa

1. **Orden obligatorio de librerías en Kotlin/Java:** cargar `openxr_loader` **antes** que la `.so` de la app:
   ```java
   static {
       System.loadLibrary("openxr_loader"); // PRIMERO
       System.loadLibrary("native_app");
   }
   ```
2. **Inicialización Android del loader (`XR_KHR_loader_init_android` + `XR_KHR_android_create_instance`):** obtener `xrInitializeLoaderKHR` vía `xrGetInstanceProcAddress(XR_NULL_HANDLE, ...)` y pasar `XrLoaderInitInfoAndroidKHR` con el puntero `JavaVM*` y la `Activity`.
3. **Cargador dual según versión de PICO OS:**
   - **PICO OS ≥ 5.9.0:** soporta el cargador genérico oficial de Khronos ([noticia oficial PICO](https://developer.picoxr.com/news/muz6s63x/)).
   - **OS < 5.9.0:** exige el `libopenxr_loader.so` custom del SDK PICO (`/OpenXR/Libs/Android/`) + `xrMarkApiClass(0x7B)` *(reportado en wiki de compatibilidad comunitaria)*.
4. **Manifest mínimo y CMake:**
   - `<meta-data android:name="pvr.app.type" android:value="vr" />` y `<uses-feature android:name="android.hardware.vr.headtracking" android:required="true" />`.
   - `abiFilters 'arm64-v8a'` obligatorio; NDK r26+ (`c++_shared`), CMake 3.22 (los samples antiguos del SDK usan `compileSdk 29 / minSdk 26 / targetSdk 26`, mientras PICO Store actual exige `minSdk` 29 si incluyes PICO 4/Neo 3 o ≤34 si solo PICO 4 Ultra).
   - Selección de backend gráfico por ADB durante desarrollo:
     ```bash
     adb shell setprop debug.xr.graphicsPlugin Vulkan   # o OpenGLES
     ```
5. **Jetpack XR (`androidx.xr.*`):** aunque AndroidX XR 1.0.0 está estable, **PICO no expone un runtime Jetpack XR**; para PICO 4 Ultra debe usarse OpenXR 1.1 estándar + extensiones vendor (`XR_PICO_*`, `XR_BD_*`, `XR_FB_*`) vía `xrCreateInstance` y `xrGetInstanceProcAddr`.

---

## 5. PICO Sense Pack y modelo de permisos espaciales

El **PICO Sense Pack** agrupa las capacidades MR de PICO. **Exige obligatoriamente apps 64-bit** (*"Sense pack only supports developing 64-bit apps"*) y está gobernado por un único permiso maestro: `com.picovr.permission.SPATIAL_DATA`.

| Feature | API documentada (Unity / PXR) | Permiso | Soporte OpenXR nativo / Godot | Documentación oficial |
|---|---|---|---|---|
| **Video Seethrough (VST)** | `PXR_Manager.EnableVideoSeeThrough`, `SetVideoSeeThroughLut/Effect` | Ninguno | **OpenXR:** `ALPHA_BLEND` / `PassthroughFeature.EnableSeeThroughManual`. **Godot:** passthrough `ALPHA_BLEND` funciona; LUTs/efectos PICO *no documentados* | [seethrough](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/seethrough/) · [openxr/passthrough](https://developer.picoxr.com/document/pico-unity-openxr-guide/passthrough/) |
| **Spatial Anchor (persistente)** | `CreateSpatialAnchorAsync`, `PersistSpatialAnchorAsync`, `UnPersistSpatialAnchorAsync`, `QuerySpatialAnchorAsync`, `LocateAnchor` | `SPATIAL_DATA` | **OpenXR:** sí (`XR_PICO_spatial_anchor` / `XR_BD_spatial_anchor`). **Godot:** Spatial Entities core (`OpenXRSpatialAnchorCapability`), *bindings PICO no documentados* | [spatial-anchors](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/spatial-anchors/) · [openxr/spatial-anchor](https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-anchor/) |
| **Shared Spatial Anchor** | `UploadSpatialAnchorAsync`, `DownloadSharedSpatialAnchorAsync` | `SPATIAL_DATA` + login PICO | **No disponible en modo OpenXR** (solo PXR Unity) | [shared-spatial-anchors](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/shared-spatial-anchors/) |
| **Spatial Mesh** | `XRMeshSubsystem`, `SpatialMeshDataUpdated` (`PxrSpatialMeshInfo`: vértices, índices, labels) | `SPATIAL_DATA` | **OpenXR:** sí (`XR_PICO_spatial_mesh` / `XR_BD_*` en guía OpenXR). **Godot:** *no documentado para PICO* | [spatial-mesh](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/spatial-mesh/) · [openxr/spatial-mesh](https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-mesh/) |
| **Scene Capture / Room Capture** | `StartSceneCaptureAsync`, `QuerySceneAnchorAsync`, `GetSceneSemanticLabel`, `GetSceneBox2D/3DData`, `GetScenePolygonData` | `SPATIAL_DATA` | **OpenXR:** sí (11 etiquetas semánticas en OpenXR vs 20 en PXR). **Godot:** *plane tracking OpenXR core funciona; Room Capture específico no documentado* | [scene-capture](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/scene-capture/) · [openxr/scene-capture](https://developer.picoxr.com/document/pico-unity-openxr-guide/scene-capture/) |
| **MR Safeguard** | Fade a realidad al colisionar bola de detección (HMD 20 cm, mandos 10 cm) contra la mesh | Hereda `SPATIAL_DATA` + `<meta-data android:name="enable_mr_safeguard" android:value="1" />` | **OpenXR:** sí en modo OpenXR. **Godot:** *no documentado* | [mr-safeguard](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/mr-safeguard/) · [openxr/mr-safeguard](https://developer.picoxr.com/document/pico-unity-openxr-guide/mr-safeguard/) |

### Flujo de Room Capture y limitaciones operativas

- **Flujo de Room Capture:** la app no escanea por su cuenta; `StartSceneCaptureAsync` lanza la app del sistema **Room Capture**. Cuando el usuario termina, `QuerySceneAnchorAsync` lee los anclajes semánticos (`Box2D`, `Box3D`, `Polygon`) y *VirtualWall* generados por el sistema ([scene-capture](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/scene-capture/)).
- **VST sin acceso a píxeles:** VST compone una capa en hardware; los frames crudos de cámara pertenecen al **PICO Camera Pack** (permiso separado). En VST con PXR hay que desactivar HDR/post-proceso y las LUTs tienen límite ≤512×512 RGBA32.
- **Límites de anclas y mesh:**
  - Colocar anclas a **≤ 3 m** del visor; radio máximo de recuperación **5 m**; una app solo lee sus propias anclas; llamar **siempre** `UnPersistSpatialAnchorAsync` antes de `DestroyAnchor`.
  - **Shared Anchors:** auto-expiran tras **7 días** sin actividad; el receptor no puede persistirlas ni el emisor borrar la copia cloud.
  - **Spatial Mesh:** radio en vivo de **~5 m** alrededor del HMD; LOD High (250 tri/m²) es costoso en GPU móvil.
  - **MR Safeguard:** experimental y sujeto a criterios de revisión de tienda (seethrough continuo, sin acciones intensas).

---

## 6. Hand Tracking y gestos nativos

### Regla crítica de hardware en PICO 4 Ultra
**Manos o controladores, nunca ambos a la vez.** El runtime entrega tracking óptico (`HAND_TRACKING_SOURCE_UNOBSTRUCTED`) o pose de mano inferida desde los mandos (`HAND_TRACKING_SOURCE_CONTROLLER`), jamás tracking óptico simultáneo con un controlador activo. El software debe conmutar automáticamente leyendo `XRHandTracker.hand_tracking_source`.

### APIs, extensiones y nodos

| Gesto / concepto | API / extensión / nodo exacto | Fuente |
|---|---|---|
| 26 joints por mano (palma, muñeca, 5×4 falanges + puntas) | `XR_EXT_hand_tracking`: `XrHandJointEXT`, `xrLocateHandJointsEXT` | [XrHandJointEXT](https://registry.khronos.org/OpenXR/specs/1.0/man/html/XrHandJointEXT.html) |
| Lectura de joints en Godot 4.3+ | `XRServer.get_tracker("/user/hand_tracker/left").get_hand_joint_transform(joint)` → `Transform3D` | [class_xrhandtracker](https://docs.godotengine.org/en/stable/classes/class_xrhandtracker.html) |
| Fuente óptica vs controlador | `XRHandTracker.hand_tracking_source` (`UNOBSTRUCTED` / `CONTROLLER`) | [class_xrhandtracker](https://docs.godotengine.org/en/stable/classes/class_xrhandtracker.html) |
| Action map unificado (Pinch / Grasp / Poke) | `XR_EXT_hand_interaction`: `/user/hand/left/input/pinch/value`, `pinch/ready`, `grasp/value`, `grasp/ready`, `aim_activate/value`, `/user/hand/left/ext/poke_pose` | [openxr_hand_tracking](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html) |
| Perfil Microsoft fallback | `XR_MSFT_hand_interaction`: mapea `select` = pinch, `squeeze` = grasp | [openxr_hand_tracking](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html) |
| Extensiones soportadas en PICO 4 Ultra | `XR_EXT_hand_tracking`, `XR_EXT_hand_interaction`, `XR_PICO_hand_tracking` *(y `XR_MSFT_hand_interaction` vía perfil)* | [pico.crx.moe/supported-extensions](https://pico.crx.moe/docs/pico-openxr/supported-extensions/) |
| PICO Spatial SDK (referencia Kotlin) | `HandTrackingProvider` → `HandTrackingData` → `HandPinch(pinchPose, pinchValue, isReady)`, `HandAim`, `HandPose` | [tracking.hand](https://developer.picoxr.com/spatial-api/6.2.8/trackingpack/tracking/com.pico.spatial.tracking.hand/index.html) |
| Suavizado de jitter | **OneEuroFilter** (filtro pasa-bajos adaptativo por velocidad) | [github.com/casiez/OneEuroFilter](https://github.com/casiez/OneEuroFilter) |
| Demo oficial Godot | `openxr_hand_tracking_demo` (`Skeleton3D` + `XRHandModifier3D`) | [openxr_hand_tracking_demo](https://github.com/godotengine/godot-demo-projects/tree/master/xr/openxr_hand_tracking_demo) |

### Pipeline recomendado para gestos custom en Godot

1. **Adquisición (72–90 Hz):** leer los 26 `Transform3D` desde `XRHandTracker` (solo si `tracker.has_tracking_data` es `true`). Coste CPU en XR2 Gen 2: ~0,5 ms para 26 joints × 2 manos.
2. **Suavizado (1€ Filter):** aplicar `OneEuroFilter` por posición/orientación de las puntas (`thumb_tip`, `index_tip`, etc.) para eliminar el jitter óptico (~30–50 ms de latencia nativa; el filtro añade 1–2 frames).
3. **Extracción geométrica:**
   - **Pinch:** distancia euclidiana entre `THUMB_TIP` e `INDEX_TIP`.
   - **Grasp / Puño:** ángulo medio de flexión (*curl* vía dot product entre falanges) o distancia media de puntas al centro de palma.
4. **Histéresis anti-rebote:**
   - Pinch: entrar si `tip_dist < 1.5 cm`, salir si `tip_dist > 2.5 cm`.
   - Grasp: entrar si `curl_medio > 120°`, salir si `curl_medio < 90°`.
5. **Fallback sin costuras:** mantener en [`openxr_action_map.tres`](../godot-spatial-workspace/openxr_action_map.tres) tanto los perfiles de controlador como `/interaction_profiles/ext/hand_interaction_ext` y `/interaction_profiles/microsoft/hand_interaction`, verificando en preset Android `pico_xr_features/hand_tracking = 1` y `<meta-data android:name="handtracking" android:value="1" />`.

---

## 7. Room Understanding, oclusión real y portales en MR

### Estado verificado en `godot-spatial-workspace`

[`spatial_environment.gd`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd) ya escucha `XRServer.tracker_added` para `OpenXRPlaneTracker`, instancia `XRAnchor3D` + `StaticBody3D` + `MeshInstance3D` + `CollisionShape3D` y actualiza malla/colisionador con `get_mesh_offset()`, `get_mesh()` y `get_shape()`. En las pruebas reales del repositorio con el visor, PICO reportó `spatial_plane_detection errorCode = 0` una vez concedido `SPATIAL_DATA`.

### Hallazgo crítico de oclusión en el código actual

En [`spatial_environment.gd:62-66`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66), el material oclusor actual usa:
```glsl
shader_type spatial;
render_mode unshaded, shadow_to_opacity;
void fragment() { ALBEDO = vec3(0.0); }
```
**Problema:** `shadow_to_opacity` convierte el shader en un material transparente que **no escribe al depth buffer por defecto** en Godot 4, por lo que no ocluirá de forma fiable objetos virtuales colocados detrás de paredes o mesas reales.

**Solución recomendada para oclusión real sobre passthrough (`ALPHA_BLEND`):**
- Escribir al **depth buffer** en el plano real manteniendo `ALPHA = 0.0` (o en un `PrePass` opaco con `color_mask` nulo / `ALPHA = 0.0` + `depth_draw_always`) y asegurando un `render_priority` menor al de los objetos virtuales:
```glsl
shader_type spatial;
render_mode unshaded, depth_draw_always, cull_disabled;
void fragment() {
    ALBEDO = vec3(0.0);
    ALPHA = 0.0; // No pisa el passthrough, pero depth_draw_always bloquea objetos detrás
}
```
> Nota: validar en el PICO 4 Ultra con `Mobile` vs `Compatibility`, porque el comportamiento de escritura de profundidad con `ALPHA = 0.0` depende de que el pase entre antes que los objetos virtuales opacos y transparentes; alternativa estándar si `ALPHA = 0.0` descarta Z en algún driver es usar un pase con `BLEND` o `color` transparente + `depth_prepass_alpha` / stencil.

### Extensiones de Room Understanding en PICO 4 Ultra

| Capacidad | Extensión / API | Disponibilidad en PICO 4 Ultra | Notas |
|---|---|---|---|
| **Plane Tracking** | `XR_EXT_spatial_plane_tracking` / OpenXR Spatial Entities (`OpenXRPlaneTracker`) | **Verificado en visor** (requiere `SPATIAL_DATA` y Room Capture previo si no hay planos) | Usado hoy por `spatial_environment.gd` |
| **Spatial Anchors** | `XR_EXT_spatial_anchor` / `XR_PICO_spatial_anchor` / `XR_BD_spatial_anchor` | Soportado en runtime PICO; en Godot vía `OpenXRSpatialAnchorCapability` *(persistencia PICO específica en Godot requiere validación en visor)* | Radio 3 m creación / 5 m recuperación |
| **Scene Mesh** | `XR_BD_spatial_mesh` / `XR_PICO_spatial_mesh` / `XR_ANDROID_scene_meshing` | `XR_BD_*`/`XR_PICO_*` en PICO SDK nativo; `XR_ANDROID_scene_meshing` es extensión AndroidXR *(soporte directo en PICO 4 Ultra: no verificado)* | En PICO Unity/OpenXR existe como `PICO Spatial Mesh` |
| **Environment Depth (oclusión por píxel)** | `XR_ANDROID_environment_depth` / `XR_META_environment_depth` | *No verificado en PICO 4 Ultra por vía OpenXR sin Unity* | Alternativa actual: usar planos/meshes de Scene Capture como oclusores |

### Receta de portal en pared real (Godot 4.5+ Stencil Buffer nativo)

Desde **Godot 4.5** (el proyecto en CI compila con **4.7.2**), los shaders espaciales y `BaseMaterial3D` soportan **stencil buffer nativo** por hardware mediante `stencil_mode`:

1. **Ubicar el portal en una pared real:** suscribirse a `OpenXRPlaneTracker` en `spatial_environment.gd`, filtrar por orientación vertical (normal paralela al suelo / etiqueta pared si existe) y tamaño mínimo, y posicionar el marco del portal sobre el `XRAnchor3D` de esa pared.
2. **Pass 1 — Máscara del portal (`render_priority = -1` o menor que el interior):** escribe `1` en el stencil buffer sin dibujar color opaco sobre el passthrough:
```glsl
shader_type spatial;
render_mode depth_draw_opaque, unshaded;
stencil_mode write, compare_always, 1;

void fragment() {
    ALBEDO = vec3(0.0);
    ALPHA = 0.0;
}
```
3. **Pass 2 — Geometría del mundo interior (`render_priority` mayor):** solo dibuja píxeles donde `stencil == 1` (también configurable sin código en `BaseMaterial3D` → sección *Stencil*):
```glsl
shader_type spatial;
stencil_mode read, compare_equal, 1;

void fragment() {
    ALBEDO = vec3(0.1, 0.4, 0.9); // Material/textura del mundo virtual tras el portal
}
```
4. **Requisito XR:** asegurar que el viewport XR tenga buffer depth+stencil habilitado (el XR viewport principal lo soporta en Vulkan/GLES; si se usan `SubViewport` secundarios, no usarlos si rompe stereo rendering, preferir stencil directo en la escena principal para mantener estereoscopía real por ojo).

---

## 8. Pipeline gratuito de assets 3D con IA, texturas y animaciones

### Comparativa de herramientas y licencias

| Herramienta | Qué resuelve | Plan gratis y límites | Licencia comercial | Salidas | URL |
|---|---|---|---|---|---|
| **TRELLIS** (Microsoft) | Image-to-3D | Demo HF Space + código abierto | **MIT** (comercial ilimitado) | GLB, PLY, Gaussians | [github.com/microsoft/TRELLIS](https://github.com/microsoft/TRELLIS) · [HF Space](https://huggingface.co/spaces/Microsoft/TRELLIS) |
| **Hunyuan3D-2** (Tencent) | Text/Image-to-3D con PBR | Demo HF Space + open weights | **Tencent Community License** (comercial <1M MAU) | GLB, OBJ, mesh PBR | [github.com/Tencent-Hunyuan/Hunyuan3D-2](https://github.com/Tencent-Hunyuan/Hunyuan3D-2) · [HF Space](https://huggingface.co/spaces/tencent/Hunyuan3D-2) |
| **Meshy** | Text/Image-to-3D + texturas | *Conflicto en fuentes:* 100 créd/mes (rev. 2026) vs ~20 créd/mes *(403 al revalidar pricing)* | CC BY 4.0 con atribución (según rev. 2026) vs no-comercial *(revisar TOS vigente antes de publicar)* | GLB, FBX, OBJ, BLEND, USDZ | [meshy.ai/pricing](https://www.meshy.ai/pricing) |
| **Tripo AI** | Text/Image-to-3D | 200 créd/mes (~13 modelos); Pro $20/mes anual (~200 modelos) | Free: **NO comercial** · Pro: comercial | GLB, FBX, OBJ, USDZ | [tripo3d.ai/pricing](https://www.tripo3d.ai/pricing) |
| **Poly Haven** | Texturas PBR (8K+), HDRIs, modelos | 100 % gratis | **CC0** | GLTF/BLEND/PNG | [polyhaven.com](https://polyhaven.com) |
| **ambientCG** | Texturas PBR, HDRIs, modelos | 100 % gratis | **CC0** | PNG/SBSAR/USD | [ambientcg.com](https://ambientcg.com) |
| **Kenney** | 60.000+ assets 3D/2D/UI/Audio | 100 % gratis | **CC0** | GLTF/FBX/OBJ/PNG | [kenney.nl](https://kenney.nl) |
| **Quaternius** | 70+ packs low-poly + anims humanoides | 100 % gratis | **QAL v1.0** (comercial sin atribución; no revender como pack) | GLTF/FBX/BLEND | [quaternius.com](https://quaternius.com) |
| **Poly Pizza** | 10.800+ modelos low-poly | Gratis con cuenta (≥13 años) | Mixta por autor (CC0 / CC-BY; prohíbe scraping IA) | GLB/OBJ/FBX | [poly.pizza](https://poly.pizza) |
| **Mixamo** (Adobe) | Auto-rigging + animaciones humanas | Gratis con cuenta Adobe | Uso comercial permitido *(fuente secundaria Adobe Community; FAQ oficial 403 — no verificado directamente)* | FBX / GLB | [mixamo.com](https://www.mixamo.com) |
| **Blender** | Limpieza, decimación, bake, retopo, rigging | 100 % gratis | **GPL v3** (los `.glb` exportados son 100 % tuyos) | glTF 2.0 / GLB | [blender.org](https://www.blender.org) |

### Pipeline paso a paso hacia Godot 4 (PICO 4 Ultra)

1. **Generación base (comercial seguro):** generar el asset en **TRELLIS** (MIT) o **Hunyuan3D-2** (<1M MAU) y descargar **`.glb`**. Para props y prototipos usar **Kenney / Quaternius / Poly Haven / ambientCG** (CC0/QAL).
2. **Limpieza y optimización en Blender:** aplicar *Decimate* / *Remesh* apuntando a **≤ 10.000 triángulos por objeto** y **≤ 50.000 triángulos visibles por escena** (techo hardware citado en SDK PICO: < 1M triángulos/frame), recalcular normales, hornear texturas a atlas ≤ 1024×1024 o 2048×2048 y exportar como **glTF 2.0 Binary (`.glb`)** respetando orientación Godot (`+Y` arriba, `-Z` adelante).
3. **Animación (si aplica):** pasar el mesh humanoide por **Mixamo** (si el TOS aplica a tu proyecto) o packs riggeados de **Quaternius**, reimportar en Blender si hace falta convertir FBX → GLB.
4. **Importación optimizada en Godot 4:**
   - En la pestaña **Import** de las texturas/GLB: activar **VRAM Compressed** y **Detect 3D** (genera mipmaps y habilita compresión hardware **ASTC** en `project.godot` mediante `textures/vram_compression/import_etc2_astc=true`, ya activo en el repo).
   - Limitar `Texture Size Limit` (1024–2048 px) y habilitar generación de **Mesh LOD** para reducir triángulos a distancia.
5. **UI 3D y tipografía:** usar fuentes libres (p. ej. Google Fonts / Open Sans incluido en Godot), `Label3D` / `TextMesh` para rótulos ligeros, y `SubViewport` + `QuadMesh` para paneles complejos (manteniendo baja resolución de `SubViewport` y evitando actualizarlos todos los frames si están estáticos).

---

## 9. Voz e IA conversacional nativa

### Captura de audio verificada

- **En Godot 4 (ya iniciado en [`audio_capture_service.gd`](../godot-spatial-workspace/scripts/audio/audio_capture_service.gd)):** requiere `ProjectSettings` → `audio/driver/enable_input = true` (activo en [`project.godot:19`](../godot-spatial-workspace/project.godot#L19)), permiso `RECORD_AUDIO` en export + `OS.request_permissions()`, bus dedicado muteado (`"Record"`) con `AudioEffectCapture` (o `AudioEffectRecord`) + `AudioStreamMicrophone`.
- **En Android nativo (`AudioRecord`):** 44.1 kHz garantizado; 16 kHz no está garantizado en todos los dispositivos → **resampling a 16 kHz obligatorio** antes de Whisper/VAD ([Android AudioRecord](https://developer.android.com/reference/android/media/AudioRecord)).

### Componentes STT, VAD, LLM y TTS

| Componente | Opción | Ejecución | Tamaño / Límite / Costo | Latencia estimada | URL |
|---|---|---|---|---|---|
| **VAD** | **Silero VAD** (ONNX) | On-device o PC LAN | ~2 MB | < 1 ms/chunk | [github.com/snakers4/silero-vad](https://github.com/snakers4/silero-vad) |
| **STT local** | **whisper.cpp** (`base-q5_0`) | On-device (NDK/JNI/GDExtension) o PC LAN | 142 MB (pico ~388 MB RAM) | ~300–800 ms/frase | [whisper.cpp/models](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md) |
| **STT + TTS + VAD bundle** | **sherpa-onnx** (QNN/NNAPI NPU) | On-device Android (APK/JNI) | Variable (~50–200 MB) | Baja (aceleración NPU) | [github.com/k2-fsa/sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) |
| **STT ligero offline** | **Vosk** | On-device | ~50 MB (20+ idiomas incl. ES) | Muy baja | [alphacephei.com/vosk](https://alphacephei.com/vosk/) |
| **STT Android OS** | `SpeechRecognizer.createOnDeviceSpeechRecognizer()` | On-device (API 31+, PICO OS 5.x) | Incluido en sistema | Variable | [Android SpeechRecognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer) |
| **STT cloud gratis** | **Groq `whisper-large-v3-turbo`** | Cloud | Free: **20 RPM / 2.000 RPD / 7.200 s audio/h** | ~200–500 ms | [console.groq.com/docs/rate-limits](https://console.groq.com/docs/rate-limits) |
| **LLM local** | **Ollama / llama.cpp** (`qwen2.5:3b` / `llama3.2:3b`) | On-device (12 GB RAM) o PC LAN | 1,9–2,0 GB (Q4) | ~500 ms TTFT | [ollama.com/library/qwen2.5](https://ollama.com/library/qwen2.5) · [llama3.2](https://ollama.com/library/llama3.2) |
| **LLM cloud gratis** | **OpenRouter** (`:free`) / **Gemini** | Cloud | OpenRouter tiers gratis; Gemini: *RPM/RPD exactos no publicados (solo Grounding 1.500 RPD)* | ~300–800 ms | [openrouter.ai](https://openrouter.ai) · [ai.google.dev/.../rate-limits](https://ai.google.dev/gemini-api/docs/rate-limits) |
| **TTS local** | **Piper** / **Kokoro-82M** / **KittenTTS** | On-device o PC LAN | Piper ~63 MB (voces ES disponibles en HF) | ~100–300 ms | [rhasspy/piper-voices](https://huggingface.co/rhasspy/piper-voices) |
| **TTS Android OS** | `android.speech.tts.TextToSpeech` | On-device | Incluido | ~100–200 ms | [Android TextToSpeech](https://developer.android.com/reference/android/speech/tts/TextToSpeech) |
| **TTS cloud gratis** | **Groq Orpheus** | Cloud | Free: **10 RPM / 100 RPD** *(calidad ES: no verificada)* | ~200–400 ms | [console.groq.com/docs/rate-limits](https://console.groq.com/docs/rate-limits) |

### Comparativa de arquitecturas para Godot

1. **100 % On-Device (privacidad total, offline, ~800 ms–2 s):** cabe en los **12 GB de RAM** del PICO 4 Ultra usando **Silero VAD (2 MB) + `whisper.cpp base-q5_0` (142 MB) + LLM ≤3B Q4 (~2 GB) + Piper (63 MB)**. **No usar LLMs ≥7B** on-device (>4 GB comprime la memoria compartida GPU/CPU). Requiere puente Android JNI / GDExtension (p. ej. `sherpa-onnx` con NNAPI/QNN o `llama.cpp`).
2. **Híbrida PC en LAN por Wi-Fi 7 (recomendada para Godot hoy):** el visor captura audio en `AudioCaptureService`, envía PCM por **WebSocket** (`WebSocketPeer` nativo en Godot) al PC en la misma red (~5 ms RTT Wi-Fi 7), donde corren `faster-whisper` + **Ollama** (modelos 7B–14B con excelente español) + **Piper**, devolviendo chunks de audio al visor. Cero peso extra en el APK y latencia mínima.
3. **Cloud híbrida (Groq Whisper + Gemini/OpenRouter + Piper/Orpheus):** útil si no hay PC encendido; **nunca** incrustar API keys en el APK/repo (lección de [`AUDIT-IA-VOZ-STACK.md`](AUDIT-IA-VOZ-STACK.md)).

---

## 10. Performance, profiling y checklist de publicación en PICO Store

### Presupuesto y optimización en XR2 Gen 2 (GPU tile-based)

- **Cuello de botella principal:** **fill rate y overdraw**, no los vértices.
- **Regla de oro Godot XR:** **nunca** leer `screen_texture` en shaders/post-proceso a pantalla completa; obliga a copiar todo el framebuffer por ojo y desactiva optimizaciones XR ([xr_full_screen_effects](https://docs.godotengine.org/en/stable/tutorials/xr/xr_full_screen_effects.html)). Usar un *quad* frontal sin lectura de pantalla.
- **Orden de impacto:**
  1. **Foveación (`vrs_mode = VRS_XR`) + Render Target Scale:** en `project.godot` actualmente `openxr/foveation_level=0`; subir a nivel medio/alto (fijo en renderer **Mobile**, ya que foveación dinámica en Godot aplica al renderer **Compatibility**).
  2. **Refresco:** fijar **72 Hz en MR** (`13,89 ms`) para alinear con el compositor VST.
  3. **Transparencias y paneles UI:** limitar áreas alpha-blended grandes; reducir resolución de `SubViewport` y usar `update_mode = UPDATE_WHEN_VISIBLE` o bajo demanda en paneles inactivos.
  4. **Geometría y draw calls:** agrupar instancias repetidas con `MultiMeshInstance3D` (como ya hace [`hand_visuals.gd`](../godot-spatial-workspace/scripts/xr/hand_visuals.gd)), usar **Mesh LOD**, luz horneada (*Static Lightmaps*) y precompilar shaders al exportar.

| Métrica | Objetivo | Herramienta / ajuste | Fuente |
|---|---|---|---|
| Tiempo de frame | ≤ 11,11 ms (90 Hz) / ≤ 13,89 ms (72 Hz MR) | Godot Profiler (*Frame Time* vs *Physics Time*) | [godot/the_profiler](https://docs.godotengine.org/en/stable/tutorials/scripting/debug/the_profiler.html) |
| Fill rate / overdraw | Minimizar píxeles sombreados | Test de escala de resolución / *Depth Prepass* | [godot/gpu_optimization](https://docs.godotengine.org/en/stable/tutorials/performance/gpu_optimization.html) |
| Foveación en Godot | `vrs_mode = VRS_XR` + `foveation_level` 2–3 | Project Settings → XR → OpenXR | [godot/openxr_settings](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_settings.html) |
| Resolución adaptativa nativa | Escala dinámica por carga GPU | `XR_PICO_adaptive_resolution` (SDK nativo) | [pico/adaptive-resolution](https://developer.picoxr.com/document/native/adaptive-resolution/) |
| Profiling profundo GPU/CPU | Trazas por draw call y timeline | RenderDoc, Snapdragon Profiler, Perfetto, Godot Remote Debugger | [pico/resources](https://developer.picoxr.com/resources/) |

### Checklist de publicación en PICO Store (distribución fuera de China continental)

- [ ] **APK 64-bit (`arm64-v8a`)**: obligatorio desde el **20-10-2025**.
- [ ] **SDK versions:** `minSdkVersion` **29** si declaras PICO 4 / Neo 3, o **≤ 34** si declaras solo PICO 4 Ultra (`export_presets.cfg` actual tiene `min_sdk=24` y `target_sdk=35` — ajustar antes de subir); `targetSdkVersion ≥ 23`.
- [ ] **Package name y firma:** `packageName` y keystore release constantes entre actualizaciones (el proyecto ya usa `com.spatialworkspace.pico`, evitar prefijos prohibidos: `com.unity.*`, `com.vr.*`, `com.xr.*`, `com.DefaultCompany.*`, `com.test.*`, `com.epicgames.*`).
- [ ] **Tamaño:** ≤ 3 GB por subida / ≤ 4 GB paquete (OBB opcional ≤ 4 GB).
- [ ] **Assets de ficha:** icono 1024×1024, póster 2560×1440 o 1024×1024, 4–7 capturas 2560×1440, hasta 3 MP4 1080p/1440p (≤ 100 MB cada uno).
- [ ] **Cumplimiento legal:** clasificación **IARC** (gratuita), Política de Privacidad pública indicando ubicación de datos, Términos de Servicio, sin publicidad ni monetización indebida de datos del SDK.
- [ ] **Tiempos de revisión:** **5–7 días laborables**; publicaciones nuevas salen en lotes los **jueves (UTC+8)** ([developer.picoxr.com/document/distribute/](https://developer.picoxr.com/document/distribute/)).
- [ ] **Alternativas sin tienda:** **Sideload por ADB** (con Modo Desarrollador activado en PICO) o **PICO Lab** para betas.

---

## 11. Repositorios y proyectos de referencia XR (sin Unity/Unreal)

| Proyecto / repo | Qué resuelve | Licencia | Qué reutilizar directamente | URL |
|---|---|---|---|---|
| **`GodotVR/godot_openxr_vendors`** | Loaders/manifests PICO, AndroidXR trackables y scene meshing en Godot 4 | *(Conflicto MIT vs Apache-2.0 en fuentes; verificar `LICENSE` en repo)* | Manifest PICO (`PR #325` permiso espacial PICO), demos AndroidXR de trackables y mesh | [github.com/GodotVR/godot_openxr_vendors](https://github.com/GodotVR/godot_openxr_vendors) |
| **`GodotVR/godot-xr-tools`** | Locomoción, grab, `viewport_2d_in_3d.tscn`, `function_pointer.tscn` | MIT *(verificar archivo `LICENSE`)* | Patrón de punteros láser y proyección de UI 2D sobre `QuadMesh` 3D | [github.com/GodotVR/godot-xr-tools](https://github.com/GodotVR/godot-xr-tools) |
| **`GodotVR/spatialize`** | Adaptar apps 2D/3D a contenedores espaciales OpenXR | *(No verificada)* | Ideas de ventanas y bounds espaciales en Godot 4 | [github.com/GodotVR/spatialize](https://github.com/GodotVR/spatialize) |
| **`GodotVR/godot-xr-template`** | Plantilla preconfigurada con OpenXR + XR Tools | *(No verificada)* | Estructura base de escena XR | [github.com/GodotVR/godot-xr-template](https://github.com/GodotVR/godot-xr-template) |
| **`GodotVR/3d-endless-runner`** & **`Starter-Kit-3D-Platformer`** | Demos "spatialized" de juegos/apps en MR | *(No verificada)* | Escala en MR y manejo de contenedores espaciales | [github.com/GodotVR](https://github.com/GodotVR) |
| **`godotengine/godot-demo-projects` (`xr/openxr_hand_tracking_demo`)** | Rig Humanoid Skeleton + `XRHandModifier3D` + gestures | MIT | Malla de mano riggeada y setup `XRHandModifier3D` | [openxr_hand_tracking_demo](https://github.com/godotengine/godot-demo-projects/tree/master/xr/openxr_hand_tracking_demo) |
| **`picoxr/support`** | Demos C++ OpenXR nativas oficiales (`OpenXR_VideoPlayer_Demo`, `CloudXR`) | *(No verificada)* | `MainActivity.java`, `CMakeLists.txt`, `openxr_pico.h` y carga `openxr_loader` | [github.com/picoxr/support](https://github.com/picoxr/support) |
| **`casiez/OneEuroFilter`** | Filtro adaptativo anti-jitter para tracking de manos/cabeza | BSD *(no verificado en repo)* | Portar fórmula en ~30 líneas GDScript para suavizar puntas de dedos | [github.com/casiez/OneEuroFilter](https://github.com/casiez/OneEuroFilter) |
| **`KhronosGroup/OpenXR-Inventory`** | Matriz real de extensiones reportadas por cada runtime | Apache-2.0 *(no verificado)* | Verificar qué extensiones declara el PICO 4 Ultra por firmware | [OpenXR-Inventory](https://github.khronos.org/OpenXR-Inventory/extension_support.html#bytedance_pico_4_ultra) |

*(Actividad reciente / último commit de estos repos: no verificada en esta consolidación).*

---

## 12. Plan de implementación sobre `godot-spatial-workspace`

Mapeo directo del estado actual del repositorio al roadmap completo de una app MR avanzada en PICO 4 Ultra:

| Área / Módulo | Estado actual en el repo | Archivo(s) clave | Próximo paso concreto |
|---|---|---|---|
| **Build & CI PICO** | **Activo** (`4.7.2-stable`, vendors `5.1.0-stable`, APK debug ARM64) | [`.github/workflows/build-xr.yml`](../.github/workflows/build-xr.yml), [`export_presets.cfg`](../godot-spatial-workspace/export_presets.cfg) | Actualizar vendors a `5.2.0-stable`; revisar `min_sdk=29` y `target_sdk=34` cuando se apunte a PICO Store |
| **Passthrough & Recenter** | **Activo** (`ALPHA_BLEND` + `transparent_bg` + `center_on_hmd`) | [`xr_manager.gd`](../godot-spatial-workspace/scripts/xr/xr_manager.gd) | Añadir indicador/switch visual MR↔VR y probar rendimiento `Mobile` vs `Compatibility` en visor |
| **Manos y gestos** | **Parcial** (26 joints con `MultiMesh`, `XR_EXT_hand_interaction` en action map) | [`hand_visuals.gd`](../godot-spatial-workspace/scripts/xr/hand_visuals.gd), [`openxr_action_map.tres`](../godot-spatial-workspace/openxr_action_map.tres) | Conectar pinch/grasp con histéresis + `OneEuroFilter`, manejar transición `UNOBSTRUCTED` ↔ `CONTROLLER` y añadir malla riggeada (`XRHandModifier3D`) |
| **Oclusión y Room Awareness** | **Parcial** (planos detectados con `OpenXRPlaneTracker`, pero material sin `depth_draw_always`) | [`spatial_environment.gd`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66) | **Fix inmediato:** corregir shader oclusor para escribir profundidad real sin tapar el passthrough; anclar paneles a mesas/paredes detectadas |
| **Portal en pared** | **Pendiente** | [`spatial_environment.gd`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd) | Tomar el plano vertical más grande y aplicar **stencil shader** nativo de Godot 4.5+ (`stencil_mode write/read`) |
| **Assets 3D e iluminación** | **Pendiente** | `godot-spatial-workspace/assets/` | Importar un modelo `.glb` generado con **TRELLIS / Hunyuan3D-2** optimizado en Blender (≤10k tris, ASTC, LOD) sobre el plano de piso |
| **Voz + IA nativa** | **Parcial** (`AudioCaptureService` con VAD RMS + `RECORD_AUDIO`) | [`audio_capture_service.gd`](../godot-spatial-workspace/scripts/audio/audio_capture_service.gd) | Conectar buffer de audio por `WebSocketPeer` a servidor LAN (`faster-whisper` + `Ollama` + `Piper`) o JNI `sherpa-onnx` |
| **Performance y foveación** | **Sin tuning** (`foveation_level=0` en `project.godot`) | [`project.godot`](../godot-spatial-workspace/project.godot#L39-L42) | Activar `openxr/foveation_level` = 2–3 con `VRS_XR`, perfilar con Godot Profiler / RenderDoc a 72 Hz MR |

### Top 5 hitos inmediatos sugeridos

1. **Corregir oclusión real en [`spatial_environment.gd`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66)** (añadir escritura real al depth buffer / prueba en PICO 4 Ultra tras `adb shell pm grant ... SPATIAL_DATA`).
2. **Habilitar foveación (`openxr/foveation_level`) y validar `Mobile` vs `Compatibility`** midiendo frame time ≤ 13,89 ms a 72 Hz en visor.
3. **Cerrar el ciclo de manos** con conmutación automática `hand_tracking_source` (`UNOBSTRUCTED` vs `CONTROLLER`) + filtro 1€ e histéresis en pinch/grasp.
4. **Prototipar el portal stencil en pared real** aprovechando el stencil nativo de Godot 4.7 sobre el mayor `OpenXRPlaneTracker` vertical.
5. **Conectar [`audio_capture_service.gd`](../godot-spatial-workspace/scripts/audio/audio_capture_service.gd)** vía `WebSocketPeer` a un backend LAN gratuito (`faster-whisper` + `Ollama qwen2.5:3b` + `Piper` ES).

---

## 13. Fuentes consolidadas

### Godot 4 XR y rendimiento
- Godot XR Tutorials (`setting_up_xr`, `deploying_to_android`, `ar_passthrough`, `openxr_hand_tracking`, `openxr_spatial_entities`, `openxr_settings`, `xr_full_screen_effects`): <https://docs.godotengine.org/en/stable/tutorials/xr/>
- `XRHandTracker`: <https://docs.godotengine.org/en/stable/classes/class_xrhandtracker.html>
- Godot OpenXR Vendors v5.2.0 y manual AndroidXR (`trackables`, `scene_meshing`, `installation`): <https://github.com/GodotVR/godot_openxr_vendors> · <https://godotvr.github.io/godot_openxr_vendors/>
- PICO `AndroidManifest.xml` en plugin vendors: <https://github.com/GodotVR/godot_openxr_vendors/blob/master/plugin/src/pico/AndroidManifest.xml>
- Godot Performance (`the_profiler`, `gpu_optimization`, `using_multimesh`, `optimizing_3d_performance`, `pipeline_compilations`): <https://docs.godotengine.org/en/stable/tutorials/performance/index.html>
- Godot 3D Import, Text & LOD: <https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes.html> · <https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html>

### PICO 4 Ultra, OpenXR nativo y Sense Pack
- PICO 4 Ultra specs oficiales: <https://www.picoxr.com/global/products/pico4-ultra/specs>
- PICO OpenXR Mobile SDK v2 (native Android setup): <https://sdk.picovr.com/docs/OpenXRMobileSDKv2/en/chapter_four.html>
- PICO Native OpenXR Quickstart & Performance/Adaptive Resolution: <https://developer.picoxr.com/document/native/openxr-sdk-quickstart/> · <https://developer.picoxr.com/document/native/adaptive-resolution/>
- PICO OpenXR 1.1 & Android Loader: <https://developer.picoxr.com/news/openxr-standard-1point1/> · <https://developer.picoxr.com/news/muz6s63x/>
- Khronos OpenXR 1.1 Inventory (PICO 4 Ultra): <https://github.khronos.org/OpenXR-Inventory/extension_support.html#bytedance_pico_4_ultra>
- Extensiones PICO 4 Ultra (referencia comunitaria): <https://pico.crx.moe/docs/pico-openxr/supported-extensions/>
- PICO Sense Pack & OpenXR Guides (`sense-pack-overview`, `spatial-data-permission-control`, `seethrough`, `spatial-anchors`, `shared-spatial-anchors`, `spatial-mesh`, `scene-capture`, `mr-safeguard`, `fixed-foveated-rendering`): <https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/> · <https://developer.picoxr.com/document/pico-unity-openxr-guide/passthrough/>
- PICO Spatial SDK (Kotlin / PICO OS 6): <https://developer.picoxr.com/document/spatial-sdk/>
- PICO Store Distribution & Review: <https://developer.picoxr.com/document/distribute/>
- OpenXR 1.0 Spec (`XrHandJointEXT`): <https://registry.khronos.org/OpenXR/specs/1.0/man/html/XrHandJointEXT.html>
- Repos nativos y demos: <https://github.com/picoxr/support> · <https://github.com/godotengine/godot-demo-projects/tree/master/xr/openxr_hand_tracking_demo> · <https://github.com/casiez/OneEuroFilter>
- Jetpack XR (AndroidX): <https://developer.android.com/jetpack/androidx/releases/xr-runtime.md.txt>

### Assets 3D, Voz e IA
- 3D IA y librerías: <https://github.com/microsoft/TRELLIS> · <https://github.com/Tencent-Hunyuan/Hunyuan3D-2> · <https://www.tripo3d.ai/pricing> · <https://www.meshy.ai/pricing> · <https://polyhaven.com> · <https://ambientcg.com> · <https://kenney.nl> · <https://quaternius.com> · <https://poly.pizza>
- Audio / Voz / LLM: <https://docs.godotengine.org/en/stable/tutorials/audio/recording_with_microphone.html> · <https://developer.android.com/reference/android/media/AudioRecord> · <https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md> · <https://github.com/k2-fsa/sherpa-onnx> · <https://github.com/snakers4/silero-vad> · <https://huggingface.co/rhasspy/piper-voices> · <https://console.groq.com/docs/rate-limits> · <https://ai.google.dev/gemini-api/docs/rate-limits> · <https://ollama.com/library/qwen2.5>

### Documentos internos relacionados
- Guía detallada N1 (Godot + PICO): [`reports/godot-pico4-ultra-mr-guide.md`](../reports/godot-pico4-ultra-mr-guide.md)
- Plan visionOS / hand tracking previo: [`docs/GODOT-PICO-VISIONOS-PLAN.md`](GODOT-PICO-VISIONOS-PLAN.md)
- Auditoría previa de voz/IA WebXR: [`docs/AUDIT-IA-VOZ-STACK.md`](AUDIT-IA-VOZ-STACK.md)

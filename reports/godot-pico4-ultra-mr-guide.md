# Guía MR nativa para PICO 4 Ultra con Godot 4 (OpenXR)

## Resumen

- **Godot 4.7.2 + OpenXR Vendors v5.2.0** es la base recomendada; el plugin provee `AndroidManifest.xml` para PICO y habilita passthrough, hand tracking, anclas persistentes y mesh vía OpenXR core + AndroidXR.
- **Renderer Mobile** es el prescrito por el plugin (wizard) para Godot 4.7+, aunque la doc de Godot sugiere Compatibility (OpenGL) para Android XR; probar ambos y medir rendimiento.
- **Export Gradle + vendor "Pico XR Features"** genera APK firmado listo para ADB; no hay extensión GDExtension específica PICO en el plugin (solo manifest), así que capacidades avanzadas (Sense Pack: anchors compartidos, safeguard, mesh) dependen del runtime PICO OS 5.7+ y XR_ANDROID_*.

---

## Tabla: Concepto → Setting / API → URL

| Concepto | Setting / API | URL |
|---|---|---|
| Versión Godot estable | 4.7.2 | https://godotengine.org/download |
| Plugin OpenXR Vendors | v5.2.0-stable (requiere Godot 4.6+) | https://github.com/GodotVR/godot_openxr_vendors/releases/tag/v5.2.0-stable |
| Instalación plugin | `Install Android Build Templates` → copiar `addons/godotopenxrvendors` | https://godotvr.github.io/godot_openxr_vendors/getting-started/installation.html |
| Manifest PICO | `pvr.app.type=vr`, `pvr.sdk.version=OpenXR`, `pxr.sdk.version_code=5800` | https://github.com/GodotVR/godot_openxr_vendors/blob/master/plugin/src/pico/AndroidManifest.xml |
| Renderer recomendado (plugin) | Mobile (wizard setup) | https://github.com/GodotVR/godot_openxr_vendors/releases/tag/v5.2.0-stable |
| Export Gradle + XR Mode | `Use Gradle Build` + `XR Mode: OpenXR` + `Pico XR Features` | https://docs.godotengine.org/en/stable/tutorials/xr/deploying_to_android.html |
| Passthrough (AR) | `environment_blend_mode = ALPHA_BLEND` + `Viewport.transparent_bg = true` | https://docs.godotengine.org/en/stable/tutorials/xr/ar_passthrough.html |
| Hand tracking OpenXR | Project Settings → XR → OpenXR → Enable Hand Tracking + `XR_EXT_hand_interaction` | https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html |
| Nodos mano (por mano) | `XRNode3D(tracker=/user/hand_tracker/left\|right)` → `XRHandModifier3D` | https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html#hand-tracking-node |
| Spatial Entities core | Project Settings → OpenXR → Spatial Entities: Enabled, Anchors, Persistent, Planes | https://docs.godotengine.org/en/stable/tutorials/xr/openxr_spatial_entities.html |
| AndroidXR Trackables (planes, objetos, raycast, anchors persistentes) | Project Settings → OpenXR → AndroidXR → Trackables, Trackables Object, Raycast, Anchor Persistence | https://godotvr.github.io/godot_openxr_vendors/manual/androidxr/trackables.html |
| AndroidXR Scene Meshing | Project Settings → OpenXR → AndroidXR → Scene Meshing (Advanced) + permiso `SCENE_UNDERSTANDING_FINE` | https://godotvr.github.io/godot_openxr_vendors/manual/androidxr/scene_meshing.html |
| Build templates Android | `Project → Install Android Build Templates` (Gradle) | https://docs.godotengine.org/en/stable/tutorials/xr/deploying_to_android.html#gradle-android-build |
| APK firmado + ADB | Export → `Runnable` + `Use Gradle Build` → `adb install -r build/outputs/.../app-release.apk` | https://docs.godotengine.org/en/stable/tutorials/xr/deploying_to_android.html |

---

## Pasos de Setup

1. **Instalar Godot 4.7.2** (std, no .NET) + **OpenJDK 17** + **Android Studio** (SDK + NDK). Configurar SDK path en *Editor → Editor Settings → Export → Android*.
2. **Crear proyecto** con renderer **Mobile** (Project Settings → Rendering → Renderer → Mobile).
3. **Habilitar OpenXR**: Project Settings → XR → OpenXR → Enabled; XR → Shaders → Enabled; *Save & Restart*.
4. **Instalar build templates Android**: *Project → Install Android Build Templates* (crea carpeta `android/` con Gradle).
5. **Descargar OpenXR Vendors v5.2.0** (AssetLib o GitHub releases) y copiar `addons/godotopenxrvendors` al proyecto.
6. **Configurar export preset Android**:
   - Add → Android → nombre "PICO 4 Ultra"
   - ✅ Use Gradle Build
   - XR Mode → **OpenXR**
   - XR Features → **Pico XR Features**
   - Abajo: **Pico XR Features** → Passthrough, Hand Tracking, etc. según necesidad
   - ✅ Runnable
7. **Project Settings → OpenXR** habilitar:
   - Hand Tracking + `XR_EXT_hand_interaction` (para pinch/grasp/poke unificados)
   - Spatial Entities: Enabled, Spatial Anchors, Persistent Anchors, Plane Tracking, Built-in detection
   - AndroidXR (si runtime lo soporta): Trackables, Trackables Object, Raycast, Anchor Persistence, Scene Meshing
8. **Escena XR base**: `XROrigin3D` → `XRCamera3D` + `XRController3D` (izq/der). Script en root: `XRServer.find_interface("OpenXR")` + `get_viewport().use_xr = true`.
9. **Passthrough**: en runtime `xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND` + `viewport.transparent_bg = true`. Verificar `get_supported_environment_blend_modes()`.
10. **Manos**: bajo `XROrigin3D` → `XRNode3D(tracker="/user/hand_tracker/left", pose="default", show_when_tracked=true)` → malla riggeada (Humanoid Skeleton, demo `openxr_hand_tracking_demo`) → `XRHandModifier3D(hand_tracker="/user/hand_tracker/left")`. Repetir para derecha. Bone Update = `Rotation Only` para tamaño fijo.
11. **Anclas/Planes/Mesh**: usar `OpenXRSpatialAnchorCapability`, `OpenXRPlaneTracker`, `OpenXRAndroidSceneMeshing` según doc; o built-in manager (`SpatialEntitiesManager` del tutorial).
12. **Build & Run**: *Project → Export → Export Project* → APK en `build/outputs/`. `adb install -r app-release.apk`. En PICO: Developer Mode + ADB over Wi-Fi (o USB).

---

## Limitaciones / Riesgos

| Riesgo | Detalle | Mitigación |
|---|---|---|
| **Sin GDExtension PICO** | Plugin solo incluye `AndroidManifest.xml`; no wrappers de extensiones Sense Pack (shared anchors, safeguard, mesh nativo) | Probar capacidades via `OpenXRSpatialEntityExtension.is_spatial_anchor_supported()` y AndroidXR APIs en dispositivo |
| **Renderer conflictivo** | Doc Godot: Compatibility (OpenGL) para Android XR; Plugin wizard: Mobile para 4.7+ | Benchmarkear ambos en PICO 4 Ultra; Mobile suele ganar en Vulkan standalone |
| **Passthrough no garantizado** | Requiere `XR_ENV_BLEND_MODE_ALPHA_BLEND` soportado por runtime PICO; no documentado públicamente | Verificar `get_supported_environment_blend_modes()` al iniciar; fallback a OPAQUE |
| **Hand tracking: manos XOR mandos** | PICO OS no permite tracking simultáneo; `hand_tracking_source` puede ser `UNKNOWN` | Implementar selector modo manos/mandos en UI; detectar `HAND_TRACKING_SOURCE_CONTROLLER` vs `UNOBSTRUCTED` |
| **AndroidXR ≠ PICO seguro** | `XR_ANDROID_trackables` / `XR_ANDROID_scene_meshing` son extensiones Google/AndroidXR; PICO puede no exponerlas | Tratar AndroidXR como *optional*; usar OpenXR Spatial Entities core (planes, anchors) como base portable |
| **Permisos runtime** | `SCENE_UNDERSTANDING_COARSE/FINE` requieren prompt usuario; Trackables/Mesh no funcionan sin grant | Conectar `SceneTree.on_request_permissions_result` y lanzar discovery tras grant |
| **Export Gradle + vendor único** | No mezclar vendors en mismo preset; PICO + Meta requieren presets separados | Crear preset "PICO 4 Ultra" dedicado; no activar Meta/HTC simultáneamente |
| **Firmado release** | `keystore` debug solo para test; store requiere keystore propio + `v2` signing | Configurar `Project → Export → Android → Keystore` release antes de build final |

---

## Fuentes

- Godot 4.7 XR docs: `setting_up_xr`, `deploying_to_android`, `ar_passthrough`, `openxr_hand_tracking`, `openxr_spatial_entities`, `openxr_settings` — https://docs.godotengine.org/en/stable/tutorials/xr/
- Godot OpenXR Vendors v5.2.0: releases, getting-started, manual (PICO manifest, AndroidXR trackables, scene meshing, hand/body tracking, hybrid apps) — https://github.com/GodotVR/godot_openxr_vendors / https://godotvr.github.io/godot_openxr_vendors/
- PICO manifest en plugin: `plugin/src/pico/AndroidManifest.xml` — https://github.com/GodotVR/godot_openxr_vendors/blob/master/plugin/src/pico/AndroidManifest.xml
- Plan interno referenciado: `docs/GODOT-PICO-VISIONOS-PLAN.md` (líneas 5-11, 27-64, 88-100)
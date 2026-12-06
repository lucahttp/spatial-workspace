# Guía Técnica y Arquitectura Multi-Visor en Godot 4 (PICO 4 Ultra First)

> Guía consolidada (diciembre de 2026) para mantener **una experiencia espacial unificada** desde un único codebase en [`godot-spatial-workspace`](../godot-spatial-workspace/README.md) con **PICO 4 Ultra como foco principal**, escalando limpiamente a **7 familias de dispositivos**:
>
> 1. **PICO 4 Ultra** *(foco principal)*
> 2. **PICO Project Swan = PICO Space Pro** *(PICO OS 6)*
> 3. **Samsung Galaxy XR** *(Android XR)*
> 4. **Meta Quest 3 / 3S / Pro** *(Meta Horizon OS)*
> 5. **Meta VR Glasses** *(+ aclaración sobre Ray-Ban Display y Orion)*
> 6. **Apple Vision Pro** *(visionOS — Godot 4.8 nativo)*
> 7. **Valve Steam Frame** *(SteamOS 3 + SteamVR OpenXR)*
>
> Todo hecho no confirmado en fuentes oficiales leídas o dependiente de pruebas en hardware físico aparece marcado explícitamente como *(no verificado)*.

---

## 1. Resumen ejecutivo y estrategia de dos carriles (PICO 4 Ultra first)

El código actual de `godot-spatial-workspace` ya cuenta con una base portable muy sólida en [`xr_manager.gd`](../godot-spatial-workspace/scripts/xr/xr_manager.gd): separa `GRIP` (agarrar/mover) de `TRIGGER` (activar controles), usa passthrough genérico por `environment_blend_mode`, lee manos en `/user/hand_tracker/` y proyecta planos con `OpenXRPlaneTracker`. Sin embargo, nuestra auditoría cruzó el código y el CI real con los requisitos de los 7 dispositivos y reveló **dos carriles de motor obligatorios** y **varios bugs/trampas inmediatos**.

### Estrategia de dos carriles

- **Carril A — Producción hoy (`Godot 4.7.2-stable` + `godot_openxr_vendors` `5.2.0-stable`):**
  - Cubre **PICO 4 Ultra** (foco principal), **PICO Space Pro / Project Swan** (vía **APK único OpenXR 1.1 ARM64**), **Meta Quest 3 / 3S / Pro**, preparación para **Meta VR Glasses** (Horizon OS SDK v207 ya disponible; hardware en Spring 2027), **Samsung Galaxy XR** (Android XR, preset separado con Min SDK 34) y **Valve Steam Frame** (Linux ARM64 en Steam Linux Runtime 3.0 + APK vía `adb_lepton`).
  - Hoy `godot-spatial-workspace/addons/` **no tiene el plugin instalado en el repo**; solo lo descarga el CI ([`build-xr.yml`](../.github/workflows/build-xr.yml)) en versión `5.1.0-stable`, por lo que opciones como `meta_xr_features/*` del preset Quest están hoy inertes localmente. Actualizar a **`5.2.0-stable`** (10-nov-2026) desbloquea loader unificado, AndroidXR `Trackables`/`SceneMeshing`, Meta depth/SpaceWarp y mejoras de runtime.
- **Carril B — Expansión inmersiva (`Godot 4.8`, aún en desarrollo / hito abierto):**
  - **Apple Vision Pro inmersivo** requiere **`Godot 4.8`** (`modules/visionos_xr`, PR `#109975` mergeado el 05-08-2026, basado en ARKit + CompositorServices, interfaz `"visionOS"`, SDK visionOS 26.0). Godot `4.7.2-stable` solo exporta visión plana (`Window`), y el antiguo camino `GodotVision`/RealityKit está archivado/muerto.
  - También desbloquea `XR_EXT_spatial_container` para **Android XR Spatial Containers** (`4.8-dev` + vendors `5.2+`).

### Bugs y trampas críticas detectadas en el repositorio actual

1. **Bug grave en CI (`build-quest`):** [`build-xr.yml:256-274`](../.github/workflows/build-xr.yml#L256-L274) inyecta metadatos `pvr.*` de PICO dentro del APK de Meta Quest.
2. **Workaround frágil de visionOS en CI:** [`build-xr.yml:345-350`](../.github/workflows/build-xr.yml#L345-L350) fabrica `visionos.zip` renombrando `ios.zip`, mientras [`export_presets.cfg:105-107`](../godot-spatial-workspace/export_presets.cfg#L105-L107) mantiene claves muertas (`xr/realitykit=true`, `capabilities/*`).
3. **Oclusión rota en `spatial_environment.gd`:** [`spatial_environment.gd:62-66`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66) usa `render_mode unshaded, shadow_to_opacity;` sin `depth_draw_always`, lo que impide escribir profundidad real para ocultar objetos virtuales detrás de muebles/paredes reales.
4. **Trampa de enum en Meta Quest (`export_presets.cfg:71`):** `meta_xr_features/hand_tracking=1` significa *Optional* en Meta (mientras en PICO `1` significa *Low frequency*), y además falta `permissions/camera` (`horizonos.permission.HEADSET_CAMERA`) para passthrough real en Horizon OS.
5. **Pantalla negra garantizada en visionOS inmersivo (`scenes/main.tscn`):** [`main.tscn:90-92`](../godot-spatial-workspace/scenes/main.tscn#L90-L92) deja `XRCamera3D.near` en el default `0.05` (CompositorServices requiere **`>= 0.1`** o no renderiza nada), y [`main.tscn:54-55`](../godot-spatial-workspace/scenes/main.tscn#L54-L55) usa `Color(0.023, 0.031, 0.062, 1)` opaco (en visionOS cualquier color distinto de `Color(0,0,0,0)` renderiza aditivo sobre passthrough).

---

## 2. Matriz maestra de paridad de capacidades (7 plataformas × 14 ejes)

| Eje | PICO 4 Ultra *(Foco)* | PICO Space Pro *(Project Swan)* | Samsung Galaxy XR | Meta Quest 3 / 3S / Pro | Meta VR Glasses | Apple Vision Pro | Valve Steam Frame |
|---|---|---|---|---|---|---|---|
| **Estado (dic-2026)** | En venta | Lanzado en China 02-dic-2026; global sin fecha | En venta desde 21-oct-2025 (EE. UU.) | En venta | Oficial Connect sep-2026; SDK v207; HW **Spring 2027** | En venta | Anunciado; reservas sep-2026 |
| **SoC / Hardware** | Snapdragon XR2 Gen 2 · 12 GB · ~580 g AIO | Dual-chip Snapdragon 3 nm *(modelo exacto no verificado)* + Luna · 264 g visor + 390 g unidad | Snapdragon XR2+ Gen 2 | XR2 Gen 2 (Q3/3S) / XR2+ (Pro) | Puck + gafas ~100 g · SoC *"XR2 Gen 3"* (docs) / *"Reality Elite"* (newsroom) | Apple M2 + R1 | Standalone + streaming PC VR wireless |
| **Display / PPD / FOV** | LCD 2160×2160/ojo (render 1920×1920) · ~20 PPD · 105° H · 90 Hz (72 Hz MR) | Micro-OLED 3840×3552/ojo · **~40–45 PPD** · 105°×85° · 90 Hz | Micro-OLED 3552×3840 *(FOV/Hz oficiales no verificados)* | LCD ~25 PPD (Q3) · 110°×96° · 72/90/120 Hz | Micro-OLED 5K · **37 PPD** · **70°×66°** (safe area **58°×54°**) · periferia abierta | Micro-OLED | 4 cámaras mono ext + 2 int ET · 72–144 Hz |
| **SO / Runtime** | PICO OS 5.x · OpenXR 1.1 (≥5.12.0U) | **PICO OS 6** · OpenXR 1.1 (+ PICO Spatial SDK) | Android XR · OpenXR 1.1 | Meta Horizon OS · OpenXR | Meta Horizon OS · OpenXR | visionOS 26.0+ · ARKit + CompositorServices | SteamOS 3 (KDE) · SteamVR OpenXR |
| **Versión Godot** | **4.7.2** + Vendors `5.2.0` | **4.7.2** + Vendors `5.2.0` | **4.7.2** (≥4.6.2; 4.8-dev para Spatial Containers) | **4.7.2** + Vendors `5.2.0` | **4.7.2** + GDExtension/OpenXR nativo | **4.8** (`modules/visionos_xr`, interfaz `"visionOS"`; 4.7 solo `Window` plano) | **4.7.2** (perfil desde 4.6 beta 1; vendors ≥4.2.3 en Linux ARM64) |
| **Passthrough MR** | Color VST `ALPHA_BLEND` | Color <10 ms con foco por mirada | Color `ALPHA_BLEND` (+ passthrough mesh) | Color `XR_FB_passthrough` (`ALPHA_BLEND` / capa) | `XR_ENVIRONMENT_BLEND_MODE_OPAQUE` + capa `XR_FB_passthrough` *(no `ADDITIVE`)* | `IMMERSION_STYLE_MIXED` + fondo `Color(0,0,0,0)` | **Monocromo** (color solo con accesorio Arcturus 5K HDR sin API cámara) |
| **Hand Tracking** | 26 joints `XR_EXT_hand_tracking` + `hand_interaction_ext` (**manos XOR mandos**) | Manos + ojo + cara | `XR_EXT_hand_tracking` + `hand_interaction_ext` | `XR_EXT_hand_tracking` + **multimodal manos+mandos** (`XR_META_simultaneous_*`) | Manos + **gaze + pinch** | `/user/hand_tracker/left|right` (25 joints ARKit), **pinch solo emite `trigger_click`** | **Sin hand tracking OpenXR** (solo dedos capacitivos en mandos) |
| **Eye Tracking / Foveación** | **No** · FFR fijo (`VRS_XR`) | **Sí** (4 cámaras ET) + ETFR (`viewport_feathering`) | **Sí** (`/user/eyes_ext`) | Solo Quest Pro (ET); FFR + subsampled en Q3/3S | **Sí** (gaze + ETFR con permiso) | **Sí** (`/user/eyes_ext`, pose `default`) | **Sí** (`XR_META_foveation_eye_tracked` + foveated streaming) |
| **Controladores** | 2× 6DoF (de serie) | 6DoF opcionales (699 ¥) | Opcionales (`samsung/odyssey_controller`) | Touch Plus (de serie) | **Opcionales** (exigirlos bloquea app en Store) | **Ninguno** (solo `left_hand`/`right_hand` reservados) | Frame Controller (de serie) |
| **Room / Planos / Depth** | `OpenXRPlaneTracker` + `SPATIAL_DATA` (sin depth/scene mesh en Godot PICO) | Spatial Engine + OpenXR *(extensiones OS 6 no detalladas públicamente)* | `XR_EXT_spatial_entity` + `OpenXRAndroidSceneMeshing` + `XR_ANDROID_environment_depth` | `OpenXRFbSceneManager` + **`XR_META_environment_depth`** (oclusión real) | MRUK / Scene (puck); sin semántica vía gaze | **Sin API** en `visionos_xr` (solo origin/play area) | **Sin API** oficial de planos o depth |
| **Anchors** | Locales persistentes (`SPATIAL_DATA`) | Sí (OpenXR + Spatial Engine) | `XR_EXT_spatial_entity` + persistencia | `OpenXRFbSpatialAnchorManager` (persistentes y compartidos) | MRUK / Scene *(no verificado en hardware)* | **Sin API** en `visionos_xr` | **No** (sin extensión oficial) |
| **Paradigma de Input** | Mandos+Rayo **XOR** Manos+Pinch/Grasp | Gaze+Pinch / Manos / Mandos opc. | Gaze+Pinch / Manos / Mandos opc. | Mandos + Manos (incluso simultáneos) | **Gaze + Pinch** (mandos opc.) | **Gaze (`/user/eyes_ext`) + Pinch (`trigger_click`)** | **Mandos + Rayo** + Gaze para foveación |
| **Build / Distribución** | APK `arm64-v8a` (PICO Store / ADB) | Mismo APK `arm64-v8a` (PICO OS 6) | APK/AAB `arm64-v8a` Min SDK 34 (Play Console XR) | APK `arm64-v8a` (Horizon Store) | APK `arm64-v8a` (Horizon Store *device targeting*) | `.xcodeproj` macOS + Xcode + SDK 26.0 | **Linux ARM64** (SLR 3.0) + **APK Android** (`adb_lepton`) |
| **Degradación Elegante** | Baseline MR completo (sin ET) | Escalar render por 45 PPD + activar ETFR | Añadir `odyssey_controller` + Scene Meshing opc. | Activar depth occlusion + `XR_FB_passthrough` | UI en **safe area 58°×54°**, zero controllers required | `VR` fallback o workspace fijo al origen + puño sintetizado → `grip` | Arrancar en **VR Studio Space** (fondo rico 3D en lugar de MR) |

---

## 3. Fichas por plataforma y brechas frente a PICO 4 Ultra

### 3.1 PICO 4 Ultra *(Foco principal — baseline)*

Es el punto de partida del proyecto y ya está documentado en profundidad en [`docs/PICO-NATIVE-GUIDE.md`](PICO-NATIVE-GUIDE.md). Resumen de baseline contra el que comparamos al resto:
- **OpenXR 1.1** conforme desde PICO OS `5.12.0U` (loader genérico desde `5.9.0`), hardware Snapdragon XR2 Gen 2 + 12 GB RAM, 72 Hz en MR (presupuesto **13,89 ms**).
- **Passthrough:** `XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND` + `viewport.transparent_bg = true`.
- **Manos XOR mandos:** el runtime entrega tracking óptico (`UNOBSTRUCTED`) o pose inferida (`CONTROLLER`), nunca ambos a la vez; action map unificado con `ext/hand_interaction_ext` (`pinch` → trigger, `grasp` → grip).
- **Room understanding:** `OpenXRPlaneTracker` funciona en visor una vez concedido `com.picovr.permission.SPATIAL_DATA` (se resetea al reinstalar APK por ADB). El oclusor en [`spatial_environment.gd:62-66`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66) debe corregirse para escribir profundidad (`depth_draw_always`) sin tapar el passthrough.

---

### 3.2 PICO Project Swan = PICO Space Pro + PICO OS 6

- **Estado real (dic-2026):** **no es un rumor**. Fue lanzado oficialmente en China el **2 de diciembre de 2026** bajo el nombre comercial **PICO Space Pro** (15.999 ¥ 256 GB; 17.499 ¥ 512 GB). Fuera de China **no hay fecha ni precio confirmados** (resellers externos listan estimaciones sin confirmación de PICO).
- **Hardware confirmado:** visor ligero (**264 g**) unido por cable de 100 Gbps a unidad de cómputo (**390 g**) con procesador Snapdragon 3 nm *(modelo exacto no revelado por PICO)* + chip propio **Luna**, pantallas micro-OLED 1.35" **3840×3552/ojo (~40–45 PPD)** a 90 Hz, **4 cámaras de eye tracking** + tracking facial + manos, controladores 6DoF opcionales (699 ¥) y passthrough color **<10 ms**.
- **PICO OS 6 y compatibilidad con PICO 4 Ultra:** **PICO OS 6 no actualiza al PICO 4 Ultra** (que permanece en OS 5), pero PICO confirma que **las apps OpenXR 1.1 de PICO 4 Ultra corren en Space Pro**.
- **Estrategia de APK único en Godot:** gracias al loader unificado de Godot `4.6+` + `godot_openxr_vendors` **`5.2.0-stable`**, un **mismo APK ARM64** cubre PICO 4 Ultra y Space Pro:
  - En `_ready()`, consultar extensiones disponibles: habilitar ETFR (`viewport_feathering` + `eye_tracking`, solicitando permiso de eye-tracking en runtime) **solo** en Space Pro; en 4 Ultra mantener FFR fijo.
  - Declarar en el manifest features de eye/hand/face tracking como `required="false"`.
  - Escalar render target según PPD (~20 PPD vs ~40–45 PPD) usando resolución recomendada/dinámica para mantener 90 Hz / 72 Hz.
  - **Nota:** **PICO Spatial SDK (Kotlin)** es un camino separado exclusivo de OS 6 para integración de ventanas multi-app del compositor; no sustituye al binario OpenXR portable de Godot.

---

### 3.3 Samsung Galaxy XR *(Android XR — Project Moohan)*

- **Aclaración de nombre:** el usuario mencionó *"Samsung Galaxy VR"*; el antiguo Gear VR está descontinuado y la plataforma vigente es **Samsung Galaxy XR** (Project Moohan con Google y Qualcomm sobre **Android XR**, lanzado el **21-oct-2025** en EE. UU.).
- **Hardware verificado:** Snapdragon XR2+ Gen 2, pantallas micro-OLED **3552×3840**, 2 cámaras passthrough color de alta resolución, 6 cámaras de tracking, sensor de profundidad, tracking de cabeza/manos/ojos y controladores opcionales (`samsung/odyssey_controller`) *(FOV y tasa de refresco exactos: no verificados en fuentes oficiales leídas)*.
- **Paridad casi total con nuestro código:** el repo ya cumple la receta oficial Android XR en [`xr_manager.gd:311`](../godot-spatial-workspace/scripts/xr/xr_manager.gd#L311) (`ALPHA_BLEND` + `transparent_bg`), [`project.godot:43-50`](../godot-spatial-workspace/project.godot#L43-L50) (`hand_tracking`, `hand_interaction_profile`, `spatial_entity`) y [`openxr_action_map.tres`](../godot-spatial-workspace/openxr_action_map.tres) (`ext/hand_interaction_ext` y `/user/eyes_ext`).
- **Qué falta configurar (solo preset + plugin + perfil de mando):**
  1. Instalar `godot_openxr_vendors` (`5.2.0-stable`, exige Godot ≥ `4.6.2`).
  2. Crear preset Android separado **"Samsung Galaxy XR"**: `Enable AndroidXR Plugin = true` (sin PICO ni Meta), **`Min SDK 34`**, `target_sdk = 35`, `arm64-v8a`, `package/classification="XR"`.
  3. Permisos Android XR: `SCENE_UNDERSTANDING_COARSE` (y `FINE` si activas `OpenXRAndroidSceneMeshing`), `HAND_TRACKING`, `EYE_TRACKING`; declarar `android.software.xr.api.openxr` para pista dedicada en Play Console.
  4. Añadir el perfil `samsung/odyssey_controller` en `openxr_action_map.tres`.
  5. Capacidades adicionales de Android XR en `godot_openxr_vendors` 5.2: `OpenXRAndroidSceneMeshing`, `OpenXRAndroidLightEstimationExtension`, `XR_ANDROID_composition_layer_passthrough_mesh`, y *Spatial Containers* (`XR_EXT_spatial_container`, que exige Godot `4.8-dev`).

---

### 3.4 Apple Vision Pro *(visionOS — Godot 4.8 nativo)*

- **Estado real en Godot:** **`GodotVision` está archivado** y nunca registró una interfaz `"RealityKit"`. En **`4.7.2-stable`**, visionOS solo exporta como **ventana plana (`Window`)**. La vía inmersiva oficial es **`Godot 4.8`** (aún con milestone abierto en GitHub, `modules/visionos_xr` mergeado en master el 05-08-2026 vía PR `#109975`), que expone la interfaz **`"visionOS"`** sobre **ARKit + CompositorServices** (Metal puro, **solo renderer Mobile**, **SDK mínimo visionOS 26.0**). No existe runtime OpenXR nativo de Apple en visionOS.
- **Las 10 brechas bloqueantes (G1–G10) detectadas sobre nuestro repo actual:**
  - **G1 (Sesión no arranca):** `xr_manager.gd` busca `"RealityKit"` y `"OpenXR"`, nunca `"visionOS"`.
  - **G2 (`GRIP` muerto):** `pinch` nativo en visionOS solo emite `trigger_click` (booleano) e invalida poses de grip/palma; el loop central `"GRIP mueve objetos"` queda muerto sin sintetizar `grip` (p. ej. detectando puño desde los 25 joints del `XRHandTracker` de ARKit).
  - **G3 (Passthrough incompatible):** `"visionOS"` no implementa `get_supported_environment_blend_modes()` (devuelve solo `OPAQUE`); el toggle MR/VR de [`system_bars.gd:82-84`](../godot-spatial-workspace/scripts/ui/system_bars.gd#L82-L84) debe cambiar `interface.immersion_style` (`IMMERSION_STYLE_MIXED` ↔ `IMMERSION_STYLE_FULL`).
  - **G4 (Viewport incompleto):** requiere `viewport.use_hdr_2d = true` y `viewport.vrs_mode = Viewport.VRS_XR`.
  - **G5 (Fondo aditivo erróneo):** [`main.tscn:54-55`](../godot-spatial-workspace/scenes/main.tscn#L54-L55) usa `Color(0.023, 0.031, 0.062, 1)`; visionOS exige **`Color(0,0,0,0)`** exacto para passthrough limpio (cualquier otro color se vuelve aditivo) y en modo inmersivo completo Godot's sky shader no escribe depth → necesita un quad de cielo con depth shader.
  - **G6 (Pantalla negra silenciosa):** [`main.tscn:90-92`](../godot-spatial-workspace/scenes/main.tscn#L90-L92) deja `XRCamera3D.near` por defecto en `0.05`; CompositorServices exige **`near >= 0.1`** o **no renderiza la escena**.
  - **G7 (Renderer/MSAA):** visionOS fuerza downgrade silencioso de `forward_plus` a `mobile`, donde hoy `msaa_3d.mobile = 0` desactiva el MSAA (subir a `2` en 4.8).
  - **G8 (Kill a los 2 segundos):** CompositorServices mata procesos standalone (no bajo Xcode) si cualquier frame tarda > 2 s compilando shaders → precargar todos los shaders/materiales (`thinking_orb.gd`, `idea_graph_3d.gd`, `controller_pointer.gd`) en la primera escena.
  - **G9 (Sin Room Understanding):** `visionos_xr` no expone spatial entities, planos ni anchors → fallback a workspace fijo anclado al origen de sala.
  - **G10 (Gaze sin leer):** visionOS publica el rayo de selección ocular en **`/user/eyes_ext`** (`pose = "default"`), pero [`controller_pointer.gd`](../godot-spatial-workspace/scripts/xr/controller_pointer.gd) solo apunta con la orientación física de la mano.

---

### 3.5 Meta Quest 3 / 3S / Pro *(Meta Horizon OS)*

- **Estado en el repo:** el preset `"Meta Quest"` existe en [`export_presets.cfg:39-80`](../godot-spatial-workspace/export_presets.cfg#L39-L80), pero sin `addons/godotopenxrvendors` sus claves `meta_xr_features/*` no hacen nada en local.
- **Ventajas sobre PICO 4 Ultra en `godot_openxr_vendors` 5.2.0:** la rama Meta del plugin expone capacidades que la rama PICO no expone en Godot:
  - **Passthrough:** `XR_FB_passthrough` (`xr/openxr/extensions/meta/passthrough`) + LUTs de color (`OpenXRMetaPassthroughColorLut`).
  - **Manos + mandos simultáneos:** `XR_META_simultaneous_hands_and_controllers` (`OpenXRMetaSimultaneousHandsAndControllersExtension`) frente al modo **manos XOR mandos** de PICO *(nota: soporte exacto por modelo de Quest no verificado en docs de Meta)*.
  - **Oclusión por profundidad en tiempo real:** `XR_META_environment_depth` (`OpenXRMetaEnvironmentDepth`) para oclusión por píxel sobre Quest 3/3S sin depender solo de planos manuales.
  - **Escena y anclas:** `OpenXRFbSceneManager` (`XR_FB_scene` + `XR_META_spatial_entity_mesh`, permisos `USE_SCENE`, `USE_ANCHOR_API`) y `OpenXRFbSpatialAnchorManager` (anclas persistentes y compartidas).
  - **Rendimiento y Hybrid Apps:** `XR_FB_space_warp` (`application_space_warp`, corregido en Godot 4.7), `XR_FB_color_space`, FFR + subsampled layout (ETFR **no** activar en Quest 3/3S por carecer de eye tracking), y `OpenXRHybridApp` (`GodotPanelApp`).
- **Correcciones urgentes en nuestro proyecto para Quest:**
  - Corregir [`build-xr.yml:256-274`](../.github/workflows/build-xr.yml#L256-L274) para dejar de inyectar metadatos `pvr.*` de PICO en el APK de Quest.
  - Cambiar `meta_xr_features/hand_tracking=1` (*Optional*) a `2` (*Required* para paridad controller-free), `passthrough=2`, añadir `permissions/camera` (`horizonos.permission.HEADSET_CAMERA`), `hand_tracking_frequency=High`, `render_model`, `boundary_mode` e `instant_splash_screen`.

---

### 3.6 Meta VR Glasses *(y aclaración sobre Ray-Ban Display y Orion)*

La familia de gafas de Meta se divide en **tres líneas incompatibles entre sí**:

1. **Meta VR Glasses *(anunciadas en Meta Connect sep-2026 — Horizon OS + OpenXR)*:**
   - **Estado:** plataforma oficial para desarrolladores ya documentada (**SDK v207** publicado; hardware disponible en **Spring 2027**, sin dispositivo físico hoy). *(Nota: codenames internos como "Puffin/Phoenix" no están confirmados oficialmente; y existe discrepancia en la nomenclatura del SoC entre docs ["Snapdragon XR2 Gen 3"] y newsroom ["Snapdragon Reality Elite"])*.
   - **Arquitectura física:** gafas de **~100 g** + **puck de cómputo/batería**, micro-OLED 5K (**37 PPD**), **periferia abierta** (*open periphery*), Passthrough Camera API (1280×960 / 1280×1280 YUV420 @ 60 Hz, 20–40 ms).
   - **Diferencias de diseño obligatorias para Godot / OpenXR:**
     - **Controller-free obligatorio:** entrada principal **gaze + pinch**, manos y voz. Touch Plus son opcionales; en Store una app que exija mandos dispara el bloqueo *"Switch to Controllers"*.
     - **FOV reducido:** **70°×66°** (con área segura de diseño **58°×54°**) frente a 110°×96° de Quest 3 → obliga a compactar la UI dentro de esa zona angular.
     - **Passthrough alpha-over (NO aditivo):** en OpenXR de Meta para estas gafas, `environmentBlendMode` debe ser **`XR_ENVIRONMENT_BLEND_MODE_OPAQUE`** y el passthrough entra como capa `XR_FB_passthrough` con `XR_COMPOSITION_LAYER_BLEND_TEXTURE_SOURCE_ALPHA_BIT`.
     - **Distribución:** binario 64-bit ARM64 y *device targeting* específico en Horizon Store.
2. **Meta Ray-Ban Display + Meta Neural Band (EMG):** en venta desde 2025 y ampliada en sep-2026; microdisplay lateral + control EMG/voz. Experiencias vía app "Explore" / Meta AI **sin SDK 3D público** → **fuera de Godot 3D inmersivo** (solo rol companion 2D/audio si aplica).
3. **Meta Orion (y "Artemis"):** Orion es un prototipo waveguide interno desde 2024 sin SDK público; el término *"Artemis"* no aparece en fuentes oficiales *(no verificado / no planificable)*.

---

### 3.7 Valve Steam Frame *(SteamOS 3 + SteamVR OpenXR)*

- **Estado real (dic-2026):** Valve publicó FAQ oficial (`store.steampowered.com/sale/steamframe`) y documentación específica para **Godot 4.7** en Steamworks (`partner.steamgames.com/doc/steamhardware/steamframe/engines/godot`, con perfil de entrada añadido desde Godot 4.6 beta 1). Funciona tanto en **standalone (SteamOS 3 / Linux ARM64 vía Steam Linux Runtime 3.0 "Sniper" + runtime Android vía `adb_lepton` + Proton)** como en **PC VR streaming inalámbrico**.
- **Brechas críticas de MR frente a PICO 4 Ultra:**
  - **Passthrough monocromo:** confirmado en el FAQ oficial de Valve (*"Monochrome passthrough via outward facing cameras"*). Passthrough color requiere el accesorio externo **Arcturus Vision Camera** (5K HDR), sin API directa de cámara para apps.
  - **Sin Hand Tracking OpenXR:** no figura en las extensiones OpenXR de Steam Frame; solo hay *capacitive finger tracking* en los Frame Controllers.
  - **Sin Room Setup / Planos / Anchors:** no documentados ni expuestos vía OpenXR.
- **Fortalezas soportadas:** **eye tracking nativo** con `XR_META_foveation_eye_tracked`, `XR_FB_foveation*`, `XR_EXT_frame_synthesis`, `XR_FB_space_warp`, y tasa de refresco 72–144 Hz.
- **Estrategia Godot:** usar **Linux ARM64** (con `godot_openxr_vendors` ≥ `4.2.3` para extensiones de foveación) como export principal + **APK Android (`adb_lepton`)** opcional, y arrancar la app automáticamente en **VR Studio Space** (entorno virtual elegante de estudio en lugar de passthrough monocromo).

---

## 4. Arquitectura técnica unificada en Godot 4 (`Core + XRCapabilities + Adapters`)

El principio rector es **no duplicar escenas ni lógica de negocio**, manteniendo intacta la API pública de `SpatialXRManager` en [`scripts/xr/xr_manager.gd`](../godot-spatial-workspace/scripts/xr/xr_manager.gd) (`start_session`, `stop_session`, `is_grip_pressed`, `is_trigger_pressed`, `get_aim_origin`, `get_aim_direction`, `claim_grip`, `release_grip`, `ray_hit`) y extrayendo toda variación por plataforma detrás de **Capacidades + Adaptadores**.

```text
Escenas y UI (workspace.gd, spatial_panel_3d.gd, system_bars.gd, controller_pointer.gd)
        │  (solo leen señales, acciones semánticas y XRCapabilities)
        ▼
SpatialXRManager [Core agnóstico — scripts/xr/xr_manager.gd]
        ├── XRCapabilities [scripts/xr/xr_capabilities.gd] (snapshot inmutable en arranque)
        └── XRSpatialAdapter [scripts/xr/adapters/xr_spatial_adapter.gd]
                ├── OpenXRPicoAdapter        (PICO 4 Ultra + Space Pro / OS 6)  ← FOCO #1
                ├── OpenXRMetaAdapter        (Quest 3/3S/Pro + Meta VR Glasses)
                ├── OpenXRAndroidXRAdapter   (Samsung Galaxy XR)
                ├── OpenXRSteamFrameAdapter  (Valve Steam Frame Linux/Android)
                ├── VisionOSAdapter          (Apple Vision Pro — Godot 4.8 "visionOS")
                └── DesktopAdapter           (Simulación WASD + ratón)
```

### 4.1 Contrato de `XRCapabilities` (`scripts/xr/xr_capabilities.gd`)

Snapshot inmutable creado al inicializar la sesión (nunca comparar strings de visor en la UI ni en los paneles):

| Grupo | Campos recomendados | Por qué hace falta |
|---|---|---|
| Identidad | `runtime_name: String`, `device_family: String` (`pico`, `pico_swan`, `meta_quest`, `meta_glasses`, `android_xr`, `visionos`, `steam_frame`, `desktop`), `form_factor: String` (`headset`, `glasses`, `desktop`), `has_puck: bool` | Telemetría, tuning térmico/PPD y adaptación de layout |
| Passthrough | `passthrough_mode: String` (`none`, `mono`, `alpha_blend`, `meta_fb_layer`, `visionos_mixed`), `passthrough_blend_mode: int` | Separa `ALPHA_BLEND` (PICO/Galaxy XR), `OPAQUE` + capa FB (Meta Glasses), `IMMERSION_STYLE` (visionOS) y bloqueo MR (Steam Frame) |
| Input | `has_optical_hand_tracking: bool`, `has_hand_interaction_ext: bool`, `supports_simultaneous_hands_controllers: bool`, `controllers_required: bool`, `controllers_optional: bool`, `has_eye_gaze: bool`, `requires_synthetic_grip: bool` | Resuelve manos XOR mandos (PICO) vs simultáneos (Quest), gaze+pinch sin mandos (Vision Pro / Meta Glasses) y rayo ocular `/user/eyes_ext` |
| Entorno | `has_plane_tracking: bool`, `has_environment_depth: bool`, `has_spatial_anchors: bool`, `has_persistent_anchors: bool`, `has_scene_mesh: bool` | Activa `OpenXRPlaneTracker`, `OpenXRMetaEnvironmentDepth`, `OpenXRAndroidSceneMeshing` o workspace fijo al origen (Vision Pro / Steam Frame) |
| Óptica y Render | `fov_h: float`, `fov_v: float`, `safe_area_h: float`, `safe_area_v: float`, `per_eye_ppd: float`, `has_eye_foveation: bool`, `requires_near_01: bool`, `requires_hdr_2d: bool` | Protege zona segura `58°×54°` en Meta Glasses, escala resolución `SubViewport` por PPD (20 vs 45), fija `near = 0.1` y VRS |

### 4.2 Unificación de los 3 paradigmas de input (Paridad UX real)

El núcleo de la experiencia (`GRIP` mueve/agarra, `TRIGGER` activa UI/controles, `VOICE` dispara el asistente) debe operar idénticamente en los 3 paradigmas sin exigir mandos físicos:

| Paradigma | Dispositivos | Fuente del rayo (`get_aim_origin/direction`) | `TRIGGER` (Activar) | `GRIP` (Agarrar / Mover) |
|---|---|---|---|---|
| **A. Mandos + Rayo** | PICO 4 Ultra, Quest, Steam Frame, Space Pro/Galaxy XR opc. | `XRController3D` (`pose="aim"`, eje `-Z`) | `trigger` / `trigger_click` | `grip` / `grip_click` |
| **B. Manos ópticas (`XR_EXT_hand_interaction`)** | PICO 4 Ultra, Space Pro, Galaxy XR, Quest | `/user/hand/left|right` `aim_pose` | `pinch` (`trigger_click` / `pinch_ext/value`) | `grasp` (`grip_click` / `grasp_ext/value`) |
| **C. Gaze + Pinch (Controller-free)** | **Apple Vision Pro**, **Meta VR Glasses**, Space Pro / Galaxy XR sin mandos | **`/user/eyes_ext`** (`pose="default"`, rayo de mirada) | `pinch` (`trigger_click`) | **Puño sintetizado** desde `XRHandTracker` (distancia puntas→palma + histéresis + filtro 1€) o pinch secundario de agarre |

- **Regla clave:** [`controller_pointer.gd`](../godot-spatial-workspace/scripts/xr/controller_pointer.gd) debe leer su origen/dirección del `SpatialXRManager` (que elige `/user/eyes_ext` cuando `capabilities.has_eye_gaze` está activo y no hay controlador físico activo, o el controlador/mano en caso contrario), en lugar de asumir siempre `controller.global_basis`.
- **Manos XOR mandos vs Simultáneo:** el core debe consultar `XRHandTracker.hand_tracking_source` (`UNOBSTRUCTED` vs `CONTROLLER`) tal como ya empieza a exponer [`xr_manager.gd:397-401`](../godot-spatial-workspace/scripts/xr/xr_manager.gd#L397-L401); en PICO oculta los rayos de mando cuando la mano es óptica y viceversa.

### 4.3 Reglas de diseño espacial común (1 experiencia en los 7 visores)

1. **Layout principal dentro de `58° × 54°`:** si el dock, la barra superior y los paneles activos caben cómodamente en una envolvente angular de **58°×54°**, la experiencia es inmediatamente usable en **Meta VR Glasses** (`70°×66°` FOV) y luce limpia y ergonómica en PICO 4 Ultra, Quest, Galaxy XR, Vision Pro y Steam Frame.
2. **VR Studio Space como fallback de primera clase:** el botón *"Passthrough MR / VR"* en [`system_bars.gd:82`](../godot-spatial-workspace/scripts/ui/system_bars.gd#L82) debe deshabilitarse/ocultarse si `passthrough_mode` es `none` o `mono` (Steam Frame) —o si el usuario niega permisos espaciales—, iniciando en un **VR Studio Space** con un sky quad que escriba depth (evitando artefactos de cielo en visionOS).
3. **Resolución de paneles según PPD:** PICO 4 Ultra (~20 PPD) y Quest 3 (~25 PPD) requieren fuentes ligeramente más grandes o `SubViewport` escalado; Space Pro (~40–45 PPD), Galaxy XR, Meta VR Glasses (37 PPD) y Vision Pro toleran texto más denso. Ajustar `pixel_size` o `scale` de los `SubViewport` desde `capabilities.per_eye_ppd` sin cambiar posiciones lógicas.
4. **Higiene global obligatoria:** fijar **`XRCamera3D.near = 0.1`** para todas las plataformas, activar `use_hdr_2d = true` y `VRS_XR`, usar **`Mobile`** como renderer objetivo unificado, y **precargar shaders/materiales** en la escena inicial.

---

## 5. Matriz de Export Presets (`export_presets.cfg`) y correcciones de CI

**Regla inviolable en Android:** nunca mezclar dos plugins de vendor OpenXR (`PICO`, `Meta`, `AndroidXR`) en el mismo APK porque compiten por el manifest y el loader broker.

| Preset en `export_presets.cfg` | Target(s) | Plugin / Loader | SDK / ABI / Notas clave | Job en `.github/workflows/build-xr.yml` |
|---|---|---|---|---|
| **`PICO 4 Ultra`** *(ya existe, foco #1)* | **PICO 4 Ultra** + **PICO Space Pro (OS 6)** *(APK único)* | `enable_pico_plugin=true` (`vendors` `5.2.0`) | `arm64-v8a`, `hand_tracking=1`, `SPATIAL_DATA`, features ET/face con `required="false"`; ajustar `min_sdk=29`/`target_sdk=34` para Store | `build-pico` *(subir vendors de `5.1.0` a `5.2.0-stable`)* |
| **`Meta Quest`** *(ya existe, corregir)* | **Meta Quest 3 / 3S / Pro** (+ futura variante **Meta VR Glasses**) | `enable_meta_plugin=true` (`vendors` `5.2.0`) | `arm64-v8a`, cambiar `hand_tracking=2`, `passthrough=2`, añadir `permissions/camera`; para VR Glasses usar `device targeting` sin exigir mandos | `build-quest` *(CRÍTICO: borrar inyección de metadatos `pvr.*` de PICO en líneas 256–274)* |
| **`Samsung Galaxy XR`** *(nuevo)* | **Samsung Galaxy XR** (Android XR) | `enable_androidxr_plugin=true` (`vendors` `5.2.0`) | `arm64-v8a`, **`min_sdk=34`**, `target_sdk=35`, `android.software.xr.api.openxr`, permisos `SCENE_UNDERSTANDING_*` + `HAND/EYE_TRACKING` | `build-galaxy-xr` *(nuevo job Ubuntu)* |
| **`Steam Frame`** *(nuevo)* | **Valve Steam Frame** (SteamOS 3) | OpenXR core + `vendors` ≥ `4.2.3` | **Linux `arm64`** (SLR 3.0 "Sniper") como principal + opcional APK Android (`adb_lepton`) | `build-steam-frame` *(nuevo job Linux ARM64)* |
| **`Apple Vision Pro`** *(actualizar para 4.8)* | **Apple Vision Pro** (`visionOS`) | Godot 4.8 `modules/visionos_xr` (`"visionOS"`) | Eliminar `xr/realitykit` y `capabilities/*`; poner `app_role="Immersive"`, `immersion_style="Mixed"`, `min_visionos_version="26.0"` | `build-visionos` *(mantener `Window` plano en 4.7.2 o eliminar hack `ios.zip` al migrar a 4.8)* |
| **`Desktop` (macOS / Win / Linux)** | Pruebas rápidas en PC | `DesktopAdapter` | Fallback WASD + ratón | Existentes / opcionales |

---

## 6. Roadmap de implementación priorizado (PICO 4 Ultra primero)

### Fase 0 — Quick wins en PICO 4 Ultra y limpieza de CI *(1 día)*
1. Actualizar `godot_openxr_vendors` a **`5.2.0-stable`** en `.github/workflows/build-xr.yml` (y valorar incluir/documentar descarga local en `addons/`).
2. Eliminar del job `build-quest` la inyección errónea de metadatos PICO (`pvr.*`).
3. Corregir el shader oclusor en [`spatial_environment.gd:62-66`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66) para escritura real de profundidad sobre passthrough sin tapar cámara.
4. Subir `XRCamera3D.near = 0.1` en [`main.tscn`](../godot-spatial-workspace/scenes/main.tscn), activar `openxr/foveation_level = 2..3` en [`project.godot`](../godot-spatial-workspace/project.godot#L39) y añadir escena/script de preload de shaders al arranque.

### Fase 1 — Core agnóstico + `XRCapabilities` + `OpenXRPicoAdapter` *(2–3 días)*
1. Crear `scripts/xr/xr_capabilities.gd` y `scripts/xr/adapters/xr_spatial_adapter.gd` + `xr_adapter_factory.gd`.
2. Refactorizar `SpatialXRManager` ([`xr_manager.gd`](../godot-spatial-workspace/scripts/xr/xr_manager.gd)) para delegar blend mode, creación de `XRHandVisuals` / `SpatialEnvironment` y lectura de capacidades sin romper ninguna señal ni método público actual.
3. Implementar `OpenXRPicoAdapter` cubriendo **PICO 4 Ultra** (manos XOR mandos con `hand_tracking_source`, filtro 1€ en [`hand_visuals.gd`](../godot-spatial-workspace/scripts/xr/hand_visuals.gd), histéresis pinch/grasp) y **PICO Space Pro** (ETFR condicional + escalado de render target si hay eye tracking / alto PPD).

### Fase 2 — Meta Quest, preparación Meta VR Glasses y Samsung Galaxy XR *(2–3 días)*
1. Implementar `OpenXRMetaAdapter`: passthrough `XR_FB_passthrough`, oclusión con `XR_META_environment_depth` cuando exista, multimodal manos+mandos y detección de form factor `glasses` (modo `XR_ENVIRONMENT_BLEND_MODE_OPAQUE` + capa FB, `controllers_optional`, safe area **58°×54°**).
2. Corregir el preset `"Meta Quest"` (`hand_tracking=2`, `passthrough=2`, `permissions/camera`).
3. Añadir `OpenXRAndroidXRAdapter`, perfil `samsung/odyssey_controller` en `openxr_action_map.tres`, preset `"Samsung Galaxy XR"` (`Min SDK 34`) y job `build-galaxy-xr` en CI.

### Fase 3 — Valve Steam Frame *(1–2 días)*
1. Implementar `OpenXRSteamFrameAdapter` con **VR Studio Space** automático (sin intentos fallidos de passthrough color ni plane tracking) y eye-tracked foveation (`XR_META_foveation_eye_tracked`).
2. Añadir preset Linux ARM64 (SLR 3.0) y job `build-steam-frame` en CI.

### Fase 4 — Apple Vision Pro inmersivo en Godot 4.8 *(3–5 días cuando 4.8 esté disponible o con templates custom)*
1. Implementar `VisionOSAdapter` usando la interfaz nativa `"visionOS"` (reemplazando `"RealityKit"`).
2. Mapear `set_passthrough()` a `interface.immersion_style`, fijar `Color(0,0,0,0)` + sky quad con depth writer, habilitar `use_hdr_2d` + `VRS_XR`, leer `/user/eyes_ext` en [`controller_pointer.gd`](../godot-spatial-workspace/scripts/xr/controller_pointer.gd), sintetizar `grip` por puño desde `XRHandTracker` y limpiar preset/CI de visionOS.

---

## 7. Puntos no verificados, riesgos abiertos y fuentes consolidadas

### Lista explícita de puntos marcados como *(no verificado)*
- **PICO Space Pro (Project Swan):** modelo exacto del SoC Snapdragon principal, precio y fecha oficial fuera de China, mediciones independientes de latencia/display, y lista completa de extensiones OpenXR propietarias en PICO OS 6.
- **Samsung Galaxy XR:** FOV y tasa de refresco exactos en ficha técnica oficial, cobertura del XR Simulator local y soporte de *SpaceWarp* en el dispositivo.
- **Meta Quest / Meta VR Glasses:** cobertura del Meta XR Simulator para Godot y para Meta VR Glasses; soporte por dispositivo de `XR_META_simultaneous_hands_and_controllers`; hardware físico de Meta VR Glasses hasta Spring 2027; *"Artemis"* no aparece en fuentes oficiales de Meta.
- **Apple visionOS:** fecha de salida de Godot 4.8 final, fiabilidad práctica del gesto de puño sintetizado sobre ARKit `XRHandTracker`, comportamiento de `center_on_hmd` con `xr_play_area_mode` y cambio de `immersion_style` a mitad de sesión.
- **PICO 4 Ultra / Steam Frame:** validación física en este hilo de `depth_draw_always` y de perfiles de Steam Frame en hardware final.

### Fuentes oficiales consolidadas

- **PICO 4 Ultra y Project Swan / OS 6:** [PICO 4 Ultra specs](https://www.picoxr.com/global/products/pico4-ultra/specs) · [PICO Space Pro (CN)](https://www.picoxr.com/cn/products/pico-space-pro/specs) · [PICO Developer Blog (OS 6 + Swan)](https://developer.picoxr.com/blog/pico-developer-special-event-2026/) · [FAQ Project Swan & PICO OS 6](https://developer.picoxr.com/document/discover/faqs-for-project-swan-and-pico-os-6/) · [PICO OS 6 Overview](https://developer.picoxr.com/document/discover/pico-os-6-overview/) · [OpenXR 1.1](https://developer.picoxr.com/news/openxr-standard-1point1/) · [UploadVR Swan specs](https://www.uploadvr.com/pico-project-swan-official-display-compute-specs-announcement/) · [VR.org Space Pro](https://vr.org/pico-space-pro)
- **Samsung Galaxy XR (Android XR):** [Overview Android XR para Godot](https://developer.android.com/develop/xr/godot) · [Añadir soporte](https://developer.android.com/develop/xr/godot/add-support) · [Setup](https://developer.android.com/develop/xr/godot/setup) · [Spatial Containers](https://developer.android.com/develop/xr/godot/spatial-containers) · [Extensiones OpenXR Android XR](https://developer.android.com/develop/xr/openxr/extensions) · [Permisos XR](https://developer.android.com/develop/xr/permissions) · [Publicación](https://developer.android.com/develop/xr/package-and-distribute) · [Samsung Galaxy XR](https://www.samsung.com/us/business/xr/galaxy-xr/galaxy-xr/) · [Newsroom Galaxy XR](https://news.samsung.com/global/introducing-galaxy-xr-opening-new-worlds)
- **Meta Quest y Meta VR Glasses:** [Meta VR Glasses Developer](https://developers.meta.com/vr/discover/meta-vr-glasses/) · [Compare Devices](https://developers.meta.com/vr/essentials/compare-devices/) · [Field of View](https://developers.meta.com/vr/essentials/field-of-view/) · [Mobile Passthrough](https://developers.meta.com/vr/documentation/native/android/mobile-passthrough/) · [Passthrough Camera API](https://developers.meta.com/vr/documentation/native/android/pca-native-overview/) · [Mesh/Depth API Quest 3](https://developers.meta.com/vr/blog/mesh-depth-api-meta-quest-3-developers-mixed-reality/) · [Fixed Foveated Rendering](https://developers.meta.com/vr/essentials/fixed-foveated-rendering/) · [Horizon OS Input](https://developers.meta.com/vr/essentials/horizon-os-input) · [Publish Mobile Manifest](https://developers.meta.com/vr/resources/publish-mobile-manifest/) · [Meta Newsroom Connect 2026 (Glasses)](https://about.fb.com/news/2026/09/introducing-meta-vr-glasses-3d-movies-immersive-live-sports-100-grams/) · [Meta Ray-Ban Display](https://about.fb.com/news/2025/09/meta-ray-ban-display-ai-glasses-emg-wristband/) · [Orion](https://about.fb.com/news/2024/09/introducing-orion-our-first-true-augmented-reality-glasses/)
- **Apple visionOS & Godot 4.8:** [Godot Repo / `modules/visionos_xr`](https://github.com/godotengine/godot) · [Apple visionOS Developer](https://developer.apple.com/visionos/)
- **Valve Steam Frame:** [Steam Frame Store / FAQ](https://store.steampowered.com/sale/steamframe) · [Hardware](https://store.steampowered.com/hardware/steamframe) · [Steamworks Godot Docs](https://partner.steamgames.com/doc/steamhardware/steamframe/engines/godot) · [Custom Engine OpenXR Docs](https://partner.steamgames.com/doc/steamhardware/steamframe/engines/custom) · [ADB Lepton](https://partner.steamgames.com/doc/steamhardware/steamframe/adb_lepton) · [Arcturus Vision](https://arcturus.vision/)
- **Godot XR & Vendors Plugin:** [Godot XR Docs](https://docs.godotengine.org/en/stable/tutorials/xr/index.html) · [`godot_openxr_vendors` v5.2.0-stable](https://github.com/GodotVR/godot_openxr_vendors/releases/tag/v5.2.0-stable) · [Manual Meta/AndroidXR](https://godotvr.github.io/godot_openxr_vendors/) · [Khronos Godot OpenXR Update](https://www.khronos.org/blog/godot-openxr-integration-project-update-major-openxr-features-now-production-ready)
- **Documentos internos relacionados:** [`docs/PICO-NATIVE-GUIDE.md`](PICO-NATIVE-GUIDE.md) · [`reports/godot-pico4-ultra-mr-guide.md`](../reports/godot-pico4-ultra-mr-guide.md)

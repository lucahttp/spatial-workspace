# Biblioteca Maestra de Referencias XR (visionOS → PICO 4 Ultra + Godot 4)

> Índice único y verificado con **todas las referencias solicitadas**, sus sub-referencias clave de diseño UX/UI y los **documentos, especificaciones e investigaciones internas** generadas durante esta sesión.

---

## 1. Documentación Oficial de Godot 4 XR

| Recurso | Tema principal | Para qué usarlo en el proyecto |
|---|---|---|
| [Terminología XR (Godot 4 ES)](https://docs.godotengine.org/es/4.x/tutorials/xr/xr_terminology.html#xr-extended-reality) | Vocabulario base XR/VR/AR/MR, grados de libertad (3DoF/6DoF), *passthrough* | Estandarizar conceptos entre escenas y documentación del workspace. |
| [OpenXR en Godot 4 (Index ES)](https://docs.godotengine.org/es/4.x/tutorials/xr/index.html#openxr) | Índice maestro del subsistema XR / OpenXR en Godot 4 | Punto de entrada para configuración de runtimes, extensiones y exportación. |
| [AR / Passthrough (Godot 4 ES)](https://docs.godotengine.org/es/4.x/tutorials/xr/ar_passthrough.html) | `XRInterface.environment_blend_mode` (`ALPHA_BLEND`, `ADDITIVE`, `OPAQUE`), `transparent_bg` | Base de `set_passthrough()` en `xr_manager.gd` y transición Shared/Full Space. |
| [XR Room Scale (Godot 4 ES)](https://docs.godotengine.org/es/4.x/tutorials/xr/xr_room_scale.html) | Jerarquía `XROrigin3D → XRCamera3D → Neck`, *recentering*, límites físicos | Alinear el playspace 6DoF, evitar mareos y calibrar el suelo real al iniciar. |
| [Introducing XR Tools (Godot 4 ES)](https://docs.godotengine.org/es/4.x/tutorials/xr/introducing_xr_tools.html) | Addon oficial `godot-xr-tools` (punteros, agarre, locomoción, viewport 2D en 3D) | Referencia comparativa frente a `spatial_panel_3d.gd` y `spatial_viewport_bridge.gd`. |
| [Basic Hands en XR Tools (Godot 4 ES)](https://docs.godotengine.org/es/4.x/tutorials/xr/introducing_xr_tools.html#basic-hands) | Modelos de mano, colisión básica y poses en `godot-xr-tools` | Setup rápido de mallas riggeadas y zonas de agarre por proximidad. |
| [OpenXR Hand Tracking (Godot 4 EN)](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html) | `XRNode3D`, `XRHandTracker` (26 joints), `XRHandModifier3D`, `XR_EXT_hand_interaction` | Pipeline oficial de Godot 4.3–4.7 para manos sin controladores y acciones `pinch`/`grasp`/`poke`. |
| [Godot OpenXR Spatial Entities](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_spatial_entities.html) | `XR_EXT_spatial_entity`, anclas persistentes y planos OpenXR nativos | Base portátil de persistencia de paneles y notas ancladas en la habitación. |
| [Deploying to Android XR (Godot 4)](https://docs.godotengine.org/en/stable/tutorials/xr/deploying_to_android.html) | Build templates Gradle, permisos, presets Android OpenXR | Compilación APK 64-bit arm64 hacia PICO 4 Ultra. |
| [Godot OpenXR Vendors Plugin v5.2.0](https://github.com/GodotVR/godot_openxr_vendors) · [Docs](https://godotvr.github.io/godot_openxr_vendors/) | Vendors (PICO manifest, FB passthrough, composition layers, AndroidXR) | Plugin instalado en `godot-spatial-workspace/addons/godotopenxrvendors`. |
| [GodotVR / spatialize](https://github.com/GodotVR/spatialize) | Acústica espacial / reflexión de sala para Godot XR | Evolución futura del audio 3D usando la geometría de `PicoSpatialMeshManager`. |
| [GodotVR / godot-xr-template](https://github.com/GodotVR/godot-xr-template) · [godot-xr-tools](https://github.com/GodotVR/godot-xr-tools) | Plantilla oficial y toolkit mantenido por GodotVR / Malcolm Nixon | Buenas prácticas de escena XR, *fade*, audio y física en Godot 4. |

---

## 2. Stack de Hand Tracking y Ergonomía XR en Godot 4 (Repos Comunitarios)

| Proyecto / Autor | Lo que aporta específicamente | Compatibilidad y uso recomendado |
|---|---|---|
| [**Godot-XR-AH**](https://github.com/Godot-Dojo/Godot-XR-AH) | Emula `XRPositionalTracker` (`left_autohand`/`right_autohand`) desde los 26 joints OpenXR: **Pinch índice** = trigger, **puño sin índice** = grip, **palma arriba** = thumbstick virtual, **escalado dinámico por longitud real de dedos**. | **Probado en PICO 4**. Ideal para conmutar manos↔mandos sin cambiar la API de `SpatialPanel3D`. |
| [**GodotXRHandPoseDetector**](https://github.com/Malcolmnixon/GodotXRHandPoseDetector) | Detector MIT de poses sobre `XRHandTracker` con métricas `Flexion`, `Curl`, `Abduction`, `Tip Distance` + `Smoothstep`/`Range` + histéresis (`hold_time`/`release_time`) + controlador virtual `XRController3D`. | Base más limpia para Godot 4.3–4.7; ideal para implementar gestos custom (corazón, palma radial, doble pinch). |
| [**godot_xr_handtracking**](https://github.com/RevolNoom/godot_xr_handtracking) | `PoseRecordingRoom` (grabar poses en JSON), `HandPoseMatcher`, `XRPickArea`, `XRHandSnap` y 3 modos de pickup (*on pose change*, *on touch*, *ranged raycast*). | Patrón de diseño excelente para añadir **agarre directo al tocar (`on touch`)** junto al rayo lejano. |
| [**Godot XR Kit**](https://patrykkalinowski.com/projects/godot-xr-kit/) · [GitHub](https://github.com/patrykkalinowski/godot-xr-kit) | Reconocimiento por plantillas, **Filtro 1€ (One-Euro Filter)** para suavizar temblor de manos/mandos, física de manos con el entorno y cámara cinemática suavizada. | Extraer la lógica del **Filtro 1€** para reemplazar el lerp fijo en `xr_manager.gd` y suavizar la captura desktop. |

---

## 3. PICO 4 Ultra, Sense Pack y Especificaciones OpenXR

| Recurso | Contenido | Nota técnica para Godot 4.7.2 |
|---|---|---|
| [**PICO Sense Pack Overview (Unity / Conceptos)**](https://developer.picoxr.com/document/unity/sense-pack-overview/) | Panorama oficial de VST, Spatial Anchor, Shared Anchor, Spatial Mesh, Scene Capture y MR Safeguard (64-bit). | Referencia conceptual canónica para paridad PICO; en Godot se consume vía OpenXR (`XR_BD_*`). |
| [PICO OpenXR Guide: Spatial Mesh](https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-mesh/) · [Scene Capture](https://developer.picoxr.com/document/pico-unity-openxr-guide/scene-capture/) · [Spatial Anchor](https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-anchor/) · [MR Safeguard](https://developer.picoxr.com/document/pico-unity-openxr-guide/mr-safeguard/) · [Passthrough](https://developer.picoxr.com/document/pico-unity-openxr-guide/passthrough/) | Flujos oficiales bajo el stack OpenXR de PICO (`XR_BD_spatial_mesh`, `XR_BD_spatial_scene`, `XR_BD_spatial_anchor`). | Implementado en C++ para Godot dentro de [addons/pico_openxr_spatial](../godot-spatial-workspace/addons/pico_openxr_spatial/README.md). |
| [PICO Spatial Design Guidelines](https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/) | Guías ergonómicas oficiales de PICO para interfaces, textos, distancia y punteros. | Complementa los parámetros de escala angular del HIG de Apple. |
| [PICO Native SDK Docs](https://developer.picoxr.com/document/native/) · [OpenXR Quickstart](https://developer.picoxr.com/document/native/openxr-sdk-quickstart/) | C APIs nativas, gestión de resolución adaptativa y permisos Android (`SPATIAL_DATA`). | Referencia cuando se amplía el wrapper GDExtension C++. |
| [Khronos OpenXR Inventory: `bytedance_pico_4_ultra.json`](https://raw.githubusercontent.com/KhronosGroup/OpenXR-Inventory/main/runtimes/bytedance_pico_4_ultra.json) · [Vista HTML](https://github.khronos.org/OpenXR-Inventory/extension_support.html#bytedance_pico_4_ultra) | Inventario exacto de extensiones OpenXR soportadas en PICO 4 Ultra (`conformance_submission: 39`). | Confirma ausencia de `XR_META_environment_depth` / eye-tracking consumer y presencia de `XR_BD_spatial_*` + `XR_EXT_hand_*`. |
| [Pico-Developer / SpatialML-Samples](https://github.com/Pico-Developer/SpatialML-Samples) | Muestras oficiales de visión en NPU Hexagon (SecureMR + QNN + OpenXR readback). | Referencia para futuras capacidades de detección on-device sin saturar CPU. |
| [PICO Connect / Streaming Runtime Info (Session PCVR)](#4-fuentes-de-diseño-visionos-y-sub-referencias) | Modo PCVR Wireless (`SteamVR steamxr_win64.json` / `picostreaming-openxr.json` + Chroma Key fallback). | Configurado en [`run_pcvr.ps1`](../godot-spatial-workspace/run_pcvr.ps1). |

---

## 4. Fuentes de Diseño visionOS y Sub-referencias (UI / UX)

### 4.1 Repositorios principales solicitados

1. **[`imclab/Apple-Vision-PRO-AR-VR-XR-AI`](https://github.com/imclab/Apple-Vision-PRO-AR-VR-XR-AI)** — *Conceptos clave, arquitectura Windows/Volumes/Spaces y apps de ejemplo Apple:*
   - Diagramas oficiales WWDC23: [Windows / Volumes / Spaces](https://github.com/imclab/Vision-PRO-AR-VR-XR-AI/assets/391299/8e6cde41-1501-41ec-9c97-cbcf88e95377), [4 Gestos de Interacción](https://github.com/imclab/Vision-PRO-AR-VR-XR-AI/assets/391299/d376ea83-cc2b-48c9-9d08-e9b678a3f65d), [Shared Spaces](https://github.com/imclab/Vision-PRO-AR-VR-XR-AI/assets/391299/4f06045b-4f77-4822-a801-901c9465cc0e), [UI Principles Overview (Sidebar / Ornament / Tabbar)](https://github.com/imclab/Vision-PRO-AR-VR-XR-AI/assets/391299/bb494909-af7a-49a6-a98b-0bd8dcccb52b).
   - Apps de referencia Apple documentadas: [Hello World](https://developer.apple.com/documentation/visionos/world), [Destination Video](https://developer.apple.com/documentation/visionos/destination-video), [Happy Beam](https://developer.apple.com/documentation/visionos/happybeam), [Diorama](https://developer.apple.com/documentation/visionos/diorama), [Swift Splash](https://developer.apple.com/documentation/visionos/swift-splash).
   - Referencia Unity PolySpatial: [dilmerv / HelloVisionOS](https://github.com/dilmerv/HelloVisionOS) (*Bounded Volume Camera*).

2. **[`jetstyle/Apple-Vision-Pro-UI-Kit`](https://github.com/jetstyle/Apple-Vision-Pro-UI-Kit)** · [Demo Repo para Quest](https://github.com/jetstyle/Apple-Vision-Pro-UI-Kit-Demo) · [Preview UI](https://raw.githubusercontent.com/jetstyle/Apple-Vision-Pro-UI-Kit/main/Documentation~/UI_Elements.png):
   - 10 familias de componentes adaptadas del Figma oficial de Apple y validadas en visor VR (*Quest*): Buttons (Symbol/Text/Rounded), List, Throbber/Progress, 4 tamaños de Sliders, Windows (Tabbar, Toolbar, Sidebar, Alert, Window Stacker, Window Controls, Resizer), Input Field, Toggle, Tooltip, Segmented Control, Volume.
   - Shaders útiles como referencia matemática para portar a Godot `.gdshader`: [`WindowFrame.shader`](https://github.com/jetstyle/Apple-Vision-Pro-UI-Kit/blob/main/Runtime/Shaders/WindowFrame.shader) y [`BlurredMultiplyAddBackground.shader`](https://github.com/jetstyle/Apple-Vision-Pro-UI-Kit/blob/main/Runtime/Shaders/BlurredMultiplyAddBackground.shader).

3. **[`stevenpaulhoward/awesome-visionos`](https://github.com/stevenpaulhoward/awesome-visionos)** — *Sub-referencias seleccionadas para mejorar UI y UX VR:*
   - **Componentes y Motion UI:** [Open visionOS: Animations and UI Designs](https://github.com/amosgyamfi/OpenvisionOS) · [Glassmorphism inside SwiftUI (Alex Widua)](https://twitter.com/alexwidua/status/1667204921190391810) · [Z-layering content](https://twitter.com/tina__nigro/status/1675932246673334300) · [Animations in visionOS](https://twitter.com/tina__nigro/status/1677104789744746496) · [Background Blur Effect](https://twitter.com/max9xs/status/1682384301797650434) · [Satoshi 30 Days with visionOS](https://github.com/satoshi0212/visionOS_30Days).
   - **Interacción manos y mirada en visores sin Apple:** [Recreating eye gaze + pinch on Quest](https://twitter.com/pvncher/status/1667644409016614912) · [Finger Interaction Design](https://twitter.com/pvncher/status/1667926145172484097) · [Interaction study on Eye Gaze & Pinch](https://twitter.com/KenPfeuffer/status/1674198938650390528) · [Hand-Input Navigation](https://twitter.com/haltor/status/1671163104175194113) · [visionOS in Quest](https://github.com/JustinPBarnett/visionOS-Demo).
   - **Conceptos de Productividad, Volumes y Persistencia:** [Spatial Coding at f.inc](https://twitter.com/jmdagdelen/status/1669445713045098501) · [Pinned Windows](https://twitter.com/James_Abev/status/1672071737238867969) · [Persistent Content via WorldAnchors](https://twitter.com/eman2XR/status/1677974585965150209) · [Unlimited Windows](https://twitter.com/nathanwchan/status/1679343316180271108) · [Note App (Cordova)](https://cordovaputra.com/works/spatial-experience) · [Josh Carpenter's "Composable 3D Web"](https://joshcarpenter.ca/composable-3d-web/) · [1.5 Meter Ergonomic Restriction](https://twitter.com/VRmaninJapan/status/1671710366651523073) · [Spatial Lego Building](https://twitter.com/panxueni/status/1669992883795918848).
   - **Shaders y Materiales 3D:** [Glass-like material](https://twitter.com/tokufxug/status/1680286061283655680) · [Hologram material](https://twitter.com/tokufxug/status/1680826610159869953) · [Unlocking visionOS Particles (XReality.Zone)](https://xreality.zone/en/posts/unlocking-the-power-of-visionOS-particles-a-detailed-tutorial).

4. **[`jtmuller5/Awesome-Vision-Pro`](https://github.com/jtmuller5/Awesome-Vision-Pro)** — *Apple HIG, Charlas WWDC y Apps Productivas Benchmark:*
   - **Apple HIG visionOS (Lectura obligatoria):** [Designing for visionOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos) · [Spatial Layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) · [Windows](https://developer.apple.com/design/human-interface-guidelines/windows) · [Ornaments](https://developer.apple.com/design/human-interface-guidelines/ornaments) · [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) · [Typography](https://developer.apple.com/design/human-interface-guidelines/typography) · [Motion](https://developer.apple.com/design/human-interface-guidelines/motion) · [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility).
   - **Charlas WWDC23 clave (de `Awesome-Vision-Pro`):** [Principles of spatial design (10072)](https://developer.apple.com/videos/play/wwdc2023/10072) · [Design for spatial input (10073)](https://developer.apple.com/videos/play/wwdc2023/10073) · [Design for spatial user interfaces (10076)](https://developer.apple.com/videos/play/wwdc2023/10076) · [Elevate your windowed app (10110)](https://developer.apple.com/videos/play/wwdc2023/10110) · [Explore immersive sound design (10271)](https://developer.apple.com/videos/play/wwdc2023/10271).
   - **Apps y repos benchmark de UI espacial:** [VisionDesk](https://apps.apple.com/app/id6792746717) (multi-monitor virtual espacial) · [Ensemble](https://github.com/saagarjha/Ensemble) (puente ventanas desktop→espacial) · [MindNode](https://apps.apple.com/us/app/mindnode/id6446116532) (mapas mentales 3D, análogo a `idea_graph_3d.gd`) · [Finalist](https://apps.apple.com/us/app/finalist-daily-planner/id6447014685?platform=appleVisionPro) (notas adhesivas rápidas, análogo a `spatial_notes.gd`) · [RealityGeometries](https://github.com/maxxfrazer/RealityGeometries) · [VisionOS Examples (Jordi Bruin)](https://github.com/jordibruin/visionOS-Examples).

---

## 5. Archivo Completo de Documentos e Informes Internos de esta Sesión

Todos los blueprints, auditorías e investigaciones guardados en este repositorio (enlaces relativos y locales clicables):

### Planos y Guías Godot / PICO 4 Ultra
- **[`VISIONOS_TO_PICO4_ULTRA_GODOT_REIMAGINED.md`](./VISIONOS_TO_PICO4_ULTRA_GODOT_REIMAGINED.md)** — Reimaginación UX/UI visionOS → PICO 4 Ultra en Godot 4.7.2 (esta síntesis).
- **[`GODOT-PICO-VISIONOS-PLAN.md`](./GODOT-PICO-VISIONOS-PLAN.md)** — Plan original de componentes UI visionOS, addons de manos Godot y restricciones PICO.
- **[`investigacion_visionpro_godot.md`](./investigacion_visionpro_godot.md)** — Mapeo conceptual base Windows/Volumes/Spaces + Audio 3D + GRIP/TRIGGER en Godot.
- **[`PICO-NATIVE-GUIDE.md`](./PICO-NATIVE-GUIDE.md)** — Guía técnica nativa de Mixed Reality para PICO 4 Ultra (Android OpenXR, Gradle, `godot_openxr_vendors`).
- **[`PICO-OPENXR-UNITY-GODOT-PARITY.md`](./PICO-OPENXR-UNITY-GODOT-PARITY.md)** — Tabla 1:1 Unity OpenXR / PICO Native (`XR_BD_spatial_*`, `28` etiquetas semánticas, SpatialML / SecureMR) vs Godot 4.7.2.
- **[`CROSS-PLATFORM-GODOT-XR-GUIDE.md`](./CROSS-PLATFORM-GODOT-XR-GUIDE.md)** — Arquitectura multi-visor en Godot 4 (*PICO 4 Ultra First*, Meta Quest, PCVR, visionOS).
- **[`../reports/godot-pico4-ultra-mr-guide.md`](../reports/godot-pico4-ultra-mr-guide.md)** — Guía paso a paso de export Godot 4.7.2 + `godot_openxr_vendors` v5.2.0 para PICO 4 Ultra.
- **[`../godot-spatial-workspace/README.md`](../godot-spatial-workspace/README.md)** — Documentación principal del proyecto nativo Godot (`project.godot`, controles, escenas).
- **[`../godot-spatial-workspace/addons/pico_openxr_spatial/README.md`](../godot-spatial-workspace/addons/pico_openxr_spatial/README.md)** — Documentación del GDExtension nativo C++ para `XR_BD_spatial_mesh` y `XR_BD_spatial_scene`.

### UX Espacial, Diseño Visual, Input e Ideas XR
- **[`IDEAS-VR-XR.md`](./IDEAS-VR-XR.md)** — Catálogo de 25 ideas UX/UI (Dribbble, itch.io, HIG) rankeadas por ROI: Ornaments, Menu radial, Focus Dimming, Escala semántica, Window-to-Dot.
- **[`AUDIT-SISTEMA-DISENO.md`](./AUDIT-SISTEMA-DISENO.md)** — Auditoría del sistema de diseño visual (tokens, contraste VR vs passthrough, SDF shadows).
- **[`../reports/visual-design-flat-pastel-glass.md`](../reports/visual-design-flat-pastel-glass.md)** — Investigación de *Flat Design Pastel + Vidrio Esmerilado* adaptado a visores XR.
- **[`../reports/review-xr-input-interaction.md`](../reports/review-xr-input-interaction.md)** — Revisión del modelo de interacción (`grip` vs `trigger`, bimanualidad, estabilidad de raycast).
- **[`INFORME-CONSOLIDADO-XR.md`](./INFORME-CONSOLIDADO-XR.md)** — Consolidado histórico multi-agente de auditoría UX/XR/perf del proyecto.

### Referencias WebXR / Hardware Histórico del Workspace *(solo contexto archivado)*
- **[`AETHER-GODOT-MULTIPLATFORM-BLUEPRINT.md`](./AETHER-GODOT-MULTIPLATFORM-BLUEPRINT.md)** — Blueprint previo multiplataforma.
- **[`informe-diseno-espacial-webxr.md`](./informe-diseno-espacial-webxr.md)** · **[`informe-webxr-espacial.md`](./informe-webxr-espacial.md)** — Lineamientos e informe histórico WebXR del proyecto.
- **[`../reports/hand-gesture-webxr-research.md`](../reports/hand-gesture-webxr-research.md)** — Estudio previo de detección de manos y filtrado One-Euro + histéresis (útil la matemática de umbrales relativos y One-Euro).
- **[`AUDIT-IA-VOZ-STACK.md`](./AUDIT-IA-VOZ-STACK.md)** — Auditoría histórica de voz/IA (pausada por alcance actual).
- **[`meta-webxr-quest-research.md`](./meta-webxr-quest-research.md)** · **[`meta-mcp-metavr.md`](./meta-mcp-metavr.md)** · **[`pico-webxr-emulador-research.md`](./pico-webxr-emulador-research.md)** — Referencias históricas de emuladores y runtime Meta/PICO Browser.

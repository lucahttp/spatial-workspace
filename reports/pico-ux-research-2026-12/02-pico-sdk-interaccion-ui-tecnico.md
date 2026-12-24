# 02 — PICO SDK: interacción y UI/UX espacial (relevamiento técnico)

- **Fecha de consulta:** 2026-12-22
- **Alcance:** fuentes públicas en internet (docs oficiales PICO Developer, API docs, GitHub oficial, blog/news PICO, páginas de producto PICO, issue tracker público). No se accedió a archivos locales del proyecto ni a datos privados.
- **Foco:** capacidades relevantes para *Spatial Workspace* (app Godot 4 + OpenXR para PICO 4 Ultra: paneles 3D, carrusel, dock, orbe-agente, hand tracking, voz, MCP).
- **Leyenda:** `[verificado]` = confirmado en fuente primaria oficial; `[parcial]` = confirmado pero con detalles incompletos/cambiantes; `[no verificado]` = no se encontró fuente primaria concluyente; `[rumor/anecdótico]` = comentario comunitario no oficial.

## Resumen ejecutivo

1. **PICO consolidó su ecosistema 2026 alrededor de PICO OS 6 + “General Spatial Computing”**: motor espacial unificado, modos *Shared Space* y *Full Space*, y contenedores `WindowContainer`/`Stage` (doc oficial PICO OS 6). Esto define el modelo de UI/UX nativo de la plataforma. [verificado]
2. **El stack de SDKs está fragmentado por ruta tecnológica**: PICO Spatial SDK (Android/Kotlin, nativo OS 6), PICO Unity SDK (modos PICO Spatial/PICO XR/Unity OpenXR), PICO Unreal Integration SDK (3.4.0 en docs), OpenXR nativo (C/C++), WebXR/WebSpatial y herramientas (CLI/Emulator/Spatial Editor/Plugin/Vibe Lab). [verificado]
3. **Para interacción 3D/UI en Spatial SDK, PICO expone una capa unificada con `InteractionKind`** (`DirectPinch`, `Poke`, `GazePinch`, `RayBasedPinch`, `Pointer`) y APIs `detectSpatial*` (tap/drag/scale/rotate/pointer). Es la base más cercana a UI espacial “sistémica” en OS 6. [verificado por API docs + artículo técnico PICO]
4. **Hand tracking está bien cubierto en Unity (PICO XR/OpenXR)**: 26 articulaciones alineadas a OpenXR, soporte para PICO 4 series / PICO 4 Ultra series / “Project Swan” (en doc Unity OpenXR), y extensiones OpenXR (`Hand Interaction Profile`, `Hand Interaction Poses`, `Palm Pose`). [verificado]
5. **Eye tracking existe en SDK/APIs, pero el soporte de hardware depende del modelo**: docs de eye tracking nombran PICO Neo3 Pro Eye, PICO 4 Pro y PICO 4 Enterprise; funciones avanzadas (apertura pupila/blink/per-eye pose) se listan como “solo PICO 4 Enterprise”. **No se encontró confirmación primaria de eye tracking en PICO 4 Ultra (consumer/enterprise) en las páginas consultadas**. [parcial / no verificado para PICO 4 Ultra]
6. **MR/Sense Pack es fuerte en PICO 4 Ultra**: passthrough de video (VST), spatial anchors, shared anchors, spatial mesh, scene capture, plane detection, MR Safeguard, keyboard passthrough, image tracking (según SDK/mode). PICO 4 Ultra agrega cámaras color 32MP + depth sensor + Wi-Fi 7. [verificado]
7. **PICO 4 Ultra (enterprise specs oficiales) confirma hardware MR clave**: Snapdragon XR2 Gen 2, 12 GB RAM, 256 GB, 2160×2160 por ojo, 105° FoV, dual 32MP see-through, Wi-Fi 7, motion trackers; no menciona eye tracking. [verificado]
8. **Godot no tiene página/SDK oficial PICO dedicado en el portal actual** (la ruta `/document/godot/overview/` devuelve “Document not found” al 2026-12-22). El camino práctico es **Godot 4 + OpenXR**; evidencia comunitaria/maintainers indica que hand tracking/passthrough pueden funcionar en PICO 4 con configuración OpenXR adecuada, pero con matices de integración. [verificado ausencia de doc + evidencia comunitaria]
9. **Para Spatial Workspace (Godot 4 + OpenXR en PICO 4 Ultra)** lo más aprovechable hoy es: OpenXR estándar (hand tracking, composición, input actions), passthrough/scene understanding vía extensiones/puente Android cuando exista, y diseño UI basado en patrones de paneles/ray/poke/gaze-pinch. Las APIs nativas de Spatial SDK (Kotlin/Compose espacial) no son directamente consumibles desde Godot sin capa puente. [inferencia técnica fundada en docs]
10. **Riesgo principal**: capacidades avanzadas PICO (Spatial UI/InteractionKit, eye tracking fino, body/face tracking, SpatialML, shared anchors) tienen disponibilidad desigual por dispositivo, runtime y modo SDK; para Godot hay que planificar fallback y verificar extensiones OpenXR reales en PICO 4 Ultra. [verificado por matriz de soporte/limitaciones]

---

## 1) Ecosistema de desarrollo PICO (estado dic-2026)

### 1.1 Visión de plataforma (OS 6 / General Spatial Computing)

| Elemento | Qué es | Estado observado (2026-12-22) | Fuente |
|---|---|---|---|
| PICO OS 6 | SO con “General Spatial Computing”: motor de render unificado (PICO Spatial Engine), apps 2D/3D coexistiendo en marco espacial común. | Activo/GA de plataforma (documentación pública actual). | https://developer.picoxr.com/document/discover/pico-os-6-overview/ |
| Shared Space / Full Space | Dos modos: multitarea espacial compartida vs experiencia inmersiva dominada por una app. | Activo en docs OS 6. | https://developer.picoxr.com/document/discover/pico-os-6-overview/ |
| WindowContainer / Stage | Contenedores espaciales para contenido compartible/gestionable y contenido inmersivo. | Activo en docs OS 6 / Spatial SDK. | https://developer.picoxr.com/document/discover/pico-os-6-overview/ ; https://developer.picoxr.com/document/spatial-sdk/overview/?v=6.3.x |
| PICO Space Pro | Dispositivo de referencia para OS 6/Spatial SDK. | Presentado en docs de dispositivos; specs “not disclosed” en varias áreas. | https://developer.picoxr.com/document/discover/xr-devices/ |

**Implicancia UX:** el modelo mental oficial ya no es “solo VR fullscreen”; favorece paneles coexistentes, ventanas espaciales y transiciones entre espacio compartido y completo.

### 1.2 SDKs, runtimes y herramientas

| SDK / Herramienta | Plataforma / lenguaje | Versión/ramas visibles en docs (2026-12-22) | Estado | Uso UI/UX espacial |
|---|---|---|---|---|
| PICO Spatial SDK | Android/Kotlin (nativo OS 6) | Guía 6.3.x; API docs visibles 6.3.4/6.2.8/6.1.9. | Activo (docs vigentes). | Contenedores espaciales, Spatial UI/Compose, interacción 3D, audio/video espacial, MR. |
| PICO Unity SDK (3 modos) | Unity | Docs 6.3.x (PICO XR / Unity OpenXR / PICO Spatial mode). | Activo. | XR Interaction Toolkit, hand/eye/body, compositor layers, Sense Pack, UI canvas. |
| PICO Unreal Integration SDK | Unreal Engine | Guía 3.4.0 visible. | Activo (legado/continuado según portal; UE5.8 trae soporte PICO según blog). | Interacción, MR, composición, motion tracking. |
| PICO Unreal OpenXR Plugin / OpenXR mode | Unreal OpenXR | Página overview en portal global no resolvió contenido (“Document not found” al consultar); existe mención histórica en recursos. | [parcial] | Ruta cross-platform OpenXR. |
| OpenXR nativo | C/C++ Android | Sección Native/OpenXR SDK en portal. | Activo. | Control bajo nivel, extensiones PICO/OpenXR. |
| WebXR / WebSpatial | Web (PWA/WebXR/WebSpatial) | WebSpatial anunciado/mostrado en recursos y videos (2026). | [parcial] (evolución rápida). | UI web espacial, paneles 2D en espacio, contenido 3D. |
| PICO CLI | CLI + skills para agentes | Release notes 1.0.0 (2026-12-02) en docs. | Activo. | Scaffolding, emulator, debug, deploy. |
| PICO Emulator | Desktop | Listado como plataforma/herramienta oficial. | Activo. | Pruebas rápidas; hand tracking en emulator destacado en blog nov-2026. |
| PICO Spatial Editor / Plugin | Asset/scene tooling | Listado en portal; plugin para workflow 3D. | Activo. | Layout 3D, USD, composición. |
| Vibe Lab | Distribución/testing | Mencionado en portal/CLI release notes. | Activo. | Publicación/canales de prueba. |
| PICO Business Suite / Device Manager | Enterprise | Página PICO 4 Ultra Enterprise. | Activo. | Kiosk, MDM, personalización UX enterprise. |

**Fuentes:** https://developer.picoxr.com/document/discover/overview/ (consultada 2026-12-22), https://developer.picoxr.com/document/spatial-sdk/overview/?v=6.3.x (2026-12-22), https://developer.picoxr.com/document/pico-unity-quickstart/overview/?v=6.3.x (2026-12-22), https://developer.picoxr.com/document/unreal/overview/?v=3.4.0 (2026-12-22), https://developer.picoxr.com/document/native/overview/ (2026-12-22), https://developer.picoxr.com/document/pico-cli/ (2026-12-22), https://developer.picoxr.com/resources/ (2026-12-22), https://developer.picoxr.com/news/ (2026-12-22), https://www.picoxr.com/global/products/pico4-ultra-enterprise (2026-12-22).

### 1.3 Mapa rápido de “qué usar para UI/UX espacial”

| Necesidad UX | Ruta PICO más directa | Alternativa |
|---|---|---|
| Paneles 2D espaciales nativos OS 6 | Spatial SDK (`WindowContainer`, Spatial UI) | WebSpatial / Unity canvas en espacio |
| Interacción 3D con manos/gaze/ray | Spatial SDK `detectSpatial*` + `InteractionKind` / Unity XRI + PICO Interaction Pack | OpenXR actions + extensions |
| MR (anchors/mesh/plane) | Sense Pack (Unity/Unreal/OpenXR) o Spatial SDK MR | OpenXR scene understanding (según runtime) |
| App Godot 4 en PICO 4 Ultra | Godot OpenXR + export Android/OpenXR loader | Unity/Unreal nativo (mayor soporte oficial PICO) |

---

## 2) Capacidades de interacción y UI/UX

### 2.1 Hand tracking

| Capacidad | Detalle verificado | Dispositivo/SDK | Fuente |
|---|---|---|---|
| Articulaciones | 26 joints, convención OpenXR (`XR_HAND_JOINT_*`), incluye palm/wrist + 5 dedos. | PICO Unity XR mode. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/hand-tracking/ (2026-12-22) |
| Modelos de mano / poses | Hand pose tracking, pinch para ray pointer/click/select/drag; creación de poses custom (poke/pinch/grip) vía hand pose generator. | PICO Unity XR mode. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/hand-tracking/ (2026-12-22) |
| OpenXR hand tracking | Requiere PICO 4 series / PICO 4 Ultra series / Project Swan; OS 5.12+; Unity 2021.2+. Extensiones: Hand Interaction Profile, Hand Interaction Poses, Palm Pose (`palm_ext`). | Unity OpenXR mode. | https://developer.picoxr.com/document/pico-unity-openxr-guide/hand-tracking/ (2026-12-22) |
| Modos de interacción | “Controller And Hands” o “Hands Only”. | Unity OpenXR mode. | https://developer.picoxr.com/document/pico-unity-openxr-guide/hand-tracking/ (2026-12-22) |
| Gestos de sistema / interacción básica | Diseño de interacción documenta gaze+pinch, direct touch, indirect interaction. | Spatial design / Web interaction docs. | https://developer.picoxr.com/document/spatial-design/input-and-interaction/ (2026-12-22), https://developer.picoxr.com/document/web/interaction/ (2026-12-22) |
| Microgestos / high-frequency mode | No encontré documentación primaria pública que detalle microgestos PICO o toggle de frecuencia 60/90/120Hz de hand tracking en PICO 4 Ultra. | — | [no verificado] |

**Nota para Godot:** Godot 4 soporta hand tracking OpenXR genérico; la compatibilidad en PICO depende del runtime OpenXR de PICO y extensiones expuestas. Ver sección 5.

### 2.2 Eye tracking / gaze

| Capacidad | Detalle verificado | Dispositivo/SDK | Fuente |
|---|---|---|---|
| Eye tracking (general) | APIs para soporte, start/stop, estado, datos de mirada; reduce mareo y habilita foveated rendering. | Unity/Unreal docs (legacy pages visibles). | https://developer.picoxr.com/document/unity/eye-tracking (2026-12-22), https://developer.picoxr.com/document/unreal/eye-tracking (2026-12-22) |
| Dispositivos con eye tracking (según docs) | “Devices with eye tracking cameras, including PICO Neo3 Pro Eye, PICO 4 Pro, and PICO 4 Enterprise”. | Unity/Unreal docs. | https://developer.picoxr.com/document/unity/eye-tracking (2026-12-22) |
| Métricas avanzadas | `GetEyeOpenness`, `GetEyePupilInfo`, `GetPerEyePose`, `GetEyeBlink`: “Only supported by PICO 4 Enterprise”. | Unity/Unreal docs. | https://developer.picoxr.com/document/unity/eye-tracking (2026-12-22), https://developer.picoxr.com/document/unreal/eye-tracking (2026-12-22) |
| Eye tracking en Spatial SDK | `EyeTrackingProvider` existe; requiere permiso runtime `com.picovr.permission.EYE_TRACKING` y concesión del usuario. | Spatial SDK API 6.3.4. | https://developer.picoxr.com/spatial-api/6.3.4/trackingpack/tracking/com.pico.spatial.tracking.eye/-eye-tracking-provider/ (2026-12-22) |
| Eye-hand interaction | Gaze controla cursor/target lock; pinch confirma (hand tracking mode) o UI Press/Select (controller mode). | Unity PICO XR Interaction Pack. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/eye-hand-interaction/ (2026-12-22) |
| PICO 4 Ultra eye tracking | No se encontró afirmación primaria de eye tracking en la spec de PICO 4 Ultra Enterprise ni en tabla de dispositivos PICO 4 Ultra (las páginas consultadas no lo listan). | PICO 4 Ultra / Ultra Enterprise. | [no verificado] hardware ET en PICO 4 Ultra; https://www.picoxr.com/global/products/pico4-ultra-enterprise (2026-12-22), https://developer.picoxr.com/document/discover/xr-devices/ (2026-12-22) |

**Conclusión práctica:** diseñar gaze/pinch como opcional. Para PICO 4 Ultra, asumir **hand tracking + controllers + ray** como base; eye tracking solo si se confirma modelo/SDK específico.

### 2.3 Face/body tracking y motion trackers

| Capacidad | Detalle | Fuente |
|---|---|---|
| Face tracking | PICO 4 Pro tiene cámara de face tracking; 52 blendshapes + 20 visemes (doc Unity face tracking, consultada parcialmente por índice/resultado). | https://developer.picoxr.com/document/unity/face-tracking (resultado de búsqueda, 2026-12-22) |
| Body tracking | Body tracking trabaja con PICO Motion Trackers; modos half-body (14 joints + foot stepping) y full-body (24 joints + foot stepping). | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/body-tracking/ (2026-12-22) |
| Motion Tracker / Object tracking | PICO Motion Tracker (swappable tracker) soporta tracking 6DoF para objetos/cuerpo; APIs de object/motion tracking en Unity. | https://developer.picoxr.com/document/discover/xr-devices/ (2026-12-22), https://developer.picoxr.com/document/pico-unity-pico-xr-guide/interaction-pack-overview/ (2026-12-22) |

### 2.4 Input multimodal y patrones UI

| Patrón | Detalle | Fuente |
|---|---|---|
| Modalidades | Ojos, manos, controladores, teclado/ratón, motion trackers. | https://developer.picoxr.com/document/spatial-design/input-and-interaction/ (2026-12-22) |
| Direct vs indirect | Direct: tocar con dedos; Indirect: gaze selecciona + pinch confirma; mantener pinch habilita drag/rotate/scale. | https://developer.picoxr.com/document/web/interaction/ (2026-12-22) |
| InteractionKind (Spatial SDK) | `DirectPinch`, `Poke`, `GazePinch`, `RayBasedPinch`, `Pointer`, `Unknown`. | https://developer.picoxr.com/spatial-api/6.2.8/spatialui/foundation/com.pico.spatial.ui.foundation.gesture.data/-interaction-kind/ (2026-12-22) |
| Eventos 3D unificados | `detectSpatial*` para Tap/Drag/Scale/Rotate/PointerEvent; `SpatialPointerInfo` incluye kind, pointerId, position3D, pressed, targetedEntity. | https://developer.picoxr.com/spatial-api/6.2.8/spatialui/foundation/com.pico.spatial.ui.foundation.gesture/detect-spatial-pointer-event.html (2026-12-22), https://developer.picoxr.com/spatial-api/6.2.8/spatialui/foundation/com.pico.spatial.ui.foundation.gesture/-spatial-pointer-info/ (2026-12-22) |
| Semántica por tipo | Ejemplo oficial: drag con DirectPinch/GazePinch = mover; Poke = rotar/dial (artículo técnico PICO, secundario técnico de producto). | https://news.nweon.com/139283 (2026-04-03, consultado 2026-12-22) [secundario] |
| Hover/focus | `HoverEffectComponent` recomendado para ray/gaze remoto. | https://news.nweon.com/139283 (2026-04-03) [secundario, consistente con patrón de diseño] |
| UI components (Spatial UI) | Button/Toggle/IconButton/Link/Divider/Chip/Badge/Checkbox/Switch/Slider/ListItem/TitleBar/Progress, etc. | https://developer.picoxr.com/document/spatial-ui/ (2026-12-22) |
| Haptics | Haptic feedback en Unity XR/OpenXR/Unreal; controller haptic feedback en Spatial SDK (índice de guía). | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/interaction-pack-overview/ (2026-12-22), https://developer.picoxr.com/document/pico-unity-openxr-guide/haptic-feedback/ (referenciado por índice, 2026-12-22) |
| Voz / STT | Speech-to-text aparece en Unreal/servicios de plataforma; no vi API STT específica Godot. | https://developer.picoxr.com/document/unreal/overview/?v=3.4.0 (2026-12-22) [parcial] |
| Teclado virtual / passthrough teclado | System keyboard en Unity/Unreal; Keyboard Passthrough en Sense Pack. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/interaction-pack-overview/ (2026-12-22), https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |

---

## 3) Capacidades espaciales/MR que afectan UI/UX

| Capacidad | Qué habilita para UX | Estado/evidencia | Fuente |
|---|---|---|---|
| Passthrough (VST) | UI en contexto real, paneles anclados al entorno, transición VR/MR. | Unity OpenXR/XR y Unreal lo documentan; PICO 4 Ultra tiene dual 32MP color seethrough. | https://developer.picoxr.com/document/pico-unity-openxr-guide/passthrough/ (2026-12-22), https://www.picoxr.com/global/products/pico4-ultra-enterprise (2026-12-22) |
| Spatial anchors | Persistir posición/orientación de paneles/orbes entre sesiones. | Unity XR/OpenXR/Unreal/Spatial SDK. | https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-anchor/ (2026-12-22), https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |
| Shared spatial anchors | Co-localización multiusuario. | Unity XR/Unreal. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |
| Spatial mesh | Oclusión, colisión física, colocar UI sobre superficies reales. | Unity XR/OpenXR/Unreal/Spatial SDK. | https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-mesh/ (2026-12-22) |
| Scene Capture | Calibración de sala (paredes/mesas/puertas) para layout adaptativo. | Unity XR/OpenXR/Unreal. | https://developer.picoxr.com/document/pico-unity-openxr-guide/scene-capture/ (índice 2026-12-22), https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |
| Plane detection | Colocar paneles en mesa/pared/suelo. | Unity XR/Spatial SDK. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22), https://developer.picoxr.com/document/spatial-sdk/overview/?v=6.3.x (2026-12-22) |
| Environment depth / occlusion | Oclusión más realista entre UI virtual y mundo físico. | Unity XR (Environment depth) y notas de MR. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |
| MR Safeguard | Seguridad visual al acercar objetos virtuales al usuario. | Unity XR/OpenXR/Unreal. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |
| Keyboard passthrough | Productividad: ver teclado físico en VR/MR. | Unity XR Sense Pack. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |
| Image tracking | Anclar UI a marcadores/objetos físicos. | Unity XR (índice). | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (2026-12-22) |
| Camera frame / VST access | CV/ML, captura, análisis. En Android/Unity acceso controlado; SpatialML enfatiza privacidad/procesamiento protegido. | Native/Unity/SpatialML. | https://developer.picoxr.com/document/native/overview/ (2026-12-22), https://developer.picoxr.com/document/spatial-sdk/overview/?v=6.3.x (2026-12-22) |
| SpatialML | ML on-device (super resolution, tracking, etc.) con protección de datos sensibles. | Spatial SDK + samples + pySpatialML. | https://developer.picoxr.com/document/spatial-sdk/overview/?v=6.3.x (2026-12-22), https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialML (2026-12-22) |

### 3.1 Rendimiento / modos visuales (relevantes a UI)

| Capacidad | Observación | Fuente |
|---|---|---|
| Foveated rendering (ETFR/FFR) | Disponible en Unity XR/OpenXR; ETFR requiere eye tracking. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/interaction-pack-overview/ (2026-12-22), https://developer.picoxr.com/document/unity/eye-tracking (2026-12-22) |
| Dynamic resolution / adaptive resolution / super resolution / sharpening | Presentes en Unity XR; adaptative en Unreal. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/overview/?v=6.3.x (índice, 2026-12-22), https://developer.picoxr.com/document/unreal/overview/?v=3.4.0 (2026-12-22) |
| App SpaceWarp / Late Latching / PTW | Optimización de frame rate/latencia. | https://developer.picoxr.com/document/pico-unity-pico-xr-guide/overview/?v=6.3.x (índice, 2026-12-22) |
| PICO 4 Ultra hardware | Snapdragon XR2 Gen 2, 12GB RAM, 2160×2160/eye, 90Hz, Wi-Fi 7, passthrough 32MP, depth sensor. | https://www.picoxr.com/global/products/pico4-ultra-enterprise (2026-12-22), https://developer.picoxr.com/document/discover/xr-devices/ (2026-12-22) |
| Límites prácticos PICO 4 Ultra | No se encontró una tabla pública oficial de budgets UI (ms draw, conteo de paneles, fillrate). | [no verificado] |

**Implicancia UX:** para paneles/carruseles en PICO 4 Ultra conviene priorizar composición de capas, pocos materiales costosos, texto legible y fallback de rendimiento (FFR, resolución dinámica) si se usa Unity/Unreal; en Godot, dependerá del perfil OpenXR/Vulkan y optimizaciones propias.

---

## 4) Samples, plantillas y repos oficiales (UI/UX/patrones)

### 4.1 Repos oficiales Pico-Developer (selección relevante UI/UX espacial)

| Repo | Qué demuestra | Señal para Spatial Workspace |
|---|---|---|
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-WelcomeSpace | Onboarding/espacio de bienvenida OS 6 con Spatial SDK. | Patrón de lobby/orbe de bienvenida. |
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialUI | Multi-window spatial UI declarativa (window management, navigation, spatial UI). | **Muy relevante**: paneles, navegación, layout. |
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialMesh | Mesh MR + física + interacción multimodal. | Colocar paneles/orbes con colisión. |
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialAudio | Audio ambiental + 3D dinámico. | Feedback/orbe sonoro. |
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialVideo | Video espacial con controles. | Panel media/reproductor. |
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-Physics | Colisiones/gravedad/interacciones. | Dock/objetos “físicos”. |
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-Animation | Animación skeletal/tween. | Transiciones de carrusel/orbe. |
| https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialML | ML on-device (super-res, style transfer, pose/face landmarks, digit). | Voz/visión/gestos avanzados (vía pipeline ML). |
| https://github.com/Pico-Developer/Unity-Spatial-Samples-ForProjectSwan | Samples Unity para Project Swan (OS 6). | Referencia de interacción espacial Unity. |
| https://github.com/Pico-Developer/PICO-Unity-SDK-Samples-CameraPack | Camera/VST/ML integration Unity. | Entrada de cámara/visión. |
| https://github.com/Pico-Developer/PICO-Unity-Project-Templates | Plantillas Unity. | Arranque rápido. |
| https://github.com/Pico-Developer/Unity-MCP-Extensions | Extensiones MCP para Unity agents. | Señal de interés MCP en ecosistema PICO (Unity). |
| https://github.com/Pico-Developer/PICO-Intelligent-Plugins | Herramientas AI dev. | Automatización flujo dev. |

Fuente de listado: https://github.com/orgs/Pico-Developer/repositories?type=all (consultada 2026-12-22).

### 4.2 Patrones UI/UX observados en docs/samples

- **Panel/window management**: `WindowContainer` (Shared/Full Space), resize/multi-window (OS empresarial y OS6).
- **Interacción directa/indirecta**: touch cercano (poke/direct pinch) y gaze+pinch/ray para distancia.
- **Affordances**: hover highlight, estados pressed/hover, feedback háptico/sonoro.
- **Manipulación 3D**: drag/scale/rotate con unificación por `InteractionKind`.
- **MR contextual**: anchors + mesh + passthrough para ubicar UI en mundo real.

---

## 5) Godot + PICO: estado y viabilidad

### 5.1 Estado oficial (portal PICO)

- El portal PICO lista **Godot** en la página de overview como: “Build PICO apps in Godot. Godot supports PICO devices through OpenXR…” con enlace a sitio de Godot. [verificado]
- No existe página de documentación PICO específica de Godot en el portal consultado (`/document/godot/overview/` devolvió “Document not found”). [verificado]
- Los SDKs/docs detalladas de PICO se concentran en Spatial SDK (Android/Kotlin), Unity, Unreal, Native OpenXR, Web. [verificado]

Fuentes: https://developer.picoxr.com/document/discover/overview/ (2026-12-22), https://developer.picoxr.com/document/godot/overview/ (2026-12-22, not found).

### 5.2 Camino técnico probable para Godot 4 + PICO 4 Ultra

| Capa | Estado | Evidencia | Riesgo |
|---|---|---|---|
| Godot 4 OpenXR (core) | Soporte OpenXR en Godot 4 (documentación Godot oficial). | https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html (referencia general Godot; consultada indirectamente por búsqueda 2026-12-22) | Medio: depende de runtime/device. |
| PICO como runtime OpenXR | PICO soporta OpenXR (docs nativas/OpenXR, Unity OpenXR mode). | https://developer.picoxr.com/document/native/overview/ (2026-12-22), https://developer.picoxr.com/document/pico-unity-openxr-guide/overview/?v=6.3.x (2026-12-22) | Medio: extensiones propietarias pueden no estar expuestas en Godot. |
| Hand tracking en PICO 4 vía OpenXR | Reporte de maintainers: funciona en PICO 4 igual que Quest si OpenXR+handtracking habilitado; sin manifest extra específico salvo eye tracking (según comentario). | https://github.com/GodotVR/godot_openxr_vendors/issues/90 (2024-02, consultado 2026-12-22) [comunitario/maintainer] | Medio: issue antiguo; validar en PICO 4 Ultra/OS actual. |
| Passthrough en PICO 4 | Mismo issue: passthrough dependía de cambios en Godot/vendors en 2024. | https://github.com/GodotVR/godot_openxr_vendors/issues/90 (2024-02) [histórico] | Alto si se requiere MR color passthrough nativo. |
| Extensiones PICO específicas (anchors/mesh/eye/body) | No hay plugin oficial PICO-Godot en portal. | Ausencia en portal + falta de repo oficial PICO-Godot. | Alto. |
| Alternativa puente Android | Exportar Godot Android y usar plugin Android/GDExtension para SDK PICO. | Patrón técnico estándar; no doc oficial PICO-Godot encontrada. | Alto esfuerzo. |

### 5.3 Qué funciona / qué no (expectativa honesta)

| Feature | Expectativa en Godot 4 + PICO 4 Ultra | Confianza |
|---|---|---|
| Render stereo VR + controllers OpenXR | Probable. | Media |
| Hand tracking básico OpenXR | Probable (validar runtime). | Media |
| Passthrough | Posible pero incierto según versión Godot/vendor/runtime. | Baja-media |
| Eye tracking / face / body / motion tracker | Incierto/no oficial para Godot. | Baja |
| Spatial anchors / scene mesh / plane detection | Incierto sin extensión/vendor específica. | Baja |
| Spatial SDK (Kotlin UI/InteractionKit) | No directo desde Godot. | Alta (limitación arquitectural) |

**Recomendación:** para Spatial Workspace en Godot, tratar a PICO 4 Ultra como **dispositivo OpenXR** primero; aislar features PICO detrás de una capa de capacidades (`capability provider`) con fallback a ray/controller/hand joints estándar.

---

## 6) Oportunidades para UI/UX de Spatial Workspace (10–15)

| # | Idea | Capacidad PICO habilitante | Impacto UX | Esfuerzo | Dependencia PICO 4 Ultra / otros |
|---|---|---|---:|---:|---|
| 1 | **Paneles anclables al espacio** (workspace fijo en habitación) | Spatial anchors / scene capture. | Alto | Medio | PICO 4 Ultra MR OK; en Godot depende de extensión OpenXR/bridge. |
| 2 | **Dock espacial con snap a mesa/pared** | Plane detection + spatial mesh + anchors. | Alto | Medio-Alto | Mejor en PICO 4 Ultra (depth/mesh). Fallback manual sin MR. |
| 3 | **Carrusel 3D con manipulación natural** (agarrar, rotar, escalar) | `detectSpatialDrag/Scale/Rotate`, InteractionKind. | Alto | Medio | Nativo fácil en Spatial SDK; en Godot recrear con OpenXR hand joints/ray. |
| 4 | **Gaze+pinch para selección rápida en carrusel** | Eye-hand interaction / GazePinch. | Medio-Alto | Medio | Requiere eye tracking (no confirmado en PICO 4 Ultra consumer). Fallback ray/pinch. |
| 5 | **Poke directo para botones del dock** (touch cercano) | DirectPinch/Poke, hand tracking. | Alto | Medio | PICO 4/4 Ultra con hand tracking. |
| 6 | **Ray pointer de largo alcance** para paneles lejanos | RayBasedPinch/Pointer, controller ray. | Alto | Bajo-Medio | Todos los PICO 6DoF. |
| 7 | **Orbe-agente con estados multimodales** (idle/listen/think/act) | Spatial audio, animación, haptics, hover feedback. | Alto | Medio | Todos; haptics depende de controladores. |
| 8 | **Modo “passthrough productivity”** (paneles sobre mundo real) | Video seethrough + MR safeguard. | Alto | Medio | PICO 4 Ultra muy apto (cámaras color/depth). |
| 9 | **Re-centrado y ergonomía adaptativa** | Recenter events, shared/full space patterns, safety guidelines. | Medio | Bajo | Todos OS 6/OpenXR. |
| 10 | **Teclado físico visible para comandos** (keyboard passthrough) | Keyboard passthrough (Sense Pack). | Medio | Medio | Disponible en Unity XR; en Godot [no verificado]. |
| 11 | **Voz + comando espacial** (“traé este panel”, “abrí MCP”) | Speech-to-text (plataforma), micrófono OS, MCP UI propia. | Alto | Alto | STT depende de servicio/SDK; Godot requeriría integración propia. |
| 12 | **Orbe-agente que “mira” contexto MR** (colocar junto a objeto real) | Scene mesh/anchors/depth. | Medio-Alto | Alto | PICO 4 Ultra MR; Godot bridge necesario. |
| 13 | **Feedback de proximidad/seguridad** (evitar UI encima de cara/objetos) | MR Safeguard, depth/mesh. | Medio | Medio | PICO 4 Ultra. |
| 14 | **Miniaturas/video/3D previews en paneles** | Spatial video, composición de capas, render-to-texture. | Medio | Medio | Todos; performance-sensitive en 4K+ display. |
| 15 | **Perfil de capacidades por dispositivo** (PICO 4 Ultra first, fallback genérico) | Matriz de features SDK/OS. | Alto (reduce bugs) | Bajo-Medio | Todos; crítico para Godot/OpenXR. |

### Priorización sugerida para Spatial Workspace (Godot 4 + OpenXR)

**Quick wins (1–2 sprints):** #6 ray pointer, #9 recentrado/ergonomía, #7 estados básicos del orbe, #15 capability gating.  
**Siguiente ola:** #3 carrusel 3D con pinch/ray, #5 poke directo, #8 passthrough (si runtime lo soporta).  
**Exploración/R&D:** #1/#2 anchors+snap, #4 gaze+pinch, #11 voz/STT, #12 contexto MR.

---

## Apéndice A — Matriz de soporte útil (resumen)

| Feature | PICO Spatial SDK (OS 6) | Unity PICO XR | Unity OpenXR | Unreal | Godot (OpenXR) |
|---|---|---|---|---|---|
| Paneles/ventanas espaciales | Sí (nativo) | Parcial (canvas/layers) | Parcial | Parcial | Manual |
| Hand tracking | Sí (tracking/input) | Sí | Sí | Sí | Probable vía OpenXR |
| Eye tracking | API presente (dep. hardware) | Sí (dep. hardware) | Sí (índice) | Sí (dep. hardware) | Incierto |
| Gaze pinch / interaction kinds | Sí | Sí (eye-hand interaction) | Parcial | Parcial | Manual |
| Passthrough | MR/scene APIs (según stack) | Sí | Sí | Sí | Incierto |
| Anchors/mesh/plane | Sí | Sí | Anchors/mesh/scene capture sí | Sí | Incierto |
| Body/face/motion tracker | Tracking APIs (body/object/eye) | Sí | Body sí; otros varían | Sí | Incierto |

Fuentes: https://developer.picoxr.com/document/spatial-sdk/overview/?v=6.3.x, https://developer.picoxr.com/document/pico-unity-pico-xr-guide/interaction-pack-overview/, https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/, https://developer.picoxr.com/document/pico-unity-openxr-guide/overview/?v=6.3.x, https://developer.picoxr.com/document/unreal/overview/?v=3.4.0 (todas consultadas 2026-12-22).

---

## Fuentes consultadas (primarias y secundarias)

### Primarias (PICO oficial)
1. PICO Developer — Discover / Overview. https://developer.picoxr.com/document/discover/overview/ (consultada 2026-12-22)
2. PICO Developer — PICO OS 6 Overview. https://developer.picoxr.com/document/discover/pico-os-6-overview/ (consultada 2026-12-22)
3. PICO Developer — PICO devices. https://developer.picoxr.com/document/discover/xr-devices/ (consultada 2026-12-22)
4. PICO Developer — PICO Spatial SDK Guide Overview (6.3.x). https://developer.picoxr.com/document/spatial-sdk/overview/?v=6.3.x (consultada 2026-12-22)
5. PICO Developer — Spatial UI. https://developer.picoxr.com/document/spatial-ui/ (consultada 2026-12-22)
6. PICO Developer — Unity PICO XR Guide Interaction Pack overview (6.3.x). https://developer.picoxr.com/document/pico-unity-pico-xr-guide/interaction-pack-overview/ (consultada 2026-12-22)
7. PICO Developer — Unity PICO XR Guide Hand Tracking. https://developer.picoxr.com/document/pico-unity-pico-xr-guide/hand-tracking/ (consultada 2026-12-22)
8. PICO Developer — Unity PICO XR Guide Eye-Hand Interaction. https://developer.picoxr.com/document/pico-unity-pico-xr-guide/eye-hand-interaction/ (consultada 2026-12-22)
9. PICO Developer — Unity PICO XR Guide Sense Pack overview. https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/ (consultada 2026-12-22)
10. PICO Developer — Unity OpenXR Guide Hand Tracking (6.3.x). https://developer.picoxr.com/document/pico-unity-openxr-guide/hand-tracking/ (consultada 2026-12-22)
11. PICO Developer — Unity OpenXR Guide Passthrough. https://developer.picoxr.com/document/pico-unity-openxr-guide/passthrough/ (consultada 2026-12-22)
12. PICO Developer — Unity OpenXR Guide Spatial Anchor. https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-anchor/ (consultada 2026-12-22)
13. PICO Developer — Unity OpenXR Guide Spatial Mesh. https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-mesh/ (consultada 2026-12-22)
14. PICO Developer — Native OpenXR overview. https://developer.picoxr.com/document/native/overview/ (consultada 2026-12-22)
15. PICO Developer — Unreal Integration SDK overview (3.4.0). https://developer.picoxr.com/document/unreal/overview/?v=3.4.0 (consultada 2026-12-22)
16. PICO Developer — PICO CLI docs/release notes. https://developer.picoxr.com/document/pico-cli/ (consultada 2026-12-22)
17. PICO Developer — Resources. https://developer.picoxr.com/resources/ (consultada 2026-12-22)
18. PICO Developer — News/Blog index. https://developer.picoxr.com/news/ (consultada 2026-12-22)
19. PICO Developer API — InteractionKind (Spatial UI). https://developer.picoxr.com/spatial-api/6.2.8/spatialui/foundation/com.pico.spatial.ui.foundation.gesture.data/-interaction-kind/ (consultada 2026-12-22)
20. PICO Developer API — SpatialPointerInfo. https://developer.picoxr.com/spatial-api/6.2.8/spatialui/foundation/com.pico.spatial.ui.foundation.gesture/-spatial-pointer-info/ (consultada 2026-12-22)
21. PICO Developer API — detectSpatialPointerEvent. https://developer.picoxr.com/spatial-api/6.2.8/spatialui/foundation/com.pico.spatial.ui.foundation.gesture/detect-spatial-pointer-event.html (consultada 2026-12-22)
22. PICO Developer API — EyeTrackingProvider. https://developer.picoxr.com/spatial-api/6.3.4/trackingpack/tracking/com.pico.spatial.tracking.eye/-eye-tracking-provider/ (consultada 2026-12-22)
23. PICO Developer — Eye tracking (Unity legacy doc, soporte de dispositivos). https://developer.picoxr.com/document/unity/eye-tracking (consultada 2026-12-22)
24. PICO Developer — Eye tracking (Unreal). https://developer.picoxr.com/document/unreal/eye-tracking (consultada 2026-12-22)
25. PICO Product — PICO 4 Ultra Enterprise (specs). https://www.picoxr.com/global/products/pico4-ultra-enterprise (consultada 2026-12-22)
26. PICO Developer — Web interaction. https://developer.picoxr.com/document/web/interaction/ (consultada 2026-12-22)
27. PICO Developer — Spatial Design: Input and interaction. https://developer.picoxr.com/document/spatial-design/input-and-interaction/ (consultada 2026-12-22)
28. PICO Developer — Godot overview (URL probada, sin contenido). https://developer.picoxr.com/document/godot/overview/ (consultada 2026-12-22)
29. PICO GitHub org (repos oficiales). https://github.com/orgs/Pico-Developer/repositories?type=all (consultada 2026-12-22)

### Primarias/comunitarias técnicas
30. GodotVR/godot_openxr_vendors issue #90 “PICO 4 Hand tracking and Passthrough”. https://github.com/GodotVR/godot_openxr_vendors/issues/90 (consultada 2026-12-22)

### Secundarias (contexto)
31. Nweon — “PICO分享：面向空间应用的全新3D交互方式” (describe InteractionKind/detectSpatial; útil pero no sustituye API docs). https://news.nweon.com/139283 (publicado 2026-04-03, consultada 2026-12-22)

## Notas de confianza

- **Alta confianza:** existencia de SDKs/herramientas, rutas de docs, features listadas en docs oficiales PICO y APIs.
- **Media confianza:** detalles de soporte real en PICO 4 Ultra para eye/face/body en combinaciones específicas de runtime (las docs públicas son heterogéneas entre generaciones).
- **Baja confianza / no verificado:** soporte Godot “oficial completo” para features PICO avanzadas; eye tracking en PICO 4 Ultra; microgestos/custom gestures documentados públicamente en detalle.

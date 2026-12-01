# Informe: Workspaces espaciales 3D, WebXR y productividad multi-ventana en XR

Investigación web para **PICO OS — Spatial Workspace XR** (R3F + `@react-three/xr` + `@react-three/uikit` + Zustand).

## Resumen ejecutivo

- El estándar de facto para ventanas WebXR es **anclaje persistente + layout curvo + composición por capas**. Los módulos `anchors` y `layers` existen en el runtime y están desactivados en `src/App.tsx:17-26`: la brecha de mayor impacto y menor esfuerzo.
- El layout semi-circular no es estético: **curvatura + baja densidad** reducen el tiempo de búsqueda en AR multi-ventana, y los usuarios esperan que una ventana arrastrada **se enganche a una ranura** al soltarla.
- El contenido HTML dentro de la escena cambió en 2026: **HTML-in-Canvas** (`THREE.HTMLTexture` + `InteractionManager`, three r184) permite DOM/CSS vivo e interactivo sobre mallas; el `<View>` de drei (scissor) **no funciona en XR**.

## Comparativa de enfoques

| Proyecto | Enfoque | Técnicas | URL |
|---|---|---|---|
| IWER / IWSDK (Meta) | Runtime WebXR emulado + framework ECS | `createAnchor`, `requestPersistentHandle`, hit-test, plane/mesh detection, `@iwer/sem` | [runtime](https://github.com/meta-quest/immersive-web-emulation-runtime) · [IWSDK](https://developers.meta.com/vr/documentation/iwsdk/guides/overview/) |
| three.js r184 | Motor, sin gestión de ventanas | `VRButton`/`XRButton`, `setAnimationLoop`, `HTMLTexture` + `InteractionManager` | [PR #31233](https://github.com/mrdoob/three.js/pull/31233) · [docs](https://threejs.org/docs/pages/InteractionManager.html) |
| `@react-three/xr` v6 | Capa React sobre WebXR | `createXRStore({layers, anchors, planeDetection, hitTest, foveation})`, `XRHitTest`, entorno sintético IWER | [store](https://pmndrs.github.io/xr/docs/tutorials/store) · [hit-test](https://pmndrs.github.io/xr/docs/tutorials/hit-test) |
| Wonderland Engine | Motor comercial WebXR | Componentes `anchor`, `hit-test-location`, `plane-detection`; anclas entre sesiones | [quick-start](https://wonderlandengine.com/getting-started/quick-start-mr/) |
| A-Frame | DSL declarativa sobre Three.js | ECS en DOM, `a-scene`, raycasters | [github](https://github.com/aframevr/aframe) |
| Exokit | Browser nativo que emula WebGL/WebXR | "Reality tabs", DOM→textura, hooks nativos | [github](https://github.com/exokitxr/exokit) |
| Wolvic (Igalia, MPL-2.0) | Browser XR open source | Multi-ventana/multi-tab, *hover-to-focus*, ventanas por orientación del control | [web](https://www.wolvic.com/en/) · [github](https://github.com/Igalia/wolvic) |
| Handows (IEEE VR'25) | Gestión multi-ventana por palma | Layout curvo H+V, snapping a ranuras, centro = tarea primaria | [arxiv](https://arxiv.org/html/2508.09469) |
| Multiview / Spatial Bar | Layout colaborativo y cambio de ventana | Semi-circular vs plano; *thumbnails* + gaze-teleport | [2511.17919](https://arxiv.org/html/2511.17919) · [2501.11754](https://arxiv.org/pdf/2501.11754) |
| Comercial | Escritorio virtual | Workrooms **cerrado 16/02/2026**; Fluid = browser multi-ventana Quest; Vision Pro = 1 monitor vs 3 | [alt.](https://startupstash.com/alternatives/horizon-workrooms/) · [VD](https://www.uploadvr.com/virtual-desktop-macos-streamer-update/) |

## Lecciones aplicables al proyecto

1. **Reactivar `layers` y `foveation`** (`src/App.tsx:17-26`: `layers: false`, `foveation: 0`). WebXR Layers compone fuera del eye-buffer: Meta reporta GPU Bus Busy **50.2 → 23.9** con el mismo contenido. Los paneles de texto denso (terminal y editor wZed) son candidatos ideales a *quad layer* `text-optimized`, más nítido. Foveation bajo (0.3-0.5) reduce el coste en PICO 4 Ultra.
2. **Anclaje persistente en vez de recentrado manual.** `SpatialRig.recenter()` (`src/components/Workspace.tsx:69`) recentra al origen de la sesión; el estado vive en coordenadas locales (`src/store.ts:65-76`) y se pierde al salir. Con `anchors: true` + hit-test, cada ventana desprendida se ancla a la superficie real y sobrevive con `requestPersistentHandle`/`restorePersistentAnchor`. Límite: **8 anclas persistentes por sitio** (Quest Browser).
3. **Hit-test + detección de planos en vez de recentrar.** Con `planeDetection`/`hitTest` activos (`XRHitTest` de `@react-three/xr`), el workspace se apoya en mesa o pared en passthrough AR; `plane-detection` exige Space Setup del usuario y `initiateRoomCapture()` (2-3 s de retardo). *Recenter* queda como fallback VR.
4. **HTML real para ventanas; uikit sólo para HUD.** Todo es `@react-three/uikit`, lo que obliga a reimplementar editor, terminal y resaltado en primitivas 3D. Con three 0.187 hay `THREE.HTMLTexture` + `InteractionManager` (r184): DOM/CSS vivo con hit-testing nativo, sin raycast propio. En Safari de visionOS el *fallback* es `three-html-render` (SVG `foreignObject`): estático ok, caro si se anima.
5. **Iterar sin visor con IWER.** `emulate: false` desactiva el emulador; v6.6 permite `createXRStore({ emulate: { syntheticEnvironment: 'entorno.json' } })` y `Cmd/Ctrl+Alt+E`. IWER emula Device API, Hand Input, hit-test, plane/mesh detection, anchors y layers; **no** DOM Overlay ni Lighting Estimation. Permite validar hit-test, snapping y persistencia desde el escritorio.

## Técnicas de layout/ventanas recomendadas

- **Geometría:** arco horizontal + curvatura vertical (preferencia medida en Handows), no anillo plano. Ventanas dentro de **±45° horizontal / +10° vertical**; la central aloja la tarea primaria.
- **Snap a ranuras:** al soltar una ventana arrastrada, engancharla a la ranura más próxima del layout ideal — expectativa explícita en estudios de multiview. Mantener la edición manual como capa superior.
- **Densidad:** menos densidad por ventana reduce el tiempo de búsqueda y el de decisión de "ausente" en AR multi-ventana.
- **Cambio rápido:** barra de miniaturas bajo el display con *gaze + click* (patrón *Spatial Bar*) fue lo más rápido para cambiar entre 20 ventanas.
- **Continuidad:** guardar en `localStorage` el layout relativo al ancla por ventana; sin ello, cada reingreso pierde la disposición.
- **Anclado vs. orbital:** en AR la ventana sigue al usuario sólo si está "pinned"; alternar anclaje al mundo y al visor sirve para terminal y lectura.

## Fuentes

- https://github.com/meta-quest/immersive-web-emulation-runtime
- https://developers.meta.com/vr/documentation/iwsdk/guides/overview/
- https://www.w3.org/TR/webxrlayers/
- https://developers.meta.com/vr/documentation/web/webxr-layers/
- https://prod.developers.meta.com/horizon/documentation/web/webxr-ffr/
- https://immersive-web.github.io/anchors/
- https://developers.meta.com/vr/documentation/web/webxr-mixed-reality/
- https://pmndrs.github.io/xr/docs/tutorials/store
- https://pmndrs.github.io/xr/docs/tutorials/hit-test
- https://developer.chrome.com/blog/html-in-canvas-origin-trial
- https://developer.chrome.com/docs/modern-web-guidance/guides/visual-design/interactive-content-in-3d-scenes
- https://github.com/mrdoob/three.js/pull/31233
- https://github.com/repalash/three-html-render
- https://arxiv.org/html/2508.09469
- https://arxiv.org/html/2511.17919
- https://arxiv.org/pdf/2501.11754
- https://dl.acm.org/doi/10.1109/TVCG.2024.3368930
- https://startupstash.com/alternatives/horizon-workrooms/
- https://www.uploadvr.com/virtual-desktop-macos-streamer-update/

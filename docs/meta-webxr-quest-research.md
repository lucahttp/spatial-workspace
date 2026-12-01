# Meta WebXR y spatial computing en Meta Quest — informe para `spatial-workspace`

Fuentes primarias de Meta (developers.meta.com). Verificado: 2026-12-01.

## Resumen ejecutivo

- **WebXR en Quest Browser cubre el núcleo de MR**: `immersive-vr`, `immersive-ar` con passthrough, planos, anchors persistentes y hand tracking de 25 articulaciones por mano. Mesh detection y depth sensing **no están documentados**: trátalos como experimentales.
- **El mayor salto disponible es WebXR Layers**: Meta midió 3,15 ms → 0,72 ms de GPU por frame y ~50% → ~24% de "GPU Bus Busy" al pasar el fondo a una capa. También elimina el doble muestreo que difumina el texto, crítico con UI densa.
- **Quest 3 y Quest 3S comparten plataforma** (XR2 Gen 2, 8 GB, 120 Hz); difieren en display (2064×2208/25 PPD/110° vs 1832×1920/20 PPD/96°) y óptica (pancake vs Fresnel). Validar diseño a 20 PPD, no solo 25.

## Tabla: feature → soporte Quest → notas → URL

| Feature | Soporte | Notas | URL |
|---|---|---|---|
| `immersive-vr` | Sí (Browser 7.0+) | WebVR eliminado en Browser 9.0 | [overview](https://developers.meta.com/vr/documentation/web/webxr-overview/) |
| `immersive-ar` / passthrough | Sí | Color en Quest Pro/Quest 3; grayscale en Quest 2; detectar con `isSessionSupported` | [MR](https://developers.meta.com/vr/documentation/web/webxr-mixed-reality/) |
| Plane detection | Sí | `requiredFeatures:['plane-detection']`; `detectedPlanes`; polígonos **siempre rectángulos**; `initiateRoomCapture()` (1 vez) | [MR](https://developers.meta.com/vr/documentation/web/webxr-mixed-reality/) |
| Anchors | Sí (persistentes) | `createAnchor` / `requestPersistentHandle` / `restorePersistentAnchor`; **máx. 8 por sitio**; no persisten en modo privado | [MR](https://developers.meta.com/vr/documentation/web/webxr-mixed-reality/) |
| Mesh detection | **No verificado** | Meta lista AR/Planes/Anchors, no mesh; IWSDK expone `meshDetection` sin lista de dispositivos | [iwsdk 11](https://developers.meta.com/vr/documentation/iwsdk/guides/11-scene-understanding/) |
| Hand tracking (25 joints) | Sí | `getJointPose`/`fillPoses`; **pinza de palma reservada al sistema** (izquierda = menú, sale de la sesión) | [hands](https://developers.meta.com/vr/documentation/web/webxr-hands/) |
| WebXR Layers / Media Layers | Sí | Render solo al cambiar la capa; media layers con `<video>` cross-origin | [layers](https://developers.meta.com/vr/documentation/web/webxr-layers/) |
| Space Warp | Experimental | Browser 24.2+ + flag `chrome://flags`; exige motion vectors + depth y `texture-array`; **no con transparencia** | [space-warp](https://developers.meta.com/vr/documentation/web/webxr-space-warp/) |
| Foveation (FFR) | Sí | `optionalFeatures:['medium-fixed-foveation-level']` o `XRWebGLLayer.fixedFoveation` 0–1; artefactos con texto | [ffr](https://developers.meta.com/vr/documentation/web/webxr-ffr/) |
| Frame rate control | Sí (16.4+) | `session.supportedFrameRates` / `updateTargetFrameRate()`; default 90 Hz (Quest 2) | [frames](https://developers.meta.com/vr/documentation/web/webxr-frames/) |
| WebGPU | Reciente/experimental | 146.0: WebGPU + depth projection; 152.1: composition layers (flag); 156.0 (13 nov 2026): "added WebGPU in WebXR" | [release notes](https://www.meta.com/help/quest/2988394104772773/) |
| Depth sensing (API) | **No verificado** | Solo "depth projection" experimental; sin guía oficial web | [browser 146.0](https://developers.meta.com/vr/downloads/package/browser/146.0/) |

## Best practices (diseño y performance)

- **Layouts**: default 1024×640 dp (landscape) o 400×640 dp; límites 320×500–1600×960 dp; recomendado 800×500 dp; testear 360–1280 dp de ancho y teatro. [layouts](https://developers.meta.com/vr/design/styles_layouts/)
- **Ventanas 2D en espacio**: ~45 cm para interacción directa con manos, ~70 cm con manos+controladores, ~1 m para indirecta; objetos a ~1 m bajo la línea de visión; *billboarding* en etiquetas; preferir contenido anclado al mundo. [mr-design](https://developers.meta.com/vr/design/mr-design-guideline/)
- **Hit targets**: ≥48×48 dp, **≥60×60 dp para controles primarios** con hand tracking, hit slop y espaciado. [hit targets](https://developers.meta.com/vr/design/styles_inputs_hit_targets/)
- **Multi-ventana**: una primaria + máx. 2 de soporte; ventanas espaciales **sin transparencia**; usable solo con la primaria. [multi-window](https://developers.meta.com/vr/design/multi-window-layouts/)
- **Rendimiento**: Quest es fragment-bound; ordenar opacos front-to-back, reducir overdraw, pocas luces, sombras caras (consumen draw calls), KTX2/Basis, no dibujar transparencias invisibles, escalonar actualizaciones, evitar post-proceso a buffer intermedio (rompe FFR y MSAA). [perf-bp](https://developers.meta.com/vr/documentation/web/webxr-perf-bp/) · [perf-workflow](https://developers.meta.com/vr/documentation/web/webxr-perf-workflow/)
- **Presupuestos**: 60 fps 16,6 ms · 72 fps 13,7 ms · 90 fps 11,1 ms. **2D web en Browser**: sin `:hover`; targets ≥48×48 px CSS; ventana 1280×670 px (500×495–2000×1070). [browser-specs](https://developers.meta.com/vr/documentation/web/browser-specs/)

## Aplicación al proyecto (`spatial-workspace`)

Estado actual en `src/App.tsx:17`: `foveation: 0`, `layers: false`, `handTracking: true`, `anchors/planeDetection/meshDetection: false`.

1. **Activar `layers: true`**: mayor impacto; la UI usa `@react-three/uikit` en `Workspace.tsx` y `SpatialCodeStudio.tsx` y sufre el doble muestreo. *No verificado*: si `@react-three/xr` v6.6.32 expone projection layers utilizables — confirmar antes de invertir.
2. **Subir foveation** de 0 a `medium`/`high`; combinar con layers para compensar la degradación de texto.
3. **Anchors + planos en modo AR**: `planeDetection` da superficies reales; `anchors` permite persistir la posición del workspace (tope 8; borrar historial las elimina).
4. **Evitar la pinza de palma** (sale de la sesión) en gestos de `Carousel.tsx` y `services/handTracking.ts`.
5. **Objetivo 90 fps / 11,1 ms** con el stack actual (`@huggingface/transformers`, `onnxruntime-web` en cliente): medir en dispositivo; auditar draw calls de `SpatialCodeStudio.tsx`.
6. **Quest 3S como objetivo de paridad**: validar a 20 PPD / FOV 96°.
7. **Debug**: `adb reverse` + `chrome://inspect`; `ovrgpuprofiler -t` para FFR; RenderDoc Meta Fork para draw calls.

## Fuentes

Documentación de Meta Developer Center: sección [Web > Meta Quest Browser](https://developers.meta.com/vr/documentation/web/webxr-overview/) (overview, MR, hands, layers, FFR, frames, space warp, perf, specs, release notes) y [Design](https://developers.meta.com/vr/design/) (layouts, mr-design, hit targets, multi-window, compare-devices). Guías de referencia: [VRC requirements](https://developers.meta.com/vr/resources/publish-quest-req/), [IWSDK escena](https://developers.meta.com/vr/documentation/iwsdk/guides/11-scene-understanding/).

**No verificado**: mesh detection y depth sensing en Quest Browser; soporte real de Layers en `@react-three/xr` v6; cobertura de `immersive-ar` en Quest 3 (la doc de MR aún menciona Quest 2/Pro). Verificar en dispositivo con feature detection de `navigator.xr`, nunca con UA.

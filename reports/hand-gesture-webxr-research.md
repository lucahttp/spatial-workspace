# Detección de manos y gestos en navegador para WebXR

## Resumen ejecutivo

- **WebXR Hand Input es el camino primario en XR**: 25 articulaciones semánticas con pose 3D y radio por joint, coste ~0 para la app. Chrome/Quest Browser y Safari en visionOS lo soportan; **iOS Safari no tiene WebXR**, ahí sólo cabe cámara.
- **MediaPipe Tasks Vision es la ruta de visión universal**: `hand_landmarker.task` (21 puntos, 7.82 MB FP16, Apache-2.0) y `gesture_recognizer.task` (8.37 MB, 7 gestos) corren on-device en WASM/WebGL. Su clasificador opera sobre **geometría de landmarks, no píxeles**.
- **Estrategia ganadora: híbrida y en capas**. WebXR joints → heurística cinemática en tiempo real (pinch/grip/point/open); ML sólo como fallback de cámara y para gestos discretos.


## Tabla comparativa

| Lib / modelo | Latencia | Tamaño | Precisión | Soporte | Licencia | URL |
|---|---|---|---|---|---|---|
| **WebXR Hand Input** | 0 ms app | 0 | Óptima: joints reales + radio | Chrome/Edge 131+, Quest, Android XR, Safari visionOS. **No iOS Safari** | W3C | https://www.w3.org/TR/webxr-hand-input-1/ |
| **MediaPipe Hand Landmarker** | 17.1 ms CPU / 12.3 ms GPU (Pixel 6) | 7.82 MB FP16 | Alta; error en mm | Chrome/Edge/Firefox/Safari (WASM+WebGL) | Apache-2.0 | https://developers.google.com/edge/mediapipe/solutions/vision/hand_landmarker |
| **MediaPipe Gesture Recognizer** | 16.8 ms CPU / 20.9 ms GPU | 8.37 MB | Buena: Closed_Fist, Open_Palm, Pointing_Up, Thumb_Up/Down, Victory, ILoveYou | Igual; **CPU gana a GPU** | Apache-2.0 | https://developers.google.com/edge/mediapipe/solutions/vision/gesture_recognizer |
| **`@mediapipe/hands`** (legacy) | ~25–40 ms | ~6 MB | Buena, API vieja | **Superado por Tasks** | Apache-2.0 | https://github.com/google-ai-edge/mediapipe-solutions |
| **onnxruntime-web + exports ONNX** | 2–8 ms WebGPU; 15–30 ms WASM+SIMD | 10.9 MB detector + <1 MB clf | Igual a MediaPipe | WebGPU Baseline (Safari 26+); WASM universal | MIT + Apache-2.0 | https://onnxruntime.ai/docs/execution-providers/WebGPU-ExecutionProvider.html |
| **transformers.js** | Igual a ORT-web | Variable: sin pipeline de manos | N/A; útil con MLP externo | WebGPU (Safari 26+) / WASM | Apache-2.0 | https://huggingface.co/docs/transformers.js/guides/webgpu |

## Pipeline recomendado (pinch / grip / point / open)

1. **Capa 0 — capacidad**: `isSessionSupported('immersive-vr')` + `requestSession({optionalFeatures:['hand-tracking']})`. Si hay `XRInputSource.hand` → Capa 1; si no → Capa 2.
2. **Capa 1 — WebXR joints**: por frame, `fillPoses()` + `fillJointRadii()` para los 25 joints en un batch. Normalizar por **radio del joint** (invariante por usuario), no por distancia absoluta.
3. **Capa 2 — heurística cinemática**: *pinch*: `dist(thumb-tip, index-tip) < k·(r_thumb + r_index)` con histéresis (on <0.8·T, off >1.2·T) y gate de velocidad ≥15 cm/s. *grip*: curledness = 1 − dist(tip,wrist)/palmSpan > 0.7 en ≥3 dedos. *point*: índice extendido (dist(index-tip,index-MCP) > 1.3·palmSpan) y resto curled; apuntar con el rayo MCP→tip. *open*: curledness < 0.25.
4. **Capa 3 — suavizado**: One Euro filter o EMA (α≈0.3); sin esto el jitter dispara falsos gestos.
5. **Capa 4 — fallback de cámara**: MediaPipe HandLandmarker `LIVE_STREAM` + `delegate:'GPU'`, mapeando sus 21 landmarks a los nombres de joint de WebXR (escala por palmSpan). Así **una sola lógica** para XR y flat.
6. **Capa 5 — ML opcional**: gestos discretos (ASL, pinza con rotación): MLP/embedder sobre landmarks con ORT-web o `GestureRecognizer`.

## Cuándo usar heurística vs ML

**Heurística** para pinch/grip/point/open (continuos, umbrales claros), XR nativo, o cuando importan ms y bytes: determinista, sin modelo, error acotable. **ML** para gestos discretos y no lineales (palabras de señas) con variabilidad de personas/luz; entrenar **siempre sobre landmarks**, no píxeles: modelo de decenas de KB, rápido en CPU y más robusto. **Nunca** ML sobre píxeles en tiempo real si ya hay detector de landmarks.

## 5 recomendaciones para el proyecto

1. **Mantener la heurística como fuente de verdad.** `src/services/handTracking.ts` ya hace pinch/grip/point/open con palmSpan: escalar umbrales fijos (`0.035`) por radio de joint o palmSpan y añadir histéresis + One Euro filter. Máximo impacto, coste cero.
2. **Umbrales relativos, nunca absolutos.** Hoy `pinchDistance < 0.035` depende del usuario; WebXR da el radio del joint.
3. **Implementar el fallback de cámara** con HandLandmarker mapeado a nombres de joint WebXR: hoy `initTransformersHandEngine()` sólo inicializa el runtime y nunca infiere.
4. **GPU para landmarks, CPU para gesto**: Gesture Recognizer es más rápido en CPU (16.8 vs 20.9 ms). Reservar WebGPU/WASM al detector.
5. **Carga perezosa + caché**: 7.82 MB bajo demanda, cachear en Cache Storage, same-origin. Todo on-device → privacidad total. Reutilizar `onnxruntime-web@1.31.1` y `@huggingface/transformers@4.3.2` ya instalados, sin dependencias nuevas.

## Fuentes

- W3C WebXR Hand Input L1: https://www.w3.org/TR/webxr-hand-input-1/ · MDN XRHand: https://developer.mozilla.org/en-US/docs/Web/API/XRHand
- Soporte Hand Input (Chrome 131+): https://web-platform-dx.github.io/web-features-explorer/features/webxr-hand-input.json
- Quest / Vision Pro / Android XR: https://dmnshd.gg/blog/webxr-hand-tracking
- Hand Landmarker: https://developers.google.com/edge/mediapipe/solutions/vision/hand_landmarker
- Gesture Recognizer: https://developers.google.com/edge/mediapipe/solutions/vision/gesture_recognizer
- MediaPipe Web setup: https://developers.google.com/edge/mediapipe/solutions/setup_web
- Tamaños de bundles: https://huggingface.co/litert-community/MediaPipe-GestureRecognizer
- ORT Web WebGPU EP: https://onnxruntime.ai/docs/execution-providers/WebGPU-ExecutionProvider.html · WASM threads: https://onnxruntime.ai/docs/tutorials/web/performance-diagnosis.html
- WebNN EP: https://webnn.io/en/learn/tutorials/onnx-runtime/onnx-runtime · WebNN vs nativo: https://www.w3.org/2024/01/webevolve-series-events/media/slides/hu-ningxin.pdf
- Transformers.js WebGPU: https://huggingface.co/docs/transformers.js/guides/webgpu
- Safari 26 y WebGPU: https://webkit.org/blog/17333/webkit-features-in-safari-26-0/ · Soporte WebGPU: https://threejsresources.com/webgpu/browser-support
- WebXR en Safari/iOS: https://digitalimmersivebox.com/articles/webxr-browser-vr-ar
- Exports ONNX MediaPipe: https://huggingface.co/anira-project/mediapipe-gesture-recognizer

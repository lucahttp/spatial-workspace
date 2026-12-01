# Informe consolidado — Investigación código + web (11 subagentes)

> Proyecto: **PICO OS — Spatial Workspace XR** (`C:\Users\lucas\spatial-workspace`)
> Fecha: 2026-12-01 · Modo: solo lectura (no se modificó código de la app)

## 0. Cómo se hizo

- **11 subagentes en paralelo**, repartidos en 3 proveedores: `antigravity/gemini-4-neon` (5), `acpRegistry_minimax_code/M3.1-Flash-thinking` (6). `opencode/free/auto` se descartó (router local `:4141` caído) y `antigravity/claude-sonnet-5-5` agotó cuota de terceros (~121 h).
- **No hay MCPs** `codebase-memory` / `context` / `browser` configurados en `~/.config/opencode/opencode.json`. Se usaron herramientas nativas de repo + acceso web de cada agente.
- Artefactos crudos: `docs/AUDIT-IA-VOZ-STACK.md`, `docs/informe-webxr-espacial.md`, `reports/review-xr-input-interaction.md`, `reports/hand-gesture-webxr-research.md`.

## 1. Veredicto ejecutivo (top 10, por severidad)

1. **Secreto expuesto**: `VITE_AZURE_AI_KEY` se compila en el bundle público y se guarda en claro en `localStorage` (`src/services/azureFoundryVoice.ts`), contradiciendo su propio comentario de cabecera. Rotar la clave ya.
2. **Ejecución sin sandbox**: `spatialRuntime` corre código de usuario con `AsyncFunction` en el origen de la app con acceso a `window`/`localStorage` (`src/services/spatialRuntime.ts:96`) → exfiltración trivial de la clave.
3. **Contrato de input roto**: `GripRayPointers` montado 2 veces y dos Handles del carrusel sin `GRAB_USERDATA`/`filter` → el trigger arrastra y el grip no agarra.
4. **Gestos de mano casi decorativos**: `pinch` y `point` se calculan pero ningún consumidor los usa; solo `grip` mueve la píldora. Sin fallback de cámara real (`initTransformersHandEngine` nunca infiere).
5. **Plataforma WebXR infrautilizada**: el store desactiva `layers`, `anchors`, `foveation` y `emulate` (`src/App.tsx:17`). Layers = −50 % GPU Busy en Meta; anclas = layout persistente (8/sitio); IWER = test en desktop.
6. **UI real ≠ README**: 85 % es *dark glassmorphism*; el pastel vive solo en las tarjetas. Tarjetas desprendidas con **contraste ilegible** (fondo oscuro + texto oscuro, `Carousel.tsx:567/647`).
7. **Perf por `setState` en `useFrame`**: `EqualizerBar` y dwell de affordance re-renderizan a 60–90 Hz.
8. **Pipeline de voz frágil**: `ScriptProcessor` (deprecado) en main thread, 3 consumidores de mic sin `stop()`, `AudioContext` sin `resume()` (iOS), `wasmPaths` a CDN, frame size de Silero incorrecto (1920 vs 512).
9. **Degradación silenciosa**: si ONNX falla, la UI sigue mostrando "Foundry Conectado"; no hay function-calling real (delegación por regex de palabras en español).
10. **Godot es un vertical slice** con bugs (bimanual roto con mano 0, `add_card` por frame, Dock/Ajustes sin señales); Web es el producto maduro.

## 2. Hallazgos por tema

### 2.1 Arquitectura y estado (C1)
- Híbrido 2D/3D: HUD HTML sobre `<Canvas events={noEvents}>` + `<XR>` + `<PointerEvents>`; ventanas con `uikit` + `handle` dentro de `SpatialRig` (auto-centrado a altura de ojos).
- **Estado fragmentado**: `useWorkspace` (zustand) + singletons mutables (`vfs`, `spatialRuntime`, `azureFoundryVoice`, `wakeWordService`) con buses `subscribe` ad-hoc y `getState()` directo.
- Duplicación `GripRayPointers` (`App.tsx:744` y `Workspace.tsx:502`).
- Timers sin cancelar (`store.ts`), `main.tsx` parchea `window.requestAnimationFrame` global, `wakeWordService` importa de `hooks/` (inversión de capas).
- Paneles flotantes leen `spatialRuntime.getLogs()`/`vfs.getFilePaths()` **sin suscribirse**; `FloatingAiPanel` no rellena `inputMsg`.
- `SpatialCapsule` lee `(window as any).__gl?.camera` inexistente.

### 2.2 Input XR y manos (C2)
- Dos canales: `select` (trigger) = UI; `grip-ray` (squeeze) = arrastre solo para colliders con `userData.spatialGrab`.
- `pinch`/`point` **sin consumidor**; `grip` solo visual. `isGripActive` es booleano global ("último gana" entre mano/mando).
- `gl.xr.getController(index)` desalineado con `useXRInputSourceStates()` (incluye manos) → haz en el mando equivocado.
- **Bug de dwell**: `hoverTotalRef -= dwellMs * 0.5` por frame → se agota en ~2 frames.
- `setDwellProgress` por frame; `jointMapRef` no se limpia al perder tracking.
- Grip ray sobre `targetRaySpace` (debería `gripSpace`); retículo fijo a 2.2 m; proximidad a `camera` plana, no XR.
- Umbrales `1 s / 0.9 m` ≠ README (`3 s / 0.42 m`).
- **Vision Pro sin controllers**: sin `inputSource.hand` ni gamepad → sin input espacial.

### 2.3 Diseño y motion (C3)
- Tokens: `theme.ts` exporta ~18 tokens huérfanos; colores/radios/tamaños hardcodeados en muchos componentes; `cleanText()` elimina tildes/ñ (malo en español).
- Motion: GSAP solo en modales DOM (`back.out(1.5)`, 0.35 s); cápsulas sin GSAP pese al README; `useFrame` con lerps manuales (`delta*7/8`).
- `BorderBeam` radius `24` vs `.modal-card` `28`; `ORB_COLORS` duplicado; botón `Hand ML` ausente del HUD.
- Pads: `TrashPedestal` oculta `'archive'` al cerrarse; Panel con 3 botones de cerrar.

### 2.4 IA / voz / agente (C4) — seguridad primero
- Pipeline: mic → `AudioBatcher` (ScriptProcessor 4096, main thread) → resample 48k→16k → `HeyBuddy` (Mel → SpeechEmbedding → SileroVAD → WakeWord×2 ONNX) → `SpeechRecognition` es-ES → `azureFoundryVoice` → Azure `POST /chat/completions` → delegación regex → `spatialRuntime.runFile` → VFS `localStorage` → Preview → `speechSynthesis`.
- **P0**: clave `VITE_` en bundle público + `localStorage`; sin sesión realtime (`wsEndpoint` sin usar, `WZED_TOOLS` no llegan a Azure); `AsyncFunction` sin sandbox.
- **P1**: `useMicLevel` sin `track.stop()` (indicador de mic permanente, 3 consumidores); `AudioContext` sin `resume()` (iOS); ONNX en `onaudioprocess`; `ort.env.wasm.wasmPaths` a CDN; Silero recibe 1920 muestras cuando v5 espera 512.
- Degradación silenciosa en fallo de ONNX.

### 2.5 Plataforma WebXR (W3)
- `createXRStore({ foveation:0, layers:false, anchors:false, planeDetection:false, emulate:false })` (`src/App.tsx:17`).
- `layers:false` → Meta GPU Busy **50.2 → 23.9**; terminal/editor son candidatos a *quad layer* `text-optimized`.
- `anchors:false` + `SpatialRig.recenter()` pierde el layout al salir de sesión; límite real **8 anclas/sitio** en Quest Browser.
- `emulate:false` → IWER permite hit-test/planos/anclas/layers en desktop (`Cmd/Ctrl+Alt+E`).
- **`<View>` de drei no funciona en XR** (usa `gl.scissor`). Ruta: HTML-in-Canvas con `THREE.HTMLTexture` + `InteractionManager` (three r184, ya en 0.187); fallback Safari visionOS `three-html-render`.
- Layout curvo con respaldo empírico: ±45° H / +10° V y *snap-to-slot* al soltar.
- Horizon Workrooms cerró 16/02/2026; comparables vivos: Fluid, Immersed, vSpatial.

### 2.6 Ecosistema pmndrs (W1)
- v6 = `createXRStore` + `<XR>` + `<PointerEvents>` + `events={noEvents}`; `handle` en paquete aparte; uikit flexbox/MSDF.
- **v6 incompatible con v5**; drei ya no tiene componentes XR; `OrbitControls`/`TransformControls` rompen el input XR → `OrbitHandles`/`TransformHandles`.
- Estudiar: `pmndrs/xr/examples/{uikit,handle,editor}`, `pmndrs/uikit/examples/{dashboard,lucide}`, `three.js webxr_vr_handinput_pointerdrag`.
- Yoga sin `min-height:auto`; uikit necesita `localClippingEnabled` + `reversePainterSortStable`; `useTTF` requiere `<Suspense>`.

### 2.7 Diseño espacial e inspiración (W2, W6)
- Escala ~`1360 pt/m`; ventana estándar `1280×720 pt` (~0.94×0.53 m); confort `1.5–2.0 m`; FOV `±33.5°` H / `±20°` V; hit `≥60×60 pt`; tipo base `17 pt` (mín. 12), Medium/Bold; radios `32–46 pt`; motion `150–350 ms` con resortes críticamente amortiguados.
- **Tema dual**: vidrio claro + texto oscuro en VR inmersivo; vidrio pastel ahumado + texto blanco en passthrough AR.
- Efectos: sombra SDF difusa (en vez del `planeGeometry` negro), Border Beam 3D por shader, `gsap.quickTo` + `back.out(1.3)`, anillo vocal dual (mic usuario vs cognición IA).

### 2.8 Voz y manos on-device (W5, W4)
- **hey-buddy (Apache-2.0) + Silero VAD (MIT)** = único stack viable en navegador; inferencia en Web Worker con `onnxruntime-web` **wasm EP** (WebGPU no en Safari/iOS).
- openWakeWord descartado (modelos CC-BY-NC-SA, sin JS). Porcupine solo si se exige precisión comercial.
- **Privacidad**: no enviar audio pre-wake al cloud; turn-taking al `semantic_vad` del servidor.
- Manos: WebXR Hand Input (25 joints, ~0 coste) como fuente primaria; MediaPipe Tasks Vision (21 landmarks, 7.82 MB Apache-2.0) como fallback de cámara. Umbrales **relativos al radio de joint/palmSpan** + histéresis + filtro One-Euro.

### 2.9 Godot (C5)
- Web más maduro; Godot con bugs: `break` impide bimanual con mano 0, `add_card` por frame con trigger, paneles bajo `Node` (no `Node3D`), Dock/Ajustes sin señales, `set_passthrough(false)` no restaura el entorno.
- **Godot → Web**: proximidad real a manos `<0.38 m`, billboard de affordance, TopBar 3D inmersiva, `set_solo_view` genérico.
- **Web → Godot**: `SpatialRig` recentrado, rayo láser, dwell con decay, store central, tokens visionOS.

## 3. Riesgos priorizados

| Prio | Riesgo | Archivo |
|---|---|---|
| **P0** | Clave Azure en bundle + `localStorage` | `src/services/azureFoundryVoice.ts` |
| **P0** | `AsyncFunction` sin sandbox con acceso a storage | `src/services/spatialRuntime.ts:96` |
| **P0** | Contrato input roto / punteros duplicados | `src/App.tsx:744`, `src/components/Workspace.tsx:502`, `src/components/Carousel.tsx:461,967` |
| **P0** | Contraste ilegible en ventanas desprendidas | `src/components/Carousel.tsx:567,647` |
| **P1** | Gestos `pinch`/`point` sin consumidor | `src/services/handTracking.ts:109` |
| **P1** | `setState` por frame (perf XR) | `src/components/Workspace.tsx:190`, `src/hooks/useSpatialAffordance.ts:69` |
| **P1** | Layers/anchors/foveation/emulate desactivados | `src/App.tsx:17` |
| **P1** | Ciclo de vida audio/mic/ONNX | `src/hooks/useMicLevel.ts`, `src/services/heybuddy/*` |
| **P1** | Delegación regex, sin function-calling realtime | `src/services/azureFoundryVoice.ts` |
| **P1** | Bug dwell (`0.5` por frame) y `isGripActive` global | `src/hooks/useSpatialAffordance.ts:75`, `src/store.ts` |
| **P2** | Deuda de tokens / `cleanText` sin acentos | `src/theme.ts`, `src/components/Ui.tsx` |
| **P2** | Godot: bimanual, `add_card` por frame, señales | `godot-spatial-workspace/scripts/**` |

## 4. Roadmap sugerido

- **Fase 0 — Seguridad (inmediato)**: rotar `AZURE_AI_KEY`, eliminar `VITE_` del bundle, sacar secretos de `localStorage`, sandbox del runtime VFS (iframe `postMessage`/Worker con path normalization + timeout).
- **Fase 1 — Corrección de interacción**: un solo `GripRayPointers`, `GRAB_USERDATA`/`filter` en todos los Handles, `gripSpace`, estado de grip por `inputSource`; conectar `pinch`/`grip`/`point` con FSM + histéresis + One-Euro.
- **Fase 2 — Perf y plataforma**: quitar `setState` por frame (refs/signals); activar `layers` (quad text), `anchors`, `foveation`, `emulate`; evaluar HTML-in-Canvas frente a `<View>`.
- **Fase 3 — Audio/IA**: `AudioWorklet` + Worker ONNX, `stop()`/`resume()`, `wasmPaths` local, frame Silero correcto; function-calling real y estado honesto (sin "Conectado" falso).
- **Fase 4 — Diseño**: sistema dual de superficies, tokens→CSS vars, MSDF Latin-1 (tildes/ñ), motion unificado (`gsap.quickTo`, sombra SDF, border beam shader), tema dual VR/passthrough.
- **Fase 5 — Estrategia**: decidir Godot (arreglar o congelar) y portar solo ideas de valor (proximidad a manos, TopBar 3D).

## 5. Fuentes y artefactos

- Internos: `docs/AUDIT-IA-VOZ-STACK.md`, `docs/informe-webxr-espacial.md`, `reports/review-xr-input-interaction.md`, `reports/hand-gesture-webxr-research.md`.
- Externos citados por los agentes: Apple HIG (visionOS), PICO Developer Docs, pmndrs (xr/uikit/handle) + `pmndrs/xr` examples, three.js WebXR examples, MediaPipe Tasks Vision, W3C WebXR Hand Input, onnxruntime-web docs, hey-buddy, Silero VAD, Magic UI BorderBeam, libraries.dev Orbs, GSAP docs.
- Ampliaciones: `docs/AUDIT-SISTEMA-DISENO.md`, `reports/visual-design-flat-pastel-glass.md`.

## 6. Cambios implementados (Fase 0/1)

Verificado con `npm ci` + `npm run build` (`tsc -b && vite build`, 4375 módulos, 16 s, OK).

- **Seguridad (clave)**: eliminado el fallback `VITE_AZURE_AI_KEY` / `VITE_AZURE_FOUNDRY_WS` del bundle; la clave y el WS pasan a `sessionStorage` (no persisten en `localStorage`); migración que borra las claves legadas de `localStorage`. `src/services/azureFoundryVoice.ts`.
- **Contrato de input**: eliminado el `GripRayPointers` duplicado en `src/components/Workspace.tsx`; añadidos `filter={canStartDrag}` + `userData={{ [GRAB_USERDATA]: true }}` a los dos Handles que faltaban (tarjeta del arco y riel del carrusel) en `src/components/Carousel.tsx`.
- **Perf**: `useSpatialAffordance` ya no hace `setState` por frame (publica en pasos ≥5% y en los límites) y el decay usa `delta` real (~2 s en vez de ~2 frames); `EqualizerBar` actualiza como máximo ~12 Hz y solo al cambiar de valor. `src/hooks/useSpatialAffordance.ts`, `src/components/Workspace.tsx`.
- **Visual**: tarjetas desprendidas con superficie pastel (`color.glassCard`) y texto oscuro legible, en vez de fondo oscuro + texto oscuro. `src/components/Carousel.tsx`.
- **Audio**: `useMicLevel` guarda el `MediaStream`, llama `track.stop()` en cleanup (evita el micrófono siempre activo) y hace `AudioContext.resume()` cuando está suspendido (iOS). `src/hooks/useMicLevel.ts`.

Pendiente (requiere decisión/pruebas en dispositivo): sandbox real del runtime VFS (Worker/iframe), activar `layers`/`anchors`/`foveation`/`emulate` en `createXRStore`, conectar `pinch`/`point` a acciones, y refactor `AudioWorklet` + ONNX en Worker.

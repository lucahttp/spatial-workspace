# Mr. Meeseeks — ronda performance (23 dic 2026)

Tres subagentes con los modelos pedidos por el usuario (`opencode/opencode-go/beam-contributor`, `opencode/opencode-go/iceman-contributor-free`, `opencode/free/opencode-go:subq-savant-1.4-free`) trabajaron **solo con consignas públicas y genéricas**. No accedieron a archivos, rutas, código ni datos del repositorio; se les prohibió usar herramientas locales de workspace/shell/git. Savant tampoco usó herramientas web en esta sesión, por lo que sus URLs son puntos de entrada conocidos y quedan marcadas como no verificadas.

| Mr. Meeseeks | Modelo | Rol | Entregable |
|---|---|---|---|
| **Beam** | `opencode/opencode-go/beam-contributor` | Diseño | Spec de UI espacial performance-safe (shaders de vidrio, degradación adaptativa, feedback, layout, 10 vectores de aceptación) |
| **Iceman** | `opencode/opencode-go/iceman-contributor-free` | QA | Matriz QA y plan de aceptación para 72 Hz en MR passthrough (métricas, umbrales, escenarios, regresiones, checklist) |
| **Savant** | `opencode/free/opencode-go:subq-savant-1.4-free` | Investigación | Guía pública para 72 Hz estable en XR standalone + comparativa de plataformas + 10 recomendaciones rankeadas |

---

## 1. Beam — Performance-safe spatial UI design spec

### Visual Fidelity Budget
- **Expensive per fragment:** multi-pass Gaussian blur, exponential transmittance falloff, procedural hash/noise/FBM, refraction distortion, high-order specular, supersampling, many overlapping alpha-blended glass layers.
- **Cheap look-alikes:** single-pass box/low-pass blur, prefiltered background mip, tinted transparency, fresnel rim via `smoothstep`, fake refraction via small UV offset, gradient alpha, dithered transparency, static noise texture, subtle vignette.
- **Legibility guardrails over passthrough:** body text contrast ≥ 4.5:1; large text ≥ 3:1; text scrim opacity ≥ 0.55 behind text (avoid unscrimmed glass); minimum angular sizes body ≥ 1.0°, captions ≥ 0.8°, icons ≥ 1.2° (avoid < 0.5°); stable text with no quality-driven layout shift.

### Adaptive Quality / Degradation States

| State | Panel texture / render scale | Foveation | MSAA | Viewport updates |
|---|---:|---|---|---|
| Idle | ≤ 720p long edge; scale 0.85 | High fixed | Off | Event-driven or 2–4 Hz |
| Hover / interacting | Active panel ≤ 1080p; scale 1.0 | Moderate dynamic | 2x only on one focused text panel if headroom | Active panel live; others throttled |
| Low FPS | Drop to 0.75 scale; disable blur/noise | Aggressive | Off globally | Pause nonessential updates |

**Rules:** idle panels render on demand; no continuous per-frame CPU work. MSAA off globally by default; optional 2x only for one focused text-heavy panel in normal mode. Reduced motion: quality changes use opacity/crossfade, never spatial reflow or sudden disabling.

### Interaction and Feedback
- Communicate subtle quality changes quietly: one low-amplitude haptic pulse on state entry, optional dock badge, no repeated toasts or sounds.
- Sustained low FPS (> 2 s) may show a single low-power indicator in settings/dock, announced once for assistive tech.
- Do not degrade during text entry, precision manipulation, hand-tracking calibration, safety prompts, or active media playback; defer changes to idle boundaries.
- Fallback order: render scale/foveation → blur/noise → panel texture resolution → animation count → nonessential panel count. Never reduce hand tracking below usable interaction fidelity.

### Panel Sizing and Spatial Layout
- Primary panels: 1.0–1.5 m; secondary: 1.5–2.0 m; avoid < 0.75 m.
- Panel width 20–35° max; keep within central ~60° FOV.
- Max 3–4 visible panels, one interactive at a time; keep dock small and persistent.
- Auto-facing: gentle follow with dead zone; lock during interaction; no snapping. Limit transparency layers to ≤ 2; avoid overlapping glass panels.

### Acceptance Vectors
| # | Scenario | Expected behavior / pass criteria |
|---:|---|---|
| 1 | Idle workspace 10 s | On-demand rendering; no continuous viewport updates; FPS ≥ 68 |
| 2 | Hover panel | Only hovered panel full-res; no global degradation |
| 3 | Sustained < 60 FPS for 1 s | Degraded state within one frame; interaction responsive; no layout shift |
| 4 | Text over passthrough | Contrast ≥ 4.5:1; scrim ≥ 0.55; readable at 1 m |
| 5 | Hand tracking pinch/drag | No jitter; interaction latency ≤ 50 ms; no degradation during gesture |
| 6 | Active WebView panel | Full-res retained; updates only on content change |
| 7 | Rapid quality transitions | No flicker; reduced-motion crossfade only |
| 8 | Four simultaneous panels | ≤ 2 transparency layers; FPS ≥ 64 |
| 9 | Dock always visible | Legible in all states; no quality-induced occlusion |
| 10 | Reduced motion enabled | No spatial reflow; opacity transitions only |

---

## 2. Iceman — XR Performance QA & Acceptance Plan

### Metric Definitions & Interpretation
| Metric | Use | Trustworthiness |
|---|---|---|
| **App FPS** (frames app successfully submits/s) | App/render-loop health; primary optimization target | High from runtime timestamps over a window; noisy as instant read |
| **Compositor FPS** (frames system compositor displays, may include reprojection) | User-perceived smoothness | High for comfort; misleading alone because it can mask app drops |
| **Per-frame CPU time** | Find CPU bottlenecks (tracking, UI, layout) | High from timeline profiler; medium if sampled coarsely |
| **Per-frame GPU time** | Find shader/overdraw/fill bottlenecks | High from GPU timeline; low if inferred from utilization only |
| **Missed vsync / frame drops** (> 13.89 ms) | Stutter/judder risk | High when counted by runtime/profiler |
| **Frame time p50/p95/p99** | Stability/comfort | High from timestamp logs; avoid single-frame snapshots |
| **Motion-to-photon latency** | Comfort, tracking responsiveness | Medium-high if runtime-reported; low without synchronized instrumentation |
| **GPU utilization %** | Directional saturation signal | Noisy on mobile (DVFS, shared blocks); never pass/fail alone |
| **Memory PSS/RSS/VRAM** | Leaks, texture pressure, OOM risk | Medium-high for trends; noisy for "free memory" |
| **Thermal / battery** | Sustained-performance viability | High as trend over soak; noisy in short runs |

**Rule:** pass/fail uses runtime frame timestamps, missed-vsync counts, p95/p99 frame time. Utilization/instant FPS are diagnostic only.

### Pass/Fail Thresholds (72 Hz = 13.89 ms)
Protocol: warm-up 60 s; minimum sampling 120 s steady-state per scenario; 300–600 s for soak; battery > 30 %; record temperature/brightness/passthrough/build; 3 interleaved before/after trials.

| Metric | Baseline | After (acceptance) |
|---|---|---|
| Steady-state app FPS mean | record (~55–60 expected) | **≥ 71.0** mean; no 5 s window < 68 |
| p95 frame time | record | **≤ 14.2 ms** |
| p99 frame time | record | **≤ 20.0 ms** (no regular spikes) |
| Missed vsync | record | **≤ 2.0 %** (≤ 1 % target) |
| Motion-to-photon / runtime latency | record | p95 ≤ 25 ms or platform comfortable range; no regression > 10 % |
| App CPU frame time p95 | record | ≤ 10 ms or ≥ 15 % improvement if CPU-bound |
| GPU frame time p95 | record | ≤ 12 ms or ≥ 15 % improvement if GPU-bound |
| Memory growth over 10 min | record | < 50 MB net; no unbounded climb |
| Thermal/battery | record | No thermal escalation beyond baseline; drain not worse > 10 % |

Hard fail: visible reprojection/judder during normal interaction, freeze > 500 ms, or functional regression.

### Scenario Matrix
| # | Scenario | Steps | Pass/Fail |
|---|---|---|---|
| 1 | Empty workspace | Launch, passthrough on, no panels, idle 120 s | Mean ≥ 71.5; p95 ≤ 13.9 ms; missed vsync ≤ 0.5 % |
| 2 | 4–6 static glass panels idle | Open 6 panels in view, hands still 120 s | Mean ≥ 71; p95 ≤ 14.2 ms; no flicker |
| 3 | WebView/PDF-like static panel | Fixed document, 120 s | Mean ≥ 71; p95 ≤ 14.2 ms; legible; no continuous redraw idle |
| 4 | Idle vs hover | Hover panels/buttons 60 s, alternate | No drop below 68 during hover; highlight within frame; no stuck highlight |
| 5 | Drag/open/close | Drag 30 s, resize if supported, open/close 20 cycles | Mean ≥ 69 during interaction; p99 ≤ 25 ms; close removes panel; no zombies |
| 6 | WebView/PDF scroll/update | Scroll, change page/content, return idle | Updates ≤ 500 ms; scrolling mean ≥ 68; idle FPS recovered ≤ 2 s |
| 7 | Hand tracking + gestures | Hands visible 5 min; pinch/grab, UI gestures, thumbs-up/neutral | Mean ≥ 70; no false gesture in 50 neutral/thumbs-up trials; recovery < 1 s |
| 8 | Controller-only | No hands; point/click/drag 120 s | Mean ≥ 71; accurate input; no hand CPU cost when inactive |
| 9 | 3D objects + panels | Place objects, orbit/view 120 s | Mean ≥ 70; p95 ≤ 15 ms; no z-fighting |
| 10 | System gesture / palm pause | Trigger 10 times, resume | Resume ≥ 70 FPS within 3 s; panels/state unchanged; input works |
| 11 | 10-min soak thermal | Mixed workload every 30 s | Final 2-min mean within 5 % of first 2-min; no thermal runaway; memory stable |
| 12 | Off-head pause/resume | Sleep 30 s, resume 5 cycles | Scene restored; ≥ 70 FPS within 5 s; no blank/stale panels |

### Functional Regression Checks
- Legibility/contrast readable over passthrough, no washed-out glass, missing borders, or contrast loss after shader simplification.
- On-demand redraw: idle panels don't animate continuously; content/state changes visibly update promptly.
- No missing/flickering/hidden/zombie panels after open/close/move/resume.
- Pointer/hover accuracy matches visible panel bounds; hover clears on exit.
- Grab attaches, drag follows without jump, release sticks, close dismisses and frees focus.
- Text/content updates appear correctly with no stale texture.
- Hand gesture reliability: pinch/grab consistent; no false thumbs-up/open-palm/system-gesture triggers; loss/reacquire works.
- Accessibility captions/labels remain present, synchronized, readable.
- Dock remains reachable/responsive; actions launch correct panels.

### Edge Cases & Pitfalls
Measurement noise (use 3 runs/medians, ignore first 60 s); thermal throttling (require 10-min soak); debug vs release builds; harness/profiler/capture overhead; off-head sleep/resume; interleaved before/after runs; passthrough scene variability; compositor masking app drops.

### Final Sign-off Checklist
- [ ] Release-like build on target PICO 4 Ultra-class at 72 Hz MR passthrough.
- [ ] Warm-up 60 s + minimum sampling 120 s / 10-min soak.
- [ ] Before/after captured with same settings and interleaved runs.
- [ ] Mean app FPS ≥ 71; no 5 s window < 68 in idle/static.
- [ ] p95 frame time ≤ 14.2 ms; missed vsync ≤ 2 %.
- [ ] No visible judder/reprojection artifacts/freezes > 500 ms.
- [ ] Motion-to-photon latency within acceptable range, not regressed.
- [ ] 10-min soak stable FPS/memory, no harmful thermal escalation.
- [ ] Glass panel legibility/contrast verified on passthrough.
- [ ] On-demand redraw works: idle quiet, changes update correctly.
- [ ] Pointer, hover, grab, drag, open/close, dock actions pass.
- [ ] Hand gestures reliable, no false positives; controller-only path passes.
- [ ] Off-head and system-gesture pause/resume restore state/input.
- [ ] Accessibility captions/labels correct and readable.

---

## 3. Savant — Hitting Stable 72 Hz in Standalone XR

> Nota: Savant no tuvo acceso a herramientas web en esta sesión (se le prohibió usar herramientas); las URLs al final son puntos de entrada oficiales conocidos, no verificados en vivo.

### Resumen y frame pacing
- 72 Hz = **13.89 ms** por frame; el presupuesto de trabajo recomendado es ~**10–11 ms** de frame time de app (75–80 %) para dejar margen al compositor (late-latching, distorsión, reproyección).
- El bucle OpenXR (`xrWaitFrame` → `xrBeginFrame` → render → `xrEndFrame`) debe seguir `predictedDisplayTime`; trabajo bloqueante tras `xrWaitFrame` retrasa la sumisión y fuerza reproyección. Pipeline somero (1–2 frames in flight), cero allocs por frame en render thread; todo frame sobre presupuesto es hitch visible.
- Distinguir **compositor FPS** de **app FPS**: la reproyección mantiene 72 en el compositor aunque la app entregue 55–60; se siente rotación suave pero manos/UI/posición ghostean. Ese gap es el defecto real.

### Reproyección
- Timewarp rotacional oculta latencia de rotación; no corrige error posicional, manos ni UI animada.
- Space warp / App SpaceWarp / motion smoothing sirve para escenas lentas/lejanas; malo para texto, geometría fina, manos y menús (warping/doble imagen). Para UI espacial es red de seguridad, no punto de operación.

### Foveación, render scale, MSAA
- FFR moderada suele reportar ahorros GPU ~10–25 % según escena; cuidar nitidez periférica de paneles grandes. Foveación dinámica eye-tracked es más indolora (no disponible en PICO 4 Ultra sin eye tracking).
- **Render scale** suele ser la palanca de mayor impacto: 10–20 % menos lineal ≈ 20–35 % menos trabajo de fragmentos; subir de nuevo solo tras estabilizar.
- MSAA en GPUs tiled móviles: 4x cuesta bandwidth en resolve y multiplica shading de transparentes; preferir 2x o ninguno con AA barato; validar bordes de texto a distancia de panel.

### Shaders de vidrio/blur/transparencia
- Evitar `exp`, hash y noise por fragmento; preferir LUT o blur separable/Kawase de pocos taps, downsample del blur una vez por panel; noise precalculado en textura; `mediump` donde aplique; sin `discard` si alcanza blending; sin branching dinámico en hot path.
- Para legibilidad, fondos opacos/casi opacos en vez de blur pesado; sin bloom/DoF/color grading en capas UI.
- Minimizar overdraw: un quad transparente fullscreen es el peor caso; usar scissoring/máscaras/quads ajustados; para UI estática preferir overlays nativos del compositor.

### Hand tracking
- Consumir joints a la frecuencia de la fuente, no poll más rápido. El costo está en procesamiento por joint, mallas y clasificadores.
- Gatear por visibilidad de manos; reutilizar buffers (sin allocs por frame); módulos opcionales de gestos a **10–15 Hz** o por cambio de estado; suavizar/predecir poses en vez de recalcular templates continuamente; mallas/esqueletos solo en debug.

### UI/WebView compositing
- Superficies nativas/capas de composición o external textures para paneles estáticos/lentos; SubViewports para contenido interactivo.
- Viewports **on-demand/dirty**: actualizar por cambio de contenido/input, no por frame; panel de texto a 15–30 Hz suele ser indistinguible de 72 Hz; listas solo al moverse.
- Throttlear uploads de textura WebView y dirty-rects (upload completo por frame es un acantilado de bandwidth). Despachar pointer events con umbral de movimiento, simplificar colliders y coalescer raycasts/hover. Viewports always-updating multiplican GPU y compositing.

### Profiling
- Medir en dispositivo, build de shipping, mismo panel count y hand tracking; separar main-thread, render-thread y GPU; capturar frame timing 30–60 s (no promedios); usar herramientas del fabricante (PICO Developer Center + Perfetto; Meta OVR Metrics/Developer Hub; AGI); bloquear clocks para perfilado y luego repetir 20–30 min de soak térmico sin lock (throttling explica "arrancó 72 y cayó a 55"). Mirar compositor FPS, app FPS, GPU utilization y reproyección juntos.

### Comparativa de plataformas (cualitativa)
| Plataforma | Runtime | Reproyección | Foveación | Hand tracking | Profiling |
|---|---|---|---|---|---|
| PICO OS 6 (clase PICO 4 Ultra) | OpenXR runtime | Timewarp del runtime; opciones app-side | FFR; eye-tracked en Pro | OpenXR hand tracking continuo | PICO Developer Center, Perfetto |
| Meta Horizon OS | OpenXR / Meta SDK | ATW + ASW / App SpaceWarp | FFR + eye-tracked en devices soportados | Hand tracking 2.x continuo | OVR Metrics Tool, Developer Hub |
| Apple visionOS | Compositor Apple | Reproyección del compositor | Foveación eye-tracked | Hand/eye input de sistema | Xcode Instruments, RealityKit tools |
| Android XR | OpenXR / Jetpack XR | Reproyección del runtime | Depende del device | OpenXR hand tracking | Android GPU Inspector, Perfetto |

Los targets de refresh difieren: 72 Hz común en PICO; Quest/visionOS suelen 90 Hz. No asumir que los ajustes son portables.

### 10 recomendaciones rankeadas (impacto vs riesgo)
1. **Baseline real de frame time** con clocks bloqueados y luego a los 20 min (alto impacto, bajo riesgo).
2. **Bajar render scale / FFR moderada** hasta 72 estable y reajustar (alto impacto, bajo riesgo).
3. **Paneles idle on-demand**; throttlear WebView a 15–30 Hz (alto impacto, bajo riesgo).
4. **Reducir MSAA** y sacar post-procesado de UI (medio-alto impacto, bajo riesgo).
5. **Reemplazar noise/exp/blur por fragmento** con LUT/Kawase y fondos opacos (medio-alto impacto, bajo riesgo).
6. **Eliminar overdraw transparente fullscreen**; usar máscaras y quads ajustados (medio impacto, bajo riesgo).
7. **Gatear hand tracking por visibilidad**, reutilizar buffers, gestos a 10–15 Hz (medio impacto, riesgo medio para calidad de interacción).
8. **Throttlear pointer/hover dispatch** y simplificar colliders UI (medio impacto, bajo riesgo).
9. **Mantener reproyección como fallback**, nunca objetivo, para texto/hands en near-field (importancia alta de confort).
10. Documentar gaps (APIs exactas por plataforma, frecuencias de hand tracking, WebView-in-XR) y verificarlos contra docs vigentes.

### Fuentes (puntos de entrada conocidos; no verificados en esta sesión)
- https://developer.picoxr.com/
- https://developers.meta.com/horizon/
- https://developer.apple.com/visionos/
- https://developer.android.com/develop/xr
- https://registry.khronos.org/OpenXR/

---

## Enlaces de las sesiones delegated

- Beam: [Meeseeks Beam: performance-safe spatial UI design](t3-thread://v2/693400de-e053-41f7-bc07-d62f58223d67/thread:delegated-task:command%3Amcp%3Ae2bd5d5d-7185-41a8-a433-06aea172fcda%3Adelegate-task%3A4b965e02-796b-41a6-9fc1-669d8fba12a9)
- Iceman: [Meeseeks Iceman: XR performance QA matrix](t3-thread://v2/693400de-e053-41f7-bc07-d62f58223d67/thread:delegated-task:command%3Amcp%3Ae2bd5d5d-7185-41a8-a433-06aea172fcda%3Adelegate-task%3A592c93f5-62eb-4db8-9230-84c5ec32af7a)
- Savant: [Meeseeks Savant: XR 72Hz platform research](t3-thread://v2/693400de-e053-41f7-bc07-d62f58223d67/thread:delegated-task:command%3Amcp%3Ae2bd5d5d-7185-41a8-a433-06aea172fcda%3Adelegate-task%3Abfb4e141-cc09-4d9f-830a-373cf6b730ae)

> Nota de privacidad: los tres mrmeseeks recibieron solo consignas públicas y genéricas; ninguno accedió a código, rutas, archivos ni datos privados del proyecto.

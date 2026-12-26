# Mr. Meeseeks — ronda 23 dic 2026 (MR Safeguard, accesibilidad, gestos de sistema y persistencia)

Tres subagentes con los modelos pedidos por el usuario (`opencode/opencode-go/beam-contributor`, `opencode/opencode-go/iceman-contributor-free`, `opencode/free/opencode-go:subq-savant-1.4-free`) trabajaron **solo con consignas públicas y genéricas**. No accedieron a archivos, rutas, código ni datos del repositorio; se les prohibió usar herramientas de workspace/shell/git.

| Mr. Meeseeks | Modelo | Rol | Entregable |
|---|---|---|---|
| **Beam** | `opencode/opencode-go/beam-contributor` | Diseño | Especificación vendor-neutral de MR Safeguard (>1 m) + captions/coach marks accesibles |
| **Iceman** | `opencode/opencode-go/iceman-contributor-free` | QA | Matriz de pruebas para gesto de sistema/palma, MR Safeguard, anclaje/undo/recarga 3D y accesibilidad |
| **Savant** | `opencode/free/opencode-go:subq-savant-1.4-free` | Investigación | Comparativa pública PICO OS 6 / Horizon OS / visionOS / Android XR + 8 recomendaciones y fuentes |

---

## 1. Beam — MR Safeguard, captions y coach marks (síntesis)

### MR Safeguard
- **Estados:** `HOME` (≤1.0 m) → `PRE_WARN` (0.85–1.0 m) → `SAFEGUARD` (>1.0 m) → `RECOVERING` (<1.0 m, vuelve a HOME a ≤0.7–0.85 m). Histéresis para evitar oscilación.
- **Tokens:** passthrough siempre 1.0; escena normal 1.0 / safeguard ~0.15; paneles ~0.35; viñeta/anillo ~0.6; fade-out 300 ms, fade-in 400 ms; háptico 2 pulsos de 60 ms, audio ~250 ms −18 dB, **una sola vez por transición**.
- **Feedback:** atenuar escena/paneles y mostrar anillo/guía hacia el origen; sonido suave al entrar/salir.
- **Qué NO hacer:** ocultar/degradar passthrough, bloquear audio de la app, alarmas repetitivas, teleport/recenter sin consentimiento, vibración continua, deshabilitar UI por completo.
- **Microcopy:** “Estás lejos del origen. Volvé para continuar.” / “Acercate para reactivar la escena.”

### Captions y coach marks
- **Captions:** ~1.0° de altura angular (mín. 0.8°), máx. 2 líneas × ~40 caracteres, fondo oscuro/blur ~0.85, fade 150/200 ms, hold mínimo 1 s + 200 ms/palabra, world-locked a ~1.5 m y ~10° bajo la línea de ojos, no bloqueante, cola de uno a la vez.
- **Coach marks:** ~2° icono / 0.9° texto, máx. 6 palabras, auto-cierre ~3 s, pointer passthrough, anclado al elemento (offset ~10 cm) o cerca de la mano dominante; se descarta al completar el gesto.
- **Microcopy:** “Pellizcá para agarrar”, “Deslizá para scroll”, “Tocá dos veces para cerrar”, “Pellizcá y rotá”.

**Vectores de prueba:** 0.9 m → HOME; 1.1 m → SAFEGUARD con passthrough 1.0, escena ≤0.2 y paneles ≤0.4; permanecer 5 s sin repetir feedback; volver a 0.9 m → RECOVERING; 0.6 m → HOME; caption de 80 caracteres en 2 líneas; coach se descarta al completar gesto sin bloquear rayos; dos captions se serializan.

**Aplicación en el repo:** `MRSafeguardController` ya cubre disparador >1 m, histéresis 0.85 m y delay 1 s (el umbral de retorno de Beam es 0.7 m, el nuestro 0.85 m para coincidir con el controller existente). El paquete WP11 agrega el applier visual de alpha a paneles/ventanas; WP14 aporta `PicoCaptionOverlay`/`PicoCaptionCard` con tokens alineados (auto-cierre ~4.5 s, tipografía ≥16–22 px, no interactivo) y `PicoCoachMark` ya existe.

---

## 2. Iceman — Matriz QA de pendientes XR (síntesis)

| Área | Caso / criterio pass-fail | Mitigación |
|---|---|---|
| **Gesto de sistema de palma** | P-01 Home se activa consistente con mano izq/der; P-02 Home no se dispara durante selección/arrastre/manipulación; P-03 al ir a Home la app pausa audio/timers/física y al volver restaura estado. | No redefinir el gesto de sistema; suspender reconocedores propios durante gesto de sistema; guardar estado mínimo. |
| **MR Safeguard** | S-01 caminar >1 m muestra aviso y atenúa contenido sin ocultar passthrough; S-02 interacción crítica limitada/guiada; S-03 volver al origen restaura opacidad y funcionamiento sin reinicio. | Disparador ~1 m; atenuar/volver translúcido; no mover cámara ni teletransportar; no perder estado. |
| **3D anclado / GLB** | O-01 anclar estable 60 s y desanclar permite reposicionar; O-02 Undo/Redo restaura acción exacta sin corromper escena; O-03 recarga conserva objeto, pose y anclaje; O-04 GLB válido renderiza completo y GLB inválido cae a placeholder sin crashear. | Persistir asset/transform/estado; pila de undo determinista; placeholder + error recuperable. |
| **Accesibilidad** | A-01 subtítulos visibles/legibles/sincronizados; A-02 flujo crítico completo con una sola mano; A-03 reduced motion elimina movimientos no esenciales; A-04 volumen inicial 50% y persiste el ajuste del usuario. | Subtítulos por defecto; ray/puntero de una mano; desactivar auto-movimiento; default 0.5 con control accesible. |

**Aplicación en el repo:** WP13 expone el gesto de sistema por test harness/MCP para poder ejecutar P-03 en headless/visor; WP12 cubre anclaje/undo/recarga; WP11 cubre atenuación visual; WP14 cubre captions, audio 50% y settings de accesibilidad.

---

## 3. Savant — Plataformas: gestos de sistema, MR safeguard, accesibilidad y anchors

| Dimensión | PICO OS 6 | Meta Horizon OS | Apple visionOS | Android XR |
|---|---|---|---|---|
| **Gesto de sistema / pausa** | Home con botón/gesto de puño; la app debe pausar y restaurar (PXRC R4001). | Universal Menu toma foco; pausar input/audio, `OnApplicationPause`; gesto reservado palma+pinza; `IsSystemGestureInProgress`. | Palma → Home/Control Center; Digital Crown Home/recenter; no bloquear gestos de sistema. | Pinza = selección; menú de navegación con palma+pinza sostenida; la app solo recibe head tracking mientras está abierto; Back con `OnBackPressedDispatcher`. |
| **MR/passthrough al moverse** | PXRC M2001–M2003: passthrough visible; >1 m → escena translúcida y restaurar; evitar VR full-screen. | Boundary/Guardian; boundaryless: bajar opacidad al moverse rápido o acercarse a objetos. | Límite ~1.5 m; se desvanece la experiencia y sube passthrough; se restaura al volver; oclusión rápida revela todo. | Boundary recomendado; `LARGE` ~2 m con passthrough desde 1.5 m; mantener FOV central despejado en passthrough. |
| **Accesibilidad / una mano / audio** | Texto estándar 20 dmm, mínimo 16 dmm, hotspot 40 dmm; sin guía pública específica de captions/uma mano en la pasada; volumen del sistema. | Captions para diálogo y SFX (~1 m, atadas a cabeza, 40° FOV, configurables); una mano con remapeo; live captions; volumen del sistema. | AVKit/AVFoundation captions; respetar `isClosedCaptioningEnabled`; Pointer/Dwell/Switch/VoiceOver; HIG recomienda fallback una mano; volumen relativo, sistema manda. | Live Caption, mono audio, TalkBack, dwell; una mano sin gestos obligatorios de dos; volumen por fuente; sistema manda. |
| **Persistencia anchors/3D** | `WorldTrackingManager` crear/cargar/eliminar anchors; `loadAnchor(uuids)` entre sesiones (local/nube PICO). | `OVRSpatialAnchor` Save/Load/Localize; guardar UUID; locales persisten, nube no indefinidamente. | `WorldTrackingProvider`/`WorldAnchor`: ARKit persiste UUID+transform; la app persiste su metadata. | `Anchor.persist()`/`load(uuid)`, `AnchorPersistenceMode.LOCAL`, permiso de scene understanding; OpenXR `XR_EXT_spatial_persistence`. |

### 8 recomendaciones accionables de Savant
1. Tratar la pérdida de foco (menú de sistema, pausa, quitarse el visor) como estado de primera clase: pausar simulación/entrada/audio y restaurar estado exacto.
2. No competir con gestos reservados: detectar gesto de sistema y suspender reconocedores propios; respetar mano dominante y no interceptar gestos de borde.
3. Implementar safeguard de desplazamiento (~1 m PICO, 1.5 m visionOS/Android XR, boundary en Quest) con atenuación y restauración.
4. Mantener contenido dentro del área segura; no spawnear fuera del boundary ni forzar movimiento rápido.
5. Diseñar “una mano primero” con alternativas a gestos bimanuales y posturas sentado/de pie/reclinado.
6. Subtítulos por defecto, compatibles con el sistema, a ~1 m, 40° FOV, configurables (tamaño/fondo/posición).
7. Respetar el volumen del sistema y ofrecer control por fuente; recordar preferencia del usuario; evitar autoplay fuerte.
8. Persistencia de anchors con UUID + metadata propia; load→localize→bind; manejar fallos y despersistir al borrar.

### Fuentes oficiales aportadas por Savant
- PICO: <https://developer.picoxr.com/document/web/interaction/>, <https://developer.picoxr.com/document/distribute/functional-requirement-checklist-for-official-apps>, <https://developer.picoxr.com/document/spatial-design/security-protection/>, <https://developer.picoxr.com/document/unreal/spatial-anchor-overview>
- Meta: <https://developers.meta.com/vr/documentation/unity/unity-focus-awareness>, <https://developers.meta.com/horizon/documentation/unity/unity-handtracking-interactions>, <https://developers.meta.com/horizon/documentation/unity/unity-lifecycle>, <https://developers.meta.com/horizon/design/boundaryless-best-practices>, <https://developers.meta.com/horizon/design/accessibility>, <https://developers.meta.com/horizon/documentation/unity/unity-spatial-anchors-persist-content>
- Apple: <https://developer.apple.com/design/human-interface-guidelines/gestures>, <https://developer.apple.com/design/human-interface-guidelines/immersive-experiences>, <https://developer.apple.com/design/human-interface-guidelines/playing-audio>, <https://developer.apple.com/documentation/visionos/improving-accessibility-support-in-your-app>, <https://developer.apple.com/documentation/arkit/worldtrackingprovider/anchorupdates>
- Android XR: <https://developer.android.com/design/ui/xr/guides/foundations>, <https://developer.android.com/design/ui/xr/guides/considerations>, <https://developer.android.com/develop/xr/jetpack-xr-sdk/build-immersive>, <https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/anchors>, <https://support.google.com/android-xr/answer/16659361>

### Vacíos declarados
- PICO OS 6 no tiene guía pública específica de captions/una mano en la documentación revisada; el volumen final lo gobierna el sistema en las cuatro plataformas (el default 50% de la app es una decisión de producto/UX, no una imposición de API).

> Nota de privacidad: estos aportes fueron insumos de diseño y QA; ninguno de los tres subagentes accedió a código, rutas ni datos privados.

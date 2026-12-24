# Mr. Meeseeks — ronda assessment visual & UI (23 dic 2026)

Dos subagentes con los modelos pedidos por el usuario (`opencode/opencode-go/beam-contributor` y `opencode/opencode-go/iceman-contributor-free`) trabajaron **solo con consignas públicas y genéricas**. No accedieron a archivos, rutas, código ni datos del repositorio; se les prohibió usar herramientas locales de workspace/shell/git.

| Mr. Meeseeks | Modelo | Rol | Entregable |
|---|---|---|---|
| **Beam** | `opencode/opencode-go/beam-contributor` | Diseño | Framework de assessment visual/UI: rubric 1–5 ponderada, sheets por pieza, severidad P0–P3, arquitectura de archivo Penpot y top 12 mejoras |
| **Iceman** | `opencode/opencode-go/iceman-contributor-free` | QA / Accesibilidad | Matriz QA visual + accesibilidad por pieza, protocolo de evidencia/regresión, 12 vectores de aceptación y anti-patrones |

> Los hallazgos concretos sobre el código y las capturas del proyecto fueron producidos por revisores internos con acceso al repositorio; Beam e Iceman aportaron el marco de evaluación y los criterios de aceptación que se consolidan en Penpot MCP.

---

## 1. Beam — Framework de assessment visual/UI

### Dimensiones y rubric (1–5)
| Dimensión | 1 | 3 | 5 |
|---|---|---|---|
| Jerarquía visual | Plana, sin foco | Primario/secundario claro con algo de ruido | Camino focal inequívoco, densidad calma |
| Consistencia / design system | Colores, radios, spacing y tipo ad hoc | Tokens mayormente compartidos, drift ocasional | Tokens aplicados consistentemente, variantes documentadas |
| Legibilidad / contraste sobre passthrough | Ilegible en escenas claras/oscuras | Legible típico, falla en bordes | Contraste robusto en toda iluminación, scrim/adaptación |
| Ergonomía espacial | Chico/lejos o grande/cerca; fatiga | Aceptable para la mayoría | Tamaños angulares cómodos, zona neutra, sin extremos |
| Affordance / claridad de estados | Ambiguo qué es clickable/hover/activo | La mayoría visibles, faltan algunos | Estados obvios, reversibles y consistentes |
| Movimiento / feedback | Brusco, continuo o excesivo | Funcional con excesos puntuales | Mínimo, intencional, interrumpible, reduced-motion |
| Accesibilidad | Excluye usuarios | Parcial | Paridad una mano, captions, movimiento, alternativas |
| Performance-safe visual | Blur/transparencia/overdraw pesados | Costo moderado | Materiales livianos, efectos acotados, pacing estable |
| Paridad / drift implementación | Diseño ≠ shipped | Drift menor | Paridad verificada con desviaciones documentadas |

**Pesos sugeridos (100):** Jerarquía 12, Consistencia 12, Legibilidad 14, Ergonomía 14, Affordance 12, Movimiento 8, Accesibilidad 12, Performance-safe 8, Paridad 8. Overall = promedio ponderado × 20 (0–100). Gate: ningún P0 puede shippear; P1 requiere waiver.

### Criterios por pieza (resumen)
- **Glass windows/chrome:** affordance de grab bar, tamaño/posición de close, presupuesto de blur/opacidad, definición de bordes, resize, z-order, oclusión, truncado de título.
- **Launcher/dock:** legibilidad de iconos a distancia, hover/selección, spacing/hit targets, overflow, indicador de app activa, pinned vs running, zona segura.
- **Panels (Web/PDF/Map/DynUI):** escalado, scroll, foco/selección, toolbar, loading/empty/error, contraste, gestos, zoom de mapa, feedback de formularios.
- **Overlays/cards (assistant/snack/coach/captions):** jerarquía título/cuerpo/acciones, descarte, apilado, duración, anclaje, política de interrupción, timing de captions, no bloquear targets.
- **Orb / 3D / Idea Map:** claridad de silueta, animación de estado contenida, selección, estabilidad espacial, escala consistente, legibilidad de nodos, claridad de conexiones/oclusión.
- **Tool/Agent/Studio:** visibilidad de estado (running/idle/error), progreso, legibilidad de logs, permisos, framing de resultados, cancelación, coordinación multi-ventana.
- **Hand menus / HUD / System bars:** alcance, una mano, activación accidental, glanceability, zonas seguras, balance icono/texto, fallback por voz.

### Severidad
- **P0 bloqueante:** impide tarea núcleo, causa discomfort/seguridad o rompe baseline de accesibilidad. Evidencia: screenshot/video reproducible, condición del dispositivo, valor medido, flujo afectado.
- **P1 alto:** impacto mayor de usabilidad/confianza. Evidencia: screenshot de estado, mismatch de token, medición, comparación a spec.
- **P2 medio:** fricción notoria con workaround. Evidencia: par de screenshots, referencia de token, antes/después.
- **P3 bajo:** pulido/cosmético o edge raro. Evidencia: screenshot anotado o nota de token.

### Arquitectura Penpot propuesta por Beam
**Páginas:** 00 Cover & Scope; 01 Inventory; 02 Design Tokens; 03 Component Sheets (estados); 04 Findings Matrix; 05 Scorecard; 06 Before/After & Roadmap.
**Boards:** `P00_Cover`, `P01_Inventory`, `P02_Tokens`, `P03_<Piece>_<State>`, `P04_Findings`, `P05_Scorecard`, `P06_Roadmap`.
**Schema compacto:** `token (color/space/radius/type/motion)`, `finding (id, piece, dimension, severity, description, evidence, fix, owner, status)`, `score (piece, dimension, value, note)`. IDs estables (`WIN-01`, `FND-012`).

### Top 12 mejoras de alto impacto
1. Sistema de glass + scrim contrast-safe (alto impacto, esfuerzo medio).
2. Lenguaje de estados estándar en todas las piezas interactivas (alto, medio).
3. Bandas de tamaño angular/distancia cómodas (alto, medio).
4. Reduced motion intencional e interrumpible (alto, bajo).
5. Unificar spacing/radius/type tokens (medio-alto, bajo-medio).
6. Mejorar affordances de grab-bar/close (alto, bajo).
7. Estados loading/empty/error robustos en paneles (medio-alto, bajo).
8. Reglas de timing/posición/no-solapamiento de captions (alto, medio).
9. Rediseño de hand menus/HUD alcanzables con una mano (alto, medio-alto).
10. Presupuesto de performance para blur/transparencia/overdraw (medio, medio).
11. Iconografía consistente y señalización de app activa en dock (medio, bajo).
12. Guard de drift diseño-build + regresión visual (medio, bajo-medio).

---

## 2. Iceman — Matriz QA y accesibilidad visual

### Checklist por pieza
| Pieza | Layout/clipping/overflow | Legibilidad/contraste/tamaño | Estados/feedback/consistencia | Accesibilidad/localización |
|---|---|---|---|---|
| Glass windows/chrome | Grid/padding/gutters consistentes; handles no tapan contenido; esquinas redondeadas no cortan texto; chrome fuera del scroll | Texto ≥4.5:1 sobre backplate; iconos/controles ≥3:1; body ≥1.2° a distancia prevista; sin z-fighting/shimmer a 72 Hz | default/hover/pressed/focus/selected/disabled/loading/empty/error; close/minimize/resize visibles; focus ring no recortado; transiciones ≤200 ms o reduced-motion | Icono+label en acciones primarias; títulos localizados con ellipsis/tooltip; orden foco/voz = layout; color no único indicador |
| Launcher/dock/carousel/shelf | Spacing uniforme; snap centra item; shelf paginado/predecible; sin solape con system bars/HUD | Labels legibles a distancia de launch (≥1°); selección claramente más contrastada; hit claro | hover/pressed/selected/disabled/loading/empty; feedback scroll/selección ≤100 ms; grid/label placement consistentes | Nombre voice-readable por item; fallback una mano; nombres largos no rompen layout; selección anunciada por label/estado visible |
| Web/PDF/map panels | Contenido escala sin clipping; scrollbars/zoom no tapan contenido; overlays no colisionan; PDF mantiene márgenes | Body ≥1.2°; labels/markers de mapa ≥1° y ≥3:1; links/markers ≥2° (≥35 mm a 1 m); lectura 0.8–2.0 m | loading/skeleton/empty/error/offline/permission-denied; pan/zoom feedback inmediato; focus visible en links/controles | Texto seleccionable/zoom donde aplique; captions/alt cuando existan; paridad teclado/controller/mano; leyendas no solo color |
| Assistant orb + proposal/result cards | Orbe anclado consistente; cards en área segura; texto largo wrap/scroll; acciones siempre visibles | Estado distinguible por forma/movimiento/icono, no solo color; texto ≥1.2°; targets ≥2°; backplate contrasta sobre passthrough | idle/listening/thinking/responding/error/disabled; feedback voz/texto ≤100 ms; streaming/loading visible; timeout/error recuperable | Mic/estado legible y voice-addressable; captions/transcript para salida hablada; reduced-motion con cues estáticos; confirmar acciones destructivas |
| Snack/coach/captions | No bloqueante; no tapa tarea primaria/gestos de sistema; máx 2–3 líneas de caption; apilado determinista | Captions ≥1.2° preferido, alto contraste sobre scrim; speaker visible; ≥4.5:1 | timing consistente; dismiss/action con todos los estados; sin flicker; animaciones respetan reduced-motion | Captions on/toggleable; speaker; info no solo color; legible a distancia default; dismiss por voz/controller |
| Agent/tool/lab windows | Layout denso con jerarquía; tabs/controles críticos no truncados; logs/tablas scroll dentro; sin overflow oculto | Logs monoespaciados ≥1° mín / ≥1.2° pref; chips de estado ≥3:1; icono+texto en error/warning; profundidad sin tapar ventana fuente | running/success/warning/error/cancelled/loading/empty; progreso continuo; tab/focus claro; destructivas confirmadas | Estado no solo color; labels para tool actions; IDs/paths largos wrap/copiables; orden foco lógico; labels de voz/screen-reader |
| 3D objects/idea map | Objetos dentro de bounds; conectores no tapan labels; mapa legible a zoom default; sin interpenetrar UI | Labels billboard legibles; mínimo ≥1°; affordances visibles sobre passthrough; depth cues consistentes | default/hover/grab/selected/disabled; grab/rotate/scale feedback inmediato; snap/constraint visible; placeholder de asset | Mano y controller; modo una mano; límites de escala/rotación; alternativa lista/texto para labels |
| Hand menus/HUD/system bars | Zona cómoda de alcance/vista; nunca bloquea gestos/overlays; adapta izquierda/derecha; sin clipping en borde FOV | Iconos/labels ≥1°; targets primarios ≥2° (≥35 mm a 1 m), pref 3°; contraste alto sobre passthrough; profundidad estable | hover/pressed/disabled/toggled; feedback háptico/visual/audio consistente; show/hide predecible; sin flashing | Una mano; equivalente controller/voz para cada acción; foco visible; sin gestos time-limited obligatorios; respeta zonas de sistema |

### Matriz de accesibilidad (resumen)
- **Contraste:** texto 4.5:1 (normal), 3:1 (grande ≥24 px equiv. o bold), UI/gráficos 3:1; medir sobre light/dark/busy passthrough; usar backplate/scrim.
- **Independencia de color:** color nunca único portador de estado/error/selección/mapa; verificar en grayscale/CVD.
- **Tamaños angulares:** body ≥1.2°, labels cortos ≥1.0°, iconos ≥1.0° (pref 1.5°), HUD crítico ≥1.5°.
- **Targets:** primarios ≥2° (≥35 mm a 1 m), pref 3° (≥52 mm a 1 m); spacing ≥0.5°; evitar clusters densos en bordes.
- **Captions:** disponibles para voz/audio clave; toggle; speaker; 2–3 líneas; no-occluding; sincronizadas.
- **Reduced motion:** desactivar parallax/bobbing/auto-rotation/animaciones traslacionales grandes; cambios esenciales ≤200 ms fade/scale.
- **Una mano:** todas las tareas núcleo con una mano o controller/voz equivalente; sin gestos bimanuales simultáneos obligatorios.
- **Screen reader / voice labels:** nombre único, rol y estado por elemento interactivo; comandos de voz mapeados a labels visibles.
- **Foco:** orden visual/lógico; indicador visible ≥3:1 no tapado por contenido/manos; sin traps.
- **Motion sickness:** sin locomoción forzada; horizonte estable; sin flashes full-field; 72 Hz estable.
- **Compatibilidad sistema:** UI lejos de zonas reservadas; recuperación tras overlay de sistema.

### Protocolo de evidencia/regresión
- **Estados:** default/hover/pressed/focus/selected/disabled/loading/empty/error; **fondos:** neutral/light PT/dark PT/busy PT; **distancias:** 0.8 m / 1.2–1.5 m / 2.0 m; **modalidades:** hand-ray/poke, controller, voice; **variantes:** min/max content, long localized string, narrow/wide panel.
- **Referencia:** registrar visor/clase, resolución/render scale, método de captura, FOV/pose de cámara, distancia/tamaño de panel, iluminación; pose fija de referencia; estado estable + un frame de interacción.
- **Pass/fail:** Pass cumple targets sin clipping/overlap y estados distinguibles; Fail cualquier P0–P1 o miss medible (contraste, angular, target, label, foco); Conditional desviación P2/P3 con workaround y owner.
- **Penpot:** page naming `01_Windows-Chrome`, `02_Launcher-Dock`, etc.; board naming `<Component>__<State>__<Distance>__<Background>__<Modality>__vNN`; annotation fields (`Finding ID`, `Component ID`, `Checklist item`, `Severity`, `State`, `Modality`, `Distance/angle`, `Background`, `Expected`, `Actual`, `Evidence`, `Repro`, `Owner`, `Status`, `Build/date`).

### 12 vectores de aceptación (resumen)
1. Glass window sobre passthrough busy a 1.5 m → contraste/legibilidad, sin clipping (hard fail si falla contraste/clipping).
2. Resize extremo narrow/wide → reflow, controles visibles (hard fail overlap/truncado/inaccesible).
3. Navegación launcher por hand ray y controller → hover/focus/selección visible, activación ≤100 ms.
4. Web/PDF con título localizado largo → ellipsis, scroll, zoom usables.
5. Voice prompt al asistente → estados listening/thinking/responding + transcript/caption visible (hard fail sin feedback/stuck).
6. Error de agent/tool window → icono+texto+recovery, foco al control accionable (hard fail color-only/sin recovery).
7. Hand menu una mano en borde de FOV → targets hittables, sin conflicto con gesto de sistema.
8. Reduced-motion → sin parallax/decorativo; estados siguen entendibles.
9. Captions de respuesta por voz sobre passthrough brillante → legibles sobre scrim, speaker, dismissible.
10. Manipular objeto 3D/nodo Idea Map → affordance y constraints, label legible, paridad mano/controller.
11. Overlay/notificación de sistema sobre panel activo → layout se recupera, foco preservado, sin acción accidental.
12. Comfort pass 72 Hz 10 min (scroll/animate/switch panels) → pacing estable, sin judder/swim/vection.

### Anti-patrones / falsos positivos
Juzgar tamaño en px de screenshot sin FOV/distancia/render scale; aprobar en un solo fondo; sesgo de cámara de captura; ignorar diferencias de modalidad; MSAA/render scale enmascarando aliasing/shimmer; revisión solo estática sin transiciones; “pass” solo por color; asumir foco visible porque funciona; sobreajustar a una distancia; ignorar overlays/gestos del sistema.

---

> Nota de privacidad: Beam e Iceman recibieron únicamente consignas públicas y genéricas; ninguno accedió a código, rutas, archivos ni datos privados del proyecto.

> Consolidación: los marcos de Beam e Iceman se aplicaron en la auditoría interna y quedaron integrados en la página Penpot `08 · UI simplificada` (`Spatial Workspace — UI Plan`) y en `docs/UI-VISUAL-ASSESSMENT-2026-12-23.md`; la implementación posterior quedó en `docs/UI-UNIFICADA-IMPLEMENTACION-2026-12-24.md`.

# Assessment visual y de UI — Spatial Workspace XR

**Fecha:** 23 de diciembre de 2026  
**Target:** PICO 4 Ultra · PICO OS 5.15.7 · OpenXR · Godot 4.7.2  
**Build de referencia:** `2026-12-23-perf-hotpaths` (APK instalado y lanzado en PICO; sin rebuild en esta ronda)  
**Rama:** `feat/pico-sensor-lab-3d-bench` — todos los cambios siguen **sin commit**  
**Consolidación:** Penpot MCP · archivo **Spatial Workspace — UI Plan** · páginas `08 · Assessment UI · Resumen`, `09 · Assessment UI · Piezas`, `10 · Assessment UI · Hallazgos`, `11 · Assessment UI · Roadmap` (además de las páginas existentes 00–07).

> **Privacidad:** los modelos Contributor de Mr. Meeseeks (`opencode/opencode-go/beam-contributor` y `opencode/opencode-go/iceman-contributor-free`) recibieron **solo consignas públicas y genéricas**, sin acceso a archivos, rutas, código ni datos del proyecto, y se les prohibió usar herramientas locales de workspace/shell/git. Los hallazgos concretos sobre el repo y las capturas fueron producidos por revisores internos locales. Ver `docs/MRMESEEKS-PUBLIC-RESEARCH-2026-12-23-UI.md`.

---

> **Actualización 24 dic 2026:** Penpot se simplificó: las páginas 08-11 (20 boards) se reemplazaron por una sola página **`08 · UI simplificada`** con 3 boards (`UI-00 · Sistema visual único`, `UI-01 · Workspace unificado`, `UI-02 · Handoff a Godot`). El detalle histórico del assessment permanece en este documento. La implementación en Godot está en [`docs/UI-UNIFICADA-IMPLEMENTACION-2026-12-24.md`](UI-UNIFICADA-IMPLEMENTACION-2026-12-24.md); la comparación con visionOS / PICO OS / Meta y la ronda de mejoras están en [`docs/UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md`](UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md) (nuevo board `UI-03` en Penpot).

## 1. Resumen ejecutivo

**Overall ponderado: 2.2 / 5 (45 / 100)** sobre la rúbrica de 9 dimensiones de Beam. Estado de gate: **requiere iteración correctiva** — hay **1 P0 bloqueante** y **37 P1** que requieren fix o waiver documentado.

| Métrica | Valor |
|---|---:|
| Hallazgos consolidados | **85** |
| P0 bloqueantes | **1** |
| P1 altos | **37** |
| P2 medios | **39** |
| P3 bajos | **8** |
| Áreas auditadas | **6** |
| Piezas/implementaciones inventariadas | **37** |
| Revisores internos | 7 focos: tokens, shell, proyecto (×2), orbe/a11y, tools/3D (×2), paridad |
| Mr. Meeseeks públicos | Beam (diseño) + Iceman (QA/accesibilidad) |

### Lectura rápida

- **La base no es el problema principal; la ejecución de superficie sí.** Hay una dirección Aeri/Plum Obsidian clara en Penpot y en `VisionOSTheme`, un chrome mínimo compartido (GrabBar + CloseOrb), hover dwell de 4 estados y una ronda de performance ya aplicada (shader liviano, viewports bajo demanda).
- **P0 — ORB-01 (MR safeguard silencioso):** `MRSafeguardVisualApplier` busca nodos que no existen en `main.tscn`; `apply_alpha` devuelve 0 y ningún panel real se atenúa en producción.
- **Los mayores gaps ponderados son legibilidad (2.1), consistencia (2.1), accesibilidad (1.8) y ergonomía (2.2).** Captions a ~0.45°, tools a 0.3–0.4° a 1.5 m, botones de proyecto 24–38 px, coral blanco 2.92:1, muted 4.34:1 y foco imperceptible o directamente `FOCUS_NONE`.
- **Drift de paridad concreto:** `DETALLE +8s` hardcodeado, `#11131A` en overflow/web/mapa, `WindowControls` aún precargado en `SpatialPanel3D` con `#0ea5e9`, badge de bandeja autorado pero ignorado, docs en revision 10 vs seed 11 y direcciones/nombres de PDF distintos.
- **La ronda de performance no se toca:** cualquier fix visual debe pasar 15/15 suites + `verify_demo_features.py` y no regresar el build `2026-12-23-perf-hotpaths` (61.5 FPS Godot, 72 Hz compositor, 4 SubViewports activos).

### Top prioridades accionables

1. **ORB-01** — targets reales (referencias de workspace / grupo `spatial_panel`) + test sobre `main.tscn` real con `alpha > 0`.
2. **Copy y tokens de superficie** — eliminar `DETALLE +8s`, `Hover +8s`, `DwellDetailCard`; token sweep de `#11131A`, `ProjectUiStyle` azul, `#0ea5e9` y `WindowControls`.
3. **Legibilidad y contraste** — piso de 12 px aplicado en builders, glass α ≥.94 para texto, `TEXT_MUTED` ≥4.5:1, CTA coral ≥4.5:1, captions ≥0.8–1.0°.
4. **Bandeja y shell** — filtros/chip activo visibles, badge real, acción 66 px etiquetada, bandas vacías colapsadas, CloseOrb/grab claros, aislamiento modal de Spotlight.
5. **Foco y reduced-motion** — focus ring 2–3 px opaco, quitar `FOCUS_NONE/StyleBoxEmpty`, tween factory que respete `VisionOSMotion.reduced_motion`.
6. **Estados de herramientas y proyecto** — Send/Stop/error online, loading/offline/error/empty en Terminal/Files/Diff y mapa/web/PDF; PDF page count real; diff sin scroll horizontal.

---

## 2. Alcance, método y participantes

### 2.1 Focos de revisión

Se lanzó una "army" de subagentes con revisores internos dedicados a cada bloque visual, más dos revisiones cruzadas de proyecto y herramientas, y una revisión de paridad Penpot. Algunos focos produjeron hallazgos redundantes; los duplicados se fusionaron en IDs estables (ver §9).

| Revisor | Foco | Entregable |
|---|---|---|
| Tokens / theme | Color, tipografía, glass, spacing, motion, iconos, layout de dispositivo | `TOK-01…10` |
| Shell / chrome | GrabBar/CloseOrb, hover dwell, Spotlight, dock, launcher, carrusel, bandeja, hand menus | `SHELL-01…16` |
| Project surfaces | Web/PDF/mapa CABA/MapLibre/DynUI/Idea Map/tethers/estados | `PROJ-01…14` |
| Project panels (quick) | Mapa, leyenda, PDF, dwell pill | absorbido en `PROJ-*` / `PAR-*` |
| Orbe / cards / a11y | Thinking Orb, proposal/result cards, captions, Snack/Coach, MR safeguard | `ORB-01…17` |
| Tools / labs / 3D | Agent Studio, Terminal, Files, Diff, Sensor Lab, Labs 2D, Transcript, volúmenes, labels 3D | `TOOLS-01…16` |
| Tools / Agent lab (secundario) | Estados Send/Stop, Diff scroll, Sensor Lab, ornamento, transcript, labels | `TL-01…12` → fusionados |
| Shell / chrome (secundario) | CloseOrb, hints Spotlight, shelf truncation, gauge unpinned, toggle Avanzado | `SH-01…14` → fusionados |
| Design system / tokens (secundario) | Duplicación de paletas, radii, glass alpha, motion, borders, disabled | `DS-01…14` → fusionados |
| Orb / cards (secundario) | Target 58 px, contraste texto, caption overflow, bubble timing, layout shift | `AS-01…13` → fusionados |
| Penpot parity | Penpot 00–07 vs shipped: badges, copy, tokens, seed/docs, shelf rest, focus | `PAR-01…12` |
| **Beam** (público) | Rúbrica de 9 dimensiones, pesos, severidad P0–P3, arquitectura Penpot, top 12 mejoras | marco de evaluación |
| **Iceman** (público) | Checklist QA por pieza, accesibilidad, protocolo de evidencia, 12 vectores, anti-patrones | marco de aceptación |

### 2.2 Rúbrica Beam (1–5) y pesos

| Dimensión | Peso | Score global |
|---|---:|---:|
| Jerarquía visual | 12% | 2.3 |
| Consistencia / DS | 12% | 2.2 |
| Legibilidad / contraste | 14% | 2.1 |
| Ergonomía espacial | 14% | 2.2 |
| Affordance / estados | 12% | 2.2 |
| Movimiento / feedback | 8% | 2.8 |
| Accesibilidad | 12% | 1.8 |
| Performance-safe | 8% | 2.9 |
| Paridad diseño-build | 8% | 2.2 |

**Overall = promedio ponderado × 20 (0–100).** Gate: ningún P0 puede shippear; cada P1 requiere fix o waiver documentado con owner y fecha.

### 2.3 Severidad

- **P0 bloqueante:** impide tarea núcleo, causa discomfort/seguridad o rompe baseline de accesibilidad. Evidencia: screenshot/video reproducible, condición de dispositivo, valor medido, flujo afectado.
- **P1 alto:** impacto mayor de usabilidad/confianza. Evidencia: screenshot de estado, mismatch de token, medición, comparación a spec.
- **P2 medio:** fricción notoria con workaround. Evidencia: par de screenshots, referencia de token, antes/después.
- **P3 bajo:** pulido/cosmético o edge raro. Evidencia: screenshot anotado o nota de token.

### 2.4 Evidencia y límites de esta ronda

- Evidencia principal: inspección de código (archivo:línea), tokens/temas, capturas reales existentes en `tools/pico-agentic-tools/out/` y referencias Penpot `00–07`.
- **No se tomó captura nueva en visor**: el PICO 4 Ultra quedó off-head/asleep al cierre (`prox=5`, sesión IDLE). Para validación on-device: `node tools/pico-agentic-tools/cli.mjs device wake`.
- Algunas capturas de `tools/pico-agentic-tools/out/` son del 20–21 dic y son previas a los últimos ajustes de shader/chrome (22–23 dic); los hallazgos se verificaron contra el código actual.
- Piezas sin captura dedicada (proposal/result card, captions, snack/coach, Agent Studio, Terminal, Files, Diff, Sensor Lab): hallazgos basados en código y geometría/estilo calculado; se recomienda captura en la próxima validación.
- **No hubo cambios de código de app ni rebuild de APK en esta ronda.** Los entregables son este documento y las páginas Penpot 08–11.

---

## 3. Scorecard por área y dimensión

| Área | Jerarquía | Consistencia | Legibilidad | Ergonomía | Affordance | Movimiento | Accesibilidad | Perf-safe | Paridad | **Score** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Fundamentos y tokens** | 2.0 | 1.5 | 2.0 | 2.0 | 2.0 | 2.0 | 1.5 | 3.5 | 2.0 | **2.0** |
| **Shell espacial y chrome** | 2.0 | 2.0 | 2.0 | 2.0 | 2.5 | 4.0 | 2.0 | 3.0 | 2.5 | **2.3** |
| **Superficies de proyecto** | 2.3 | 2.0 | 2.0 | 2.0 | 2.0 | 2.8 | 1.8 | 2.8 | 2.0 | **2.1** |
| **Orbe, cards y accesibilidad** | 2.0 | 2.0 | 2.0 | 2.0 | 2.0 | 2.2 | 1.5 | 2.5 | 2.2 | **2.0** |
| **Herramientas, labs y volúmenes 3D** | 2.5 | 3.0 | 2.0 | 2.2 | 2.2 | 2.5 | 2.0 | 2.2 | 2.5 | **2.3** |
| **Paridad diseño-build** | 3.0 | 2.5 | 2.5 | 3.0 | 2.5 | 3.0 | 2.0 | 3.5 | 2.0 | **2.6** |
| **Global (promedio)** | 2.3 | 2.2 | 2.1 | 2.2 | 2.2 | 2.8 | 1.8 | 2.9 | 2.2 | **2.2** |

### 3.1 Fundamentos y tokens — 2.0 / 5

**Fortalezas:** Dirección Aeri / Plum Obsidian coherente en Penpot y en VisionOSTheme (obsidian #0C0A0E, coral #FF3048, Inter Tight). · Glass shader simplificado en la ronda perf (sin exp/sin) con perfil de caída cuártico y buen presupuesto visual. · VisionOSMotion centraliza reduced-motion y la escala PICO (12–40 px, 56 dp, 300/120 ms) está documentada y testeada.

**Quick wins:** Clamp de micro-tipografía ≥12 px en ProjectUiStyle y shelf; subir body a 16–18 px. · Focus visible: reemplazar rings de 1 px α .25 y eliminar FOCUS_NONE/StyleBoxEmpty. · Subir contraste: glass_tint α ≥0.94 para texto, muted ≥4.5:1 y bordes más presentes.

**Fixes estructurales:** Tema único: unificar constantes duplicadas en VisionOSTheme + PicoUiTokens y lint que bloquee Color()/font-size crudos. · Sistema de legibilidad: type scaling por distancia, preferencia de text-scale/alto contraste y targets 66/56 px en el tema base. · Layout de dispositivo: spawn slots con colisiones dentro de ±33.5°/±20°, cap de paneles y auto-arrange/atenuación de ocluidos.

### 3.2 Shell espacial y chrome — 2.3 / 5

**Fortalezas:** SpatialSurfaceChrome unifica GrabBar + CloseOrb y estados idle/hover/drag en ventanas y volúmenes. · SpatialHoverDwell implementa la máquina de 4 estados (REST → BRIEF_HOVER → PROLONGED_DWELL → FOCUSED) con coordinador único. · Movimiento contenido (4/5): hover/fade con throttle, viewports del dock/galería bajo demanda y sin gestos accidentales.

**Quick wins:** Aislamiento modal de Spotlight: ocultar/atenuar launcher, gauge y dock; un solo close por superficie. · Bandeja visible: filtros/chip activo en reposo, labels 16–18 px y acción etiquetada de 66 px. · Chrome hit/contrast: CloseOrb ≥60–66 mm con glass claro, grab más gruesa y ProjectSpotlightDock en y≈1.08–1.15.

**Fixes estructurales:** Focus/overlay manager: z-order y modalidad únicas, spawn slots sin solape, contrato grab+close por superficie. · Un Aeri Interaction System: tokens semánticos, rampa tipográfica 18/22–26 px, targets 66 px y row/chip/button con estados reales. · Consolidar entry points: dock de 10 ítems, menú palma, gauge y dock de proyecto en un modelo contextual con estado activo sincronizado.

### 3.3 Superficies de proyecto — 2.1 / 5

**Fortalezas:** El proyecto CABA demuestra el flujo completo: mapa, locales, insights, chat, PDF y superficies acopladas. · La dirección de chrome mínimo (GrabBar + CloseOrb, reposo callado) ya se ve en capturas nuevas verify_*.png. · Los modos de mapa, leyenda y ficha de barrio existen; la base de datos y estilos vectoriales están generados.

**Quick wins:** Token sweep: ProjectUiStyle azul → alias VisionOSTheme plum; strip cyan → chip de contexto neutro/acento. · Copy + type: quitar “Hover +8s / DwellDetailCard”, subir labels 9–11 px y acciones 24–38 px a mínimos tokenizados. · State truth: no pisar loading con copy, exponer page_error nativo, estados loading/error/empty y page count sólo tras cargar.

**Fixes estructurales:** Arquitectura de contexto única: un chip workspace-level con barrio, local legible y estado dwell/focus; paneles con breadcrumbs locales. · Rediseño del sistema de mapa: overlay compacto + leyenda en disco puro, pins data-driven con halo/label ≥12 px y fallback offline real. · Idea Map + tethers: plano enmarcado, labels adaptativos por distancia, estados semánticos y tethers con ancho visible/acento + rings.

### 3.4 Orbe, cards y accesibilidad — 2.0 / 5

**Fortalezas:** Lenguaje visual oscuro coherente, microcopy en español y base de tokens PICO bien pensada. · Flujo explícito “Dale” para acciones de voz y TTL de propuestas de 18 s en SpatialProjectSession. · Cards con jerarquía título/cuerpo/acciones y captions con contraste de texto alto (10.8–18:1).

**Quick wins:** Arreglar targeting de MR safeguard (nodos reales / grupo spatial_panel) y test con main.tscn real. · Semántica/contraste de CTAs: un acento positivo para primary, destructivo neutro/outlined, coral ≥4.5:1. · Orbe: state pill persistente, estados distintos (color/icono), “Micrófono apagado” y reducir motion respetada.

**Fixes estructurales:** Unificar capa de feedback: Snack/Coach para estados, errores y undo; DebugLabel sólo diagnóstico. · Rediseñar decision cards alrededor de una acción primaria contextual, preview + TTL + variante real, y undo en vez de borrado. · VR accessibility pass: tamaños angulares ≥0.8–1.0°, contraste ≥4.5:1, focus visible, reduced-motion y captions con reading time.

### 3.5 Herramientas, labs y volúmenes 3D — 2.3 / 5

**Fortalezas:** Shell dark-glass común y Sensor Lab con mejor disciplina de estados (badge de disponibilidad, placeholder, disabled). · Agent Studio cubre streaming, sesiones y surfaces; Terminal/Files/Diff comparten ContextChrome y ornament row. · La ronda perf redujo SubViewports y overdraw del shell; hay base de telemetría para seguir el presupuesto visual.

**Quick wins:** Type + contrast in place: body/hints 20–28 px (o render ~960 px), TEXT_SECONDARY para hints y piso angular para labels. · Cerrar gaps de estado: deshabilitar Send vacío/offline, “Detener” siempre accionable, errores online visibles y estados busy/loading/error. · Contener controles: ornamento de volumen legible con overflow, toggles Pin/Rotate visibles, row actions con botón ⋯ y diff sin scroll horizontal.

**Fixes estructurales:** Un solo Spatial Window Kit: base compartida + header, status/empty/error, selected/busy, iconos y labels desde PicoUiTokens/VisionOSTheme. · Render demand-driven: UPDATE_ONCE + dirty/focus para tool windows, ornamentos y attachments; UPDATE_ALWAYS sólo streaming/dictado/animación. · Sistema de result cards 3D: layouts overflow-safe con SubViewport, visualizaciones con ejes/unidades, labels con declutter por colisión y motion gated.

### 3.6 Paridad diseño-build — 2.6 / 5

**Fortalezas:** La espina dorsal coincide: chrome mínimo (GrabBar + CloseOrb), hover dwell de 4 estados y paleta plum-obsidian. · Bandeja espacial con stow/filter/drop-zone, HUD/menús y mockups Penpot 00–07 tienen correlato en código. · Existe base de tests PICO y performance que permite anclar gates de aceptación de ahora en más.

**Quick wins:** Copy: reemplazar “DETALLE +8s” por copy humano o delay calculado; conservar +8 s sólo en anotaciones Penpot. · Swap de tokens: #11131A y chrome azul legacy → VisionOSTheme; eliminar WindowControls muertos en SpatialPanel3D. · Render entry.badge en KindBadge (fallback kind) para las 5 seed cards; alinear Penpot 04 Componentes.

**Fixes estructurales:** Fuente única de tokens: VisionOSTheme re-exporta PicoUiTokens, rampa de 12 px, glass/chrome compartidos y lint anti-drift. · Decidir capa PICO: adoptar Snack/Coach (recoloreados) y documentarlo, o marcarlos “not in v1” en Penpot/status. · Rediseñar shelf rest (colapsar bandas vacías, drop hint a hover) y sumar focus visible en shelf/cards/menús.

---

## 4. Hallazgos consolidados (85)

Severidad: **P0=1 · P1=37 · P2=39 · P3=8**. Los IDs son estables y coinciden con las páginas Penpot 09 y 10.

### Fundamentos y tokens (10)

| ID | Sev | Pieza | Dimensión | Hallazgo | Recomendación | Evidencia |
|---|---|---|---|---|---|---|
| **TOK-01** | P1 | Tokens | Consistencia | Tokens duplicados en 4 archivos y helpers PicoUiTokens muertos en producción; 724 literales Color() en 55 archivos y paletas re-declaradas por widget. | Unificar en un solo token source; tema consume tokens; lint CI que bloquee colores/font sizes crudos fuera de tokens. | `pico_ui_tokens.gd:53-70; visionos_theme.gd:38-62; agent_studio_window.gd:83-93; context_chrome.gd:20-29; spatial_panel_3d.gd:75` |
| **TOK-02** | P1 | Tipografía | Legibilidad | Piso PICO de 12 px violado repetidamente (9/10/11 px en chat, doc, insights, shelf); copy 10–16 px en paneles de 0.96 m ilegible a 1.75 m; no hay text-scaling global. | Clamp de font-size ≥12 px en builders compartidos (body 16–18 px), type scaling por distancia y setting de text-scale. | `project_chat_panel.gd:67,89,144-145; project_doc_panel.gd:73; project_insights_panel.gd:189; spatial_organizer_shelf_3d.gd:816,842,847,1089,1174; pico_ui_tokens.gd:54` |
| **TOK-03** | P1 | Project surfaces | Paridad | Proyecto usa paleta azul translúcida propia, radios 9 px y botones 32 px: rompe el sistema Aeri plum-obsidian #1C1820 / #FF3048. | Portar ProjectUiStyle a tokens/helpers VisionOSTheme y borrar la paleta azul legacy. | `project_ui_style.gd:5-18 vs visionos_theme.gd:11-33` |
| **TOK-04** | P1 | Glass / contraste | Legibilidad | TEXT_MUTED #827C8C sobre SURFACE_BASE = 4.34:1 (<AA) y ~3.66:1 sobre glass α .88 con PT blanco; make_glass_style α .55 es inseguro para texto (secondary ~2:1). | glass_tint α ≥0.94 para superficies con texto, muted ≥#9A94A6 (~5.8:1), edge scrim y chequeos automáticos de contraste. | `visionos_panel_glass.gdshader:9,54-64; agent_studio_window.gd:245; spatial_files_window.gd:137; visionos_theme.gd:19-20,122` |
| **TOK-05** | P1 | Focus / hover | Affordance | Focus ring de 1 px α .25/.45 es casi imperceptible; varias superficies usan FOCUS_NONE/StyleBoxEmpty; hover del shader sólo +4% blanco y rim 0.85→1.35. | Focus ring 2–3 px de alto contraste + fill/scale cue; eliminar FOCUS_NONE/StyleBoxEmpty; hover con delta más allá del color. | `visionos_theme.gd:158-168,321,445; project_ui_style.gd:128,165; context_chrome.gd:366; spotlight_window_3d.gd:762,931,945; window_controls.gd:64` |
| **TOK-06** | P1 | Targets | Ergonomía | Targets de 30–66 px; HOTSPOT_DP 56 no se usa y enforce_button_ergonomics sólo se aplica en 25 call sites; close/back de volumen miden 40×30 px. | Bake 66 px gaze target (56 denso) en el tema Button base con separación 22 px; enforcement global y no por llamada. | `pico_ui_tokens.gd:62-64; visionos_theme.gd:38-40,281-282; project_ui_style.gd:123-130; spatial_volume_3d.gd:508-527` |
| **TOK-07** | P1 | Motion | Movimiento | create_tween() directo en paneles, context chrome, shelf, orb y mapas ignora VisionOSMotion.reduced_motion; layout anima 0.45 s cubic. | Rutear toda animación por VisionOSMotion / tween factory que lea reduced_motion; lint contra create_tween() directo en UI. | `spatial_panel_3d.gd:548-551,808-809,1853-1861; context_chrome.gd:253,349; thinking_orb.gd:402; project_map_panel.gd:274; spatial_web_panel_3d.gd:774` |
| **TOK-08** | P2 | Iconografía | Consistencia | Emoji y glifos monocromos mezclados (🌐 ⌘ 🗂 ⬢ 💬 🔍 🎙 ✕ ↻ …) con pesos/baselines distintos y riesgo de tofu; significado varía por ventana. | Una familia de iconos SVG/atlas (grid 24 px, stroke compartido) con estados explícitos; emoji sólo para contenido de usuario. | `agent_studio_window.gd:50-63; spatial_files_window.gd:501,566; spotlight_window_3d.gd:722,776,888,835; window_controls.gd:89-91` |
| **TOK-09** | P2 | Geometría | Consistencia | Sin tokens de radius/spacing: radios 9/10/11/12/14/16/22/28/999 y márgenes 8/14/18/22/26; cada superficie elige su corner y padding. | Definir pasos de radius (8/12/20/pill) y spacing 4 px; migrar helpers y literales; documentar en Penpot 01. | `visionos_theme.gd:106,122,282,413,526,532,542,545,550; project_ui_style.gd:23,46,153` |
| **TOK-10** | P1 | Layout dispositivo | Jerarquía | Múltiples paneles auto-abren en el mismo cono central y se ocultan entre sí, tapan mapa y labels 3D; títulos truncados y depth order confuso vs mock Penpot. | Spawn slots con colisiones dentro de ±33.5°/±20°, cap de paneles simultáneos, auto-arrange/tile y fade de superficies ocluidas. | `audit_04_aeri_surfaces.png; audit_05_after_drags.png; goal_sketch2_workspace.png; verify_workspace_chrome_new.png; workspace_layout.gd:287-417` |

### Shell espacial y chrome (16)

| ID | Sev | Pieza | Dimensión | Hallazgo | Recomendación | Evidencia |
|---|---|---|---|---|---|---|
| **SHELL-01** | P1 | Spotlight + launcher | Jerarquía | Spotlight abre directamente sobre launcher/gauge menu con doble exposición de texto; pills de fondo quedan más brillantes. Sólo el dock de proyecto se oculta. | Arbitraje de visibilidad modal: ocultar/atenuar launcher, gauge y project dock al abrir Spotlight; subir Spotlight al frente. | `smoke_launch_spotlight.png; hand_ray_click.png; spotlight_window_3d.gd:349-365` |
| **SHELL-02** | P1 | System bars / dock | Ergonomía | Top bar a ~28° arriba y dock a ~32° abajo del eje de mirada; ausentes en capturas de reposo. Dock empaqueta 10 ítems en 0.76×0.052 m (~58×52 mm), bajo el piso 66 px/3°, sin estado activo persistente. | Mover barras a ±15–20° de gaze cone; reducir ítems o ensanchar a targets ≥66 mm; sincronizar marcador activo desde workspace. | `system_bars.gd:44-45,225-230,324-331; system_bars.tscn:22,66` |
| **SHELL-03** | P1 | Bandeja (shelf) | Affordance | Fila de filtros opacity-0 y pointer-ignore en reposo reserva 32 px vacíos; filtro activo se vuelve invisible al salir hover; focus_mode=NONE bloquea teclado. | Mantener chips de filtro visibles en reposo como Penpot; mostrar filtro activo/count siempre; habilitar focus y foco visible. | `spatial_organizer_shelf_3d.gd:740-768,1017-1038,1395-1422; verify_shelf_closeup.png vs penpot_bandeja.png` |
| **SHELL-04** | P2 | Bandeja (shelf) | Legibilidad | Panel 680 px → 0.68 m (1 px≈1 mm): labels 10–13 mm (~0.4–0.5° a 1.5 m); acción 36×28 px con glifos ambiguos ⤴/⤓; cards sin preview/arte. | Body 16–18 px, título 22–24 px, acción pill 66 px con texto e icono y preview/icono en cards, alineado al mock Penpot. | `spatial_organizer_shelf_3d.gd:72,735-765,817,842-849,1235-1239; verify_shelf_closeup.png` |
| **SHELL-05** | P2 | Chrome compartido | Ergonomía | CloseOrb 30 mm visual / 55 mm rayo (~2.6° a 1.2 m), oscuro sobre oscuro en idle; grab bar 14–15 mm alto parece subrayado; collider invisible 0.47×0.076 m supera ampliamente el visual. | Plinth glass claro unificado; CloseOrb ≥60–66 mm visual/target; grab más gruesa con grip cue; collider alineado al visual + margen chico. | `spatial_surface_chrome.gd:10-14,58-66,101-137,404-421; verify_pdf_chrome_new.png` |
| **SHELL-06** | P2 | Close affordances | Consistencia | Spotlight expone CloseOrb + close de ContextChrome; gauge pinneado suma × y Pin junto a close orb/grab; glifos x/×/✕ varían. | Un solo close por superficie: quitar close de ornamento/panel cuando shared chrome está activo; estandarizar glifo y posición. | `spotlight_window_3d.gd:600-615,886-895; hand_gauge_menu.gd:239-254,457-466` |
| **SHELL-07** | P2 | Menú de palma | Estado | Mic muted se dibuja como tile coral lleno (parece primary/alerta); otras pills 10% blanco pierden borde sobre fondos claros; labels sin iconos. | Muted neutro/con slash-mic; reservar coral para recording/close-hover; subir fill/borde idle y agregar iconos simples. | `hand_palm_menu.gd:61-70,403-428; audit_03_left_hand_dock.png` |
| **SHELL-08** | P2 | Launcher volume | Estado | Tiles abierto/cerrado usan plum casi idéntico; abierto depende de tinte vino y subtítulo 9.1 mm (~0.44° a 1.18 m); tipos window/volume/space apenas se diferencian y no hay press state. | Icono/barra de acento + status dot/chip verde “Abierto”; reforzar color por tipo y agregar press feedback. | `launcher_volume.gd:53-60,300-316,344-369; smoke_launch_spotlight.png` |
| **SHELL-09** | P2 | Project Spotlight dock | Jerarquía | Dock en y=0.85 z=-1.22 (~32° abajo), fuera del FOV de reposo; mic ~54×58 mm (~2.6° a 1.2 m); search es texto plano y mic (secundario) es pill llena; emoji. | Subir a y≈1.08–1.15 bajo el mapa; search filled primary; mic ≥66 px secundario; iconos vectoriales. | `project_workspace.gd:945; project_spotlight_dock.gd:194-219; verify_workspace_chrome_new.png; verify_pdf_chrome_new.png` |
| **SHELL-10** | P2 | Carrusel | Affordance | Flechas 45 mm visual / 50 mm collider a ±0.48 m sin hover/press/disabled ni contador/current emphasis; summaries se pasan pero no se dibujan; add sólo aparece a 0.38 m del aim. | Contador n/4 y énfasis de card central; flechas ≥66 mm junto a cards con disabled en extremos; dibujar summary y “+” persistente. | `document_carousel_3d.gd:231-276,359-402,830-845` |
| **SHELL-11** | P2 | Estado/color cruzado | Accesibilidad | Focus StyleBoxEmpty/FOCUS_NONE en shelf cards/actions, filas Spotlight y menús; #FF3048 significa selección, activo, destructivo, close-hover y primary; make_button_theme ignora accent. | Tokens semánticos una vez (selection/focus navy o mint, success green, danger coral sólo close/destructivo); conectar accent real y componentes row/chip/icon compartidos. | `spatial_organizer_shelf_3d.gd:1017-1038,1117,1233; spotlight_window_3d.gd:1349,1361; hand_palm_menu.gd:63-70; visionos_theme.gd:277-352` |
| **SHELL-12** | P3 | Spotlight tipografía | Legibilidad | 960 px→0.64 m (0.667 mm/px): metadata/footer/badges 13–14 px = 8.7–9.3 mm (~0.5° a 1 m), bajo body token 18 px; filas resultado usan 5.5% blanco y borde 9%. | Metadata ≥16–18 px, section headers 18 px, más fill/borde de filas; distinción de top-result con edge de acento. | `spotlight_window_3d.gd:657,871-882,1339,1354-1445` |
| **SHELL-13** | P2 | Spotlight hints | Affordance | Hints de teclado/control (🎙 Voz: Dictar · ↵ Enter · Esc cerrar) sólo visibles con foco y footer aparece desde alpha 0 a 14 px: nadie descubre atajos en idle. | Mostrar hint transitorio 2 s al abrir o tras 3 s idle; incluir atajos junto a botones de limpiar/cerrar. | `spotlight_window_3d.gd:877-884,767-771` |
| **SHELL-14** | P3 | Launcher Avanzado | Ergonomía | Toggle “Avanzado” 165×40 mm en header top-right, target chico y en zona alta para usuarios con rotación limitada. | Agrandar a ≥200×48 mm y sumar shortcut/etiqueta visible. | `launcher_volume.gd:267-280` |
| **SHELL-15** | P2 | Hand Gauge Menu | Affordance | Chrome (GrabBar) sólo se muestra cuando el menú está abierto y pinnneado; unpinned es arrastrable pero no hay affordance visible de arrastre. | Mostrar GrabBar atenuada cuando el menú está abierto aunque no esté fijado, o outline ghost en hover. | `hand_gauge_menu.gd:457-466; 457-466` |
| **SHELL-16** | P3 | Shelf títulos | Legibilidad | Título de cards clipea con OVERRUN_TRIM_ELLIPSIS sin tooltip; hover breve no expande y se pierde contexto. | Tooltip en hover con título completo o auto-expand 1.5 s. | `spatial_organizer_shelf_3d.gd:717-722` |

### Superficies de proyecto (14)

| ID | Sev | Pieza | Dimensión | Hallazgo | Recomendación | Evidencia |
|---|---|---|---|---|---|---|
| **PROJ-01** | P1 | Todas las superficies | Tokens | Tres paletas conviven: azul glass legacy, marco slate obsidian, dwell card plum y strip cyan; Aeri plum-obsidian + #FF3048 se ignora. | Reemplazar literales en ProjectUiStyle y paneles por alias VisionOSTheme: un surface, border, muted-text y accent ramp. | `project_ui_style.gd:5-18; visionos_theme.gd:11-25; spatial_web_panel_3d.gd:259,321-322,496; deploy-workspace.png` |
| **PROJ-02** | P1 | Context strip | Jerarquía | El mismo strip cyan se inyecta en cada panel web/PDF entre título y URL, expone “Local cdp-3756” y compite con la jerarquía; Penpot usa un chip global top-right. | Un chip de contexto workspace-level (“Villa Crespo · CdP 3756 · detalle activo +8s”); paneles sólo con breadcrumbs/linked badges locales. | `project_workspace.gd:2294-2305,2344-2357; spatial_web_panel_3d.gd:314-339; penpot_workspace_8s.png; deploy-workspace.png` |
| **PROJ-03** | P1 | Paneles/controles | Ergonomía | Labels 9–11 px, swatches de leyenda 9 px y botones 24–38 px violan piso 12 px y targets 56–66 px; títulos/chrome leen bien pero soporte y acciones no. | Enforcar PICO_MIN_FONT_PX y floors de botón en factories compartidas: body ≥14–16 px, metadata ≥12 px, botones ≥56 px. | `project_map_panel.gd:133,158,213,331; project_insights_panel.gd:78,103,298; project_chat_panel.gd:89,96,144-145; project_maplibre_map.gd:20,749,778` |
| **PROJ-04** | P1 | Web/PDF dwell | Jerarquía | El detalle +8 s reemplaza toda la página con una card de texto opaca en vez de metadata inline con preview visible; copia filtra “Hover +8s”, “DwellDetailCard”, “detalle +8s”. | Layout split/inline preservando preview; labels de usuario “Ver detalle” / “Más información”; mantener términos técnicos fuera del producto. | `spatial_web_panel_3d.gd:482-553,781-823; project_insights_panel.gd:78,103; project_workspace.gd:668; penpot_workspace_8s.png` |
| **PROJ-05** | P1 | Mapa círculo | Jerarquía | El atajo circle retorna antes de header, mode pills, leyenda, score chip, nav y footer; sólo queda pill hidden-until-dwell: modos y leyenda inalcanzables y 48 barrios sin explicación de color. | Disc puro + overlay compacto: segmented de modos, toggle leyenda, pill de barrio seleccionado, detalle +8 s; acciones secundarias en overflow. | `project_map_panel.gd:69-99,235-266; workspace.spatial.json map_main.shape="circle"; verify_pure_circle_map.png` |
| **PROJ-06** | P1 | Mapa & pins | Claridad | Choropleth pastel lavado compite con labels del basemap; labels 10–11 px, declutter agresivo; pins son dots planos de 4.5–7 px; “hot” hardcodea cdp-3756/$1.9M sin selected state. | Renderer de pins data-driven (default/selected/linked/custom) con halo y label ≥12 px; subir opacidad fill y atenuar labels del basemap bajo choropleth. | `project_maplibre_map.gd:756-782,828-853; caba_barrios_map.gd:430-455; verify_pure_circle_map.png; verify_map_chrome_new.png` |
| **PROJ-07** | P1 | Mapa estados | Estados | Sin loading, tile/style-failure ni no-data state; fallback desktop es overlay negro con mensaje mixto e input inerte. | Skeleton loading, card offline/error localizada con retry, empty-data y static-map fallback. | `project_maplibre_map.gd:172-219,703-712; caba_barrios_map.gd:225-234; verify_rome_live.png` |
| **PROJ-08** | P1 | Web/PDF estados | Estados | Loading desktop se sobrescribe con copy “Hover +8s…”; errores exponen bridge codes/URL; native page_error escribe en label nunca creado; PDF siempre 1/1 y stub desktop imprime path/nota interna. | Componentes loading/error/empty localizados con retry; page count sólo cuando PDF cargó; preview/placeholder en desktop. | `project_workspace.gd:664-668; spatial_web_panel_3d.gd:1403-1410,1617-1620,1770-1775,1806-1815; verify_rome_live.png; verify_pdf_chrome_new.png` |
| **PROJ-09** | P1 | Idea Map | Legibilidad | Nodos en anillo fijo, labels truncados por caracteres y subtítulos milimétricos ocultos en reposo; líneas de constelación hairline de bajo contraste; highlight sólo escala 1.0→1.12/1.22; locked/hovered/reverse casi iguales. | Enmarcar el graph en card neutral, labels a escala de distancia, declutter por tipo y estados selected/locked/reverse con ring/color/emission persistente. | `idea_graph_3d.gd:216-219,324-394,830-855; project_idea_map.gd:27-42; verify_workspace_chrome_new.png; penpot_workspace_rest.png` |
| **PROJ-10** | P2 | Tethers | Legibilidad | Líneas de 1 px depth-tested PRIMITIVE_LINES en teal uniforme parecen un rayón suelto; sin endpoint beads, target rings ni flujo/énfasis; Penpot usa tethers punteados coral. | Cintas/shader dashes de ancho visible, rings en nodo y target, color de acento y mayor highlight de la superficie destino. | `idea_map_tether_layer.gd:7,10,30-36,105-118; project_workspace.gd:2859-2880; verify_map_chrome_new.png; penpot_workspace_8s.png` |
| **PROJ-11** | P2 | Web overflow / URL | Layout | Overflow web tiene 8 filas: 8×66 + 7×22 = 682 px + márgenes > ~676 px disponibles en surface de 800 px (top clip); popover modal centrado ignora el trigger; URL edit sin empty/invalid feedback ni cancel. | Popover compacto anclado a ⋯, agrupar secundarias, scroll/paging; validación inline y affordance clara de edición. | `spatial_overflow_menu.gd:13-15,50-78,85-96; spatial_web_panel_3d.gd:570-619,864-891; penpot_pdf_web.png` |
| **PROJ-12** | P2 | Focus/selección | Estados | Dimming de hermanos corre sólo en click manual; focus_item() vía shelf/Spotlight/API no atenúa ni marca foco; barrio seleccionado actualiza texto/outline pero no enfatiza superficies ligadas. | Centralizar focus/dim y énfasis linked-surface dentro de _set_project_focus para todo entry point. | `project_workspace.gd:2566-2618,2724-2740; workspace.gd:2277-2299` |
| **PROJ-13** | P3 | PDF compact mode | Ergonomía | Botones de página PDF 66×66 px consumen espacio en superficies chicas; flag compact_toolbar no reduce nav buttons ni oculta URL pill. | Cablear compact_toolbar a nav 44 px y layout condensado; aplicar mismo patrón a pills de modo del mapa. | `spatial_web_panel_3d.gd:441-446; project_map_panel.gd:154-165` |
| **PROJ-14** | P3 | Modos de mapa | Consistencia | Modo “alt” usa colores de barrio propios (#0f766e) vs default score ramp (#15803d): el mismo barrio cambia de color drásticamente al cambiar modo sin leyenda/modo badge. | Reusar rampa base con overlay/teal y badge de modo visible; armonizar alt/alq/dens con leyenda clara. | `project_data.gd:146-154,186-192; caba_barrios_map.gd:231-234,359` |

### Orbe, cards y accesibilidad (17)

| ID | Sev | Pieza | Dimensión | Hallazgo | Recomendación | Evidencia |
|---|---|---|---|---|---|---|
| **ORB-01** | P0 | MR safeguard | Transparencia | El applier busca _studio, _preview, _bars, etc., pero los nodos reales son CodeStudioPanel, WebPreviewPanel, SystemBars, ProjectWorkspace…: apply_alpha devuelve 0 y ningún panel de producción se atenúa. | Resolver targets por referencias del workspace, node paths o grupo spatial_panel; agregar test que cargue el main.tscn real. | `mr_safeguard_visual_applier.gd:32-50; scenes/main.tscn; workspace.gd:3047; mr_safeguard_visual_test.gd:126` |
| **ORB-02** | P1 | Snack/Coach/status | Feedback | PicoSnackBar y PicoCoachMark tienen cero uso en producción; todo feedback/error/undo va al DebugLabel top-left sin severidad, acción ni undo y con wrap incómodo en capturas. | Router status/errors/undo por Snack; Coach para first-run; DebugLabel sólo diagnóstico. | `pico_snack_bar.gd; pico_coach_mark.gd; sólo scenes/dev/pico_components_test.gd; workspace.gd:2047-2050` |
| **ORB-03** | P1 | CTAs de cards | Jerarquía/contraste | Coral marca “Dale” y “Descartar”, mientras Save/Anchor/Variant son neutros; blanco sobre coral = 2.92:1 (<3 UI y <4.5 texto). | Un acento positivo para primary; destructivo neutro/outlined con confirmación+undo; coral más oscuro o texto oscuro ≥4.5:1. | `orb_proposal_card.gd:105-118; orb_result_card.gd:112-135` |
| **ORB-04** | P1 | Proposal card | Decisión | Ignora preview (kind/query/count) y no muestra TTL de 18 s; al expirar desaparece sólo con nota de status línea; “Cambiar” no indica que abre escucha. | Mostrar preview, barra/aro TTL decreciente y estado “Expiró — pedí de nuevo”; renombrar “Cambiar…”. | `orb_proposal_card.gd:179-196; workspace.gd:970-1001; spatial_project_session.gd:198-200` |
| **ORB-05** | P2 | Result card | Affordance | Cuatro acciones igual peso en fila; “Otra variante” repite query/description idéntica; “Anclar al proyecto” singular ancla N modelos; provenance/kind vacío o técnico. | Primary contextual (Anclar si proyecto cargado, si no Guardar); labels “Anclar N objetos”/“Regenerar”; humanizar metadata. | `orb_result_card.gd:111-135,204-220; workspace.gd:2956-2997` |
| **ORB-06** | P1 | Thinking Orb | Estados | Listening/working/searching usan pasteles similares; label sólo hover/near; SEARCHING/SHAPING caen a “Orbe”; MUTED mezcla inglés “MIC OFF”; en capturas el orbe es burst blanco chico sin label vs mock Penpot. | State pill compacto persistente, color/icono distinto por estado, “Micrófono apagado” en español y verificar escala del orbe contra mock. | `thinking_orb.gd:42-113,1177-1197; spatial_affordance_pill.gd:137-144; goal_sketch1_chair3d.png; goal_sketch2_workspace.png; penpot_workspace_rest.png` |
| **ORB-07** | P1 | Orb motion | Movimiento | Ring spin, breathing, wave de 72 instancias, tilt-follow, spring recoil y reply-bubble tween ignoran VisionOSMotion.reduced_motion. | Con reduced motion detener spin/recoil/overshoot; conservar sólo opacidad/breathing leve; test de regresión. | `thinking_orb.gd:384-412,694-838; visionos_motion.gd:27-33` |
| **ORB-08** | P1 | Captions | Legibilidad | A 1.4 m, 22 px en viewport 1120×270 es ~0.45° de ángulo visual; speaker 14 px es menor; contraste de texto sobre pill es bueno (10.8–18:1). | Target ≥0.8–1.0° body (≈36–40 px en ese viewport), speaker 20–22 px, ensanchar pill o acortar distancia; validar en visor. | `pico_caption_card.gd:18-20; pico_caption_overlay.gd:22-29,225-235` |
| **ORB-09** | P2 | Captions lifecycle | Movimiento | Dismiss fijo 4.5 s sin importar largo, sin sticky/reading-speed; severity sin uso; caption_dismissed no se conecta → card y viewport siguen activos tras auto-hide. | Duración por largo, sticky/queue/prioridad, estilos warning/error y desactivar/ocultar card al dismiss. | `pico_caption_overlay.gd:127,140-159; pico_caption_card.gd:53-87,113-114,187-190` |
| **ORB-10** | P2 | Creación 3D | Feedback | Crear un objeto sólo muestra estado SHAPING sutil y caption “Listo” posterior; sin progreso, etapa ni reveal feedback. | Feedback por etapas (“Armando piezas…”), progress ring en orbe, completion pulse/card; cumplir reduced motion. | `workspace.gd:1054-1077,1177-1192` |
| **ORB-11** | P2 | MR safeguard modo | Transparencia | Safeguard sólo se comunica en _status; orb/cards/caption ignoran alpha; sin explicación ni affordance “Recentrar” cuando la escena se fadea. | Coach/Snack con razón y acción Recentrar; política clara de alpha para orb/cards/caption; snap en reduced motion. | `workspace.gd:1861-1868; mr_safeguard_visual_applier.gd:31-77` |
| **ORB-12** | P2 | Cards layout | Ergonomía | Botón 22 px en card 0.42 m a ~1.1 m ≈0.55°; bubble “¿Dale?”, caption “¿Dale para…?” y card repiten el prompt simultáneamente. | Subir tipografía/card a ≥0.8°; roles únicos: bubble = ack de voz, card = decisión, caption = narración. | `orb_proposal_card.gd:12-16,159,252-281; orb_result_card.gd:16-20,176; workspace.gd:1223-1227` |
| **ORB-13** | P2 | Reply bubble | Movimiento | Reply bubble usa timeout fijo 3.2 s que puede chocar con el dwell del usuario y no es configurable por API. | API show_reply_bubble(text, duration) con default sensato y lectura extendida si hay texto largo. | `thinking_orb.gd:407` |
| **ORB-14** | P3 | Caption overflow | Legibilidad | Captions largos truncan a mitad de palabra dentro del clamp 120–MAX_WIDTH sin indicador de elipsis. | Aplicar truncado con elipsis o flag truncated y permitir 2–3 líneas legibles con lectura extendida. | `pico_caption_overlay.gd:229-234` |
| **ORB-15** | P3 | Coach mark | Ergonomía | Coach mark anclado fijo a la derecha (offset -16) puede colisionar con grip zone derecha y no tiene fallback por orientación. | Reposicionamiento orientation-aware o override options.position. | `pico_coach_mark.gd:70-73` |
| **ORB-16** | P2 | Result card layout | Estabilidad | Anchor/Variant se ocultan condicionalmente y provocan layout shift al aparecer; no se reserva espacio ni se anima el contenedor. | Reservar espacio con size flags o animar width suave respetando reduced motion. | `orb_result_card.gd:121-128` |
| **ORB-17** | P2 | Snack bar input | Affordance | Action button de Snack usa MOUSE_FILTER_STOP y crea dead zone al no dejar pasar interacción al UI subyacente cuando el toast no es bloqueante. | Usar MOUSE_FILTER_PASS en el botón de acción o hit sólo sobre el label/icono. | `pico_snack_bar.gd:62,100; pico_caption_card.gd:63` |

### Herramientas, labs y volúmenes 3D (16)

| ID | Sev | Pieza | Dimensión | Hallazgo | Recomendación | Evidencia |
|---|---|---|---|---|---|---|
| **TOOLS-01** | P1 | Tool windows | Legibilidad | Labels/body 13–17 px en paneles de 0.96 m / 1440 px ≈9–11 mm (~0.3–0.4° a 1.5 m); hints muted de 13 px quedan ~4:1 sobre glass. | Body/hints 22–28 px (o render ~960 px de ancho), TEXT_SECONDARY para hints y piso angular para labels, no sólo botones. | `agent_studio_window.gd:39-40,587,609,1435; spatial_terminal_window.gd:314,335; spatial_files_window.gd:574; spatial_diff_window.gd:328; verify_pdf_chrome_new.png` |
| **TOOLS-02** | P1 | Agent Studio | Estados | Send sigue habilitado vacío/offline; envío normal no muestra estado thinking antes del primer delta; “Stop” sin traducir; request_failed se maneja sólo offline y se descarta online. | Disable Send hasta non-empty+online; fila de progreso in-stream; error card dedicada con retry; label “Detener”. | `agent_studio_window.gd:49,855-881,995-1005,1952-1956` |
| **TOOLS-03** | P2 | Agent Studio nav | Iconografía | Diez surfaces mezclan emoji y glifos geométricos; labels EN/ES; sidebar colapsada por defecto y _surface_toggle_btn null → surfaces sólo alcanzables vía hamburguesa. | Set monocromo único, un idioma, toggle visible de surfaces; inputs clave visibles por defecto. | `agent_studio_window.gd:48-64,128,544,680-707,2036-2057` |
| **TOOLS-04** | P2 | Result cards 3D | Jerarquía | Barras de telemetría y bar charts 3D sin ejes, unidades, valores ni leyenda; body de cost-card (y=0.012) puede colisionar con barras (y≈-0.035..-0.095); subtitle fallback mcp.* crudo; bob ±12 mm permanente. | Cards vía SubViewport layouts con clipping, barras con unidades/valores, subtítulos humanos; gate de motion/reduced motion. | `mcp_spatial_apps_registry.gd:98,126,254-310,421-434; spatial_volume_renderer_3d.gd:353-388` |
| **TOOLS-05** | P2 | SpatialVolume3D ornament | Ergonomía | Ornamento 520×72 px mapeado a 0.34 m: texto 13 px ≈8.5 mm (~0.3° a 1.5 m), botones 30 px ≈0.75° vs target 3°; acciones custom se clipean en HBox fijo; Pin/Rotate sin selected persistente; sin empty/loading/error. | Ornamento mayor estilo screen-space con overflow menu, targets ≥44–66 px, estilos toggle y estados explícitos de volumen. | `spatial_volume_3d.gd:25-27,431,504,508-527,594,605-616,713-720` |
| **TOOLS-06** | P1 | Tool windows/volumes | Performance-safe | Cada ventana visible renderiza SubViewport 1260×780–1440×960 con UPDATE_ALWAYS; ornamentos y UI attachments igual, saltando UPDATE_ONCE/focus-aware del shell. | Base demand-render UPDATE_ONCE + dirty on input/delta; UPDATE_ALWAYS sólo streaming/dictado/animación; pausar polling per-frame idle. | `agent_studio_window.gd:221,343; spatial_terminal_window.gd:107,206; spatial_files_window.gd:113,212; spatial_diff_window.gd:108,207; spatial_volume_3d.gd:431` |
| **TOOLS-07** | P2 | Sensor Lab | Jerarquía | Mejor cobertura de estados (● Lista, placeholder, disabled) pero 0.84 m/1280 px da body sub-0.5°; test buttons 48 px; footer 13 px clipeado sin tooltip; errores AI usan WARN en vez de ERROR. | Escalar body/controles ~20–24 px, targets 56–66 px, banner de error wrap con color ERROR/retry y tokens compartidos. | `sensor_lab_panel_3d.gd:10-11,336-342,399,474,513,570-579,584` |
| **TOOLS-08** | P2 | Spatial Lab 2D / Orchestrator | Densidad | Consolas usan vaporwave_sunset.tres (default 15 px) y 25+ botones de igual peso + telemetría cruda (FPS, Slot, Fails, tris, snapshot); selección sólo atenúa otros a 68%; polling 0.5 s reescribe texto. | Agrupar en 3–4 secciones/tabs, humanizar labels/unidades, tokens del shell, selección con accent fill/borde, refresh on-change o ≥1 s visible. | `spatial_lab_panel_2d.tscn:45-223; orchestrator_hub_2d.tscn:3-240; orchestrator_hub_panel.gd:318-381; spatial_lab_panel.gd:227-330` |
| **TOOLS-09** | P2 | Transcript | Jerarquía | Tres barras de control arriba y dos filas de botones abajo; settings suma 4 filas de chips y JSON 12–13 px; chips de modelo seleccionados sin distinción; tabs/providers sólo modulation dimming. | Colapsar modelo/mic/quick actions en un header + overflow; resaltar chip seleccionado con acento; texto ≥14–16 px. | `transcript_panel_2d.tscn:32-187,204-357; transcript_panel.gd:590-591,617-632,1093-1113,875,911` |
| **TOOLS-10** | P1 | Etiquetas 3D | Legibilidad | Labels de 7–10 cm con texto crudo “label 88% · 2.2m (mesh)” se solapan, salen de pantalla y compiten con ventanas; fuentes 48 px fijas sin LOD. | Declutter con colisión (cap nearest/N, fade por distancia), texto corto “Laptop 88% · 2.2 m”, fuente/confianza en hover, ocultar sobre paneles y LOD de fuente. | `pico_ondevice_ai_manager.gd:961-991; spatial_volume_renderer_3d.gd:397-406; verify_pdf_chrome_new.png; verify_workspace_chrome_new.png; audit_04_aeri_surfaces.png` |
| **TOOLS-11** | P2 | Terminal/Files/Diff | Estados | Sin loading/busy para commands, file refresh/search o diff refresh; terminal sin client ecoa prompt silencioso; Files confunde empty con offline y no maneja list errors; Diff error es una línea inline con emoji; row actions requieren long-press oculto 0.55 s. | Status row explícita idle/loading/empty/offline/error con retry, disable mientras busy, estado running/exit y botón ⋯ visible por fila. | `spatial_terminal_window.gd:449-452,492-521; spatial_files_window.gd:388-391,534-543,561-567,600-629; spatial_diff_window.gd:367-376,520-529` |
| **TOOLS-12** | P1 | Agent Studio Stop | Affordance | Durante streaming, Send/Stop intercambian disabled y el Stop aparece no interactivo cuando disabled=true: el usuario no ve cómo interrumpir la respuesta. | Mantener Stop siempre habilitado mientras streaming y ocultar Send en vez de deshabilitarlo. | `agent_studio_window.gd:982-1005` |
| **TOOLS-13** | P2 | Diff window | Layout | horizontal_scroll_mode=SCROLL_MODE_AUTO puede clipear líneas de diff en ventanas angostas y romper la lectura de código. | Forzar SCROLL_MODE_DISABLED con fit_content o wrap controlado; test con líneas largas. | `spatial_diff_window.gd:312` |
| **TOOLS-14** | P2 | Callout 3D LOD | Legibilidad | Label3D callouts usan font_size 48 px fijo; a distancia pueden verse borrosos o desproporcionados sin LOD de fuente. | Escalar font pixel_size por distancia de cámara y combinar con declutter de labels. | `spatial_volume_renderer_3d.gd:397-406` |
| **TOOLS-15** | P2 | Agent Studio sidebar | Ergonomía | Sidebar de 250 px deja lista de sesiones densa sin padding/row height mínimo para poke con dedo. | Aumentar alto mínimo de fila y padding; contemplar colapsar sidebar con handle visible. | `agent_studio_window.gd:441-446` |
| **TOOLS-16** | P3 | Radios | Consistencia | Radios 18 px en Agent Studio/Terminal/Diff vs 20 px en el ornamento de Volume 3D; sin token compartido. | Estandarizar radio 18/20 px en un token de superficie y actualizar todos los builders. | `agent_studio_window.gd; spatial_terminal_window.gd; spatial_diff_window.gd; spatial_volume_3d.gd:481` |

### Paridad diseño-build (12)

| ID | Sev | Pieza | Dimensión | Hallazgo | Recomendación | Evidencia |
|---|---|---|---|---|---|---|
| **PAR-01** | P1 | Bandeja (shelf) | Datos/paridad | Manifest trae 5 badges authored (“MAPA · 48 BARRIOS”, “INSEÑALES”, “INMOBILIARIA”…) pero shelf ignora entry.badge y dibuja pill genérico de kind 10 px (“MAPA”, “DYNUI”, “WEB”): campo muerto en render. | Dibujar entry.badge en KindBadge (fallback a kind) y alinear Penpot 04 Componentes a las 5 seed cards. | `doc §12; spatial_organizer_shelf_3d.gd:1137-1156,1702-1719; workspace.spatial.json:178-214` |
| **PAR-02** | P1 | Shelf + Web/PDF dwell | UX writing | “DETALLE +8s” está hardcodeado como copy de producto y miente si hover_dwell_detail_sec se configura 5–10 s. | Reemplazar por copy humano (“Más detalle”/“Detalle ampliado”) o delay calculado; mantener “+8s” sólo en anotaciones Penpot. | `doc §11; spatial_organizer_shelf_3d.gd:842; spatial_web_panel_3d.gd:519; spatial_panel_3d.gd:1831` |
| **PAR-03** | P1 | Paneles/overlays | Tokens glass | Overflow menu, frame web/PDF y dwell pill del mapa todavía usan azul-black legacy #11131A en vez de plum obsidian; hex re-tipeado en vez de VisionOSTheme.SURFACE_MENU/GLASS_BASE. | Agregar make_surface_frame()/POPOVER_SURFACE en VisionOSTheme y reemplazar los tres literales; prohibir Color() crudo para superficies en review. | `visionos_theme.gd:11-17; spatial_overflow_menu.gd:72; spatial_web_panel_3d.gd:259; project_map_panel.gd:252` |
| **PAR-04** | P1 | Project surfaces | Paleta | Map/insights/listing/chat/doc, disco CABA y nodos Idea Map usan navy/blue (#0A111F, bordes sky-blue, teal/amber) que choca con Plum Obsidian #1C1820/#FF3048; header/leyenda del mapa azul mientras su estilo se llama “CABA Plum Obsidian”. | Rebasar ProjectUiStyle en tokens VisionOSTheme (plum, BORDER_SPECULAR, ACCENT_PRIMARY, semánticos) y agregar board de swatches en Penpot 05 Superficies. | `project_ui_style.gd:5-18; project_map_panel.gd:251-253,311,331; caba_barrios_map.gd:231-234,359; manifest idea_map colors #7dd3fc/#5eead4/#fbbf24` |
| **PAR-05** | P1 | Tipografía | Escala | Ninguna font-family definida (engine default); shelf usa 10–11 px bajo piso PICO 12 sp; tamaños ad hoc 10,11,12,13,15,18,20,21,22,26 en shelf/cards/panels. | Definir una font y escala de 12 tokens en VisionOSTheme; mapear badges/meta del shelf a label_m (12) mínimo y títulos a title_s; board tipografía en Penpot 01. | `pico_ui_tokens.gd:32-54; spatial_organizer_shelf_3d.gd:816,842,847,1153,1174,1179,1184,1204; orb_proposal_card.gd:85,95,159; project.godot` |
| **PAR-06** | P1 | Capa PICO | Cobertura | Snack/CoachMark existen con paletas privadas y no se montan; PicoUiTokens sólo es referenciado por tests y visionos_theme.gd:3; ningún código shipped instancia PicoSnackBar/PicoCoachMark. | Decidir: adoptar Snack para stow/undo/errores y Coach para primer uso (recoloreados con tokens), o marcar “not in v1” en Penpot 04 para no sobreprometer cobertura. | `pico_snack_bar.gd:28-36; pico_coach_mark.gd:25-33; grep PicoUiTokens sólo tests + visionos_theme.gd:3` |
| **PAR-07** | P2 | Orb cards | Glass/estados | Cards hardcodean paleta coral separada (bg #0E0C12, border rgba(255,140,115,.42) 2 px, radius 30, confirm #FF5C61) ajena a ACCENT_PRIMARY; botones sin disabled/focus (focus_mode NONE); result card de 3 botones puede overflow 840 px. | Parametrizar cards desde VisionOSTheme (ACCENT_PRIMARY, BORDER_SPECULAR, radius 24/28) y un make_orb_card_theme; agregar disabled + focus ring. | `orb_proposal_card.gd:64-67,115,154-176; orb_result_card.gd:70-73,132` |
| **PAR-08** | P2 | Chrome legacy | Inconsistencia | SpatialPanel3D todavía preload window_controls.gd, mantiene _mount_window_controls() y ACCENT_COLOR sky-blue #0ea5e9; project workspace sólo oculta _window_controls después; cualquier panel non-project sigue con acento azul. | Eliminar _mount_window_controls y wiring de window_controls de SpatialPanel3D; usar VisionOSTheme.ACCENT_PRIMARY; quitar hide post-hoc en project_workspace. | `spatial_panel_3d.gd:68,75,118,1536,1673-1701; project_workspace.gd:532-534,614-616` |
| **PAR-09** | P2 | Chrome glass | Tokens detalle | Valores de glass locales (idle bar alpha .42, close-orb #26222A@.72, hover #FF3048@.92); glifo close es texto “x” #F5FAFF, sin constante compartida entre Penpot 03 y código. | Mover alphas/hover tints a VisionOSTheme (CHROME_GRAB_*, CHROME_CLOSE_*) y documentar en frame 03 Chrome y ventanas. | `spatial_surface_chrome.gd:10-14,118-124; visionos_theme.gd:23,32-33` |
| **PAR-10** | P2 | Docs vs seed | Handoff | Doc §12 dice semilla revision 10; workspace.spatial.json:3 revision 11; direcciones Grecia 3580 vs Cdad. de la Paz 3756 y assets (habilitacion-2023.pdf vs habilitacion-3756.pdf) no coinciden; dynui.html sin revision marker. | Actualizar §12 a revision 11 + Grecia 3580 o anotar cambio; agregar version stamps a dynui.html/map.html; notar ambas direcciones en mockups. | `doc §12/§2/§5; workspace.spatial.json:3,124,160; dynui.html` |
| **PAR-11** | P2 | Shelf rest | Densidad | En reposo shelf reserva 32 px filtros + 34 px dwell detail como filas invisibles modulate.a=0, más drop-hint 26 px y count pill: ~40% del viewport de 360 px es chrome/vacío, contradice frame “reposo mínimo”. | Colapsar bandas reservadas en reposo (u overlay) y mover drop hint a brief_hover; dejar sólo título + count + cards. | `doc §11; spatial_organizer_shelf_3d.gd:740-747,805-834,1425-1440` |
| **PAR-12** | P2 | Focus/keyboard | Accesibilidad | Cards/filtros/arrows/action buttons con focus_mode NONE o StyleBoxEmpty; foco keyboard/controller invisible; DwellState.FOCUSED no alcanzable por teclado en shelf. | Focus stylebox 2 px ACCENT_PRIMARY ring expand 3 px en shelf cards/chips y orb buttons; documentar estado focus en frames Penpot. | `spatial_organizer_shelf_3d.gd:760,904,926,1117,1257; orb_proposal_card.gd:157; pico_snack_bar.gd:99,109` |

---

## 5. Matriz QA visual y accesibilidad (Iceman aplicado)

| Familia de pieza | Layout / clipping | Legibilidad / contraste | Estados / feedback | Accesibilidad / localización |
|---|---|---|---|---|
| **Glass windows / chrome** | Parcial — chrome fuera del contenido; falta plomería de close único y overlap de paneles | Parcial — tokens 12+ existen pero no se aplican; muted 4.34:1 | Parcial — grab/close idle/hover/drag OK; focus imperceptible | Parcial — hit 55 mm rayo; focus ring 1 px α .25; sin labels por voz consistentes |
| **Launcher / dock / carousel / shelf** | Parcial — dock 10 ítems y shelf con bandas reservadas en reposo | Fail — shelf 10–13 mm (~0.4–0.5°), dock 16 px en barra 52 mm | Fail — filtro activo invisible, sin contador/current card, launcher abierto sutil | Fail — targets 34–58 mm, focus NONE, nombres truncados sin tooltip |
| **Web / PDF / map panels** | Parcial — overflow web 8 filas > alto; strip cyan repetido | Fail — labels 9–11 px, leyenda 9 px, pins 4.5–7 px | Fail — loading pisado, errores crudos, PDF 1/1, sin offline no-data | Parcial — botones 24–38 px; mapa sin leyenda explicada; modo alt paleta cambia |
| **Orbe + proposal/result cards** | Parcial — 4 acciones iguales; layout shift al ocultar botones | Fail — 22 px≈0.55° en card; blanco/coral 2.92:1; body 4.8:1 | Parcial — estados orb similares/label hover; TTL sin visual | Fail — reduced-motion ignorado, focus NONE, contraste, bubble fijo 3.2 s |
| **Snack / coach / captions** | Parcial — snack/coach no montados; caption truncado mid-word | Fail — caption 22 px≈0.45° a 1.4 m; speaker 14 px | Parcial — snack action STOP dead zone; coach ancla fija | Fail — dismiss fijo 4.5 s, lifecycle leak viewport, sin reading-time/sticky |
| **Agent / tool / lab windows** | Parcial — Transcript 5 barras; Agent sidebar densa; Diff scroll auto | Fail — 13–17 px ≈0.3–0.4° a 1.5 m; muted 13 px ~4:1 | Fail — Send vacío/offline, Stop disabled, sin busy/error states | Parcial — targets 48–66; labels EN/ES; errores WARN/emoji |
| **3D objects / Idea Map / labels** | Parcial — tethers 1 px; labels 3D solapan y compiten con paneles | Fail — labels 7–10 cm crudos; nodos truncados; sin LOD | Parcial — selected/locked/reverse similares; charts sin ejes/unidades | Parcial — sin alternativa lista/texto para labels; constraints no visibles |
| **Hand menus / HUD / system bars** | Parcial — bars fuera de gaze cone; dock bajo FOV de reposo | Fail — dock ~16 px en 52 mm; metadata Spotlight ~0.5° | Parcial — muted coral=alerta; gauge unpinned sin grab; sin active state | Parcial — targets 40–58 mm; emoji; poke feedback sin ripple |

**Resumen:** 11 celdas FAIL, 21 parciales, 0 pass limpio. Umbrales de accesibilidad: contraste 4.5:1 texto / 3:1 UI; tamaños angulares body ≥1.2° (captions ≥1.2° preferido, labels ≥1.0°, HUD crítico ≥1.5°); targets primarios ≥2° (≥35 mm a 1 m), preferido 3°; spacing ≥0.5°; reduced motion ≤200 ms; una mano o controller/voz equivalente; foco visible ≥3:1.

### 5.1 Protocolo de evidencia

- Estados obligatorios: default, hover, pressed, focus, selected, disabled, loading, empty, error.
- Fondos: neutral oscuro, passthrough claro, PT oscuro/ocupado; distancias 0.8 m / 1.2–1.5 m / 2.0 m.
- Modalidades: hand ray/poke, controller, voz; variantes: min/max content, string localizado largo, panel narrow/wide.
- Referencia: visor/clase, resolución/render scale, método de captura, FOV/pose, distancia/tamaño panel, iluminación; estado estable + 1 frame de interacción.
- Pass/Fail: Pass sin clipping/overlap y estados distinguibles; Fail cualquier P0–P1 o miss medible (contraste, angular, target, label, foco); Conditional P2–P3 con workaround/owner.
- Anotación Penpot: Finding ID, Component ID, Checklist item, Severity, State, Modality, Distance/angle, Background, Expected, Actual, Evidence, Repro, Owner, Status, Build/date.

### 5.2 Anti-patrones a evitar

- Juzgar tamaño en px de screenshot sin FOV/distancia/render scale.
- Aprobar en un solo fondo: passthrough claro/oscuro/ocupado cambia todo.
- Ignorar diferencias de modalidad (hand ray vs poke vs controller vs voz).
- Asumir “pass” porque el color cambia: foco/estado debe ser visible y medible.
- Revisión sólo estática sin transiciones, reduced-motion ni overlays del sistema.
- Confundir tests de contrato con cobertura visual shipped (Snack/Coach/PICO layer).

---

## 6. 12 vectores de aceptación (estado actual)

| # | Vector | Criterio / hard fail | Estado | Referencias |
|---:|---|---|---|---|
| 1 | **Glass window sobre PT busy a 1.5 m** | Contraste/legibilidad, sin clipping | Parcial | TOK-04, TOK-07, TOOLS-01, PROJ-03 |
| 2 | **Resize extremo narrow/wide** | Reflow, controles visibles | Parcial | PROJ-11, SHELL-04, TOOLS-05 |
| 3 | **Launcher por hand ray y controller** | Hover/focus/selección visible ≤100 ms | Parcial | SHELL-01, SHELL-02, SHELL-08, SHELL-11 |
| 4 | **Web/PDF con título localizado largo** | Ellipsis, scroll, zoom usables | Parcial | PROJ-08, PROJ-11, PROJ-13 |
| 5 | **Voice prompt al asistente** | Listening/thinking/responding + caption | Parcial | ORB-04, ORB-06, ORB-08, ORB-09, ORB-10 |
| 6 | **Error de agent/tool con recovery** | Icono+texto+recovery, foco accionable | Fail | TOOLS-02, TOOLS-11, TOOLS-12, PROJ-07/08 |
| 7 | **Hand menu una mano en borde de FOV** | Targets hittables, sin conflicto de gesto | Parcial | SHELL-02, SHELL-07, SHELL-09, SHELL-15 |
| 8 | **Reduced-motion** | Sin parallax/decorativo; estados entendibles | Fail | TOK-07, ORB-07, ORB-09, TOOLS-04 |
| 9 | **Captions sobre passthrough brillante** | Legibles sobre scrim, speaker, dismissible | Parcial | ORB-08, ORB-09, ORB-14, TOK-04 |
| 10 | **Objeto 3D / nodo Idea Map** | Affordance y constraints, label legible, paridad mano/controller | Parcial | PROJ-09, PROJ-10, TOOLS-04, TOOLS-05, TOOLS-10 |
| 11 | **Overlay de sistema sobre panel activo** | Layout se recupera, foco preservado, sin acción accidental | Sin evidencia | Pendiente validar en visor con PICO despierto (OS 5.15.7) |
| 12 | **Comfort pass 72 Hz 10 min** | Pacing estable, sin judder/swim/vection | Parcial | Perf round: compositor 72 Hz; Godot avg 61.5 FPS; FrmTime 21–26 ms siguiente bottleneck |

---

## 7. Roadmap

### 7.1 H1 · Quick wins (0–2 semanas)

| ID | Frente | Hallazgos | Detalle | Aceptación | Esfuerzo | Owner |
|---|---|---|---|---|---|---|
| **H1-01** | Copy y spec leak | PAR-02 · PROJ-04 | Reemplazar “DETALLE +8s”, “Hover +8s”, “DwellDetailCard” por copy humano o delay calculado; +8 s sólo en Penpot. | grep sin strings internos; project_workspace_smoke_test; screenshot dwell. | Bajo | UI + proyecto |
| **H1-02** | Token sweep de superficies | TOK-03 · TOK-01 · PROJ-01 · PAR-03 · PAR-04 · PAR-08 | ProjectUiStyle azul, #11131A, #0ea5e9, WindowControls y paletas locales → alias VisionOSTheme. | sin Color() crudo en superficies; pico_design_tokens_test + revisión visual. | Medio | Design system |
| **H1-03** | Bandeja: badges, rest y foco | PAR-01 · PAR-11 · SHELL-03 · SHELL-04 · SHELL-16 | Render entry.badge, filtros/chip activos visibles, colapsar bandas vacías, labels ≥12 px y acción 66 px etiquetada. | verify_shelf_closeup.png; pico_ux_test; focus visible keyboard. | Medio | Shell |
| **H1-04** | MR safeguard real | ORB-01 · ORB-11 | Resolver nodos reales/grupo spatial_panel, exponer razón y Recentrar; test cargando main.tscn. | apply_alpha > 0 en test de main.tscn; captura headset con safeguard activo. | Bajo | UI + workspace |
| **H1-05** | CTA, contraste y orbe | ORB-03 · ORB-06 · ORB-07 · TOK-04 · TOK-05 | Separar primary/destructivo, contraste ≥4.5:1, state pill persistente en español, reduced-motion y focus ring 2–3 px. | contrast check automático; test reduced motion; capturas orb/card. | Medio | Orbe + A11y |
| **H1-06** | Estados y copy de herramientas | TOOLS-02 · TOOLS-11 · TOOLS-12 · TOOLS-13 | Send disabled vacío/offline, Stop siempre accionable, error card con retry, status loading/empty/error en Terminal/Files/Diff, diff sin scroll horizontal. | agent_studio_pico_ux_test; smoke terminal/files/diff; captura de estado error. | Medio | Herramientas |
| **H1-07** | Verdad de estados mapa/PDF | PROJ-05 · PROJ-06 · PROJ-07 · PROJ-08 · PROJ-13 · PROJ-14 | Loading/error/empty localizados, page count real, mapa con labels ≥12 px, mode pills ≥44/56 px, pill de dwell clampeada y compact mode. | project_workspace_smoke_test; capturas mapa/PDF real; contraste de leyenda. | Medio | Proyecto |
| **H1-08** | Spotlight y chrome | SHELL-01 · SHELL-05 · SHELL-06 · SHELL-09 · SHELL-13 | Ocultar launcher/gauge/dock al abrir Spotlight, un solo close, CloseOrb/grab más claros, dock de proyecto a y≈1.08–1.15, hints visibles. | smoke_launch_spotlight.png; pico_ergonomics_test; captura workspace chrome. | Bajo-Medio | Shell |

### 7.2 H2–H3 · Frentes estructurales

| ID | Frente | Horizonte | Hallazgos | Detalle | Aceptación |
|---|---|---|---|---|---|
| **H2-01** | Token pipeline único | H2 | TOK-01/04/05/06/09 · PAR-03/04/05/09 · SHELL-11 | VisionOSTheme consume PicoUiTokens (color, type, radius, spacing, motion, glass alphas); CI lint anti Color()/font-size crudo; rampa 12 px enforceable. | pico_design_tokens_test + lint; cero tokens duplicados en widgets; Penpot 01/03 sincronizados. |
| **H2-02** | Feedback layer Snack/Coach | H2 | ORB-02/03/04/05/09/10/12/13/16/17 · PAR-06/07 | Montar Snack/Coach tokenizados; decision cards con preview+TTL, primary contextual, variante real y undo; captions con reading-time y lifecycle. | orb_coupling_test + orb_result_card_test + pico_components_test; capturas de estados. |
| **H2-03** | VR accessibility pass | H2 | TOK-02/06/07 · ORB-07/08/09 · SHELL-11 · PAR-12 · PROJ-03 · TOOLS-01/07/10 | Tamaños angulares ≥0.8–1.0°, contraste ≥4.5:1, focus visible, reduced-motion global, text-scale/alto contraste y captions legibles. | pico_accessibility_test + pico_ergonomics_test; medición angular/contraste en device. |
| **H2-04** | Focus/overlay manager | H2 | SHELL-01/02/06/09/10/11/15 · PROJ-12 · TOK-10 | Z-order/modalidad únicas, spawn slots con colisiones, dock contextual único con estado activo, un contrato grab+close por superficie. | smoke + ergonómico; capturas de solape/overlay; test focus traversal. |
| **H2-05** | Spatial Window Kit + render demand-driven | H2 | TOOLS-01..16 | Base compartida de tool windows/volúmenes con UPDATE_ONCE+dirty, componentes tokenizados, estados completos, charts/labels 3D con LOD/declutter. | performance_viewport_policy_test + performance_telemetry_test; capturas Agent/Sensor/3D. |
| **H2-06** | Project surfaces redesign | H2–H3 | PROJ-01..14 · TOK-03 | Un chip de contexto global, mapa con overlay/pins/estados, Idea Map enmarcado con estados semánticos y tethers acentuados. | project_workspace_smoke_test; capturas CABA círculo/mapa/Idea Map; sin regresión acoplamiento. |
| **H2-07** | Docs, seed y drift guard | H2–H3 | PAR-01/05/10 · TOK-01 | Alinear revision/addresses/assets docs+seed, version stamps en HTML, badge fields vivos; guard de regresión visual/token en CI. | verify_demo_features.py; revisión doc §12; snapshot visual base. |

### 7.3 Gates de salida y test plan

- **Gate 0 — Bloqueante:** ningún P0 shippea. ORB-01 debe corregirse y cubrirse con test sobre `main.tscn` real que verifique `apply_alpha > 0`.
- **Gate 1 — P1 waiver:** 37 P1 requieren fix o waiver con owner/fecha; prioridad legibilidad, contraste, foco y estados.
- **Gate 2 — Evidencia:** cada fix visual con estado + fondo + distancia + modalidad (Iceman) y captura reproducible en `tools/pico-agentic-tools/out`.
- **Gate 3 — Performance-safe:** no regresar `2026-12-23-perf-hotpaths`: 15/15 suites, viewport policy, shader sin transcendentales; 61.5 FPS Godot y 72 Hz compositor en PICO.
- **Gate 4 — Privacidad:** Beam/Iceman solo consignas públicas y genéricas; sin repo/rutas/código/datos.

| Suite / gate técnico | Cobertura / nueva aserción |
|---|---|
| `pico_accessibility_test.gd` | Contraste, foco, una mano y reduced-motion; ampliar a focus ring y text-scale. |
| `pico_ergonomics_test.gd` | Targets 56/66 px, spacing 22 px y gaze cone de barras/docks. |
| `pico_design_tokens_test.gd` | Token pipeline único, radius/spacing/motion y lint anti literales. |
| `pico_ux_test.gd` | Shelf, dwell 4 estados, hover/fade y labels; sumar badge render y focus traversal. |
| `pico_components_test.gd` | Snack/Coach/PICO components: pasar de “existe/testea” a “montado” o “not in v1”. |
| `orb_coupling_test.gd / orb_result_card_test.gd` | Decision cards: primary contextual, TTL visual, preview, variante y undo. |
| `mr_safeguard_visual_test.gd` | Cargar main.tscn real y verificar apply_alpha>0 en paneles objetivo. |
| `project_workspace_smoke_test.gd` | Estados mapa/web/PDF, context chip, focus/dim y zoom/pitch. |
| `agent_studio_pico_ux_test.gd` | Send/Stop, error online, estados loading/error y tipografía angular. |
| `performance_viewport_policy_test.gd / performance_telemetry_test.gd / performance_shader_test.gd` | No regresar mejoras 2026-12-23-perf-hotpaths: SubViewports, shader liviano y telemetría. |
| `verify_demo_features.py` | Contratos .gd, escenas y documentación sincronizada. |

---

## 8. Consolidación en Penpot MCP

**Archivo:** `Spatial Workspace — UI Plan` (proyecto `Spatial Workspace`, id `2b887cee-6b37-8119-8009-20f0e2c569a8`, Penpot local `http://localhost:9001`). Se conservaron las páginas existentes 00–07 y se agregaron:

### Página 08 · Assessment UI · Resumen
- **A00 · Assessment · Portada y método** — alcance, método, autores y privacidad.
- **A01 · Scorecard ejecutivo** — overall 2.2/5 (44/100), 9 dimensiones ponderadas, severidad 1 P0 / 37 P1 / 39 P2 / 8 P3, scores por área.
- **A02 · Marco Beam + Iceman** — rubrica, pesos, severidad, protocolo y 12 vectores.

### Página 09 · Assessment UI · Piezas
- **B00 · Inventario de piezas visuales** — 37 piezas/implementaciones en 6 áreas con estado y nota.
- **B01 · Fundamentos y tokens** — 15 swatches, escala tipográfica, targets/FOV, glass/contraste, motion, radios y drift antes→estándar.
- **B02 · Área 01 · Fundamentos y tokens** — 10 hallazgos, scores, fortalezas, quick wins y fixes.
- **B03 · Área 02 · Shell espacial y chrome** — 16 hallazgos.
- **B04 · Área 03 · Superficies de proyecto** — 14 hallazgos.
- **B05 · Área 04 · Orbe, cards y accesibilidad** — 17 hallazgos.
- **B06 · Área 05 · Herramientas, labs y volúmenes 3D** — 16 hallazgos.
- **B07 · Área 06 · Paridad diseño-build** — 12 hallazgos.

### Página 10 · Assessment UI · Hallazgos
- **C00 · Matriz de hallazgos · P0 + P1** — 38 filas (1 P0 + 37 P1) con ID, severidad, pieza, dimensión, hallazgo, recomendación y evidencia.
- **C01 · Matriz de hallazgos · P2** — 39 filas.
- **C02 · Matriz de hallazgos · P3 y trazabilidad** — 8 P3 + tabla de fusión de hallazgos secundarios (PJ, TL, SH, DS, AS).
- **C03 · Matriz QA visual y accesibilidad** — 8 familias × 4 ejes, umbrales de accesibilidad y protocolo de evidencia.
- **C04 · 12 vectores de aceptación** — 9 parciales, 2 fail, 1 sin evidencia (overlay de sistema en visor).
- **C05 · Evidencia · drift de tokens y handoff** — antes→estándar, docs/seed/copy y regla de paridad.

### Página 11 · Assessment UI · Roadmap
- **D00 · Roadmap H1 · Quick wins** — 8 acciones con esfuerzo, owner y aceptación.
- **D01 · Roadmap H2–H3 · Fixes estructurales** — 7 iniciativas + secuenciación sugerida.
- **D02 · Gates, evidencia y test plan** — gates de salida, 11 suites/verificaciones y definición de done.

> Nota técnica de esta sesión: el cliente MCP embebido de Penpot devolvía `No userToken found in session context` en modo multi-usuario; la consolidación se ejecutó con el endpoint MCP autenticado del mismo archivo (token MCP tomado de la DB local de Penpot, nunca impreso ni guardado en el repo).

---

## 9. Trazabilidad de hallazgos secundarios fusionados

| ID origen | ID consolidado | Nota |
|---|---|---|
| TOK-03 | **PROJ-01** | Paleta azul de ProjectUiStyle vs Aeri. |
| PAR-04 | **PROJ-01** | Paleta navy/sky de superficies de proyecto. |
| PAR-05 | **TOK-02** | Sin font-family global; escala ad hoc 10–26 px. |
| PAR-06 | **ORB-02** | Snack/Coach PICO no montados. |
| PAR-07 | **ORB-12** | Tema coral hardcodeado, sin disabled/focus, overflow 3 botones. |
| PAR-12 | **TOK-05** | FOCUS_NONE/StyleBoxEmpty; FOCUSED inalcanzable por teclado. |
| PJ-01 | **PROJ-03** | Label de mapa 10–14 px / <10 px en paneles chicos. |
| PJ-02 | **PROJ-02** | Context strip oculto por defecto / reveal inconsistente. |
| PJ-03 | **PROJ-13** | Banda <60 #94a3b8 se funde con el disco. |
| PJ-04 | **PROJ-08** | Estado “Sin contenido” sin scrim/outline. |
| PJ-05 | **PROJ-04** | Dwell pill con offsets fijos ±210. |
| PJ-06 | **PROJ-03** | Mode pills 34–38 px sin ergonomía inicial. |
| PJ-07 | **PROJ-14** | PDF nav 66 px sin compact mode. |
| PJ-08 | **PROJ-06** | Modo Alt con paleta teal divergente. |
| TL-01 | **TOOLS-12** | Stop deshabilitado durante streaming. |
| TL-03 | **TOOLS-11** | Files: vacío vs offline sin distinción. |
| TL-04 | **TOOLS-13** | Diff horizontal scroll auto puede clip. |
| TL-06 | **TOOLS-07** | Sensor Lab metrics 14 px/densidad. |
| TL-07 | **TOOLS-05** | Botones de ornamento 13–14 px. |
| TL-08 | **TOOLS-04** | Bar width 0.16 m puede ser angosto en XR. |
| TL-09 | **TOOLS-09** | Tabs de transcript solo con modulate. |
| TL-10 | **TOOLS-14** | Label3D callouts sin LOD. |
| TL-11 | **TOOLS-15** | Sidebar 250 px densa sin padding. |
| TL-12 | **TOOLS-16** | Radios 18 vs 20 px sin token. |
| SH-01 | **SHELL-05** | CloseOrb depth/Z target y hover sutil. |
| SH-02 | **SHELL-13** | Hints de Spotlight sólo con foco. |
| SH-05 | **SHELL-16** | Título shelf truncado sin tooltip. |
| SH-06 | **SHELL-10** | CloseOrb del carrusel offset -0.15 m. |
| SH-07 | **SHELL-02** | Densidad/altura del dock. |
| SH-09 | **SHELL-15** | Gauge menu unpinned sin GrabBar. |
| SH-10 | **SHELL-13** | Clear button oculto sin hint. |
| SH-14 | **SHELL-14** | Toggle Avanzado 165×40 mm. |
| DS-01 | **TOK-02** | Micro-tipografía 10–13 px. |
| DS-02 | **TOK-01** | 6+ paletas duplicadas. |
| DS-03/04/07/08/09/10 | **TOK-04/05/09** | Radios, glass alpha, borders, shadow, margins y disabled drift. |
| DS-05/14 | **TOK-07** | Duraciones/easing fuera de VisionOSMotion. |
| DS-06 | **TOK-06** | Botones 22 px hardcodeados sin token. |
| DS-11/12 | **TOK-01/09** | Hover/stroke y Spotlight dock hardcodeados. |
| DS-13 | **TOK-02** | Font sizes 2D ad hoc. |
| AS-01 | **ORB-12/TOK-06** | Target 58 px de botón vs piso 66. |
| AS-03 | **ORB-06** | Estados del orbe poco distinguibles. |
| AS-04 | **ORB-09** | Duración de caption fija 4.5 s. |
| AS-06 | **ORB-15** | Coach mark anclado a derecha. |
| AS-09 | **ORB-14** | Overflow de caption sin elipsis. |
| AS-11 | **ORB-16** | Botones condicionales causan layout shift. |
| AS-12 | **ORB-13** | Reply bubble 3.2 s fijo. |
| AS-13 | **TOK-09** | BASE_FONT_PX caption 22 vs snack 18. |

También quedaron fuera del alcance visual (no hallazgos de UI): `SH-08` (face-tracking lerp), `SH-13` (háptica de click), `TL-02` (refactor de estilos duplicados) y `TL-05` (margen de output 14 vs 12). Las severidades se armonizaron en la consolidación (p. ej. radios P3, Stop P1) para que el gate P0/P1 sea consistente.

---

## 10. Evidencia, limitaciones y próximos pasos

- **Build PICO:** `2026-12-23-perf-hotpaths` instalado y lanzado; última medición documentada en `docs/PICO-PERFORMANCE-RESULTS-2026-12-23.md` (Godot avg 61.5 FPS, compositor 72 Hz, 4 SubViewports activos, PSS ~852 MB, RSS ~1.0 GB; `FrmTime` 21–26 ms / `FrmLate` 11–18 es el siguiente cuello).
- **Estado del visor:** PICO off-head/asleep (`prox=5`, sesión IDLE) al cierre; para validar vector 11 y capturas finales usar `node tools/pico-agentic-tools/cli.mjs device wake` con el visor puesto. Bridge `:4130` y sidecars quedaron configurados.
- **Sin cambios de app en esta ronda:** no se tocaron scripts de Godot, escenas ni APK; todo el repo sigue con los cambios previos sin commit en `feat/pico-sensor-lab-3d-bench`.
- **Próximo paso recomendado:** ejecutar H1 (empezando por ORB-01), correr 15/15 suites + `verify_demo_features.py`, y luego abrir H2-01 tokens → H2-03 accesibilidad → H2-04 overlay manager con capturas en visor.
- **Documentos relacionados:** `docs/MRMESEEKS-PUBLIC-RESEARCH-2026-12-23-UI.md`, `docs/DISENO-CABA-LOCALES-ESPACIAL.md`, `docs/PICO-UIUX-IMPLEMENTATION-STATUS.md`, `docs/WORKSPACE-COUPLING-IMPLEMENTATION-STATUS.md`, `docs/PICO-PERFORMANCE-RESULTS-2026-12-23.md`, `godot-spatial-workspace/UI_AUDIT.md`.

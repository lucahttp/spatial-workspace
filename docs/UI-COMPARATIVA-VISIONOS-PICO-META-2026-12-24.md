# Comparativa de UI espacial: visionOS · PICO OS · Meta Horizon OS

**Fecha:** 24 de diciembre de 2026  
**Objetivo:** revisar las guías públicas de visionOS, PICO OS y Meta Horizon OS, comparar sus principios de interfaz espacial y aplicarlos a la UI nativa de **Spatial Workspace** (Godot 4.7.2 · PICO 4 Ultra · PICO OS 5.15.7 · OpenXR).  
**Rama:** `feat/pico-sensor-lab-3d-bench` — cambios sin commit.  
**Penpot:** archivo *Spatial Workspace — UI Plan*, página `08 · UI simplificada`, nuevo board `UI-03 · Comparativa visionOS / PICO OS / Meta`.

> **Nota de plataforma:** el objetivo es PICO 4 Ultra con **PICO OS 5.15.7**. PICO OS 6, Cloud Crystal y PICO Spatial UI/SDK corresponden a PICO Space Pro / emulador (anunciado en 2026); de PICO OS 6 tomamos **principios de diseño**, no APIs nativas. El proyecto usa Godot + OpenXR y no usa eye tracking ni face tracking.

---

## 1. Resumen ejecutivo

Las tres plataformas convergen en cinco ideas:

1. **La interfaz es espacial, no una pantalla plana gigante:** una ventana/superficie principal clara, superficies de apoyo agrupadas, chrome (toolbars/ornaments/control bars) fuera del contenido y jerarquía por profundidad. Nuestro workspace tenía muchas piezas con el mismo peso y marcos heredados.
2. **El objetivo se diseña por ángulo y distancia:** visionOS pide 60 pt para botones/centros; Meta 48 dp mínimo, 60×60 dp para manos y 12 mm entre targets; PICO 40 dmm de hotspot (56 dp) y 20 dmm de texto recomendado. Nuestros botones de proyecto medían 24–38 px y el texto pequeño bajaba de 12–13 px.
3. **El vidrio debe seguir siendo legible en passthrough:** vidrio adaptativo (visionOS/Cloud Crystal), contraste WCAG (Meta 4.5:1 texto / 3:1 UI) y evitar blanco/negro puros. Nuestros paneles de proyecto usaban alfa 0.78–0.92 y el hover del botón primario llegaba a `#FFFFFF`.
4. **El foco/hover debe ser inequívoco y calmado:** hover highlight en todo lo interactivo, selección distinta del hover, foco visible y movimiento sin sobresaltos. En el código había `StyleBoxEmpty`/`FOCUS_NONE` en shelf/controles de ventana, escalado de targets en hover y `TRANS_BACK` con overshoot.
5. **La accesibilidad es parte del sistema:** tamaños escalables, color + icono/texto, `Reduce Motion`, contraste y estados consistentes. Nuestra escala de proyecto/bandeja quedó por debajo del piso de 14 px que recomienda Meta y del texto cómodo de PICO/visionOS.

La ronda aplicó **decisiones concretas** en tokens, paneles de proyecto, Bandeja, Orbe, controles de ventana, barras de sistema y chrome de superficies; el detalle está en §4.

---

## 2. Perfiles de las tres plataformas

### 2.1 visionOS 26 (Apple Vision Pro)

**Fuentes:** Apple Human Interface Guidelines — *Designing for visionOS*, *Windows*, *Ornaments*, *Eyes*, *Buttons*, *Materials*, *Spatial layout*, *Typography*, *Accessibility*, *Motion*; Apple Newsroom/WWDC25 (*Liquid Glass*, widgets espaciales persistentes, Paper vs Glass).

- **Material:** las ventanas usan un material de **vidrio** del sistema, no opaco, que adapta luz y contraste al entorno; en widgets visionOS 26 ofrece tratamiento **Glass** (contraste, separación fondo/figura) o **Paper** (look más físico, integrado al ambiente). No hay Dark Mode separado: el vidrio se adapta.
- **Contención:** ventanas planas para UI 2D y **volúmenes** para 3D; **ornaments** flotan en un plano paralelo al borde de la ventana, ligeramente delante, y no tapan el contenido. Son el lugar de toolbars/tab bars/controles frecuentes.
- **Tipografía:** 17 pt por defecto y **12 pt mínimo**; jerarquía por tamaño y peso, no por color. La escala dinámica mantiene legible el contenido a distintas distancias.
- **Interacción:** hover highlight del sistema al mirar un elemento; los botones deben tener **60×60 pt** como objetivo (mínimo 28 pt) y centros a ≥60 pt, con ≥16 pt entre botones para que el hover no invada al vecino. Los botones de texto no necesitan tooltip; los de icono sí tras una pausa.
- **Layout/comfort:** contenido principal dentro del campo visual; profundidad y escala para jerarquía; evitar movimiento brusco, sin marco de referencia ausente; soporte de **Reduce Motion**.
- **Accesibilidad:** tamaños de control recomendados (60 pt por defecto en visionOS), Dynamic Type, contraste y alternativas a gestos.

### 2.2 PICO OS 6 / Cloud Crystal (PICO)

**Fuentes:** PICO Developer — *Design* (`developer.picoxr.com/design`), *Spatial App Design / Foundations / Input & Interaction*, *PICO Spatial UI / PicoTheme / ColorScheme*, *PICO Spatial SDK* (6.x); PICO OS 6 / PICO Space Pro announcements; notas públicas de versión de PICO 4 Ultra (5.15.7.U, ago. 2026).

- **Lenguaje visual:** **Cloud Crystal**, material adaptativo claro/oscuro que busca claridad según la luz ambiente; **Vibrant Materials**/glassmorphism para que la UI se integre al entorno.
- **Contenedores:** **Window** para contenido 2D y **Stage** para escenas 3D; ambos conviven en el espacio.
- **Profundidad y estructura:** capas alrededor de la persona: non-zone 0–0.25 m, mano ~0.25–0.4/0.55 m, herramientas cerca y contenido de consumo más lejos; evitar conflictos de vergencia y no cruzar piso/techo. Paneles perpendiculares a la línea de visión.
- **Tipografía y tamaños:** hotspot mínimo de interacción cercana **40 dmm** (≈56 dp en el sistema de tokens), texto recomendado **20 dmm** (≈16 pt en Android) y mínimo **16 dmm** (≈12.5 pt). Escala display 40/32/28, headline 24/20/16, title 20/16/14, body 16/14/12.
- **Componentes/tokens:** `PicoTheme`/`ColorScheme` con `fillPrimary/Secondary/Tertiary`, `labelPrimaryLight/Primary/Secondary/Tertiary/Quaternary`, `lightenHover`, `lightenPressed`, `error`, `alert`, `passable`, `interaction`, `dividerLine`; `PicoIndication` para pressed y `spatialHoverEffect` para hover; `ButtonDefaults` usa accent del tema.
- **Input:** ojos + manos (mirar y pinchar), controllers con botones/háptica y teclado/mouse; transición automática entre entradas; eventos comunes hover/tap/drag.
- **Chrome/feedback:** toolbar con elevación 16 dp, augment a 32 dp del borde, Snack a 32 dp del borde inferior con auto-dismiss de 4 s y ancho máximo 480 dp; Coach Mark no bloqueante; motion de feedback <300 ms y transiciones 300–800 ms.
- **Límite para nuestro target:** PICO 4 Ultra sigue en PICO OS 5.15.7; Cloud Crystal / PICO Spatial SDK no están disponibles en Godot/OpenXR de este proyecto. Adoptamos su **escala, tokens semánticos y criterios de profundidad/feedback**.

### 2.3 Meta Horizon OS (Meta Quest / Meta VR Glasses)

**Fuentes:** Meta Horizon OS Developers — *Color*, *Typography*, *Fonts and icons*, *Inputs and hit targets*, *Eyes*, *Comfort*, *Hands UI best practices*, *Panels*, *Multi-window layouts*, *Accessibility*, *Display guidelines*.

- **Color:** tokens semánticos en vez de hex hardcodeados; soporte de modo claro y oscuro; contraste **4.5:1** texto normal, **3:1** texto grande/UI; no depender sólo del color (acompañar con icono/texto/patrón); **evitar blanco/negro puros**: fondos claros ≤`#DADADA`, oscuros ≥`#1A1A1A`; verificar en hardware.
- **Tipografía:** sans con x-height alta (Inter es la tipografía del UI Set); no itálicas; poco peso fuerte; **14 px mínimo** de legibilidad y **18+ px** para lectura cómoda; escala Headline 32/24/20 y Body 14/11 con pesos strong/regular; texto escalable (`sp`) y layouts que no rompan al agrandar.
- **Targets:** **48×48 dp** mínimo; **60×60 dp** para controles primarios con manos; **12 mm** entre interactuables; tamaño angular ~**2.5–3°** para touch/ray; hit target puede ser mayor que el visual (padding invisible).
- **Eyes/hover:** mantener feedback mínimo y centrado; no mover ni redimensionar el target; hover **off** más lento que hover **on**; hover y selected deben distinguirse; degradar si el eye tracking falla.
- **Paneles/chrome:** panel por defecto 1024×640 dp (rango 320×500 a 1600×960); **Control Bar** pill bajo el borde inferior central aparece al hover, con título/cerrar/minimizar/teatro; layouts multi-ventana con **una ventana primaria** y supporting (navegación/detalles/controles compactos) agrupadas y giradas hacia el usuario.
- **Manos/3D:** near-field (poke) y far-field (ray/gaze) con affordances distintas; evitar la banda muerta **0.5–0.8 m**; hacer obvio qué se agarra (3D) y qué se pulsa (UI); feedback visual/auditivo al cambiar de modo; usar profundidad con moderación.
- **Comfort:** colocación ~1 m, ligeramente debajo de la mirada; ~45 cm para interacción directa; si hay modal, atenuar/ocultar el fondo; levedad y estabilidad de referencia.

---

## 3. Matriz comparativa

| Dimensión | visionOS 26 | PICO OS 6 (principios) | Meta Horizon OS | Decisión en Spatial Workspace |
|---|---|---|---|---|
| **Material / superficie** | Vidrio adaptativo; Paper/Glass en widgets; translucidez antes que opacidad | Cloud Crystal: materiales Vibrant adaptativos luz/oscuro | Tokens semánticos; claro/oscuro; evitar extremos; contraste alto | Plum Obsidian como marca; cards 0.94–0.97 de alfa para MR; glass pill con hairline especular + sombra; `#FAF9FB` en hover primario (sin `#FFFFFF`) |
| **Contención / chrome** | Ventanas, volúmenes y **ornaments** fuera del contenido | Window vs Stage; toolbars/menús con un lenguaje; augment 32 dp | Ventana primaria + supporting; Control Bar pill inferior al hover | Chrome exterior coherente: `SpatialSurfaceChrome` (grab/close), `WindowControls` con foco y 60 px, `system_bars` como pills de vidrio 60 px |
| **Tipografía** | 17 pt por defecto, 12 pt mínimo; jerarquía por tamaño/peso | Escala 40→12; recomendado ~16 pt, mínimo ~12.5 pt; Pico Sans/Cloud Crystal | Mínimo 14 px, cómodo 18+ px; Inter; pesos strong/regular; sin itálicas | Piso **14 px** en ProjectUiStyle/paneles/Bandeja; cuerpo 14–18; títulos 17–26; muted AA `#9A94A6`; sin itálicas |
| **Targets / spacing** | Botones 60 pt; centros ≥60 pt; ≥16 pt entre botones | Hotspot 40 dmm / 56 dp; texto 16–20 dmm | 48 dp mínimo; 60×60 dp manos; 12 mm; 2.5–3° | Proyecto: altura mínima **48 px** y texto 14; ventanas/system bars **60 px**; Bandeja: acción 44×36, filtros 36 px; foco visible 2 px |
| **Estados / hover** | Hover highlight en todo; tooltip en iconos | `lightenHover`/`lightenPressed`; `PicoIndication`; pressed overlay | Hover sutil/centrado; hover-off más lento; hover ≠ selected; color + texto/icono | Ghost 10/18/24; hover 70 ms in / 140 ms out; `make_selected_style` con indicador lateral 3 px; foco 2 px expandido 3 px; sin escalar en hover |
| **Movimiento** | Calmo, referencia estable, Reduce Motion | Feedback <300 ms; transiciones 300–800 ms; reducido 120 ms | Evitar cambios de tamaño/posición en targets; profundidad con moderación | `VisionOSMotion` sin overshoot `TRANS_BACK`; `Reduce Motion` hace snap sin trasladar/elevar; tokens 70/140 ms y 300–800 ms |
| **Input / profundidad** | Gaze/hands; ventanas y volúmenes escalables | Ojos+manos, controller, teclado/mouse; capas de profundidad | Near/far field; evitar 0.5–0.8 m; affordances distintas | PICO 4 Ultra sin eye/face tracking; nos quedamos con manos/controller/teclado y foco visible; mantener paneles en zona cómoda (PICO ergonomics) |
| **Accesibilidad** | Dynamic Type, contraste, alternativas a gestos | Texto escalable, contraste, Snack/Coach no bloqueantes | WCAG AA, ambas apariencias, texto escalable, no sólo color | Tokens AA, foco en todos los controles, sin `StyleBoxEmpty` en shelf/controles, color+icono/texto, pendiente tema claro/adaptativo |

---

## 4. Mejoras implementadas en esta ronda

### 4.1 Tokens y helpers (`scripts/ui/visionos_theme.gd`)

- Nuevos tokens:
  - `TEXT_MIN_PX = 14` (piso de legibilidad Meta) y `TEXT_READING_PX = 18`.
  - `SPATIAL_TARGET_MIN_PX = 60` (visionOS/Meta) y `SPATIAL_TARGET_COMPACT_PX = 48`.
  - `HOVER_FADE_IN_SEC = 0.07` / `HOVER_FADE_OUT_SEC = 0.14` (asimetría Meta).
  - `SCRIM_BG` para overlays modales.
- `PRIMARY_PILL_HOVER` pasa de `#FFFFFF` a `#FAF9FB` (evita el blanco puro).
- Nuevos helpers: `make_unified_glass_style()` (pills de vidrio con hairline especular + sombra), `make_selected_style()` (fondo + borde + indicador lateral de 3 px) y `make_scrim_style()`.
- Foco de toggles migrado de un anillo blanco α 0.45 a `make_focus_ring_style()` opaco de 2 px.

### 4.2 Movimiento (`scripts/ui/visionos_motion.gd`)

- Constantes `HOVER_IN_SEC` / `HOVER_OUT_SEC`.
- `spring_to()` deja de usar `TRANS_BACK` (overshoot) y usa `TRANS_CUBIC`/`EASE_OUT`; en `reduced_motion` hace **snap** al destino.
- `elevate()` no traslada superficies con `reduced_motion` (respeta comfort).

### 4.3 Paneles de proyecto (`scripts/ui/project/`)

- `project_ui_style.gd`: `TEXT_MIN_PX = 14`, `COMPACT_TARGET_HEIGHT = 48`; `make_label`, `make_clip_label`, `make_pill_button` y `apply_button_styles` aplican piso de 14 px y altura mínima de 48 px; `COL_DIM` pasa a muted AA; superficies de fondo/card a 0.94 y focus ring de 12 px de radio.
- `project_chat_panel.gd`: input de 48 px y texto 14; botón Enviar 48 px / 14; badge y roles 12–14 px con tokens.
- `project_listing_panel.gd`: marco de foto con `COL_CARD`; etiquetas y botón «Abrir web» heredan el piso 14 / 48 px.
- `project_map_panel.gd`: controles de navegación con 48 px de altura y anchos 48/58 px para el texto 14.
- `project_doc_panel.gd` / `project_insights_panel.gd`: heredan el piso tipográfico y los botones de 48 px.

### 4.4 Bandeja (`scripts/workspace/spatial_organizer_shelf_3d.gd`)

- `TEXT_MUTED` pasa a `#9A94A6` (AA); `CardSummary` deja el alfa 0.78 y usa `TEXT_SECONDARY` sólido.
- Títulos de card 13→14 px; resumen 11→12 px; badge/tipo y etiquetas de detalle 10–11→12 px; filtros 13→14 px y 36 px de alto; acción de card 36×28→44×36 con foco.
- Reemplazados los `StyleBoxEmpty` de foco por `make_focus_ring_style()` en cards, flechas, filtros y acción; flechas y acción ahora son focusables.

### 4.5 Chrome, ventanas y sistema

- `window_controls.gd`: botones de **60×60 px** focusables, anillo de foco 2 px, hover/pressed tokenizados, cierre coral con tinta oscura; se mantiene el glifo, sin azul legacy.
- `system_bars.gd`: backdrop de vidrio con `make_unified_glass_style()`, botones top/dock de **60 px** de alto, escalera ghost 10/18/24, focus ring opaco, se eliminó el `modulate` que atenuaba los botones en reposo, status pill con `SURFACE_CARD` y texto AA; `show_status_toast` sin blanco puro.
- `spatial_surface_chrome.gd`: colores unificados (grab bar `TEXT_PRIMARY`, drag `#F0F0F0`, close orb `SURFACE_MENU` → `ACCENT_PRIMARY`); en hover el grab bar y el close orb **sólo cambian color** (no escalan); el drag conserva un escalado leve.
- `spatial_notes.gd`, `document_carousel_3d.gd`, `spatial_pads_3d.gd`, `spatial_volume_3d.gd`, `idea_graph_3d.gd`, `thinking_orb.gd`: superficies/chrome migrados de los viejos gris-azulados a `SURFACE_CARD` / `SURFACE_MENU` / `TEXT_PRIMARY` y close coral.
- `spatial_quick_look.gd`: textos primario/secundario a tokens AA.
- `spatial_ui_renderer_2d.gd`: cards/stats a `SURFACE_CARD` con alfa 0.90–0.92; chips de opciones a 44 px, focusables y con anillo de foco.

### 4.6 Snack / Coach (`scripts/ui/pico_snack_bar.gd`, `pico_coach_mark.gd`)

- Paleta alineada con `SURFACE_CARD`, `BORDER_SPECULAR`, `TEXT_PRIMARY`, `TEXT_MUTED_AA`, `SEMANTIC_LINK/OK/WARN/ERROR`; botón primario con `#F0F0F0` → `#FAF9FB` y tinta oscura; ghost 10/18/24. Se mantienen las reglas PICO (Snack 32 dp/4 s, Coach ≤2 acciones, no bloqueantes).

### 4.7 Penpot

- Página `08 · UI simplificada`, nuevo board **`UI-03 · Comparativa visionOS / PICO OS / Meta`** (2400×1720): tres cards de plataforma, seis decisiones adoptadas, límites de plataforma y fuentes. Los boards `UI-00`, `UI-01` y `UI-02` se conservan; las páginas `00–07` no se tocaron.

---

## 5. Verificación

Ejecutado con `Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path godot-spatial-workspace`:

| Suite | Resultado |
|---|---|
| `pico_design_tokens_test.gd` | **OK (145 checks)** — incluye tokens cross-platform, hover asimétrico y `anim_sec` |
| `ui_platform_guidelines_test.gd` | **OK (65 checks)** — contraste, targets, foco, popover, shelf, glass, Orbe y reduced-motion |
| `pico_components_test.gd` | **OK** — Snack/Coach focusables a 56 px |
| `pico_ux_test.gd` | **OK (296 checks)** |
| `pico_accessibility_test.gd` | **OK** |
| `pico_ergonomics_test.gd` | **OK** |
| `orb_result_card_test.gd` | **OK** |
| `orb_coupling_test.gd` | **OK** |
| `project_workspace_smoke_test.gd` | **OK** — incluye WebPanel compacto y `Editar URL` |
| `agent_studio_pico_ux_test.gd` | **OK** — incluye foco de tool pill |
| `performance_viewport_policy_test.gd` | **OK (55 checks)** |
| `unit_tests_suite.gd` | **OK (373 checks)** — incluye Terminal offline, WebPanel compacto, Spotlight `follow_focus`, accesos Sensor Lab y fix de menú de palma |

También se verificó el demo desktop en PC (ventana `Spatial Workspace XR (DEBUG)`) con bridge local en `:4130`: proyecto, Bandeja, mapa, listing y card de resultado del Orbe con los nuevos targets/tipografía. No se recompiló ni instaló APK; el visor sigue con `2026-12-23-perf-hotpaths` y la validación en PICO 4 Ultra queda pendiente de despertar/ponerse el visor.

---

## 5.1 Ronda de revisión con subagentes (24 dic 2026, tarde)

Se pidió una nueva revisión de la UI usando tres modelos externos:

| Modelo | Tipo de brief | Resultado |
|---|---|---|
| `opencode/opencode-go/beam-contributor` (Beam Contributor) | **Brief público/genérico**, sin archivos, rutas, código ni datos del proyecto | Completó: top 8 mejoras P0–P2, 3 cosas a conservar y scorecard 9 dimensiones (jerarquía 4, consistencia 4, legibilidad 3, ergonomía 3, affordance 4, motion 4, accesibilidad 3, performance 3, paridad 3). |
| `opencode/opencode-go/iceman-contributor-free` (Iceman Contributor) | **Brief público/genérico**, sin archivos, rutas, código ni datos del proyecto | Completó: 14 checks de QA/accesibilidad P0–P2 y top 5 modos de falla (contraste sobre glass, targets, foco/hover inconsistente, reduced-motion, estados de voz/sistema). |
| `acpRegistry_minimax_code/minimax/MiniMax-M4` | Revisión read-only del workspace real (plan mode) | **No completó:** el proveedor devolvió `Token Plan usage limit reached: Upgrade your Token Plan or purchase Credits for more usage. (2056)` al intentar continuar. No se sustituyó por otro modelo. |

### Cambios aplicados a partir de Beam + Iceman + auditoría local

1. **Copy honesta y legible (sin jerga de timing):** eliminados `DETALLE +8s`, `Hover +8s` y `Ver señales (+8s hover)` de `context_chrome.gd`, `spatial_web_panel_3d.gd`, `spatial_organizer_shelf_3d.gd`, `project_insights_panel.gd` y `project_workspace.gd`; ahora dicen `DETALLE`, `Ver señales` y `Pausá o abrí ⋯ para ver el detalle`. También se reemplazaron los `#827c8c` restantes por `#9A94A6`.
2. **Contraste AA de tokens:** `VisionOSTheme.TEXT_MUTED` pasó de `#827C8C` a `#9A94A6` (mismo valor que `TEXT_MUTED_AA`); el anillo de foco suma un halo oscuro exterior (`shadow_size = 3`) para seguir visible sobre passthrough claro; se agregaron tests de contraste WCAG para texto, pill primaria, coral destructivo y semánticos.
3. **Foco real en ventanas de herramientas:** `ContextChrome` ahora hace focusables el botón `…`, los ítems del menú y los iconos con anillo visible; los controles del ornamento sólo son focusables cuando el ornamento está revelado; el popover usa un scrim suave (`ColorRect` con `SCRIM_BG` al 0.42). `Spotlight` (limpiar, dictar, chips, filas de resultados), `Files` (filas, subir, refrescar) y `Agent Studio` (Nuevo, superficies, sesiones, Enviar/Detener, permisos) ahora tienen foco visible.
4. **Jerarquía de acciones en Agent Studio:** `Enviar` usa pill primaria clara con tinta oscura; `Detener` y `Rechazar` usan coral destructivo con tinta oscura; `Permitir una vez` primaria, `Siempre` secundaria. Se eliminaron estilos ad-hoc y `StyleBoxEmpty` de foco en esas acciones. Textos 13 px subieron a 14 px y autores usan tokens.
5. **Reduced Motion completo en transiciones de chrome:** nuevo `VisionOSMotion.anim_sec()` devuelve `0.0` con reduced-motion; `ContextChrome` (detalle + ornamento), `SpatialOrganizerShelf3D` (filtros + detalle), `SpatialContextOrnament`, `SpatialPanel3D` (focus dim + hover mix) y el `SpatialWebPanel3D` / `SpatialProjectMapPanel` (detalle dwell) hacen snap instantáneo en vez de animar.
6. **Chrome 60 px coherente:** `SpatialPanel3D` subió los controles de ventana de 56 a 60 px (`WINDOW_CONTROLS_BUTTON=60`, `HEIGHT=60`, `WIDTH=196`) para alinear con el default de `VisionOSWindowControls` (visionOS 60 pt / Meta 60 dp).
7. **Tests:** `ui_platform_guidelines_test.gd` creció a **49 checks** (contraste, foco de ContextChrome, foco de ventana, limpieza de copy) y `pico_design_tokens_test.gd` a **145 checks** (`anim_sec`). Todas las suites de UI quedaron verdes.

### Aspectos de Beam/Iceman aún no adoptados (documentados)

- **Texto mínimo 17 px / escala dinámica:** se mantiene el piso de 14 px (Meta) y los textos de cuerpo/tool windows en 16–20 px; falta un ajuste de escala dinámica por distancia o preferencia del usuario y validar 200 % en visor.
- **Compact target 56 px global:** se mantiene 48 px compacto (Meta) y 60 px primario; subir todos los botones densos a 56 px requiere revisar layout de paneles de proyecto y Bandeja en el visor.
- **Tema claro/adaptativo y scrim de modal global:** pendiente para la próxima ronda; el scrim ya se usa en el popover de overflow.
- **Revisión MiniMax-M4:** pendiente de reintentar cuando el plan de tokens tenga cuota disponible.

## 5.2 Segunda ronda con subagentes sin MiniMax (24 dic 2026, noche)

Se reemplazó MiniMax-M4 por cinco modelos, todos ejecutados como subagentes read-only/briefs controlados:

| Modelo | Brief | Resultado |
|---|---|---|
| `opencode/opencode-go/beam-contributor` | Público/genérico, sin archivos ni datos privados | Top 10 refinamientos, 3 cosas a conservar, scorecard (jerarquía 4, consistencia 4, legibilidad 3, ergonomía 3, affordance 3, motion 4, accesibilidad 3, performance 4, paridad 3) y quick wins. |
| `opencode/opencode-go/iceman-contributor-free` | Público/genérico, sin archivos ni datos privados | 15 checks QA/a11y, 6 modos de falla y 5 quick wins (foco, trampa de foco, contraste, targets, reduced-motion, estados). |
| `opencode/opencode-go/deepseek-v4.1-flash` | Revisión read-only del código UI real | 7 hallazgos priorizados: WebPanel compacto asfixiado, Bandeja con recorte/targets chicos, foco fuera de pantalla en Spotlight, chips de Terminal que desaparecen, Terminal offline silenciosa, pills de herramientas de Agent Studio no enfocables y tests que no cubrían widgets activos. |
| `opencode/opencode/mimo-v2.6-flash-free` | Revisión read-only del sistema visual | 6 hallazgos: labels <14 px en Bandeja, botones del Orbe 58 px/separación 10, dos jerarquías de botón, escalera de glass incoherente, copy/instrucción recortada y nombres de tokens (`COL_BLUE`, `COL_TEAL`). |
| `opencode/opencode/hy4-flash-free` | Revisión read-only de chrome/a11y/motion | 6 hallazgos: Spotlight robaba Tab/Enter, foco muerto en ornamento, popover sin trampa/restauración y scrim débil, Snack/Coach sin foco, reduced-motion incompleto en 3D y contraste de disabled/footer. |

### Cambios aplicados en esta ronda

1. **Bandeja:** `_make_label` clampea a `TEXT_MIN_PX=14`; estado movido a la fila inferior (evita choque de badge + estado en 132 px); márgenes 8 y separación 4; resumen a 2 líneas; filtros a 48 px; flechas 48×64; acción 48×48. (Beam/MiMo/DeepSeek)
2. **Orbe:** acciones con separación 22 px, botones de 66 px de alto y fuente 18 para que las 4 acciones entren en 840 px; `enforce_button_ergonomics(66)` en proposal y result. (MiMo)
3. **Jerarquía única de botones:** `ProjectUiStyle.make_pill_button`/`apply_button_styles` delegan en `VisionOSTheme.apply_unified_button_style`; acciones primarias (Enviar, Abrir web, Ver señales) usan pill clara; toggles activos = pill clara, inactivos = ghost. `make_button_theme` consume `accent` en pressed; alias `COL_ACCENT`. (MiMo)
4. **Glass y contraste:** `make_glass_style` default 0.86; callers de `SpatialContextOrnament`/Sensor Lab subidos a 0.86–0.90; tests de contraste de card unificada sobre `#DADADA` y `TEXT_DISABLED` compuesto (alfa 0.55). (MiMo/Hy4)
5. **WebPanel compacto (560×300):** oculta header y fila URL en reposo (URL sigue editable desde el menú `…` → `Editar URL` o al editar), reduce reserva inferior a 78 px; el contenido web/PDF recupera ~60–70 % del panel. Test en `project_workspace_smoke_test` y `unit_tests_suite`. (DeepSeek)
6. **Spotlight:** `_input` ya no roba Tab ni intercepta Enter cuando hay una fila enfocada; el popover abierto conserva sus teclas; `follow_focus=true` + `ensure_control_visible` al enfocar una fila. (Hy4/DeepSeek)
7. **ContextChrome/popover:** menú enfoca primer ítem, atrapa Tab/flechas, restaura foco al ancla, scrim `SCRIM_BG` completo; controles de ornamento sólo focusables al revelarse; botón `…`, iconos e ítems con anillo visible. (Hy4)
8. **Terminal:** chips no desaparecen al perder foco el input (actualización diferida + foco en chip); `submit_command` muestra error explícito si no hay cliente (`OpenCode offline`) o sesión (`Sin sesión activa`). (DeepSeek)
9. **Agent Studio:** pills de herramientas ahora `FOCUS_ALL` con anillo y estilos unificados; botones Enviar/Detener/permisos ya usaban la jerarquía unificada; textos 13→14; autores tokenizados. (Hy4/DeepSeek)
10. **Reduced Motion 3D:** `tilt_pitch`, `face_user`, `detach_pop` y `elevate` respetan `reduced_motion` sin animar/trasladar; `VisionOSMotion.anim_sec()` aplicado a dwell/ornamento/filtros/panel/web/mapa. (Hy4)
11. **Snack/Coach:** acciones focusables con anillo visible y altura mínima 56 px; tests actualizados. (Hy4)
12. **Copy:** eliminados `DETALLE +8s`, `Hover +8s` y `Ver señales (+8s hover)`; instrucción de la Bandeja movida a tooltip; `Dale` se conserva deliberadamente como voz de marca del Orbe. (MiMo/Beam)

### Pendientes / decisiones no adoptadas

- **Escala dinámica de texto 16–17 px por distancia** y tema claro/adaptativo: pendientes (se mantiene piso 14 px, cuerpo 16–20 px).
- **Compact target 56 px global:** se mantiene 48 px compacto (Meta) con primarios 60–66 px; shelf/acciones ya subieron a 48 y Orbe a 66.
- **`COL_BLUE` / `COL_TEAL`:** se agregó `COL_ACCENT` como alias preferido y `make_button_theme` ya usa `accent`; renombrar todos los usos internos de `COL_BLUE`/`COL_TEAL` queda para limpieza futura.
- **`WindowControls`:** `_mount_window_controls` sigue sin usarse en paneles de proyecto (chrome mínimo real); se conserva la API/test del componente por compatibilidad.
- **Validación en PICO 4 Ultra:** pendiente; la sesión sigue en `2026-12-23-perf-hotpaths` sin rebuild/install.

## 5.3 Acceso directo a Sensor Lab desde los menús de mano (24 dic 2026)

- **Mano derecha:** fila superior de 3 accesos equivalentes `Apps` / `Spotlight` / `Sensor Lab`; el botón nuevo tiene estado activo sincronizado con el panel y responde a poke/pinza directos y `get_sensor_lab_button()`.
- **Mano izquierda:** dock 4×2 de 8 acciones (540×270 px; tiles ~124×119 px, etiquetas medidas sin recorte) con `Sensor Lab` como primera acción; `Sensor Lab` se ilumina cuando el panel está abierto; defaults previos migran automáticamente.
- **Lanzador/Spotlight/voz:** la app se llama `Sensor Lab`, ya no está oculta en `dev`, Spotlight la indexa con `sensor lab` / `sensores` / `profundidad` / `tracking` / `PICO`, y la voz reconoce `sensores` / `sensor lab` / `sensorlab`.
- **Tests:** `unit_tests_suite` 373 checks, `pico_palm_policy_test` 86 checks, `demo_smoke_test` OK y resto de suites UI/Xr verdes.
- **Fix de invocación (24 dic):** `hand_interaction_ext` bloqueaba el menú de palma como si fuera un controlador físico; corregido en `xr_hand_input_processor.gd` y `pico_system_gesture_guard.gd` (acepta palma hacia la cara o hacia arriba, hold 0,24 s). APK recompilado e instalado en el PICO a las ~16:22 (hora del visor).

## 6. Próximos pasos recomendados

1. **Validar en PICO 4 Ultra** con el APK nuevo: leer a 1.25–1.75 m, comprobar foco/hover con manos y controller, y contraste en passthrough claro/oscuro.
2. **Tema claro/adaptativo** (Cloud Crystal/Light Mode): hoy la app es dark-first; añadir una paleta `Plum Day`/glass adaptativa es el mayor gap frente a visionOS/PICO OS/Meta.
3. **Tool windows 20–28 px** y estados busy/error/empty completos (Agent Studio, Terminal, Files, Diff, web/PDF).
4. **Shelf/panel responsive**: validar que 14 px y 48 px no recorten contenido en ventanas pequeñas del proyecto y en el peor caso de texto largo.
5. **Ornament/Control Bar consistente** en ventanas de proyecto (hoy el proyecto usa chrome mínimo y oculta `WindowControls`; las ventanas de herramientas usan traffic lights).

---

## 7. Fuentes públicas consultadas

- Apple HIG: [Designing for visionOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos), [Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [Ornaments](https://developer.apple.com/design/human-interface-guidelines/ornaments), [Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes), [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons), [Materials](https://developer.apple.com/design/human-interface-guidelines/materials), [Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout), [Typography](https://developer.apple.com/design/human-interface-guidelines/typography), [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility).
- Apple Newsroom / WWDC25: [visionOS 26](https://www.apple.com/newsroom/2025/06/visionos-26-introduces-powerful-new-spatial-experiences-for-apple-vision-pro), [Design widgets for visionOS](https://developer.apple.com/videos/play/wwdc2025/255), [Design hover interactions for visionOS](https://developer.apple.com/videos/play/wwdc2025/303).
- PICO Developer: [Design](https://developer.picoxr.com/design), [Spatial App Design](https://developer.picoxr.com/document/spatial-design), [Content structure](https://developer.picoxr.com/document/spatial-design/content-structure), [PICO Spatial UI](https://developer.picoxr.com/document/spatial-ui/), [PICO OS 6](https://developer.picoxr.com/pico-os-6), [PicoTheme/ColorScheme docs](https://developer.picoxr.com/spatial-api/6.3.4/spatialui/design/com.pico.spatial.ui.design/-color-scheme/index.html), [PICO Spatial UI sample](https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialUI).
- PICO OS/versiones: [VRAR Wiki — PICO OS](https://vrarwiki.com/wiki/PICO_OS), [PICO 4 Ultra 5.15.7.U](https://blog.pikegadge.com/pico-4-ultra-5-15-7-u-update).
- Meta Horizon OS Developers: [Color](https://developers.meta.com/horizon/design/styles_color), [Typography](https://developers.meta.com/horizon/design/styles_typography), [Fonts and Icons](https://developers.meta.com/horizon/design/fonts-icons), [Inputs and hit targets](https://developers.meta.com/horizon/design/styles_inputs_hit_targets), [Eyes](https://developers.meta.com/horizon/design/eyes), [Comfort](https://developers.meta.com/horizon/design/comfort), [Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices), [Panels](https://developers.meta.com/horizon/design/panels), [Multi-window layouts](https://developers.meta.com/horizon/design/multi-window-layouts), [Accessibility](https://developers.meta.com/horizon/design/accessibility).

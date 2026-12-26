# UI simplificada y unificada — Penpot + implementación Godot (24 dic 2026)

## Objetivo

Simplificar lo que estaba en Penpot (se habían acumulado 20 boards de assessment muy densos) y unificar la manera de mostrar las cosas en la UI nativa: una sola paleta Plum Obsidian/Aeri, una jerarquía de acciones clara, superficies consistentes y foco visible; luego implementarlo en Godot.

## 1. Penpot — antes y después

**Antes:** páginas `08 · Assessment UI · Resumen`, `09 · Assessment UI · Piezas`, `10 · Assessment UI · Hallazgos` y `11 · Assessment UI · Roadmap` (20 boards, matrices extensas).

**Ahora:** se conservaron las páginas originales `00–07` y se reemplazaron las páginas 08–11 por **una sola página**:

### `08 · UI simplificada`

- **UI-00 · Sistema visual único:** tokens de color base, escala tipográfica única (mínimo 12 px, cuerpo 16–18 px), componentes únicos (botones primario/secundario/destructivo, card, cabecera, estados).
- **UI-01 · Workspace unificado:** mockup de referencia con una cabecera, una acción primaria, navegación lateral, panel de proyecto, orbe/estado, card de resultado y caption con el mismo lenguaje visual.
- **UI-02 · Handoff a Godot:** tabla compacta de qué archivo/helper implementa cada regla y su estado (Implementado / Parcial).

El detalle histórico del assessment (85 hallazgos, scores, QA, roadmap) sigue disponible en [`docs/UI-VISUAL-ASSESSMENT-2026-12-23.md`](UI-VISUAL-ASSESSMENT-2026-12-23.md).

## 2. Reglas visuales unificadas

1. **Un solo sistema de superficies:** `BG_OBSIDIAN #0C0A0E`, `BG_WELL #09070B`, `SURFACE_BASE #1C1820`, `SURFACE_CARD #17131D`, `SURFACE_MENU #26222A`, borde `#302A36` con alfa especular.
2. **Acciones con jerarquía única:**
   - **Primaria:** pill claro `#F0F0F0` con tinta oscura (`#0F0F0F`) — alto contraste (usado en “Dale”, “Guardar en bandeja”, “Abrir mapa”).
   - **Secundaria:** ghost translúcido blanco 10% → 18% hover → 24% pressed.
   - **Destructiva:** coral `#FF3048` con tinta oscura (contraste ≥4.5:1; coral reservado para destrucción/borrado).
3. **Foco visible siempre:** `make_focus_ring_style()` con anillo claro de 2 px y margen 3 px; los botones de proyecto y cards del orbe dejaron de usar `FOCUS_NONE`/`StyleBoxEmpty`.
4. **Legibilidad:** piso de 12 px aplicado en `ProjectUiStyle`; muted AA `#9A94A6` (~5.8:1) reemplaza al muted anterior en paneles y herramientas.
5. **Cards únicas:** `make_unified_card_style()` (card plum, borde especular, radio 24; 28 en cards del Orbe) usado por paneles del proyecto y cards del Orbe.
6. **Superficies legacy eliminadas:** `#11131A` (overflow, web/PDF, dwell pill del mapa, context ornament) y acento azul `#0ea5e9` de `SpatialPanel3D` pasaron a los tokens de `VisionOSTheme`; se retiró el azul de chat/insights/listing/mapa y de las ventanas de herramientas.

## 3. Implementación en Godot

### Núcleo

- `scripts/ui/visionos_theme.gd`
  - Nuevos tokens: `SURFACE_CARD`, `TEXT_MUTED_AA`.
  - Nuevos helpers: `make_focus_ring_style()`, `make_unified_card_style()`, `apply_unified_button_style()`.
  - El tema de botones (`make_button_theme`) ahora usa foco visible de 2 px en lugar de un ring blanco α 0.25.

- `scripts/ui/project/project_ui_style.gd`
  - Paleta de proyecto migrada de azul navy a **Plum Obsidian/Aeri** (superficies, bordes, texto, muted AA, semánticos).
  - `COL_BLUE` ahora es el acento de marca `#FF3048` (los paneles siguen usando el mismo nombre de constante, sin romper API).
  - `make_label` / `make_clip_label` / `make_pill_button` / `apply_button_styles` aplican piso de 12 px y foco visible; cards/barras usan tokens y radios unificados (16/24).

### Orbe

- `scripts/workspace/orb_proposal_card.gd`
  - Card con `make_unified_card_style()` (radio 28, superficie plum, borde especular).
  - Botones con `apply_unified_button_style()`: **Dale** primario, **Cambiar/Cancelar** ghost.
- `scripts/workspace/orb_result_card.gd`
  - Card y tipografía unificadas.
  - Botones: **Guardar en bandeja** primario, **Anclar/Otra variante** ghost, **Descartar** destructivo coral con tinta oscura.

### Paneles y ventanas

- `scripts/ui/project/project_chat_panel.gd`, `project_insights_panel.gd`, `project_listing_panel.gd`, `project_map_panel.gd`: eliminados los literales azules/navy restantes; dwell pill del mapa usa `UiStyle.COL_CARD_STRONG` y borde tokenizado.
- `scripts/ui/spatial_overflow_menu.gd`, `spatial_web_panel_3d.gd`, `spatial_context_ornament.gd`: superficies legacy `#11131A` → `VisionOSTheme.SURFACE_MENU`.
- `scripts/ui/spatial_panel_3d.gd`: acento cyan legacy `#0ea5e9` → acento de marca del tema.
- `scripts/ui/agent_studio_window.gd`, `spatial_terminal_window.gd`, `spatial_files_window.gd`, `spatial_diff_window.gd`, `context_chrome.gd`: fondos/entradas/backdrops migrados a plum (`SURFACE_CARD`/`BG_WELL`), bordes especulares, muted AA y badge de Diff sin azul legacy.

## 3.1 Ronda comparativa visionOS / PICO OS / Meta (misma fecha)

Se revisaron las guías públicas de visionOS, PICO OS 6/Cloud Crystal y Meta Horizon OS y se documento la comparación en [`docs/UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md`](UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md). Cambios aplicados en esta ronda:

- `VisionOSTheme`: tokens `TEXT_MIN_PX=14`, `SPATIAL_TARGET_MIN_PX=60`, `SPATIAL_TARGET_COMPACT_PX=48`, hover 70/140 ms, `PRIMARY_PILL_HOVER` `#FAF9FB` (sin `#FFFFFF`), helpers `make_unified_glass_style()`, `make_selected_style()`, `make_scrim_style()`; foco de toggles opaco.
- `VisionOSMotion`: sin overshoot (`TRANS_CUBIC`), `Reduce Motion` hace snap y no eleva superficies.
- `ProjectUiStyle` + paneles: piso tipográfico 14 px, botones de 48 px mínimo, `COL_DIM` AA, superficies 0.94; chat/listing/map/insights/doc adaptados.
- Bandeja: tipografía 12–14 px, muted AA, resumen sin alfa 0.78, acción 44×36, filtros 36 px, focus ring en cards/flechas/filtros/acción.
- Chrome: `WindowControls` 60 px con foco y close coral; `system_bars` glass pill 60 px + ghost ladder + focus ring; `SpatialSurfaceChrome` tokenizado y hover sólo de color; notas/carousel/pads/volumen/idea graph/orbe/quick look migrados a tokens Plum.
- Snack/Coach con tokens unificados y sin blanco puro.
- Penpot: nuevo board `UI-03 · Comparativa visionOS / PICO OS / Meta` en página `08 · UI simplificada`.
- Nueva suite `ui_platform_guidelines_test.gd` (19 checks) y ampliación de `pico_design_tokens_test.gd` a 143 checks.

## 3.2 Revisión con subagentes (Beam, Iceman, MiniMax-M4)

- **Beam Contributor** y **Iceman Contributor** recibieron sólo briefs públicos/genéricos (sin archivos, rutas, código ni datos del proyecto). Beam devolvió top 8 mejoras P0–P2 + scorecard; Iceman devolvió 14 checks de QA/accesibilidad + top 5 modos de falla.
- **MiniMax-M4** recibió revisión read-only del workspace en plan mode, pero el proveedor cortó por `Token Plan usage limit reached (2056)`; no se sustituyó por otro modelo.
- Aplicado: copy sin `+8s`/`Hover +8s` (`DETALLE`, `Ver señales`, `Pausá o abrí ⋯`), `TEXT_MUTED` a AA, halo oscuro en focus ring, foco real en `ContextChrome`/Spotlight/Files/Agent Studio, scrim del popover, botones unificados en Agent Studio (Enviar primario claro / Detener y Rechazar coral con tinta oscura), reduced-motion con `VisionOSMotion.anim_sec()` en chrome/dwell, controles de ventana de `SpatialPanel3D` a 60 px y tests de contraste/foco (49 checks nuevos en `ui_platform_guidelines_test.gd`, 145 en tokens). Detalle en [`docs/UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md`](UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md) §5.1.

## 3.3 Segunda ronda con cinco modelos (sin MiniMax)

Se ejecutaron cinco subagentes: Beam e Iceman con briefs públicos/genéricos; DeepSeek V4.1 Flash, MiMo V2.6 Flash Free y Hy4 Flash Free con revisión read-only del código UI. MiniMax no se usó.

Aplicado: piso 14 px y rediseño de fila de estado/targets 48 px en Bandeja; Orbe con separación 22 px y botones 66 px; `ProjectUiStyle` delegando en la jerarquía unificada + `accent` activo en `make_button_theme` + `COL_ACCENT`; `make_glass_style` a 0.86 y tests de contraste; WebPanel compacto con header/URL plegados y reserva inferior 78 px; Spotlight sin robo de Tab/Enter, `follow_focus` y `ensure_control_visible`; popover de ContextChrome con trampa/restauración de foco y scrim completo; Terminal con chips que no desaparecen y error visible offline/sin sesión; pills de herramientas de Agent Studio focusables; reduced-motion en `tilt_pitch`/`face_user`/`detach_pop`/`elevate`; Snack/Coach focusables y 56 px; copy sin `+8s` y tooltip de ayuda. Detalle en [`docs/UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md`](UI-COMPARATIVA-VISIONOS-PICO-META-2026-12-24.md) §5.2.

## 3.4 Acceso directo a Sensor Lab desde los menús de mano

Inspirado en los lanzadores rápidos de PICO OS, las quick actions de Meta Horizon y los toolbars claros de visionOS:

- **Mano derecha (`HandGaugeMenu3D`):** la fila superior pasa a 3 accesos equivalentes `Apps` / `Spotlight` / `Sensor Lab`, con estado activo sincronizado y poke/pinza directos; `Sensor Lab` abre o cierra el panel sin entrar a `Avanzado`.
- **Mano izquierda (`HandPalmMenu3D`):** dock rápido 4×2 de 8 acciones (panel 270×135 mm, 540×270 px; tiles ~124×119 px) con `Sensor Lab` como primera acción; los defaults anteriores migran automáticamente y las configuraciones personalizadas siguen siendo válidas. La acción se ilumina mientras el panel está abierto.
- **Descubrimiento:** la app pasa de `Sensores` (oculta con `dev=true`) a `Sensor Lab` visible en el lanzador principal; Spotlight la encuentra con `sensor lab`, `sensores`, `profundidad`, `tracking` o `PICO`, y la voz acepta `sensores` / `sensor lab` / `sensorlab`.
- **Sin instanciación lazy:** el polling del lanzador consulta `_sensor_lab_panel.visible` sin crear el panel.
- **Invocación del menú de palma (fix 24 dic):** el perfil `hand_interaction_ext` se estaba pasando como `controller_active` a `PalmInvocationPolicy`, bloqueando el menú con manos desnudas en PICO. Ahora solo un controlador físico bloquea; el hold usa `palm_menu_hold_sec` (0,24 s) y se acepta palma abierta hacia la cara o hacia arriba (`palm_up`). Tests: `pico_palm_policy_test` 86 checks y unit 373.
- **Error de malla/cámara en Sensor Lab (fix 24 dic, noche):** `xrQuerySenseDataCompleteBD failed (XR_ERROR_RUNTIME_FAILURE)` ocurría al detener/congelar el proveedor con un futuro de consulta aún pendiente; la extensión nativa ahora cancela los futuros del proveedor antes de `xrStopSenseDataProviderBD`, descarta completions obsoletos y reintenta/limpia el error. En Sensor Lab, cambiar de prueba limpia el footer (el "No se pudo iniciar cámara" era residual del test RGB por defecto) y muestra el motivo real del fallo de cámara. APK recompilado e instalado a las 20:09 (hora del visor).

## 3.5 Culling de visibilidad por grupos (25 dic)

Inspirado en el video de Alt Video sobre optimizar para PCs de gama baja:

- **`SpatialVisibilityCuller`** (`scripts/workspace/spatial_visibility_culler.gd`): refresco ~8 Hz (`0.12 s`), hold de salida `0.35 s`, margen de frustum `0.28 m`, AABB local propio o por escaneo de `VisualInstance3D`, grupo `spatial_cull_target`. Sin cámara/frustum no toca nada; nunca modifica `visible`, colliders ni transforms.
- **Paneles/Web/Shelf:** `SpatialPanel3D` suspende su `SubViewport` (`UPDATE_DISABLED`) sin ocultar el nodo; `is_culling_exempt()` mantiene vivos hover/drag/resize/segunda mano; `SpatialWebPanel3D` además oculta su `CompositionLayerQuad` nativo; `SpatialOrganizerShelf3D` (Bandeja) hace lo propio con su viewport y queda exento con drag/hover/foco/dwell.
- **Integración:** `Workspace._setup_visibility_culler()` taggea paneles built-in, `SensorLabPanel3D`, ayuda y `ProjectWorkspace._register_item_node()` taggea paneles/volúmenes/galería del proyecto. **F4** activa/desactiva el overlay debug (frustum amarillo + wireframes verdes activos / rojos pausados). El `BUILD_ID` `2026-12-23-perf-hotpaths` se conserva para el test de performance.
- **Test nuevo:** `performance_visibility_culling_test.gd` (27 checks). Detalle en [`docs/PICO-CULLING-VISIBILIDAD-2026-12-25.md`](PICO-CULLING-VISIBILIDAD-2026-12-25.md).

## 3.6 Deslop UI (26 dic)

Tras el post de Addy Osmani *"How to unslop your UI"* (reglas de Gokhan Egri y Grant Evans, skill `deslop-ui`), se hizo una pasada de limpieza en toda la UI nativa: copy literal en español (fuera jerga como `DynUI`, `SafetyGate`, `WebView`, puertos `:4096`/`:4130`), sin emojis ni puntos de estado decorativos, sin separadores `·` en textos visibles, badges solo para excepciones, títulos en Title Case (`Bandeja`, `Detalle`, `Pruebas`, `Navegador`), botones de acción explícitos (`Dictar`/`Detener`, `Guardar`/`Sacar`, `Ejecutar`) y sin bordes izquierdos de color en caption/snack. Se conserva el indicador de selección de 3 px del proyecto. Nueva suite guardrail `ui_deslop_test.gd` (560 checks). Detalle en [`docs/UI-DESLOP-2026-12-26.md`](UI-DESLOP-2026-12-26.md).

## 4. Verificación

Ejecutado con `Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path godot-spatial-workspace`:

| Suite | Resultado |
|---|---|
| `orb_result_card_test.gd` | **OK** |
| `orb_coupling_test.gd` | **OK** |
| `pico_design_tokens_test.gd` | **OK (145 checks)** — incluye tokens cross-platform, hover asimétrico y `anim_sec` |
| `pico_ux_test.gd` | **OK (296 checks)** |
| `pico_accessibility_test.gd` | **OK** |
| `pico_components_test.gd` | **OK** — Snack/Coach focusables a 56 px |
| `pico_ergonomics_test.gd` | **OK** |
| `agent_studio_pico_ux_test.gd` | **OK** — incluye foco y anillo de tool pill |
| `project_workspace_smoke_test.gd` | **OK** — incluye WebPanel compacto, `Editar URL` y plegado |
| `ui_platform_guidelines_test.gd` | **OK (65 checks)** — contraste, targets, foco, popover, shelf, glass, Orbe y reduced-motion |
| `pico_palm_policy_test.gd` | **OK (86 checks)** — incluye `palm_up` y bloqueo solo por controlador físico |
| `unit_tests_suite.gd` | **OK (373 checks)** — incluye Terminal offline, WebPanel compacto, Spotlight `follow_focus`, accesos Sensor Lab y fix de menú de palma |
| `demo_smoke_test.gd` | **OK** — incluye botón Sensor Lab, apertura desde palma izquierda y protección contra instanciación lazy |
| `performance_viewport_policy_test.gd` | **OK (55 checks)** |
| `performance_visibility_culling_test.gd` | **OK (27 checks)** — frustum, histéresis, SubViewport/CompositionLayer, exención drag, overlay F4 y Bandeja |

## 5. Estado y próximos pasos

- Los cambios de código de esta ronda se publican en `feat/pico-sensor-lab-3d-bench` (encima de `abb6c90`, que ya está en `origin`).
- **APK recompilado e instalado el 24 dic ~16:22 (hora del visor)** en el PICO 4 Ultra (`PA92Y0QGL7030038G`), incluyendo el fix del menú de palma y los accesos a Sensor Lab. La validación del gesto en visor queda pendiente de que el usuario lo pruebe puesto (el visor estaba off-head al instalar).
- Próximo paso recomendado: probar en visor el gesto de palma (0,24 s) y el botón Sensor Lab, validar contraste y foco en PT claro/oscuro/ocupado, y continuar con los puntos parciales del handoff: escala tipográfica 20–28 px en tool windows, estados busy/error/empty, render bajo demanda y Snack/Coach.

## 6. Referencias

- Penpot: archivo **Spatial Workspace — UI Plan**, página **`08 · UI simplificada`** (`UI-00`, `UI-01`, `UI-02`).
- [Assessment visual y de UI (23 dic 2026)](UI-VISUAL-ASSESSMENT-2026-12-23.md)
- [Mr. Meeseeks público — UI](MRMESEEKS-PUBLIC-RESEARCH-2026-12-23-UI.md)

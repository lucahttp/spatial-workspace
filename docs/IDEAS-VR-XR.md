# Ideas VR/XR para sumar al Spatial Workspace

> Investigación web (Dribbble, itch.io, Behance/Awwwards) + docs de Apple HIG.
> Nota: Google Images no se pudo raspar directamente (JS/anti-bot); se compensó con Dribbble (navegador real), itch.io y Behance/HIG.

## Cómo leer esto

Cada idea trae referencia, cómo aplicarla en el proyecto (componentes reales) y **Esf/Imp**:
`S` ≈ horas · `M` ≈ 1-3 días · `L` ≈ >3 días. Impacto sobre producto/experiencia.

---

## A. Input e interacción

| # | Idea | Referencia | Cómo aplicarlo | Esf | Imp |
|---|---|---|---|---|---|
| A1 | **Grip con preview de destino + snap** | Soma Cube VR (`mgeilich.itch.io/soma-cube-vr`) | Al arrastrar tarjeta cerca de Archivar/Basura/Dock, mostrar "fantasma" del destino, glow y snap; reusar el drop <0.38 m de `Carousel.tsx` | M | Alto |
| A2 | **Un trigger contexto-dependiente** | Storage Space 13 (`sorskoot.itch.io/storage-space-13`) | Trigger sobre vacío = recentrar/cerrar cápsula; sobre tarjeta = abrir; elimina modos implícitos | S | Medio |
| A3 | **Menú radial en la mano/controlador** | Dribbble Spatial Finger Menu (`dribbble.com/shots/23758933`), Spatial Knob II (`/25051344`) | Radial en Z junto al puño para acciones rápidas (nueva tarjeta, presets de layout, desacoplar) | M | Alto |
| A4 | **Gaze-hover creíble sin eye-tracking** | HIG Eyes + dwell actual | Los 1 s de dwell elevan 8→12 mm, escalan 1.02 y aclaran borde (pseudo-hover) | S | Alto |
| A5 | **Gestos a acción** | Auditoría C2 | `pinch`→click, `point`→cursor, `grip`→drag real; hoy se calculan pero no se consumen | M | Alto |

## B. Layout y UI espacial

| # | Idea | Referencia | Cómo aplicarlo | Esf | Imp |
|---|---|---|---|---|---|
| B1 | **Ornaments desacoplados** | HIG Ornaments | Barra de acciones flotante 20 pt bajo la ventana activa, en vez de pegar controles al borde | M | Alto |
| B2 | **Escala como jerarquía** | me2 (`grimmyvr.itch.io/me2`), Eklan Tor | Lejos = tarjetas agrupadas en pilas; cerca = detalle expandido (zoom semántico) | L | Alto |
| B3 | **Modo tablero libre** | Pilo (`dribbble.com/shots/27927924`) | Toggle arco→lienzo libre: fijar tarjetas en cualquier punto con conectores | M | Alto |
| B4 | **Vista Kanban 3D** | Kanbany (`dribbble.com/shots/23919093`) | Columnas verticales (Por leer / Leyendo / Hecho) como planos; arrastrar entre columnas | M | Medio |
| B5 | **Minimizar a un punto vivo** | Minimising UI Panel (`dribbble.com/shots/21840852`) | Cerrar panel → anima a un punto luminoso que vive en el Dock | S | Medio |
| B6 | **Presets de layout + recentrar** | HIG Spatial layout | Botones Focus / Comparar / Tablero que reordenan con springs | M | Medio |

## C. Visual y motion

| # | Idea | Referencia | Cómo aplicarlo | Esf | Imp |
|---|---|---|---|---|---|
| C1 | **Base light-pastel + un acento + z explícito** | Dribbble (Pilo, Glassmorphism Dashboard) | Paneles `rgba(255,255,255,.55)` + borde 1 px; un acento (menta/lavanda); escala 1/.92/.85 y sombra por capas | S | Alto |
| C2 | **Parallax al girar la cabeza** | VisionOS Liquid Glass (`/26294686`) | Desplazamiento sutil de widgets según yaw de cámara (respetando reduced-motion) | S | Medio |
| C3 | **Microinteracciones 150-220 ms** | Dribbble motion | `cubic-bezier(.2,.8,.2,1)`, colapso/expansión de paneles y cápsulas | S | Medio |
| C4 | **Oclusión real por capas** | HIG + `layers:true` ya activo | Un layer por panel; hoy hay 24 `depthWrite={false}` que evitan oclusión correcta | M | Medio |
| C5 | **`useReducedMotion()`** | UI/UX Atlas, HIG Motion | Apaga BorderBeam/ThinkingOrb/lerps y baja a fade 150 ms; **seguridad vestibular** | S | Alto |
| C6 | **Aura/partículas de estado** | HandParticle (`voxelkei.itch.io/handparticle`) | Aura ambiente en el orbe/ventanas que refleja actividad (IA pensando, sync) | M | Medio |

## D. Producto y contenido (lo que más "suma")

| # | Idea | Referencia | Cómo aplicarlo | Esf | Imp |
|---|---|---|---|---|---|
| D1 | **Notas/pines anclados al mundo** | Tiny People (`tinypeoplevr.itch.io`), Immersive Home (`nitwel.itch.io/immersive-home`) | Fijar tarjeta/nota a una superficie real con `anchors` (ya activo); persiste entre sesiones | M/L | Alto |
| D2 | **Asistente con proxemia** | Office Simulator (`mrpromotion.itch.io/office-simulator-demo`) | El orbe/agente se acerca físicamente cuando necesita atención (en vez de notificación) | M | Medio |
| D3 | **Galería / compartir in-world** | Discovery (`noowanda.itch.io/discovery`), UXRZone (`enea.itch.io/uxrzone`) | Publicar snapshot de un layout / galería de espacios | L | Medio |
| D4 | **Túnel de foco + dimming** | HIG Windows | Al enfocar una ventana, atenuar/desaturar el resto y elevar la activa | S | Alto |
| D5 | **Audio espacial por acción** | HIG (passthrough + audio espacial) | Posicional en drops/dock (ya hay `sound.ts`) | S | Medio |
| D6 | **Sistema de pistas anti-frustración** | Eklan Tor (`junipersky.itch.io`) | Si hay hover sin acción >N s, mostrar pista contextual sutil | S | Bajo |

## E. Accesibilidad y confort (prioridad de seguridad)

| # | Idea | Referencia | Cómo aplicarlo | Esf | Imp |
|---|---|---|---|---|---|
| E1 | **Rig no pegado a la cabeza** | HIG Shared/Full Space | Desacoplar `SpatialRig` del head; world-locked + recentrar explícito (evita mareo) | M | Alto |
| E2 | **Escala angular (~1360 pt/m)** | HIG Typography/Layout | Cuerpo 17 pt, caption ≥12, targets ≥60 pt, spacing 8, margen 16; reemplaza px sueltos de `theme.ts` | S/M | Alto |
| E3 | **Tema dual VR/passthrough** | Meta Passthrough + HIG Materials | VR: vidrio claro + texto oscuro; AR: vidrio ahumado + texto blanco | S | Medio |

---

## Top 12 por ROI (recomendado)

1. **C5 `useReducedMotion` + E1 rig desacoplado** — seguridad/vestibular, barato.
2. **A4 gaze-hover (dwell elevado)** — sensación espacial inmediata, ~S.
3. **D4 túnel de foco + dimming** — legibilidad y jerarquía, ~S.
4. **A1 grip con preview + snap** — feedback de manipulación, ~M.
5. **B1 ornaments desacoplados** — limpia la ventana, ~M.
6. **A3 menú radial** — acciones frecuentes sin UI fija, ~M.
7. **C1 base light-pastel + un acento + z** — coherencia visual, ~S.
8. **E2 escala angular** — accesibilidad y lectura, ~S/M.
9. **B3 modo tablero libre** — diferenciador de producto, ~M.
10. **C4 oclusión por capas** — profundidad real (usa `layers:true`), ~M.
11. **D1 pines anclados al mundo** — persistencia espacial, ~M/L.
12. **B2 escala como jerarquía** — el "wow" espacial, ~L.

## Qué NO copiar sin pensar

- **Dioramas (Tiny People, Eklan Tor)**: optimizan exploración, no densidad de información de productividad.
- **Sandbox editable tipo Discovery**: exige LOD/streaming/persistencia; caro en GPU y en datos.
- **Hands-first asumido**: mejor pinch-first con fallback a controladores.
- **Multijugador/presencia**: valor alto pero requiere red, moderación y consentimiento.
- **MR anclado a superficies**: asume room mapping; degradar limpio en WebXR/PC.

## Fuentes principales

- Dribbble: Pilo 27927924 · Spatial Finger Menu 23758933 · Spatial Knob II 25051344 · Minimising UI Panel 21840852 · Glassmorphism Dashboard 25346029 · Kanbany 23919093 · VisionOS Liquid Glass 26294686 · Spatial Collaboration 27172421.
- itch.io: Soma Cube VR · Storage Space 13 · me2 · Tiny People VR · Discovery · Immersive Home · HandParticle · Office Simulator · UXRZone · Eklan Tor · SPINATOR · Planets by Earth.
- Apple HIG: Eyes, Spatial layout, Windows, Ornaments, Materials, Typography, Motion, Accessibility.
- Meta: Passthrough design. UI/UX Atlas / think.design / uistyleguide / designmd.

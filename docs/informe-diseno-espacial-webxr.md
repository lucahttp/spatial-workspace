# Lineamientos de diseño espacial — workspace WebXR pastel / visionOS

> Investigación web (sin modificar código). Fuentes primarias: Apple visionOS HIG y PICO Design Guidelines.

## Resumen ejecutivo

- **El confort manda**: distancia, tamaño, cono y contraste son decisiones de comfy, no de estilo. Apple y PICO coinciden: contenido crítico en ±33.5° H / ±20° V, ventanas a 1.5–2 m.
- **"Pastel" es un sistema de materiales**, no un color: vidrio adaptativo + vibrance + jerarquía por profundidad, texto 2D a 17 pt.
- **El desvío real del proyecto es de escala**: type tokens de 9–11 pt, radios 10–24 y paneles a ~41° fuera del cono claro.

## Principios

1. **Confort antes que estética**: nada crítico fuera del campo de visión; no anclar a la cabeza.
2. **Jerarquía por profundidad y material**, no por saturación: vidrio adaptativo + `thin`/`regular`/`thick`.
3. **Mirada + gesto indirecto** (tap/pinch): objetivo ≥60 pt, separación ≥60 pt, margen ≥16 pt; dwell de fallback.
4. **Preferir 2D**: texto plano (nunca extruido), billboard; 3D solo donde aporta.
5. **Estabilidad vestibular**: no rotar el mundo, fade al reubicar, sin oscilación (~0.2 Hz), marco fijo.
6. **Menos superficies**: ventana principal + ventanas adyacentes + dock; *ornaments* solo para controles.
7. **Accesibilidad de primera**: texto ampliable, Reduce Motion, Pointer Control, contraste medido.

## Medidas y specs

| Parámetro | Valor | Fuente |
|---|---|---|
| Ventana por defecto | 1280×720 pt; ~2 m de distancia, ~3 m aparente | Windows |
| Distancia de lectura | 1.5–2 m; nunca <0.5 m ni >3 m | HIG/PICO/Meta |
| Cono crítico | ±33.5° H (máx ±42°), ±20° V (máx ±22.5°) | PICO |
| Objetivo interactivo | 60×60 pt (mín 28×28); separación ≥60 pt; margen ≥16 pt | Layout/Accessibility |
| Tipografía | cuerpo 17 pt, mín 12 pt; sin Light/Thin; blanco sobre vidrio | Typography |
| Tamaño angular | ~1° de arco en texto crítico (≈24 mm a 1.36 m) | Meta/Android XR |
| Radios | esquinas redondeadas; panel 32 dp | PICO/Android XR |
| Materiales | vidrio translúcido, `thin`/`regular`/`thick` + vibrance | Materials |
| Motion | breve y preciso; fade al reubicar; nada en periferia | Motion |
| Duraciones | micro 100–150 ms; transición 200–350 ms, ease-out/resorte | Atlassian/Carbon |
| Passthrough | texto claro solo sobre opaco | Meta |

## VR inmersivo vs passthrough AR vs desktop

| Contexto | Superficie | Texto | Interacción | Riesgo principal |
|---|---|---|---|---|
| VR inmersivo | vidrio claro/opaco | oscuro | pinza + ray | contraste bajo sin fondo propio |
| Passthrough AR | glass + capas opacas | blanco | mirada + pinza | fondo variable: texto claro solo sobre opaco |
| Desktop 2D | panel plano | oscuro | mouse + teclado | sin FOV ni escalado angular: 3D decorativo |

## Aplicación al proyecto (multi-ventana pastel)

- **Escala**: 1280 pt ≈ 0.94 m ⇒ ~1360 pt/m. El preview (0.76 m) encaja a 1.3–1.4 m y ~1.25 m de altura.
- **Recolocar**: los laterales (x=±1.18 m, z=−1.36 m) caen a ~41°, fuera del cono → |x| ≤ 0.9 m o más lejos en Z; los pedestales (y=0.74 m) caen ~27° → ≥0.95 m.
- **Tipografía**: `body` 11 → 17 pt (≈12.5 mm a 1.36 m); `caption` ≥12 pt; eliminar `micro` (9 pt); `hero` 22 → 26 pt; test a 1 m y 2 m.
- **Retícula**: 8 pt; `button` 10→16, `card` 18→24, `window`/`dock` 24→32.
- **Materiales**: *chrome* = vidrio adaptativo con blur; *contenido* = pastel opaco con texto slate; nunca blanco sobre pastel ni oscuro sobre oscuro (contraste roto en `Carousel.tsx`).
- **Passthrough**: tarjetas claras solo donde se lee; resto translúcido; ≥20% de área libre, sin oclusión súbita.
- **Tema dual**: VR → vidrio claro + texto oscuro; passthrough → vidrio ahumado + texto blanco.
- **Motion**: 150–250 ms ease-out (hover); 250–350 ms resorte amortiguado (abrir/cerrar); fade al reubicar; sin rebote con Reduce Motion.
- **Persistencia**: ancla en el mundo + botón "recentrar" (tipo Crown).

## 5 recomendaciones

1. Congelar escala única (~1360 pt/m) y retícula de 8 pt; derivar tipo, radio, espaciado; eliminar tokens huérfanos.
2. Subir la tipografía ~55% (cuerpo 17 pt, caption 12 pt) y testear lectura a 1 m y 2 m antes de tocar color.
3. Recolocar los 4 paneles dentro de ±33.5°/±20°, añadir recentrado y validar en el emulador PICO (`emulate`).
4. Blindar materiales (chrome translúcido / pastel opaco / texto contrastado) y documentarlo en `theme.ts`.
5. Unificar input en mirada + pinza + dwell con objetivos ≥60 pt y radio visible, siempre con ruta no-gesto.

## Fuentes

- [Windows](https://developer.apple.com/design/human-interface-guidelines/windows)
- [Ornaments](https://developer.apple.com/design/human-interface-guidelines/ornaments)
- [Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout)
- [Layout](https://developer.apple.com/design/human-interface-guidelines/layout)
- [Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Typography](https://developer.apple.com/design/human-interface-guidelines/typography)
- [Motion](https://developer.apple.com/design/human-interface-guidelines/motion)
- [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)
- [Designing for visionOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos)
- [PICO Design Guidelines](https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/)
- [PICO OS 5.12](https://www.uploadvr.com/pico-os-5-12-phone-mirroring-passthrough-hand-tracking-mouse-keyboard)
- [Android XR Spatial UI](https://developer.android.com/design/ui/xr/guides/spatial-ui)
- [Meta Passthrough](https://developers.meta.com/vr/design/mr-design-passthrough/)

# Auditoría del Sistema de Diseño Visual — PICO OS Spatial Workspace XR

Auditoría **de solo lectura** (sin modificar código). Rutas relativas a la raíz del repo.

## Resumen ejecutivo

- El producto son **dos sistemas visuales**: HUD 2D en DOM (cristal, blur, GSAP) y escena 3D uikit (vidrio oscuro, lerps manuales, sin GSAP). El pastel declarado solo llega a las tarjetas del carrusel.
- `src/theme.ts` es un token store **incompleto**: 19 tokens muertos y ~40 hex/rgba, radios y opacidades escritos a mano en los componentes.
- `README.md` **contradice al código** (dwell 3 s vs 1 s, proximidad 0.42 m vs 0.9 m, rol de GSAP y BorderBeam) y se contradice a sí mismo (numeración duplicada, botón "Hand ML" inexistente).

## Tabla de tokens

| Token | Valor | Uso | Consistencia |
|---|---|---|---|
| `bg` / `voidDepth` | `#070b16` | Fondo escena (`Workspace.tsx:51`) | `voidDepth` muerto (`theme.ts:9`) |
| `glassPanel`/`glassDock`/`glassUrlBar` | `rgba(15,23,42,.72/.80)` | Panel, Dock, URL (`Panel.tsx:85`, `Dock.tsx:98`) | `glassPanelDeep` muerto |
| `glassCard*` / `cardText*` / `text*` | `#e0f2fe` `#dbeafe` `#bae6fd` `#ede9fe`; `#0f172a`→`#475569` | Tarjetas y texto (`Carousel.tsx:151,335`) | `glassCardMint`, `cardTextFaint`, `textMuted/textFaint` muertos; menta real `#10b981` |
| `border*` | `.22` `.65` `#38bdf8` `#0284c7` `#7c3aed` | Bordes y estados (`Carousel.tsx:93`) | 3 tokens muertos |
| `accent`/`purple`/`success`/`danger`/`idea` | `#0ea5e9` `#7c3aed` `#10b981` `#f43f5e` `#f59e0b` | Semánticos (`Dock.tsx:146`) | 8 `*Glow/*Light` muertos |
| `type.*` | 22/16/14/11/10/9 px | uikit (`theme.ts:120`) | `hero` muerto; px ≠ metros 3D |
| `radius.*` | 24/18/24/10/999 | Ventana, card, dock, pill | Radios inline 4–26 sin token |
| `layout.*` / `PIXEL` | metros; 0.0014 m/px | Posiciones (`store.ts:179`) | `PIXEL` no documentado |

## Inventario de componentes

- **N0 · HUD 2D**: cristal + `BorderBeam` ocean 12 s + `ThinkingOrb` 20 px + 2 botones (`App.tsx:364-420`).
- **N1 · Dock**: 5 iconos 44 px, (+) púrpura 48 px, pills "Centrar"/"Salir" (`Dock.tsx:95-219`).
- **N2 · Paneles**: `Panel` base de `Preview` y `TranscriptPanel` — header frost, luces, Handles (`Panel.tsx:66`).
- **N3 · Carrusel**: arco R=1.85 m, paso 0.18 rad, rail, chevrons 46 px, tarjetas 0.30×0.42 m (`Carousel.tsx:25-27`).
- **N4 · Objetos**: cristal ámbar y satélites (`IdeaGraph.tsx:93`), bandeja/tacho (`Pads.tsx:88`), orbe con 9 estados propios (`Orb.tsx:32`).
- **N5 · Overlays**: `SpatialCapsule`, `SpatialAffordancePill`, `TranscriptBubble` (`SpatialCapsule.tsx:96`, `Orb.tsx:295`).

## Motion spec

- **GSAP: una instancia, solo DOM 2D** — `fromTo` scale .86→1, opacity 0→1, y 20→0, 0.35 s, `back.out(1.5)` (`App.tsx:351`). Ningún componente 3D lo usa.
- **CSS 2D**: `.btn` 0.25 s `cubic-bezier(0.16,1,0.3,1)` (`index.html:140`), inputs 0.2 s (`:277`). **BorderBeam**: 12 s HUD, 8 s modales (`App.tsx:364,438`).
- **Lerp manual**: carrusel `delta*7` x/y/rot, `delta*8` z (`Carousel.tsx:87-90`); sin easing token.
- **Rotaciones**: orbe `delta*0.25` (`Orb.tsx:237`), cristal `delta*0.6/0.3` (`IdeaGraph.tsx:44`), aro `delta*0.8` (`Pads.tsx:275`).
- **Timers**: cápsula 2800 ms (`SpatialCapsule.tsx:39`), largo‑press 650 ms + ocultar 2200 ms (`Pads.tsx:51`), dwell 1000 ms, proximidad 0.9 m (`useSpatialAffordance.ts:38`), gota ≈625 ms (`Workspace.tsx:162`).

## Inconsistencias

1. `README.md:106` dice dwell "> 3 s" y `README.md:108` proximidad "< 0.42 m"; el código usa 1000 ms y 0.9 m (`useSpatialAffordance.ts:38-39`). Los comentarios también se contradicen: "3-second dwell" (`Panel.tsx:50`) vs "1-second dwell" (`Orb.tsx:441`).
2. `README.md:142-144` atribuye a GSAP la entrada elástica de "cápsulas" y el amortiguamiento `delta*7`: GSAP solo actúa en DOM 2D (`App.tsx:351`); las cápsulas 3D usan `transformTranslateZ` sin animación (`SpatialCapsule.tsx:113`).
3. `README.md:138` describe BorderBeam sobre "vidrio esmerilado": solo DOM, ningún panel uikit lo usa; y `borderRadius={24}` (`App.tsx:438`) no coincide con `border-radius: 28px` (`index.html:204`).
4. Paleta "Flat Design Pastel" (`README.md:5`): solo las tarjetas son pasteles; paneles, dock y píldoras son vidrio oscuro (`theme.ts:13-17`). `glassCardMint` no se usa y el lavanda `#ede9fe` se duplica en `purpleLight` (muerto) y `glassCardSpotlight`.
5. `README.md:81` y `README.md:90` repiten "### 10."; la numeración de librerías se reinicia 3,3,2,2,2,3 (`README.md:123-149`).
6. `README.md:19` anuncia botón "🖐️ Hand ML" en el HUD, pero hay exactamente 2 botones (`App.tsx:377-418`) y `README.md:109-112` exige "2 Botones".
7. `README.md:115-117` promete botón "(+) resplandeciente" en "la bandeja": existe solo en Archivar, no en Basura, y es estático (`Pads.tsx:179`).
8. Bug funcional: la cápsula del tacho cierra con `toggleHidden('archive')`, ocultando la bandeja equivocada (`Pads.tsx:312`).
9. Radios, tipografías (8–16 px) y opacidades inline fuera del sistema (`Dock.tsx:46`, `Preview.tsx:33`); dos roles para el mismo azul (`accent` #0ea5e9, `borderHover` #38bdf8); dos sistemas de vidrio y dos familias tipográficas (Inter/Roboto).

## Propuesta de sistema de diseño consolidado

1. **Token store real**: ampliar `theme.ts` a `color / layout / type / radius / motion / shadow / glass`; eliminar o marcar los 19 tokens muertos; vetar hex/rgba inline con ESLint.
2. **Vidrio escalonado**: `glass.subtle .65`, `glass.base .80`, `glass.deep .94` con un único blur/saturate; sustituir `glassPanelDeep` y `glassUrlBar` por `glass.base` + tinte.
3. **Tipografía métrica única**: derivar `typeMeters` de `type` con `PIXEL` (22 px ≈ 0.031 m) y eliminar la escala paralela de `drei/Text` (`IdeaGraph.tsx:117`); una familia, Roboto como fallback.
4. **Motion spec tokenizado**: `motion.duration.{fast 150, base 250, slow 450} ms`, `motion.ease.{standard, emphasized, spring}`, `motion.dwell{ms:1000, proximityM:0.9, decay:0.5}`; corregir el README.
5. **Radios, sombras y roles cerrados**: `radius.{xs 6, sm 10, md 18, lg 24, pill 999}`, `shadow.{card, panel, dock, orb}` con opacidad/offset fijos, y un `accentHover` (#38bdf8) único que elimine la duplicación de azules.

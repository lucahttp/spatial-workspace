# Investigación PICO VR/XR 2026-12 aplicada a la UI/UX de Spatial Workspace

**Fecha:** 22 de diciembre de 2026  
**Proyecto:** `godot-spatial-workspace` — app de escritorio espacial en Godot 4.7.2 + OpenXR para PICO 4 Ultra (ventanas/paneles 3D, launcher/dock, carrusel, orbe-agente, hand tracking, voz, MCP).  
**Alcance:** investigación con fuentes públicas de internet. No se modificó código de la app.  
**Método:** 3 subagentes ("mrmeseeks") con modelos distintos + verificación propia contra documentación oficial PICO + ingesta y consulta mediante el MCP de documentación (`context`, paquete `pico-ux-research@local`).

---

## 0. Respuesta corta: ¿nos sirve para UI/UX?

**Sí, pero en dos velocidades distintas.**

1. **Para PICO 4 Ultra hoy (PICO OS 5.x + OpenXR): sí, bastante.** La documentación oficial de diseño espacial de PICO (aunque escrita para PICO OS 6) fija números y contratos que aplican directo a nuestra app: FOV seguro (`±33.5°` horizontal / `±20°` vertical, máx. `±42°`/`±22.5°`), ventana Planar por defecto `1280×720×640 dp` a `1.75 m` con escalado dinámico, hot-spot táctil `56×56 dp`, tipografía mínima `12 sp` con escala Display/Headline/Title/Label/Body, motion `<300 ms` para feedback y `300–800 ms` para transiciones grandes, toolbar al centro-abajo (`+16 dp`), Augment a `≤32 dp` del borde, Snack a `32 dp` del fondo (auto-cierre 4 s), sonido de hover solo si aporta énfasis, y reglas PXRC de **MR Safeguard** (passthrough siempre activo, escena translúcida si el usuario se mueve >1 m, sin oclusión panorámica súbita, sin bloques muy saturados en entornos oscuros).
2. **Para lo nuevo de PICO OS 6 / PICO Space Pro (2027): sí, pero como roadmap, no como base de implementación.** `gaze-pinch` (ojo+mano), `Shared Space` multi-app, `Cloud Crystal`, PICO Spatial SDK (Kotlin/Android), WebSpatial y el `PICO Spatial Engine` **no están disponibles en PICO 4 Ultra**: al dic 2026 PICO OS 6 está atado a PICO Space Pro (China desde el 2 dic 2026; global 2027) y PICO 4 Ultra sigue documentado con PICO OS 5.14.4.U (ago 2025). En PICO 4 Ultra **no hay eye tracking ni face tracking** (sí en PICO 4 Pro/Enterprise/Space Pro), así que toda UX basada en mirada es inaplicable hoy.
3. **Lo más valioso y accionable ya:** (a) auditar nuestras ventanas/controles contra los números de tipografía, targets, chrome y motion de PICO; (b) resolver el **conflicto potencial del gesto de palma** con el gesto de sistema de PICO (mirar la palma + pinza abre Home); (c) alinear motion/confort y MR Safeguard con PXRC antes de publicar; (d) usar las herramientas nuevas (PICO CLI, PICO Emulator, Spatial Editor) para iterar UI/UX sin visor; (e) mantener un plan de port/adaptación a OS 6/Space Pro para 2027 sin rehacer la app ahora.

> **Advertencia de vigencia:** PICO OS 6 salió en China el 2 dic 2026 y su disponibilidad global está anunciada para 2027. Las afirmaciones sobre disponibilidad futura, precios y hojas de ruta están marcadas como **[rumor/secundario]** cuando no salen de documentación oficial.

---

## 1. Cómo se investigó y dónde quedó todo guardado

### 1.1 Subagentes ("mrmeseeks")

| # | Modelo (T3 `opencode`) | Foco | Informe |
|---|---|---|---|
| 1 | `opencode-go/beam-contributor` (variant max) | Plataforma PICO: lineup, PICO OS 5/6, guías oficiales de UX/UI, anuncios 2026 | [01-pico-plataforma-lineup-ux-oficial.md](01-pico-plataforma-lineup-ux-oficial.md) |
| 2 | `opencode-go/iceman-contributor-free` | SDKs, herramientas, interacción/UI técnica y estado de Godot + OpenXR | [02-pico-sdk-interaccion-ui-tecnico.md](02-pico-sdk-interaccion-ui-tecnico.md) |
| 3 | `free/opencode-go:subq-savant-1.4-free` (variant high) | Patrones de apps PICO Store, sistemas comparados y reglas de UX/XR basadas en evidencia | [03-ux-xr-patterns-apps-store-competencia.md](03-ux-xr-patterns-apps-store-competencia.md) |

Los tres recibieron la consigna de investigar **solo información pública de internet**, sin leer archivos locales del proyecto ni datos privados. Se usaron como material de apoyo y **todo dato de peso se contrastó contra documentación oficial PICO** descargada aparte (ver 1.2).

### 1.2 `context-without-pretext` (MCP `context`)

Todo el material se empaquetó como documentación consultable por el MCP `context` (herramienta `context.get_docs`) y por CLI:

```powershell
context add "C:\Users\lucas\spatial-workspace\reports\pico-ux-research-2026-12" --name pico-ux-research --pkg-version local
context query pico-ux-research@local "ventanas FOV seguro"
```

- Paquete instalado: `pico-ux-research@local` (`~/.context/packages/pico-ux-research@local.db`).
- **Estado final verificado tras la última ingesta:** **67 documentos, 360 secciones, 1.2 MB**. Composición: 5 archivos en la raíz (esta síntesis, informes 01/02/03 y checklist) + **15 capturas oficiales** en `fuentes/` + **47 páginas oficiales Markdown** en `fuentes/pico-design-md/`. Última construcción: `context add ... --name pico-ux-research --pkg-version local` → `Found 67 documentation files ... Built package ... Installed: pico-ux-research@local (1.2 MB, 360 sections)`.
- **Fuentes primarias descargadas:** `fuentes/pico-design-md/` contiene **47 páginas oficiales en Markdown** del corpus `developer.picoxr.com/llmstxt/document/spatial/en/` (PICO Design Guidelines, Space status, Security protection, Unit, Typesetting, Window, Animation effects, Sound, Input & interaction, componentes Button/IconButton/Menu/Augment/Tool Bar/Title Bar/Tab Bar/Side Navigation/Search Field/Input Field/Slider/Switch/List/Tooltip/Coach Mark/Sheet/Snack/Scroll Indicator/Page Control/Dialog Alert, Art specifications, Performance recommendations, Spatial SDK overview, Spatial UI overview, hand/eye tracking, gestures). Se decodificaron de la respuesta decimal del endpoint `llmstxt` a UTF-8.
- **Otras fuentes crudas:** `fuentes/dev-picoxr-*.md` (home del desarrollador, blog del nuevo paradigma 3D, blog de apps espaciales, hover effect, design guidelines, OS 6 overview, security protection, app review/PXRC, FAQ oficial OS 6/Space Pro, dispositivos XR).
- Consultas hechas por CLI y MCP (`context.get_docs`) durante el análisis, entre otras: `"ventanas FOV"`, `"toolbar augment window"`, `"typesetting font size 12 sp"`, `"system gestures palm"`, `"agentes IA espaciales notificaciones"`. La consulta final devolvió resultados tanto del informe 03 como de esta síntesis, confirmando que la ingesta incluye todo el material.

### 1.3 Verificación propia

Además de los informes, se verificaron páginas oficiales con `webfetch`/`websearch`: specs de PICO 4 Ultra (`picoxr.com/global/products/pico4-ultra/specs`), release notes de PICO OS (`picoxr.com/global/software/pico-os`), home de desarrolladores (`developer.picoxr.com`), y prensa sobre el lanzamiento de PICO Space Pro (China, 2 dic 2026, ¥15.999/¥17.499).

### 1.4 Relación con la investigación previa del repo

El repo ya tenía investigaciones relacionadas (`reports/interaction/12-design-guidelines.md` del 14 dic 2026, `reports/research-2026/05-pico-os6-interaction-ux.md` del 21 dic 2026, `reports/ui-chrome-minimal.md` del 20 dic 2026, `docs/PICO-RENDIMIENTO-DIAGNOSTICO-2026-12-22.md`). Este trabajo **no reemplaza esos informes**: aporta el relevamiento PICO 2026 (lineup, SDKs/herramientas, PICO OS 6/Space Pro, PICO Store/sistemas comparados) y lo deja consultable en el paquete `context-without-pretext`. Donde hay solapamiento, los números oficiales coinciden (FOV, ventanas, tipografía, hot-spots, MR Safeguard, ausencia de eye tracking en Ultra); las diferencias o matices se marcan en el texto.

---

## 2. Panorama PICO a diciembre de 2026

### 2.1 Lineup de dispositivos

| Dispositivo | Estado a dic 2026 | OS | Especificaciones clave para UI/UX |
|---|---|---|---|
| **PICO 4 Ultra** | Consumer actual; Europa/APAC/China (20 países), **no EE.UU.** | PICO OS 5.x (última documentada: **5.14.4.U**, 13 ago 2025) | Snapdragon XR2 Gen 2, 12 GB RAM, 256 GB; 2× LCD 2160×2160 (render 1920×1920), 90 Hz, 105° FOV, pancake, **20.6 PPD promedio / 22.5 PPD central**; 4 cámaras de entorno + 2 RGB 32 MP (passthrough 8 MP, alineación MR hasta 72 Hz) + 1 iToF; Wi‑Fi 7; altavoces estéreo, 4 micrófonos, audio espacial; 5700 mAh; ~580 g; **sin eye tracking ni face tracking**; controladores ring-free con hápticos; hand tracking 26 joints. |
| **PICO 4 Ultra Enterprise** | Global (incl. EE.UU./EMEA/APAC) | PICO OS Enterprise | Mismo hardware base, 12/16 GB RAM; gestión empresarial/MDM, body tracking WebXR, customización de Home. |
| **PICO 4** | Consumer/legacy (según región) | PICO OS 5.x | Snapdragon XR2, 8 GB, 4K, 72/90 Hz, IPD motorizado, hand tracking; 1 RGB + 4 fisheye. |
| **PICO 4 Pro / PICO 4 Enterprise** | China (Pro) / Empresa global | PICO OS 5.x / Enterprise | Igual a PICO 4 + **eye tracking + face tracking**. Relevantes para probar `gaze-pinch` en OS 5, no es el target de Spatial Workspace. |
| **PICO Neo 3 / Link / Pro / Pro Eye** | Legacy | PICO OS legacy | Snapdragon XR2; Pro Eye con eye tracking. Solo compatibilidad histórica. |
| **PICO G3** | Empresa | PICO OS Enterprise | 3DoF, 3664×1920, 72/90 Hz; no apto para Spatial Workspace (requiere 6DoF + manos). |
| **PICO Space Pro (Project Swan)** | Lanzado en China 2 dic 2026; otros mercados **2027**; **OS 6** | **PICO OS 6** | **264 g** (diseño partido: cómputo/batería fuera de la cabeza), doble chip (silicio XR propio + SoC flagship; +133 % CPU / +127 % GPU vs XR2 Gen 2 según PICO), **Micro-OLED dual 4K, ~4000 PPI, ~40 PPD (>45 central)**, **13 sensores**, latencia MR 12 ms; 256 GB ¥15.999 / 512 GB ¥17.499 (precio lanzamiento ¥13.499/¥14.999) **[secundario/prensa]**. |
| **PICO Motion Tracker** | Accesorio | — | 27 g, IMU + 12 IR, 6DoF, hasta 200 Hz, ~20 ms, >25 h; 2/3/5 trackers; full-body tracking vía Enterprise en WebXR. |

**Fusión de baile:** PICO 4 Ultra (OS 5) es el objetivo real de hoy; PICO Space Pro (OS 6) es la plataforma de 2027. El diseño debe **poder migrar**: tokens, componentes y lenguaje visual alineados a PICO Design, sin atarse a APIs OS 6 que hoy no existen en el visor.

### 2.2 PICO OS 5.x en PICO 4 Ultra (lo que ya tenemos)

- **PanoScreen** (espacio 360°): múltiples ventanas/apps, ventanas redimensionables y (desde 5.13.0) posicionamiento libre; **Dock** y control bar del sistema; multi-ventana en navegador; teclado/ratón Bluetooth (5.12+); phone mirroring; **Performance Tuner** para desarrolladores (refresh rate, eyebuffer, CPU/GPU, FFR); **Travel Mode** y hand tracking optimizado (5.14.4.U); anchors ligados a cuenta (5.14.4.U).
- **Límite de modelo:** el multi-ventana/PanoScreen de OS 5 es del **sistema**, no una API para que una app OpenXR como Spatial Workspace opere ventanas ajenas. Nuestra app corre en su propia sesión inmersiva (Full Space) con su propio gestor de ventanas.
- **OS 6 no reemplaza a OS 5 en PICO 4 Ultra** al día de hoy: la FAQ oficial de PICO Space Pro/OS 6 dice explícitamente que **PICO OS 6 solo corre en PICO Space Pro y el nuevo PICO Emulator**, y que los dispositivos PICO anteriores solo corren **PICO OS 5** (`fuentes/dev-picoxr-faq-os6-swan.md`, consultado 22 dic 2026). La página oficial de PICO OS sigue ofreciendo 5.14.4.U para PICO 4 Ultra.

### 2.3 PICO OS 6 y PICO Space Pro (lo que viene)

- **PICO Spatial Engine** (render unificado a nivel OS), **Shared Space** (varias apps 2D/3D conviven; el sistema dibuja) vs **Full Space** (una app, Stage/WindowContainer propios), **Cloud Crystal** (lenguaje visual que se adapta a luz/materiales del entorno), **SensePack** (malla, planos, anchors), **InteractionKit** (ojos+manos, gestos, controladores, teclado/ratón), **SpatialCore** (ECS, física, animación, audio).
- **SDKs:** PICO Spatial SDK nativo (Kotlin + UI declarativa Spatial UI), PICO Unity SDK (modos Spatial/OpenXR/PICO XR), PICO Unreal SDK (soporte Shared Space/Volume "coming soon"), OpenXR nativo C/C++, **WebSpatial** (HTML/CSS/React cross-platform), y **Godot vía OpenXR** ("Godot supports PICO devices through OpenXR" — home oficial de desarrolladores).
- **Herramientas:** **PICO CLI** (`npm install -g @picoxr/pico-cli`; setup para agentes como Claude Code, Codex, OpenCode, etc.), **PICO Emulator** (PICO OS 6 simulado en Windows/macOS, sin visor; hand tracking por webcam en nov 2026), **PICO Spatial Editor/Plugin** (Android Studio), **Vibe Lab** (publicación para creadores AI/vibe-coding), **PICO Store**.
- **IA del sistema:** asistente **Doubao AI** que entiende el espacio y actúa por comandos (OS 6, China/global según región).

### 2.4 Matriz "¿aplica a PICO 4 Ultra hoy?"

| Capacidad / guía | PICO 4 Ultra (OS 5 + OpenXR/Godot) | PICO Space Pro (OS 6) | Uso en Spatial Workspace |
|---|---|---|---|
| Límites de FOV, tamaño de ventana, tipografía, motion, sonido, PXRC | **Sí** (son guías de diseño, no API) | Sí | Aplicar ya como design tokens/checklist |
| Hand tracking (26 joints), pinch/poke, hand ray | **Sí** (OpenXR/runtime) | Sí (InteractionKit) | Base de interacción actual |
| Eye tracking / gaze-pinch / hover por mirada | **No** (no hay eye tracking en Ultra) | Sí (13 sensores + InteractionKit) | No diseñar flujos que dependan de mirada; dejar abstracción `InteractionKind` |
| PICO Spatial SDK (Kotlin), Spatial UI, WindowContainer/Stage | No (OS 6 + Android/Kotlin) | Sí | Referencia conceptual y de componentes; no implementable en Godot OS 5 |
| Shared Space multi-app | No (OS 6; en OS 5 el multi-ventana es PanoScreen del sistema) | Sí | Solo roadmap 2027; hoy somos app Full Space |
| Cloud Crystal (materiales/luz adaptativa) | Guía de diseño aplicable con shaders propios | Implementado por sistema | Inspiración para nuestro vidrio/contraste adaptativo |
| PICO Emulator / PICO CLI | Parcial (emulador apunta a OS 6/Space Pro; CLI como flujo de desarrollo) | Sí | Iteración desktop / agentes; validar siempre en PICO 4 Ultra |
| PICO Motion Tracker (body/objetos) | Sí (accesorio; full-body vía Enterprise/WebXR) | Sí | No prioritario para UI/UX; útil para avatares/body si se agrega |
| PICO OS 6 design guide / PICO Spatial UI components | Referencia de patrones adaptable a Godot | Nativo | Usar como inspiración de chrome y tokens |

---

## 3. Guías oficiales de diseño PICO (aplicables ya)

Fuente principal: `developer.picoxr.com/document/spatial-design/` y subpáginas oficiales descargadas en `fuentes/pico-design-md/` (fecha de consulta 22 dic 2026).

### 3.1 Espacio, FOV y ventanas

| Regla | Valor oficial | Implicancia para nosotros |
|---|---|---|
| **FOV seguro** | Contenido primario: horizontal **±33.5°** (máx. ±42°), vertical **±20°** (máx. ±22.5°). Secundario en periferia. | Layout por defecto de paneles/launcher/carrusel dentro del cono central; no pegar UI crítica a los bordes. |
| **Ventana Planar** | Default **1280×720×640 dp**; mín. **320×180×640 dp**; máx. **2700×1800×640 dp**; profundidad fija 640 dp; arranque a **1.75 m** con **escalado dinámico** (crece al alejarse, se reduce al acercarse). | Nuestro `SpatialPanel3D` (≈940 px ↔ 0.94 m, 1 px ≈ 1 mm) ya se parece a la unidad `dp/dmm`; revisar tamaño/distancia inicial (hoy ~1.25 m) y límites de escala. |
| **Contenido 3D en Planar** | Extensión máx. 640 dp; ubicarlo a la misma profundidad que el plano; escalar con la ventana; margen de seguridad. | Widgets 3D dentro de paneles deben permanecer cerca del plano (evitar fatiga de acomodación). |
| **Ventana Volumétrica** | Default **960×960×960 dp**; mín. 320³; máx. 2700³; contenido principal mirando al usuario; no poner interactivos detrás de otros interactivos; panel base semitransparente para percibir límites (opcional ocultar). | Aplica a orbe/volúmenes/mapas/dioramas: tamaño máximo, facing y márgenes; no apilar interacción. |
| **Unidades** | Panel espacial en `dmm` (milímetro independiente de distancia, angular); Volumetric y modelos 3D en metros; diseño de panel en `dp`. | Alinear tokens de tamaño de UI a unidades angulares (dmm) en vez de solo metros. |
| **Hotspot interactivo** | **56×56 dp** (guía de unidad); el switch declara 40×36 dp como hot zone específica. | Auditoría de targets: botones compactos de 38–40 px, chips 44 px, etc. deberían justificar su tamaño o subir a ≥56 px/dp de hit area. |

### 3.2 Tipografía (oficial, PICO Design)

- **Tamaño mínimo:** `12 sp` para texto legible; tamaños menores solo para información auxiliar/no interactiva y con test.
- **Peso:** sans-serif con contadores abiertos; en CJK ≤17 sp usar Medium (no Bold); en occidental más flexible.
- **Interlineado:** 125 % para 1–2 líneas; **150–175 %** para 3+ líneas/lectura.
- **Ancho de línea:** en ventanas grandes, no exceder ~50 caracteres chinos por línea; ajustar responsive.
- **Contraste:** usar blending/overlay o blur en fondos variables (VST/vidrio); testear contraste en varios entornos; evitar texto 3D decorativo.
- **Escala de tokens oficial:** Display 40/32/28 sp; Headline 24/20/16 sp; Title 20/16/14 sp; Label 14/12 sp; Body 16/14/12 sp (con variantes Multiline). Ver `spatial-design_foundation_typesetting.md`.
- **PICO Sans (oficial):** fuentes del sistema en OS 6 optimizadas para XR; en Godot podemos usar una sans-serif legible con métrica equivalente (p. ej. Roboto/Inter/Noto) y emular la escala sp.

**Choque con nuestro código:** `visionos_theme.gd` define un piso de body `18 px` y target mínimo `66 px` (≈3° a 1.25 m), pero una auditoría automática de `scripts/{ui,workspace,xr,ai}` encontró **136 overrides de font size**, de los cuales **96 son <18 px** y **3 son <12 px** (`spatial_ui_renderer_2d.gd:594` = 10 px; `spatial_web_panel_3d.gd:502` y `:519` = 11 px). Los 93 overrides de 12–17 px cumplen el mínimo PICO de 12 sp pero contradicen el piso de 18 px del theme; hay que unificar tokens (o el piso de 18 rige todo, o se adopta la escala PICO mínima 12 sp y se valida en visor). Además, `reports/ui-chrome-minimal.md` reporta botones compactos de 38–40 px en el toolbar web/PDF (verificar contra el código actual, que ya tuvo cambios).

### 3.3 Componentes y chrome (oficial)

| Componente | Regla oficial | Relación con nuestro chrome |
|---|---|---|
| **Button / IconButton** | 4 tamaños (Min/Small/Regular/Max); roles Primary/Auxiliary/Accesible/Other/Borderless/Danger; estados Normal/Hover/Pressed/Disabled (+ Activated); **1–2 botones destacados por vista**; Danger con confirmación secundaria; iconos sin texto llevan Tooltip. | Reducir controles duplicados (hoy hasta 3 cierres en paneles); un solo primario por zona; estados consistentes. |
| **Tool Bar** | Centrada en el borde inferior de la ventana (Plain o Volume Front), **elevada 16 dp**; ancho máx. = ancho de ventana − 64 dp; agrupar con divisores; icon-only con Tooltip; menú extra/sheet. | Nuestro GrabBar/barra inferior ya está abajo; conviene consolidar acciones en una toolbar tipada y mover el resto a menú ".", en vez de 6–11 botones sueltos. |
| **Augment** | Controles/info alrededor de la ventana: **≤32 dp** del borde; si va delante, **+16 dp** en Z; no saturar; ancho ≤ ventana; navegación a la izquierda/arriba, acciones principales abajo, auxiliares a la derecha. | Nuestro `SpatialContextOrnament`/ornamentos deben respetar ≤32 dp, no exceder el ancho de la ventana y ubicarse por rol (no todos como fila). |
| **Title Bar** | Ocupa el ancho de la ventana; pocos iconos leading (≤2); título centrado o alineado; acciones secundarias/negativas al menú **More**; fija al hacer scroll; adaptativa al resize. | El header de ventanas debe tener título + 1–2 acciones; "Cerrar/Minimizar/Redimensionar" viven en el chrome de sistema, no duplicados dentro del contenido. |
| **Menu** | Aparece bajo/derecha del padre; máx. recomendado **320 dp** fuera de la ventana; alto máx. **480 dp** con scroll; agrupación con divisores; submenús ≤3 niveles; ítems deshabilitados se muestran, no se ocultan. | Ideal para overflow `.` en Agent Studio, Web, Mapa, Archivos; hoy faltan menús unificados. |
| **Snack** | Abajo, **32 dp** sobre el borde inferior y **32 dp** hacia adelante en Z; ancho máx. **480 dp**; sin acción se va a los **4 s**; con acción permanece; no roba foco; uno a la vez. | Para estados "copiado", "guardado", "error de red", "MCP reconectado" en vez de banners persistentes. |
| **Sheet / Dialog Alert** | Sheet centrada, **+32 dp Z**, fondo padre dim; Dialog Alert **+64 dp Z**; alto máx. = alto ventana − 64 dp; el contenido no escala al redimensionar (solo alto; fijar mínimo de ventana = alto diálogo + 64 dp). | Ajustes/confirmaciones/selector de modelo deberían ser Sheet/Alert con dimming, no paneles nuevos. |
| **Coach Mark / Tooltip** | Coach mark no bloqueante, uno por vez, hasta 2 acciones; Tooltip máx. **240 dp** de ancho, solo para iconos sin texto. | Onboarding de gestos (pinza, poke, palma) con un coach mark por paso. |
| **List / Scroll Indicator / Page Control** | Listas con divisores 1 dp, subtexto ≤3 líneas; scroll con indicador visible solo al desplazar y pista de contenido cortado; Page Control con puntos/elipsis. | Archivos, hilos de Agent Studio, resultados de búsqueda: usar listas con separadores y pista de scroll, no scrollbars clásicas. |
| **Side Navigation / Tab Bar** | Side nav: **272 dp o 316 dp** de ancho (316 para ventana 1280 dp); Tab Bar arriba, label ≤48 caracteres, ítem seleccionado con icono relleno. | Agent Studio (sidebar de hilos) puede mapearse a Side Navigation 316 dp; la columna de superficies no debería competir como segunda sidebar. |

### 3.4 Movimiento y confort

Reglas de `spatial-design_foundation_animation-effects.md` y `pico-design-guidelines.md`:

- **Feedback/recordatorio en elementos pequeños:** **<300 ms**, easing rápido.
- **Transiciones grandes o de marco:** **300–800 ms**, easing suave.
- **Eje Z:** usar animaciones en Z mínimas y sutiles (provocan re-enfoque ocular); no abusar del depth.
- **Periferia:** el borde del FOV es muy sensible al movimiento; efectos periféricos sutiles, evitar animaciones grandes.
- **Anti mareo:** no mover la cámara sin necesidad; **no rotar el mundo virtual** (si hace falta, cambio instantáneo durante fade rápido); para objetos grandes usar **fade in/out**, reducir opacidad/contraste o reducir FOV en vez de desplazamientos lineales grandes.
- **Movimiento de volúmenes grandes** que ocupan mucho FOV causa incomodidad: reducir FOV, transparencia, blur dinámico, evitar movimiento continuo.
- **Shared ↔ Full Space:** dar expectativa clara (entrada/salida) y señal de salida prominente; al cambiar de modo, el contenido de otras apps se oculta.
- **Posturas:** contemplar sentado, de pie, semirreclinado y prono; no usar en movimiento inseguro.

**Choque con nuestro código:** `VisionOSMotion` y timers (arranque, hover, elevación, reflow) hay que contrastarlos con estos rangos; animaciones de cámara/recenter y rotaciones del carrusel o del orbe en periferia son candidatas a revisión/opt-in con `reduced motion`. También revisar los `BorderBeam`/rotaciones infinitas y cualquier movimiento continuo en periferia.

### 3.5 Entrada e interacción

- **PICO 4 Ultra no tiene eye tracking**: no hay `gaze-pinch` por ojos. Interacción real: **hand tracking** (pinza directa, poke, hand ray), **controladores** (ray + directo + hápticos), **teclado/ratón** (productividad).
- **Gaze-pinch (ojo+mano)** solo en dispositivos con eye tracking (PICO 4 Pro/Enterprise, PICO Space Pro OS 6). PICO no expone la posición exacta de la mirada a las apps; el hover por mirada usa `Hover Effect` del sistema.
- **Conmutación automática** entre modos según dispositivo/preferencia/intención; la app puede **restringir** métodos por objeto (p. ej. pinza = arrastrar, poke = pintar) usando el **tipo de origen** del evento (`gazePinch`, `poke`, `directPinch`, etc.).
- **Hand Ray:** pinza con índice+pulgar; mantener pinza y mover para arrastrar; dos manos rotan/escalan. **Poke:** tocar con la punta del índice; bueno para superficies/botones; no para arrastrar en el aire. **Pinch:** selección/drag de proximidad; rango de activación lo evalúa el sistema (postura + gesto + rango near-field).
- **Hover:** feedback predecible con tamaño/layout razonables, sin targets demasiado cerca/lejos ni que ocupen demasiado FOV; evitar targets que se muevan rápido.
- **Eventos generales:** Hover, Tap/Click, LongPress, Drag, Scale (dos manos), Rotate (dos manos); definir umbrales temporales/espaciales para no confundir tap/drag/long-press.
- **Gestos de sistema (conflicto):** en modo ojos+manos+cuerpo, **mirar la palma** muestra el icono Home y **pinza índice-pulgar** dispara la función de sistema (dos estados según duración). Las apps **deben evitar conflictos** con gestos propios y, cuando el gesto de sistema se activa, **pausar o dejar estático** el contenido.
  - **Riesgo concreto:** nuestro `HandPalmMenu3D` (palma izquierda abierta) y `HandGaugeMenu3D` (palma derecha) usan palma abierta como invocación. En OS 6 (Space Pro) y potencialmente runtime PICO con gestos de sistema, puede chocar con Home. En PICO 4 Ultra (OS 5) hay que **verificarlo en visor**; mitigación: cambiar disparador (p. ej. palma + tap de índice opuesto ya soportado, o botón/menu del controlador), o detectar cancelación de sistema y pausar.
- **Controladores:** ray preciso, poke/pinch directo, hápticos; soportar menú/APP button.

### 3.6 Sonido

- **Volumen por defecto 50 %** (PXRC-Sound-R2001), calidad sin cortes, ajustable in-app y por botones del visor, sin cambios al conectar/desconectar Bluetooth.
- **Hover:** generalmente **sin sonido**; solo si se busca enfatizar.
- **Sonidos de operaciones generales:** ligeros y simples, duración sugerida **0.5–1.5 s**; notificaciones **2–3.5 s**; tonos personalizados **2–3.5 s**.
- **Audio espacial:** sincronizar fuente sonora con objeto visual; útil para orbe-agente, drop zones, snap, errores; no saturar en escenas inmersivas.
- **Calidad:** 48 kHz/24 bit, loudness ~-13 LUFS (referencia para escenas inmersivas).

### 3.7 Seguridad MR y requisitos de tienda (PXRC)

- **MR Safeguard:** la app **debe mantener el passthrough** para que el usuario vea el mundo real sin obstrucción; si el usuario se mueve **>1 m**, se recomienda volver translúcida la escena (y restaurar al detenerse); para escenas que reemplazan superficies reales, activar translucidez y medidas de seguridad.
- **Prohibido en diseño PICO:** oclusión panorámica súbita; desplazamientos grandes de contenido sin aviso; bloques de color muy saturados en entornos oscuros; uso en movimiento en situaciones inseguras.
- **App icons:** layered (2–3 capas mínimo 2), con hover flotante en Z.
- **Input PXRC:** botón menú (APP) abre menú de app; controlador virtual coincide con el real; presentar gestos recomendados; espacio virtual completo/preciso/sincronizado.
- **Performance recomendada (SDK Spatial, referencia):** Shared/Planar/Volumetric ≤175k triángulos, texturas ≤2048, **≤15 draw calls**, ≤30 Activity Entities; Full/Stage ≤350k triángulos, ≤4096, ≤30 draw calls, ≤60 entidades; mantener 90 Hz estables. En Godot/PICO 4 Ultra hay que medir con las herramientas del proyecto, pero sirve de techo orientativo de UI.
- **Modo de seguridad en apps OpenXR:** documentación de seguridad PICO indica que las apps OpenXR con arquitectura no unificada usan **VR safety mode** por defecto y que MR safety es una opción del desarrollador (recogido también en `reports/interaction/12-design-guidelines.md`, 14 dic 2026). Verificar explícitamente qué modo usa nuestra build en PICO 4 Ultra y documentar la decisión; si es MR, debe cumplir passthrough/translucidez.

---

## 4. SDKs, herramientas y capacidades técnicas para UI/UX

Fuente: informe [02-pico-sdk-interaccion-ui-tecnico.md](02-pico-sdk-interaccion-ui-tecnico.md) (consulta 22 dic 2026) + verificación propia con la home oficial de desarrolladores.

### 4.1 Ecosistema de desarrollo (estado dic 2026)

| Herramienta / SDK | Estado | Qué aporta a UI/UX |
|---|---|---|
| **PICO Spatial SDK** (Android/Kotlin, nativo OS 6) | Activo; guías 6.3.x / APIs 6.3.4, 6.2.8, 6.1.9 | `WindowContainer` (Planar/Volumetric), `Stage`, **Spatial UI** declarativa (Theme, Button, TitleBar, ToolBar, Augment, Snack, Sheet, Dialog, etc.), gestos `detectSpatial*` + `InteractionKind`, SpatialAudio, física/ECS, MR. **No consumible directo desde Godot OS 5.** |
| **PICO Unity SDK** (3 modos) | Activo; docs 6.3.x | Modos **Unity OpenXR**, **PICO XR** (Interaction Pack/Sense Pack/SecureMR) y **PICO Spatial** (canvas/UI en espacio, adaptadores). Mayor paridad de features PICO. |
| **PICO Unreal Integration SDK** | Activo; guía 3.4.0; **UE 5.8 con soporte PICO integrado** (blog jul 2026) | Interacción, MR, composición, motion tracking; Shared Space/Volume "coming soon". |
| **OpenXR nativo (C/C++)** | Activo | Ruta de menor nivel, extensiones PICO/OpenXR; es la base de nuestro stack Godot/GDExtension. |
| **WebXR / WebSpatial** | Emergente 2026 | WebSpatial (HTML/CSS/React, código abierto) permite apps espaciales 2D+3D que corren en PICO OS, visionOS y Android XR; alternativa para un companion web/OS 6. |
| **PICO CLI** | Activo; release 1.0.0 (2 dic 2026) | Scaffolding, build, emulator, debug y deploy desde agentes (Claude Code, Codex, OpenCode, etc.). |
| **PICO Emulator** | Activo; hand tracking por webcam destacado nov 2026 | Probar UI/gestos en Windows/macOS sin visor; útil para iterar rápido, **siempre validar en PICO 4 Ultra**. |
| **PICO Spatial Editor / Plugin** | Activo | Autoría de escenas 3D/USD y layout espacial en Android Studio. |
| **Vibe Lab** | Activo | Canal de publicación para creadores vite/AI; alternativa a PICO Store para experimentos. |
| **PICO Motion Tracker / Business Suite** | Activo | Body/object tracking (half 14 / full 24 joints), MDM/kiosk enterprise. |

### 4.2 Interacción y capacidades relevantes para UI/UX

- **Hand tracking:** 26 joints OpenXR (`XR_HAND_JOINT_*`), palm/wrist + dedos; `HandAim`/`HandPinch` (pose, valor 0–1, `isReady`) y extensiones OpenXR `Hand Interaction Profile`, `Hand Interaction Poses`, `Palm Pose`; soportado en PICO 4 series / PICO 4 Ultra series / Project Swan (OS 5.12+ en Unity OpenXR). Modos "Controller And Hands" / "Hands Only".
- **Microgestos:** no se encontró documentación primaria pública de microgestos PICO ni de frecuencia configurable de hand tracking en PICO 4 Ultra → **tratarlos como R&D propio** (clasificadores sobre joints) sin asumir API del sistema.
- **Eye tracking / gaze:** `EyeTrackingProvider` y permisos existen en Spatial SDK/Unity/Unreal, pero las docs listan eye tracking en **PICO Neo3 Pro Eye, PICO 4 Pro y PICO 4 Enterprise** (métricas avanzadas solo PICO 4 Enterprise). **PICO 4 Ultra no figura con eye tracking** (consistente con specs oficiales). `gaze-pinch` / hover por mirada quedan **fuera de alcance** para nuestro visor.
- **`InteractionKind` (Spatial SDK):** `DirectPinch`, `Poke`, `GazePinch`, `RayBasedPinch`, `Pointer` (+ `Unknown`). Es la abstracción correcta a replicar en GDScript (ya propuesta en `reports/research-2026/05-pico-os6-interaction-ux.md`): un enum + router de intención por mano/controlador, aunque OS 5/Godot no exponga la API Kotlin.
- **MR / Sense Pack:** passthrough VST, spatial anchors/shared anchors, spatial mesh, scene capture, plane detection, environment depth/occlusion, MR Safeguard, keyboard passthrough, image tracking, SecureMR/SpatialML. PICO 4 Ultra tiene el hardware (2× RGB 32 MP + iToF, XR2 Gen 2).
- **Rendimiento:** FFR/ETFR (ETFR depende de eye tracking), resolución dinámica/adaptativa, super resolution, App SpaceWarp, Late Latching/PTW; en PICO 4 Ultra existe **Performance Tuner** (OS 5.13+) y modo Balanced/Adaptive Resolution 0.7–1.26 (docs de diseño OS 6). No hay tabla pública oficial de presupuesto de paneles; medir en visor.
- **Repos/samples oficiales útiles como referencia de patrones (no directamente portables a Godot):** `PICO-Spatial-SDK-Sample-SpatialUI` (multi-window, navegación), `PICO-Spatial-SDK-Sample-WelcomeSpace` (lobby/orbe), `SpatialMesh` (mesh+física), `SpatialAudio`, `SpatialVideo`, `Physics`, `Animation`, `SpatialML`, `Unity-Spatial-Samples-ForProjectSwan`, `PICO-Unity-SDK-Samples-CameraPack`, `Unity-MCP-Extensions`.

### 4.3 Godot + PICO 4 Ultra: estado real

- **Oficial:** el portal PICO menciona explícitamente que **Godot soporta dispositivos PICO vía OpenXR**, pero **no hay página/SDK oficial PICO para Godot** (`/document/godot/overview/` → "Document not found" al 22 dic 2026). Los SDKs con soporte propio son Spatial (Kotlin), Unity, Unreal y Native/OpenXR.
- **Comunitario/real en nuestro repo:** Spatial Workspace ya implementa la ruta práctica: Godot 4 + OpenXR + **GDExtension/plugin Android propio** (`addons/spatial_android_surface`, `PICO-NATIVE-GUIDE`, `PICO-OPENXR-UNITY-GODOT-PARITY`, `PICO-SPATIAL-MESH-MR-SAMPLE-RESEARCH`) con hand tracking, passthrough, spatial mesh, anchors, cámara/SecureMR/body y rendimiento diagnosticado. El informe 02, escrito sin ver el repo, marca esas capacidades como "inciertas" en Godot genérico; **en nuestro caso están implementadas o en validación** y el riesgo es de mantenimiento/regresión, no de ausencia.
- **Conclusión:** mantener a PICO 4 Ultra como **dispositivo OpenXR + capability provider propio** con fallbacks (ray/controller/hand joints estándar), sin depender de APIs OS 6/Kotlin; usar el conocimiento de `InteractionKind`, Spatial UI y Sense Pack como **especificación de comportamiento** para nuestras clases GDScript.

### 4.4 Oportunidades técnicas de UI/UX (síntesis del informe 02, depurada contra lo ya existente)

1. **Ray pointer de largo alcance** para paneles lejanos (ya hay `controller_pointer`/hand ray; unificar con `InteractionKind` y hover estable).
2. **Poke directo** para botones del launcher/dock y controles cercanos (ya hay detectores poke; unificar umbrales y prioridad con click).
3. **Carrusel 3D con manipulación natural** (grab/rotate/scale dos manos + momentum poke al soltar; extender lo hecho en `SpatialVolume3D`).
4. **Paneles anclables y persistencia** (spatial anchors/scene capture ya integrados vía GDExtension; pulir UX de colocación/snap y recuperación de anclas).
5. **Dock/panel con snap a mesa/pared** usando plane detection/spatial mesh, con fallback manual.
6. **Orbe-agente multimodal** (idle/listen/think/act + audio espacial + hápticos en controlador + hover consistente).
7. **Modo passthrough productivity** (Shared/MR) con paneles sobre mundo real y MR Safeguard.
8. **Recenter/ergonomía adaptativa** y perfiles sentado/de pie/semirreclinado.
9. **Keyboard passthrough / teclado físico visible** para comandos (en Godot a validar/implementar; en Unity Sense Pack ya existe).
10. **Capability gating por dispositivo** (PICO 4 Ultra first; degradar eye/gaze/body/anchors si no están).
11. **Voz + comandos espaciales** (ya hay GPT Live/voz; sumar contexto espacial y confirmaciones visuales).
12. **Teclado virtual**: el sistema/OS 6 ofrece teclado; en Godot hoy conviven inputs propios/texto por voz; evaluar teclado del sistema o layout custom con las reglas PICO.


---

## 5. Patrones de apps, competencia y reglas de UX/XR

Fuentes: informe [03-ux-xr-patterns-apps-store-competencia.md](03-ux-xr-patterns-apps-store-competencia.md), documentación oficial citada abajo, y validación cruzada con `reports/interaction/12-design-guidelines.md`, `reports/ui-chrome-minimal.md` e `docs/IDEAS-VR-XR.md` (investigación previa del repo).

### 5.1 Qué hacen las apps y el sistema PICO (patrones observados)

- **El sistema PICO OS 6 (Space Pro) es un "escritorio espacial" multi-app:** `WindowContainer` (Planar/Volumetric) + `Stage`, con chrome de sistema (cerrar/minimizar/redimensionar), Title Bar/Tool Bar/Augment/Side Navigation/Tab Bar y **Spatial UI** declarativa (Button, Chip, Badge, Slider, List, Snack, Sheet, Alert, Coachmark, PageControl, ToolBar, Subwindow, ExpandableView). El patrón dominante es **superficie de vidrio con controles agrupados abajo/arriba y acciones secundarias en overflow**, no barras saturadas.
- **PICO Store / apps de consumo:** el catálogo chino (consultado 22 dic 2026) mezcla video, social y productividad — **PICO TV, iQIYI XR, Douyin XR, WPS Office, JigSpace, ShapesXR, Thru3D, 4XVR, Reality Office, Vibe Lab** — y el catálogo global de PICO 4 Ultra suma **YouTube VR, TikTok, Wolvic, Immersed, Virtual Desktop, DeoVR, Gravity Sketch, Wave, AnExplorer, Harbor Reader, BIM VR, Hololight Space**. Domina video/multimedia; productividad es nicho (oficina/streaming PC/CAD-BIM/visores 3D) y los **file managers/visores** son los más numerosos. PICO mismo destaca Immersed y Wave (blog oficial). En PICO 4 Ultra (OS 5) el sistema ya ofrece **PanoScreen** (ring 360° de ventanas), **Dock**, **multi-ventana en Browser**, **teclado/ratón BT** y **phone mirroring**; las apps de productividad que funcionan bien suelen apoyarse en esos patrones del sistema en vez de inventar chrome propio.
- **Fricciones reportadas en PICO Space Pro/OS 6 (reseñas y dev blogs, [anécdota/parcial]):** aviso de carga de render con **4–5 ventanas** abiertas en entorno inmersivo; **pinch-scroll y arrastre de ventanas** con latencia/anti-shake poco fluido; **VST con estela** al girar rápido la cabeza; **menú de palma activado por accidente** (un dev subió el umbral a altura de hombro); en una app el visor seguía **manos o mandos, no ambos a la vez**. Son experiencias individuales, no generalizables, pero refuerzan: cuidado con densidad de ventanas, umbral deliberado para palma y transición explícita entre modalidades de input.
- **Samples oficiales como referencia de patrones:** `PICO-Spatial-SDK-Sample-SpatialUI` (multi-window/navegación), `WelcomeSpace` (lobby/orbe de bienvenida), `SpatialMesh` (colocación con mesh/física), `SpatialAudio`, `SpatialVideo`, `Animation`. Son OS 6/Unity/Kotlin, pero sirven para estudiar jerarquía, estados y transiciones antes de replicarlos en Godot.
- **Orbe/agente y voz:** en PICO OS 6 el asistente **Doubao AI** vive en el espacio y actúa por comandos; en PICO 4 Ultra hay STT/servicios de plataforma y control por voz del sistema (según región). La UX que funciona es **multimodal con estado visible** (escuchando/pensando/actuando), respuesta hablada corta + confirmación visual, y posibilidad de cancelar; no un chat oculto.

### 5.2 Comparación de sistemas espaciales (patrones que convergen)

| Dimensión | PICO OS 6 (Space Pro) | Apple visionOS | Meta Horizon OS | Android XR (Samsung Galaxy XR, etc.) | Lectura para Spatial Workspace |
|---|---|---|---|---|---|
| **Entrada primaria** | Eye-hand (gaze+pinch), manos directas, controladores, teclado/ratón, motion trackers; conmutación automática | Ojos (gaze) + pinza indirecta; manos directas; Siri/voz | Eye tracking (si hay), hand ray, controladores, manos directas; voz | Ojos+manos, controladores, teclado/ratón; multimoal | En PICO 4 Ultra **no hay eye/gaze**: nuestro "gaze-pinch" equivale a **ray/hand ray + pinch** o **poke directo**; mantener abstracción `InteractionKind` para portar a Space Pro. |
| **Ventanas** | WindowContainer Planar (1280×720×640 dp, 1.75 m) y Volumetric (960³), chrome del sistema, Stage para Full Space | Ventanas de vidrio con barra, cerrar/resize, ornaments y toolbars del sistema; Shared Space vs Full Space | Paneles flotantes; control bar debajo, handles de borde al hover; multitarea | Spatial panels 0.75–5 m, centro ~1.75 m y 5° bajo ojos; **orbiters** flotantes para controlar el panel | Convergen en **ventana flotante + controles de sistema mínimos + toolbar/ornamento cercano**; nuestro chrome propio debe imitar esa contención y no duplicar controles. |
| **Dock / launcher** | Sistema gestiona apps/ventanas; Spatial UI + Stage; Space Pro suma "dock bar global" [anécdota] | Home/ornaments, apps en grid; sin dock fijo tipo escritorio | Dock fijo eliminado en Horizon OS 2.9: pasa a ventanas con manija + control bar + Window Manager | Orbiters + paneles; evitar saturar | Nuestro `LauncherVolume` cumple el rol de dock/home: debe ser **simple, colapsable, con targets ≥56 dp/3° y dentro del FOV central**; el resto de acciones van a menú/sheet. |
| **Estilo visual** | **Cloud Crystal**: adapta luz/material del entorno, legibilidad en claro/oscuro, vidrio y blur | Liquid Glass/vidrio adaptativo, jerarquía por profundidad y luz | Glass/material adaptativo, prioridad al contenido | Material You/paneles redondeados, profundidad y sombras suaves | No copiar valores exactos; sí la idea: **vidrio adaptativo con contraste garantizado en passthrough claro/oscuro** (nuestro tema actual es oscuro/obsidiana con acento rojo; testear saturación y legibilidad). |
| **Espacio / seguridad** | Shared Space vs Full Space; safety modes; passthrough y atenuación por distancia (0.5/1/1.5 m) | Shared/Full; inmersión gradual (Digital Crown), límites suaves | Boundary opcional en MR; teleport/snap en VR | Límites y safety; XR accesible | PICO Store exige passthrough y cuidado MR; nuestra app es MR/Shared de facto: **passthrough siempre, translucent >1 m, sin mover cámara ni rotar mundo**. |
| **Asistente IA** | Doubao AI integrado al OS; entiende espacio y ejecuta comandos | Siri + Apple Intelligence; foco en privacidad | Meta AI + agentes; voz y presencia | Gemini + agentes Android XR | La presencia del agente debe ser **espacial y con estado**: orbe con estados, audio espacial, propuestas accionables, no solo texto. |

### 5.3 Reglas basadas en evidencia (síntesis)

- **Legibilidad (ángulo, no píxeles):** PICO exige mínimo **12 sp**, line-height 125 % (1–2 líneas) / 150–175 % (3+), contraste adaptativo y evitar fondos variables sin overlay/blur; Meta recomienda **14 px mínimo y 18 px cómodo** para body; Android XR pide ≥14 dp. Evidencia externa: Microsoft documenta **0.35–0.4° mínimo** y **0.6–0.75° cómodo** a 2 m; Dingler et al. (2018) encontraron preferencia por cuerpo de **41 dmm (~2.3°)** y mayúsculas de 32 dmm; Novotny et al. (2024) muestran caída de velocidad de lectura por debajo de **30 arcmin (0.5°)**; a mayor resolución del visor, el tamaño óptimo baja (revalidar en PICO 4 Ultra: 20.6 PPD promedio / 22.5 central). **Regla práctica:** cuerpo ≥0.6–0.7° de altura angular (~18–22 mm a 1.75 m), títulos ≥1.2°; test en claro/oscuro y a distancia de lectura ≥1 m.
- **Targets y distancias:** usar **ángulo** como invariante: ≥3° objetivo (nunca <2.5°), separación ≥1° / 12 mm; toque directo 0.42–0.46 m, ray/lectura 1–2 m, **evitar la franja 0.5–0.8 m**; panel principal 1.25–1.75 m. PICO OS 6 fija 56×56 dp de hotspot; Meta 48 dp/22 mm; Apple 60 pt y centros ≥60 pt. Android XR: centro a 1.75 m y 5° por debajo de la línea de ojos, contenido en ~41° de FOV. Nuestro hitbox debe cumplir el ángulo (no solo el píxel).
- **Profundidad y confort visual:** mantener la UI interactiva en una **banda de Z estrecha**; el conflicto vergencia-acomodación es omnipresente (~80 % de fijaciones en VR según ARVO JOV 2022) y el contenido cerca del borde o detrás de la pantalla es más incómodo ("zone of comfort"); evitar saltos de profundidad y animaciones Z frecuentes; en ventanas Planar, el 3D debe quedar a la profundidad del plano; evitar geometría por encima de 0.9 m a <1.5 m de la persona.
- **Ergonomía de input:** manos sin háptica → **feedback visual + sonoro en commit/grab/drop/error**; hover silencioso salvo énfasis; botones con recorrido ~7 mm; poke solo índice; long-press ~0.5 s con cooldown; evitar gorilla arm (ráfagas cortas, controles debajo de la línea de ojos, alternativa indirecta para acciones frecuentes); no exigir >45° de giro de cabeza sostenido; **Midas touch**: densidad + temblor = clics accidentales, separar y agrandar targets; pinch índice-pulgar es el más preciso; **no mezclar gaze + raycast** en el mismo target.
- **Movimiento y seguridad vestibular:** `<300 ms` feedback, `300–800 ms` transiciones grandes, Z mínimo, periferia sutil, no mover cámara, no rotar mundo, fade en vez de desplazamientos lineales grandes, reduced motion; transición Shared↔Full con expectativa y salida clara.
- **Notificaciones/estado:** los estudios de notificaciones en VR muestran que **ubicación, tarea y entorno** cambian la interrupción; con tareas absorbentes conviene **ícono periférico + contador** y dejar el contenido completo para pausas (Hsieh et al., CHI 2020); combinar audio+visual rinde mejor que un solo canal (NotifiVR), sin reutilizar la vibración del juego para avisos. PICO propone **Snack** (4 s, máx. 480 dp, no roba foco) y **Coach Mark** (uno por vez, no bloqueante); para tareas largas del agente: estado + progreso + cancelar en vez de spinner eterno.
- **Agentes IA espaciales:** la evidencia en asistentes/avatares XR apunta a **miniatura antes que humano tamaño real** (CHI 2019, menor uncanny); **visibilidad on-demand** y opacidad ajustable porque la presencia permanente se percibe como clutter/vigilancia (DIS 2026); **señalización multimodal** (giro de cabeza del agente + discos pulsantes bajo objetos referidos) redujo errores ~30 % y aumentó confianza (CHI 2025); estado explícito (`idle/listening/processing/expressing`); **entrada/salida plausible** (fundido/materialización) en vez de teletransporte (IEEE TVCG 2025); TTS/STT con confirmación visual <400 ms, "trabajando" >1 s, progreso/cancelar >10 s; el orbe debe acercarse cuando necesita atención (proxemia) sin invadir el FOV, y las propuestas deben ser tarjetas accionables (no solo texto).
- **Audio:** espacializar la fuente (orbe, snap, drop zone, error), mantener hover en silencio, sonidos de operación 0.5–1.5 s, notificaciones 2–3.5 s, default 50 %, sin saturar; tener en cuenta la confusión frontal-trasera y entre fuentes cercanas (UIST 2024); head tracking necesario para anclar audio al mundo; en entornos silenciosos un ambiente suave reduce soledad (PICO design guidelines).
- **Passthrough/MR:** la legibilidad de texto sobre passthrough exige mayor tamaño/peso/contraste, overlay suave o blur; evitar fondos opacos que tapen el mundo real (PXRC); adaptar materiales a luz ambiente (Cloud Crystal como principio); anclar contenido a superficies reales cuando deba "vivir" en el entorno.
- **Accesibilidad:** no depender solo del color para hover/estado; soportar sentado/de pie/semirreclinado; acciones con una mano/voz (no exigir dos manos); ofrecer reduced motion; subtítulos/captions para audio/voz (~1 m o mitad de distancia del contenido lejano, en ~40° FOV, movibles; Meta/W3C XAUR); targets amplios; vocabulario de gestos reducido y con coach marks; compatibilidad con controladores/teclado para quien no use manos; dwell configurable con confirmación.

### 5.4 Qué NO copiar de otros sistemas

- **Gaze-first sin eye tracking:** copiar la comodidad de visionOS/Horizon OS/OS 6 sin el hardware subyacente produce frustración; en PICO 4 Ultra el rayo de mano/controlador es la modalidad principal.
- **Gaze + raycast simultáneos:** dos modos de puntería compiten y confunden (Meta); definir un solo árbitro por mano/controlador.
- **Ornaments/docks saturados:** visionOS/Android XR recomiendan **pocos** orbiters/ornaments; no agregar una segunda fila de controles alrededor de cada panel. Tampoco abrir ventanas nuevas por defecto (clutter/navegación confusa, Apple).
- **Hover que reordena botones (progressive disclosure):** Meta documenta que el layout móvil bajo el dedo causa taps accidentales; en PICO tampoco hay hover por mirada del sistema en Ultra, así que el hover debe ser visual y estable.
- **Menús anclados a la muñeca en movimiento / scrollbars 2D tradicionales:** la mano activa se mueve y la otra falla al tocar; el pinch-drag de scrollbars es difícil y la gente intenta swipe con índice (Meta).
- **Ventanas gigantes / opacas / VR full-screen:** contradicen PXRC y la guía de FOV; tampoco copiar el tamaño de ventanas de visionOS (2 m) sin adaptar a 105° FOV/20.6 PPD y a la distancia de nuestra UI; evitar anclar UI a la cabeza y texto con profundidad/relieve excesivo (Apple).
- **Auto-carrusel y movimiento continuo periférico:** PageControl/Apple/Meta lo desaconsejan sin control del usuario; mareo y distracción en periferia.
- **Notificaciones en el centro del FOV durante una tarea, o que reutilicen la vibración del juego:** rompen presencia y generan ambigüedad de canal (Hsieh 2020; NotifiVR).
- **Asistente visible permanentemente o sin estado/cancelación:** la presencia constante se percibe como clutter/vigilancia (DIS 2026); un orbe que solo cambia de color o un chat oculto no alcanza; piden visibilidad de estado, turnos cortos y control. **Voz siempre-escuchando sin indicador:** requiere consentimiento, indicador claro y opción de apagar; no copiar "Live mode" sin privacidad.
- **Depender de una sola modalidad (solo audio o solo visual):** excluye sordera, baja visión o entornos ruidosos (Meta accesibilidad, W3C XAUR).

### 5.5 Backlog de oportunidades externas por superficie (resumen; detalle en §6 y §7)

| Superficie | Oportunidad inspirada en patrones/evidencia | Impacto | Esfuerzo | Riesgo |
|---|---|---|---|---|
| Dock/Launcher | Launcher tipo grid/toolbar con 1 acción primaria + overflow; targets ≥3°/56 dp; escala mínima limitada | Alto | Bajo-Medio | Bajo |
| Carrusel | Navegación por página (PageControl/swipe) + foco central, sin rotación continua; snap suave | Alto | Medio | Medio (confort) |
| Paneles/ventanas | Chrome de sistema mínimo + Tool Bar inferior + Augment ≤32 dp + Sheet/Alert con dim | Alto | Medio | Bajo |
| Orbe/agente | Estados multimodales + proxemia + propuestas accionables + audio espacial | Alto | Medio | Medio |
| Agent Studio/Side Chat | Side Navigation 316 dp, composer con Send/Stop excluyentes, selector de modelo en Sheet, Snack de estado | Medio-Alto | Medio | Bajo |
| Mapas/dioramas | Volumetric 960³ dp, facing al usuario, augmentos de acciones ≤32 dp, poke-momentum | Medio | Medio | Bajo |
| Archivos/Terminal | Listas con divisores, Title Bar con More, Snack para feedback, toolbar contextual | Medio | Bajo | Bajo |
| Sistema/notificaciones | Snack no bloqueante 4 s, Coach Marks de gestos, Panel de estado del agente | Medio | Bajo | Bajo |
| Accesibilidad | Reduced motion, subtítulos, estados no dependientes del color, posturas | Medio | Bajo-Medio | Bajo |

**Backlog completo del informe 03 (18 oportunidades, priorizadas por impacto/esfuerzo):** #8 feedback audiovisual por gesto, #10 estados visibles del orbe, #11 visibilidad on-demand/opacidad ajustable, #15 notificaciones periféricas agrupadas con contador y #17 visor de archivos/terminal grande y legible son los **quick wins** (alto impacto/bajo esfuerzo); las apuestas de diferenciación son #3 carrusel curvo a Z constante con snap (5–7 ítems), #9–#12 orbe-agente pequeño (~10–20 cm, ~1.5 m, dentro de 30° del frente) con señalización espacial y #14 Side Chat lateral legible (texto ≥0.6–0.7°) sin tapar el centro. Otras: barra de control contextual por ventana (#1), dock lanzador+estado colapsable en mitad inferior (#2), modo mazo/stack (#4), anclaje a superficies + recentrado (#5), menú de palma con umbral por altura/pose (#6), selección remota/directa sin mezclar en el mismo target (#7), dioramas/mapas anclados a mesa (#16), modo accesible (#18).

---

## 6. Aplicabilidad a Spatial Workspace, superficie por superficie

| Superficie / componente | Qué dice PICO (verificado) | Estado actual (indicios de código/docs) | Acción recomendada | Prioridad |
|---|---|---|---|---|
| **Ventanas / `SpatialPanel3D`** | Planar 1280×720×640 dp default, 320×180 mín, 2700×1800 máx, 1.75 m inicial, escalado dinámico; contenido 3D ≤640 dp y cerca del plano; toolbars/ornamentos de sistema. | Paneles ~0.94×0.58 m a ~1.25 m; 16–17 controles en PDF/Web/Mapa; 3 cierres; semáforo minimizar no-op; `ui-chrome-minimal.md` ya diagnosticó duplicación. | Adoptar límites/valores PICO como tokens; chrome mínimo (GrabBar + CloseOrb) + toolbar inferior + menú overflow; eliminar duplicados; revisar distancia inicial (1.75 m) y escala angular; tests de FOV. | **P0** |
| **Launcher / dock / `LauncherVolume`** | Hotspot 56 dp; toolbar/barra abajo; jerarquía por profundidad y foco; FOV central ±33.5°/±20°. | Tiles 0.228×0.072 m, 3 columnas, posición y≈1.24 m, z≈−1.18 m; labels 46 px (≈1.2° a 1.18 m) y status 28 px; botón Advanced. | Medir tamaño angular/colisión real (altura tile ≈3.5°); subir hit area si hace falta; alinear al cono central; separar acciones primarias de avanzadas; considerar Tool Bar/Launcher basado en PICO Spatial UI. | **P0/P1** |
| **Carrusel 3D (`DocumentCarousel3D`)** | Evitar movimiento rápido en periferia; targets estables; navegación por swipe/página; radios de confort; fade en transiciones grandes. | Radio 0.42 m, paso 0.38 rad, cartas 0.19×0.24 m, lerps `delta*7/8`; navegación con chevrons + grab bar; cerca del rostro (0.42 m) puede fatigar lectura. | Revisar distancia/radio angular y velocidad; hacer opcional el auto-movimiento; navegación por página/gestos; transiciones con fade/springs cortos; probar confort (SSQ) y legibilidad a ángulos laterales. | **P1** |
| **Orbe / agente (`ThinkingOrb`)** | Feedback auditivo espacial; hover sin sonido salvo énfasis; estados claros; VUI multimodal; no depender de mirada; contenido de estado no intrusivo. | Orbe con 9 estados, radio 0.14 m, grab bar, burbuja de respuesta; audio espacial player; `MAX_TILT_RAD=0.65`; interacción a 0.75 m. | Unificar estados visuales/hover/pressed con contrato PICO; audio solo en acciones significativas; revisar tilt/rotaciones grandes; usar Snack/Coach Mark para estados del agente. | **P1** |
| **Manos / menús de palma (`HandPalmMenu3D`, `HandGaugeMenu3D`)** | Sistema PICO: palma + pinch = Home (OS 6); no replicar gestos; app debe pausar/estático durante gesto de sistema; hover/tap/long-press/drag/scale/rotate consistentes. | Menús por palma abierta izq./der. con detección de tap de índice opuesto y pinch indirecto; ya existe `InteractionKind` en docs previas. | **P0:** probar conflicto palma vs gesto PICO en PICO 4 Ultra; si hay conflicto, cambiar invocación o exigir tap+hold; pausar interacción al activarse gesto de sistema; documentar gramática de gestos. | **P0** |
| **Voz / Agent Studio / Side Chat** | Prioridad a métodos consistentes; toolbars/menús; tipografía ≥12 sp; botones primarios únicos; Snack no intrusivo; sonido 50 %. | Agent Studio con sidebar, header, composer (modelo/dictar/enviar/detener siempre visibles), columna de superficies; fuentes 14–18 px; muchos botones persistentes. | Convertir acciones secundarias en menú overflow/Side Navigation; Send/Stop excluyentes; Sheet para selector de modelo; usar Snack para estados; auditar alturas ≥56 dp y fuente mínima. | **P1** |
| **Archivos / Terminal / Diff / Web / Mapa** | Title Bar con acciones en "More"; toolbar inferior +16 dp; listas con divisores; PDF/Web deberían mostrar solo controles relevantes; contraste sobre fondos variables. | Web/PDF ~16–17 controles; Mapa 15–16; Terminal 9; Archivos 5; Diff 3; `SpatialWebPanel3D` usa 38–40 px en compacto. | Reducir a chrome de sistema (2) + toolbar contextual; ocultar filas no relevantes por modo; botones ≥56 dp/48 px con hit area; deshabilitar atrás/adelante cuando no aplica; tooltips en iconos. | **P0/P1** |
| **Volúmenes 3D / mapas / dioramas** | Volumetric 960³ dp default, límites 320³–2700³, facing al usuario, margen de seguridad, no interactivos detrás de otros, base panel opcional. | `SpatialVolume3D`, `SpatialMapDiorama`, `IdeaGraph3D`, `SpatialVolumeRoot`; poke con momentum (ya trabajado en research 2026). | Aplicar límites de tamaño/facing/margen; integrar con `InteractionKind` (pinch mueve, poke rota con momentum al soltar); colocar augmentos ≤32 dp; validar oclusión y profundidad. | **P1** |
| **Tipografía / color / materiales** | Escala sp oficial, mínimo 12 sp, line-height 125 % / 150–175 %, contraste adaptativo, PICO Sans, Cloud Crystal; evitar bloques muy saturados sobre oscuro; efectos ≤30 cm en MR. | `VisionOSTheme`: fondo obsidiana/plum, acento rojo `#FF3048`, texto `#F2F0F5`, bordes 0.14, radios 22–28, piso body 18 px; excepciones con 11–16 px; tokens antiguos visionOS y Aeri conviven. | Token store único: tipografía PICO-like (12/14/16/20/24/32/40), radios, spacing, alturas; auditar contraste en passthrough claro/oscuro; suavizar acentos saturados en dark; añadir variante de vidrio adaptativo (luz ambiente) para futuro Cloud Crystal. | **P0/P1** |
| **Motion/confort** | `<300 ms` feedback, `300–800 ms` grandes, Z mínimo, periferia sutil, sin mover cámara ni rotar mundo, fade en vez de desplazamientos grandes, anti mareo vestibular. | `visionos_motion.gd`, lerps manuales, springs, orb/carrusel animados; falta inventario de duraciones/easings y `reduced motion`. | Definir tokens de motion PICO; revisar camera recenter y rotaciones de mundo; agregar opción "reducir movimiento"; test SSQ/mareo; animaciones de borde periférico muy sutiles. | **P0** |
| **Rendimiento/legibilidad** | 90 Hz máximo, PPD 20.6/22.5, render 1920²; PICO recomienda 90 Hz para confort y en su launcher usa 72 Hz alineado al VST; Performance Tuner; Adaptive Resolution 0.7–1.26; UI ≤15/30 draw calls orientativo. | `PICO-RENDIMIENTO-DIAGNOSTICO-2026-12-22.md`: launcher PICO a 72 Hz, nuestro build pide **72 Hz** por OpenXR; se implementó render on-demand (pulso 10 Hz), MSAA 2D off, ocultar viewports y broad-phase de raycasts; quedan pendientes métricas en visor con el visor puesto. | Medir con Performance Tuner/telemetría en visor; comparar 72 vs 90 Hz con carga real; mantener render on-demand y evitar vidrio/blur en muchos paneles; validar presupuesto de frame (13.9 ms a 72 Hz / 11.1 ms a 90 Hz). | **P1** |
| **Distribución PXRC** | MR Safeguard (passthrough, translúcido a >1 m), sonido 50 %, iconos layered, input controller, no oclusión súbita. | App en Shared/MR con passthrough; `SpatialSafetyGate`/modos; falta checklist PXRC explícito. | Correr checklist PXRC oficial sobre build; implementar translucidez >1 m o justificar excepción; default volumen 50 %; iconos layered; revisar saturación en escenas oscuras. | **P0** |
| **Roadmap OS 6 / Space Pro** | Shared Space, Cloud Crystal, gaze-pinch, PICO Spatial SDK/UI, WebSpatial, PICO CLI/Emulator, 2027 global. | App Godot/OpenXR Full Space; sin abstracción de espacio/port. | No pivotar ahora; documentar arquitectura de port (interfaz `SpaceState`/`InteractionKind`/tokens); experimentar con PICO Emulator/PICO CLI; evaluar WebSpatial o PICO SDK para un compañero Shared Space en 2027. | **P2** |

### 6.1 Estimaciones geométricas propias (para verificar en visor)

Cálculos a partir de constantes del código actual (`godot-spatial-workspace/scripts/...`) y reglas PICO; **son estimaciones para priorizar la medición, no resultados de test**:

| Elemento | Constantes actuales | Ángulo subtendido estimado | Contraste con PICO |
|---|---|---|---|
| `SpatialPanel3D` | 0.94×0.58 m; distancia inicial ~1.25 m (`_drag_start_view_distance`) | ≈**41.2° H × 26.1° V** a 1.25 m; ≈30.1°×18.8° a 1.75 m | Cabe en FOV central (±33.5° H / ±20° V) a 1.25 m; PICO sugiere arranque a 1.75 m para reducir fatiga ocular. Validar distancia de confort en sesiones largas. |
| `LauncherVolume` | Tiles 0.228×0.072 m; grid 3 cols + gaps = 0.712 m; posición y=1.24, z=−1.18 m; `MIN_SCALE=0.55` | Tile ≈**11.0° × 3.5°** a 1.18 m; grid ≈33.6° H (±16.8°); a escala mínima 0.55 → tile ≈6.0°×1.93° | En escala 1 el tile supera el mínimo angular (2.5–3°) pero a 0.55 cae por debajo; el hit area de 56 dp también se reduce. Limitar escala mínima o agrandar el hit area. |
| `DocumentCarousel3D` | Radio 0.42 m; cartas 0.19×0.24 m; paso 0.38 rad (21.8°); lerp `delta*7/8` | Carta frontal ≈**25.5° H × 31.9° V** a 0.42 m; cartas a ±1 paso quedan a ±21.8°, a ±2 pasos ±43.6° | Altura dentro de ±20° semi-ángulo si está centrada, pero a 0.42 m es lectura near-field (fatiga de vergencia/acomodación); cartas laterales salen del cono central. Evaluar radio/distancia y velocidad de giro; el paso 21.8° es amplio. |
| `CloseOrb` / GrabBar | Visual 30 mm (radio 0.015 m); colisión 55×55×40 mm; barra 0.24 m | Colisión 55 mm ≈ **55 dp**, prácticamente el **56 dp** oficial | Buena alineación con el hotspot PICO; documentar que el visual pequeño (30 mm) se compensa con collider de 55 mm. |
| Botones compactos Web/PDF | 38–40 px en modo compacto; 48–56 px normal; `WINDOW_CONTROLS_BUTTON=56` | 38–40 dp < 56 dp (hotspot oficial) | Auditar/agrandar hit area en modo compacto; mantener 56 px para controles de sistema. |
| Fondo/Tipografía | `VisionOSTheme` body floor 18 px; 136 overrides de font size (96 <18 px, 3 <12 px) | 12 sp mínimo PICO ≈ 12 mm a 1 m (≈0.69°) | Solo 3 overrides quedan por debajo del mínimo 12 sp (10/11 px); los 93 de 12–17 px cumplen PICO pero rompen el piso 18 del theme. Unificar token store. |

### 6.2 Auditoría automática de tokens de UI (código actual, solo lectura)

Escaneo de `godot-spatial-workspace/scripts/{ui,workspace,xr,ai}/*.gd` buscando `add_theme_font_size_override(...)` y `custom_minimum_size`:

- **136 overrides de tamaño de fuente**; **96 <18 px**; **3 <12 px** (los tres casos que incumplen el mínimo PICO de 12 sp): `ui/spatial_ui_renderer_2d.gd:594` (tag 10), `ui/spatial_web_panel_3d.gd:502` (badge 11/12), `ui/spatial_web_panel_3d.gd:519` (hint 11).
- Archivos con más overrides: `spatial_ui_renderer_2d.gd` (23), `sensor_lab_panel_3d.gd` (15), `agent_studio_window.gd` (14), `spotlight_window_3d.gd` (14), `spatial_quick_look.gd` (13), `spatial_web_panel_3d.gd` (11), `context_chrome.gd` (8), `spatial_terminal_window.gd` (5).
- Distribución 12–17 px: abundante en `spatial_ui_renderer_2d.gd`, `transcript_panel.gd`, `spatial_web_panel_3d.gd`, `context_chrome.gd`, `spotlight_window_3d.gd`, `agent_studio_window.gd`. Cumplen el mínimo PICO pero evidencian que el piso `BODY_FONT_MID_PX=18` de `VisionOSTheme` no se aplica de forma global.
- `WINDOW_CONTROLS_BUTTON = 56 px` en `SpatialPanel3D` coincide con el hotspot PICO de 56 dp; `window_controls.gd` tiene default 44 px (se sobreescribe a 56 en paneles). Revisar los controles que queden en 44 px.

**Conclusión de auditoría:** no hay un desastre de accesibilidad tipográfica (solo 3 excepciones <12 sp), pero sí **falta de sistema**: demasiados overrides puntuales que hacen difícil garantizar consistencia responsive/angular. Tokenizar escala y alturas es el P0 de diseño.

---

## 7. Backlog priorizado (propuesta)

### P0 - Alto valor y bajo riesgo (validar en visor)

1. **Auditoría de ergonomía y chrome con números PICO**: generar un test/escena de medición que calcule ángulo subtendido de ventanas, launcher, carrusel, orbe y targets; marcar los que caen fuera de FOV central o por debajo de 56 dp/3° de hit area; corregir las 3 excepciones tipográficas <12 sp, excepciones 12–17 px vs piso 18 del theme y botones compactos <48–56 px.
2. **Flujo de ventanas minimalista**: consolidar chrome en GrabBar + CloseOrb + **una** Tool Bar inferior (+16 dp) + menú overflow; eliminar cierres duplicados y el minimize no-op; ocultar controles Web/PDF irrelevantes en modo PDF; títulos con máximo 2 acciones. (Alineado con `reports/ui-chrome-minimal.md` y con el backlog #1 de 03.)
3. **Conflicto gesto de palma**: probar en PICO 4 Ultra `HandPalmMenu3D`/`HandGaugeMenu3D` mirando la palma y pinchando como usuario; si el sistema lo intercepta, rediseñar invocación (p. ej. umbral por altura de hombro/pose deliberada, como reporta Laan Labs en Space Pro) y pausar la app cuando se active gesto de sistema.
4. **Motion spec y seguridad vestibular**: tokenizar duraciones/easings PICO (`<300 ms`/`300–800 ms`), fades para cambios grandes, prohibir movimiento de cámara/rotación de mundo, bajar movimiento periférico (carrusel/orbe/BorderBeam) y agregar toggle de movimiento reducido; test SSQ. Sacar el carrusel de lectura near-field (0.42 m) o limitar su tiempo de foco.
5. **Checklist PXRC/MR Safeguard**: passthrough siempre activo; escena translúcida si el usuario se desplaza >1 m (o justificación medida); volumen default 50 %; iconos layered; sin saturados en fondo oscuro; botón menú/controlador; textos de gestos recomendados.
6. **Tokens tipográficos y de componente**: unificar escala (mín. 12 sp; body 14/16; títulos 20/24/32/40), line-heights 125 %/150–175 %, radios, spacing y alturas de control; eliminar valores inline en ventanas UI; validar altura angular (base ≥0.6–0.7°, títulos ≥1.2°) en PICO 4 Ultra.
7. **Quick wins del orbe y notificaciones (03: #8, #10, #11, #15)**: estados visibles (idle/escuchando/procesando/expresando), visibilidad on-demand y opacidad ajustable del agente, feedback audiovisual obligatorio en cada gesto, notificaciones periféricas agrupadas con contador (sin tapar el centro del FOV), Snack de 4 s y señalización espacial (discos pulsantes/mirada del agente al target).

### P1 - Medio plazo (cuando P0 esté estable)

8. **Rediseño de launcher/dock como componente PICO-like**: launcher/dock colapsable en la mitad inferior (lanzador + estado, no contenedor permanente), sidebar/side navigation para Agent Studio (316 dp), toolbar contextual por ventana, menús de overflow, Snack (4 s) para estados, Sheet (+32 dp Z, dim) para Ajustes/modelo, Dialog Alert (+64 dp Z) para acciones destructivas; carrusel curvo a Z constante con snap y 5–7 ítems (03: #2–#4).
9. **Patterns de interacción y feedback unificados**: aplicar contrato hover/pressed/disabled/warning, hover sin sonido salvo énfasis, audio espacial 0.5–1.5 s (fuente en el punto tocado, cuidado con confusión frontal-trasera), confirmación de gestos con coach marks uno a la vez, sin scrollbars 2D tradicionales.
10. **Side Chat / Agent Studio legibles**: panel lateral a Z constante sin tapar el centro, texto ≥0.6–0.7° (~18–22 mm a 1.75 m), subtítulos movibles; estados de tarea del agente con progreso y cancelar (>1 s "trabajando", >10 s %/cancelar).
11. **Adaptación a luz/entorno (Cloud Crystal-like)**: shader/overlay que adapte opacidad/contraste al passthrough (claro/oscuro) y reduzca el acento rojo intenso sobre escenas oscuras; probar en entornos reales; efectos MR pequeños (≤30 cm).
12. **Rendimiento UI**: completar la medición en visor con telemetría/Performance Tuner (72 vs 90 Hz, draw calls, FPS, frame time) sobre la base del diagnóstico 2026-12-22 (render on-demand, MSAA 2D off, broad-phase); limitar paneles vidrio/blur simultáneos (las reseñas de Space Pro reportan aviso de render con 4–5 ventanas); evaluar `Adaptive Resolution`/`Balanced` y refresco selectivo de viewports.
13. **Validación con usuarios en PICO 4 Ultra**: métricas de tiempo a primera acción, activaciones accidentales, legibilidad (test de lectura y altura angular), SSQ, NASA-TLX corto, y checklist de gestos; usar `pico-xr-testing`/`gesture_lab`.
14. **Capability gating y matriz por dispositivo**: interfaz `capability_provider` que declare qué hay en cada visor (eye/face/body tracking, anchors, mesh, passthrough, teclado) y degrade con fallbacks (ray/controller/hand joints), con PICO 4 Ultra como objetivo y PICO 4 Pro/Enterprise/Space Pro como variantes.
15. **Estudio de patrones de samples oficiales**: revisar `PICO-Spatial-SDK-Sample-SpatialUI` (window management, navegación) y `WelcomeSpace`/`SpatialMesh`/`SpatialAudio` como referencia de UX y adaptar solo los patrones (no el código Kotlin/Unity) a nuestras clases Godot; sumar teclado físico visible (keyboard passthrough) si el runtime Godot lo permite; probar modo mazo/stack y anclaje a superficies con recentrado rápido (03: #4, #5).

### P2 - Exploratorio / 2027

16. **Puente OS 6/Space Pro**: mantener `SpaceState` (Shared/Full) e `InteractionKind` en código; explorar PICO Emulator/PICO CLI; evaluar un companion Shared Space con PICO Spatial SDK/WebSpatial de cara a 2027, sin migrar la app Godot; si llega el Space Pro con eye tracking, agregar gaze-pinch como capa opcional con fallback.
17. **Body/objetos y accesibilidad ampliada**: PICO Motion Tracker para avatares/presencia del agente, solo si aporta a la UX (no core); modo accesible con una mano, voz, dwell configurable, subtítulos y reflow (W3C XAUR, Material XR).
18. **Distribución**: PICO Store (20 países consumer; Enterprise para EE.UU./MDM); Vibe Lab para experimentos; revisar requisitos regionales.

---

## 8. Qué NO copiar / trampas

- **Gaze-pinch como input principal** en PICO 4 Ultra: no hay eye tracking; diseñar para mano/controlador/teclado.
- **Shared Space multi-app / PICO Spatial SDK Kotlin** como base de la app actual: solo OS 6/Space Pro; Godot/OpenXR hoy es Full Space.
- **Chrome de sistema duplicado**: si en el futuro se porta a OS 6 WindowContainer, el sistema ya provee cerrar/minimizar/redimensionar; replicarlos dentro de la app es ruido y contradice "Avoid creating custom window UI".
- **Paneles opacos gigantes que tapan el passthrough**: PXRC MR Safeguard exige passthrough visible; evitar bloques oscuros persistentes que ocupen FOV.
- **Animaciones de cámara/recenter, rotación del mundo, movimiento continuo de objetos grandes/periféricos, animaciones Z frecuentes**: mareo y fatiga ocular.
- **Sonido automático en hover** y sonidos largos/fuertes para acciones de utilidad.
- **Reutilizar la palma como gesto de app sin verificar conflicto**: PICO OS 6 reserva palma+pinza para Home y pide pausar contenido.
- **Toolbars con muchos botones siempre visibles** o múltiples acciones primarias: PICO pide 1–2 destacadas, consistencia de tipos, overflow y tooltips.
- **Menús anclados a la muñeca en movimiento, scrollbars 2D tradicionales, gaze+raycast simultáneos**: fricción documentada por Meta; usar swipe/scroll directo y un solo árbitro de puntería.
- **Agente IA visible permanentemente, notificaciones en el centro del FOV o de una sola modalidad**: clutter/vigilancia (DIS 2026), interrupción de tarea (Hsieh 2020) y exclusión de usuarios (Meta/W3C); preferir on-demand, periferia y audio+visual.

---

## 9. Plan de validación en PICO 4 Ultra (concreto)

1. **Test de FOV y tamaño**: en la escena real, medir ángulo subtendido de paneles, launcher, carrusel y orbe; capturar screenshot con overlay de líneas ±33.5°/±20° y máx. ±42°/±22.5°.
2. **Test de legibilidad**: muestra de Body/Label/Title/Display en tamaños candidatos (12/14/16/20/24/32/40 px), sobre vidrio oscuro y passthrough claro/oscuro; pedir lectura en voz alta y medir errores/tiempo; comparar contraste.
3. **Test de input**: pinza directa, poke, hand ray, controlador, mirada+pinza no disponible; medir activaciones accidentales y fatiga; verificar conflicto de palma con gesto de sistema; confirmar que el contenido se pausa durante gesto de sistema.
4. **Test de motion**: transiciones de apertura/cierre de panel, cambio de foco, recenter, carrusel; medir SSQ antes/después y preferencia con/sin reduced motion; revisar periferia.
5. **Test PXRC/MR Safeguard**: caminar >1 m con escena abierta y verificar translucidez/restauración; passthrough siempre visible; volumen default 50 %; botón APP.
6. **Test de rendimiento**: FPS estable 72 Hz (piso PXRC) y evaluar si se sostiene 90 Hz objetivo; draw calls, GPU/CPU frames con Performance Tuner/telemetría; pruebas con 1/3/6 paneles y con carrusel/orbe activos.

---

## 10. Incertidumbres y límites

- **PICO OS 6 solo Space Pro / 2027 global**: la FAQ oficial de PICO confirma que PICO OS 6 solo corre en PICO Space Pro y el PICO Emulator, y que los dispositivos anteriores (incluido PICO 4 Ultra) solo corren PICO OS 5. El lanzamiento en China fue el 2 dic 2026 y la disponibilidad global está anunciada para 2027 [prensa/secundario]. Verificar comunicados antes de planificar migraciones.
- **Godot + OS 6 Shared Space**: la home oficial dice que Godot soporta PICO vía OpenXR; no hay confirmación de soporte Shared Space/Stage para Godot (sí Unity/Unreal en camino). Asumir Full Space en Godot hasta documentación oficial.
- **Eye tracking en PICO 4 Ultra**: specs oficiales no lo listan; existe en PICO 4 Pro/Enterprise/Space Pro. Cualquier funcionalidad de mirada debe gatearse por capacidad.
- **Algunos datos de lineup/OS** provienen de prensa/wikis (PICO Space Pro specs/precios, versiones 5.15, roadmap): marcados como **[secundario]**; no usar como contrato de API.
- **Diseño PICO OS 6 vs OS 5**: las guías oficiales de `spatial-design` describen OS 6 (Cloud Crystal, gaze-pinch, WindowContainer); trasladamos solo los principios y métricas que no dependen de APIs OS 6. Validar en visor PICO 4 Ultra.
- **Privacidad**: toda la investigación de los subagentes fue con fuentes públicas; no se expuso código ni datos del workspace.

---

## 11. Trazabilidad de fuentes

- **Informes de subagentes:** [01-pico-plataforma-lineup-ux-oficial.md](01-pico-plataforma-lineup-ux-oficial.md), [02-pico-sdk-interaccion-ui-tecnico.md](02-pico-sdk-interaccion-ui-tecnico.md), [03-ux-xr-patterns-apps-store-competencia.md](03-ux-xr-patterns-apps-store-competencia.md).
- **Checklist accionable:** [checklist-uiux-pico.md](checklist-uiux-pico.md) (67 ítems con valores oficiales PICO para ir marcando en implementación/QA).
- **Paquete context-without-pretext:** `pico-ux-research@local` (contiene esta síntesis + informes + `fuentes/`). Consultar con `context query pico-ux-research@local "<tema>"` o MCP `context.get_docs`.
- **Documentación oficial PICO Design (47 md):** `fuentes/pico-design-md/` — índices en `developer.picoxr.com/llmstxt/document/spatial/en/llms.txt` (corpus 6.3, consultado 22 dic 2026). Archivos clave: `spatial-design_pico-design-guidelines.md`, `spatial-design_foundation_window.md`, `spatial-design_foundation_unit.md`, `spatial-design_foundation_typesetting.md`, `spatial-design_foundation_animation-effects.md`, `spatial-design_foundation_sound.md`, `spatial-design_input-and-interaction_*.md`, `spatial-design_foundation_component_*.md`, `spatial-design_space-status.md`, `spatial-design_security-protection.md`, `spatial-design_art-and-design_*.md`, `spatial-sdk_*.md`, `spatial-ui_*.md`.
- **Otras fuentes oficiales:** `fuentes/dev-picoxr-home.md`, `dev-picoxr-spatial-design-window.md`, `dev-picoxr-spatial-design-motion-effect.md`, `dev-picoxr-blog-3d-interaction-paradigm.md`, `dev-picoxr-blog-next-gen-spatial-apps.md`, `dev-picoxr-hover-effect-guide.md`, `dev-picoxr-design-guidelines.md`, `dev-picoxr-os6-overview.md`, `dev-picoxr-os6-dev.md`, `dev-picoxr-spatial-ui.md`, `dev-picoxr-app-review-overview.md`, `dev-picoxr-security-protection.md`, `dev-picoxr-faq-os6-swan.md` (FAQ oficial OS 6/Space Pro), `dev-picoxr-xr-devices.md` (dispositivos PICO).
- **URLs oficiales verificadas:** `https://www.picoxr.com/global/products/pico4-ultra/specs`, `https://www.picoxr.com/global/software/pico-os`, `https://developer.picoxr.com/`, `https://developer.picoxr.com/document/spatial-design/`, `https://developer.picoxr.com/document/distribute/app-review-overview/`.

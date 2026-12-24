# PICO: plataforma, lineup de dispositivos, PICO OS y guías oficiales de UX/UI (investigación a 22 dic 2026)

**Alcance:** fuentes públicas de internet (sitios oficiales PICO, developer docs, press releases, prensa especializada). No se leyeron archivos locales del proyecto.  
**Fecha de consulta de las fuentes:** 22 de diciembre de 2026 (salvo que se indique otra).  
**Objetivo:** servir de base para diseñar la UI/UX de "Spatial Workspace" (app de espacio de trabajo espacial en Godot 4 + OpenXR) sobre **PICO 4 Ultra**.

---

## 1. Resumen ejecutivo (10 bullets)

- **PICO 4 Ultra** (lanzado sep 2024) es el visor consumer actual de PICO fuera de China: Snapdragon XR2 Gen 2, 12 GB RAM, 256 GB, doble pantalla 2160×2160 por ojo, 90 Hz, 105° FOV, pancake, Wi-Fi 7, 4 cámaras de tracking + 2 cámaras color 32 MP + iToF; **no tiene eye tracking ni face tracking** (esos están en PICO 4 Pro/Enterprise). Fuente: https://www.picoxr.com/global/products/pico4-ultra/specs
- **No se vende en EE.UU.**; mercados consumer: 20 países (Europa + APAC + China); PICO 4 Ultra Enterprise sí se vende global (incl. Norteamérica) para negocio. Fuente: https://roadtovr.com/pico-4-ultra-quest-3s-release-europe-asia/
- **PICO OS 5.14.4.U** (ago 2025) es la última versión documentada para PICO 4 Ultra; añade Travel Mode, tracking mejorado, hasta 5 Motion Trackers, anchors ligados a cuenta. Existe también una serie 5.15 (requerida por SecureMR samples) no listada en la página oficial de release notes. Fuente: https://www.picoxr.com/global/software/pico-os
- **PICO OS 6** (anunciado 2 mar 2026) es una reconstrucción del OS con PICO Spatial Engine (render a nivel OS), Shared Space/Full Space, Cloud Crystal, PICO Spatial SDK (Kotlin), WebSpatial; **solo corre en PICO Space Pro (Project Swan)** y en el emulador; los dispositivos anteriores "solo pueden correr PICO OS 5". Fuente: https://www.picoxr.com/jp/about/newsroom/os6
- **PICO Space Pro / Project Swan** se lanzó en China el 2 dic 2026 con PICO OS 6; otros mercados planificados para 2027. Specs: MicroOLED ~4000 PPI, ~40 PPD promedio (>45 central), dual-chip (silicio XR propio + SoC flagship), 12 ms latencia MR. Fuente: https://vrarwiki.com/wiki/PICO_OS
- **PICO 4S no existe como producto**: fue nombre filtrado/provisional; el producto real fue PICO 4 Ultra. Fuente: https://www.uploadvr.com/pico-4-ultra-europe-apac-preorders/
- **Guía de diseño oficial** (developer.picoxr.com/document/spatial-design/) define FOV seguro: contenido core horizontal ±33.5° (máx ±42°), vertical ±20° (máx ±22.5°); ventanas Planar 1280×720×640 dp (min 320×180×640, max 2700×1800×640); Volumetric 960×960×960 dp; distancia inicial de ventana 1.75 m con escalado dinámico. Fuente: https://developer-cn.picoxr.com/en/document/spatial-design/window/
- **Interacción oficial**: gaze-pinch (mirar + pinza), interacción directa (poke/pinch), ray desde mano, controladores (ray/directo), teclado/mouse; switching automático según proximidad/dispositivo; gestos de sistema globales (palma + pinza) que no deben replicarse en apps. Fuente: YouTube "PICO OS 6 Deep Dive: Spatial App UI/UX Design" https://www.youtube.com/watch?v=5B2GBN7_8PM
- **PICO Motion Tracker**: 27 g, IMU + 12 IR, 6DoF, hasta 200 Hz, latencia ~20 ms, batería >25 h; soporta 2/3/5 trackers; tracking de cuerpo completo solo con Enterprise en WebXR/body-tracking (consumer requiere activación enterprise). Fuente: https://www.picoxr.com/global/products/pico-motion-tracker
- **Para Spatial Workspace (Godot/OpenXR)**: debe asumir que en PICO 4 Ultra **no hay eye tracking** (no gaze-pinch nativo por ojos); usar hand tracking + controladores + teclado/mouse; respetar límites de FOV/ventanas; evitar movimiento de volúmenes grandes; ventanas iniciales a 1.75 m; Shared Space vs Full Space según OpenXR. [verificado en doc oficial] vs [inferencia].

---

## 2. Lineup de dispositivos PICO a diciembre 2026

### 2.1 Tabla comparativa (resumen)

| Dispositivo | Año | Segmento | OS (oficial) | SoC | RAM/ROM | Display / refresh / FOV | Tracking / sensores clave | Disponibilidad |
|---|---|---|---|---|---|---|---|---|
| **PICO 4 Ultra** | 2024 | Consumer MR | PICO OS 5.x | Snapdragon XR2 Gen 2 | 12 GB / 256 GB | 2160×2160×2, 90 Hz, 105°, pancake | 6DoF inside-out, 4 env + 2 color 32MP + iToF; hand tracking | Europa/APAC/China (no EE.UU.) |
| **PICO 4 Ultra Enterprise** | 2024 | Empresa MR | PICO OS (Enterprise) | Snapdragon XR2 Gen 2 | 12/16 GB / 256 GB | Igual que Ultra | Igual + gestión enterprise | Global (incl. Norteamérica) |
| **PICO 4** | 2022 | Consumer VR/MR | PICO OS 5.x | Snapdragon XR2 | 8 GB / 128-256 GB | 4K (4320×2160), 72/90 Hz, 105° | 6DoF, 4 fisheye + 1 RGB; hand tracking | Varía por región |
| **PICO 4 Pro** | 2023 (China) | Consumer China | PICO OS 5.0 | Snapdragon XR2 | 8 GB / 512 GB | 4K, 72/90 Hz, 105° | Igual + eye tracking (IPD auto) + face tracking | Solo China |
| **PICO 4 Enterprise** | 2022/23 | Empresa | PICO OS (Enterprise) | Snapdragon XR2 | 8 GB / 256 GB | 4K, 72/90 Hz, 105° | Igual + eye + face tracking | EMEA/APAC/NA (business) |
| **PICO Neo3 / Link / Pro / Pro Eye** | 2021 | Empresa/Consumer (Link) | PICO OS (legacy) | Snapdragon XR2 | Varía | ~4K, 90 Hz | 6DoF; Pro Eye con eye tracking | Legacy, soporte limitado |
| **PICO G3** | 2023 | Empresa 3DoF | PICO OS (Enterprise) | Snapdragon XR2 | hasta 6 GB / 128 GB | 3664×1920, 72/90 Hz | 3DoF (sin 6DoF) | Global empresa |
| **PICO Space Pro (Project Swan)** | 2026 (China dic 2026; otros 2027) | Flagship MR | **PICO OS 6** | Dual-chip: silicio XR propio + SoC flagship | No divulgado | MicroOLED ~4000 PPI, ~40 PPD (central >45), dual 4K | MR avanzado, scene meshing, anchors | China primero; global 2027 |

Fuentes: https://developer.picoxr.com/document/discover/xr-devices/ ; https://www.picoxr.com/global/products/pico4-ultra/specs ; https://vrarwiki.com/wiki/PICO_OS ; https://www.picoxr.com/global/products/g3

### 2.2 PICO 4 Ultra — especificaciones relevantes para UI/UX (verificado)

- **Pantallas/optica:** 2× 2.56" LCD, 2160×2160 por ojo, 1200 PPI, rendering 1920×1920 por ojo, 90 Hz, pancake, **105° FOV**, PPD promedio 20.6 / central 22.5, IPD 58–72 mm ajuste seamless. Fuente: https://www.picoxr.com/global/products/pico4-ultra/specs
- **Chip/memoria:** Snapdragon XR2 Gen 2 (CPU +20%, GPU +250% vs gen anterior), 12 GB LPDDR5, 256 GB UFS 3.1. Fuente: idem.
- **Sensores MR:** 4 cámaras de tracking de entorno, **2 cámaras color 32 MP** (passthrough 8 MP procesado, 20.6 PPD, alineación MR hasta 72 Hz), **1 iToF** (distancia hasta ~3 m, 60°). Fuente: https://www.picoxr.com/uk/about/newsroom/pico-4-ultra-mixed-reality-headset
- **Conectividad:** Wi-Fi 7 (hasta >3 Gbps, latencia streaming ~5 ms en Wi-Fi 7), Bluetooth 5.3. Fuente: specs.
- **Audio:** altavoces estéreo duales, 4 micrófonos, soporte de grabación de audio espacial (OTA futura en lanzamiento). Fuente: specs + notas.
- **Batería/ergonomía:** 5700 mAh (rated) / 5770 typical, carga QC 4.0/PD 3.0 45 W; peso ~580 g (304 g frente + 276 g atrás); batería como contrapeso. Fuente: https://www.picoxr.com/about/products/pico4-ultra
- **Controladores:** ring-free, ~60 mm altura (vs 134.7 mm gen anterior), tracking IR 6DoF, haptics broadband (HyperSense). Fuente: idem.
- **Captura espacial:** video espacial hasta 2048×1536 @60 fps, 50 Mbps; audio espacial; compatibilidad con spatial videos/photos de Apple (MV-HEVC). Fuente: idem.
- **Hand tracking:** soportado y optimizado (5.14.4.U mejora estabilidad de muñeca, oclusión, consumo). Fuente: https://www.picoxr.com/global/software/pico-os
- **No tiene:** eye tracking, face tracking, IPD motorizado (PICO 4 sí tiene IPD motorizado 62–72 mm; Ultra es ajuste manual 58–72 mm) [verificado en specs; matiz: IPD motorizado se lista en PICO 4, no en Ultra].
- **Modos de rendimiento:** PICO OS 5.13.0 agregó "Performance Tuner" en Settings > Developer para ajustar por app: refresh rate, resolución (eyebuffer), CPU/GPU level, FFR. Fuente: https://community.picoxr.com/eu/post/7462947408659349509

### 2.3 PICO 4 Ultra Enterprise (diferencias clave)

- Mismo hardware base que Ultra, con **12 GB o 16 GB RAM** (+256 GB), gestión empresarial (PICO Business Suite/Device Manager), customization de Home, seguridad/compliance, y (según fuentes) soporte de **body tracking WebXR** sin activación adicional. Fuente: https://business.picoxr.com/global/pricing y https://business.picoxr.com/global/products/pico4-ultra-enterprise
- Precio MSRP: US$999 (12 GB) / US$1,199 (16 GB). Disponible global incl. Norteamérica, EMEA, APAC, Australia/NZ. Fuente: idem.
- **Implicancia:** si Spatial Workspace necesita body tracking web o gestión MDM, el target real es Enterprise, no consumer. [verificado parcialmente: body tracking solo Enterprise según NVIDIA Isaac docs: https://nvidia.github.io/IsaacCapture/main/device/body_tracking/index.html]

### 2.4 PICO 4 / Pro / Enterprise (legacy pero relevante)

- **PICO 4** (2022): Snapdragon XR2, 8 GB, 128/256 GB, LCD 4K, 72/90 Hz, 105°, Wi-Fi 6, IPD motorizado 62–72 mm, 1 RGB camera + 4 fisheye, hand tracking. Fuente: https://www.picoxr.com/global/products/pico4
- **PICO 4 Pro** (China, abr 2023): mismo hardware + **eye tracking (IPD auto) + face tracking**, 512 GB, LPDDR5. Fuente: https://vrarwiki.com/wiki/Pico_4_Pro
- **PICO 4 Enterprise**: variante business del Pro con 256 GB, eye+face tracking, vendida en EMEA/APAC/NA. Fuente: idem y https://www.picoxr.com/global/blog/vr-headset-for-business
- **PICO 4S**: no existe como producto; nombre filtrado que terminó siendo PICO 4 Ultra. Fuente: https://www.uploadvr.com/pico-4-ultra-europe-apac-preorders/

### 2.5 PICO Neo 3 / Link / Pro / Pro Eye

- Serie 2021: Snapdragon XR2, 6DoF, Pro Eye con eye tracking. Predecesor de PICO 4; soportado por Unity Integration SDK. Aún listado en OS/device docs. Fuente: https://developer.picoxr.com/document/discover/xr-devices/

### 2.6 PICO G3

- 3DoF, Snapdragon XR2, hasta 6 GB/128 GB, 3664×1920, 72/90 Hz, batería 5300 mAh, PICO OS enterprise. Para casos de kiosco/3DoF, no para Spatial Workspace (que requiere 6DoF + hand tracking). Fuente: https://www.picoxr.com/global/products/g3

### 2.7 PICO Space Pro (Project Swan) — nuevo flagship 2026

- Anunciado 2 mar 2026; lanzado en China 2 dic 2026; otros mercados 2027. Fuente: https://vrarwiki.com/wiki/PICO_OS
- Specs clave: MicroOLED ~4000 PPI, PPD promedio 40 / central >45; dual-chip (silicio XR propio con 12 ms latencia MR + SoC flagship con >2× CPU/GPU vs XR2 Gen 2); PICO OS 6. Fuente: https://www.picoxr.com/jp/about/newsroom/os6
- **Rumor/no confirmado:** peso, batería, precio global, disponibilidad exacta fuera de China, compatibilidad con PICO 4 Ultra apps. Marcar como [rumor/anecdótico] hasta docs oficiales. Fuente parcial: https://www.wired.com/story/pico-os-6-project-swan-xr-headset/

### 2.8 Accesorios

- **PICO Motion Tracker**: 27 g (core+socket; total con base y correa ~37.5 g), IMU + 12 IR, 6DoF, hasta 200 Hz, latencia ~20 ms, batería 220 mAh (>25 h), carga USB-C (~80 min completo), par pairing ~5 s. Modos: full-body (2/3/5 trackers), object tracking. Compatible con PICO 4 Ultra/Pro/4/Neo3. Fuente: https://www.picoxr.com/global/products/pico-motion-tracker/specs
- **Waist version** (2025) para tracking de cintura + sitting/lying. Fuente: https://www.picoxr.com/global/products/pico-motion-tracker
- **Controladores:** ring-free, haptics broadband; baterías AA. Fuente: specs Ultra.
- **Teclado/mouse:** soportados por PICO OS 5.12+ (Bluetooth). Fuente: https://www.uploadvr.com/pico-os-5-12-phone-mirroring-passthrough-hand-tracking-mouse-keyboard/
- **PICO Connect:** streaming PC VR + phone mirroring. Fuente: idem.

### 2.9 Disponibilidad regional (consumer)

- **PICO 4 Ultra consumer:** 20 países: Austria, Bélgica, China, Dinamarca, Finlandia, Francia, Alemania, Italia, Japón, Malasia, Noruega, Polonia, Singapur, Corea del Sur, España, Suecia, Suiza, Tailandia, Países Bajos, Reino Unido. Lanzamiento 20 sep 2024; precio €599 / £529 / ¥89,800 (Japón) / 4,299 RMB (China). **No EE.UU.** (razones regulatorias/ByteDance). Fuente: https://www.notebookcheck.net/Pico-4-Ultra-New-VR-headset-released-in-20-countries-with-huge-price-increase-over-older-model-across-Europe.883628.0.html
- **PICO 4 Ultra Enterprise:** global incl. Norteamérica, EMEA, APAC, Australia/NZ, África. Fuente: https://www.picoxr.com/uk/about/newsroom/pico-4-ultra-mixed-reality-headset

---

## 3. PICO OS: versiones y novedades 2024–2026

### 3.1 Cronología (PICO 4 Ultra)

| Versión | Fecha | Destacado |
|---|---|---|
| 5.9.0 | feb 2024 | Actualización de avatares/OS base. Fuente: https://developer-cn.picoxr.com/en/blog/ |
| 5.12.0 | nov 2024 | Phone mirroring (iOS/Android), mouse/teclado BT, hand tracking mejorado, passthrough mejorado, multi-ventana PanoScreen (2× sampling texto), multi-ventana en Browser, video player seethrough. Fuente: https://www.uploadvr.com/pico-os-5-12-phone-mirroring-passthrough-hand-tracking-mouse-keyboard/ |
| 5.13.0 | mar 2025 | **PanoScreen con posicionamiento libre de ventanas** (distancia/posición), conversión 2D→spatial photos, grabación spatial video, Performance Tuner, "Hands Only", shortcut de interacción. Fuente: https://www.uploadvr.com/pico-4-ultra-os-5-13-0-free-window-positioning/ |
| 5.13.3.S | jul 2025 | PanoScreen (lab, hasta 3 ventanas) en PICO 4/Pro; AI environments; motion tracker mejorado. Fuente: https://blog.pikegadge.com/pico-4-5-13-3-s-update/ |
| 5.14.0/5.14.4.U | ago 2025 | Travel Mode, multi-mode tracking hasta 5 trackers, SLAM mejorado, hand tracking optimizado, video 21:9, anchors ligados a cuenta (play boundary se resetea). Fuente: https://www.picoxr.com/global/software/pico-os |
| 5.15.x | [no fecha oficial] | Requerido por SecureMR samples ("OS >= 5.15.0"). Fuente: https://vrarwiki.com/wiki/PICO_OS |
| **PICO OS 6** | anunc. 2 mar 2026; China 2 dic 2026; otros 2027 | Nueva arquitectura (Spatial Engine), Shared/Full Space, Cloud Crystal, PICO Spatial SDK, WebSpatial, Doubao AI. Fuente: https://www.picoxr.com/jp/about/newsroom/os6 |

### 3.2 Funciones clave para el usuario (PICO OS 5)

- **PanoScreen (espacio 360°):** múltiples ventanas/apps simultáneas en un anillo de 360°; ventanas redimensionables hasta ~280" (≈6.3×3.5 m); en 5.13.0 se permite posicionamiento libre (distancia + posición) como visionOS/Horizon OS. Fuente: https://www.picoxr.com/about/products/pico4-ultra
- **Dock:** acceso rápido a ventanas abiertas; control bar bajo el Dock para ajustar distancia del PanoScreen con joystick. Fuente: https://www.uploadvr.com/pico-os-5-12-phone-mirroring-passthrough-hand-tracking-mouse-keyboard/
- **Navegador:** multi-ventana simultánea desde 5.12.0. Fuente: idem.
- **Teclado virtual / externo:** teclado BT y mouse desde 5.12.0; interacción con ventanas. Fuente: idem.
- **Notificaciones:** panel de notificaciones en Quick Settings; Do Not Disturb (según emulator OS6). Fuente: https://www.youtube.com/watch?v=O4kuRqWCokw
- **MR/passthrough:** color passthrough 8 MP, 20.6 PPD, alineación MR hasta 72 Hz; modo seethrough en video player; Seethrough Environment (lab) en 5.13.3.S. Fuente: specs + https://blog.pikegadge.com/pico-4-5-13-3-s-update/
- **Connect/Desktop/Link:** PICO Connect para streaming PC VR; mirroring de teléfono (iOS/Android) simultáneo con PC; hasta 3 escritorios. Fuente: https://www.picoxr.com/about/products/pico4-ultra
- **Avatares:** PICO Avatar actualizado (jun 2024), SDK para developers para subir assets de avatar. Fuente: https://developer-cn.picoxr.com/pico-os-6/
- **Fotos/videos espaciales:** captura spatial video 2048×1536@60fps; conversión 2D→spatial photos; reproducción MV-HEVC (Apple). Fuente: https://www.picoxr.com/about/products/pico4-ultra
- **Motion tracker:** app dedicada, pairing/calibración ~5 s, modos full-body/object tracking; soporte de 5 trackers en 5.14.0. Fuente: https://www.picoxr.com/global/products/pico-motion-tracker
- **Travel Mode:** tracking estable en trenes/aviones (5.14.0). Fuente: https://www.picoxr.com/global/software/pico-os
- **Performance Tuner (dev):** ajuste por app de refresh, eyebuffer, CPU/GPU, FFR. Fuente: community release notes 5.13.0.

### 3.3 PICO OS 6 (nuevo paradigma)

- **PICO Spatial Engine:** render a nivel OS (unified rendering), permite coexistencia de apps 2D, objetos 3D, entornos virtuales y realidad física con buen rendimiento. Fuente: https://www.picoxr.com/jp/about/newsroom/os6
- **Spatial multitasking:** Shared Space con múltiples apps 2D+3D lado a lado; Full Space (una app, inmersiva VR/MR) con control de pipeline. Fuente: YouTube developer overview https://www.youtube.com/watch?v=YvRk4_HymJ0
- **Cloud Crystal:** lenguaje de diseño que adapta a luz ambiente; transparencias/blur; tipografía nítida. Fuente: https://developer.picoxr.com/design/
- **Input sin modos:** gaze-pinch, controladores, teclado/mouse; switching automático. Fuente: idem.
- **Shared Space vs Full Space:** Shared Space = sistema renderiza, multi-app; Full Space = app toma entorno, puede usar su propio pipeline. Fuente: YouTube.
- **SDKs:** PICO Spatial SDK (Kotlin) + Spatial UI (componentes), Spatial Editor/Plugin para Android Studio, emulador de escritorio; WebSpatial (HTML/CSS/React) cross-platform; Unity/Unreal con soporte Shared Space/Volume; OpenXR 1.1. Fuente: https://www.picoxr.com/jp/about/newsroom/os6
- **MR:** scene reconstruction, meshing, semantic classification, spatial anchors persistentes. Fuente: https://www.heise.de/en/news/Following-Apple-s-Pico-announces-spatial-operating-system-and-premium-VR-headset-11195323.html
- **Doubao AI assistant:** asistente que entiende el espacio y actúa por comandos. Fuente: https://www.picoxr.com/global/software/pico-os
- **Disponibilidad:** OS6 solo en PICO Space Pro (Project Swan) y emulador; dispositivos anteriores "solo PICO OS 5". Fuente: https://vrarwiki.com/wiki/PICO_OS

### 3.4 Implicaciones para desarrollador (Godot/OpenXR)

- En **PICO 4 Ultra hoy**, el target es **PICO OS 5.x + OpenXR** (no OS6). Godot 4 con OpenXR corre como Full Space immersive; no hay Shared Space multi-app para apps OpenXR en OS5 (el PanoScreen es del sistema). [verificado: OS6 solo Space Pro; PICO 4 Ultra OS5].
- OpenXR 1.1 soportado oficialmente desde nov 2024. Fuente: https://developer-cn.picoxr.com/en/blog/
- APIs MR disponibles en SDK: camera API, scene reconstruction, environmental perception, spatial anchors. Fuente: YouTube.
- Body tracking WebXR solo Enterprise. Fuente: NVIDIA Isaac docs.
- Performance Tuner (dev) permite ajustar por app refresh/eyebuffer/CPU/GPU/FFR: útil para optimizar Spatial Workspace. Fuente: community 5.13.0.

---

## 4. Guías oficiales de diseño/UX de PICO

Fuente principal: https://developer.picoxr.com/document/spatial-design/ y subpáginas (pico-design-guidelines, window, app-icon, security-protection); video oficial: https://www.youtube.com/watch?v=5B2GBN7_8PM ; docs de PXRC: https://developer.picoxr.com/document/distribute/app-review-overview/

### 4.1 Principios espaciales

- **Espacio sin límites + personalizado:** el usuario puede colocar información virtual (widgets) libremente; rotar la corona ajusta nivel de inmersión. Fuente: pico-design-guidelines.
- **FOV seguro:** contenido core horizontal ±33.5° (máx ±42°), vertical ±20° (máx ±22.5°); secundario en periferia; posición inicial de ventana más lejos para reducir fatiga visual. Fuente: idem.
- **Prioridad por profundidad:** lo más cercano se percibe más importante; evitar información persistente que contradiga su posición física o se superponga al fondo. Fuente: idem.
- **Enfoque visual:** esquinas redondeadas reducen distracción; layout horizontal adapta a FOV amplio. Fuente: idem.
- **Audio inmersivo:** sincronizar audio espacial con contenido visual; identificar rol del audio (importante debe notarse en ruidoso y silencioso). Fuente: idem.
- **Vestibular-visual:** movimiento de volúmenes grandes causa mareo; usar transiciones semitransparentes, blur dinámico, reducir FOV de contenido; evitar información/movimiento rápido. Fuente: idem.
- **Posturas:** sentado/de pie/semirreclinado/prono; cada una afecta alcance y estabilidad; evitar uso en movimiento en escenarios inseguros. Fuente: idem.

### 4.2 Modelo de interacción

- **Ojos + manos (gaze-pinch):** mirar para apuntar, pinza para seleccionar; drag manteniendo pinza; dos manos para rotar/escalar. Requiere eye tracking (PICO 4 Pro/Enterprise/Space Pro; **no PICO 4 Ultra consumer**). Fuente: YouTube 5B2GBN7_8PM.
- **Interacción directa:** poke (punta índice) y pinch; para contenido a distancia de alcance. Fuente: idem.
- **Hand ray:** rayo desde la mano para objetos lejanos; pinza para activar. Fuente: idem.
- **Controladores:** ray interaction y directa (poke/pinch con trigger); tracking más preciso y haptics. Fuente: idem.
- **Teclado/mouse/periféricos:** para productividad; atajos. Fuente: idem + design page.
- **Switching automático:** según preferencia del usuario y proximidad de la mano al objeto; al conectar controlador/mouse cambia automáticamente. Fuente: YouTube.
- **Restricciones a nivel app:** se puede limitar métodos de interacción por diseño. Fuente: idem.
- **Gestos de sistema globales:** mirar la palma para invocar iconos del sistema; pinza para activar; **no replicar gestos similares** para evitar conflictos. Fuente: idem.
- **Eventos generales:** Hover (feedback anticipatorio; no sonido salvo énfasis), Tap, LongPress, Drag, Scale, Rotate; usar efectos recomendados para mantener naturalidad. Fuente: idem.
- **Privacidad:** no se expone posición exacta de la mirada; hover por defecto en componentes UI. Fuente: idem.

### 4.3 Ventanas (Planar vs Volumetric)

- **Planar window:** contenedor 2D; tamaño por defecto 1280×720×640 dp; min 320×180×640; max 2700×1800×640; profundidad fija 640 dp. Contenido 3D puede extenderse en Z hasta 640 dp. Fuente: https://developer-cn.picoxr.com/en/document/spatial-design/window/
- **Volumetric window:** para contenido 3D principal; default 960×960×960 dp; min 320×320×320; max 2700×2700×2700; puede ser tamaño fijo o auto según contenido. Fuente: idem.
- **Distancia inicial:** 1.75 m frente al usuario; el usuario puede ajustar; **escalado dinámico** automático (aumenta al alejarse, reduce al acercarse) para mantener legibilidad/operabilidad. Fuente: idem.
- **Recomendaciones 3D en Planar:** orientar info valiosa hacia el usuario; profundidad del contenido cercana a la del plano (evitar fatiga de enfoque); si múltiples objetos 3D, misma profundidad; 3D debe escalar con la ventana; dejar margen para no recortar. Fuente: idem.
- **Volumetric:** contenido principal mirando al usuario por defecto; llenar ventana con margen de seguridad; no poner contenido interactivo detrás de 3D interactivo; considerar visibilidad desde múltiples ángulos. Fuente: idem.

### 4.4 Tipografía y Cloud Crystal

- **Pico Sans:** fuente del sistema, soporta 8 idiomas, peso/ancho variable. Fuente: YouTube 5B2GBN7_8PM y https://developer.picoxr.com/design/
- **Cloud Crystal (OS6):** adapta a luz ambiente; transparencias y blur; mejora de render de texto. Fuente: https://developer.picoxr.com/design/
- **Typography tokens:** body/display/headline/label/title en tamaños Large/Medium/Small (Spatial SDK). Fuente: https://developer.picoxr.com/spatial-api/6.1.9/spatialui/design/com.pico.spatial.ui.design/-typography/index.html

### 4.5 Motion y confort

- **Motion tokens:** bezier (accelerate/decelerate/power) + spring (bouncy/fair/gradual/instant/rapid/snappy/steady) con duraciones Long/Medium/Short. Fuente: https://developer.picoxr.com/spatial-api/6.2.8/spatialui/design/com.pico.spatial.ui.design.tokens/-motion-tokens/index.html
- **Vestibular:** evitar movimiento de áreas/volúmenes grandes; transiciones semitransparentes, blur dinámico, reducir FOV de contenido; evitar cambios rápidos. Fuente: pico-design-guidelines.

### 4.6 Sonido

- **Volumen por defecto 50%**, calidad sin interrupciones; ajustable por teclas del headset y en-app; BT headset connect/disconnect correcto (PXRC-Sound). Fuente: https://developer.picoxr.com/document/distribute/app-review-overview/
- **Audio espacial** sincronizado con visual; en entornos silenciosos puede haber ambient sound. Fuente: pico-design-guidelines.
- **Hover:** generalmente sin sonido; sonido solo para enfatizar hover. Fuente: idem.

### 4.7 Accesibilidad y seguridad

- **Prohibido:** oclusión panorámica repentina; desplazamientos grandes sin aviso; bloques de color altamente saturados en entornos oscuros; uso en movimiento en escenarios inseguros (escaleras, calle, conducción). Fuente: pico-design-guidelines.
- **MR Safeguard (PXRC):** passthrough siempre habilitado; sin pantallas virtuales grandes/ocluientes persistentes; interacciones intensas solo estacionario; si el usuario se mueve >1 m, escena translúcida; evitar deshabilitar MR en escenas VR a pantalla completa (solo transiciones breves con medidas de seguridad). Fuente: app-review-overview.
- **Input PXRC:** botón menú (APP) abre menú de app; controlador virtual coincide con el real; soportar aim/choose/control; presentar gestos recomendados; espacio virtual completo, preciso, sincronizado. Fuente: idem.
- **Iconos:** layered hasta 3 capas, mínimo 2; flotan en Z en hover con highlights/sombras. Fuente: https://developer.picoxr.com/document/spatial-design/app-icon/

### 4.8 Shared Space vs Full Space (OS6)

- **Shared Space:** múltiples apps MR lado a lado, renderizadas por el sistema (PICO Spatial Engine); ideal para productividad/companion apps. Fuente: YouTube.
- **Full Space:** una app toma el entorno (VR/MR inmersivo), puede usar su propio pipeline; similar a fullscreen. Fuente: idem.
- En OS5 (PICO 4 Ultra), las apps OpenXR corren como Full Space; el PanoScreen/multi-ventana es del sistema. [inferencia basada en docs OS6 + OS5].

---

## 5. Novedades, anuncios y rumores 2026

- **PICO OS 6 + Project Swan** anunciados 2 mar 2026; early access global para beta cerrada. Fuente: https://www.picoxr.com/jp/about/newsroom/os6
- **PICO Space Pro (Project Swan)** lanzado en China 2 dic 2026 con OS6; otros mercados 2027. Fuente: https://vrarwiki.com/wiki/PICO_OS
- **PICO canceló evento del 2 sep 2026** en Beijing y movió lanzamiento a Q4 2026 por "major upgrade to software experience". Fuente: https://vrarwiki.com/wiki/PICO_OS
- **Doubao AI assistant** integrado en OS6 (entiende el espacio, actúa por comandos). Fuente: https://www.picoxr.com/global/software/pico-os
- **Rumor/anecdótico:** PICO 5 fue cancelado en 2023 por ventas bajas de PICO 4 (reporte de The Information). Fuente: https://www.uploadvr.com/pico-teases-announcing-next-headset-august-20/
- **Rumor/anecdótico:** no habrá lanzamiento consumer en EE.UU. por temas regulatorios/ByteDance-TikTok. Fuente: https://roadtovr.com/pico-4-ultra-quest-3s-release-europe-asia/
- **Rumor/anecdótico:** specs globales de Space Pro (peso, batería, precio) no confirmados fuera de China. Fuente: https://www.wired.com/story/pico-os-6-project-swan-xr-headset/

---

## 6. Implicancias concretas para Spatial Workspace (Godot + PICO 4 Ultra)

Bullets accionables; se distingue [verificado en doc oficial] de [inferencia].

1. **[verificado]** Diseñar ventanas/paneles como **Planar windows** con tamaño inicial razonable (ej. 1280×720 dp) y **distancia inicial 1.75 m**, confiando en el escalado dinámico del sistema para legibilidad a distintas distancias. Fuente: window docs.
2. **[verificado]** Mantener contenido core dentro de **±33.5° horizontal / ±20° vertical** (máx ±42°/±22.5°); paneles secundarios en periferia; evitar oclusión panorámica repentina. Fuente: pico-design-guidelines.
3. **[verificado]** No usar eye tracking en PICO 4 Ultra consumer: implementar interacción por **hand tracking (poke/pinch) + controladores (ray) + teclado/mouse**, con atajos de teclado para productividad. Fuente: specs Ultra (sin eye tracking) + design guidelines (interacción natural).
4. **[verificado]** Evitar movimiento de volúmenes/áreas grandes sin transición; usar fade semitransparente/blur y movimientos cortos para reducir mareo. Fuente: pico-design-guidelines (vestibular).
5. **[verificado]** Respetar límites de ventana: min 320×180×640 dp, max 2700×1800×640 dp para Planar; profundidad de contenido 3D ≤640 dp y a profundidad cercana al plano. Fuente: window docs.
6. **[verificado]** Para contenido 3D principal (orbe-agente, modelos), considerar **Volumetric window** (960×960×960 dp default) con margen de seguridad y contenido principal mirando al usuario. Fuente: window docs.
7. **[verificado]** Audio espacial sincronizado con el orbe-agente; volumen default 50%; hover sin sonido salvo énfasis; evitar saturación en entornos oscuros. Fuente: sound PXRC + design guidelines.
8. **[verificado]** Passthrough siempre disponible (MR Safeguard): no ocluir toda la visión con paneles opacos persistentes; si el usuario se mueve >1 m, reducir opacidad. Fuente: app-review-overview.
9. **[verificado]** Soportar controladores y teclado/mouse, y no replicar gestos de sistema (palma+pinza). Fuente: YouTube interaction deep dive.
10. **[inferencia]** Como PICO 4 Ultra no tiene gaze-pinch por ojos, el "orbe-agente flotante" debe activarse por dwell+pinza manual o por comando de voz/botón, no por mirada prolongada precisa (no hay gaze point expuesto). Fuente: YouTube (privacidad de mirada).
11. **[inferencia]** El carrusel de tarjetas 3D conviene a distancia de alcance directo (poke) o por ray, con targets suficientemente grandes y espaciados para evitar mis-hits por saccades. Fuente: design guidelines (feedback, saccades).
12. **[inferencia]** Para multi-ventana (dock + paneles), en OS5 el multi-window lo gestiona el sistema (PanoScreen); Spatial Workspace debería integrarse como app Full Space y, si se quiere coexistir con otras apps, evaluar port a OS6/Shared Space en PICO Space Pro (2027 global). Fuente: OS6 docs.
13. **[inferencia]** Optimizar para 90 Hz y usar Performance Tuner (dev) para ajustar eyebuffer/CPU/GPU/FFR según carga de paneles. Fuente: 5.13.0 community notes.
14. **[inferencia]** Si se requiere body tracking o gestión MDM, target **PICO 4 Ultra Enterprise** (16 GB) en lugar de consumer. Fuente: business pricing + NVIDIA Isaac.
15. **[inferencia]** Considerar compatibilidad regional: la app se distribuirá en PICO Store para los 20 países consumer; no hay mercado consumer EE.UU. (solo Enterprise). Fuente: Road to VR.

---

## 7. Fuentes consultadas (URL + fecha de consulta)

Todas consultadas el 22 dic 2026 salvo indicación.

1. https://www.picoxr.com/global/products/pico4-ultra/specs — Specs PICO 4 Ultra.
2. https://www.picoxr.com/about/products/pico4-ultra — Producto PICO 4 Ultra (peso, PanoScreen, etc.).
3. https://www.picoxr.com/uk/about/newsroom/pico-4-ultra-mixed-reality-headset — Press release lanzamiento.
4. https://www.picoxr.com/global/products/pico4-ultra-enterprise/specs — Specs Enterprise.
5. https://business.picoxr.com/global/pricing — Precios Enterprise.
6. https://business.picoxr.com/global/products/pico4-ultra-enterprise — Producto Enterprise.
7. https://www.picoxr.com/global/products/pico4 — PICO 4.
8. https://www.picoxr.com/global/products/g3 — PICO G3.
9. https://www.picoxr.com/global/products/pico-motion-tracker — Motion Tracker.
10. https://www.picoxr.com/global/products/pico-motion-tracker/specs — Specs Motion Tracker.
11. https://www.picoxr.com/global/software/pico-os — PICO OS release notes 5.14.4.U.
12. https://www.picoxr.com/jp/about/newsroom/os6 — Anuncio PICO OS 6 / Project Swan.
13. https://www.picoxr.com/design/ — Design hub OS6.
14. https://developer.picoxr.com/document/spatial-design/ — Spatial design guidelines.
15. https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/ — PICO design guidelines.
16. https://developer-cn.picoxr.com/en/document/spatial-design/window/ — Window guidelines.
17. https://developer.picoxr.com/document/spatial-design/app-icon/ — App icon.
18. https://developer.picoxr.com/document/spatial-design/security-protection/ — Security.
19. https://developer.picoxr.com/document/distribute/app-review-overview/ — PXRC app review.
20. https://developer.picoxr.com/document/discover/xr-devices/ — Dispositivos soportados.
21. https://developer.picoxr.com/document/discover/overview/ — Discover overview.
22. https://developer.picoxr.com/resources/ — Resources/design.
23. https://developer.picoxr.com/pico-os-6/ — PICO OS 6 developer page.
24. https://developer-cn.picoxr.com/en/blog/ — Blog developer.
25. https://developer.picoxr.com/spatial-api/6.1.9/spatialui/design/com.pico.spatial.ui.design/-typography/index.html — Typography.
26. https://developer.picoxr.com/spatial-api/6.2.8/spatialui/design/com.pico.spatial.ui.design.tokens/-motion-tokens/index.html — Motion tokens.
27. https://www.youtube.com/watch?v=5B2GBN7_8PM — Spatial App UI/UX Design deep dive.
28. https://www.youtube.com/watch?v=YvRk4_HymJ0 — OS6 developer overview.
29. https://www.youtube.com/watch?v=O4kuRqWCokw — Emulator OS6 walkthrough.
30. https://roadtovr.com/pico-4-ultra-quest-3s-release-europe-asia/ — Disponibilidad regional.
31. https://www.notebookcheck.net/Pico-4-Ultra-New-VR-headset-released-in-20-countries-with-huge-price-increase-over-older-model-across-Europe.883628.0.html — Países de lanzamiento.
32. https://www.uploadvr.com/pico-4-ultra-europe-apac-preorders/ — PICO 4S → Ultra.
33. https://www.uploadvr.com/pico-os-5-12-phone-mirroring-passthrough-hand-tracking-mouse-keyboard/ — OS 5.12.
34. https://www.uploadvr.com/pico-4-ultra-os-5-13-0-free-window-positioning/ — OS 5.13.
35. https://www.uploadvr.com/pico-4-ultra-travel-mode-enhanced-body-tracking-5-pico-trackers/ — OS 5.14.
36. https://community.picoxr.com/eu/post/7462947408659349509 — Release notes 5.13.0 U.
37. https://community.picoxr.com/eu/post/7462166125880655878 — Beta 5.13.0.
38. https://blog.pikegadge.com/pico-4-5-13-3-s-update/ — 5.13.3.S.
39. https://blog.pikegadge.com/pico-4-ultra-5-14-4-u-update/ — 5.14.4.U detallado.
40. https://vrarwiki.com/wiki/PICO_OS — Historia OS, 5.15, OS6.
41. https://vrarwiki.com/wiki/Pico_4_Ultra — PICO 4 Ultra wiki.
42. https://vrarwiki.com/wiki/Pico_4_Pro — PICO 4 Pro.
43. https://vrarwiki.com/wiki/Pico_4_Ultra_Enterprise — Enterprise.
44. https://www.wired.com/story/pico-os-6-project-swan-xr-headset/ — Wired OS6/Swan.
45. https://siliconangle.com/2026/03/02/pico-introduces-next-gen-vr-os-6-teases-2026-flagship-headset-project-swan/ — SiliconANGLE.
46. https://roadtovr.com/pico-project-swan-os-6-update/ — Road to VR.
47. https://heise.de/en/news/Following-Apple-s-Pico-announces-spatial-operating-system-and-premium-VR-headset-11195323.html — Heise.
48. https://nvidia.github.io/IsaacCapture/main/device/body_tracking/index.html — Body tracking Enterprise.
49. https://www.picoxr.com/global/blog/vr-headset-for-business — Headsets business.
50. https://www.picoxr.com/global/about/newsroom/pico-10years — Historia PICO.

> Nota: datos marcados como [rumor/anecdótico] provienen de prensa/leaks y no de documentación oficial; verificar antes de tomar decisiones de producto.

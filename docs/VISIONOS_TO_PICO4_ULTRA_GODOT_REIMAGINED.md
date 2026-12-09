# Reimaginación Spatial UX: visionOS → PICO 4 Ultra con Godot 4.7.2

> **Alcance:** Arquitectura de UX espacial, ventanas 3D, volúmenes, *passthrough*/realidad mixta, *hand tracking* y confort room-scale para **PICO 4 Ultra** en **Godot 4.7.2** (tanto Standalone Android OpenXR como PCVR Wireless MR con [`run_pcvr.ps1`](../godot-spatial-workspace/run_pcvr.ps1)). La capa de IA conversacional interna (GPT Live / agentes) queda explícitamente fuera de este documento por decisión actual de enfoque.

---

## 1. De `imclab/Apple-Vision-PRO-AR-VR-XR-AI`: qué dicen las imágenes y los conceptos

El repositorio [`imclab/Apple-Vision-PRO-AR-VR-XR-AI`](https://github.com/imclab/Apple-Vision-PRO-AR-VR-XR-AI) condensa el modelo mental de **visionOS** en diagramas oficiales de Apple WWDC23, sus 5 apps de referencia y guías Unity PolySpatial (*HelloVisionOS*). Tras inspeccionar visualmente sus imágenes y documentación, cada bloque visual se traduce de forma directa a nuestro proyecto Godot:

| Pieza visual / sección en `imclab` | Lo observado en las capturas y diagramas | Principio UX visionOS | Traducción concreta a **PICO 4 Ultra + Godot 4.7.2** |
|---|---|---|---|
| **Triada `Windows / Volumes / Spaces`** | Tres contenedores tipificados: **Window** (plano vidriado redondeado con barra `• ———` inferior), **Volume** (caja acotada wireframe sobre base opaca con `• ———`), **Space** (cuadrado con grilla a escala humana). | Separar jerarquía 2D, contenido 3D acotado y contexto de habitación completa. | **Window** = `SubViewport` + `QuadMesh` (`SpatialPanel3D`); **Volume** = nuevo contenedor acotado `SpatialVolume3D`; **Space** = `XRInterface.environment_blend_mode` + `WorldEnvironment`. |
| **Shared Space vs Full Space** | Diagrama oscuro en grilla: el usuario al centro rodeado por 1 Volume a la izquierda y 3 Windows en arco radial con sombras difusas en el suelo y tirador `• ———`. | Varias apps conviven en MR sobre el cuarto real (*Shared Space*) o piden inmersión total (*Full Space*). | *Shared Space* = `ALPHA_BLEND` (Android / OpenXR nativo) o `pcvr_chroma` (PCVR SteamVR) + oclusión `XR_BD_spatial_mesh`; *Full Space* = `OPAQUE` + sky/dimming progresivo (`FloorHorizon`). |
| **Interacción espacial (4 gestos base)** | 4 tarjetas: *Tap to select* (pellizco índice-pulgar), *Pinch to rotate* (giro bimanual), *Manipulate objects* (agarre 3D con una mano), *Create custom gestures* (palma abierta invocando un globo 3D). | **Mirada selecciona + pellizco actúa**; gestos custom desbloquean magia sin botones flotantes. | En PICO 4 Ultra (sin eye-tracking): rayo suavizado **1€ Filter** + *pseudo-gaze dwell*; `trigger` = tap índice; `grip` = arrastre bimanual (`SpatialPanel3D`); poses custom con `GodotXRHandPoseDetector`. |
| **Hello World** (Window + Volume en passthrough) | Sala real con chimenea blanca: a la derecha una ventana de vidrio esmerilado con texto blanco y CTA píldora; a la izquierda un globo 3D flotante con **Ornament inferior** (4 botones circulares + tooltip `"Rotate"`). | Combinar lectura 2D limpia con objeto 3D inspeccionable y controles en un *Ornament* desacoplado en Z. | Elevar controles frecuentes fuera del plano del `SubViewport` como *Ornament* 3D flotante ~20–30 mm por delante del borde inferior (`window_controls.gd` + pill bar). |
| **Destination Video** (Media Window MR) | Ventana ancha de vidrio translúcido en sala de madera; título en degradado cálido, tarjetas redondeadas 3 columnas, metadatos apagados y etiquetas píldora con borde fino; passthrough cálido detrás. | Vidrio que hereda luz y color de la habitación detrás, sin fondos negros opacos pesados. | Shader `CanvasItem`/espacial de vidrio tintado que mezcle luz ambiente/passthrough con borde especular fino (estilo `jetstyle/BlurredMultiplyAddBackground`) y radios `28–36 px`. |
| **Happy Beam** (Gestos bimanuales custom + HUD) | Dos manos reales en passthrough formando un **corazón** que dispara partículas hacia nubes 3D flotantes en la sala; HUD mínimo a la izquierda (`07 score` + audio/pausa + barra progreso). | Las manos físicas del usuario *son* parte de la escena MR; los gestos custom disparan efectos espaciales inmediatos. | `XRHandTracker` 26 articulaciones + `GodotXRHandPoseDetector` para detectar poses de una o dos manos (ej. palma arriba → abrir Dock radial / invocar Volume) con partículas GPU. |
| **Diorama** (Tabletop Bounded Volume) | Mesa circular topográfica de piedra flotando sobre la alfombra real con terreno 3D, pines rojos, carteles verdes en *billboard* (`Merced River`, `Cathedral Rocks`), nubes translúcidas y sombra real al piso. | Los volúmenes 3D se sienten físicos cuando anclan pines/etiquetas en 3D y proyectan sombra sobre el plano real. | **Tabletop Snap**: consultar superficies `TABLE` / `FLOOR` en `XR_BD_spatial_mesh` y fijar maquetas (`RoomLayoutBuilder`, grafos 3D) con etiquetas billboard y sombra de contacto. |
| **Swift Splash** (Tool Palette + 3D Builder) | Mini ventana vertical (`Build`) con Segmented Control (`Metal \| Wood \| Plastic`), grilla 2×3 de piezas 3D y CTA *Start Ride* junto a un tobogán modular 3D flotando frente a un estante real. | Paleta 2D compacta acoplada lateralmente al *Volume* que construye en el mundo real. | Separar controles de edición (paleta pequeña al lado izquierdo/derecho) del objeto manipulado en el centro para no tapar el 3D con la propia UI. |
| **Principios de Diseño Espacial + `jetstyle`** | Ventanas con *Sidebar* + grilla de álbumes, *Ornament Toolbar* inferior flotando por delante de la ventana (`40%`), *Tabbar* vertical izquierda en píldora, *Segmented Control* inferior y tarjeta resaltada por *gaze/ray hover* (`Stellar Serenade`). | **Z-layering**, *hover glow* sutil antes de hacer clic, controles periféricos desacoplados en píldoras y jerarquía por escala angular. | Unificar [`visionos_theme.gd`](../godot-spatial-workspace/scripts/ui/visionos_theme.gd) + [`spatial_panel_3d.gd`](../godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd) con sombra SDF difusa, brillo especular en borde, *Ornaments* en Z y atenuación de ventanas no enfocadas. |

---

## 2. Apple Vision Pro vs PICO 4 Ultra: mapa de hardware real en Godot 4.7.2

Antes de copiar UX de visionOS a ciegas, debemos respetar las capacidades y límites reales del **PICO 4 Ultra** (`bytedance_pico_4_ultra.json`, PICO OS >= 5.15.0) y de nuestra vía PCVR:

| Capacidad | Apple Vision Pro (visionOS) | PICO 4 Ultra Standalone (Android OpenXR) | PICO 4 Ultra vía PCVR (`run_pcvr.ps1`, RX 6800 XT) | Estrategia UX en `godot-spatial-workspace/` |
|---|---|---|---|---|
| **Passthrough / VST** | R1 ultrabaja latencia + iluminación ambiental | Dual 32 MP RGB color + `XR_ENV_BLEND_MODE_ALPHA_BLEND` | `alpha_blend` si runtime lo expone, o fallback **`pcvr_chroma`** Linear tonemap (`F7`/`F8`) | Ambos modos convergen en [`SpatialXRManager`](../godot-spatial-workspace/scripts/xr/xr_manager.gd) (`ALPHA_BLEND` en móvil, `pcvr_chroma`/Alpha en PC). |
| **Depth / Oclusión real** | LiDAR + TrueDepth hardware por pixel | iToF Depth → **`XR_BD_spatial_mesh`** (`depth_draw_always`) *(Nota: `XR_META_environment_depth` NO existe en PICO 4 Ultra)* | Sin `XR_BD_spatial_mesh` directo vía SteamVR (usa captura previa o Demo Room opcional) | En Standalone, [`PicoSpatialMeshManager`](../godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd) usa `VisualMode.OCCLUSION` para ocluir detrás de muebles reales. |
| **Comprensión de sala** | ARKit `SceneReconstruction` / `WorldAnchor` | **PICO Sense Pack**: `XR_BD_spatial_mesh` (28 clases `XrSemanticLabelBD`: `TABLE`, `WALL`, `FLOOR`, `KEYBOARD`…), `XR_BD_spatial_scene` (Room Capture), `XR_BD_spatial_plane`, `XR_EXT_spatial_anchor` | Anchors/Playspace de SteamVR / OpenXR base | Usar etiquetas `TABLE` / `WALL` / `FLOOR` para *Magnetic Surface Snap* real en paneles y volúmenes. |
| **Eye Tracking** | Nativo en todo el SO (gaze → highlight) | **Ausente** en PICO 4 Ultra consumer *(solo Pro/Enterprise/Swan)* | **Ausente** en PICO 4 Ultra consumer | **Pseudo-Gaze**: rayo desde controlador/mano estabilizado con **1€ Filter** + *dwell hover* suave (elevación 8 mm + brillo de carta). |
| **Manos vs Controladores** | Manos 100% nativas sin mandos | **Manos XOR Controladores** (nunca ambos tracks ópticos simultáneos; el SO cambia entre ambos) | Mandos Touch PICO vía OpenVR/OpenXR; *hand tracking* opcional según runtime | Detección continua via `XRHandTracker.hand_tracking_source` y fallback limpio entre rayo láser (`controller_pointer.gd`) y esqueleto 26 joints (`hand_visuals.gd`). |
| **Seguridad física** | Desvanecimiento por proximidad del usuario | **MR Safeguard** nativo + `FloorHorizon` / boundary | Guardian / Chaperone SteamVR + `FloorHorizon` | Implementar atenuación por proximidad cuando paneles o cámara se acerquen < 0.35 m o al límite del playspace. |

---

## 3. Reimaginación por 5 Pilares UX (visionOS → Godot 4.7.2)

### Pilar 1 — Spaces, Passthrough y *Immersion Dial* (Shared Space ↔ Full Space)

En visionOS la Corona Digital regula cuánta realidad real vs mundo virtual se mezcla (*Shared Space* → *Dimmed* → *Full Space*). En PICO 4 Ultra + Godot 4.7 ya tenemos el núcleo en [`xr_manager.gd`](../godot-spatial-workspace/scripts/xr/xr_manager.gd), [`spatial_environment.gd`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd) y [`pico_spatial_mesh_manager.gd`](../godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd).

- **Lo que ya existe:** Switch MR/VR (`set_passthrough`), `FloorHorizon`, `SpatialMesh` en 3 modos (`OCCLUSION`, `SEMANTIC_DEBUG`, `RESKIN`) y fallback `pcvr_chroma`.
- **Cómo llevarlo a nivel visionOS:**
  1. **Immersion Dial (Passthrough Dimming progresivo):** En lugar de un salto binario MR↔VR, añadir una esfera invertida con shader alrededor del usuario (`alpha` 0.0 → 0.85 en Shared Space oscurecido → 1.0 Full Space `OPAQUE`) controlada desde la barra superior ([`system_bars.gd`](../godot-spatial-workspace/scripts/ui/system_bars.gd)). En PCVR `pcvr_chroma`, mantener `#00FF00` puro fuera del cono de atención o conmutar a `VR` completo cuando el dimming supera 0.85.
  2. **Oclusión física de 1ª clase (`shadow_to_opacity` + `XR_BD_spatial_mesh`):** Garantizar que las tarjetas y volúmenes pasen detrás de una mesa real (`TABLE`) o pared (`WALL`), y mostrar un feedback sutil de borde (*proximity rim*) cuando un objeto esté siendo ocluido por un mueble real para que nunca "desaparezca sin explicación".
  3. **MR Safeguard en interfaz:** Si la distancia cabeza↔objeto o mano↔pared baja de `0.28 m` en Full Space, bajar alfa del skybox/objetos cercanos a `0.35` usando las mismas capas de transición de `VisionOSMotion`.

---

### Pilar 2 — Windows, Glassmorphism y Sistema UI (`jetstyle` + `awesome-visionos`)

El kit [`jetstyle/Apple-Vision-Pro-UI-Kit`](https://github.com/jetstyle/Apple-Vision-Pro-UI-Kit) demostró en Quest lo que funciona visualmente en un visor sin pantalla micro-OLED ni compositor Apple: **contraste controlado, bordes especulares y separación en profundidad (Z-layering)**, no desenfoque gaussiano pesado por pixel.

**Mapeo de las 10 familias UI de `jetstyle` + `awesome-visionos` hacia [`VisionOSTheme`](../godot-spatial-workspace/scripts/ui/visionos_theme.gd) y [`SpatialPanel3D`](../godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd):**

| Familia `jetstyle` / `awesome-visionos` | Anatomía visual observada | Implementación óptima en Godot 4.7.2 |
|---|---|---|
| **Windows + Platter + Specular Rim** | Rectángulo `radius 28–36 px`, relleno traslúcido (`BlurredMultiplyAddBackground`), borde luminoso superior-izquierdo (`WindowFrame.shader`). | Shader espacial sobre `QuadMesh` (`SpatialPanel3D.Surface`): muestra la `ViewportTexture` nítida + borde Fresnel/especular `1.5 px` + sombra SDF suave detrás sin `Mesh` negro duro. |
| **Window Controls + Grab Handle (`• ———`)** | Punto de cerrar + cápsula ancha flotando *debajo* del margen inferior; al hacer hover se ilumina y engrosa con spring. | Unificar [`window_controls.gd`](../godot-spatial-workspace/scripts/ui/window_controls.gd) con la píldora inferior [`spatial_affordance_pill.gd`](../godot-spatial-workspace/scripts/ui/spatial_affordance_pill.gd): estado idle sutil (`alpha 0.45`, ancho compacto), estado hover brillante con icono `×` a la izquierda y barra blanca a la derecha. |
| **Ornaments (Toolbars / Tabbar / Dock desacoplados)** | Cápsulas flotando **2–4 cm por delante en Z** del borde inferior/izquierdo/superior de la ventana (`Hello World`, `Player_Example_1`). | Convertir `BottomBar` / `SystemBars` en sub-nodos 3D hijos de `SpatialPanel3D` con desplazamiento `position.z = +0.025` respecto al panel padre y escala `0.95 → 1.0` en hover (`VisionOSMotion.spring_to`). |
| **Sidebar + Content Split + Segmented Control** | Panel lateral translúcido más oscuro (`Library`), área derecha más clara (`Playlists`), buscador cápsula arriba y selector segmentado abajo (`Years \| Months \| Days`). | Tokens duales ya iniciados en [`visionos_theme.gd`](../godot-spatial-workspace/scripts/ui/visionos_theme.gd) + añadir `make_segmented_style()` y estilo `SidebarItem` con cápsula activa blanca suave. |
| **Focus Dimming & Hover Lift** | La tarjeta apuntada (`Stellar Serenade` en `Player_Example_1`) recibe halo/platter sutil; ventanas secundarias retroceden. | Ampliar [`SpatialPanel3D`](../godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd) (que hoy eleva `+0.008 m` en Y al hacer hover) para también adelantar `+0.015 m` en Z y atenuar `modulate` (`0.78`) de los paneles sin foco cuando hay > 2 ventanas abiertas. |
| **Window Stacker & Minimise-to-Dot** | Ventanas modales apiladas (`1306×734`, offset Z +45 px) y ventana minimizada como punto luminoso en el Dock (`awesome-visionos`). | Cola modal por panel (`push_subwindow` con desplazamiento en Z) y al pulsar minimizar (`VisionOSWindowControls.minimize_pressed`), animar escala hacia el botón correspondiente de `SystemBars`. |
| **Resizer en esquinas (Corner Grab)** | Arcos curvos sutiles en las esquinas inferiores al apuntar cerca del borde (`Window Resizer` de `jetstyle`). | Añadir 2 zonas `Area3D` pequeñas en esquinas inferiores de `SpatialPanel3D` que aparecen solo en hover y redimensionan `panel_size` manteniendo densidad ~`1000 px/m` (`1360 pt/m` Apple HIG). |

> **Escala angular y legibilidad (regla de oro visionOS):** Mantener ventanas principales a `1.3–1.8 m` de distancia con ~`1000–1360 px/m` (ej. `0.94×0.58 m` → `940×580 px` en `main.tscn` o `1280×790` si se sube nitidez con mipmaps anisotrópicos) y blancos de toque mínimos de `52–64 px` (~5–6 cm reales) para evitar fatiga al apuntar con rayo.

---

### Pilar 3 — Volumes y Escenas 3D Acotadas (*Diorama* / *Hello World* / *Swift Splash*)

Hoy [`document_carousel_3d.gd`](../godot-spatial-workspace/scripts/workspace/document_carousel_3d.gd), [`idea_graph_3d.gd`](../godot-spatial-workspace/scripts/workspace/idea_graph_3d.gd), [`spatial_pads_3d.gd`](../godot-spatial-workspace/scripts/workspace/spatial_pads_3d.gd) y [`room_layout_builder.gd`](../godot-spatial-workspace/scripts/spatial_ai/room_layout_builder.gd) son `Node3D` independientes sin un contrato unificado de **Volume**.

- **Nuevo componente propuesto: `SpatialVolume3D` (en `scripts/ui/spatial_volume_3d.gd`):**
  - Define `volume_bounds: Vector3` (ej. `0.65 × 0.45 × 0.65 m`).
  - Muestra un **plato base translúcido + marco de esquinas tenue** *únicamente* al hacer hover o grip (patrón exacto de la imagen `03_windows_volumes_spaces.png`).
  - Lleva debajo un pedestal mínimo con barra `• ———` y botón rápido de rotación continua o reset (*Ornament* inferior tipo *Hello World*).
  - **Tabletop Snap:** Al soltar el grip sobre un collider de `PicoSpatialMeshManager` con normal hacia arriba (`normal.y > 0.85`), alinea la base del volumen `1 cm` sobre la mesa/piso real con sombra de contacto suave, igual que *Diorama*.
  - **Manipulación directa + distante:** Pinch/grip dentro del volumen = rotar sobre eje Y o inspeccionar sub-nodos; grip bimanual = escalar (`clampf(0.4, 2.5)`) y rotar en espacio del cuarto.

---

### Pilar 4 — Hand Tracking, Gestos y Controladores (Fusión de los 4 Repos Godot XR)

La clave para PICO 4 Ultra es combinar las fortalezas complementarias de los 4 repositorios Godot XR evaluados sin crear conflictos entre `XRController3D` y `XRHandTracker`:

```
  ┌─────────────────────────────────────────────────────────────────────┐
  │                 CAPA DE HARDWARE (OpenXR / Godot 4.7)               │
  │  XRController3D (aim/grip)     XRHandTracker (/user/hand_tracker/*) │
  │  XR_EXT_hand_interaction       26 joints OpenXR                     │
  └───────────────┬───────────────────────────────────┬─────────────────┘
                  │                                   │
                  ▼ (Modo Mandos)                     ▼ (Modo Manos)
     ┌────────────────────────┐      ┌──────────────────────────────────┐
     │ Rayo directo suavizado │      │ 1€ Filter (godot-xr-kit)         │
     │ + thumbstick + haptics │      │ sobre joints críticos + aim ray  │
     └────────────┬───────────┘      └───────────────┬──────────────────┘
                  │                                  │
                  │                    ┌─────────────▼──────────────────┐
                  │                    │ GodotXRHandPoseDetector        │
                  │                    │ · Pinch índice = Trigger       │
                  │                    │ · Pellizco medio / Puño sin    │
                  │                    │   índice (Godot-XR-AH) = Grip  │
                  │                    │ · Palma arriba = Radial / Dock │
                  │                    │ · Bimanual (2 manos) = Vol/Reset│
                  │                    └─────────────┬──────────────────┘
                  └──────────────────┬───────────────┘
                                     ▼
                ┌──────────────────────────────────────────┐
                │ Contrato único SpatialXRManager          │
                │ trigger_changed | grip_changed |         │
                │ custom_gesture_triggered | poke_entered  │
                └──────────────────────────────────────────┘
```

**Rol exacto de cada referencia técnica:**
1. **[OpenXR Hand Tracking (Godot 4.7 docs)](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html):** Fuente oficial de `XRNode3D` (`/user/hand_tracker/left|right`) + `XRHandModifier3D` + acción estándar `XR_EXT_hand_interaction` (`pinch` / `grasp` / `poke`). Recomendado mantener `XRHandVisuals` (`hand_visuals.gd`) para articulación visual limpia en Standalone cuando el visor no superpone manos reales sobre la UI.
2. **[Godot-XR-AH](https://github.com/Godot-Dojo/Godot-XR-AH):** Probado explícitamente en **PICO 4** y Quest 2. Su mayor aporte conceptual para copiar/adaptar en nuestro stack:
   - Mapeo ergonómico: **Trigger = pinch índice-pulgar**, **Grip = puño con medio + anular + meñique dejando el índice libre** (así puedes sostener un panel o menú con Grip y tocar botones con el índice), **Thumbstick virtual = palma hacia arriba** con dedo medio/anular/pulgar cercanos moviéndose en plano horizontal.
   - Patrón `XRPositionalTracker` virtual por mano para que toda la escena (`SpatialPanel3D`, `DocumentCarousel3D`) funcione idéntico con manos o mandos sin duplicar lógica.
3. **[GodotXRHandPoseDetector](https://github.com/Malcolmnixon/GodotXRHandPoseDetector):** Detector modular MIT para Godot 4.3+ basado en recursos `HandPose` con 4 métricas geométricas (`Flexion`, `Curl`, `Abduction`, `Tip Distance`), curvas `Smoothstep` / `Range` y tiempos de histéresis (`hold_time` / `release_time`). Es el motor ideal para implementar **gestos custom tipo *Happy Beam*** (p. ej. abrir Dock flotante al voltear la palma izquierda, o activar modo edición al hacer gesto de corazón/cuadrado bimanual).
4. **[godot_xr_handtracking (RevolNoom)](https://github.com/RevolNoom/godot_xr_handtracking):** Aporta el patrón **`XRPickArea` + `XRHandSnap`** con los **3 modos de agarre**:
   - *On touch* (tocar panel/tarjeta con la punta del dedo + pellizco directo a < 12 cm, igual que visionOS cuando estás cerca),
   - *On pose change* (cerrar la mano cerca del objeto),
   - *Ranged raycast* (rayo largo a > 0.4 m con estabilización).
5. **[godot-xr-kit (Patryk Kalinowski)](https://patrykkalinowski.com/projects/godot-xr-kit/):** Aporta el **Filtro 1€ (One-Euro Filter)**, superior al lerp fijo actual de `xr_manager.gd` porque suprime casi todo el temblor de la mano al apuntar quieto a un botón pequeño (~10–20 px) sin causar sensación de retardo al mover rápido la muñeca.

---

### Pilar 5 — Room-Scale, Anclas Persistentes y Audio Espacial

Basado en [XR Room Scale](https://docs.godotengine.org/es/4.x/tutorials/xr/xr_room_scale.html), [Sense Pack](https://developer.picoxr.com/document/unity/sense-pack-overview/) y `imclab`:

1. **Jerarquía Room-Scale (`XROrigin3D → XRCamera3D`):** `XROrigin3D` representa el espacio de seguimiento físico (el piso de la habitación), **no** el cuerpo del usuario. En [`xr_manager.gd`](../godot-spatial-workspace/scripts/xr/xr_manager.gd) ya usamos `XRServer.center_on_hmd(XRServer.RESET_FULL_ROTATION, true)`; al iniciar sesión conviene disparar un recentrado limpio 1–2 frames después de obtener la primera pose válida para que el arco de ventanas quede siempre frente al usuario sin importar dónde miraba al encender el visor.
2. **Anclas espaciales (`Spatial Anchor` + fallback JSON):** Hoy [`workspace.gd`](../godot-spatial-workspace/scripts/workspace/workspace.gd) guarda posiciones relativas al origen en `user://workspace_layout_xr.json`. El siguiente salto natural es asociar cada panel/nota (`spatial_notes.gd`) o volumen fijado a un `XRAnchor3D` / `OpenXRSpatialAnchorCapability` (o su GUID en PICO) para que si colocas una nota en la pared o un tablero encima de tu escritorio real, reaparezca en el mismo lugar físico al volver a abrir la app.
3. **Audio espacial con distancia real:** [`spatial_audio.gd`](../godot-spatial-workspace/scripts/audio/spatial_audio.gd) ya sintetiza sonidos procedurales 3D. Integrar micrófonos/fuentes espaciales sobre cada panel que emite sonido (feedback táctil de hover en la posición exacta del `QuadMesh`, drop chime sobre los pads `SpatialPads3D`) y evaluar [`GodotVR/spatialize`](https://github.com/GodotVR/spatialize) cuando se active el room mesh en Standalone para atenuación/reverberación acorde al cuarto real.

---

## 4. Plan de Implementación Priorizado en `godot-spatial-workspace/`

| Fase | Objetivo UX | Archivos objetivo en repo | Esfuerzo |
|---|---|---|---|
| **Fase 1 · Pulido visual y puntero (Quick Wins)** | Reemplazar lerp de rayo por **1€ Filter**; agregar **shader glass + borde Fresnel + sombra SDF** en paneles; convertir `window_controls` + `affordance_pill` en *Ornament* unificado; **Focus Dimming** por Z. | `xr_manager.gd`, `spatial_panel_3d.gd`, `spatial_affordance_pill.gd`, `visionos_theme.gd` | S–M |
| **Fase 2 · Manos y Gestos PICO + Godot** | Integrar **`GodotXRHandPoseDetector`** + esquema de **`Godot-XR-AH`** (grip medio-anular-meñique, pinch índice, palma-arriba menú radial) + interacción **direct touch (`< 15 cm`)** además del rayo distante. | `xr_manager.gd`, `hand_visuals.gd`, `controller_pointer.gd`, `addons/hand_pose_detector` (nuevo) | M |
| **Fase 3 · Volumes, Immersion Dial y Window Stacker** | Crear `SpatialVolume3D` con **Tabletop Snap** sobre `TABLE`/`FLOOR` de `PicoSpatialMeshManager`; migrar `DocumentCarousel3D` / `IdeaGraph3D` / `RoomLayoutBuilder`; añadir slider de **Immersion Dial** (Passthrough ↔ Dimming ↔ VR) en `system_bars.gd`. | `spatial_volume_3d.gd` (nuevo), `system_bars.gd`, `document_carousel_3d.gd`, `workspace.gd` | M–L |
| **Fase 4 · Persistencia física y Confort** | Vincular `workspace_layout_xr.json` y `spatial_notes.gd` a **`XR_EXT_spatial_anchor`** en PICO; activar *MR Safeguard* por proximidad + toggle `VisionOSMotion.reduced_motion` visible en `Ajustes`. | `workspace.gd`, `spatial_notes.gd`, `spatial_environment.gd` | M |

---

## 5. Siguientes pasos sugeridos (sin tocar IA interna)

1. **Fase 1 inmediata:** Implementar el filtro **1€** en `xr_manager.gd` + shader **Glass & SDF Shadow** y **Corner Resize / Z-Elevation** en `spatial_panel_3d.gd` (mejora el uso diario tanto en PICO Standalone como en PCVR `run_pcvr.ps1`).
2. **Prototipo de Manos PICO:** Montar `GodotXRHandPoseDetector` con 4 poses clave (*pinch*, *puño-grip sin índice*, *palma-arriba*, *dos palmas*) y probarlo en tu PICO 4 Ultra con el `XRHandTracker` real.
3. **Catálogo completo de enlaces:** Consultar todas las URLs oficiales, repos y documentos de la sesión en [XR_REFERENCE_LIBRARY.md](./XR_REFERENCE_LIBRARY.md).

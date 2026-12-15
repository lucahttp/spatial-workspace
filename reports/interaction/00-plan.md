# Plan de investigación: Interacción usuario-ambiente en Realidad Mixta (Godot 4.7.2 + PICO 4 Ultra)

**Propósito:** Coordinar a los agentes investigadores (esbirros) para responder cómo mejorar la interacción del usuario con la habitación real en `godot-spatial-workspace` (PICO 4 Ultra, Android ARM64, PICO OS, OpenXR 1.1.54, Godot 4.7.2 + `godot_openxr_vendors` + GDExtension `addons/pico_openxr_spatial`) y producir una guía práctica aplicable directamente al código del proyecto.

**Contexto técnico de partida (verificado en repositorio):**
- `addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.h` ya expone `XR_BD_spatial_sensing`, `XR_BD_spatial_mesh`, `XR_BD_spatial_scene`, `XR_BD_spatial_plane` y 28 `XR_SEMANTIC_LABEL_*_BD`, con `min_query_interval_ms = 120`.
- `scripts/xr/pico_spatial_mesh_manager.gd` tiene `auto_start = true`, `mesh_lod = 1` (`LOD_MEDIUM`), reconstruye `MeshInstance3D` y `ConcavePolygonShape3D.set_faces()` por bloque **en el hilo principal**, y usa un shader de oclusión básico (`unshaded, depth_draw_always, shadow_to_opacity`, `render_priority = -10`). Ya expone métodos crudos `freeze_scanning()`, `resume_scanning()` y `trigger_room_capture()`, sin flujo UX.
- `scripts/xr/spatial_environment.gd` oculta todos los planos `OpenXRPlaneTracker` en cuanto llega el primer bloque de mesh, y coordina `PicoOnDeviceAiManager` (`XR_BD_camera_image` + `XR_PICO_secure_mixed_reality` Hexagon NPU) y `RoomLayoutBuilder` / `CloudSpatialApiClient`.
- `scripts/ui/spatial_panel_3d.gd` tiene un snap básico (`_panel_wall_snap_offset_m = 0.045`) y `auto_face_user`; `scripts/ui/spatial_web_panel_3d.gd` usa `OpenXRCompositionLayerQuad`; `scripts/workspace/spatial_object_controller.gd` manipula objetos por voz (GPT Live) con constantes fijas (`ERGONOMIC_DIST = 1.25`, `WALL_OFFSET_M = 0.05`, `WALL_MAX_DIST = 3.2`, `TABLE_FALLBACK_Y = 0.85`).

---

## 1. Orden de prioridad y plan de ejecución

| Prioridad | ID | Subtema | Ola recomendada | Dependencias |
|---:|---|---|---|---|
| **1** | **T1** | Arquitectura de mapeo espacial eficiente en Godot + PICO 4 Ultra (rendimiento y pipeline) | Ola 1 (paralelo) | Ninguna — resuelve el cuello de botella actual |
| **2** | **T2** | UX de escaneo rápido, onboarding espacial y recuperación de habitación | Ola 1 (paralelo) | Complementa T1 (define cuándo disparar/congelar el pipeline) |
| **3** | **T3** | Oclusión virtual-real, profundidad dinámica y registro visual-físico | Ola 1 (paralelo) | Usa la geometría de T1 y afecta directamente a `OpenXRCompositionLayerQuad` |
| **4** | **T4** | Anclaje a superficies reales, snapping magnético y persistencia espacial | Ola 2 (paralelo) | Consume reglas de distancia de T5 y geometría de T1 |
| **5** | **T5** | Principios de diseño de interacción espacial: ergonomía, tamaños, distancias y confort | Ola 1 (paralelo) | Independiente — entrega las constantes numéricas base a T4, T6 y T7 |
| **6** | **T6** | Interacción directa y física con objetos y mobiliario reales | Ola 2 (paralelo) | Consume semántica/colisión de T1, oclusión de T3 y ergonomía de T5 |
| **7** | **T7** | Orquestación multimodal centrada en el ambiente (manos + cabeza/rayo + voz GPT Live) | Ola 2 (paralelo) | Integra anclaje (T4), ergonomía (T5) y objetos reales (T6) |

> **Regla anti-solapamiento para esbirros:** cada subtema tiene un límite explícito. **T1** investiga *ingeniería y rendimiento* del mapeo, NO flujos visuales ni mensajes al usuario (eso es **T2**). **T3** investiga *renderizado, profundidad, sombras y registro*, NO cómo pegar paneles (eso es **T4**). **T5** investiga *números ergonómicos y legibilidad*, NO gestos ni voz (eso es **T7**). **T6** investiga *contacto, física y semántica con objetos reales*, NO snapping de paneles a paredes (eso es **T4**).

---

## 2. Subtemas de investigación

### [Prioridad 1 — T1] Arquitectura de mapeo espacial eficiente en Godot + PICO 4 Ultra (rendimiento y pipeline)

- **Por qué importa para este proyecto:** Es el dolor más urgente. Hoy `PicoSpatialMeshManager` arranca automáticamente (`auto_start = true`), sondea cada 120 ms en `LOD_MEDIUM` y reconstruye `ArrayMesh` + `ConcavePolygonShape3D` en el hilo principal por cada bloque actualizado, causando picos de frame time en Snapdragon XR2 Gen 2 (presupuesto estricto de 11.1 ms a 90 Hz / 13.8 ms a 72 Hz). Además, `SpatialEnvironment` apaga los planos livianos apenas llega el primer bloque de mesh, perdiendo cobertura inmediata y gastando CPU/física en geometría de alta densidad innecesaria.
- **Preguntas concretas:**
  1. En PICO OS / OpenXR (`XR_BD_spatial_scene`, `XR_BD_spatial_plane`, `XR_BD_spatial_mesh`), ¿cuándo conviene consumir la captura de habitación preexistente del sistema (`spatial_scene` / planos) frente a activar `spatial_mesh` en vivo, y qué latencia y ahorro de CPU/triángulos ofrece cada enfoque?
  2. En Godot 4.6/4.7 (GDScript + GDExtension C++ en Android ARM64), ¿qué estrategias eliminan los *stutters* al construir `ArrayMesh` y `ConcavePolygonShape3D` por bloque (p. ej., construcción en `WorkerThreadPool`/hilo C++, colas amortizadas con presupuesto de ms/frame, separación entre mesh de oclusión y proxy de colisión, o uso de `GodotPhysics3D` vs. `Jolt Physics`)?
  3. ¿Qué combinación óptima de `LOD` (`COARSE`/`MEDIUM`/`FINE`), intervalo de query (`min_query_interval_ms`), filtrado por bloques modificados (`update_time` + umbral geométrico), presupuesto máximo de triángulos por bloque/habitación y política de congelamiento (`freeze_scanning` + persistencia local de malla) se recomienda para MR standalone a 72–90 Hz?
  4. ¿Cómo desacoplar la geometría de **oclusión visual** (malla fina o depth map) de la geometría de **colisión/raycast** (planos, cajas orientadas OBB de `XR_BD_spatial_scene`, `ConvexPolygonShape3D` o trimesh decimado en C++) sin duplicar memoria ni romper el raycast de paneles?
  5. ¿Qué capacidades tiene PICO 4 Ultra para combinar `XR_BD_spatial_plane` / `XR_BD_spatial_scene` con `XR_BD_spatial_mesh` como fallback progresivo (en lugar de apagar planos al primer bloque)?
- **Fuentes objetivo:**
  - Documentación oficial PICO Developer (Spatial Mesh, Scene Capture, Spatial Plane, MR Performance Best Practices para PICO 4 Ultra).
  - Registro y especificación Khronos OpenXR 1.1 (`XR_BD_spatial_sensing`, `XR_BD_spatial_mesh`, `XR_BD_spatial_scene`, `XR_EXT_spatial_entity`).
  - Documentación oficial Godot 4.x (`ConcavePolygonShape3D`, `Jolt Physics`, `WorkerThreadPool`, `RenderingServer`, `PhysicsServer3D`, XR performance).
  - Repositorios GitHub: `GodotVR/godot_openxr_vendors`, `godotengine/godot` (issues/PRs sobre `ConcavePolygonShape3D` runtime stalls, Jolt trimesh, OpenXR spatial entities), repos de referencia PICO OpenXR SDK / Unreal / Unity samples.
  - Comunidades: Godot Forum, r/godot, PICO Developer Forums, Discord de Godot XR.
- **Evidencia concreta requerida:**
  - Números de presupuesto de frame en XR2 Gen 2 (ms de CPU/GPU recomendados para mesh + física, rango de triángulos sostenibles, frecuencia de actualización recomendada en Hz/ms).
  - APIs concretas de Godot (`PhysicsServer3D`, `WorkerThreadPool`, `MeshDataTool`/construcción directa de `ArrayMesh` en C++, opciones de decimación/BVH en Jolt vs GodotPhysics) y de PICO (`XR_BD_spatial_scene` OBB/polígonos vs `XR_BD_spatial_mesh` LODs).
  - Casos reales o benchmarks documentados de reconstrucción de trimesh en runtime en Godot/Unity/Unreal en headsets standalone (Quest 3 / PICO 4 Ultra).
- **Qué cuenta como respuesta suficiente:** Un diseño de arquitectura de pipeline concreto para `OpenXRBdSpatialSensingExtension` + `PicoSpatialMeshManager` + `SpatialEnvironment` con cifras objetivo (presupuesto ms/frame, límite de triángulos, intervalo de polling, criterio de freeze), tabla comparativa `Planes vs. Scene Capture vs. Live Mesh` y patrón probado para eliminar bloqueos del hilo principal al actualizar colisionadores.

---

### [Prioridad 2 — T2] UX de escaneo rápido, onboarding espacial y recuperación de habitación

- **Por qué importa para este proyecto:** Arrancar el escaneo automáticamente en segundo plano sin explicar al usuario qué pasa produce retrasos, huecos invisibles en la oclusión y consumo energético constante. El proyecto necesita un flujo UX ágil (segundos, no minutos) para iniciar en frío, aprovechar escaneos previos del OS, ofrecer escaneo rápido guiado solo cuando hace falta y recuperarse si el usuario se mueve a otra habitación o cambia muebles.
- **Preguntas concretas:**
  1. ¿Cuáles son los patrones de UX estándar de la industria (Meta Quest 3 / Horizon OS, Apple visionOS, PICO OS, Magic Leap 2) para decidir entre *escaneo silencioso progresivo*, *reutilización de captura del OS* y *escaneo guiado explícito bajo demanda*?
  2. Cuando se requiere un escaneo rápido guiado en app, ¿cuál es la duración máxima tolerable (en segundos), qué señales visuales/auditivas guían eficazmente la cabeza del usuario (pulsos radiales, malla efímera por proximidad, indicador de cobertura por zona/superficie) y cómo evitar mareo o fatiga de cuello durante el escaneo?
  3. ¿Cómo comunicar estados intermedios y degradación elegante (habitación no escaneada, escaneo parcial donde faltan paredes/mesas, permiso `SPATIAL_DATA` denegado, o fallo de relocalización) sin bloquear el acceso inmediato al espacio de trabajo?
  4. ¿Cuándo y cómo debe congelarse el escaneo automáticamente tras lograr cobertura suficiente, y qué disparador UX limpio (botón/gesto/comando de voz "re-escanear mesa/zona") conviene para actualizar solo un área modificada?
  5. ¿Qué antipatrones de UX de escaneo generan mayor abandono o frustración reportados por usuarios y desarrolladores en MR (ej. obligar a escanear toda la casa antes de abrir la app, dejar el wireframe visible, reiniciar el escaneo al volver de standby)?
- **Fuentes objetivo:**
  - Meta Horizon OS / Presence Platform Mixed Reality Design Guidelines (Space Setup, Scene Capture UX, Dynamic Mesh UX).
  - Apple visionOS Human Interface Guidelines (Spatial Layout, World Tracking, Privacy/Onboarding).
  - PICO MR Design Guidelines / PICO OS Space Setup documentation.
  - Android XR Design Guidelines & Microsoft HoloLens 2 / MRTK3 Spatial Mapping UX guidelines.
  - Postmortems, charlas GDC/Connect y discusiones de comunidad (r/mixedreality, r/OculusQuest, r/PicoXR, blogs de estudios MR).
- **Evidencia concreta requerida:**
  - Tiempos de referencia (segundos hasta primera interacción útil, duración óptima de escaneo guiado).
  - Ejemplos concretos de apps comerciales de productividad/MR (p. ej. Immersed, Virtual Desktop, Figmin XR, Demeo, First Encounters, visionOS apps) analizando su flujo de entrada y cobertura de habitación.
  - Criterios medibles de "cobertura suficiente" (p. ej. plano de suelo + al menos 1 superficie horizontal/mesa o pared frontal en cono de trabajo).
- **Qué cuenta como respuesta suficiente:** Un diagrama de estados UX completo del ciclo de vida del mapeo (primer inicio → carga de captura OS / fallback progresivo → escaneo rápido opcional → estado congelado → re-escaneo puntual → cambio de habitación), con reglas de tiempo, señales visuales recomendadas y lista de antipatrones documentados.

---

### [Prioridad 3 — T3] Oclusión virtual-real, profundidad dinámica y registro visual-físico

- **Por qué importa para este proyecto:** Actualmente el proyecto solo ocluye usando el mesh estático con un shader duro (`depth_draw_always, shadow_to_opacity`) y `render_priority = -10`. Eso deja sin resolver cuatro problemas críticos de MR: (a) manos reales y personas en movimiento quedan detrás de paneles virtuales porque el mesh estático no las sigue en tiempo real; (b) `OpenXRCompositionLayerQuad` (usado por `spatial_web_panel_3d.gd`) se compone fuera del depth buffer de la escena salvo integración explícita; (c) bordes de oclusión duros y desfasados generan incomodidad estereoscópica; (d) faltan sombras de contacto e iluminación coherente sobre el passthrough para que los objetos parezcan realmente apoyados en la habitación.
- **Preguntas concretas:**
  1. En PICO 4 Ultra (sensor iToF + cámaras estéreo + OpenXR 1.1.54), ¿qué APIs/extensiones de profundidad dinámica u oclusión en tiempo real existen (ej. depth map por frame, `XR_META_environment_depth` equivalente en PICO, SecureMR depth, o hand-mesh occlusion como fallback) y cuáles son accesibles desde Godot 4.7.2 + GDExtension?
  2. ¿Cómo resolver la oclusión correcta de `OpenXRCompositionLayerQuad` (panel web) frente a superficies reales y manos en OpenXR/Godot (ej. `XR_KHR_composition_layer_depth`, *alpha punch-through* / *hole-punching*, orden de capas de composición o fallback a quad en escena cuando un objeto real ocluye el panel)?
  3. ¿Qué técnicas de shader son viables en Godot Mobile Renderer (Vulkan ARM64) para lograr **oclusión suave (*soft/feathered occlusion*)**, evitar *Z-fighting* y reducir artefactos de profundidad con el mesh espacial sin exceder el presupuesto GPU?
  4. ¿Cómo implementar **sombras de contacto / *cast shadows* y reflejos/iluminación ambiental aproximada** sobre superficies reales en passthrough `alpha_blend` (más allá de `shadow_to_opacity` básico), y qué costo tiene en mobile XR?
  5. ¿Qué tolerancias de error de registro espacial (en mm/cm y grados) son perceptibles por el usuario, y cómo mitigar el desajuste visual (*drift* y latencia de passthrough vs. render) mediante offset de profundidad, *depth bias*, y oclusión específica de la malla de manos (`XRHandModifier3D`)?
- **Fuentes objetivo:**
  - Documentación PICO Developer (Depth / Occlusion / Passthrough / Composition Layers en PICO 4 Ultra).
  - Especificaciones Khronos OpenXR (`XR_KHR_composition_layer_depth`, `XR_META_environment_depth`, `XR_FB_composition_layer_alpha_blend`, `XR_EXT_hand_tracking`).
  - Documentación Godot 4.x (`OpenXRCompositionLayerQuad`, `alpha_blend`, `shadow_to_opacity`, shaders Mobile Vulkan) y `GodotVR/godot_openxr_vendors` (PRs/issues sobre environment depth, hole punching, occlusion shaders).
  - Meta Depth API / Soft Occlusion technical blogs & papers académicos (IEEE ISMAR / CHI / SIGGRAPH sobre percepción de oclusión y sombras de contacto en AR/MR).
- **Evidencia concreta requerida:**
  - Matriz de disponibilidad de APIs en PICO 4 Ultra + Godot 4.7.2 (confirmado disponible vs. no expuesto vs. workaround).
  - Técnicas concretas de shader/compositor (con costos aproximados de GPU/bandwidth y orden de renderizado).
  - Datos de estudios de percepción sobre impacto de sombras de contacto y errores de oclusión binocular en confort visual.
- **Qué cuenta como respuesta suficiente:** Una estrategia por capas de oclusión y registro para este proyecto (estática por mesh + manos por esqueleto/profundidad + solución explícita para `OpenXRCompositionLayerQuad` + sombras de contacto sobre passthrough), especificando exactamente qué es posible hoy en PICO 4 Ultra / Godot 4.7.2 y qué requiere workaround.

---

### [Prioridad 4 — T4] Anclaje a superficies reales, snapping magnético y persistencia espacial

- **Por qué importa para este proyecto:** Hoy `spatial_panel_3d.gd` apenas aplica un desplazamiento simple a pared (`0.045 m`) y `SpatialObjectController` recurre a alturas/distancias fijas (`TABLE_FALLBACK_Y = 0.85`). No existe una mecánica refinada de *magnetic surface snapping* con previsualización, ni reglas claras de cómo convive el anclaje a paredes/mesas con el `auto_face_user` existente, ni persistencia robusta de anclas entre sesiones (`XR_BD_spatial_anchor` / OpenXR Spatial Anchors) que sobreviva reinicios o cambios de iluminación.
- **Preguntas concretas:**
  1. ¿Cuáles son las mejores prácticas de UX y matemática para **snapping magnético** a superficies reales (paredes verticales, mesas/escritorios horizontales, superficies inclinadas): umbral de captura, histéresis de despegue (*break-away distance/angle*), offset anti-clipping respecto a la normal, orientación del contenido (alineado a normal + eje Y vertical vs. apoyado en mesa) y previsualización visual (*ghost/reticle/footprint*)?
  2. ¿Cómo debe transicionar un panel/volumen entre el modo **flotante con `auto_face_user`** (billboard/orbital) y el modo **anclado a superficie real** (pared/mesa), incluyendo cómo indicar visualmente que está fijado y cómo despegarlo sin fricción?
  3. En Godot 4.7.2 + PICO 4 Ultra, ¿cuál es el ciclo de vida completo y las limitaciones reales de los **anclas espaciales persistentes** (`OpenXRSpatialAnchorCapability` / `XR_BD_spatial_anchor` / `XR_EXT_spatial_anchor`): límite de anclas simultáneas, cuándo crear un ancla por objeto vs. un ancla raíz por habitación/superficie con offsets locales, y serialización de metadatos?
  4. ¿Cómo manejar la **relocalización al reabrir la app**, el *tracking loss* temporal y el **cambio de habitación** (p. ej. el usuario abre la app en otro cuarto o movió el escritorio): qué debe pasar con los paneles guardados para que nunca queden atrapados dentro de una pared o fuera de vista?
  5. ¿Qué reglas diferenciadas aplican según tipo de contenido del proyecto (panel 2D plano, volumen 3D, visor QuickLook, mapa diorama 3D, nota espacial) al apoyarse en mesa vs. montarse en pared vs. flotar libre?
- **Fuentes objetivo:**
  - Documentación oficial PICO Spatial Anchor (local & persistent anchors, límites, permisos, `XR_BD_spatial_anchor`).
  - Documentación Godot 4.7 (`OpenXRSpatialAnchorCapability`, `XRAnchor3D`, OpenXR Spatial Entities) y `GodotVR/godot_openxr_vendors`.
  - Apple visionOS HIG (Snapping to surfaces, World Anchors, Ornaments/Windows/Volumes) y WWDC sessions de RealityKit / Anchoring.
  - Meta MR Design Guidelines (Spatial Anchors, Scene-aware placement, Best Practices for Anchor Density) y Microsoft MRTK3 (`SurfaceMagnetism`, `WorldLockingTools`).
- **Evidencia concreta requerida:**
  - Umbrales numéricos concretos de snapping (distancia de captura, histéresis de despegue, tolerancia angular para clasificar vertical vs. horizontal, offset mínimo anti-penetración en cm).
  - Reglas de arquitectura de anclas (ratio recomendado anclas/objetos, radio de precisión de un ancla en metros antes de acumular deriva angular).
  - Políticas documentadas de recuperación/relocalización en plataformas reales (visionOS / Horizon OS / HoloLens).
- **Qué cuenta como respuesta suficiente:** Una especificación implementable de máquina de estados de snapping + tabla de reglas por tipo de objeto y superficie + estrategia de persistencia de anclas (esquema de guardado, política de 1 ancla por zona/superficie vs. por objeto, y plan de fallback ante fallo de relocalización).

---

### [Prioridad 5 — T5] Principios de diseño de interacción espacial: ergonomía, tamaños, distancias y confort

- **Por qué importa para este proyecto:** Los parámetros actuales del workspace (`ERGONOMIC_DIST = 1.25 m`, `panel_size = 0.94 × 0.58 m`, botones `56 px ≈ 5.6 cm`, `WALL_MAX_DIST = 3.2 m`) se definieron de forma heurística sin calibración sistemática al hardware de PICO 4 Ultra (~20.6 PPD, ~105° FOV, 90 Hz, focal plane fijo ~1.5–2 m) ni a los distintos regímenes de interacción (tocar un panel apoyado en la mesa a 45 cm vs. leer un panel colgado en la pared a 2.5 m). Sin reglas cuantitativas sólidas aparecen fatiga ocular (VAC), texto ilegible, *gorilla arm* y botones imposibles de pinchar con precisión.
- **Preguntas concretas:**
  1. ¿Cuáles son las zonas ergonómicas de distancia validadas por Apple (visionOS), Meta, PICO, Google (Android XR) y Microsoft (MRTK3) — *near-field* (toque directo), *mid-field* (trabajo principal), *far-field* (paredes/ambiente) — y cómo impacta el **conflicto vergencia-acomodación (VAC)** en la distancia mínima segura para lectura sostenida?
  2. Calibrado a la densidad angular de PICO 4 Ultra (~20–21 PPD), ¿qué **tamaño angular mínimo y óptimo** (en grados, *dmm* — milímetros independientes de distancia — y píxeles en `SubViewport`) se exige para texto de cuerpo, encabezados, íconos y áreas táctiles/clicables (*hit targets*) tanto en interacción directa como indirecta por rayo/pinza?
  3. ¿Qué rangos angulares de **campo de visión y postura cervical** (yaw/pitch horizontal y vertical respecto al horizonte ocular) minimizan la fatiga de cuello y ojos al distribuir múltiples paneles, menús y objetos anclados en la habitación?
  4. ¿Cómo prevenir el síndrome de ***gorilla arm*** y la fatiga de hombros/muñecas en sesiones de productividad de >20 minutos (altura de reposo de manos, postura apoyada en escritorio real, interacción indirecta con manos bajas vs. toque directo solo en micro-interacciones)?
  5. ¿Cuándo y cómo aplicar **escalado dinámico por distancia (*angular size constancy*)** frente a **tamaño físico fijo en metros** (p. ej. paneles UI vs. objetos/volúmenes 3D apoyados en una mesa real), y qué reglas de velocidad/aceleración de animación previenen mareo en MR?
- **Fuentes objetivo:**
  - Apple visionOS Human Interface Guidelines (Spatial Layout, Typography, Eyes & Hands Ergonomics, Comfort).
  - Meta Quest / Horizon OS Design Guidelines (Interaction Distance, Typography & Legibility, Comfort, Hand Tracking Ergonomics).
  - PICO Spatial UI / Interaction Design Guidelines.
  - Google Android XR Design Guidelines (Spatial UI, `dmm`, target sizes, viewing distances).
  - Microsoft Mixed Reality Design Docs (Comfort, Text in Unity/MR, Hologram stability, Near vs. Far interaction) y literatura de ergonomía HCI/XR (estudios sobre *gorilla arm*, VAC, Fitts's Law en 3D).
- **Evidencia concreta requerida:**
  - Tablas numéricas comparativas con valores exactos (distancias en m, ángulos en grados, tamaños en mm/dmm/arcmin, PPD efectivo, márgenes de hit targets, pitch de descanso).
  - Fórmulas explícitas de conversión `tamaño angular (grados / dmm)` ↔ `metros a distancia D` ↔ `píxeles de SubViewport` para PICO 4 Ultra.
  - Evidencia de estudios/guías oficiales que justiquen cada límite (no opiniones sueltas).
- **Qué cuenta como respuesta suficiente:** Un prontuario cuantitativo listo para codificar como constantes en `spatial_panel_3d.gd`, `spatial_object_controller.gd` y `visionos_theme.gd`, incluyendo tabla de zonas (near/mid/far), tabla de tipografía y hit targets calibrada a ~20.6 PPD, límites posturales (cuello/brazos/VAC) y regla explícita de cuándo usar escala angular vs. escala física real.

---

### [Prioridad 6 — T6] Interacción directa y física con objetos y mobiliario reales

- **Por qué importa para este proyecto:** El proyecto ya cuenta con 28 etiquetas semánticas nativas (`table`, `screen`, `keyboard`, `mouse`, `laptop`, `chair`, `sofa`, `lamp`, `door`, `window`, `plant`, `human`, etc.) y un stack de visión on-device (`PicoOnDeviceAiManager` en NPU Hexagon + `RoomLayoutBuilder`). Sin embargo, hoy el usuario no puede "aprovechar" los muebles ni los objetos reales como socios de interacción: no hay superficies físicas interactivas (tocar UI apoyada sobre la mesa real usando la rigidez física de la mesa como *passive haptics*), ni acciones contextuales ligadas a objetos reales, ni físicas virtuales que respeten el mobiliario sin atravesarlo o volverse inestables.
- **Preguntas concretas:**
  1. ¿Qué patrones probados existen para usar **superficies físicas reales como *passive haptics*** (p. ej. apoyar un teclado, menú, pad de notas o visor sobre la mesa real o pared real), y cómo compensar el error vertical de tracking de manos y plano (típicamente 1–3 cm) para que el toque se sienta preciso y no frustrante?
  2. ¿Cómo diseñar **interacciones contextuales ancladas a objetos reales identificados semánticamente** (mesa/escritorio → modo trabajo apoyado; monitor/laptop real → extensión de pantallas virtuales alrededor sin tapar la pantalla física; silla/sofá → recuadre ergonómico sentado; puerta/ventana → zona libre de clutter)?
  3. ¿Qué modelos de **física virtual-real** funcionan mejor en MR de productividad (objetos apoyados/deslizables sobre mesas reales, restricción contra penetración en paredes/muebles, gravedad selectiva vs. levitación controlada) sin causar *jitter*, rebote infinito ni explosiones de colisión sobre mallas ruidosas?
  4. ¿Cómo gestionar de forma segura y no intrusiva **objetos reales dinámicos** (una taza o notebook que el usuario mueve en la mesa, una silla corrida) y **personas reales** (`SEMANTIC_LABEL_HUMAN` / movimiento) que entran en el espacio ocupado por contenido virtual?
  5. ¿Cuál es el equilibrio práctico entre usar las **28 etiquetas semánticas del runtime PICO** (`XR_BD_spatial_scene` / `XR_BD_spatial_mesh`) frente a enriquecer con **detección on-device NPU (YOLO) o VLM** para interacciones con objetos pequeños (lámparas, libros, tazas, controles) que el mesh espacial no resuelve bien?
- **Fuentes objetivo:**
  - Literatura HCI/XR (CHI, UIST, IEEE VR/ISMAR) sobre *Passive Haptics*, *Opportunistic Interfaces*, *Annexing Reality*, *Scene-Aware MR* y *Touch on Physical Surfaces in AR/VR*.
  - Meta Presence Platform / Scene Understanding & Mixed Reality Utility Kit (MRUK) muestras y documentación (Surface/Furniture interaction, Desk/Keyboard tracking, Physics with Scene Mesh).
  - Apple visionOS / ARKit Scene Reconstruction & tabletop/desk experiences; Google Android XR object/plane interaction docs.
  - Documentación PICO Spatial Sensing (semántica de escena, precisión de planos/cajas 3D y límites de tamaño mínimo de objeto detectable por iToF).
  - Repositorios GitHub de demos MR (Meta MRUK samples, Godot XR Tools / Godot MR demos).
- **Evidencia concreta requerida:**
  - Tolerancias de error medidas (mm/cm) en toque sobre superficies físicas con hand tracking óptico y técnicas de compensación (plano de calibración, offset adaptativo, *snap-to-surface* del dedo virtual, feedback visual/sonoro de contacto).
  - Casos de uso concretos y taxonomía de comportamientos por categoría semántica (`table`, `screen`, `keyboard`, `wall`, `door/window`, `human`).
  - Reglas prácticas de física (capas de colisión, amortiguación, proxy plano vs. trimesh ruidoso) y límites de tamaño/resolución de objetos reales detectables en PICO 4 Ultra.
- **Qué cuenta como respuesta suficiente:** Una matriz `Objeto/Semántica real → Comportamiento espacial recomendado → Sensor/API fuente → Manejo de error/movimiento`, más un protocolo concreto para *passive haptics* en mesa/pared y reglas anti-penetración/física estable en Godot.

---

### [Prioridad 7 — T7] Orquestación multimodal centrada en el ambiente (manos + cabeza/rayo + voz GPT Live)

- **Por qué importa para este proyecto:** Una ventaja única de esta app es combinar un agente de voz en tiempo real (`GPT Live` + `SpatialObjectController` + `SpatialSceneRegistry`) con manos (`hand_pose_engine.gd`), paneles y geometría de la habitación. Pero hoy la voz solo entiende comandos geométricos relativos simples y las manos no retroalimentan el contacto con el entorno real. Unir **deixis multimodal** ("poné esta ventana en *esa* pared", "fijá una nota *ahí* en el escritorio"), **feedback sensorial anclado al ambiente** (audio espacial reflejado/localizado, retículo conformado a la normal real, sustitución háptica) y **arbitraje limpio entre voz, manos y auto-face-user** convierte al ambiente real en un espacio verdaderamente conversacional y directo.
- **Preguntas concretas:**
  1. ¿Qué patrones de **interacción multimodal deíctica** (*Put-That-There*: voz + dirección de mirada/cabeza + apuntado con mano/pinza) presentan menor ambigüedad y latencia percibida al referenciar superficies y objetos reales de la habitación?
  2. ¿Cómo diseñar el **arbitraje de intención y precedencia** entre control manual (agarre/pinza), comportamientos automáticos del entorno (snapping magnético, `auto_face_user`, evasión de colisión) y comandos del agente de voz para que el sistema nunca "pelee" contra el usuario?
  3. Sin háptica física en *bare hand tracking*, ¿qué técnicas de **pseudo-háptica y feedback multisensorial** (audio espacial en el punto de contacto de la superficie real, deformación/halo en el punto de impacto, retículo orientado a la normal de la pared/mesa, micro-desaceleración visual) maximizan la sensación de precisión al interactuar con el entorno?
  4. ¿Qué representación estructurada y compacta del ambiente real (grafo semántico egocéntrico: superficies cercanas, objetos etiquetados, qué hay en el cono de mirada y bajo el rayo) debe exponerse al LLM de voz (GPT Live) para resolver referencias espaciales ambiguas con baja latencia y pocos tokens?
  5. ¿Cómo dar **confirmación, vista previa y deshacer (undo)** seguros cuando un comando de voz mueve o ancla contenido sobre la habitación real (especialmente si el destino está fuera del FOV actual del usuario)?
- **Fuentes objetivo:**
  - Literatura clásica y moderna de interacción multimodal en XR (Bolt "Put-That-There" en XR, CHI/UIST/ISMAR sobre *Gaze+Voice+Gesture* en MR y *LLM-driven Spatial Computing*).
  - Apple visionOS HIG (Multimodal input, Spatial Audio feedback, Indirect gaze+pinch cues) y Meta Interaction SDK (Audio/Visual pseudo-haptics, Poke & Ray surface feedback).
  - Documentación de Godot 4.x sobre `AudioStreamPlayer3D` / espacialización HRTF / `SteamAudio` o buses acústicos para superficies.
  - Blogs de ingeniería y casos reales de asistentes espaciales multimodales en MR (ej. proyectos open-source en GitHub de Spatial Agents / Vision+Voice+SceneGraph).
- **Evidencia concreta requerida:**
  - Reglas de fusión temporal (ventana en ms entre gesto de apuntado/mirada y palabra deíctica "eso/ahí/allá" para desambiguar el blanco).
  - Patrones de pseudo-háptica evaluados empíricamente (qué combinaciones de sonido + visual reducen errores de toque/colocación).
  - Esquema JSON/estructura mínima recomendada de contexto espacial egocéntrico para inyectar a un agente de voz en tiempo real sin disparar latencia.
- **Qué cuenta como respuesta suficiente:** Un modelo de fusión multimodal (reglas de ventana temporal + jerarquía de precedencia `mano > comando explícito > snap/auto-face`), catálogo de señales de feedback en superficie (visual + audio espacial), y esquema de contexto ambiental para `SpatialSceneRegistry` + `SpatialObjectController`.

---

## 3. Qué NO investigar

Para evitar desperdiciar tiempo de investigación en temas ya resueltos, documentados o fuera de alcance, los esbirros **NO deben investigar**:

1. **Setup base de Godot 4.7.2 + PICO 4 Ultra + OpenXR Vendors:** instalación de Gradle, build templates, `AndroidManifest.xml`, renderer setup inicial y ADB ya están resueltos y documentados en `reports/godot-pico4-ultra-mr-guide.md`.
2. **Configuración básica de Passthrough AR (`alpha_blend`):** `XR_ENV_BLEND_MODE_ALPHA_BLEND` + `viewport.transparent_bg = true` ya funcionan en `scripts/xr/xr_manager.gd`. (Solo investigar oclusión, profundidad y sombras *sobre* passthrough en T3.)
3. **Fundamentos de Hand Tracking, filtro 1-Euro y detección básica de gestos (pinch/puño/poke):** ya existen e implementados en `one_euro_filter.gd`, `hand_pose_engine.gd` y `xr_manager.gd`, además de la investigación previa en `reports/hand-gesture-webxr-research.md` y `reports/review-xr-input-interaction.md`. No rehacer taxonomías genéricas de gestos de mano ni algoritmos de suavizado de articulaciones.
4. **Bindings básicos de `XR_BD_spatial_mesh` y `XR_BD_spatial_plane`:** el GDExtension `addons/pico_openxr_spatial` ya implementa polling, futuros OpenXR (`XR_EXT_future`), lectura de triángulos y 28 etiquetas semánticas. Solo investigar optimizaciones, modos alternativos (`spatial_scene`, depth, anchors) y buenas prácticas de consumo.
5. **Infraestructura del agente de voz GPT Live, audio WebRTC/WebSocket, proveedores de IA y prompts genéricos:** `scripts/ai/` ya funciona; en T7 limitar el foco estrictamente a la *interfaz espacial* (deixis, grafo ambiental y arbitraje con el entorno).
6. **Estética visual básica (glassmorphism, paleta pastel/visionOS, shaders decorativos):** ya cubierta en `reports/visual-design-flat-pastel-glass.md` y `visionos_theme.gd`.
7. **Visor QuickLook, mapa diorama 3D, arquitectura interna del navegador web o la versión legacy WebXR (`src/`):** el foco exclusivo es la app nativa Godot 4.7.2 en PICO 4 Ultra y cómo sus elementos interactúan con el **ambiente físico real**.
8. **Soporte multiusuario/colocalización en red (shared spatial anchors entre dos headsets):** fuera del alcance actual salvo mención marginal si afecta al formato de anclas locales persistentes.

---

## 4. Formato de la guía final

Al finalizar las investigaciones de los 7 subtemas, el reporte maestro consolidado (p. ej. `reports/interaction/guia-interaccion-ambiente-mr.md`) deberá seguir esta estructura obligatoria orientada a acción:

1. **Resumen ejecutivo y mapa de decisiones rápidas (1 página):**
   - Los 5 cambios de mayor impacto inmediato en la app actual (ordenados por esfuerzo vs. impacto en FPS y UX).
2. **Reglas numéricas de referencia ("Hoja de constantes"):**
   - Tabla consolidada lista para llevar a código: presupuestos de frame/triángulos/polling (T1), tiempos de escaneo (T2), offsets y bias de oclusión/sombras (T3), umbrales de snapping e histéresis (T4), distancias near/mid/far, tamaños mínimos en grados/dmm/px para ~20.6 PPD, ángulos de confort y VAC (T5), tolerancias de passive haptics (T6) y ventanas temporales de deixis (T7).
3. **Tablas de decisión:**
   - Cuándo usar `Planes` vs. `Scene Capture` vs. `Live Mesh` vs. `Frozen Mesh`.
   - Estrategia de oclusión por tipo de objeto virtual (mesh 3D, panel SubViewport, `OpenXRCompositionLayerQuad`, volumen transparente).
   - Comportamiento por tipo de contenido × superficie real (pared, mesa, piso, aire libre).
   - Estrategia de anclaje y recuperación ante fallo de relocalización o cambio de habitación.
   - Matriz de objeto semántico real → interacción contextual recomendada.
4. **Flujos y máquinas de estado (diagramas ASCII o Mermaid):**
   - Ciclo de vida UX + técnico del escaneo (arranque, carga rápida, escaneo guiado, congelamiento, re-escaneo puntual).
   - Máquina de estados de colocación (`floating/auto-face` ↔ `snap preview` ↔ `surface-locked` ↔ `persistent anchor`).
   - Árbol de arbitraje multimodal (`mano` vs. `voz` vs. `snap/auto-face`).
5. **Catálogo de antipatrones ("Qué NO hacer y por qué"):**
   - Mínimo 10–12 antipatrones concretos agrupados por área (rendimiento, UX escaneo, oclusión, snapping, ergonomía, física con muebles, voz), cada uno con: *síntoma observable*, *causa raíz* y *solución recomendada*.
6. **Checklists accionables:**
   - Checklist de rendimiento del mapeo antes de exportar APK a PICO 4 Ultra.
   - Checklist de ergonomía y confort para revisar cada nuevo panel/volumen.
   - Checklist de validación en habitación real (escaneo en frío, oclusión con mano real y panel web, persistencia tras reinicio, prueba en otra habitación).
7. **Plan de aplicación directa a `godot-spatial-workspace` (Mapeo Hallazgo → Archivo → Cambio):**
   - Tabla explícita que conecte cada recomendación con los archivos reales del repositorio (`openxr_bd_spatial_sensing_extension.h/.cpp`, `pico_spatial_mesh_manager.gd`, `spatial_environment.gd`, `spatial_panel_3d.gd`, `spatial_web_panel_3d.gd`, `spatial_object_controller.gd`, `spatial_scene_registry.gd`, `xr_manager.gd`, `visionos_theme.gd`), indicando qué requiere cambios en C++ (GDExtension) vs. GDScript/Shaders y un orden sugerido de sprints/iteraciones.
8. **Fuentes y nivel de confianza:**
   - Referencias trazables por hallazgo, distinguiendo explícitamente entre *verificado en documentación/API oficial de PICO/Godot/OpenXR*, *respaldado por guías Apple/Meta/Android XR o estudios HCI*, y *hipótesis a validar en dispositivo PICO 4 Ultra*.

---

## 5. Instrucciones operativas para los esbirros

- Guardar cada reporte individual como `reports/interaction/01-mapeo-rendimiento.md` hasta `reports/interaction/07-multimodal-ambiente.md`.
- Citar URLs exactas y versiones (Godot 4.7.x, OpenXR 1.1.x, PICO OS / SDK versión) siempre que se mencione una API o límite numérico.
- Si una API de PICO 4 Ultra (p. ej. profundidad por frame en OpenXR o persistencia de anclas en Godot) **no tiene soporte público documentado o confirmado**, declararlo explícitamente como *brecha / requiere verificación en headset* y proponer el mejor workaround compatible con el stack actual, sin inventar nombres de extensiones ni funciones.

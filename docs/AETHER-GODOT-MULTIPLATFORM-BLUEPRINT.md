# AETHER — Spatial AI Academy (€0) en Godot 4 con Paridad Multi-Dispositivo

> **Objetivo:** replicar al 100 % el recorrido completo de **AETHER — Spatial AI Academy** (9 módulos, 46 lecciones, 6 builds core + 4 builds *signature*) **sin pagar suscripciones, sin Unity ni Unreal**, usando **Godot 4 + OpenXR** sobre [`godot-spatial-workspace`](../godot-spatial-workspace/README.md), con **PICO 4 Ultra como foco principal** y **paridad de experiencia / fallback elegante en los 7 dispositivos**:
>
> **PICO 4 Ultra** *(foco #1)* · **PICO Space Pro (Project Swan)** · **Samsung Galaxy XR** · **Meta Quest 3 / 3S / Pro** · **Meta VR Glasses** · **Apple Vision Pro (visionOS)** · **Valve Steam Frame**

> **Nota de transparencia:** el contenido privado de pago de *AETHER — Spatial AI Academy* no está indexado públicamente; este blueprint reconstruye todos los módulos y los 10 builds descritos en su temario público y página de aterrizaje usando documentación abierta oficial, herramientas gratuitas (€0) y la arquitectura real de este repositorio. Todo comportamiento no probado aún en hardware físico aparece marcado como *(no verificado)*.

---

## 1. Resumen ejecutivo: cómo replicar AETHER (€0) en Godot 4 sobre 7 visores

AETHER se basa en cuatro pasos iterativos (*Understand → Decide → Tell your agent → Check on headset*) usando Claude Code o Codex sobre Windows PowerShell y un visor con passthrough a color. En nuestro workspace ya contamos con todo el bucle gratis:

- **Agente + Motor + CI:** `opencode/free/auto` (o el modelo activo en T3) + **Godot 4.7.2-stable** + `godot_openxr_vendors` `5.2.0-stable` (Carril A) y **Godot 4.8** (`modules/visionos_xr`) cuando salga para visionOS inmersivo (Carril B), según lo detallado en [`docs/CROSS-PLATFORM-GODOT-XR-GUIDE.md`](CROSS-PLATFORM-GODOT-XR-GUIDE.md).
- **Un solo Showcase Hub en `godot-spatial-workspace`:** en lugar de crear 10 repositorios distintos, los 10 builds se montan como **módulos/escenas cargables desde el dock de `system_bars.gd`** dentro del mismo proyecto, compartiendo `SpatialXRManager`, `XRCapabilities`, `XRSpatialAdapter` y la UI estilo visionOS.

### Mapa de los 9 Módulos de AETHER → Estado en el repo

| # | Módulo AETHER | Lecciones | Build(s) equivalente(s) | Estado en `godot-spatial-workspace` | Archivos base existentes |
|---|---|---|---|---|---|
| **01** | Working with coding agents | 10 | Bucle Prompt → Build/CI → ADB → Logcat | ✅ Operativo | [`.github/workflows/build-xr.yml`](../.github/workflows/build-xr.yml) |
| **02** | Your first Quest app *(aquí: 7 visores)* | 5 | **Build 01:** Cristal flotando en tu habitación | ✅ Passthrough base activo | [`xr_manager.gd`](../godot-spatial-workspace/scripts/xr/xr_manager.gd), [`main.tscn`](../godot-spatial-workspace/scenes/main.tscn) |
| **03** | Hands as controllers | 4 | **Build 02:** Agarrar y lanzar · **Build 03:** Elemental Kata · **Build 04:** Estudio musical sobre teclado | ⚠️ Parcial (26 joints dibujados; falta física/poses/MIDI) | [`hand_visuals.gd`](../godot-spatial-workspace/scripts/xr/hand_visuals.gd), [`openxr_action_map.tres`](../godot-spatial-workspace/openxr_action_map.tres) |
| **04** | AI-generated 3D assets | 5 | **Build 05:** Criatura 3D hecha con IA parada en tu piso | ❌ Pendiente | `godot-spatial-workspace/assets/` |
| **05** | Your room as a world | 4 | **Build 06:** Escena sobre mesa + oclusión · **Build 07:** Portal caminable en pared | ⚠️ Parcial (`OpenXRPlaneTracker` detecta planos; falta `depth_draw_always` y portal stencil) | [`spatial_environment.gd`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66) |
| **06** | Voice AI in mixed reality | 2 | **Build 08:** Asistente de voz en tiempo real | ⚠️ Parcial (captura + VAD RMS listos; falta STT/LLM/TTS LAN/nativo) | [`audio_capture_service.gd`](../godot-spatial-workspace/scripts/audio/audio_capture_service.gd) |
| **07** | Performance and shipping | 3 | Profiling 72/90 Hz, foveación, presets y tiendas | ⚠️ Parcial (`foveation_level=0`; bug `pvr.*` en `build-quest`) | [`project.godot`](../godot-spatial-workspace/project.godot), [`export_presets.cfg`](../godot-spatial-workspace/export_presets.cfg) |
| **08** | PC VR or native Quest *(aquí: 7 visores)* | 2 | Dual-mode Standalone vs PC VR Wireless (SteamVR/PICO Connect) | ⚠️ Parcial (solo presets locales/Android) | [`export_presets.cfg`](../godot-spatial-workspace/export_presets.cfg) |
| **09** | Signature AR builds | 11 | **Build 09:** Transformación de habitación · **Build 10:** UI inteligente con Orbe | ⚠️ Parcial (`ThinkingOrb` + `SpatialPanel3D` ya existen; falta shader de habitación y agente real) | [`thinking_orb.gd`](../godot-spatial-workspace/scripts/workspace/thinking_orb.gd), [`spatial_panel_3d.gd`](../godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd) |

---

## 2. Capa de paridad obligatoria para los 7 dispositivos

Para que los 10 builds corran con **la misma experiencia de usuario** sin duplicar lógica ni escenas, todo build debe consumir **cuatro abstracciones compartidas** (arquitectura detallada en [`docs/CROSS-PLATFORM-GODOT-XR-GUIDE.md`](CROSS-PLATFORM-GODOT-XR-GUIDE.md)):

1. **Contrato de input semántico (`SpatialXRManager` + `XRCapabilities`):**
   - Toda mecánica del juego/app lee **`Trigger` (activar)**, **`Grip` (agarrar/mover)**, **`Voice` (hablar)** y **`get_aim_origin/direction()`**, nunca botones específicos de un casco.
   - **3 paradigmas cubiertos:**
     - *Mandos + Rayo:* PICO 4 Ultra, Quest, Steam Frame, Space Pro / Galaxy XR opcional.
     - *Manos ópticas (`XR_EXT_hand_interaction`):* PICO 4 Ultra (**manos XOR mandos**, conmutando por `XRHandTracker.hand_tracking_source`), Space Pro, Galaxy XR, Quest (permite multimodal manos+mandos con `XR_META_simultaneous_hands_and_controllers`).
     - *Gaze + Pinch (Controller-free):* **Apple Vision Pro** (`/user/eyes_ext` + `trigger_click`; sin `grip` nativo → **puño sintetizado** desde los 25 joints del `XRHandTracker` de ARKit) y **Meta VR Glasses** (gaze + pinch obligatorio; exigir mandos bloquea la app en Horizon Store).
2. **`RoomSurfaceProvider` — Oclusión y superficies en 3 niveles:**
   - **Nivel 1 (Depth Map por píxel):** Meta Quest 3/3S (`XR_META_environment_depth`) y Samsung Galaxy XR (`XR_ANDROID_environment_depth` / `OpenXRAndroidSceneMeshing`).
   - **Nivel 2 (Planos y mallas semánticas):** **PICO 4 Ultra / Space Pro** vía `OpenXRPlaneTracker` + `com.picovr.permission.SPATIAL_DATA`, corrigiendo [`spatial_environment.gd:62-66`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66) para escribir profundidad real (`depth_draw_always`) sin tapar el passthrough.
   - **Nivel 3 (Proxy calibrable en 2 puntos):** **Apple Vision Pro** (`visionos_xr` no expone spatial entities/planos) y **Valve Steam Frame** (sin API de planos ni depth). El usuario toca 2 esquinas de su mesa o pared (o acepta un plano por defecto relativo al origen) y `RoomSurfaceProvider` genera el mismo `StaticBody3D` + oclusor virtual.
3. **Zona segura angular `58° × 54°` + escalado por PPD:**
   - Toda la UI principal y menús de los 10 builds se mantienen dentro de **58°×54°** para encajar limpio en **Meta VR Glasses** (`70°×66°` FOV) y escalan densidad `SubViewport` según `per_eye_ppd` (~20 PPD en PICO 4 Ultra vs 37–45 PPD en Meta VR Glasses / Galaxy XR / Space Pro / Vision Pro).
4. **VR Studio Space de primera clase + Higiene de render:**
   - En **Valve Steam Frame** (passthrough **monocromo** sin accesorio Arcturus 5K HDR) y al alternar a VR en **visionOS** / **PICO 4 Ultra**, el entorno pasa limpiamente a un **VR Studio Space** 3D con sky quad que escribe depth.
   - **`XRCamera3D.near = 0.1`** global (obligatorio en visionOS), renderer **`Mobile`** unificado, **`VRS_XR`**, cero lectura de `screen_texture` y **preload de shaders** al inicio (evita stutter móvil y el *kill* de 2 s de CompositorServices en Vision Pro).

---

## 3. Receta técnica y paridad de los 10 Builds (6 Core + 4 Signature)

### Build 01 (M02) — Tu primera app: Cristal flotando en tu habitación

- **Qué construye AETHER:** un cristal 3D translúcido flotando frente al usuario en passthrough a color, desplegado por cable en el visor.
- **Implementación en Godot 4:**
  - Escena hija bajo `XROrigin3D` (o `Workspace`) a `z = -1.2 m, y = 1.35 m` con `MeshInstance3D` (`SphereMesh`/`ArrayMesh` facetado) + shader Fresnel (`render_mode blend_mix, depth_draw_opaque;` sin `screen_texture`) y rotación suave.
  - Activar passthrough vía `OpenXRPicoAdapter` / `SpatialXRManager.set_passthrough(true)` y depurar desde PowerShell:
    ```powershell
    adb install -r builds\pico\spatial_workspace_pico.apk
    adb shell pm grant com.spatialworkspace.pico com.picovr.permission.SPATIAL_DATA
    adb logcat -s godot OpenXR PXRRuntime *:E
    ```
- **Paridad en los 7 dispositivos:**
  - **PICO 4 Ultra / Space Pro:** `ALPHA_BLEND` + `viewport.transparent_bg = true`.
  - **Galaxy XR / Meta Quest:** `ALPHA_BLEND` (`XR_FB_passthrough` en Quest con `HEADSET_CAMERA`).
  - **Meta VR Glasses:** `XR_ENVIRONMENT_BLEND_MODE_OPAQUE` + capa `XR_FB_passthrough`, cristal dentro de zona segura `58°×54°`.
  - **Apple Vision Pro (Godot 4.8):** `IMMERSION_STYLE_MIXED` + fondo `Color(0,0,0,0)` + `XRCamera3D.near = 0.1`.
  - **Valve Steam Frame:** passthrough es monocromo → arranca en **VR Studio Space** con el cristal iluminando una mesa virtual de estudio.
- **Prompt listo para tu agente:**
  > *"En `godot-spatial-workspace`, creá la escena `scenes/builds/crystal_showcase.tscn` con un cristal facetado de baja carga (shader Fresnel móvil sin `screen_texture`) flotando a 1.2 m frente al usuario, rotando suave y reaccionando al `TRIGGER` con un pulso de emisión. Conectala como opción seleccionable desde `system_bars.gd` y precargá su material al arranque para evitar stalls."*

---

### Build 02 (M03-A) — Manos que agarran y lanzan

- **Qué construye AETHER:** tus manos reales toman objetos 3D físicos de la mesa/aire y los lanzan con física realista.
- **Implementación en Godot 4:**
  - Objetos `RigidBody3D` con script `GrabbableObject` usando **`XRHandTracker`** (`get_hand_joint_transform()`) + **`OneEuroFilter`** (para eliminar el jitter óptico de ~30–50 ms antes de calcular velocidades).
  - Durante el agarre (`GRIP` / `grasp`), el objeto sigue el punto de agarre (modo kinemático o interpolación de velocidad lineal/angular); al soltar, se aplica la media ponderada de las últimas 5 muestras de velocidad del buffer circular para lograr lanzamientos predecibles sin que la gravedad/jitter desvíe el tiro.
  - En [`hand_visuals.gd`](../godot-spatial-workspace/scripts/xr/hand_visuals.gd), conmutar visibilidad automáticamente usando `XRHandTracker.hand_tracking_source` (`UNOBSTRUCTED` vs `CONTROLLER`).
- **Paridad en los 7 dispositivos:**
  - **PICO 4 Ultra / Space Pro:** `XR_EXT_hand_interaction` (`grasp/value`) + `OneEuroFilter`. Recordar **manos XOR mandos**.
  - **Meta Quest:** añade colisiones físicas de mano si se habilita `XR_FB_hand_tracking_capsules` y permite usar manos y mandos simultáneamente.
  - **Galaxy XR:** paridad 1:1 vía `XR_EXT_hand_tracking` + `hand_interaction_ext`.
  - **Apple Vision Pro / Meta VR Glasses:** **Force-Grab por Gaze + Puño sintetizado** (miras el cubo con `/user/eyes_ext`, cierras el puño detectado en `XRHandTracker` para agarrar a distancia o de cerca, abres la mano para lanzar).
  - **Valve Steam Frame:** sin hand tracking OpenXR → los Frame Controllers ejecutan el mismo agarre y lanzamiento físico vía `grip` + tracking capacitivo de dedos.
- **Prompt listo para tu agente:**
  > *"Implementá `scripts/xr/one_euro_filter.gd` y `scripts/builds/grabbable_prop.gd` (`RigidBody3D`) integrados con `SpatialXRManager` (`claim_grip`/`release_grip`). Al agarrar con mano (`grasp` o puño sintetizado) o controlador (`grip`), suavizá la pose con OneEuroFilter y guardá un buffer circular de 5 frames de velocidad lineal/angular para aplicar al soltar y lanzar el objeto. Soportá también agarre a distancia por aim ray / `/user/eyes_ext` cuando el objeto esté fuera del alcance de brazo."*

---

### Build 03 (M03-B Signature) — Elemental Kata (juego con manos sin mandos)

- **Qué construye AETHER:** juego de combate/práctica donde **sin controladores**, tus manos lanzan poderes elementales (Fuego, Agua, Tierra, Aire).
- **Implementación en Godot 4:**
  - Crear `scripts/xr/hand_pose_recognizer.gd` consumiendo los **26 joints** (`0..25`) de `XRHandTracker`:
    - **Fuego (Empuje con palma abierta):** dedos extendidos (curl < 35°), normal de palma mirando hacia adelante (`dot(palm_forward, cam_forward) > 0.7`) y velocidad de muñeca > `1.4 m/s` → dispara proyectil + `GPUParticles3D` móvil.
    - **Escudo de Agua / Tierra (Doble palma / Puño cerrado):** curl medio > `120°` (con histéresis de salida `< 90°`) → levanta barrera Fresnel o pilar físico sobre el plano del piso.
    - **Aire / Ráfaga (Pinch + látigo):** `thumb_tip`–`index_tip < 1.5 cm` (salida `> 2.5 cm`) + desplazamiento lateral rápido.
  - Mantener `GPUParticles3D` con ≤ 150 partículas por efecto y shader aditivo simple (sin colisiones de partículas GPU ni lectura de pantalla) para sostener **72 Hz** en XR2 Gen 2.
- **Paridad en los 7 dispositivos:**
  - **PICO 4 Ultra / Space Pro / Galaxy XR / Quest / Vision Pro:** 100 % con manos desnudas (`XRHandTracker` 25–26 joints). En Vision Pro añadir `XRCamera3D.near = 0.1` y precargar los materiales de partículas al arranque para evitar el *kill* de 2 s.
  - **Meta VR Glasses:** mantener la zona de disparo/retícula dentro de `58°×54°` y confirmar objetivos lejanos con `gaze + empuje/pinch`.
  - **Valve Steam Frame:** como no expone hand tracking OpenXR, `HandPoseRecognizer` lee un perfil alternativo basado en **botones/capacitivo + aceleración del Frame Controller** (gatillo = Fuego, agarre = Escudo, botón A+movimiento = Aire), preservando el gameplay completo.
- **Prompt listo para tu agente:**
  > *"Creá `scripts/xr/hand_pose_recognizer.gd` sobre `XRHandTracker` (26 joints suavizados con OneEuroFilter) detectando con histéresis 4 poses: palma-empuje (Fuego), puño (Tierra), doble-palma (Agua) y pinch-swipe (Aire), más fallback a gestos de controlador cuando `capabilities.has_optical_hand_tracking == false`. Construí la escena `scenes/builds/elemental_kata.tscn` con blancos destructibles y `GPUParticles3D` optimizados para 72 Hz."*

---

### Build 04 (M03-C Signature) — Estudio musical flotando sobre tu teclado real

- **Qué construye AETHER:** paneles de sintetizador, pads y visualizadores flotando alineados justo encima de tu teclado MIDI físico mientras tocas.
- **Implementación en Godot 4:**
  - **Entrada MIDI nativa en Godot (`InputEventMIDI`):**
    ```gdscript
    OS.open_midi_inputs() # En _ready()
    # En _input(event): leer event.message (Note On/Off), event.pitch, event.velocity, event.channel
    ```
  - **Conectividad USB-OTG vs LAN Wi-Fi 7:** en Android puro requiere `<uses-feature android:name="android.hardware.usb.host" />` en el manifest si conectas el teclado directo al casco por USB-C; **alternativa universal para los 7 visores** (incluido Vision Pro sin USB MIDI host fácil): pequeño bridge Python/Node en el PC que reenvía MIDI → **WebSocket** (`WebSocketPeer` en Godot) por Wi-Fi 7 (~5 ms RTT) manteniendo compatibilidad 1:1 con los eventos locales.
  - **Calibración rápida de 2 puntos sobre teclado real:** tocas o apuntas la tecla más izquierda (p. ej. Do2) y la más derecha (Do6) con punta del índice / rayo / gaze → calcula `basis`, escala y ancla mediante `XRAnchor3D` (o relativo al origen).
  - **UI reactiva:** instancias de [`spatial_panel_3d.gd`](../godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd) flotando 18 cm arriba y atrás del teclado real (control de sintes, secuenciador, espectrograma ligero con `MultiMeshInstance3D` de barras).
- **Paridad en los 7 dispositivos:**
  - **PICO 4 Ultra / Space Pro / Galaxy XR / Quest:** ves tus dedos y el teclado real a través del passthrough color; los paneles flotan sobre el teclado físico y reaccionan a cada nota (`USB-OTG` o `LAN WebSocket`).
  - **Meta VR Glasses / Apple Vision Pro:** usar el bridge `LAN WebSocket` MIDI + calibración 2 puntos por gaze+pinch (en Vision Pro anclado al origen de sala al no haber anchors persistentes).
  - **Valve Steam Frame:** como el passthrough es monocromo, mostrar **teclado virtual 3D sincronizado 1:1** con `InputEventMIDI` (teclas físicas iluminándose en tiempo real en el Studio Space).
- **Prompt listo para tu agente:**
  > *"Implementá `scripts/builds/midi_studio.gd` que escuche `OS.open_midi_inputs()` (`InputEventMIDI`) y también acepte eventos MIDI JSON por `WebSocketPeer` desde PC en LAN. Agregá una calibración de 2 puntos (extremo izquierdo y derecho del teclado) para alinear un `Node3D` anclado (`XRAnchor3D` si existe) con paneles de sinte/pads y barras reactivas con `MultiMeshInstance3D`. En `capabilities.passthrough_mode == 'mono'`, dibujá además un teclado 3D animado con las notas activas."*

---

### Build 05 (M04) — Criatura 3D generada con IA parada en tu piso

- **Qué construye AETHER:** un modelo 3D generado por IA, limpiado, riggeado, animado y colocado de pie sobre el suelo real de tu habitación con sombra realista.
- **Implementación en Godot 4 + Pipeline gratuito (€0, comercial seguro):**
  1. **Generación:** usar **TRELLIS** (Microsoft, licencia **MIT** comercial ilimitada) o **Hunyuan3D-2** (Tencent Community License, comercial <1M MAU) en Hugging Face Spaces para exportar `.glb` *(evitar tiers gratis de Tripo AI / Meshy en proyectos comerciales por restricciones no-comerciales o conflicto en TOS).*
  2. **Limpieza en Blender (GPL, salida 100 % tuya):** *Decimate* a **≤ 10.000 triángulos**, atlas de textura ≤ 1024×1024 o 2048×2048, exportar **glTF 2.0 (`.glb`)**.
  3. **Rig y animaciones:** packs riggeados **Quaternius** (QAL v1.0 comercial) o **Mixamo** *(licencia comercial verificada solo en fuente secundaria Adobe Community por 403 en FAQ oficial)*.
  4. **Importación XR en Godot 4:** activar en Import **`VRAM Compressed = ON`** (ASTC High Quality vía `import_etc2_astc=true` ya activo en [`project.godot:31`](../godot-spatial-workspace/project.godot#L31)), **`Detect 3D = ON`** (mipmaps automáticos) y **`Mesh LOD`**.
  5. **Colocación y sombra en MR:** usar el plano horizontal más bajo de `OpenXRPlaneTracker` (piso) o `y = 0.0` del `XROrigin3D`; colocar debajo un `QuadMesh` con `shadow_to_opacity` + `DirectionalLight3D` para que proyecte sombra real sobre tu piso passthrough sin oscurecer la habitación.
- **Paridad en los 7 dispositivos:** idéntica en todos (GLB + `AnimationTree` + `VRAM Compressed` ASTC). En PICO 4 Ultra cuidar ≤ 10k tris/objeto y ≤ 50 draw calls/frame; en Space Pro (40–45 PPD) y Vision Pro el `Mesh LOD` aprovecha automáticamente el detalle cercano.
- **Prompt listo para tu agente:**
  > *"Creá `scenes/builds/ai_creature_showcase.tscn` que cargue un `.glb` con `AnimationPlayer`/`AnimationTree` (estados `idle`, `walk`, `react`), busque el plano de piso en `SpatialEnvironment` (con fallback a `y = 0.0` de `XROrigin3D`) y añada un receptor de sombra `shadow_to_opacity` debajo de la criatura. Al hacer `TRIGGER` sobre ella, reproducí la animación `react` con audio espacial."*

---

### Build 06 (M05-A) — Escena room-aware sentada sobre tu mesa real y ocultándose detrás

- **Qué construye AETHER:** objetos y una mini-maqueta se apoyan físicamente sobre tu mesa real y **desaparecen cuando quedan detrás de la mesa, sofá o paredes reales**.
- **Implementación en Godot 4 (y fix crítico en este repo):**
  - En [`spatial_environment.gd:62-66`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66), el shader oclusor actual es:
    ```glsl
    shader_type spatial;
    render_mode unshaded, shadow_to_opacity;
    void fragment() { ALBEDO = vec3(0.0); }
    ```
    Al no escribir al depth buffer (`depth_draw_always`), los planos detectados no ocluyen de forma fiable los objetos detrás.
  - **Fix inmediato para PICO 4 Ultra:** actualizar el material de planos/meshes reales a un oclusor que escriba profundidad antes de los objetos virtuales (`render_priority = -10`, `depth_draw_always`, `ALPHA = 0.0`) y validar en el PICO 4 Ultra tras otorgar `SPATIAL_DATA`.
  - **Hit-test / Colocación sobre mesa:** lanzar rayo desde el puntero contra la capa de física de `SpatialEnvironment` (`StaticBody3D` de planos/mesas); al intersectar una superficie horizontal (`normal.y > 0.85`), apoyar la maqueta usando el `AABB` inferior del objeto.
- **Paridad en los 7 dispositivos (Oclusión en 3 niveles):**
  - **Meta Quest 3/3S:** activar `OpenXRMetaEnvironmentDepth` (`XR_META_environment_depth`) → oclusión automática por profundidad incluso con tus propias manos u objetos no escaneados.
  - **Samsung Galaxy XR:** `XR_EXT_spatial_entity` + `OpenXRAndroidSceneMeshing` (y `XR_ANDROID_environment_depth` si el runtime lo expone).
  - **PICO 4 Ultra / Space Pro:** Nivel 2 (`OpenXRPlaneTracker` + shader con `depth_draw_always` + `SPATIAL_DATA` + Room Capture previo).
  - **Apple Vision Pro / Valve Steam Frame / fallback sin permiso:** Nivel 3 — asistente rápido "Toca 2 esquinas de tu mesa" (o botón "Mesa virtual aquí" a 0.75 m delante) que genera el mismo plano `StaticBody3D` + oclusor, garantizando el 100 % de la física y oclusión detrás del mueble.
- **Prompt listo para tu agente:**
  > *"Refactorizá `scripts/xr/spatial_environment.gd` como `RoomSurfaceProvider`: 1) corregí el shader oclusor en las líneas 62-66 añadiendo `depth_draw_always` y `render_priority = -10` para oclusión real detrás de muebles/paredes sin tapar el passthrough; 2) cuando `capabilities.has_environment_depth` sea true (Quest), conectá `OpenXRMetaEnvironmentDepth`; 3) cuando `capabilities.has_plane_tracking == false` (Vision Pro / Steam Frame / permiso denegado), ofrecé una calibración de mesa en 2 puntos para generar un plano proxy con el mismo colisionador y oclusor."*

---

### Build 07 (M05-B) — Portal caminable en tu pared más grande

- **Qué construye AETHER:** una ventana dimensional se abre en la pared más grande de tu sala y puedes caminar físicamente hacia adentro para entrar en otro mundo.
- **Implementación en Godot 4 (`4.5+` Stencil Buffer nativo):**
  - Seleccionar el mayor plano vertical de `RoomSurfaceProvider` (o colocar el marco del portal frente al usuario a `z = -2.2 m` si no hay planos).
  - **Pass 1 — Máscara de ventana (`render_priority = -2`):** plano sin marco que estampa `1` en el stencil buffer sin pintar sobre el passthrough:
    ```glsl
    shader_type spatial;
    render_mode depth_draw_opaque, unshaded;
    stencil_mode write, compare_always, 1;
    void fragment() { ALBEDO = vec3(0.0); ALPHA = 0.0; }
    ```
  - **Pass 2 — Mundo interior (`render_priority = 0`):** todos los materiales dentro del portal usan `stencil_mode read, compare_equal, 1;` (disponible también sin código en la sección *Stencil* de `BaseMaterial3D`). Además, rodear el exterior del mundo interior con una caja oclusora con `cull_front` o distancia de recorte para que no sobresalga por los costados del marco.
  - **Cruce caminable (Walk-through):** cada frame comprobar el producto escalar `dot(cam_pos - portal_pos, portal_normal)`. Al cambiar de signo dentro del rectángulo del marco, **transicionar a Full Immersion**: desactivar stencil (`stencil_mode disabled`), ocultar passthrough (`set_passthrough(false)` / `IMMERSION_STYLE_FULL`) y dejar que el usuario camine por el mundo virtual (y viceversa al volver a cruzar el umbral).
- **Paridad en los 7 dispositivos:** funciona idéntico por hardware en OpenGL/Vulkan/Metal en los 7 visores porque utiliza el **stencil buffer nativo de Godot 4.5+** (sin costosas cámaras `SubViewport` que rompen estereoscopía). En **Meta VR Glasses** (`58°×54°` FOV) reducir ligeramente la altura del portal o mostrarlo a 2.5 m; en **Steam Frame** al cruzar pasas de *VR Studio Space* al mundo del portal.
- **Prompt listo para tu agente:**
  > *"Creá `scenes/builds/walkable_portal.tscn` usando stencil shaders nativos de Godot 4.5+ (`stencil_mode write, compare_always, 1` en el plano abertura con `ALPHA=0.0` y `stencil_mode read, compare_equal, 1` en el mundo interior). Posicionalo automáticamente sobre el mayor plano vertical de `RoomSurfaceProvider` (o a 2.2 m frente al usuario si no hay planos). Detectá el cruce del plano por `XRCamera3D` (cambio de signo del dot product) para alternar el mundo de stencil a inmersión completa y viceversa."*

---

### Build 08 (M06) + Build 10 (M09-B Signature) — Asistente de voz en tiempo real + UI inteligente con Orbe

- **Qué construye AETHER:** hablas al orbe en tu habitación, escucha en tiempo real, razona con herramientas y responde con voz sintética + panel flotante inteligente.
- **Implementación en Godot 4 sobre el repo actual:**
  - Aprovechar lo ya construido en [`audio_capture_service.gd`](../godot-spatial-workspace/scripts/audio/audio_capture_service.gd) (bus `"Record"`, `AudioEffectCapture`, permiso `RECORD_AUDIO`), [`thinking_orb.gd`](../godot-spatial-workspace/scripts/workspace/thinking_orb.gd) (9 estados cognitivos: `LISTENING`, `WORKING`, `SOLVING`, `SPEAKING`…) y [`spatial_panel_3d.gd`](../godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd).
  - **Arquitectura recomendada para los 7 visores (Cero costo, baja latencia):** cliente `WebSocketPeer` nativo en Godot enviando PCM 16 kHz al detectar voz en `AudioCaptureService` hacia un servidor Python ligero en tu PC LAN (Wi-Fi 7 ~5 ms RTT):
    - **VAD:** `Silero VAD` (~2 MB, <1 ms).
    - **STT:** `faster-whisper` (en PC LAN) o fallback cloud gratis **Groq `whisper-large-v3-turbo`** (20 RPM / 2.000 RPD free).
    - **LLM con Tool Calling:** **Ollama** (`qwen2.5:3b` / `7b`, gratis local) o capas gratis cloud (**OpenRouter `:free`** / **Gemini**) enviando esquema JSON para abrir builds, crear notas espaciales o cambiar entorno.
    - **TTS:** **Piper** (63 MB, voces en español, ~100–300 ms) devolviendo audio PCM/WAV reproducido por `AudioStreamPlayer3D` posicionado en el `ThinkingOrb`.
  - **Alternativa 100 % on-device (Android ARM64 12 GB RAM):** `sherpa-onnx` (NNAPI/QNN) + `whisper.cpp base-q5_0` (142 MB) + `qwen2.5:3b` (1,9 GB) + Piper (63 MB) vía JNI/GDExtension si se necesita funcionar sin PC ni Wi-Fi.
- **Paridad en los 7 dispositivos:** **`WebSocketPeer` + `AudioCaptureService` es 100 % agnóstico del visor** (corre igual en PICO, Quest, Galaxy XR, Steam Frame, Vision Pro y Meta Glasses; en visionOS recordar permiso de micrófono en Info.plist de Xcode y en Quest/PICO el permiso `RECORD_AUDIO` ya incluido en `export_presets.cfg`).
- **Prompt listo para tu agente:**
  > *"Conectá `audio_capture_service.gd` con un nuevo `scripts/ai/voice_ws_client.gd` (`WebSocketPeer`) que envíe los frames PCM capturados al iniciar `speech_detected` y cambie el `ThinkingOrb` a `State.LISTENING` → `State.WORKING` → `State.SOLVING`. Al recibir JSON `{transcript, answer, actions, audio_pcm}` del servidor LAN (`faster-whisper` + `Ollama` + `Piper`), reproducí el audio en el `AudioStreamPlayer3D` del orbe, actualizá `transcript_panel_2d.tscn` y ejecutá tool-calls locales (cambiar build, toggle MR/VR, spawn nota)."*

---

### Build 09 (M09-A Signature) — "Your room becomes another room" (transformación de habitación)

- **Qué construye AETHER:** las paredes, el piso y los muebles reales de tu habitación se transforman visualmente (p. ej. estilo cyberpunk, bosque o nave espacial) mediante una onda expansiva.
- **Implementación en Godot 4:**
  - Crear shader espacial **`room_transform.gdshader`** con **mapeo triplanar en espacio mundo** (`v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz`) —crucial porque los polígonos generados por `OpenXRPlaneTracker` o *Scene Meshing* no tienen UVs artísticas limpias— y una máscara de disolución radial desde la mano/orbe:
    ```glsl
    shader_type spatial;
    uniform vec3 ripple_origin;
    uniform float ripple_radius = 0.0;
    uniform float edge_width = 0.25;
    // Mezcla entre passthrough transparente (ALPHA=0) y textura triplanar + borde brillante emissivo
    ```
  - Al disparar la onda (`TRIGGER` en modo transformación), animar `ripple_radius` de `0.0` a `12.0 m` con `Tween`, revelando progresivamente paredes, piso, techo y muebles cubiertos por el shader sobre la geometría de `RoomSurfaceProvider` (y activando un skybox 360° cuando `ripple_radius` supera las paredes o cuando no hay malla completa).
- **Paridad en los 7 dispositivos:**
  - **Meta Quest 3/3S & Samsung Galaxy XR:** máxima fidelidad gracias a `OpenXRFbSceneManager` / `OpenXRAndroidSceneMeshing` (malla completa + muebles).
  - **PICO 4 Ultra / PICO Space Pro:** se aplica sobre los planos semánticos de `OpenXRPlaneTracker` (paredes, piso, techo, mesa) tras Room Capture + cúpula celeste envolvente donde falten polígonos.
  - **Apple Vision Pro / Valve Steam Frame:** al no haber mallas de habitación nativas, la onda expansiva barre las paredes/piso proxy del **VR Studio Space** logrando exactamente el mismo impacto visual de transición "de tu espacio neutro a otro mundo".
- **Prompt listo para tu agente:**
  > *"Creá `shaders/room_transform_triplanar.gdshader` con proyección triplanar por coordenadas de mundo (`world_pos`) y transición radial (`ripple_origin`, `ripple_radius`, borde luminoso emisivo) que pase de `ALPHA=0.0` (passthrough) a material estilizado opaco. Conectalo a `RoomSurfaceProvider` para aplicarlo a todas las superficies reales o proxy con un botón 'Transformar Sala' en `system_bars.gd`."*

---

## 4. Módulos 07 (Performance & Shipping) y 08 (PC VR vs Native)

| Eje | Standalone Nativo (Foco principal) | PC VR Streaming Wireless *(Módulo 08)* |
|---|---|---|
| **Cómo corre** | APK / binario nativo en el visor (`arm64-v8a` o SteamOS) | PC Windows/Linux renderiza **Forward+** → streaming por **Wi-Fi 7** (PICO Connect, Steam Link / Steam Frame Wireless, Air Link / Virtual Desktop) |
| **Ventaja clave** | **MR real completo** (passthrough color, planos, anchors, hand tracking, baja latencia física) | Gráficos PC (sombras dinámicas, post-proceso, modelos >100k tris) sin límites térmicos del SoC móvil |
| **Limitación crítica** | Presupuesto estricto: **13,89 ms** @ 72 Hz MR en PICO 4 Ultra, fill rate limitado, cero `screen_texture` | **El streaming PC VR no suele transportar MR nativo / spatial entities ni cámaras del visor** (en Steam Frame, Valve confirma explícitamente que MR debe correr localmente) |
| **Recomendación** | Usar **Standalone** para todos los builds MR (01–10) | Usar PC VR únicamente como modo *Studio VR de alta fidelidad* o pruebas rápidas desde el editor Godot en PC |

### Checklist rápido de rendimiento y tiendas (M07)
- **Godot Settings:** renderer `Mobile`, `openxr/foveation_level = 2..3` (`VRS_XR`), `textures/vram_compression/import_etc2_astc = true`, `XRCamera3D.near = 0.1`, preload de todos los shaders.
- **PICO Store (4 Ultra + Space Pro):** 64-bit `arm64-v8a` obligatorio, `minSdkVersion` 29 (si PICO 4/Neo 3) o ≤ 34 (si solo 4 Ultra), `targetSdkVersion ≥ 23`, IARC, política de privacidad pública, revisión 5–7 días laborables.
- **Meta Horizon Store (Quest + Glasses):** preset separado sin `pvr.*`, `HEADSET_CAMERA`, `hand_tracking=2` (Required) y *device targeting* sin exigir mandos si apuntas a Meta VR Glasses (Spring 2027).
- **Play Console Android XR (Galaxy XR):** preset separado con **`Min SDK 34`**, `android.software.xr.api.openxr`, permisos `SCENE_UNDERSTANDING_*` + `HAND/EYE_TRACKING`.
- **Steamworks (Steam Frame):** Linux ARM64 (Steam Linux Runtime 3.0 "Sniper") como principal + APK opcional (`adb_lepton`).
- **App Store (Vision Pro):** requiere **Godot 4.8** + macOS + Xcode + visionOS SDK 26.0.

---

## 5. Matriz consolidada: 10 Builds de AETHER × 7 Dispositivos

| # | Build AETHER | PICO 4 Ultra *(Foco)* | PICO Space Pro *(OS 6)* | Samsung Galaxy XR | Meta Quest 3/3S/Pro | Meta VR Glasses *(2027)* | Apple Vision Pro *(Godot 4.8)* | Valve Steam Frame |
|---|---|---|---|---|---|---|---|---|
| **01** | Cristal en tu habitación | ✅ `ALPHA_BLEND` | ✅ Mismo APK | ✅ `ALPHA_BLEND` | ✅ `XR_FB_passthrough` | ⚠️ Capa FB + `58°×54°` | 🔜 `IMMERSION_STYLE_MIXED` | ⚠️ En VR Studio Space (mono) |
| **02** | Agarrar y lanzar | ✅ Manos XOR mandos | ✅ Manos + ET | ✅ Manos | ✅ Multimodal | ⚠️ Gaze + puño sintético | 🔜 Gaze + puño sintético | ✅ Frame Controllers |
| **03** | Elemental Kata | ✅ 26 joints | ✅ 26 joints | ✅ 26 joints | ✅ 26 joints | ⚠️ FOV compacto | 🔜 25 joints ARKit | ⚠️ Gestos Frame Controllers |
| **04** | Estudio musical MIDI | ✅ Passthrough + OTG/LAN | ✅ Mismo APK | ✅ Passthrough + OTG/LAN | ✅ Passthrough + OTG/LAN | ⚠️ LAN-MIDI + `58°×54°` | 🔜 LAN-MIDI + 2-pt proxy | ⚠️ Teclado 3D en VR Studio |
| **05** | Criatura IA en tu piso | ✅ GLB + plano piso | ✅ Mismo APK | ✅ GLB + plano piso | ✅ GLB + plano/mesh | ⚠️ Escala compacta | 🔜 GLB + piso `y=0` | ✅ GLB en piso VR Studio |
| **06** | Escena en mesa + oclusión | ✅ Planos (`depth_draw_always`) | ✅ Planos / Spatial | ✅ Scene Meshing / Depth | ✅ `ENVIRONMENT_DEPTH` | ⚠️ MRUK / proxy *(no verif.)* | 🔜 Proxy mesa 2-puntos | ⚠️ Proxy mesa 2-puntos |
| **07** | Portal caminable en pared | ✅ Stencil en pared real | ✅ Stencil en pared | ✅ Stencil en pared | ✅ Stencil en pared | ⚠️ Stencil `58°×54°` | 🔜 Stencil sobre pared proxy | ✅ Stencil en pared VR Studio |
| **08** | Asistente de voz en tiempo real | ✅ `WebSocket` LAN / JNI | ✅ Mismo APK | ✅ `WebSocket` LAN | ✅ `WebSocket` LAN | ✅ Voz nativa + `WebSocket` | 🔜 `WebSocket` LAN | ✅ `WebSocket` LAN |
| **09** | Room becomes another room | ✅ Triplanar en planos + sky | ✅ Triplanar en planos | ✅ Triplanar en Scene Mesh | ✅ Triplanar en Scene Mesh | ⚠️ Capas *(no verif.)* | 🔜 Onda sobre VR Studio | ✅ Onda sobre VR Studio |
| **10** | UI inteligente con Orbe | ✅ `ThinkingOrb` + Paneles | ✅ Escala 45 PPD | ✅ Completo | ✅ Completo | ⚠️ Layout `58°×54°` | 🔜 Gaze `/user/eyes_ext` | ✅ Completo en VR Studio |

> Leyenda: **✅** Paridad completa en Godot `4.7.2` · **⚠️** Misma mecánica adaptada vía `XRCapabilities`/`XRSpatialAdapter` (hardware de Meta VR Glasses llega en Spring 2027) · **🔜** Requiere Godot `4.8` (`modules/visionos_xr`).

---

## 6. Plan de ejecución en 6 Sprints (PICO 4 Ultra primero)

1. **Sprint 1 — Cimientos de paridad y fixes críticos (1–2 días):**
   - Actualizar `godot_openxr_vendors` a `5.2.0-stable` en CI y limpiar `pvr.*` de `build-quest`.
   - Aplicar fix `depth_draw_always` en [`spatial_environment.gd:62-66`](../godot-spatial-workspace/scripts/xr/spatial_environment.gd#L62-L66), `XRCamera3D.near = 0.1` en [`main.tscn`](../godot-spatial-workspace/scenes/main.tscn), `foveation_level = 2..3` y preload de shaders.
   - Refactorizar `SpatialXRManager` con `XRCapabilities` + `XRSpatialAdapter` (`OpenXRPicoAdapter` primero) y crear el selector de builds en `system_bars.gd`.
2. **Sprint 2 — Builds 01, 02 y 03 en PICO 4 Ultra (2 días):**
   - Implementar `OneEuroFilter`, agarre/lanzamiento físico (`RigidBody3D`), `HandPoseRecognizer` (4 elementos con histéresis + fallback de mandos) y el cristal Fresnel. Validar en PICO 4 Ultra con `adb install -r` + `pm grant SPATIAL_DATA`.
3. **Sprint 3 — Builds 05, 06 y 07 (Room Awareness, Criatura IA y Portal Stencil, 2–3 días):**
   - Añadir `RoomSurfaceProvider` (3 niveles de oclusión + calibración proxy 2 puntos), importar criatura GLB de **TRELLIS** pasada por Blender + ASTC, y construir el portal caminable con `stencil_mode`.
4. **Sprint 4 — Builds 08, 09 y 10 (Voz LAN, Orbe Agente y Transformación de Sala, 2–3 días):**
   - Conectar `AudioCaptureService` vía `WebSocketPeer` a un servidor Python (`Silero VAD` + `faster-whisper` + `Ollama` + `Piper`) y añadir el shader triplanar radial de transformación de sala.
5. **Sprint 5 — Build 04 + Presets/Adapters Galaxy XR, Meta Quest/Glasses y Steam Frame (2–3 días):**
   - Sumar `InputEventMIDI` + bridge LAN-MIDI, corregir preset Meta Quest (`permissions/camera`, `hand_tracking=2`, safe area `58°×54°`), añadir preset **Samsung Galaxy XR** (`Min SDK 34`) y **Steam Frame** (Linux ARM64 + VR Studio Space).
6. **Sprint 6 — Carril B Apple Vision Pro en Godot 4.8 (3–5 días cuando 4.8 salga o con templates custom):**
   - Conectar `VisionOSAdapter` (`"visionOS"`), lectura de `/user/eyes_ext`, síntesis de puño → `grip`, `Color(0,0,0,0)` + sky depth quad y build Xcode `arm64` con SDK 26.0.

---

## 7. Referencias internas y documentación oficial

### Guías internas del proyecto
- [`docs/CROSS-PLATFORM-GODOT-XR-GUIDE.md`](CROSS-PLATFORM-GODOT-XR-GUIDE.md) — Matriz completa de 7 plataformas, brechas G1–G10 de visionOS, Meta VR Glasses, Steam Frame y arquitectura `Core + XRCapabilities + Adapters`.
- [`docs/PICO-NATIVE-GUIDE.md`](PICO-NATIVE-GUIDE.md) — Referencia profunda PICO 4 Ultra (OpenXR, Sense Pack, hand tracking, assets 3D gratis, voz/IA nativa, profiling y PICO Store).
- [`reports/godot-pico4-ultra-mr-guide.md`](../reports/godot-pico4-ultra-mr-guide.md) — Setup paso a paso Godot 4.7.2 + OpenXR Vendors v5.2.0 para PICO.

### Documentación oficial verificada
- **Godot 4 XR, Stencil, Física y MIDI:** [XR Tutorials](https://docs.godotengine.org/en/stable/tutorials/xr/index.html) · [AR Passthrough](https://docs.godotengine.org/en/stable/tutorials/xr/ar_passthrough.html) · [OpenXR Hand Tracking](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html) · [Spatial Entities](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_spatial_entities.html) · [Importing 3D Scenes (ASTC)](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes.html) · [Mesh LOD](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html) · [InputEventMIDI](https://docs.godotengine.org/en/stable/classes/class_inputeventmidi.html) · [Recording with Microphone](https://docs.godotengine.org/en/stable/tutorials/audio/recording_with_microphone.html)
- **Plugins & Demos XR:** [`godot_openxr_vendors` v5.2.0](https://github.com/GodotVR/godot_openxr_vendors/releases/tag/v5.2.0-stable) · [`godot-xr-tools`](https://github.com/GodotVR/godot-xr-tools) · [`openxr_hand_tracking_demo`](https://github.com/godotengine/godot-demo-projects/tree/master/xr/openxr_hand_tracking_demo) · [`OneEuroFilter`](https://github.com/casiez/OneEuroFilter)
- **Visores (Documentación oficial):** [PICO Developer](https://developer.picoxr.com/) · [PICO Space Pro (CN)](https://www.picoxr.com/cn/products/pico-space-pro/specs) · [Android XR para Godot](https://developer.android.com/develop/xr/godot) · [Meta Horizon Developers](https://developers.meta.com/vr/) · [Meta VR Glasses](https://developers.meta.com/vr/discover/meta-vr-glasses/) · [Valve Steam Frame (Godot)](https://partner.steamgames.com/doc/steamhardware/steamframe/engines/godot) · [Apple visionOS](https://developer.apple.com/visionos/)
- **Assets 3D y Voz gratis:** [TRELLIS](https://github.com/microsoft/TRELLIS) · [Hunyuan3D-2](https://github.com/Tencent-Hunyuan/Hunyuan3D-2) · [Poly Haven](https://polyhaven.com) · [Kenney](https://kenney.nl) · [Quaternius](https://quaternius.com) · [Silero VAD](https://github.com/snakers4/silero-vad) · [whisper.cpp](https://github.com/ggml-org/whisper.cpp) · [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) · [Piper Voices](https://huggingface.co/rhasspy/piper-voices) · [Ollama](https://ollama.com) · [Groq Rate Limits](https://console.groq.com/docs/rate-limits)

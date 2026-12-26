# PICO 4 Ultra: diagnóstico de rendimiento y qué hace distinto el launcher (2026-12-22)

> **Alcance:** análisis forense de los APKs del launcher PICO del dispositivo + profiling de la app Godot en Desktop + optimizaciones aplicadas a la app + guía de medición en visor.
>
> **Estado del visor:** `off_head` (sensor de proximidad en `5.00`). PICO no crea la sesión OpenXR fuera de la cabeza, así que la medición real de FPS/MTP en el visor queda pendiente para una sesión con el visor puesto. El APK nuevo ya está compilado e instalado.

---

## 1. Resumen ejecutivo

1. **El launcher PICO no corre un motor de UI pesado a 90 Hz.** `VRShell2` (Unity 2021.3 IL2CPP) está configurado en **Multiview (single-pass), 72 Hz, sin high-frequency hand tracking, sin adaptive resolution, sin super-resolution/sharpening, sin late latching**, URP con **HDR off, MSAA 2×, renderScale 1.0, SRP Batcher on, dynamic batching off, 1 cascada de sombras a 2048**. `XRShell` es un shell nativo persistente en C++/GLES3 que compone paneles y overlays con shaders mínimos.
2. **Nuestra app no tenía un problema de GPU puro** (`FrmGpu≈9 ms`, `FrmCpu≈3 ms` en la corrida previa de 31–35 FPS); el cuello estaba en CPU del hilo principal / render de UI: **17 SubViewports**, **9 activos redibujando 1,92 Mpx por frame con MSAA 2× en UI 2D**, paneles ocultos que seguían renderizando, raycasts repetidos de chrome/bridge por cada ventana y dedo, y buffers nuevos por frame en las visuales de manos.
3. **Se implementó** renderizado por demanda de paneles (pulso de 10 Hz en reposo, `UPDATE_ALWAYS` solo al interactuar o con contenido vivo), apagado de viewports ocultos incluso por ancestros (barras, proyecto), **MSAA 2D desactivado en toda la UI**, broad-phase local antes de los raycasts multi-salto de GrabBar/CloseOrb y del bridge, caché del frame XR/buffers en visuales de manos, y **pedido seguro de 72 Hz** al runtime OpenXR con log de diagnóstico `XR_DISPLAY`.
4. **Telemetría nueva** en `xr_test_telemetry` y `perf sample`: FPS, monitores de proceso/física, draw calls, primitivas, objetos, memoria y estado de SubViewports (`active`/`always`/píxeles) para medir en cuanto te pongas el visor.

---

## 2. Hallazgos del launcher PICO (decompilación)

Herramientas: APKs extraídos por ADB desde `/system/priv-app/` (`VRShell2.apk` 99 MB, `XRShell.apk` 23 MB, `AppManager`, `LSpace`); `apktool` full decode; `UnityPy` para assets/settings; `Il2CppDumper` para `dump.cs` de IL2CPP; strings/símbolos de `libxrshell.so`.

### 2.1 `VRShell2` (launcher Unity)

- **Motor:** Unity 2021.3.5f1 IL2CPP, `m_GraphicsAPIs=[11]` → **OpenGLES3**.
- **URP asset** (`UniversalRenderPipelineAsset`, `globalgamemanagers.assets`):
  - `m_SupportsHDR = false`
  - `m_MSAA = 2` (**2×**), `m_RenderScale = 1.0`
  - `m_UseSRPBatcher = true`, `m_SupportsDynamicBatching = false`
  - Luz principal: per-pixel, sombras **2048**, **1 cascada**, `m_ShadowDistance = 50`, soft shadows off
  - Luces adicionales: per-pixel, límite **4**, sombras adicionales **off**
  - Color grading LDR, fast sRGB conversion on
- **QualitySettings:** nivel activo **Medium** (6 niveles); `pixelLightCount=1`, sombras 1, `shadowDistance=20`, antiAliasing legacy 4, `lodBias=0.7`, `anisotropicTextures=1`.
- **PlayerSettings:** `m_MTRendering=true`, `gpuSkinning=false`, Linear color space.
- **`PXR_Settings`:** `stereoRenderingModeAndroid = Multiview`, `systemDisplayFrequency = RefreshRate72`, `optimizeBufferDiscards = true`, `enableAppSpaceWarp = false`.
- **Manifest / metadata PICO:** `handtracking=1` (frecuencia estándar; `Hand_Tracking_HighFrequency=0`), `adaptive_resolution=0`, `pvr.SuperResolution=0`, `pvr.NormalSharpening=0`, `pvr.QualitySharpening=0`, `pvr.FixedFoveatedSharpening=0`, `pvr.SelfAdaptiveSharpening=0`, `pvr.LateLatching=0`.
- **`PXR_Manager` en `level0`:** texturas de ojo con `minEyeTextureScale=0.7` / `maxEyeTextureScale=1.26` (adaptive res apagado por manifest); escena con 84 GameObjects y 30 MonoBehaviours.

### 2.2 `XRShell` (shell nativo persistente)

- Proceso de sistema persistente (`uid 1000`), capa Java/Kotlin (`XREngine`, `XREngineThread`, `AndroidSurfaceOverlayHelper`) + renderer nativo C++ en `libxrshell.so` (`XRShell::Renderer`, `PanelManager`, RHI propio `xevol3d` sobre GLES3, `xMesh_GLES3`, `Hand`, `HandCursor`, `ControllerRay`).
- `XREngineThread` corre en un hilo dedicado (prioridad `Process.setThreadPriority(-4)`) y llama `nativeOnFrame()` por frame; los paneles de apps se componen como surfaces/overlays nativos (`PanelManager`, `kMaxOverlayPanelCount72HZ/90HZ`, `gDisplayRate`).
- Assets: shaders GLSL simples para widgets/overlays, mallas livianas de mano/controlador y `ScenesPanels.json` (configuración de paneles/ventanas). No hay árbol de UI 2D pesado redibujándose en un motor completo.

### 2.3 Lecciones aplicables a Godot

| Técnica del launcher | Equivalente en nuestra app |
|---|---|
| 72 Hz fijos (13,89 ms de presupuesto), alineado al compositor VST | Pedir 72 Hz por OpenXR en Android (`set_display_refresh_rate`) y loguear el resultado |
| Multiview single-pass | Godot OpenXR en Android ya usa render multiview |
| UI compuesta en surfaces separadas / paneles estáticos | SubViewports **apagados si están ocultos** y **redibujados solo por demanda** (pulso 10 Hz en reposo) |
| Sin high-frequency hands, adaptive res, super-res, late latching | Manos a frecuencia estándar; no sumar features caras; foveación media fija/dinámica ya configurada en `project.godot` |
| Shaders de UI simples, MSAA puntual | **MSAA 2D off** en todos los SubViewports de UI; el shader de vidrio procedural queda como candidato si la GPU aparece como cuello |
| interacción acotada, sin trabajo por frame innecesario | Broad-phase local antes de raycasts de chrome/bridge; menos allocs por frame en manos |

> El launcher de Meta Quest no estaba en el dispositivo; no hizo falta como fallback porque el análisis de PICO alcanzó para identificar las técnicas concretas.

---

## 3. Hallazgos en nuestra app (antes de los cambios)

Medición Desktop con proyecto `caba-locales` abierto al inicio (144 Hz vsync; `xr_test_telemetry`):

- **Escena:** ~1.655 nodos, 391 recursos, **17 SubViewports** (10 sin proyecto abierto), **9 activos** dibujando **1.919.080 px** por frame.
- **Todos** los viewports de UI tenían `msaa_2d = MSAA_2X` (13 scripts).
- `SystemBars` (Top 1000×100 y Dock 1300×90) quedaba con `render_target_update_mode = UPDATE_ALWAYS` aun con `SystemBars.visible = false` (el `.tscn` trae `update_mode=4` y nadie lo sincronizaba con la visibilidad). Lo mismo podía pasar con paneles dentro de un ancestro oculto (`ProjectWorkspace`), porque ocultar el padre no dispara `NOTIFICATION_VISIBILITY_CHANGED` en los hijos.
- Los paneles visibles (`SpatialPanel3D`, `SpatialWebPanel3D`, `ProjectSpotlightDock`, `SpatialOrganizerShelf3D`) redibujaban su viewport **todos los frames**, aunque el contenido 2D fuera estático (solo cambia al hacer hover/click/dwell, o al actualizar datos).
- **Raycasts redundantes:** `SpatialSurfaceChrome.update_interaction()` corre por ventana visible y por mano; `hit_grab_bar()` e `hit_close_orb()` hacen raycasts "piercing" de hasta **6 saltos** cada uno **aunque la mira pase lejos de la barra/orbe**. `SpatialViewportBridge._raycast()` hace un raycast físico por panel visible y por mano apuntada, y recién después compara el collider. Con 6 paneles de proyecto visibles son decenas de raycasts/hops por frame.
- **Manos:** `hand_visuals._update_hand()` leía 26 joints por mano con `XRServer.get_world_scale()`/`get_reference_frame()` por joint y recreaba el array de posiciones por frame.
- **Shader de vidrio:** `visionos_panel_glass.gdshader` calcula dos `exp()` y un hash `sin()` por fragmento de cada panel en cada ojo (se mantiene por fidelidad visual; medir GPU antes de tocarlo).
- **Línea base PICO (build previa):** `PxrMetric FPS=31–35/90`, `MTP=50–66 ms`, `FrmCpu≈3 ms`, `FrmGpu≈9 ms` → el presupuesto no lo agotaba el GPU puro.

---

## 4. Cambios implementados

| Archivo | Cambio |
|---|---|
| `scripts/ui/spatial_panel_3d.gd` | `_refresh_viewport_update_mode()` por frame: oculto (propio o por ancestro) → `UPDATE_DISABLED`; visible en reposo → pulso `UPDATE_ONCE` cada `0.1 s`; hover/drag/resize/bimanual/near-field/dwell → `UPDATE_ALWAYS`. API `set_continuous_panel_render()` / `request_panel_redraw()`. `msaa_2d = DISABLED`. |
| `scripts/ui/spatial_web_panel_3d.gd` | Render continuo solo con video reproduciéndose, carga de web de escritorio pendiente, overflow abierto, edición de URL o hover de contexto; en reposo cae al pulso del panel. `msaa_2d = DISABLED`. |
| `scripts/ui/system_bars.gd` | Sincroniza `TopViewport`/`DockViewport` con `is_visible_in_tree()` (notificación + tick); ocultas → `UPDATE_DISABLED`; procesa solo si está visible; `msaa_2d = DISABLED`. |
| `scripts/projects/project_spotlight_dock.gd`, `scripts/workspace/spatial_organizer_shelf_3d.gd` | Viewport solo activo mientras el nodo (o su ancestro) está visible; `msaa_2d = DISABLED`. |
| `agent_studio_window.gd`, `spatial_diff_window.gd`, `spatial_files_window.gd`, `spatial_terminal_window.gd`, `spotlight_window_3d.gd`, `sensor_lab_panel_3d.gd`, `spatial_volume_3d.gd`, `hand_palm_menu.gd`, `hand_gauge_menu.gd` | `msaa_2d = DISABLED` en sus SubViewports de UI. |
| `scripts/ui/spatial_surface_chrome.gd` | Guarda cajas locales de `GrabBarCollider` y `CloseOrbCollider`; `_aim_can_hit_local_box()` (slab test local 0..10 m) descarta raycasts antes de `_pierce_ray_for_area()`. |
| `scripts/ui/spatial_viewport_bridge.gd` | `_ray_may_hit_surface()` (slab test local contra el quad + margen) antes del raycast físico de `_raycast()`. |
| `scripts/xr/hand_visuals.gd` | Cachea `XRServer` world scale/reference frame una vez por mano/frame y reutiliza buffer `Array[Vector3]` de 26 joints. |
| `scripts/xr/xr_session_controller.gd` | Al iniciar sesión llama `_configure_xr_display()`: en Android pide **72 Hz** vía `set_display_refresh_rate` si el runtime expone `XR_FB_display_refresh_rate` y la tasa está en `get_available_display_refresh_rates()` (override por env `SPATIAL_XR_REFRESH_RATE`); loguea `XR_DISPLAY: rate=... requested=... target=... available=... | foveation_supported=... level=... dynamic=... render_scale=...`. Todo con `has_method`, sin romper Desktop/RealityKit. |
| `scripts/ai/spatial_xr_test_harness.gd` | `xr_test_telemetry` agrega `perf`: FPS, `process_ms`, `physics_ms`, `navigation_ms`, `objects_in_frame`, `primitives_in_frame`, `draw_calls_in_frame`, `node_count`, `orphan_node_count`, `resource_count`, `video_mem_mb`, `texture_mem_mb`, `buffer_mem_mb`, `static_mem_mb`, `subviewports_total/active/always`, `subviewport_pixels` y `active_subviewports` (path, tamaño, msaa, modo). |
| `tools/pico-agentic-tools/lib/perf.mjs` | `perf sample` agrega `build_id` y un bloque `godot` con min/avg/p95/max de todas las métricas de `perf`. |
| `scripts/workspace/workspace.gd` + `tools/pico-agentic-tools/scenarios/spatial_mesh_and_hands.json` | `BUILD_ID = "2026-12-22-perf-viewport-gating"` y expectativa del escenario actualizada. |

> Nota: no se tocó la lógica de gestos/manos ni el contrato de malla espacial de la build anterior; todo eso sigue cubierto por los tests y el escenario.

---

## 5. Validación

- `scenes/dev/unit_tests_suite.gd`: **309 checks OK**.
- `scenes/dev/pico_ux_test.gd`: **296 checks OK**.
- `scenes/dev/gesture_suite_test.gd`: **118 checks OK**.
- `scenes/dev/demo_smoke_test.gd`: `GODOT_DEMO_SMOKE_TEST_OK`.
- `scenes/dev/project_workspace_smoke_test.gd`: `PROJECT_WORKSPACE_SMOKE_TEST_OK`.
- `python scripts/verify_demo_features.py`: **ALL VERIFICATION SUITES PASSED**.
- `node --test tools/spatial-mcp-bridge/test_bridge.mjs`: **15/15**.
- `node --test tools/pico-agentic-tools/test_pico_tools.mjs`: **7/7**.
- Escenario `spatial_mesh_and_hands.json` en Desktop: **17/17 pasos OK**.
- APK PICO: `builds/pico/SpatialWorkspace-Pico4Ultra.apk` compilado, firmado, alineado e instalado con `-NoLaunch` (proceso previo detenido; sin lanzar fuera de cabeza). Tamaño ~121 MB; build stamp `2026-12-22-perf-viewport-gating`.

### 5.1 Medición Desktop (sin visor, para referencia)

| Métrica (Desktop, ventana 144 Hz) | Antes (proyecto abierto) | Después (proyecto abierto) | Después (sin proyecto) |
|---|---:|---:|---:|
| SubViewports activos (no `DISABLED`) | 9 | 7 en la muestra (5 en `UPDATE_ONCE` + 2 `ALWAYS`) | 0 |
| SubViewports en `UPDATE_ALWAYS` | 9 | **2** (`ProjectGalleryTabs` + `ProjectSpotlightDock`) | 0 |
| Píxeles de SubViewports renderizados por frame | 1.919.080 | ~319.680 fijos + 5 paneles a pulso 10 Hz (~458 k promedio) | 0 |
| `msaa_2d` en viewports de UI | 2× en todos | **0 en todos** | — |
| Draw calls en frame | 290–293 | **130** | 23 |
| Objetos en frame | 1042–1098 | **379** | 52 |
| Primíticas en frame | ~76.7 k | ~63.8 k | 33.958 |
| `RENDER_TEXTURE_MEM_USED` | ~196.9 MB | **143.7 MB** | 126.8 MB |
| `RENDER_VIDEO_MEM_USED` | ~357.9 MB | ~304.7 MB | ~251.2 MB |
| Nodos totales | ~1655 | ~1655 | ~1070 |

- Antes, los 9 viewports activos eran los 6 paneles de `ProjectWorkspace`, `ProjectSpotlightDock` y los 2 de `SystemBars` (estos últimos ocultos pero con `update_mode=4` en el `.tscn`). Después, ocultos → 0; los paneles estándar quedan en `UPDATE_ONCE` (pulso 10 Hz) y solo los dos chicos (galería 680×360 y dock 720×104) siguen en `UPDATE_ALWAYS`.
- `SPATIAL_NO_PROJECT_AUTOLOAD=1`: **0 SubViewports activos / 0 px** (10 totales apagados), 23 draw calls, 52 objetos en frame.
- **Advertencia sobre `Performance.TIME_PROCESS` en Godot 4.7:** en este entorno Desktop el monitor reportó 5–12 ms mientras el frame sin vsync corría a >300–1000 FPS (el frame real era ~1–3 ms). No sirve como ms de pared; usar FPS real, `xrtruntime`, y las métricas de escena/memoria. La telemetría igual expone `process_ms`/`physics_ms` como monitores crudos de Godot.
- En el análisis se probó además el pipeline demo de IA a bordo (cámara simulada 4 Hz + NPU 0.6 s): los `print` de perfilado se quitaron; no quedó código de diagnóstico temporal en la app.

---

## 6. Cómo medir en PICO cuando te pongas el visor

1. Confirmar build y sesión:
   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s PA92Y0QGL7030038G logcat -d -v time | Select-String 'SPATIAL_BUILD|XR: session active|XR_DISPLAY|SpatialMesh:'
   ```
   Debe aparecer `SPATIAL_BUILD: 2026-12-22-perf-viewport-gating`, `XR: session active (...)`, y `XR_DISPLAY: rate=... requested=... available=...`.
2. Abrir la app en el visor (el `-NoLaunch` de la instalación es intencional: fuera de cabeza no se debe lanzar).
3. Muestrear rendimiento 10 s:
   ```powershell
   node tools/pico-agentic-tools/cli.mjs perf sample --seconds 10 --json
   ```
   Leer: `xrtruntime_app_fps`, `xrtruntime_compositor_fps` (debería acercarse a 72), `godot.fps`, `godot.subviewports_always`, `godot.subviewports_active`, `godot.draw_calls_in_frame`, `godot.process_ms`, `godot.texture_mem_mb`, `meminfo`.
4. Correr el escenario real (malla + manos + abrir/mover/cerrar):
   ```powershell
   node tools/pico-agentic-tools/cli.mjs scenario run tools/pico-agentic-tools/scenarios/spatial_mesh_and_hands.json --target pico --json
   ```
5. Si querés comparar 72 Hz vs 90 Hz, ajustar `DEFAULT_ANDROID_REFRESH_RATE` en `scripts/xr/xr_session_controller.gd` (o definir `SPATIAL_XR_REFRESH_RATE` en el entorno de lanzamiento) y reconstruir; el log `XR_DISPLAY` dice qué tasa quedó realmente pedida y disponible.

### Cómo interpretar

- Si `xrtruntime_app_fps` sigue ≈30–35 con `godot.subviewports_always` cerca de 2 y `draw_calls` bajos: el cuello restante está en el pipeline de manos/escena 3D o en el runtime; mirar `XR_DISPLAY` (¿pidió 72?), `FrmCpu/FrmGpu` y probar desactivar manos/gestos opcionales.
- Si `subviewports_always` sube con paneles abiertos: revisar si algún panel quedó en estado "hover" permanente o si `SpatialWebPanel3D` está en `_desktop_web_loading` / video.
- Si `XR_DISPLAY requested=false` y `available` está vacío: el runtime PICO no expone `XR_FB_display_refresh_rate` en esa versión; no es un fallo de la app, el compositor queda en su tasa por defecto.

---

## 7. Próximos pasos recomendados

1. Medir en visor puesto con los comandos de la sección 6 y registrar `PxrMetric` + `perf sample` antes/después de abrir varios paneles.
2. Si GPU sigue siendo el límite: simplificar `visionos_panel_glass.gdshader` (reemplazar `exp()`/hash por gradiente precalculado), bajar resolución de paneles grandes y evaluar `set_render_target_size_multiplier` (mantener 1.0 como el launcher si se ve bien).
3. Si CPU de manos es el límite: perfilar `xr_hand_input_processor` / `hand_pose_engine` / `hand_visuals` en dispositivo; ya hay margen para reutilizar buffers de `read_hand_joints`/radios/flags y limitar módulos opcionales (plantillas/body poses) a demanda.
4. Confirmar en visor la legibilidad del texto con `msaa_2d` desactivado; si hiciera falta, reactivar MSAA 2× solo en el panel enfocado (no en todos).
5. Evaluar agregar tests headless específicos de la política de viewports (oculto por ancestro → `UPDATE_DISABLED`, idle → `UPDATE_ONCE`, hover → `UPDATE_ALWAYS`).

# PICO 4 Ultra: diagnóstico de malla espacial y robustez de manos (2026-12-22)

> **Alcance:** investigación sobre el código actual del repo + logs/estado real del PICO 4 Ultra conectado por ADB + research público con tres pasantes (`subq-savant-1.4-free`, `beam-contributor`, `iceman-contributor-free`).
>
> **Privacidad:** a los pasantes solo se les dieron consignas públicas de investigación web. No recibieron código, rutas, nombres del proyecto, dispositivo ni datos privados. Beam/Iceman son endpoints *Contributor* (entrenan con los datos): por eso sus prompts fueron genéricos y sin ningún dato del proyecto. Sus respuestas se usaron únicamente como notas de fuentes públicas.

---

## 1. Resumen ejecutivo

Al revisar el dispositivo conectado aparecieron **cinco causas reales** que explican los síntomas reportados:

1. **El APK nuevo no era el que estaba corriendo en el PICO.** El proceso `23316` tenía ~36 min de vida a las 02:44 (arrancó ~02:08 GMT) aunque el APK se había instalado a las 02:36:47. La prueba de las 02:37 se hizo con código viejo: no aparece ningún log `SpatialMesh:` ni `XR: session active` de la build nueva. El script de build ahora hace `am force-stop` antes/después de instalar, imprime `SPATIAL_BUILD: 2026-12-22-perf-viewport-gating` al arrancar y lo expone en telemetría.
2. **La malla espacial se escaneaba pero quedaba invisible.** El modo por defecto es `OCCLUSION` y su shader nuevo es *depth-only* (`ALPHA = 0.0`), invisible sobre passthrough. El launcher `Escanear` tenía una copia del flujo que **no** cambiaba a `WIREFRAME` (solo `open_app("scan")` lo hacía); el botón del Spatial Lab llamaba `resume_scanning()` sin cambiar el modo; y un snapshot restaurado también quedaba en oclusión. Ahora **todo inicio de escaneo fuerza `WIREFRAME` si está en oclusión**, el lanzador y la voz usan el mismo flujo, y el temporizador de escaneo recién arranca cuando el provider PICO confirmó `RUNNING` (antes podía consumirse esperando la sesión OpenXR).
3. **La pérdida de tracking de manos liberaba el arrastre/click a los 75 ms.** El logcat real muestra el modo de la mano izquierda alternando `bare_hand → none → bare_hand` con huecos de **0,1 s a 2,65 s**. Con la gracia anterior de 0,16 s y el release de 75 ms, mover/cerrar objetos se cortaba a mitad de gesto y el puntero se apagaba. Ahora hay una ventana de gracia de **0,45 s** que congela pose, puntero, trigger/grip y ownership; solo al expirar se libera limpio. Se agregó además un reset explícito al expirar (necesario cuando el perfil `hand_interaction` sigue activo sin joints).
4. **La zona de reposo bloqueaba el chrome inferior.** `evaluate_hand_rest_zone()` marcaba reposo con solo bajar la palma > 0,48 m (o desviarse > 83° del frente). Los `GrabBar` y `CloseOrb` están abajo (~1,10–1,25 m; con cabeza a 1,6–1,7 m entran en esa zona). En reposo se forzaban `trigger = false`, `grip = false` y `has_valid_aim = false`: resultado directo **no puedo mover ni cerrar ventanas y el puntero desaparece al alcanzar el borde inferior**. Ahora la zona de reposo tiene histéresis (entra 0,48 / sale 0,40), no aplica si la mano está agarrando, apuntando, pinchando, pre-pinchando o hovereando UI, y solo mantiene un límite duro para manos colgando lejos/atrás.
5. **Umbrales de pointing y flags de tracking demasiado estrictos.** `_validate_joint_tracking()` exigía flags de posición en muñeca y palma (y rechazaba flags 0), mientras `_hand_tracker_has_valid_pose()` ya toleraba flags faltantes: una mano podía quedar “válida” para el puntero y “perdida” para el motor de poses. Se unificó el criterio tolerante (solo pérdida si muñeca y palma están explícitamente sin bit de posición) y se relajó la pose `point` (índice claramente más extendido que medio/anular, con histéresis). También se volvió `pico_xr_features/hand_tracking=1` (frecuencia estándar): PICO documenta que 60 Hz mejora movimientos rápidos pero agrega overhead y puede empeorar el suavizado; la app venía corriendo a ~31–35 FPS y conviene validar estabilidad primero.

Todo esto quedó cubierto con tests headless y un **escenario de prueba real/escritorio** (`tools/pico-agentic-tools/scenarios/spatial_mesh_and_hands.json`): **17/17 pasos OK en Desktop**.

---

## 2. Evidencia recolectada

### 2.1 Dispositivo

- `PICO 4 Ultra · PA92Y0QGL7030038G · PICO OS 5.15.7 · Android 14`.
- Permiso `com.picovr.permission.SPATIAL_DATA: granted=true` (no era un problema de permisos).
- Archivo existente en la app: `user://pico_spatial_mesh_snapshot.dat` (34.712 bytes, guardado 01:47) → una captura de malla real ya había funcionado antes.
- En la corrida de las 02:37: `XR: hand=0 mode=none/profile hand_interaction_ext` alternando con `bare_hand`:
  - `12.221 bare → 19.396 none → 20.457 bare → 27.789 none → 27.915 bare → 34.697 none → 37.344 bare → 37.985 none → 38.216 bare`.
  - Huecos: 1,45 s; 7,17 s; 1,06 s; 7,33 s; 0,13 s; 6,78 s; 2,65 s; 0,64 s; 0,23 s.
- PID `23316` con `ELAPSED 36:36` a las 02:44:38 → arrancó 02:08:02, mientras el paquete se actualizó a las 02:36:47. La build nueva no estaba en ejecución.
- `PxrMetric` de esa corrida: `FPS=31–35/90`, `MTP=50–66 ms`, `FrmCpu≈3 ms`, `FrmGpu≈9 ms`.

### 2.2 Código

- `PicoSpatialMeshManager`: modo por defecto `OCCLUSION`; el shader de oclusión actual es `ALPHA=0.0` + `depth_draw_always` (correcto para no tapar passthrough, pero invisible si no se cambia a wireframe/semántico).
- `workspace.gd`: `open_app("scan")` sí pasaba a wireframe; `_on_launcher_entry_activated("scan")` y el comando de voz “escaneo” no.
- `spatial_lab_panel.gd`: el botón de malla llamaba `resume_scanning()` incluso desde `idle` y no cambiaba el modo; el timer de auto-freeze se armaba en `start_quick_scan()` antes de que el provider existiera.
- `xr_manager.gd` / `xr_hand_input_processor.gd`: gracia de 0,16 s; `on_tracking_lost` liberaba trigger/grip a los 75 ms y cancelaba a los 120 ms; `evaluate_hand_rest_zone` sin histéresis ni intención; `update_hand_pointer_state` desarmaba el puntero al primer frame bloqueado.
- `hand_pose_engine.gd`: `_validate_joint_tracking` más estricto que `_hand_tracker_has_valid_pose`; `point` exigía `middle_curl > 0.42` y `ring_curl > 0.42` absolutos.
- `build_and_install_pico.ps1`: no hacía `am force-stop` explícito; en PICO el proceso viejo puede sobrevivir y seguir ejecutando la build anterior.

---

## 3. Qué se implementó

### 3.1 Robustez de manos / puntero / interacción

| Archivo | Cambio |
|---|---|
| `scripts/xr/xr_manager.gd` | `BARE_HAND_MODE_HOLD_SEC = 0.45`; reset limpio al expirar la gracia con emisión de `trigger_changed`/`grip_changed` falsos; wrapper `evaluate_hand_rest_zone` con histéresis/engaged; nuevo `get_hand_tracking_diagnostics(hand)` con flags crudos, fuente, gracia, rest, oclusión, puntero, aim, pose y owners. |
| `scripts/xr/xr_hand_input_processor.gd` | Zona de reposo con histéresis (`0.48` entra / `0.40` sale) + límites duros (`0.80 m`, detrás, >2.4 m) + exención por gesto activo o UI hovereada; `process_bare_hand_pinch` evalúa poses antes del rest-zone; congelamiento de trigger/grip/owner/puntero durante la gracia (`_freeze_hand_during_tracking_grace`); el bloqueo de puntero ya no lo desarma en el primer frame. |
| `scripts/xr/hand_pose_engine.gd` | `_validate_joint_tracking` tolerante y consistente con el manager (flags 0 = desconocidos; solo pérdida si muñeca **y** palma carecen explícitamente de bit de posición); pose `point` relajada con histéresis (`index < 0.36/0.42`, medio/anular > 0.34/0.28 o claramente más flexionados que el índice). |
| `scripts/xr/hand_visuals.gd` | Ya se apoyaba en `is_hand_tracking_grace_active()`; al subir la gracia a 0,45 s las manos dejan de parpadear en huecos normales. |
| `export_presets.cfg` | `pico_xr_features/hand_tracking=1` (frecuencia estándar, sin overhead de 60 Hz) para priorizar estabilidad; reevaluar 60 Hz si se necesita precisión en gestos rápidos. |

### 3.2 Malla espacial testeable

| Archivo | Cambio |
|---|---|
| `scripts/xr/pico_spatial_mesh_manager.gd` | `ensure_scan_visibility()` cambia `OCCLUSION → WIREFRAME` en todo inicio de escaneo (incluye demo); el timer de quick scan arranca en `_on_provider_started` (no antes); `quick_scan_pending`/`scan_timer_remaining` en `get_stats()`; logs de arranque/restauración de snapshot; limpieza de estado pendiente en errores/stop. |
| `scripts/workspace/workspace.gd` | `BUILD_ID` + print `SPATIAL_BUILD:` al inicio; `get_build_id()`; launcher `Escanear` y voz “escaneo” pasan por `open_app("scan")` (abre Spatial Lab, pone wireframe y escanea). |
| `scripts/ui/spatial_lab_panel.gd` | Botón de malla muestra `Escanear` / `Pausar` / `Reanudar` según estado y usa `start_quick_scan(10.0)` (wireframe + timer correcto). |
| `godot-spatial-workspace/build_and_install_pico.ps1` | `am force-stop` antes y después de `adb install -r` para garantizar proceso nuevo. |

### 3.3 Herramientas de prueba y diagnóstico

| Archivo | Cambio |
|---|---|
| `scripts/ai/spatial_xr_test_harness.gd` | Nuevos tools por el bridge: `xr_test_hand_diagnostics` (solo lectura), `xr_test_mesh` (status/start/freeze/clear/set_mode/set_lod/snapshots/room_capture/clear_room_data), `xr_test_close_window`; `xr_test_telemetry` ahora incluye `build_id`, gracia, rest, oclusión, pose, `interaction_kind` y resumen de malla. |
| `scripts/ai/spatial_safety_gate.gd` | Nuevos tools registrados en allow lists de debug. |
| `tools/spatial-mcp-bridge/server.mjs` + `test_bridge.mjs` | Schemas y dispatch de los 3 tools nuevos; tests actualizados (15/15 OK). |
| `tools/pico-agentic-tools/cli.mjs` | `xr hands`, `xr hand-diag`, `xr mesh <action> [json]`, `xr close-window <target>`. |
| `tools/pico-agentic-tools/lib/runner.mjs` | Soporte de `expect` en escenarios (igualdad / `min` / `max` / `oneOf`); levanta el bridge también para `--target pico` y asegura `adb reverse`. |
| `tools/pico-agentic-tools/scenarios/spatial_mesh_and_hands.json` | Escenario de 17 pasos: telemetría/build id, diagnóstico de manos, modo wireframe, escaneo, captura, freeze, abrir/mover/cerrar Spotlight, diagnóstico final. |
| `scenes/dev/unit_tests_suite.gd` | Nuevos checks de flags de tracking, histéresis/engaged del rest-zone, límites duros, diagnóstico de manos, gracia ≥ 0,4 s y cambio automático a wireframe al escanear. |

### 3.4 Validación corrida en Desktop

- `unit_tests_suite.gd`: **309 checks OK**.
- `pico_ux_test.gd`: **296 checks OK**.
- `gesture_suite_test.gd`: **118 checks OK**.
- `demo_smoke_test.gd`: `GODOT_DEMO_SMOKE_TEST_OK`.
- `project_workspace_smoke_test.gd`: `PROJECT_WORKSPACE_SMOKE_TEST_OK`.
- `node --test tools/spatial-mcp-bridge/test_bridge.mjs`: **15/15**.
- `node --test tools/pico-agentic-tools/test_pico_tools.mjs`: **7/7**.
- Escenario `spatial_mesh_and_hands.json` en Desktop (Godot real + bridge): **17/17 pasos OK**, incluye captura `tools/pico-agentic-tools/out/spatial_mesh_test.png` y cierre sintético de Spotlight.

---

## 4. Research público de los pasantes (sin datos privados)

### 4.1 Manos: qué hacen otros SDKs / repos

- **Política de pérdida de tracking con estados**: `TRACKED → GRACE → LOST`; congelar última pose buena durante ventanas cortas (≈100–200 ms para hover/rayo) y más largas para un objeto agarrado (≈300–500 ms). El único valor público concreto hallado para grab es **400 ms** (devlog de BenzAR). Meta recomienda probar la secuencia `tracked → lost → returned → reacquired`; Unity XR Hands expone `trackingAcquired`/`trackingLost`; Unreal (`UHandTrackingFilterComponent`) mantiene última posición con decay.
  - https://developers.meta.com/horizon/design/hands-limitations-mitigations/
  - https://docs.unity.cn/Packages/com.unity.xr.hands@1.9/api/UnityEngine.XR.XRHandSubsystem.html
  - https://developers.meta.com/horizon/documentation/unreal/unreal-sample-hand-gameplay
  - https://benzar.co.uk/devlog/openxr-hand-tracking
- **Pinch con histéresis**: Meta documenta press ≈1,6 cm y release >3 cm (o mínimo +2 cm); ejemplos WebXR usan 1,5/2,5 cm; Unity XR Hands demo usa 0,8/0,3 normalizado.
  - https://developers.meta.com/horizon/design/grab_specs/
  - https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.0/manual/xr-poke-filter.html
  - https://turbl.dev/blog/webxr-hand-tracking-guide
- **Raycasting / multi-modo**: cono de adquisición 10° / salida 20°, dwell 100 ms, fade de rayo 250 ms / cursor 500 ms, supresión de 500 ms al cambiar controlador↔manos; `NearFarInteractor` con `Keep Selected Target Valid` para no cortar selección por pérdida momentánea.
  - https://developers.meta.com/horizon/design/raycasting_specs/
  - https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.0/manual/near-far-interactor.html
- **Estabilización**: One Euro por eje/pose; Unity XRI `XR Transform Stabilizer`; aplicar sobre origen/dirección del rayo, no a joints crudos de gestos rápidos.
  - https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.0/manual/xr-transform-stabilizer.html
  - https://github.com/patrykkalinowski/godot-xr-kit
- **Diagnóstico**: overlay de `tracking_confidence`, `hand_tracking_source`, perfil activo y pinch strength (Godot demo oficial `hand_info.gd`; Meta `HandsDebugOverlay`).
  - https://github.com/godotengine/godot-demo-projects/tree/master/xr/openxr_hand_tracking_demo
  - https://developers.meta.com/horizon/documentation/unity/unity-isdk-hands-debug-overlay/
- **Frecuencia**: PICO documenta que 60 Hz mejora movimientos rápidos pero **agrega overhead**; Meta recomienda frecuencia estándar para UI/apuntado fino.
  - https://developer.picoxr.com/document/unity/hand-tracking/

### 4.2 Malla espacial PICO: prueba y depuración

- Extensiones: `XR_BD_spatial_mesh`, `XR_BD_spatial_sensing`, `XR_BD_spatial_scene`, `XR_BD_spatial_plane`, `XR_BD_spatial_anchor`; la malla en vivo carga ~5 m alrededor del HMD y se genera mirando alrededor; LOD 80/125/250 tri/m²; guardar + apagar provider cuando no se necesita en vivo.
  - https://developer.picoxr.com/document/unity/spatial-mesh/
  - https://developer.picoxr.com/document/unity-openxr/spatial-mesh/
  - https://github.com/Pico-Developer/PICO-Spatial-SDK-Sample-SpatialMesh
- Permiso runtime `com.picovr.permission.SPATIAL_DATA` (manifest + request); degradar si se deniega.
  - https://developer.picoxr.com/document/unity/spatial-data-permission-control/
- Prerrequisitos de Spatial SDK: app en Full Space/Stage, provider activo y suscripción antes de `Start()`; en PICO OS 5 nativo/OpenXR el equivalente práctico es sesión XR activa + provider iniciado (nuestro snapshot previo de 01:47 confirma que funciona en OS 5.15.7).
  - https://developer.picoxr.com/document/spatial-sdk/spatial-mesh/
- Debug visual en otros samples: wireframe semi-transparente, colores por semántica, pool de entidades para `Removed`, Scene Inspector con toggle “Spatial Mesh” en PICO Spatial Editor, PICO Emulator con escena bedroom, `adb pull /sdcard/SceneAnchorData.json`.
  - https://developer.picoxr.com/document/spatial-toolkit/ui-debug
  - https://developer.picoxr.com/document/spatial-toolkit/pico-emulator-ui
  - https://developer.picoxr.com/document/unity/scene-capture
- Nota Godot/PICO: issue público de SIGSEGV en `xrGetSystemProperties` en algunas builds de vendors; nuestra app sí crea sesión OpenXR, así que no aplica directamente, pero conviene revisar si aparece un crash nativo tras actualizar plugin.
  - https://github.com/GodotVR/godot_openxr_vendors/issues/525

### 4.3 Herramientas de test XR reutilizables

- Unity XR Device Simulator (poses de mano por teclado) y XR Hands Gesture Debugger (valores medidos vs target/tolerancia) como modelo de laboratorio; Meta `HandsDebugOverlay`; Godot `openxr_hand_tracking_demo` (`hand_info.gd` + fallback de pose).
  - https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.0/manual/xr-device-simulator-overview.html
  - https://docs.unity3d.com/Packages/com.unity.xr.hands@1.5/manual/gestures/gesture-debugger-ui.html
- Nuestro equivalente local quedó en `SpatialXrTestHarness` + `pico-agentic-tools` + `gesture_lab.tscn` + `pico_ux_test.gd`.

---

## 5. Cómo probar ahora

### 5.1 Desktop (sin visor)

```powershell
& 'D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off --path godot-spatial-workspace --script res://scenes/dev/unit_tests_suite.gd
& 'D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off --path godot-spatial-workspace --script res://scenes/dev/pico_ux_test.gd
& 'D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off --path godot-spatial-workspace --script res://scenes/dev/gesture_suite_test.gd

node tools/pico-agentic-tools/cli.mjs scenario run tools/pico-agentic-tools/scenarios/spatial_mesh_and_hands.json --target desktop --json
```

El escenario levanta solo el bridge y Godot, valida `build_id`, malla wireframe, captura, mover y cerrar Spotlight.

### 5.2 PICO 4 Ultra (cuando el visor está puesto)

1. Compilar e instalar (ahora fuerza proceso nuevo):
   ```powershell
   powershell -ExecutionPolicy Bypass -File godot-spatial-workspace/build_and_install_pico.ps1
   ```
2. Confirmar build nueva:
   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s PA92Y0QGL7030038G logcat -d -v time | Select-String 'SPATIAL_BUILD|SpatialMesh:'
   ```
   Debe aparecer `SPATIAL_BUILD: 2026-12-22-perf-viewport-gating` y `SpatialMesh: manager _ready ...` / `extension loaded ...`.
3. Probar malla manualmente: abrir launcher (mano derecha → Apps) → **Escanear**. Debe abrir Spatial Lab, cambiar a **Wireframe** y mostrar malla cian mientras mirás alrededor; luego `Pausar` congela y guarda snapshot; `Limpiar` borra malla + snapshot.
4. Probar con bridge (sin tocar la UI):
   ```powershell
   node tools/pico-agentic-tools/cli.mjs xr hands --json
   node tools/pico-agentic-tools/cli.mjs xr mesh status --json
   node tools/pico-agentic-tools/cli.mjs xr mesh start '{"duration_sec":10}' --json
   node tools/pico-agentic-tools/cli.mjs scenario run tools/pico-agentic-tools/scenarios/spatial_mesh_and_hands.json --target pico --json
   ```
   (El runner levanta el bridge y configura `adb reverse`; requiere APK debug y la app abierta en el visor.)
5. Diagnóstico de manos en vivo:
   ```powershell
   node tools/pico-agentic-tools/cli.mjs xr hands --json
   ```
   Mirar `diagnostics[0/1]`: `tracker_has_data`, `palm_flags/wrist_flags`, `tracking_grace_active/remaining`, `rest_zone`, `pointer_armed`, `has_valid_aim`, `pose`, `pinch_strength`, `pre_pinch_factor`.
6. Logs: `adb logcat -d -v time | Select-String 'SPATIAL_BUILD|SpatialMesh:|XR: hand='`.

> **Importante:** con el visor fuera de la cabeza (`off_head`, proximidad ≥4) PICO no crea la instancia OpenXR; hay que ponérselo para lanzar/probar en VR. Si se usan manos, los controladores deben quedar fuera de cámara/apagados (PICO hace XOR manos/controladores en OS 5).

---

## 6. Próximos pasos recomendados

1. Validar en visor con el APK nuevo: confirmar build id, modo wireframe y que el snapshot existente se restaura; medir FPS real y `PxrMetric`.
2. Usar `xr hands` durante una sesión real para calibrar con datos PICO: flags que caen, huecos reales, umbrales `point`/`pinch`/`middle_click`, y si conviene volver a 60 Hz (`hand_tracking=2`).
3. Verificar en passthrough real el oclusor depth-only (`ALPHA=0.0`) y el modo semántico/reskin.
4. Completar anclas persistentes (`OpenXRSpatialAnchorCapability.create_new_anchor/persist_anchor`) y limpiar snapshot/layout con una acción única.
5. Si se agregan gestos nuevos, mantenerlos detrás de `xr_test_hand_diagnostics` + `gesture_suite_test` y evaluar snapshots de calibración.

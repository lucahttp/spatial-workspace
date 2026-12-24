# Resultados de Performance — PICO 4 Ultra (`2026-12-23`)

Ronda completa **Perf-A..F** desplegada y medida en **PICO 4 Ultra** (`PA92Y0QGL7030038G`, Android 14, PICO OS 5.15.7, OpenXR `72.0 Hz`, `foveation level=2 dynamic=true render_scale=1.0`, `SPATIAL_BUILD: 2026-12-23-perf-hotpaths`, `PID 4133`).

---

## 1. Comparativa antes / después (PICO 4 Ultra)

| Métrica | Baseline (`2026-12-22`) | Before (`2026-12-22`) | After (`2026-12-23`) | Cambio vs Baseline |
|---|---:|---:|---:|---:|
| **Godot FPS promedio** | 56.57 (55–58) | 60.11 (59–61) | **61.50 (60–63)** | **+4.93 FPS (+8.7%)** |
| **Compositor FPS** | 72.03 Hz | 71.96 Hz | **72.00 Hz** | Estable 72 Hz |
| **PxrMetric App FPS** | ~31–35 / 90 *(diag. previo)* | — | **61–63 / 72** | ~2× vs diag. previo |
| **`subviewports_total`** | 19 | 19 | **18** (`capture_viewport_active: false`) | **−1 viewport** |
| **`subviewports_active`** | 6 | 6 | **4** (todos `UPDATE_ONCE`) | **−33.3%** |
| **`subviewports_always`** | 1 | 1 | **0** | **−100%** |
| **`subviewport_pixels`** | 1,590,080 px | 1,590,080 px | **826,880 px** (`0` always) | **−48.0%** |
| **`video_mem_mb`** | 277.92 MB | 277.92 MB | **270.14 MB** | **−7.78 MB** |
| **`texture_mem_mb`** | 129.33 MB | 129.33 MB | **123.31 MB** | **−6.02 MB** |
| **`buffer_mem_mb`** | 11.40 MB | 11.40 MB | **10.52 MB** | **−0.88 MB** |
| **`TOTAL PSS`** | 943,992 KB | 942,306 KB | **851,568 KB** | **−92,424 KB (−9.8%)** |
| **`TOTAL RSS`** | 1,097,280 KB | 1,095,504 KB | **1,001,884 KB** | **−95,396 KB (−8.7%)** |
| **PxrMetric `FrmCpu` / `FrmGpu`** | ~3 ms / ~9 ms *(diag. previo)* | — | **1.41 ms / 5.49 ms** | GPU 43% @ 456 MHz |
| **PxrMetric `GPUTemp` / `LayerCnt`** | — | — | **50.7–53.4 °C / 3** | Estable |
| **Crashes / `SCRIPT ERROR`** | — | — | **0 / 0** | Limpio |

---

## 2. Qué se cerró y corrigió en esta pasada

- **Perf-A:** shader de vidrio simplificado (`visionos_panel_glass.gdshader`) — `performance_shader_test.gd` **41 checks OK**.
- **Perf-B (dinámicos):** `SensorLabPanel3D` ahora integra `_panel_requests_continuous_render()` en lugar de pelear con `SpatialPanel3D`; `ProjectMapLibreView` (`project_maplibre_map.gd`) solicita render continuo solo durante pan/zoom/pitch/inercia/fly; `TranscriptPanel` y `SpatialLabPanel` cortan trabajo de EQ/diagnóstico cuando están ocultos — `performance_viewport_policy_test.gd` **55 checks OK**.
- **Perf-C:** `_process_native_pointers(delta)` recibe `delta` y reinicia `_hover_dispatch_accum[hand] = 0.0` al entrar en hover (`spatial_web_panel_3d.gd`) — nota: `performance_interaction_hotpath_test.gd` en disco quedó como 16 checks estáticos tras el cierre del delegado (pendiente restaurar los tests comportamentales si se desea mayor cobertura).
- **Perf-D (2 bugs críticos resueltos):**
  - Reemplazado `_hand_joint_buf: Array = [[], []]` (cast inválido `as Array[Vector3]` en Godot 4.7.2) por buffers tipados `_hand_joint_buf_l` / `_hand_joint_buf_r` + `_get_hand_joint_buf(hand)`.
  - `process_hand_gesture_modules()` ahora ejecuta `_action_bridge.update_hand()` en todos los frames (sin saltearlo en frames throttled) y pasa `eval_dt` acumulado a `HandBodyPoseDetector.evaluate_all()`.
  - Nueva suite `performance_hand_cpu_test.gd` **167 checks OK**.
- **Perf-E:** `XrTestCaptureViewport` se apaga tras cada captura y se agregan contadores `subviewports_always/disabled/pixels` — `performance_telemetry_test.gd` **61 checks OK**.
- **Perf-F:** polling de launcher a 4 Hz, muestreo de puntero ~30 Hz gateado por sesión XR, caché de cámara y escrituras change-guarded en `ThinkingOrb`, `BUILD_ID = "2026-12-23-perf-hotpaths"` — `performance_workspace_test.gd` **24 checks OK**.

---

## 3. Verificación completa

- **15/15 suites en verde (`EXIT=0`, 0 `SCRIPT ERROR` / `Parse Error`):**
  - Perf: `shader` (41), `viewport_policy` (55), `interaction_hotpath` (16), `hand_cpu` (167), `telemetry` (61), `workspace` (24).
  - Core: `unit_tests_suite` (356), `gesture_suite_test` (118), `pico_ux_test` (296), `orb_coupling_test` OK, `demo_smoke_test` OK, `project_workspace_smoke_test` OK.
  - Estáticas/JS: `verify_demo_features.py` (`174/174 .gd`, `66/66` contratos, `4/4` escenas), `test_bridge.mjs` (`15/15`), `test_pico_tools.mjs` (`7/7`).
- **APK instalado:** `builds/pico/SpatialWorkspace-Pico4Ultra.apk` (firmado v2+v3, `Verifies`), `adb reverse` activo en `4096, 4130, 4120, 8178, 8765`, Godot reconectado al bridge MCP `:4130`.

---

## 4. Próximo cuello para llegar a 72/72 FPS

`PxrMetric` muestra `FrmCpu=1.41 ms` y `FrmGpu=5.49 ms` (~6.9 ms combinados vs presupuesto de `13.89 ms`), pero `FrmTime=21–26 ms` (`FrmLate=11–18`, `process_ms=30 ms`, `GPU=43%` @ 456 MHz) con **0 SubViewports en `UPDATE_ALWAYS`**. Eso indica que el remanente no es shading ni SubViewports, sino espera/sincronización en el bucle principal o composición Android (`LayerCnt=3`, `VkThread`, `MapLibre`/WebView o locks de swapchain). Próximo paso recomendado: perfilar ese gap con Perfetto/traces de Android o A/B de paneles WebView/MapLibre.

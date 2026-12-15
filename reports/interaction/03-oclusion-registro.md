# T3 — Oclusión virtual-real, profundidad dinámica y registro visual-físico

**Stack:** Godot 4.7.2 (Mobile/Vulkan, ARM64) + `godot_openxr_vendors` + GDExtension `addons/pico_openxr_spatial`; PICO 4 Ultra (XR2 Gen 2, 2160×2160/ojo, 90 Hz, OpenXR 1.1.54). Presupuesto: **11.1 ms/frame**.
**Método:** docs PICO/Godot/Khronos, OpenXR-Inventory (autoreportado por el runtime) y literatura de percepción. Lo no confirmado en dispositivo va como **`[VERIFICAR EN HEADSET]`**.

## 1. Hallazgos clave

1. **No hay depth map por frame accesible en PICO 4 Ultra.** `XR_META_environment_depth` figura *no soportado* (solo "PICO project Swan") y PICO no publica extensión propia de depth. La oclusión dinámica hoy exige workaround (malla + proxy de manos + máscaras SecureMR).
2. **`XR_FB_composition_layer_depth_test` no está disponible en 4 Ultra.** El changelog de PICO Unreal OpenXR 1.6.0 lo declara exclusivo de Swan: en 4 Ultra "sigue haciendo falta el componente de hole-punch". Condiciona todo el panel web.
3. **`spatial_web_panel_3d.gd` no puede ocluirse hoy:** usa `enable_hole_punch = true` con `sort_order = 1` (positivo), cuando el hole punch exige orden negativo; además es incompatible con capas `alpha_blend`. El panel se dibuja siempre sobre manos y objetos reales.
4. **La oclusión estática es dura y sin bias:** `unshaded, depth_draw_always, shadow_to_opacity` escribe profundidad binaria; `shadow_to_opacity` probablemente no hace nada sin `ALPHA` ni iluminación, y `render_priority = -10` no afecta a materiales opacos.
5. **Sombras de contacto = mejor costo/impacto:** en VST AR, sombras **claras** mejoran los juicios de contacto (84–88 % vs. 77–78 % con oscuras); un decal radial claro cuesta ~0.2 ms.

## 2. Matriz API → disponibilidad

| API / capacidad | PICO 4 Ultra | Godot 4.7.2 | Estado en repo | Veredicto |
|---|---|---|---|---|
| `XR_BD_spatial_mesh` | Sí (LOD, 120 ms) | GDExtension propia | Implementado | **Disponible** — oclusión estática |
| `XR_BD_spatial_plane` / `scene` | Sí | GDExtension propia | Implementado | **Disponible** — oclusión barata |
| `XR_KHR_composition_layer_depth` | **Soportado** | `xr/openxr/submit_depth_buffer` (default `false`) | No activado | **Disponible pero caro** (§6); no ocluye passthrough |
| `XR_FB_composition_layer_depth_test` | **No soportado** | Wrapper solo Meta | No usado | **No expuesta** (solo Swan/Meta) |
| `XR_META_environment_depth` | **No soportado** | Vendors plugin | — | **No disponible** |
| Depth por frame "PICO" en OpenXR | Sin extensión pública | — | — | **No existe soporte público** (no inventar nombres) |
| `getDepthMap` (SecureMR, Spatial SDK OS 6, FOV 90°×109°) | Documentado para OS 6 | Requiere Kotlin | No usado | **No expuesta al stack** `[VERIFICAR EN HEADSET]` |
| SecureMR v2 del repo (`UVTo3D`, `Javascript`, readback tensor) | SDK 3.0+ | GDExtension propia | Parcial | **Workaround** para máscaras `[VERIFICAR EN HEADSET]` |
| `XR_BD_human_occlusion_ext` | Solo en volcado comunitario | — | — | **Sin doc pública** `[VERIFICAR EN HEADSET]` |
| `XR_BD_spatial_light_estimation` (registrada, no ratificada) | No reportada | No implementada | — | **Workaround** vía cámara |
| `XR_BD_camera_image` (RGB 640×480@30) | Sí | GDExtension propia | Implementado | **Disponible** (luz/color, no depth fiable) |
| `OpenXRCompositionLayerQuad` + hole punch | Quad soportado | Experimental | Mal configurado | **Workaround** (§3) |
| Proxy de mano esqueletal | `XR_EXT_hand_tracking` | Sí | `hand_visuals.gd` | **Disponible** — única oclusión dinámica real hoy |

## 3. `OpenXRCompositionLayerQuad`

La capa se compone después del render: no entra al depth buffer. Sin depth test de capas, solo quedan:

| Técnica | Efecto | Costo | Límite |
|---|---|---|---|
| `sort_order < 0` + `enable_hole_punch` | Quad transparente llena profundidad; lo que esté delante (malla, proxy) recorta la capa | ~0 | El blog de vendors v5.1 advierte que el hole punch **no va con capas transparentes** (`alpha_blend`) |
| `alpha_blend` + fade global por proximidad | Si un proxy está a <8–10 cm delante, baja el alpha de toda la capa | 0 | No es oclusión por píxel |
| Fallback a quad en escena | Oclusión perfecta por depth buffer | 1 draw + SubViewport | Pierde nitidez de composición |
| `XR_FB_composition_layer_depth_test` | Oclusión por píxel | — | **No disponible** en 4 Ultra |

**Decisión:** Modo A (nitidez): `alpha_blend = true`, `sort_order = 1`, sin punch, + fade por proximidad. Modo B (oclusión): `enable_hole_punch = true`, `sort_order = -1`, `alpha_blend = false`, + proxy de mano con profundidad. `[VERIFICAR EN HEADSET]` aceptación de cada combinación.
Ninguno ocluye la **mano real** del passthrough (el video no está en el depth buffer): la oclusión de manos es siempre virtual.

## 4. Oclusión dinámica

1. **Proxy de mano con profundidad (hoy).** Usar `hand_visuals.gd` con material `depth_draw_always`, `ALBEDO = 0`, sin `ALPHA`, dibujado 1–2 cm delante de la pose. Costo <0.1 ms. Llega tarde respecto al passthrough → predecir con velocidad (1 frame).
2. **Máscara por segmentación SecureMR.** El GDExtension ya expone `XR_PICO_secure_mixed_reality` y `XR_PICO_readback_tensor`; una pipeline de segmentación + readback a textura daría stencil por frame. El header del repo no tiene operador público de depth y la latencia de readback es desconocida: **prototipo, no producción** `[VERIFICAR EN HEADSET]`.
3. **Depth estéreo desde `XR_BD_camera_image`:** 2×640×480@30 Hz, mala calidad en paredes lisas y +8–12 ms; solo *research spike*.
4. **Excluir `human` de la malla estática:** hoy los bloques `human` se hornean y dejan fantasmas al moverse la persona. Regla: no ocluir con `dominant_semantic_name == "human"`.

## 5. Oclusión suave, Z-fighting y bias

La profundidad es binaria por píxel; el "soft edge" se aproxima:

| Nivel | Técnica | Efecto | Costo |
|---|---|---|---|
| 1 | `DEPTH` desplazado + malla inflada 1–2 cm | Quita Z-fighting y "mordidas" del borde | ~0 |
| 2 | `depth_prepass_alpha` + `ALPHA_HASH_SCALE` 0.5–1.5 | Borde dither de 1–2 px, leído como suave a 20.6 PPD | 1 prepass depth-only |
| 3 | Máscara en `SubViewport` ½ res + blur bilateral (5–9 taps) + `CompositorEffect`, usada para **desvanecer alpha** | Borde de 1–2 cm percibido | 0.6–1.2 ms |

El nivel 3 **no ocluye opacos** (solo desvanece paneles/volúmenes); mantener el depth buffer para opacos.

**Bias:** Meta recomienda `_EnvironmentDepthBias ≈ 0.06`, offset **proporcional a la distancia** (a 1 m ≈ 6 cm), porque el error de las depth APIs crece con la distancia. Para mesh iToF estático conviene lo inverso: inflar 1–2 cm. Offsets de panel: 1.5–2.5 cm en pared (hoy 4.5 cm, correcto pero conservador) y 3–8 mm en mesa (donde el contacto importa). Eliminar `render_priority = -10`.

## 6. Sombras de contacto y luz

| Técnica | Cómo | Costo | Nota |
|---|---|---|---|
| `shadow_to_opacity` + plano receptor invisible | Plano transparente sobre la superficie real que solo muestra la sombra | shadow map + 1 draw | Necesita `ALPHA` y luz (hoy no los tiene) |
| **Decal radial claro** | Gradiente 256–512², gris claro, sobre malla/plano | 0.15–0.3 ms por 3 decals; ~1 MB VRAM c/u | **Recomendado** |
| AO de contacto falso | Decal menor y más opaco | +1 draw | Aproxima oclusión ambiental |
| Light estimation real | `XR_BD_spatial_light_estimation` | 0.2–0.5 ms + SH/cubemap | **No implementada** `[VERIFICAR EN HEADSET]` |
| Luz ambiente | Promedio de cámara a 1–2 Hz → `WorldEnvironment` | ~0 | Workaround barato |

Regla: sombra clara, radio ≈1.2× el objeto, opacidad 0.25–0.45, siempre sobre `table`/`floor` detectados.

## 7. Registro: tolerancias y mitigaciones

| Fenómeno | Umbral | A 1 m | Fuente |
|---|---|---|---|
| Panum (fóvea) | 0.1°–0.5° | 1.7–8.7 mm | Lambooij; PMC3490636 |
| Confort estéreo | ~1° de disparidad | zona 0.78–1.40 m | Lambooij 2007 |
| Error de registro tolerable (ojo a 500 mm) | 5 mm de origen → 0–5 mm lateral | — | Holloway 1997 |
| Latencia VST (PTP) | 30–60 ms; Quest 3 ≈44–50; Vision Pro ≈11 | a 1 m/s ⇒ 3–6 cm | SID 10-4 / 45-1; OptoFidelity |

**Lectura:** paneles a 2 m toleran ~1.5–3 cm (0.5–1°); a 30–60 cm solo 5–10 mm (1 cm a 30 cm = **1.9°**, muy visible). Con 30–50 ms de passthrough, mover la cabeza a 0.5 m/s deja 1.5–2.5 cm de desalineación: anclar a `XR_BD_spatial_anchor` (no a la pose de cabeza), predecir el proxy 1 frame, y preferir bordes suaves (el borde duro delata el error). Congelar escaneo (`freeze_scanning()`) durante manipulación evita "pop" de oclusión.

## 8. Costos GPU/bandwidth (estimación, medir antes de decidir)

2 ojos × 2160² ≈ 9.3 Mpix, 90 Hz, LPDDR5 ~68 GB/s.

| Elemento | GPU (ms) | Bandwidth | Nota |
|---|---|---|---|
| Malla en depth-only | 0.2–0.6 | 1–2 GB/s | LOD 1 razonable |
| Depth test por píxel | 0.25–0.5 | 0.1 GB/s | Referencia Swan; no en 4 Ultra |
| Máscara ½ res + blur | 0.6–1.2 | 0.4 GB/s | 4.6 Mpix, 9 taps |
| Dither en oclusión | ~0.05 | 0 | `depth_prepass_alpha` |
| Proxy de mano | <0.1 | 0 | Cobertura pequeña |
| 3 decals 512² | 0.15–0.3 | 0.1 GB/s | 3 MB VRAM |
| `submit_depth_buffer = true` | 0.3–0.6 | **~3.3 GB/s** (37 MB/frame) | Desactiva stencil y no ocluye passthrough → **no activar** |
| Depth 640×480 R16 @30 Hz | — | 18 MB/s | Trivial; el costo es el filtrado |

## 9. Estrategia por capas

| Capa | Objeto | Técnica | Archivo |
|---|---|---|---|
| 0 | Habitación | Depth-only + inflado 1–2 cm, excluir `human`, quitar `render_priority` | `pico_spatial_mesh_manager.gd` |
| 1 | Manos | Proxy con depth + predicción 1 frame | `hand_visuals.gd`, `hand_pose_engine.gd` |
| 2 | Panel web | Modo A/B + fade por proximidad | `spatial_web_panel_3d.gd` |
| 3 | Paneles/volúmenes alpha | Máscara ½ res + blur | nuevo `CompositorEffect` |
| 4 | Sombras | Decal claro + AO falso | `spatial_environment.gd` |
| 5 | Luz | Promedio de cámara → `WorldEnvironment` | `pico_ondevice_ai_manager.gd` |

**Antipatrones:** hole punch con orden positivo; `shadow_to_opacity` sin alpha/luz; `render_priority` en opacos; malla con personas congelada tarde; creer que el depth submit del layer ocluye el passthrough (está debajo de todo).

## 10. Requiere verificación en headset

- `[VERIFICAR EN HEADSET]` Combinaciones hole punch + `alpha_blend` + `sort_order` en PICO 4 Ultra.
- `[VERIFICAR EN HEADSET]` Latencia real de passthrough del 4 Ultra (sin medición pública; cota 30–60 ms).
- `[VERIFICAR EN HEADSET]` Error métrico de la malla `LOD 1` a 0.5/1/2 m (esperado 1–3 cm).
- `[VERIFICAR EN HEADSET]` Invocabilidad de `XR_BD_human_occlusion_ext`.
- `[VERIFICAR EN HEADSET]` Costo real de máscara ½ res y proxy con profiler.

## 11. Fuentes

- Inventario de extensiones (4 Ultra vs. Swan): https://github.khronos.org/OpenXR-Inventory/runtime_extension_support.html
- `XR_KHR_composition_layer_depth`: https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_KHR_composition_layer_depth.html
- `XR_FB_composition_layer_depth_test`: https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_FB_composition_layer_depth_test.html
- `XR_BD_spatial_light_estimation`: https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_light_estimation.html
- Godot `OpenXRCompositionLayer`: https://docs.godotengine.org/en/4.7/classes/class_openxrcompositionlayer.html
- Godot composition layers / hole punching: https://docs.godotengine.org/en/4.7/tutorials/xr/openxr_composition_layers.html
- Godot `submit_depth_buffer`: https://docs.godotengine.org/en/4.7/classes/class_projectsettings.html
- Godot spatial shaders (`depth_prepass_alpha`, `ALPHA_HASH_SCALE`): https://docs.godotengine.org/en/4.7/tutorials/shaders/shader_reference/spatial_shader.html
- Godot depth texture: https://docs.godotengine.org/en/4.7/tutorials/shaders/advanced_postprocessing.html
- Godot XR update mayo 2026 (vendors v5.1): https://godotengine.org/article/godot-xr-update-may-2026/
- Wrapper depth test (Meta): https://godotvr.github.io/godot_openxr_vendors/api/class_openxrfbcompositionlayerdepthtestextension.html
- PICO Unreal OpenXR changelog (depth test solo Swan): https://developer.picoxr.com/document/updates-unreal-openxr/
- PICO CameraPack (depth/occlusion solo `swan`): https://github.com/Pico-Developer/PICO-Unity-SDK-Samples-CameraPack
- Lista comunitaria de extensiones PICO: https://pico.crx.moe/docs/pico-openxr/supported-extensions
- `getDepthMap` SecureMR (90°×109°): https://developer.picoxr.com/spatial-api/6.1.9/spatialml/securemr/com.pico.spatial.ml.securemr/-pipeline/get-depth-map.html
- Meta Depth API (bias 0.06): https://developers.meta.com/vr/documentation/unity/unity-depthapi-occlusions-advanced-usage
- Lambooij 2007 (límite 1°): https://doi.org/10.1117/12.705527
- Panum (0.25–0.5°): https://pmc.ncbi.nlm.nih.gov/articles/PMC3490636/
- Holloway, *Registration Error Analysis for AR*: https://cdr.lib.unc.edu/downloads/r781wr406
- *Stay in Touch!* (sombras claras): https://arxiv.org/abs/2201.01889
- *Shedding Light on Cast Shadows*: https://doi.org/10.1109/tvcg.2021.3097978
- Latencia PTP 30–60 ms: https://sid.org/Portals/sid/Files/SID-Digest/docs/10-4.pdf
- Latencia VST Quest 3: https://sid.org/Portals/sid/Files/SID-Digest/docs/45-1.pdf
- Benchmark passthrough: https://www.optofidelity.com/insights/blogs/apple-vision-pro-benchmark-test-1-see-through-latency-photon-to-photon
- Specs PICO 4 Ultra: https://www.picoxr.com/global/products/pico4-ultra/specs

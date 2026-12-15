# T6 — Interacción directa y física con objetos y mobiliario reales

**Alcance:** contacto y física con el entorno real, no snapping de paneles (T4) ni ergonomía general (T5). El GDExtension enumera 28 valores `XR_SEMANTIC_LABEL_*_BD` (27 útiles + `UNKNOWN`) y puede emitir `scene_entity_updated` (tras `request_scene_query`) con `semantic_labels`, `bounding_box_center/extents`, `bounding_box_2d`, `polygon` y `sphere_radius`. **Ningún GDScript consume esos eventos**: solo se usa `spatial_mesh` y su `dominant_semantic_name`. Peor: al llegar la primera malla se desactivan los colliders de los planos (`spatial_environment.gd`).

## 1. Diagnóstico

- La semántica PICO sirve para escala habitación, no para objetos pequeños ni instancias.
- La física estable exige **dos geometrías**: proxies planos/cajas para apoyo; trimesh solo para impactos rápidos y raycast.
- El passive haptics funciona si el dedo virtual se **detiene** en la superficie; sin bloqueo, el error de mano arruina la sensación.

## 2. Passive haptics en mesa y pared

| Fuente de error | Valor | Consecuencia |
|---|---:|---|
| Punta de dedo (Quest 2/3) | 0,8–1,3 cm | El dedo virtual atraviesa o queda corto |
| Latencia de mano | 45 ms | A 1 m/s, 4,5 cm de desfase aparente |
| Pose de plano/ancla PICO | 0,5–1,5 cm (estimado, **verificar**) | Meseta inclinada o hundida |
| **Total de diseño** | **2–3 cm** | Objetivo táctil ≥ 3 cm; evitar botones < 2 cm |

Protocolo:

1. **Apoyo:** cara superior del `bounding_box` de `TABLE` (o plano horizontal), no el trimesh. En pared, `bounding_box_2d`/plano vertical.
2. **Calibración:** 3 toques separados; offset normal por mínimos cuadrados; corrección ≤ ±3 cm; descartar si el residuo > 1,5 cm.
3. **Histéresis:** hover 15–25 mm; contacto ≤ 8 mm; salida ≥ 20 mm.
4. **Bloqueo:** al contacto, detener la falange distal en el plano (penetración visual ≤ 2 mm) y bloquear la muñeca, como el *touch limiting* de Meta.
5. **Deriva y feedback:** reestimar cada 2 s o al recibir `scene_entity_updated`; α = 0,15, banda muerta 3 mm, corrección ≤ 10 mm/s. Tick de audio + halo en ≤ 50 ms; salida en 80–120 ms.

Una superficie física mejora la precisión de selección frente a háptica vibratoria (Ying & Heo, 2026). Pared: 1–2 cm; mesa: 2 mm.

## 3. Matriz: semántica real → comportamiento → API fuente → manejo de error

| Semántica | Comportamiento | API/fuente | Error / movimiento |
|---|---|---|---|
| `FLOOR` | Soporte y raycast; sin interacción | `plane_entity_updated` (`polygon`, `plane_orientation`); mesh para oclusión | Sin floor: origen de tracking y y=0 |
| `WALL` | Passive haptics vertical; pad a 1,2–1,8 m; zona libre 5 cm | `bounding_box_2d`; `request_plane_query` | Sin etiqueta: detectar por normal; drift > 2 cm: recalibrar |
| `TABLE` | Modo trabajo; contenido dentro del box menos 5 cm | `scene_entity_updated` (`bounding_box_center/extents`) | Mesa movida: re-query; fallback `TABLE_FALLBACK_Y = 0,85 m` |
| `SCREEN` | Extender pantallas alrededor, sin tapar la física | Etiqueta `SCREEN` + `bounding_box_extents` | Dudosa o movida: confirmar con usuario/VLM |
| `KEYBOARD` / `MOUSE` | Pistas y passthrough; no dibujar teclas encima | Object Tracking: `objectType`, `box3D.extent`, `sphereRadius` | Pérdida > 300 ms: ocultar pistas |
| `LAPTOP` | Extensión arriba/derecha; conservar pantalla y teclado | Etiqueta `LAPTOP` u object tracking | Tapa desconocida: solo plano de pantalla |
| `CHAIR` / `SOFA` | Marco sentado; holgura 15–20 cm | `bounding_box_extents` | Ocupado/corrido: invalidar marco |
| `DOOR` / `WINDOW` | Zona libre 30 cm; no bloquear paso ni luz | `bounding_box_2d` + `OPENING` | No detectado: no colocar contenido |
| `LAMP` / `PLANT` | Obstáculo; 10 cm de holgura | Etiqueta + caja 3D | Baja confianza: NPU o ignorar |
| `HUMAN` | Keep-out 0,6 m × 2 m; atenuar y suspender física | Etiqueta `HUMAN` (emisión no documentada) + depth | Sin etiqueta: depth/body tracking |
| `CABINET` / `BED` | Ancla o zona no-go | Etiqueta + volumen | Movido: invalidar anclas locales |

`HUMAN` existe en el enum, pero PICO no documenta que el runtime lo emita en PICO 4 Ultra: **requiere verificación en headset**. No basar la seguridad en esa etiqueta.

## 4. Física virtual-real estable

### 4.1 Proxy vs. trimesh

- **Mesas, paredes, camas, sofás:** caja/plano. Meta recomienda geometría planar/volumétrica y desaconseja el mesh para contactos en reposo.
- **Piso/paredes para oclusión y raycast:** trimesh estático, `backface_collision = false`.
- **Trimesh solo para impactos rápidos.** Godot documenta que `ConcavePolygonShape3D` es hueco, el más lento, y que cuerpos pequeños rápidos pueden atravesarlo.
- **Presupuesto orientativo:** ≤ 5.000 triángulos por bloque; 1 caja por mueble; 1 quad por pared. Regla de ingeniería, no límite publicado.

### 4.2 Capas

| Bit | Capa | Uso | Máscara |
|---:|---|---|---|
| 1 `0x0001` | Mundo real estático | mesh/planos PICO | 0 (solo recibe) |
| 2 `0x0002` | Virtual dinámico | paneles, objetos | 1 \| 8 \| 16 |
| 3 `0x0004` | Manos/poke | áreas de dedo | 2 \| 6 |
| 4 `0x0008` | Objetos reales dinámicos | proxies cinemáticos | 2 |
| 5 `0x0010` | Personas/no-go | cilindros de keep-out | 2 |
| 6 `0x0020` | UI/paneles | raycast de UI | 2 \| 1 |

No mezclar mundo real con virtual: hoy todo el mesh va a capa 1 y el raycast de pared usa `PHYSICS_LAYER_WORLD`; un objeto virtual ahí sería tratado como pared.

### 4.3 Anti-jitter

- Motor **Jolt**; activar *enhanced internal edge removal* y *active edge detection*. Verificar `physics/3d/physics_engine` en `project.godot`, que hoy no lo fija.
- Tick de física 90 Hz (o 72 Hz si el render baja).
- `RigidBody3D`: masa 0,2–2 kg; `linear_damp` 0,5–1,0; `angular_damp` 3–5; fricción 0,7–0,9; rebote 0–0,05; `continuous_cd` para objetos < 5 cm o > 1,5 m/s.
- Penetración tolerada 2 cm; corregir con velocidad ≤ 1 m/s, sin impulsos > 2 N·s.
- Reposo: < 5 mm/s durante 0,5 s → `freeze = true`.
- Objetos reales: `AnimatableBody3D` con `sync_to_physics = true`; pérdida > 300 ms → congelar proxy y desvanecer.

Jolt estabiliza Baumgarte solo en posición (no acelera ni sobrepasa), lo que reduce “explosiones” al penetrar; GodotPhysics puede expulsar con velocidad.

## 5. Objetos dinámicos y personas

- **Periféricos:** PICO Object Tracking soporta teclado, mouse y touchpad con `objectType`, `box3D.extent` y `sphereRadius`; el OpenXR es `XR_PICO_dynamic_object_tracking` (tipos keyboard/mouse). **No está bindeado en el GDExtension actual**: brecha C++.
- **Objetos movidos:** no re-escanear la habitación; detección NPU/depth local y actualizar el proxy. Meta advierte que el Scene Mesh se captura una vez y “hornea” sillas, puertas y personas.
- **Personas:** volumen no-go móvil. Sin `HUMAN` fiable, usar depth/person detection; nunca dejar un panel a < 30 cm de otra persona.

## 6. ¿Semántica PICO o NPU/VLM?

| Caso | Decisión | Motivo |
|---|---|---|
| ≥ 20 cm con etiqueta (`TABLE`, `SOFA`, `SCREEN`, `BED`) | Semántica PICO | Scene Capture da volumen/plano y etiqueta |
| 5–20 cm o varias instancias | NPU (YOLO/segmentación) + fusión temporal | La etiqueta de mesh es dominante por bloque, no por instancia |
| < 5 cm, texto o affordance | VLM asíncrono o confirmación manual | VLM > 300 ms (estimado) no sirve para contacto |
| Teclado/mouse/laptop | Object Tracking PICO; si no, NPU | Extensión no expuesta en Godot |
| Persona | Depth/body tracking + keep-out | `HUMAN` no confirmado en runtime |

La semántica PICO responde “qué zona es” y “dónde está el mueble”, no “qué objeto pequeño es”. El VLM debe nombrar/desambiguar una vez, no por frame.

## 7. Reglas numéricas consolidadas (a validar)

| Regla | Valor |
|---|---:|
| Contacto / hover / salida | 8 / 15–25 / 20 mm |
| Penetración visual / objetivo táctil | 2 mm / 30 mm |
| Corrección de plano / recalibración | ±30 mm a 10 mm/s; cada 2 s |
| Keep-out persona | 0,6 m radio × 2,0 m |
| Holgura mueble / objeto frágil | 0,15 m / 0,10 m |
| Penetración física tolerada | 20 mm |
| Freeze / tick de física | 0,5 s a < 5 mm/s; 90 Hz |
| Triángulos de colisión por bloque | ≤ 5.000 (objetivo) |

## 8. Antipatrones y verificación

- **No** usar el trimesh como apoyo: objetos vibran, se hunden o quedan atrapados; Meta lo documenta.
- **No** desactivar colliders de planos al llegar el mesh: conservar el plano como proxy y ocultar solo lo visual.
- **No** simular objetos reales con `RigidBody3D` ni confiar en `HUMAN` sin fallback.
- **No** reconstruir colisión por bloque en el hilo principal (T1).

**Requiere verificación en PICO 4 Ultra:** error real de hand tracking y pose de planos; emisión de `HUMAN`; Object Tracking por versión de OS; latencia de SecureMR/NPU; Jolt con mesh PICO; y si `scene_entity_updated` entrega `bounding_box` para todas las clases de mueble.

## 9. Fuentes

- PICO Scene Capture: https://developer.picoxr.com/document/unity/scene-capture/
- PICO Plane Detection: https://developer.picoxr.com/document/unity/plane-detection
- PICO Spatial Mesh: https://developer.picoxr.com/document/unity/spatial-mesh
- PICO Object Tracking: https://developer.picoxr.com/document/pico-unity-pico-xr-guide/object-tracking/
- OpenXR PICO (dynamic objects, scene capture): https://lf3-static.bytednsdoc.com/obj/eden-cn/sliheh7phbozbps/NativeSDK/3.0.0/NativeSdkSpec.html
- Meta Scene best practices: https://developers.meta.com/vr/documentation/unity/scene-best-practices/
- Meta Scene Mesh → MRUK: https://developers.meta.com/vr/documentation/unity/unity-scene-migrate-mruk
- Meta EffectMesh (BoxCollider vs MeshCollider): https://developers.meta.com/vr/reference/mruk/v205/class_meta_x_r_m_r_utility_kit_effect_mesh
- Meta Touch (surface-locked, touch limiting): https://developers.meta.com/vr/design/touch_usage/
- Meta Poke: https://developers.meta.com/vr/documentation/unity/unity-isdk-poke-interaction/
- Apple ARKit escena reconstruida: https://developer.apple.com/documentation/arkit/visualizing-and-interacting-with-a-reconstructed-scene
- Apple ARMeshClassification: https://developer.apple.com/documentation/arkit/armeshclassification
- Android XR labels/semántica: https://developer.android.com/develop/xr/unity/reference/namespace/Google/XR/Extensions
- Godot ConcavePolygonShape3D: https://docs.godotengine.org/en/4.7/classes/class_concavepolygonshape3d.html
- Godot Jolt: https://docs.godotengine.org/en/4.7/tutorials/physics/using_jolt_physics.html
- Quest 2 hand tracking (1,1 cm, 45 ms, 4,3 cm path): https://pmc.ncbi.nlm.nih.gov/articles/PMC10830632/
- Quest 3 hand tracking 1,73 cm: https://ieeexplore.ieee.org/document/10916819
- Quest 3 error global 1,3 cm: https://pure.ul.ie/en/publications/meta-quest-3s-hand-tracking-accuracy-for-tracking-the-index-finge
- Insko, passive haptics: https://www.cs.unc.edu/techreports/01-017.pdf
- Annexing Reality (CHI 2016): https://doi.org/10.1145/2858036.2858134
- Superficies físicas y precisión (IJHCS 2026): https://arxiv.org/html/2607.02430v1

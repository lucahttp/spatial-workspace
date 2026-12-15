# T1 — Arquitectura de mapeo espacial eficiente (Godot 4.7.2 + PICO 4 Ultra)

**Alcance:** ingeniería y rendimiento del mapeo (`XR_BD_spatial_mesh`/`_scene`/`_plane`, `PicoSpatialMeshManager`, `SpatialEnvironment`). Excluye UX (T2), oclusión/depth (T3) y snapping (T4).

**Estado verificado:** `auto_start = true`, `mesh_lod = 1 (MEDIUM)`, `min_query_interval_ms = 120`, reconstrucción de `MeshInstance3D` + `ConcavePolygonShape3D.set_faces()` por bloque en el hilo principal, `StaticBody3D` por bloque, y `_on_pico_first_mesh_received()` que **apaga todos los planos** al primer bloque.

---

## 1. Resumen ejecutivo

1. **El coste no son los triángulos, son las reconstrucciones.** A `LOD_MEDIUM` PICO entrega ~125 triángulos/m²: una habitación de 40 m² son ~5.000 triángulos, nada para XR2 Gen 2. El problema es reconstruir malla + BVH en el hilo principal varias veces por segundo.
2. **Bajar la frecuencia de query es la victoria más barata:** 120 ms son 8,3 Hz; 250–350 ms recorta ~60 % de los picos sin pérdida perceptible de oclusión.
3. **No apagar los planos al primer bloque:** la captura de escena del sistema (cajas + polígonos) es la fuente correcta de colisión barata.
4. **Congelar es parte del diseño:** PICO documenta guardar el mesh y detener el provider cuando no hace falta actualización en vivo.
5. **La colisión trimesh por bloque es el antipatrón central:** `ConcavePolygonShape3D` es la forma más lenta de Godot, solo válida en `StaticBody3D`, y su BVH se reconstruye en cada `set_faces()`.

---

## 2. Presupuesto de frame real en PICO 4 Ultra

PICO 4 Ultra: XR2 Gen 2, panel 2160×2160/ojo, **render 1920×1920/ojo**, 90 Hz, 20,6 PPD medio y **alineación MR a 72 Hz** en color see-through ([specs](https://www.picoxr.com/global/products/pico4-ultra/specs)). En MR el presupuesto práctico es el de 72 Hz.

| Objetivo | Periodo de frame | CPU disponible tras runtime+render | Rebuild de mesh por frame |
|---|---:|---:|---:|
| 72 Hz (MR passthrough) | 13,89 ms | ~8–10 ms | **≤ 2 ms** |
| 90 Hz (VR opaco) | 11,11 ms | ~6–8 ms | ≤ 1,5 ms |
| Pico de un solo frame | — | — | ≤ 4 ms |

Referencias: PICO fija **≥72 FPS y ≤1 M triángulos** por frame ([performance-target](https://developer.picoxr.com/document/unity/performance-target/)); Meta reporta 200–300 draw calls y 1,3–1,8 M triángulos en Quest 3/3S, misma clase de SoC ([unity-perf](https://developers.meta.com/vr/documentation/unity/unity-perf/)). Palanca disponible: `foveation_with_subsampled_images=false` (4.7 recomienda subsampled images + renderer Mobile, [4.7](https://godotengine.org/releases/4.7/)).

---

## 3. Planes vs. Scene Capture vs. Live Mesh vs. Mesh congelado

El mesh en vivo solo carga **~5 m alrededor del HMD**, con **High 250 / Medium 125 / Low 80 triángulos por m²** ([spatial-mesh](https://developer.picoxr.com/document/unity-openxr/spatial-mesh/)). En OpenXR: `COARSE=0 / MEDIUM=1 / FINE=2` ([XrSpatialMeshLodBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSpatialMeshLodBD.html)).

| Criterio | Planes (`OpenXRPlaneTracker` / `XR_BD_spatial_plane`) | Scene Capture (`XR_BD_spatial_scene`) | Live Mesh (`XR_BD_spatial_mesh`) | Mesh congelado |
|---|---|---|---|---|
| Geometría | Polígonos 2D por superficie | **Paredes/puertas/ventanas = caja 2D; mesa/silla/sofá = caja 3D; piso/techo = polígono** ([scene-capture](https://developer.picoxr.com/document/unity-openxr/scene-capture/)) | Trimesh por bloques, 80–250 tris/m² | Trimesh serializado |
| Coste de colisión | Trivial | Trivial (`BoxShape3D`, `ConvexPolygonShape3D`) | BVH por bloque, costoso | Solo al cargar |
| Disponibilidad | Inmediata (tracking continuo) | Room Capture previo; persiste entre sesiones | Segundos; crece con el área mirada | Instantánea |
| Semántica | Limitada (`plane_label`) | Etiqueta + componente tipado (caja/polígono) | 28 etiquetas por vértice/triángulo/entidad | La guardada |
| Actualización | Continua y barata | Solo si el usuario re-captura | Varias veces/s | Ninguna |
| Uso recomendado | Fallback y snapping | **Colisión y semántica primarias** | **Solo oclusión visual** | Estado estable |

**Decisión:** Scene Capture → colisión; Live Mesh `COARSE` → oclusión; congelar al estabilizar. Los planos no deben ocultarse hasta que el bloque tenga colisión válida (hoy se ocultan con el primero, dejando huecos durante segundos).

> **Brecha:** el GDExtension emite `scene_entity_updated` y `plane_entity_updated` con `bounding_box_3d/2d`, `polygon` y `semantic_labels`, pero `spatial_environment.gd` **no los consume**: solo usa `OpenXRPlaneTracker`, y `project.godot` tiene `spatial_entity/enabled=false`. → *Verificar en headset: si no llega ningún tracker, los planos no existen y el "fallback" es ficticio.*

---

## 4. Dónde se rompe hoy el pipeline

1. **Doble coste en el hilo principal.** `_build_godot_mesh_and_faces()` convierte vértices, normales, colores y crea el `ArrayMesh` dentro de `_on_process()`; después `_on_mesh_block_updated()` recorre otra vez los datos para `set_faces()`.
2. **BVH de colisión por bloque y por update.** `ConcavePolygonShape3D` es la forma más lenta de Godot y debe limitarse a geometría de nivel ([docs](https://docs.godotengine.org/en/stable/classes/class_concavepolygonshape3d.html)). El BVH es ~la mitad del coste de creación ([Zylann #54](https://github.com/Zylann/godot_voxel/issues/54)); en Jolt, 450k triángulos pasaron de 28 s a 219 ms (~0,49 µs/tri desktop) ([godot-jolt #621](https://github.com/godot-jolt/godot-jolt/issues/621)): un bloque de 2.000 tris ≈ 1 ms desktop → **3–5 ms en ARM**. *Verificar con `Time.get_ticks_usec()`.*
3. **Un `StaticBody3D` por bloque**, con transform reasignado en cada update; Godot advierte que transformar `CollisionShape3D` y acumular shapes degrada broad/narrow phase ([collision_shapes_3d](https://docs.godotengine.org/en/stable/tutorials/physics/collision_shapes_3d.html)).
4. **Física sin Jolt.** `project.godot` no define `physics/3d/physics_engine`; el default Jolt aplica **solo a proyectos nuevos desde 4.6** ([4.6](https://godotengine.org/releases/4.6/), [Jolt](https://docs.godotengine.org/en/4.6/tutorials/physics/using_jolt_physics.html)). Hay un caso documentado de bloqueo masivo en GodotPhysics por recorrido recursivo del BVH ([#104359](https://github.com/godotengine/godot/issues/104359)).
5. **Reasignar `mesh_instance.mesh` sube buffers a GPU y genera 1 draw call por bloque**: 60–150 draw calls solo para la habitación.

---

## 5. Estrategias anti-stutter (por impacto/esfuerzo)

| # | Estrategia | Efecto | Coste | Nota |
|---|---|---|---|---|
| 1 | `min_query_interval_ms` 250–350 (500 en reposo) | −60/−75 % de eventos | 1 línea | Clamp interno: 16 ms |
| 2 | Cola amortizada: ≤N bloques/frame con presupuesto de 2 ms | Reparte 10–30 ms en 10–15 frames | GDScript | Patrón validado en 4.6.1 ([forum](https://forum.godotengine.org/t/stutters-generating-terrain-collision-on-separate-thread/137983)) |
| 3 | Proxy `BoxShape3D` desde `bounding_box_extents`; trimesh solo <1,5 m y estable | −80/−95 % de BVH | GDScript | Requiere que el runtime lo exponga |
| 4 | Colisión desde Scene Capture (cajas/polígonos) | BVH ~0 + semántica | GDScript | Conectar `scene_entity_updated` |
| 5 | `ArrayMesh` en `WorkerThreadPool` + `call_deferred` | −1/−3 ms/bloque en main | GDScript | El árbol no es thread-safe; los `Mesh` sí ([thread_safe_apis](https://docs.godotengine.org/en/stable/tutorials/performance/thread_safe_apis.html)) |
| 6 | Fusionar bloques en celdas de 3–4 m | −50/−80 % draw calls y bodies | C++ | Objetivo: 15–40 bodies |
| 7 | Decimación quadric a ~25–35 % de triángulos | −65 % BVH y queries | C++ | Muestrear triángulos deja huecos |
| 8 | Jolt + `Physics > 3D > Run On Separate Thread` | Simulación fuera del frame | 1 setting | Experimental; sin validar en PICO |
| 9 | Congelar: `keep_out_of_range_blocks(true)` + `stop_spatial_mesh()` + persistir | Coste ~0 y menos batería | GDScript | Recomendación de PICO |

**Lo que no funciona:** crear el `ConcavePolygonShape3D` en un worker y añadirlo después **no** elimina el pico: el stall aparece al insertar el collider. `Mesh.create_trimesh_shape()` tampoco sirve: recupera arrays desde la GPU.

---

## 6. LOD, intervalo y política de congelamiento recomendados

| Estado | LOD | Query | Colisión | Visual |
|---|---|---|---|---|
| Arranque / Room Capture | — | — | Scene Capture: cajas + polígonos | Planos visibles |
| Escaneo activo | `COARSE` | 300 ms | Proxy OBB; trimesh solo <1,5 m | Mesh, `render_priority = -10` |
| Estabilizado (10–15 s) | `MEDIUM` una vez | 500 ms | Trimesh decimado cercano | Mesh |
| Congelado | provider detenido | — | Igual | Mesh persistido |
| Re-escaneo puntual | `COARSE` | 300 ms / 10 s | Invalida la zona | Igual |

`FINE` (2) **no** debe usarse en runtime MR: duplica triángulos frente a `MEDIUM` sin ganancia de oclusión; su uso es exportar o alimentar `RoomLayoutBuilder`. Presupuesto: **≤ 12.000 triángulos** por habitación a `MEDIUM` (≈96 m²), muy por debajo del millón recomendado; el límite real son los **bloques/bodies**.

---

## 7. Pipeline propuesto

```
[Runtime PICO]
  scene provider ──► cajas 2D/3D + polígonos + semántica ──► CollisionWorld (estático, barato)
  plane provider ──► planos (fallback y snapping)
  mesh provider  ──► bloques (COARSE) ──► ColaDeBloques (prioridad por distancia)
                                              │
                     presupuesto 2 ms/frame  ▼
                        [Worker: convertir + ArrayMesh]  (1 hilo dedicado)
                                              │ call_deferred
                        [Main: asignar MeshInstance3D + proxy BoxShape3D]
                                              │ tras 10–15 s estable
                        [Freeze: trimesh decimado + persistir + stop provider]
```

Reglas: **un solo hilo** de generación; publicar `mesh_ms`/`collision_ms` en `get_stats()`; priorizar por distancia y `last_update_time` (descartar delta <2 cm); ocultar planos **por superficie**.

---

## 8. Sin C++ vs. con GDExtension

| Capacidad | GDScript/escena | Requiere C++ |
|---|---|---|
| LOD, intervalo, `auto_start`, `keep_out_of_range_blocks` | Sí (ya expuesto) | — |
| Cola amortizada, presupuesto ms/frame, prioridad | Sí | — |
| Proxy `BoxShape3D`/`ConvexPolygonShape3D`, Scene Capture | Sí | — |
| `ArrayMesh` en `WorkerThreadPool` | Sí (`call_deferred`) | — |
| Fusionar bloques, decimar, cachear BVH, salir de `_on_process` | No (lento) | Sí |
| Evitar el pico del collider | Parcial (bloques menores) | Sí (`PhysicsServer3D` en lote) |

---

## 9. Brechas (requiere verificación en headset)

- **Tamaño de bloque** y bloques por snapshot: no documentado. *Verificar con `get_stats()` y `snapshot_updated`.*
- **Latencia de `mesh_block_updated`** y **coste de `set_faces()`** a 500/2.000/5.000 triángulos: *instrumentar con timestamps.*
- **¿El runtime expone `BOUNDING_BOX_3D` en el mesh?** Si no, el proxy OBB hay que calcularlo en C++.
- **¿Llegan `OpenXRPlaneTracker` con `spatial_entity/enabled=false`?** Si no, conectar `plane_entity_updated`.
- **Jolt + física en hilo separado en PICO**: sin validación pública; *A/B con perfilador*.
- **`request_scene_capture()`**: la app no captura espacios; depende de Room Capture y de que el usuario vuelva ([scene-capture](https://developer.picoxr.com/document/unity-openxr/scene-capture/)).

---

## 10. Fuentes

- Khronos: [XR_BD_spatial_mesh](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_mesh.html), [XrSpatialMeshLodBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSpatialMeshLodBD.html)
- PICO: [Spatial Mesh](https://developer.picoxr.com/document/unity-openxr/spatial-mesh/), [Scene Capture](https://developer.picoxr.com/document/unity-openxr/scene-capture/), [Plane detection](https://developer.picoxr.com/document/unreal-openxr/ue-openxr-plane-detection), [Performance metrics](https://developer.picoxr.com/document/unity/performance-target/), [PICO 4 Ultra specs](https://www.picoxr.com/global/products/pico4-ultra/specs)
- Godot: [ConcavePolygonShape3D](https://docs.godotengine.org/en/stable/classes/class_concavepolygonshape3d.html), [Collision shapes 3D](https://docs.godotengine.org/en/stable/tutorials/physics/collision_shapes_3d.html), [Thread-safe APIs](https://docs.godotengine.org/en/stable/tutorials/performance/thread_safe_apis.html), [Jolt](https://docs.godotengine.org/en/4.6/tutorials/physics/using_jolt_physics.html), [4.6](https://godotengine.org/releases/4.6/), [4.7](https://godotengine.org/releases/4.7/)
- Benchmarks: [Zylann #54](https://github.com/Zylann/godot_voxel/issues/54), [godot-jolt #621](https://github.com/godot-jolt/godot-jolt/issues/621), [godot #104359](https://github.com/godotengine/godot/issues/104359), [Godot Forum](https://forum.godotengine.org/t/stutters-generating-terrain-collision-on-separate-thread/137983), [Unity visionOS](https://discussions.unity.com/t/visionpro-framerate-hitch-every-time-spatial-mesh-updated/1556394), [Meta perf](https://developers.meta.com/vr/documentation/unity/unity-perf/)

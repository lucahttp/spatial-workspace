# 20 — Mapeo rápido de habitación en PICO 4 Ultra (Godot 4.7.2)

- **Fecha:** 2026-12-14
- **Ámbito:** PICO 4 Ultra standalone (Android ARM64, PICO OS, OpenXR 1.1.54), Godot 4.7.2, GDExtension `pico_openxr_spatial`.
- **Método:** documentación oficial de PICO, Khronos, Apple, Meta y Google; documentación de Godot 4.7; lectura del código del repo. **No se ejecutó en dispositivo.** Las cifras de coste por bloque son objetivos/estimaciones y deben calibrarse en hardware real.
- **Archivos de código relevantes:** [`pico_spatial_mesh_manager.gd`](../../godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd), [`spatial_environment.gd`](../../godot-spatial-workspace/scripts/xr/spatial_environment.gd), [`openxr_bd_spatial_sensing_extension.cpp`](../../godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.cpp), [`openxr_bd_spatial_sensing_extension.h`](../../godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.h).

---

## Resumen ejecutivo

**El problema no son los triángulos.** Una habitación doméstica típica a LOD Medium son ~9.000–15.000 triángulos; incluso a FINE queda en ~18.000–30.000, muy por debajo del límite de 1 millón de triángulos que PICO recomienda para standalone. El coste real está en **cómo se aplican las actualizaciones**:

1. el plugin C++ reconstruye **todos** los bloques cambiados de un snapshot en el hilo principal y los emite en ráfaga;
2. GDScript asigna malla y `ConcavePolygonShape3D.set_faces()` **inmediatamente por bloque**;
3. hay **un `StaticBody3D` + `MeshInstance3D` + `CollisionShape3D` por bloque** (más draw calls y más objetos);
4. se escanea toda la habitación en vivo, cuando PICO ya ofrece un flujo de sistema guiado (**Room Capture**) y planos baratos;
5. no hay caché entre sesiones ni presupuesto por frame.

**Estrategia recomendada: híbrida en 3 niveles.**

- **Nivel 0 — caché primero:** al arrancar, carga la habitación guardada (malla + planos + anclas). Si coincide, **no escanees**. Arranque percibido ≈ 0 s.
- **Nivel 1 — escaneo rápido local (lo que resuelve la queja):** planos primero; mesh **COARSE** (80 tri/m²) durante el barrido y **MEDIUM** (125 tri/m²) al confirmar; radio de trabajo 5 m; consultas cada **250 ms**; **2 bloques/frame**; **sin colisión durante el barrido**; congelar al **70 % de cobertura**; fusionar la malla visual, guardar y **parar el provider**.
- **Nivel 2 — modelo persistente:** ejecutar **Room Capture del sistema** (`xrCaptureSceneAsyncBD`) una vez, para paredes/suelo/techo/muebles y anclas de escena. El mesh live queda solo para oclusión local e irregular.
- **Nivel 3 — anclas:** el contenido se ancla a **anclas espaciales persistentes**, nunca a bloques de mesh. Re-escanear debe reconstruir la geometría sin mover el contenido.

**Resultado esperado:** primer escaneo utilizable en **30–60 s** (objetivo de producto; PICO no publica una cifra oficial), frame estable a 72/90 Hz, sin picos de colisión, y re-escaneo incremental sin perder contenido.

**Lo que NO haría:** `FINE` por defecto; reconstruir toda la malla en cada snapshot; colisión para todos los bloques; `MultiMesh` (los bloques tienen geometría distinta, no son instancias de la misma malla); confiar en el mesh para alinear contenido a largo plazo; escanear de nuevo en cada arranque.

---

## 1. Qué hacen otros y qué se puede copiar

| Plataforma | Estrategia | Cuándo se escanea | Persistencia | Límites / tiempo | Lección |
|---|---|---|---|---|---|
| **Apple RoomPlan** | Captura guiada con LiDAR; overlays en tiempo real; instrucciones (“acércate a la pared”); vista previa tipo “dollhouse” al terminar; salida paramétrica USD/USDZ. | Sesión finita, el usuario confirma el fin. | El resultado se guarda como `CapturedRoom`/USDZ; la app decide. | Mejor en una habitación residencial de hasta **9 × 9 m**; evitar escaneos de **> 5 min**; ≥ 50 lux recomendado. | Separar “capturar” de “usar”; enseñar progreso y pedir confirmación. |
| **Meta Quest / MRUK** | **Space Setup** del sistema genera un *scene model* semántico (planos, volúmenes, muebles). La app consulta el modelo; no reconstruye la habitación por frame. | Flujo de sistema, una vez (o cuando el usuario lo relanza). | **Gestionado y persistido por Horizon OS**; todas las apps pueden consultarlo con permiso. | Incluye High-Fidelity Room en Quest 3/3S. | El modelo de habitación debe ser un **servicio del sistema**, no trabajo continuo de la app. |
| **PICO Room Capture** | App de sistema que guía un pre-escaneo y construye estructura geométrica + anclas semánticas (paredes, puertas, ventanas, mesas, sofás…) | Flujo de sistema, lanzado desde la app. | Anclas de escena del sistema; la app solo las consulta, no las edita. | PICO OS 5.14+; la app no captura por su cuenta. | Es la vía correcta para el **layout persistente** y para no re-escanear. |
| **PICO Spatial Mesh** | Malla triangular en vivo, LOD COARSE/MEDIUM/FINE y 28 etiquetas semánticas. Se actualiza cuando cambia el área escaneada dentro del FOV. | Continua mientras el provider está activo. | Solo ~**5 m de radio** alrededor del HMD; más allá, la app debe guardar. | **80 / 125 / 250 tri/m²** (Low/Medium/High). PICO recomienda bajar LOD y **parar el provider** cuando ya no se necesita. | Es ideal para **oclusión/collision local**, no para el modelo completo de la casa. |
| **Google ARCore** | Depth API (depth-from-motion + ToF) y Scene Semantics por píxel; planos/trackables. No genera una malla de habitación completa. | Por frame, bajo demanda. | La app decide. | Depth más preciso entre **0,5 y 5 m**; Scene Semantics solo exterior. | La profundidad por frame es un complemento, no un sustituto de un room model. |

**Patrón común:** los sistemas que se sienten rápidos **capturan una vez, de forma guiada, con progreso y confirmación**, y luego **cachean**. Ninguno reconstruye la habitación completa en el hilo principal en cada frame. El mesh en vivo se usa para lo que cambia o para oclusión local.

**Fuentes:** [RoomPlan](https://developer.apple.com/documentation/roomplan), [RoomCaptureView](https://developer.apple.com/documentation/roomplan/roomcaptureview), [WWDC22 RoomPlan](https://developer.apple.com/videos/play/wwdc2022/10127), [MRUK](https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-mruk), [PICO Scene Capture](https://developer.picoxr.com/document/unity/scene-capture/), [PICO Spatial Mesh](https://developer.picoxr.com/document/unity/spatial-mesh/), [ARCore Depth](https://developers.google.com/ar/develop/depth), [ARCore Scene Semantics](https://developers.google.com/ar/develop/scene-semantics).

---

## 2. Estado actual verificado del proyecto

Hallazgos leyendo el código (no son suposiciones):

1. **El `120 ms` no es polling ciego.** El plugin pone `mesh_dirty` al recibir `XR_TYPE_EVENT_DATA_SENSE_DATA_UPDATED_BD` y solo consulta si no hay un future pendiente y ha pasado `min_query_interval_ms` (por defecto **120 ms**, mínimo 16). Es *event-driven con throttle*. Aun así, cuando llega un snapshot, se procesan **todos** los bloques cambiados de golpe.
2. **La construcción de malla ocurre en C++ y en el hilo principal.** `_process_mesh_snapshot()` lee cada entidad cambiada, construye `ArrayMesh` y `collision_faces`, y emite `mesh_block_updated` por bloque. El coste no está repartido.
3. **GDScript aplica cada bloque inmediatamente.** `_on_mesh_block_updated()` asigna `mesh_instance.mesh` y `shape.set_faces()` en el mismo frame. No hay cola ni presupuesto.
4. **Un bloque = tres nodos.** `StaticBody3D` + `MeshInstance3D` + `CollisionShape3D` por UUID. Esto multiplica draw calls y objetos de física.
5. **Los planos se desactivan al llegar el primer mesh.** `SpatialEnvironment._on_pico_first_mesh_received()` oculta los `XRAnchor3D` de planos y desactiva su colisión. Se pierde la geometría barata y estable de paredes/suelo/techo.
6. **No hay anclas en el addon.** Solo se exponen `XR_BD_spatial_mesh`, `XR_BD_spatial_scene` y `XR_BD_spatial_plane`. No hay `XR_BD_spatial_anchor`: el contenido no tiene persistencia espacial propia.
7. **Cambiar LOD es caro.** `set_lod()` hace `stop_spatial_mesh()` + `start_spatial_mesh()`; no es un cambio en caliente. Úsalo solo en límites de fase.
8. **Congelar ya existe a nivel GDScript.** `freeze_scanning()` pone `keep_out_of_range_blocks=true` y para el provider; `resume_scanning()` lo vuelve a arrancar. No hay “freeze” nativo en C++.
9. **No hay API de rango.** El radio de ~5 m lo fija el runtime; `set_keep_out_of_range_blocks()` solo controla si se eliminan los bloques que dejan de aparecer en el snapshot, no el radio de consulta.
10. **Room Capture ya está cableado.** `trigger_room_capture()` llama a `request_scene_capture()` (`xrCaptureSceneAsyncBD`). Está infrautilizado.

**Conclusión:** hay ganancias rápidas sin tocar C++ (intervalo, LOD, colisión, planos, congelar), pero el arreglo estructural de los picos requiere **presupuestar el procesamiento del snapshot en C++**.

---

## 3. Presupuesto de rendimiento en standalone

### 3.1 Presupuesto de frame

| Refresh | Frame total | 10 % | 12 % | Presupuesto recomendado para mesh |
|---|---:|---:|---:|---:|
| **90 Hz** | 11,11 ms | 1,11 ms | 1,33 ms | **1,2 ms/frame** |
| **72 Hz** | 13,89 ms | 1,39 ms | 1,67 ms | **1,5 ms/frame** |

PICO exige a las apps interactivas de su store mantener **72 FPS**; el PICO 4 Ultra puede correr a **90 Hz**, y la guía de rendimiento de PICO Spatial SDK usa **90 fps = 11 ms por frame**. Reservar ~11 % del frame para el room mesh deja margen para render, física y lógica.

### 3.2 Presupuesto de triángulos

Con las densidades oficiales de PICO (Low 80, Medium 125, High 250 tri/m²):

| Habitación | Superficie aprox. | COARSE (80) | MEDIUM (125) | FINE (250) |
|---|---:|---:|---:|---:|
| 4 × 4 × 2,5 m | 72 m² | 5.760 | 9.000 | 18.000 |
| 6 × 5 × 2,7 m | 119,4 m² | 9.552 | 14.925 | 29.850 |
| Esfera de 5 m (peor caso teórico) | 314 m² | 25.120 | 39.250 | 78.500 |

Incluso el peor caso FINE está muy por debajo del límite de **1 millón** de triángulos de PICO. **Conclusión: no optimices triángulos; optimiza actualizaciones, draw calls y colisión.**

### 3.3 Coste por bloque: no hay cifra pública, hay que medirlo

No encontré una cifra oficial de “ms por bloque” para `XR_BD_spatial_mesh` en PICO 4 Ultra. El coste es la suma de:

1. conversión C++ de vértices/índices/semántica;
2. generación de normales y colores;
3. `ArrayMesh.add_surface_from_arrays()`;
4. `ConcavePolygonShape3D.set_faces()` (colisión);
5. asignación a `MeshInstance3D` y `CollisionShape3D`;
6. subida a GPU / sincronización del `RenderingServer`.

**Medición mínima** (añadir alrededor de `_on_ext_mesh_block_updated` y del snapshot):

```gdscript
var _t_block_max_ms := 0.0
var _t_block_sum_ms := 0.0
var _t_block_count := 0

func _on_ext_mesh_block_updated(uuid: String, block_data: Dictionary) -> void:
    var t0 := Time.get_ticks_usec()
    _apply_block(uuid, block_data) # código actual de asignación
    var dt := (Time.get_ticks_usec() - t0) / 1000.0
    _t_block_sum_ms += dt
    _t_block_max_ms = maxf(_t_block_max_ms, dt)
    _t_block_count += 1
    if _t_block_count % 30 == 0:
        print("mesh block p50~%.2f ms max=%.2f ms n=%d" % [
            _t_block_sum_ms / float(_t_block_count), _t_block_max_ms, _t_block_count
        ])
```

**Política inicial recomendada** (calibrar con p95 real):

| Refresh | p95 por bloque | Bloques/frame | Colisiones/frame |
|---|---:|---:|---:|
| 90 Hz | ≤ 0,50 ms | **2** | **0 durante scan / 1 al congelar** |
| 90 Hz | 0,50–0,80 ms | **1** | 0 / 1 |
| 90 Hz | > 1,20 ms | **0–1** + bajar a COARSE | 0 |
| 72 Hz | ≤ 0,45 ms | **3** | 0 / 1 |
| 72 Hz | 0,45–0,70 ms | **2** | 0 / 1 |
| 72 Hz | > 1,40 ms | **1** + COARSE | 0 |

Fórmula: `N = clamp(floor(budget_ms / max(p95_block_ms, 0.05)), 1, 4)`. Nunca más de **4 bloques/frame** aunque sobre tiempo: los picos de GPU y física no se ven en la media.

### 3.4 Por qué el diseño actual genera picos

- **Ráfaga:** un snapshot puede traer 10–30 bloques cambiados; C++ los construye todos y GDScript los aplica todos en el mismo frame.
- **Colisión:** `ConcavePolygonShape3D` es la forma de colisión **más lenta** de Godot; reconstruirla por bloque y por actualización es especialmente caro.
- **Draw calls:** un `MeshInstance3D` por bloque; con 30–60 bloques son 30–60 draw calls, sin contar sombras.
- **LOD:** Medium + semántica por defecto; bien para calidad, mal para el primer barrido.
- **Sin caché:** cada arranque vuelve a construir y subir la misma geometría.

---

## 4. Tabla técnica: API exacta → impacto → fuente

| Técnica | API / valor exacto | Impacto esperado | Fuente |
|---|---|---|---|
| **Room Capture del sistema** | `xrCaptureSceneAsyncBD()` / `trigger_room_capture()`; puede cambiar a la UI del sistema y emitir `XR_SESSION_STATE_STOPPING`. | Traslada el layout completo a un flujo guiado y persistente; evita reconstruir toda la habitación en la app. **Grande.** | [Khronos](https://registry.khronos.org/OpenXR/specs/1.1/man/html/xrCaptureSceneAsyncBD.html), [PICO](https://developer.picoxr.com/document/unity/scene-capture/) |
| **Planos primero** | `XR_BD_spatial_plane` / `OpenXRPlaneTracker`; polígonos y orientación horizontal/vertical/inclinada. | Paredes/suelo/techo estables y baratos; el mesh solo para muebles/irregular. **Grande.** | [PICO Plane Detection](https://developer.picoxr.com/document/unity/plane-detection/) |
| **LOD COARSE en barrido** | `start_spatial_mesh(LOD_COARSE, ...)`; 80 tri/m². | ~68 % menos triángulos que FINE; menos CPU/GPU y menos memoria. **Grande.** | [PICO Spatial Mesh](https://developer.picoxr.com/document/unity/spatial-mesh/), [Khronos LOD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSpatialMeshLodBD.html) |
| **LOD MEDIUM al confirmar** | `start_spatial_mesh(LOD_MEDIUM, ...)`; 125 tri/m². | 50 % menos que FINE; buena calidad para oclusión. **Medio.** | [PICO](https://developer.picoxr.com/document/unity/spatial-mesh/) |
| **Throttle de consultas** | `set_min_query_interval_ms(250)` (mínimo 16). | De 8,3 a 4 snapshots/s; ~52 % menos procesamiento de snapshots. **Grande.** | [Código local](../../godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.cpp) |
| **Saltar bloques sin cambios** | `XrSpatialEntityStateBD.lastUpdateTime` + UUID; ya implementado en C++. | Evita reconstruir bloques no modificados; ya aporta. **Medio.** | [Khronos](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSpatialEntityStateBD.html) |
| **Hash de geometría** | CRC32/SHA-256 de vértices+índices; si coincide, no reconstruir aunque cambie `lastUpdateTime`. | Evita reconstrucciones por cambios solo semánticos. **Medio.** | Técnica de ingeniería (no API) |
| **Cola con presupuesto** | `_pending[uuid] = data` + drenar en `_process` con `Time.get_ticks_usec()`; 2 bloques/frame. | Elimina la ráfaga en GDScript; frame más estable. **Grande.** | [Godot WorkerThreadPool](https://docs.godotengine.org/en/4.7/classes/class_workerthreadpool.html) |
| **Presupuesto en C++** | `max_blocks_per_frame` dentro de `_process_mesh_snapshot()`; procesar K y dejar el resto para el siguiente `_on_process`. | Ataca el pico real, no solo el síntoma. **Muy grande.** | [Código local](../../godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.cpp) |
| **Trabajo CPU en worker** | `WorkerThreadPool.add_task()` para normales, caras y hash; commit de `ArrayMesh`/shape en main. | Reduce el tiempo de main-thread; evita tocar el scene tree desde el worker. **Medio.** | [Godot threads](https://docs.godotengine.org/en/4.7/tutorials/performance/thread_safe_apis.html) |
| **Fusionar malla congelada** | `SurfaceTool.append_from(mesh, 0, transform)` + `commit()`; un `MeshInstance3D`. | De N draw calls a **1**; menos objetos y menos overhead. **Grande.** | [Godot SurfaceTool](https://docs.godotengine.org/en/4.7/classes/class_surfacetool.html) |
| **Colisión diferida** | `ConcavePolygonShape3D.set_faces()` solo al congelar o para bloques a < 2,5 m; 1 shape/frame. | Evita la forma más lenta de Godot durante el barrido. **Grande.** | [Godot Concave](https://docs.godotengine.org/en/4.7/classes/class_concavepolygonshape3d.html) |
| **Congelar y parar provider** | `freeze_scanning()`: `set_keep_out_of_range_blocks(true)` + `stop_spatial_mesh()`. | Libera CPU/GPU y evita updates tras terminar. **Grande.** | [PICO recomendaciones](https://developer.picoxr.com/document/unity/spatial-mesh/) |
| **Caché entre sesiones** | `FileAccess.open_compressed(..., COMPRESSION_ZSTD)` o `ResourceSaver.save(..., FLAG_COMPRESS)`. | Arranque instantáneo; evita re-escanear. **Muy grande.** | [Godot FileAccess](https://docs.godotengine.org/en/4.7/classes/class_fileaccess.html), [ResourceSaver](https://docs.godotengine.org/en/4.7/classes/class_resourcesaver.html) |
| **Anclas persistentes** | `xrPersistSpatialAnchorAsyncBD()` / `PersistSpatialAnchorAsync`; contenido anclado, no al mesh. | Re-escanear sin mover contenido; persistencia real. **Muy grande.** | [PICO Anchor](https://developer.picoxr.com/document/unity-openxr/spatial-anchor), [Khronos](https://registry.khronos.org/OpenXR/specs/1.1/man/html/xrPersistSpatialAnchorAsyncBD.html) |
| **Oclusión barata** | `cast_shadow = OFF`, `gi_mode = DISABLED`, material depth-only, sin sombras/GI. | Menos overdraw y menos pases. **Medio.** | [Godot GeometryInstance3D](https://docs.godotengine.org/en/4.7/classes/class_geometryinstance3d.html) |
| **LOD de Godot** | Godot genera LOD al **importar**; un `ArrayMesh` runtime no recibe LOD automático. Usa el LOD de PICO o pasa el diccionario `lods` a `add_surface_from_arrays()`. | Evita esperar una optimización que no ocurre. **Informativo.** | [Godot Mesh LOD](https://docs.godotengine.org/en/4.7/tutorials/3d/mesh_lod.html), [ArrayMesh](https://docs.godotengine.org/en/4.7/classes/class_arraymesh.html) |

---

## 5. Plan de implementación en Godot, paso a paso

### Fase 0 — Medir antes de tocar (0,5 día)

1. Añadir los contadores de §3.3: `active_blocks`, `vertices`, `triangles`, p50/p95/max de aplicación por bloque, tiempo de snapshot, frame time.
2. Medir en 3 habitaciones (pequeña ~3×3, media ~4×4, grande ~6×5) a 72 y 90 Hz.
3. Criterio de aceptación: **p95 de mesh ≤ 1,2 ms a 90 Hz / ≤ 1,5 ms a 72 Hz**, sin frames > 2 ms por mesh.

### Fase 1 — Quick wins sin C++ (1–2 días)

Cambiar el perfil por defecto de `PicoSpatialMeshManager`:

| Ajuste | Valor en escaneo | Valor al congelar |
|---|---|---|
| `auto_start` | `false` (arrancar desde el flujo de escaneo o caché) | — |
| `mesh_lod` | `0` (COARSE) | `1` (MEDIUM) |
| `enable_semantics` | `true` solo si la app usa etiquetas; si no, `false` | según uso |
| `enable_collision` | `false` | `true` solo cerca |
| `set_min_query_interval_ms()` | **250 ms** | provider parado |
| `keep_out_of_range_blocks` | `false` durante el barrido | `true` al congelar |

Además:

- **No ocultes los planos al llegar el mesh.** Mantén la colisión de planos para suelo/paredes/techo y usa el mesh solo para oclusión visual o superficies irregulares. Si hay Z-fighting, oculta solo el render de planos, no su colisión.
- **No borres la caché al reanudar.** PICO documenta recuperación/actualización de malla histórica; `clear_meshes()` + `clear_mesh_cache()` tira ese beneficio.
- **No cambies LOD a media sesión.** `set_lod()` para y arranca el provider; hazlo solo entre “barrido” y “confirmación”.

**Impacto:** menos snapshots, menos triángulos, cero picos de colisión durante el barrido, paredes estables.

### Fase 2 — Cola de aplicación con presupuesto (2–3 días)

En `PicoSpatialMeshManager`, separar “recibir” de “aplicar”:

```gdscript
const SCAN_BUDGET_MS := 1.2
const SCAN_MAX_BLOCKS := 2
const COLLISION_BUDGET_MS := 0.6

var _pending_blocks: Dictionary = {} # uuid -> block_data (last-write-wins)

func _on_ext_mesh_block_updated(uuid: String, block_data: Dictionary) -> void:
    _pending_blocks[uuid] = block_data

func _process(_delta: float) -> void:
    if _pending_blocks.is_empty():
        return
    var t0 := Time.get_ticks_usec()
    var applied := 0
    for uuid in _pending_blocks.keys():
        if applied >= SCAN_MAX_BLOCKS:
            break
        if (Time.get_ticks_usec() - t0) / 1000.0 > SCAN_BUDGET_MS:
            break
        var data: Dictionary = _pending_blocks[uuid]
        _pending_blocks.erase(uuid)
        _apply_block(uuid, data) # el código actual de mesh/shape
        applied += 1
```

Reglas:

- **1 colisión/frame** y solo si `enable_collision` y el bloque está a < 2,5 m del HMD.
- Si llega una actualización nueva del mismo UUID antes de aplicarlo, queda la última (last-write-wins).
- Si el frame ya va pasado, no apliques nada ese frame.
- Al congelar, drena la cola con presupuesto y luego fusiona.

> Ojo: esta cola mejora GDScript, pero **C++ ya construyó todas las mallas** antes de emitir. El pico grande se arregla en la Fase 3.

### Fase 3 — Presupuesto dentro de la extensión C++ (3–5 días)

En `openxr_bd_spatial_sensing_extension.cpp`:

1. Añadir propiedades: `max_mesh_blocks_per_frame` (default 2) y `mesh_collision_mode` (`OFF`, `NEAR`, `ALL`).
2. En `_process_mesh_snapshot()`, en vez de construir y emitir todos los bloques:
   - recorrer las entidades cambiadas y **encolar** los datos crudos (uuid, transform, vértices, índices, semántica, `lastUpdateTime`);
   - procesar como máximo `K` por `_on_process`, construyendo `ArrayMesh` solo de esos;
   - dejar el resto para el siguiente frame;
   - no generar `collision_faces` si la colisión está `OFF` o el bloque está lejos.
3. Mantener un **hash de geometría** por UUID; si no cambió, no reconstruir aunque `lastUpdateTime` cambie.
4. Opcional: generar normales/caras en `WorkerThreadPool` y hacer el commit de `ArrayMesh`/shape en main.

**Criterio de aceptación:** un snapshot de 20 bloques no produce un frame > 1,5 ms; se reparte en ~10 frames a 2 bloques/frame.

### Fase 4 — Congelar, fusionar y cachear (2–3 días)

Al confirmar el escaneo:

1. `freeze_scanning()` (keep=true + stop provider).
2. Fusionar la malla **visual** en un solo `ArrayMesh`:

```gdscript
func _merge_visual_mesh() -> ArrayMesh:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for uuid in _blocks:
        var e: Dictionary = _blocks[uuid]
        var mi: MeshInstance3D = e["mesh_instance"]
        if is_instance_valid(mi) and mi.mesh != null:
            st.append_from(mi.mesh, 0, mi.transform) # local al manager
    st.index()
    st.optimize_indices_for_cache()
    var merged := st.commit()
    return merged
```

3. Asignar el resultado a **un** `MeshInstance3D` (`RoomMesh_Frozen`), con el material de oclusión; liberar los `MeshInstance3D` por bloque.
4. **Mantener la colisión por bloque** (o solo los bloques a < 2,5 m). Un único trimesh gigante es peor para queries y para reconstruir.
5. Guardar la caché comprimida.

**Criterio de aceptación:** la malla visual congelada es **1 draw call**; el arranque desde caché no reconstruye bloques.

### Fase 5 — Room Capture + anclas (3–5 días)

1. En el primer arranque (o al pulsar “Configurar habitación”), llamar a `trigger_room_capture()`.
2. Manejar `XR_SESSION_STATE_STOPPING`: la spec avisa de que el runtime puede cambiar a la UI del sistema; la app debe pausar y reanudar.
3. Al volver, consultar las anclas de escena (`request_scene_query()` / `XR_BD_spatial_scene`) y construir planos/boxes semánticos.
4. Guardar los **UUID de anclas de escena** como identidad de la habitación.
5. Anclar el contenido a anclas persistentes (PICO `PersistSpatialAnchorAsync` / `xrPersistSpatialAnchorAsyncBD`). **El addon actual no expone `XR_BD_spatial_anchor`; hay que implementarlo o usar las anclas de escena.**
6. Nunca padrear contenido a `MeshBlock_*`.

**Criterio de aceptación:** cerrar y abrir la app en la misma habitación deja el contenido en su sitio; re-escanear no lo mueve.

### Fase 6 — UX de escaneo (3–5 días)

Implementar un `RoomScanController` con estados: `IDLE → INTRO → SCAN → CONFIRM → FROZEN → RESCAN`.

- Cobertura: rejilla esférica **12 yaw × 6 pitch = 72 celdas**; marcar celda si hay triángulos de bloques a < 4,5 m.
- Terminar cuando: cobertura ≥ **70 %**, sin bloques nuevos durante **2,5 s**, y al menos **4 planos de pared** + suelo + techo detectados.
- Permitir “Usar así” a partir del 60 %; no bloquear al usuario.
- Guardar solo al confirmar; mostrar vista previa tipo “dollhouse”.

### Fase 7 — Validación (2 días)

- 3 tamaños de habitación, luz normal/baja, usuario sentado y de pie.
- 72 y 90 Hz; 45 min continuos (requisito PICO de batería/térmica).
- Permiso denegado, pérdida de tracking, cambio de habitación, re-escaneo.
- Medir p95 de mesh, draw calls, triángulos, memoria y temperatura.

---

## 6. Checklist de UX de escaneo

### Antes
- [ ] Explicar en 2 líneas: “Vamos a escanear la habitación. Tarda ~1 minuto; gira despacio y mira alrededor.”
- [ ] Pedir `com.picovr.permission.SPATIAL_DATA` y explicar para qué se usa.
- [ ] Avisar de espacio libre (2 × 2 m) y de que no hace falta prisa.
- [ ] Ofrecer “Saltar por ahora” (modo degradado con planos).

### Durante
- [ ] Anillo en el suelo con **12 sectores**; los sectores completados se pintan en verde.
- [ ] Flechas 3D en el borde del FOV hacia las zonas pendientes, no un muro de texto.
- [ ] Instrucciones cortas y contextuales: “Gira 360° despacio”, “Mira al suelo”, “Mira al techo”, “Acércate a la pared”, “Aléjate un poco”.
- [ ] Porcentaje de cobertura visible, pero **no** como único feedback.
- [ ] Pulso háptico suave al completar un sector; sin pitidos continuos.
- [ ] Si el tracking se pierde: pausar, mostrar “Hemos perdido el seguimiento. Vuelve al centro y mira alrededor”, no reiniciar en silencio.

### Progreso
- [ ] Distinguir “cobertura” de “calidad”: no decir 100 % si faltan esquinas.
- [ ] Mostrar zonas pendientes en el mundo (no solo en un panel 2D).
- [ ] A los 60–90 s, si la cobertura está estancada, ofrecer “Usar así” o “Seguir 30 s más”.

### Fin
- [ ] Vista previa tipo “dollhouse” o miniatura de la habitación.
- [ ] Botones: **“Usar esta habitación”** / **“Mejorar escaneo”** / **“Repetir”**.
- [ ] Al confirmar: “Habitación lista. Guardando…” y luego “Guardado”.
- [ ] Parar el provider y mostrar “Escaneo congelado” (no dejar que siga actualizando sin avisar).

### Re-escaneo
- [ ] Botón “Actualizar habitación” separado de “Nueva habitación”.
- [ ] Copy: “El contenido se mantendrá anclado; solo mejoraremos la geometría.”
- [ ] Si no hay anclas disponibles, avisar: “El contenido puede necesitar un ajuste manual.”
- [ ] No borrar la caché anterior hasta confirmar la nueva.

### Cambio de habitación
- [ ] Detectar desplazamiento > 5 m o solapamiento de planos/anclas < 30 %.
- [ ] Preguntar: “¿Has cambiado de habitación?” → “Sí, escanear nueva” / “No, volver”.
- [ ] Guardar la habitación anterior con nombre/fecha; no destruirla.

### Errores y accesibilidad
- [ ] Permiso denegado: explicar y ofrecer modo sin MR (mandos/manos).
- [ ] Luz baja: “Hay poca luz; el escaneo puede tardar más.”
- [ ] Texto grande, alto contraste, audio opcional, funciona con mano y mando.
- [ ] No obligar a agacharse ni a mirar directamente al sol/ventana.

---

## 7. Persistencia y re-escaneo

### Qué guardar

```
user://rooms/<room_id>/room.json     # versión, fecha, LOD, bounds, scene_anchor_uuids, planos
user://rooms/<room_id>/mesh.bin      # cabecera + bloques (uuid, transform, vértices, índices, labels)
user://rooms/<room_id>/cover.png     # miniatura opcional
```

- `room_id`: hash ordenado de UUID de anclas de escena; fallback: fingerprint de planos (normales, centroides, extensión).
- `mesh.bin`: `FileAccess.open_compressed(..., FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)`, `store_32(VERSION)`, `store_var(meta)`, y por bloque `store_var(uuid/transform/vertices/indices/labels)`.
- Escritura atómica: escribir `.tmp`, `flush()`, cerrar, `DirAccess.rename_absolute()`, y guardar `FileAccess.get_sha256()` en `room.json`.
- Guardar **solo al congelar/confirmar**, no en cada bloque.
- Límite: últimas **3 habitaciones**; borrar la más antigua por LRU.

### Flujo de arranque

1. Cargar `room.json` + `mesh.bin` si existe.
2. Reconstruir `ArrayMesh` por bloque (o la malla fusionada) y los shapes de colisión cercanos.
3. Mostrar la habitación **antes** de arrancar el provider.
4. Si el usuario quiere oclusión actualizada, arrancar mesh COARSE en segundo plano; si no, dejar la caché.
5. Si el fingerprint no coincide o el tracking origin cambió, marcar “habitación desconocida” y ofrecer re-escanear.

### Cuándo re-escanear

- Petición explícita del usuario.
- Cambio de habitación detectado.
- Deriva de planos > **5 cm** o **2°** respecto a la caché.
- Cobertura < 50 % o huecos en zonas críticas (delante del usuario, suelo).
- Muebles movidos (el usuario lo indica).
- Versión incompatible del formato de caché.

**No re-escanear en cada arranque.** Es el error que más destruye la sensación de rapidez.

### Re-escaneo sin romper contenido

- El contenido vive bajo `XROrigin3D` o bajo un `XRAnchor3D` persistente; **nunca** bajo un bloque de mesh.
- Al re-escanear, reemplaza solo el grupo `RoomMesh` y los shapes; el contenido no se toca.
- Si el contenido está anclado a anclas persistentes, PICO las vuelve a localizar al entrar en la misma habitación (mejor dentro de 3 m; recuperación fiable hasta ~5 m).
- Si no hay anclas, el contenido queda relativo al play space; un re-escaneo puede requerir ajuste manual. Es una limitación real del addon actual.

---

## 8. Errores frecuentes y cómo detectarlos

| Síntoma | Causa probable | Detección | Mitigación |
|---|---|---|---|
| **Deriva** (la geometría se desplaza) | Tracking SLAM acumula error; recenter del sistema; poca textura. | Comparar poses de planos/anclas con la caché; > 5 cm o > 2° → flag. | Re-localizar; no mover contenido automáticamente; usar anclas persistentes; pedir “alinear de nuevo”. |
| **Huecos** (falta pared/esquina) | El usuario no miró esa zona; FOV limitado; superficies reflectantes. | Rejilla de cobertura 12×6; celdas sin triángulos; planos faltantes. | Flechas 3D, “mira al suelo/techo”, “acércate”; no declarar terminado con < 70 %. |
| **Malla que no coincide** | Latencia de actualización; objetos dinámicos; depth ruidoso; pared blanca. | Comparar con planos/box; colocar un cubo de calibración en una esquina conocida. | No usar mesh para precisión; usar planos/anclas; excluir humanos; regenerar zona. |
| **Bloques “fantasma” o duplicados** | UUID reciclado; caché vieja; re-escaneo sin limpiar. | UUID + hash de geometría; comparar `lastUpdateTime`. | Dedupe; limpiar caché al cambiar de habitación; no mezclar LODs. |
| **Costuras/agujeros entre bloques** | Bloques con bordes no coincidentes; culling/backface. | Inspección visual en wireframe; raycast en la costura. | Solape leve; un material; `cull_back`; fusionar al congelar. |
| **Exceso de draw calls** | Un `MeshInstance3D` por bloque. | `Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)`. | Fusionar al congelar; un material; sin sombras. |
| **Colisión atrapa al usuario** | `ConcavePolygonShape3D` en todos los bloques; muebles/humanos. | Reproducir con cápsula; revisar `collision_layer`. | Colisión solo a < 2,5 m; excluir `HUMAN`; `backface_collision=false`; shapes convexas para muebles. |
| **Sobrecalentamiento / batería** | Provider live + mesh + colisión durante minutos. | Test de 45 min; temperatura; FPS sostenido. | Parar provider al congelar; COARSE; no re-escanear en bucle; límite de 5 min por escaneo. |
| **Permiso denegado** | `SPATIAL_DATA` no concedido. | `OS.get_granted_permissions()`. | Fallback a planos/mandos; fade out del contenido MR; explicar. |
| **Room Capture interrumpe la app** | El runtime cambia a la UI del sistema y emite `XR_SESSION_STATE_STOPPING`. | Estado de sesión. | Pausar; guardar; reanudar al volver; no asumir que el frame sigue. |
| **Ancla no recuperada** | Usuario > 5 m del ancla; no miró alrededor. | `LocateAnchor` falla / tracking limitado. | Colocar anclas a < 3 m; pedir al usuario que mire alrededor; fallback a play space. |
| **Semántica incorrecta** | El modelo confunde objeto; oclusión parcial. | Comparar `dominant_semantic_name` con el mundo. | No usar semántica para decisiones críticas; permitir corrección manual. |

---

## 9. Riesgos

| Riesgo | Prob. | Impacto | Mitigación |
|---|---|---|---|
| El pico real está en C++ y la cola GDScript no lo elimina. | Alta | Alto | Fase 3: presupuesto dentro de `_process_mesh_snapshot()`. |
| Fusionar la malla congelada produce un pico de CPU/memoria. | Media | Medio | Hacerlo una vez, con indicador; opcional en worker; no fusionar durante el barrido. |
| El addon no tiene anclas (`XR_BD_spatial_anchor`). | Alta | Alto | Implementar la extensión o usar anclas de escena; mientras tanto, avisar de la limitación. |
| Room Capture saca al usuario de la app. | Media | Medio | Manejar `STOPPING`; explicar antes; no lanzarlo en medio de una interacción. |
| Caché obsoleta o de otra habitación. | Media | Medio | Fingerprint de anclas/planos; validar al cargar; ofrecer re-escanear. |
| Pérdida de tracking durante el escaneo. | Media | Alto | Pausar, no reiniciar; guiar al centro; conservar lo escaneado. |
| Diferencias de PICO OS / soporte FINE. | Media | Medio | Feature detection (`is_spatial_mesh_supported`, LOD); fallback COARSE/MEDIUM. |
| Threading mal usado en Godot. | Media | Alto | Solo arrays CPU en worker; scene tree y commit en main; `call_deferred`. |
| Prometer “escaneo instantáneo” y no cumplirlo. | Media | Bajo | Copy honesto: “~1 minuto”; permitir saltar; caché en arranques posteriores. |
| Térmica en sesiones largas. | Media | Alto | Parar provider; COARSE; test de 45 min; no re-escanear en bucle. |

---

## 10. Fuentes

Consultadas el **2026-12-14**. Las páginas de PICO pueden variar de versión; se indica el alcance.

### PICO
- [Spatial Mesh (Unity)](https://developer.picoxr.com/document/unity/spatial-mesh/) — radio ~5 m, LOD 250/125/80 tri/m², recomendaciones de guiar el barrido, guardar y parar el provider, bajar LOD.
- [Spatial Mesh (Unity OpenXR)](https://developer.picoxr.com/document/pico-unity-openxr-guide/spatial-mesh/) — misma guía en modo OpenXR.
- [Scene Capture](https://developer.picoxr.com/document/unity/scene-capture/) — Room Capture es app de sistema; guía el pre-escaneo; anclas de escena; la app solo consulta.
- [Scene Capture (Unity OpenXR)](https://developer.picoxr.com/document/pico-unity-openxr-guide/scene-capture/) — flujo OpenXR.
- [PICO 4 Ultra MR Features](https://developer.picoxr.com/blog/pico4-ultra-mr-features/) — malla semántica en tiempo real, LOD multinivel, recuperación de malla histórica, Room Capture con UI de tutoría y progreso.
- [Plane Detection](https://developer.picoxr.com/document/unity/plane-detection/) — superficies horizontales/verticales/inclinadas.
- [Spatial Anchor (Unity OpenXR)](https://developer.picoxr.com/document/unity-openxr/spatial-anchor) — persistencia, consulta, límites de 3/5 m.
- [App Review / PXRC](https://developer.picoxr.com/document/distribute/app-review-overview) — 72 FPS, 45 min sin sobrecalentamiento.
- [Spatial app performance overview](https://developer.picoxr.com/document/spatial-sdk/spatial-app-performance-overview) — 90 fps = 11 ms por frame.
- [PICO Unity XR performance guide](https://sdk.picovr.com/docs/UnityXRSDK/en/chapter_six.html) — 72 fps, ≤ 1 millón de triángulos.
- [PICO devices](https://developer.picoxr.com/document/discover/xr-devices/) — PICO 4 Ultra 90 Hz.

### Khronos / OpenXR
> La spec consultada es 1.1.65; el proyecto declara 1.1.54. La disponibilidad real se debe comprobar en runtime con `is_spatial_mesh_supported()`.

- [XR_BD_spatial_mesh](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_mesh.html) — extensión y dependencias.
- [XrSpatialMeshLodBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSpatialMeshLodBD.html) — COARSE/MEDIUM/FINE.
- [XrSenseDataProviderCreateInfoSpatialMeshBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSenseDataProviderCreateInfoSpatialMeshBD.html) — LOD y flags en la creación del provider.
- [XrSpatialMeshConfigFlagBitsBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSpatialMeshConfigFlagBitsBD.html) — semántica y alineación.
- [XrSpatialEntityStateBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSpatialEntityStateBD.html) — `lastUpdateTime` y UUID.
- [xrCaptureSceneAsyncBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/xrCaptureSceneAsyncBD.html) — captura guiada; puede cambiar a UI del sistema y emitir `STOPPING`.
- [xrPersistSpatialAnchorAsyncBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/xrPersistSpatialAnchorAsyncBD.html) — persistencia de anclas.

### Apple
- [RoomPlan](https://developer.apple.com/documentation/roomplan) — captura guiada, overlays, instrucciones, vista previa.
- [RoomCaptureView](https://developer.apple.com/documentation/roomplan/roomcaptureview) — UI de captura y confirmación.
- [Scanning rooms of a single structure](https://developer.apple.com/documentation/roomplan/scanning-the-rooms-of-a-single-structure) — escaneo habitación a habitación, botón de fin, `CapturedRoom`.
- [WWDC22: Create parametric 3D room scans with RoomPlan](https://developer.apple.com/videos/play/wwdc2022/10127) — 9×9 m, evitar > 5 min, 50 lux.

### Meta
- [Mixed Reality Utility Kit](https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-mruk) — scene model persistido por Horizon OS; Space Setup; consulta por apps.
- [High-Fidelity Room](https://developers.meta.com/horizon/documentation/unity/unity-scene-roommesh) — captura de habitaciones complejas en Quest 3/3S.

### Google
- [ARCore Depth](https://developers.google.com/ar/develop/depth) — depth-from-motion + ToF; más preciso entre 0,5 y 5 m.
- [ARCore Scene Semantics](https://developers.google.com/ar/develop/scene-semantics) — etiquetas por píxel, solo exterior.

### Godot 4.7
- [WorkerThreadPool](https://docs.godotengine.org/en/4.7/classes/class_workerthreadpool.html) — tareas y espera obligatoria.
- [Thread-safe APIs](https://docs.godotengine.org/en/4.7/tutorials/performance/thread_safe_apis.html) — scene tree no thread-safe; `call_deferred`; recursos en worker con cuidado.
- [ArrayMesh](https://docs.godotengine.org/en/4.7/classes/class_arraymesh.html) — `add_surface_from_arrays`, `lods`, `surface_update_*`.
- [SurfaceTool](https://docs.godotengine.org/en/4.7/classes/class_surfacetool.html) — `append_from`, `commit`, `index`, `optimize_indices_for_cache`.
- [Mesh](https://docs.godotengine.org/en/4.7/classes/class_mesh.html) — `create_trimesh_shape`, `get_faces`.
- [ConcavePolygonShape3D](https://docs.godotengine.org/en/4.7/classes/class_concavepolygonshape3d.html) — la forma de colisión más lenta; static-only.
- [Mesh LOD](https://docs.godotengine.org/en/4.7/tutorials/3d/mesh_lod.html) — LOD generado al importar; no automático para runtime.
- [Optimizing 3D performance](https://docs.godotengine.org/en/4.7/tutorials/performance/optimizing_3d_performance.html) — LOD, visibility ranges, draw calls.
- [ResourceSaver](https://docs.godotengine.org/en/4.7/classes/class_resourcesaver.html) — guardado binario y `FLAG_COMPRESS`.
- [FileAccess](https://docs.godotengine.org/en/4.7/classes/class_fileaccess.html) — `open_compressed`, `store_var`, `get_sha256`.
- [GeometryInstance3D](https://docs.godotengine.org/en/4.7/classes/class_geometryinstance3d.html) — `cast_shadow`, `gi_mode`, `visibility_range_end`.

### Código del repo
- [`pico_spatial_mesh_manager.gd`](../../godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd) — LOD/collision/auto_start, `freeze_scanning`, `trigger_room_capture`.
- [`spatial_environment.gd`](../../godot-spatial-workspace/scripts/xr/spatial_environment.gd) — planos y ocultación al llegar el mesh.
- [`openxr_bd_spatial_sensing_extension.h`](../../godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.h) — API exacta expuesta.
- [`openxr_bd_spatial_sensing_extension.cpp`](../../godot-spatial-workspace/addons/pico_openxr_spatial/src/openxr_bd_spatial_sensing_extension.cpp) — `_on_process`, `_process_mesh_snapshot`, `set_min_query_interval_ms`.

---

## Apéndice — No verificado

Marcado explícitamente para no convertirlo en promesa:

- **Duración de Room Capture en PICO 4 Ultra:** no hay cifra oficial en la documentación leída.
- **Coste en ms por bloque** en PICO 4 Ultra: no hay dato público; hay que medirlo con el instrumento de §3.3.
- **Estabilidad de los UUID de mesh entre sesiones:** no verificado; no usarlos como identidad de habitación.
- **Retención de anclas de escena** tras reinicios/actualizaciones de PICO OS: no verificado.
- **Disponibilidad de FINE** en todas las versiones de PICO OS: verificar con `is_spatial_mesh_supported()` y el LOD aceptado.
- **`keep_out_of_range_blocks=true` + `stop_spatial_mesh()`** como “freeze” completo: el código lo sugiere, pero no está documentado como garantía de inmutabilidad.
- **Seguridad de crear `ArrayMesh` fuera del hilo principal** en Godot 4.7: la documentación permite manipular recursos en threads con cuidado, pero no lo garantiza para todos los backends; la recomendación de este informe es hacer solo CPU en worker y commit en main.
- **Tiempos de Apple/Meta trasladados a PICO:** son referencias de UX, no benchmarks de PICO.

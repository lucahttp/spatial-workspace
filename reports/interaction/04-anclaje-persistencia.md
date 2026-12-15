# T4 — Anclaje a superficies reales, snapping magnético y persistencia espacial

**Stack:** Godot 4.7.2 · OpenXR 1.1.54 · PICO 4 Ultra (PICO OS 5.12 / OS 6) · `godot_openxr_vendors` + `addons/pico_openxr_spatial`.
**Alcance:** colocación en pared/mesa/piso, transición flotante↔anclado y anclas persistentes. Ergonomía, oclusión y física quedan en T3/T5/T6.
**Fecha:** 14/12/2026.

## 1. Hallazgos

1. **El snap actual no tiene histéresis.** `spatial_panel_3d.gd` acepta impactos a ≤4 cm del objetivo, clasifica “pared” con `abs(normal.y) < 0.35` (hasta 69,5°) y usa un offset fijo de 4,5 cm. En el borde de captura el panel oscila entre flotante y pegado.
2. **`auto_face_user` y “anclado” son incompatibles.** `_wall_snapped` sólo vive durante el arrastre y se borra al agarrar, así que no existe un estado “fijado”. Al soltar sobre superficie hay que entrar en `SurfaceLocked` y suspender el billboard hasta un despegue explícito. Apple HIG respalda anclar en el espacio y evitar contenido anclado a la cabeza ([HIG](https://developer.apple.com/design/human-interface-guidelines/spatial-layout)).
3. **La persistencia no funciona “de fábrica”.** Godot 4.7 expone `OpenXRSpatialAnchorCapability` sobre `XR_EXT_spatial_entity`/`XR_EXT_spatial_anchor`; PICO OS 5.12 sólo lista `XR_BD_spatial_anchor` y `XR_BD_spatial_anchor_persistence` ([extensiones PICO](https://pico.crx.moe/docs/pico-openxr/supported-extensions)). Además `project.godot` tiene `spatial_entity/*` en `false` (L47–52). Hoy `is_spatial_anchor_supported()` probablemente devuelve `false`. **Requiere verificación en headset.**
4. **No conviene un ancla por habitación.** Meta y Microsoft piden crear/reutilizar el ancla a ≤3 m del contenido y no colgar objetos a más de 3 m del origen por efecto palanca ([Meta](https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices), [Microsoft](https://learn.microsoft.com/en-us/windows/mixed-reality/design/spatial-anchors)). Regla: un ancla por objeto colocado; un ancla de zona sólo para clusters rígidos.
5. **La relocalización debe ser un estado, no un `if` al cargar.** Si el ancla no llega a `TRACKING` en 8–10 s, el contenido va a un “estante” verificable, nunca a coordenadas viejas dentro de una pared.

## 2. Snapping magnético

### 2.1 Clasificación y orientación

Con `h` = impacto, `n` = normal unitaria orientada al usuario (`dot(n, cam-h) < 0` → invertir) y `up = UP`:

- **Pared:** `abs(n·up) ≤ 0.5` (60°–90°). Orientar con `yaw = atan2(n.x, n.z)`, `pitch = 0`, `roll = 0`; nunca alinear el *roll* a la normal.
- **Mesa/piso:** `n·up ≥ 0.85` (≤31,8°). Apoyar la **base** del contenido, no su centro.
- **Inclinada:** `0.5 < n·up < 0.85` → no capturar por defecto. El umbral actual (0.35 ≈ 69,5°) deja pasar superficies demasiado tumbadas.

Si el usuario mira la pared con incidencia >55–60°, mantener el panel en la pared y avisar “vista oblicua”; girarlo contra la pared rompe la metáfora de cuadro colgado.

### 2.2 Umbrales

El panel debe **previsualizar** durante el arrastre y **comprometerse** al soltar. Captura y despegue usan umbrales distintos para absorber jitter de mano (1–3 cm) y la malla ruidosa.

| Parámetro | Valor | Unidad | Origen |
|---|---:|---|---|
| Captura a superficie (centro) | 8–12 | cm | Derivado (grosor + jitter). **Verificar en headset** |
| Despegue (histéresis) | 18–25 (≥1,8×) | cm | Derivado |
| Dwell de captura | 120–180 | ms | Derivado |
| Desviación de normal al capturar / despegar | ≤20 / ≥30 | ° | Derivado |
| Pared / mesa | `abs(n·up)≤0.5` / `n·up≥0.85` | — | Geométrico; mesa coincide con controller |
| Offset pared (panel 0,94×0,58) | 3,5–4,5 | cm | Actual 4,5 cm |
| Offset nota / mesa | 1,5–2,0 / 1,0–2,0 | cm | Derivado |
| Captura máx. desde usuario | 3,0 panel / 2,0 nota | m | Regla de ancla ≤3 m; `WALL_MAX_DIST=3,2` |
| Distancia mínima | 0,45 | m | `MIN_ORBIT_DIST` |
| Radio de retículo | 6–10 | cm | Derivado |
| Timeout de ancla / relocalización | 2 / 8–10 | s | Derivado |
| Gracia de tracking perdido | 2 | s | Derivado |
| Contenido↔ancla | ≤3,0 | m | Documentado (Meta/Microsoft) |
| Tope interno por habitación | 64, poda 30 días | — | Política propia; no hay máximo documentado |

Proyección: `p' = p - n * ((p-h)·n - offset)`. El offset debe superar `profundidad/2 + 2 cm` para que el contenido no atraviese la pared al inclinarse.

### 2.3 Ghost / reticle

- Anillo proyectado en el plano, orientado a `n`, radio 6–10 cm, opacidad 0,35–0,5.
- *Footprint* del panel (ancho×alto real) como contorno; color según validez (válido / inclinación no soportada / sin superficie).
- Al capturar: hapto 30–50 ms + *tick* espacial distinto del de despegue (ya existe `SpatialAudioScript.play_chime`).
- El ghost no colisiona ni usa la capa `0x0002` de paneles.

## 3. Máquina de estados

```
                 agarre                 dwell 150 ms + soltar
 FloatingAutoFace ───────► Dragging ─────────────────────► SurfaceLocked
      ▲                       │  │                              │
      │ despegar >25 cm       │  │ sin candidato                │ persist
      │ o >30°                ▼  ▼                              ▼
      └──────────────── FloatingAutoFace                  AnchorCreating
                                                               │ TRACKING
                                                               ▼
                                                        AnchoredPersistent
                                                               │ PAUSED/STOPPED >2 s
                                                               ▼
                                                         Degraded → FallbackShelf
```

- **Ganar la mano:** mientras hay agarre, el snap sólo previsualiza; nunca mueve el panel por debajo del gesto.
- **Compromiso:** `Dragging → SurfaceLocked` sólo con ghost válido ≥150 ms; se apaga `auto_face_user` y se emite hapto + audio.
- **Persistencia:** `SurfaceLocked → AnchorCreating` crea el ancla en espacio local del `XROrigin3D`; recién con `TRACKING` + UUID pasa a `AnchoredPersistent`.
- **Despegar:** tirar >25 cm o rotar >30°, o comando “despegar”; animación de *pop* y retorno a flotante tras 0,3 s.
- **Degradar:** `PAUSED/STOPPED` >2 s congela la última pose y atenúa al 60 %; a los 8–10 s pasa a `FallbackShelf`.

## 4. Reglas por tipo de contenido

| Tipo | Superficie | Orientación | Offset | Anclaje | Regla |
|---|---|---|---|---|---|
| **Panel 2D** | Pared o flotante | Yaw a normal, pitch/roll 0 | 4,5 cm | 1 por panel | Sin `auto_face_user`; despegar con grab bar |
| **Volumen 3D** | Mesa/piso | Yaw al usuario, base apoyada | 1–2 cm | 1 por volumen; zona si cluster | Escala física fija, sin billboard |
| **Nota** | Pared/mesa/aire | Normal o horizontal | 1,5–2 cm | 1 por nota | Crear a ≤1 m del usuario |
| **Web/PDF** (`CompositionLayerQuad`) | Pared o flotante | Yaw a normal, sin roll; ≤10° de inclinación | 5 cm + 1 cm profundidad | 1 por panel | No coplanar con la pared; validar orden/oclusión (T3) |
| **Mapa/diorama** | Mesa | Horizontal (`n·up≥0.9`) | 2 cm | **1 ancla de zona** | Hijos con offsets locales; conjunto ≤3 m del ancla |

El diorama es el “cluster rígido” típico: un ancla central y todos los hijos en su espacio local, como recomienda Microsoft para hologramas con relaciones fijas.

## 5. Persistencia espacial

### 5.1 Godot 4.7

Hay que habilitar `spatial_entity/enabled`, `enable_spatial_anchors`, `enable_persistent_anchors` y, para el flujo automático, `enable_builtin_anchor_detection`. Orden documentado: crear → esperar `ENTITY_TRACKING_STATE_TRACKING` → `persist_anchor()` → guardar UUID ([tutorial](https://docs.godotengine.org/en/4.7/tutorials/xr/openxr_spatial_entities.html), [clase](https://docs.godotengine.org/en/4.7/classes/class_openxrspatialanchorcapability.html)).

- Estados: `STOPPED=1`, `PAUSED=2`, `TRACKING=3` ([tracker](https://docs.godotengine.org/en/4.7/classes/class_openxrspatialentitytracker.html)).
- `unpersist_anchor()` destruye el UUID pero no el ancla: eliminarla en el callback.
- Destruir un ancla aún persistente devuelve error.
- `create_new_anchor()` ganó el parámetro `next` en 4.7 ([upgrade](https://docs.godotengine.org/en/stable/tutorials/migrating/upgrading_to_godot_4.7.html)).
- *Sharing* fuera de alcance (plan §3.8).

### 5.2 Brecha PICO

PICO 4 Ultra es conforme a OpenXR 1.1 desde OS 5.12.0U, pero expone `XR_BD_spatial_anchor`/`_persistence`, no las `XR_EXT_spatial_*`. Godot implementa las Khronos, no las BD ([inventario](https://github.khronos.org/OpenXR-Inventory/extension_support.html)). Opciones:

1. Confirmar soporte en PICO OS 6.
2. Extender `addons/pico_openxr_spatial` con un wrapper `XR_BD_spatial_anchor` + persistencia expuesto a GDScript.
3. Fase 1 sin anclas del sistema: guardar pose relativa al `XROrigin3D` + id de plano/room capture y re-snap al cargar (degradación, no persistencia real).

PICO documenta: colocar dentro de 3 m del HMD, mirar/recorrer la zona, radio máximo de recuperación 5 m y `LocateAnchor` ~1 vez/s (máximo una por frame) ([PICO](https://developer.picoxr.com/document/unity-openxr/spatial-anchor)). Las anclas son *app-scoped*; los *scene anchors* del sistema son de sólo lectura. El permiso probablemente sea `com.picovr.permission.SPATIAL_DATA`, el mismo del mesh: **verificar en headset**.

### 5.3 Objeto vs. zona

- **Por objeto:** todo lo colocado explícitamente (paneles, notas, volúmenes).
- **Por zona:** sólo clusters rígidos (diorama + etiquetas, ventanas acopladas), hijos a ≤3 m.
- **Nunca una sola ancla por habitación:** un panel a 4–5 m acumula error angular y “flota” al acercarse.
- Tope interno: 64 anclas/habitación, poda a 30 días. No hay máximo duro documentado; el costo es de recursos y recuperación.

### 5.4 Metadatos

El runtime guarda pose + UUID; los metadatos son de la app. Esquema versionado con escritura atómica en `user://spatial_anchors.json`:

```json
{"schema":2,"room_id":"...","anchors":[{
  "uuid":"...","kind":"panel","surface":"wall",
  "content":{"id":"notes/abc","local_p":[0,0,0.045],"scale":1.0},
  "created_at":"...","last_seen":"...","confirmed":true
}]}
```

`confirmed=false` si el ancla se creó pero nunca llegó a `TRACKING`; no borrar el registro hasta que el usuario elimine el contenido.

### 5.5 Relocalización y cambio de habitación

1. Cargar el JSON y consultar sólo los UUID de la habitación candidata.
2. Esperar 8–10 s a `TRACKING`; no renderizar en la pose guardada mientras tanto.
3. **Sanear:** comprobar que el ancla cae dentro de los límites y no dentro de la malla (5 rayos). Si está dentro, empujar 10 cm por la normal; si sigue inválida, degradar.
4. **Otra habitación:** si 0 de N se recuperan en 8–10 s, mover todo a un estante a 1,25 m delante del usuario, etiquetado “sin verificar” y con acción “recolocar”. No borrar anclas: puede volver.
5. **Tracking perdido:** conservar pose, atenuar y bloquear escrituras; al recuperar, interpolar 0,2 s para evitar salto.
6. **Sin persistencia:** guardar pose relativa al origen + `plane_id`; al cargar, re-snap a la superficie más cercana y marcar “aproximada”.

## 6. Deltas sobre el código

| Archivo | Hoy | Cambio |
|---|---|---|
| `spatial_panel_3d.gd` (L496–526) | `+0.04 m`, `normal.y<0.35`, offset fijo, estado sólo durante drag | Dwell, histéresis 18–25 cm, 0.5/0.85, `SurfaceLocked` persistente, despegue explícito |
| `spatial_object_controller.gd` (L438–478) | `wall` sin validar normal; `table` con `>0.85` y fallback 0,85 m | Rechazar inclinadas; `TABLE_FALLBACK_Y` sólo sin plano |
| `pico_spatial_mesh_manager.gd` (L224–231) | `trigger_room_capture()` sin flujo de anclas | Señal `room_capture_ready`; consultar planos antes de anclar |
| `project.godot` (L47–52) | `spatial_entity/*=false` | No habilitar si PICO no expone `XR_EXT_spatial_anchor`; fallaría en silencio |
| `addons/pico_openxr_spatial` | Sin anclas | Wrapper BD sólo si se confirma la brecha |

## 7. Requiere verificación en headset

- Soporte real de `XR_EXT_spatial_anchor` en OS 5.12 y OS 6 (`OpenXRInterface.get_available_extensions()`).
- Permiso exacto y diálogo del sistema para anclas persistentes.
- Deriva tras reinicio y tras cambiar de habitación (cm).
- Latencia de `persist_anchor()` y `QuerySpatialAnchorAsync`; no documentada.
- Máximo práctico de anclas antes de degradar tracking (medir 16/32/64).
- `CompositionLayerQuad` pegado a pared con inclinación/oclusión (depende de T3).
- Umbrales de captura/histéresis: derivados, no oficiales; calibrar con 8–12 participantes.

## 8. Fuentes

- Godot 4.7 — Spatial entities: https://docs.godotengine.org/en/4.7/tutorials/xr/openxr_spatial_entities.html
- Godot 4.7 — `OpenXRSpatialAnchorCapability`: https://docs.godotengine.org/en/4.7/classes/class_openxrspatialanchorcapability.html
- Godot 4.7 — `OpenXRSpatialEntityTracker`: https://docs.godotengine.org/en/4.7/classes/class_openxrspatialentitytracker.html
- Godot 4.7 — `XRAnchor3D`: https://docs.godotengine.org/en/4.7/classes/class_xranchor3d.html
- Godot — Upgrade 4.6→4.7: https://docs.godotengine.org/en/stable/tutorials/migrating/upgrading_to_godot_4.7.html
- PICO — Spatial Anchor (OpenXR): https://developer.picoxr.com/document/unity-openxr/spatial-anchor
- PICO — Spatial Anchor (Unity): https://developer.picoxr.com/document/unity/spatial-anchors
- PICO — Extensiones OS 5.12: https://pico.crx.moe/docs/pico-openxr/supported-extensions
- Khronos — Extension Support: https://github.khronos.org/OpenXR-Inventory/extension_support.html
- Meta — Anchors best practices: https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices
- Microsoft — Spatial anchors: https://learn.microsoft.com/en-us/windows/mixed-reality/design/spatial-anchors
- Microsoft — MRTK `SurfaceMagnetism.cs`: https://github.com/microsoft/MixedRealityToolkit-Unity/blob/main/Assets/MRTK/SDK/Features/Utilities/Solvers/SurfaceMagnetism.cs
- Apple — HIG Spatial layout: https://developer.apple.com/design/human-interface-guidelines/spatial-layout

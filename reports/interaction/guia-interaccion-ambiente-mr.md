# Guía práctica: interacción usuario-ambiente en MR (Godot 4.7.2 + PICO 4 Ultra)

**Base:** 7 investigaciones (T1–T7) + 4 barridos de apoyo, en `reports/interaction/`.
**Fecha:** 14/12/2026. **Stack:** Godot 4.7.2 · OpenXR 1.1.54 · PICO 4 Ultra (XR2 Gen 2, 2160²/ojo, ~20,6 PPD, MR a 72 Hz) · `godot_openxr_vendors` + `addons/pico_openxr_spatial`.
**Regla de lectura:** todo número con ⚠ requiere medición en dispositivo; el resto sale de documentación oficial o del código del repo.

---

## 1. Resumen ejecutivo y decisiones rápidas

El problema no son los triángulos (una habitación a `MEDIUM` ≈ 5.000–12.000 tris): son las **ráfagas de reconstrucción de `ArrayMesh` + BVH de colisión por bloque en el hilo principal** y la falta de caché/freeze. La solución es un pipeline por capas: **planos y Scene Capture para colisión, Live Mesh solo para oclusión, congelar al estabilizar**.

| # | Cambio | Impacto | Esfuerzo | Archivo |
|--:|---|---|---|---|
| 1 | `min_query_interval_ms` 120 → 300 (scan) / 500 (reposo); `LOD_COARSE` durante el barrido | −60/−75 % de eventos y de rebuilds | 1 línea + setting | `pico_spatial_mesh_manager.gd` |
| 2 | Cola de bloques con presupuesto **≤2 ms/frame** y colisión diferida (proxy OBB durante scan) | Elimina picos de 10–30 ms | 1–2 días | `pico_spatial_mesh_manager.gd` |
| 3 | `auto_start=false` + flujo de escaneo de **10 s** y freeze al 70 % de cobertura | Primer contenido ≤2 s; batería y calor | 2–3 días | manager + `spatial_environment.gd` + UI |
| 4 | No ocultar planos con el primer bloque; consumir `scene_entity_updated` / `plane_entity_updated` | Colisión barata + semántica + sin huecos | 2–3 días | `spatial_environment.gd` |
| 5 | Snap con histéresis y estado `SurfaceLocked` persistente (auto-face off al fijar) | Deja de “pelearse” con el usuario | 1–2 días | `spatial_panel_3d.gd` |

**Regla de oro:** la app no captura la habitación completa; eso lo hace **Room Capture del OS**. La app hace un micro-escaneo de la zona de trabajo y consume lo que el sistema ya capturó.

---

## 2. Hoja de constantes

### 2.1 Frame, malla y física (T1)

| Parámetro | Valor | Nota |
|---|---:|---|
| Presupuesto MR 72 Hz | **13,89 ms** (CPU útil 8–10 ms) | 90 Hz: 11,11 ms |
| Rebuild de mesh por frame | **≤2 ms** | pico de un frame ≤4 ms |
| Query del mesh | 300 ms (scan) · 500 ms (reposo) | clamp interno 16 ms |
| LOD | `COARSE` scan · `MEDIUM` una vez estabilizado | **`FINE` nunca en runtime** |
| Densidad PICO | 80 / 125 / 250 tris/m² | COARSE / MEDIUM / FINE |
| Triángulos objetivo/habitación | **≤12.000** | el límite real son bodies/draw calls |
| Bodies/draw calls | **15–40** | fusionar bloques en celdas 3–4 m (C++) |
| Bloque de colisión | ≤5.000 tris, solo <1,5 m y estable | trimesh nunca como apoyo |
| Freeze | 70 % cobertura o 10–15 s estable | `keep_out_of_range_blocks(true)` + `stop_spatial_mesh()` |
| Presupuesto de escaneo | 2 bloques/frame | prioridad por distancia |

### 2.2 Tiempos de escaneo (T2)

| Hito | Objetivo | Corte |
|---|---:|---:|
| Primer contenido usable | ≤2 s | 5 s |
| Escaneo guiado mínimo | **10 s** (p95 20 s) | 45 s |
| Escaneo completo opcional | 60–90 s | 120 s |
| Re-escaneo de zona | 5–10 s | 15 s |
| Validación tras standby | ≤2 s | 5 s → fallback |
| Detección de sala distinta | ≤2 s | — |

Cobertura suficiente: suelo con usuario dentro + 6 rayos con impacto + mesa (≥0,6×0,4 m, ≤1,5 m, ±45°) **o** pared frontal ≤2,5 m. Parada temprana; nunca exigir 360°.

### 2.3 Oclusión y registro (T3)

| Parámetro | Valor |
|---|---:|
| Inflado de malla / bias estático | 1–2 cm (inverso al bias Meta de 0,06×distancia) |
| Offset de panel en pared / mesa | 1,5–2,5 cm / 3–8 mm |
| Error tolerable a 30–60 cm / 2 m | 5–10 mm / 1,5–3 cm |
| Desfase de passthrough | 30–60 ms → 3–6 cm a 1 m/s |
| Proxy de mano | depth-only, 1–2 cm delante, predicción 1 frame |
| Sombra de contacto | decal claro 0,25–0,45 de alpha, radio 1,2× objeto, 0,15–0,3 ms |
| `submit_depth_buffer` | **no activar** (~3,3 GB/s y no ocluye passthrough) |

### 2.4 Snap y anclaje (T4)

| Parámetro | Valor |
|---|---:|
| Captura / despegue | 8–12 cm / 18–25 cm |
| Dwell de captura | 120–180 ms |
| Pared / mesa | `abs(n·up) ≤ 0,5` / `n·up ≥ 0,85` |
| Offset panel / nota / diorama | 3,5–4,5 cm / 1,5–2 cm / 2 cm |
| Contenido ↔ ancla | ≤3 m (nunca 1 ancla por habitación) |
| Timeout `TRACKING` / gracia de tracking | 8–10 s / 2 s |
| Recuperación práctica | ~5 m (PICO) |
| Metadatos | `user://spatial_anchors.json`, esquema versionado, escritura atómica |

### 2.5 Ergonomía y targets (T5 + guías)

| Parámetro | Valor |
|---|---:|
| Near / transición / mid / far | 0,30–0,55 / 0,55–0,75 / 0,75–1,75 / 1,75–3,2 m |
| Franja prohibida para UI | 0,50–0,80 m |
| Lectura sostenida (VAC) | ≥1,0 m (0,75 m transición; 0,45–0,55 m solo micro) |
| Panel 0,94 m a 1,25 m | 41,2° (correcto) |
| Body 15 px | 0,69° @1,25 m; cómodo hasta 1,43 m; 26 px a 2,5 m; 34 px a 3,2 m |
| Target gaze / rayo / toque | 3,0° (66 px @1,25 m) / 1,0° / 2,0° |
| Separación de targets | 1,0° y ≥12 mm (22 px @1,25 m) |
| Yaw / pitch abajo / arriba | ±30° (máx. 45°) / 0 a −20° (máx. −35°) / ≤+10° |
| Manos en reposo | 0,60–0,70 m (sentado); plano 7,5 cm bajo el codo |

### 2.6 Contacto físico y semántica (T6)

| Regla | Valor |
|---|---:|
| Contacto / hover / salida | 8 / 15–25 / 20 mm |
| Penetración visual / target táctil | 2 mm / ≥30 mm |
| Keep-out persona | 0,6 m × 2,0 m |
| Holgura mueble / objeto frágil | 0,15 m / 0,10 m |
| Penetración física tolerada | 20 mm; reposo <5 mm/s 0,5 s → freeze |
| Física | Jolt + enhanced internal edge removal, 90 Hz |

### 2.7 Deixis y feedback (T7)

| Regla | Valor |
|---|---:|
| Ventana dura mano↔palabra | −350 … +350 ms |
| Prórroga con candidato estable | −700 … +900 ms (peso ×0,8) |
| Score | `S = 0,50·mano + 0,30·mirada + 0,20·contexto` |
| Auto / preview / preguntar | ≥0,72 / 0,45–0,72 / <0,45 |
| Conos rayo / mirada | 6°/12° · 8°/14° (histéresis) |
| Contexto para GPT Live | ≤400 tokens, por evento, nunca por frame |
| Preview / undo | 700 ms / 6 s |

---

## 3. Tablas de decisión

### 3.1 Planes vs Scene Capture vs Live Mesh vs congelado

| Necesidad | Usar | Por qué |
|---|---|---|
| Colisión y semántica | **Scene Capture** (`XR_BD_spatial_scene`) | Cajas 2D/3D y polígonos: BVH ~0 |
| Fallback y snapping inmediato | **Planes** (`XR_BD_spatial_plane`) | Disponibles al instante, baratos |
| Oclusión visual | **Live Mesh COARSE** | 80 tris/m², suficiente para depth |
| Estado estable | **Mesh congelado/persistido** | Coste ~0, menos batería |
| Runtime MR | **Nunca `FINE`** | Duplica tris sin ganar oclusión |

### 3.2 Oclusión por tipo de objeto

| Objeto | Técnica |
|---|---|
| Malla de habitación | depth-only + inflado 1–2 cm; excluir `human`; quitar `render_priority` |
| Manos | proxy esqueletal depth-only + predicción 1 frame |
| Panel SubViewport | depth normal; borde dither opcional |
| `OpenXRCompositionLayerQuad` | Modo A: `alpha_blend`, `sort_order=1`, fade por proximidad. Modo B: `hole_punch`, `sort_order=-1`, **sin** alpha_blend |
| Volumen/panel alpha | máscara ½ res + blur (CompositorEffect) para desvanecer, no para ocluir opacos |
| Sombras | decal radial claro sobre `table`/`floor` |

### 3.3 Contenido × superficie

| Contenido | Pared | Mesa | Aire |
|---|---|---|---|
| Panel 2D | yaw a normal, offset 4,5 cm, lock | base apoyada, offset 1–2 cm | flotante + auto-face |
| Volumen 3D | no recomendado | escala física fija, base apoyada | flotante |
| Nota | offset 1,5–2 cm | horizontal, 1,5–2 cm | flotante |
| Web/PDF | ≤10° inclinación, 5+1 cm | no | flotante, validar oclusión |
| Mapa/diorama | no | horizontal, 1 ancla de zona | no |

### 3.4 Anclaje y recuperación

| Situación | Acción |
|---|---|
| Colocación normal | 1 ancla por objeto; cluster rígido = 1 ancla de zona |
| Ancla no llega a `TRACKING` en 8–10 s | No renderizar en pose vieja; reintentar; luego “estante” a 1,25 m marcado “sin verificar” |
| 0 de N anclas recuperadas | Asumir cambio de habitación; no borrar anclas; ofrecer “Usar esta / Escanear / Ahora no” |
| Tracking perdido | Congelar pose, atenuar 60 %, bloquear escrituras, interpolar 0,2 s al volver |
| Sin persistencia disponible | Guardar pose relativa al `XROrigin3D` + `plane_id`; re-snap al cargar y marcar “aproximada” |

### 3.5 Semántica real → comportamiento

| Semántica | Comportamiento | Fuente / error |
|---|---|---|
| `FLOOR` | soporte y raycast | plano/polígono; sin floor usar y=0 |
| `WALL` | passive haptics vertical; pad 1,2–1,8 m; zona libre 5 cm | bbox 2D; drift >2 cm recalibrar |
| `TABLE` | modo trabajo dentro del box −5 cm | bbox 3D; fallback 0,85 m solo sin plano |
| `SCREEN` | extender alrededor sin tapar la física | etiqueta + extents; si duda, confirmar |
| `KEYBOARD`/`MOUSE` | pistas, nunca dibujar teclas encima | Object Tracking (brecha C++); pérdida >300 ms ocultar |
| `DOOR`/`WINDOW` | zona libre 30 cm | bbox 2D; si no se detecta, no colocar |
| `HUMAN` | keep-out móvil 0,6×2 m | emisión no documentada ⚠; fallback depth |

---

## 4. Flujos y máquinas de estado

### 4.1 Ciclo de vida del escaneo (T2)

```mermaid
stateDiagram-v2
    [*] --> BOOT
    BOOT --> PERMISO
    PERMISO --> PROBE_OS: concedido
    PERMISO --> DEGRADADO: denegado
    PROBE_OS --> CARGA_OS: sala del usuario
    PROBE_OS --> SALA_DISTINTA: sala pero fuera
    PROBE_OS --> SCAN_RAPIDO: sin sala
    SALA_DISTINTA --> SCAN_RAPIDO: "Escanear"
    SCAN_RAPIDO --> EVAL: 10 s o cobertura
    EVAL --> CONGELADO: suficiente
    EVAL --> PARCIAL: insuficiente
    CARGA_OS --> CONGELADO
    CONGELADO --> READY
    READY --> STANDBY: pausa
    STANDBY --> VALIDA: reanudar
    VALIDA --> READY: anclas OK
    VALIDA --> PROBE_OS: falla
    READY --> RESCAN: mueble/deriva/voz
    RESCAN --> SCAN_RAPIDO: solo zona
```

`READY` siempre alcanzable: el peor caso es `DEGRADADO` con colocación manual, nunca una pantalla bloqueada.

### 4.2 Colocación (T4)

```
FloatingAutoFace --grab--> Dragging --dwell 150 ms + release--> SurfaceLocked
      ^                        |                                    |
      |  >25 cm o >30°         | sin candidato                      | persist
      +------------------------+------------------------------- AnchorCreating
                                                                   | TRACKING
                                                          AnchoredPersistent
                                                                   | PAUSED >2 s
                                                             Degraded -> FallbackShelf
```

Al fijar: `auto_face_user=false` y `keep_in_view` off. Al despegar: pop 0,3 s y vuelta a flotante.

### 4.3 Arbitraje multimodal (T7)

```
0. Restricciones duras: anti-penetración, seguridad, tracking, pinned.
1. Contacto activo -> la mano posee; la voz se encola 200 ms tras release.
2. Comando explícito con destino nombrado y mano idle -> ejecuta
   (destructivo/anclaje: confirmar; fuera de FOV: preview).
3. Deíctico + rayo -> fusión por score; mirada corrobora (si diverge >18°, preguntar).
4. Solo mirada + voz -> selección, nunca colocación precisa.
5. Automatismos (snap, auto-face, keep-in-view) por debajo; se suspenden 800 ms
   tras cualquier intención explícita.
```

---

## 5. Antipatrones

| # | Antipatrón | Síntoma | Causa | Solución |
|--:|---|---|---|---|
| 1 | Escaneo automático invisible | batería, huecos, “¿por qué tarda?” | `auto_start=true` sin UX | arrancar tras intención + estado visible |
| 2 | Exigir 360° o toda la casa | abandono | copiar el flujo del OS | 150° frontales + mejora opcional |
| 3 | Wireframe permanente | ruido, rompe la ilusión | material de debug | overlay temporal + fade |
| 4 | Apagar planos con el primer bloque | huecos y física cara | `first_mesh_received` | ocultar por superficie al alcanzar cobertura |
| 5 | Reconstruir BVH por bloque en main | picos de 10–30 ms | `set_faces()` inmediato | proxy OBB + cola 2 ms/frame |
| 6 | Trimesh como apoyo de objetos | vibración, hundimiento | física sobre malla ruidosa | cajas/planos; trimesh solo raycast |
| 7 | Hole punch con `sort_order` positivo | la capa no se recorta | orden + alpha incompatible | `sort_order=-1`, sin alpha_blend |
| 8 | `shadow_to_opacity` sin alpha ni luz | no hace nada | shader sin ALPHA/luz | decal claro |
| 9 | `submit_depth_buffer=true` | −3,3 GB/s y no ocluye | creer que ocluye passthrough | desactivar |
| 10 | Reiniciar escaneo al volver de standby | la malla “desaparece” | sin freeze/persistencia | congelar, validar, reanudar |
| 11 | Reutilizar sala vieja en silencio | paneles dentro de paredes | no comprobar sala | prompt “sala distinta” |
| 12 | Voz que ignora la mano | “poné esto en esa pared” va a otra | raycast desde la cabeza | `target_type` + rayo de mano |
| 13 | Colocación solo por mirada | imprecisa y agotadora | sin rayo/pinza | mano > mirada para colocar |
| 14 | Audio 3D para elevación | no se percibe arriba/abajo | Godot sin HRTF | retículo + halo + micro-desaceleración |
| 15 | Sin undo en comandos espaciales | miedo a mover | sin historial | undo 6 s + preview en riesgo |

---

## 6. Checklists

### 6.1 Rendimiento antes de exportar el APK
- [ ] `auto_start=false` y scan disparado por intención.
- [ ] `LOD_COARSE` en scan; `MEDIUM` una sola vez; sin `FINE`.
- [ ] Query 300/500 ms; cola ≤2 ms/frame; `mesh_ms` y `collision_ms` en `get_stats()`.
- [ ] Colisión por proxies durante scan; trimesh solo <1,5 m y estable.
- [ ] Planos no ocultos hasta cobertura; `scene_entity_updated` conectado.
- [ ] Freeze al 70 %/10–15 s y provider detenido.
- [ ] ≤12k tris, 15–40 bodies, sin `submit_depth_buffer`.
- [ ] Probar 72 Hz sostenidos con perfilador (no confiar en el editor).

### 6.2 Ergonomía por panel/volumen
- [ ] Panel principal a 1,25–1,75 m; nada interactivo en 0,5–0,8 m.
- [ ] Body ≥0,60°; a 2,5 m usar ≥26 px; a 3,2 m ≥34 px o solo título.
- [ ] Target ≥3° para gaze (66 px @1,25 m) y separación ≥1° (22 px).
- [ ] Contenido dentro de ±30° yaw, −20°…+10° pitch.
- [ ] Ningún panel pegado a la cabeza; auto-face off si está anclado.
- [ ] Animaciones <300 ms (pequeñas) y 300–800 ms (grandes).

### 6.3 Validación en habitación real
- [ ] Arranque en frío: contenido ≤2 s; primer mesh ≤5 s.
- [ ] Escaneo guiado de 10 s con cobertura C1–C5; salida “Ahora no”.
- [ ] Mano real delante de panel y de `CompositionLayerQuad` (modo A/B).
- [ ] Reinicio: anclas recuperadas o estante “sin verificar”; nada dentro de paredes.
- [ ] Cambio de habitación: prompt y contenido no reubicado en silencio.
- [ ] Mesa movida: re-query y re-snap sin re-escanear toda la sala.
- [ ] Comando de voz con mano apuntando a otra pared: gana la mano.

---

## 7. Plan de aplicación al repo

| Hallazgo | Archivo | Cambio | Tipo | Sprint |
|---|---|---|---|---|
| Política de scan/LOD/intervalo | `scripts/xr/pico_spatial_mesh_manager.gd` | `auto_start=false`, LOD/intervalo por estado, freeze | GDScript | S1 |
| Picos por bloque | idem | cola con presupuesto 2 ms, proxy OBB, colisión diferida, stats | GDScript | S1 |
| Planos y semántica sin usar | `scripts/xr/spatial_environment.gd` | consumir `scene_entity_updated`/`plane_entity_updated`; no ocultar planos; decals | GDScript | S2 |
| Snap sin estado | `scripts/ui/spatial_panel_3d.gd` | dwell, histéresis 18–25 cm, `SurfaceLocked`, offsets, auto-face off | GDScript | S2 |
| Colocación por voz ciega | `scripts/workspace/spatial_object_controller.gd` | `target_type`, rayo de mano, validar normal, `TABLE_FALLBACK_Y` solo sin plano | GDScript | S3 |
| Registry sin superficie/tiempo | `scripts/workspace/spatial_scene_registry.gd` | `object/surface/point`, conos 6/12°, dwell 120 ms, score | GDScript | S3 |
| Quad mal configurado | `scripts/ui/spatial_web_panel_3d.gd` | Modo A/B, `sort_order`, fade por proximidad | GDScript | S4 |
| Oclusión dura | `pico_spatial_mesh_manager.gd` + shader | inflado 1–2 cm, dither, excluir `human`, quitar `render_priority` | GDScript/shader | S4 |
| Audio sin elevación | `scripts/audio/spatial_audio.gd` | corregir centinela `Vector3.ZERO`; emitir en `hit.position` | GDScript | S4 |
| Tipografía/targets | `scripts/ui/visionos_theme.gd` | 26/34 px en pared, 66 px targets gaze | GDScript | S4 |
| Física | `project.godot` | `physics/3d/physics_engine="Jolt Physics"` | setting | S3 |
| Anclas | `addons/pico_openxr_spatial` + manager | wrapper `XR_BD_spatial_anchor`/persistencia **solo si** el runtime no expone `XR_EXT_spatial_anchor` | C++ | S5 |
| Fusión de bloques/decimación | `addons/pico_openxr_spatial` | presupuesto de snapshot en C++, celdas 3–4 m, decimación | C++ | S5 |
| Object Tracking | GDExtension | bind `XR_PICO_dynamic_object_tracking` (teclado/mouse) | C++ | S6 |

**Orden:** S0 medir (0,5 d) → S1 quick wins (1–2 d) → S2 UX+freeze (2–3 d) → S3 colisión/colocación (3 d) → S4 oclusión/legibilidad (2 d) → S5 anclas/C++ (5 d) → S6 extras.

---

## 8. Fuentes, confianza y contradicciones

**Reportes base:** `01-mapeo-rendimiento.md`, `02-ux-escaneo.md`, `03-oclusion-registro.md`, `04-anclaje-persistencia.md`, `05-ergonomia.md`, `06-fisica-muebles.md`, `07-multimodal-ambiente.md`, y apoyo `10-github-repos.md`, `11-community-forums.md`, `12-design-guidelines.md`, `20-fast-room-mapping.md`, `21-anchors-relocalization.md`.

**Verificado en documentación oficial:** presupuesto 72/90 Hz y ≥72 FPS de PICO; densidades de malla 80/125/250 tris/m²; `XrSpatialMeshLodBD`; `ConcavePolygonShape3D` como forma más lenta; `AudioStreamPlayer3D` sin HRTF; `submit_depth_buffer` y su coste; HIG de Apple/Meta/PICO para zonas y targets.

**Respaldado por guías/estudios (no API):** umbrales de snap e histéresis, tiempos de 10 s de escaneo, VAC a 0,45 m, tolerancias de registro 5–10 mm, ventanas de deixis, keep-out de personas.

**Requiere verificación en headset ⚠:**
- Soporte real de `XR_EXT_spatial_anchor` vs `XR_BD_spatial_anchor` según OS 5.12/6 → comprobar `OpenXRInterface.get_available_extensions()`.
- Emisión de `HUMAN` y de `bounding_box_3d` para todas las clases de mueble.
- Llegada de `OpenXRPlaneTracker` con `spatial_entity/enabled=false`.
- Coste real de `set_faces()` y tamaño de bloque (instrumentar).
- Focal de PICO (1,5–2 m es supuesto) y efectividad del hole punch con/sin alpha.
- Jolt + física en hilo separado en PICO.

**Contradicciones resueltas:**
1. **Anclas:** T4 dice que PICO solo expone `XR_BD_*`; `10-github-repos` y `21-anchors` dicen que `XR_EXT_spatial_anchor` está anunciada. → No habilitar flags a ciegas: consultar extensiones en runtime y elegir wrapper BD solo si falta EXT.
2. **Polling:** la comunidad dice que bajar 120 ms “no mejora nada”; T1 mide −60/−75 % de eventos. → Ambos: el polling reduce eventos, pero el pico persiste si se reconstruye BVH; hacer las dos cosas.
3. **Targeting:** Meta prioriza mirada sobre rayo; T7 propone mano > mirada para *colocación*. → Exponer ajuste “prioridad puntero / prioridad mirada” y medir.
4. **Distancia de contenido:** Apple ≥1 m, Meta 0,45 m para toque, PICO lanza a 1,75 m. → Zonas por tarea, no una distancia única.

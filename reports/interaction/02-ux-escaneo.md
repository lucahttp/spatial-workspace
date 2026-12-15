# T2 — UX de escaneo rápido, onboarding espacial y recuperación de habitación

**Proyecto:** `godot-spatial-workspace` · Godot 4.7.2 · OpenXR 1.1.54 · PICO 4 Ultra (PICO OS 5.x, Integration SDK 3.x) · `addons/pico_openxr_spatial`
**Alcance:** flujo UX del mapeo, tiempos, cobertura, degradación y antipatrones. No cubre rendimiento (T1), oclusión (T3) ni snapping (T4). **Fecha:** 2026-12-14.

## Resumen

- Hoy `auto_start = true` escanea sin explicar nada y `spatial_environment.gd` apaga los planos con el primer bloque: el usuario no entiende la espera y se pierde cobertura barata.
- Meta recomienda diferir la escena; Apple HIG pide onboarding rápido y opcional. La app debe abrir usable y completar oclusión después.
- El escaneo guiado útil dura **~10 s**, no minutos: el caso Snap/Tiny Motors fijó 10 s y halló que los usuarios rechazan recorrer toda la sala; 150° frontales bastan.
- La cobertura se mide con rayos y polígonos (6 rayos de Meta; punto-en-polígono), no con “% de mesh”.
- Congelar es un estado de primera clase: `freeze_scanning()` ya existe; falta dispararlo por cobertura y no reiniciar tras standby.

## 1. Evidencia de plataforma y apps

|Plataforma / app|Flujo observado|Lección|
|---|---|---|
|**Meta Horizon OS — Space Setup**|Flujo de sistema, asistido; guarda 15 salas; Scene Mesh estática (objetos dinámicos “horneados”); recomienda visualizar la mesh al inicio y ofrecer captura nueva si el usuario está fuera; no usarla para alta precisión. [Best Practices (2026-10-07)](https://developers.meta.com/horizon/documentation/native/scene-best-practices) · [OpenXR Scene](https://developers.meta.com/horizon/documentation/native/android/openxr-scene-overview)|Reutilizar captura del OS, visualizar cobertura y detectar “sala distinta”.|
|**Meta — permiso espacial**|Explicador único + consentimiento; pedirlo **en contexto** y ofrecer fallback. [Doc](https://developers.meta.com/horizon/documentation/unity/unity-spatial-data-perm)|Pre-prompt propio; negar el permiso no debe negar la app.|
|**Apple visionOS / RoomPlan**|visionOS mapea en el dispositivo; ARKit pide permiso en Full Space. RoomPlan muestra contornos animados, mini-modelo 3D e instrucciones (distancia, luz, velocidad) y desaconseja escaneos >5 min. [Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy) · [RoomPlan](https://developer.apple.com/documentation/roomplan) · [WWDC22](https://developer.apple.com/videos/play/wwdc2022/10127)|Escaneo silencioso progresivo + guía solo si falta cobertura.|
|**PICO 4 Ultra — Room Capture**|App de sistema; desde v5.10.1.U es automática, con efectos visuales y **voz**; las apps **no pueden capturar espacios**, solo invocarla y consumir anclas. PXRC-M1004/1005 piden guiar el escaneo completo y volver a la captura previa; M1006 exige MR tras pausa. [Scene Capture (OS 5.14+)](https://developer.picoxr.com/document/unity/scene-capture) · [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview) · [v5.10.1.U](https://community.picoxr.com/sea/post/7402520750706049029)|Delegar la sala completa al OS; la app hace micro-escaneo local.|
|**Android XR**|`SCENE_UNDERSTANDING_COARSE` (planos/raycast/anchors) y `FINE` (depth/meshing) son permisos peligrosos de runtime; feedback visual/audio y 72 fps. [Permisos](https://developer.android.com/develop/xr/permissions) · [Diseño](https://developer.android.com/design/ui/xr/guides/considerations)|Separar permiso grueso y fino; explicar el beneficio.|
|**HoloLens / MRTK**|“Los usuarios no saben qué hace un buen escaneo”: mostrar volumen pendiente y dónde mirar; el mapeo completo lleva 15–20 min. [Room scan visualization](https://learn.microsoft.com/en-us/windows/mixed-reality/design/room-scan-visualization) · [HoloLens spaces](https://learn.microsoft.com/en-us/hololens/hololens-spaces)|La UI debe decir **qué falta**, no solo “escaneando…”.|
|**Snap / Tiny Motors**|Especificación de **10 s**; los testeos mostraron rechazo a caminar toda la sala; se adoptó **150°** con rueda de progreso, flechas y mejora opcional. [Caso](https://robertlumsden.design/projects/a-10-second-vr-room-scan)|Objetivo 10 s y cobertura por cono frontal; 360° opcional.|
|**Demeo / Figmin / VD / Immersed**|Demeo pide room setup y pega el tablero a una mesa; Figmin activa mapeo solo para física/relighting; Virtual Desktop e Immersed usan passthrough/portales opcionales. [Demeo](https://www.androidcentral.com/gaming/virtual-reality/i-played-virtual-dandd-on-a-real-table-with-the-quest-pro-and-it-was-amazing) · [Figmin](https://mixed-news.com/en/meta-quest-3-passthrough-relighting-figmin-xr) · [VD](https://xrguidebook.com/guides/virtual-desktop/)|Un requisito claro (“una mesa”), no un escaneo genérico ni un peaje.|

## 2. Máquina de estados

```mermaid
stateDiagram-v2
    [*] --> BOOT
    BOOT --> PERMISO: sesion XR lista
    PERMISO --> DEGRADADO: denegado
    PERMISO --> PROBE_OS: concedido
    PROBE_OS --> CARGA_OS: sala y usuario dentro
    PROBE_OS --> SALA_DISTINTA: sala pero fuera
    PROBE_OS --> SCAN_RAPIDO: sin sala
    SALA_DISTINTA --> CARGA_OS: "Usar esta"
    SALA_DISTINTA --> SCAN_RAPIDO: "Escanear"
    SALA_DISTINTA --> DEGRADADO: "Ahora no"
    SCAN_RAPIDO --> EVAL: cobertura minima o 45 s
    EVAL --> CONGELADO: suficiente
    EVAL --> PARCIAL: insuficiente
    CARGA_OS --> CONGELADO
    CONGELADO --> READY
    PARCIAL --> READY
    READY --> STANDBY: pausa / cambio de app
    STANDBY --> VALIDA: reanudar
    VALIDA --> READY: anclas OK
    VALIDA --> PROBE_OS: relocalizacion falla
    READY --> RESCAN: mueble / deriva / voz
    RESCAN --> SCAN_RAPIDO: solo zona
    READY --> PROBE_OS: cambio de sala
    DEGRADADO --> PERMISO: reintentar
```

`READY` siempre debe ser alcanzable; el peor caso es `DEGRADADO` con colocación manual, nunca una pantalla bloqueada.

## 3. Tiempos y criterios

|Hito|Objetivo|Corte|Base|
|---|---:|---:|---|
|Primer contenido usable|≤2 s|5 s|Meta: diferir escena; Apple: onboarding opcional|
|Pre-prompt de permiso|≤8 s lectura|—|Meta/Apple: explicar antes del diálogo|
|Escaneo guiado mínimo|**10 s** (p95 20 s)|45 s|Snap fijó 10 s; Meta tarda ~20 s–minutos|
|Escaneo completo opcional|60–90 s|120 s|Apple: evitar >5 min; HoloLens: 15–20 min|
|Re-escaneo de zona|**5–10 s**|15 s|Micro-escaneo local|
|Validación tras standby|≤2 s|5 s → fallback|PICO PXRC-M1006|
|Detección de sala distinta|≤2 s|—|6 rayos + polígono de suelo|

> 10/45/120 s y C3–C6 son propuesta basada en evidencia, no límites de PICO. **[requiere verificación]** con 10–15 usuarios en 5 habitaciones.

|ID|Criterio de “cobertura suficiente”|Umbral propuesto|Fuente|
|---|---|---|---|
|C1|Suelo detectado y usuario dentro del polígono|punto-en-polígono=true|Meta, floor anchor|
|C2|6 rayos desde la cabeza impactan geometría|6/6 a 0,3–4 m|Meta, “usuario dentro”|
|C3|Mesa/escritorio en cono de trabajo|≥0,6×0,4 m, 0,4–1,1 m de alto, ≤1,5 m, ±45°|**[requiere verificación]**|
|C4|Pared para montaje|≤2,5 m, normal al usuario, ±30° yaw|**[requiere verificación]**|
|C5|Malla en cono de trabajo|≥80 % rayos con impacto a 3 m; sin hueco >30 cm en radio 1,5 m|**[requiere verificación]**|
|C6|Semántica mínima|`table`/`desk` + `wall`|28 labels PICO|

**Parada temprana:** C1+C2+C3 (o C4) antes de 10 s → congelar y ofrecer “Mejorar cobertura” como acción secundaria. Nunca exigir 360°.

## 4. Señales

- **Visual:** overlay de cobertura (puntos o triplanar por altura, puntos que se achican con la distancia); al congelar, fade a 0–15 % o apagar. Wireframe permanente = antipatrón.
- **Progreso:** rueda/barra por sector (izquierda/frente/derecha), no un porcentaje global que se estanca; flecha al sector sin cobertura.
- **Texto:** una línea, verbo primero: “Mirá a la izquierda”, “Acercate a la mesa”, “Listo”.
- **Audio/háptica:** campanita corta y espacializada al 25/50/75/100 % y pulso único al completar, sin loop. La voz de PICO Room Capture es del sistema; eficacia no documentada: **[requiere verificación]**.
- **Cuello:** no pedir techo ni agacharse; suelo del boundary/OS; pitch ±30°.

## 5. Degradación

|Situación|UX|Fallback con APIs actuales|
|---|---|---|
|`SPATIAL_DATA` denegado|“Sin datos espaciales no hay oclusión; podés seguir con paneles flotantes”. “Abrir ajustes” / “Reintentar”|`error_reported` da el motivo; no loop. Paneles a `ERGONOMIC_DIST` y colocación manual. **[requiere verificación]** si quedan planos.|
|Escaneo parcial|Badge “Oclusión parcial”, zonas grises, CTA “Mejorar”|Física/oclusión solo dentro de C5; no ocultar planos antes.|
|Sala distinta|“Parece que estás en otra habitación”: “Usar esta” / “Escanear” / “Ahora no”|C1/C2; `trigger_room_capture()`; no mover contenido guardado en silencio.|
|Standby|Spinner ≤2 s; mensaje único si falla|No `clear_meshes()`; validar anclas; PXRC-M1006.|
|Relocalización fallida|UI frente al usuario; ofrecer re-escanear|Reintentar `PROBE_OS`; a los 5 s, `DEGRADADO`.|
|Error de proveedor|Toast con causa y “Reintentar”; workspace sigue|`start_scanning()`/`resume_scanning()`; respetar 120 ms.|

## 6. Re-escaneo puntual

|Disparador|Señal|Acción|
|---|---|---|
|Usuario|Voz “re-escanear mesa/zona”, botón o palm menu|Micro-escaneo 5–10 s|
|Mueble movido|Bloque eliminado o geometría nueva >20 cm en 1,5 m durante >2 s|“Actualizar esta zona”|
|Deriva|Panel anclado se separa >5 cm del plano/mesh|Revalidar; si persiste, re-escanear|
|Usuario se movió|>2 m del centroide o C1 falla|Repetir `PROBE_OS`|
|Cambio de piso|Δ altura >5 cm|Invocar Room Capture|
|Vuelta de Room Capture|Captura completada|Recargar y recalcular C1–C6|

**Limitación verificada:** el GDExtension solo expone `clear_mesh_cache()` global y `set_keep_out_of_range_blocks()`; no hay borrado por región. Workaround: congelar, `keep_out_of_range_blocks=false`, descartar en GDScript solo los bloques del radio, reanudar 5–10 s y congelar. **[requiere verificación]**.

## 7. Antipatrones

|#|Antipatrón|Síntoma|Causa|Solución|
|---:|---|---|---|---|
|1|Escaneo automático invisible|Batería, huecos, “¿por qué tarda?”|`auto_start=true` sin UX|Arrancar tras intención y mostrar estado|
|2|Bloquear hasta escanear toda la casa|Abandono temprano|Copiar el flujo del OS|Contenido primero; cobertura progresiva|
|3|Exigir 360°|El usuario se niega a caminar|Suponer que hace falta todo|150° + mejora opcional|
|4|Wireframe permanente|Ruido, se rompe la ilusión|Dejar material de depuración|Overlay temporal y fade|
|5|Sin feedback de cobertura|No sabe cuándo terminar|Solo “escaneando…”|Rueda por sector + flecha|
|6|Reiniciar al volver de standby|Frustración, malla “desaparece”|Sin persistencia/validación|Congelar, validar, reanudar|
|7|Reutilizar sala vieja en silencio|Paneles dentro de paredes|No comprobar C1/C2|Prompt de sala distinta|
|8|Permiso en frío, sin contexto|Denegación y reintentos|Diálogo del sistema sin pre-prompt|Explicar beneficio y pedir en uso|
|9|Mesh como geometría precisa|Objetos flotando/clipeando|Ignorar que es low-fidelity|Planos para colocar, mesh para ocluir|
|10|Apagar planos con el primer bloque|Huecos y física cara|`first_mesh_received` oculta planos|Mantener hasta C5 y crossfade|
|11|Obligar a mirar techo/suelo o agacharse|Fatiga de cuello/rodillas|Guion genérico|Omitir techo; suelo del OS; modo sentado|
|12|Sin “Ahora no” ni “Cancelar”|Sensación de secuestro|Flujo modal|Salida visible y reanudable|
|13|Guía solo por voz|Inaccesible con ruido/sordera|Un solo canal|Texto + íconos + audio opcional|
|14|Re-escanear todo por una silla|60–90 s perdidos|Sin disparadores locales|Parche de zona|

## 8. Aplicación al repo (sin cambios de código aquí)

- `pico_spatial_mesh_manager.gd`: `auto_start=false`; `freeze_scanning()` al cumplir C1–C5, `resume_scanning()` para el parche, `trigger_room_capture()` para la sala completa; `get_stats()` alimenta el progreso.
- `spatial_environment.gd`: no ocultar planos en `_on_pico_first_mesh_received()`; hacerlo al alcanzar C5 (o nunca si se usan para colocación).
- UI: onboarding de una pantalla, badge de estado y pre-prompt antes de `_request_spatial_data_permission()`; hasta C4, paneles flotantes a `ERGONOMIC_DIST`.

## 9. Brechas y “requiere verificación”

- No hay API PICO documentada de cobertura por zona ni borrado regional de mesh; C5 se calcula en la app.
- No está documentado si `OpenXRPlaneTracker` sigue disponible sin `SPATIAL_DATA` en PICO 4 Ultra.
- PICO OS 6 (2026) cambia UI y Spatial SDK; verificar Room Capture en el build objetivo.
- Los umbrales y la eficacia de los sonidos son propuestas; el caso de 10 s es de Spectacles, no de PICO.

## 10. Fuentes

- Meta, *Scene Best Practices* (2026-10-07): <https://developers.meta.com/horizon/documentation/native/scene-best-practices>
- Meta, *OpenXR Scene*: <https://developers.meta.com/horizon/documentation/native/android/openxr-scene-overview>
- Meta, *Spatial Data Permission*: <https://developers.meta.com/horizon/documentation/unity/unity-spatial-data-perm>
- PICO, *Scene Capture* (OS 5.14+): <https://developer.picoxr.com/document/unity/scene-capture>
- PICO, *PXRC* (M1004–M1006): <https://developer.picoxr.com/document/distribute/app-review-overview>
- PICO, *v5.10.1.U Room Capture*: <https://community.picoxr.com/sea/post/7402520750706049029>
- Apple, *RoomPlan*: <https://developer.apple.com/documentation/roomplan> · *WWDC22*: <https://developer.apple.com/videos/play/wwdc2022/10127>
- Apple HIG, *Onboarding* / *Privacy*: <https://developer.apple.com/design/human-interface-guidelines/onboarding> · <https://developer.apple.com/design/human-interface-guidelines/privacy>
- Android XR, *Permissions* / *Considerations*: <https://developer.android.com/develop/xr/permissions> · <https://developer.android.com/design/ui/xr/guides/considerations>
- Microsoft, *Room scan visualization* / *HoloLens spaces*: <https://learn.microsoft.com/en-us/windows/mixed-reality/design/room-scan-visualization> · <https://learn.microsoft.com/en-us/hololens/hololens-spaces>
- Snap/Tiny Motors: <https://robertlumsden.design/projects/a-10-second-vr-room-scan>
- UploadVR, *Continuous meshing* (2025-05-02): <https://www.uploadvr.com/developer-implemented-continuous-scene-meshing-quest-3-lasertag/>

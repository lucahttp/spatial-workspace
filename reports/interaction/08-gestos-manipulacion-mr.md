# Gestos de manos y manipulación de elementos MR (Godot 4.7.2 + PICO 4 Ultra)

**Alcance:** gestos de mano y manipulación directa/indirecta de paneles, volúmenes, notas, web/PDF y mapas en la app nativa. Complementa `03-oclusion-registro.md` (manos) y `07-multimodal-ambiente.md` (voz).
**Fecha:** 14/12/2026. **Regla:** ⚠ = falta medir en el visor.

---

## 1. Resumen ejecutivo

El repo ya tiene un motor de gestos propio y bastante completo (`hand_pose_engine.gd`: pinch, pinch medio, puño, poke, palma arriba, bimanual). El problema no es la falta de gestos: es que **el vocabulario es demasiado grande para la robustez actual**. La evidencia de PICO, Meta y Apple converge en lo mismo: pocos gestos, umbrales relativos a la mano del usuario, histéresis y *debounce*, y confirmación audiovisual obligatoria porque no hay háptica.

Prioridades:

1. **Robustez antes que gestos nuevos**: umbrales por radio de joint/palm span, *release debounce* de 75 ms, congelar gesto al perder tracking y reanudar 15 ms después.
2. **Un solo vocabulario**: pinch = seleccionar; pinch+drag = mover; poke de índice = tocar; palma/puño = agarrar; dos manos = escalar/rotar; palma arriba = menú. Nada más.
3. **Híbrido directo/indirecto**: toque a 42–46 cm, rayo a 0,8–3 m, evitar la franja 0,5–0,8 m; el modo cambia por proximidad y se indica visualmente.
4. **Touch limiting + oclusión de manos**: hoy la mano virtual atraviesa paneles y se dibuja encima; hay que frenarla en la superficie y renderizarla depth-only.
5. **Objetivos ≥3°** para gaze y ≥22 mm para toque; los 56 px actuales (2,57°) se quedan cortos.

---

## 2. Estado actual verificado del repo

| Gesto | Detección actual | Consumo |
|---|---|---|
| Pinch índice | `pinch_index_norm < 0,34` o distancia ≤2,8 cm; release 0,46 / 4,4 cm | trigger: seleccionar, agarrar, rayo |
| Pinch medio | `pinch_middle_norm < 0,36`; release 0,47 | grip alternativo |
| Puño / grip | curl medio >0,54 o puntas cerca de palma <0,92; release 0,38/1,12 | agarrar y mover |
| Poke índice | index curl <0,30 y medio/anular >0,50 | rayo near-field de 1,2 cm desde la punta |
| Palma arriba | palma abierta, normal.y >0,72, mirando a la cabeza, 0,45 s | abre menú de palma |
| Bimanual | ambas palmas 1,25 s, cooldown 5 s | recentrar workspace |
| Agarre directo | radio 0,14 m; umbral de arrastre 2,2 cm | paneles/volúmenes/notas |
| Filtro | One Euro (`min_cutoff 1,4`, `beta 0,08`) | joints y rayos |

**Brechas concretas:**
- Umbrales **absolutos** en metros (2,8/4,4 cm) y normalizados por constantes fijas: no se adaptan a manos grandes/chicas. Godot expone `XRHandTracker.get_hand_joint_radius()` y `get_hand_joint_flags()` y el repo no los usa.
- No hay *release debounce*: un hueco de tracking de 1–2 frames suelta el objeto. Meta First Steps usa **75 ms** de tolerancia al soltar y **15 ms** al recuperar tracking.
- `hand_pose_engine` no se resetea al perder tracking; el estado `trigger/grip` puede sobrevivir a la pérdida.
- Sin *touch limiting*: la mano visual atraviesa paneles (rompe la ilusión y el “contacto”).
- Manos con alpha 0,75/0,55 y sin depth: se dibujan **encima** de paneles y del mesh (T3 pide proxy depth-only).
- Poke solo por rayo de 1,2 cm; no hay recorrido de botón de 7 mm ni estado “contacto”.
- Sin modo una mano ni alternancia accesible; el bimanual de 1,25 s es largo para un gesto de rescate.

---

## 3. Evidencia de plataforma

| Fuente | Reglas accionables |
|---|---|
| **PICO** ([hand tracking](https://developer.picoxr.com/document/unity-openxr/hand-tracking/)) | 26 joints; OS ≥5.11/5.12; Hand Interaction Profile solo en 4 Ultra; **60 Hz opcional** (mayor coste, no se puede desactivar en runtime); pinch habilita el rayo; modo *Controllers And Hands* o *Hands Only*; bug conocido en OS 5.13.0: el rayo por pinch no interactúa con objetos ⚠ |
| **Meta** ([interaction types](https://developers.meta.com/vr/design/hands-interaction-types/), [UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/)) | Target 48 dp ≈ **22 mm**; angular **2,5–3°**; separación **12 mm**; toque **42–46 cm**; rayo **0,8–3 m**; evitar 0,5–0,8 m; recorrido de botón **7 mm**; solo índice para poke; feedback audio+visual obligatorio; no combinar gaze y rayo |
| **Apple** ([WWDC23](https://developer.apple.com/videos/play/wwdc2023/10073/), [HIG gestos](https://developer.apple.com/design/human-interface-guidelines/gestures)) | Tap, doble tap, pinch-hold, pinch-drag, dos manos zoom/rotar, toque directo; targets ≥60 pt; gestos personalizados solo si no alcanza el set del sistema; ojos seleccionan, mano confirma |
| **Godot 4.7** ([XRHandTracker](https://docs.godotengine.org/en/latest/classes/class_xrhandtracker.html), [hand tracking](https://docs.godotengine.org/en/latest/tutorials/xr/openxr_hand_tracking.html)) | 26 joints con flags, radio y velocidad; Hand Interaction Profile da `pinch_pose`, `pinchValue`, `pinchReady`, `graspValue`, `pokePose`; Android XR recomienda press 0,8 / release 0,6 |
| **Investigación** | First Steps: soltar tras **75 ms** sin pinch, reanudar **15 ms** tras recuperar tracking; histéresis de release **22 mm**; pinch tarda ~0,60 s vs 0,45 s con controlador; gestos bimanuales son mejores para escalar/rotar que para seleccionar |

---

## 4. Vocabulario recomendado (6 gestos, ni uno más)

| # | Gesto | Acción | Cuándo |
|--:|---|---|---|
| 1 | **Pinch** (pulgar-índice) | Seleccionar / confirmar / click | Rayo o gaze; también agarre de objetos chicos |
| 2 | **Pinch + drag** | Mover / scroll | Panel, nota, objeto; scroll en web/PDF |
| 3 | **Poke de índice** | Tocar botón o tecla | Solo a ≤55 cm, solo índice, con touch limiting |
| 4 | **Palma abierta / puño** | Agarrar objeto 3D y reposicionar | Volumen, orbe, mapa; cuerpo del panel |
| 5 | **Dos pinches** | Escalar y rotar | Volumen, mapa, panel grande; mantener distancia entre manos |
| 6 | **Palma arriba sostenida** | Menú rápido | 0,45–0,60 s; no compite con 1–5 |

**Señales de sistema que conviene conservar:** bimanual “recentrar” (bajarlo a ~1,0 s y mostrar cuenta atrás) y palma arriba. Todo lo demás (pinch medio, gestos de tres dedos, “V”) se elimina del camino principal: aumenta el Midas touch sin aportar.

---

## 5. Umbrales y tiempos

| Parámetro | Valor recomendado | Base |
|---|---:|---|
| Pinch press / release (normalizado) | 0,30 / 0,45 | repo + histéresis Meta |
| Pinch press / release (absoluto) | 22 mm / 44 mm | release ≈2× press |
| Pinch value OpenXR | press 0,8 / release 0,6 | Android XR |
| Release debounce | **75 ms** | Meta First Steps |
| Reanudar tras tracking | **15 ms** sin gesto | Meta First Steps |
| Estabilidad de rayo / dwell de hover | 80 ms / 120 ms | anti-jitter |
| Cono de rayo / hover | 6–8° / 12–14° | repo 14° fijo es demasiado ancho |
| Poke: contacto / salida | 8 mm / 20 mm | T6 + Meta |
| Recorrido de botón | 7 mm | Meta |
| Rayo máximo | 10 m | Meta; PICO no confirmado |
| Agarre directo | radio 0,14 m (actual) | repo; válido |
| Dos manos: umbral de escala / rotación | Δdistancia >1 cm o 3 % / >3° | anti-jitter |
| Palma arriba hold / release | 0,50 s / 0,20 s | repo 0,45 s |
| Bimanual recenter hold | 1,0 s, cooldown 5 s | repo 1,25 s |

**Regla de relatividad:** reemplazar los umbrales fijos por `k · (r_thumb + r_index)` con `k≈2,2–3,4` (press/release) usando `get_hand_joint_radius`, o por fracción del *palm span* (distancia muñeca→índice MCP). Si el radio no está disponible, calibrar por usuario una vez con un pinch máximo y guardar el valor ⚠.

---

## 6. Apuntado y arbitraje

```
¿Hay contacto/agarre activo?  -> la mano posee el objeto; no cambiar de modo.
¿Dedo/panel a <0,55 m?        -> DIRECTO: poke de índice + touch limiting.
¿Panel entre 0,55 y 0,8 m?    -> zona muerta: empujar el panel a un lado u otro.
¿Panel >0,8 m?                -> INDIRECTO: rayo desde pinch pose; pinch confirma.
¿Gaze disponible + mano?      -> gaze selecciona, pinch confirma; nunca gaze y rayo a la vez.
```

- **Primer/mejor hover**: si hay varios interactuables, priorizar el más cercano al rayo y el último usado; no “el primero que toca”.
- **Modo híbrido**: al acercar la mano, cambiar a directo; al alejar, volver a rayo, con retícula distinta y sonido de cambio.
- **Anti-Midas**: nunca seleccionar por hover solo; la selección exige pinch o contacto. Un dwell solo vale para gaze, no para mano.
- **Poke**: exclusivamente índice; otros dedos generan falsos positivos por auto-oclusión.
- **Tracking perdido**: congelar gesto y puntero; no reinterpretar la última pose como click.

---

## 7. Manipulación por elemento

| Elemento | Directo (≤0,55 m) | Indirecto (>0,8 m) | Dos manos | Regla clave |
|---|---|---|---|---|
| **Panel 2D** | Poke en botones; arrastre por barra con pinch | Rayo + pinch; scroll con swipe directo | Escala 0,35–2,6 y rotación yaw | No mover layout en hover; 7 mm de recorrido |
| **Volumen 3D** | Palma/puño para agarrar; giro con muñeca | Rayo + pinch para traer | Escala + rotación; conservar base apoyada | No billboard mientras se manipula |
| **Nota** | Pinch para mover; poke para editar | Rayo + pinch | No necesaria | Crear a ≤1 m; no escalar con dos manos |
| **Web/PDF** | Poke/pointer; swipe directo para scroll | Rayo + pinch; toolbar | No | No usar pinch-drag como único scroll (Meta: la mayoría falla) |
| **Mapa/diorama** | Palma para orbitar; pinza para pin | Rayo + pinch para traer | Escala + rotación horizontal | Ancla de zona; no inclinar el plano |
| **Menús (palma/gauge)** | Poke con índice | Rayo + pinch | No | Targets ≥3°; sin hover que mueva opciones |

**Touch limiting:** al contacto, la falange distal se detiene en la superficie (penetración visual ≤2 mm) y la mano virtual se disocia ligeramente de la real. Es lo que hace que un panel “se sienta” sólido.

---

## 8. Feedback sin háptica

| Evento | Visual | Audio | Timing |
|---|---|---|---|
| Hover | halo + retícula, sin mover layout | tick suave | 150 ms |
| Press | botón baja 7 mm, cambia color | click distinto | 80 ms |
| Release | vuelve en 100 ms | click de salida | 100 ms |
| Contacto poke | halo en la punta + onda | tick en `hit.position` | inmediato |
| Agarre | flash del borde + “anclaje” | chime corto | 120 ms |
| Inválido | borde rojo + retroceso 2 cm | thud grave | 120 ms |
| Dos manos | línea entre manos + % escala | tono continuo suave | al iniciar |
| Cambio directo↔rayo | retícula distinta | ping de modo | inmediato |

Sin háptica, el audio y el movimiento son la confirmación. Un botón que no se mueve ni suena se percibe roto.

---

## 9. Robustez y casos límite

- **Pérdida de tracking**: `has_tracking_data=false` o flags sin `POSITION_TRACKED` → congelar 75 ms; si vuelve antes, continuar el gesto; si no, soltar sin click.
- **Manos solapadas**: una tapa a la otra; mantener la última pose válida y bajar confianza; no cambiar de mano a mitad de arrastre.
- **Midas touch**: exigir pinch/contacto; no seleccionar por proximidad ni por dwell de mano.
- **Palm rejection**: ignorar palma y dedos distintos del índice para UI.
- **Handedness**: permitir elegir mano dominante y modo una mano.
- **OS 5.13.0**: el rayo por pinch puede no interactuar ⚠; incluir fallback a poke/controlador.
- **60 Hz**: activarlo solo si se detectan gestos rápidos (fitness/juego); añade coste y no se puede desactivar en runtime.
- **Fatiga**: directo en ráfagas ≤0,55 m; para sesiones >2 min, rayo con manos bajas.

---

## 10. Plan de implementación en el repo

| Prioridad | Archivo | Cambio |
|---|---|---|
| P0 | `scripts/xr/hand_pose_engine.gd` | Umbrales por radio/palm span; flags de tracking; release debounce 75 ms; reset al perder tracking; exponer `pinch_ready`, `poke_ready`, `grab_ready` |
| P0 | `scripts/xr/xr_manager.gd` | Congelar puntero/gesto al perder tracking; cono 6–8° con histéresis; primer/mejor hover; arbitraje directo/indirecto por distancia |
| P1 | `scripts/ui/spatial_panel_3d.gd`, `spatial_volume_3d.gd` | Touch limiting; poke solo índice; dos manos con deadzone 1 cm/3°; no mover layout en hover |
| P1 | `scripts/xr/hand_visuals.gd` | Proxy depth-only 1–2 cm delante; alpha solo en lejano; ocultar punta al contacto |
| P2 | `scripts/xr/hand_gauge_menu.gd`, `hand_palm_menu.gd` | Botones ≥3° (66 px @1,25 m), recorrido 7 mm, audio por press/release |
| P2 | `scripts/ui/visionos_theme.gd` | Targets de gaze 66 px y separación 22 px |
| P3 | `scripts/xr/hand_pose_engine.gd` | Modo una mano y sensibilidad por usuario persistida |
| P3 | `export_presets`/manifest | Evaluar `Hand_Tracking_HighFrequency=1` solo para modo juego ⚠ |

**Sprints:** S1 robustez (2 d) → S2 arbitraje + touch limiting (2–3 d) → S3 feedback/targets (2 d) → S4 dos manos + accesibilidad (2 d) → S5 60 Hz/telemetría (1 d).

---

## 11. Validación (mínimo)

| Métrica | Objetivo |
|---|---:|
| Primer intento exitoso (pinch/poke) | ≥95 % |
| Falsas activaciones por minuto | <1 |
| Pérdida de objeto por tracking | <2 % de agarres |
| Latencia percibida press | <80 ms |
| Error de poke en panel | <5 mm |
| NASA-TLX tras 20 min | <40 |
| Preferencia directo vs rayo | registrar por tarea |

Pruebas: 8–12 personas, manos grandes/chicas, con y sin uñas largas, luz alta/baja, manos cruzadas, sentado y de pie, una mano. Registrar en video y con `Time.get_ticks_usec()`.

---

## 12. Brechas ⚠

- PICO no publica latencia de hand tracking ni umbrales de pinch; 60 Hz mejora pero no hay cifra de ms.
- Emisión real de flags/radio por joint en PICO OS 5.12/6.
- Coste de 60 Hz en XR2 Gen 2 y su interacción con el mesh espacial.
- Comportamiento del rayo por pinch en OS 5.13.0 y su fix.
- OS 6 “look and pinch”: disponible en Space Pro/Swan, no confirmado en 4 Ultra.
- Tolerancia real de touch limiting con el tracking óptico.

---

## 13. Fuentes

- PICO: [hand tracking OpenXR](https://developer.picoxr.com/document/unity-openxr/hand-tracking/), [use hand tracking](https://developer.picoxr.com/document/unity/hand-tracking/), [extensiones soportadas](https://pico.crx.moe/docs/pico-openxr/supported-extensions/), [HandTracking sample](https://github.com/picoxr/HandTracking).
- Meta: [interaction types](https://developers.meta.com/vr/design/hands-interaction-types/), [elegir modelo](https://developers.meta.com/vr/design/hands-choosing-an-interaction-model/), [UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/), [gesture design](https://developers.meta.com/vr/design/hands-gesture-design/), [First Steps hand tracking](https://developers.meta.com/vr/blog/adding-hand-tracking-to-first-steps/).
- Apple: [Design for spatial input (WWDC23)](https://developer.apple.com/videos/play/wwdc2023/10073/), [gestos HIG](https://developer.apple.com/design/human-interface-guidelines/gestures), [game input visionOS (WWDC24)](https://developer.apple.com/videos/play/wwdc2024/10094/).
- Godot: [OpenXR hand tracking](https://docs.godotengine.org/en/latest/tutorials/xr/openxr_hand_tracking.html), [XRHandTracker](https://docs.godotengine.org/en/latest/classes/class_xrhandtracker.html), [hand interaction profile](https://docs.unity3d.com/Packages/com.unity.xr.openxr@1.12/manual/features/handinteractionprofile.html), [Android XR + Godot](https://developer.android.com/develop/xr/godot/add-support).
- Investigación: [Two-handed gestures HoloLens](https://ieeexplore.ieee.org/document/8446320/), [hand interaction review 2023](https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2023.1171230/full), [controllers vs bare hands](https://siplab.org/papers/tvcg2023-VR_controllers_or_bare_hands.pdf), [Midas touch](https://arxiv.org/html/2603.15991v1).

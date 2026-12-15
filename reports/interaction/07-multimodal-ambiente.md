# T7 — Orquestación multimodal centrada en el ambiente (manos + mirada/rayo + voz GPT Live)

**Alcance:** fusión de deixis verbal ("eso", "ahí", "esa pared"), apuntado con mano/pinza y mirada sobre la habitación real; arbitraje entre mano, voz y automatismos; contexto compacto para GPT Live; feedback, preview y undo sin háptica. No cubre WebRTC, prompts genéricos, snapping (T4) ni ergonomía (T5).

## 1. Estado actual verificado

`spatial_scene_registry.gd` resuelve deícticos con precedencia fija `grabbed > hovered > gaze > focused` (línea 209), sin ventana temporal ni tipo de destino. `compute_gaze_target` (línea 182) usa un cono de **14°**, elige por centro y **no testea oclusión**. `build_egocentric_snapshot` (línea 400) no incluye superficies, normales ni punto de impacto. `spatial_object_controller.gd:438` coloca en pared con un raycast **solo desde el centro de la cabeza**, así que "en esa pared" ignora la mano. `spatial_panel_3d.gd:458` suspende `auto_face_user` al arrastrar o al estar pegado a pared, pero no ante una intención de voz reciente. `spatial_audio.gd:104` usa `pos != Vector3.ZERO` como centinela: un contacto en el origen se vuelve **no posicional**.

## 2. Evidencia que fija las reglas

- **La deixis se ancla a la palabra, no al gesto.** Bolt (1980) trata "there" como un *voice button* que muestrea el puntero al pronunciarse; admite pausas largas antes. Eso habilita "apuntá primero, hablá después".
- **Ventana psicofísica estrecha, tolerancia amplia.** La integración semántica gesto-habla ocurre entre **−200 y +120 ms** del punto de identificación de la palabra (J. Cognitive Neuroscience, 2014); con deícticos, la preferencia se extiende hasta ~**1.171 ms** (tesis Bielefeld, 2017). Los corpus usan ventanas de 1–2 s (ACL Findings 2025).
- **No diseñar solo para "hablar y apuntar".** Oviatt (1999): solo ~**25%** de los comandos tienen un deíctico que se solapa con el puntero; "speak-and-point" es ~**14%** de las emisiones espontáneas. Hay que aceptar "eso" sin gesto y gestos sin deíctico.
- **Precedencia de plataforma.** Meta: con eye tracking y sin mandos, **Gaze > Hand Ray > Head ray**; la voz es *Tier 3*, no un cursor; prohíbe gaze y rayo como dos cursores simultáneos. La mirada debe corroborar o desempatar, no competir.
- **Sin háptica, el audio confirma.** Meta: "Hands have no haptics… every successful poke, pinch, or grab needs strong audiovisual feedback". Apple: hover que se intensifica al acercar el dedo y "matching spatial sound effect" en el contacto.
- **Contexto compacto.** Serializar un grafo 3D grande puede costar ~**582.000 tokens**; una interfaz de consulta baja a ~**2.395** con mejor accuracy (Ray et al., 2025).

## 3. Modelo de fusión deíctica

`t_d` = timestamp de la palabra deíctica; si no hay, fin del enunciado.

| Regla | Valor | Origen |
|---|---:|---|
| Ventana dura mano↔`t_d` | **−350 … +350 ms** | Deriva de −200/+120 ms; corte exacto **[hipótesis]** |
| Prórroga con candidato estable | **−700 … +900 ms**, peso ×0.8 | Bolt; **[a validar]** |
| Estabilidad de rayo / mirada | **80 ms** / dwell **≥120 ms** previos | Anti-jitter |
| Conos rayo / mirada | **6°/12°** · **8°/14°** (histéresis) | El registry usa 14° fijo |
| Convergencia mano+mirada | <**8°** y <**25 cm** → `+0.20` | Corroboración |
| Divergencia | >**18°** → `S×0.6`, techo 0.60 | Fuerza aclaración |
| Score deíctico | `S = 0.50·H + 0.30·G + 0.20·C` | H=mano, G=mirada, C=contexto |
| Auto-ejecutar / preview / preguntar | **≥0.72** / **0.45–0.72** / **<0.45** | **[hipótesis]** |
| Memoria de "eso" sin gesto | **1.5 s** (limpia a 4 s) | |
| Multi-objeto | "todas" salta deixis; >**3** objetos → confirmar | |

**Tipos de destino:** "eso"→objeto; "ahí / en la mesa / en esa pared"→**superficie o punto**. Hoy el resolver solo devuelve IDs de objeto; sin `target_type ∈ {object, surface, point}` + `hit` con normal, "ahí" cae siempre en el primer objeto del cono. Si hay nombre único ("Code Studio"), `V=1` y se ejecuta aunque la mano apunte a otro lado; mano y mirada solo desempatan homónimos.

## 4. Árbol de arbitraje

```
0. Restricciones duras (siempre ganan): anti-penetración, seguridad,
   tracking perdido, pinned. Ninguna voz mete un objeto en una pared.

1. ¿Contacto físico activo? (pinch contact / grab / dragging)
   SÍ → la MANO posee el objeto.
        · voz sobre ese objeto → ENCOLA, aplica 200 ms tras el release.
        · voz sobre otro objeto → ejecuta.
        · jamás se interrumpe un arrastre.

2. ¿Comando explícito con destino nombrado y mano idle?
   SÍ → ejecuta (intención deliberada), salvo destructivo/anclaje
        (confirmar) o destino fuera de FOV (preview + confirmar).

3. ¿Deíctico + rayo de mano? → fusión (§3). La mirada corrobora;
   si diverge >18°, preguntar. La mirada sola no mueve contenido
   mientras la mano apunta.

4. ¿Solo mirada + voz? → selección de UI/objeto a distancia,
   nunca colocación precisa.

5. Automatismos (snap, auto_face_user, keep_in_view): debajo.
   Se suspenden 800 ms tras cualquier intención explícita.
```

**Tensión documentada:** Meta prioriza mirada sobre rayo para *targeting* lejano; para *colocación* proponemos lo inverso (mano > mirada) porque el rayo es una sonda 3D deliberada. Es **[hipótesis]** y conviene exponerla como ajuste ("prioridad puntero / prioridad mirada").

## 5. Contexto ambiental para GPT Live

Presupuesto **≤400 tokens** por turno; actualización por evento (inicio de utterance, cambio de target/superficie), nunca por frame; sólo el delta si nada cambió.

```json
{
  "v":1,"t":1734192012.482,
  "head":{"p":[0.12,1.58,-0.35],"yaw":18.4,"pitch":-6.2,"fov":[96,90]},
  "gaze":{"id":"win.code","hit":[0.84,1.21,-1.62],"n":[0,-0.05,-1],
          "dwell_ms":260,"conf":0.81},
  "hand":{"r":{"id":"surf.wall_2","hit":[1.42,1.18,-1.55],
               "n":[-0.97,0.02,-0.24],"dist_m":1.71,"conf":0.88},
          "pinch":0.12,"grab":""},
  "surfaces":[
    {"id":"surf.wall_2","sem":"wall","n":[-0.97,0.02,-0.24],
     "c":[1.9,1.3,-2.1],"w":2.6,"h":2.4},
    {"id":"surf.desk","sem":"table","n":[0,0.99,0.02],
     "c":[0.3,0.74,-0.9],"w":1.4,"h":0.7},
    {"id":"surf.floor","sem":"floor","n":[0,1,0],"c":[0,0,-1.2]}
  ],
  "objects":[
    {"id":"win.code","k":"window","t":"Code Studio","p":[0.84,1.25,-1.6],
     "d":1.72,"s":"front","pin":0,"vis":1},
    {"id":"note.1","k":"note","t":"Idea","p":[0.42,0.78,-0.88],
     "d":1.18,"s":"front","pin":1,"vis":1}
  ],
  "focus":{"id":"win.code","src":"gaze"},
  "recent":{"id":"win.code","age_ms":180},
  "cmd":{"verb":"place","target_type":"surface",
         "raw":"poné esta ventana en esa pared",
         "deictic":"esa pared","t_deic":1734192012.190},
  "undo":{"depth":3,"last":"move win.code 0.9m"}
}
```

IDs cortos y estables; `sem` mapea etiquetas PICO (`wall`, `table`, `floor`, `screen`, `door`); normales/centros salen de `XR_BD_spatial_scene` o de ajuste de plano sobre el mesh (**[a verificar en PICO]**). Nunca incluir mallas ni vértices. Si el grafo crece, migrar a `query_scene(filter)` en vez de agrandar el JSON.

## 6. Catálogo de feedback (sin háptica)

| Evento | Visual | Audio en el impacto | Timing |
|---|---|---|---|
| Rayo entra en superficie | retículo a la normal, anillo 2.5 cm, escala 1.0→1.15 | tick 1.2 kHz, −18 dB | 60 ms |
| Superficie válida / inválida | halo verde / borde rojo | click / thud 180→45 Hz | 80 ms |
| Contacto (poke) | botón viaja **7 mm**, cambio de color | click 800→400 Hz | inmediato |
| Micro-desaceleración | puntero al 85% en los últimos 3 cm | — | 80 ms **[hipótesis]** |
| Preview de colocación | ghost 40% + huella + distancia | ping en destino | 700 ms |
| Commit | destello 250 ms, "asienta" | chime 3 notas **en destino** | 280 ms |
| Rechazo anti-penetración | borde rojo, ghost retrocede 2 cm | thud grave | 120 ms |
| Destino fuera de FOV | flecha de borde + "2.3 m" | ping cada 3 s | persistente |
| Undo disponible | pill "Deshacer" | — | 6 s |

**Godot 4.7.2:** `AudioStreamPlayer3D` **no tiene HRTF nativo** (issue #103989); panea por amplitud e **ignora elevación**, así que no confiar en audio para arriba/abajo. Para contacto: `panning_strength` 0.5–1.0, `unit_size` 1.0–1.5, `max_distance` 2 m, `attenuation_filter_cutoff_hz = 20500`. Corregir el centinela de `spatial_audio.gd` y emitir desde `hit.position`, no desde el origen del objeto. **[A validar con escucha en dispositivo.]**

## 7. Confirmación, preview y undo

| Clase | Disparador | Comportamiento |
|---|---|---|
| **A** reversible, en FOV, <1.2 m | mover/acercar/escalar | ejecuta + undo 6 s |
| **B** riesgo medio | >1.2 m, fuera de FOV, >2 objetos, cambio de `pinned` | preview 700 ms; confirmar "sí"/pinza; auto-cancelar 2.5 s |
| **C** destructivo | borrar, limpiar escritorio, reemplazar anclaje | confirmación explícita, sin auto-commit |

El preview debe calcular la **pose final real** (mismo `_compute_place_position`) y animar al confirmar, o el objeto "salta". Nunca mover contenido anclado fuera del FOV sin preview: el usuario no puede verificar. Undo: una entrada por utterance (hoy `manipulate` agrupa; `MAX_HISTORY = 20`), aviso 6 s y voz "deshacer"; los previews cancelados no deben ensuciar la pila.

## 8. Mapeo a archivos

| Archivo | Cambio |
|---|---|
| `spatial_scene_registry.gd` | `target_type`, superficies, `hit/n`, ventana temporal, `S`/`conf`, snapshot v2 |
| `spatial_object_controller.gd` | `place_on_surface(id, hit, n)`, preview/confirm/undo por clase, respetar grab |
| `gpt_live_client.gd` | tool `place_on_surface` + contexto y política "preguntar si `S<0.45`" |
| `spatial_panel_3d.gd` | suspender `auto_face_user` 800 ms tras intención; retículo a normal |
| `spatial_audio.gd` | posición explícita, timbre por `sem`, cue en contacto |
| `hand_pose_engine.gd` / `xr_manager.gd` | exponer estabilidad del aim, confianza de pinza y normal de impacto |

## 9. Incertidumbres

Los cortes **−350/+350 ms**, **0.72/0.45**, **8°/6°** y el **85%** son hipótesis, no valores publicados. La ventana de 1.171 ms viene de una tesis. No está confirmado que PICO 4 Ultra exponga normales/centros estables por `XR_BD_spatial_scene`; si no, habrá que estimar planos desde el mesh (coste T1).

## Fuentes

- Bolt (1980), *"Put-that-there"*. https://dl.acm.org/doi/10.1145/800250.807503 · https://www.media.mit.edu/speech/papers/1980/bolt_SIGGRAPH80_put-that-there.pdf
- Oviatt (1999), *Ten myths of multimodal interaction*. https://cacm.acm.org/research/ten-myths-of-multimodal-interaction/
- *Time Window of Gesture–Speech Integration*, J. Cogn. Neurosci. (2014). https://doi.org/10.1162/jocn_a_00688
- *The shrink point* (tesis, 2017). https://pub.uni-bielefeld.de/record/2908762
- *Co-Speech Gestures for Reference Resolution*, ACL Findings 2025. https://aclanthology.org/2025.findings-acl.682.pdf
- *Mutual disambiguation of 3D multimodal interaction* (2003). https://dl.acm.org/doi/10.1145/958432.958438
- Meta, *Hands UI best practices*. https://developers.meta.com/horizon/design/hands-ui-best-practices/
- Meta, *Input hierarchy*. https://developers.meta.com/horizon/design/interactions-input-hierarchy/
- Apple, *Design for spatial input* (WWDC23). https://developer.apple.com/videos/play/wwdc2023/10073/
- Apple, *Design great visionOS apps* (WWDC24). https://developer.apple.com/videos/play/wwdc2024/10086/
- Apple HIG, *Designing for visionOS*. https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos
- Godot, *AudioStreamPlayer3D*. https://docs.godotengine.org/en/stable/classes/class_audiostreamplayer3d.html
- Godot issue #103989 (sin HRTF nativo). https://github.com/godotengine/godot/issues/103989
- Ujitoko & Ban (2021), *Survey of Pseudo-Haptics*. https://doi.org/10.1109/TOH.2021.3077619
- Abdo et al. (2024), *Audio-Based Pseudo-Haptics*. https://www.mdpi.com/2076-3417/14/14/6020
- Ray et al. (2025), *Structured Interfaces for 3D Scene Graphs*. https://arxiv.org/abs/2510.16643
- Nielsen (1993), *Response Times*. https://www.nngroup.com/articles/response-times-3-important-limits/

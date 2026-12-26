# PICO OS 6 — Paradigma de interacción 3D aplicado a Spatial Workspace XR

**Fecha:** 21 dic 2026
**Fuentes principales (públicas):**
- *A New 3D Interaction Paradigm for Spatial Applications* — PICO Developer Blog, 27 mar 2026 (actualizado 2 abr 2026). https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/
- *Build Next-Generation Spatial Apps Today* — PICO Developer Blog, 17 mar 2026. https://developer.picoxr.com/blog/build-next-generation-spatial-apps-today/
- Índice del blog: https://developer.picoxr.com/blog/ (revisado 21 dic 2026; 74 entradas)
- Contexto previo: *Bringing Your Hands into the Emulator: Exploring Hand Tracking in PICO Emulator* (20 nov 2026) y research asociado ya aplicado (curl híbrido, EPnP/webcam bridge, bases de hueso estables).

> Nota de privacidad: la investigación se hizo con fuentes públicas. Los pasantes SubQ Savant 1.4 Free (sin entrenamiento con datos) y los Contributor (Beam/Iceman, bloqueados por la configuración de privacidad de la cuenta) solo recibieron la consigna pública; ninguno accedió al código del proyecto.

---

## 1. Qué propone PICO OS 6 (hallazgos del artículo)

### 1.1 Modelo unificado: Conditions → Actions → Effects + InteractionKind

PICO OS 6 define las interacciones 3D en tres capas:

1. **Interaction Conditions**: un objeto es interactuable solo si tiene **volumen de colisión** (`CollisionComponent` + `ShapeResource`: Box/Sphere/ConvexMesh) y está en **estado interactuable** (`InteractableComponent`). Esto permite habilitar/deshabilitar la interacción por modo (p. ej. modo visualización vs. edición) y gestionar de forma centralizada qué es operable.
2. **Interaction Actions**: una familia de gestos (`detectSpatialTapGesture`, `detectSpatialDragGesture`, `detectSpatialScaleGesture`, `detectSpatialRotateGesture`, `detectSpatialPointerEvent`) montados sobre `Modifier.pointerInput` de un `SpatialView`. La misma acción cubre manos, mirada y controladores; el desarrollador configura **semántica**, no duplica lógica por dispositivo.
3. **Interaction Effects**: resaltado (hover), mover, escalar, rotar y **momentum poke**. Aquí se decide la "sensación" (feedback claro, expectativas, continuidad sin esfuerzo).

**InteractionKind** es el eje central de la propuesta: distingue *cómo* se disparó la misma acción. Valores citados: `DirectPinch`, `Poke`, `GazePinch`, `RayBasedPinch`, `Pointer`. El mismo `detectSpatialDragGesture` puede significar cosas distintas:

| InteractionKind | Gesto típico | Efecto esperado en el artículo |
|---|---|---|
| `DirectPinch` | Pinch con el objeto cerca del cuerpo | **Mover** (drag) el objeto |
| `GazePinch` | Mirada + pinch (requiere eye tracking) | **Mover** (drag) el objeto |
| `RayBasedPinch` | Rayo + pinch remoto | Seleccionar / mover a distancia con hover |
| `Poke` | Toque/punteo con el dedo índice | **Rotar** el objeto (momentum) |
| `Pointer` | Eventos de puntero genéricos | Extensiones personalizadas |

### 1.2 Reglas de arquitectura de gestos

- **Un gesto por `pointerInput`**: no anidar varios `detectSpatial*` en el mismo scope; encadenar scopes separados (Drag / Scale / Rotate) para evitar la exclusividad interna del reconocedor y facilitar A/B tuning y depuración.
- **`TargetEntity`**: limitar el alcance del gesto a una entidad concreta (`TargetEntity.hit(entity)` y su subárbol) o a una clase de entidades (`TargetEntity.any { predicate }`). En escenas con UI y 3D coexistiendo, esto evita toques accidentales ("solo afecto lo que estoy manipulando").
- **`InteractionKind` en callbacks**: salvo `detectSpatialPointerEvent`, todos los `detectSpatial*` entregan el tipo de interacción (mano única) o `leftInteractionKind`/`rightInteractionKind` (dos manos).

### 1.3 Efectos: hover, mover, escalar, rotar, momentum poke

- **`HoverEffectComponent`**: resaltado predefinido al pasar la mirada o el rayo de la mano sobre una entidad. Es la **capa mínima de confirmación** para interacción remota: responde "¿qué voy a operar?" antes del pinch; reduce vacilación y toques accidentales. Aplica a GazePinch y rayos de controlador/mano.
- **Mover (Drag)**: el callback entrega el incremento de desplazamiento. La sensibilidad es el problema de UX más común ("demasiado rápido = flotante; demasiado lento = cansador"). Recomienda **mapeos parametrizables**: coeficientes de velocidad, restricciones de eje y estrategias de snapping, configurables por escenario (showcase vs. edición).
- **Escalar**: el incremento llega como vector o ratio. **La escala afecta la sensibilidad percibida de las interacciones posteriores**; recomienda diseñar escala y sensibilidad de control en conjunto.
- **Rotar** tiene tres rutas según experiencia:
  1. **Drag de una mano** (reutilizando Drag): mapear desplazamiento a rotación; "motion saving" para navegación rápida; conviene combinarlo con distribución de intención (pinch = mover vs. poke = rotar).
  2. **Rotación a dos manos** (`detectSpatialRotateGesture`): mayor precisión, se siente como girar un objeto real entre ambas manos; ideal para colocación/edición y menos toques accidentales.
  3. **Poke rotation con rotación retardada / momentum**:
     - Acumular la trayectoria del poke **durante** la interacción.
     - **Inyectar la velocidad angular al finalizar** la interacción; el objeto sigue girando y desacelera con damping (`RigidBodyComponent` dinámico, traslación bloqueada, `angularDamping`, `PhysicsVelocityComponent.angularVelocity`).
     - **Limpiar la velocidad anterior al iniciar una nueva interacción** para que pokes sucesivos funcionen.
     - **Sensibilidad ligada a la escala actual** del objeto, no constante.
     - Objetivo: rotaciones de gran ángulo sin esfuerzo, sensación "premium" en modelos/globos/maquetas.

### 1.4 Principio de adecuación por escenario

> "Spatial interaction should never be one-size-fits-all."

| Escenario | Modo recomendado | Por qué |
|---|---|---|
| Navegación larga, consumo de media | Remoto (GazePinch / Ray) + hover | Menor fatiga, foco claro |
| Control ligero, browsing rápido | Gestos de una mano (DirectPinch / Swipe) | Ahorro de movimiento |
| Edición creativa / ajuste fino 3D | Dos manos (Rotate / Scale) | Estabilidad, precisión, menos toques accidentales |
| Showcase, globos, modelos | Momentum Poke | Física creíble, rotaciones amplias sin esfuerzo |

### 1.5 Panorama del blog (revisión del índice, dic 2026)

- La entrada de UX/interacción más relevante sigue siendo el paradigma 3D (mar/abr 2026). El resto de 2026 se centra en herramientas: PICO Emulator + hand tracking por webcam (nov 2026), PICO CLI 0.5, Vibe Lab, Spatial Editor/Plugin, SDKs Unity/Unreal/OpenXR, WebSpatial y comunidad.
- El post del emulador refuerza la misma dirección: pipelines de entrada precisos (MediaPipe + EPnP + 26 joints) para poder iterar UX sin hardware; ya implementamos el puente webcam en escritorio.
- Conclusión: no hay una receta nueva de PICO OS 6 InteractionKit más allá de la ya descrita; las mayores ganancias están en **aplicar InteractionKind, hover sistemático, sensibilidad acoplada a escala y momentum poke por liberación**.

### 1.6 Verificación con Firecrawl y documentación oficial (API + Spatial Design)

Búsquedas y scrapes hechos con `firecrawl-local.exe` (search + scrape markdown) sobre `developer.picoxr.com`:

- **Enum oficial `InteractionKind`** (Spatial SDK 6.1.9 / 6.3.4): `Unknown`, `DirectPinch`, `Poke`, `GazePinch`, `RayBasedPinch`, `Pointer` — exactamente 6 valores. `Swipe`, `Rotate`, `Scale` y `MomentumPoke` **no** son InteractionKind: son gestos/efectos. En gestos a dos manos los callbacks exponen `leftInteractionKind` / `rightInteractionKind`.
  - https://developer.picoxr.com/spatial-api/6.1.9/spatialui/foundation/com.pico.spatial.ui.foundation.gesture.data/-interaction-kind/index.html
- **`detectSpatialDragGesture`** (API oficial): firma con `targetedToEntity: TargetEntity? = null`, callbacks `onDragStart(location)`, `onDrag(SpatialDragValue)`, `onDragEnd`, `onDragCancel`. Requiere `InteractableComponent` + `CollisionComponent` en la entidad; `targetedToEntity = null` permite detectar drag tanto en vistas 2D como en modelos 3D dentro de la vista.
  - https://developer.picoxr.com/spatial-api/0.12.2/spatialui/foundation/com.pico.spatial.ui.foundation.gesture/detect-spatial-drag-gesture.html
- **Hover effect (Unity PICO Spatial)**: el componente *Spatial Adapter Hover Effect* requiere **collider + MeshRenderer** en el GameObject; existe opción *Auto Add UI Hover Effect* para botones/switches. Dispara el resaltado con la mirada o el pinch de mano al posarse sobre el objeto.
  - https://developer.picoxr.com/document/pico-unity-pico-spatial-guide/hover-effect/
- **Spatial Design (PICO OS 6)** — números públicos útiles para nuestro layout y motion:
  - **Campo visual**: contenido primario dentro de ±33,5° horizontal (máx. ±42°) y ±20° vertical (máx. ±22,5°); información secundaria en periferia.
  - **Ventanas**: planar por defecto 1280×720×640 dp (profundidad fija 640 dp), mínimo 320×180, máximo 2700×1800, a **1,75 m** del usuario con escalado dinámico por distancia (o fijo si el contenido simula tamaño real); volumétrica por defecto 960³ dp (mín. 320³, máx. 2700³); separación entre ventanas nuevas **56 dp**; radio de esquina 32 dp. *Window* (2D/planar) vs *Stage* (volumétrico).
  - **Movimiento**: feedback/recordatorio en **<300 ms** con easing rápido; transiciones de elementos grandes o de marco **300–800 ms** con easing suave; animaciones en Z mínimas (reenfoque ocular); evitar mover la cámara sin necesidad y rotar el mundo virtual (si hace falta, cambio instantáneo durante desvanecido rápido); evitar oclusión panorámica súbita y bloques muy saturados sobre fondo oscuro; efectos periféricos sutiles.
  - **Feedback sin háptica**: resaltado visual + audio espacial; el sonido de hover **no** debe ser automático, solo cuando aporte énfasis.
  - **Rendimiento percibido**: Adaptive Resolution 0,7–1,26 (PICO 4 Ultra 1300²–2400²); modo Balanced por defecto, Battery Saving para sesiones >1 h, High Quality no pensado para >30 min.
  - **Shared Space vs Full Space**: contratos UX distintos; en Shared Space la app convive con otras ventanas (foco, bordes, no invadir el frente de otras apps), en Full Space es inmersiva.
  - Fuentes: https://developer.picoxr.com/document/spatial-design/ · https://developer.picoxr.com/document/spatial-design/window/ · https://developer.picoxr.com/document/spatial-design/motion-effect/ · https://developer.picoxr.com/blog/en_adaptive-resolution/ · https://developer.picoxr.com/blog/en_spatial-audio/
- **Nota de método**: `firecrawl-local.exe search` (Firecrawl cloud) y `scrape --markdown` (render local con Chrome) resolvieron páginas Next.js y la referencia Kotlin del Spatial SDK que el curl plano no podía leer. Usar Firecrawl para próximas investigaciones de docs públicas.

---

## 2. Estado actual del proyecto frente al paradigma

| Principio PICO OS 6 | Qué tenemos hoy | Brecha |
|---|---|---|
| Modelo Conditions/Actions/Effects | `XRManager` + `SpatialInteractionRouter` + `claim_pinch/claim_grip`, áreas de colisión por entidad, señales de gestos | No existe un `InteractionKind` explícito y transversal; cada entidad decide su semántica |
| InteractionKind (pinch=mover, poke=rotar) | Pinch/grip mueven y escalan; `SpatialVolume3D` ya rota con poke+inercia | Poke no rota otros 3D (mapa/diorama, perlas, orbe); semántica dispersa |
| Un gesto por scope + TargetEntity | `claim_pinch`/`claim_grip` por mano y owner; fixes recientes de mapas 2 manos | Falta filtro explícito de objetivo por gesto (p. ej. solo volumen seleccionado en edición) |
| HoverEffectComponent | Hover en ornament bar, `SpatialPanel3D`, hover corporal nuevo en `SpatialVolume3D` (fade 70/140 ms), retícula suave | Inconsistente entre entidades; sin contrato único de umbrales/fade |
| Momentum Poke | `spatial_volume_3d.gd`: push tangencial → ω durante contacto, damping 2 s⁻¹, clamp 6 rad/s, freno al retocar, gain por radio | Inyecta ω durante el contacto; PICO recomienda **acumular e inyectar al soltar** y limpiar velocidad previa al iniciar contacto |
| Sensibilidad por escenario | Settings XR globales; `POKE_PUSH_GAIN`, damping y clamp constantes | Faltan perfiles showcase/edición y exponer gain/ángulos de snap |
| Escala ↔ sensibilidad | `compute_poke_angular_velocity` ya escala con radio; bimanual escala | La ganancia de arrastre/rotación de volumen y sensibilidad de mapa no se reajustan al escalar |
| Rotación de una mano vs dos manos | Giro 1:1 de muñeca al agarrar directo + botón Rotar; dos manos escala/rota con deadzones | Falta distinguir "mover" vs "rotar" por modalidad y quizá modo fino a dos manos |
| Poke vs click | Poke cerca de superficies = click; volúmenes = giro | Puede haber solapamiento en objetos que reciben poke-click y giro; conviene prioridad temporal y umbral de desplazamiento tangencial |

---

## 3. Recomendaciones priorizadas para nuestro proyecto

### P0 — Alto impacto / bajo riesgo

1. **`InteractionKind` explícito y centralizado**
   - Añadir enum `InteractionKind { DIRECT_PINCH, RAY_PINCH, POKE, GAZE_PINCH, POINTER, TWO_HAND }` en `xr_manager.gd`/`interaction_router.gd`.
   - Exponer `get_active_interaction_kind(hand)` y usarlo en `SpatialVolume3D`, `SpatialPanel3D`, `SpatialWebPanel3D`, `IdeaGraph3D`, `ThinkingOrb`/`LauncherVolume` para enrutar semántica sin duplicar lógica:
     - Direct/Ray pinch → mover / seleccionar / arrastrar.
     - Poke → rotar 3D (momentum) en modelos/volúmenes/dioramas; click en UI.
     - Two-hand → escalar/rotar con precisión.
2. **Momentum Poke fiel a PICO (inyección al soltar)**
   - Estado `_poke_accum_omega` + `_poke_contact_active` por mano; durante contacto acumular `ω_target` (suavizado) y aplicar solo seguimiento parcial (~25 %) para respuesta inmediata.
   - Al salir del contacto (soltar o dejar de apuntar) inyectar `_momentum_angular = _poke_accum_omega`; al iniciar contacto nuevo limpiar velocidad previa; si se toca con velocidad baja, frenar con `exp(-12·dt)`.
   - Mantener `angularDamping=2.0`, `stop=0.05 rad/s`, clamp 6 rad/s y ganancia por radio.
   - Test: poke corto → ω solo tras soltar; segunda pasada no se anula por velocidad residual; toque suave frena.
3. **Contrato único de hover (`HoverController` ligero)**
   - Umbrales 0.55 entrar / 0.35 mantener, histéresis 2 frames, fade-in 70 ms / fade-out 140 ms, gracia 120 ms ante oclusión.
   - Aplicar el mismo feedback (realce + elevación sutil + sonido suave opcional) a: volúmenes, mapa/diorama, perlas de IdeaGraph, ThinkingOrb, launcher, barras de agarre y paneles.
   - Métrica: 0 parpadeos en 5 min; tiempo a primera acción reducido.

### P1 — Medio plazo

4. **TargetEntity / intención exclusiva por entidad**
   - Extender el sistema de claims (`claim_pinch/grip`) con `claim_poke(owner)` y filtro de objetivo: en modo edición solo la entidad seleccionada acepta rotar/escalar; en modo visualización todas aceptan poke.
   - Regla: un gesto activo bloquea gestos de la misma mano sobre otra entidad hasta terminar (evita dobles activaciones en UI+3D).
5. **Perfiles de sensibilidad por escenario**
   - Settings: `interaction_profile = showcase | editing | browsing` que ajusta `move_gain`, `rotate_gain`, `poke_gain`, `angular_damping`, deadzones angulares (grados) y snapping (p. ej. 15°/45°).
   - En `editing`: menor ganancia (precisión) + snapping; en `showcase`: inercia más larga y ganancia 1.2–1.5×.
6. **Sensibilidad acoplada a escala en todas las manipulaciones**
   - Reutilizar `SpatialManipulationMath.scale_linked_gain` en el arrastre/rotación de volúmenes y en el zoom/pan de mapas; al escalar un volumen actualizar ganancias de inmediato.
7. **Poke vs click sin conflictos**
   - Click si desplazamiento normal < 1 cm y contacto < 150 ms; rotación si recorrido tangencial > 2 cm o `|v_t| > 0.05 m/s` durante ≥ 3 frames. Mantener click prioritario y transición a giro sin soltar.
8. **Feedback de estados completo**
   - Definir estados visuales/sonoros homogéneos: idle → hover → armed (pinch ready) → pressed → dragging → inertia → disabled. Reutilizar la retícula suave y el anillo de pinch-readiness ya existentes.

### P2 — Detalles de pulido

9. **Ergonomía y presupuesto de diseño PICO OS 6**
   - Arrancar en modo remoto para tareas de navegación/lectura; sugerir gestos de una mano (microgestos/thumb_tap) para paginar; reservar agarre directo para edición; mantener rest-zone y auto-face con intención explícita.
   - Alinear layout por defecto: paneles primarios dentro de ±33,5° H / ±20° V, distancia base ~1,75 m con escalado angular, separación mínima 56 dp entre ventanas; feedback <300 ms y transiciones grandes 300–800 ms; animaciones en Z mínimas.
   - Evitar sonido automático en hover; reservar audio espacial para confirmaciones significativas (agarre, snap, límite).
10. **Plan de medición en PICO 4 Ultra**
    - Métricas: tiempo a primera acción, tasa de activaciones accidentales, tasa de parpadeo de hover, tiempo de reorientación tras giro, fatiga percibida (NASA-TLX corto), estabilidad de FPS a 60 Hz de hand tracking, SSQ (mareo) y preferencia antes/después.
    - Usar la skill `pico-xr-testing` y el `gesture_lab`/escenas de prueba para capturar sesiones antes/después.
11. **Continuidad multimodal y accesibilidad**
    - Mano, controlador, teclado/ratón y webcam bridge deben poder alternarse en cualquier momento sin menús; indicar claramente qué entrada está activa. Soportar posturas sentado/de pie y no depender solo del color para estados de hover/pressed.

---

## 4. Boceto de referencia (GDScript)

```gdscript
enum InteractionKind { DIRECT_PINCH, RAY_PINCH, POKE, GAZE_PINCH, POINTER, TWO_HAND }

# En SpatialVolume3D (momentum poke por liberación)
var _poke_accum_omega := Vector3.ZERO
var _poke_contact_active := false

# durante contacto con v_t >= min:
if not _poke_contact_active:
    _poke_contact_active = true
    _momentum_angular = Vector3.ZERO      # limpiar velocidad vieja (PICO)
    _poke_accum_omega = Vector3.ZERO
    if old_speed > 0.15 and v_t.length() < 0.16:
        _braking = true
_poke_accum_omega = _poke_accum_omega.lerp(omega_target, 1.0 - exp(-dt / 0.07))
# seguimiento parcial para no sentirse desconectado
rotation.y += _poke_accum_omega.y * dt * 0.25

# al salir de contacto:
if _poke_contact_active and not contact_now:
    _poke_contact_active = false
    _momentum_angular = Vector3.ZERO if _braking else _poke_accum_omega
    _braking = false
```

---

## 5. Próximos pasos sugeridos

1. Implementar P0 (InteractionKind + Poke al soltar + contrato de hover) y añadir tests headless (matemática de acumulación/inyección + router de intención).
2. Validar en PICO 4 Ultra con la skill `pico-xr-testing`, ajustando damping/ganancia con datos reales.
3. Evaluar P1 según resultados de la sesión con usuarios.

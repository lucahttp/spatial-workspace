# Mr. Meeseeks — aportes públicos de investigación (22 dic 2026)

Tres subagentes con modelos pedidos explícitamente por el usuario (`opencode/opencode-go/beam-contributor`, `opencode/opencode-go/iceman-contributor-free`, `opencode/free/opencode-go:subq-savant-1.4-free`) trabajaron **solo con consignas públicas y genéricas**. No recibieron archivos, rutas, código ni datos del repositorio; se les prohibió usar herramientas de workspace/shell/git y se les pidió responder desde documentación pública y conocimiento general.

| Mr. Meeseeks | Modelo | Rol | Entregable |
|---|---|---|---|
| **Beam** | `opencode/opencode-go/beam-contributor` | Diseño | Especificación vendor-neutral de “propuesta + confirmar/cancelar” para acciones generativas XR |
| **Iceman** | `opencode/opencode-go/iceman-contributor-free` | Testing | Matriz de fallas, mitigaciones y casos de prueba para interacción multimodal en PICO 4 Ultra sin eye tracking |
| **Savant** | `opencode/free/opencode-go:subq-savant-1.4-free` (`free/opencode-go:subq-savant-1.4-free`) | Investigación | Tabla comparativa de gestos/controles entre Vision Pro, Horizon OS, PICO, HoloLens 2, Magic Leap 2 y Android XR |

---

## 1. Beam — Propuesta multimodal (síntesis)

### Máquina de estados
`IDLE → PROPOSING → CONFIRMING → EXECUTING → SUCCESS / ERROR`, con salidas `CANCELLED` y `EXPIRED`.
- En `PROPOSING`, una nueva orden generativa **reemplaza** la propuesta y reinicia el timer (no se apilan).
- `CANCELLED` tiene prioridad sobre cualquier confirmación.
- Confirmar solo se acepta en `PROPOSING` con ventana vigente; en `EXECUTING` las confirmaciones se ignoran (idempotencia por `proposal_id`).
- Un cambio de contexto (selección/objeto/escena) invalida la propuesta.

### Arbitraje
- Voces equivalentes: `trigger` sobre la tarjeta, botón 3D “Dale”, pulgar arriba estable, voz “dale/confirmar/listo”.
- Cancelar: botón, voz “cancelar/pará/stop”, palma abierta.
- Confirmaciones repetidas en una ventana corta se deduplican; la primera ejecuta, las demás reciben “Ya se ejecutó”.
- Fuera de `PROPOSING`, cualquier “confirmar” se ignora (no se encola).

### Microcopy rioplatense sugerido
- `PROPOSING`: “Propuesta lista. ¿Confirmás?” · `EXECUTING`: “Buscando…/Creando…” · `SUCCESS`: “Listo, hecho.” · `CANCELLED`: “Cancelado.” · `EXPIRED`: “Se venció la propuesta.” · contexto inválido: “Cambiaste de contexto. Reintentá.”

### Vectores de prueba (resumen)
1. Voz “buscar silla” → `PROPOSING`, propuesta visible, timer activo.
2. Pulgar arriba estable → `CONFIRMING → EXECUTING`.
3. Trigger sobre la tarjeta → confirma y ejecuta.
4. Voz “cancelar” → `CANCELLED`, sin ejecución.
5. Timeout → `EXPIRED`, sin ejecución.
6. Nueva orden durante `PROPOSING` → reemplaza propuesta.
7. Cambio de contexto → `CANCELLED`, no confirma.
8. Confirmación extra en `EXECUTING` → ignorada, sin doble efecto.
9. Trigger apuntando a otro objeto → cancela por contexto.
10. Fallo de ejecución → `ERROR` con mensaje “No se pudo. Reintentá.”.

**Cómo se aplicó en el repo:** `SpatialProjectSession` implementa la máquina (`propose`, `confirm_pending`, `cancel_pending`, `expire_if_needed`, invalidación por `seq`); `OrbProposalCard` materializa los botones; el parser local reconoce confirmar/cancelar; se agregó deduplicación por `pending_proposal` consumida y wrappers públicos `confirm_pending_proposal`/`cancel_pending_proposal`.

---

## 2. Iceman — Matriz QA multimodal (síntesis)

| Área | Falla / síntoma | Mitigación de diseño | Caso de prueba |
|---|---|---|---|
| Pérdida de tracking | Cursor/mano desaparece; objeto queda “agarrando” | Estado visible de tracking perdido; soltar tras tiempo límite; conservar último foco; fallback a controlador/voz | Arrastrar, sacar manos del campo 3 s; no debe haber acción residual |
| Oclusión | Selección salta o se duplica | Priorizar mano activa; histéresis; último objetivo válido; indicador de confianza | Cruzar mano no dominante 10 veces sobre la dominante: 0 clics extra |
| Zona de descanso | Activación al relajar brazos | Zona neutra configurable; exigir gesto + velocidad; apagar hover/microgestos en reposo | 5 selecciones + 60 s de descanso sentado/de pie: 0 eventos |
| Clicks fantasma | Se activa un control sin intención | Debounce e histéresis de pinch; dos pasos para acciones críticas; abrir mano cancela | 20 aproximaciones sin cerrar pinch: 0 activaciones |
| Mano ↔ controlador | Doble input o cursor duplicado | Arbitrar por modalidad más reciente; degradar cursor de mano; mantener foco | Seleccionar con mano, confirmar con controlador, volver a mano: 1 acción por intención |
| Hover inestable | Parpadeo cerca del borde | Entrar/salir con histéresis; tamaño mínimo de target; no disparar por hover | Movimiento leve en borde 10 s: sin parpadeo |
| Pinch / poke | Detección tardía, doble activación o atravesar botón | Umbrales claros; feedback; bloqueo en retracción; targets grandes | 20 pokes lentos y 20 rápidos: exactamente 1 activación por intento |
| Dos manos | Competencia o salto al soltar | Primera mano captura; transferencia explícita; congelar pose al perder una mano | Soltar una mano 10 veces: conservar última pose válida |
| Menú de palma | Apertura accidental o difícil acceso | Pose deliberada, bloqueo por movimiento y acceso alternativo | Caminar/mover brazos 30 s: 0 falsos positivos; 10 aperturas intencionales |
| Microgestos de pulgar | Falso positivo al reacomodar agarre | Postura base válida; ventana temporal; desactivar durante agarre cerrado | 20 reacomodos de agarre + 20 microgestos intencionales |
| Confirmación por voz | Ruido ambiente / comando erróneo | Push-to-talk, transcripción visible, confirmación visual para acciones sensibles, cancelación por voz | 10 frases similares + 10 comandos reales con ruido moderado |

**Cómo se aplicó en el repo:** las reglas ya existentes (rest-zone, gracia de puntero, freeze de aim, claim de pinches, palm menu que suprime `stop`, umbrales de poke/pinch) se mantuvieron; se prohibió que `thumbs_up` sin propuesta dispare `confirm_action`; se añadieron pruebas de doble confirmación, cancelación, expiración e invalidación por contexto. La validación física en PICO 4 Ultra queda pendiente porque ADB no está conectado.

---

## 3. Savant — Investigación de gestos entre plataformas (síntesis)

| Plataforma | Selección | Manipulación directa | Hover | Palma / sistema | Dos manos / microgestos | Lección para PICO 4 Ultra sin eye tracking |
|---|---|---|---|---|---|---|
| **Apple visionOS** | Mirada + pinch; toque directo | Touch-drag, pinch-drag; dos manos zoom/rotar | Por mirada | Palma para Home/Control Center; Siri | Dos manos; sin microgestos | No copiar “mirar + pinchar” sin eye tracking; sí copiar palma como Home, dos manos y manipulación directa |
| **Meta Horizon OS** | Rayo + pinch, poke, micro-tap | Grab/pinch-drag; touch directo | Cursor del rayo | Palm pinch; cambio automático mano/controlador | Microgestos de pulgar; híbrido mano+mando | Ray para lejos, toque para cerca; microgestos para sentado; tolerancias y alternativas |
| **PICO OS 6 / 4 Ultra** | `InteractionKind` (DirectPinch, Poke, GazePinch, RayBasedPinch, Pointer) | Pinch-drag, poke-drag, grip | Resaltado del rayo | Sistema PICO; en 4 Ultra no hay eye tracking | Dos manos para rotar/escalar; PICO no expone microgestos de sistema | Puntero/rayo primero, poke después; hover visible; targets ≥48–56 dp; un gesto por scope |
| **HoloLens 2 / MRTK** | Air tap; rayo + air tap; gaze+commit | Tocar/agarrar como objeto real | Rayo/cursor | Hand menu; Start | ObjectManipulator una/dos manos | Affordance antes que gestos simbólicos; cerca = tocar/agarrar, lejos = rayo |
| **Magic Leap 2** | Poke cerca; rayo+pinch lejos | Pinza/grab; poke-hold-drag | Cursor near/far | Sin menú de palma de sistema | Dos manos vía MRTK/XRI | Diseñar explícitamente dos campos (cerca/lejos) |
| **Android XR** | Pinza / hand ray; trigger | Pinch-drag | Highlight del sistema | Gesture nav / Back; UI anclable a palma | Gestos custom | Multimodal desde el día uno; separar Home Space de Full Space |

### Conclusiones accionables de Savant
1. Rayo/pointer primero; poke/pinza directa solo al alcance del brazo.
2. Hover = estado del rayo (idle → aim → pressed → dragging), no mirada.
3. Targets mínimos 48×48 dp (recomendado 56×56 a 1 m), escalando con distancia.
4. Confirmación en dos etapas y cancelación explícita para acciones sensibles; undo inmediato.
5. Menú de palma con guardas (palma plana, orientación, máximo pocos botones) y **nunca como única vía**.
6. Dos manos solo para manipulación 3D, siempre con fallback de una mano y espejado para zurdos.
7. Vocabulario chico; no depender de gestos simbólicos ni de microgestos no documentados por el sistema.
8. Soportar pérdida de tracking, oclusión y cambio mano↔controlador con la misma abstracción rayo/selección.

### Fuentes oficiales aportadas por Savant
- Apple: <https://developer.apple.com/design/human-interface-guidelines/gestures>, <https://support.apple.com/guide/apple-vision-pro/tan1e2a29e00/visionos>
- Meta: <https://developers.meta.com/horizon/design/interactions-multimodality>, <https://developers.meta.com/vr/documentation/unity/unity-microgestures>, <https://developers.meta.com/horizon/documentation/web/webxr-hands>
- PICO: <https://developer.picoxr.com/document/unity/hand-tracking>, <https://developer.picoxr.com/document/spatial-design/>
- HoloLens 2 / MRTK: <https://learn.microsoft.com/en-us/windows/mixed-reality/design/hand-menu>, <https://learn.microsoft.com/en-us/dynamics365/mixed-reality/guides/authoring-gestures-hl2>
- Magic Leap 2: <https://developer-docs.magicleap.cloud/docs/guides/features/hand-tracking/hand-tracking-design>
- Android XR: <https://developer.android.com/design/ui/xr/guides/foundations>, <https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/hands>

> Nota de privacidad: estos aportes fueron insumos de diseño y QA; la implementación en el repositorio se hizo localmente y ninguno de los tres subagentes accedió a código, rutas ni datos privados.

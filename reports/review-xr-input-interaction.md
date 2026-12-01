# Revisión: modelo de input e interacción XR — PICO OS Spatial Workspace

Solo lectura. Revisión de `src/components/SpatialXRInput.tsx`, `SparklingControllerRay.tsx`,
`src/interaction.ts`, `src/services/handTracking.ts`, `src/hooks/useSpatialAffordance.ts` y los
`<Handle>` de `Panel` / `Carousel` / `Workspace` / `Pads` / `Orb`.

## Resumen ejecutivo

- **Dos canales de puntero, un solo canal de agarre.** El puntero `select` (trigger) activa la UI y el
  `grip-ray` (squeeze) arrastra, pero solo para los objetos cuyo collider lleva `userData.spatialGrab`
  ([interaction.ts:21](C:/Users/lucas/spatial-workspace/src/interaction.ts:21)). Dos Handles del carrusel
  no lo llevan y no aplican `canStartDrag` → quedan con el contrato invertido.
- **El motor de gestos de manos es casi decorativo.** `classifyHandKinematics` calcula `pinch`, `grip`,
  `point` y `open`, pero solo `grip` se consume (→ `isGripActive` → píldora "MOVER"). `pinch` y `point`
  no tienen consumidor: no hay click por pinza ni toma por puño ([handTracking.ts:109](C:/Users/lucas/spatial-workspace/src/services/handTracking.ts:109)).
- **Robustez de sesión desigual.** AR se detecta con `isSessionSupported('immersive-ar')` y cae a VR;
  en visionOS Safari no hay `inputSource.hand` ni mandos WebXR, por lo que el usuario queda sin input
  espacial ([App.tsx:206](C:/Users/lucas/spatial-workspace/src/App.tsx:206)).

## Modelo de interacción (diagrama textual)

```
App.enter(mode) App.tsx:188
 ├─ isSessionSupported('immersive-ar') App.tsx:179 → fallback 'immersive-vr' App.tsx:216/266
 ├─ createXRStore({handTracking:true}) App.tsx:17
 └─ XRInputSources
     ├─ controller
     │   ├─ useRayPointer('grip-ray') + squeeze SpatialXRInput.tsx:13,24
     │   │   └─ filter isGrabTarget(userData.spatialGrab) SpatialXRInput.tsx:18
     │   │       └─ <Handle translate/rotate/scale/multitouch> → apply() Panel.tsx:296
     │   └─ gamepad.buttons[1] → setIsGripActive SparklingControllerRay.tsx:87-96
     └─ hand (25 joints)
         ├─ frame.getJointPose ×25 SparklingControllerRay.tsx:60-71
         ├─ classifyHandKinematics → pinch|grip|point|open handTracking.ts:57
         │   └─ solo 'grip' → isGripActive (píldora) SparklingControllerRay.tsx:79
         └─ pinch/point sin consumidor
Punteros: 'ray'(select)→UI | 'grip-ray'(squeeze)→drag | 'screen-mouse'→drag | 'ray'+hand→drag
  └─ canStartDrag interaction.ts:26-35
Drag→drop: apply() → onDrop → <0.38 m a bandeja → archivar/basura/desacoplar Carousel.tsx:852-876
```

## Gesto → acción → archivo:línea

| Gesto | Acción | Archivo:línea |
|---|---|---|
| Trigger (select) | Click en UI (uikit), selección de tarjeta | [Carousel.tsx:702](C:/Users/lucas/spatial-workspace/src/components/Carousel.tsx:702) |
| Squeeze / grip | Inicia arrastre sobre collider `spatialGrab` | [SpatialXRInput.tsx:24](C:/Users/lucas/spatial-workspace/src/components/SpatialXRInput.tsx:24) |
| Grip button > 0.45 | Píldora "MOVER" visible | [SparklingControllerRay.tsx:90](C:/Users/lucas/spatial-workspace/src/components/SparklingControllerRay.tsx:90) |
| Puño de mano | Igual que grip button (solo visual) | [SparklingControllerRay.tsx:79](C:/Users/lucas/spatial-workspace/src/components/SparklingControllerRay.tsx:79) |
| Pinza < 3.5 cm | Clasificado, **sin acción** | [handTracking.ts:109](C:/Users/lucas/spatial-workspace/src/services/handTracking.ts:109) |
| Apuntar (índice extendido) | Clasificado, **sin acción** | [handTracking.ts:115](C:/Users/lucas/spatial-workspace/src/services/handTracking.ts:115) |
| Hover sostenido 1 s | Revela píldora / affordance | [useSpatialAffordance.ts:38](C:/Users/lucas/spatial-workspace/src/hooks/useSpatialAffordance.ts:38) |
| Proximidad < 0.9 m | Revela píldora | [useSpatialAffordance.ts:39](C:/Users/lucas/spatial-workspace/src/hooks/useSpatialAffordance.ts:39) |
| Bimanual (2 punteros) | Escala + rota (Orb/Panel/Carousel) | [Orb.tsx:551](C:/Users/lucas/spatial-workspace/src/components/Orb.tsx:551) |
| Soltar sobre bandeja <0.38 m | Archiva / descarta / desacopla | [Carousel.tsx:856](C:/Users/lucas/spatial-workspace/src/components/Carousel.tsx:856) |

## Bugs y riesgos

1. **`GripRayPointers` duplicado** — montado en [App.tsx:744](C:/Users/lucas/spatial-workspace/src/App.tsx:744) y
   [Workspace.tsx:502](C:/Users/lucas/spatial-workspace/src/components/Workspace.tsx:502): dos punteros `grip-ray`
   para el mismo controlador → squeeze puede iniciar dos arranques o pisarse.
2. **Contrato invertido en el carrusel** — el Handle de la tarjeta del arco ([Carousel.tsx:461](C:/Users/lucas/spatial-workspace/src/components/Carousel.tsx:461))
   y el del riel ([Carousel.tsx:967](C:/Users/lucas/spatial-workspace/src/components/Carousel.tsx:967)) no tienen
   `GRAB_USERDATA` ni `filter`: el trigger arrastra y el grip no puede agarrarlos.
3. **Índice de controlador incorrecto** — `gl.xr.getController(index)` ([SparklingControllerRay.tsx:41](C:/Users/lucas/spatial-workspace/src/components/SparklingControllerRay.tsx:41))
   usa el índice de `useXRInputSourceStates()`, que incluye manos; con tracking activo el beam se pega al mando equivocado.
4. **Decaim del dwell** — `hoverTotalRef -= dwellMs * 0.5` **por frame** ([useSpatialAffordance.ts:75](C:/Users/lucas/spatial-workspace/src/hooks/useSpatialAffordance.ts:75)):
   el comentario dice "~2 s" pero se agota en ~2 frames (≈33 ms).
5. **Re-render por frame** — `setDwellProgress` en cada `useFrame` ([useSpatialAffordance.ts:69](C:/Users/lucas/spatial-workspace/src/hooks/useSpatialAffordance.ts:69)) sobre Panel/Carousel/Pads/Orb: riesgo de jank en XR.
6. **Joints obsoletos** — `jointMapRef` nunca se limpia si `getJointPose` devuelve null ([SparklingControllerRay.tsx:60](C:/Users/lucas/spatial-workspace/src/components/SparklingControllerRay.tsx:60)): gesto congelado si se pierde el tracking.
7. **`isGripActive` global** — "último en escribir gana" entre mano izquierda/derecha y mandos ([store.ts:352](C:/Users/lucas/spatial-workspace/src/store.ts:352)); soltar un mando apaga el estado del otro.
8. **Grip ray sobre `targetRaySpace`** ([SpatialXRInput.tsx:26](C:/Users/lucas/spatial-workspace/src/components/SpatialXRInput.tsx:26)) → coincide con el ray del trigger; no se puede agarrar "desde el costado" (`gripSpace`).
9. **Retículo fijo a 2.2 m** ([SparklingControllerRay.tsx:19](C:/Users/lucas/spatial-workspace/src/components/SparklingControllerRay.tsx:19)) en vez del punto de impacto: no marca el objeto apuntado.
10. **Proximidad con `camera.position`** ([useSpatialAffordance.ts:56](C:/Users/lucas/spatial-workspace/src/hooks/useSpatialAffordance.ts:56)), no con la XR camera; 0.9 m/1 s contradice el README (0.42 m/3 s).
11. **Vision Pro sin controllers** — sin `inputSource.hand` ni gamepad: no hay puntero, solo gaze nativo.
12. **`state.current.pointerAmount`** ([Orb.tsx:551](C:/Users/lucas/spatial-workspace/src/components/Orb.tsx:551)) no verificable sin `node_modules`: si no existe, el anillo bimanual nunca aparece.

## 5 mejoras priorizadas

1. **Unificar el contrato de entrada (P0).** Un solo registro de punteros: borrar el montaje duplicado de
   `GripRayPointers`, aplicar `filter={canStartDrag}` y `GRAB_USERDATA` a **todos** los Handles
   (`Carousel.tsx:461,484,967,981`) y mover el grip ray a `gripSpace`.
2. **Conectar el motor de gestos (P0).** `pinch` → click/select, `grip` por mano → inicio/fin de arrastre real,
   `point` → cursor; estado por mano (`Map<handedness, Gesture>`) en vez del booleano global.
3. **Estabilizador de gestos (P1).** FSM con histéresis (entrar/salir con umbrales distintos), filtro One-Euro
   sobre las 25 articulaciones, N frames de confirmación, y limpiar `jointMap` cuando se pierde el tracking.
4. **Retículo y feedback anclados al impacto (P1).** Raycast contra `GRAB_USERDATA` para colocar el retículo en el
   punto real, con anillo de "agarrando" por objeto y snap visible sobre las bandejas (umbral 0.38 m con histéresis).
5. **Rendimiento y coherencia (P2).** Mover `dwellProgress` a refs mutables (sin `setState` por frame), usar la XR
   camera para proximidad, y alinear dwell/proximidad con el README (1 s / 0.9 m documentados).

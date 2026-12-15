# Síntesis Maestra 2026: Reconocimiento del Entorno (Local + Nube) e Interacción de Manos y Objetos (Multiplataforma)

Consolidado ejecutivo a partir de los 4 informes independientes multiplataforma:

1. [01-local-env-recognition-npu-os.md](file:///C:/Users/lucas/spatial-workspace/reports/research-2026/01-local-env-recognition-npu-os.md) — Reconocimiento local/OS y modelos NPU en dispositivo.
2. [02-cloud-env-recognition-spatial-vlm.md](file:///C:/Users/lucas/spatial-workspace/reports/research-2026/02-cloud-env-recognition-spatial-vlm.md) — IA espacial en la nube y arquitectura híbrida PC-LAN + Cloud.
3. [03-hand-tracking-gestures-microgestures.md](file:///C:/Users/lucas/spatial-workspace/reports/research-2026/03-hand-tracking-gestures-microgestures.md) — Hand tracking, estabilización de rayo, gestos y microgestos.
4. [04-object-manipulation-physics-affordances.md](file:///C:/Users/lucas/spatial-workspace/reports/research-2026/04-object-manipulation-physics-affordances.md) — Manipulación 3D directa/indirecta, física, snapping y affordances.

---

## Eje 1: Reconocimiento del Entorno y Semántica 3D

### 1.1 Qué resuelven los sistemas operativos XR nativamente vs. lo que falta

Ningún sistema operativo XR actual ofrece comprensión semántica abierta (*open-vocabulary*) generalista lista para usar; todos entregan geometría métrica, anclas y etiquetas limitadas:

| Plataforma / OS | Capacidad geométrica y semántica nativa | Acceso a cámara / IA personalizada |
|---|---|---|
| **Apple visionOS** | ARKit planos, malla reconstruida, world anchors y Object Tracking con objetos de referencia Create ML (`.referenceobject`). | Acceso a cámaras principales restringido a *Enterprise entitlement*; on-device Neural Engine / Foundation Models. |
| **Meta Horizon OS (Quest 3/3S)** | Scene API estática + MRUK, Depth API en tiempo real y oclusión dinámica. | Passthrough Camera API (PCA) madura (hasta `1728×1728` @ 60 Hz, latencia `20–40 ms`). Nota: Unity Inference Engine corre solo en CPU/GPU (sin NPU). |
| **Android XR (Google / Samsung)** | ARCore for Jetpack XR 1.0 + OpenXR `XR_EXT_spatial_entity`, depth maps, snapshots de malla y VPS geoespacial. | `AugmentedObject` solo etiqueta teclado, laptop, mouse y desconocido (*unknown*). |
| **PICO OS (PICO 4 Ultra)** | `XR_BD_spatial_mesh` (tiempo real, semántica, LOD, ~5 m), `XR_BD_spatial_scene` (Room Capture), anclas (incl. cloud anchors) y tracking periférico. | **SecureMR / SpatialML** (TFLite o binarios QNN en servicio aislado). `XR_PICO_camera_image` / `PXR_CameraImage` documentado desde PICO OS 5.15+ (con permiso `CAMERA`), conviene aislarlo tras feature flag con fallback a SecureMR. |

### 1.2 Capa Local en Dispositivo (NPU Snapdragon XR2 Gen 2)

En hardware tipo Snapdragon XR2 Gen 2 (12 GB RAM, display 90 Hz / alineación MR 72 Hz: presupuestos de `11.1 ms` / `13.9 ms`), la inferencia en NPU requiere toolchains **QNN** (PICO SecureMR + QNN context binary, ONNX Runtime QNN EP, ExecuTorch QNN o LiteRT + QNN):

- **Detector *closed-set* rápido:** `YOLO11n w8a8` (**1.9–2.4 ms**, ~64 MB) @ **5–10 Hz**.
- **Open-vocabulary bajo demanda:** `YOLOE-11-S` (27.5 LVIS AP, 73.3 FPS CoreML en iPhone 12) frente a `YOLO-World` (`125 ms` detector + `86–196 ms` text encoder, ~1.3–1.4 GB pico).
- **Segmentación por instancia:** `FastSAM-S w8a16` (**7.5 ms**, ~231 MB) por ciclo; `EdgeSAM` para refinamiento por prompt; `SAM2.1` solo bajo demanda (encoder **91–109 ms**, pico ~1.9–2.0 GB; decoder ~3.3 ms).
- **Profundidad:** mantener la malla/profundidad nativa del OS como columna vertebral métrica; usar `Depth Anything V2-S w8a16` (**33.8 ms**, ~514 MB) @ ~5 Hz únicamente para refinar regiones débiles. `Depth Pro`, `UniDepth`, `Metric3D` y `DSINE` quedan fuera de tiempo real en XR2 Gen 2 (útil offline/teacher).
- **VLM local lenta (≤0.5–1 Hz fuera del render thread):** `FastVLM-0.5B` como opción principal; alternativas `InternVL3.5-2B`, `InternVL2.5-2B`, `Moondream2` o `SmolVLM2-500M`. Evitar modelos 7B en visores de 12 GB.
- **Levantamiento 2D → 3D:** reproyección con timestamp alineado a frame mundial alineado a gravedad + tracker 3D Kalman/Húngaro estilo `AB3DMOT` (207 FPS en CPU) usando 3D IoU / distancia Mahalanobis → OBBs persistentes → grafo de escena compacto estilo `ConceptGraphs` / `Open3DSG` (con buffer *latest-result-wins*, cero *readbacks* bloqueantes).

### 1.3 Capa Híbrida Recomendada: Visor OpenXR → PC-LAN GPU → Nube

La arquitectura óptima divide responsabilidades entre el visor delgado y una GPU en LAN (o servidor) + especialista en la nube:

- **En PC-LAN GPU (ej. clase RTX 4090 24 GB) vía Wi-Fi 7:**
  - **VLMs *open-weight* con grounding espacial calibrado:** `Qwen3-VL` (cajas/puntos 0–1000 y cajas 3D 9-DoF con intrínsecas; Apache-2.0; `8B` entra holgado en 24 GB, `30B-A3B` 4-bit justo). GroundingME: 45.1% en `235B-A22B` (49.8% Thinking), 39.5% en `32B`, 31.0% en `8B`.
  - **Pointing de alta precisión para "señalar esto" por mirada/gesto:** `MolmoPoint-8B` / `Molmo 2` (70.7% PointBench, 89.2 F1 PixMo-Points).
  - **Segmentación y geometría 3D fundacional:** `Grounded-SAM-2` / `SAM 2` para máscaras, `SpatialLM 1.1` (0.5B/1B) para paredes/puertas/OBBs arquitectónicos, `MapAnything` (Apache-2.0) para refinamiento métrico con intrínsecas/poses/profundidad y `VGGT` para reconstrucción feed-forward; grafos abiertos estilo `ConceptGraphs`, `HOV-SG`, `Clio` y `OpenMask3D`.
- **En la Nube (asíncrono / consultas complejas):**
  - **`Gemini Robotics ER 2`:** API más sólida en 2026 para *grounding* espacial nativo (pointing, cajas 2D, tracking en video, trayectorias y streaming Live API ~1 FPS; ~USD 0.097/min en 2026, subiendo de USD 1/5 a USD 2/10 por MTok el 1 de enero de 2027; Gemini 2.5/2.0 figuran deprecados/enrutados a dic 2026).
  - **Planificación vs localización:** `OpenAI GPT` y `Claude` destacan como planificadores/razonadores de alto nivel, pero **no** como localizadores espaciales calibrados por coordenadas (GroundingME no pudo extraer cajas utilizables de GPT-5 ni Claude Sonnet 4.5).
- **Reconciliación y relocalización:** el servidor devuelve sobre observaciones tipadas (`xr.observation.v1`), la geometría local del visor conserva autoridad métrica, y la relocalización multi-sesión escala de anclas nativas → VPR/CLIP → ICP.

---

## Eje 2: Interacción de Manos, Gestos, Microgestos y Manipulación 3D

### 2.1 Estabilización de Puntería, Anti-"Pinch Dip" y Resolución de Modos

- **El salto al hacer pinza (*Heisenberg / pinch-dip effect*):** el cursor se desvía justo al cerrar pulgar e índice (causa 30.45% de errores en CHI 2020; un estudio 2026 mide 71.86% de error balístico directo en mano desnuda vs 46.86% con selección basada en puntaje).
  - **Pipeline estabilizador:** pose de puntería (`XR_EXT_hand_interaction` / rayo hombro-mano) → One-Euro angular (`f_cmin ≈ 1–2 Hz`, `βω ≈ 0.05–0.15 Hz/(rad/s)`) → estacionamiento por quietud → amortiguación pre-pinza (`gap < 40–45 mm`) → **bloqueo/congelado (*freeze/latch*) al inicio de pinza** → blend suave al soltar (`80–120 ms`).
- **Puntería y selección sin eye tracking (clave para PICO 4 Ultra):**
  - Cero láser permanente visible; targets mínimos **60×60 dp / ≥2.5–3°**, paneles en banda `0.8–2 m`.
  - Cono de puntería con histéresis (p. ej. **10° entrada / 20° salida** con *dwell* de **60–120 ms** y ventana de empate de `1 cm`), evitando la zona muerta media de **0.5–0.8 m** (directo `<0.46 m`, indirecto `0.8–3 m`).
  - **Un solo árbitro de modo por mano** con histéresis asimétrica: pinza `16 mm` inicio / `30 mm` liberación, hover `5 cm` / `8 cm`, agarre palmar `0.90/0.85`, poke exclusivo por índice cruzando plano normal en 2 frames, *debounce* `25–35 ms`, activación solo por **flanco de subida (*rising edge*)**, y al perder tracking congelar `100–150 ms` y emitir **cancel** (nunca clic).
  - **Fallback explícito sin eye tracking:** modo *head-coarse + hand-fine* estilo `T2IRay` (CHI 2025) / MAGIC (cobertura ≤60°).

### 2.2 Microgestos de Baja Fatiga y Clasificadores Ligeros

- **Microgestos "en el regazo" (anti *gorilla arm*):** el lateral del índice como superficie pseudo-táctil del pulgar resulta lo más cómodo: **index-tap / pinch** selecciona, **thumb-tap** dispara acción contextual y los **swipes** realizan *paging* (no scroll continuo). En scroll con microgestos (CHI 2026), `Drag_Rate` logra el mejor rendimiento global y `Hold_Rate` la menor tasa de sobrepaso.
- **ML ligero sobre esqueleto 26-joint:** `STMG` (CHI 2024: TCN sobre 8 ángulos pulgar-índice a 30 Hz alcanzó **95.1% F1** en 7 clases frente a 61.0% con heurísticas en tracking monocromo). El clasificador compacto de MediaPipe usa 143K params / 180 KB int8 (**0.04–0.10 ms** en NPU Snapdragon recientes; <0.3 ms es realista para MLP/TCN sobre joints en NPU, no para la cámara completa).

### 2.3 Manipulación 3D, Física y Affordances para Manos Desnudas

- **Ventanas y manipulación lejana:**
  - Las ventanas deben **orbitar en cascarón esférico** con escalado angular dinámico y *edge handles* / anclaje al sostener (*hold-to-anchor*) en paredes, no arrastrarse libremente sin orientación.
  - A distancia combinan tres modos: *force-pull* hacia la mano (con fantasma de destino), *reel* no lineal (`PRISM` / `Scaled HOMER`, recuperando precisión frente a Go-Go clásico) y *ghost hand* 1:1 para acople fino. Rotación con **arcball/trackball virtual** + snap axial para evitar torsiones repetidas de muñeca.
  - Transformación bimanual preservando los dos anclajes (escala por distancia entre manos, rotación *shortest-arc*, traslación por punto medio, re-anclaje cada vez que cambia el número de manos + deadzones).
- **Física y snapping sobre el entorno:**
  - **Cinemática** para UI y herramientas; **PD/resorte normalizado por masa con amortiguación crítica** (Jolt, PhysX, Chaos, Havok, RealityKit) solo para objetos pesados o que colisionan con mesas/paredes reales, con *substepping*, límites de fuerza y desenganche elástico (*tether*).
  - **Snapping magnético:** fantasma de previsualización + puntuación de candidatos + radio/ángulo de captura + *dwell* + **histéresis de despegue 1.6–2×** + anclas espaciales persistentes.
  - **Límite de penetración de manos:** mezclar pose de agarre, *clamp* visual de dedos sobre la superficie y señal fantasma al sobrepasar el límite.
  - **Máquina única de feedback (cero vibración en manos):** hover (`0.3 s`), presión (`0.08 s`), liberación (`0.1 s`), contracción de anillo al ~`83%` con pinza, audio espacial en el punto exacto de contacto, sombras de contacto y retroceso (*recoil*) suave.

---

## Mapa de Portabilidad hacia PICO 4 Ultra

- **Qué encaja directo:** 26 joints @ `60 Hz`, `XR_EXT_hand_interaction` / Palm Poses, `XR_BD_spatial_mesh`, `XR_BD_spatial_scene` / Cloud Anchors, Wi-Fi 7, 12 GB RAM, dual 32 MP RGB + iToF y `SecureMR` + binarios QNN en NPU.
- **Restricciones críticas del visor:** **no tiene eye tracking** (obliga a usar *pinch-onset latch*, rayo estabilizado de mano o fallback `head-coarse + hand-fine` tipo `T2IRay`), y `XR_FB_hand_tracking_aim` / microgestos propietarios de Meta no existen en PICO (requieren TCN ligero sobre los 26 joints o API futura del runtime). El acceso directo a cámara (`XR_PICO_camera_image` desde OS 5.15+) conviene encapsularlo tras *feature flag* con fallback a `SecureMR`.

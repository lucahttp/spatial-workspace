# Guía de despliegue y comparación de calidad — todos los modelos 3D, uno por uno

**Fecha:** 2026-12-19
**Objetivo:** desplegar **cada modelo por separado** y comparar su calidad con **exactamente las mismas capturas (C922 / PICO)**, el mismo formato de salida y las mismas métricas. Cubre PC local (RX 6800 XT `gfx1030` + ROCm Windows), Ryzen Z1 Extreme, PICO 4 Ultra (DAM Small QNN), Colab Pro A100, GPU cloud scale-to-zero (Modal / RunPod / HF Endpoints), Azure Container Apps serverless GPU, NVIDIA NIM y AMD Developer Cloud MI300X.

**Documentos relacionados:**
- [COMPARATIVA-MODELOS-3D-HF-2026.md](./COMPARATIVA-MODELOS-3D-HF-2026.md) — fichas técnicas, benchmarks (SpatialBench + papers) y matriz modelo × plataforma.
- [MAP-ANYTHING-CAMARA-USB-LOCAL.md](./MAP-ANYTHING-CAMARA-USB-LOCAL.md) — investigación base de MapAnything + C922.
- [MAP-ANYTHING-ALTERNATIVAS-HF.md](./MAP-ANYTHING-ALTERNATIVAS-HF.md) — verificación de licencias/params.
- [PICO4ULTRA-CAMARAS-SENSORES.md](./PICO4ULTRA-CAMARAS-SENSORES.md) — acceso a cámaras/sensores de la PICO.

**Kit de benchmark creado en el repo:** [`tools/model-bench/`](../tools/model-bench/README.md)
- `capture_dataset.py` — captura fija y reproducible del dataset de fotos.
- `bench_io.py` — salida estándar (`predictions.npz`, `run.json`, `pointcloud.ply`, `scene.glb`, `depth_XX.png`).
- `bench_metrics.py` — métricas sin GT y con GT + tabla `comparison.md/.csv`.
- `runners/run_mapanything.py`, `run_da3.py`, `run_vggt.py`, `run_pi3.py`, `run_worldmirror.py` — runners locales ROCm listos (sintaxis verificada; MapAnything ya probado en esta PC).

---

## 0. Estado actual de esta PC (dato real, dic. 2026)

| Componente | Estado verificado |
|---|---|
| **MapAnything** | ✅ **Ya instalado y funcionando**: repo `C:\Users\lucas\map-anything`, venv `C:\Users\lucas\map-anything\.venv` (Python 3.12.13), `torch 2.13.0+rocm10.0.0` (HIP 7.15.26333), `torch.cuda.is_available() == True`, `bf16_supported == True`, ~16 GB visibles, GPU `AMD Radeon RX 6800 XT`. Modelo NC `facebook/map-anything` en caché HF (~5 GB). **Medido**: 1 vista ~1.8–1.9 s en caliente, 3 vistas ~3.4 s, VRAM pico ~5.3–6.1 GB, HTTP completo ~4.3 s. |
| **Cámara** | Logitech C922 en índice OpenCV **4** con `CAP_DSHOW`, 1280×720 (índices 0–3 son NDI virtuales). |
| **Cliente Godot** | `godot-spatial-workspace` (Godot 4 OpenXR nativo, **no WebXR**) ya tiene `CloudSpatialApiClient` (`user://cloud_ai_config.json`: `spatial_endpoint_url`, `spatial_api_token`, `lan_server_url`, `nim_api_url/key/model`, `gemini_api_key`), payload `{"inputs":{"task":"mapanything_reconstruct","keyframes":[...]}}` y carga de GLB con `GLTFDocument`. **Timeout HTTP = 90 s** en `_post_json` → cuidado con cold starts. |
| **Servidores cloud ya presentes** | `cloud-spatial-ai/colab_spatial_room_server.py` (FastAPI para Colab Pro con el contrato exacto que espera Godot), `cloud-spatial-ai/hf_endpoint_handler.py` (mismo contrato para HF Endpoint), `tools/spatial-ai-sidecar/server.py` (LAN, puerto 8765), `tools/map-anything-camera/serve.py` (local, puerto 8766). |
| **PICO on-device** | `scripts/xr/pico_ondevice_ai_manager.gd` ya integra cámara OpenXR PICO + **Depth Anything V2 Small QNN en SecureMR/Hexagon NPU** (`start_depth_anything_npu`, 518×518 → `depth_map`) y YOLOv11; pipeline de conversión en `cloud-spatial-ai/prepare_local_pico_models.ps1` (Docker `securemr_tool:v0`, QNN 2.29). Requiere PICO OS ≥ 5.15.0, `pvr.app.secure_mr=1`, permiso cámara. |
| **Discos** | **C: ~40.9 GB libres** · **D: ~178.6 GB libres**. → Clonar repos, venvs nuevos y `HF_HOME` en **D:\\models3d** / **D:\\hf-cache**; no llenar C:. |
| **MapAnything runner** | `tools/model-bench/runners/run_mapanything.py` ya escrito para salida estándar; el pipeline original `tools/map-anything-camera/run.cmd` sigue disponible. |

> **Aviso de licencias:** todo lo marcado **NC** (CC BY-NC, FAIR NC, MUSt3R NC…) sirve para investigación/evaluación, no para producto comercial. Para uso comercial: MapAnything-Apache, DA3-Small/Base/Metric/Mono, VGGT-1B-Commercial (gated), AnyCalib, DA2 Small, OmniVGGT (MIT, derivado VGGT), LingBot-Map v1 (verificar pesos), HunyuanWorld-Mirror/WorldMirror 2 (licencia comunitaria Tencent con condiciones territoriales). Registrá la licencia de cada corrida en el `run.json` (los runners ya lo hacen).

---

## 1. Protocolo de comparación de calidad (obligatorio antes de correr nada)

### 1.1 Dataset fijo de capturas (una sola vez)

```powershell
cd C:\Users\lucas\spatial-workspace
$py = "C:\Users\lucas\map-anything\.venv\Scripts\python.exe"

# Captura guiada: objeto_unico (1 vista), escritorio (4), habitacion (8), baja_textura (4)
& $py tools\model-bench\capture_dataset.py --camera 4 --width 1280 --height 720
```
Genera `tools/model-bench/captures/bench_v1/`:
- `objeto_unico/view_00.jpg` (test monocular)
- `escritorio/view_00..03.jpg` (multi-vista 4; mover la cámara en arco lateral)
- `habitacion/view_00..07.jpg` (multi-vista 8; recorrer alrededor de una mesa/esquina)
- `baja_textura/view_00..03.jpg` (estrés: pared blanca)
- `capture.json` por escena + `dataset.json` con SHA-256 de cada archivo.

**Reglas de oro:**
1. **Nunca** recapturar a mitad de la comparación; si hay que rehacerlo, crear `bench_v2` y correr **todos** de nuevo.
2. Para evaluar **escala métrica**, incluí en `escritorio`/`habitacion` un objeto de tamaño conocido (regla/A4) y anotá la distancia real medida en `captures/bench_v1/escritorio/scene_notes.txt` (ej. `A4 29.7cm; distancia camara->pared 1.50 m`).
3. Para importar fotos existentes: `capture_dataset.py --from-folder <carpeta> --scene <nombre>` (ignora `depth_*.png`, ideal para carpetas limpias de fotos).
4. Contraste de pruebas: **1 vista** (monocular) vs **4 vistas** vs **8 vistas**; los modelos por pares (MASt3R) solo se comparan en escenas de 2–4 vistas usando pares.

### 1.2 Salida estándar por modelo y escena

Todos los runners/snippets llaman a `bench_io.save_run()` y escriben:

```
tools/model-bench/out/bench_v1/<model_id>/<scene>/
  predictions.npz   # depth [N,H,W], conf, intrinsics [N,3,3], poses_c2w [N,4,4] OpenCV, points_world/colors, images
  run.json          # model_id, scene, timings{load_s,infer_s,peak_vram_gb}, meta{license, hf_repo, device...}, versiones
  pointcloud.ply    # nube binaria coloreada
  scene.glb         # nube de puntos GLB (visor / Godot)
  depth_00.png ...  # preview coloreado de profundidad
```
Convenciones: profundidades en escala nativa del modelo; `poses_c2w` OpenCV (+X derecha, +Y abajo, +Z adelante); `intrinsics` en píxeles a la resolución de `depth`. Guardá **un `model_id` por variante** (`da3-small`, `da3-base`, `mapanything-apache`, `vggt-1b`, `pi3x`, `worldmirror-1`, etc.).

### 1.3 Métricas sin ground truth (funcionan ya con las fotos de la C922)

```powershell
$py tools\model-bench\bench_metrics.py --results-dir tools\model-bench\out\bench_v1
```

| Métrica | Qué mide | Cómo leerla |
|---|---|---|
| `warp_relerr` (mediana) | Reproyecta la vista *i* a la *i+1* con poses+intrínsecos+depth predichos y compara profundidad esperada vs predicha | **↓ mejor**; ~0.01–0.05 muy consistente; >0.15 inconsistente |
| `warp_overlap` | Fracción de píxeles que caen dentro y visibles en la vista siguiente | ↑ mejor cobertura geométrica; depende del baseline real |
| `depth_coverage` | % píxeles con profundidad válida | ↑ mejor (cuidado: máscaras agresivas bajan cobertura y suben artificialmente consistencia) |
| `infer_s`, `load_s`, `peak_vram_gb` | Tiempos y VRAM de `run.json` | Comparar 1/4/8 vistas; cargar modelo una vez y correr varias escenas si querés medir “en caliente” |
| Escalado | Medir en el visor/BLENDER la distancia entre dos puntos conocidos y comparar con la regla real | Solo tiene sentido en modelos métricos (MapAnything, DA3-Metric/Nested, Pi3X aprox., Pi4, AMB3R); los relativos necesitan escala manual |
| Rúbrica visual (1–5) | Geometría, fidelidad de color/textura, ruido/artefactos, escala, cobertura, sensación de “me sirve” | Cargar `scene.glb`/`pointcloud.ply` de cada modelo en el mismo visor; anotar en la planilla |

**Planilla de evaluación cualitativa sugerida** (copiar a `tools/model-bench/out/bench_v1/rubric.md`):

| model_id | escena | vistas | geometría /5 | color /5 | ruido /5 | escala métrica ok | tiempo percibido /5 | ¿sirve para spatial-workspace? | notas |
|---|---|---|---|---|---|---|---|---|---|

### 1.4 Métricas con ground truth (opcional, para números objetivos)

Dos caminos:
1. **PICO SpatialML Capture / dataset público (recomendado para paper interno):** subset chico de 7-Scenes / ETH3D / NRGBD en Colab; guardar por escena `gt/<scene>.npz` con `depth [N,H,W]`, `poses_c2w [N,4,4]`, `intrinsics [N,3,3]` y correr:
   ```powershell
   & $py tools\model-bench\bench_metrics.py --results-dir tools\model-bench\out\bench_v1 --gt-dir D:\datasets\bench_gt
   ```
   Calcula `absrel_raw`, `absrel_aligned` (escala mediana), `rmse_aligned`, `delta1_25`, `delta1_05`, `depth_scale`, `rre_deg`, `rte_deg`, `ate` (Umeyama Sim(3)) por modelo/escena.
2. **Captura PICO con SpatialML Capture** (RGB + depth + poses sincronizados): ideal para validar los modelos contra GT real del visor (ver [PICO4ULTRA-CAMARAS-SENSORES.md](./PICO4ULTRA-CAMARAS-SENSORES.md)).

> Los modelos relativos (VGGT, Pi3/Pi3X, DA3 salvo Metric/Nested, WorldMirror) se evalúan con `absrel_aligned` (escala mediana) y ATE Sim(3). Los métricos (MapAnything, DA3-Metric, DA3-Nested, Pi3X aprox., Pi4, AMB3R) se evalúan **también** con `absrel_raw` y `depth_scale≈1` — ahí se ve si la escala métrica es real.

### 1.5 Orden de corridas recomendado

| Ola | Dónde | Modelos | Frecuencia de uso |
|---|---|---|---|
| **Ola 1** | PC RX 6800 XT (ROCm) | MapAnything (Apache **y** NC), DA3-Small/Base/Metric/Mono/Large/Giant/Nested, VGGT-1B (+Commercial si se aprueba), VGGT-Ω (gated), Pi3, Pi3X, WorldMirror 1, DA2 Small (PC) | Todas las escenas (`objeto_unico` 1v, `escritorio` 4v, `habitacion` 8v, `baja_textura` 4v) |
| **Ola 2** | Colab Pro A100 / Container Apps A100 | **Pi4**, **WorldMirror 2.0**, y opcionalmente VGGT-Ω/DA3-Giant si la PC queda corta | `objeto_unico`, `escritorio`, `habitacion` (empezar con ≤25 frames / 4–8 fotos) |
| **Ola 3** | PC (SDPA) / Colab | Streaming/video: DA3-Streaming, VGGT-Long, π³-Long, STream3R ventana, LingBot-Map (`--use_sdpa`), Scal3R/LoGeR/TTT3R | Video de 10 s moviendo la cámara; métricas: ATE, drift, FPS, VRAM |
| **Ola 4** | PICO 4 Ultra (on-device) + Godot | DA2 Small QNN (NPU) + comparación visual vs Ola 1; integración de cada backend en `cloud_ai_config.json` | Preview + reconstrucción de keyframes desde el visor |
| **Opcional / adyacentes** | PC / Colab | MASt3R, MUSt3R, CUT3R, Fast3R, DUSt3R, OmniVGGT, MoGe-2, AnyCalib, AMB3R, Pow3R | Solo si se quiere baseline histórico o matching denso; no bloquean la comparativa principal |

---

## 2. Preparación común en la PC (Windows + RX 6800 XT)

### 2.1 Variables de sesión (todas las corridas)

```powershell
# Evitar llenar C: (solo ~40 GB libres). Guardar repos/venvs/pesos en D:
$env:HF_HOME = "D:\hf-cache"
$env:HF_HUB_DISABLE_TELEMETRY = "1"
$env:PYTHONUTF8 = "1"
New-Item -ItemType Directory -Force D:\hf-cache, D:\models3d, D:\pico-models | Out-Null

# Opcional: copiar el caché existente de MapAnything (C:) a D: para no re-descargar
# robocopy C:\Users\lucas\.cache\huggingface D:\hf-cache /E
```

### 2.2 Reutilizar el venv que YA funciona vs venvs nuevos

- **MapAnything**: usar tal cual `C:\Users\lucas\map-anything\.venv\Scripts\python.exe` (ya tiene torch ROCm 2.13.0+rocm10.0.0, numpy 2.5.5, cv2, trimesh, scipy, pillow, huggingface_hub, safetensors). **No instalar ahí paquetes de otros modelos** (p. ej. DA3 requiere `numpy<2` y rompería el entorno).
- **VenV “torch-bench” para modelos PyTorch puros** (DA3, VGGT, Pi3/Pi3X, VGGT-Ω, WorldMirror 1): crear **uno** en D: con los mismos wheels ROCm que ya andan en esta PC y `numpy<2` (lo piden DA3/VGGT/Pi3). Luego instalar cada repo con `--no-deps` + sus deps reales (así no pisan torch/numpy).

```powershell
# Crear venv base (uv ya está instalado)
uv venv --python 3.12 D:\models3d\venv-rocm
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"

# Wheels ROCm para gfx1030 (mismo patrón que el venv de MapAnything; si el índice cambió, verificar con pip index)
& $venvPy -m pip install --upgrade pip
& $venvPy -m pip install --index-url https://stable.repo.amd.com/rocm/whl-next/ `
  "torch[device-gfx1030]==2.13.0+rocm10.0.0" `
  "torchvision[device-gfx1030]==0.28.0+rocm10.0.0"
# Dejar HIP_PATH legacy fuera de esta sesión si interfiere
Remove-Item Env:HIP_PATH -ErrorAction SilentlyContinue
Remove-Item Env:HIP_PATH_71 -ErrorAction SilentlyContinue

# Validar GPU
& $venvPy -c "import torch; print(torch.__version__, torch.version.hip, torch.cuda.is_available(), torch.cuda.get_device_name(0) if torch.cuda.is_available() else None, torch.cuda.is_bf16_supported() if torch.cuda.is_available() else None)"

# Deps comunes (numpy<2 para DA3/VGGT/Pi3)
& $venvPy -m pip install "numpy<2" opencv-python-headless pillow trimesh scipy einops safetensors huggingface_hub "huggingface_hub[cli]" imageio omegaconf plyfile tqdm requests typer
```

> **Regla:** si un repo fija una versión distinta de torch (p. ej. VGGT `torch==2.3.1`, Pi3 `torch==2.5.1`, WorldMirror `torch==2.4`), **no corras su `requirements.txt` completo** en este venv: instala primero torch ROCm y después las deps **sin** torch (`pip install <deps>` o `pip install -r requirements.txt` filtrando las líneas `torch*`/`nvidia*`). Si el código no es compatible con torch 2.13, creá un venv aparte en `D:\models3d\<modelo>\.venv` con los wheels ROCm equivalentes. Anotá la versión usada en `run.json` (se guarda automáticamente).

### 2.3 Descargar pesos (HF) sin duplicar

Los runners descargan automáticamente con `huggingface_hub` en `HF_HOME`. Para anticipar/verificar:

```powershell
& $venvPy -m pip install -U "huggingface_hub[cli]"
huggingface-cli download depth-anything/DA3-BASE
# Modelos gated (VGGT-1B-Commercial, VGGT-Omega): primero aceptar la licencia en la web de HF y:
huggingface-cli login
```
Tamaños aproximados (F32): DA3-Small 0.14 GB · Base 0.54 GB · Metric/Mono-Large 1.34 GB · Large-1.1 1.64 GB · Giant/Nested ~6–6.8 GB · VGGT-1B 5.0 GB · VGGT-Ω ~4.6 GB · Pi3 3.83 GB · Pi3X 5.44 GB · WorldMirror 1 5.05 GB · Pi4 2.0 GB · WorldMirror 2 5.05 GB. **Correr oleadas y borrar checkpoints que no se van a repetir** si el disco se acerca al límite.

---

## 3. OLA 1 — despliegue por modelo en la PC (RX 6800 XT, ROCm / CPU)

> Todos los runners aceptan `--images <escena>` y `--out tools/model-bench/out/bench_v1` (y opcional `--scene`). Desde `C:\Users\lucas\spatial-workspace` con `$env:HF_HOME="D:\hf-cache"`.

### 3.1 MapAnything (Meta + CMU) — **ya operativo** ✅

| Ítem | Valor |
|---|---|
| Repo HF | `facebook/map-anything-apache` (Apache 2.0, **recomendado para comparación comercial**) · `facebook/map-anything` (CC BY-NC 4.0; ya cacheado) |
| Params / VRAM | 1.228 B · pesos F32 ~4.9 GB · VRAM pico medido 5.3–6.1 GB (1–3 vistas) |
| Equipo | `C:\Users\lucas\map-anything\.venv\Scripts\python.exe` (torch 2.13.0+rocm10.0.0) |
| Tiempo medido | 1 vista ~1.8–1.9 s en caliente; 3 vistas ~3.4 s; HTTP completo ~4.3 s |
| Salida | depth_z métrica, poses c2w, intrínsecos, rayos, conf, factor de escala métrica; GLB/PLY/PNG |

**Correr con el runner estándar (una pasada por modelo/escena):**

```powershell
$py = "C:\Users\lucas\map-anything\.venv\Scripts\python.exe"
$bench = "tools\model-bench"

# Apache 2.0 (descarga ~4.7 GB la primera vez)
& $py "$bench\runners\run_mapanything.py" --images "$bench\captures\bench_v1\objeto_unico" --out "$bench\out\bench_v1" --model facebook/map-anything-apache --model-id mapanything-apache --scene objeto_unico --device cuda
& $py "$bench\runners\run_mapanything.py" --images "$bench\captures\bench_v1\escritorio"  --out "$bench\out\bench_v1" --model facebook/map-anything-apache --model-id mapanything-apache --scene escritorio  --device cuda
& $py "$bench\runners\run_mapanything.py" --images "$bench\captures\bench_v1\habitacion"  --out "$bench\out\bench_v1" --model facebook/map-anything-apache --model-id mapanything-apache --scene habitacion  --device cuda
& $py "$bench\runners\run_mapanything.py" --images "$bench\captures\bench_v1\baja_textura" --out "$bench\out\bench_v1" --model facebook/map-anything-apache --model-id mapanything-apache --scene baja_textura --device cuda

# Variante investigación (NC, ya en caché; cambiar --model-id)
& $py "$bench\runners\run_mapanything.py" --images "$bench\captures\bench_v1\escritorio" --out "$bench\out\bench_v1" --model facebook/map-anything --model-id mapanything-nc --scene escritorio --device cuda
```

**Pipeline original (visor web + cámara en vivo, no estándar):** `tools\map-anything-camera\run.cmd --image-folder <escena> --out <carpeta>` (genera `scene.glb`, `pointcloud.ply`, `depth_XX.png`, `meta.json`) y `serve.cmd` (http://127.0.0.1:8766/ y `/live`). Usalo para demo/inspección; para la tabla comparativa preferí el runner estándar.

**Notas:** OOM improbable en 16 GB con 4–8 vistas y `memory_efficient_inference=True`; si pasa, bajar `minibatch_size` ya está en 1 → reducir vistas. La escala métrica puede fallar zero-shot (por eso la regla de medir la distancia real en la escena). `MIOpen ... CK grouped conv library not found` es warning esperado en RDNA2.

**Contrato Godot:** el endpooint actual `mapanything_reconstruct` ya coincide con este modelo; `scene.glb` sirve para `GLTFDocument`.

---

### 3.2 Depth Anything 3 (ByteDance Seed) — Small/Base/Metric/Mono (Apache) + Large/Giant/Nested (NC)

| Ítem | Valor |
|---|---|
| Repos HF | Apache 2.0: `depth-anything/DA3-SMALL` (34 M), `DA3-BASE` (135 M), `DA3METRIC-LARGE` (334 M), `DA3MONO-LARGE` (~350 M) · CC BY-NC 4.0: `DA3-LARGE-1.1` (411 M), `DA3-GIANT-1.1` (~1.15 B), `DA3NESTED-GIANT-LARGE-1.1` (1.69 B) |
| Repo código | `https://github.com/ByteDance-Seed/Depth-Anything-3` (Apache 2.0) |
| Licencia | Small/Base/Metric/Mono Apache 2.0; Large/Giant/Nested CC BY-NC 4.0 (⚠ card de Large-1.1 mal etiquetado `apache-2.0`; el README oficial manda NC) |
| Salidas | `depth`, `conf`, `extrinsics` (w2c), `intrinsics`, `processed_images`; CLI exporta GLB/PLY/NPZ/3DGS |

**Instalación (venv `venv-rocm`, sin xformers):**

```powershell
git clone https://github.com/ByteDance-Seed/Depth-Anything-3 D:\models3d\Depth-Anything-3
cd D:\models3d\Depth-Anything-3
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"
# deps reales (evitar xformers, open3d/pycolmap/evo si no se usan; el API sólo necesita el subset)
& $venvPy -m pip install trimesh einops huggingface_hub imageio omegaconf safetensors typer requests fastapi uvicorn pillow pillow_heif plyfile "moviepy==1.0.3" e3nn evo
& $venvPy -m pip install -e . --no-deps
# Si aparece ModuleNotFoundError de open3d/pycolmap al importar la CLI, instalarlos; para el API suele alcanzar con lo anterior.
```

**Correr (4 escenas × cada variante que se quiera comparar):**

```powershell
cd C:\Users\lucas\spatial-workspace
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"
$bench = "tools\model-bench"
foreach ($variant in @(
  @{id="da3-small";  model="depth-anything/DA3-SMALL"},
  @{id="da3-base";   model="depth-anything/DA3-BASE"},
  @{id="da3-metric-large"; model="depth-anything/DA3METRIC-LARGE"},
  @{id="da3-mono-large";   model="depth-anything/DA3MONO-LARGE"},
  @{id="da3-large-1.1";    model="depth-anything/DA3-LARGE-1.1"},
  @{id="da3-giant-1.1";    model="depth-anything/DA3-GIANT-1.1"},
  @{id="da3-nested";       model="depth-anything/DA3NESTED-GIANT-LARGE-1.1"}
)) {
  foreach ($scene in @("objeto_unico","escritorio","habitacion","baja_textura")) {
    & $venvPy "$bench\runners\run_da3.py" --images "$bench\captures\bench_v1\$scene" --out "$bench\out\bench_v1" --model $variant.model --model-id $variant.id --scene $scene --device cuda
  }
}
```

- Para prioridad comercial quedarse con `da3-small`, `da3-base`, `da3-metric-large`, `da3-mono-large`.
- `--use-ray-pose` mejora pose (más lento): correr aparte con `--model-id da3-large-1.1-raypose` si se evalúa pose.
- **Giant/Nested** en 16 GB: usar 1–4 vistas; si OOM → dejar Giant/Nested para Colab A100 y quedarse con Small/Base/Large en PC.
- **DA3-Metric-Large / DA3Mono** son monoescalares: correr principalmente con `objeto_unico` (y 1 vista de las demás) para comparar contra el modo monocular de los demás; la API devuelve `extrinsics/intrinsics` igual (para 1 vista no aplica pose).
- **Opcional CLI** (para GLB/PLY directo): `da3 auto <carpeta> --export-format glb --export-dir <destino> --model-dir <repo HF>`. El runner estándar ya exporta `scene.glb`/`pointcloud.ply`.

**Esperado:** DA3-Small/Base muy rápidos; Large/Giant cerca de VGGT/mejor; Nested métrico; revisar si la escala de Metric aguanta en tu escena con la regla.

---

### 3.3 VGGT-1B / VGGT-1B-Commercial (Meta AI + Oxford VGG)

| Ítem | Valor |
|---|---|
| Repos HF | `facebook/VGGT-1B` (CC BY-NC 4.0, 1.256 B, 5.0 GB) · `facebook/VGGT-1B-Commercial` (gated, VGGT License v1) |
| Repo código | `https://github.com/facebookresearch/vggt` |
| Licencia | Pesos NC por defecto; comercial solo con el checkpoint `-Commercial` (solicitud en HF, aprobación automática) |
| Salidas | depth+conf, extrinsics+intrinsics (w2c), point maps, tracks; sin escala métrica |

**Instalación:**

```powershell
git clone https://github.com/facebookresearch/vggt D:\models3d\vggt
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"
# NO instalar requirements.txt completo (fija torch==2.3.1). Instalar sólo deps extra:
& $venvPy -m pip install einops safetensors
# El runner agrega el repo a sys.path con --repo-root; no hace falta instalar el paquete.
```

**Correr:**

```powershell
cd C:\Users\lucas\spatial-workspace
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"
$bench = "tools\model-bench"
foreach ($scene in @("objeto_unico","escritorio","habitacion","baja_textura")) {
  & $venvPy "$bench\runners\run_vggt.py" --repo-root D:\models3d\vggt --images "$bench\captures\bench_v1\$scene" --out "$bench\out\bench_v1" --model facebook/VGGT-1B --model-id vggt-1b --scene $scene --device cuda
}
# Comercial (tras aceptar licencia y huggingface-cli login):
# & $venvPy "$bench\runners\run_vggt.py" --repo-root D:\models3d\vggt --images "$bench\captures\bench_v1\escritorio" --out "$bench\out\bench_v1" --model facebook/VGGT-1B-Commercial --model-id vggt-1b-commercial --scene escritorio --device cuda
```

**Notas:** el runner elige `bfloat16` si `torch.cuda.is_bf16_supported()` (true en tu RX 6800 XT) sino `float16`; sin flash-attn usa SDPA. Si OOM con 8 vistas en `habitacion`, bajar a 4–6 vistas o liberar caché (probable que 8 vistas ~518px entren en 16 GB; monitorear VRAM). Comparar `vggt-1b` vs `vggt-1b-commercial` solo si interesa licencia comercial (rendimiento casi idéntico).

---

### 3.4 VGGT-Ω 1B (opcional en PC, gated, FAIR Noncommercial) — cuando aprueben el acceso

| Ítem | Valor |
|---|---|
| Repo HF | `facebook/VGGT-Omega` (**gated**: pedir acceso en HF; aprobación automática) |
| Repo código | `https://github.com/facebookresearch/vggt-omega` (checkpoints `vggt_omega_1b_512.pt`, `..._416_reproduce.pt`, `..._256_text.pt`) |
| Licencia | **FAIR Noncommercial Research License** (código y pesos) — solo investigación |
| VRAM oficial (load+forward) | 1 frame 6.02 GB · 10 6.67 · 25 7.80 · 50 9.66 · 100 13.37 · 200 20.82 GB (624×416) |
| Salidas | depth+conf, cámaras (quat+trans+FOV) en una pasada; point maps derivados por unproyección; registros de escena |

```powershell
git clone https://github.com/facebookresearch/vggt-omega D:\models3d\vggt-omega
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"
& $venvPy -m pip install -e D:\models3d\vggt-omega --no-deps
& $venvPy -m pip install einops safetensors "numpy<2" huggingface_hub pillow
# Aceptar acceso en https://huggingface.co/facebook/VGGT-Omega y huggingface-cli login
huggingface-cli download facebook/VGGT-Omega vggt_omega_1b_512.pt --local-dir D:\models3d\vggt-omega\checkpoints
```

Uso mínimo (guardar como script propio o adaptar a `bench_io.save_run`, mapeando `depth` → `[S,H,W]`, `encoding_to_camera` → poses w2c→c2w, conf `depth_conf`):

```python
import torch
from vggt_omega.models import VGGTOmega
from vggt_omega.utils.load_fn import load_and_preprocess_images
from vggt_omega.utils.pose_enc import encoding_to_camera

model = VGGTOmega().to("cuda").eval()
model.load_state_dict(torch.load(r"D:\models3d\vggt-omega\checkpoints\vggt_omega_1b_512.pt", map_location="cpu"))
images = load_and_preprocess_images([r"C:\...\bench_v1\escritorio\view_00.jpg", "..."], image_resolution=512).to("cuda")
with torch.inference_mode():
    pred = model(images)
extrinsics, intrinsics = encoding_to_camera(pred["pose_enc"], pred["images"].shape[-2:])
# pred["depth"] [S,H,W,1], pred["depth_conf"] [S,H,W]
```
**Alternativa rápida:** correrlo en **Colab A100** (misma instalación, 40/80 GB) si no querés gastar los 16 GB de la PC en 100 frames o si preferís no mezclar `numpy<2` en `venv-rocm` (VGGT-Ω convive bien con numpy<2; no debería haber conflicto, pero aislar en `D:\models3d\vggt-omega\.venv` es lo más prolijo).

---

### 3.5 π³ (Pi3) y Pi3X (Shanghai AI Lab + ZJU) — 2 variantes NC

| Ítem | Valor |
|---|---|
| Repos HF | `yyfz233/Pi3` (958.7 M, 3.83 GB) · `yyfz233/Pi3X` (1.360 B, 5.44 GB) |
| Repo código | `https://github.com/yyfz/Pi3` (BSD-3; pesos CC BY-NC 4.0) |
| Licencia | **CC BY-NC 4.0 (pesos)** — solo investigación |
| Salidas | `local_points` / `points`, `conf`, `camera_poses` c2w (afines); Pi3X agrega condicionamiento y escala métrica aprox. · **no devuelve intrínsecos** |

```powershell
git clone https://github.com/yyfz/Pi3 D:\models3d\Pi3
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"
# deps sin pisar torch ROCm (requirements fija torch 2.5.1): instalar sólo las extra
& $venvPy -m pip install pillow opencv-python-headless plyfile huggingface_hub safetensors
# El repo se agrega a sys.path con --repo-root; no hace falta instalar si el runner lo referencia.
cd C:\Users\lucas\spatial-workspace
$bench = "tools\model-bench"
foreach ($scene in @("objeto_unico","escritorio","habitacion","baja_textura")) {
  & $venvPy "$bench\runners\run_pi3.py" --repo-root D:\models3d\Pi3 --images "$bench\captures\bench_v1\$scene" --out "$bench\out\bench_v1" --model yyfz233/Pi3  --model-id pi3  --scene $scene --device cuda
  & $venvPy "$bench\runners\run_pi3.py" --repo-root D:\models3d\Pi3 --images "$bench\captures\bench_v1\$scene" --out "$bench\out\bench_v1" --model yyfz233/Pi3X --model-id pi3x --scene $scene --device cuda
}
```

**Notas:** el runner pasa la carpeta directa a `load_images_as_tensor(..., interval=1)`; el `depth` estándar se deriva de `local_points[...,2]` (escala afín, sin intrínsecos → `warp_relerr` queda vacío para Pi3; usar GT o comparación visual/escala manual). Si OOM con Pi3X + 8 vistas, bajar vistas (`--images` a una subcarpeta de 4). Alternativa CLI del repo: `python example.py --data_path <carpeta> --save_path out.ply --ckpt ... --device cuda` y `example_mm.py` para Pi3X condicional (poses/intrínsecos/depth opcionales).

---

### 3.6 HunyuanWorld-Mirror / WorldMirror 1.0 (Tencent) — priors + normales + 3DGS

| Ítem | Valor |
|---|---|
| Repo HF | `tencent/HunyuanWorld-Mirror` (1.263 B, 5.05 GB) |
| Repo código | `https://github.com/Tencent-Hunyuan/HunyuanWorld-Mirror` |
| Licencia | **Tencent HunyuanWorld-Mirror Community License**: comercial permitido con condiciones; excluye UE/UK/Corea del Sur; >1 M MAU requiere licencia; prohíbe usar outputs para entrenar otros modelos |
| Salidas | `pts3d`, `depth`, `normals`, `camera_poses` c2w, `camera_intrs`, `splats` (3DGS opcional) |
| Prior inputs | `cond_flags=[camera_pose, depth, intrinsics]`; para la comparación image-only usar `[0,0,0]` |

```powershell
git clone https://github.com/Tencent-Hunyuan/HunyuanWorld-Mirror D:\models3d\HunyuanWorld-Mirror
$venvPy = "D:\models3d\venv-rocm\Scripts\python.exe"
cd D:\models3d\HunyuanWorld-Mirror
# NO correr requirements.txt completo si fija torch 2.4.0/cu124 (pisaría ROCm).
# Instalar dependencias Python que falten, sin torch/gsplat/onnxruntime-gpu:
& $venvPy -m pip install trimesh einops huggingface_hub pillow "numpy<2" opencv-python-headless safetensors omegaconf
cd C:\Users\lucas\spatial-workspace
$bench = "tools\model-bench"
foreach ($scene in @("objeto_unico","escritorio","habitacion","baja_textura")) {
  & $venvPy "$bench\runners\run_worldmirror.py" --repo D:\models3d\HunyuanWorld-Mirror --images "$bench\captures\bench_v1\$scene" --out "$bench\out\bench_v1" --model-id worldmirror-1 --scene $scene --device cuda
}
```
**Notas:** el runner importa `src.*` del repo (`--repo` lo agrega a `sys.path`). No hace falta `gsplat` para este benchmark (solo se guardan nube/depth/poses/normales). Si el import pide algún módulo extra (p. ej. `hydra`, `pytorch3d`), instalarlo sin tocar torch. Si querés probar el efecto de priors (pose/depth GT), usar el snippet del README con `cond_flags=[1,0,0]` y `camera_poses`/`depthmap` — comparación extra interesante.

---

### 3.7 Línea base monocular: Depth Anything V2 Small (PC) — Apache 2.0

| Ítem | Valor |
|---|---|
| Modelo | `onnx-community/depth-anything-v2-small` (Transformers.js ONNX) · `depth-anything/Depth-Anything-V2-Small-hf` (Transformers) |
| Licencia | Apache 2.0 |
| Uso en el benchmark | Solo sirve para comparar **profundidad monocular relativa** (1 imagen) y como preview on-device en la PICO (sección 6) |

En PC (opcional, para comparar `objeto_unico`):

```powershell
# En un venv chico aparte (p.ej. D:\models3d\venv-vision) para no mezclar transformers con ROCm:
uv venv --python 3.12 D:\models3d\venv-vision
$vp = "D:\models3d\venv-vision\Scripts\python.exe"
& $vp -m pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu
& $vp -m pip install transformers pillow numpy
```
```python
# save como tools/model-bench/runners/run_da2_hf.py si querés standardizar salida (adaptar a bench_io.save_run):
from transformers import AutoImageProcessor, AutoModelForDepthEstimation
from PIL import Image
import torch, numpy as np
proc = AutoImageProcessor.from_pretrained("depth-anything/Depth-Anything-V2-Small-hf")
model = AutoModelForDepthEstimation.from_pretrained("depth-anything/Depth-Anything-V2-Small-hf").eval()
img = Image.open(r"tools\model-bench\captures\bench_v1\objeto_unico\view_00.jpg").convert("RGB")
with torch.no_grad():
    depth = model(**proc(images=img, return_tensors="pt")).predicted_depth.numpy()[0]
```
> DA2 Small predice profundidad relativa/inversa (tipo disparidad): sirve para inspección visual y como baseline de preview, no para métricas AbsRel directas contra GT sin inversión/alineación. El flujo serio de DA2 en este proyecto es la **NPU de la PICO** (sección 6).

---

### 3.8 Opcionales locales (Ola 1.5, sólo si se quiere baseline ampliado)

| Modelo | Repo/instalación rápida | Correr | Notas |
|---|---|---|---|
| **MASt3R** | `git clone https://github.com/naver/mast3r D:\models3d\mast3r`; `pip install pillow opencv-python-headless trimesh scipy` (+deps de demo si usás gradio: `gradio viser`); sin compilar curope (usa fallback PyTorch). Pesos auto desde `naver/MASt3R_ViTLarge_BaseDecoder_512_catmlpdpt_metric` | `python D:\models3d\mast3r\demo.py --model_name naver/MASt3R_ViTLarge_BaseDecoder_512_catmlpdpt_metric --device cuda --local_network` (subir 2 vistas en el navegador) o snippet de pares del README (`AsymmetricMASt3R.from_pretrained`, `inference([tuple(images)], ...)`) | **Por pares**; bueno para matching; lento SfM; licencia CC BY-NC-SA. Para el bench usar 2 vistas (`escritorio` view_00/01). |
| **MUSt3R** | `git clone https://github.com/naver/must3r D:\models3d\must3r`; `pip install -e` o deps sin torch; bajar checkpoints por curl (`MUSt3R_512.pth` de `download.europe.naverlabs.com/...`) | `python D:\models3d\must3r\demo.py --weights <ruta>\MUSt3R_512.pth --image_size 512 --viser --allow_local_files` (carpeta local) | Streaming/online + SLAM webcam; licencia NC propia; sin curope es más lento. |
| **CUT3R** | `git clone https://github.com/CUT3R/CUT3R D:\models3d\cut3r`; deps sin torch; bajar weights con `gdown` (Google Drive, links en README) | `python D:\models3d\cut3r\demo.py --model_path src\cut3r_512_dpt_4_64.pth --size 512 --seq_path <carpeta_escena> --vis_threshold 1.5 --output_dir D:\models3d\cut3r\out\escritorio` | Online con estado; drift alto; pesos sólo Drive; CC BY-NC-SA. |
| **Fast3R** | `git clone https://github.com/facebookresearch/fast3r D:\models3d\fast3r`; deps sin torch/cuROPE (no instalar cuROPE); HF `jedyang97/Fast3R_ViT_Large_512` auto | `python D:\models3d\fast3r\fast3r\viz\demo.py` (Gradio) o snippet del README con `estimate_camera_poses`; sin flash-attn usar `attn_implementation="pytorch_auto"` | Pocas vistas en 16 GB; 1000+ requiere mucho más; FAIR NC. |
| **DUSt3R** | `naver/DUSt3R_ViTLarge_BaseDecoder_512_dpt` (571 M) | demo/repo `naver/dust3r` | Antepasado; lento; sólo baseline histórico. |
| **OmniVGGT** | repo `Livioni/OmniVGGT-official`; pesos `Livioni/OmniVGGT` (1.217 B, MIT según card) | demo/repo | Similar a VGGT con priors; interesante si se compara condicionamiento. |
| **MoGe-2** | `pip install git+https://github.com/microsoft/MoGe.git`; pesos `Ruicheng/moge-2-vitl-normal` | `python -m moge.inference ...` / pipeline del README | Monocular métrico+normales; pesos CC BY-NC-SA 4.0; baseline single-image. |
| **AnyCalib** | `pip install git+https://github.com/javrtg/AnyCalib.git@main#egg=anycalib` | script del repo | Solo calibración single-view (Apache 2.0); no reconstruye nube. |

> Para estos opcionales, si el objetivo principal es comparar calidad de reconstrucción multi-vista, **no bloquean la tabla**: anotar como “baseline opcional”. Si se corren, exportar su nube (PLY/GLB) a la misma carpeta `<model_id>/<scene>/` y anotar `run.json` manualmente (aunque no tengan `predictions.npz`, `bench_metrics.py` los lista si hay `run.json`).

---

## 4. OLA 2 — modelos que requieren NVIDIA CUDA (Colab Pro A100 / Azure Container Apps / Modal)

> Usar **Colab Pro A100** para la corrida de calidad (más simple) y **Container Apps/Modal** si querés después el endpoint Godot. Anotar `timings` y VRAM con los mismos campos (`infer_s`, `peak_vram_gb`).

### 4.1 π⁴ (Pi4) — 4D geometría + movimiento · CC BY-NC 4.0

| Ítem | Valor |
|---|---|
| Repo HF / código | `yyfz233/Pi4` (498.9 M, 2.0 GB) · `https://github.com/yyfz/Pi4` |
| Requisitos | **Linux x86-64 + NVIDIA BF16 + CUDA 12.6**: `requirements-cu126.txt` instala PyTorch 2.12.1+cu126, Triton 3.7.1 y FlexGEMM pinned (primera corrida compila kernels/tuning: tarda) |
| VRAM/tiempos medidos (A800, 512×288, con tracking) | 25 frames 4.13 GiB / 4.1 s · 50 frames 5.22 GiB / 8.6 s · 75 frames 7.26 GiB / 14.1 s · 150 frames 12.03 GiB / 48.7 s · 750 frames ~34 GiB / 223.7 s |
| Licencia | CC BY-NC 4.0 (código y pesos) |
| En esta PC | ❌ (no hay port ROCm/Triton+FLEXGEMM); usar Colab A100 (40 GB alcanza para ≤150 frames) o Container Apps A100 |

**Colab Pro A100 (celda de setup + corrida):**

```bash
# 1) Entorno
git clone https://github.com/yyfz/Pi4 /content/Pi4
cd /content/Pi4
python -m pip install --upgrade pip
python -m pip install -r requirements-cu126.txt
python -c "import torch, triton; print(torch.__version__, torch.cuda.is_available(), triton.__version__)"  # debe ser 2.12.1 / True / 3.7.1

# 2) Armar un video corto desde las fotos de la escena (si no hay video de 10s)
#    o pasar las imágenes directamente al API (ver Python abajo)
# 3) Corrida con tracking (limitando frames para A100 40GB)
python example.py /content/escena.mp4 --output /content/out/escritorio --query-frame 0 --stride 1 --max-frames 25 --viewer
```
```python
# Alternativa desde carpeta de fotos (API Python, sin video):
import torch, glob
from PIL import Image
from pi4 import Pi4
from pi4.io import load_images
frames, metadata = load_images("escena.mp4", stride=1, max_frames=25, max_size=512)
images = torch.from_numpy(frames.copy()).permute(0, 3, 1, 2).float().div(255).unsqueeze(0).cuda()
model = Pi4.from_pretrained("yyfz233/Pi4").cuda().eval()
pred = model(images, query_frame=0)
# salidas: local_points, camera_poses, metric_scale, confidence, tracks_2d/3d, visibility, tracking_confidence, dynamic_mask
# Guardar nube/poses en bench_io.save_run (depth/local_points + camera_poses + metric_scale)
```
**Para comparar con el resto (single-shot):** correr primero `--max-frames 1` (monocular) y `max-frames 4/8` (multi-vista) sin tracking (`query-frame` omitido) y guardar nube/poses; el resultado 4D completo es un extra. Si OOM en Colab (A100 40 GB): reducir `--max-frames`, `--stride`, resolución (512×288 ya es chico). Para contenedor: imagen base `nvidia/cuda:12.6` + Python 3.11 + `requirements-cu126.txt`; GPU A100 40/80; timeout ≥ 300 s.

### 4.2 WorldMirror 2.0 (HY-World 2.0) — ~1.2 B · licencia comunitaria Tencent

| Ítem | Valor |
|---|---|
| Repo HF / código | `tencent/HY-World-2.0` (`HY-WorldMirror-2.0/model.safetensors`, 5.05 GB) · `https://github.com/Tencent-Hunyuan/HY-World-2.0` |
| Requisitos | CUDA 12.8, Python 3.11+, `requirements.txt`, FlashAttention-2/3 (recomendado FA3 en Hopper; FA2 simple), gsplat oficial o custom `gsplat_maskgaussian` (sólo necesario para 3DGS; para point maps/depth/poses el pipeline usa torch + FA) |
| Licencia | Comunitaria HY-World-2.0 (revisar términos: territorio/MAU, gated UE en HF) |
| En esta PC | ❌ (FA/CUDA 12.8/gsplat); usar Colab A100 40GB (con `--enable_bf16` si aplica) o Container Apps A100 40/80 |

**Colab A100 (setup):**

```bash
git clone https://github.com/Tencent-Hunyuan/HY-World-2.0 /content/HY-World-2.0
cd /content/HY-World-2.0
python -m pip install -r requirements.txt
python -m pip install git+https://github.com/nerfstudio-project/gsplat.git   # o el gsplat_maskgaussian del repo
python -m pip install flash-attn --no-build-isolation                          # FA2 en A100 (compila/tarda)
# Pesos: se descargan de HF en el primer from_pretrained('tencent/HY-World-2.0')
```
**Correr (pipeline oficial):**

```bash
# CLI de reconstrucción (single GPU)
python -m hyworld2.worldrecon.pipeline --input_path /content/bench_v1/escritorio --output_path /content/out_wm2/escritorio
# o API:
python - <<'PY'
from hyworld2.worldrecon.pipeline import WorldMirrorPipeline
pipe = WorldMirrorPipeline.from_pretrained('tencent/HY-World-2.0')
result = pipe('/content/bench_v1/escritorio')   # imágenes/video; revisar keys: depth, camera_poses, camera_intrs, pts3d, normals, splats
print(type(result), list(result.keys()) if hasattr(result, 'keys') else dir(result))
PY
```
**Notas:** usar 1 GPU (FSDP multi-GPU no necesario; recuerda en multi-GPU se exigen ≥ N imágenes). Guardar depth/poses/nube en la carpeta estándar (`bench_io.save_run`) mapeando resultados; para la comparación principal evitar el 3DGS (pesado). Para Container Apps: imagen CUDA 12.8 + FA2 + requirements, A100 40GB; el `gsplat` custom puede requerir compilar; si el forward de reconstrucción no lo necesita, omitirlo.

### 4.3 VGGT-Ω en Colab (alternativa a la PC, opcional)

Misma instalación que §3.4 pero en celda Colab A100 (40 GB: hasta ~300 frames a 512; 80 GB High-RAM: ~500–600). Útil si se quiere benchmark de muchas vistas. Recordar **FAIR Noncommercial Research License** y acceso gated.

---

## 5. OLA 3 — Streaming / video largo (opcional, protocolo propio)

Para comparar **video** (no la tabla single-shot), capturar una secuencia de 10 s moviendo la cámara (p. ej. `escritorio` caminando alrededor, C922 1280×720) y extraer frames a 10–15 fps; medir en cada modelo: **ATE (Sim(3)), drift final, FPS efectivo, VRAM pico y cobertura**, más evaluación visual del recorrido.

| Modelo | Dónde correrlo en esta PC | Instalación / comando base | Notas |
|---|---|---|---|
| **DA3-Streaming** | PC ROCm/CPU (Python puro; chunks) | repo DA3 ya clonado; `cd Depth-Anything-3; bash scripts/download_weights.sh` (o bajar pesos) y `python da3_streaming.py --image_dir ./frames_escritorio --config ./configs/base_config.yaml --output_dir ./out_stream`; ver `da3_streaming/README.md` | Salidas: `camera_poses.txt`, `intrinsic.txt`, `pcd/combined_pcd.ply`. A100 80GB ~8.5 FPS; VRAM ~11.5 GB (KITTI chunk 30) a 28 GB (TUM chunk 120) → en 16 GB usar chunks chicos/resolución baja. Licencia NC (backbone Giant/DA3). |
| **VGGT-Long / π³-Long** | PC ROCm/CPU | repos `DengKaiCQ/VGGT-Long` (y `Pi-Long`); `python demo.py --image_dir ./frames ...` (ver README) | Chunk + loop closure. Lento en A100 (2.9–3.2 FPS), más lento en RX 6800 XT; útil para drift bajo. |
| **STream3R (ventana)** | PC (SDPA) o Colab; ideal 16 GB | `git clone https://github.com/NIRVANALAN/STream3R D:\models3d\STream3R`; deps sin torch; `STream3R.from_pretrained("yslan/STream3R")`; `StreamSession(model, mode="window")` (ver README); pesos 1.19 B | **Ventana: 6.53 GB constantes, ~0.15 s/frame en H200**. Sin FlashAttention usar modo SDPA/estándar (más lento). Licencia NTU S-Lab 1.0. |
| **LingBot-Map 2.0** | PC con `--use_sdpa` (probar) o Colab/A100 | repo `Robbyant/lingbot-map-v2` / HF `robbyant/lingbot-map-v2-base-streaming` (CC BY-NC 4.0, 1.157 B); `powershell`/Linux clone; `python demo.py --model_path ... --image_folder ./frames --use_sdpa` (ver README del repo para GPU sin FlashInfer) | Mejor online en SpatialBench (~20 FPS claim autores con FlashInfer/CUDA). En Windows/ROCm requiere adaptar y usar SDPA; medir. v1 código Apache-2.0, v2 pesos NC. |
| **Scal3R / LoGeR / TTT3R** | PC (torch) o Colab | repos respectivos (Scal3R sobre VGGT, LoGeR sobre Pi3, TTT3R sobre CUT3R); pesos suelen estar en HF; verificar licencias | TTT mejora secuencias largas; útiles si el drift de DA3-Streaming/VGGT-Long molesta. |
| **MASt3R-SLAM / VGGT-SLAM / MUSt3R slam.py** | PC ROCm (adaptar cámara) o Colab offline | repos `MASt3R-SLAM`, `VGGT-SLAM`, `must3r/slam.py --input cam:4` (adaptar Windows) | SLAM clásico + priors; MUSt3R ya integrado si se adapta la captura a CAP_DSHOW; licencias NC. |

> Para el **benchmark de calidad principal** alcanza con Ola 1 + Ola 2 + PICO (On-device). Ola 3 es para decidir si luego querés “mapeo en vivo” en el visor.

---

## 6. OLA 4 — PICO 4 Ultra on-device + integración Godot (cómo probar cada backend en el visor)

### 6.1 DA2 Small en la NPU Hexagon (ya integrado en Godot)

1. **Exportar/compilar/pushear el modelo QNN** (requiere Docker Desktop con espacio; usar D:):
   ```powershell
   cd C:\Users\lucas\spatial-workspace\cloud-spatial-ai
   # Requisitos Python locales una sola vez: pip install torch torchvision transformers ultralytics onnx
   .\prepare_local_pico_models.ps1 -WorkDir D:\pico-models -Model depth -PushToPico
   ```
   Esto exporta `depth_anything_v2_small.onnx` (518×518, NHWC estático), compila con `ghcr.io/pico-developer/securemr_tool:v0` + QNN 2.29 y copia `depth_anything_v2_small.serialized.bin` + `.json` por ADB a `/sdcard/Android/data/com.spatialworkspace.pico/files/models/`. Verificar espacio en C:/D: antes del `docker pull` (~6–8 GB) y que el PICO esté autorizado (`adb devices`).
2. **En el visor**: APK Godot instalado (`godot-spatial-workspace/builds/pico/SpatialWorkspace-Pico4Ultra.apk`; compilar con `build_and_install_pico.ps1`), abrir **Spatial Lab / Sensor Lab → Profundidad (iToF) → Depth IA local** o **Modelos → Depth NPU**. Requisitos: PICO OS ≥ 5.15.0, `pvr.app.secure_mr=1`, permiso `CAMERA`. En desktop/headless usar `demo_mode` (simulado).
3. **Qué compara**: preview de profundidad monocular en vivo (sin red) vs los resultados de los modelos backend en `objeto_unico`/`escritorio`; sirve como baseline de latencia/UX y para el efecto de oclusión/paralaje. No genera poses ni nube multi-vista.

### 6.2 Probar cada backend desde la app Godot (uno por vez)

El cliente ya habla el contrato `mapanything_reconstruct`; para cada modelo desplegado (PC local/sidecar, Colab tunnel, HF Endpoint, Container Apps o Modal), configurar en la PICO `cloud_ai_config.json` (vía `adb push` a `/sdcard/Android/data/com.spatialworkspace.pico/files/cloud_ai_config.json` o en `user://cloud_ai_config.json` en desktop):

```json
{
  "spatial_endpoint_url": "https://<tu-endpoint-o-tunel>",
  "spatial_api_token": "<bearer-token>",
  "lan_server_url": "http://<ip-pc-lan>:8765",
  "lan_api_token": "<token-lan>",
  "nim_api_url": "https://integrate.api.nvidia.com/v1/chat/completions",
  "nim_api_key": "nvapi-...",
  "nim_model": "meta/llama-3.2-11b-vision-instruct"
}
```
Flujo: capturar keyframes (cámara de la PICO vía `PicoOnDeviceAiManager` o C922 en PC) → `CloudSpatialApiClient.reconstruct_room_glb_from_frames()` → `POST` con `task: mapanything_reconstruct` y keyframes calibrados → el server devuelve **GLB binario** o `{glb_base64}` → `GLTFDocument` lo muestra en el espacio 3D.

**Para comparar A/B en el visor:** cambiar `spatial_endpoint_url` entre cada backend (recargar config o reiniciar app) y usar **la misma captura guardada** (idealmente exponer un endpoint que acepte las mismas fotos `view_XX.jpg` para no depender de la cámara en el momento). Nota: el timeout HTTP es **90 s** (`_post_json`); los backends scale-to-zero deben estar calientes durante la prueba o hay que subir ese timeout en `cloud_spatial_api_client.gd`.

**Pendiente si querés métricas cuantitativas del NPU:** el manager emite `depth_map_ready(image, stats)` pero no exporta el tensor en `.npy/.npz`; si se quiere entrar en la tabla, agregar un método `save_last_depth_npz(path)` (el tensor crudo queda en `_last_depth_values` + `_last_depth_width/height`) y comparar con `bench_metrics.py` (GT o consistencia visual).

---

## 7. Despliegue cloud por modelo (para el mismo contrato Godot y para Colab)

### 7.1 El contrato único que ya espera Godot (reutilizar en todos los backends)

**Request** (`POST <spatial_endpoint_url>`, `Authorization: Bearer <spatial_api_token>`, `Content-Type: application/json`):
```json
{
  "inputs": {
    "task": "mapanything_reconstruct",
    "keyframes": [
      {
        "image_jpg_base64": "...",
        "width": 1280, "height": 720,
        "capture_time": 0,
        "focal_length": [fx, fy],
        "principal_point": [cx, cy],
        "fov": [fovx, fovy],
        "extrinsics_row_major": [16 floats]
      }
    ]
  }
}
```
**Response:** GLB binario (`model/gltf-binary`) **o** JSON `{"glb_base64": "<base64>"}`. `GET /health` → 200 JSON. `cloud-spatial-ai/colab_spatial_room_server.py` y `hf_endpoint_handler.py` ya cumplen este contrato (dispatcher `POST /`, `/v1/mapanything/reconstruct`, etc.).

**Para servir DA3 / VGGT / Pi3X / WorldMirror en lugar de MapAnything (deploy separado por modelo):**
- Copiar `colab_spatial_room_server.py` → `<modelo>_server.py` y reemplazar la función que genera el GLB (`_run_mapanything`) por un adaptador que:
  1. Decodifica `keyframes[i].image_jpg_base64` a `view_XX.jpg` en una carpeta temporal (en el orden recibido).
  2. Ejecuta el runner del modelo (`run_da3.py` / `run_vggt.py` / etc.) o el código equivalente para obtener `predictions.npz` + `scene.glb`.
  3. Devuelve los bytes de `scene.glb` (raw o `glb_base64`).
  - Alternativa simple: devolver **la URL** no; Godot espera GLB en la respuesta. El GLB de nube de puntos de `bench_io` puede ser grande (300k pts); si pesa mucho (>10–20 MB), bajar `MAX_CLOUD_POINTS` o exportar malla/decimación para el visor.
- Cada modelo va en **su propio contenedor/endpoint** (como pediste, “por separado”) para comparar sin mezclar dependencias ni VRAM.
- Env vars sugeridas: `SPATIAL_API_TOKEN`, `MODEL_ID` / `MODEL_REPO`, `HF_HOME=/cache`, `PRELOAD=1` (cargar modelo en startup), `MAX_VIEWS=8`, `TORCH_DTYPE`.

### 7.2 Matriz: dónde desplegar cada modelo en la nube

| Modelo | Target recomendado para calidad | GPU cloud sugerida | Imagen / deps | VRAM esperada (1–8 vistas) | Timeout request | Notas cold start |
|---|---|---|---|---|---|---|
| **MapAnything (Apache/NC)** | Container Apps / Modal / HF Endpoint | L4 24 GB / RTX 4090 / A100 40 GB | CUDA 12.4 + torch + map-anything | 5–6 GB | 90–120 s | Pesos ~4.9 GB → snapshot/volume o `min_replicas=1` en demo |
| **DA3-Small/Base** | Container Apps **T4** o L4 (barato) | T4 16 GB / L4 24 GB | CUDA + torch + DA3 (sin xformers) | < 2–4 GB | 60 s | Pesos 0.14/0.54 GB → cold start corto |
| **DA3-Metric/Mono/Large** | Container Apps A100/L4 | L4 24 GB / A100 40 GB | ídem | 2–8 GB | 120 s | Large 1.64 GB |
| **DA3-Giant/Nested** | A100 40 GB (640×?) | A100 40 GB / L40S 48 GB | ídem | 8–14 GB (res 504, ≤8 vistas) | 180 s | Pesos ~6–7 GB → volumen/snapshot |
| **VGGT-1B / Commercial** | Container Apps A100 / Modal L4 | L4 24 GB / A100 40 GB | CUDA + torch + vggt + einops/safetensors | 6–10 GB | 120–180 s | 5 GB pesos; bf16 en L4/A100; T4 (fp16) más lento |
| **VGGT-Ω** | Colab/Container Apps A100 | A100 40 GB (hasta ~300 frames) | torch + vggt-omega | oficial 6–13.4 GB para 1–100 frames | 180 s | Gated: horneá checkpoint con secreto o volumen privado (no descargues en cada arranque) |
| **Pi3 / Pi3X** | Container Apps A100 / Modal L4 | L4 24 GB / A100 40 GB | torch + repo Pi3 | 4–10 GB | 120 s | 3.8/5.4 GB pesos |
| **MASt3R / MUSt3R / CUT3R / Fast3R** | Sólo si se necesita; A100 | A100 40 GB | torch + repo | 3–8 GB | 180–300 s | Lentos; no optimizar para producción |
| **WorldMirror 1** | Container Apps A100 / Modal | L4 24 GB / A100 40 GB | torch + repo HunyuanWorld-Mirror | 6–10 GB | 120–180 s | 5 GB pesos; licencia comunitaria Tencent (revisar territorio) |
| **Pi4** | **Container Apps A100 / Colab A100** | A100 40 GB (≤150 frames; 80 GB para más) | CUDA 12.6 + `requirements-cu126.txt` (torch 2.12.1, Triton 3.7.1, FlexGEMM) | 4.1 GiB/25f … 12 GiB/150f | 300 s | Primera corrida compila kernels (lento); NC |
| **WorldMirror 2.0** | **Container Apps A100 80 / Colab A100** | A100 40–80 GB / H100 | CUDA 12.8 + FA2 + gsplat + repo HY-World-2.0 | ~10–20 GB (verificar) | 300 s | Pesos 5.05 GB; compilar FA/gsplat; licencia comunitaria |
| **DA2 Small** | No requiere servidor en producción | — | — | — | — | Corre en NPU PICO; opcional PC/ONNX |

### 7.3 Azure Container Apps serverless GPU (ruta Azure-native recomendada)

Requisitos: suscripción con cuota **Managed Environment Consumption A100/T4 GPUs** (PAYG/EA suelen tenerla por defecto), región con A100 (East US, West US 3, Brazil South, Canada Central, etc.; T4 en más regiones), Azure Container Registry (ACR) premium para **artifact streaming**, workload profiles environment.

Pasos genéricos (verificar flags con `az containerapp --help` y la doc oficial de “serverless GPUs in Azure Container Apps”):
1. **Construir imagen por modelo** (un Dockerfile por runner; base CUDA + Python 3.11/3.12 + deps + repo + pesos horneados o montados desde Azure Storage/Blob; para T4 usar fp16 y evitar bf16-only kernels).
2. **Compilar y subir a ACR**: `az acr build --registry <acr> --image spatial-<modelo>:v1 -f deploy/<modelo>/Dockerfile .`
3. **Crear entorno con workload profile GPU**: `az containerapp env create ... --enable-workload-profiles true` y agregar/actualizar el perfil `Consumption` con GPU (`az containerapp env workload-profile add` / portal; tipo A100 o T4).
4. **Desplegar la app**: `az containerapp create` (o `az containerapp up --image ...`) en el entorno, `--workload-profile-name`, `--min-replicas 0 --max-replicas 1` (una GPU por réplica, no hay multi-GPU ni fracciones), `--target-port 8000`, env `SPATIAL_API_TOKEN`, `HF_HOME`, etc. Para cold start: ACR artifact streaming + storage mount para pesos (no hornear 6 GB si no hace falta).
5. **Probar**: `curl https://<fqdn>/health`; luego `POST` con el JSON de keyframes (o desde Godot actualizando `spatial_endpoint_url`). Si el cold start supera 90 s, mantener `--min-replicas 1` durante la sesión de pruebas o aumentar el timeout de `_post_json` en el APK.
6. **Costos**: por segundo de GPU + infra; apagar a 0 réplicas al terminar. **No** usar Foundry **Managed Compute** para estos modelos (solo catálogo curado, sin código custom; pago por hora); Foundry se sigue usando para GPT Live/voz/agentes y opcionalmente VLM.

### 7.4 Modal / RunPod Serverless / Replicate / HF Endpoints (scale-to-zero)

- **Modal (mejor DX + snapshots):** crear `app.py` con `modal.App`, `Image.from_registry("nvidia/cuda:12.4.1-runtime-ubuntu22.04", add_python="3.11")` + deps + `@app.function(gpu="L4"|"A100"|"L40S", volumes={"/cache": hf_vol}, timeout=300, max_containers=1, scaledown_window=600)` y un `web_server`/FastAPI que implemente el contrato `mapanything_reconstruct` (reutilizar el handler de `colab_spatial_room_server.py`). `HF_HOME=/cache`. **Memory Snapshots** reducen cold starts (~70s→~12s) si el modelo cabe y es compatible; pesos en volumen persistente. Desplegar con `modal deploy app.py`; obtener URL; poner en `spatial_endpoint_url`.
- **RunPod Serverless:** worker Docker con handler (FastAPI/requests) o `runpod` handler; `HF_HOME` en network volume; `flex` workers para scale-to-zero, configura `idleTimeout`, `maxWorkers`, GPU RTX 4090/L40S/A100; `FlashBoot` ayuda al arranque pero la carga de pesos domina → volumen + pre-carga.
- **Replicate/Cog:** empaquetar con `cog.yaml` + `predict.py`; `cog predict -i images=@...`/API HTTP; `min_instances=0`, GPU L4/A100/4090; útil si querés endpoint público con cola; el contrato Godot se envuelve en un pequeño proxy o se adapta el cliente.
- **Hugging Face Inference Endpoints:** reusar `cloud-spatial-ai/hf_endpoint_handler.py` renombrado a `handler.py` + `requirements.txt` + repo adecuado; subir como Endpoint custom (container/handler), GPU L4/A10G/A100, scale-to-zero; poner URL y HF token en `spatial_endpoint_url`/`spatial_api_token`. **Recomendado para DA3-Base/MapAnything-Apache en demo**.
- En todos: `HF_HOME` persistente, `PRELOAD=1` en startup si el worker se enfría, `timeout` ≥ 180–300 s para Giant/Pi4/WorldMirror2, y **1 réplica/concurrencia 1–2** (GPU-bound).

### 7.5 Colab Pro A100 — celda maestra por modelo

Para los modelos que ya corren en PC no hace falta; para **Pi4**, **WorldMirror 2.0**, **VGGT-Ω** y opcionalmente **MASt3R/MUSt3R/CUT3R/Fast3R/OmniVGGT/AMB3R** usar un notebook por modelo:
1. Celda 1: `!git clone <repo> /content/<repo>` + instalación (ver §4). Para Pi4: `!pip install -r requirements-cu126.txt`; para WorldMirror2: `requirements.txt` + FA2 + gsplat; verificar `torch.cuda.get_device_name(0)`.
2. Celda 2: montar Drive opcional (`from google.colab import drive; drive.mount('/content/drive')`) para cachear pesos en `/content/drive/MyDrive/hf-cache` o subir las fotos del bench (`bench_v1` zip → `/content/bench_v1`).
3. Celda 3: ejecutar el runner/comando del modelo y guardar salidas en `/content/out/<model_id>/<scene>/`; descargar `predictions.npz`, `pointcloud.ply`, `scene.glb`, `run.json` y llevarlos a `tools/model-bench/out/bench_v1/` en la PC para que `bench_metrics.py` arme la tabla.
4. Para servir temporalmente a Godot: `cloud-spatial-ai/colab_spatial_room_server.py` + `uvicorn ... :8000` + `cloudflared tunnel --url http://localhost:8000`; copiar URL `https://*.trycloudflare.com` en `spatial_endpoint_url`. Recordar que la sesión se corta (no producción) y que A100 puede devolver 503 según disponibilidad (probar L4/A100 80GB High-RAM).

### 7.6 NVIDIA NIM y AMD Developer Cloud (complementos)

- **NVIDIA NIM:** no hay NIM de estos modelos 3D. El cliente Godot ya lo usa para el VLM de escena (`analyze_view_with_nim`). Para el benchmark de calidad **no aplica**; si se necesita NVIDIA empaquetar con Triton/TensorRT propio o usar Container Apps/Modal/HF Endpoints NVIDIA.
- **AMD Developer Cloud (Instinct MI300X 192 GB, créditos de bienvenida ~$100≈50 h):** útil para correr en ROCm Linux los mismos `venv-rocm`/runners de Ola 1 con modelos grandes (DA3-Giant/Nested, VGGT-Ω con 300–500 frames, Pi3X, WorldMirror1) y validar que el código PyTorch/ROCm escala; no valida los drivers Windows (`gfx1030`) pero sí las dependencias ROCm. Para Pi4/WorldMirror2 siguen siendo CUDA-only.

---

## 8. Qué esperar (hipótesis a validar con tus capturas)

| Escena / criterio | Favoritos esperados según benchmarks | A validar localmente |
|---|---|---|
| **1 vista (monocular)** | DA3-Metric/Mono-Large (Apache), DA2 Small (preview), MoGe-2 (NC); MapAnything/VGGT/Pi3 son más fuertes multi-vista | Calidad visual de borde/fondo, escala métrica real con la regla |
| **4–8 vistas, mejor geometría** | DA3-Large/Giant-1.1, VGGT-1B, VGGT-Ω 1B, Pi3X, WorldMirror 1; MapAnything compite y gana si hay priors/métrica | `warp_relerr`, suavidad de nube, ausencia de duplicados |
| **Velocidad / peso** | DA3-Small (34 M) y Base (135 M) muy por delante; MapAnything 0.22 s sparse en A100 | Tiempos medidos en RX 6800 XT; Small/Base deberían ser segundos o menos |
| **Escala métrica sin GT** | MapAnything (factor de escala); DA3-Nested; Pi3X aprox.; Pi4 si corre | Medir distancia conocida; ver `depth_scale`/AbsRel raw con GT |
| **Licencia comercial** | MapAnything-Apache, DA3-Small/Base/Metric/Mono, VGGT-1B-Commercial (gated), DA2, AnyCalib | Evitar NC en cualquier entrega comercial |
| **On-device PICO** | DA2 Small QNN es preview monocular; nada 1B+ | FPS reales del `depth_map` y utilidad para oclusión/UX |
| **Permisos/tiempos de instalación** | Ola 1 en PC es directa (salvo Giant/Nested en 16 GB); Pi4/WorldMirror2 requieren Colab/Container CUDA | Registrar `load_s`, `infer_s`, `peak_vram_gb` en cada `run.json` |

---

## 9. Troubleshooting rápido

| Síntoma | Causa / solución |
|---|---|
| `ModuleNotFoundError: xformers` en DA3 | No instalar xformers: usar deps sin él (el código actual tiene fallback SDPA/SwiGLUFFN). Si algún import antiguo lo pide, actualizar repo o usar el monkey-patch del issue #11. |
| Conflicto `numpy>=2` vs `<2` | DA3/VGGT/Pi3/WorldMirror piden `numpy<2`; usar `venv-rocm` con numpy<2. El venv de MapAnything (numpy 2.5.5) queda aparte. |
| `pip install -r requirements.txt` intenta instalar torch CUDA/CPU | No correrlo completo: instalar deps filtrando `torch|torchvision|nvidia|triton` (usar `select-string -NotMatch` o instalar a mano). |
| OOM en 16 GB (Giant/Nested/VGGT 8 vistas/Pi3X) | Reducir vistas (4 o menos), `--no-amp` solo si hay inestabilidad fp16, cerrar otras apps; Giant/Nested/VGGT-Ω grandes → Colab A100. |
| Modelo HF gated (`401`/`403`) | Aceptar licencia en la página del modelo con tu cuenta y `huggingface-cli login`; verificar `HF_HOME` correcto. |
| Godot: `HTTP error result=...` / timeout | Revisar `spatial_endpoint_url` y token; el cliente corta a **90 s** (`_post_json`): mantener backend caliente (`min replicas=1`/`scaledown_window`) o incrementar timeout/reintentar; confirmar que el server responde GLB binario o `{glb_base64}`. |
| Godot LAN no conecta desde PICO | Usar IP LAN de la PC (`ipconfig`), `lan_server_url`/`spatial_endpoint_url` con `http://<ip>:puerto`; permitir puerto en Firewall de Windows (perfil privado); verificar cleartext HTTP en export Android o usar HTTPS (cloudflared/túnel local). |
| PICO on-device "NO SOPORTADO" / falta modelo | Verificar PICO OS ≥ 5.15.0, `pvr.app.secure_mr=1`, permiso cámara, que `depth_anything_v2_small.serialized.bin` esté en `/sdcard/Android/data/com.spatialworkspace.pico/files/models/` (usar `prepare_local_pico_models.ps1 -PushToPico`). |
| Docker QNN falla por espacio en C: | Mover Docker data-root a D: (Docker Desktop → Settings → Resources → Disk image location) o ejecutar con `-WorkDir D:\pico-models`; `securemr_tool:v0` ocupa ~6–8 GB. |
| `torch.cuda.available == False` en Colab | Runtime sin GPU: cambiar a L4/A100 (Colab Pro) o verificar cuota/unidades; A100 40 GB puede dar 503 temporal → probar L4 o High-RAM. |
| `RuntimeError: CUDA out of memory` en Pi4 | Usar `--max-frames 25` o `50`, `--stride`, resolución 512×288; no hay chunking interno. |
| `ModuleNotFoundError` en VGGT/DA3/Pi3/WorldMirror | Instalar el módulo faltante con `pip install <paquete>` sin tocar torch; WorldMirror requiere `--repo` a la raíz del repo para `src.*`. |

---

## 10. Checklist de ejecución (para tildar)

- [ ] `$env:HF_HOME="D:\hf-cache"` y carpetas D: creadas.
- [ ] Dataset `bench_v1` capturado (`capture_dataset.py`) + `scene_notes.txt` con medida real.
- [ ] Ola 1: MapAnything-Apache + MapAnything-NC (`run_mapanything.py`, 4 escenas).
- [ ] Ola 1: DA3-Small, Base, Large-1.1, Giant-1.1, Nested-1.1 (`run_da3.py`); DA3-Metric/Mono en `objeto_unico` + 1 vista.
- [ ] Ola 1: VGGT-1B (`run_vggt.py`); VGGT-1B-Commercial si se aprueba.
- [ ] Ola 1: VGGT-Ω (si se obtiene acceso; PC o Colab).
- [ ] Ola 1: Pi3, Pi3X (`run_pi3.py`).
- [ ] Ola 1: WorldMirror 1 (`run_worldmirror.py`).
- [ ] Ola 1: DA2 Small (opcional PC / preview PICO).
- [ ] Ola 2: Pi4 en Colab A100 (`requirements-cu126.txt`).
- [ ] Ola 2: WorldMirror 2.0 en Colab A100 (CUDA 12.8 + FA2 + gsplat).
- [ ] `bench_metrics.py --results-dir tools/model-bench/out/bench_v1` → revisar `_report/comparison.md`.
- [ ] Rúbrica visual 1–5 en `rubric.md` + medir escala métrica con la regla.
- [ ] Ola 3 streaming (opcional): video 10 s + DA3-Streaming/STream3R ventana/LingBot-Map SDPA.
- [ ] Ola 4 PICO: `prepare_local_pico_models.ps1 -Model depth -PushToPico`, probar Depth NPU en Sensor Lab; probar cada backend desde Godot cambiando `spatial_endpoint_url`.
- [ ] Opcional: `--gt-dir` con subset público/PICO SpatialML para AbsRel/ATE objetivos.
- [ ] Registrar decisión final (mejor modelo por licencia/calidad/velocidad) y borrar checkpoints no usados para liberar disco.

---

## 11. Fuentes y estado de verificación

- **Código y kit:** `tools/model-bench/` (creado en esta sesión; `bench_io.py`, `bench_metrics.py --self-test` y `capture_dataset.py --from-folder` probados con Python 3.12 + numpy/trimesh del venv de MapAnything; runners locales con sintaxis verificada con `py_compile`, pendientes de primera corrida real en cada modelo).
- **Venv MapAnything / GPU / cámara:** verificado en esta PC (`torch 2.13.0+rocm10.0.0`, RX 6800 XT, bf16 True; `tools/map-anything-camera/README.md` y [MAP-ANYTHING-CAMARA-USB-LOCAL.md](./MAP-ANYTHING-CAMARA-USB-LOCAL.md)).
- **Integración Godot/PICO/Cloud:** código del workspace `godot-spatial-workspace/scripts/spatial_ai/cloud_spatial_api_client.gd`, `room_mesh_exporter.gd`, `scripts/xr/pico_ondevice_ai_manager.gd`, `cloud-spatial-ai/colab_spatial_room_server.py`, `hf_endpoint_handler.py`, `prepare_local_pico_models.ps1`; hilos [PICO 4 Ultra Camera Access](t3-thread://v2/693400de-e053-41f7-bc07-d62f58223d67/4c137846-3bc1-42a2-a17c-8b035f067a05) y [Run MapAnything with USB Camera](t3-thread://v2/693400de-e053-41f7-bc07-d62f58223d67/32fdea5b-5233-4043-817b-626a3a01d26a).
- **Comandos/APIs de cada modelo:** READMEs y docs oficiales ya citados en [COMPARATIVA-MODELOS-3D-HF-2026.md](./COMPARATIVA-MODELOS-3D-HF-2026.md) (DA3, VGGT, VGGT-Ω, Pi3/Pi3X, Pi4, MASt3R/MUSt3R, CUT3R, Fast3R, HunyuanWorld-Mirror, HY-World-2.0, STream3R, LingBot-Map, etc.).
- **Plataformas cloud:** Azure Container Apps serverless GPU (`learn.microsoft.com/azure/container-apps/gpu-serverless-overview`), Foundry Managed Compute (`learn.microsoft.com/azure/foundry/concepts/managed-compute-overview`), Modal/RunPod/HF Endpoints/ZeroGPU, Colab Pro A100, AMD Developer Cloud (ver Parte II del doc comparativo).
- **Nota de honestidad:** los runners de DA3/VGGT/Pi3/WorldMirror se basan en las APIs públicas documentadas pero no se corrieron aún en esta máquina (primer paso pendiente); si algún import o clave de salida cambia en la versión instalada, ajustar el runner y anotarlo. Precios, regiones y cuotas cloud cambian: verificar antes de contratar.

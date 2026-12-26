# MapAnything local en esta PC + cámara USB

**Fecha:** 2026-12-19
**Repositorio investigado:** https://github.com/facebookresearch/map-anything
**Estado:** **funcionando** — entorno ROCm 10.0.0 instalado y verificado en la RX 6800 XT; pipeline cámara → 3D probado (CLI y visor web). Ver sección 8.

---

## 1. Resumen ejecutivo

- **MapAnything** es un modelo *feed-forward* de reconstrucción 3D métrica (1.23 B parámetros, pesos F32 de ~4.7 GB). A partir de **una o varias fotos** devuelve mapa de profundidad métrico, nube de puntos 3D, intrínsecos de cámara y poses de cámara.
- **No es tracking en tiempo real ni streaming**: se ejecuta una inferencia por captura. Con una webcam USB el flujo natural es *Capturar foto(s) → Reconstruir (esperar) → Visualizar*. Con 1 foto ya funciona (modo monocular métrico); con 4–8 fotos moviendo la cámara mejora la geometría (multi-vista, las poses se estiman solas).
- **Hardware de esta PC:**
  - CPU **AMD Ryzen 9 9900X** (12 núcleos / 24 hilos)
  - RAM **31.1 GB** — suficiente para CPU en fp32 (pesos 4.7 GB + activaciones)
  - GPU **AMD Radeon RX 6800 XT** conectada y OK (RDNA2, `gfx1030`, 16 GB VRAM). No hay GPU NVIDIA presente: la **RTX 3070** figura solo como dispositivo *fantasma* (`CM_PROB_PHANTOM`, no enumerada en PCI), aunque quedan restos de drivers/CUDA Toolkit (12.6/13.0/13.1) y `nvidia-smi` falla. La iGPU del 9900X (`AMD Radeon(TM) Graphics`) está en error `CM_PROB_FAILED_POST_START`.
  - Almacenamiento libre **~47.6 GB** en `C:`
  - SO: **Windows 11 24H2** (build 26100.9711; el registro aún muestra "Windows 10 Pro")
  - Driver **AMD Software Adrenalin 26.6.4**
  - Python 3.12 (`C:\Users\lucas\AppData\Local\Programs\Python\Python312`), `uv 0.12.0`, git, ffmpeg, OpenCV 5.1.0. **No hay conda**.
  - `torch` global: **2.13.0+cpu** (`torch.cuda.is_available() == False`).
- **Restos de intentos previos de ROCm en la máquina:**
  - HIP SDK legacy en `C:\Program Files\AMD\ROCm\7.1` → `hipInfo.exe` falla con `no ROCm-capable device is detected` (esa versión no enumera RDNA2 en Windows).
  - `C:\Users\lucas\rocm_venv` contiene `rocm_sdk_core 7.2.1` pero el `torch` instalado quedó siendo **2.13.0+cpu**. No conviene reutilizarlo; crear un venv limpio.
  - Variables globales `HIP_PATH` / `HIP_PATH_71` apuntando al SDK 7.1 (pueden interferir con los wheels nuevos de ROCm; en el venv nuevo conviene quitarlas para esa sesión).
- **Cámara (re-verificado):** **Logitech C922 Pro Stream Webcam** conectada por USB (`USB\VID_046D&PID_085C`, clase Image, estado OK, driver `usbvideo` instalado). OpenCV la abre con **`cv2.VideoCapture(4, cv2.CAP_DSHOW)`** y entrega imagen real en 640×480, 1280×720 y 1920×1080.
  - Ojo: los índices 0–3 son las webcams virtuales **NDI** (índice 0 devuelve negro; 1–3 tardan ~10 s en fallar por timeout de grabación). Conviene abrir directamente el índice 4 o buscar el primer índice con frame no negro evitando MSMF.
  - El permiso de cámara de Windows está en `Allow`. Por nombre (`"video=C922 Pro Stream Webcam"`) OpenCV 5.1 no abrió con DSHOW/MSMF/FFMPEG; usar índice numérico.
- **Ruta recomendada:**
  1. **GPU AMD nativa en Windows — IMPLEMENTADA Y VERIFICADA**: wheels ROCm **10.0.0** específicos `gfx1030` (`torch 2.13.0+rocm10.0.0`, `torchvision 0.28.0+rocm10.0.0`, `torchaudio 2.11.0.2+rocm10.0.0`, `amd-torch-device-gfx1030`) en un venv limpio. Es la misma generación ROCm 10.0.0 del TheRock SDK que ya usa `llama.cpp-omni` (`D:\rocm\gfx103X-10.0.0`), así que **funciona con el Adrenalin 26.6.4 y Windows 24H2 actuales, sin tocar drivers ni WSL**. Inferencia caliente ~1.8–1.9 s por vista, ~5.3–6.1 GB VRAM.
  2. **CPU como fallback** (código soporta CPU; con `use_amp=False` en fp32). No fue necesario instalarlo: la GPU funciona.
  3. **ROCm 10.2 + Adrenalin 26.11.2 / Windows 25H2**: ruta alternativa más nueva si en el futuro se quiere actualizar; no hizo falta.

---

## 2. Qué hace MapAnything y qué implica para la cámara

- Entrada: lista de imágenes RGB. Preprocesado por defecto: lado mayor 518 px (múltiplos de 14), normalización `dinov2`, redimensionado con `fixed_mapping`/otros modos (`mapanything.utils.image.load_images`).
- Salida por vista: `pts3d`, `pts3d_cam`, `depth_z`, `depth_along_ray`, `ray_directions`, `intrinsics`, `camera_poses` (OpenCV cam2world), `cam_trans`, `cam_quats`, `conf`, `mask`, `metric_scaling_factor`, `img_no_norm`.
- La API principal es `model.infer(views, memory_efficient_inference=True, minibatch_size=1, use_amp=True, amp_dtype="bf16", ...)`.
- No requiere calibración de la cámara (estima intrínsecos). Opcionalmente acepta `intrinsics`, `depth_z`, `camera_poses` para modo multi-modal.
- **No es un SLAM ni tracker temporal**: no hay estado entre llamadas; cada reconstrucción es independiente. Para la webcam:
  - **Modo A (MVP):** 1 snapshot → depth + nube de puntos + intrínsecos. No hace falta mover la cámara.
  - **Modo B (recomendado para mejor 3D):** capturar 4–8 fotos moviendo la cámara alrededor de la escena/objeto (con solapamiento > 60 %), con un botón o cada ~1.5–2 s; descartar frames borrosos (varianza del Laplaciano) o casi idénticos; pasar el conjunto a `load_images([...])` / `model.infer`.
  - **Modo C:** muestrear frames de vídeo; ojo con motion blur y frames redundantes.
- **Licencia:** `facebook/map-anything` es CC-BY-NC 4.0 (investigación). Para uso comercial usar `facebook/map-anything-apache` (Apache 2.0, misma API). Ambos pesan ~4.7 GB (`model.safetensors`).

### Rendimiento / memoria

- Pesos F32 = 4.7 GB. En la RX 6800 XT (16 GB) entran holgados con `memory_efficient_inference=True` y `minibatch_size=1`; con AMP se usará `bf16` si `torch.cuda.is_bf16_supported()` lo permite y si no `fp16` (el código lo resuelve solo en `get_amp_dtype`).
- Si hubiera OOM: bajar vistas, `minibatch_size=1`, o cargar pesos en media precisión.
- En ROCm, PyTorch expone la GPU por la API `torch.cuda.*` (`torch.version.hip` no es None), así que el código de MapAnything (`device="cuda"`) funciona sin cambios.
- **CPU:** el código elige `cpu` si no hay CUDA/MPS, pero con `use_amp=True` resolvería `fp16` en CPU; para CPU forzar `use_amp=False` (fp32) para evitar ops lentas/inestables. RAM necesaria ~8–15 GB (hay 31 GB). Rendimiento a medir con benchmark real.

---

## 3. Viabilidad GPU AMD (RX 6800 XT, gfx1030) en Windows

### 3.1 Estado actual de ROCm en Windows (diciembre 2026)

- ROCm 10.2 (estable) soporta **Windows 11 25H2** y **Adrenalin 26.11.2** en Radeon; en la matriz oficial aparecen `gfx1030` como **Radeon PRO W6800 / PRO V620** (RDNA2). La RX 6800 XT es el mismo `gfx1030`.
- El índice de AMD `https://stable.repo.amd.com/rocm/whl-next/` publica (verificado):
  - `torch==2.15.0+rocm10.2.0` (cp312 win_amd64), `torchvision==0.29.2+rocm10.2.0`, `torchaudio==2.11.1+rocm10.2.0`
  - específicos de arquitectura: `amd-torch-device-gfx1030==2.15.0+rocm10.2.0`, `amd-torchvision-device-gfx1030==0.29.2+rocm10.2.0`, `rocm-sdk-device-gfx1030==10.2.0`
  - también versiones 2.14/2.13 con rocm10.1/10.2.
- Guía oficial de instalación: https://rocm.docs.amd.com/projects/ai-ecosystem/en/latest/frameworks/pytorch/install.html
- `TheRock` (rama de desarrollo de ROCm) marca `gfx1030` RDNA2 en Windows como **Release Ready** (Build Passing + Sanity Tested), aunque la matriz de compatibilidad de ROCm 10.2 solo lista por nombre W6800/V620.

### 3.2 Requisitos antes de instalar

1. **Actualizar AMD Adrenalin a 26.11.2** (actual 26.6.4) — la matriz de ROCm 10.2 lo pide.
2. Idealmente **actualizar Windows a 11 25H2** (actual 24H2 build 26100). Puede funcionar en 24H2, pero no está validado oficialmente.
3. **No reutilizar** `rocm_venv` (tiene torch CPU) ni el HIP SDK 7.1 legacy. Los wheels de ROCm 10.2 traen su propio runtime.
4. En la sesión del venv nuevo, limpiar variables heredadas:
   ```powershell
   Remove-Item Env:HIP_PATH -ErrorAction SilentlyContinue
   Remove-Item Env:HIP_PATH_71 -ErrorAction SilentlyContinue
   ```
   (También se puede quitar `CUDA_HOME`; no afecta a ROCm pero evita confusión.)
5. La iGPU del 9900X aparece con error (`CM_PROB_FAILED_POST_START`), lo cual es bueno: evita el conflicto iGPU+dGPU que han reportado algunos usuarios de ROCm Windows. Si HIP enumera dos GPUs, usar `HIP_VISIBLE_DEVICES` para seleccionar la RX 6800 XT.

### 3.3 Instalación propuesta (venv limpio)

```powershell
git clone https://github.com/facebookresearch/map-anything.git C:\Users\lucas\map-anything
cd C:\Users\lucas\map-anything

uv venv --python 3.12 .venv-rocm
.\.venv-rocm\Scripts\Activate.ps1

# Quitar variables del SDK legacy en esta sesión
Remove-Item Env:HIP_PATH -ErrorAction SilentlyContinue
Remove-Item Env:HIP_PATH_71 -ErrorAction SilentlyContinue

# PyTorch + ROCm 10.2 para gfx1030 (índice oficial AMD)
python -m pip install --index-url https://stable.repo.amd.com/rocm/whl-next/ `
  "torch[device-gfx1030]==2.15.0+rocm10.2.0" `
  "torchvision[device-gfx1030]==0.29.2+rocm10.2.0" `
  "torchaudio==2.11.1+rocm10.2.0"

# Validar GPU ANTES de seguir
python -c "import torch; print(torch.__version__, torch.version.hip, torch.cuda.is_available(), torch.cuda.get_device_name(0) if torch.cuda.is_available() else None)"

# Instalar MapAnything (dependencias base; NO instalar [all] que trae modelos externos)
python -m pip install -e .
```

Si `torch[device-gfx1030]` no resolviera el extra, instalar los wheels explícitos:
`torch==2.15.0+rocm10.2.0`, `amd-torch-device-gfx1030==2.15.0+rocm10.2.0`, `torchvision==0.29.2+rocm10.2.0`, `amd-torchvision-device-gfx1030==0.29.2+rocm10.2.0`, `torchaudio==2.11.1+rocm10.2.0` + dependencias `rocm-sdk-*` que arrastren.

Notas:
- `pip install -e .` no fija versión de PyTorch; como ya está instalado el de ROCm, no lo reemplaza. Conviene verificar con `pip list | findstr torch` al terminar.
- No instalar `[colmap]`/`[all]`/`[gradio]` salvo que se necesiten.
- No es necesario `pre-commit install` en Windows.
- Primer `from_pretrained` descarga ~4.7 GB a `C:\Users\lucas\.cache\huggingface\hub`.

### 3.4 Riesgos GPU y mitigaciones

| Riesgo | Mitigación |
|---|---|
| Driver 26.6.4 < 26.11.2 | Actualizar Adrenalin primero; probar wheels rocm10.1/2.14 si 10.2 falla |
| Windows 24H2 vs 25H2 soportado | Probar igualmente; si falla, actualizar a 25H2 o usar CPU/WSL2 |
| RX 6800 XT no listada por nombre | Es `gfx1030` (mismo target que W6800/V620); usar wheels específicos `gfx1030` |
| Crashes hipBLASLt en RDNA2 (reportes comunidad) | Probar `TORCH_BLAS_PREFER_HIPBLASLT=0` en la sesión; o versión 2.14 |
| Conflicto con HIP SDK 7.1 / `rocm_venv` | Venv limpio + quitar `HIP_PATH` en la sesión |
| `hipInfo` del SDK 7.1 no ve la GPU | Irrelevante con los wheels nuevos; validar con `torch.cuda.is_available()` |

---

## 4. Fallback CPU (sin tocar drivers)

```powershell
git clone https://github.com/facebookresearch/map-anything.git C:\Users\lucas\map-anything
cd C:\Users\lucas\map-anything
uv venv --python 3.12 .venv-cpu
.\.venv-cpu\Scripts\Activate.ps1
python -m pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cpu
python -m pip install -e .
```

Inferencia en CPU (forzar fp32):

```python
import torch, time
from mapanything.models import MapAnything
from mapanything.utils.image import load_images

device = torch.device("cpu")
model = MapAnything.from_pretrained("facebook/map-anything-apache").to(device).eval()
views = load_images("captures/2026-12-19_120000")  # carpeta con 1..N jpg
t0 = time.time()
with torch.no_grad():
    preds = model.infer(
        views,
        memory_efficient_inference=True,
        minibatch_size=1,
        use_amp=False,          # CPU: fp32
        apply_mask=True,
        mask_edges=True,
    )
print("tiempo:", time.time() - t0)
```

Benchmark pendiente: medir 1 vista y 4 vistas en el 9900X para decidir si CPU alcanza como modo de uso normal o solo para pruebas.

---

## 5. Otras alternativas evaluadas

| Opción | Veredicto |
|---|---|
| **HF Space online** (huggingface.co/spaces/facebook/map-anything) | Ideal para probar el modelo hoy con una foto; no usa la webcam local |
| **ROCm 10.2 Windows + gfx1030** | **Recomendada** tras actualizar Adrenalin; validar empíricamente |
| **CPU (9900X)** | Fallback seguro e inmediato; lento |
| **WSL2 + ROCm** | ROCm 10.x añadió soporte WSL2 técnico-preview vía TheRock; alternativa si nativo falla, más moving parts (drivers/GPU paravirtual) |
| **Linux nativo / dual boot** | `gfx1030` con ROCm Linux es *Release Ready*; la vía más estable para GPU si se puede dual-boot |
| **ZLUDA (CUDA sobre AMD Windows)** | Inestable con PyTorch; no recomendado como primera opción |
| **torch-directml** | Atado a PyTorch antiguo (2.3.x) y conjunto limitado de ops; no recomendado para este transformer |
| **Nube GPU (RunPod/Colab/LAN)** | Opción si se necesita rendimiento sin tocar hardware; el sidecar ya acepta `SPATIAL_3D_UPSTREAM_URL` |

---

## 6. Pipeline con cámara USB

### 6.1 Estado actual de la cámara (medido)

- Detectada: **Logitech C922 Pro Stream Webcam** (`USB\VID_046D&PID_085C&MI_00`), clase Image, estado OK.
- OpenCV 5.1 con backend `CAP_DSHOW`:
  - **índice 4 = C922** → imagen real; soporta 640×480, 1280×720 y 1920×1080 (probado).
  - índice 0 = NDI virtual (frame casi negro); índices 1–3 = NDI virtuales (tardan ~10 s y fallan); índices 5–7 no abren.
  - Abrir por nombre (`"video=C922 Pro Stream Webcam"`) no funcionó con DSHOW/MSMF/FFMPEG; usar el índice (4) o autodetectar.
- Recomendación: fijar `--camera 4` por defecto en esta máquina y, si se quiere autodetectar, probar índices saltando los NDI o validar que el frame no sea negro con timeout corto (MSMF puede colgarse ~10 s por índice).

```python
import cv2, numpy as np
# En esta máquina: índice 4, backend DSHOW
cap = cv2.VideoCapture(4, cv2.CAP_DSHOW)
cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
for _ in range(15):  # descartar frames iniciales (autoexposición)
    cap.grab()
ok, frame = cap.read()
cap.release()
print(ok, None if frame is None else frame.shape, 0 if frame is None else round(float(frame.std()), 1))
```

### 6.2 Captura recomendada

```python
# tools/map-anything-camera/capture.py (boceto)
import argparse, time, pathlib, cv2

def open_camera(index: int, width: int = 1280, height: int = 720):
    cap = cv2.VideoCapture(index, cv2.CAP_DSHOW)
    if not cap.isOpened():
        raise SystemExit(f"No se pudo abrir cámara {index}")
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
    for _ in range(15):          # descartar frames iniciales (autoexposición)
        cap.read()
        time.sleep(0.03)
    return cap

def read_clean(cap):
    for _ in range(3):
        cap.grab()
    ok, frame = cap.read()
    if not ok:
        raise RuntimeError("frame fallido")
    return frame

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--camera", type=int, default=4)  # C922 en esta PC
    ap.add_argument("--views", type=int, default=1, help="1 = snapshot; 4-8 = multi-vista")
    ap.add_argument("--interval", type=float, default=1.5)
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    out = pathlib.Path(args.out or (pathlib.Path("captures") / time.strftime("%Y%m%d_%H%M%S")))
    out.mkdir(parents=True, exist_ok=True)
    cap = open_camera(args.camera)
    try:
        for i in range(args.views):
            frame = read_clean(cap)
            cv2.imwrite(str(out / f"view_{i:02d}.jpg"), frame, [cv2.IMWRITE_JPEG_QUALITY, 95])
            print("guardado", out / f"view_{i:02d}.jpg")
            if i + 1 < args.views:
                time.sleep(args.interval)
    finally:
        cap.release()

if __name__ == "__main__":
    main()
```

Recomendaciones de captura:
- Resolución 1280×720 es suficiente (el modelo reescala a ~518 px de lado mayor).
- Buena iluminación, poco movimiento, evitar superficies sin textura o cristales.
- Multi-vista: mover la cámara lateralmente/alrededor con solapamiento; no solo rotar en el sitio.
- Descartar frames con `cv2.Laplacian(gray, cv2.CV_64F).var()` bajo (borrosos) y comparar histogramas/SSIM para no repetir vistas.

### 6.3 Reconstrucción y exportación

Opción simple con el demo existente (sin escribir código):

```powershell
python scripts\demo_images_only_inference.py `
  --image_folder captures\2026-12-19_120000 `
  --apache `
  --save_glb --output_path captures\2026-12-19_120000\scene.glb
```

Opción programática (recomendada para integrar en el workspace):

```python
import json, time, numpy as np, torch
from mapanything.models import MapAnything
from mapanything.utils.image import load_images
from mapanything.utils.viz import predictions_to_glb

device = "cuda" if torch.cuda.is_available() else "cpu"
model = MapAnything.from_pretrained("facebook/map-anything-apache").to(device).eval()

views = load_images("captures/2026-12-19_120000")
t0 = time.time()
preds = model.infer(
    views,
    memory_efficient_inference=True,
    minibatch_size=1,
    use_amp=(device == "cuda"),      # en CPU usar False
    amp_dtype="bf16",
    apply_mask=True,
    mask_edges=True,
)
print("inferencia:", time.time() - t0, "s para", len(preds), "vistas")

world_points, images, masks, meta = [], [], [], []
for i, p in enumerate(preds):
    pts = p["pts3d"][0].detach().cpu().numpy()
    img = p["img_no_norm"][0].detach().cpu().numpy()
    mask = p["mask"][0].squeeze(-1).detach().cpu().numpy().astype(bool)
    world_points.append(pts); images.append(img); masks.append(mask)
    meta.append({
        "view": i,
        "intrinsics": p["intrinsics"][0].detach().cpu().numpy().tolist(),
        "camera_pose": p["camera_poses"][0].detach().cpu().numpy().tolist(),
        "metric_scaling_factor": float(p["metric_scaling_factor"][0].detach().cpu()),
        "depth_min_m": float(p["depth_z"][0][mask].min().detach().cpu()) if mask.any() else None,
        "depth_max_m": float(p["depth_z"][0][mask].max().detach().cpu()) if mask.any() else None,
    })

# GLB (puntos coloreados + imágenes como textura/malla)
glb = predictions_to_glb({
    "world_points": np.stack(world_points),
    "images": np.stack(images),
    "final_masks": np.stack(masks),
}, as_mesh=True)
glb.export("captures/2026-12-19_120000/scene.glb")
with open("captures/2026-12-19_120000/meta.json", "w") as f:
    json.dump(meta, f, indent=2)
```

### 6.4 Integración con `spatial-workspace`

- El sidecar existente (`tools/spatial-ai-sidecar/server.py`, puerto 8765) ya reenvía `POST /v1/reconstruct` y `POST /v1/spatiallm` a `SPATIAL_3D_UPSTREAM_URL`.
- Encaje natural: crear `tools/map-anything-camera/` con:
  - `capture.py` (snapshot / multi-vista desde la webcam USB),
  - `service.py` (carga el modelo una vez, mantiene GPU caliente, endpoints `GET /v1/camera/snapshot`, `POST /v1/reconstruct`),
  - devuelve `scene.glb` (URL/base64) + `meta.json` (poses, intrínsecos, rango de profundidad) al frontend Three.js / al sidecar.
- Visualización:
  - Rápida para depurar: Rerun (`--viz`) o abrir el `.glb` en https://gltf-viewer.donmccurdy.com/ o Blender.
  - En el workspace: añadir `GLTFLoader` de three.js (hoy no hay referencias a `.glb`/`GLTFLoader` en `src/`) y mostrar la escena en un panel/modal, o usar el overlay de Spatial Lab.
- Licencia: si el workspace se comercializa, fijar `facebook/map-anything-apache`.

---

## 7. Plan de ejecución propuesto

1. **Cámara ya verificada:** C922 en índice 4 con `CAP_DSHOW` (1280×720 OK).
2. **Decidir ruta de cómputo:**
   - Ruta A (recomendada): actualizar Adrenalin a 26.11.2 (± Windows 25H2) e instalar venv ROCm gfx1030; validar `torch.cuda.is_available()` y un `infer()` de 1 foto midiendo tiempo/VRAM.
   - Ruta B (inmediata): venv CPU; medir 1 vista y 4 vistas. Sirve de línea base y de plan B.
3. Crear `capture.py` + `infer_camera.py` + `service.py` en `tools/map-anything-camera/` (o extender el sidecar).
4. Prueba end-to-end: captura 1 foto → GLB + meta; luego 4–8 vistas.
5. Integrar visor GLB en el frontend y, si se quiere, exponer `/v1/reconstruct` al sidecar (`SPATIAL_3D_UPSTREAM_URL=http://127.0.0.1:8766`).

## 8. Implementación ejecutada y verificada (2026-12-19)

Se replicó el enfoque nativo Windows ROCm/HIP del PR #108 de `llama.cpp-omni`
(TheRock 10.0.0 `gfx103X` + RX 6800 XT, sin WSL), esta vez para PyTorch/MapAnything.

### 8.1 Entorno instalado

| Ítem | Valor |
|---|---|
| Repo | `C:\Users\lucas\map-anything` (clon de `facebookresearch/map-anything`) |
| Venv | `C:\Users\lucas\map-anything\.venv` (Python 3.12.13) |
| PyTorch | `2.13.0+rocm10.0.0`, HIP `7.15.26333` |
| torchvision / torchaudio | `0.28.0+rocm10.0.0` / `2.11.0.2+rocm10.0.0` |
| Device kernels | `amd-torch-device-gfx1030 2.13.0+rocm10.0.0`, `amd-torchvision-device-gfx1030 0.28.0+rocm10.0.0` |
| Runtime ROCm | wheels `rocm-sdk-core/libraries/device-gfx1030 10.0.0` dentro del venv |
| Modelo | `facebook/map-anything` (~4.7 GB) en caché HF (`C:\Users\lucas\.cache\huggingface`) |
| Driver / SO | Adrenalin 26.6.4 / Windows 11 24H2 (sin cambios) |

Comando de instalación usado:

```powershell
uv venv --python 3.12 --seed C:\Users\lucas\map-anything\.venv
cd C:\Users\lucas\map-anything
.\.venv\Scripts\python.exe -m pip install --index-url https://stable.repo.amd.com/rocm/whl-next/ --extra-index-url https://pypi.org/simple `
  "torch[device-gfx1030]==2.13.0+rocm10.0.0" `
  "torchvision[device-gfx1030]==0.28.0+rocm10.0.0" `
  "torchaudio==2.11.0.2+rocm10.0.0"
.\.venv\Scripts\python.exe -m pip install -e .
```

Validación GPU:
`torch.cuda.is_available() == True`, `AMD Radeon RX 6800 XT`, `bf16_supported == True`,
capability `(10, 3)`, ~17 GB reportados libres; matmul fp16/bf16/fp32, `Conv2d` y
`scaled_dot_product_attention` OK. Advertencia esperada y no bloqueante:
`MIOpen: Warning ... CK grouped conv library not found for device gfx1030`.

### 8.2 Rendimiento medido (RX 6800 XT, autocast bf16, `memory_efficient_inference=True`, `minibatch_size=1`)

- Carga del modelo: ~14–21 s en caliente (~54 s la primera vez, incluyendo caché de `dinov2_vitg14` de torch hub).
- Inferencia 1 vista (518×294): **~1.8–1.9 s** en caliente (12 s la primera vez por inicialización de kernels ROCm/MIOpen).
- Inferencia 3 vistas: **~3.4 s**.
- VRAM pico: **~5.3–6.1 GB** (entra cómodo en 16 GB).
- Request HTTP completo (1 vista: decode base64 + inferencia + export GLB/PLY/meta): ~4.3 s.

### 8.3 Herramientas creadas

En `tools/map-anything-camera/`:

- `reconstruct.py` — captura 1..N fotos de la C922 (índice 4, `CAP_DSHOW`) o usa `--image-folder`, corre MapAnything y exporta `scene.glb`, `pointcloud.ply`, `depth_XX.png`, `meta.json`.
- `run.cmd` — wrapper que invoca el script con el venv de `C:\Users\lucas\map-anything\.venv`.
- `serve.py` — servidor local (puerto 8766) que mantiene el modelo cargado; sirve un visor web con preview de cámara (`getUserMedia`), captura multi-vista, botón de reconstrucción y visor three.js (GLTFLoader + OrbitControls) usando `node_modules/three` del workspace. Endpoints `/health`, `POST /reconstruct`, `/files/...`.
- `serve.cmd` — wrapper del servidor.
- `README.md` — instrucciones y notas.
- `tools/map-anything-camera/out/` agregado a `.gitignore` (capturas y modelos generados).

Pruebas end-to-end realizadas con la C922 real:
- CLI 1 vista (`out/test2`): ok, 1.76 s, depth mediana 2.58 m, máscara válida 95.7 %, GLB 5.8 MB / PLY 2.3 MB.
- CLI 3 vistas (`out/test_multiview`): ok, 3.37 s, GLB 17 MB / PLY 6.9 MB.
- Servidor: `/health` ok, `/reconstruct` con JPEG base64 ok (1.87 s, VRAM 5.34 GB), `/files/.../scene.glb` y `/meta.json` servidos correctamente; JS del visor validado con `node --check`.

### 8.4 Mapeo en vivo de la habitación (agregado y verificado)

Se agregó modo `/live` en `serve.py` (y botón “Mapeo en vivo” en la página principal):

- **Estrategia incremental**: keyframes disparados por cambio visual (diff de gris 64×36 ≥ 6.5, nitidez Laplaciano ≥ 18). Keyframe 0 con inferencia monocular (~1.9–2 s) y keyframes siguientes con MapAnything de 2 vistas `[anterior, actual]` (~3.4–3.7 s caliente) para obtener la pose relativa; se encadena la pose global y se acumulan puntos con voxel 4 cm (tope 900k). Trayectoria de cámaras en naranja/rojo.
- **Refinar mapa**: MapAnything multi-vista sobre hasta 8 keyframes equiespaciados → GLB/PLY globalmente consistente (4 vistas: 13.6 s, GLB 23 MB).
- **Exportar**: `live_map.ply` + `live_meta.json`; **Reiniciar**: limpia sesión y visor.
- **Prueba automatica** (frames simulados por warps de la foto de la habitación, porque la cámara física no se puede mover desde el agente): 4 keyframes aceptados, 1 duplicado rechazado (`sin_cambio`), 32.855 puntos voxelizados, poses relativas 0.03–0.12 m, export PLY (526 KB) y refine (GLB 23 MB) servidos OK. Endpoints: `GET /live`, `POST /live/frame`, `/live/reset`, `/live/export`, `/live/refine`; JS de ambos visores validado con `node --check`.
- **Límites honestos**: no es 30 fps de inferencia; el mapa se actualiza cada ~2–4 s por keyframe. El encadenamiento par-a-par acumula deriva; sin loop closure. Para un cuarto completo conviene 15–30 keyframes lentos con solapamiento y luego “Refinar mapa”.
- **Nota operativa**: el servidor que estaba corriendo en el puerto 8766 era la versión previa; hay que reiniciar `serve.cmd` (Ctrl+C y volver a ejecutarlo) para cargar `/live`.

### 8.5 Reconstrucción con la cámara en movimiento (mejora)

Para que el recorrido funcione aunque la cámara no se detenga mientras la GPU infiere:

- Captura en el navegador cada ~240 ms hacia un buffer (`pendingFrames`, ~8 s) independiente del envío.
- El envío elige el frame **más antiguo** del buffer que supera el umbral de movimiento respecto del último keyframe aceptado (con margen 0.9× por compresión JPEG), logrando keyframes equiespaciados por distancia recorrida aunque cada inferencia tarde ~3.5 s.
- Slider “Distancia entre keyframes” (4–14, default 6.5) + `POST /live/config` para ajustar la densidad; botón “Finalizar y reconstruir recorrido” para el mapa multi-vista global.
- Verificado en puerto 8767: `POST /live/config` (7.5), reset conserva umbral, keyframe 0 (+8.388 pts, 2.2 s), duplicado rechazado, export PLY OK; JS de ambos visores válido con `node --check`.

## 9. Fuentes

- Repo y README: https://github.com/facebookresearch/map-anything
- Modelos HF: https://huggingface.co/facebook/map-anything (CC-BY-NC 4.0), https://huggingface.co/facebook/map-anything-apache (Apache 2.0)
- Guía PyTorch ROCm: https://rocm.docs.amd.com/projects/ai-ecosystem/en/latest/frameworks/pytorch/install.html
- Matriz de compatibilidad ROCm 10.2: https://rocm.docs.amd.com/en/latest/compatibility/compatibility-matrix.html
- TheRock GPUs soportadas: https://github.com/ROCm/TheRock/blob/main/SUPPORTED_GPUS.md
- Índice wheels AMD: https://stable.repo.amd.com/rocm/whl-next/
- Issue ROCm Windows/RDNA2: https://github.com/ROCm/legacy-rocm-build/issues/5871

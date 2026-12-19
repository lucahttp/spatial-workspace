# Alternativas open-weight a MapAnything en Hugging Face — verificación (dic. 2026)

**Fecha:** 2026-12-19
**Actualización:** comparativa profunda con todos los modelos, benchmarks unificados (SpatialBench), VRAM/velocidad y faltantes → [COMPARATIVA-MODELOS-3D-HF-2026.md](./COMPARATIVA-MODELOS-3D-HF-2026.md)
**Contexto:** complemento de [MAP-ANYTHING-CAMARA-USB-LOCAL.md](./MAP-ANYTHING-CAMARA-USB-LOCAL.md) para el equipo real:
- CPU **Ryzen 9 9900X**, **31 GB RAM**
- GPU **AMD Radeon RX 6800 XT** (RDNA2 `gfx1030`, 16 GB VRAM, sin CUDA)
- Windows 11 24H2, driver Adrenalin 26.6.4 → se planea ROCm 10.2 Windows (`gfx1030`)
- Cámara **Logitech C922 Pro Stream** (índice OpenCV 4, `CAP_DSHOW`)
- Objetivo: captura USB → reconstrucción 3D → GLB para `spatial-workspace`

> Metodología: se verificaron los model cards de Hugging Face (API de HF: `safetensors.parameters` y `license`), los README oficiales de GitHub y las dependencias reales de cada repo. Todo lo que sigue está chequeado contra esas fuentes (enlaces al final), no contra resúmenes de terceros.

---

## 1. Veredicto rápido del texto pegado

La lista de modelos es **mayormente correcta** (existen todos y son los nombres reales), pero tiene **varios errores de números y licencias**, y **omite lo más útil justamente para esta PC**:

| Punto del texto pegado | Estado | Corrección verificada |
|---|---|---|
| DA3: "34M–1.36B parámetros" | ⚠️ Parcial | **DA3-Small = 34.3 M** ✅, pero **DA3-Base = 135 M**, **DA3-Large-1.1 = 411 M**, **DA3-Giant-1.1 = 1.15 B** y **DA3Nested-Giant-Large-1.1 ≈ 1.4–1.69 B**. **1.36 B es Pi3X**, no DA3. |
| DA3: "Apache-2.0 en Small y Base" | ✅ | Correcto. Small/Base y también **DA3METRIC-LARGE** y **DA3MONO-LARGE** son Apache 2.0. **Giant/Large/Nested son CC BY-NC 4.0**. Ojo: el card de `DA3-LARGE-1.1` en HF dice `apache-2.0` por error de metadata, pero la tabla del README oficial dice CC BY-NC 4.0 → tratarlo como **no comercial** hasta que lo aclaren. |
| DA3: solo "Relative" (sin escala métrica) | ❌ Incompleto | DA3 tiene **DA3METRIC-LARGE** (Apache 2.0) y la serie **DA3Nested** que da profundidad en metros. Además existe **DA3-Streaming** (ventana deslizante para video largo, pensado para <12 GB VRAM) y CLI de video (`da3 video`). |
| DA3: "acepta poses e intrínsecos opcionales" | ✅ | Correcto (`use_ray_pose` para pose vía ray head). |
| VGGT: 1.26 B params | ✅ | 1,256,537,516 params F32 (~5.0 GB). |
| VGGT: "checkpoint comercial disponible" | ✅ | Correcto pero con matiz: `facebook/VGGT-1B` es **CC BY-NC 4.0**; el comercial es un checkpoint aparte, **`facebook/VGGT-1B-Commercial`**, con formulario de solicitud (aprobación automática tipo Llama) y licencia "VGGT License v1" (excluye uso militar). Rinde prácticamente igual. |
| VGGT-Ω: "1B, DINOv3, escenas dinámicas, mejor pose" | ✅ | Correcto, pero **la licencia es FAIR Noncommercial Research License** (¡no comercial!) y el repo HF está **gated** (hay que pedir acceso). Se liberó en mayo 2026; checkpoints 1B-512 (recomendado) y 1B-416-Reproduction (sep. 2026). |
| π³: 959 M | ✅ | 958.7 M (`yyfz233/Pi3`). Ojo con la licencia: el card de HF declara `bsd-2-clause`, pero el README oficial aclara que es **código BSD-3-Clause, pesos CC BY-NC 4.0** (solo investigación). |
| π³: "image-only, reference-free" | ✅ pero desactualizado | Cierto para π³ original; el sucesor práctico es **Pi3X** (dic. 2025, **1.36 B**, CC BY-NC 4.0): nube más suave, confianza mejor, **acepta poses/intrínsecos/profundidad opcionales** y escala métrica aproximada. Y en nov. 2026 salió **Pi4** (0.5 B, geometría+motion 4D, CC BY-NC 4.0 código y pesos), pero exige **Linux + NVIDIA BF16 + Triton/FlexGEMM** → no sirve en esta PC AMD/Windows. |
| MASt3R: 689 M, CC BY-NC-SA, "imagen-only" | ⚠️ Parcial | 688.6 M ✅, licencia código CC BY-NC-SA 4.0 ✅ (además los checkpoints arrastran restricciones de datasets, p. ej. Map-free). Sí existe checkpoint **`..._metric`** (regresión métrica). Pero es **por pares** (la reconstrucción multi-vista es MASt3R-SfM con alineación global, lenta); no es un modelo "single-shot" como MapAnything. |
| "MASt3R & MUSt3R ... 689M" | ❌ | Son modelos distintos. **MUSt3R** (CVPR 2025) es multi-vista con memoria, arquitectura ViT-L/B, y licencia propia **MUSt3R Non-Commercial**. Lo interesante para acá: trae demo de **SLAM online con webcam** (`slam.py --input cam:0`). |
| CUT3R: 803 M, streaming, "metric scale Yes" | ⚠️ Parcial | 803 M y CC BY-NC-SA 4.0 ✅; es stateful/online (streaming) ✅. Pero los **pesos se distribuyen por Google Drive**, no en HF oficial, y la escala métrica **no es garantía**: aprende escala de datos anotados y las evaluaciones se hacen con alineación **Sim(3)** (no confiable como métrico). |
| Fast3R: "Meta/Michigan, 1000+ views" | ⚠️ Parcial | Correcto el origen, pero el checkpoint HF `jedyang97/Fast3R_ViT_Large_512` tiene **647.6 M params** (ViT-L, no ~1 B). Licencia **FAIR NC**. Pensado para secuencias muy largas con mucho cómputo; el demo tiene problemas conocidos en Windows (issue #28). |
| "MapAnything envuelve a VGGT, DUSt3R, MASt3R, MUSt3R, π³ y DA3" | ✅ | Correcto y más: la v1.1.4 suma **VGGT-Omega, Pi3X, Pow3R (y Pow3R+BA), MoGe, AnyCalib y DA3Nested** vía `init_model_from_config(...)` / `model_factory`. **No** incluye CUT3R, Fast3R ni Pi4. |
| Faltantes relevantes | — | **HunyuanWorld-Mirror (Tencent, ICML 2026)**: 1.26 B, hace lo mismo que MapAnything (entradas opcionales de pose/intrínsecos/profundidad + nubes, normales, cámaras, 3DGS), licencia comunitaria Tencent con restricción UE; y **WorldMirror 2.0** dentro de `tencent/HY-World-2.0`. También **Depth Anything V2 Small ONNX** (`onnx-community/depth-anything-v2-small`, Apache 2.0) corre en el navegador vía Transformers.js/WebGPU para profundidad monocular en tiempo real sin sidecar. |

---

## 2. Tabla verificada (datos reales a dic. 2026)

| Modelo | Repo HF verificado | Params (números HF) | Licencia verificada | Escala métrica | Inputs geom. opcionales | Streaming / video | Corre en AMD ROCm Windows |
|---|---|---|---|---|---|---|---|
| **MapAnything** | `facebook/map-anything` (NC) / `facebook/map-anything-apache` (Apache 2.0) | 1.228 B (F32 ~4.9 GB) | CC BY-NC 4.0 / Apache 2.0 | **Sí, nativa** (factor de escala métrica) | **Sí**: intrínsecos/rayos, profundidad z, poses | No (inferencia por lote; `memory_efficient_inference` para muchas vistas) | **Sí** (PyTorch puro; probado el plan ROCm 10.2 `gfx1030`) |
| **DA3-Small** | `depth-anything/DA3-SMALL` | **34.3 M** (137 MB F32) | **Apache 2.0** | Relativa (usar con DA3Metric/Nested para metros) | Poses/intrínsecos (condicionado) | Sliding window (DA3-Streaming) / CLI `da3 video` | **Sí** (mejor candidato; xformers no obligatorio en código actual) |
| **DA3-Base** | `depth-anything/DA3-BASE` | **135.4 M** (542 MB F32) | **Apache 2.0** | Relativa | Ídem | Ídem | **Sí** |
| **DA3-Large-1.1** | `depth-anything/DA3-LARGE-1.1` | **410.9 M** (1.64 GB F32) | README: **CC BY-NC 4.0** (card HF mal etiquetado Apache-2.0) | Relativa | Ídem | Ídem | Sí (xformers con fallback) |
| **DA3-Giant-1.1 / Nested** | `depth-anything/DA3-GIANT-1.1`, `DA3NESTED-GIANT-LARGE-1.1` | 1.15 B / ~1.69 B (6.76 GB F32) | **CC BY-NC 4.0** | **Nested = métrica** | Ídem | DA3-Streaming (chunk 30 ≈ 11.5 GB en KITTI; ~19 GB en TUM) | Sí, con cuidado de VRAM en 16 GB |
| **DA3Metric-Large** | `depth-anything/DA3METRIC-LARGE` | **334.2 M** (1.34 GB F32) | **Apache 2.0** | **Sí, monocular métrica** | — | — | Sí |
| **VGGT-1B** | `facebook/VGGT-1B` | **1.256 B** (5.0 GB F32) | **CC BY-NC 4.0** | No nativa (relativa) | No (solo imágenes) | No (lote; fix may-2026 permite 2–3× más frames con la misma VRAM) | **Sí** (solo torch/torchvision/einops/safetensors, sin flash-attn obligatorio) |
| **VGGT-1B-Commercial** | `facebook/VGGT-1B-Commercial` | ~1.26 B | **VGGT License v1** (comercial, gated, excluye uso militar) | No nativa | No | No | Sí |
| **VGGT-Omega** | `facebook/VGGT-Omega` (gated) | 1 B | **FAIR Noncommercial Research License** | No nativa | No (solo imágenes; escenas dinámicas) | No | Sí (torch; el extra de MapAnything pide `numpy<2`) |
| **π³ (Pi3)** | `yyfz233/Pi3` | **958.7 M** (3.83 GB F32) | Código BSD-3; **pesos CC BY-NC 4.0** (card HF dice bsd-2-clause: incorrecto) | No (pointmaps scale-invariant, poses afines) | No | No | Sí (torch puro; `requirements.txt` mínimo) |
| **Pi3X** | `yyfz233/Pi3X` | **1.36 B** (5.44 GB F32) | **CC BY-NC 4.0** | Aproximada | **Sí** (pose, intrínsecos, profundidad) | No | Sí |
| **Pi4** | `yyfz233/Pi4` | **498.9 M** (2.0 GB F32) | **CC BY-NC 4.0** (código y pesos) | Sí nativa (escala del modelo) | No | Video/track 4D | **No práctico**: requiere Linux + NVIDIA BF16 + Triton + FlexGEMM |
| **MASt3R** | `naver/MASt3R_ViTLarge_BaseDecoder_512_catmlpdpt_metric` | **688.6 M** (2.75 GB F32) | Código **CC BY-NC-SA 4.0** (+ restricciones de datasets) | Checkpoint `_metric` sí (regresión métrica) | No | Por pares + SfM/global alignment | Posible (torch + xformers opcional + curope CUDA opcional → fallback lento) |
| **MUSt3R** | Pesos en `download.europe.naverlabs.com` (wrapper en MapAnything) | **423.4 M** (SpatialBench) | **MUSt3R Non-Commercial License** | Relativa | No | Memoria multi-vista + **SLAM webcam online** | Posible (sin curope CUDA usa RoPE PyTorch lento; demo `slam.py` pensado para cámara V4L2/Linux) |
| **CUT3R** | Pesos por Google Drive (no HF oficial) | ~803 M | **CC BY-NC-SA 4.0** | Parcial / vía datos anotados (eval con Sim(3)) | No | **Sí, estado recurrente online** | Posible (torch + xformers opcional + curope opcional) |
| **Fast3R** | `jedyang97/Fast3R_ViT_Large_512` | **647.6 M** (2.59 GB F32) | **FAIR NC Research License** | No | No | Lote masivo (1000+ vistas, mucha VRAM) | Posible con `attn_implementation=pytorch_auto`; demo con issues en Windows |
| **HunyuanWorld-Mirror** | `tencent/HunyuanWorld-Mirror` | **1.263 B** (5.05 GB F32) | **Tencent HunyuanWorld-Mirror Community License** (revisar términos; gated UE) | Relativa | **Sí**: pose, prof., intrínsecos (any-prior prompting) | Lote / video | Posible (torch; recomendado CUDA 12.4, sin gsplat opcional) |
| **Depth Anything V2 Small (ONNX)** | `onnx-community/depth-anything-v2-small` | ~25 M | **Apache 2.0** | Relativa | — | **Tiempo real en navegador** (Transformers.js / WebGPU) | N/A (corre en el cliente WebXR) |

> Notas:
> - "Params F32" es lo que reporta la API de HF para `safetensors`; el tamaño real en disco puede variar si el repo pesa en fp16/bf16.
> - Licencias: para uso comercial del workspace, las opciones limpias son **MapAnything-Apache**, **DA3-Small/Base/Metric/Mono (Apache 2.0)**, **VGGT-1B-Commercial** (gated) y **Depth Anything V2 ONNX (Apache 2.0)**. Todo lo demás de la lista es investigación/no comercial (o licencia Tencent a revisar).

---

## 3. Lo que importa para *esta* PC (RX 6800 XT + Windows + webcam USB)

### 3.1 Compatibilidad real con AMD/ROCm (no CUDA)

- **PyTorch puro, sin kernels CUDA propietarios**: MapAnything, **VGGT-1B / VGGT-Omega**, **DA3-Small/Base/Large/Giant**, **Pi3 / Pi3X**, HunyuanWorld-Mirror. En ROCm, PyTorch expone la GPU como `torch.cuda.*`, así que el código `device="cuda"` funciona tal cual.
- **`xformers` es el único roce de DA3 en AMD/Windows**: el `requirements.txt` lo exige, pero el código actual **ya tiene fallback** a `F.scaled_dot_product_attention` y a `SwiGLUFFN` cuando `xformers` no está instalado (`swiglu_ffn.py` y `attention.py`). El monkey-patch del issue #11 era para una versión anterior / GPUs sin kernels de atención. Práctico: instalar dependencias **salteando `xformers`** (no hace falta falsearlo si el paquete importa sin él; si `pip install -e .` intenta resolverlo, usar `--no-deps` + lista de dependencias reales). `gsplat` solo hace falta para el head gaussiano (no para nube/GLB).
- **Evitar `pow3r`/`anycalib`/`gsplat` y extras `[all]`** de MapAnything: el wrapper externo en Windows suma paquetes frágiles; correr el modelo elegido **directo desde su repo** es más simple.
- **Pi4 (4D)** queda descartado en esta máquina: pide NVIDIA BF16 + Triton + FlexGEMM en Linux.
- **MASt3R/MUSt3R/CUT3R**: funcionan en principio, pero la extensión `curope` de RoPE es CUDA (sin compilarla usan una implementación PyTorch notablemente más lenta) y `xformers` es opcional.

### 3.2 Ranking práctico para "webcam USB → 3D"

1. **DA3-Small / DA3-Base (Apache 2.0, 34 M / 135 M)** — *mejor primera opción hoy*.
   - Pesos de 137 MB / 542 MB: descargan en segundos, entran en VRAM de sobra (incluso en CPU el Small es usable; en un GTX 1060 el Base hacía ~2 FPS a 1024×576, acá hay mucho más margen).
   - Da profundidad consistente, nube de puntos, poses e intrínsecos; exporta GLB; tiene CLI de video; licencia comercial limpia.
   - Para **metros**: usar **DA3Metric-Large** (Apache 2.0, monocular métrico) o **DA3Nested-Giant-Large-1.1** (CC BY-NC, métrico end-to-end) como modelo de escala.
   - **Streaming**: DA3-Streaming (sliding window + loop closure). En 16 GB conviene chunk chico (30) y resolución reducida; el benchmark reporta ~11.5 GB (chunk 30, KITTI 504×154). El benchmark completo lo corrió en A100 (~8.5 FPS); en la RX 6800 XT esperar bastante menos.
2. **VGGT-1B (CC BY-NC; comercial: `VGGT-1B-Commercial` gated)** — *mejor segunda opinión de calidad*.
   - 1.26 B, dependencias mínimas (sin flash-attn), el fix de memoria de mayo 2026 suma 2–3× frames con la misma VRAM.
   - Muy bueno en 1–8 vistas; salida con cámaras + profundidad + point maps + tracks. Con 16 GB: ok para puñados de fotos.
3. **Pi3X (CC BY-NC, 1.36 B)** — *alternativa robusta a orden de vistas y con condicionamiento geométrico*.
   - Ideal si querés pasar intrínsecos/poses/profundidad estimados o si el frame de referencia es malo. `Pi3` base es más liviano (959 M) pero sin condicionamiento.
4. **VGGT-Omega (gated, FAIR NC, 1 B)** — *si aceptan pedir acceso y el uso es investigación*: backbone DINOv3, escenas dinámicas, mejor pose. En 16 GB entran ~50–100 vistas a 512 px (tabla oficial: 1 frame 6.0 GB, 50 frames 9.7 GB, 100 frames 13.4 GB).
5. **MASt3R / MUSt3R** — *para matching denso + pointmaps o SLAM online con webcam* (MUSt3R `slam.py`), pero licencias non-commercial y más fricción en Windows/AMD.
6. **CUT3R / Fast3R** — nichos: CUT3R streaming con estado (pero pesos por Drive y escala no confiable); Fast3R para cientos/miles de vistas (no entra en 16 GB para 1000+).
7. **Fuera de la lista original, pero útiles**:
   - **HunyuanWorld-Mirror** (Tencent, ICML 2026): equivalente funcional a MapAnything (any-prior prompting + nube/normales/cámaras/3DGS), 1.26 B; revisar licencia comunitaria antes de uso comercial.
   - **Depth Anything V2 Small ONNX** (`onnx-community/depth-anything-v2-small`, Apache 2.0): monocular depth en el navegador con Transformers.js/WebGPU, sin sidecar — encaja con `spatial-workspace` para un efecto 3D en vivo barato; no reemplaza reconstrucción multi-vista.

### 3.3 Qué NO conviene para esta PC

- **Pi4**: exclusivo NVIDIA/Linux/Triton + licencia NC.
- **Extras pesados de MapAnything** (`.[all]`, `.[colmap]`, `.[pow3r]`, gsplat): dependencias CUDA/frágiles en Windows ROCm; los necesarios (VGGT, Pi3 base) ya andan con PyTorch puro.
- **Cualquier modelo non-commercial si el workspace se comercializa**: fijar sólo `facebook/map-anything-apache`, DA3 Small/Base/Metric/Mono, VGGT-1B-Commercial o DA2 ONNX.

---

## 4. Cómo probar DA3 ya mismo (plan sugerido)

```powershell
# En el mismo venv CPU del doc principal (o el venv ROCm cuando se instale)
git clone https://github.com/ByteDance-Seed/Depth-Anything-3.git C:\Users\lucas\Depth-Anything-3
cd C:\Users\lucas\Depth-Anything-3
# Instalar dependencias sin el wheel de xformers (no disponible para ROCm Windows; el código tiene fallback)
python -m pip install torch torchvision einops huggingface_hub imageio "numpy<2" opencv-python trimesh pillow omegaconf safetensors typer requests fastapi uvicorn evo e3nn plyfile pillow_heif "moviepy==1.0.3"
python -m pip install -e . --no-deps
```

Uso mínimo (el `device` puede ser `cuda` con ROCm o `cpu`):

```python
import torch
from depth_anything_3.api import DepthAnything3

device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
model = DepthAnything3.from_pretrained("depth-anything/DA3-Base")  # Apache 2.0
model = model.to(device=device).eval()

preds = model.inference("captures/2026-12-19_120000")  # carpeta con 1..N fotos
print(preds.depth.shape, preds.extrinsics.shape, preds.intrinsics.shape)
# export GLB con CLI (desde la carpeta de imágenes):
#   da3 auto captures/2026-12-19_120000 --export-format glb --export-dir out/DA3 --model-dir depth-anything/DA3-Base
```

Alternativa vía MapAnything (misma sesión, cambia el modelo por otro wrapper):

```python
from mapanything.models import init_model_from_config
model = init_model_from_config("vggt", device="cuda")        # o "pi3", "pi3x", "da3", "da3_nested", "vggt_omega"
model = init_model_from_config("da3", device="cuda")
```

Y en el navegador, para profundidad monocular en vivo:

```js
import { pipeline } from "@huggingface/transformers";
const depth = await pipeline("depth-estimation", "onnx-community/depth-anything-v2-small", { device: "webgpu" });
```

---

## 5. Fuentes verificadas

- MapAnything repo (v1.1.4, modelos externos, licencias, profiling): https://github.com/facebookresearch/map-anything — `pyproject.toml` con extras externos.
- HF: `facebook/map-anything-apache` (Apache 2.0, 1,228,492,758 params), `facebook/map-anything` (CC BY-NC 4.0).
- DA3 repo (tabla de modelos/licencias, faq, DA3-Streaming): https://github.com/ByteDance-Seed/Depth-Anything-3
  - Licencias/params HF: `depth-anything/DA3-SMALL` (34,299,463; apache-2.0), `DA3-BASE` (135,366,599; apache-2.0), `DA3-LARGE-1.1` (410,941,767), `DA3NESTED-GIANT-LARGE-1.1` (1,689,845,519; cc-by-nc-4.0), `DA3METRIC-LARGE` (334,171,394; apache-2.0).
  - Código con fallback de xformers: `src/depth_anything_3/model/dinov2/layers/swiglu_ffn.py` y `attention.py`; issue #11 (monkey patch GPUs viejas) https://github.com/ByteDance-Seed/Depth-Anything-3/issues/11
  - DA3-Streaming: `da3_streaming/README.md` (VRAM por chunk, FPS en A100).
- VGGT repo (licencia comercial jul-2025, fix memoria may-2026, requisitos): https://github.com/facebookresearch/vggt
  - HF `facebook/VGGT-1B` (CC BY-NC 4.0, 1,256,537,516 params); `facebook/VGGT-1B-Commercial` (VGGT License v1, gated, AUC@30 90.37 vs 89.98).
- VGGT-Omega repo (may-2026, gated, FAIR NC, tabla de VRAM, checkpoints 512/416/256): https://github.com/facebookresearch/vggt-omega — HF `facebook/VGGT-Omega` (fair-noncommercial-research-license, gated).
- Pi3 repo (licencias duales, Pi3X dic-2025, Pi4 nov-2026): https://github.com/yyfz/Pi3 — HF `yyfz233/Pi3` (958,696,738), `yyfz233/Pi3X` (1,360,032,439; cc-by-nc-4.0), `yyfz233/Pi4` (498,903,595; cc-by-nc-4.0).
- Pi4 repo (requisitos Linux/NVIDIA/Triton/FlexGEMM, licencia CC BY-NC 4.0): https://github.com/yyfz/Pi4
- MASt3R repo (CC BY-NC-SA 4.0, checkpoint métrico, curopa/CUDA opcional): https://github.com/naver/mast3r — HF `naver/MASt3R_ViTLarge_BaseDecoder_512_catmlpdpt_metric` (688,638,856 params).
- MUSt3R repo (licencia MUSt3R Non-Commercial, demo `slam.py --input cam:0`): https://github.com/naver/must3r
- CUT3R repo (CC BY-NC-SA 4.0, pesos por Google Drive, demo webcam pendiente): https://github.com/CUT3R/CUT3R
- Fast3R repo (FAIR NC license, FAQ Windows/flash-attn, 1000+ vistas): https://github.com/facebookresearch/fast3r — HF `jedyang97/Fast3R_ViT_Large_512` (647,551,368 params, fair-nc).
- HunyuanWorld-Mirror (ICML 2026, 1.26 B, licencia comunitaria Tencent): https://github.com/Tencent-Hunyuan/HunyuanWorld-Mirror — HF `tencent/HunyuanWorld-Mirror` (1,263,337,002 params; `tencent-hunyuanworld-mirror-community`).
- Depth Anything V2 Small ONNX para Transformers.js/WebGPU: `onnx-community/depth-anything-v2-small` (Apache 2.0, base `depth-anything/Depth-Anything-V2-Small`).

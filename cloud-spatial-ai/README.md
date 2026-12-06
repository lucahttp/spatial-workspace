# Spatial AI Híbrido (PICO 4 Ultra On-Device + Cloud Room APIs)

Guía de despliegue dividida en **Fase 1 (100% local en PICO 4 Ultra para probar todo en el visor primero)** y **Fase 2 (refinamiento opcional en GPU local o Cloud GPU NVIDIA)**.

---

## Fase 1 — Probar 100% Local On-Device en PICO 4 Ultra

### 1A. Prueba inmediata con 0 modelos externos (`XR_BD_spatial_mesh`)
Apenas instalás el APK en tu PICO 4 Ultra y abrís **Spatial Workspace PICO**, el panel **Spatial Lab** (`Escaneo` en el dock inferior) aparece abierto con telemetría OpenXR en vivo:

1. Tocá **`Semántico (Ver)`** para visualizar al instante el Scene Mesh 3D coloreado por clase semántica (Verde = piso, Azul = pared/techo, Naranja = mesa, Violeta = silla/sofá, Cian = pantallas).
2. Alterná **`Coarse` / `Med` / `Fine`**, **`Oclusión MR`**, **`Reskin Neón`** y **`Pausar Scan` / `Limpiar`**.
3. Tocá **`Exportar PLY`** para guardar la nube de puntos semántica local en `/sdcard/Android/data/com.spatialworkspace.pico/files/exports/room_scan.ply` y traértela a tu PC:
   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" pull /sdcard/Android/data/com.spatialworkspace.pico/files/exports/room_scan.ply D:\room_scan.ply
   ```

### 1B. Modelos NPU On-Device (`Depth-Anything-V2-Small` y `YOLOv11`)
Para probar profundidad densa NPU (mapa de calor en tiempo real) y detección 3D de objetos (`YOLOv11` proyectado sobre el Scene Mesh), compilá ambos modelos a Qualcomm QNN `.serialized.bin` y copialos al visor:

> **Importante sobre espacio en disco:** guardá el directorio de trabajo en `D:` (`D:\pico-models`) y verificá dónde guarda Docker Desktop sus imágenes antes de hacer `pull` de `ghcr.io/pico-developer/securemr_tool:v0` si tu unidad `C:` tiene poco espacio libre.

```powershell
# Requisitos Python locales (una sola vez):
#   pip install torch torchvision transformers ultralytics onnx

cd C:\Users\lucas\spatial-workspace\cloud-spatial-ai
.\prepare_local_pico_models.ps1 -WorkDir D:\pico-models -Model all -PushToPico
```

Esto ejecuta [export_onnx_for_pico.py](file:///C:/Users/lucas/spatial-workspace/cloud-spatial-ai/export_onnx_for_pico.py), compila con Docker (`securemr_tool:v0` + QNN 2.29) y copia `.serialized.bin` + `.json` por ADB a `/sdcard/Android/data/com.spatialworkspace.pico/files/models/`. Luego dentro del visor en **Spatial Lab** tocá **`Modelos`**, **`Depth NPU`** o **`YOLO 3D NPU`**.

---

## Fase 2 — Opcional: APIs Cloud GPU NVIDIA / GPU Local

Cuando quieras sumar refinamiento estructural de habitación (**SpatialLM 1.1**, **MapAnything**, **NVIDIA NIM**) enviando tu `.ply` o keyframes:

### 1. Configuración en Godot (`cloud_ai_config.json`)

Copia esta plantilla en el visor PICO (`adb push cloud_ai_config.json /sdcard/Android/data/com.spatialworkspace.pico/files/cloud_ai_config.json`). **Nunca subas este archivo con claves al repositorio.**

```json
{
  "spatial_endpoint_url": "https://TU-TUNNEL-COLAB-O-HF-ENDPOINT",
  "spatial_api_token": "tu_bearer_token_opcional",
  "nim_api_url": "https://integrate.api.nvidia.com/v1/chat/completions",
  "nim_api_key": "nvapi-TU-CLAVE",
  "nim_model": "meta/llama-3.2-11b-vision-instruct"
}
```

> El mismo formato sirve para:
> * **Google Colab Pro** (túnel HTTPS de Cloudflare `cloudflared` → [colab_spatial_room_server.py](file:///C:/Users/lucas/spatial-workspace/cloud-spatial-ai/colab_spatial_room_server.py))
> * **Hugging Face Inference Endpoint** (handler directo → [hf_endpoint_handler.py](file:///C:/Users/lucas/spatial-workspace/cloud-spatial-ai/hf_endpoint_handler.py))
> * **NVIDIA NIM** (`build.nvidia.com`, análisis visual multimodal desde el visor)

### 2. Levantar el servidor en Google Colab Pro (5 minutos)

En un notebook Colab Pro con runtime **L4 / A100**:

```bash
pip install fastapi uvicorn pillow numpy open3d trimesh torch
# Instala SpatialLM y MapAnything según sus repos oficiales si usarás los pesos completos:
# pip install git+https://github.com/manycore-research/SpatialLM.git
# pip install git+https://github.com/facebookresearch/map-anything.git

export SPATIAL_API_TOKEN="mi-token-secreto"
uvicorn colab_spatial_room_server:app --host 0.0.0.0 --port 8000 &

# Exponer con HTTPS gratis sin registrar dominio:
curl -sL https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -o cloudflared
chmod +x cloudflared
./cloudflared tunnel --url http://localhost:8000
```

Pega la URL `https://*.trycloudflare.com` resultante en `spatial_endpoint_url` dentro de `cloud_ai_config.json`.

### 3. Alternativa sin mantener notebook encendido: HF Inference Endpoints + NVIDIA NIM

1. **HF Inference Endpoints (NVIDIA, scale-to-zero):** sube [hf_endpoint_handler.py](file:///C:/Users/lucas/spatial-workspace/cloud-spatial-ai/hf_endpoint_handler.py) (renombrado a `handler.py` junto a `colab_spatial_room_server.py` y `requirements.txt`), selecciona GPU CUDA (`L4` o `A10G`) y copia la URL del endpoint en `spatial_endpoint_url` + tu HF Token en `spatial_api_token`.
2. **NVIDIA NIM:** genera tu key `nvapi-...` en [build.nvidia.com](https://build.nvidia.com) y colócala en `nim_api_key`. Desde Godot llama a `CloudSpatialApiClient.analyze_view_with_nim(jpg_bytes, prompt)`.

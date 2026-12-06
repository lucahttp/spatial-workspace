# Spatial AI Híbrido (PICO 4 Ultra On-Device + Cloud Room APIs)

Guía de despliegue para combinar inferencia **100% on-device en PICO 4 Ultra** con **APIs Cloud con GPU NVIDIA** (Google Colab Pro, Hugging Face Inference Endpoints o NVIDIA NIM) sin depender de tu GPU local AMD.

---

## 1. Configuración en Godot (`user://cloud_ai_config.json`)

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

---

## 2. Levantar el servidor en Google Colab Pro (5 minutos)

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

---

## 3. Alternativa sin mantener notebook encendido: HF Inference Endpoints + NVIDIA NIM

1. **HF Inference Endpoints (NVIDIA, scale-to-zero):** sube [hf_endpoint_handler.py](file:///C:/Users/lucas/spatial-workspace/cloud-spatial-ai/hf_endpoint_handler.py) (renombrado a `handler.py` junto a `colab_spatial_room_server.py` y `requirements.txt`), selecciona GPU CUDA (`L4` o `A10G`) y copia la URL del endpoint en `spatial_endpoint_url` + tu HF Token en `spatial_api_token`.
2. **NVIDIA NIM:** genera tu key `nvapi-...` en [build.nvidia.com](https://build.nvidia.com) y colócala en `nim_api_key`. Desde Godot llama a `CloudSpatialApiClient.analyze_view_with_nim(jpg_bytes, prompt)`.

---

## 4. Modelos On-Device NPU para PICO 4 Ultra (SecureMR / QNN)

Si quieres correr **`Depth-Anything-V2-Small`** o **`YOLOv11`** directo en la NPU del PICO 4 Ultra (`XR_PICO_secure_mixed_reality`):

1. Descarga el `.onnx` o `.tflite` desde `qualcomm/Depth-Anything-V2` o Ultralytics (`yolo11n.onnx`).
2. Convierte a `.serialized.bin` con [convert_ondevice_models_qnn.sh](file:///C:/Users/lucas/spatial-workspace/cloud-spatial-ai/convert_ondevice_models_qnn.sh) (Docker `ghcr.io/pico-developer/securemr_tool:v0`, QNN `2.29.0.241129`).
3. Súbelo al visor por ADB y llama desde GDScript a `SpatialEnvironment.get_ondevice_ai_manager().start_depth_anything_npu()` o `start_yolo_npu()`.

---

## 5. Llamar desde Godot en 3 líneas

```gdscript
var env := get_tree().root.find_child("SpatialEnvironment", true, false)
# Envía el Scene Mesh vivo del PICO al servidor Cloud (SpatialLM 1.1) y construye paredes/objetos limpios:
env.request_cloud_room_refinement("Despacho con escritorio y ventana")
```

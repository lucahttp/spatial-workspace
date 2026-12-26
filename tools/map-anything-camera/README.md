# MapAnything + cámara USB (Windows nativo, ROCm/HIP)

Pipeline local para reconstrucción 3D métrica con **MapAnything** usando la
**Logitech C922** conectada por USB y la **Radeon RX 6800 XT** vía ROCm 10.0.0
para Windows (mismo enfoque nativo que `llama.cpp-omni` PR #108, sin WSL).

## Entorno ya instalado en esta PC

| Componente | Ubicación / versión |
|---|---|
| Repo MapAnything | `C:\Users\lucas\map-anything` |
| Venv Python 3.12 | `C:\Users\lucas\map-anything\.venv` |
| PyTorch | `2.13.0+rocm10.0.0` (`torch[device-gfx1030]`, `torchvision 0.28.0+rocm10.0.0`) |
| Runtime ROCm | wheels `rocm-sdk-* 10.0.0` dentro del venv (no usa el HIP SDK 7.1 legacy) |
| Modelo | `facebook/map-anything` en caché HF (`~4.7 GB`) |
| Cámara | Logitech C922 en índice **4** con `cv2.CAP_DSHOW`, 1280×720 / 1920×1080 |

Verificado: `torch.cuda.is_available() == True`, GPU `AMD Radeon RX 6800 XT`,
`bf16_supported == True`, ~16 GB visibles.

## Uso (CLI)

Desde PowerShell, en la raíz del workspace:

```powershell
# 1 foto -> monocular métrico (rápido)
.\tools\map-anything-camera\run.cmd --views 1

# 4 fotos moviendo la cámara (multi-vista)
.\tools\map-anything-camera\run.cmd --views 4 --interval 1.5 --out tools\map-anything-camera\out\escaneo

# Con fotos ya existentes
.\tools\map-anything-camera\run.cmd --image-folder C:\ruta\fotos --out tools\map-anything-camera\out\mi_escena

# Modelo Apache 2.0 (uso comercial)
.\tools\map-anything-camera\run.cmd --views 1 --apache
```

## Uso (visor web con cámara en vivo)

```powershell
.\tools\map-anything-camera\serve.cmd
# abrir http://127.0.0.1:8766/
```

- El servidor carga el modelo una sola vez (~15–20 s) y queda escuchando en `127.0.0.1:8766`.
- La página abre la cámara USB con `getUserMedia` (elige automáticamente la C922), permite sacar 1..8 vistas y reconstruir con el botón **Capturar y reconstruir**; el GLB se muestra en un visor three.js con órbita/zoom.
- Endpoints: `GET /health`, `POST /reconstruct` con `{"images": ["data:image/jpeg;base64,..."]}`, `GET /files/<run>/<archivo>`.
- Medido en esta PC: inferencia ~1.8–1.9 s por 1 vista en caliente, ~3.4 s para 3 vistas, VRAM pico ~5.3–6.1 GB; el request HTTP completo (captura base64 + inferencia + export GLB) ~4.3 s.

Salidas (en `--out`, por defecto `tools/map-anything-camera/out/<timestamp>/`):

- `view_XX.jpg` — capturas de la cámara
- `scene.glb` — escena/malla 3D (para Three.js, Blender, visor GLB)
- `pointcloud.ply` — nube de puntos coloreada
- `depth_XX.png` — profundidad coloreada
- `meta.json` — intrínsecos, poses de cámara, factor de escala métrica, tiempos, VRAM pico, cobertura de máscara y profundidad por vista

## Mapeo en vivo de la habitación (`/live`)

Con `serve.cmd` levantado, abrir **http://127.0.0.1:8766/live** (o el botón rojo “Mapeo en vivo” de la página principal):

- Abre la cámara automáticamente (C922) y arranca el escaneo continuo; el preview queda fluido en el navegador y el mapa de puntos se construye en vivo en el visor three.js.
- **Diseñado para cámara en movimiento (captura desacoplada de la GPU):**
  - El navegador captura frames (~960×540 JPEG) cada ~240 ms en un buffer y calcula el cambio de escena contra el último keyframe aceptado (gris 64×36).
  - Mientras la GPU reconstruye un keyframe (~3.4–3.7 s), la captura sigue corriendo; al liberarse la GPU se elige el **frame más antiguo del buffer que ya superó el umbral de movimiento** (no el último), así los keyframes quedan espaciados por distancia recorrida y el recorrido no se rompe aunque camines sin parar.
  - Slider **“Distancia entre keyframes”** (umbral 4–14, default 6.5; `POST /live/config`): bajo = más keyframes/denso, alto = menos keyframes/saltea más rápido.
  - El servidor valida movimiento/nitidez, descarta borrosas y encadena:
    - Keyframe 0: MapAnything monocular (`~2 s`) → nube métrica en el marco de la cámara inicial.
    - Keyframe k: MapAnything con `[keyframe k-1, keyframe k]` (`~3.4–3.7 s` en caliente) → pose relativa cam2world de k respecto de k-1; se compone con la pose global y se agregan los puntos de k al mundo, con *voxel downsample* de 4 cm (tope 900k puntos).
  - La trayectoria naranja/roja muestra el recorrido de la cámara; cada actualización del mapa tarda ~2–4 s.
- **Finalizar y reconstruir recorrido (multi-vista):** corre MapAnything sobre hasta 8 keyframes equiespaciados (seleccionables con `max_views`, máx. 12) para obtener un GLB/PLY globalmente consistente de todo el recorrido y lo muestra en el visor (4 vistas medidas: ~13.6 s, GLB 23 MB).
- **Exportar PLY + meta:** guarda `live_map.ply` y `live_meta.json` (trajectory poses, conteos, rechazos) en `tools/map-anything-camera/out/live_<timestamp>/`.
- **Reiniciar mapa:** limpia el mapa en servidor y visor y empieza un escaneo nuevo.
- Endpoints nuevos: `GET /live`, `POST /live/frame` (`{"image": "data:image/jpeg;base64,..."}`), `POST /live/reset`, `POST /live/config` (`{"motion_threshold": 6.5}`), `POST /live/export`, `POST /live/refine` (`{"max_views": 8}`).
- **Recomendaciones:** mové la cámara despacio recorriendo paredes, muebles y esquinas con solapamiento; evitá giros bruscos, superficies lisas y movimiento rápido. El mundo queda anclado al primer keyframe en escala métrica. El encadenamiento par-a-par acumula deriva leve; para el mapa final conviene usar **Refinar mapa**. No hay loop-closure ni tracking a 30 fps (MapAnything es feed-forward por lote).

## Notas

- El modelo corre en fp32 (~4.7 GB de pesos) con autocast bf16/fp16 en GPU; con `--views 1` y `memory_efficient_inference=True` entra cómodo en 16 GB.
- En CPU usar `--device cpu` (fuerza fp32 automáticamente vía `--no-amp` interno), pero es mucho más lento.
- Si se ve `MIOpen: Warning ... CK grouped conv library not found for device gfx1030` es esperado en RDNA2 y no impide la ejecución (cae a otra implementación de conv).
- La licencia del modelo por defecto `facebook/map-anything` es CC-BY-NC 4.0 (investigación). Para uso comercial usar `--apache`.

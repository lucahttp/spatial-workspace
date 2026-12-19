# Model Benchmark Kit — comparar calidad de modelos 3D feed-forward

Kit mínimo para correr **todos los modelos por separado** sobre **las mismas fotos** y
comparar su calidad con métricas y archivos homogéneos. Guía completa de despliegue
por modelo/plataforma: [docs/DEPLOY-GUIA-COMPARATIVA-MODELOS-3D.md](../../docs/DEPLOY-GUIA-COMPARATIVA-MODELOS-3D.md).

## Flujo típico (3 pasos)

```powershell
# Usá Python con numpy/opencv/trimesh (sirve el venv de MapAnything)
$PY = "C:\Users\lucas\map-anything\.venv\Scripts\python.exe"

# 1) Capturar UNA vez el dataset fijo con la C922 (índice 4)
& $PY tools\model-bench\capture_dataset.py --out tools\model-bench\captures\bench_v1
#    Escenas: objeto_unico (1), escritorio (4), habitacion (8), baja_textura (4)
#    También podés importar fotos existentes:
#    & $PY tools\model-bench\capture_dataset.py --out ... --from-folder <carpeta> --scene mi_escena

# 2) Correr cada modelo por separado (ver guía para cada entorno/venv)
#    MapAnything (ya instalado, ROCm):
& "C:\Users\lucas\map-anything\.venv\Scripts\python.exe" `
    tools\model-bench\runners\run_mapanything.py `
    --images tools\model-bench\captures\bench_v1\escritorio `
    --out tools\model-bench\out\bench_v1 --model facebook/map-anything-apache --device cuda

#    DA3 / VGGT / Pi3 / WorldMirror 1: runners en tools\model-bench\runners\ (misma interfaz)

# 3) Generar tabla comparativa
& $PY tools\model-bench\bench_metrics.py --results-dir tools\model-bench\out\bench_v1
#    Opcional con ground truth:
#    & $PY tools\model-bench\bench_metrics.py --results-dir ... --gt-dir <carpeta GT>
```

## Archivos

| Archivo | Rol |
|---|---|
| `capture_dataset.py` | Captura/importa el dataset fijo de fotos y registra hashes/nitidez (`capture.json`, `dataset.json`). |
| `bench_io.py` | Guarda resultados homogéneos: `predictions.npz` (depth, conf, intrinsics, poses_c2w, points_world), `run.json` (tiempos, VRAM, versiones, licencia), `pointcloud.ply`, `scene.glb`, `depth_XX.png`. |
| `bench_metrics.py` | Calcula métricas y escribe `comparison.csv` + `comparison.md`: cobertura, consistencia multi-vista (`warp_relerr`), y si hay GT: AbsRel/RMSE/δ1.25, RRE/RTE/ATE. |
| `runners/run_mapanything.py` | Runner local ROCm/CPU para MapAnything (`facebook/map-anything-apache` o NC). |
| `runners/run_da3.py` | Runner local para DA3 (Small/Base/Large/Giant/Nested/Metric). |
| `runners/run_vggt.py` | Runner local para VGGT-1B / VGGT-1B-Commercial. |
| `runners/run_pi3.py` | Runner local para Pi3 / Pi3X. |
| `runners/run_worldmirror.py` | Runner local para HunyuanWorld-Mirror (WorldMirror 1.0). |
| `captures/` | Datasets capturados (no versionar fotos grandes). |
| `out/` | Resultados y reportes (no versionar pesos/salidas grandes). |

## Formato de salida estándar

```
tools/model-bench/out/bench_v1/
  <model_id>/
    <scene>/
      predictions.npz   # depth [N,H,W] fp16; conf; intrinsics [N,3,3]; poses_c2w [N,4,4]; points_world...
      run.json          # model_id, scene, timings, meta, versiones
      pointcloud.ply    # nube coloreada (máx ~300k pts)
      scene.glb         # nube GLB (si trimesh está instalado)
      depth_00.png ...  # preview de profundidad
  _report/
    comparison.csv
    comparison.md
```

## Métricas sin ground truth (capturas webcam)

- `depth_coverage`: fracción de píxeles con profundidad válida.
- `warp_relerr` ↓: reproyecta la vista `i` a la `i+1` con poses+intrínsecos predichos y
  mide la discrepancia mediana relativa de profundidad (menor = más consistente).
- `warp_overlap`: fracción de píxeles que solapan (indica si la reproyección es confiable).
- `infer_s`, `peak_vram_gb`, resolución: costo real medido.

## Con ground truth (`--gt-dir/<scene>.npz`)

Claves opcionales: `depth` `[N,H,W]`, `poses_c2w` `[N,4,4]`, `intrinsics` `[N,3,3]`.
Métricas: `AbsRel` (crudo y alineado por mediana), `RMSE`, `δ1.25`, `δ1.05`, `RRE°`,
`RTE°`, `ATE` (Sim(3) Umeyama). Ver guía para cómo obtener GT (public mini-benchmark o
objeto de escala conocida).

## Notas

- El kit no descarga modelos ni crea venvs: eso está en la guía por modelo
  (`docs/DEPLOY-GUIA-COMPARATIVA-MODELOS-3D.md`).
- Poné pesos/caché HF en `D:` (`$env:HF_HOME="D:\models3d\hf-cache"`): `C:` tiene ~41 GB libres.
- `bench_metrics.py --self-test` valida el pipeline con datos sintéticos (no requiere GPU).

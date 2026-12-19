#!/usr/bin/env python3
"""MapAnything + USB camera local runner (native Windows ROCm/HIP or CPU).

Captura 1..N fotos de una camara USB (OpenCV DirectShow), ejecuta
MapAnything y exporta:
  - scene.glb            (malla/escena 3D para Three.js, Blender, visores GLB)
  - pointcloud.ply       (nube de puntos coloreada por vista)
  - depth_XX.png         (mapa de profundidad coloreado)
  - meta.json            (intrinsecos, poses, tiempos, estadisticas)
  - view_XX.jpg          (fotos capturadas)

Uso tipico (RX 6800 XT, camara Logitech C922 en indice 4):
  .\\run.cmd --views 1
  .\\run.cmd --views 4 --interval 1.5 --out out\\escaneo

Tambien acepta imagenes ya existentes:
  .\\run.cmd --image-folder C:\\ruta\\con\\fotos --out out\\mi_escena
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

import numpy as np


# ---------------------------------------------------------------------------
# Camara USB (OpenCV DirectShow)
# ---------------------------------------------------------------------------

def _import_cv2():
    try:
        import cv2  # type: ignore

        return cv2
    except Exception as exc:  # pragma: no cover
        raise SystemExit(
            f"No se pudo importar cv2: {exc}. Instalar opencv-python-headless en el venv."
        ) from exc


def _sharpness(gray: np.ndarray) -> float:
    cv2 = _import_cv2()
    return float(cv2.Laplacian(gray, cv2.CV_64F).var())


def capture_views(
    camera: int,
    count: int,
    interval: float,
    width: int,
    height: int,
    out_dir: Path,
) -> list[Path]:
    cv2 = _import_cv2()
    cap = cv2.VideoCapture(camera, cv2.CAP_DSHOW)
    if not cap.isOpened():
        raise SystemExit(
            f"No se pudo abrir la camara {camera} con CAP_DSHOW. "
            "En esta PC la Logitech C922 es el indice 4; los indices 1-3 son "
            "webcams virtuales NDI y tardan ~10s en fallar."
        )
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)

    try:
        # Descartar frames iniciales para que la autoexposicion se estabilice.
        for _ in range(15):
            cap.grab()
            time.sleep(0.03)

        saved: list[Path] = []
        for i in range(count):
            if count > 1:
                if i > 0:
                    print(f"  [{i + 1}/{count}] Esperando {interval:g}s... mueve la camara")
                    time.sleep(interval)
                else:
                    print(f"  [{i + 1}/{count}] Capturando vista inicial...")
            # Descartar un par de frames para evitar frames viejos del buffer.
            for _ in range(3):
                cap.grab()
            ok, frame = cap.read()
            if not ok or frame is None:
                raise SystemExit(f"Fallo la captura del frame {i} de la camara {camera}.")
            std = float(frame.std())
            if std < 1.5:
                raise SystemExit(
                    f"La camara {camera} devolvio una imagen negra/casi constante "
                    f"(std={std:.2f}). Verifica el indice de la camara USB."
                )
            path = out_dir / f"view_{i:02d}.jpg"
            cv2.imwrite(str(path), frame, [cv2.IMWRITE_JPEG_QUALITY, 95])
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            sharp = _sharpness(gray)
            print(
                f"  guardado {path.name}: {frame.shape[1]}x{frame.shape[0]} "
                f"nitidez={sharp:.0f} brillo={float(frame.mean()):.0f}"
            )
            if sharp < 20:
                print("  AVISO: imagen poco nitida (posible motion blur).")
            saved.append(path)
        return saved
    finally:
        cap.release()


# ---------------------------------------------------------------------------
# Exportacion de resultados
# ---------------------------------------------------------------------------

def _save_depth_png(cv2, depth: np.ndarray, mask: np.ndarray, path: Path):
    vis = depth.astype(np.float32).copy()
    valid = mask & np.isfinite(vis) & (vis > 0)
    if valid.any():
        lo, hi = np.percentile(vis[valid], [2, 98])
    else:
        lo, hi = 0.0, 1.0
    if hi <= lo:
        hi = lo + 1e-6
    norm = np.clip((vis - lo) / (hi - lo), 0.0, 1.0)
    norm[~valid] = 0.0
    colored = cv2.applyColorMap((norm * 255).astype(np.uint8), cv2.COLORMAP_TURBO)
    colored[~valid] = 0
    cv2.imwrite(str(path), colored)


def export_results(
    preds,
    out_dir: Path,
    n_views: int,
    model_name: str,
    device: str,
    torch_version: str,
    hip_version: str | None,
    timings: dict,
    save_glb: bool = True,
    glb_as_mesh: bool = True,
):
    cv2 = _import_cv2()
    import torch
    import trimesh
    from mapanything.utils.viz import predictions_to_glb

    world_points_list = []
    images_list = []
    masks_list = []
    views_meta = []

    if device == "cuda" and torch.cuda.is_available():
        peak_alloc = torch.cuda.max_memory_allocated() / 1e9
        peak_reserved = torch.cuda.max_memory_reserved() / 1e9
    else:
        peak_alloc = peak_reserved = None

    for i, pred in enumerate(preds):
        pts3d = pred["pts3d"][0].detach().float().cpu().numpy()  # (H,W,3)
        img = pred["img_no_norm"][0].detach().float().cpu().numpy()  # (H,W,3) [0,1]
        mask = pred["mask"][0].squeeze(-1).detach().cpu().numpy().astype(bool)
        depth = pred["depth_z"][0].squeeze(-1).detach().float().cpu().numpy()
        conf = pred["conf"][0].detach().float().cpu().numpy()
        intr = pred["intrinsics"][0].detach().float().cpu().numpy()
        pose = pred["camera_poses"][0].detach().float().cpu().numpy()
        scale = float(pred["metric_scaling_factor"][0].detach().float().cpu())

        # PNG de profundidad coloreada
        _save_depth_png(cv2, depth, mask, out_dir / f"depth_{i:02d}.png")

        valid = mask & np.isfinite(depth) & (depth > 0)
        dvals = depth[valid] if valid.any() else np.array([], dtype=np.float32)
        views_meta.append(
            {
                "view": i,
                "image_shape_hw": [int(img.shape[0]), int(img.shape[1])],
                "intrinsics": intr.tolist(),
                "camera_pose_cam2world": pose.tolist(),
                "metric_scaling_factor": scale,
                "mask_valid_fraction": float(mask.mean()),
                "depth_valid_fraction": float(valid.mean()),
                "depth_min": float(dvals.min()) if dvals.size else None,
                "depth_median": float(np.median(dvals)) if dvals.size else None,
                "depth_max": float(dvals.max()) if dvals.size else None,
                "confidence_mean": float(conf[mask].mean()) if mask.any() else float(conf.mean()),
            }
        )

        world_points_list.append(pts3d.astype(np.float32))
        images_list.append(img.astype(np.float32))
        masks_list.append(mask)

    # PLY: nube de puntos coloreada (todos los puntos validos)
    pts_all = np.concatenate([p[m] for p, m in zip(world_points_list, masks_list)], axis=0)
    col_all = np.concatenate(
        [np.clip(im[m] * 255.0, 0, 255) for im, m in zip(images_list, masks_list)], axis=0
    ).astype(np.uint8)
    if pts_all.size:
        ply_path = out_dir / "pointcloud.ply"
        trimesh.PointCloud(vertices=pts_all, colors=col_all).export(str(ply_path))
        print(f"  pointcloud.ply: {len(pts_all):,} puntos ({ply_path.stat().st_size / 1e6:.1f} MB)")

    if save_glb and pts_all.size:
        predictions = {
            "world_points": np.stack(world_points_list, axis=0),
            "images": np.stack(images_list, axis=0).copy(),
            "final_masks": np.stack(masks_list, axis=0),
        }
        scene_3d = predictions_to_glb(predictions, as_mesh=glb_as_mesh)
        glb_path = out_dir / "scene.glb"
        scene_3d.export(str(glb_path))
        print(f"  scene.glb: (as_mesh={glb_as_mesh}) {glb_path.stat().st_size / 1e6:.1f} MB")

    meta = {
        "model": model_name,
        "device": device,
        "torch_version": torch_version,
        "hip_version": hip_version,
        "num_views": n_views,
        "timings_seconds": timings,
        "peak_vram_gb": {"allocated": peak_alloc, "reserved": peak_reserved},
        "attribution": "MapAnything (Meta / CMU) - https://github.com/facebookresearch/map-anything",
        "views": views_meta,
    }
    meta_path = out_dir / "meta.json"
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"  meta.json escrito ({len(views_meta)} vistas)")
    return meta


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def parse_args(argv=None):
    here = Path(__file__).resolve().parent
    ap = argparse.ArgumentParser(description="MapAnything + camara USB (Windows ROCm o CPU)")
    ap.add_argument("--camera", type=int, default=4, help="Indice de camara OpenCV DirectShow (default 4 = C922)")
    ap.add_argument("--views", type=int, default=1, help="Cantidad de fotos a capturar (1 = monocular; 4-8 = multi-vista)")
    ap.add_argument("--interval", type=float, default=1.5, help="Segundos entre fotos cuando --views > 1")
    ap.add_argument("--width", type=int, default=1280)
    ap.add_argument("--height", type=int, default=720)
    ap.add_argument("--image-folder", default=None, help="Usar fotos existentes en vez de capturar de la camara")
    ap.add_argument("--out", default=None, help=f"Directorio de salida (default: {here / 'out' / '<timestamp>'})")
    ap.add_argument("--model", default=None, help="Repo HF (default: facebook/map-anything; con --apache: facebook/map-anything-apache)")
    ap.add_argument("--apache", action="store_true", help="Usar modelo Apache 2.0 (facebook/map-anything-apache)")
    ap.add_argument("--device", choices=["auto", "cuda", "cpu"], default="auto")
    ap.add_argument("--no-amp", action="store_true", help="Deshabilitar autocast (se fuerza en CPU)")
    ap.add_argument("--amp-dtype", choices=["bf16", "fp16", "fp32"], default="bf16")
    ap.add_argument("--no-glb", action="store_true", help="No exportar scene.glb")
    ap.add_argument("--glb-pointcloud", action="store_true", help="Exportar GLB como nube de puntos en vez de malla")
    return ap.parse_args(argv)


def main(argv=None) -> int:
    args = parse_args(argv)
    here = Path(__file__).resolve().parent
    ts = time.strftime("%Y%m%d_%H%M%S")
    out_dir = Path(args.out).resolve() if args.out else (here / "out" / ts)
    out_dir.mkdir(parents=True, exist_ok=True)

    print(f"Salida: {out_dir}")

    # 1) Captura / carga de imagenes
    t0 = time.time()
    if args.image_folder:
        folder = Path(args.image_folder).resolve()
        if not folder.is_dir():
            raise SystemExit(f"No existe la carpeta: {folder}")
        image_paths = sorted(
            p for p in folder.iterdir() if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"}
        )
        if not image_paths:
            raise SystemExit(f"No hay imagenes en: {folder}")
        print(f"Usando {len(image_paths)} imagenes existentes de {folder}")
    else:
        print(f"Capturando {args.views} vista(s) de camara {args.camera} ({args.width}x{args.height})...")
        image_paths = capture_views(
            camera=args.camera,
            count=args.views,
            interval=args.interval,
            width=args.width,
            height=args.height,
            out_dir=out_dir,
        )
    timings = {"capture_seconds": round(time.time() - t0, 3)}

    # 2) Imports pesados + modelo
    import torch
    from mapanything.models import MapAnything
    from mapanything.utils.image import load_images

    if args.device == "auto":
        device = "cuda" if torch.cuda.is_available() else "cpu"
    else:
        device = args.device
    if device == "cuda" and not torch.cuda.is_available():
        raise SystemExit(
            "device=cuda solicitado pero torch.cuda.is_available() es False. "
            "Instalar los wheels ROCm gfx1030 en este venv."
        )

    model_name = args.model or ("facebook/map-anything-apache" if args.apache else "facebook/map-anything")
    print(f"Dispositivo: {device} | torch {torch.__version__} | hip {torch.version.hip}")
    if device == "cuda":
        print(
            f"GPU: {torch.cuda.get_device_name(0)} | "
            f"bf16_supported={torch.cuda.is_bf16_supported()} | "
            f"mem_libre={torch.cuda.mem_get_info()[0] / 1e9:.1f} GB"
        )
    print(f"Cargando modelo {model_name} ...")
    t0 = time.time()
    model = MapAnything.from_pretrained(model_name).to(device).eval()
    timings["model_load_seconds"] = round(time.time() - t0, 3)
    print(f"  modelo cargado en {timings['model_load_seconds']:.1f}s")

    # 3) Inferencia
    t0 = time.time()
    views = load_images([str(p) for p in image_paths])
    timings["preprocess_seconds"] = round(time.time() - t0, 3)

    use_amp = (not args.no_amp) and device == "cuda"
    t0 = time.time()
    if device == "cuda":
        torch.cuda.reset_peak_memory_stats()
    with torch.no_grad():
        preds = model.infer(
            views,
            memory_efficient_inference=True,
            minibatch_size=1,
            use_amp=use_amp,
            amp_dtype=args.amp_dtype,
            apply_mask=True,
            mask_edges=True,
        )
    if device == "cuda":
        torch.cuda.synchronize()
    timings["inference_seconds"] = round(time.time() - t0, 3)
    timings["total_seconds"] = round(
        timings.get("capture_seconds", 0)
        + timings["model_load_seconds"]
        + timings["preprocess_seconds"]
        + timings["inference_seconds"],
        3,
    )
    print(
        f"Inferencia OK: {len(preds)} vista(s) en {timings['inference_seconds']:.2f}s "
        f"(amp={use_amp}, dtype={args.amp_dtype if use_amp else 'fp32'})"
    )

    # 4) Exportacion
    t0 = time.time()
    meta = export_results(
        preds=preds,
        out_dir=out_dir,
        n_views=len(image_paths),
        model_name=model_name,
        device=device,
        torch_version=torch.__version__,
        hip_version=torch.version.hip,
        timings=timings,
        save_glb=not args.no_glb,
        glb_as_mesh=not args.glb_pointcloud,
    )
    timings["export_seconds"] = round(time.time() - t0, 3)
    print(
        "Resumen por vista:",
        [
            {
                "vista": v["view"],
                "mask_%": round(100 * v["mask_valid_fraction"], 1),
                "depth_mediana": round(v["depth_median"], 3) if v["depth_median"] is not None else None,
            }
            for v in meta["views"]
        ],
    )
    img_size = meta["views"][0]["image_shape_hw"]
    print(f"Resolucion de inferencia: {img_size[1]}x{img_size[0]}")
    print(f"Listo. Todo en: {out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

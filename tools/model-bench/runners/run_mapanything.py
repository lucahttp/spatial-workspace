#!/usr/bin/env python3
"""Benchmark runner — MapAnything (ROCm/CPU) -> standardized bench output.

Requires the MapAnything repo installed in the active venv, e.g.:
    C:\\Users\\lucas\\map-anything\\.venv\\Scripts\\python.exe tools/model-bench/runners/run_mapanything.py \
        --images tools/model-bench/captures/bench_v1/escritorio \
        --out tools/model-bench/out/bench_v1

OJO timeout/VRAM: usa memory_efficient_inference=True y minibatch_size=1.
"""

from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import bench_io  # type: ignore  # noqa: E402

IMG_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}


def list_images(images_dir: str) -> list[str]:
    files = sorted(p for p in Path(images_dir).iterdir() if p.suffix.lower() in IMG_EXTS)
    if not files:
        raise SystemExit(f"No hay imágenes en {images_dir}")
    return [str(p) for p in files]


def main() -> int:
    ap = argparse.ArgumentParser(description="MapAnything benchmark runner")
    ap.add_argument("--images", required=True, help="Carpeta con las fotos de la escena.")
    ap.add_argument("--out", required=True, help="Carpeta raíz de resultados del benchmark.")
    ap.add_argument("--scene", default="", help="Nombre de escena (default: nombre de la carpeta).")
    ap.add_argument("--model-id", default="mapanything-apache", help="ID corto para la tabla comparativa.")
    ap.add_argument("--model", default="facebook/map-anything-apache", help="Repo HF.")
    ap.add_argument("--device", choices=["auto", "cuda", "cpu"], default="auto")
    ap.add_argument("--amp-dtype", choices=["bf16", "fp16", "fp32"], default="bf16")
    ap.add_argument("--no-amp", action="store_true")
    ap.add_argument("--variant", default="", help="Etiqueta opcional (ej: NC, Apache, 4views).")
    args = ap.parse_args()

    import torch
    from mapanything.models import MapAnything
    from mapanything.utils.image import load_images

    device = ("cuda" if torch.cuda.is_available() else "cpu") if args.device == "auto" else args.device
    if device == "cuda" and not torch.cuda.is_available():
        raise SystemExit("device=cuda pero torch.cuda.is_available() es False (verificá wheels ROCm).")
    scene = args.scene or Path(args.images).name
    image_paths = list_images(args.images)
    print(f"[mapanything] {len(image_paths)} vista(s) · device={device} · torch={torch.__version__}")

    t0 = time.time()
    model = MapAnything.from_pretrained(args.model).to(device).eval()
    load_s = time.time() - t0
    views = load_images(image_paths)

    use_amp = (not args.no_amp) and device == "cuda"
    if device == "cuda":
        torch.cuda.reset_peak_memory_stats()
    t1 = time.time()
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
    infer_s = time.time() - t1
    peak_vram = (
        torch.cuda.max_memory_allocated() / 1e9 if device == "cuda" and torch.cuda.is_available() else None
    )

    depths, confs, intrs, poses, imgs_out, pts = [], [], [], [], [], []
    for pred in preds:
        pts3d = pred["pts3d"][0].detach().float().cpu().numpy()
        img = pred["img_no_norm"][0].detach().float().cpu().numpy()
        mask = pred["mask"][0].squeeze(-1).detach().cpu().numpy().astype(bool)
        depth = pred["depth_z"][0].squeeze(-1).detach().float().cpu().numpy()
        depth[~mask] = 0.0
        depths.append(depth)
        confs.append(pred["conf"][0].detach().float().cpu().numpy())
        intrs.append(pred["intrinsics"][0].detach().float().cpu().numpy())
        poses.append(pred["camera_poses"][0].detach().float().cpu().numpy())
        imgs_out.append(np.clip(img * 255.0, 0, 255).astype(np.uint8))
        pts.append(np.where(mask[..., None], pts3d, np.nan))

    t2 = time.time()
    out_dir = bench_io.save_run(
        args.out,
        args.model_id,
        scene,
        depth=np.stack(depths),
        conf=np.stack(confs),
        intrinsics=np.stack(intrs),
        poses_c2w=np.stack(poses),
        points_world=np.stack(pts),
        images=np.stack(imgs_out),
        timings={"load_s": round(load_s, 3), "infer_s": round(infer_s, 3), "peak_vram_gb": peak_vram},
        meta={
            "variant": args.variant or ("Apache" if "apache" in args.model else "NC"),
            "hf_repo": args.model,
            "device": device,
            "amp": use_amp,
            "amp_dtype": args.amp_dtype if use_amp else "fp32",
            "license": "Apache-2.0" if "apache" in args.model else "CC-BY-NC-4.0",
        },
        relative_scale=False,
    )
    print(f"[mapanything] OK -> {out_dir} · infer={infer_s:.2f}s · vram={peak_vram or 0:.2f}GB · export={time.time()-t2:.2f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())

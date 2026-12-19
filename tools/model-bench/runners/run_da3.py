#!/usr/bin/env python3
"""Benchmark runner — Depth Anything 3 (DA3-Small/Base/Large/Giant/Nested/Metric) -> bench output.

Requiere el repo Depth-Anything-3 instalado en el venv activo (sin xformers en ROCm Windows):
    git clone https://github.com/ByteDance-Seed/Depth-Anything-3 D:\\models3d\\Depth-Anything-3
    cd D:\\models3d\\Depth-Anything-3 && pip install -e . --no-deps
    # + deps reales sin xformers (ver guía)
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


def _get(obj, name):
    if isinstance(obj, dict):
        return obj.get(name)
    return getattr(obj, name, None)


def main() -> int:
    ap = argparse.ArgumentParser(description="Depth Anything 3 benchmark runner")
    ap.add_argument("--images", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--scene", default="")
    ap.add_argument("--model-id", default="da3-base")
    ap.add_argument("--model", default="depth-anything/DA3-Base", help="Repo HF DA3-*")
    ap.add_argument("--device", choices=["auto", "cuda", "cpu"], default="auto")
    ap.add_argument("--use-ray-pose", action="store_true")
    ap.add_argument("--variant", default="")
    args = ap.parse_args()

    import torch
    from depth_anything_3.api import DepthAnything3

    device = torch.device(("cuda" if torch.cuda.is_available() else "cpu") if args.device == "auto" else args.device)
    scene = args.scene or Path(args.images).name
    images = list_images(args.images)
    print(f"[da3] {len(images)} vista(s) · device={device} · model={args.model}")

    t0 = time.time()
    model = DepthAnything3.from_pretrained(args.model)
    model = model.to(device=device).eval()
    load_s = time.time() - t0

    kwargs = {}
    if args.use_ray_pose:
        try:
            kwargs["use_ray_pose"] = True
        except Exception:
            pass
    if device.type == "cuda":
        torch.cuda.reset_peak_memory_stats()
    t1 = time.time()
    with torch.no_grad():
        pred = model.inference(images, **kwargs)
    if device.type == "cuda":
        torch.cuda.synchronize()
    infer_s = time.time() - t1
    peak_vram = (
        torch.cuda.max_memory_allocated() / 1e9 if device.type == "cuda" and torch.cuda.is_available() else None
    )

    depth = np.asarray(_get(pred, "depth"), dtype=np.float32)
    conf = _get(pred, "conf")
    intr = _get(pred, "intrinsics")
    extr = _get(pred, "extrinsics")
    imgs = _get(pred, "processed_images")
    poses_c2w = None
    if extr is not None:
        extr = np.asarray(extr, dtype=np.float32)
        if extr.ndim == 2:
            extr = extr[None]
        if extr.shape[-2:] == (3, 4):
            e4 = np.tile(np.eye(4, dtype=np.float32), (extr.shape[0], 1, 1))
            e4[:, :3, :4] = extr
            poses_c2w = np.linalg.inv(e4).astype(np.float32)
        elif extr.shape[-2:] == (4, 4):
            poses_c2w = np.linalg.inv(extr).astype(np.float32)

    out_dir = bench_io.save_run(
        args.out,
        args.model_id,
        scene,
        depth=depth,
        conf=conf,
        intrinsics=intr,
        poses_c2w=poses_c2w,
        images=imgs,
        timings={"load_s": round(load_s, 3), "infer_s": round(infer_s, 3), "peak_vram_gb": peak_vram},
        meta={
            "variant": args.variant or args.model.split("/")[-1],
            "hf_repo": args.model,
            "device": str(device),
            "use_ray_pose": bool(args.use_ray_pose),
            "license": "Apache-2.0"
            if any(k in args.model.upper() for k in ("DA3-SMALL", "DA3-BASE", "DA3METRIC", "DA3MONO"))
            else "CC-BY-NC-4.0",
            "note": "Las métricas de profundidad de DA3 son relativas salvo DA3Metric/DA3Nested.",
        },
        relative_scale=("Metric" not in args.model and "Nested" not in args.model),
    )
    print(f"[da3] OK -> {out_dir} · infer={infer_s:.2f}s · vram={peak_vram or 0:.2f}GB")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Benchmark runner — HunyuanWorld-Mirror / WorldMirror 1.0 -> standardized bench output.

Requiere el repo HunyuanWorld-Mirror clonado y sus dependencias Python (sin gsplat si sólo
se compara nube/depth/poses/normales):
    git clone https://github.com/Tencent-Hunyuan/HunyuanWorld-Mirror D:\\models3d\\HunyuanWorld-Mirror
    cd D:\\models3d\\HunyuanWorld-Mirror && pip install -r requirements.txt   # revisar torch no pise ROCm

Uso:
    python tools/model-bench/runners/run_worldmirror.py \
        --repo D:\\models3d\\HunyuanWorld-Mirror \
        --images tools/model-bench/captures/bench_v1/escritorio \
        --out tools/model-bench/out/bench_v1
"""

from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import bench_io  # type: ignore  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser(description="WorldMirror 1.0 benchmark runner")
    ap.add_argument("--images", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--scene", default="")
    ap.add_argument("--model-id", default="worldmirror-1")
    ap.add_argument("--model", default="tencent/HunyuanWorld-Mirror")
    ap.add_argument("--repo", default="", help="Ruta al repo HunyuanWorld-Mirror (recomendado).")
    ap.add_argument("--device", choices=["auto", "cuda", "cpu"], default="auto")
    ap.add_argument("--target-size", type=int, default=518)
    ap.add_argument("--fps", type=int, default=1)
    ap.add_argument("--variant", default="")
    args = ap.parse_args()

    if args.repo:
        sys.path.insert(0, str(Path(args.repo).resolve()))

    import torch
    from src.models.models.worldmirror import WorldMirror  # type: ignore
    from src.utils.inference_utils import extract_load_and_preprocess_images  # type: ignore

    device = ("cuda" if torch.cuda.is_available() else "cpu") if args.device == "auto" else args.device
    if device == "cuda" and not torch.cuda.is_available():
        raise SystemExit("device=cuda pero torch.cuda.is_available() es False.")
    scene = args.scene or Path(args.images).name
    print(f"[worldmirror1] device={device} · images={args.images}")

    t0 = time.time()
    model = WorldMirror.from_pretrained(args.model).to(device).eval()
    load_s = time.time() - t0
    img_tensor = extract_load_and_preprocess_images(
        Path(args.images), fps=args.fps, target_size=args.target_size
    ).to(device)
    inputs = {"img": img_tensor}
    cond_flags = [0, 0, 0]  # [camera_pose, depth, intrinsics]

    if device == "cuda":
        torch.cuda.reset_peak_memory_stats()
    t1 = time.time()
    with torch.no_grad():
        predictions = model(views=inputs, cond_flags=cond_flags)
    if device == "cuda":
        torch.cuda.synchronize()
    infer_s = time.time() - t1
    peak_vram = (
        torch.cuda.max_memory_allocated() / 1e9 if device == "cuda" and torch.cuda.is_available() else None
    )

    def _first(key):
        v = predictions.get(key) if isinstance(predictions, dict) else getattr(predictions, key, None)
        if v is None:
            return None
        if isinstance(v, (list, tuple)):
            v = v[0]
        if hasattr(v, "detach"):
            return v.detach().float().cpu().numpy()
        return np.asarray(v, dtype=np.float32)

    depth = _first("depth")
    if depth is not None and depth.ndim == 4 and depth.shape[-1] == 1:
        depth = depth[..., 0]
    conf = _first("depth_conf")
    if conf is not None and conf.ndim == 4 and conf.shape[-1] == 1:
        conf = conf[..., 0]
    intr = _first("camera_intrs")
    poses = _first("camera_poses")
    pts = _first("pts3d")
    normals = _first("normals")
    if normals is not None and normals.ndim == 4 and normals.shape[-1] == 1:
        normals = normals[..., 0]

    out_dir = bench_io.save_run(
        args.out,
        args.model_id,
        scene,
        depth=depth,
        conf=conf,
        intrinsics=intr,
        poses_c2w=poses,
        points_world=pts,
        timings={"load_s": round(load_s, 3), "infer_s": round(infer_s, 3), "peak_vram_gb": peak_vram},
        meta={
            "variant": args.variant or "WorldMirror-1",
            "hf_repo": args.model,
            "device": device,
            "license": "Tencent HunyuanWorld-Mirror Community License (revisar territorio/MAU)",
            "has_normals": normals is not None,
        },
        relative_scale=True,
    )
    print(f"[worldmirror1] OK -> {out_dir} · infer={infer_s:.2f}s · vram={peak_vram or 0:.2f}GB")
    return 0


if __name__ == "__main__":
    sys.exit(main())

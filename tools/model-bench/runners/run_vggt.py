#!/usr/bin/env python3
"""Benchmark runner — VGGT-1B / VGGT-1B-Commercial -> standardized bench output.

Requiere el repo VGGT en PYTHONPATH (recomendado clonarlo en D:\\models3d\\vggt):
    git clone https://github.com/facebookresearch/vggt D:\\models3d\\vggt
    pip install einops safetensors   # torch/torchvision ya provistos por ROCm

Notas ROCm/Windows:
  - No hace falta flash-attn.
  - Se usa bfloat16 si torch.cuda.is_bf16_supported() (True en esta RX 6800 XT), si no float16.
  - El checkpoint comercial requiere haber aceptado la licencia en HF y `hf auth login`.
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
    ap = argparse.ArgumentParser(description="VGGT benchmark runner")
    ap.add_argument("--images", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--scene", default="")
    ap.add_argument("--model-id", default="vggt-1b")
    ap.add_argument("--model", default="facebook/VGGT-1B")
    ap.add_argument("--repo", default="", help="Ruta al repo VGGT clonado (se agrega a sys.path).")
    ap.add_argument("--device", choices=["auto", "cuda", "cpu"], default="auto")
    ap.add_argument("--variant", default="")
    args = ap.parse_args()

    if args.repo:
        sys.path.insert(0, str(Path(args.repo).resolve()))

    import torch
    from vggt.models.vggt import VGGT
    from vggt.utils.load_fn import load_and_preprocess_images
    from vggt.utils.pose_enc import pose_encoding_to_extri_intri

    device = ("cuda" if torch.cuda.is_available() else "cpu") if args.device == "auto" else args.device
    if device == "cuda" and not torch.cuda.is_available():
        raise SystemExit("device=cuda pero torch.cuda.is_available() es False.")
    scene = args.scene or Path(args.images).name
    image_names = list_images(args.images)
    print(f"[vggt] {len(image_names)} vista(s) · device={device} · model={args.model}")

    t0 = time.time()
    model = VGGT.from_pretrained(args.model).to(device).eval()
    load_s = time.time() - t0

    images = load_and_preprocess_images(image_names).to(device)
    dtype = torch.float16
    if device == "cuda":
        try:
            if torch.cuda.is_bf16_supported():
                dtype = torch.bfloat16
        except Exception:
            pass
    else:
        dtype = None

    if device == "cuda":
        torch.cuda.reset_peak_memory_stats()
    t1 = time.time()
    with torch.no_grad():
        if device == "cuda":
            try:
                ctx = torch.amp.autocast("cuda", dtype=dtype)
            except Exception:
                ctx = torch.cuda.amp.autocast(dtype=dtype)
            with ctx:
                predictions = model(images)
        else:
            predictions = model(images)
    if device == "cuda":
        torch.cuda.synchronize()
    infer_s = time.time() - t1
    peak_vram = (
        torch.cuda.max_memory_allocated() / 1e9 if device == "cuda" and torch.cuda.is_available() else None
    )

    extrinsic, intrinsic = pose_encoding_to_extri_intri(predictions["pose_enc"], images.shape[-2:])
    extr = extrinsic.detach().float().cpu().numpy()
    intr = intrinsic.detach().float().cpu().numpy()
    if extr.ndim == 4:
        extr = extr[0]
    if intr.ndim == 4:
        intr = intr[0]
    depth = predictions["depth"].detach().float().cpu().numpy()
    conf = predictions["depth_conf"].detach().float().cpu().numpy()
    if depth.ndim == 4 and depth.shape[-1] == 1:
        depth = depth[..., 0]
    pts = predictions.get("world_points")
    if pts is not None:
        pts = pts.detach().float().cpu().numpy()
    else:
        try:
            from vggt.utils.geometry import unproject_depth_map_to_point_map

            pts = unproject_depth_map_to_point_map(depth, extr, intr)
        except Exception:
            pts = None
    poses_c2w = None
    if extr.ndim == 3 and extr.shape[-2:] == (3, 4):
        e4 = np.tile(np.eye(4, dtype=np.float32), (extr.shape[0], 1, 1))
        e4[:, :3, :4] = extr
        poses_c2w = np.linalg.inv(e4).astype(np.float32)

    out_dir = bench_io.save_run(
        args.out,
        args.model_id,
        scene,
        depth=depth,
        conf=conf,
        intrinsics=intr,
        poses_c2w=poses_c2w,
        points_world=pts,
        timings={"load_s": round(load_s, 3), "infer_s": round(infer_s, 3), "peak_vram_gb": peak_vram},
        meta={
            "variant": args.variant or args.model.split("/")[-1],
            "hf_repo": args.model,
            "device": device,
            "license": "VGGT License v1 (comercial)" if "Commercial" in args.model else "CC-BY-NC-4.0",
        },
        relative_scale=True,
    )
    print(f"[vggt] OK -> {out_dir} · infer={infer_s:.2f}s · vram={peak_vram or 0:.2f}GB")
    return 0


if __name__ == "__main__":
    sys.exit(main())

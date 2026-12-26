#!/usr/bin/env python3
"""Benchmark runner — π³ (Pi3) / Pi3X -> standardized bench output.

Requiere el repo Pi3 clonado e instalado en el venv activo:
    git clone https://github.com/yyfz/Pi3 D:\\models3d\\Pi3
    cd D:\\models3d\\Pi3 && pip install -e .   (o pip install -r requirements.txt)

Salidas Pi3/Pi3X: pointmaps locales/globales, confianza y poses c2w afines.
No devuelven intrínsecos pinhole (intrinsics=None); depth = local_points[...,2].
Pi3X agrega condicionamiento y escala métrica aproximada.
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
    ap = argparse.ArgumentParser(description="Pi3 / Pi3X benchmark runner")
    ap.add_argument("--images", required=True, help="Carpeta de imágenes de la escena.")
    ap.add_argument("--out", required=True)
    ap.add_argument("--scene", default="")
    ap.add_argument("--model-id", default="pi3x")
    ap.add_argument("--model", default="yyfz233/Pi3X", help="yyfz233/Pi3 o yyfz233/Pi3X")
    ap.add_argument("--device", choices=["auto", "cuda", "cpu"], default="auto")
    ap.add_argument("--interval", type=int, default=1)
    ap.add_argument("--variant", default="")
    args = ap.parse_args()

    import torch
    from pi3.utils.basic import load_images_as_tensor

    is_x = "pi3x" in args.model.lower()
    if is_x:
        from pi3.models.pi3x import Pi3X as ModelClass
    else:
        from pi3.models.pi3 import Pi3 as ModelClass  # type: ignore

    device = ("cuda" if torch.cuda.is_available() else "cpu") if args.device == "auto" else args.device
    if device == "cuda" and not torch.cuda.is_available():
        raise SystemExit("device=cuda pero torch.cuda.is_available() es False.")
    scene = args.scene or Path(args.images).name
    print(f"[pi3] {args.model} · device={device} · images={args.images}")

    t0 = time.time()
    model = ModelClass.from_pretrained(args.model).to(device).eval()
    load_s = time.time() - t0

    imgs = load_images_as_tensor(args.images, interval=args.interval).to(device)
    if imgs.ndim == 4:
        batch = imgs[None]
    else:
        batch = imgs
    dtype = torch.float16
    if device == "cuda":
        try:
            if torch.cuda.is_bf16_supported():
                dtype = torch.bfloat16
        except Exception:
            pass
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
                results = model(batch)
        else:
            results = model(batch)
    if device == "cuda":
        torch.cuda.synchronize()
    infer_s = time.time() - t1
    peak_vram = (
        torch.cuda.max_memory_allocated() / 1e9 if device == "cuda" and torch.cuda.is_available() else None
    )

    def _n(key):
        v = results.get(key) if isinstance(results, dict) else getattr(results, key, None)
        if v is None:
            return None
        return v.detach().float().cpu().numpy()

    local_points = _n("local_points")
    points = _n("points")
    conf = _n("conf")
    poses = _n("camera_poses")
    if local_points is not None and local_points.ndim == 5 and local_points.shape[0] == 1:
        local_points = local_points[0]
    if points is not None and points.ndim == 5 and points.shape[0] == 1:
        points = points[0]
    if poses is not None and poses.ndim == 4 and poses.shape[0] == 1:
        poses = poses[0]
    if conf is not None and conf.ndim == 5 and conf.shape[0] == 1:
        conf = conf[0]
        if conf.shape[-1] == 1:
            conf = conf[..., 0]
        conf = 1.0 / (1.0 + np.exp(-np.clip(conf, -30, 30)))
    depth = local_points[..., 2] if local_points is not None else None

    out_dir = bench_io.save_run(
        args.out,
        args.model_id,
        scene,
        depth=depth,
        conf=conf,
        intrinsics=None,
        poses_c2w=poses,
        points_world=points,
        timings={"load_s": round(load_s, 3), "infer_s": round(infer_s, 3), "peak_vram_gb": peak_vram},
        meta={
            "variant": args.variant or args.model.split("/")[-1],
            "hf_repo": args.model,
            "device": device,
            "license": "CC-BY-NC-4.0 (weights)",
            "note": "Pi3 no devuelve intrínsecos; escala afín/no métrica (Pi3X aprox. métrica).",
        },
        relative_scale=True,
    )
    print(f"[pi3] OK -> {out_dir} · infer={infer_s:.2f}s · vram={peak_vram or 0:.2f}GB")
    return 0


if __name__ == "__main__":
    sys.exit(main())

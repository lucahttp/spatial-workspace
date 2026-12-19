#!/usr/bin/env python3
"""Standardized output helpers for the multi-model 3D quality benchmark.

Every model runner should call ``save_run(...)`` so results end up with the same
layout and can be compared by ``bench_metrics.py`` and loaded by Godot viewers.

Output layout (under results_root, e.g. tools/model-bench/out/bench_v1):

    <model_id>/<scene>/
        predictions.npz  # depth, conf, intrinsics, poses_c2w, points_world...
        run.json         # model_id, scene, timings, device, versions, meta
        pointcloud.ply   # colored cloud (if depth/points available)
        scene.glb        # optional GLB point cloud via trimesh
        depth_00.png ... # colorized depth per view (optional)

Array conventions (OpenCV cameras: +X right, +Y down, +Z forward):
    depth        [N, H, W]      float16/float32 in model native scale
    conf         [N, H, W]      float16/float32 (optional)
    intrinsics   [N, 3, 3]      float32, pixels at prediction resolution
    poses_c2w    [N, 4, 4]      float32, cam2world OpenCV
    points_world [K, 3]         float16, optional (subsampled if huge)
    points_colors[K, 3]         uint8, optional
"""

from __future__ import annotations

import json
import platform
import sys
import time
from pathlib import Path
from typing import Any

import numpy as np

MAX_CLOUD_POINTS = 300_000
MAX_NPZ_POINTS = 2_000_000


def _to_numpy(x: Any, dtype: np.dtype | type | None = None) -> np.ndarray | None:
    if x is None:
        return None
    try:
        import torch  # type: ignore

        if isinstance(x, torch.Tensor):
            x = x.detach().float().cpu().numpy()
    except Exception:
        pass
    arr = np.asarray(x)
    if dtype is not None:
        arr = arr.astype(dtype)
    return arr


def _as_views(a: np.ndarray | None, *, squeeze_last: bool = False) -> np.ndarray | None:
    if a is None:
        return None
    if squeeze_last and a.ndim == 4 and a.shape[-1] == 1:
        a = a[..., 0]
    if a.ndim == 2:
        a = a[None]
    return a


def _normalize_depth(depth: Any) -> np.ndarray | None:
    a = _as_views(_to_numpy(depth, np.float32), squeeze_last=True)
    if a is None:
        return None
    if a.ndim != 3:
        raise ValueError(f"depth must be [N,H,W] or [N,H,W,1]; got {a.shape}")
    return a


def _normalize_conf(conf: Any) -> np.ndarray | None:
    a = _as_views(_to_numpy(conf, np.float32), squeeze_last=True)
    if a is None:
        return None
    if a.ndim == 4:
        a = a[..., 0]
    return a


def _normalize_intrinsics(k: Any) -> np.ndarray | None:
    a = _to_numpy(k, np.float32)
    if a is None:
        return None
    if a.ndim == 2:
        a = a[None]
    if a.ndim != 3 or a.shape[-2:] != (3, 3):
        raise ValueError(f"intrinsics must be [N,3,3]; got {a.shape}")
    return a


def _normalize_poses(p: Any) -> np.ndarray | None:
    a = _to_numpy(p, np.float32)
    if a is None:
        return None
    if a.ndim == 2:
        a = a[None]
    if a.ndim != 3 or a.shape[-2:] != (4, 4):
        raise ValueError(f"poses_c2w must be [N,4,4]; got {a.shape}")
    return a


def _subsample_indices(n: int, max_points: int) -> np.ndarray:
    if n <= max_points:
        return np.arange(n)
    return np.linspace(0, n - 1, max_points).astype(np.int64)


def _flatten_cloud(
    points: Any,
    colors: Any = None,
    *,
    max_points: int = MAX_CLOUD_POINTS,
    fit_colors: bool = False,
) -> tuple[np.ndarray | None, np.ndarray | None]:
    pts = _to_numpy(points, np.float32)
    if pts is None:
        return None, None
    if pts.shape[-1] != 3 and pts.ndim >= 2 and pts.shape[1] == 3:
        pts = np.moveaxis(pts, 1, -1)
    flat_shape = pts.shape[:-1]
    pts = pts.reshape(-1, 3)

    cols = None
    if colors is not None:
        c = _to_numpy(colors)
        if c is not None:
            if c.dtype != np.uint8:
                c = c.astype(np.float32)
                if c.size and float(np.nanmax(c)) <= 1.5:
                    c = c * 255.0
                c = np.clip(c, 0, 255).astype(np.uint8)
            if c.shape[:-1] == flat_shape and c.shape[-1] in (3, 4):
                c = c.reshape(-1, c.shape[-1])[:, :3]
            else:
                c = None

    valid = np.isfinite(pts).all(axis=1)
    idx_valid = np.nonzero(valid)[0]
    if idx_valid.size == 0:
        return np.zeros((0, 3), np.float32), (np.zeros((0, 3), np.uint8) if cols is not None else None)

    if idx_valid.size > max_points:
        sub = np.linspace(0, idx_valid.size - 1, max_points).astype(np.int64)
        idx = idx_valid[sub]
    else:
        idx = idx_valid

    pts = pts[idx]
    if cols is not None:
        cols = cols[idx] if idx.max() < cols.shape[0] else None
    return pts, cols


def derive_world_points(
    depth: np.ndarray,
    intrinsics: np.ndarray,
    poses_c2w: np.ndarray,
    images: np.ndarray | None = None,
    *,
    stride: int = 4,
    max_points: int = MAX_CLOUD_POINTS,
) -> tuple[np.ndarray | None, np.ndarray | None]:
    """Unproject depth maps (OpenCV pinhole) into a subsampled world cloud."""
    if depth is None or intrinsics is None or poses_c2w is None:
        return None, None
    if depth.ndim != 3:
        return None, None
    n, h, w = depth.shape
    if intrinsics.shape[0] < n or poses_c2w.shape[0] < n:
        return None, None
    ys = np.arange(0, h, stride)
    xs = np.arange(0, w, stride)
    if ys.size == 0 or xs.size == 0:
        return None, None
    vv, uu = np.meshgrid(ys, xs, indexing="ij")
    uu = uu.reshape(-1).astype(np.float32)
    vv = vv.reshape(-1).astype(np.float32)
    pts_all = []
    cols_all = []
    for i in range(n):
        z = depth[i, vv.astype(np.int64), uu.astype(np.int64)]
        k = intrinsics[min(i, intrinsics.shape[0] - 1)]
        fx, fy = float(k[0, 0]), float(k[1, 1])
        cx, cy = float(k[0, 2]), float(k[1, 2])
        if fx == 0.0 or fy == 0.0:
            continue
        x = (uu - cx) / fx * z
        y = (vv - cy) / fy * z
        p_cam = np.stack([x, y, z], axis=-1)
        pose = poses_c2w[min(i, poses_c2w.shape[0] - 1)]
        p_world = p_cam @ pose[:3, :3].T + pose[:3, 3]
        valid = np.isfinite(p_world).all(axis=1) & (z > 0)
        p_world = p_world[valid]
        if p_world.size == 0:
            continue
        pts_all.append(p_world)
        if images is not None and images.ndim == 4 and i < images.shape[0]:
            img = images[i]
            if img.shape[0] == h and img.shape[1] == w:
                c = img[vv[valid].astype(np.int64), uu[valid].astype(np.int64), :3]
                cols_all.append(c.astype(np.uint8))
            else:
                cols_all.append(None)
        else:
            cols_all.append(None)
    if not pts_all:
        return None, None
    pts = np.concatenate(pts_all, axis=0)
    if any(c is None for c in cols_all):
        cols = None
    else:
        cols = np.concatenate(cols_all, axis=0)
    return _flatten_cloud(pts, cols, max_points=max_points)


def export_ply(points: np.ndarray, colors: np.ndarray | None, path: Path) -> None:
    """Binary little-endian PLY point cloud."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    n = int(points.shape[0])
    if n == 0:
        return
    if colors is None or colors.shape[0] != n:
        colors = np.full((n, 3), 200, dtype=np.uint8)
    arr = np.empty(
        n,
        dtype=[("x", "<f4"), ("y", "<f4"), ("z", "<f4"), ("red", "u1"), ("green", "u1"), ("blue", "u1")],
    )
    arr["x"] = points[:, 0]
    arr["y"] = points[:, 1]
    arr["z"] = points[:, 2]
    arr["red"] = colors[:, 0]
    arr["green"] = colors[:, 1]
    arr["blue"] = colors[:, 2]
    header = (
        "ply\n"
        "format binary_little_endian 1.0\n"
        f"element vertex {n}\n"
        "property float x\nproperty float y\nproperty float z\n"
        "property uchar red\nproperty uchar green\nproperty uchar blue\n"
        "end_header\n"
    ).encode("ascii")
    with open(path, "wb") as f:
        f.write(header)
        arr.tofile(f)


def export_glb(points: np.ndarray, colors: np.ndarray | None, path: Path) -> bool:
    try:
        import trimesh  # type: ignore
    except Exception:
        return False
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        cloud = trimesh.PointCloud(vertices=points, colors=colors)
        cloud.export(file_obj=path)
        return True
    except Exception:
        return False


def export_depth_png(depth: np.ndarray, path: Path) -> bool:
    """Colorized 8-bit depth preview (best effort, needs cv2 or PIL)."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    valid = np.isfinite(depth) & (depth > 0)
    if not valid.any():
        return False
    lo, hi = np.percentile(depth[valid], [2, 98])
    if hi <= lo:
        hi = lo + 1e-6
    norm = np.clip((depth - lo) / (hi - lo), 0, 1)
    norm[~valid] = 0
    try:
        import cv2  # type: ignore

        col = cv2.applyColorMap((norm * 255).astype(np.uint8), cv2.COLORMAP_TURBO)
        col[~valid] = 0
        cv2.imwrite(str(path), col)
        return True
    except Exception:
        pass
    try:
        from PIL import Image  # type: ignore

        Image.fromarray((norm * 255).astype(np.uint8)).save(path)
        return True
    except Exception:
        return False


def _versions() -> dict[str, Any]:
    info: dict[str, Any] = {
        "python": platform.python_version(),
        "platform": platform.platform(),
        "numpy": np.__version__,
    }
    try:
        import torch  # type: ignore

        info["torch"] = torch.__version__
        info["torch_hip"] = getattr(torch.version, "hip", None)
        info["torch_cuda"] = getattr(torch.version, "cuda", None)
        info["cuda_available"] = bool(torch.cuda.is_available())
        if torch.cuda.is_available():
            try:
                info["gpu_name"] = torch.cuda.get_device_name(0)
            except Exception:
                pass
    except Exception:
        pass
    return info


def save_run(
    results_root: str | Path,
    model_id: str,
    scene: str,
    *,
    depth: Any = None,
    conf: Any = None,
    intrinsics: Any = None,
    poses_c2w: Any = None,
    points_world: Any = None,
    points_colors: Any = None,
    images: Any = None,
    timings: dict[str, Any] | None = None,
    meta: dict[str, Any] | None = None,
    relative_scale: bool | None = None,
    export_cloud: bool = True,
    export_depths: bool = True,
) -> Path:
    """Persist one model/scene run in the standardized benchmark layout."""
    out = Path(results_root) / model_id / scene
    out.mkdir(parents=True, exist_ok=True)

    d = _normalize_depth(depth)
    c = _normalize_conf(conf)
    k = _normalize_intrinsics(intrinsics)
    p = _normalize_poses(poses_c2w)
    imgs = _to_numpy(images)
    if imgs is not None and imgs.dtype != np.uint8:
        if float(np.nanmax(imgs)) <= 1.5:
            imgs = (np.clip(imgs, 0, 1) * 255).astype(np.uint8)
        else:
            imgs = np.clip(imgs, 0, 255).astype(np.uint8)

    arrays: dict[str, np.ndarray] = {}
    if d is not None:
        arrays["depth"] = d.astype(np.float16)
    if c is not None:
        arrays["conf"] = c.astype(np.float16)
    if k is not None:
        arrays["intrinsics"] = k.astype(np.float32)
    if p is not None:
        arrays["poses_c2w"] = p.astype(np.float32)
    if imgs is not None:
        arrays["images"] = imgs

    pts: np.ndarray | None = None
    cols: np.ndarray | None = None
    if points_world is not None:
        pts, cols = _flatten_cloud(
            points_world,
            points_colors if points_colors is not None else imgs,
            max_points=MAX_NPZ_POINTS,
            fit_colors=True,
        )
    if (pts is None or pts.size == 0) and d is not None and k is not None and p is not None:
        pts, cols = derive_world_points(d, k, p, imgs, stride=4, max_points=MAX_CLOUD_POINTS)
    elif pts is not None and pts.shape[0] > MAX_CLOUD_POINTS:
        # Keep the npz copy; subsample only the viewer export below.
        pass
    if pts is not None and pts.size > 0:
        arrays["points_world"] = pts[:MAX_NPZ_POINTS].astype(np.float16)
        if cols is not None and cols.shape[0] >= arrays["points_world"].shape[0]:
            arrays["points_colors"] = cols[: arrays["points_world"].shape[0]]

    np.savez_compressed(out / "predictions.npz", **arrays)

    if export_cloud and pts is not None and pts.size > 0:
        idx = _subsample_indices(pts.shape[0], MAX_CLOUD_POINTS)
        export_ply(pts[idx], cols[idx] if cols is not None else None, out / "pointcloud.ply")
        export_glb(pts[idx], cols[idx] if cols is not None else None, out / "scene.glb")

    if export_depths and d is not None:
        for i in range(d.shape[0]):
            export_depth_png(d[i], out / f"depth_{i:02d}.png")

    run = {
        "model_id": model_id,
        "scene": scene,
        "created_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "timings": timings or {},
        "meta": meta or {},
        "relative_scale": relative_scale,
        "n_views": int(d.shape[0]) if d is not None else (int(p.shape[0]) if p is not None else None),
        "depth_shape": list(d.shape) if d is not None else None,
        "has_intrinsics": k is not None,
        "has_poses": p is not None,
        "cloud_points": int(pts.shape[0]) if pts is not None else 0,
        "versions": _versions(),
    }
    (out / "run.json").write_text(json.dumps(run, indent=2, ensure_ascii=False), encoding="utf-8")
    return out


if __name__ == "__main__":
    # Tiny smoke test
    import tempfile

    with tempfile.TemporaryDirectory() as tmp:
        rng = np.random.default_rng(0)
        depth = rng.uniform(1.0, 3.0, size=(2, 32, 48)).astype(np.float32)
        k = np.array([[[40.0, 0.0, 24.0], [0.0, 40.0, 16.0], [0.0, 0.0, 1.0]]] * 2)
        p = np.stack([np.eye(4), np.eye(4)]).astype(np.float32)
        img = rng.integers(0, 255, size=(2, 32, 48, 3), dtype=np.uint8)
        out = save_run(tmp, "demo", "scene", depth=depth, intrinsics=k, poses_c2w=p, images=img)
        print("wrote", out, sorted(x.name for x in out.iterdir()))
        with np.load(out / "predictions.npz") as loaded:
            print({key: loaded[key].shape for key in loaded.files})

#!/usr/bin/env python3
"""Metrics + comparison table for the multi-model 3D quality benchmark.

Reads the standardized layout written by ``bench_io.save_run``:

    <results_dir>/<model_id>/<scene>/predictions.npz
    <results_dir>/<model_id>/<scene>/run.json

Computes two kinds of metrics:

A) Sin ground truth (capturas webcam reales):
   - depth_coverage: fracción de píxeles con profundidad válida (>0, finita)
   - warp_relerr / warp_overlap: consistencia multi-vista sin GT. Reproyecta
     la nube de cada vista a la siguiente usando poses+intrínsecos predichos y
     compara la profundidad esperada contra la profundidad predicha
     (mediana del error relativo; menor es mejor, 0 = perfecto).
   - tiempo, VRAM, resolución y vistas (leídos de run.json)

B) Con ground truth opcional (--gt-dir/<scene>.npz con claves opcionales
   'depth' [N,H,W], 'poses_c2w' [N,4,4], 'intrinsics' [N,3,3]):
   - AbsRel / RMSE / δ1.25 / δ1.05 (con alineación escalar mediana y sin ella)
   - RRE / RTE / ATE (Sim(3) alineado, Umeyama) entre poses predichas y GT.

Usage:
    python tools/model-bench/bench_metrics.py --results-dir tools/model-bench/out/bench_v1
    python tools/model-bench/bench_metrics.py --results-dir ... --gt-dir captures/bench_v1_gt
    python tools/model-bench/bench_metrics.py --self-test
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import sys
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import numpy as np


# ---------------------------------------------------------------------------
# Basic geometry
# ---------------------------------------------------------------------------

def _resize_nearest(depth: np.ndarray, target_h: int, target_w: int) -> np.ndarray:
    h, w = depth.shape[-2:]
    if (h, w) == (target_h, target_w):
        return depth
    ys = np.clip(np.round(np.linspace(0, h - 1, target_h)).astype(np.int64), 0, h - 1)
    xs = np.clip(np.round(np.linspace(0, w - 1, target_w)).astype(np.int64), 0, w - 1)
    return depth[..., ys[:, None], xs[None, :]]


def _rot_error_deg(r_gt: np.ndarray, r_pred: np.ndarray) -> float:
    rel = r_gt.T @ r_pred
    c = (float(np.trace(rel)) - 1.0) / 2.0
    c = max(-1.0, min(1.0, c))
    return float(math.degrees(math.acos(c)))


def _trans_dir_error_deg(t_gt: np.ndarray, t_pred: np.ndarray) -> float | None:
    ng, np_ = float(np.linalg.norm(t_gt)), float(np.linalg.norm(t_pred))
    if ng < 1e-8 or np_ < 1e-8:
        return None
    c = float(np.dot(t_gt, t_pred) / (ng * np_))
    c = max(-1.0, min(1.0, c))
    return float(math.degrees(math.acos(c)))


def _umeyama_sim3(src: np.ndarray, dst: np.ndarray) -> tuple[float, np.ndarray, np.ndarray]:
    """Similarity transform mapping src -> dst (N,3)."""
    n = src.shape[0]
    mu_s = src.mean(axis=0)
    mu_d = dst.mean(axis=0)
    s = src - mu_s
    d = dst - mu_d
    var_s = float(np.mean(np.sum(s * s, axis=1)))
    if var_s < 1e-12:
        return 1.0, np.eye(3), mu_d - mu_s
    cov = (d.T @ s) / n
    u, sig, vt = np.linalg.svd(cov)
    e = np.eye(3)
    if np.linalg.det(u) * np.linalg.det(vt) < 0:
        e[2, 2] = -1.0
    r = u @ e @ vt
    scale = float(np.sum(sig * np.diag(e)) / var_s)
    t = mu_d - scale * (r @ mu_s)
    return scale, r, t


def pose_metrics(
    pred_poses_c2w: np.ndarray, gt_poses_c2w: np.ndarray
) -> dict[str, float | None]:
    out: dict[str, float | None] = {"rre_deg": None, "rte_deg": None, "ate": None, "n_pose_views": 0}
    if pred_poses_c2w is None or gt_poses_c2w is None:
        return out
    n = min(len(pred_poses_c2w), len(gt_poses_c2w))
    if n < 2:
        return out
    pred = np.asarray(pred_poses_c2w[:n], dtype=np.float64)
    gt = np.asarray(gt_poses_c2w[:n], dtype=np.float64)
    rres, rtes = [], []
    for i in range(n):
        for j in range(i + 1, n):
            rel_p = np.linalg.inv(pred[i]) @ pred[j]
            rel_g = np.linalg.inv(gt[i]) @ gt[j]
            rres.append(_rot_error_deg(rel_g[:3, :3], rel_p[:3, :3]))
            te = _trans_dir_error_deg(rel_g[:3, 3], rel_p[:3, 3])
            if te is not None:
                rtes.append(te)
    out["rre_deg"] = float(np.mean(rres)) if rres else None
    out["rte_deg"] = float(np.mean(rtes)) if rtes else None
    out["n_pose_views"] = n
    centers_p = pred[:, :3, 3]
    centers_g = gt[:, :3, 3]
    if n >= 3:
        scale, r, t = _umeyama_sim3(centers_p, centers_g)
        aligned = (scale * (r @ centers_p.T)).T + t
        out["ate"] = float(np.sqrt(np.mean(np.sum((aligned - centers_g) ** 2, axis=1))))
    return out


def depth_metrics(pred: np.ndarray, gt: np.ndarray) -> dict[str, float | None]:
    out: dict[str, float | None] = {
        "absrel_raw": None,
        "absrel_aligned": None,
        "rmse_aligned": None,
        "delta1_25": None,
        "delta1_05": None,
        "depth_scale": None,
    }
    if pred is None or gt is None:
        return out
    p = np.asarray(pred, dtype=np.float64)
    g = np.asarray(gt, dtype=np.float64)
    if p.ndim == 2:
        p = p[None]
    if g.ndim == 2:
        g = g[None]
    if g.ndim == 4 and g.shape[-1] == 1:
        g = g[..., 0]
    if p.ndim == 4 and p.shape[-1] == 1:
        p = p[..., 0]
    if p.ndim != 3 or g.ndim != 3:
        return out
    n = min(p.shape[0], g.shape[0])
    raw_abs, al_abs, al_rmse, d125, d105, scales = [], [], [], [], [], []
    for i in range(n):
        gi = _resize_nearest(g[i], p.shape[1], p.shape[2])
        pi = p[i]
        valid = np.isfinite(pi) & np.isfinite(gi) & (pi > 0) & (gi > 0)
        if valid.sum() < 16:
            continue
        pv = pi[valid]
        gv = gi[valid]
        raw_abs.append(float(np.mean(np.abs(pv - gv) / np.maximum(gv, 1e-8))))
        ratio = float(np.median(gv / np.maximum(pv, 1e-8)))
        if not np.isfinite(ratio) or ratio <= 0:
            continue
        pa = pv * ratio
        scales.append(ratio)
        al_abs.append(float(np.mean(np.abs(pa - gv) / np.maximum(gv, 1e-8))))
        al_rmse.append(float(np.sqrt(np.mean((pa - gv) ** 2))))
        rel = np.maximum(pa / np.maximum(gv, 1e-8), gv / np.maximum(pa, 1e-8))
        d125.append(float(np.mean(rel < 1.25)))
        d105.append(float(np.mean(rel < 1.05)))
    if al_abs:
        out["absrel_raw"] = float(np.mean(raw_abs))
        out["absrel_aligned"] = float(np.mean(al_abs))
        out["rmse_aligned"] = float(np.mean(al_rmse))
        out["delta1_25"] = float(np.mean(d125))
        out["delta1_05"] = float(np.mean(d105))
        out["depth_scale"] = float(np.median(scales))
    return out


def multiview_consistency(
    depth: np.ndarray,
    intrinsics: np.ndarray,
    poses_c2w: np.ndarray,
    *,
    stride: int = 4,
    max_rel: float = 0.5,
) -> dict[str, float | None]:
    """Reproject view i -> view i+1 and compare expected vs predicted depth.

    Requires pinhole intrinsics and camera poses. Returns median relative depth
    disagreement on overlapping visible pixels (lower = more consistent) and the
    overlap fraction of sampled pixels.
    """
    out: dict[str, float | None] = {"warp_relerr": None, "warp_overlap": None}
    if depth is None or intrinsics is None or poses_c2w is None:
        return out
    if depth.ndim != 3 or depth.shape[0] < 2 or intrinsics.ndim != 3 or poses_c2w.ndim != 3:
        return out
    n, h, w = depth.shape
    if intrinsics.shape[0] < n or poses_c2w.shape[0] < n:
        return out
    ys = np.arange(0, h, stride)
    xs = np.arange(0, w, stride)
    if ys.size == 0 or xs.size == 0:
        return out
    vv, uu = np.meshgrid(ys, xs, indexing="ij")
    uu = uu.reshape(-1).astype(np.float64)
    vv = vv.reshape(-1).astype(np.float64)
    rels: list[np.ndarray] = []
    overlap_num = 0
    total = 0
    for i in range(n - 1):
        j = i + 1
        di = depth[i, vv.astype(np.int64), uu.astype(np.int64)].astype(np.float64)
        valid = np.isfinite(di) & (di > 0)
        total += int(di.size)
        if valid.sum() < 16:
            continue
        ki = intrinsics[i].astype(np.float64)
        kj = intrinsics[j].astype(np.float64)
        fx_i, fy_i, cx_i, cy_i = ki[0, 0], ki[1, 1], ki[0, 2], ki[1, 2]
        if fx_i == 0 or fy_i == 0 or kj[0, 0] == 0 or kj[1, 1] == 0:
            continue
        u = uu[valid]
        v = vv[valid]
        z = di[valid]
        p_cam = np.stack([(u - cx_i) / fx_i * z, (v - cy_i) / fy_i * z, z], axis=-1)
        pi_pose = poses_c2w[i].astype(np.float64)
        pj_pose = poses_c2w[j].astype(np.float64)
        p_world = p_cam @ pi_pose[:3, :3].T + pi_pose[:3, 3]
        p_cam_j = (p_world - pj_pose[:3, 3]) @ pj_pose[:3, :3]  # R^T (p - t)
        zj = p_cam_j[:, 2]
        ok = zj > 1e-6
        if ok.sum() < 8:
            continue
        uj = kj[0, 0] * p_cam_j[:, 0] / np.maximum(zj, 1e-9) + kj[0, 2]
        vj = kj[1, 1] * p_cam_j[:, 1] / np.maximum(zj, 1e-9) + kj[1, 2]
        ui = np.round(uj).astype(np.int64)
        vi = np.round(vj).astype(np.int64)
        ok &= (ui >= 0) & (ui < w) & (vi >= 0) & (vi < h)
        if ok.sum() < 8:
            continue
        d_j = depth[j, vi[ok], ui[ok]].astype(np.float64)
        z_proj = zj[ok]
        vis = np.isfinite(d_j) & (d_j > 0) & (z_proj <= d_j * 1.08)
        if vis.sum() < 8:
            continue
        rel = np.abs(z_proj[vis] - d_j[vis]) / np.maximum(d_j[vis], 1e-8)
        rel = rel[np.isfinite(rel)]
        if rel.size:
            rels.append(rel)
            overlap_num += int(vis.sum())
    if rels:
        allrel = np.concatenate(rels)
        # Robust median + trimmed mean (ignore extreme occlusions/outliers > 2x)
        allrel = allrel[allrel < 2.0]
        if allrel.size:
            out["warp_relerr"] = float(np.median(allrel))
    out["warp_overlap"] = float(overlap_num / max(total, 1))
    return out


# ---------------------------------------------------------------------------
# Result scanning
# ---------------------------------------------------------------------------

@dataclass
class Row:
    model: str
    scene: str
    n_views: int | None = None
    infer_s: float | None = None
    total_s: float | None = None
    peak_vram_gb: float | None = None
    depth_h: int | None = None
    depth_w: int | None = None
    depth_coverage: float | None = None
    warp_relerr: float | None = None
    warp_overlap: float | None = None
    absrel_raw: float | None = None
    absrel_aligned: float | None = None
    rmse_aligned: float | None = None
    delta1_25: float | None = None
    delta1_05: float | None = None
    depth_scale: float | None = None
    rre_deg: float | None = None
    rte_deg: float | None = None
    ate: float | None = None
    note: str = ""


FIELDS = [
    "model",
    "scene",
    "n_views",
    "infer_s",
    "total_s",
    "peak_vram_gb",
    "depth_h",
    "depth_w",
    "depth_coverage",
    "warp_relerr",
    "warp_overlap",
    "absrel_raw",
    "absrel_aligned",
    "rmse_aligned",
    "delta1_25",
    "delta1_05",
    "depth_scale",
    "rre_deg",
    "rte_deg",
    "ate",
    "note",
]


def _f(x: Any) -> float | None:
    try:
        if x is None:
            return None
        v = float(x)
        return v if np.isfinite(v) else None
    except Exception:
        return None


def load_gt(gt_dir: Path | None, scene: str) -> dict[str, np.ndarray]:
    if gt_dir is None:
        return {}
    candidates = [gt_dir / f"{scene}.npz", gt_dir / scene / "predictions.npz", gt_dir / scene / "gt.npz"]
    for c in candidates:
        if c.exists():
            with np.load(c) as data:
                return {k: data[k] for k in data.files}
    return {}


def evaluate_run(run_dir: Path, results_root: Path, gt_dir: Path | None) -> Row:
    model = run_dir.parent.name
    scene = run_dir.name
    row = Row(model=model, scene=scene)
    pred_path = run_dir / "predictions.npz"
    if not pred_path.exists():
        row.note = "missing predictions.npz"
        return row
    run = {}
    rp = run_dir / "run.json"
    if rp.exists():
        try:
            run = json.loads(rp.read_text(encoding="utf-8"))
        except Exception:
            run = {}
    with np.load(pred_path) as npz:
        files = set(npz.files)
        depth = npz["depth"].astype(np.float32) if "depth" in files else None
        intr = npz["intrinsics"].astype(np.float32) if "intrinsics" in files else None
        poses = npz["poses_c2w"].astype(np.float32) if "poses_c2w" in files else None
    if depth is not None and depth.ndim == 3:
        row.n_views = int(depth.shape[0])
        row.depth_h, row.depth_w = int(depth.shape[1]), int(depth.shape[2])
        finite = np.isfinite(depth) & (depth > 0)
        row.depth_coverage = float(finite.mean()) if depth.size else None
    else:
        row.n_views = run.get("n_views")

    timings = run.get("timings") or {}
    meta = run.get("meta") or {}
    row.infer_s = _f(timings.get("infer_s", meta.get("infer_s")))
    row.total_s = _f(timings.get("total_s", timings.get("wall_s", meta.get("total_s"))))
    row.peak_vram_gb = _f(timings.get("peak_vram_gb", meta.get("peak_vram_gb")))
    if run.get("error") or meta.get("error"):
        row.note = str(run.get("error") or meta.get("error"))

    if depth is not None and intr is not None and poses is not None:
        cons = multiview_consistency(depth, intr, poses)
        row.warp_relerr = cons["warp_relerr"]
        row.warp_overlap = cons["warp_overlap"]

    gt = load_gt(gt_dir, scene)
    if gt and depth is not None:
        dm = depth_metrics(depth, gt.get("depth"))
        for key, val in dm.items():
            setattr(row, key, val)
        if "poses_c2w" in gt and poses is not None:
            pm = pose_metrics(poses, gt["poses_c2w"])
            row.rre_deg = _f(pm["rre_deg"])
            row.rte_deg = _f(pm["rte_deg"])
            row.ate = _f(pm["ate"])
    return row


def sort_key(run_dir: Path) -> str:
    return f"{run_dir.parent.name}/{run_dir.name}"


def discover_runs(results_root: Path) -> list[Path]:
    runs = []
    if not results_root.exists():
        return runs
    for run_dir in results_root.glob("*/*"):
        if run_dir.is_dir() and ((run_dir / "predictions.npz").exists() or (run_dir / "run.json").exists()):
            runs.append(run_dir)
    return sorted(runs, key=sort_key)


def fmt(v: Any, nd: int = 3) -> str:
    if v is None:
        return "—"
    if isinstance(v, float):
        return f"{v:.{nd}f}"
    return str(v)


def write_outputs(rows: list[Row], out_dir: Path) -> tuple[Path, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    csv_path = out_dir / "comparison.csv"
    with open(csv_path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        w.writeheader()
        for r in rows:
            d = {k: getattr(r, k) for k in FIELDS}
            w.writerow(d)

    md_path = out_dir / "comparison.md"
    header = "| model | scene | views | infer_s | VRAM_GB | res | cover | warp_relerr↓ | overlap | AbsRel(al)↓ | δ1.25↑ | RRE°↓ | ATE↓ | note |"
    sep = "|---|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---|"
    lines = [
        "# Comparación de calidad — resultados del benchmark",
        "",
        "Métricas sin GT: `warp_relerr` (consistencia multi-vista, menor mejor), `overlap` (fracción de píxeles válidos reproyectados), `cover` (cobertura de profundidad).",
        "Métricas con GT (`--gt-dir`): `AbsRel(al)` alineado por mediana, `δ1.25`, `RRE°` y `ATE` (Sim(3)); vacías si no hay GT.",
        "",
        header,
        sep,
    ]
    for r in rows:
        res = f"{r.depth_w}x{r.depth_h}" if r.depth_w and r.depth_h else "—"
        lines.append(
            "| "
            + " | ".join(
                [
                    r.model,
                    r.scene,
                    fmt(r.n_views),
                    fmt(r.infer_s, 2),
                    fmt(r.peak_vram_gb, 2),
                    res,
                    fmt(r.depth_coverage, 2),
                    fmt(r.warp_relerr, 4),
                    fmt(r.warp_overlap, 2),
                    fmt(r.absrel_aligned, 3),
                    fmt(r.delta1_25, 3),
                    fmt(r.rre_deg, 2),
                    fmt(r.ate, 3),
                    r.note or "",
                ]
            )
            + " |"
        )
    md_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return csv_path, md_path


def self_test() -> int:
    """Synthetic end-to-end smoke test (no model/GPU needed)."""
    import bench_io  # type: ignore

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "out"
        rng = np.random.default_rng(1)
        n, h, w = 2, 24, 32
        k = np.array([[[40.0, 0, w / 2], [0, 40.0, h / 2], [0, 0, 1]]] * n, dtype=np.float32)
        # Two cameras separated by 0.2m in X looking at a plane z=2
        poses = np.stack([np.eye(4), np.eye(4)]).astype(np.float32)
        poses[1, 0, 3] = 0.2
        # Plane depth in each camera: z_world = 2 -> z_cam = 2 (small rotation ignored)
        depth = np.full((n, h, w), 2.0, dtype=np.float32) + rng.normal(0, 0.002, (n, h, w)).astype(np.float32)
        for i in range(n):
            bench_io.save_run(
                root,
                "fake_model",
                "fake_scene",
                depth=depth * 0.5,  # relative scale 0.5
                intrinsics=k,
                poses_c2w=poses,
                images=rng.integers(0, 255, (n, h, w, 3), dtype=np.uint8),
                timings={"infer_s": 1.23, "peak_vram_gb": 4.5},
                meta={"license": "test"},
                relative_scale=True,
            )
        gt_dir = Path(tmp) / "gt"
        gt_dir.mkdir()
        np.savez(gt_dir / "fake_scene.npz", depth=depth, poses_c2w=poses)
        rows = [evaluate_run(r, root, gt_dir) for r in discover_runs(root)]
        assert len(rows) == 1
        r = rows[0]
        assert r.warp_relerr is not None and r.warp_relerr < 0.05, r
        assert r.absrel_aligned is not None and r.absrel_aligned < 0.05, r
        assert abs((r.depth_scale or 0) - 2.0) < 0.1, r
        assert r.rre_deg is not None and r.rre_deg < 1e-2, r
        csv_p, md_p = write_outputs(rows, Path(tmp) / "report")
        print("self-test OK:", csv_p.name, md_p.name, f"warp={r.warp_relerr:.4f} absrel={r.absrel_aligned:.4f} scale={r.depth_scale:.3f}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="Métricas y tabla comparativa de modelos 3D.")
    ap.add_argument("--results-dir", default="tools/model-bench/out/bench_v1")
    ap.add_argument("--gt-dir", default="", help="Carpeta con <scene>.npz (depth, poses_c2w, intrinsics) opcional.")
    ap.add_argument("--out-dir", default="", help="Carpeta de reportes (default: <results-dir>/_report)")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    results_root = Path(args.results_dir)
    runs = discover_runs(results_root)
    if not runs:
        print(f"No se encontraron corridas en {results_root}/<model>/<scene>/")
        return 2
    gt_dir = Path(args.gt_dir) if args.gt_dir else None
    rows = [evaluate_run(r, results_root, gt_dir) for r in runs]
    out_dir = Path(args.out_dir) if args.out_dir else results_root / "_report"
    csv_p, md_p = write_outputs(rows, out_dir)
    print(md_p.read_text(encoding="utf-8"))
    print(f"CSV: {csv_p}\nMD:  {md_p}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Servidor local MapAnything + camara USB con visor 3D web.

- Mantiene el modelo cargado en memoria/GPU (inferencia ~2s por captura).
- El navegador captura frames de la camara USB (getUserMedia) y los envia al
  backend local; evita conflictos de acceso exclusivo a la camara.
- Expone:
    GET  /               -> pagina con preview de camara + visor 3D (three.js)
    GET  /health         -> estado del modelo/GPU
    POST /reconstruct    -> {"images": ["data:image/jpeg;base64,...", ...]}
    GET  /files/<run>/<file>
    GET  /static/three/... (desde node_modules/three del workspace)

Uso:
    .\\serve.cmd           (http://127.0.0.1:8766)
"""

from __future__ import annotations

import argparse
import base64
import json
import mimetypes
import re
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlparse

HERE = Path(__file__).resolve().parent
WORKSPACE = HERE.parent.parent
OUT_ROOT = HERE / "out"
THREE_ROOT = WORKSPACE / "node_modules" / "three"
MAX_BODY = 100 * 1024 * 1024  # 100 MB
RUN_RE = re.compile(r"^[A-Za-z0-9_.-]+$")


class Engine:
    def __init__(self, model_name: str, device: str = "auto", amp_dtype: str = "bf16"):
        import torch
        from mapanything.models import MapAnything

        self.torch = torch
        if device == "auto":
            device = "cuda" if torch.cuda.is_available() else "cpu"
        if device == "cuda" and not torch.cuda.is_available():
            raise RuntimeError("Se pidio cuda pero torch.cuda.is_available() es False")
        self.device = device
        self.amp_dtype = amp_dtype
        self.model_name = model_name
        t0 = time.time()
        self.model = MapAnything.from_pretrained(model_name).to(device).eval()
        self.load_seconds = round(time.time() - t0, 2)
        self.lock = threading.Lock()
        print(
            f"[engine] {model_name} listo en {device} "
            f"({self.load_seconds}s, torch {torch.__version__}, hip {torch.version.hip})",
            flush=True,
        )

    def info(self):
        torch = self.torch
        gpu = None
        if self.device == "cuda":
            gpu = {
                "name": torch.cuda.get_device_name(0),
                "mem_free_gb": round(torch.cuda.mem_get_info()[0] / 1e9, 2),
                "bf16_supported": bool(torch.cuda.is_bf16_supported()),
            }
        return {
            "ok": True,
            "model": self.model_name,
            "device": self.device,
            "torch": torch.__version__,
            "hip": torch.version.hip,
            "gpu": gpu,
            "model_load_seconds": self.load_seconds,
        }

    def infer_paths(self, paths: list[Path]):
        """Ejecuta MapAnything sobre una lista de imagenes (serializado por lock)."""
        from mapanything.utils.image import load_images

        torch = self.torch
        with self.lock:
            t0 = time.time()
            views = load_images([str(p) for p in paths])
            preprocess_seconds = round(time.time() - t0, 3)

            use_amp = self.device == "cuda"
            if use_amp:
                torch.cuda.reset_peak_memory_stats()
            t0 = time.time()
            with torch.no_grad():
                preds = self.model.infer(
                    views,
                    memory_efficient_inference=True,
                    minibatch_size=1,
                    use_amp=use_amp,
                    amp_dtype=self.amp_dtype,
                    apply_mask=True,
                    mask_edges=True,
                )
            if use_amp:
                torch.cuda.synchronize()
            inference_seconds = round(time.time() - t0, 3)
        return preds, preprocess_seconds, inference_seconds

    def reconstruct(self, images_b64: list[str]):
        from reconstruct import export_results

        if not images_b64:
            raise ValueError("No se recibieron imagenes")
        if len(images_b64) > 16:
            raise ValueError("Maximo 16 vistas por reconstruccion")

        torch = self.torch
        run_id = "run_" + time.strftime("%Y%m%d_%H%M%S") + f"_{int(time.time() * 1000) % 1000:03d}"
        run_dir = OUT_ROOT / run_id
        run_dir.mkdir(parents=True, exist_ok=True)

        paths = []
        t0 = time.time()
        for i, raw in enumerate(images_b64):
            if not isinstance(raw, str):
                raise ValueError(f"Vista {i}: se esperaba string base64")
            if "," in raw and raw.strip().startswith("data:"):
                raw = raw.split(",", 1)[1]
            data = base64.b64decode(raw, validate=False)
            if not data:
                raise ValueError(f"Vista {i}: imagen vacia")
            p = run_dir / f"view_{i:02d}.jpg"
            p.write_bytes(data)
            paths.append(p)
        decode_seconds = round(time.time() - t0, 3)

        preds, preprocess_seconds, inference_seconds = self.infer_paths(paths)
        timings = {
            "decode_seconds": decode_seconds,
            "model_load_seconds": 0.0,
            "preprocess_seconds": preprocess_seconds,
            "inference_seconds": inference_seconds,
        }
        meta = export_results(
            preds=preds,
            out_dir=run_dir,
            n_views=len(paths),
            model_name=self.model_name,
            device=self.device,
            torch_version=torch.__version__,
            hip_version=torch.version.hip,
            timings=timings,
            save_glb=True,
            glb_as_mesh=True,
        )
        meta["timings_seconds"]["total_seconds"] = round(
            decode_seconds + preprocess_seconds + inference_seconds, 3
        )
        (run_dir / "meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")

        files = {
            "glb": f"/files/{run_id}/scene.glb",
            "ply": f"/files/{run_id}/pointcloud.ply",
            "meta": f"/files/{run_id}/meta.json",
            "depth": f"/files/{run_id}/depth_00.png",
            "view": f"/files/{run_id}/view_00.jpg",
        }
        return {"ok": True, "run": run_id, "files": files, "meta": meta}


class LiveMapper:
    """Mapeo incremental en vivo: encadena pares (keyframe anterior, actual).

    - Cada keyframe se dispara por movimiento aparente (diferencia de gris vs
      ultimo keyframe) y nitidez.
    - Keyframe 0: MapAnything monocular -> nube metrica en el frame de la camara 0.
    - Keyframe k: MapAnything con [k-1, k] -> pose relativa cam2world de k en el
      frame de k-1; se compone con la pose global de k-1 y se agregan los puntos
      de k transformados al mundo (voxel downsample 4 cm).
    """

    def __init__(
        self,
        engine: Engine,
        voxel_size: float = 0.04,
        motion_threshold: float = 6.5,
        min_sharpness: float = 18.0,
        max_points: int = 900000,
    ):
        self.engine = engine
        self.voxel_size = float(voxel_size)
        self.motion_threshold = float(motion_threshold)
        self.min_sharpness = float(min_sharpness)
        self.max_points = int(max_points)
        self._lock = threading.RLock()
        self.reset()

    # -- estado ------------------------------------------------------------
    def reset(self):
        import numpy as np

        with self._lock:
            self.run_id = "live_" + time.strftime("%Y%m%d_%H%M%S")
            self.dir = OUT_ROOT / self.run_id
            (self.dir / "keyframes").mkdir(parents=True, exist_ok=True)
            self.keyframe_paths: list[Path] = []
            self.trajectory: list[dict] = []
            self.voxels: dict[tuple[int, int, int], tuple] = {}
            self.point_count = 0
            self.last_key_gray = None
            self.last_diff = None
            self.last_infer_s = None
            self.total_frames = 0
            self.rejected = {"sin_cambio": 0, "borrosa": 0, "pose_invalida": 0, "error": 0}
            self.prev_world_pose = np.eye(4, dtype=np.float32)
            self.refined = None
        return self.stats()

    def stats(self):
        return {
            "run": self.run_id,
            "keyframes": len(self.keyframe_paths),
            "points": self.point_count,
            "voxel_size": self.voxel_size,
            "motion_threshold": self.motion_threshold,
            "trajectory": [t["pose"] for t in self.trajectory],
            "last_inference_seconds": self.last_infer_s,
            "last_diff": self.last_diff,
            "total_frames": self.total_frames,
            "rejected": dict(self.rejected),
        }

    def set_threshold(self, value: float):
        with self._lock:
            self.motion_threshold = float(max(3.0, min(20.0, float(value))))
            return self.stats()

    # -- procesamiento de frame --------------------------------------------
    def process_frame(self, image_b64: str):
        import cv2
        import numpy as np

        if not isinstance(image_b64, str) or not image_b64:
            raise ValueError("Falta 'image' (dataURL JPEG base64)")
        raw = image_b64.split(",", 1)[1] if image_b64.strip().startswith("data:") else image_b64
        raw_bytes = base64.b64decode(raw, validate=False)
        img = cv2.imdecode(np.frombuffer(raw_bytes, dtype=np.uint8), cv2.IMREAD_COLOR)
        if img is None:
            raise ValueError("JPEG invalido")

        gray_small = cv2.cvtColor(cv2.resize(img, (64, 36)), cv2.COLOR_BGR2GRAY).astype(np.float32)
        gray_full = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        sharp = float(cv2.Laplacian(gray_full, cv2.CV_64F).var())

        with self._lock:
            self.total_frames += 1
            is_first = len(self.keyframe_paths) == 0
            diff = None
            if not is_first:
                diff = float(np.abs(gray_small - self.last_key_gray).mean())
                self.last_diff = round(diff, 2)
                if diff < self.motion_threshold:
                    self.rejected["sin_cambio"] += 1
                    return {
                        "ok": True,
                        "keyframe": False,
                        "reason": "sin_cambio",
                        "diff": round(diff, 2),
                        "threshold": self.motion_threshold,
                        "sharpness": round(sharp, 1),
                        "state": self.stats(),
                    }
                if sharp < self.min_sharpness:
                    self.rejected["borrosa"] += 1
                    return {
                        "ok": True,
                        "keyframe": False,
                        "reason": "borrosa",
                        "diff": round(diff, 2),
                        "threshold": self.motion_threshold,
                        "sharpness": round(sharp, 1),
                        "state": self.stats(),
                    }

            idx = len(self.keyframe_paths)
            path = self.dir / "keyframes" / f"key_{idx:02d}.jpg"
            path.write_bytes(raw_bytes)

            try:
                if idx == 0:
                    preds, pre_s, inf_s = self.engine.infer_paths([path])
                    pred = preds[0]
                    world_pose = np.eye(4, dtype=np.float32)
                    rel_trans = 0.0
                    prev_pose_for_points = None
                else:
                    prev_path = self.keyframe_paths[-1]
                    preds, pre_s, inf_s = self.engine.infer_paths([prev_path, path])
                    pred = preds[1]
                    rel = pred["camera_poses"][0].detach().float().cpu().numpy().astype(np.float32)
                    if not np.isfinite(rel).all():
                        raise ValueError("pose relativa no finita")
                    rel_trans = float(np.linalg.norm(rel[:3, 3]))
                    if rel_trans > 4.0:
                        raise ValueError(f"salto de traslacion demasiado grande ({rel_trans:.2f} m)")
                    world_pose = (self.prev_world_pose @ rel).astype(np.float32)
                    prev_pose_for_points = self.prev_world_pose

                pts = pred["pts3d"][0].detach().float().cpu().numpy()
                img_np = pred["img_no_norm"][0].detach().float().cpu().numpy()
                mask = pred["mask"][0].squeeze(-1).detach().cpu().numpy().astype(bool)
                if prev_pose_for_points is not None:
                    R = prev_pose_for_points[:3, :3]
                    t = prev_pose_for_points[:3, 3]
                    pts = pts @ R.T + t
                col = np.clip(img_np * 255.0, 0, 255).astype(np.uint8)
                valid = mask & np.isfinite(pts).all(axis=-1)

                new_pts = np.zeros((0, 3), dtype=np.float32)
                new_cols = np.zeros((0, 3), dtype=np.uint8)
                added = 0
                if valid.any() and self.point_count < self.max_points:
                    pv = pts[valid]
                    cv = col[valid]
                    keys = np.floor(pv / self.voxel_size).astype(np.int32)
                    uniq, first_idx = np.unique(keys, axis=0, return_index=True)
                    out_pts = []
                    out_cols = []
                    for k, fi in zip(uniq, first_idx):
                        if self.point_count + added >= self.max_points:
                            break
                        kt = (int(k[0]), int(k[1]), int(k[2]))
                        if kt in self.voxels:
                            continue
                        p = pv[fi].astype(np.float32)
                        c = cv[fi]
                        self.voxels[kt] = (p, c)
                        out_pts.append(p)
                        out_cols.append(c)
                        added += 1
                    if out_pts:
                        new_pts = np.stack(out_pts, axis=0).astype(np.float32)
                        new_cols = np.stack(out_cols, axis=0).astype(np.uint8)
                self.point_count += added

                self.keyframe_paths.append(path)
                self.last_key_gray = gray_small
                self.prev_world_pose = world_pose
                self.last_infer_s = inf_s
                self.trajectory.append(
                    {
                        "index": idx,
                        "pose": world_pose.tolist(),
                        "points_added": added,
                        "inference_seconds": inf_s,
                        "preprocess_seconds": pre_s,
                        "rel_translation_m": round(rel_trans, 4),
                        "diff": self.last_diff,
                        "sharpness": round(sharp, 1),
                        "time": time.strftime("%H:%M:%S"),
                    }
                )
                return {
                    "ok": True,
                    "keyframe": True,
                    "index": idx,
                    "new_points": added,
                    "positions_b64": base64.b64encode(new_pts.tobytes()).decode("ascii"),
                    "colors_b64": base64.b64encode(new_cols.tobytes()).decode("ascii"),
                    "diff": self.last_diff,
                    "threshold": self.motion_threshold,
                    "sharpness": round(sharp, 1),
                    "timing": {
                        "preprocess_seconds": pre_s,
                        "inference_seconds": inf_s,
                        "rel_translation_m": round(rel_trans, 4),
                    },
                    "state": self.stats(),
                }
            except Exception as exc:  # noqa: BLE001
                try:
                    path.unlink(missing_ok=True)
                except Exception:
                    pass
                self.rejected["pose_invalida" if "traslacion" in str(exc) or "pose" in str(exc) else "error"] += 1
                return {
                    "ok": True,
                    "keyframe": False,
                    "reason": "pose_invalida" if ("traslacion" in str(exc) or "pose" in str(exc)) else "error",
                    "message": str(exc),
                    "diff": self.last_diff,
                    "state": self.stats(),
                }

    # -- export / refine ----------------------------------------------------
    def export(self):
        import numpy as np
        import trimesh

        with self._lock:
            if not self.voxels:
                raise ValueError("Todavia no hay puntos en el mapa")
            pts = np.stack([v[0] for v in self.voxels.values()], axis=0).astype(np.float32)
            cols = np.stack([v[1] for v in self.voxels.values()], axis=0).astype(np.uint8)
            ply_path = self.dir / "live_map.ply"
            trimesh.PointCloud(vertices=pts, colors=cols).export(str(ply_path))
            meta = self.stats()
            meta.update(
                {
                    "voxel_points": int(len(pts)),
                    "keyframe_files": [p.name for p in self.keyframe_paths],
                    "keyframe_details": self.trajectory,
                }
            )
            meta_path = self.dir / "live_meta.json"
            meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
            files = {
                "ply": f"/files/{self.run_id}/live_map.ply",
                "meta": f"/files/{self.run_id}/live_meta.json",
            }
            return {"ok": True, "run": self.run_id, "files": files, "state": self.stats()}

    def refine(self, max_views: int = 8):
        from reconstruct import export_results

        with self._lock:
            paths = list(self.keyframe_paths)
            if len(paths) < 2:
                raise ValueError("Se necesitan al menos 2 keyframes para refinar")
            max_views = max(2, min(int(max_views), 12))
            if len(paths) > max_views:
                idxs = sorted(
                    set(int(round(i)) for i in __import__("numpy").linspace(0, len(paths) - 1, max_views))
                )
                paths = [paths[i] for i in idxs]
            out_dir = OUT_ROOT / ("refine_" + time.strftime("%Y%m%d_%H%M%S"))
            out_dir.mkdir(parents=True, exist_ok=True)
            preds, pre_s, inf_s = self.engine.infer_paths(paths)
            timings = {
                "decode_seconds": 0.0,
                "model_load_seconds": 0.0,
                "preprocess_seconds": pre_s,
                "inference_seconds": inf_s,
            }
            torch = self.engine.torch
            meta = export_results(
                preds=preds,
                out_dir=out_dir,
                n_views=len(paths),
                model_name=self.engine.model_name,
                device=self.engine.device,
                torch_version=torch.__version__,
                hip_version=torch.version.hip,
                timings=timings,
                save_glb=True,
                glb_as_mesh=True,
            )
            run_id = out_dir.name
            files = {
                "glb": f"/files/{run_id}/scene.glb",
                "ply": f"/files/{run_id}/pointcloud.ply",
                "meta": f"/files/{run_id}/meta.json",
                "depth": f"/files/{run_id}/depth_00.png",
            }
            self.refined = {"run": run_id, "views_used": len(paths), "files": files}
            return {
                "ok": True,
                "run": run_id,
                "views_used": len(paths),
                "files": files,
                "meta": meta,
            }


INDEX_HTML = r"""<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>MapAnything · Camara USB → 3D</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body { margin: 0; font-family: ui-sans-serif, system-ui, "Segoe UI", sans-serif; background: #0b1020; color: #e5e7eb; }
  header { padding: 14px 20px; border-bottom: 1px solid #1f2937; display: flex; align-items: center; gap: 14px; flex-wrap: wrap; }
  header h1 { font-size: 16px; margin: 0; font-weight: 650; letter-spacing: .2px; }
  .badge { font-size: 12px; padding: 3px 8px; border-radius: 999px; background: #172554; color: #93c5fd; }
  main { display: grid; grid-template-columns: 380px 1fr; gap: 16px; padding: 16px 20px; height: calc(100vh - 56px); }
  @media (max-width: 900px) { main { grid-template-columns: 1fr; height: auto; } }
  .panel { background: #111827; border: 1px solid #1f2937; border-radius: 14px; padding: 14px; display: flex; flex-direction: column; gap: 10px; min-height: 0; }
  video { width: 100%; aspect-ratio: 16/9; object-fit: cover; background: #000; border-radius: 10px; border: 1px solid #1f2937; }
  select, button { font: inherit; border-radius: 9px; border: 1px solid #334155; background: #0f172a; color: #e5e7eb; padding: 8px 10px; }
  button.primary { background: #2563eb; border-color: #3b82f6; font-weight: 650; cursor: pointer; }
  button.primary:disabled { opacity: .55; cursor: wait; }
  .row { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
  label { font-size: 12px; color: #94a3b8; display: flex; flex-direction: column; gap: 4px; }
  input[type=number] { width: 74px; font: inherit; border-radius: 8px; border: 1px solid #334155; background: #0f172a; color: #e5e7eb; padding: 7px 8px; }
  #status { font-size: 13px; color: #93c5fd; min-height: 20px; white-space: pre-wrap; }
  #stats { font-size: 12px; color: #cbd5e1; line-height: 1.55; }
  a { color: #7dd3fc; }
  #viewerWrap { position: relative; min-height: 520px; }
  #viewer { width: 100%; height: 100%; border-radius: 10px; overflow: hidden; background: radial-gradient(circle at 50% 35%, #172554, #020617 70%); }
  #viewer canvas { display: block; }
  .hint { font-size: 12px; color: #94a3b8; line-height: 1.45; }
  .links { display: flex; flex-wrap: wrap; gap: 10px; font-size: 12px; }
  #placeholder { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; text-align: center; color: #64748b; font-size: 13px; padding: 24px; pointer-events: none; }
</style>
<script type="importmap">
{ "imports": { "three": "/static/three/build/three.module.js", "three/addons/": "/static/three/examples/jsm/" } }
</script>
</head>
<body>
<header>
  <h1>MapAnything · Cámara USB → 3D métrico</h1>
  <span class="badge" id="gpuBadge">cargando estado…</span>
  <span class="badge">RX 6800 XT · ROCm 10.0 · bf16</span>
  <a href="/live" style="margin-left:auto;color:#fca5a5;font-size:13px;font-weight:650;text-decoration:none;border:1px solid #7f1d1d;background:#450a0a;padding:6px 12px;border-radius:9px;">● Mapeo en vivo de la habitación →</a>
</header>
<main>
  <section class="panel">
    <div class="row">
      <select id="cameraSelect" style="flex:1"></select>
      <button id="refreshCams" title="Actualizar lista de cámaras">↻</button>
    </div>
    <video id="video" autoplay muted playsinline></video>
    <div class="row">
      <label>Vistas (1 = monocular, 4–8 = multi-vista)
        <input id="views" type="number" min="1" max="8" value="1" />
      </label>
      <label>Intervalo (s)
        <input id="interval" type="number" min="0.2" max="10" step="0.1" value="1.5" />
      </label>
    </div>
    <button class="primary" id="go">Capturar y reconstruir</button>
    <div id="status">Listo.</div>
    <div id="stats"></div>
    <div class="links" id="links"></div>
    <div class="hint">Una foto da profundidad/nube de puntos métrica al instante. Con 4–8 vistas, mové la cámara alrededor de la escena con solapamiento para mejor geometría (las poses se estiman solas). Licencia del modelo por defecto: CC-BY-NC 4.0 (investigación).</div>
  </section>
  <section class="panel" id="viewerWrap">
    <div id="viewer"></div>
    <div id="placeholder">Elegí una cámara y tocá “Capturar y reconstruir”<br/>La escena GLB aparecerá acá (arrastrar = rotar, rueda = zoom)</div>
  </section>
</main>

<script type="module">
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';

const video = document.getElementById('video');
const camSelect = document.getElementById('cameraSelect');
const statusEl = document.getElementById('status');
const statsEl = document.getElementById('stats');
const linksEl = document.getElementById('links');
const goBtn = document.getElementById('go');
const placeholder = document.getElementById('placeholder');

// ---------- Visor three.js ----------
const viewerEl = document.getElementById('viewer');
const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
viewerEl.appendChild(renderer.domElement);
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(50, 1, 0.01, 2000);
camera.position.set(2, 1.5, 3);
const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;
scene.add(new THREE.HemisphereLight(0xffffff, 0x334155, 1.4));
const dir = new THREE.DirectionalLight(0xffffff, 1.4);
dir.position.set(3, 5, 2);
scene.add(dir);
let grid = null;
let currentModel = null;
const loader = new GLTFLoader();

function resize() {
  const w = viewerEl.clientWidth || 800;
  const h = viewerEl.clientHeight || 520;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}
new ResizeObserver(resize).observe(viewerEl);
window.addEventListener('resize', resize);
resize();

function animate() {
  requestAnimationFrame(animate);
  controls.update();
  renderer.render(scene, camera);
}
animate();

function frameObject(obj) {
  const box = new THREE.Box3().setFromObject(obj);
  const size = box.getSize(new THREE.Vector3());
  const center = box.getCenter(new THREE.Vector3());
  const maxDim = Math.max(size.x, size.y, size.z, 0.2);
  controls.target.copy(center);
  camera.near = maxDim / 500;
  camera.far = maxDim * 100;
  camera.position.copy(center).add(new THREE.Vector3(maxDim * 0.9, maxDim * 0.55, maxDim * 1.2));
  camera.updateProjectionMatrix();
  controls.update();
  if (grid) { scene.remove(grid); grid.dispose(); }
  const gridSize = maxDim * 3;
  grid = new THREE.GridHelper(gridSize, 20, 0x334155, 0x1e293b);
  grid.position.set(center.x, box.min.y - maxDim * 0.02, center.z);
  scene.add(grid);
}

function loadGlb(url) {
  return new Promise((resolve, reject) => {
    loader.load(url, (gltf) => {
      if (currentModel) scene.remove(currentModel);
      currentModel = gltf.scene;
      scene.add(currentModel);
      frameObject(currentModel);
      placeholder.style.display = 'none';
      resolve();
    }, undefined, reject);
  });
}

// ---------- Camara ----------
let stream = null;

async function listCameras() {
  const devices = (await navigator.mediaDevices.enumerateDevices()).filter(d => d.kind === 'videoinput');
  const prev = camSelect.value;
  camSelect.innerHTML = '';
  devices.forEach((d, i) => {
    const opt = document.createElement('option');
    opt.value = d.deviceId;
    opt.textContent = d.label || `Cámara ${i + 1}`;
    camSelect.appendChild(opt);
  });
  if (prev && devices.some(d => d.deviceId === prev)) {
    camSelect.value = prev;
  } else {
    const c922 = devices.find(d => /c922|logitech/i.test(d.label));
    if (c922) camSelect.value = c922.deviceId;
  }
}

async function startCamera(deviceId) {
  if (stream) stream.getTracks().forEach(t => t.stop());
  const constraints = {
    audio: false,
    video: deviceId
      ? { deviceId: { exact: deviceId }, width: { ideal: 1280 }, height: { ideal: 720 } }
      : { width: { ideal: 1280 }, height: { ideal: 720 } },
  };
  stream = await navigator.mediaDevices.getUserMedia(constraints);
  video.srcObject = stream;
  await video.play().catch(() => {});
  await listCameras();
}

async function initCamera() {
  try {
    await startCamera(null);       // pide permiso y obtiene labels
    await listCameras();
    const c922 = [...camSelect.options].find(o => /c922|logitech/i.test(o.textContent));
    if (c922 && camSelect.value !== c922.value) {
      await startCamera(c922.value);
    }
  } catch (err) {
    statusEl.textContent = 'No se pudo abrir la cámara: ' + err.message;
  }
}

camSelect.addEventListener('change', () => startCamera(camSelect.value).catch(e => statusEl.textContent = e.message));
document.getElementById('refreshCams').addEventListener('click', () => listCameras());

function sleep(ms) { return new Promise(r => setTimeout(r, ms)); }

async function captureOne() {
  const canvas = document.createElement('canvas');
  canvas.width = video.videoWidth || 1280;
  canvas.height = video.videoHeight || 720;
  const ctx = canvas.getContext('2d');
  ctx.drawImage(video, 0, 0, canvas.width, canvas.height);
  return canvas.toDataURL('image/jpeg', 0.95);
}

async function runReconstruction() {
  const n = Math.max(1, Math.min(8, parseInt(document.getElementById('views').value || '1', 10)));
  const intervalMs = Math.max(200, parseFloat(document.getElementById('interval').value || '1.5') * 1000);
  if (!video.videoWidth) { statusEl.textContent = 'La cámara aún no está lista.'; return; }
  goBtn.disabled = true;
  linksEl.innerHTML = '';
  statsEl.innerHTML = '';
  try {
    const images = [];
    for (let i = 0; i < n; i++) {
      if (i > 0) {
        statusEl.textContent = `Vista ${i + 1}/${n} en ${intervalMs / 1000}s… mové la cámara`;
        await sleep(intervalMs);
      }
      images.push(await captureOne());
    }
    statusEl.textContent = `Reconstruyendo ${n} vista(s) en ROCm (RX 6800 XT)…`;
    const t0 = performance.now();
    const res = await fetch('/reconstruct', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ images }),
    });
    const data = await res.json();
    if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
    const clientMs = Math.round(performance.now() - t0);
    await loadGlb(data.files.glb);
    statusEl.textContent = `Listo en ${(clientMs / 1000).toFixed(2)}s (${data.run})`;
    const v0 = data.meta.views[0];
    const t = data.meta.timings_seconds;
    const depthTxt = v0.depth_median != null ? `${v0.depth_median.toFixed(2)} m (mediana, rango ${v0.depth_min.toFixed(2)}–${v0.depth_max.toFixed(2)} m)` : 'n/d';
    statsEl.innerHTML =
      `Inferencia GPU: <b>${t.inference_seconds.toFixed(2)} s</b> · vistas: <b>${data.meta.num_views}</b><br/>` +
      `VRAM pico: <b>${data.meta.peak_vram_gb.allocated.toFixed(2)} GB</b><br/>` +
      `Cobertura válida: <b>${(v0.mask_valid_fraction * 100).toFixed(1)} %</b> · profundidad: <b>${depthTxt}</b><br/>` +
      `Intrínsecos: fx=${v0.intrinsics[0][0].toFixed(1)} fy=${v0.intrinsics[1][1].toFixed(1)}`;
    linksEl.innerHTML =
      `<a href="${data.files.glb}" target="_blank">scene.glb</a>` +
      `<a href="${data.files.ply}" target="_blank">pointcloud.ply</a>` +
      `<a href="${data.files.depth}" target="_blank">depth_00.png</a>` +
      `<a href="${data.files.meta}" target="_blank">meta.json</a>`;
  } catch (err) {
    statusEl.textContent = 'Error: ' + err.message;
  } finally {
    goBtn.disabled = false;
  }
}

goBtn.addEventListener('click', runReconstruction);

fetch('/health').then(r => r.json()).then(info => {
  const g = info.gpu;
  document.getElementById('gpuBadge').textContent = g
    ? `${g.name} · ${info.device} · libre ${g.mem_free_gb} GB`
    : `${info.device} · ${info.model}`;
}).catch(() => {});

initCamera();
</script>
</body>
</html>
"""


LIVE_HTML = r"""<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>MapAnything · Mapeo en vivo</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body { margin: 0; font-family: ui-sans-serif, system-ui, "Segoe UI", sans-serif; background: #0b1020; color: #e5e7eb; overflow: hidden; }
  header { padding: 12px 20px; border-bottom: 1px solid #1f2937; display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }
  header h1 { font-size: 16px; margin: 0; font-weight: 650; }
  .badge { font-size: 12px; padding: 3px 8px; border-radius: 999px; background: #172554; color: #93c5fd; }
  .badge.live { background: #450a0a; color: #fca5a5; }
  main { display: grid; grid-template-columns: 370px 1fr; gap: 14px; padding: 14px 18px; height: calc(100vh - 54px); }
  @media (max-width: 900px) { main { grid-template-columns: 1fr; height: auto; overflow: auto; } body { overflow: auto; } }
  .panel { background: #111827; border: 1px solid #1f2937; border-radius: 14px; padding: 13px; display: flex; flex-direction: column; gap: 9px; min-height: 0; }
  video { width: 100%; aspect-ratio: 16/9; object-fit: cover; background: #000; border-radius: 10px; border: 1px solid #1f2937; }
  select, button { font: inherit; border-radius: 9px; border: 1px solid #334155; background: #0f172a; color: #e5e7eb; padding: 8px 10px; }
  button { cursor: pointer; }
  button:disabled { opacity: .5; cursor: not-allowed; }
  button.primary { background: #dc2626; border-color: #ef4444; font-weight: 650; }
  button.blue { background: #1d4ed8; border-color: #3b82f6; font-weight: 600; }
  .row { display: flex; gap: 7px; align-items: center; flex-wrap: wrap; }
  .row > button { flex: 1; }
  #status { font-size: 12.5px; color: #93c5fd; min-height: 34px; white-space: pre-wrap; line-height: 1.4; }
  #stats { font-size: 12px; color: #cbd5e1; line-height: 1.6; background: #0f172a; border: 1px solid #1f2937; border-radius: 9px; padding: 8px 10px; }
  #stats b { color: #e2e8f0; }
  a { color: #7dd3fc; }
  .links { display: flex; flex-wrap: wrap; gap: 10px; font-size: 12px; }
  .hint { font-size: 11.5px; color: #94a3b8; line-height: 1.45; }
  #viewerWrap { position: relative; min-height: 520px; }
  #viewer { width: 100%; height: 100%; border-radius: 10px; overflow: hidden; background: radial-gradient(circle at 50% 35%, #172554, #020617 70%); }
  #viewer canvas { display: block; }
  #placeholder { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; text-align: center; color: #64748b; font-size: 13px; padding: 24px; pointer-events: none; }
  #legend { position: absolute; left: 14px; bottom: 12px; font-size: 11px; color: #94a3b8; background: rgba(2,6,23,.65); border: 1px solid #1f2937; border-radius: 8px; padding: 5px 9px; pointer-events: none; }
</style>
<script type="importmap">
{ "imports": { "three": "/static/three/build/three.module.js", "three/addons/": "/static/three/examples/jsm/" } }
</script>
</head>
<body>
<header>
  <h1>MapAnything · Mapeo en vivo de la habitación</h1>
  <span class="badge" id="gpuBadge">cargando estado…</span>
  <span class="badge live">incremental</span>
  <span class="badge" id="liveBadge">0 keyframes · 0 pts</span>
  <a href="/" style="margin-left:auto;color:#93c5fd;font-size:13px;text-decoration:none;">← Reconstrucción por foto</a>
</header>
<main>
  <section class="panel">
    <div class="row">
      <select id="cameraSelect" style="flex:1"></select>
      <button id="refreshCams" title="Actualizar lista de cámaras">↻</button>
    </div>
    <video id="video" autoplay muted playsinline></video>
    <div class="row">
      <button class="primary" id="toggleScan">Pausar recorrido</button>
      <button id="resetBtn">Reiniciar recorrido</button>
    </div>
    <div class="row">
      <button class="blue" id="refineBtn" disabled>Finalizar y reconstruir recorrido</button>
    </div>
    <div class="row">
      <button id="exportBtn">Exportar PLY + meta</button>
      <button id="centerBtn">Centrar vista</button>
    </div>
    <div class="row" style="gap:8px;">
      <label style="font-size:11.5px;color:#94a3b8;flex:1;display:flex;flex-direction:column;gap:3px;">Distancia entre keyframes: <span id="thVal" style="color:#e2e8f0;font-weight:600;">6.5</span>
        <input id="threshold" type="range" min="4" max="14" step="0.5" value="6.5" style="width:100%;" />
      </label>
    </div>
    <div id="status">Iniciando cámara…</div>
    <div id="stats"></div>
    <div class="links" id="links"></div>
    <div class="hint">
      <b>Recorrido con la cámara en movimiento:</b> agarrá la cámara y caminá/girá despacio por la habitación apuntando a paredes, muebles y esquinas.
      Mientras la GPU reconstruye un keyframe (~3–4 s), el navegador sigue capturando y elige el próximo keyframe por distancia recorrida (solapamiento controlado), así el recorrido no se rompe aunque te muevas sin parar.
      Cada keyframe se reconstruye con MapAnything usando el anterior + el actual y se encadena la pose métrica. Al terminar, <b>“Finalizar y reconstruir recorrido”</b> corre MapAnything multi-vista sobre los keyframes del recorrido para obtener el mapa global consistente.
      Evitá giros bruscos, movimiento rápido o superficies lisas. El mapa queda en el marco de la primera foto (escala métrica).
    </div>
  </section>
  <section class="panel" id="viewerWrap">
    <div id="viewer"></div>
    <div id="placeholder">Esperando el primer keyframe…<br/>El mapa de puntos se construye en vivo mientras movés la cámara</div>
    <div id="legend">🟠 trayectoria de la cámara · puntos = mapa métrico acumulado · ROJO = cámara actual</div>
  </section>
</main>

<script type="module">
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';

const video = document.getElementById('video');
const camSelect = document.getElementById('cameraSelect');
const statusEl = document.getElementById('status');
const statsEl = document.getElementById('stats');
const linksEl = document.getElementById('links');
const toggleBtn = document.getElementById('toggleScan');
const resetBtn = document.getElementById('resetBtn');
const refineBtn = document.getElementById('refineBtn');
const exportBtn = document.getElementById('exportBtn');
const centerBtn = document.getElementById('centerBtn');
const placeholder = document.getElementById('placeholder');

// ---------- Visor three.js ----------
const viewerEl = document.getElementById('viewer');
const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
viewerEl.appendChild(renderer.domElement);
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(52, 1, 0.01, 2000);
camera.position.set(1.6, 1.4, 3.2);
const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;
controls.dampingFactor = 0.08;
scene.add(new THREE.HemisphereLight(0xffffff, 0x334155, 1.5));
const dirLight = new THREE.DirectionalLight(0xffffff, 1.2);
dirLight.position.set(3, 5, 2);
scene.add(dirLight);

// root: convierte convención cámara OpenCV (+Y abajo, +Z adelante) a three (+Y arriba)
const root = new THREE.Group();
root.rotation.x = Math.PI;
scene.add(root);
const grid = new THREE.GridHelper(24, 48, 0x334155, 0x1e293b);
grid.position.y = 0;
root.add(grid);

// Nube de puntos en vivo (buffers crecientes)
let cap = 0, count = 0;
let posArr = null, colArr = null, posAttr = null, colAttr = null;
const pointsGeom = new THREE.BufferGeometry();
const pointsMat = new THREE.PointsMaterial({ size: 0.02, vertexColors: true, sizeAttenuation: true });
const livePoints = new THREE.Points(pointsGeom, pointsMat);
livePoints.frustumCulled = false;
root.add(livePoints);

const trajGroup = new THREE.Group();
root.add(trajGroup);
let refinedModel = null;
const loader = new GLTFLoader();
let autoFramed = false;
let liveBox = new THREE.Box3();
let showRefined = false;

function grow(minCap) {
  let newCap = Math.max(131072, cap || 1);
  while (newCap < minCap) newCap *= 2;
  const np = new Float32Array(newCap * 3);
  if (posArr) np.set(posArr.subarray(0, count * 3));
  const nc = new Uint8Array(newCap * 3);
  if (colArr) nc.set(colArr.subarray(0, count * 3));
  posArr = np; colArr = nc; cap = newCap;
  posAttr = new THREE.BufferAttribute(posArr, 3);
  posAttr.setUsage(THREE.DynamicDrawUsage);
  colAttr = new THREE.BufferAttribute(colArr, 3, true);
  colAttr.setUsage(THREE.DynamicDrawUsage);
  pointsGeom.setAttribute('position', posAttr);
  pointsGeom.setAttribute('color', colAttr);
}

function b64ToBytes(b64) {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function addPoints(positions_b64, colors_b64) {
  if (!positions_b64 || !colors_b64) return 0;
  const pb = b64ToBytes(positions_b64);
  const cb = b64ToBytes(colors_b64);
  const p = new Float32Array(pb.buffer, pb.byteOffset, pb.byteLength / 4);
  const n = Math.floor(p.length / 3);
  if (n <= 0) return 0;
  grow(count + n);
  posArr.set(p, count * 3);
  colArr.set(cb.subarray(0, n * 3), count * 3);
  // actualizar bounding box en coordenadas three (x,-y,-z)
  for (let i = 0; i < n; i++) {
    const x = p[i * 3], y = -p[i * 3 + 1], z = -p[i * 3 + 2];
    if (liveBox.isEmpty()) liveBox.set(new THREE.Vector3(x, y, z), new THREE.Vector3(x, y, z));
    else liveBox.expandByPoint(new THREE.Vector3(x, y, z));
  }
  count += n;
  posAttr.needsUpdate = true;
  colAttr.needsUpdate = true;
  pointsGeom.setDrawRange(0, count);
  return n;
}

function updateTrajectory(trajs) {
  while (trajGroup.children.length) {
    const c = trajGroup.children.pop();
    if (c.geometry) c.geometry.dispose();
    if (c.material) c.material.dispose();
  }
  if (!trajs || trajs.length === 0) return;
  const linePts = [];
  trajs.forEach((M, i) => {
    // coordenadas crudas dentro de root (root aplica la rotación pi en X)
    const v = new THREE.Vector3(M[3], M[7], M[11]);
    linePts.push(v);
    const isLast = i === trajs.length - 1;
    const sph = new THREE.Mesh(
      new THREE.SphereGeometry(isLast ? 0.055 : 0.028, 10, 8),
      new THREE.MeshBasicMaterial({ color: isLast ? 0xff4d4f : 0xf97316 })
    );
    sph.position.copy(v);
    trajGroup.add(sph);
  });
  if (linePts.length > 1) {
    const lg = new THREE.BufferGeometry().setFromPoints(linePts);
    trajGroup.add(new THREE.Line(lg, new THREE.LineBasicMaterial({ color: 0xf97316 })));
  }
}

function clearLiveClient() {
  count = 0;
  pointsGeom.setDrawRange(0, 0);
  updateTrajectory([]);
  liveBox = new THREE.Box3();
  autoFramed = false;
  showRefined = false;
  if (refinedModel) { scene.remove(refinedModel); refinedModel = null; }
  root.visible = true;
  placeholder.style.display = 'flex';
}

function fitToBox(box) {
  if (box.isEmpty()) return;
  const size = box.getSize(new THREE.Vector3());
  const center = box.getCenter(new THREE.Vector3());
  const maxDim = Math.max(size.x, size.y, size.z, 0.6);
  camera.near = maxDim / 500;
  camera.far = maxDim * 100;
  camera.updateProjectionMatrix();
  controls.target.copy(center);
  camera.position.copy(center).add(new THREE.Vector3(maxDim * 0.85, maxDim * 0.5, maxDim * 1.15));
  controls.update();
}

function fitCurrentView() {
  if (showRefined && refinedModel) {
    const box = new THREE.Box3().setFromObject(refinedModel);
    fitToBox(box);
  } else if (!liveBox.isEmpty()) {
    if (!autoFramed) { fitToBox(liveBox); autoFramed = true; }
    else {
      const size = liveBox.getSize(new THREE.Vector3());
      const center = liveBox.getCenter(new THREE.Vector3());
      const maxDim = Math.max(size.x, size.y, size.z, 0.6);
      controls.target.copy(center);
      camera.position.copy(center).add(new THREE.Vector3(maxDim * 0.85, maxDim * 0.5, maxDim * 1.15));
      controls.update();
    }
  }
}

function resize() {
  const w = viewerEl.clientWidth || 800;
  const h = viewerEl.clientHeight || 520;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}
new ResizeObserver(resize).observe(viewerEl);
window.addEventListener('resize', resize);
resize();
(function animate() { requestAnimationFrame(animate); controls.update(); renderer.render(scene, camera); })();

// ---------- Cámara ----------
let stream = null;
async function listCameras() {
  const devices = (await navigator.mediaDevices.enumerateDevices()).filter(d => d.kind === 'videoinput');
  const prev = camSelect.value;
  camSelect.innerHTML = '';
  devices.forEach((d, i) => {
    const opt = document.createElement('option');
    opt.value = d.deviceId;
    opt.textContent = d.label || `Cámara ${i + 1}`;
    camSelect.appendChild(opt);
  });
  if (prev && devices.some(d => d.deviceId === prev)) camSelect.value = prev;
  else {
    const c922 = devices.find(d => /c922|logitech/i.test(d.label));
    if (c922) camSelect.value = c922.deviceId;
  }
}

async function startCamera(deviceId) {
  if (stream) stream.getTracks().forEach(t => t.stop());
  const constraints = {
    audio: false,
    video: deviceId
      ? { deviceId: { exact: deviceId }, width: { ideal: 1280 }, height: { ideal: 720 } }
      : { width: { ideal: 1280 }, height: { ideal: 720 } },
  };
  stream = await navigator.mediaDevices.getUserMedia(constraints);
  video.srcObject = stream;
  await video.play().catch(() => {});
  await listCameras();
}

camSelect.addEventListener('change', () => startCamera(camSelect.value).catch(e => statusEl.textContent = e.message));
document.getElementById('refreshCams').addEventListener('click', () => listCameras());

// ---------- Captura de frames (desacoplada de la GPU) ----------
const sendCanvas = document.createElement('canvas');
const grayCanvas = document.createElement('canvas');
grayCanvas.width = 64; grayCanvas.height = 36;
const grayCtx = grayCanvas.getContext('2d', { willReadFrequently: true });

function grabFrame(maxW = 960, maxH = 540, quality = 0.86) {
  const vw = video.videoWidth || 1280, vh = video.videoHeight || 720;
  const scale = Math.min(1, maxW / vw, maxH / vh);
  sendCanvas.width = Math.round(vw * scale);
  sendCanvas.height = Math.round(vh * scale);
  const ctx = sendCanvas.getContext('2d');
  ctx.drawImage(video, 0, 0, sendCanvas.width, sendCanvas.height);
  return sendCanvas.toDataURL('image/jpeg', quality);
}

function grabGray() {
  grayCtx.drawImage(video, 0, 0, 64, 36);
  const d = grayCtx.getImageData(0, 0, 64, 36).data;
  const g = new Uint8Array(64 * 36);
  for (let i = 0, j = 0; i < d.length; i += 4, j++) {
    g[j] = (d[i] * 0.299 + d[i + 1] * 0.587 + d[i + 2] * 0.114) | 0;
  }
  return g;
}

function meanAbsDiff(a, b) {
  let s = 0;
  for (let i = 0; i < a.length; i++) s += Math.abs(a[i] - b[i]);
  return s / a.length;
}

let scanning = false, senderBusy = false;
let captureTimer = null, sendTimer = null;
let pendingFrames = [];        // frames capturados mientras la GPU trabaja
let lastAcceptedGray = null;   // gris del ultimo keyframe aceptado por el server
let threshold = 6.5;
const MAX_PENDING = 32;        // ~8 s de buffer a ~4 fps

function setStatus(msg) { statusEl.textContent = msg; }

function updateStats(state) {
  const t = state.trajectory || [];
  const last = t.length ? t[t.length - 1] : null;
  const rejectTxt = state.rejected ? Object.entries(state.rejected).filter(([,v]) => v > 0).map(([k,v]) => `${k}:${v}`).join(' · ') : '';
  statsEl.innerHTML =
    `Keyframes: <b>${state.keyframes}</b> · Puntos mapa: <b>${state.points.toLocaleString()}</b><br/>` +
    `Última inferencia: <b>${state.last_inference_seconds != null ? state.last_inference_seconds.toFixed(2) + ' s' : '—'}</b>` +
    ` · diff: <b>${state.last_diff != null ? state.last_diff : '—'}</b> / umbral ${state.motion_threshold}<br/>` +
    `Frames evaluados: <b>${state.total_frames}</b>${rejectTxt ? ' · descartes ' + rejectTxt : ''}`;
  refineBtn.disabled = state.keyframes < 2;
  document.getElementById('liveBadge').textContent = `${state.keyframes} keyframes · ${state.points.toLocaleString()} pts`;
}

function handleFrameData(data) {
  if (data.state) updateStats(data.state);
  if (data.keyframe) {
    const added = addPoints(data.positions_b64, data.colors_b64);
    updateTrajectory(data.state.trajectory);
    placeholder.style.display = 'none';
    if (!autoFramed) { fitToBox(liveBox); autoFramed = true; }
    const extra = data.timing && data.timing.rel_translation_m ? ` · Δ ${data.timing.rel_translation_m} m` : '';
    setStatus(`Keyframe #${data.index} reconstruido (+${added.toLocaleString()} pts, ${data.timing.inference_seconds.toFixed(2)} s${extra}). Seguí recorriendo la habitación…`);
  } else if (data.reason === 'sin_cambio') {
    setStatus(`Mové la cámara para recorrer la habitación… (diff ${data.diff}/${data.threshold})`);
  } else if (data.reason === 'borrosa') {
    setStatus('Imagen borrosa: mové la cámara más lento o mejorá la luz.');
  } else if (data.reason === 'pose_invalida') {
    setStatus(`Keyframe descartado (${data.message || 'pose inválida'}). Mové más lento y con más solapamiento.`);
  } else if (data.reason) {
    setStatus(`Keyframe descartado: ${data.message || data.reason}`);
  }
}

// Captura continua: sigue llenando el buffer aunque la GPU este procesando.
function captureTick() {
  if (!scanning) return;
  if (video.videoWidth && !showRefined) {
    try {
      const g = grabGray();
      const img = grabFrame(960, 540, 0.85);
      pendingFrames.push({ img, gray: g, ts: Date.now() });
      if (pendingFrames.length > MAX_PENDING) pendingFrames.shift();
    } catch (e) { /* frame no listo */ }
  }
  captureTimer = setTimeout(captureTick, 240);
}

// Envio secuencial: elige el keyframe mas antiguo del buffer que ya supero
// el umbral de movimiento respecto del ultimo keyframe aceptado.
async function sendTick() {
  if (!scanning) return;
  if (!senderBusy && video.videoWidth && !showRefined) {
    let chosenIdx = -1;
    if (lastAcceptedGray === null) {
      chosenIdx = pendingFrames.length ? 0 : -1;
    } else {
      const trigger = threshold * 0.9; // margen por compresion JPEG / resize
      for (let i = 0; i < pendingFrames.length; i++) {
        if (meanAbsDiff(pendingFrames[i].gray, lastAcceptedGray) >= trigger) { chosenIdx = i; break; }
      }
    }
    if (chosenIdx >= 0) {
      const frame = pendingFrames[chosenIdx];
      pendingFrames = pendingFrames.slice(chosenIdx + 1);
      senderBusy = true;
      try {
        const res = await fetch('/live/frame', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ image: frame.img }),
        });
        const data = await res.json();
        if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
        if (data.keyframe) lastAcceptedGray = frame.gray;
        handleFrameData(data);
      } catch (err) {
        setStatus('Error enviando frame: ' + err.message);
      } finally {
        senderBusy = false;
      }
    }
  }
  if (scanning) sendTimer = setTimeout(sendTick, 110);
}

function startScan() {
  if (scanning) return;
  scanning = true;
  toggleBtn.textContent = 'Pausar recorrido';
  if (showRefined) { // volver al modo en vivo si se estaba mostrando el refinado
    showRefined = false;
    if (refinedModel) { scene.remove(refinedModel); refinedModel = null; }
    root.visible = true;
  }
  captureTick();
  sendTick();
}
function pauseScan() {
  scanning = false;
  toggleBtn.textContent = 'Reanudar recorrido';
  if (sendTimer) clearTimeout(sendTimer);
  if (captureTimer) clearTimeout(captureTimer);
  pendingFrames = [];
}

toggleBtn.addEventListener('click', () => { if (scanning) pauseScan(); else startScan(); });

const thresholdInput = document.getElementById('threshold');
const thresholdVal = document.getElementById('thVal');
thresholdInput.addEventListener('input', () => {
  threshold = parseFloat(thresholdInput.value);
  thresholdVal.textContent = threshold.toFixed(1);
});
thresholdInput.addEventListener('change', async () => {
  try {
    const res = await fetch('/live/config', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ motion_threshold: threshold }) });
    const data = await res.json();
    if (data.state) updateStats(data.state);
  } catch (err) { setStatus('No se pudo actualizar el umbral: ' + err.message); }
});

resetBtn.addEventListener('click', async () => {
  pauseScan();
  try {
    const res = await fetch('/live/reset', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
    const data = await res.json();
    clearLiveClient();
    pendingFrames = [];
    lastAcceptedGray = null;
    senderBusy = false;
    linksEl.innerHTML = '';
    if (data.state) updateStats(data.state);
    setStatus('Recorrido reiniciado. Mové la cámara para empezar el nuevo escaneo…');
    setTimeout(startScan, 350);
  } catch (err) { setStatus('Error reiniciando: ' + err.message); }
});

centerBtn.addEventListener('click', fitCurrentView);

exportBtn.addEventListener('click', async () => {
  try {
    setStatus('Exportando mapa…');
    const res = await fetch('/live/export', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
    const data = await res.json();
    if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
    linksEl.innerHTML = `<a href="${data.files.ply}" target="_blank">live_map.ply</a><a href="${data.files.meta}" target="_blank">live_meta.json</a>`;
    setStatus(`Mapa exportado (${data.state.points.toLocaleString()} puntos) en ${data.run}`);
  } catch (err) { setStatus('Error exportando: ' + err.message); }
});

refineBtn.addEventListener('click', async () => {
  pauseScan();
  refineBtn.disabled = true;
  try {
    setStatus('Reconstruyendo el recorrido completo con MapAnything multi-vista (puede tardar unos segundos)…');
    const res = await fetch('/live/refine', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ max_views: 8 }) });
    const data = await res.json();
    if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
    await new Promise((resolve, reject) => {
      loader.load(data.files.glb, (gltf) => {
        if (refinedModel) scene.remove(refinedModel);
        refinedModel = gltf.scene;
        scene.add(refinedModel);
        root.visible = false;
        showRefined = true;
        fitToBox(new THREE.Box3().setFromObject(refinedModel));
        resolve();
      }, undefined, reject);
    });
    linksEl.innerHTML =
      `<a href="${data.files.glb}" target="_blank">refined_scene.glb</a>` +
      `<a href="${data.files.ply}" target="_blank">refined_pointcloud.ply</a>` +
      `<a href="${data.files.meta}" target="_blank">refined_meta.json</a>`;
    const t = data.meta.timings_seconds.inference_seconds;
    setStatus(`Recorrido reconstruido con ${data.views_used} keyframes en ${t.toFixed(2)} s. Se muestra el GLB del recorrido; “Reanudar recorrido” sigue en modo en vivo o “Reiniciar recorrido” empieza de cero.`);
  } catch (err) {
    setStatus('Error refinando: ' + err.message);
  } finally {
    refineBtn.disabled = false;
  }
});

fetch('/health').then(r => r.json()).then(info => {
  const g = info.gpu;
  document.getElementById('gpuBadge').textContent = g ? `${g.name} · ${info.device} · libre ${g.mem_free_gb} GB` : info.device;
}).catch(() => {});

async function init() {
  try {
    await startCamera(null);
    await listCameras();
    const c922 = [...camSelect.options].find(o => /c922|logitech/i.test(o.textContent));
    if (c922 && camSelect.value !== c922.value) await startCamera(c922.value);
    await fetch('/live/reset', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' })
      .then(r => r.json()).then(d => {
        if (d.state) {
          updateStats(d.state);
          threshold = d.state.motion_threshold;
          thresholdInput.value = threshold;
          thresholdVal.textContent = threshold.toFixed(1);
        }
      }).catch(() => {});
    pendingFrames = [];
    lastAcceptedGray = null;
    senderBusy = false;
    setStatus('Cámara lista. Recorré la habitación moviendo la cámara despacio: los keyframes se eligen solos por distancia recorrida…');
    startScan();
  } catch (err) {
    setStatus('No se pudo iniciar la cámara: ' + err.message);
  }
}
init();
</script>
</body>
</html>
"""


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "MapAnythingLocal/1.0"
    engine: Engine = None  # asignado en main
    live: LiveMapper = None  # asignado en main

    def log_message(self, fmt, *args):  # noqa: A003
        print("[http] " + fmt % args, flush=True)

    # -- helpers -----------------------------------------------------------
    def _send(self, status: int, body: bytes, content_type: str):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _send_json(self, status: int, obj: dict):
        self._send(status, json.dumps(obj).encode("utf-8"), "application/json; charset=utf-8")

    def _send_file(self, path: Path):
        if not path.is_file():
            self._send_json(404, {"ok": False, "error": "archivo no encontrado"})
            return
        ctype = mimetypes.guess_type(str(path))[0] or "application/octet-stream"
        if path.suffix.lower() == ".glb":
            ctype = "model/gltf-binary"
        if path.suffix.lower() in {".js", ".mjs"}:
            ctype = "text/javascript; charset=utf-8"
        data = path.read_bytes()
        self._send(200, data, ctype)

    # -- verbs -------------------------------------------------------------
    def do_OPTIONS(self):  # noqa: N802
        self._send(204, b"", "text/plain")

    def do_GET(self):  # noqa: N802
        path = unquote(urlparse(self.path).path)
        if path in ("/", "/index.html"):
            self._send(200, INDEX_HTML.encode("utf-8"), "text/html; charset=utf-8")
            return
        if path in ("/live", "/live/"):
            self._send(200, LIVE_HTML.encode("utf-8"), "text/html; charset=utf-8")
            return
        if path == "/favicon.ico":
            self._send(204, b"", "image/x-icon")
            return
        if path == "/health":
            info = self.engine.info()
            if self.live is not None:
                st = self.live.stats()
                info["live"] = {
                    "run": st["run"],
                    "keyframes": st["keyframes"],
                    "points": st["points"],
                    "motion_threshold": st["motion_threshold"],
                    "voxel_size": st["voxel_size"],
                }
            self._send_json(200, info)
            return
        if path.startswith("/files/"):
            parts = path[len("/files/"):].split("/")
            if len(parts) != 2 or not RUN_RE.match(parts[0]) or not RUN_RE.match(parts[1]):
                self._send_json(400, {"ok": False, "error": "ruta invalida"})
                return
            self._send_file((OUT_ROOT / parts[0] / parts[1]).resolve())
            return
        if path.startswith("/static/three/"):
            rel = path[len("/static/three/"):]
            candidate = (THREE_ROOT / rel).resolve()
            try:
                candidate.relative_to(THREE_ROOT.resolve())
            except ValueError:
                self._send_json(403, {"ok": False, "error": "ruta invalida"})
                return
            self._send_file(candidate)
            return
        self._send_json(404, {"ok": False, "error": "no encontrado"})

    def _read_json(self) -> dict:
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0:
            return {}
        if length > MAX_BODY:
            raise ValueError(f"Content-Length invalido ({length}); maximo {MAX_BODY} bytes")
        raw = self.rfile.read(length)
        if not raw:
            return {}
        return json.loads(raw.decode("utf-8"))

    def do_POST(self):  # noqa: N802
        path = urlparse(self.path).path
        routes = {"/reconstruct", "/live/frame", "/live/reset", "/live/export", "/live/refine", "/live/config"}
        if path not in routes:
            self._send_json(404, {"ok": False, "error": "no encontrado"})
            return
        try:
            payload = self._read_json()
            t0 = time.time()
            if path == "/reconstruct":
                images = payload.get("images")
                if not isinstance(images, list):
                    raise ValueError("Se esperaba JSON con 'images': [base64, ...]")
                result = self.engine.reconstruct(images)
                print(
                    f"[reconstruct] {result['run']}: {result['meta']['num_views']} vista(s), "
                    f"inferencia {result['meta']['timings_seconds']['inference_seconds']}s, "
                    f"total request {round(time.time() - t0, 2)}s",
                    flush=True,
                )
            elif path == "/live/frame":
                image = payload.get("image")
                if not isinstance(image, str):
                    raise ValueError("Se esperaba JSON con 'image': dataURL JPEG base64")
                result = self.live.process_frame(image)
                if result.get("keyframe"):
                    st = result["state"]
                    print(
                        f"[live] keyframe #{result['index']}: +{result['new_points']} pts, "
                        f"inferencia {result['timing']['inference_seconds']}s, "
                        f"total {st['points']} pts",
                        flush=True,
                    )
            elif path == "/live/reset":
                state = self.live.reset()
                result = {"ok": True, "state": state}
                print("[live] mapa reiniciado", flush=True)
            elif path == "/live/config":
                if "motion_threshold" not in payload:
                    raise ValueError("Falta 'motion_threshold'")
                state = self.live.set_threshold(payload["motion_threshold"])
                result = {"ok": True, "state": state}
                print(f"[live] umbral de movimiento = {state['motion_threshold']}", flush=True)
            elif path == "/live/export":
                result = self.live.export()
                print(f"[live] export {result['run']}: {result['state']['points']} pts", flush=True)
            elif path == "/live/refine":
                max_views = int(payload.get("max_views", 8))
                result = self.live.refine(max_views=max_views)
                print(
                    f"[live] refine {result['run']}: {result['views_used']} vistas, "
                    f"inferencia {result['meta']['timings_seconds']['inference_seconds']}s",
                    flush=True,
                )
            self._send_json(200, result)
        except Exception as exc:  # noqa: BLE001
            traceback.print_exc()
            self._send_json(500, {"ok": False, "error": str(exc)})


def main(argv=None):
    ap = argparse.ArgumentParser(description="Servidor local MapAnything + visor web")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8766)
    ap.add_argument("--apache", action="store_true", help="Usar modelo facebook/map-anything-apache")
    ap.add_argument("--model", default=None)
    ap.add_argument("--device", choices=["auto", "cuda", "cpu"], default="auto")
    args = ap.parse_args(argv)

    if not (THREE_ROOT / "build" / "three.module.js").is_file():
        print(
            f"AVISO: no se encontro three.js en {THREE_ROOT}. "
            "El visor web va a fallar; instalar dependencias en el workspace (npm install)."
        )

    model_name = args.model or ("facebook/map-anything-apache" if args.apache else "facebook/map-anything")
    print(f"Cargando {model_name} ...", flush=True)
    Handler.engine = Engine(model_name=model_name, device=args.device)
    Handler.live = LiveMapper(Handler.engine)
    OUT_ROOT.mkdir(parents=True, exist_ok=True)
    httpd = ThreadingHTTPServer((args.host, args.port), Handler)
    httpd.daemon_threads = True
    print(
        f"Visor listo en http://{args.host}:{args.port}/  "
        f"(mapeo en vivo: http://{args.host}:{args.port}/live)  Ctrl+C para salir",
        flush=True,
    )
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nSaliendo...")
    finally:
        httpd.server_close()


if __name__ == "__main__":
    main()

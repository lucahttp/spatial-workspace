"""
Cloud Room Intelligence FastAPI Server for Google Colab Pro (L4/A100 GPU).

Exposes the exact unified JSON contract expected by Godot's `CloudSpatialApiClient`:
  - POST /                            (unified dispatcher matching HF Inference Endpoint)
  - POST /v1/spatiallm/layout         (SpatialLM 1.1: noisy PLY -> clean walls/doors/windows/objects)
  - POST /v1/mapanything/reconstruct  (MapAnything: calibrated keyframes -> metric .glb)
  - GET  /health
"""

from __future__ import annotations

import base64
import hmac
import io
import os
import re
import tempfile
from typing import Any

from fastapi import Depends, FastAPI, Header, HTTPException, Response
from pydantic import BaseModel

SPATIAL_API_TOKEN = os.environ.get("SPATIAL_API_TOKEN", "").strip()
SPATIALLM_MODEL_ID = os.environ.get("SPATIALLM_MODEL_ID", "manycore-research/SpatialLM1.1-Llama-1B")
MAPANYTHING_MODEL_ID = os.environ.get("MAPANYTHING_MODEL_ID", "facebook/map-anything-apache-v1")

app = FastAPI(title="Spatial Workspace Cloud Room AI", version="1.0.0")

_spatiallm_pipeline: Any = None
_mapanything_model: Any = None


class UnifiedRequest(BaseModel):
    inputs: dict[str, Any] | None = None
    task: str | None = None
    ply_base64: str | None = None
    keyframes: list[dict[str, Any]] | None = None
    prompt_hint: str | None = ""


def _verify_auth(authorization: str | None = Header(default=None)) -> None:
    if not SPATIAL_API_TOKEN:
        return
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Missing Bearer token")
    supplied = authorization.removeprefix("Bearer ").strip()
    if not hmac.compare_digest(supplied, SPATIAL_API_TOKEN):
        raise HTTPException(status_code=403, detail="Invalid token")


def _parse_spatiallm_commands(commands_text: str) -> dict[str, list[dict[str, Any]]]:
    """Converts SpatialLM text output (wall/door/window/bbox commands) into Godot layout JSON."""
    layout: dict[str, list[dict[str, Any]]] = {
        "walls": [],
        "doors": [],
        "windows": [],
        "objects": [],
    }
    for raw_line in commands_text.splitlines():
        line = raw_line.strip()
        if "=" not in line:
            continue
        rhs = line.split("=", 1)[1].strip()
        m = re.match(r"^(\w+)\((.*)\)$", rhs)
        if not m:
            continue
        kind = m.group(1).lower()
        nums_and_strs = [p.strip().strip("'\"") for p in m.group(2).split(",")]
        if kind == "wall" and len(nums_and_strs) >= 7:
            ax, ay, az, bx, by, bz, height = [float(x) for x in nums_and_strs[:7]]
            layout["walls"].append({
                "start": [ax, az, ay],
                "end": [bx, bz, by],
                "height": height,
                "thickness": float(nums_and_strs[7]) if len(nums_and_strs) > 7 else 0.12,
            })
        elif kind in ("door", "window") and len(nums_and_strs) >= 9:
            _, cx, cy, cz, yaw, sx, sy, sz = nums_and_strs[0], *[float(x) for x in nums_and_strs[1:8]]
            key = "doors" if kind == "door" else "windows"
            layout[key].append({
                "center": [cx, cz, cy],
                "size": [sx, sz, sy],
                "yaw_deg": yaw * 57.29578 if abs(yaw) <= 6.3 else yaw,
            })
        elif kind == "bbox" and len(nums_and_strs) >= 8:
            label = nums_and_strs[0]
            cx, cy, cz, yaw, sx, sy, sz = [float(x) for x in nums_and_strs[1:8]]
            layout["objects"].append({
                "label": label,
                "center": [cx, cz, cy],
                "size": [sx, sz, sy],
                "yaw_deg": yaw * 57.29578 if abs(yaw) <= 6.3 else yaw,
            })
    return layout


def _ply_fallback_layout(ply_bytes: bytes) -> dict[str, Any]:
    """Minimal geometric bounding-box fallback when SpatialLM dependencies are absent."""
    import numpy as np
    import open3d as o3d

    with tempfile.NamedTemporaryFile(suffix=".ply", delete=True) as tmp:
        tmp.write(ply_bytes)
        tmp.flush()
        pcd = o3d.io.read_point_cloud(tmp.name)

    pts = np.asarray(pcd.points)
    if pts.size == 0:
        return {"walls": [], "doors": [], "windows": [], "objects": [], "backend": "empty"}

    mins = pts.min(axis=0)
    maxs = pts.max(axis=0)
    h = float(max(2.2, maxs[1] - mins[1]))
    x0, z0 = float(mins[0]), float(mins[2])
    x1, z1 = float(maxs[0]), float(maxs[2])
    y0 = float(mins[1])

    walls = [
        {"start": [x0, y0, z0], "end": [x1, y0, z0], "height": h, "thickness": 0.12},
        {"start": [x1, y0, z0], "end": [x1, y0, z1], "height": h, "thickness": 0.12},
        {"start": [x1, y0, z1], "end": [x0, y0, z1], "height": h, "thickness": 0.12},
        {"start": [x0, y0, z1], "end": [x0, y0, z0], "height": h, "thickness": 0.12},
    ]
    return {"walls": walls, "doors": [], "windows": [], "objects": [], "backend": "open3d_bounds_fallback"}


def _run_spatiallm(ply_bytes: bytes, prompt_hint: str = "") -> dict[str, Any]:
    global _spatiallm_pipeline
    try:
        from spatiallm import LayoutModel  # Provided when SpatialLM repo is installed in Colab

        if _spatiallm_pipeline is None:
            _spatiallm_pipeline = LayoutModel.from_pretrained(SPATIALLM_MODEL_ID)
        with tempfile.NamedTemporaryFile(suffix=".ply", delete=True) as tmp:
            tmp.write(ply_bytes)
            tmp.flush()
            raw_commands = _spatiallm_pipeline.predict_from_ply(tmp.name, hint=prompt_hint)
        parsed = _parse_spatiallm_commands(str(raw_commands))
        parsed["backend"] = SPATIALLM_MODEL_ID
        parsed["raw"] = str(raw_commands)
        return parsed
    except Exception as exc:
        fallback = _ply_fallback_layout(ply_bytes)
        fallback["note"] = f"Fallback used because SpatialLM runtime failed: {exc}"
        return fallback


def _run_mapanything(keyframes: list[dict[str, Any]]) -> bytes:
    """Reconstructs metric GLB bytes from calibrated PICO 4 Ultra keyframes via MapAnything."""
    global _mapanything_model
    import numpy as np
    from PIL import Image
    import trimesh

    decoded_images: list[np.ndarray] = []
    poses: list[np.ndarray] = []
    for kf in keyframes:
        raw_img = base64.b64decode(kf["image_jpg_base64"])
        pil = Image.open(io.BytesIO(raw_img)).convert("RGB")
        decoded_images.append(np.asarray(pil))
        poses.append(np.array(kf["extrinsics_row_major"], dtype=np.float32).reshape(4, 4))

    try:
        import torch
        from mapanything.models import MapAnything  # Provided when facebookresearch/map-anything is installed

        if _mapanything_model is None:
            device = "cuda" if torch.cuda.is_available() else "cpu"
            _mapanything_model = MapAnything.from_pretrained(MAPANYTHING_MODEL_ID).to(device).eval()

        views = []
        for idx, img_arr in enumerate(decoded_images):
            kf = keyframes[idx]
            fx, fy = kf.get("focal_length", [500.0, 500.0])
            cx, cy = kf.get("principal_point", [img_arr.shape[1] * 0.5, img_arr.shape[0] * 0.5])
            intrinsics = np.array([[fx, 0.0, cx], [0.0, fy, cy], [0.0, 0.0, 1.0]], dtype=np.float32)
            views.append({
                "img": img_arr,
                "intrinsics": intrinsics,
                "camera_poses": poses[idx],
            })

        with torch.no_grad():
            outputs = _mapanything_model.infer(views, memory_efficient_inference=True)

        all_pts = []
        all_cols = []
        for idx, pred in enumerate(outputs):
            pts3d = pred["pts3d"].detach().cpu().numpy().reshape(-1, 3)
            cols = (decoded_images[idx].reshape(-1, 3)).astype(np.uint8)
            step = max(1, len(pts3d) // 25000)
            all_pts.append(pts3d[::step])
            all_cols.append(cols[::step])

        pc = trimesh.points.PointCloud(np.concatenate(all_pts, axis=0), colors=np.concatenate(all_cols, axis=0))
        scene = trimesh.Scene([pc])
        return scene.export(file_type="glb")
    except Exception:
        # Lightweight camera-frustum marker fallback if MapAnything is not installed yet
        scene = trimesh.Scene()
        for pose in poses:
            marker = trimesh.creation.box(extents=[0.12, 0.08, 0.04], transform=pose)
            scene.add_geometry(marker)
        return scene.export(file_type="glb")


@app.get("/health")
def health() -> dict[str, Any]:
    return {
        "ok": True,
        "spatiallm_model": SPATIALLM_MODEL_ID,
        "mapanything_model": MAPANYTHING_MODEL_ID,
    }


@app.post("/", dependencies=[Depends(_verify_auth)])
def unified_dispatch(req: UnifiedRequest) -> Any:
    body = req.inputs if req.inputs is not None else req.model_dump()
    task = body.get("task", "")

    if task == "spatiallm_layout":
        ply_b64 = body.get("ply_base64", "")
        if not ply_b64:
            raise HTTPException(status_code=400, detail="Missing ply_base64")
        ply_bytes = base64.b64decode(ply_b64)
        return {"layout": _run_spatiallm(ply_bytes, body.get("prompt_hint", ""))}

    if task == "mapanything_reconstruct":
        keyframes = body.get("keyframes", [])
        if not keyframes:
            raise HTTPException(status_code=400, detail="Missing keyframes")
        glb_bytes = _run_mapanything(keyframes)
        return {"glb_base64": base64.b64encode(glb_bytes).decode("ascii")}

    raise HTTPException(status_code=400, detail=f"Unsupported task '{task}'")


@app.post("/v1/spatiallm/layout", dependencies=[Depends(_verify_auth)])
def spatiallm_route(req: UnifiedRequest) -> dict[str, Any]:
    body = req.inputs if req.inputs is not None else req.model_dump()
    ply_bytes = base64.b64decode(body.get("ply_base64", ""))
    return {"layout": _run_spatiallm(ply_bytes, body.get("prompt_hint", ""))}


@app.post("/v1/mapanything/reconstruct", dependencies=[Depends(_verify_auth)])
def mapanything_route(req: UnifiedRequest) -> Response:
    body = req.inputs if req.inputs is not None else req.model_dump()
    glb_bytes = _run_mapanything(body.get("keyframes", []))
    return Response(content=glb_bytes, media_type="model/gltf-binary")

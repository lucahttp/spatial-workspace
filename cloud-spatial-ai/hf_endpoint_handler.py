"""
Hugging Face Inference Endpoint Custom Handler (`handler.py`).

Implements the exact same JSON schema as `colab_spatial_room_server.py`, so
Godot's `CloudSpatialApiClient` can target either Google Colab Pro or an
auto-scaling NVIDIA GPU Hugging Face Inference Endpoint with zero code changes.
"""

from __future__ import annotations

import base64
from typing import Any

from colab_spatial_room_server import _run_mapanything, _run_spatiallm


class EndpointHandler:
    """HF Inference Toolkit custom handler entrypoint."""

    def __init__(self, path: str = "") -> None:
        self.model_dir = path

    def __call__(self, data: dict[str, Any]) -> dict[str, Any]:
        payload = data.get("inputs", data)
        task = payload.get("task", "")

        if task == "spatiallm_layout":
            ply_b64 = payload.get("ply_base64", "")
            if not ply_b64:
                return {"error": "Missing ply_base64"}
            ply_bytes = base64.b64decode(ply_b64)
            return {
                "layout": _run_spatiallm(ply_bytes, payload.get("prompt_hint", ""))
            }

        if task == "mapanything_reconstruct":
            keyframes = payload.get("keyframes", [])
            if not keyframes:
                return {"error": "Missing keyframes"}
            glb_bytes = _run_mapanything(keyframes)
            return {"glb_base64": base64.b64encode(glb_bytes).decode("ascii")}

        return {"error": f"Unknown task '{task}'"}

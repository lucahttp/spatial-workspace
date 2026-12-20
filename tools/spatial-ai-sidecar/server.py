#!/usr/bin/env python3
"""Spatial AI LAN sidecar for PICO 4 Ultra / OpenXR observations.

Zero-dependency Python 3.12 standard-library HTTP service that:
  * accepts ``xr.observation.v1`` keyframes over LAN,
  * pose-gates redundant VLM calls with keyframe deduplication,
  * cascades to a LAN OpenAI-compatible VLM (Qwen3-VL / MolmoPoint) and/or
    Gemini Robotics ER (cloud escalation),
  * deterministically lifts 2D grounding to 3D using a pinhole camera model,
  * fuses detections with authoritative local tracks into a versioned scene graph.

Configuration is read exclusively from environment variables. No secrets are
stored in this file.
"""

from __future__ import annotations

import argparse
import base64
import copy
import hmac
import json
import math
import os
import re
import socketserver
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SERVICE_NAME = "spatial-ai-sidecar"
OBSERVATION_SCHEMA = "xr.observation.v1"
RESULT_SCHEMA = "xr.observation.result.v1"
LAYOUT_SCHEMA = "xr.spatial_layout.v1"

MAX_BODY_BYTES = 10 * 1024 * 1024  # 10 MB
MAX_PROVIDER_RESPONSE_BYTES = 16 * 1024 * 1024

POSE_MOVE_THRESHOLD_M = 0.15
POSE_ROTATE_THRESHOLD_DEG = 8.0
KEYFRAME_FRESHNESS_S = 2.0

DEFAULT_DEPTH_M = 2.0
MATCH_DISTANCE_M = 0.90
MAX_RELATIONS = 512
MAX_OBJECTS_IN_PROMPT = 24

GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta/models"
DEFAULT_VLM_MODEL = "Qwen/Qwen3-VL-8B-Instruct"
DEFAULT_GEMINI_MODEL = "gemini-robotics-er-2-preview"

_DEBUG = bool(os.environ.get("SPATIAL_SIDECAR_VERBOSE"))


def _vlog(message: str) -> None:
    if _DEBUG:
        print(f"[{SERVICE_NAME}] {message}", flush=True)


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------


def is_loopback_host(host: str) -> bool:
    h = (host or "").strip().lower()
    return h in ("127.0.0.1", "localhost", "::1")


class SidecarConfig:
    """Runtime configuration sourced from environment variables."""

    def __init__(self, env=None, host=None, port=None, token=None, allow_unauth_lan=None):
        env = os.environ if env is None else env
        self.host = (host if host is not None else env.get("SPATIAL_SIDECAR_HOST", "127.0.0.1")) or "127.0.0.1"
        raw_port = port if port is not None else env.get("SPATIAL_SIDECAR_PORT", "8765")
        try:
            self.port = int(raw_port)
        except (TypeError, ValueError):
            self.port = 8765
        if self.port < 0 or self.port > 65535:
            self.port = 8765

        tok = token if token is not None else env.get("SPATIAL_LAN_TOKEN", "")
        self.lan_token = (tok or "").strip()
        if allow_unauth_lan is not None:
            self.allow_unauth_lan = bool(allow_unauth_lan)
        else:
            raw_unauth = (env.get("SPATIAL_ALLOW_UNAUTH_LAN") or "").strip().lower()
            self.allow_unauth_lan = raw_unauth in ("1", "true", "yes", "on")

        self.vlm_base_url = (env.get("SPATIAL_VLM_BASE_URL") or "").strip()
        self.vlm_model = (env.get("SPATIAL_VLM_MODEL") or DEFAULT_VLM_MODEL).strip() or DEFAULT_VLM_MODEL
        self.vlm_api_key = (env.get("SPATIAL_VLM_API_KEY") or "").strip()

        self.gemini_api_key = (env.get("GEMINI_API_KEY") or "").strip()
        self.gemini_model = (
            env.get("GEMINI_SPATIAL_MODEL") or DEFAULT_GEMINI_MODEL
        ).strip() or DEFAULT_GEMINI_MODEL

        self.upstream_3d_url = (env.get("SPATIAL_3D_UPSTREAM_URL") or "").strip()
        self.provider_timeout_s = 30.0

    @property
    def has_vlm(self) -> bool:
        return bool(self.vlm_base_url)

    @property
    def has_gemini(self) -> bool:
        return bool(self.gemini_api_key)

    @property
    def has_spatial_3d(self) -> bool:
        return bool(self.upstream_3d_url)


# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------


class ApiError(Exception):
    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


class ProviderError(Exception):
    pass


# ---------------------------------------------------------------------------
# Small math / parsing helpers
# ---------------------------------------------------------------------------


def _is_number(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(float(value))


def _to_float(value, default=None):
    if _is_number(value):
        return float(value)
    return default


def _clamp(value: float, lo: float, hi: float) -> float:
    if not math.isfinite(value):
        return lo
    return max(lo, min(hi, value))


def _round_vec(vec):
    return [round(float(v), 5) for v in vec]


def _parse_vec3(value):
    """Parse a 3D vector from list/tuple or dict with x/y/z keys."""
    if isinstance(value, dict):
        if all(k in value for k in ("x", "y", "z")):
            vals = [_to_float(value.get(k)) for k in ("x", "y", "z")]
            if all(v is not None for v in vals):
                return (vals[0], vals[1], vals[2])
        for key in ("value", "values", "xyz"):
            if key in value:
                return _parse_vec3(value[key])
        return None
    if isinstance(value, (list, tuple)) and len(value) >= 3:
        vals = [_to_float(value[i]) for i in range(3)]
        if all(v is not None for v in vals):
            return (vals[0], vals[1], vals[2])
    return None


def _parse_quat_xyzw(value):
    if isinstance(value, dict):
        if all(k in value for k in ("x", "y", "z", "w")):
            vals = [_to_float(value.get(k)) for k in ("x", "y", "z", "w")]
            if all(v is not None for v in vals):
                return _normalize_quat(vals)
        for key in ("xyzw", "value", "values"):
            if key in value:
                return _parse_quat_xyzw(value[key])
        return None
    if isinstance(value, (list, tuple)) and len(value) >= 4:
        vals = [_to_float(value[i]) for i in range(4)]
        if all(v is not None for v in vals):
            return _normalize_quat(vals)
    return None


def _normalize_quat(q):
    x, y, z, w = (float(q[0]), float(q[1]), float(q[2]), float(q[3]))
    norm = math.sqrt(x * x + y * y + z * z + w * w)
    if norm < 1e-9 or not math.isfinite(norm):
        return (0.0, 0.0, 0.0, 1.0)
    return (x / norm, y / norm, z / norm, w / norm)


def _quat_conj(q):
    return (-q[0], -q[1], -q[2], q[3])


def _quat_rotate(q, v):
    """Rotate 3D vector v by unit quaternion q (xyzw)."""
    x, y, z, w = _normalize_quat(q)
    vx, vy, vz = v
    tx = 2.0 * (y * vz - z * vy)
    ty = 2.0 * (z * vx - x * vz)
    tz = 2.0 * (x * vy - y * vx)
    return (
        vx + w * tx + (y * tz - z * ty),
        vy + w * ty + (z * tx - x * tz),
        vz + w * tz + (x * ty - y * tx),
    )


def _quat_angle_deg(q1, q2) -> float:
    a = _normalize_quat(q1)
    b = _normalize_quat(q2)
    dot = abs(a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3])
    dot = _clamp(dot, 0.0, 1.0)
    return math.degrees(2.0 * math.acos(dot))


def _vec_distance(a, b) -> float:
    return math.sqrt(
        (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2
    )


def _aabb_iou(center_a, size_a, center_b, size_b) -> float:
    ax1, ay1, az1 = (center_a[i] - size_a[i] * 0.5 for i in range(3))
    ax2, ay2, az2 = (center_a[i] + size_a[i] * 0.5 for i in range(3))
    bx1, by1, bz1 = (center_b[i] - size_b[i] * 0.5 for i in range(3))
    bx2, by2, bz2 = (center_b[i] + size_b[i] * 0.5 for i in range(3))
    ix = max(0.0, min(ax2, bx2) - max(ax1, bx1))
    iy = max(0.0, min(ay2, by2) - max(ay1, by1))
    iz = max(0.0, min(az2, bz2) - max(az1, bz1))
    inter = ix * iy * iz
    if inter <= 0.0:
        return 0.0
    vol_a = max(1e-9, size_a[0] * size_a[1] * size_a[2])
    vol_b = max(1e-9, size_b[0] * size_b[1] * size_b[2])
    union = vol_a + vol_b - inter
    return _clamp(inter / union, 0.0, 1.0) if union > 0 else 0.0


def _extract_camera_pose(payload):
    """Return (translation_xyz, quat_xyzw) or None when camera_pose absent."""
    pose = payload.get("camera_pose")
    if pose is None:
        return None
    if not isinstance(pose, dict):
        raise ApiError(400, "invalid_camera_pose")
    # Allow nested wrappers such as {"T_world_camera": {...}}.
    for nested_key in ("T_world_camera", "T_world_head", "pose", "camera"):
        nested = pose.get(nested_key)
        if isinstance(nested, dict):
            pose = nested
            break
    trans_raw = None
    for key in (
        "translation_m",
        "position_m",
        "world_position_m",
        "translation",
        "position",
        "world_position",
        "t",
        "offset",
        "center",
    ):
        if key in pose:
            trans_raw = pose[key]
            break
    translation = _parse_vec3(trans_raw)
    if translation is None:
        translation = (0.0, 0.0, 0.0)

    rot_raw = None
    for key in (
        "rotation_xyzw",
        "orientation_xyzw",
        "world_rotation_xyzw",
        "rotation",
        "orientation",
        "quaternion",
        "quaternion_xyzw",
        "q",
        "rot",
    ):
        if key in pose:
            rot_raw = pose[key]
            break
    rotation = _parse_quat_xyzw(rot_raw)
    if rotation is None:
        rotation = (0.0, 0.0, 0.0, 1.0)
    return (translation, rotation)


def _parse_intrinsics(payload):
    raw = payload.get("intrinsics")
    if raw is None and isinstance(payload.get("camera"), dict):
        raw = payload["camera"].get("intrinsics")
    if raw is None:
        raw = {}
    if not isinstance(raw, dict):
        raise ApiError(400, "invalid_intrinsics")

    def pick_num(keys, default):
        for key in keys:
            if key in raw:
                val = _to_float(raw.get(key))
                if val is not None and val > 0:
                    return val
        return default

    width = pick_num(("width", "image_width", "w"), 1280.0)
    height = pick_num(("height", "image_height", "h"), 720.0)
    fx = pick_num(("fx", "focal_x", "f_x"), width * 0.85)
    fy = pick_num(("fy", "focal_y", "f_y"), fx)
    cx = pick_num(("cx", "principal_x", "c_x", "ppx"), width * 0.5)
    cy = pick_num(("cy", "principal_y", "c_y", "ppy"), height * 0.5)
    return {"width": width, "height": height, "fx": fx, "fy": fy, "cx": cx, "cy": cy}


def _parse_confidence(value, default=0.6) -> float:
    if _is_number(value):
        num = float(value)
        if num > 1.0:
            num = num / 100.0 if num <= 100.0 else 1.0
        return round(_clamp(num, 0.0, 1.0), 4)
    if isinstance(value, str):
        text = value.strip()
        if text.endswith("%"):
            try:
                return round(_clamp(float(text[:-1]) / 100.0, 0.0, 1.0), 4)
            except ValueError:
                return default
        try:
            num = float(text)
            if num > 1.0:
                num = num / 100.0 if num <= 100.0 else 1.0
            return round(_clamp(num, 0.0, 1.0), 4)
        except ValueError:
            return default
    return default


def _clean_label(value, default="object") -> str:
    if value is None:
        return default
    if isinstance(value, (list, tuple)):
        value = value[0] if value else default
    if isinstance(value, dict):
        for key in ("label", "name", "class"):
            if key in value:
                return _clean_label(value[key], default)
        return default
    text = str(value).strip().lower()
    text = re.sub(r"\s+", " ", text)
    if not text:
        return default
    return text[:80]


_SYNONYMS = {
    "mug": "cup",
    "teacup": "cup",
    "coffee cup": "cup",
    "cup": "cup",
    "desk": "table",
    "coffee table": "table",
    "dining table": "table",
    "side table": "table",
    "table": "table",
    "couch": "sofa",
    "sofa": "sofa",
    "television": "tv",
    "monitor": "monitor",
    "screen": "monitor",
    "smartphone": "phone",
    "cell phone": "phone",
    "mobile phone": "phone",
    "phone": "phone",
    "water bottle": "bottle",
    "bottle": "bottle",
    "notebook": "book",
    "book": "book",
    "laptop computer": "laptop",
    "laptop": "laptop",
    "potted plant": "plant",
    "houseplant": "plant",
    "plant": "plant",
    "doorway": "door",
    "door": "door",
    "window frame": "window",
    "window": "window",
    "wall": "wall",
    "floor": "floor",
    "ceiling": "ceiling",
    "chair": "chair",
    "stool": "chair",
    "bed": "bed",
    "shelf": "shelf",
    "cabinet": "cabinet",
    "lamp": "lamp",
    "light": "lamp",
    "box": "box",
    "bag": "bag",
    "backpack": "backpack",
    "keyboard": "keyboard",
    "mouse": "mouse",
    "headset": "headset",
    "person": "person",
}


def _canonical_label(label: str) -> str:
    cleaned = _clean_label(label)
    return _SYNONYMS.get(cleaned, cleaned)


def _labels_compatible(a: str, b: str) -> bool:
    return _canonical_label(a) == _canonical_label(b)


def _parse_local_tracks(payload):
    raw_tracks = payload.get("local_tracks")
    if raw_tracks is None:
        return []
    if not isinstance(raw_tracks, list):
        raise ApiError(400, "invalid_local_tracks")
    tracks = []
    for index, item in enumerate(raw_tracks):
        if not isinstance(item, dict):
            raise ApiError(400, "invalid_local_tracks")
        obb = item.get("obb") if isinstance(item.get("obb"), dict) else {}
        center_raw = None
        for src in (item, obb):
            for key in (
                "center_m",
                "center",
                "position_m",
                "position",
                "translation_m",
                "translation",
                "centroid",
                "origin_m",
            ):
                if key in src:
                    center_raw = src[key]
                    break
            if center_raw is not None:
                break
        center = _parse_vec3(center_raw)
        if center is None:
            continue
        size_raw = None
        for src in (item, obb):
            for key in ("size_m", "size", "dimensions_m", "dimensions", "extent", "extents"):
                if key in src:
                    size_raw = src[key]
                    break
            if size_raw is not None:
                break
        size = _parse_vec3(size_raw)
        if size is None:
            size = (0.2, 0.2, 0.2)
        size = tuple(_clamp(abs(v), 0.02, 50.0) for v in size)

        local_id = None
        for key in ("local_id", "id", "track_id", "object_id"):
            if item.get(key) is not None:
                local_id = str(item.get(key))
                break
        label = _clean_label(
            item.get("label")
            if item.get("label") is not None
            else item.get("class")
            if item.get("class") is not None
            else item.get("name")
            if item.get("name") is not None
            else item.get("category")
        )
        confidence = _parse_confidence(
            item.get("confidence", item.get("score", 0.85)), 0.85
        )
        anchor_uuid = None
        for key in ("anchor_uuid", "anchor_id", "spatial_anchor_uuid"):
            val = item.get(key)
            if val is not None:
                anchor_uuid = str(val)
                break
        tracks.append(
            {
                "index": index,
                "local_id": local_id,
                "label": label,
                "center": center,
                "size": size,
                "confidence": confidence,
                "anchor_uuid": anchor_uuid,
            }
        )
    return tracks


def _payload_timestamp_ms(payload) -> int:
    val = payload.get("timestamp_ms")
    if _is_number(val):
        return int(val)
    for key in ("timestamp", "capture_time_ms"):
        val = payload.get(key)
        if _is_number(val):
            return int(val)
    return int(time.time() * 1000)


def _truthy_force(payload) -> bool:
    if payload.get("force") is True:
        return True
    req = payload.get("request")
    if isinstance(req, dict) and req.get("force") is True:
        return True
    return False


def _explicit_prompt(payload) -> str:
    control = {"", "auto", "default", "none"}
    for key in ("prompt",):
        val = payload.get(key)
        if isinstance(val, str) and val.strip() and val.strip().lower() not in control:
            return val.strip()
    req = payload.get("request")
    if isinstance(req, dict):
        val = req.get("prompt")
        if isinstance(val, str) and val.strip() and val.strip().lower() not in control:
            return val.strip()
    return ""


def _wants_cloud(payload) -> bool:
    """Detect explicit cloud escalation in tasks/request metadata."""
    if payload.get("prefer_cloud") is True or payload.get("escalate_to_cloud") is True:
        return True
    for key in ("tier", "provider", "mode"):
        val = payload.get(key)
        if isinstance(val, str) and val.strip().lower() in ("cloud", "gemini", "escalate", "escalated"):
            return True

    def inspect(value, depth=0):
        if depth > 4:
            return False
        if isinstance(value, str):
            text = value.strip().lower()
            if text in ("cloud", "gemini", "escalate", "escalation", "escalate_cloud", "cloud_escalation"):
                return True
            if any(tok in text for tok in ("escalat", "cloud", "gemini")):
                return True
            return False
        if isinstance(value, dict):
            return any(inspect(v, depth + 1) for v in value.values())
        if isinstance(value, (list, tuple)):
            return any(inspect(v, depth + 1) for v in value)
        return False

    for key in ("tasks", "task", "request"):
        if key in payload and inspect(payload[key]):
            return True
    return False


def _collect_label_hints(payload):
    hints = []

    def add(val):
        if isinstance(val, str):
            text = val.strip()
            if text and not any(tok in text.lower() for tok in ("detect", "ground", "escalat", "cloud", "gemini")):
                hints.append(text)
        elif isinstance(val, (list, tuple)):
            for v in val:
                add(v)

    for key in ("labels", "targets", "queries"):
        if key in payload:
            add(payload[key])
    req = payload.get("request")
    if isinstance(req, dict):
        for key in ("labels", "targets", "queries"):
            if key in req:
                add(req[key])
    seen = []
    for h in hints:
        if h not in seen:
            seen.append(h)
    return seen[:12]


# ---------------------------------------------------------------------------
# Prompting and provider calls
# ---------------------------------------------------------------------------


def _base_prompt(payload, mode: str) -> str:
    hints = _collect_label_hints(payload)
    user_prompt = _explicit_prompt(payload)
    lines = [
        "You are a calibrated spatial grounding vision model.",
        "Return ONLY valid JSON with a top-level \"detections\" array. No markdown fences, no commentary.",
    ]
    if mode == "gemini":
        lines.append(
            "Each detection: {\"label\": string, \"box_2d\": [ymin, xmin, ymax, xmax], "
            "\"point_2d\": [y, x], \"confidence\": number 0..1}. "
            "All coordinates MUST be integers normalized 0..1000 in the original image."
        )
    else:
        lines.append(
            "Each detection: {\"label\": string, \"point\": [x, y], "
            "\"box2d\": [x1, y1, x2, y2], \"confidence\": number 0..1}. "
            "All coordinates MUST be integers normalized 0..1000 (x right, y down), "
            "box2d in xyxy order."
        )
    lines.append(
        f"Focus on physical, visible objects; at most {MAX_OBJECTS_IN_PROMPT} detections. "
        "Give your best metric-free calibrated box and one point per object."
    )
    if hints:
        lines.append("Priority labels: " + ", ".join(hints) + ".")
    if user_prompt:
        lines.append("User request: " + user_prompt)
    return "\n".join(lines)


def _extract_json_value(raw):
    if isinstance(raw, (dict, list)):
        return raw
    if not isinstance(raw, str):
        raise ProviderError("provider_response_not_text")
    text = raw.strip()
    if not text:
        raise ProviderError("empty_provider_response")
    fenced = re.search(r"```(?:json)?\s*(.*?)```", text, re.DOTALL | re.IGNORECASE)
    if fenced:
        candidate = fenced.group(1).strip()
        try:
            return json.loads(candidate)
        except json.JSONDecodeError:
            pass
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        pass
    decoder = json.JSONDecoder()
    for idx, ch in enumerate(text):
        if ch not in "[{":
            continue
        try:
            obj, _end = decoder.raw_decode(text, idx)
            if isinstance(obj, (dict, list)):
                return obj
        except json.JSONDecodeError:
            continue
    raise ProviderError("provider_json_not_found")


def _post_json(url: str, body: dict, headers: dict, timeout: float):
    data = json.dumps(body, separators=(",", ":")).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read(MAX_PROVIDER_RESPONSE_BYTES + 1)
            if len(raw) > MAX_PROVIDER_RESPONSE_BYTES:
                raise ProviderError("provider_response_too_large")
            return raw.decode("utf-8", errors="replace")
    except urllib.error.HTTPError as exc:
        detail = ""
        try:
            detail = exc.read(256).decode("utf-8", errors="replace")
        except Exception:
            detail = ""
        _vlog(f"upstream HTTP {exc.code}: {detail}")
        raise ProviderError(f"upstream_http_{exc.code}") from None
    except urllib.error.URLError as exc:
        _vlog(f"upstream connection error: {exc.reason}")
        raise ProviderError("upstream_unreachable") from None
    except TimeoutError:
        raise ProviderError("upstream_timeout") from None


def _vlm_chat_url(base_url: str) -> str:
    base = base_url.strip().rstrip("/")
    if base.endswith("/chat/completions"):
        return base
    path = urllib.parse.urlsplit(base).path.rstrip("/")
    if path.endswith("/v1") or path.endswith("/openai") or path.endswith("/v1beta"):
        return base + "/chat/completions"
    return base + "/v1/chat/completions"


def _openai_content_text(data) -> str:
    if isinstance(data, dict):
        choices = data.get("choices")
        if isinstance(choices, list) and choices and isinstance(choices[0], dict):
            first = choices[0]
            msg = first.get("message")
            if not isinstance(msg, dict):
                msg = first.get("delta") if isinstance(first.get("delta"), dict) else {}
            content = msg.get("content")
            if isinstance(content, str) and content.strip():
                return content
            if isinstance(content, list):
                parts = []
                for item in content:
                    if isinstance(item, str):
                        parts.append(item)
                    elif isinstance(item, dict):
                        for key in ("text", "content"):
                            if isinstance(item.get(key), str):
                                parts.append(item[key])
                                break
                joined = "".join(parts)
                if joined.strip():
                    return joined
            for key in ("text", "output_text"):
                val = first.get(key)
                if isinstance(val, str) and val.strip():
                    return val
        for key in ("output_text", "response", "text"):
            val = data.get(key)
            if isinstance(val, str) and val.strip():
                return val
    if isinstance(data, str):
        return data
    return ""


def _gemini_content_text(data) -> str:
    if isinstance(data, dict):
        candidates = data.get("candidates")
        if isinstance(candidates, list) and candidates and isinstance(candidates[0], dict):
            content = candidates[0].get("content")
            if isinstance(content, dict):
                parts = content.get("parts")
                if isinstance(parts, list):
                    out = []
                    for part in parts:
                        if isinstance(part, dict):
                            if isinstance(part.get("text"), str):
                                out.append(part["text"])
                    if out:
                        return "".join(out)
        for key in ("output_text", "response", "text"):
            val = data.get(key)
            if isinstance(val, str) and val.strip():
                return val
    if isinstance(data, str):
        return data
    return ""


def _coerce_detection_items(raw):
    if isinstance(raw, list):
        items = raw
    elif isinstance(raw, dict):
        items = None
        for key in (
            "detections",
            "objects",
            "points",
            "predictions",
            "items",
            "results",
            "groundings",
            "labels",
            "boxes",
        ):
            if isinstance(raw.get(key), list):
                items = raw[key]
                break
        if items is None:
            for key in (
                "label",
                "name",
                "class",
                "category",
                "box",
                "box2d",
                "box_2d",
                "point",
                "point_2d",
                "bbox",
            ):
                if key in raw:
                    items = [raw]
                    break
        if items is None:
            for value in raw.values():
                if isinstance(value, list):
                    items = value
                    break
        if items is None:
            # maybe nested {"data": {"detections": ...}}
            for value in raw.values():
                if isinstance(value, dict) and any(
                    isinstance(value.get(k), list) for k in ("detections", "objects", "points")
                ):
                    return _coerce_detection_items(value)
            items = []
    else:
        items = []
    return [item for item in items if isinstance(item, dict)]


_BOX_KEYS = (
    "box2d",
    "box_2d",
    "box_2d_yxyx",
    "box",
    "bbox",
    "bounding_box",
    "2d_bounding_box",
    "box_xyxy",
    "rect",
)

_POINT_KEYS = ("point_2d", "point", "center_2d", "center", "points", "point_xy")


def _iter_numeric_leaf(value):
    if _is_number(value):
        yield abs(float(value))
    elif isinstance(value, (list, tuple)):
        for item in value:
            yield from _iter_numeric_leaf(item)
    elif isinstance(value, dict):
        for key, item in value.items():
            if key in (
                "x",
                "y",
                "x1",
                "y1",
                "x2",
                "y2",
                "xmin",
                "ymin",
                "xmax",
                "ymax",
                "x_min",
                "y_min",
                "x_max",
                "y_max",
                "left",
                "top",
                "right",
                "bottom",
                "cx",
                "cy",
                "w",
                "h",
                "width",
                "height",
            ):
                yield from _iter_numeric_leaf(item)


def _infer_coord_mode(items) -> str:
    values = []
    for item in items:
        for key in _BOX_KEYS:
            if key in item:
                values.extend(_iter_numeric_leaf(item.get(key)))
        for key in _POINT_KEYS:
            if key in item:
                values.extend(_iter_numeric_leaf(item.get(key)))
    if not values:
        return "permille"
    mx = max(values)
    if mx <= 1.001:
        return "unit"
    if mx <= 1000.001:
        return "permille"
    return "pixels"


def _scale_coord(value: float, mode: str, axis_len: float) -> float:
    num = float(value)
    if mode == "unit":
        out = num * 1000.0
    elif mode == "pixels":
        out = (num / axis_len) * 1000.0 if axis_len > 0 else num
    else:
        out = num
    return _clamp(out, 0.0, 1000.0)


def _parse_box_xyxy(raw_box, provider: str, key: str, mode: str, width: float, height: float):
    """Parse provider box into normalized [x1,y1,x2,y2] in 0..1000."""
    if raw_box is None:
        return None
    raw_xyxy = None
    if isinstance(raw_box, dict):
        def get_any(*names):
            for name in names:
                if name in raw_box and _is_number(raw_box[name]):
                    return float(raw_box[name])
            return None

        x1 = get_any("x1", "xmin", "x_min", "left", "x")
        y1 = get_any("y1", "ymin", "y_min", "top", "y")
        x2 = get_any("x2", "xmax", "x_max", "right")
        y2 = get_any("y2", "ymax", "y_max", "bottom")
        w = get_any("w", "width")
        h = get_any("h", "height")
        if x1 is not None and y1 is not None:
            if x2 is None and w is not None:
                x2 = x1 + w
            if y2 is None and h is not None:
                y2 = y1 + h
        if None not in (x1, y1, x2, y2):
            raw_xyxy = (x1, y1, x2, y2)
    elif isinstance(raw_box, (list, tuple)) and len(raw_box) >= 4:
        vals = [_to_float(raw_box[i]) for i in range(4)]
        if all(v is not None for v in vals):
            key_l = key.lower()
            y_first = provider == "gemini" or "yxyx" in key_l or "box_2d" in key_l
            if y_first:
                ymin, xmin, ymax, xmax = vals
                raw_xyxy = (xmin, ymin, xmax, ymax)
            else:
                raw_xyxy = (vals[0], vals[1], vals[2], vals[3])
    if raw_xyxy is None:
        return None
    x1, y1, x2, y2 = raw_xyxy
    # If values look like yxyx on a gemini-style box they were swapped above.
    nx1 = _scale_coord(x1, mode, width)
    nx2 = _scale_coord(x2, mode, width)
    ny1 = _scale_coord(y1, mode, height)
    ny2 = _scale_coord(y2, mode, height)
    if nx2 < nx1:
        nx1, nx2 = nx2, nx1
    if ny2 < ny1:
        ny1, ny2 = ny2, ny1
    return [round(nx1, 2), round(ny1, 2), round(nx2, 2), round(ny2, 2)]


def _parse_point_xy(raw_point, yx_order: bool):
    if isinstance(raw_point, dict):
        x = _to_float(raw_point.get("x", raw_point.get("cx")))
        y = _to_float(raw_point.get("y", raw_point.get("cy")))
        if x is not None and y is not None:
            return (x, y)
        return None
    if isinstance(raw_point, (list, tuple)):
        if len(raw_point) >= 2 and _is_number(raw_point[0]) and _is_number(raw_point[1]):
            a = float(raw_point[0])
            b = float(raw_point[1])
            return (b, a) if yx_order else (a, b)
        if raw_point and isinstance(raw_point[0], (list, tuple, dict)):
            # Multiple points: take the first one.
            return _parse_point_xy(raw_point[0], yx_order)
    return None


def _parse_point_raw(item, provider: str, mode: str, width: float, height: float):
    for key in _POINT_KEYS:
        if key not in item:
            continue
        raw = item.get(key)
        if raw is None:
            continue
        key_l = key.lower()
        if key_l == "point_xy":
            yx_order = False
        elif provider == "gemini":
            yx_order = True
        else:
            yx_order = False
        xy = _parse_point_xy(raw, yx_order)
        if xy is None:
            continue
        nx = _scale_coord(xy[0], mode, width)
        ny = _scale_coord(xy[1], mode, height)
        return [round(nx, 2), round(ny, 2)]
    return None


def _parse_detections(raw, provider: str, width: float, height: float, source: str):
    value = _extract_json_value(raw)
    items = _coerce_detection_items(value)
    if not items:
        return []
    mode = _infer_coord_mode(items)
    detections = []
    for item in items:
        label = None
        for key in ("label", "name", "class", "category", "object", "description", "tag", "title"):
            if item.get(key) is not None:
                label = _clean_label(item.get(key))
                break
        if not label:
            label = "object"

        box = None
        for key in _BOX_KEYS:
            if key in item and item.get(key) is not None:
                box = _parse_box_xyxy(item.get(key), provider, key, mode, width, height)
                if box is not None:
                    break
        point = _parse_point_raw(item, provider, mode, width, height)
        if point is None and box is not None:
            point = [round((box[0] + box[2]) * 0.5, 2), round((box[1] + box[3]) * 0.5, 2)]
        if box is None and point is None:
            continue

        conf = 0.6
        for key in ("confidence", "score", "probability", "conf", "probability_score"):
            if key in item and item.get(key) is not None:
                conf = _parse_confidence(item.get(key), 0.6)
                break
        detections.append(
            {
                "label": label,
                "point": point,
                "box2d": box,
                "box2d_order": "xyxy",
                "coordinate_convention": "normalized_0_1000_xy",
                "confidence": conf,
                "source": source,
            }
        )
    return detections


def _call_vlm(config: SidecarConfig, payload: dict, width: float, height: float):
    if not config.has_vlm:
        raise ProviderError("vlm_not_configured")
    prompt = _base_prompt(payload, "vlm")
    content = [{"type": "text", "text": prompt}]
    image_b64 = payload.get("image_jpeg_base64")
    if isinstance(image_b64, str) and image_b64.strip():
        content.append(
            {
                "type": "image_url",
                "image_url": {"url": "data:image/jpeg;base64," + image_b64.strip()},
            }
        )
    body = {
        "model": config.vlm_model,
        "messages": [{"role": "user", "content": content}],
        "temperature": 0.1,
        "max_tokens": 1024,
    }
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if config.vlm_api_key:
        headers["Authorization"] = "Bearer " + config.vlm_api_key
    url = _vlm_chat_url(config.vlm_base_url)
    raw_text = _post_json(url, body, headers, config.provider_timeout_s)
    try:
        data = json.loads(raw_text)
    except json.JSONDecodeError:
        data = raw_text
    if isinstance(data, (dict, list)) and not _openai_content_text(data):
        raw_value = data
    else:
        raw_value = _openai_content_text(data) or data
    return _parse_detections(raw_value, "vlm", width, height, "vlm_lan")


def _call_gemini(config: SidecarConfig, payload: dict, width: float, height: float):
    if not config.has_gemini:
        raise ProviderError("gemini_not_configured")
    prompt = _base_prompt(payload, "gemini")
    parts = [{"text": prompt}]
    image_b64 = payload.get("image_jpeg_base64")
    if isinstance(image_b64, str) and image_b64.strip():
        parts.append(
            {
                "inline_data": {
                    "mime_type": "image/jpeg",
                    "data": image_b64.strip(),
                }
            }
        )
    body = {
        "contents": [{"role": "user", "parts": parts}],
        "generationConfig": {
            "temperature": 0.1,
            "responseMimeType": "application/json",
        },
    }
    headers = {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "x-goog-api-key": config.gemini_api_key,
    }
    encoded_model = urllib.parse.quote(config.gemini_model, safe="-._~")
    url = f"{GEMINI_API_BASE}/{encoded_model}:generateContent"
    raw_text = _post_json(url, body, headers, config.provider_timeout_s)
    try:
        data = json.loads(raw_text)
    except json.JSONDecodeError:
        data = raw_text
    if isinstance(data, (dict, list)) and not _gemini_content_text(data):
        raw_value = data
    else:
        raw_value = _gemini_content_text(data) or data
    return _parse_detections(raw_value, "gemini", width, height, "gemini")


# ---------------------------------------------------------------------------
# 2D -> 3D lifting
# ---------------------------------------------------------------------------


def _lift_detection(det: dict, tracks: list, pose, intrinsics: dict):
    """Lift a normalized 2D detection into a world-space 3D candidate."""
    width = intrinsics["width"]
    height = intrinsics["height"]
    fx = intrinsics["fx"]
    fy = intrinsics["fy"]
    cx = intrinsics["cx"]
    cy = intrinsics["cy"]

    point = det.get("point")
    if point is None and det.get("box2d") is not None:
        box = det["box2d"]
        point = [(box[0] + box[2]) * 0.5, (box[1] + box[3]) * 0.5]
    if point is None:
        point = [500.0, 500.0]
    norm_x = _clamp(float(point[0]), 0.0, 1000.0)
    norm_y = _clamp(float(point[1]), 0.0, 1000.0)
    u = norm_x / 1000.0 * width
    v = norm_y / 1000.0 * height

    if pose is None:
        pose = ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 1.0))
    translation, quat = pose
    inv_q = _quat_conj(quat)

    # Match a local track of the same label by reprojection error to source depth.
    matched_track = None
    matched_z = None
    best_err = float("inf")
    for track in tracks:
        if not _labels_compatible(det["label"], track["label"]):
            continue
        rel_world = (
            track["center"][0] - translation[0],
            track["center"][1] - translation[1],
            track["center"][2] - translation[2],
        )
        cam = _quat_rotate(inv_q, rel_world)
        z_cam = cam[2]  # camera +Z is forward
        if z_cam <= 0.08 or z_cam > 40.0:
            continue
        proj_u = cx + fx * (cam[0] / z_cam)
        proj_v = cy - fy * (cam[1] / z_cam)
        pn_x = proj_u / width * 1000.0
        pn_y = proj_v / height * 1000.0
        err = math.hypot(pn_x - norm_x, pn_y - norm_y)
        if err < best_err:
            best_err = err
            matched_track = track
            matched_z = z_cam
    if matched_track is not None and best_err > 450.0:
        matched_track = None
        matched_z = None

    if matched_track is not None and matched_z is not None:
        return {
            "label": _clean_label(det["label"]),
            "center": matched_track["center"],
            "size": matched_track["size"],
            "confidence": det["confidence"],
            "geometry_authority": "local",
            "source": det.get("source", "vlm_lan"),
            "local_id": matched_track.get("local_id"),
            "anchor_uuid": matched_track.get("anchor_uuid"),
        }

    z = DEFAULT_DEPTH_M
    x_cam = (u - cx) / fx * z
    y_cam = -(v - cy) / fy * z
    cam_point = (x_cam, y_cam, z)
    rotated = _quat_rotate(quat, cam_point)
    world_center = (
        translation[0] + rotated[0],
        translation[1] + rotated[1],
        translation[2] + rotated[2],
    )

    box = det.get("box2d")
    if box is not None:
        bw_px = abs(box[2] - box[0]) / 1000.0 * width
        bh_px = abs(box[3] - box[1]) / 1000.0 * height
        width_m = _clamp(bw_px / fx * z if fx > 0 else 0.2, 0.03, 4.0)
        height_m = _clamp(bh_px / fy * z if fy > 0 else 0.2, 0.03, 4.0)
        depth_m = _clamp(max(0.05, min(width_m, height_m)), 0.03, 4.0)
        size = (width_m, height_m, depth_m)
    else:
        size = (0.25, 0.25, 0.25)

    return {
        "label": _clean_label(det["label"]),
        "center": world_center,
        "size": size,
        "confidence": det["confidence"],
        "geometry_authority": "estimated",
        "source": det.get("source", "vlm_lan"),
        "local_id": None,
        "anchor_uuid": None,
    }


# ---------------------------------------------------------------------------
# Scene graph / fusion / relations
# ---------------------------------------------------------------------------


def _local_candidate(track: dict):
    return {
        "label": track["label"],
        "center": track["center"],
        "size": track["size"],
        "confidence": track["confidence"],
        "geometry_authority": "local",
        "source": "local_track",
        "local_id": track.get("local_id"),
        "anchor_uuid": track.get("anchor_uuid"),
    }


def _relation_confidence(base: float, a: dict, b: dict) -> float:
    ca = float(a.get("confidence", 0.5))
    cb = float(b.get("confidence", 0.5))
    return round(_clamp(base * min(ca, cb), 0.0, 1.0), 3)


def _compute_relations(nodes: list, camera_pose):
    if len(nodes) < 2:
        return []
    if camera_pose is None:
        camera_pose = ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 1.0))
    cam_t, cam_q = camera_pose
    forward = _quat_rotate(cam_q, (0.0, 0.0, 1.0))
    right = _quat_rotate(cam_q, (1.0, 0.0, 0.0))

    def center(n):
        return n["center_m"]

    def size(n):
        return n["size_m"]

    def on_top_of(a, b):
        ca, cb = center(a), center(b)
        sa, sb = size(a), size(b)
        if ca[1] <= cb[1] + 0.03:
            return False
        a_bottom = ca[1] - sa[1] * 0.5
        b_top = cb[1] + sb[1] * 0.5
        tol = max(0.08, 0.2 * min(sa[1], sb[1]))
        if abs(a_bottom - b_top) > tol:
            return False
        ox = min(ca[0] + sa[0] * 0.5, cb[0] + sb[0] * 0.5) - max(
            ca[0] - sa[0] * 0.5, cb[0] - sb[0] * 0.5
        )
        oz = min(ca[2] + sa[2] * 0.5, cb[2] + sb[2] * 0.5) - max(
            ca[2] - sa[2] * 0.5, cb[2] - sb[2] * 0.5
        )
        return ox > 0.01 and oz > 0.01

    def next_to(a, b):
        ca, cb = center(a), center(b)
        sa, sb = size(a), size(b)
        gap_x = max(
            0.0,
            max(ca[0] - sa[0] * 0.5, cb[0] - sb[0] * 0.5)
            - min(ca[0] + sa[0] * 0.5, cb[0] + sb[0] * 0.5),
        )
        gap_z = max(
            0.0,
            max(ca[2] - sa[2] * 0.5, cb[2] - sb[2] * 0.5)
            - min(ca[2] + sa[2] * 0.5, cb[2] + sb[2] * 0.5),
        )
        if gap_x > 0.35 or gap_z > 0.35:
            return False
        if abs(ca[1] - cb[1]) > (sa[1] + sb[1]) * 0.5 + 0.35:
            return False
        return True

    relations = []
    n = len(nodes)
    for i in range(n):
        a = nodes[i]
        for j in range(i + 1, n):
            b = nodes[j]
            ca, cb = center(a), center(b)
            sa, sb = size(a), size(b)
            a_on_b = on_top_of(a, b)
            b_on_a = on_top_of(b, a)
            if a_on_b:
                relations.append(
                    {
                        "subject_id": a["id"],
                        "relation": "on_top_of",
                        "object_id": b["id"],
                        "confidence": _relation_confidence(0.9, a, b),
                    }
                )
                relations.append(
                    {
                        "subject_id": b["id"],
                        "relation": "under",
                        "object_id": a["id"],
                        "confidence": _relation_confidence(0.9, a, b),
                    }
                )
            elif b_on_a:
                relations.append(
                    {
                        "subject_id": b["id"],
                        "relation": "on_top_of",
                        "object_id": a["id"],
                        "confidence": _relation_confidence(0.9, a, b),
                    }
                )
                relations.append(
                    {
                        "subject_id": a["id"],
                        "relation": "under",
                        "object_id": b["id"],
                        "confidence": _relation_confidence(0.9, a, b),
                    }
                )

            if not a_on_b and not b_on_a and next_to(a, b):
                relations.append(
                    {
                        "subject_id": a["id"],
                        "relation": "next_to",
                        "object_id": b["id"],
                        "confidence": _relation_confidence(0.65, a, b),
                    }
                )

            # in_front_of relative to last known camera forward axis
            ra = (ca[0] - cam_t[0], ca[1] - cam_t[1], ca[2] - cam_t[2])
            rb = (cb[0] - cam_t[0], cb[1] - cam_t[1], cb[2] - cam_t[2])
            da = ra[0] * forward[0] + ra[1] * forward[1] + ra[2] * forward[2]
            db = rb[0] * forward[0] + rb[1] * forward[1] + rb[2] * forward[2]
            dx = cb[0] - ca[0]
            lateral = abs(dx * right[0] + (cb[1] - ca[1]) * right[1] + (cb[2] - ca[2]) * right[2])
            lateral_limit = max(0.45, 0.5 * (sa[0] + sb[0]))
            vertical_limit = 0.25 + 0.25 * min(sa[1], sb[1])
            if (
                lateral <= lateral_limit
                and abs(ca[1] - cb[1]) <= vertical_limit
                and abs(da - db) >= 0.2
                and max(da, db) > 0.1
            ):
                if da < db:
                    relations.append(
                        {
                            "subject_id": a["id"],
                            "relation": "in_front_of",
                            "object_id": b["id"],
                            "confidence": _relation_confidence(0.55, a, b),
                        }
                    )
                else:
                    relations.append(
                        {
                            "subject_id": b["id"],
                            "relation": "in_front_of",
                            "object_id": a["id"],
                            "confidence": _relation_confidence(0.55, a, b),
                        }
                    )
            if len(relations) >= MAX_RELATIONS:
                return relations[:MAX_RELATIONS]
    return relations[:MAX_RELATIONS]


# ---------------------------------------------------------------------------
# Local 3D layout synthesis
# ---------------------------------------------------------------------------


def _local_layout(payload: dict, nodes: list, version: int, endpoint: str):
    objects = []
    extra_points = []
    raw_points = payload.get("points")
    if isinstance(raw_points, list):
        for pt in raw_points:
            p = _parse_vec3(pt)
            if p is not None:
                extra_points.append(p)

    for node in nodes:
        center = node.get("center_m")
        size = node.get("size_m")
        if not (isinstance(center, list) and len(center) == 3 and isinstance(size, list) and len(size) == 3):
            continue
        objects.append(
            {
                "id": node.get("id"),
                "label": node.get("label"),
                "center_m": [float(v) for v in center],
                "size_m": [float(v) for v in size],
                "confidence": float(node.get("confidence", 0.5)),
            }
        )

    xs, zs, ys_top = [], [], []
    for obj in objects:
        c, s = obj["center_m"], obj["size_m"]
        xs.extend([c[0] - s[0] * 0.5, c[0] + s[0] * 0.5])
        zs.extend([c[2] - s[2] * 0.5, c[2] + s[2] * 0.5])
        ys_top.append(c[1] + s[1] * 0.5)
    for pt in extra_points:
        xs.append(pt[0])
        zs.append(pt[2])
        ys_top.append(pt[1])

    if xs and zs:
        min_x, max_x = min(xs), max(xs)
        min_z, max_z = min(zs), max(zs)
    else:
        min_x = min_z = -2.0
        max_x = max_z = 2.0
    pad = 1.0
    min_x -= pad
    max_x += pad
    min_z -= pad
    max_z += pad

    cx = (min_x + max_x) * 0.5
    cz = (min_z + max_z) * 0.5
    if max_x - min_x < 3.0:
        min_x, max_x = cx - 1.5, cx + 1.5
    if max_z - min_z < 3.0:
        min_z, max_z = cz - 1.5, cz + 1.5

    floor_y = 0.0
    height = max(2.6, (max(ys_top) + 0.35) if ys_top else 2.6)
    height = _clamp(height, 2.2, 6.0)
    width = max_x - min_x
    depth = max_z - min_z
    mid_y = floor_y + height * 0.5
    thickness = 0.12

    walls = [
        {
            "id": "wall-north",
            "label": "wall",
            "center_m": [round(cx, 4), round(mid_y, 4), round(max_z, 4)],
            "size_m": [round(width + thickness, 4), round(height, 4), thickness],
            "normal": [0.0, 0.0, -1.0],
            "confidence": 0.7,
        },
        {
            "id": "wall-south",
            "label": "wall",
            "center_m": [round(cx, 4), round(mid_y, 4), round(min_z, 4)],
            "size_m": [round(width + thickness, 4), round(height, 4), thickness],
            "normal": [0.0, 0.0, 1.0],
            "confidence": 0.7,
        },
        {
            "id": "wall-west",
            "label": "wall",
            "center_m": [round(min_x, 4), round(mid_y, 4), round(cz, 4)],
            "size_m": [thickness, round(height, 4), round(depth + thickness, 4)],
            "normal": [1.0, 0.0, 0.0],
            "confidence": 0.7,
        },
        {
            "id": "wall-east",
            "label": "wall",
            "center_m": [round(max_x, 4), round(mid_y, 4), round(cz, 4)],
            "size_m": [thickness, round(height, 4), round(depth + thickness, 4)],
            "normal": [-1.0, 0.0, 0.0],
            "confidence": 0.7,
        },
    ]

    doors = []
    windows = []
    for node in nodes:
        canon = _canonical_label(node.get("label", ""))
        if canon not in ("door", "window"):
            continue
        center = node.get("center_m", [cx, mid_y, max_z])
        size = node.get("size_m", [0.9, 2.1, 0.1])
        if canon == "window":
            size = [max(float(size[0]), 0.8), max(float(size[1]), 0.8), max(float(size[2]), 0.05)]
            windows.append(
                {
                    "id": f"window-{node.get('id')}",
                    "label": "window",
                    "center_m": [float(v) for v in center],
                    "size_m": size,
                    "confidence": float(node.get("confidence", 0.5)),
                }
            )
        else:
            size = [max(float(size[0]), 0.7), max(float(size[1]), 1.8), max(float(size[2]), 0.05)]
            doors.append(
                {
                    "id": f"door-{node.get('id')}",
                    "label": "door",
                    "center_m": [float(v) for v in center],
                    "size_m": size,
                    "confidence": float(node.get("confidence", 0.5)),
                }
            )

    return {
        "ok": True,
        "schema": LAYOUT_SCHEMA,
        "source": "local",
        "endpoint": endpoint,
        "scene_graph_version": version,
        "bounds": {
            "min": [round(min_x, 4), round(floor_y, 4), round(min_z, 4)],
            "max": [round(max_x, 4), round(floor_y + height, 4), round(max_z, 4)],
        },
        "walls": walls,
        "doors": doors,
        "windows": windows,
        "objects": objects,
    }


# ---------------------------------------------------------------------------
# Sidecar application state and request logic
# ---------------------------------------------------------------------------


class SidecarServer:
    """In-process wrapper around ThreadingHTTPServer plus scene graph state."""

    def __init__(self, host=None, port=None, token=None, config=None, env=None, allow_unauth_lan=None):
        if config is None:
            config = SidecarConfig(
                env=env,
                host=host,
                port=port,
                token=token,
                allow_unauth_lan=allow_unauth_lan,
            )
        else:
            if host is not None:
                config.host = host
            if port is not None:
                config.port = int(port)
            if token is not None:
                config.lan_token = (token or "").strip()
            if allow_unauth_lan is not None:
                config.allow_unauth_lan = bool(allow_unauth_lan)
        if not is_loopback_host(config.host) and not config.lan_token and not config.allow_unauth_lan:
            raise ValueError(
                "Binding spatial-ai-sidecar to a non-loopback host requires SPATIAL_LAN_TOKEN "
                "(or explicit SPATIAL_ALLOW_UNAUTH_LAN=1)."
            )
        self.config = config

        self._lock = threading.RLock()
        self._observe_lock = threading.Lock()
        self._nodes = {}
        self._relations = []
        self._version = 0
        self._updated_ms = 0
        self._next_id = 1
        self._last_kf = None
        self._last_camera_pose = None

        self.httpd = _SidecarHTTPServer((config.host, config.port), _SidecarRequestHandler)
        self.httpd.sidecar = self
        self.host = self.httpd.server_address[0]
        self.port = self.httpd.server_address[1]
        self._thread = None
        self._serving = False
        self._closed = False

    # -- lifecycle ---------------------------------------------------------

    def _serve_loop(self):
        self._serving = True
        try:
            self.httpd.serve_forever()
        finally:
            self._serving = False

    def start(self):
        if self._thread is not None:
            return self
        self._serving = True
        self._thread = threading.Thread(
            target=self._serve_loop,
            name="spatial-ai-sidecar",
            daemon=True,
        )
        self._thread.start()
        return self

    def serve_forever(self):
        self._serve_loop()

    def shutdown(self):
        if self._closed:
            return
        self._closed = True
        if self._serving:
            # Must be called from a thread other than the serve_forever loop.
            self.httpd.shutdown()
        if self._thread is not None:
            self._thread.join(timeout=5.0)
            self._thread = None
        self.httpd.server_close()

    @property
    def base_url(self) -> str:
        host = self.host
        if host in ("0.0.0.0", "::", ""):
            host = "127.0.0.1"
        return f"http://{host}:{self.port}"

    # -- state helpers -----------------------------------------------------

    def _now_ms(self) -> int:
        return int(time.time() * 1000)

    def health(self) -> dict:
        with self._lock:
            return {
                "ok": True,
                "service": SERVICE_NAME,
                "backends": {
                    "vlm_lan": self.config.has_vlm,
                    "gemini_cloud": self.config.has_gemini,
                    "spatial_3d": self.config.has_spatial_3d,
                },
                "scene_graph_version": self._version,
                "objects_count": len(self._nodes),
            }

    def get_scene_graph(self) -> dict:
        with self._lock:
            return {
                "ok": True,
                "version": self._version,
                "updated_ms": self._updated_ms,
                "nodes": copy.deepcopy(list(self._nodes.values())),
                "relations": copy.deepcopy(self._relations),
            }

    def reset_scene_graph(self) -> dict:
        with self._observe_lock:
            with self._lock:
                self._nodes = {}
                self._relations = []
                self._next_id = 1
                self._last_kf = None
                self._last_camera_pose = None
                self._version += 1
                self._updated_ms = self._now_ms()
                version = self._version
        return {
            "ok": True,
            "reset": True,
            "version": version,
            "scene_graph_version": version,
        }

    # -- validation --------------------------------------------------------

    def _validate_observation(self, payload) -> dict:
        if not isinstance(payload, dict):
            raise ApiError(400, "invalid_schema")
        if payload.get("schema") != OBSERVATION_SCHEMA:
            raise ApiError(400, "invalid_schema")
        if "camera_pose" in payload and payload.get("camera_pose") is not None:
            if not isinstance(payload.get("camera_pose"), dict):
                raise ApiError(400, "invalid_camera_pose")
        if "intrinsics" in payload and payload.get("intrinsics") is not None:
            if not isinstance(payload.get("intrinsics"), dict):
                raise ApiError(400, "invalid_intrinsics")
        if "local_tracks" in payload and payload.get("local_tracks") is not None:
            if not isinstance(payload.get("local_tracks"), list):
                raise ApiError(400, "invalid_local_tracks")
            for entry in payload.get("local_tracks"):
                if not isinstance(entry, dict):
                    raise ApiError(400, "invalid_local_tracks")
        if "image_jpeg_base64" in payload and payload.get("image_jpeg_base64") is not None:
            if not isinstance(payload.get("image_jpeg_base64"), str):
                raise ApiError(400, "invalid_image")
        if "prompt" in payload and payload.get("prompt") is not None:
            if not isinstance(payload.get("prompt"), str):
                raise ApiError(400, "invalid_prompt")
        if "tasks" in payload and payload.get("tasks") is not None:
            if not isinstance(payload.get("tasks"), (list, dict, str)):
                raise ApiError(400, "invalid_tasks")
        if "timestamp_ms" in payload and payload.get("timestamp_ms") is not None:
            if not _is_number(payload.get("timestamp_ms")):
                raise ApiError(400, "invalid_timestamp")
        return payload

    # -- provider cascade --------------------------------------------------

    def _select_provider(self, payload: dict, intrinsics: dict, local_tracks: list):
        width, height = intrinsics["width"], intrinsics["height"]
        escalate = _wants_cloud(payload)
        vlm_available = self.config.has_vlm
        gemini_available = self.config.has_gemini

        def run_vlm():
            return _call_vlm(self.config, payload, width, height)

        def run_gemini():
            return _call_gemini(self.config, payload, width, height)

        detections = []
        source = "local"

        if escalate and gemini_available:
            try:
                detections = run_gemini()
                source = "gemini"
                return source, detections
            except ProviderError as exc:
                _vlog(f"gemini escalation failed: {exc}")
                if vlm_available:
                    try:
                        detections = run_vlm()
                        source = "vlm_lan"
                        return source, detections
                    except ProviderError as exc2:
                        _vlog(f"vlm fallback failed: {exc2}")
        elif vlm_available:
            try:
                detections = run_vlm()
                source = "vlm_lan"
                return source, detections
            except ProviderError as exc:
                _vlog(f"vlm failed: {exc}")
                if gemini_available:
                    try:
                        detections = run_gemini()
                        source = "gemini"
                        return source, detections
                    except ProviderError as exc2:
                        _vlog(f"gemini fallback failed: {exc2}")
        elif gemini_available:
            try:
                detections = run_gemini()
                source = "gemini"
                return source, detections
            except ProviderError as exc:
                _vlog(f"gemini failed: {exc}")
        return source, detections

    # -- pose-gating cache -------------------------------------------------

    @staticmethod
    def _cache_matches(cache, pose, payload, now_mono: float) -> bool:
        if cache is None or pose is None:
            return False
        if _truthy_force(payload) or _explicit_prompt(payload):
            return False
        if cache.get("pose") is None:
            return False
        elapsed = now_mono - float(cache.get("monotonic", 0.0))
        if elapsed < 0.0 or elapsed > KEYFRAME_FRESHNESS_S:
            return False
        prev_t, prev_q = cache["pose"]
        cur_t, cur_q = pose
        moved = _vec_distance(prev_t, cur_t)
        rotated = _quat_angle_deg(prev_q, cur_q)
        return moved < POSE_MOVE_THRESHOLD_M and rotated < POSE_ROTATE_THRESHOLD_DEG

    # -- observation -------------------------------------------------------

    def handle_observe(self, payload: dict) -> dict:
        self._validate_observation(payload)
        pose = _extract_camera_pose(payload)
        intrinsics = _parse_intrinsics(payload)
        local_tracks = _parse_local_tracks(payload)
        now_mono = time.monotonic()

        with self._observe_lock:
            with self._lock:
                cache = self._last_kf
                if self._cache_matches(cache, pose, payload, now_mono):
                    cached_result = copy.deepcopy(cache["result"])
                    cached_result["cached"] = True
                    cached_result["scene_graph_version"] = self._version
                    return cached_result

            source, detections = self._select_provider(payload, intrinsics, local_tracks)
            det_candidates = [
                _lift_detection(det, local_tracks, pose, intrinsics) for det in detections
            ]
            local_candidates = [_local_candidate(track) for track in local_tracks]
            ts_ms = _payload_timestamp_ms(payload)

            with self._lock:
                self._apply_candidates(local_candidates, det_candidates, ts_ms)
                self._version += 1
                self._updated_ms = self._now_ms()
                relation_pose = pose if pose is not None else self._last_camera_pose
                if relation_pose is not None:
                    self._last_camera_pose = relation_pose
                self._relations = _compute_relations(
                    list(self._nodes.values()), relation_pose
                )
                result = {
                    "ok": True,
                    "schema": RESULT_SCHEMA,
                    "cached": False,
                    "source": source,
                    "detections_2d": copy.deepcopy(detections),
                    "objects_3d": copy.deepcopy(list(self._nodes.values())),
                    "relations": copy.deepcopy(self._relations),
                    "scene_graph_version": self._version,
                }
                self._last_kf = {
                    "pose": pose,
                    "monotonic": time.monotonic(),
                    "result": copy.deepcopy(result),
                }
            return result

    # -- fusion ------------------------------------------------------------

    def _find_match(self, cand, exclude_ids, used_local_ids):
        """Find the best existing node for a candidate, or None."""
        best_id = None
        best_cost = float("inf")
        cand_label = cand["label"]
        cand_center = cand["center"]
        cand_size = cand["size"]
        cand_local_id = cand.get("local_id")
        cand_is_local_track = cand.get("source") == "local_track"

        for node_id, node in self._nodes.items():
            if node_id in exclude_ids:
                continue
            node_local_id = node.get("local_id")
            same_local = bool(cand_local_id and node_local_id and cand_local_id == node_local_id)
            if cand_is_local_track:
                # Distinct local tracks are authoritative distinct objects.
                if node_local_id and node_local_id != cand_local_id:
                    continue
                if not same_local and node_id in used_local_ids:
                    continue
            if not same_local and not _labels_compatible(cand_label, node.get("label", "")):
                continue
            node_center = tuple(node["center_m"])
            node_size = tuple(node["size_m"])
            dist = _vec_distance(cand_center, node_center)
            iou = _aabb_iou(cand_center, cand_size, node_center, node_size)
            if same_local:
                cost = -1.0 + dist
            else:
                if dist > MATCH_DISTANCE_M and iou < 0.02:
                    continue
                cost = dist - 0.25 * iou
            if cost < best_cost:
                best_cost = cost
                best_id = node_id
        return best_id

    def _create_node(self, cand, ts_ms: int) -> str:
        node_id = f"obj-{self._next_id}"
        self._next_id += 1
        authority = "local" if cand.get("geometry_authority") == "local" else "estimated"
        source = cand.get("source", "local")
        if authority == "local":
            authority = "local"
        node = {
            "id": node_id,
            "label": _clean_label(cand["label"]),
            "canonical_label": _canonical_label(cand["label"]),
            "center_m": _round_vec(cand["center"]),
            "size_m": _round_vec(cand["size"]),
            "confidence": round(float(cand.get("confidence", 0.5)), 4),
            "geometry_authority": authority,
            "source": source,
            "local_id": cand.get("local_id"),
            "anchor_uuid": cand.get("anchor_uuid"),
            "status": "confirmed" if authority == "local" else "pending",
            "created_by": source,
            "confirmed_by": [source],
            "sources": [source],
            "observed_count": 1,
            "first_seen_ms": ts_ms,
            "last_seen_ms": ts_ms,
        }
        self._nodes[node_id] = node
        return node_id

    def _update_node(self, node: dict, cand, ts_ms: int) -> None:
        node["last_seen_ms"] = ts_ms
        prev_count = int(node.get("observed_count", 1))
        new_count = prev_count + 1
        old_conf = float(node.get("confidence", 0.5))
        new_conf = float(cand.get("confidence", 0.5))
        node["observed_count"] = new_count
        node["confidence"] = round(
            _clamp((old_conf * prev_count + new_conf) / new_count, 0.0, 1.0), 4
        )

        cand_source = cand.get("source", "local")
        cand_authority = cand.get("geometry_authority", "estimated")
        if cand_authority == "local":
            node["center_m"] = _round_vec(cand["center"])
            node["size_m"] = _round_vec(cand["size"])
            node["geometry_authority"] = "local"
        elif node.get("geometry_authority") != "local":
            node["center_m"] = _round_vec(cand["center"])
            node["size_m"] = _round_vec(cand["size"])
            node["geometry_authority"] = "estimated"

        if cand.get("local_id") and (
            cand_source == "local_track" or cand_authority == "local"
        ):
            node["local_id"] = cand.get("local_id")
        if cand.get("anchor_uuid"):
            node["anchor_uuid"] = cand.get("anchor_uuid")

        if cand_source == "local_track":
            # Local track semantics also win over unconfirmed VLM guesses.
            node["label"] = _clean_label(cand["label"])
            node["canonical_label"] = _canonical_label(cand["label"])

        for field in ("confirmed_by", "sources"):
            values = node.get(field)
            if not isinstance(values, list):
                values = []
            if cand_source not in values:
                values.append(cand_source)
            node[field] = values

        if node.get("geometry_authority") == "local" or node["observed_count"] >= 2:
            node["status"] = "confirmed"
        else:
            node["status"] = "pending"

    def _apply_candidates(self, local_candidates: list, det_candidates: list, ts_ms: int) -> None:
        used_local_nodes = set()
        for cand in local_candidates:
            node_id = self._find_match(cand, exclude_ids=set(), used_local_ids=used_local_nodes)
            if node_id is not None:
                self._update_node(self._nodes[node_id], cand, ts_ms)
            else:
                node_id = self._create_node(cand, ts_ms)
            used_local_nodes.add(node_id)

        used_detection_nodes = set()
        for cand in det_candidates:
            node_id = self._find_match(cand, exclude_ids=used_detection_nodes, used_local_ids=set())
            if node_id is not None:
                self._update_node(self._nodes[node_id], cand, ts_ms)
            else:
                node_id = self._create_node(cand, ts_ms)
            used_detection_nodes.add(node_id)

    # -- 3D layout / forwarding -------------------------------------------

    def handle_3d_request(self, endpoint: str, payload: dict) -> dict:
        if not isinstance(payload, dict):
            raise ApiError(400, "invalid_json")
        if self.config.has_spatial_3d:
            return self._forward_3d(endpoint, payload)
        with self._lock:
            nodes_snapshot = copy.deepcopy(list(self._nodes.values()))
            version = self._version
        # Allow local_tracks in the request to seed layout when graph is empty.
        if not nodes_snapshot and isinstance(payload.get("local_tracks"), list):
            try:
                tracks = _parse_local_tracks(payload)
            except ApiError:
                tracks = []
            pseudo = []
            for idx, track in enumerate(tracks):
                pseudo.append(
                    {
                        "id": track.get("local_id") or f"track-{idx + 1}",
                        "label": track["label"],
                        "center_m": list(track["center"]),
                        "size_m": list(track["size"]),
                        "confidence": track["confidence"],
                    }
                )
            if pseudo:
                # Reuse local layout synthesis with pseudo nodes directly.
                return self._layout_from_nodes(payload, pseudo, version, endpoint)
        return _local_layout(payload, nodes_snapshot, version, endpoint)

    def _layout_from_nodes(self, payload, nodes, version, endpoint):
        # Build a temporary payload/nodes view identical to _local_layout input.
        objects = []
        for node in nodes:
            center = node.get("center_m")
            size = node.get("size_m")
            objects.append(
                {
                    "id": node.get("id"),
                    "label": node.get("label"),
                    "center_m": [float(v) for v in center],
                    "size_m": [float(v) for v in size],
                    "confidence": float(node.get("confidence", 0.5)),
                }
            )
        layout = _local_layout(payload, [], version, endpoint)
        if not objects:
            return layout
        xs, zs, ys_top = [], [], []
        for obj in objects:
            c, s = obj["center_m"], obj["size_m"]
            xs.extend([c[0] - s[0] * 0.5, c[0] + s[0] * 0.5])
            zs.extend([c[2] - s[2] * 0.5, c[2] + s[2] * 0.5])
            ys_top.append(c[1] + s[1] * 0.5)
        min_x, max_x = min(xs) - 1.0, max(xs) + 1.0
        min_z, max_z = min(zs) - 1.0, max(zs) + 1.0
        cx, cz = (min_x + max_x) * 0.5, (min_z + max_z) * 0.5
        if max_x - min_x < 3.0:
            min_x, max_x = cx - 1.5, cx + 1.5
        if max_z - min_z < 3.0:
            min_z, max_z = cz - 1.5, cz + 1.5
        height = _clamp(max(2.6, max(ys_top) + 0.35), 2.2, 6.0)
        width, depth, mid_y, thickness = max_x - min_x, max_z - min_z, height * 0.5, 0.12
        layout["bounds"] = {
            "min": [round(min_x, 4), 0.0, round(min_z, 4)],
            "max": [round(max_x, 4), round(height, 4), round(max_z, 4)],
        }
        layout["walls"] = [
            {
                "id": "wall-north",
                "label": "wall",
                "center_m": [round(cx, 4), round(mid_y, 4), round(max_z, 4)],
                "size_m": [round(width + thickness, 4), round(height, 4), thickness],
                "normal": [0.0, 0.0, -1.0],
                "confidence": 0.7,
            },
            {
                "id": "wall-south",
                "label": "wall",
                "center_m": [round(cx, 4), round(mid_y, 4), round(min_z, 4)],
                "size_m": [round(width + thickness, 4), round(height, 4), thickness],
                "normal": [0.0, 0.0, 1.0],
                "confidence": 0.7,
            },
            {
                "id": "wall-west",
                "label": "wall",
                "center_m": [round(min_x, 4), round(mid_y, 4), round(cz, 4)],
                "size_m": [thickness, round(height, 4), round(depth + thickness, 4)],
                "normal": [1.0, 0.0, 0.0],
                "confidence": 0.7,
            },
            {
                "id": "wall-east",
                "label": "wall",
                "center_m": [round(max_x, 4), round(mid_y, 4), round(cz, 4)],
                "size_m": [thickness, round(height, 4), round(depth + thickness, 4)],
                "normal": [-1.0, 0.0, 0.0],
                "confidence": 0.7,
            },
        ]
        layout["objects"] = objects
        return layout

    def _forward_3d(self, endpoint: str, payload: dict) -> dict:
        base = self.config.upstream_3d_url.strip()
        tail = endpoint.rsplit("/", 1)[-1].lower()
        base_path = urllib.parse.urlsplit(base).path.rstrip("/").lower()
        if base_path.endswith("/" + tail) or base_path.endswith(endpoint.lower()):
            url = base
        else:
            url = base.rstrip("/") + endpoint
        headers = {"Content-Type": "application/json", "Accept": "application/json"}
        data = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        req = urllib.request.Request(url, data=data, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=self.config.provider_timeout_s) as resp:
                raw = resp.read(MAX_BODY_BYTES + 1)
                if len(raw) > MAX_BODY_BYTES:
                    raise ApiError(502, "upstream_response_too_large")
                text = raw.decode("utf-8", errors="replace")
        except urllib.error.HTTPError as exc:
            detail = ""
            try:
                detail = exc.read(256).decode("utf-8", errors="replace")
            except Exception:
                detail = ""
            _vlog(f"3D upstream HTTP {exc.code}: {detail}")
            raise ApiError(502, "upstream_error") from None
        except urllib.error.URLError as exc:
            _vlog(f"3D upstream error: {exc.reason}")
            raise ApiError(502, "upstream_unreachable") from None
        except TimeoutError:
            raise ApiError(502, "upstream_timeout") from None

        try:
            parsed = json.loads(text)
        except json.JSONDecodeError:
            return {
                "ok": True,
                "forwarded": True,
                "source": "upstream",
                "schema": LAYOUT_SCHEMA,
                "endpoint": endpoint,
                "data": text,
            }
        if isinstance(parsed, dict):
            result = dict(parsed)
            result.setdefault("ok", True)
            result.setdefault("source", "upstream")
            result["forwarded"] = True
            result.setdefault("endpoint", endpoint)
            return result
        return {
            "ok": True,
            "forwarded": True,
            "source": "upstream",
            "schema": LAYOUT_SCHEMA,
            "endpoint": endpoint,
            "data": parsed,
        }


# ---------------------------------------------------------------------------
# HTTP layer
# ---------------------------------------------------------------------------


class _SidecarHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 64

    def __init__(self, server_address, handler_class):
        self.sidecar = None
        super().__init__(server_address, handler_class)

    def handle_error(self, request, client_address):
        if _DEBUG:
            super().handle_error(request, client_address)


class _SidecarRequestHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "SpatialAISidecar/1.0"
    sys_version = ""

    def log_message(self, fmt, *args):
        if _DEBUG:
            super().log_message(fmt, *args)

    # -- output helpers ----------------------------------------------------

    def _cors_headers(self):
        return {
            "Access-Control-Allow-Origin": "*",
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers": "Authorization, Content-Type",
            "Access-Control-Max-Age": "86400",
        }

    def _send_json(self, status: int, payload: dict, extra_headers=None):
        body = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self._response_started = True
        self.send_response(status)
        for key, value in self._cors_headers().items():
            self.send_header(key, value)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        if extra_headers:
            for key, value in extra_headers.items():
                self.send_header(key, value)
        self.end_headers()
        self.close_connection = True
        if self.command != "HEAD":
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass

    def _send_empty(self, status: int):
        self._response_started = True
        self.send_response(status)
        for key, value in self._cors_headers().items():
            self.send_header(key, value)
        self.send_header("Content-Length", "0")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True

    # -- request parsing ---------------------------------------------------

    def _read_json_body(self, required: bool = True):
        transfer = (self.headers.get("Transfer-Encoding") or "").lower()
        if "chunked" in transfer:
            raise ApiError(400, "chunked_body_not_supported_use_content_length")
        raw_len = self.headers.get("Content-Length")
        if raw_len is None:
            if required:
                raise ApiError(400, "missing_content_length")
            return {}
        try:
            length = int(raw_len)
        except (TypeError, ValueError):
            raise ApiError(400, "invalid_content_length") from None
        if length < 0:
            raise ApiError(400, "invalid_content_length")
        if length > MAX_BODY_BYTES:
            raise ApiError(413, "payload_too_large")
        if length == 0:
            if required:
                raise ApiError(400, "empty_body")
            return {}
        body = self.rfile.read(length)
        if len(body) != length:
            raise ApiError(400, "incomplete_body")
        try:
            text = body.decode("utf-8")
        except UnicodeDecodeError:
            raise ApiError(400, "invalid_json") from None
        try:
            value = json.loads(text)
        except json.JSONDecodeError:
            raise ApiError(400, "invalid_json") from None
        if not isinstance(value, dict):
            raise ApiError(400, "invalid_schema")
        return value

    def _authorized(self, sidecar) -> bool:
        token = sidecar.config.lan_token
        if not token:
            return True
        header = self.headers.get("Authorization") or ""
        parts = header.split(None, 1)
        if len(parts) == 2 and parts[0].lower() == "bearer":
            presented = parts[1].strip()
            try:
                return hmac.compare_digest(presented.encode("utf-8"), token.encode("utf-8"))
            except Exception:
                return False
        return False

    # -- dispatch ----------------------------------------------------------

    def _path(self) -> str:
        path = urllib.parse.urlsplit(self.path).path or "/"
        if path != "/":
            path = path.rstrip("/") or "/"
        return path

    def _dispatch(self, method: str):
        sidecar = self.server.sidecar
        path = self._path()

        if method == "OPTIONS":
            self._send_empty(204)
            return

        # Health is intentionally reachable for LAN discovery even with a token.
        if method == "GET" and path == "/health":
            self._send_json(200, sidecar.health())
            return

        if not self._authorized(sidecar):
            self._send_json(
                401,
                {"ok": False, "error": "unauthorized"},
                extra_headers={"WWW-Authenticate": "Bearer"},
            )
            return

        if method == "GET":
            if path == "/v1/scene-graph":
                self._send_json(200, sidecar.get_scene_graph())
                return
            raise ApiError(404, "not_found")

        if method == "POST":
            if path == "/v1/observe":
                payload = self._read_json_body(required=True)
                result = sidecar.handle_observe(payload)
                self._send_json(200, result)
                return
            if path == "/v1/scene-graph/reset":
                self._read_json_body(required=False)
                self._send_json(200, sidecar.reset_scene_graph())
                return
            if path in ("/v1/spatiallm", "/v1/reconstruct"):
                payload = self._read_json_body(required=False)
                result = sidecar.handle_3d_request(path, payload)
                self._send_json(200, result)
                return
            raise ApiError(404, "not_found")

        raise ApiError(405, "method_not_allowed")

    def _handle_method(self, method: str):
        self._response_started = False
        try:
            self._dispatch(method)
        except ApiError as exc:
            if exc.status == 413:
                self.close_connection = True
            if not self._response_started:
                payload = {"ok": False, "error": exc.message}
                if exc.status == 413:
                    payload["max_bytes"] = MAX_BODY_BYTES
                self._send_json(exc.status, payload)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        except Exception as exc:  # pragma: no cover - defensive safety net
            _vlog(f"unhandled error: {exc!r}")
            if not self._response_started:
                try:
                    self._send_json(500, {"ok": False, "error": "internal_error"})
                except Exception:
                    self.close_connection = True

    def do_GET(self):
        self._handle_method("GET")

    def do_POST(self):
        self._handle_method("POST")

    def do_OPTIONS(self):
        self._handle_method("OPTIONS")

    def do_PUT(self):
        self._handle_method("PUT")

    def do_DELETE(self):
        self._handle_method("DELETE")

    def do_PATCH(self):
        self._handle_method("PATCH")

    def do_HEAD(self):
        self._handle_method("GET")


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(
        description="Spatial AI LAN sidecar (Python 3.12 stdlib only)"
    )
    parser.add_argument(
        "--host",
        default=os.environ.get("SPATIAL_SIDECAR_HOST", "127.0.0.1"),
        help="Bind host (default: 127.0.0.1 or SPATIAL_SIDECAR_HOST; non-loopback requires SPATIAL_LAN_TOKEN)",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=int(os.environ.get("SPATIAL_SIDECAR_PORT", "8765") or "8765"),
        help="Bind port (default: 8765 or SPATIAL_SIDECAR_PORT)",
    )
    parser.add_argument(
        "--allow-unauthenticated-lan",
        action="store_true",
        default=False,
        help="Explicitly allow binding to a non-loopback interface without SPATIAL_LAN_TOKEN",
    )
    args = parser.parse_args(argv)

    sidecar = SidecarServer(
        host=args.host,
        port=args.port,
        allow_unauth_lan=args.allow_unauthenticated_lan,
    )
    print(
        f"[{SERVICE_NAME}] listening on http://{sidecar.host}:{sidecar.port} "
        f"(vlm_lan={sidecar.config.has_vlm}, gemini_cloud={sidecar.config.has_gemini}, "
        f"spatial_3d={sidecar.config.has_spatial_3d}, auth={'on' if sidecar.config.lan_token else 'off'})",
        flush=True,
    )
    try:
        sidecar.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        sidecar.shutdown()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

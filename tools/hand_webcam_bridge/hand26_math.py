"""Pure math for a webcam -> 26-joint OpenXR hand bridge (PICO emulator style).

MediaPipe Hand Landmarker yields 21 2D-normalized landmarks and (optionally)
21 metric 3D world landmarks. This module:
  * fuses palm-size depth with EPnP translation (cv2.solvePnP),
  * retargets the 21 MediaPipe landmarks to the 26 OpenXR hand joints,
  * provides a compact One-Euro filter and chord/chain finger curl helpers.

No private project code or identifiers live here; only public, generic math.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

import numpy as np

try:  # OpenCV is optional for pure retargeting tests
    import cv2  # type: ignore
except Exception:  # pragma: no cover
    cv2 = None

# --- OpenXR XR_EXT_hand_tracking joint order (26 joints) --------------------
JOINT_NAMES: List[str] = [
    "palm",
    "wrist",
    "thumb_metacarpal", "thumb_proximal", "thumb_distal", "thumb_tip",
    "index_metacarpal", "index_proximal", "index_intermediate", "index_distal", "index_tip",
    "middle_metacarpal", "middle_proximal", "middle_intermediate", "middle_distal", "middle_tip",
    "ring_metacarpal", "ring_proximal", "ring_intermediate", "ring_distal", "ring_tip",
    "pinky_metacarpal", "pinky_proximal", "pinky_intermediate", "pinky_distal", "pinky_tip",
]

# MediaPipe Hands landmark indices (21).
MP_WRIST = 0
MP_THUMB = (1, 2, 3, 4)      # CMC, MCP, IP, TIP
MP_INDEX = (5, 6, 7, 8)      # MCP, PIP, DIP, TIP
MP_MIDDLE = (9, 10, 11, 12)
MP_RING = (13, 14, 15, 16)
MP_PINKY = (17, 18, 19, 20)

FINGER_CHAINS = {
    "thumb": (2, 3, 4, 5),   # indices into the 26-joint output (metacarpal..tip)
    "index": (6, 7, 8, 9, 10),
    "middle": (11, 12, 13, 14, 15),
    "ring": (16, 17, 18, 19, 20),
    "pinky": (21, 22, 23, 24, 25),
}


def _finite_positive(v: Optional[float]) -> bool:
    return v is not None and isinstance(v, (int, float)) and math.isfinite(v) and v > 1e-6


def fuse_depth(palm_depth_m: Optional[float], epnp_tz_m: Optional[float], weights: Tuple[float, float] = (0.5, 0.5)) -> Optional[float]:
    """Blends palm-size depth and EPnP tz; falls back to whichever is valid."""
    d_ok = _finite_positive(palm_depth_m)
    e_ok = _finite_positive(epnp_tz_m)
    if not d_ok and not e_ok:
        return None
    if not e_ok:
        return float(palm_depth_m)  # type: ignore[arg-type]
    if not d_ok:
        return float(epnp_tz_m)  # type: ignore[arg-type]
    w0 = max(0.0, float(weights[0]))
    w1 = max(0.0, float(weights[1]))
    total = w0 + w1
    if total <= 1e-8:
        return 0.5 * (float(palm_depth_m) + float(epnp_tz_m))  # type: ignore[arg-type]
    return (w0 * float(palm_depth_m) + w1 * float(epnp_tz_m)) / total  # type: ignore[arg-type]


def estimate_pose_pnp(
    world_landmarks_3d: Sequence[Sequence[float]],
    landmarks_2d_norm: Sequence[Sequence[float]],
    image_size_wh: Tuple[float, float],
    focal_px: Optional[float] = None,
    dist_coeffs: Optional[np.ndarray] = None,
) -> Dict[str, object]:
    """Estimates (R, t) of the hand relative to the camera with EPnP."""
    result: Dict[str, object] = {
        "valid": False, "R": None, "t": None, "tz": None, "reprojection_error_px": float("inf"),
    }
    if cv2 is None:
        return result
    try:
        obj = np.asarray(world_landmarks_3d, dtype=np.float64).reshape(-1, 3)
        img_n = np.asarray(landmarks_2d_norm, dtype=np.float64).reshape(-1, 2)
    except Exception:
        return result
    if obj.shape != (21, 3) or img_n.shape != (21, 2):
        return result
    if not np.isfinite(obj).all() or not np.isfinite(img_n).all():
        return result
    w, h = float(image_size_wh[0]), float(image_size_wh[1])
    if w <= 1.0 or h <= 1.0:
        return result
    f = float(focal_px) if _finite_positive(focal_px) else 0.9 * max(w, h)
    k = np.array([[f, 0.0, w * 0.5], [0.0, f, h * 0.5], [0.0, 0.0, 1.0]], dtype=np.float64)
    img_px = np.empty((21, 2), dtype=np.float64)
    img_px[:, 0] = img_n[:, 0] * w
    img_px[:, 1] = img_n[:, 1] * h
    dist = dist_coeffs if dist_coeffs is not None else np.zeros((4, 1), dtype=np.float64)
    try:
        ok, rvec, tvec = cv2.solvePnP(obj, img_px, k, dist, flags=cv2.SOLVEPNP_EPNP)
    except Exception:
        return result
    if not ok:
        return result
    try:
        if hasattr(cv2, "solvePnPRefineLM"):
            rvec, tvec = cv2.solvePnPRefineLM(obj, img_px, k, dist, rvec, tvec)
    except Exception:
        pass
    try:
        proj, _ = cv2.projectPoints(obj, rvec, tvec, k, dist)
        err = float(np.mean(np.linalg.norm(proj.reshape(-1, 2) - img_px, axis=1)))
    except Exception:
        err = float("inf")
    rot, _ = cv2.Rodrigues(rvec)
    t = np.asarray(tvec, dtype=np.float64).reshape(3)
    if not np.isfinite(rot).all() or not np.isfinite(t).all():
        return result
    tz = float(t[2]) if _finite_positive(float(t[2])) else None
    result.update({"valid": True, "R": rot, "t": t, "tz": tz, "reprojection_error_px": err})
    return result


def _interp(a: np.ndarray, b: np.ndarray, t: float) -> np.ndarray:
    return a * (1.0 - t) + b * t


def retarget_21_to_26(points21: Sequence[Sequence[float]]) -> np.ndarray:
    """Retargets 21 MediaPipe landmarks to the 26 OpenXR joints (Nx3 meters)."""
    p = np.asarray(points21, dtype=np.float64).reshape(21, 3)
    if not np.isfinite(p).all():
        p = np.nan_to_num(p, nan=0.0, posinf=0.0, neginf=0.0)
    out = np.zeros((26, 3), dtype=np.float64)
    out[1] = p[MP_WRIST]
    # Thumb: CMC -> metacarpal, MCP -> proximal, IP -> distal, TIP -> tip.
    out[2] = p[1]
    out[3] = p[2]
    out[4] = p[3]
    out[5] = p[4]
    fingers = (
        (MP_INDEX, 6),
        (MP_MIDDLE, 11),
        (MP_RING, 16),
        (MP_PINKY, 21),
    )
    for mp_idx, base in fingers:
        mcp = p[mp_idx[0]]
        # Metacarpal inserted proportionally on the wrist -> MCP line.
        out[base] = _interp(p[MP_WRIST], mcp, 0.5)
        out[base + 1] = mcp
        out[base + 2] = p[mp_idx[1]]
        out[base + 3] = p[mp_idx[2]]
        out[base + 4] = p[mp_idx[3]]
    out[0] = 0.5 * (out[11] + out[12])  # palm = midpoint(middle_metacarpal, middle_proximal)
    return out


def joints26_to_dict(joints26: np.ndarray) -> Dict[str, List[float]]:
    return {name: [float(v) for v in joints26[i]] for i, name in enumerate(JOINT_NAMES)}


def finger_curl_ratio(base: Sequence[float], tip: Sequence[float], chain_points: Sequence[Sequence[float]]) -> float:
    """PICO-style chord/chain ratio: 0 extended, -> 1 folded."""
    pts = [np.asarray(q, dtype=np.float64) for q in chain_points]
    if len(pts) < 2:
        return 0.0
    if not all(np.isfinite(q).all() for q in pts):
        return 0.0
    b = np.asarray(base, dtype=np.float64)
    t = np.asarray(tip, dtype=np.float64)
    if not np.isfinite(b).all() or not np.isfinite(t).all():
        return 0.0
    chain = sum(float(np.linalg.norm(pts[i + 1] - pts[i])) for i in range(len(pts) - 1))
    if chain < 1e-5:
        return 0.0
    chord = float(np.linalg.norm(t - b))
    return float(min(1.0, max(0.0, 1.0 - chord / chain)))


def finger_curls_26(joints26: np.ndarray) -> Dict[str, float]:
    out: Dict[str, float] = {}
    for name, idxs in FINGER_CHAINS.items():
        chain = [joints26[i] for i in idxs]
        out[name] = finger_curl_ratio(chain[0], chain[-1], chain)
    return out


def pinch_ratio_26(joints26: np.ndarray) -> float:
    span = float(np.linalg.norm(joints26[1] - joints26[12]))  # wrist -> middle proximal
    if span < 1e-4:
        return 1.0
    return float(np.linalg.norm(joints26[5] - joints26[10]) / span)


def points_camera_to_godot_camera(points: np.ndarray) -> np.ndarray:
    """OpenCV camera space (x right, y down, z forward) -> Godot camera-local
    space (x right, y up, -z forward)."""
    out = np.array(points, dtype=np.float64, copy=True)
    out[..., 1] *= -1.0
    out[..., 2] *= -1.0
    return out


@dataclass
class OneEuroFilter:
    """Compact scalar/vector One-Euro filter (Casiez et al., CHI 2012)."""
    min_cutoff: float = 1.5
    beta: float = 0.05
    d_cutoff: float = 1.0
    _x_prev: Optional[np.ndarray] = field(default=None, repr=False)
    _dx_prev: Optional[np.ndarray] = field(default=None, repr=False)

    @staticmethod
    def _alpha(cutoff: float, dt: float) -> float:
        tau = 1.0 / (2.0 * math.pi * max(cutoff, 1e-3))
        return 1.0 / (1.0 + tau / max(dt, 1e-5))

    def reset(self) -> None:
        self._x_prev = None
        self._dx_prev = None

    def filter(self, value: Iterable[float] | float, dt: float) -> np.ndarray:
        x = np.asarray(value, dtype=np.float64)
        dt_s = max(float(dt), 1e-4)
        if self._x_prev is None or self._x_prev.shape != x.shape:
            self._x_prev = x.copy()
            self._dx_prev = np.zeros_like(x)
            return x.copy()
        dx = (x - self._x_prev) / dt_s
        a_d = self._alpha(self.d_cutoff, dt_s)
        dx_hat = a_d * dx + (1.0 - a_d) * self._dx_prev
        cutoff = self.min_cutoff + self.beta * float(np.linalg.norm(dx_hat))
        a = self._alpha(cutoff, dt_s)
        x_hat = a * x + (1.0 - a) * self._x_prev
        self._x_prev = x_hat.copy()
        self._dx_prev = dx_hat
        return x_hat


def synth_hand_landmarks(openness: float = 1.0) -> np.ndarray:
    """Synthetic MediaPipe-order 21 landmarks for tests/fallback demos.

    openness 1.0 = flat open hand along -Y, 0.0 = curled fingers (fist).
    """
    o = float(min(1.0, max(0.0, openness)))
    p = np.zeros((21, 3), dtype=np.float64)
    p[0] = (0.0, 0.0, 0.0)
    # Thumb.
    p[1], p[2], p[3], p[4] = (-0.03, -0.01, 0.0), (-0.055, -0.03, 0.0), (-0.07, -0.055, 0.0), (-0.08, -0.08, 0.0)
    x_positions = {"index": -0.025, "middle": 0.0, "ring": 0.025, "pinky": 0.048}
    bases = {"index": 5, "middle": 9, "ring": 13, "pinky": 17}
    seg = (0.04, 0.026, 0.020)  # MCP->PIP, PIP->DIP, DIP->TIP approx.
    for name, x in x_positions.items():
        b = bases[name]
        mcp = np.array([x, -0.085 + abs(x) * 0.15, 0.0])
        p[b] = mcp
        # Open: straight chain down (-Y). Closed: folded toward the palm (+Z)
        # with the tip near the MCP so the chord/chain ratio is high.
        straight = [
            mcp + np.array([0.0, -0.040, 0.0]),
            mcp + np.array([0.0, -0.066, 0.0]),
            mcp + np.array([0.0, -0.086, 0.0]),
        ]
        folded = [
            mcp + np.array([0.0, -0.032, 0.014]),
            mcp + np.array([0.0, -0.022, 0.038]),
            mcp + np.array([0.0, 0.004, 0.048]),
        ]
        for j in range(3):
            p[b + 1 + j] = straight[j] * o + folded[j] * (1.0 - o)
    return p


def landmarks_to_camera_joints26(world_landmarks_21: np.ndarray, pose: Dict[str, object]) -> Optional[np.ndarray]:
    """Maps MediaPipe world landmarks into Godot camera-local space using PnP."""
    wl = np.asarray(world_landmarks_21, dtype=np.float64).reshape(21, 3)
    if not np.isfinite(wl).all():
        return None
    if bool(pose.get("valid", False)) and pose.get("R") is not None and pose.get("t") is not None:
        rot = np.asarray(pose["R"], dtype=np.float64)
        trans = np.asarray(pose["t"], dtype=np.float64)
        cam_pts = (wl @ rot.T) + trans.reshape(1, 3)
        cam_pts[..., 2] = np.maximum(cam_pts[..., 2], 0.12)
        godot_cam = points_camera_to_godot_camera(cam_pts)
    else:
        center = wl.mean(axis=0)
        rel = wl - center
        godot_cam = np.empty_like(rel)
        godot_cam[:, 0] = rel[:, 0]
        godot_cam[:, 1] = -rel[:, 1]
        godot_cam[:, 2] = -0.45 - rel[:, 2]
    return retarget_21_to_26(godot_cam)

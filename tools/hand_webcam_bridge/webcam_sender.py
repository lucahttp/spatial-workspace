"""Webcam -> 26-joint hand bridge (UDP JSON) for Godot desktop rehearsal.

Requires: opencv-python, numpy, mediapipe (Tasks HandLandmarker or legacy
solutions.hands). Run on desktop together with Godot; the Godot node
res://scripts/xr/webcam_hand_bridge.gd consumes the UDP JSON datagrams.

Example:
    python webcam_sender.py --camera 0 --host 127.0.0.1 --port 42424 --fps 30
"""

from __future__ import annotations

import argparse
import json
import socket
import sys
import time
from pathlib import Path
from typing import List, Optional, Tuple

import numpy as np

from hand26_math import (
    OneEuroFilter,
    estimate_pose_pnp,
    landmarks_to_camera_joints26,
    retarget_21_to_26,
)


def _load_hand_landmarker(model_path: str):
    """Tries MediaPipe Tasks HandLandmarker first, then legacy solutions.hands."""
    try:
        import mediapipe as mp  # type: ignore
        from mediapipe.tasks import python as mp_python  # type: ignore
        from mediapipe.tasks.python import vision as mp_vision  # type: ignore

        if Path(model_path).is_file():
            base = mp_python.BaseOptions(model_asset_path=model_path)
            opts = mp_vision.HandLandmarkerOptions(
                base_options=base,
                running_mode=mp_vision.RunningMode.VIDEO,
                num_hands=2,
                min_hand_detection_confidence=0.5,
                min_hand_presence_confidence=0.5,
                min_tracking_confidence=0.5,
            )
            return ("tasks", mp_vision.HandLandmarker.create_from_options(opts), mp)
    except Exception as exc:  # pragma: no cover - optional dependency
        print(f"[webcam] HandLandmarker Tasks no disponible: {exc}", file=sys.stderr)
    try:
        import mediapipe as mp  # type: ignore
        hands = mp.solutions.hands.Hands(
            static_image_mode=False,
            max_num_hands=2,
            min_detection_confidence=0.5,
            min_tracking_confidence=0.5,
        )
        return ("legacy", hands, mp)
    except Exception as exc:  # pragma: no cover
        raise RuntimeError(
            "MediaPipe no está instalado. Instala con: pip install mediapipe opencv-python numpy"
        ) from exc


def detect_hands(backend, frame_bgr, timestamp_ms: int):
    """Returns list of (handedness, landmarks_norm(21,2), world_landmarks(21,3)|None)."""
    import cv2  # local import keeps module import light

    h, w = frame_bgr.shape[:2]
    rgb = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB)
    kind, model, mp = backend
    results = []
    if kind == "tasks":
        mp_img = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
        res = model.detect_for_video(mp_img, timestamp_ms)
        for i in range(len(res.hand_landmarks)):
            norm = np.array([[lm.x, lm.y] for lm in res.hand_landmarks[i]], dtype=np.float64)
            wl = None
            if res.hand_world_landmarks and i < len(res.hand_world_landmarks):
                wl = np.array([[lm.x, lm.y, lm.z] for lm in res.hand_world_landmarks[i]], dtype=np.float64)
            label = "right"
            if res.handedness and i < len(res.handedness) and res.handedness[i]:
                cat = res.handedness[i][0]
                label = str(getattr(cat, "category_name", "right")).lower()
            results.append((label, norm, wl))
    else:
        res = model.process(rgb)
        if res.multi_hand_landmarks:
            for i, hand_lms in enumerate(res.multi_hand_landmarks):
                norm = np.array([[lm.x, lm.y] for lm in hand_lms.landmark], dtype=np.float64)
                wl = None
                if res.multi_hand_world_landmarks and i < len(res.multi_hand_world_landmarks):
                    wl = np.array([[lm.x, lm.y, lm.z] for lm in res.multi_hand_world_landmarks[i].landmark], dtype=np.float64)
                label = "right"
                if res.multi_handedness and i < len(res.multi_handedness):
                    label = str(res.multi_handedness[i].classification[0].label).lower()
                results.append((label, norm, wl))
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Webcam 26-joint hand bridge -> Godot UDP")
    parser.add_argument("--camera", type=int, default=0)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=42424)
    parser.add_argument("--fps", type=float, default=30.0)
    parser.add_argument("--model", default=str(Path(__file__).with_name("hand_landmarker.task")))
    parser.add_argument("--mirror", action="store_true", help="Espeja la imagen (selfie)")
    parser.add_argument("--preview", action="store_true", help="Muestra ventana OpenCV")
    args = parser.parse_args()

    try:
        import cv2  # type: ignore
    except Exception as exc:
        print(f"Falta opencv-python: {exc}", file=sys.stderr)
        return 2
    try:
        backend = _load_hand_landmarker(args.model)
    except Exception as exc:
        print(str(exc), file=sys.stderr)
        return 2

    cap = cv2.VideoCapture(args.camera)
    if not cap.isOpened():
        print(f"No se pudo abrir la cámara {args.camera}", file=sys.stderr)
        return 2
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    addr = (args.host, args.port)
    filters = {"left": OneEuroFilter(1.6, 0.04, 1.0), "right": OneEuroFilter(1.6, 0.04, 1.0)}
    last_sent = 0.0
    last_t = time.monotonic()
    frame_id = 0
    period = 1.0 / max(args.fps, 1.0)
    print(f"[webcam] Enviando UDP a {addr} a {args.fps:.0f} fps (Ctrl+C para salir)")
    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                break
            if args.mirror:
                frame = cv2.flip(frame, 1)
            now = time.monotonic()
            if now - last_sent < period:
                continue
            last_sent = now
            dt = max(now - last_t, 1e-3)
            last_t = now
            timestamp_ms = int(now * 1000.0)
            h, w = frame.shape[:2]
            hands = detect_hands(backend, frame, timestamp_ms)
            for label, norm, wl in hands:
                pose = {}
                if wl is not None:
                    pose = estimate_pose_pnp(wl, norm, (float(w), float(h)))
                    joints26 = landmarks_to_camera_joints26(wl, pose)
                else:
                    # Monocular fallback: lift 2D landmarks to camera space.
                    z = np.zeros((21, 1), dtype=np.float64)
                    fake = np.concatenate([norm, z], axis=1) * np.array([1.0, 1.0, 1.0])
                    rel = np.empty((21, 3), dtype=np.float64)
                    rel[:, 0] = (0.5 - fake[:, 0]) * 0.45
                    rel[:, 1] = (0.5 - fake[:, 1]) * 0.45
                    rel[:, 2] = -0.45
                    joints26 = retarget_21_to_26(rel)
                if joints26 is None:
                    continue
                hand_key = "left" if label.startswith("l") else "right"
                keys = ["x", "y", "z"]
                for idx in (0, 1, 5, 10, 15, 20, 25):
                    filt = filters[hand_key]
                    # Filter each joint independently for stability.
                    if not hasattr(filt, "_per_joint"):
                        filt._per_joint = [OneEuroFilter(filt.min_cutoff, filt.beta, filt.d_cutoff) for _ in range(26)]
                    joints26[idx] = filt._per_joint[idx].filter(joints26[idx], dt)
                payload = {
                    "ts": timestamp_ms,
                    "handedness": hand_key,
                    "joints": [[round(float(v), 5) for v in row] for row in joints26],
                }
                data = json.dumps(payload, separators=(",", ":")).encode("utf-8")
                try:
                    sock.sendto(data, addr)
                except OSError:
                    pass
            frame_id += 1
            if args.preview:
                cv2.imshow("hand_webcam_bridge", frame)
                if cv2.waitKey(1) & 0xFF == 27:
                    break
    except KeyboardInterrupt:
        pass
    finally:
        cap.release()
        sock.close()
        if args.preview:
            cv2.destroyAllWindows()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

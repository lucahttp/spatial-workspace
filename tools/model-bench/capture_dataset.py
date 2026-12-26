#!/usr/bin/env python3
"""Capture a fixed, reproducible benchmark dataset with the USB camera (C922).

Every model in the quality comparison must receive EXACTLY the same images.
This script captures a small set of scenes once and records hashes/sharpness.

Typical use on this PC (Logitech C922 = OpenCV index 4, CAP_DSHOW):

    C:\\Users\\lucas\\map-anything\\.venv\\Scripts\\python.exe tools/model-bench/capture_dataset.py

    # or import existing photos instead of capturing:
    ... capture_dataset.py --from-folder C:\\ruta\\fotos --scene escritorio --force

Default scenes (bench_v1):
    objeto_unico    1 view  (monocular test)
    escritorio      4 views (parallax around a desk/object)
    habitacion      8 views (room sweep, more overlap)
    baja_textura    4 views (white wall / low-texture stress test)

Tip: before capturing, put an object of known size (ruler / A4 sheet) in the
scene and note the measured distance in scene_notes.txt to check metric scale.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
import time
from pathlib import Path

DEFAULT_PLAN = [
    {"scene": "objeto_unico", "views": 1, "interval": 0.0, "hint": "Un solo objeto/escritorio centrado (monocular)."},
    {"scene": "escritorio", "views": 4, "interval": 1.5, "hint": "Mové la cámara en arco lateral alrededor de un escritorio/objeto (4 vistas, >60% solapamiento)."},
    {"scene": "habitacion", "views": 8, "interval": 2.0, "hint": "Recorré la habitación alrededor de una mesa/esquina (8 vistas, evitá girar en el sitio)."},
    {"scene": "baja_textura", "views": 4, "interval": 1.5, "hint": "Superficie con poca textura (pared blanca) para estrés (4 vistas)."},
]

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp"}


def _import_cv2():
    try:
        import cv2  # type: ignore

        return cv2
    except Exception as exc:  # pragma: no cover
        raise SystemExit(f"No se pudo importar cv2: {exc}") from exc


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _open_camera(cv2, index: int, width: int, height: int):
    cap = cv2.VideoCapture(index, cv2.CAP_DSHOW)
    if not cap.isOpened():
        cap.release()
        cap = cv2.VideoCapture(index)
    if not cap.isOpened():
        raise SystemExit(
            f"No se pudo abrir la cámara {index}. En esta PC la C922 es el índice 4 "
            "(los índices 0-3 son webcams virtuales NDI)."
        )
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
    return cap


def capture_scene(args, plan_item: dict) -> dict:
    cv2 = _import_cv2()
    out_dir: Path = Path(args.out) / plan_item["scene"]
    if out_dir.exists() and any(out_dir.glob("view_*")) and not args.force:
        print(f"[skip] {out_dir} ya existe con imágenes (usá --force para recapturar).")
        return load_scene_manifest(out_dir)

    out_dir.mkdir(parents=True, exist_ok=True)
    if args.force:
        for old in out_dir.glob("view_*"):
            old.unlink()

    n = args.views if args.views is not None else int(plan_item["views"])
    interval = args.interval if args.interval is not None else float(plan_item["interval"])

    print(f"\n=== Escena '{plan_item['scene']}' ({n} vista(s)) ===")
    if args.yes:
        print("  (auto --yes)")
    else:
        print("  " + plan_item["hint"])
        input("  Presioná Enter cuando estés listo (Ctrl+C para abortar)...")

    cap = _open_camera(cv2, args.camera, args.width, args.height)
    views = []
    try:
        for _ in range(15):
            cap.grab()
            time.sleep(0.03)
        for i in range(n):
            if i > 0:
                print(f"  [{i + 1}/{n}] Esperando {interval:g}s... mové la cámara alrededor del objeto/escena")
                time.sleep(interval)
            for _ in range(3):
                cap.grab()
            ok, frame = cap.read()
            if not ok or frame is None:
                raise SystemExit(f"Falló la captura de la vista {i} (cámara {args.camera}).")
            std = float(frame.std())
            if std < 1.5:
                raise SystemExit(
                    f"Frame negro/casi constante (std={std:.2f}). Verificá el índice de cámara (C922=4)."
                )
            name = f"view_{i:02d}.jpg"
            path = out_dir / name
            cv2.imwrite(str(path), frame, [cv2.IMWRITE_JPEG_QUALITY, 95])
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            sharp = float(cv2.Laplacian(gray, cv2.CV_64F).var())
            views.append(
                {
                    "file": name,
                    "width": int(frame.shape[1]),
                    "height": int(frame.shape[0]),
                    "sharpness": round(sharp, 2),
                    "std": round(std, 2),
                    "sha256": _sha256(path),
                }
            )
            print(f"  guardado {name}: {frame.shape[1]}x{frame.shape[0]} nitidez={sharp:.0f} brillo={float(frame.mean()):.0f}")
            if sharp < 20:
                print("  AVISO: poca nitidez (posible motion blur).")
    finally:
        cap.release()

    manifest = {
        "scene": plan_item["scene"],
        "hint": plan_item["hint"],
        "captured_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "camera_index": args.camera,
        "requested_width": args.width,
        "requested_height": args.height,
        "views": views,
    }
    (out_dir / "capture.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    return manifest


def load_scene_manifest(scene_dir: Path) -> dict:
    if not scene_dir.exists():
        return {"scene": scene_dir.name, "views": []}
    cap = scene_dir / "capture.json"
    if cap.exists():
        try:
            return json.loads(cap.read_text(encoding="utf-8"))
        except Exception:
            pass
    views = []
    for p in sorted(scene_dir.glob("view_*")):
        views.append({"file": p.name, "sha256": _sha256(p)})
    return {"scene": scene_dir.name, "views": views}


def import_folder(args, plan_item: dict) -> dict:
    src = Path(args.from_folder)
    if not src.is_dir():
        raise SystemExit(f"No existe la carpeta: {src}")
    files = sorted(
        [
            p
            for p in src.iterdir()
            if p.suffix.lower() in IMAGE_EXTS and not p.name.lower().startswith("depth_")
        ]
    )
    if not files:
        raise SystemExit(f"No hay imágenes ({', '.join(sorted(IMAGE_EXTS))}) en {src}")
    out_dir: Path = Path(args.out) / plan_item["scene"]
    if out_dir.exists() and any(out_dir.glob("view_*")) and not args.force:
        print(f"[skip] {out_dir} ya existe con imágenes (usá --force para reimportar).")
        return load_scene_manifest(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    if args.force:
        for old in out_dir.glob("view_*"):
            old.unlink()
    views = []
    for i, f in enumerate(files):
        dst = out_dir / f"view_{i:02d}{f.suffix.lower()}"
        shutil.copy2(f, dst)
        views.append({"file": dst.name, "sha256": _sha256(dst)})
        print(f"  importado {f.name} -> {dst.name}")
    manifest = {
        "scene": plan_item["scene"],
        "hint": plan_item["hint"],
        "imported_from": str(src),
        "captured_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "views": views,
    }
    (out_dir / "capture.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    return manifest


def main() -> int:
    ap = argparse.ArgumentParser(description="Captura dataset fijo para comparar modelos 3D.")
    ap.add_argument("--out", default="tools/model-bench/captures/bench_v1", help="Carpeta raíz del dataset.")
    ap.add_argument("--camera", type=int, default=4, help="Índice OpenCV (C922=4 en esta PC).")
    ap.add_argument("--width", type=int, default=1280)
    ap.add_argument("--height", type=int, default=720)
    ap.add_argument("--scenes", default="", help="Lista separada por comas (objeto_unico,escritorio,habitacion,baja_textura).")
    ap.add_argument("--views", type=int, default=None, help="Override de cantidad de vistas.")
    ap.add_argument("--interval", type=float, default=None, help="Override de segundos entre vistas.")
    ap.add_argument("--from-folder", default="", help="En vez de capturar, importar imágenes desde esta carpeta.")
    ap.add_argument("--scene", default="", help="Nombre de escena para --from-folder (default: nombre de la carpeta).")
    ap.add_argument("--force", action="store_true", help="Sobrescribir una escena existente.")
    ap.add_argument("--yes", action="store_true", help="No pedir Enter antes de capturar cada escena.")
    args = ap.parse_args()

    out_root = Path(args.out)
    out_root.mkdir(parents=True, exist_ok=True)

    if args.from_folder:
        name = args.scene or Path(args.from_folder).name
        plan_item = {"scene": name, "views": 0, "interval": 0.0, "hint": "importada"}
        manifests = [import_folder(args, plan_item)]
    else:
        wanted = [s.strip() for s in args.scenes.split(",") if s.strip()]
        plan = [p for p in DEFAULT_PLAN if not wanted or p["scene"] in wanted]
        if not plan:
            raise SystemExit(f"Ninguna escena coincide con --scenes={args.scenes}")
        manifests = [capture_scene(args, p) for p in plan]

    dataset = {
        "dataset": out_root.name,
        "created_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "scenes": manifests,
    }
    (out_root / "dataset.json").write_text(json.dumps(dataset, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"\nDataset listo en {out_root.resolve()} ({len(manifests)} escena(s)).")
    print("Siguiente paso: correr cada modelo con --images <dataset>/<escena> --out tools/model-bench/out/bench_v1")
    return 0


if __name__ == "__main__":
    sys.exit(main())

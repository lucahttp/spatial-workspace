#!/usr/bin/env python3
"""Genera un dataset sintetico de features de microgestos (label,f0..f7).

Las 8 features replican el vector de XRHandMicrogestureEngine.extract_features():
  0: distancia pulgar-tip -> index proximal (normalizada por palm_span)
  1: distancia pulgar-tip -> index intermediate
  2: distancia pulgar-tip -> index distal
  3: coordenada lateral a lo largo del eje index proximal->distal
  4: gap ortogonal del pulgar al eje del indice
  5: curl del pulgar (0..1)
  6: curl del indice (0..1)
  7: velocidad/proyeccion del pulgar sobre el eje del indice

Uso:
    python make_synthetic_dataset.py --out data/synthetic_features.csv --per-label 400 --seed 7
"""
from __future__ import annotations

import argparse
import csv
import os
import sys
from typing import Dict, List, Sequence, Tuple

import numpy as np

FEATURE_COUNT = 8
HEADER: List[str] = ["label"] + ["f%d" % i for i in range(FEATURE_COUNT)]

LABELS: List[str] = [
    "thumb_tap",
    "thumb_double_tap",
    "thumb_swipe_left",
    "thumb_swipe_right",
    "thumb_swipe_up",
    "thumb_swipe_down",
]

# (media, desvío) por feature para cada etiqueta.
PROFILES: Dict[str, Tuple[List[float], List[float]]] = {
    "thumb_tap": (
        [0.35, 0.42, 0.55, 0.60, 0.10, 0.55, 0.25, 0.05],
        [0.06, 0.06, 0.07, 0.06, 0.03, 0.06, 0.05, 0.10],
    ),
    "thumb_double_tap": (
        [0.33, 0.40, 0.53, 0.62, 0.09, 0.58, 0.26, -0.35],
        [0.06, 0.06, 0.07, 0.06, 0.03, 0.06, 0.05, 0.12],
    ),
    "thumb_swipe_left": (
        [0.30, 0.38, 0.50, 0.20, 0.12, 0.45, 0.30, -2.40],
        [0.06, 0.06, 0.07, 0.07, 0.03, 0.06, 0.05, 0.20],
    ),
    "thumb_swipe_right": (
        [0.30, 0.38, 0.50, 1.00, 0.12, 0.45, 0.30, 2.40],
        [0.06, 0.06, 0.07, 0.07, 0.03, 0.06, 0.05, 0.20],
    ),
    "thumb_swipe_up": (
        [0.26, 0.31, 0.40, 0.60, 0.13, 0.40, 0.22, 0.90],
        [0.05, 0.05, 0.06, 0.06, 0.03, 0.06, 0.05, 0.15],
    ),
    "thumb_swipe_down": (
        [0.40, 0.48, 0.62, 0.60, 0.14, 0.50, 0.34, -0.90],
        [0.06, 0.06, 0.07, 0.06, 0.03, 0.06, 0.05, 0.15],
    ),
}


def generate(per_label: int = 400, seed: int = 7) -> Tuple[List[List[float]], List[str]]:
    rng = np.random.default_rng(seed)
    rows: List[List[float]] = []
    labels: List[str] = []
    for label in LABELS:
        mean, std = PROFILES[label]
        mean_arr = np.asarray(mean, dtype=np.float64)
        std_arr = np.asarray(std, dtype=np.float64)
        samples = rng.normal(mean_arr, std_arr, size=(per_label, FEATURE_COUNT))
        samples[:, 5] = np.clip(samples[:, 5], 0.0, 1.0)
        samples[:, 6] = np.clip(samples[:, 6], 0.0, 1.0)
        for row in samples:
            rows.append([float(v) for v in row])
            labels.append(label)
    order = rng.permutation(len(rows))
    rows = [rows[i] for i in order]
    labels = [labels[i] for i in order]
    return rows, labels


def write_csv(path: str, rows: Sequence[Sequence[float]], labels: Sequence[str]) -> None:
    directory = os.path.dirname(os.path.abspath(path))
    if directory:
        os.makedirs(directory, exist_ok=True)
    with open(path, "w", newline="", encoding="utf-8") as fh:
        writer = csv.writer(fh)
        writer.writerow(HEADER)
        for row, label in zip(rows, labels):
            writer.writerow([label] + ["%.6f" % v for v in row])


def build_arg_parser() -> argparse.ArgumentParser:
    default_out = os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "data", "synthetic_features.csv"
    )
    parser = argparse.ArgumentParser(description="Genera dataset sintetico de microgestos")
    parser.add_argument("--out", default=default_out, help="Ruta del CSV de salida")
    parser.add_argument("--per-label", type=int, default=400)
    parser.add_argument("--seed", type=int, default=7)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_arg_parser().parse_args(argv)
    rows, labels = generate(per_label=args.per_label, seed=args.seed)
    write_csv(args.out, rows, labels)
    print("CSV sintetico escrito en: %s (%d filas)" % (args.out, len(rows)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

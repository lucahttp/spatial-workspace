#!/usr/bin/env python3
"""Entrena un MLP 8 -> hidden(ReLU) -> n_clases(softmax) para microgestos de mano.

Exporta un JSON compatible con
XRHandMicrogestureEngine.load_classifier_weights() de Godot.

Uso:
    python train_mlp.py --data features.csv --out weights.json \
        --epochs 200 --hidden 32,16 --lr 0.01 --seed 42 \
        --val-split 0.2 --report report.json
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from typing import Dict, List, Sequence, Tuple

import numpy as np

FEATURE_COUNT = 8
HEADER: List[str] = ["label"] + ["f%d" % i for i in range(FEATURE_COUNT)]
VALID_ACTIVATIONS = ("linear", "relu", "tanh", "sigmoid", "softmax")
MIN_STD = 1e-4


# --------------------------------------------------------------------------- #
# Datos
# --------------------------------------------------------------------------- #
def load_csv(path: str) -> Tuple[np.ndarray, List[str]]:
    """Lee un CSV con cabecera exacta 'label,f0..f7'."""
    if not os.path.isfile(path):
        raise FileNotFoundError("No existe el CSV: %s" % path)
    with open(path, "r", encoding="utf-8") as fh:
        lines = [ln.strip() for ln in fh if ln.strip()]
    if not lines:
        raise ValueError("CSV vacio: %s" % path)

    header = [c.strip() for c in lines[0].split(",")]
    if header != HEADER:
        raise ValueError(
            "Cabecera invalida. Esperada %s, encontrada %s" % (",".join(HEADER), ",".join(header))
        )

    rows: List[List[float]] = []
    labels: List[str] = []
    for line_no, line in enumerate(lines[1:], start=2):
        parts = [p.strip() for p in line.split(",")]
        if len(parts) != FEATURE_COUNT + 1:
            raise ValueError(
                "Linea %d: se esperaban %d columnas, hay %d" % (line_no, FEATURE_COUNT + 1, len(parts))
            )
        label = parts[0]
        if not label:
            raise ValueError("Linea %d: etiqueta vacia" % line_no)
        try:
            feats = [float(v) for v in parts[1:]]
        except ValueError as exc:
            raise ValueError("Linea %d: feature no numerica (%s)" % (line_no, exc)) from exc
        if not np.all(np.isfinite(feats)):
            raise ValueError("Linea %d: feature no finita" % line_no)
        rows.append(feats)
        labels.append(label)

    if not rows:
        raise ValueError("El CSV no contiene filas de datos: %s" % path)

    return np.asarray(rows, dtype=np.float64), labels


def encode_labels(labels: Sequence[str]) -> Tuple[np.ndarray, List[str]]:
    """Mapea etiquetas de texto a indices en orden alfabetico estable."""
    classes = sorted(set(labels))
    index = {name: i for i, name in enumerate(classes)}
    y = np.asarray([index[name] for name in labels], dtype=np.int64)
    return y, classes


def train_val_split(n: int, val_split: float, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    if not 0.0 < val_split < 1.0:
        raise ValueError("--val-split debe estar en (0, 1)")
    rng = np.random.default_rng(seed)
    perm = rng.permutation(n)
    n_val = int(round(n * val_split))
    n_val = min(max(n_val, 1), max(n - 1, 1))
    return perm[n_val:], perm[:n_val]


# --------------------------------------------------------------------------- #
# Modelo
# --------------------------------------------------------------------------- #
def relu(z: np.ndarray) -> np.ndarray:
    return np.maximum(z, 0.0)


def relu_grad(z: np.ndarray) -> np.ndarray:
    return (z > 0.0).astype(np.float64)


def softmax(z: np.ndarray) -> np.ndarray:
    shifted = z - np.max(z, axis=1, keepdims=True)
    exps = np.exp(shifted)
    return exps / np.sum(exps, axis=1, keepdims=True)


class MLP:
    """MLP totalmente conectado con ReLU en ocultas y softmax a la salida."""

    def __init__(self, in_dim: int, hidden: Sequence[int], out_dim: int, seed: int = 42):
        if out_dim < 2:
            raise ValueError("Se requieren al menos 2 clases")
        rng = np.random.default_rng(seed)
        dims = [in_dim] + list(hidden) + [out_dim]
        self.params: List[Tuple[np.ndarray, np.ndarray]] = []
        for i in range(len(dims) - 1):
            fan_in, fan_out = dims[i], dims[i + 1]
            scale = np.sqrt(2.0 / fan_in) if i < len(dims) - 2 else np.sqrt(1.0 / fan_in)
            w = rng.normal(0.0, scale, size=(fan_out, fan_in))
            b = np.zeros(fan_out, dtype=np.float64)
            self.params.append((w, b))
        self.activations: List[str] = ["relu"] * (len(dims) - 2) + ["softmax"]
        self.in_dim = in_dim
        self.out_dim = out_dim

    # -- forward ---------------------------------------------------------- #
    def forward(self, x: np.ndarray) -> Tuple[List[np.ndarray], List[np.ndarray]]:
        acts: List[np.ndarray] = [x]
        pres: List[np.ndarray] = []
        h = x
        for i, (w, b) in enumerate(self.params):
            z = h @ w.T + b
            pres.append(z)
            if i < len(self.params) - 1:
                h = relu(z)
            else:
                h = softmax(z)
            acts.append(h)
        return acts, pres

    def predict_proba(self, x: np.ndarray) -> np.ndarray:
        acts, _ = self.forward(x)
        return acts[-1]

    def predict(self, x: np.ndarray) -> np.ndarray:
        return np.argmax(self.predict_proba(x), axis=1)

    # -- loss ------------------------------------------------------------- #
    def loss(self, x: np.ndarray, y: np.ndarray) -> float:
        probs = self.predict_proba(x)
        n = probs.shape[0]
        return float(-np.mean(np.log(probs[np.arange(n), y] + 1e-12)))

    # -- backward --------------------------------------------------------- #
    def backward(self, x: np.ndarray, y: np.ndarray) -> List[Tuple[np.ndarray, np.ndarray]]:
        acts, pres = self.forward(x)
        n = x.shape[0]
        dz = acts[-1].copy()
        dz[np.arange(n), y] -= 1.0
        dz /= n

        grads: List[Tuple[np.ndarray, np.ndarray]] = [None] * len(self.params)  # type: ignore[list-item]
        for i in range(len(self.params) - 1, -1, -1):
            w, _ = self.params[i]
            dw = dz.T @ acts[i]
            db = np.sum(dz, axis=0)
            grads[i] = (dw, db)
            if i > 0:
                dh = dz @ w
                dz = dh * relu_grad(pres[i - 1])
        return grads

    # -- Adam ------------------------------------------------------------- #
    def fit(
        self,
        x_train: np.ndarray,
        y_train: np.ndarray,
        x_val: np.ndarray | None = None,
        y_val: np.ndarray | None = None,
        epochs: int = 200,
        lr: float = 0.01,
        beta1: float = 0.9,
        beta2: float = 0.999,
        eps: float = 1e-8,
        verbose: bool = False,
    ) -> List[Dict[str, float]]:
        m = [(np.zeros_like(w), np.zeros_like(b)) for w, b in self.params]
        v = [(np.zeros_like(w), np.zeros_like(b)) for w, b in self.params]
        history: List[Dict[str, float]] = []
        step = 0
        for epoch in range(epochs):
            step += 1
            grads = self.backward(x_train, y_train)
            for i, (dw, db) in enumerate(grads):
                mw, mb = m[i]
                vw, vb = v[i]
                mw[:] = beta1 * mw + (1.0 - beta1) * dw
                mb[:] = beta1 * mb + (1.0 - beta1) * db
                vw[:] = beta2 * vw + (1.0 - beta2) * (dw * dw)
                vb[:] = beta2 * vb + (1.0 - beta2) * (db * db)
                m_hat_w = mw / (1.0 - beta1 ** step)
                m_hat_b = mb / (1.0 - beta1 ** step)
                v_hat_w = vw / (1.0 - beta2 ** step)
                v_hat_b = vb / (1.0 - beta2 ** step)
                w, b = self.params[i]
                w -= lr * m_hat_w / (np.sqrt(v_hat_w) + eps)
                b -= lr * m_hat_b / (np.sqrt(v_hat_b) + eps)

            entry = {
                "epoch": float(epoch + 1),
                "train_loss": self.loss(x_train, y_train),
                "train_accuracy": float(np.mean(self.predict(x_train) == y_train)),
            }
            if x_val is not None and y_val is not None:
                entry["val_loss"] = self.loss(x_val, y_val)
                entry["val_accuracy"] = float(np.mean(self.predict(x_val) == y_val))
            history.append(entry)
            if verbose and ((epoch + 1) % 20 == 0 or epoch == 0):
                msg = "epoca %3d  loss %.4f  acc %.4f" % (
                    epoch + 1,
                    entry["train_loss"],
                    entry["train_accuracy"],
                )
                if "val_accuracy" in entry:
                    msg += "  val_loss %.4f  val_acc %.4f" % (entry["val_loss"], entry["val_accuracy"])
                print(msg)
        return history


# --------------------------------------------------------------------------- #
# Exportacion
# --------------------------------------------------------------------------- #
def compute_normalizer(x: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    mean = np.mean(x, axis=0)
    std = np.std(x, axis=0)
    std = np.where(std < MIN_STD, 1.0, std)
    return mean, std


def to_loader_json(
    model: MLP, labels: Sequence[str], mean: np.ndarray, std: np.ndarray
) -> Dict[str, object]:
    layers: List[Dict[str, object]] = []
    for i, (w, b) in enumerate(model.params):
        layers.append(
            {
                "weights": [[float(v) for v in row] for row in w],
                "bias": [float(v) for v in b],
                "activation": model.activations[i],
            }
        )
    return {
        "labels": [str(name) for name in labels],
        "mean": [float(v) for v in mean],
        "std": [float(v) for v in std],
        "layers": layers,
    }


def train_pipeline(
    data_path: str,
    out_path: str,
    epochs: int = 200,
    hidden: Sequence[int] = (32, 16),
    lr: float = 0.01,
    seed: int = 42,
    val_split: float = 0.2,
    report_path: str | None = None,
    verbose: bool = False,
) -> Dict[str, object]:
    x_raw, label_names = load_csv(data_path)
    y, classes = encode_labels(label_names)
    if len(classes) < 2:
        raise ValueError("Se requieren al menos 2 clases distintas en el CSV")

    idx_train, idx_val = train_val_split(x_raw.shape[0], val_split, seed)
    mean, std = compute_normalizer(x_raw[idx_train])
    x = (x_raw - mean) / std

    model = MLP(FEATURE_COUNT, hidden, len(classes), seed=seed)
    history = model.fit(
        x[idx_train], y[idx_train], x[idx_val], y[idx_val], epochs=epochs, lr=lr, verbose=verbose
    )

    payload = to_loader_json(model, classes, mean, std)
    out_dir = os.path.dirname(os.path.abspath(out_path))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, indent=2)

    report: Dict[str, object] = {
        "data": data_path,
        "weights": out_path,
        "samples": int(x_raw.shape[0]),
        "train_samples": int(idx_train.size),
        "val_samples": int(idx_val.size),
        "labels": classes,
        "hidden": list(hidden),
        "epochs": epochs,
        "lr": lr,
        "seed": seed,
        "val_split": val_split,
        "final": history[-1] if history else {},
        "history": history,
    }
    if report_path:
        rep_dir = os.path.dirname(os.path.abspath(report_path))
        if rep_dir:
            os.makedirs(rep_dir, exist_ok=True)
        with open(report_path, "w", encoding="utf-8") as fh:
            json.dump(report, fh, indent=2)
    return report


def parse_hidden(value: str) -> List[int]:
    sizes = [int(v.strip()) for v in value.split(",") if v.strip()]
    if not sizes or any(s <= 0 for s in sizes):
        raise argparse.ArgumentTypeError("--hidden debe ser una lista de enteros positivos")
    return sizes


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Entrena el MLP de microgestos")
    parser.add_argument("--data", required=True, help="CSV de entrada (label,f0..f7)")
    parser.add_argument("--out", required=True, help="JSON de pesos de salida")
    parser.add_argument("--epochs", type=int, default=200)
    parser.add_argument("--hidden", type=parse_hidden, default=parse_hidden("32,16"))
    parser.add_argument("--lr", type=float, default=0.01)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--val-split", type=float, default=0.2)
    parser.add_argument("--report", default=None)
    parser.add_argument("--quiet", action="store_true")
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_arg_parser().parse_args(argv)
    report = train_pipeline(
        data_path=args.data,
        out_path=args.out,
        epochs=args.epochs,
        hidden=args.hidden,
        lr=args.lr,
        seed=args.seed,
        val_split=args.val_split,
        report_path=args.report,
        verbose=not args.quiet,
    )
    final = report["final"]  # type: ignore[index]
    print("Pesos escritos en: %s" % args.out)
    print("Etiquetas: %s" % ", ".join(report["labels"]))  # type: ignore[arg-type]
    if isinstance(final, dict):
        print("train_acc=%.4f val_acc=%s" % (
            final.get("train_accuracy", float("nan")),
            ("%.4f" % final["val_accuracy"]) if "val_accuracy" in final else "n/a",
        ))
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Valida un JSON de pesos contra el contrato de load_classifier_weights()
y, si se pasa un CSV, hace forward en numpy reportando accuracy.

Uso:
    python verify_weights.py --weights weights.json --data features.csv
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys
from typing import Dict, List, Sequence, Tuple

import numpy as np

FEATURE_COUNT = 8
HEADER: List[str] = ["label"] + ["f%d" % i for i in range(FEATURE_COUNT)]
VALID_ACTIVATIONS = ("linear", "relu", "tanh", "sigmoid", "softmax")
MIN_STD = 1e-4


class ContractError(Exception):
    pass


def _is_num(value: object) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def validate(payload: object) -> List[str]:
    """Devuelve la lista de errores (vacia si el JSON cumple el contrato)."""
    errors: List[str] = []
    if not isinstance(payload, dict):
        return ["La raiz del JSON debe ser un objeto"]

    if "labels" not in payload:
        errors.append("Falta la clave 'labels'")
    elif not isinstance(payload["labels"], list) or not payload["labels"]:
        errors.append("'labels' debe ser un Array no vacio")
    elif any(not isinstance(l, str) for l in payload["labels"]):
        errors.append("'labels' debe contener solo Strings")

    for key in ("mean", "std"):
        if key not in payload:
            errors.append("Falta la clave '%s'" % key)
            continue
        vec = payload[key]
        if not isinstance(vec, list) or len(vec) != FEATURE_COUNT:
            errors.append("'%s' debe ser un Array de %d floats" % (key, FEATURE_COUNT))
        elif any(not _is_num(v) for v in vec):
            errors.append("'%s' debe contener solo numeros" % key)

    layers = payload.get("layers")
    if not isinstance(layers, list) or not layers:
        errors.append("'layers' debe ser un Array no vacio")
        return errors

    prev_out = FEATURE_COUNT
    for idx, layer in enumerate(layers):
        tag = "layers[%d]" % idx
        if not isinstance(layer, dict):
            errors.append("%s debe ser un objeto" % tag)
            return errors
        weights = layer.get("weights")
        if not isinstance(weights, list) or not weights:
            errors.append("%s.weights debe ser un Array no vacio" % tag)
            return errors
        if not all(isinstance(row, list) and row for row in weights):
            errors.append("%s.weights debe ser un Array de Arrays (out_dim x in_dim)" % tag)
            return errors
        in_dim = len(weights[0])
        if in_dim != prev_out:
            errors.append(
                "%s: in_dim=%d no encadena con la dimension previa %d" % (tag, in_dim, prev_out)
            )
        for r, row in enumerate(weights):
            if len(row) != in_dim:
                errors.append("%s.weights[%d] tiene %d elementos, se esperaban %d" % (tag, r, len(row), in_dim))
            if any(not _is_num(v) for v in row):
                errors.append("%s.weights[%d] contiene valores no numericos" % (tag, r))
                break
        out_dim = len(weights)
        bias = layer.get("bias")
        if bias is None:
            errors.append("%s.bias falta" % tag)
        elif not isinstance(bias, list) or len(bias) != out_dim:
            errors.append("%s.bias debe tener %d elementos" % (tag, out_dim))
        elif any(not _is_num(v) for v in bias):
            errors.append("%s.bias contiene valores no numericos" % tag)

        activation = layer.get("activation", "linear")
        if not isinstance(activation, str) or activation.strip().lower() not in VALID_ACTIVATIONS:
            errors.append("%s.activation invalida: %r" % (tag, activation))
        prev_out = out_dim

    labels = payload.get("labels")
    if isinstance(labels, list) and prev_out > 1 and len(labels) < prev_out:
        errors.append("labels (%d) < out_dim de la ultima capa (%d)" % (len(labels), prev_out))
    return errors


def activate(z: np.ndarray, activation: str) -> np.ndarray:
    activation = activation.strip().lower()
    if activation in ("linear", "none"):
        return z
    if activation == "relu":
        return np.maximum(z, 0.0)
    if activation == "tanh":
        return np.tanh(z)
    if activation == "sigmoid":
        return 1.0 / (1.0 + np.exp(-np.clip(z, -30.0, 30.0)))
    if activation == "softmax":
        shifted = z - np.max(z, axis=1, keepdims=True)
        exps = np.exp(np.clip(shifted, -30.0, 0.0))
        return exps / np.sum(exps, axis=1, keepdims=True)
    raise ContractError("Activacion desconocida: %s" % activation)


def forward(payload: Dict[str, object], x_raw: np.ndarray) -> np.ndarray:
    mean = np.asarray(payload["mean"], dtype=np.float64)  # type: ignore[arg-type]
    std = np.asarray(payload["std"], dtype=np.float64)  # type: ignore[arg-type]
    std = np.where(std < MIN_STD, 1.0, std)
    h = (x_raw - mean) / std
    layers: List[Dict[str, object]] = payload["layers"]  # type: ignore[assignment]
    for layer in layers:
        w = np.asarray(layer["weights"], dtype=np.float64)
        b = np.asarray(layer.get("bias", [0.0] * w.shape[0]), dtype=np.float64)
        z = h @ w.T + b
        h = activate(z, str(layer.get("activation", "linear")))
    return h


def load_csv(path: str) -> Tuple[np.ndarray, List[str]]:
    with open(path, "r", encoding="utf-8") as fh:
        lines = [ln.strip() for ln in fh if ln.strip()]
    if not lines:
        raise ContractError("CSV vacio: %s" % path)
    header = [c.strip() for c in lines[0].split(",")]
    if header != HEADER:
        raise ContractError("Cabecera CSV invalida: %s" % ",".join(header))
    rows: List[List[float]] = []
    labels: List[str] = []
    for line in lines[1:]:
        parts = [p.strip() for p in line.split(",")]
        rows.append([float(v) for v in parts[1:]])
        labels.append(parts[0])
    return np.asarray(rows, dtype=np.float64), labels


def evaluate(weights_path: str, data_path: str | None) -> Dict[str, object]:
    with open(weights_path, "r", encoding="utf-8") as fh:
        payload = json.load(fh)
    errors = validate(payload)
    result: Dict[str, object] = {"weights": weights_path, "valid": not errors, "errors": errors}
    if errors or not data_path:
        return result

    x, labels = load_csv(data_path)
    scores = forward(payload, x)
    names = [str(l) for l in payload["labels"]]  # type: ignore[index]
    pred_idx = np.argmax(scores, axis=1)
    preds = [names[i] if i < len(names) else "class_%d" % i for i in pred_idx]
    correct = sum(1 for p, t in zip(preds, labels) if p == t)
    result.update(
        {
            "data": data_path,
            "samples": int(x.shape[0]),
            "correct": int(correct),
            "accuracy": float(correct / max(1, x.shape[0])),
            "labels": names,
        }
    )
    return result


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Verifica pesos del clasificador de microgestos")
    parser.add_argument("--weights", required=True)
    parser.add_argument("--data", default=None)
    parser.add_argument("--report", default=None)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_arg_parser().parse_args(argv)
    result = evaluate(args.weights, args.data)
    if args.report:
        directory = os.path.dirname(os.path.abspath(args.report))
        if directory:
            os.makedirs(directory, exist_ok=True)
        with open(args.report, "w", encoding="utf-8") as fh:
            json.dump(result, fh, indent=2)

    if not result["valid"]:
        print("JSON INVALIDO (%s):" % args.weights)
        for err in result["errors"]:  # type: ignore[union-attr]
            print("  - %s" % err)
        return 1
    print("JSON valido: %s" % args.weights)
    if "accuracy" in result:
        print("Accuracy sobre %d muestras: %.4f" % (result["samples"], result["accuracy"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())

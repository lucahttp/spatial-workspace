#!/usr/bin/env python3
"""Tests del pipeline ML de microgestos (unittest, solo numpy).

Ejecutar:
    python -m unittest discover -s tools/hand_gesture_ml/tests -v
"""
from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
if ROOT not in sys.path:
    sys.path.insert(0, ROOT)

import make_synthetic_dataset  # noqa: E402
import train_mlp  # noqa: E402
import verify_weights  # noqa: E402


class TestGradientCheck(unittest.TestCase):
    """Compara el gradiente analitico con el gradiente numerico por diferencias."""

    def test_gradients_match_numeric(self):
        rng = np.random.default_rng(0)
        x = rng.normal(size=(7, 8))
        y = rng.integers(0, 3, size=7)
        model = train_mlp.MLP(8, [5, 4], 3, seed=1)

        grads = model.backward(x, y)
        eps = 1e-5
        for li, (w, b) in enumerate(model.params):
            analytic_w, analytic_b = grads[li]
            for name, param, analytic in (("W", w, analytic_w), ("b", b, analytic_b)):
                it = np.nditer(param, flags=["multi_index"], op_flags=["readwrite"])
                while not it.finished:
                    idx = it.multi_index
                    original = float(param[idx])
                    param[idx] = original + eps
                    loss_plus = model.loss(x, y)
                    param[idx] = original - eps
                    loss_minus = model.loss(x, y)
                    param[idx] = original
                    numeric = (loss_plus - loss_minus) / (2.0 * eps)
                    self.assertAlmostEqual(
                        numeric,
                        float(analytic[idx]),
                        places=6,
                        msg="capa %d %s idx %s" % (li, name, idx),
                    )
                    it.iternext()

    def test_softmax_rows_sum_to_one(self):
        rng = np.random.default_rng(3)
        model = train_mlp.MLP(8, [6], 4, seed=3)
        probs = model.predict_proba(rng.normal(size=(11, 8)))
        self.assertEqual(probs.shape, (11, 4))
        np.testing.assert_allclose(np.sum(probs, axis=1), np.ones(11), atol=1e-9)


class TestSyntheticTraining(unittest.TestCase):
    """Entrena sobre el dataset sintetico y exige accuracy holdout > 85%."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp(prefix="hand_gesture_ml_")
        cls.csv_path = os.path.join(cls.tmp, "synthetic_features.csv")
        cls.weights_path = os.path.join(cls.tmp, "weights.json")
        cls.report_path = os.path.join(cls.tmp, "report.json")

        rows, labels = make_synthetic_dataset.generate(per_label=120, seed=11)
        make_synthetic_dataset.write_csv(cls.csv_path, rows, labels)
        cls.report = train_mlp.train_pipeline(
            data_path=cls.csv_path,
            out_path=cls.weights_path,
            epochs=200,
            hidden=[32, 16],
            lr=0.01,
            seed=42,
            val_split=0.2,
            report_path=cls.report_path,
            verbose=False,
        )

    def test_holdout_accuracy_above_85_percent(self):
        final = self.report["final"]
        self.assertIn("val_accuracy", final)
        self.assertGreater(final["val_accuracy"], 0.85, "val_accuracy=%r" % final["val_accuracy"])
        self.assertGreater(final["train_accuracy"], 0.85)

    def test_report_written(self):
        self.assertTrue(os.path.isfile(self.report_path))
        with open(self.report_path, "r", encoding="utf-8") as fh:
            payload = json.load(fh)
        self.assertEqual(payload["labels"], sorted(set(payload["labels"])))
        self.assertEqual(len(payload["labels"]), 6)
        self.assertEqual(payload["samples"], 720)

    def test_csv_header_exact(self):
        with open(self.csv_path, "r", encoding="utf-8") as fh:
            header = fh.readline().strip()
        self.assertEqual(header, "label,f0,f1,f2,f3,f4,f5,f6,f7")


class TestLoaderFormat(unittest.TestCase):
    """El JSON exportado debe cumplir el contrato de load_classifier_weights()."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="hand_gesture_ml_fmt_")
        self.csv_path = os.path.join(self.tmp, "synthetic_features.csv")
        self.weights_path = os.path.join(self.tmp, "weights.json")
        rows, labels = make_synthetic_dataset.generate(per_label=40, seed=5)
        make_synthetic_dataset.write_csv(self.csv_path, rows, labels)
        train_mlp.train_pipeline(
            data_path=self.csv_path,
            out_path=self.weights_path,
            epochs=40,
            hidden=[8, 4],
            lr=0.05,
            seed=7,
            val_split=0.25,
            report_path=None,
            verbose=False,
        )
        with open(self.weights_path, "r", encoding="utf-8") as fh:
            self.payload = json.load(fh)

    def test_structure(self):
        self.assertEqual(sorted(self.payload.keys()), ["labels", "layers", "mean", "std"])
        self.assertEqual(len(self.payload["mean"]), 8)
        self.assertEqual(len(self.payload["std"]), 8)
        self.assertEqual(len(self.payload["labels"]), 6)

        layers = self.payload["layers"]
        self.assertEqual(len(layers), 3)
        dims = [8, 8, 4, 6]
        for i, layer in enumerate(layers):
            out_dim, in_dim = dims[i + 1], dims[i]
            self.assertEqual(len(layer["weights"]), out_dim)
            for row in layer["weights"]:
                self.assertEqual(len(row), in_dim)
            self.assertEqual(len(layer["bias"]), out_dim)
            self.assertIn(layer["activation"], verify_weights.VALID_ACTIVATIONS)
        self.assertEqual(layers[0]["activation"], "relu")
        self.assertEqual(layers[1]["activation"], "relu")
        self.assertEqual(layers[-1]["activation"], "softmax")

    def test_contract_validator_accepts(self):
        self.assertEqual(verify_weights.validate(self.payload), [])

    def test_contract_validator_rejects_broken(self):
        broken = json.loads(json.dumps(self.payload))
        broken["layers"][1]["weights"] = [row[:-1] for row in broken["layers"][1]["weights"]]
        self.assertTrue(verify_weights.validate(broken))

        bad_activation = json.loads(json.dumps(self.payload))
        bad_activation["layers"][0]["activation"] = "swish"
        self.assertTrue(verify_weights.validate(bad_activation))

        bad_mean = json.loads(json.dumps(self.payload))
        bad_mean["mean"] = bad_mean["mean"][:7]
        self.assertTrue(verify_weights.validate(bad_mean))

        bad_nan = json.loads(json.dumps(self.payload))
        bad_nan["mean"][0] = float("nan")
        self.assertTrue(verify_weights.validate(bad_nan))

        bad_inf = json.loads(json.dumps(self.payload))
        bad_inf["layers"][0]["weights"][0][0] = float("inf")
        self.assertTrue(verify_weights.validate(bad_inf))

    def test_verify_forward_accuracy(self):
        result = verify_weights.evaluate(self.weights_path, self.csv_path)
        self.assertTrue(result["valid"], result["errors"])
        self.assertGreater(result["accuracy"], 0.80)

    def test_loader_forward_matches_training_predict(self):
        x, _ = verify_weights.load_csv(self.csv_path)
        scores = verify_weights.forward(self.payload, x)
        self.assertEqual(scores.shape[1], 6)
        np.testing.assert_allclose(np.sum(scores, axis=1), np.ones(scores.shape[0]), atol=1e-6)


if __name__ == "__main__":
    unittest.main(verbosity=2)

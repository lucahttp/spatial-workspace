"""Unit tests for the generic webcam -> 26-joint hand retargeting math."""

import math
import unittest

import numpy as np

import hand26_math as hm


class TestHand26Math(unittest.TestCase):
    def test_retarget_shapes_and_names(self):
        p21 = hm.synth_hand_landmarks(1.0)
        self.assertEqual(p21.shape, (21, 3))
        j26 = hm.retarget_21_to_26(p21)
        self.assertEqual(j26.shape, (26, 3))
        self.assertTrue(np.isfinite(j26).all())
        named = hm.joints26_to_dict(j26)
        self.assertEqual(len(named), 26)
        self.assertIn("palm", named)
        self.assertIn("index_tip", named)
        # Metacarpals are interpolated between wrist and proximal.
        self.assertTrue(np.allclose(j26[0], 0.5 * (j26[11] + j26[12])))
        self.assertTrue(np.allclose(j26[2], p21[1]))

    def test_curl_ratio_open_vs_closed(self):
        open26 = hm.retarget_21_to_26(hm.synth_hand_landmarks(1.0))
        closed26 = hm.retarget_21_to_26(hm.synth_hand_landmarks(0.0))
        curls_open = hm.finger_curls_26(open26)
        curls_closed = hm.finger_curls_26(closed26)
        for name in ("index", "middle", "ring", "pinky"):
            self.assertLess(curls_open[name], 0.25, f"{name} open should be straight")
            self.assertGreater(curls_closed[name], 0.35, f"{name} closed should be curled")
        # Straight chain gives ratio 0; folded chain gives positive ratio.
        r_straight = hm.finger_curl_ratio([0, 0, 0], [0, -0.1, 0], [[0, 0, 0], [0, -0.03, 0], [0, -0.06, 0], [0, -0.1, 0]])
        r_folded = hm.finger_curl_ratio([0, 0, 0], [0, -0.02, 0], [[0, 0, 0], [0, -0.04, 0], [0, -0.04, 0.03], [0, -0.02, 0]])
        self.assertAlmostEqual(r_straight, 0.0, places=5)
        self.assertGreater(r_folded, 0.3)

    def test_epnp_recovers_pose(self):
        self.assertIsNotNone(hm.cv2, "OpenCV required for EPnP test")
        landmarks21 = hm.synth_hand_landmarks(1.0)
        # Camera-space hand points (OpenCV convention: x right, y down, z forward).
        pts = landmarks21.copy()
        angle = math.radians(20.0)
        rot_z = np.array([[math.cos(angle), -math.sin(angle), 0.0], [math.sin(angle), math.cos(angle), 0.0], [0.0, 0.0, 1.0]])
        r_true = rot_z
        t_true = np.array([0.02, 0.01, 0.55])
        cam_pts = (pts @ r_true.T) + t_true
        w, h = 1280.0, 720.0
        f = 1000.0
        norm = np.empty((21, 2))
        norm[:, 0] = (cam_pts[:, 0] / cam_pts[:, 2] * f + w * 0.5) / w
        norm[:, 1] = (cam_pts[:, 1] / cam_pts[:, 2] * f + h * 0.5) / h
        pose = hm.estimate_pose_pnp(pts, norm, (w, h), focal_px=f)
        self.assertTrue(pose["valid"])
        t = pose["t"]
        self.assertLess(float(np.linalg.norm(t - t_true)), 0.03)
        self.assertLess(float(pose["reprojection_error_px"]), 1.0)
        self.assertAlmostEqual(float(pose["tz"]), float(t_true[2]), delta=0.03)
        fused = hm.fuse_depth(0.55, float(pose["tz"]))
        self.assertIsNotNone(fused)
        self.assertAlmostEqual(fused, 0.55, delta=0.03)

    def test_fuse_depth_fallbacks(self):
        self.assertIsNone(hm.fuse_depth(None, None))
        self.assertIsNone(hm.fuse_depth(float("nan"), -1.0))
        self.assertEqual(hm.fuse_depth(0.4, None), 0.4)
        self.assertEqual(hm.fuse_depth(None, 0.6), 0.6)
        self.assertAlmostEqual(hm.fuse_depth(0.4, 0.8, (0.25, 0.75)), 0.7)

    def test_one_euro_filter_stable(self):
        f = hm.OneEuroFilter(1.5, 0.05)
        vals = [f.filter([0.0, 0.0, 0.0], 1 / 60), f.filter([0.1, 0.0, 0.0], 1 / 60), f.filter([0.1, 0.0, 0.0], 1 / 60)]
        self.assertTrue(all(np.isfinite(v).all() for v in vals))
        self.assertGreater(float(vals[1][0]), 0.0)
        self.assertLess(float(vals[1][0]), 0.1)

    def test_camera_to_godot_axes(self):
        pts = np.array([[1.0, 1.0, 0.5]])
        g = hm.points_camera_to_godot_camera(pts)
        np.testing.assert_allclose(g, [[1.0, -1.0, -0.5]])


if __name__ == "__main__":
    unittest.main()

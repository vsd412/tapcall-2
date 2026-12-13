"""Local tests for causal sampling, shadow isolation and grouped model selection."""
import json
import math
import random
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from build_standalone import build
from fall_logic import PoseFallDetector
from sim_test import skeleton
from temporal_pose import (CHANNELS, HIDDEN, STEPS, THRESHOLD, Evidence, PoseWindow,
                           ShadowMonitor, mlp_score, observations)


def constant_weights():
    return [[[0.0]*(CHANNELS*STEPS) for _ in range(HIDDEN)],
            [0.0]*HIDDEN, [0.0]*HIDDEN, 4.0]


def sample(track=1):
    return dict(track_id=track, torso_deg=72, aspect_ratio=1.4, drop_dist=0.55,
                drop_vel=1.1, H_ref=100)


class TemporalTests(unittest.TestCase):
    def test_window_uses_latest_pose_per_bin_and_masks_gaps(self):
        window = PoseWindow()
        self.assertIsNone(window.observe(0, (0, 0), sample()))
        window.observe(80, (10, 10), sample())
        x = window.observe(410, (30, 40), sample())
        self.assertEqual(len(x), CHANNELS*STEPS)
        self.assertEqual(x[7::CHANNELS], [0, 0, 0, 0, 0, 1, 0, 1])
        self.assertEqual(x[-24:-22], [0.2, 0.3])
        self.assertIsNone(window.observe(961, (0, 0), sample()))

    def test_no_cross_person_history(self):
        windows = {}
        a, b = [SimpleNamespace(id=i, center=(1, 1)) for i in (1, 2)]
        list(observations(windows, [a], [sample()], 0))
        self.assertEqual(list(observations(windows, [b], [sample(2)], 300)), [(2, None)])
        self.assertEqual(list(windows), [2])

    def test_evidence_needs_prior_tilt_and_two_recent_observations(self):
        gate = Evidence()
        x = [0.0]*(STEPS*CHANNELS)
        x[-6:-2] = [0.7, 0.7, 0.5, 0.9]
        self.assertFalse(gate.update(0, x, 1))
        self.assertFalse(gate.update(50, x, 1))
        x[-14] = 0.6
        self.assertFalse(gate.update(100, x, 1))
        self.assertFalse(gate.update(451, x, 1))
        self.assertFalse(gate.update(500, x, 0.1))
        self.assertFalse(gate.update(550, x, THRESHOLD))
        self.assertTrue(gate.update(600, x, THRESHOLD))
        self.assertFalse(gate.update(650, None, 1))

    def test_embedded_forward_pass(self):
        weights = constant_weights()
        weights[0][0][0] = 2.0
        weights[0][1][0] = -1.0
        weights[2][:2] = [-1.0, 3.0]
        self.assertAlmostEqual(mlp_score(weights, [1.0]*64), 1/(1+math.exp(-2)))

    def test_review_cannot_enqueue_an_alert_on_quick_recovery(self):
        detector = PoseFallDetector()
        shadow = ShadowMonitor(constant_weights())
        rng = random.Random(42)
        for i in range(90):
            t = i/15
            frame = detector.update([skeleton('fall_then_quick_recovery', t, 230, rng)], t)
            shadow.update(detector.tracks, frame['tracks'], round(1000*t))
            self.assertIsNone(frame['triggered_event'])
            self.assertFalse(detector.pending)
        self.assertGreaterEqual(shadow.last_hit, 0)
        self.assertEqual(frame['status'], 'UPRIGHT')

    def test_shadow_build_is_test_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            params = root/'weights.json'
            model = dict(threshold=THRESHOLD, weights=constant_weights())
            params.write_text(json.dumps(model))
            with self.assertRaises(ValueError):
                build(shadow_weights=params)
            target = build(root, params)
            source = target.read_text()
            self.assertIn('TEST_ONLY = True', source)
            self.assertIn('main(ShadowMonitor(SHADOW_WEIGHTS))', source)
            self.assertIn('if not TEST_ONLY:', source)
            compile(source, str(target), 'exec')
            self.assertNotIn('SHADOW_WEIGHTS', build(root).read_text())
            model['weights'][1][0] = float('nan')
            params.write_text(json.dumps(model))
            with self.assertRaises(ValueError):
                build(root, params)


if __name__ == '__main__':
    unittest.main()

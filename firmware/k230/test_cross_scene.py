"""Paired comparison, causal posture evidence and non-alerting exports."""
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest

from build_cross_scene import desktop
from build_rgb_replay import write_replay
from cross_scene import ACTIVITIES, external_entries, remux
from landing_eval import evaluate
from pose_scale_eval import paired
from relative_review import RelativeReview
from temporal_pose import THRESHOLD
from test_temporal import constant_weights


BLANK = bytes(768)
CHANGE = bytes(100 if 11 <= i//32 <= 14 and 11 <= i%32 <= 20 else 0 for i in range(768))


class RelativeTests(unittest.TestCase):
    def setUp(self):
        self.review = RelativeReview()

    def frame(self, t, pose='flat', grid=CHANGE, ident=1, y=240):
        if pose == 'empty':
            return self.review.update(t, [], [], grid)
        if pose == 'crowd':
            return self.review.update(t, [], [{}, {}], grid)
        high = pose == 'upright'
        points = [(320, 115), (320, 315)] if high else [(280, y-20), (360, y+25)]
        track = SimpleNamespace(id=ident, center=(320, 180 if high else y), height=200,
                                history=[(t, 0, 0, points)])
        row = dict(track_id=ident, torso_deg=5 if high else 76,
                   aspect_ratio=0.3 if high else 2, drop_vel=1)
        return self.review.update(t, [track], [row], grid)

    def turn(self, grid=CHANGE):
        for t in range(0, 301, 100):
            self.assertIsNone(self.frame(t, 'upright', BLANK))
        self.assertIsNone(self.frame(400, grid=grid))
        self.assertIsNone(self.frame(500, grid=grid))

    def test_below_old_pixel_gate_and_only_one_pulse(self):
        for pose, expected in (('flat', 'FLAT'), ('empty', 'LOST')):
            with self.subTest(pose=pose):
                self.review = RelativeReview()
                self.turn()
                for t in (600, 700):
                    self.assertIsNone(self.frame(t, pose))
                self.assertEqual(self.frame(800, pose), expected)
                for t in range(900, 3100, 100):
                    self.assertIsNone(self.frame(t, pose))

    def test_interruptions_reset_earlier_motion(self):
        for interruption in [(600, 'upright', BLANK), (600, 'crowd'),
                             (600, 'flat', CHANGE, 2), (751, 'empty'),
                             (600, 'flat', bytes([250])*768)]:
            with self.subTest(interruption=interruption[:2]):
                self.review = RelativeReview()
                self.turn()
                self.assertIsNone(self.frame(*interruption))
                self.assertIsNone(self.review.pending)
                for t in range(800, 1600, 100):
                    self.assertIsNone(self.frame(t))

    def test_sustained_pose_without_motion_and_single_pose_loss_do_not_confirm(self):
        self.turn(BLANK)
        for t in range(600, 1700, 100):
            self.assertIsNone(self.frame(t, grid=BLANK))
        self.review = RelativeReview()
        for t in range(0, 301, 100):
            self.frame(t, 'upright', BLANK)
        self.frame(400)
        for t in range(500, 1800, 100):
            self.assertIsNone(self.frame(t, 'empty'))

    def test_shape_clock_and_history_limits(self):
        for t in range(0, 4000, 10):
            self.frame(t, 'upright', BLANK)
        self.assertLessEqual(len(self.review.upright), 56)
        self.assertLessEqual(len(self.review.grids), 17)
        with self.assertRaises(ValueError):
            self.frame(3990)
        with self.assertRaises(ValueError):
            self.frame(4000, grid=b'')


class PairTests(unittest.TestCase):
    def test_input_size_comparison_checks_source_index_and_clock(self):
        original = [[0, 0, []], [1, 50, []]]
        high = [[0, 0, BLANK.hex(), []], [1, 50, BLANK.hex(), []]]
        result = paired(original, high, constant_weights())
        self.assertEqual(result['frames'], 2)
        self.assertEqual(result['tracked_320'], result['tracked_640'])
        for wrong in ([1, 55], [2, 50]):
            high[1][:2] = wrong
            with self.assertRaises(ValueError):
                paired(original, high, constant_weights())

    def test_pair_does_not_relabel_baseline(self):
        frames = [(0, [], BLANK), (150, [], BLANK)]
        hits = SimpleNamespace(update=lambda *args: 'FLAT')
        baseline = evaluate(frames, constant_weights())
        paired = evaluate(frames, constant_weights(), hits)
        self.assertEqual({k: paired[k] for k in baseline}, baseline)
        self.assertIsNone(paired['combined_ms'])
        self.assertEqual(paired['trial_ms'], 0)

    def test_external_requires_every_subject_and_activity(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'clips').mkdir()
            with self.assertRaises(FileNotFoundError):
                list(external_entries(root))
            with self.assertRaises(ValueError):
                remux(root, root/'new')
            for subject in range(1, 11):
                for action in ACTIVITIES:
                    (root/'clips'/(action+'S%d.mp4' % subject)).touch()
            clips = list(external_entries(root))
            self.assertEqual(len({e.key for e in clips}), 100)
            self.assertEqual(sum(e.fall for e in clips), 50)

    def test_comparison_script_and_board_test_are_distinct(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            model = root/'weights.json'
            model.write_text(json.dumps(dict(weights=constant_weights(), threshold=THRESHOLD)))
            script = desktop(model)
            scope = {}
            exec(script, scope)
            self.assertFalse(scope['detect'](0, [], BLANK))
            board = root/'test.py'
            with self.assertRaises(ValueError):
                write_replay(board, model, 'test', [], relative=True)
            write_replay(board, model, 'test', [], relative=True, landing=True)
            text = board.read_text()
            self.assertIn('LandingEvidence(), RelativeReview()', text)
            self.assertIn('TEST_ONLY = True', text)
            self.assertIn('UART OFF', text)
            for token in ('uart.send', 'YbUart', 'pl.get_frame(', 'from motion_review import'):
                self.assertNotIn(token, text)
                self.assertNotIn(token, script)

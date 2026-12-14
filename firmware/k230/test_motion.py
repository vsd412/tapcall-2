"""Exercise motion evidence, interruptions, scoring and UART isolation."""
import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from build_rgb_replay import build_rgb
from build_standalone import build
from motion_eval import outcome
from motion_review import MotionReview, motion_stats
from temporal_pose import THRESHOLD
from test_temporal import constant_weights


def stripe(base, row, start, count):
    grid = bytearray(base)
    offset = 32*row + start
    grid[offset:offset+count] = bytes([80])*count
    return bytes(grid)


BLANK = bytes(768)
MID = stripe(BLANK, 14, 8, 16)
LOW = stripe(MID, 21, 6, 20)


class MotionTests(unittest.TestCase):
    def setUp(self):
        self.review = MotionReview()

    def frame(self, t, grid, y=None, ident=1, hit=False, speed=0.9, x=320):
        tracks, rows = [], []
        if y is not None:
            tracks.append(SimpleNamespace(center=(x, y), id=ident, height=200,
                                           history=[(t/1000, y, 0, [(x, y-90), (x, y+90)])]))
            rows.append(dict(track_id=ident, state='UPRIGHT' if y < 280 else 'BENDING_OR_LOW',
                             drop_vel=speed, drop_dist=0.36, aspect_ratio=0.3, torso_deg=0))
        return self.review.update(t, tracks, rows, grid, hit)

    def descend(self, **options):
        self.assertIsNone(self.frame(0, BLANK, 250))
        self.assertIsNone(self.frame(150, MID, 275))
        self.assertIsNone(self.frame(300, MID, 340, **options))

    def test_descent_then_pose_loss_requires_braking_and_signals_once(self):
        self.descend()
        self.assertIsNone(self.frame(450, LOW))
        self.assertIsNone(self.frame(490, LOW))
        self.assertEqual(self.frame(600, LOW), 'EDGE')
        self.assertIsNone(self.frame(750, LOW))
        self.assertEqual(self.review.last_hit, 600)

    def test_pose_loss_alone_is_insufficient(self):
        self.descend()
        for t in range(450, 1200, 150):
            self.assertIsNone(self.frame(t, MID))

    def test_interior_loss_needs_sustained_local_image_change(self):
        interior = stripe(BLANK, 17, 6, 20)
        for change in (BLANK, interior):
            self.review = MotionReview()
            self.frame(0, BLANK, 210)
            self.frame(150, BLANK, 240)
            self.frame(300, BLANK, 330)
            for t in (450, 600, 750):
                self.assertIsNone(self.frame(t, change))
            self.assertEqual(self.frame(900, change), 'LOSS' if change == interior else None)
            self.assertIsNone(self.frame(980, change))

    def test_low_posture_needs_motion_and_cancels_on_recovery(self):
        for supported, recovery in ((True, False), (False, False), (True, True)):
            self.review = MotionReview()
            self.frame(0, BLANK, 240)
            grid = stripe(BLANK, 16, 4, 24) if supported else BLANK
            track = SimpleNamespace(id=1, height=200, center=(320, 330),
                                    history=[(0, 330, 75, [(260, 290), (380, 370)])])
            row = dict(track_id=1, state='LYING_SLOW', drop_vel=0.7,
                       drop_dist=0.4, torso_deg=75, aspect_ratio=1.5)
            for t in (150, 220, 290):
                self.assertIsNone(self.review.update(t, [track], [row], grid, False))
            self.assertIsNone(self.frame(440, grid, 240 if recovery else None))
            self.assertIsNone(self.frame(590, grid))
            expected = 'LOW' if supported and not recovery else None
            self.assertEqual(self.frame(740, grid), expected)
            self.assertIsNone(self.frame(900, grid))

    def test_motion_alone_or_slow_or_switched_track_is_insufficient(self):
        for options in (None, dict(speed=0.1), dict(ident=2)):
            with self.subTest(options=options):
                self.review = MotionReview()
                if options:
                    self.descend(**options)
                else:
                    for t, grid in ((0, BLANK), (150, MID), (300, MID)):
                        self.assertIsNone(self.frame(t, grid))
                self.assertIsNone(self.frame(450, LOW))
                self.assertIsNone(self.frame(600, LOW))

    def test_unrelated_motion_at_other_side_of_frame_is_ignored(self):
        self.descend()
        other = stripe(MID, 21, 0, 12)
        self.assertIsNone(self.frame(450, other))
        self.assertIsNone(self.frame(600, other))

    def test_scene_change_clears_evidence_and_preserves_time_check(self):
        self.descend()
        self.assertIsNone(self.frame(450, LOW))
        flash = bytes([255])*768
        self.assertIsNone(motion_stats(LOW, flash))
        self.assertIsNone(self.frame(600, flash))
        self.assertIsNone(self.review.anchor)
        with self.assertRaises(ValueError):
            self.frame(600, flash)
        with self.assertRaises(ValueError):
            self.frame(700, bytes(767))

    def test_gap_and_recovery_cancel_edge_evidence(self):
        self.descend()
        self.assertIsNone(self.frame(450, LOW))
        self.assertIsNone(self.frame(701, LOW))
        self.assertIsNone(self.review.anchor)
        self.review = MotionReview()
        self.descend()
        self.assertIsNone(self.frame(450, LOW, 250))
        self.assertIsNone(self.frame(600, LOW))
        self.assertIsNone(self.review.anchor)

    def test_multiple_people_preserves_per_person_model_only(self):
        self.descend()
        self.assertEqual(self.review.update(400, [], [{}, {}], MID, True), 'POSE')
        self.assertIsNone(self.frame(450, LOW))
        self.assertIsNone(self.frame(600, LOW))
        self.assertIsNone(self.review.anchor)

    def test_low_pose_needs_local_support(self):
        self.assertIsNone(self.frame(0, BLANK, 380, hit=True))
        self.assertIsNone(self.frame(150, MID, 380, hit=True))
        self.assertEqual(self.frame(300, stripe(MID, 20, 0, 32), 380, hit=True), 'POSE')
        self.assertEqual(self.frame(450, LOW, 300, hit=True), 'POSE')

    def test_scoring_excludes_early_reviews_and_counts_zero_timestamp(self):
        self.assertEqual(outcome(0, 1), 'early')
        self.assertEqual(outcome(0, 0), 'tp')
        self.assertEqual(outcome(None, 0), 'fn')
        self.assertEqual(outcome(0, None), 'fp')
        self.assertEqual(outcome(None, None), 'tn')

    def test_build_is_opt_in_and_needs_uart_disabled(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            params = root/'weights.json'
            params.write_text(json.dumps(dict(threshold=THRESHOLD, weights=constant_weights())))
            with self.assertRaises(ValueError):
                build(root, motion=True)
            with self.assertRaises(ValueError):
                build(shadow_weights=params, motion=True)
            script = build(root, params, motion=True)
            self.assertEqual(script.name, 'k230_motion_test.py')
            text = script.read_text()
            self.assertIn('TEST_ONLY = True', text)
            self.assertIn('main(ShadowMonitor(SHADOW_WEIGHTS), MotionReview())', text)
            self.assertIn('if shadow is not None and not TEST_ONLY:', text)
            self.assertNotIn('class MotionReview', build(root, params).read_text())
            compile(text, str(script), 'exec')

    def test_board_replay_has_no_live_or_uart_loop(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            params = root/'weights.json'
            params.write_text(json.dumps(dict(threshold=THRESHOLD, weights=constant_weights())))
            cache = root/'fall-01.json'
            cache.write_text(json.dumps(dict(times_ms=[0, 33])))
            with patch('build_rgb_replay.encode_frames', return_value=[(0, b'digest', [b'frame'])]):
                script = build_rgb(root, params, root, root, 'fall-01', 0, None, 2)
            source = script.read_text()
            self.assertIn('parse_people(app.run(frame))', source)
            self.assertIn('hashlib.sha256', source)
            self.assertIn('TEST_ONLY = True', source)
            self.assertNotIn('YbUart', source)
            self.assertNotIn('pl.get_frame()', source)
            self.assertFalse((root/'k230_motion_test.py').exists())
            for start, stop, stride in [(1, 1, 1), (0, 3, 1), (0, 1, 0)]:
                with self.assertRaises(ValueError):
                    build_rgb(root, params, root, root, 'fall-01', start, stop, stride)
            cache.write_text(json.dumps(dict(times_ms=[0, 0])))
            with self.assertRaises(ValueError):
                build_rgb(root, params, root, root, 'fall-01', 0, None, 1)


if __name__ == '__main__':
    unittest.main()

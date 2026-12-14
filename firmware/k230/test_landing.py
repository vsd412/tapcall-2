"""Cover the experimental landing check, paired scoring and replay isolation."""
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from build_rgb_replay import write_replay
from build_standalone import render as render_camera
from landing_eval import compare, evaluate, landing_time, score
from landing_evidence import LandingEvidence
from landing_report import render
from temporal_pose import THRESHOLD
from test_temporal import constant_weights


BLANK = bytes(768)
LOW = bytes(100 if 18 <= i//32 <= 20 and 10 <= i%32 <= 21 else 0 for i in range(768))


class LandingTests(unittest.TestCase):
    def setUp(self):
        self.check = LandingEvidence()

    def frame(self, t, pose='low', grid=LOW, review=None, ident=1):
        if pose == 'absent':
            return self.check.update(t, [], [], grid, review)
        if pose == 'multiple':
            return self.check.update(t, [], [{}, {}], grid, review)
        high = pose == 'tall'
        track = SimpleNamespace(id=ident, center=(320, 315 if high else 380), height=200,
                                history=[(t, 0, 0, [(320, 215), (320, 415)] if high
                                          else [(320, 360), (320, 400)])])
        row = dict(track_id=ident, torso_deg=0 if high else 80, aspect_ratio=0.4 if high else 2,
                   drop_vel=1 if pose == 'drop' else 0)
        return self.check.update(t, [track], [row], grid, review)

    def descend(self):
        for t in (0, 100, 200):
            self.assertIsNone(self.frame(t, 'tall', BLANK))
        self.assertIsNone(self.frame(400, 'drop'))

    def test_visible_and_lost_pose_need_time_then_emit_once(self):
        for pose, source, kind in [('low', 'LOW', 'BODY'), ('absent', 'EDGE', 'OCCLUDED')]:
            with self.subTest(pose=pose):
                self.check = LandingEvidence()
                self.descend()
                self.assertIsNone(self.frame(500, pose, review=source))
                for t in (600, 700):
                    self.assertIsNone(self.frame(t, pose))
                self.assertEqual(self.frame(800, pose), (kind, source, 1, 400))
                self.assertIsNone(self.frame(900, pose, review=source))

    def test_edge_retains_low_pose_after_pixel_window_but_expires(self):
        for signal, delay, expected in [('EDGE', 500, True), ('EDGE', 800, False),
                                        ('POSE', 500, False)]:
            with self.subTest(signal=signal, delay=delay):
                self.check = LandingEvidence()
                self.descend()
                for t in range(500, 400+delay, 100):
                    self.assertIsNone(self.frame(t, 'absent'))
                result = self.frame(400+delay, 'absent', review=signal)
                self.assertEqual(result, ('OCCLUDED', signal, 1, delay) if expected else None)

    def test_no_review_or_no_lower_pixels(self):
        self.descend()
        for t in range(500, 2200, 100):
            self.assertIsNone(self.frame(t))
        self.assertIsNone(self.frame(2200, review='POSE'))
        self.check = LandingEvidence()
        self.descend()
        for t in range(500, 1200, 100):
            self.assertIsNone(self.frame(t, 'absent', BLANK, 'EDGE'))

    def test_no_prior_standing_or_no_rapid_drop(self):
        for t in range(0, 1100, 100):
            self.assertIsNone(self.frame(t, 'drop', review='POSE'))
        self.check = LandingEvidence()
        for t in range(0, 400, 100):
            self.frame(t, 'tall', BLANK)
        for t in range(400, 1200, 100):
            self.assertIsNone(self.frame(t, review='LOW'))

    def test_recovery_cut_gap_track_change_and_crowd_invalidate_pending(self):
        for interrupted in [(600, 'tall', BLANK), (600, 'low', bytes([255])*768),
                            (751, 'absent'), (600, 'low', LOW, 'POSE', 2), (600, 'multiple')]:
            with self.subTest(reason=str(interrupted[:2])):
                self.check = LandingEvidence()
                self.descend()
                self.frame(500, review='POSE')
                self.assertIsNone(self.frame(*interrupted))
                self.assertIsNone(self.check.pending)
                for t in range(800, 1500, 100):
                    self.assertIsNone(self.frame(t, review='LOW'))

    def test_time_and_resolution_are_checked_even_during_block(self):
        self.frame(100, 'multiple')
        for t, grid in [(100, LOW), (99, LOW), (150, bytes(767))]:
            with self.assertRaises(ValueError):
                self.frame(t, grid=grid)


class ComparisonTests(unittest.TestCase):
    def test_html_uses_only_known_local_videos_and_escapes_data(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            (home/'clips').mkdir()
            (home/'clips/fall-01-cam0.mp4').touch()
            table, html = home/'scores.csv', home/'report.html'
            table.write_text('clip,source\nfall-01,</script><script>bad()\n')
            render(home, table, html)
            page = html.read_text()
            self.assertIn('clips/fall-01-cam0.mp4', page)
            self.assertNotIn('</script><script>bad()', page)
            self.assertNotIn('REPORT_DATA', page)
            with self.assertRaises(FileExistsError):
                render(home, table, html)
            table.write_text('clip,source\nmissing,URFD\n')
            with self.assertRaises(ValueError):
                render(home, table, home/'other.html')

    def test_only_first_event_receives_credit(self):
        result = dict(rule_ms=300, extra_ms=0, combined_ms=0)
        self.assertEqual(score(result, True, 150), dict(rule='tp', extra='early', combined='early'))
        self.assertEqual(score(result, True, None)['combined'], 'tp')
        self.assertEqual(score(result, False, None)['combined'], 'fp')
        blank = evaluate([(0, [], BLANK), (100, [], BLANK)], constant_weights())
        self.assertEqual(score(blank, True, 0)['combined'], 'fn')
        self.assertEqual(score(blank, False, None)['combined'], 'tn')
        with self.assertRaises(ValueError):
            evaluate([], constant_weights())

    def test_landing_uses_source_clock_before_subsampling(self):
        with tempfile.TemporaryDirectory() as tmp:
            item = SimpleNamespace(key='fall-01', fall=True, source='URFD', path=Path(tmp)/'clip.mp4')
            (Path(tmp)/'fall-01-data.csv').write_text('1,0\n2,34\n3,68\n')
            labels = {item.key: {'1': 1}}
            self.assertEqual(landing_time(item, labels, True), 34)
            with self.assertRaises(ValueError):
                landing_time(item, labels, False)

    def test_missing_temporal_model_is_rejected(self):
        with patch('landing_eval.Engine') as engine:
            engine.return_value.weights = None
            with self.assertRaises(ValueError):
                list(compare(Path('.')))

    def test_live_landing_build_excludes_uart_and_requires_test_dir(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            params = root/'params.json'
            params.write_text(json.dumps(dict(weights=constant_weights(), threshold=THRESHOLD)))
            with self.assertRaises(ValueError):
                render_camera(shadow_weights=params, landing=True)
            with self.assertRaises(ValueError):
                render_camera(root, landing=True)
            target, source = render_camera(root, params, landing=True)
            self.assertEqual(target.name, 'k230_landing_test.py')
            compile(source, str(target), 'exec')
            for text in ('TEST_ONLY = True', 'MotionReview(), LandingEvidence())',
                         'pl.get_frame()', 'Landing test. UART OFF', '>= 300000'):
                self.assertIn(text, source)
            for text in ('YbUart', 'uart.send', 'from motion_review import'):
                self.assertNotIn(text, source)
            normal, source = render_camera()
            self.assertEqual(normal.read_text(), source)
            self.assertNotIn('LandingEvidence()', source)

    def test_landing_requires_opt_in_and_cannot_send(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            params = root/'params.json'
            params.write_text(json.dumps(dict(weights=constant_weights(), threshold=THRESHOLD)))
            for enabled in (True, False):
                output = write_replay(root/'test.py', params, 'sample', [], landing=enabled)
                source = output.read_text()
                self.assertEqual('class LandingEvidence' in source, enabled)
                self.assertEqual('], LandingEvidence())' in source, enabled)
                self.assertIn('TEST_ONLY = True', source)
                self.assertIn('def motion_stats(', source)
                for token in ('from motion_review import', 'YbUart', 'uart.send', 'pl.get_frame('):
                    self.assertNotIn(token, source)
            for name in ('main.py', 'boot.py'):
                with self.assertRaises(ValueError):
                    write_replay(root/name, params, 'sample', [], landing=True)


if __name__ == '__main__':
    unittest.main()

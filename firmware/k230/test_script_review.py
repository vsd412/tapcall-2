"""Verify the script boundary and keep comparisons separate from built-in events."""
import csv
from pathlib import Path
import sys
import tempfile
import unittest

from script_review import Script
from video_review import analyze


class Input:
    params = weights = None

    @staticmethod
    def extract(path, mode, info, cancel):
        info.update(sync=False, right=False)
        for n in range(3):
            yield n, 75*n, memoryview(b'image'), [], bytes([n])*768


class ScriptTests(unittest.TestCase):
    def test_script_selection_takes_snapshot(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/'example.py'
            path.write_text('original')
            script = Script.read(path)
            path.write_text('changed')
            self.assertEqual(script.source, 'original')
            self.assertNotEqual(script.digest, Script.read(path).digest)
            path.write_bytes(bytes(262145))
            with self.assertRaises(ValueError):
                Script.read(path)


@unittest.skipUnless(sys.platform == 'darwin', 'Requires the desktop sandbox')
class ComparisonTests(unittest.TestCase):
    def test_fresh_state_per_clip_and_separate_csv(self):
        script = Script('example.py', """
seen = []
def detect(t, people, grid):
    seen.append(t)
    return len(seen) == 2 and not people and grid == bytes([1])*768
""")
        for _ in range(2):
            clip = analyze(Input(), Path('clip.mp4'), script=script)
            self.addCleanup(clip.close)
            self.assertEqual(clip.script_hits, [False, True, False], clip.script_error)
            self.assertFalse(clip.events)
            self.assertIsNone(clip.first_confirmation)
            with tempfile.TemporaryDirectory() as tmp:
                report = Path(tmp)/'report.csv'
                clip.report(report)
                with report.open(encoding='utf-8-sig') as f:
                    rows = list(csv.DictReader(f))
                self.assertEqual(rows[1]['script_sha256'], script.digest)
                self.assertEqual(rows[1]['script_detected'], '1')
                self.assertEqual(rows[1]['confirmed_event'], '0')

    def test_original_detector_contract(self):
        script = Script.read(Path(__file__).with_name('fall_logic.py'))
        self.assertEqual(script.run([(0, [], bytes(768))]), [False])

    def test_reject_errors_without_losing_video(self):
        for source in ('pass', 'def detect(t,p,g): return 1', 'def x(', 'open("/etc/hosts")'):
            clip = analyze(Input(), Path('clip.mp4'), script=Script('bad.py', source))
            self.addCleanup(clip.close)
            self.assertEqual(len(clip.frames), 3)
            self.assertFalse(clip.script_hits)
            self.assertTrue(clip.script_error)
        self.assertIn('PermissionError', clip.script_error)

    def test_hung_or_cancelled_child(self):
        s = Script('loop.py', 'while True: pass')
        with self.assertRaisesRegex(ValueError, '超时'):
            s.run([], timeout=.2)
        with self.assertRaises(InterruptedError):
            s.run([], cancel=lambda: True)

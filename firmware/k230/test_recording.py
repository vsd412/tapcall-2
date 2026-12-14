"""Host-side regression tests for the camera's local event video."""
import json
from pathlib import Path
import random
import tempfile
import unittest
from unittest.mock import patch

from build_recording import recording
from event_video import EventVideo
from fall_logic import PoseFallDetector
from sim_test import skeleton
from temporal_pose import THRESHOLD
from test_temporal import constant_weights


class Sink:
    def __init__(self):
        self.begins = self.aborts = 0
        self.clips = []

    def begin(self):
        self.begins += 1
        self.samples = []

    def write(self, stamp, data):
        self.samples.append((stamp, data))

    def finish(self, kind):
        self.clips.append((kind, self.samples))

    def abort(self):
        self.aborts += 1


def feed(video, n, fall=False, suspect=False, test=False):
    video.append(n*100000, str(n).encode(), n % 10 == 0)
    video.signal(fall, suspect, test)
    for _ in range(4):
        if not video.step():
            break


class RecordingTests(unittest.TestCase):
    def setUp(self):
        self.sink = Sink()

    def test_idle_and_unselected_suspect_never_open_files(self):
        video = EventVideo(self.sink)
        for n in range(1800):
            feed(video, n, suspect=n % 12 == 0)
        self.assertEqual(len(video.groups), 11)
        self.assertEqual(video.groups[0][0], 169000000)
        video.end_window()
        video.close()
        self.assertFalse(video.groups)
        self.assertEqual((video.size, self.sink.begins, self.sink.aborts), (0, 0, 0))

    def test_real_pts_keep_previous_keyframe_and_interleaved_writes(self):
        video = EventVideo(self.sink)
        for n in range(252):
            feed(video, n, fall=n in (134, 137))
        self.assertEqual(video.saved, 1)
        kind, samples = self.sink.clips[0]
        self.assertEqual(kind, 'fall')
        self.assertEqual(samples, [(i*100000, str(i+30).encode()) for i in range(205)])
        self.assertIsNone(video.kind)

    def test_trigger_at_keyframe_does_not_evict_backlog(self):
        video = EventVideo(self.sink, pre=1, post=1)
        for n in range(22):
            video.append(n*100000, b'ok', n % 5 == 0)
            video.signal(n == 10)
            if n >= 16:
                for _ in range(6):
                    video.step()
        self.assertEqual(len(self.sink.clips[0][1]), 21)

    def test_confirmation_upgrades_one_suspected_event(self):
        video = EventVideo(self.sink, pre=2, post=1, suspects=True)
        for n in range(70):
            feed(video, n, fall=n == 17, suspect=10 <= n <= 33 or n == 41)
        self.assertEqual([c[0] for c in self.sink.clips], ['fall', 'suspect'])
        self.assertEqual(self.sink.clips[0][1][-1], (2700000, b'27'))
        self.assertEqual(self.sink.clips[1][1][0], (0, b'20'))

    def test_startup_and_late_test_event_keep_available_history(self):
        video = EventVideo(self.sink)
        for n in range(10):
            feed(video, n, test=n == 9)
        video.end_window()
        video.close()
        self.assertEqual(self.sink.clips[0][0], 'test')
        self.assertEqual(len(self.sink.clips[0][1]), 10)
        self.assertEqual(self.sink.aborts, 0)

    def test_drop_entire_groups_under_memory_pressure_and_resync(self):
        video = EventVideo(self.sink, limit=9)
        for i in range(80):
            video.append(i*60000, b'x'*2, i % 3 == 0)
            self.assertLessEqual(video.size, 9)
        self.assertEqual(video.groups[0][0], 78*60000)
        video.append(7000000, b'late', False)
        video.signal(True)
        self.assertEqual(self.sink.begins, 0)
        video.append(7100000, b'idr', True)
        video.signal(True)
        video.step()
        self.assertEqual(self.sink.samples, [(0, b'idr')])
        with self.assertRaises(ValueError):
            video.append(7900000, b'p', False)
        video.close()
        video.close()
        self.assertEqual(self.sink.aborts, 1)

    def test_cannot_publish_overrun_or_failed_write(self):
        video = EventVideo(self.sink, limit=4)
        video.append(0, b'abc', True)
        video.signal(True)
        with self.assertRaises(MemoryError):
            video.append(60000, b'de', False)
        video.close()
        video.append(120000, b'idr', True)
        video.signal(True)
        with patch.object(self.sink, 'write', side_effect=OSError('full')):
            with self.assertRaises(OSError):
                video.step()
        video.close()
        self.assertEqual(self.sink.aborts, 2)
        self.assertFalse(self.sink.clips)

    def test_detector_integration_with_synthetic_pose(self):
        for name, expected in [('normal_walking', 0), ('sudden_side_fall', 1)]:
            detector, rng = PoseFallDetector(), random.Random(42)
            video = EventVideo(Sink(), post=2)
            for n in range(105):
                t = n/15
                result = detector.update([skeleton(name, t, 230, rng)], t)
                video.append(round(t*1000000), b'x', n % 15 == 0)
                video.signal(result['triggered_event'], result['status'] == 'FALL_CANDIDATE')
                for _ in range(4):
                    video.step()
            self.assertEqual(video.saved, expected)

    def test_generation_and_no_transport_or_fake_trigger_by_default(self):
        with tempfile.TemporaryDirectory() as tmp, patch('build_recording.Engine') as engine:
            root = Path(tmp)
            model = root/'weights.json'
            model.write_text(json.dumps(dict(threshold=THRESHOLD, weights=constant_weights())))
            engine.return_value.params = model
            target = root/'demo.py'
            recording(root, target)
            code = target.read_text()
            for required in ('UART OFF', 'TEST_ONLY = True', 'PRE_SECONDS = 10',
                             'TEST_AT_SECONDS = 0', 'POST_SECONDS = 10', 'SAVE_SUSPECTS = False',
                             'timeout=0', 'enc.ReleaseStream', 'recorder.update(t, review.confirmed',
                             'fmp4_flag = True', "live_window(pl, app, 'rescue', 180, recorder)"):
                self.assertIn(required, code)
            for forbidden in ('from event_video', 'YbUart', 'uart.send', 'socket', 'network',
                              'audio_stream', 'main.py', 'boot.py'):
                self.assertNotIn(forbidden, code)
            with self.assertRaises(FileExistsError):
                recording(root, target)
            for opts in (dict(pre=16), dict(post=0), dict(test_at=10, seconds=20), dict(seconds=301)):
                with self.assertRaises(ValueError):
                    recording(root, target, **opts)

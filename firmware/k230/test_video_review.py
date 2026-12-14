"""Video review checks. Pixel tests need the desktop dependencies."""
import base64
import csv
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zlib

from build_rgb_replay import pack_frames, write_replay
from test_temporal import constant_weights
from temporal_pose import THRESHOLD
from video_review import Clip, Frame, analyze, is_preview, normalize, samples, source_times

try:
    import cv2
    import numpy as np
except ImportError:
    cv2 = np = None


class VideoTests(unittest.TestCase):
    def test_landing_keeps_review_in_csv_and_shares_a_single_marker(self):
        clip = Clip(Path('landing.mp4'), Path('params.json'))
        self.addCleanup(clip.close)
        clip.info.update(sync=True, right=True)
        frame = Frame(4, 650, 'EMPTY', [], False, 'EDGE', 0, landing='OCCLUDED',
                      landing_source='EDGE', landing_track=3, landing_ms=360)
        clip.append(frame, memoryview(b''))
        self.assertEqual(clip.events, [(0, 'OCCLUDED')])
        self.assertEqual(clip.outcome, 'OCCLUDED')
        self.assertIsNone(frame.metrics)
        clip.append(Frame(5, 800, 'FALL_CONFIRMED', [], True, '', 0, route='fast'), memoryview(b''))
        self.assertIs(clip.first_confirmation, frame)
        self.assertEqual(clip.outcome, 'fast')
        self.assertEqual(clip.events[-1], (1, 'RULE'))
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp)/'frame.csv'
            clip.report(target)
            row = next(csv.DictReader(target.read_text(encoding='utf-8-sig').splitlines()))
            self.assertEqual(row['review'], 'EDGE')
            self.assertEqual(row['landing_path'], 'OCCLUDED')
            self.assertEqual(row['landing_elapsed_ms'], '360')
            self.assertEqual(row['landing_track'], '3')
            self.assertEqual(row['confirmed_event'], '1')
            self.assertEqual(row['rule_event'], '0')
            with patch('build_rgb_replay.write_replay') as export:
                self.assertEqual(clip.board(Path(tmp)/'preview.py', 0), (650, 800))
                self.assertTrue(export.call_args.kwargs['landing'])

    def test_auto_crop_needs_preview_name_and_shape(self):
        self.assertTrue(is_preview('fall-03-cam0.mp4', (240, 640), 'auto'))
        self.assertTrue(is_preview('adl-30-cam0 (2).MP4', (240, 640), 'auto'))
        self.assertFalse(is_preview('fall-03-cam0.mp4', (720, 1280), 'auto'))
        self.assertFalse(is_preview('phone.mp4', (240, 640), 'auto'))
        self.assertFalse(is_preview('fall-03-cam0.mp4', (240, 640), 'full'))
        self.assertTrue(is_preview('test.mp4', (240, 640), 'right'))

    def test_sync_only_for_matching_reference(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            (home/'clips').mkdir()
            path = home/'fall-03-cam0.mp4'
            path.write_bytes(b'video')
            ref = home/'clips'/path.name
            ref.write_bytes(b'other')
            sync = home/'clips/fall-03-data.csv'
            sync.write_text('1,0\n2,34\n')
            self.assertIsNone(source_times(path, home, 2))
            ref.write_bytes(b'video')
            self.assertEqual(source_times(path, home, 2), [0, 34])
            self.assertIsNone(source_times(path, home, 3))
            sync.write_text('1,0\n2,0\n')
            self.assertIsNone(source_times(path, home, 2))

    def test_replay_never_overwrites_boot_script_or_large_target(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            params = home/'shadow.json'
            params.write_text(json.dumps(dict(threshold=THRESHOLD, weights=constant_weights())))
            with self.assertRaises(ValueError):
                write_replay(home/'main.py', params, 'test', [])
            target = home/'clip.py'
            target.write_text('keep')
            with self.assertRaises(OverflowError):
                write_replay(target, params, 'test', [(0, b'hash', [b'input'])], max_bytes=100)
            self.assertEqual(target.read_text(), 'keep')

    def test_markers_group_bursts_and_keep_rule_separate(self):
        clip = Clip(Path('a.mp4'), None)
        self.addCleanup(clip.close)
        clip.info.update(sync=False, right=False)
        for i, t in enumerate((0, 50, 1100, 2900)):
            clip.append(Frame(i, t, 'EMPTY', [], i == 1, 'POSE', 0), memoryview(b''))
        self.assertEqual(clip.events, [(0, 'POSE'), (1, 'RULE'), (3, 'POSE')])
        with tempfile.TemporaryDirectory() as tmp:
            report = Path(tmp)/'report.csv'
            clip.report(report)
            rows = list(csv.DictReader(report.read_text(encoding='utf-8-sig').splitlines()))
            self.assertEqual(len(rows), 4)
            self.assertEqual(rows[1]['rule_event'], '1')
            self.assertEqual(rows[1]['model_score'], '')

    @unittest.skipUnless(cv2, 'Install review-requirements.txt for desktop video tests')
    def test_board_packets_are_lossless_after_crop_and_padding(self):
        x = np.full((90, 160, 3), [20, 80, 155], np.uint8)
        a = normalize(x, False)
        self.assertEqual(a.shape, (240, 320, 3))
        self.assertFalse(a[:30].any())
        self.assertTrue(np.all(a[30:210] == [20, 80, 155]))
        b = normalize(np.hstack((a, 255-a)), True)
        self.assertTrue(np.array_equal(255-a, b))
        prev = np.zeros((3, 240, 320), np.uint8)
        for img, (_, digest, chunks) in zip((a, b), pack_frames([(0, a), (65, b)])):
            raw = zlib.decompress(b''.join(map(base64.b64decode, chunks)))
            prev += np.frombuffer(raw, dtype=np.uint8).reshape(prev.shape)
            self.assertEqual(hashlib.sha256(prev.tobytes()).digest(), digest)
            self.assertTrue(np.array_equal(prev, img[:, :, ::-1].transpose(2, 0, 1)))

    @unittest.skipUnless(cv2, 'Install review-requirements.txt for desktop video tests')
    def test_mp4_sampling_cancel_and_corrupt_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            path = home/'测试.mp4'
            path.write_bytes(b'invalid')
            with self.assertRaises(ValueError):
                list(samples(path, home, 'auto', {}, lambda: False))
            out = cv2.VideoWriter(str(path), cv2.VideoWriter_fourcc(*'mp4v'), 30, (160, 90))
            self.assertTrue(out.isOpened())
            for i in range(12):
                out.write(np.full((90, 160, 3), i*10, np.uint8))
            out.release()
            data = list(samples(path, home, 'auto', {}, lambda: False))
            self.assertEqual([i for i, _, _ in data], list(range(0, 12, 2)))
            self.assertEqual([t for _, t, _ in data], [0, 67, 133, 200, 267, 333])
            with self.assertRaises(InterruptedError):
                list(samples(path, home, 'full', {}, lambda: True))

    def test_independent_clips_and_rules_only(self):
        class Fake:
            params = weights = None

            @staticmethod
            def extract(*args):
                yield 0, 0, memoryview(b'pixels'), [], bytes(768)

        for _ in range(2):
            clip = analyze(Fake(), Path('test.mp4'))
            self.assertEqual(clip.events, [])
            self.assertEqual(clip.frames[0].state, 'EMPTY')
            clip.close()


if __name__ == '__main__':
    unittest.main()

"""Offline review regression checks. No personal videos or model weights required."""
import csv
from pathlib import Path
import random
import tempfile
import unittest
from unittest.mock import patch

from sim_test import skeleton
from video_library import (atomic_write, discover, encode, file_times, observations,
                           results, revision, save_observations)
from video_review import Clip, Detector, Engine, analyze


class LibraryTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        (self.home/'yolov8n-pose.pt').write_bytes(b'stub')
        self.path = self.home/'clips/fall-03-cam0.mp4'
        self.path.parent.mkdir()
        self.path.write_bytes(b'video')
        self.entry, = discover(self.home)
        self.engine = Engine(self.home)

    def cache(self, rows):
        save_observations(self.home, self.entry, self.engine.pose_sha, rows, b'thumbnail')

    def test_library_labels_never_cross_datasets_or_actors(self):
        for actor in (1, 2):
            path = self.home/'external'/f'Actor {actor}'/'ADL/03.mp4'
            path.parent.mkdir(parents=True)
            path.touch()
        (self.home/'clips/extra.mp4').touch()
        entries = list(discover(self.home))
        self.assertEqual([e.key for e in entries], ['fall-03', 'A1-ADL-03', 'A2-ADL-03'])
        self.assertEqual([e.fall for e in entries], [True, False, False])

    def test_edited_source_model_clock_or_corrupt_cache_invalidates_poses(self):
        rows = [[0, 0, []]]
        self.cache(rows)
        read = lambda: observations(self.home, self.entry, self.engine.pose_sha)
        self.assertEqual(read(), rows)
        self.assertIsNone(observations(self.home, self.entry, 'new-model'))
        self.path.write_bytes(b'other')
        self.assertIsNone(read())
        self.cache(rows)
        (self.home/'clips/fall-03-data.csv').write_text('1,0\n')
        self.assertIsNone(read())
        self.cache(rows)
        (self.home/'library/fall-03.json').write_bytes(b'partial')
        self.assertIsNone(read())

    def test_badge_is_discarded_on_change(self):
        self.cache([[0, 0, []]])
        row = dict(result='fast', times=file_times(self.home, self.entry))
        index = dict(revision=revision(self.home), clips={'fall-03': row})
        path = self.home/'library/index.json'
        atomic_write(path, encode(index))
        self.assertEqual(results(self.home, [self.entry]), {'fall-03': 'fast'})
        (self.home/'yolov8n-pose.pt').write_bytes(b'other')
        self.assertFalse(results(self.home, [self.entry]))
        atomic_write(path, b'{')
        self.assertFalse(results(self.home, [self.entry]))

    def test_cached_empty_poses_cannot_turn_fall_label_into_event(self):
        try:
            import numpy as np
            import cv2  # noqa: F401
        except ImportError:
            self.skipTest('Desktop dependencies required')
        self.cache([[0, 0, []], [2, 67, []]])

        def source(*args):
            for i, t in [(0, 0), (2, 67)]:
                yield i, t, np.zeros((240, 320, 3), np.uint8)

        with patch('video_review.samples', source), patch.object(
                self.engine, 'load_model', side_effect=ValueError('fresh inference')):
            clip = analyze(self.engine, self.path, entry=self.entry)
            self.addCleanup(clip.close)
            self.assertEqual(clip.events, [])
            self.assertTrue(clip.info['cached'])
            self.assertIsNone(clip.frames[1].metrics)
            for mode, entry in [('auto', None), ('full', self.entry)]:
                with self.assertRaisesRegex(ValueError, 'fresh inference'):
                    analyze(self.engine, self.path, mode=mode, entry=entry)
            self.cache([[0, 0, []], [2, 68, []]])
            with self.assertRaisesRegex(ValueError, 'fresh inference'):
                analyze(self.engine, self.path, entry=self.entry)

    def test_route_and_measurements_follow_same_person_and_export(self):
        for name, route in [('sudden_side_fall', 'fast'), ('sudden_backward_fall', 'normal')]:
            d, rng = Detector(None), random.Random(42)
            clip = Clip(self.path, None)
            self.addCleanup(clip.close)
            clip.info.update(right=False, sync=False)
            for i in range(90):
                poses = [skeleton('normal_walking', i/15, 500, rng, 0),
                         skeleton(name, i/15, 120, rng, 0)]
                f = d.update(i, round(i*1000/15), poses, b'')
                clip.append(f, memoryview(b''))
                if f.rule:
                    break
            self.assertEqual(f.route, route)
            self.assertEqual(f.metrics.track_id, f.event_track)
            self.assertEqual(f.event_track, 2)
            if route == 'fast':
                self.assertGreaterEqual(f.metrics.stable_ms, 180)
                self.assertGreaterEqual(f.metrics.stable_samples, 3)
                self.assertGreaterEqual(f.metrics.candidate_ms, 700)
            else:
                self.assertGreaterEqual(f.metrics.candidate_ms, 1800)
                self.assertLessEqual(f.metrics.motion_heights_s, 0.18)
            path = self.home/'report.csv'
            clip.report(path)
            with path.open(encoding='utf-8-sig') as stream:
                rows = list(csv.DictReader(stream))
            self.assertEqual(rows[0]['candidate_ms'], '')
            self.assertEqual(rows[0]['motion_heights_s'], '')
            self.assertEqual(rows[-1]['route'], route)
            self.assertEqual(int(rows[-1]['candidate_ms']), f.metrics.candidate_ms)


if __name__ == '__main__':
    unittest.main()

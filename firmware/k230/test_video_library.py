"""Offline review regression checks. No personal videos or model weights required."""
import csv
from pathlib import Path
import random
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from sim_test import skeleton
from video_library import (DEMO_DAILY, DEMO_FALLS, Example, atomic_write, demo_matches,
                           demo_playlist, discover, encode, file_times, load_playlist,
                           local_video, observations, outcome_counts, results, revision,
                           save_observations, save_playlist, shuffled_round)
from video_review import Clip, Detector, Engine, Frame, analyze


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

    def test_demo_alternates_confirmed_and_unmarked_clips_only(self):
        falls = [Example(k, self.path, '', True, k) for k in DEMO_FALLS]
        daily = [Example(k, self.path, '', False, k) for k in DEMO_DAILY]
        entries = daily + falls
        outcomes = {e.key: 'fast' if e.fall else 'none' for e in entries}
        queue = demo_playlist(entries, outcomes)
        self.assertEqual(len(queue), 16)
        self.assertEqual(queue[::2], falls)
        self.assertEqual(queue[1::2], daily)
        outcomes[falls[0].key] = 'BODY'
        outcomes[falls[1].key] = 'OCCLUDED'
        self.assertEqual(demo_playlist(entries, outcomes), queue)
        outcomes[falls[0].key] = 'review'
        outcomes[falls[1].key] = 'normal'
        outcomes[daily[0].key] = 'fast'
        outcomes[daily[1].key] = 'review'
        outcomes[daily[2].key] = 'empty'
        del outcomes[daily[3].key]
        partial = demo_playlist(entries, outcomes)
        self.assertEqual(partial[::2], falls[1:5])
        self.assertEqual(partial[1::2], daily[4:])
        self.assertFalse(demo_playlist(daily, outcomes))
        self.assertFalse(demo_playlist(entries, {}))
        counts = outcome_counts(entries, outcomes)
        self.assertEqual(sum(counts.values()), len(entries)-1)
        self.assertEqual(counts[False, 'fast'], 1)
        self.assertEqual(counts[True, 'review'], 1)

    def test_outdated_demo_decision_cannot_override_new_evidence(self):
        daily = Example('adl-07', self.path, '', False, '07')
        frame = Frame(0, 0, 'EMPTY', [], False, '', 0)
        clip = SimpleNamespace(events=[], frames=[frame])
        self.assertFalse(demo_matches(daily, clip))
        frame.poses = [[1]]
        self.assertTrue(demo_matches(daily, clip))
        clip.events.append((0, 'POSE'))
        self.assertFalse(demo_matches(self.entry, clip))
        self.assertFalse(demo_matches(daily, clip))
        frame.rule = True
        self.assertTrue(demo_matches(self.entry, clip))
        frame.rule, frame.landing = False, 'OCCLUDED'
        self.assertTrue(demo_matches(self.entry, clip))
        self.assertFalse(demo_matches(daily, clip))

    def test_landing_reveals_at_confirmation_and_rewinds_without_spoilers(self):
        import os
        os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
        try:
            from review_app import QApplication, Viewer, Worker, same_fall
        except ModuleNotFoundError as exc:
            if exc.name == 'PySide6':
                self.skipTest('Install desktop dependencies for playback tests')
            raise
        app = QApplication.instance() or QApplication([])
        viewer = Viewer(self.home)
        self.addCleanup(viewer.close)
        viewer.queue = [self.entry]
        viewer.entry = self.entry
        viewer.demo_active = True
        clip = viewer.stage.clip = Clip(self.path, Path('model.json'))
        clip.info.update(right=True, sync=True, width=640, height=240)
        for frame in (Frame(0, 0, 'UPRIGHT', [[1]], False, '', 0),
                      Frame(1, 350, 'EMPTY', [], False, 'EDGE', 0),
                      Frame(2, 600, 'EMPTY', [], False, '', 0, landing='OCCLUDED',
                            landing_source='EDGE', landing_track=1, landing_ms=400)):
            clip.append(frame, memoryview(b''))
        with patch.object(Worker, 'start'):
            viewer.present()
            viewer.buffered()
        self.assertEqual(viewer.timeline.marks, [])
        viewer.seek(350)
        self.assertEqual(viewer.verdict.text(), '疑似摔倒')
        viewer.seek(600)
        self.assertEqual(viewer.verdict.text(), '复核确认摔倒')
        later = Frame(3, 700, 'FALL_CANDIDATE', [[1]], False, 'POSE', 0,
                      metrics=SimpleNamespace(track_id=1))
        self.assertTrue(same_fall(later, clip.first_confirmation))
        later.metrics.track_id = 2
        self.assertFalse(same_fall(later, clip.first_confirmation))
        later.metrics.track_id = 1
        later.t = 2101
        self.assertFalse(same_fall(later, clip.first_confirmation))
        self.assertIn('轨迹中断', viewer.detail.text())
        self.assertNotIn('原规则未确认', viewer.detail.text())
        self.assertEqual(viewer.timeline.marks[-1], (600, 'OCCLUDED'))
        viewer.seek(0)
        self.assertFalse(viewer.timeline.marks)
        self.assertEqual(viewer.verdict.text(), '未触发检测')
        viewer.stop_demo()
        self.assertIn('原规则未确认', viewer.detail.text())
        viewer.close()
        app.processEvents()

    def test_custom_queue_persists_order_and_skips_missing_or_duplicate_videos(self):
        local = self.home/'my clip.MOV'
        local.write_bytes(b'test video')
        personal = local_video(local)
        self.assertTrue(personal.local)
        self.assertEqual(personal.title, local.name)
        save_playlist(self.home, [personal, self.entry, personal], True)
        self.assertEqual(load_playlist(self.home, [self.entry]), ([personal, self.entry], True))
        local.rename(self.home/'elsewhere.MOV')
        self.assertEqual(load_playlist(self.home, [self.entry]), ([self.entry], True))
        save_playlist(self.home, [], False)
        self.assertEqual(load_playlist(self.home, [self.entry]), ([], False))
        (self.home/'playlist.json').write_text('{')
        self.assertEqual(load_playlist(self.home, [self.entry]), ([], False))
        (self.home/'playlist.json').write_text('{"clips":[null,{"key":[]},{"path":5}]}')
        self.assertEqual(load_playlist(self.home, [self.entry]), ([], False))

    def test_shuffle_covers_every_clip_and_avoids_repeats_across_rounds(self):
        for size in range(1, 9):
            original = list(range(size))
            last = None
            for _ in range(16):
                order = shuffled_round(original, last)
                if size > 1:
                    self.assertNotEqual(order[0], last)
                self.assertEqual(sorted(order), list(range(size)))
                self.assertEqual(original, list(range(size)))
                last = order[-1]

    def test_playback_reveals_events_in_order_and_loops_without_pausing(self):
        import os
        os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
        try:
            from review_app import QApplication, Viewer, Worker
        except ModuleNotFoundError as exc:
            if exc.name == 'PySide6':
                self.skipTest('Install desktop dependencies for playback tests')
            raise
        app = QApplication.instance() or QApplication([])
        viewer = Viewer(self.home)
        self.addCleanup(viewer.close)
        daily = Example('adl-07', self.path, '', False, '07')
        viewer.queue = [self.entry, daily]
        viewer.demo_active = True
        viewer.entry = self.entry

        def recording(fall):
            clip = Clip(self.path, None)
            clip.info.update(right=False, sync=False, width=320, height=240)
            for i in range(4):
                frame = Frame(i, i*1000, 'UPRIGHT', [[1]], fall and i == 2,
                              'POSE' if fall and i == 1 else '', 0)
                if frame.rule:
                    frame.route, frame.event_track = 'fast', 1
                clip.append(frame, memoryview(b''))
            return clip

        viewer.stage.clip = recording(True)
        # Deliver the next clip deterministically without a model or background I/O.
        with patch.object(Worker, 'start'):
            viewer.present()
            self.assertFalse(viewer.timeline.marks)
            viewer.toggle()
            viewer.start -= 2.1
            viewer.tick()
            self.assertTrue(viewer.timer.isActive())
            self.assertEqual(viewer.timeline.marks, [(1000, 'POSE'), (2000, 'RULE')])
            viewer.seek(1200)
            self.assertEqual(viewer.timeline.marks, [(1000, 'POSE')])
            viewer.toggle()
            for entry in (daily, self.entry):
                viewer.buffer.clip = recording(entry.fall)
                viewer.buffered()
                viewer.start -= 4
                viewer.tick()
                self.assertEqual(viewer.entry, entry)
                self.assertFalse(viewer.timeline.marks)
                self.assertTrue(viewer.timer.isActive())
            viewer.stop_demo()
            viewer.buffered()
            self.assertFalse(viewer.timer.isActive())
            self.assertEqual(len(viewer.timeline.marks), 2)
            viewer.custom = viewer.demo_active = viewer.shuffle = True
            viewer.stage.clip.close()
            viewer.stage.clip = recording(False)
            viewer.present()
            self.assertTrue(viewer.demo_active)
            viewer.toggle()
            for _ in range(5):
                old = viewer.entry
                viewer.buffer.clip = recording(False)
                viewer.buffered()
                viewer.start -= 4
                viewer.tick()
                self.assertNotEqual(viewer.entry, old)
                self.assertTrue(viewer.demo_active)
            viewer.stop_demo()
            viewer.buffered()
        viewer.close()
        app.processEvents()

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

"""Replay UI and diagnostic checks with temporary catalogs and synthetic poses."""
import math
import os
from pathlib import Path
import random
import tempfile
import unittest
from unittest.mock import patch

from sim_test import skeleton
from temporal_pose import mlp_score
from test_temporal import constant_weights
from video_library import Example, Stars, load_playlist, local_video, save_playlist
from video_review import Clip, Detector, Frame, Inference

os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
try:
    from PySide6.QtCore import Qt
    from PySide6.QtTest import QTest
except ModuleNotFoundError:
    QTest = None
else:
    from review_app import QApplication, Viewer, Worker
    from review_network import grouped_inputs
    from review_widgets import Gallery, PlaylistEditor, gallery_summary, star_rect


class PlaybackTests(unittest.TestCase):
    def test_capture_matches_forward_pass_and_stops_at_loss(self):
        weights = constant_weights()
        weights[0][0][63] = .7
        weights[0][1][63] = -.4
        weights[2][0] = .65
        detector = Detector(weights)
        rng = random.Random(42)
        scored = []
        for i in range(45):
            poses = [skeleton('sudden_side_fall', i/15, 120, rng, 0)]
            frame = detector.update(i, round(i*1000/15), poses, bytes(768))
            if frame.inference:
                trace = frame.inference
                self.assertEqual(trace.track, 1)
                self.assertEqual(len(trace.features), 64)
                self.assertEqual(trace.hidden, [.7]+[0.]*11)
                self.assertEqual(mlp_score(weights, trace.features), frame.score)
                self.assertAlmostEqual(trace.score, 1/(1+math.exp(-4-.65*.7)))
                scored.append(i)
        self.assertTrue(scored)
        self.assertIsNone(detector.update(45, 3000, [], bytes(768)).inference)

    def test_stars_reopen_and_never_edit_rotation(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            path = home/'private.mp4'
            path.touch()
            a = local_video(path)
            b = Example('fall-03', home/'sample.mp4', 'URFD', True, '03')
            save_playlist(home, [a], True)
            stars = Stars(home, [b])
            stars.toggle(b)
            stars.toggle(a)
            self.assertEqual(list(Stars(home, [b]).items.values()), [b, a])
            stars.toggle(a)
            self.assertEqual(load_playlist(home, [b]), ([a], True))
            stars.toggle(a)
            path.unlink()
            self.assertEqual(list(Stars(home, [b]).items.values()), [b])
            stars.path.write_text('invalid')
            self.assertFalse(Stars(home, [b]).items)
            with patch('video_library.atomic_write', side_effect=OSError):
                with self.assertRaises(OSError):
                    stars.toggle(b)
            self.assertIn(b.key, stars.items)


@unittest.skipUnless(QTest, 'Install desktop viewer dependencies')
class UiTests(unittest.TestCase):
    def setUp(self):
        self.app = QApplication.instance() or QApplication([])
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.entries = [Example(str(i), self.home/f'{i}.mp4', 'URFD', i<4, str(i))
                        for i in range(7)]
        self.outcomes = dict(zip('012345', ['BODY', 'review', 'empty', 'none', 'fast', 'review']))

    def test_split_and_denominators_exclude_unindexed(self):
        values = [value for _, value, _ in gallery_summary(self.entries, self.outcomes)]
        self.assertEqual(values, ['1/4 (25.0%)', '1/4 (25.0%)', '2/4 (50.0%)', '1/2 (50.0%)'])
        self.assertTrue(all(v == '暂无样本' for _, v, _ in gallery_summary([], {})))

    def test_star_gesture_does_not_play_or_queue(self):
        with patch('review_widgets.results', return_value=self.outcomes):
            for kind in (Gallery, PlaylistEditor):
                view = kind(None, self.home, self.entries)
                self.addCleanup(view.close)
                view.show()
                self.app.processEvents()
                listing = view.listing
                rect = star_rect(listing.visualItemRect(listing.item(0)))
                QTest.mouseClick(listing.viewport(), Qt.LeftButton, pos=rect.center())
                view.group.setCurrentText('星标收藏')
                self.assertEqual(view.visible, self.entries[:1])
                view.search.setText('URFD')
                self.assertEqual(view.visible, self.entries[:1])
                listing.setCurrentRow(0)
                QTest.keyClick(listing, Qt.Key_S)
                self.assertFalse(view.visible)
                self.assertIsNone(view.chosen)
                if kind == PlaylistEditor:
                    self.assertFalse(view.selected)
                view.search.clear()
                view.group.setCurrentText('摔倒漏检')
                self.assertEqual(view.visible, self.entries[2:4])
                view.group.setCurrentText('日常误报')
                self.assertEqual(view.visible, self.entries[4:5])
                view.close()

    def test_grouping_recovers_hidden_layer(self):
        rng = random.Random(26)
        weights = constant_weights()
        for row in weights[0]:
            row[:] = [rng.uniform(-1, 1) for _ in row]
        features = [rng.random() for _ in range(64)]
        hidden = []
        mlp_score(weights, features, hidden)
        inputs = grouped_inputs(weights, features)
        for h in range(12):
            self.assertAlmostEqual(hidden[h], max(0, weights[1][h]+sum(row[h] for row in inputs)))

    def test_network_peak_and_verdict_do_not_look_ahead_in_demo(self):
        viewer = Viewer(self.home)
        self.addCleanup(viewer.close)
        entry = self.entries[0]
        viewer.entry, viewer.queue = entry, [entry]
        clip = viewer.stage.clip = Clip(entry.path, Path('demo.json'))
        clip.weights = constant_weights()
        viewer.demo_active = True
        for i in range(3):
            f = Frame(i, 200*i, 'EMPTY', [], False, '', 0)
            if i == 1:
                f.score = .8
                f.inference = Inference(1, [1.]*64, [0.]*12, .8)
            if i == 2:
                f.landing, f.landing_ms = 'OCCLUDED', 400
            clip.append(f, memoryview(b''))
        with patch.object(Worker, 'start'):
            viewer.present()
            viewer.buffered()
        viewer.set_view(1)
        self.assertFalse(viewer.network.peak.isEnabled())
        self.assertEqual(viewer.strip.limit, 0)
        viewer.seek(400)
        self.assertEqual(viewer.network.cells[-1].text(), '检出摔倒')
        self.assertIsNone(viewer.network.graph.inference)
        viewer.network.peak.click()
        self.assertEqual(viewer.stage.index, 1)
        self.assertEqual(viewer.network.cells[-1].text(), '未触发')
        viewer.seek(0)
        self.assertFalse(viewer.network.peak.isEnabled())
        viewer.stop_demo()
        self.assertEqual(viewer.network.peak_ms, 200)
        self.assertEqual(viewer.strip.limit, 400)


if __name__ == '__main__':
    unittest.main()

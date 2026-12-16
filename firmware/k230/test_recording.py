"""Host-side regression tests for the camera's local event video."""
import json
from pathlib import Path
import random
import sys
import tempfile
import unittest
from unittest.mock import MagicMock, patch

from build_focus import live_window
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

    def test_preview_failure_cannot_stop_recording_or_progress(self):
        modules = {name: MagicMock() for name in (
            'uctypes', 'image', 'media', 'media.display', 'media.media',
            'media.sensor', 'media.vencoder', 'media.mp4format')}
        with patch.dict(sys.modules, modules):
            from camera_video import CameraVideo
            recorder = CameraVideo(10, 10, False, 15)
        recorder.started = True
        thumbnail = modules['image'].Image.return_value
        jpeg = thumbnail.to_rgb565.return_value.compressed_for_ide
        jpeg.side_effect = MemoryError('preview')
        frame = MagicMock()
        with patch('builtins.print') as log:
            for t in (0, 30, 200, 3001):
                recorder.progress(t, frame, t, 'UPRIGHT', 'BUFFER')
            log.assert_any_call('BUFFER', 'detection frames', 3001, 'video frames', 0)
        jpeg.assert_called_once()
        frame.__setitem__.assert_not_called()
        self.assertTrue(recorder.started)
        self.assertFalse(recorder.error)

    def test_missing_camera_frames_still_finish_without_claiming_success(self):
        pl, recorder, clock, system = MagicMock(), MagicMock(), MagicMock(), MagicMock()
        pl.get_frame.return_value = None
        pl.get_display_size.return_value = (640, 480)
        recorder.error = False
        clock.ticks_ms.side_effect = [100, 200, 500, 1100, 1105]
        clock.ticks_diff.side_effect = lambda a, b: a - b
        with patch.dict(live_window.__globals__, dict(time=clock, os=system,
                        FocusReview=MagicMock(), PoseFocus=MagicMock())):
            summary = live_window(pl, None, 'rescue', 1, recorder)
        self.assertEqual(summary, 'NO CAMERA FRAMES')
        self.assertEqual(pl.get_frame.call_count, 2)
        recorder.end_window.assert_called_once()
        recorder.preview.assert_called_once_with(None, 'DONE    NO CAMERA FRAMES', 'UART OFF')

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
                             'fmp4_flag = True', "live_window(pl, app, 'rescue', 180, recorder)",
                             'to_ide=False', 'compressed_for_ide(', 'os.exitpoint()',
                             'Camera test finished', 'detection frames', 'video frames'):
                self.assertIn(required, code)
            self.assertLess(code.index('pl.destroy()'), code.index('Camera test finished'))
            for forbidden in ('from event_video', 'YbUart', 'uart.send', 'socket', 'network',
                              'audio_stream', 'main.py', 'boot.py', 'pl.create(', 'to_ide=True'):
                self.assertNotIn(forbidden, code)
            with self.assertRaises(FileExistsError):
                recording(root, target)
            phone = root/'tapcall_phone.py'
            with self.assertRaises(ValueError):
                recording(root, phone, phone=True, test_at=15)
            recording(root, phone, phone=True, seconds=300)
            phone_code = phone.read_text()
            self.assertIn('PhoneVideo(TC_SESSION, TC_PRE, TC_SUSPECTS, TC_TRIAL)',phone_code)
            self.assertIn('28 if TC_TRIAL else 300',phone_code)
            self.assertIn('self.next_preview = None',phone_code)
            self.assertNotIn('class PhoneVideo', code)
            self.assertNotIn('uart.send', phone_code)
            self.assertNotIn('socket', phone_code)
            for trial in (True, False):
                name = 'tapcall_wireless_test.py' if trial else 'tapcall_wireless.py'
                dest = root/name
                args = dict(wireless_test=trial, wireless=not trial)
                recording(root, dest, **args)
                bundle = dest.read_text()
                self.assertIn('StandVideo(PRE_SECONDS, SAVE_SUSPECTS, %r)' % trial, bundle)
                self.assertIn("live_window(pl, app, 'rescue', %d, recorder)" % (40 if trial else 0),bundle)
                self.assertIn('recorder.shutdown()',bundle)
                if trial:
                    self.assertNotIn('import ybMain.main as ui', bundle)
                else:
                    self.assertLess(bundle.index('pl.destroy()'), bundle.index('import ybMain.main as ui'))
                    self.assertIn("if summary == 'menu':", bundle)
                self.assertNotIn('main.py',bundle)
                with self.assertRaises(ValueError):
                    recording(root, root/'main.py', **args)
                with self.assertRaises(ValueError):
                    recording(root, dest, test_at=10, **args)
            for opts in (dict(pre=16), dict(post=0), dict(test_at=10, seconds=20), dict(seconds=301)):
                with self.assertRaises(ValueError):
                    recording(root, target, **opts)

    def test_phone_signals_before_video_and_isolates_trial(self):
        class LocalCamera:
            def __init__(self, pre, post, suspects, test_at):
                self.video = EventVideo(Sink(),pre,post,suspects)
                self.test_at = test_at
                self.test_mode = bool(test_at)

            def update(self, t, confirmed, suspect):
                self.video.append(t*1000,b'frame',True)
                test = self.test_at and t >= self.test_at*1000
                if test:
                    self.test_at = 0
                self.video.signal(confirmed,suspect,test)
                return 'BUFFER'

        src = Path(__file__).with_name('phone_video.py').read_text()
        output = []
        ns = dict(CameraVideo=LocalCamera,print=output.append)
        exec(compile(src,'phone_video.py','exec'),ns)
        camera = ns['PhoneVideo']
        session = 'a'*32
        prefix = 'TC1 '+session+' '
        with self.assertRaises(ValueError):
            camera('invalid',10,False,False)
        for suspects, trial in ((False,False),(True,False),(True,True)):
            output.clear()
            live = camera(session,10,suspects,trial)
            live.update(0,False,True)
            live.update(30,True,True)
            live.update(60,True,True)
            expected = [prefix+'READY']
            if not trial:
                if suspects:
                    expected.append(prefix+'EVENT 1 suspect')
                expected.append(prefix+'EVENT 1 fall')
            else:
                self.assertIsNone(live.video.kind)
                live.update(15000,False,False)
                expected.append(prefix+'EVENT 1 test')
            self.assertEqual(output,expected)
            kind = 'test' if trial else 'fall'
            self.assertEqual(live.video.kind,kind)
            live.video.writer.published = ('00001-'+kind+'.mp4',100,12000)
            live.video.saved += 1
            live.publish()
            live.publish()
            self.assertEqual(output,expected+[prefix+'CLIP 1 00001-'+kind+'.mp4 100 12000'])

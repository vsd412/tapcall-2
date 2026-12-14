"""Regression tests for the second 320x320 pass and UART-free test artifacts."""
import base64
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zlib

from build_focus import live, pack, write
from focus_eval import has_detail, paired, sensor_image
from pose_focus import PoseFocus
from sim_test import BODY
from temporal_pose import THRESHOLD
from test_temporal import constant_weights

try:
    import cv2
    import numpy as np
except ImportError:
    cv2 = np = None

BLANK = bytes(768)


def person(cx=320, cy=240, scale=1):
    return [[cx+x*scale, cy+(92-y)*scale, 0.91] for x, y in BODY]


class FocusTests(unittest.TestCase):
    def test_maps_coordinates_once_without_changing_raw_output(self):
        base = [person()]
        focus = PoseFocus()
        region = focus.plan(0, base, BLANK)
        self.assertEqual(region, (160, 80))
        raw = [person(160, 160)]
        chosen = focus.choose(base, region, raw)
        self.assertEqual(chosen, base)
        self.assertIsNot(chosen, base)
        self.assertEqual(raw, [person(160, 160)])

    def test_rescue_mode_does_not_replace_visible_pose(self):
        focus = PoseFocus(rescue_only=True)
        base = [person()]
        self.assertIsNone(focus.plan(0, base, BLANK))
        box = focus.plan(65, [], BLANK)
        self.assertEqual(focus.choose([], box, [person(160, 160)]), base)
        for stamp in (260, 460, 660, 860):
            self.assertIsNotNone(focus.plan(stamp, [], BLANK))
        self.assertIsNone(focus.plan(920, [], BLANK))

    def test_crop_never_leaves_plane_and_skips_large_targets(self):
        for x, y in ((5, 90), (620, 370), (245, 132)):
            a, b = PoseFocus().plan(0, [person(x, y)], BLANK)
            self.assertTrue(0 <= a <= 320 and 0 <= b <= 160)
            self.assertEqual((a % 8, b % 8), (0, 0))
        self.assertIsNone(PoseFocus().plan(0, [person(scale=1.55)], BLANK))

    def test_rejects_crowds_clipping_and_unrelated_poses(self):
        focus = PoseFocus()
        base = [person()]
        box = focus.plan(0, base, BLANK)
        for local in ([], [person(160, 160)]*2, [person(25, 160)], [person(230, 160)],
                      [person(160, 100, 1.1)], [person()[:4]]):
            self.assertIs(focus.choose(base, box, local), base)
        self.assertIsNone(focus.plan(60, base*2, BLANK))
        self.assertIsNone(focus.plan(190, base, BLANK))
        self.assertIsNone(focus.plan(650, [], BLANK))

    def test_motion_can_locate_but_never_invents_points(self):
        focus = PoseFocus()
        self.assertIsNone(focus.plan(0, [], BLANK))
        changed = bytes(110 if 14 <= i%32 <= 17 and 10 <= i//32 <= 13 else 0 for i in range(768))
        box = focus.plan(120, [], changed)
        self.assertEqual(box, (160, 80))
        self.assertEqual(focus.choose([], box, []), [])
        self.assertIsNone(focus.plan(165, [], changed))
        self.assertIsNone(focus.plan(235, [], bytes([250])*768))

    def test_timing_and_scene_change_reset(self):
        focus = PoseFocus()
        focus.plan(0, [person()], BLANK)
        self.assertIsNone(focus.plan(110, [], bytes([255])*768))
        self.assertIsNone(focus.plan(450, [], BLANK))
        focus.plan(510, [person()], BLANK)
        self.assertIsNone(focus.plan(811, [], BLANK))
        with self.assertRaises(ValueError):
            focus.plan(811, [], BLANK)
        with self.assertRaises(ValueError):
            focus.plan(860, [], b'')

    def test_rescue_path_can_reuse_missing_predictions(self):
        rescue, full = PoseFocus(True), PoseFocus()
        for t in range(0, 2000, 65):
            people = [] if t%260 else [person(300+t//100)]
            box = full.plan(t, people, BLANK)
            search = rescue.plan(t, people, BLANK)
            self.assertEqual(search, None if people else box)
            local = [person(161, 160)]
            result = full.choose(people, box, local)
            self.assertEqual(rescue.choose(people, search, local), people or result)
            self.assertEqual(rescue.anchor, full.anchor)

    def test_upsampled_preview_is_not_native_detail(self):
        self.assertFalse(has_detail((240, 640, 3), True))
        self.assertFalse(has_detail((240, 320, 3), False))
        self.assertTrue(has_detail((480, 640, 3), False))

    def test_reports_track_coverage_separately_from_confirmation(self):
        original = [[0, 0, [person()]], [1, 65, []]]
        crops = [[t, BLANK.hex(), [160,80], [person()]] for t in (0,65)]
        row = paired(original, crops, constant_weights(), True, None)
        self.assertEqual((row['attempts'], row['searches'], row['rescued'], row['refined']), (2,1,1,1))
        self.assertEqual([row[k+'_tracked'] for k in ('base','rescue','focus')], [1,2,2])
        self.assertEqual(row['rescue_trial'], 'fn')
        crops[1][0] = 50
        with self.assertRaises(ValueError):
            paired(original, crops, constant_weights(), True, None)

    @unittest.skipIf(cv2 is None, 'Desktop dependencies unavailable')
    def test_sensor_mapping_and_lossless_delta(self):
        image = np.full((480,720,3), 87, np.uint8)
        first = sensor_image(image, False)
        self.assertEqual(first.shape, (480,640,3))
        self.assertTrue(np.all(first[26:452] == 87))
        self.assertFalse(first[:26].any() or first[452:].any())
        second = first.copy()
        second[96:120, 25:42] = [19, 250, 41]
        inputs = [(n, [], None, frame) for n,frame in enumerate((first, second))]
        previous = 0
        for t, digest, chunks in pack(inputs):
            raw = zlib.decompress(b''.join(base64.b64decode(c) for c in chunks))
            rgb = np.frombuffer(raw, np.uint8).reshape((3,480,640)).copy()
            rgb[0] += rgb[1]
            rgb[2] += rgb[1]
            rgb += previous
            previous = rgb
            self.assertEqual(hashlib.sha256(rgb.tobytes()).digest(), digest)
            np.testing.assert_array_equal(rgb.transpose(1,2,0)[:,:,::-1], inputs[t][-1])

    def test_generated_camera_build_has_no_transport(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            params = root/'weights.json'
            params.write_text(json.dumps(dict(threshold=THRESHOLD, weights=constant_weights())))
            target = root/'live.py'
            with patch('build_focus.Engine') as engine:
                engine.return_value.params = params
                live(root, target, 'speed', 5)
                with self.assertRaises(FileExistsError):
                    live(root, target, 'speed', 5)
                with self.assertRaises(ValueError):
                    live(root, target, 'speed', 80)
            text = target.read_text()
            for forbidden in ('YbUart', 'uart.send', 'open(', 'from fall_logic import', 'from motion_review import'):
                self.assertNotIn(forbidden, text)
            for required in ('UART OFF', 'TEST_ONLY = True', 'def local_pose(', 'class PoseFocus:'):
                self.assertIn(required, text)
            for name in ('main.py','BOOT.py'):
                with self.assertRaises(ValueError):
                    write(root/name, text)

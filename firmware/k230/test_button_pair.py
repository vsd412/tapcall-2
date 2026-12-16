import hashlib
from pathlib import Path
import socket
import time
import unittest
from unittest.mock import MagicMock, patch

from button_pair import ButtonPair, seal_pair


class ButtonTests(unittest.TestCase):
    def setUp(self):
        self.key = bytes(range(16))
        self.pair = ButtonPair(self.key, 0)
        self.addCleanup(self.pair.close)
        self.sock = socket.create_connection(('127.0.0.1', self.pair.server.getsockname()[1]), 1)
        self.addCleanup(self.sock.close)
        self.body = b'TCP1' + b'\xcc' * 255 + b'\x11'

    def request(self):
        self.sock.sendall(self.body[:40])
        self.pair.step(0, False, False)
        self.assertIsNone(self.pair.tag)
        self.sock.sendall(self.body[40:])
        for _ in range(100):
            self.pair.step(100, False, False)
            if self.pair.tag:
                break
            time.sleep(.002)
        nonce = self.sock.recv(16)
        digest = hashlib.sha256(self.body + nonce).hexdigest().upper()
        self.assertEqual(self.pair.tag, digest[:5] + '-' + digest[5:10])
        self.assertEqual(16, len(nonce))

    def test_only_continuous_hold_can_approve(self):
        self.request()
        self.pair.step(200, True, False)
        self.pair.step(2150, False, False)
        self.pair.step(2200, True, False)
        self.pair.step(4199, True, False)
        self.sock.setblocking(False)
        with self.assertRaises(BlockingIOError):
            self.sock.recv(1)
        self.pair.step(4200, True, False)
        self.sock.settimeout(1)
        packet = self.sock.recv(256, socket.MSG_WAITALL)
        self.assertEqual(len(packet), 256)
        self.assertNotIn(self.key, packet)
        self.assertIsNone(self.pair.tag)
        self.assertEqual(b'', self.sock.recv(256))

    def test_timeout_and_busy_never_approve(self):
        self.request()
        self.pair.step(1000, True, False)
        self.pair.step(45100, True, False)
        self.assertIsNone(self.pair.tag)
        self.assertEqual(b'', self.sock.recv(256))

    def test_new_clip_cancels_pending_request(self):
        self.request()
        self.pair.step(1200, True, False)
        self.pair.step(3300, True, True)
        self.assertIsNone(self.pair.tag)
        self.assertEqual(b'', self.sock.recv(256))

    def test_cancel_on_disconnect_or_extra_input(self):
        self.request()
        self.sock.sendall(b'approve')
        self.assertTrue(self.pair.reader.poll(1000))
        self.pair.step(3000, True, False)
        self.assertIsNone(self.pair.tag)

    def test_invalid_modulus_and_preheld_key(self):
        for bad in [bytes(256), b'\xfe' * 256, b'\xff' * 255]:
            with self.assertRaises(ValueError):
                seal_pair(bad, bytes(32), self.key)
        self.sock.sendall(self.body)
        self.assertTrue(self.pair.listener.poll(1000))
        self.pair.step(100, True, False)
        if self.pair.peer is not None:
            self.assertTrue(self.pair.reader.poll(1000))
            self.pair.step(110, True, False)
        self.assertIsNone(self.pair.tag)
        self.assertLessEqual(len(self.sock.recv(256)), 16)

    def test_release_after_approval_does_not_open_menu(self):
        self.request()
        ns = dict(PhoneVideo=object, time=MagicMock())
        exec(Path(__file__).with_name('wifi_video.py').read_text(), ns)
        camera = object.__new__(ns['StandVideo'])
        camera.menu_requested = camera.release_key = False
        camera.button_pair = self.pair
        camera.server = MagicMock(claim=None)
        camera.menu_key = MagicMock()
        camera.menu_key.is_pressed.side_effect = [True, True, True, False, False]
        camera.video = MagicMock(kind=None)
        with patch('button_pair.seal_pair', return_value=bytes(256)):
            self.assertIn('Hold KEY', camera.menu_state(200)[0])
            self.assertEqual(camera.menu_state(2200), ('Release KEY', False))
            self.assertFalse(camera.menu_state(2300)[1])
            self.assertFalse(camera.menu_state(2400)[1])
            self.assertEqual(camera.menu_state(2500), ('KEY: Menu', False))
        self.assertFalse(camera.menu_requested)

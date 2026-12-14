import hashlib
import hmac
from pathlib import Path
import struct
import sys
import unittest
from unittest.mock import MagicMock, patch

from wifi_clip import ClipServer, clip_mac, same_tag


class PairTests(unittest.TestCase):
    def test_mac_and_comparison(self):
        key = bytes(range(16))
        data = bytes(range(256))
        expected = hmac.digest(key, data, hashlib.sha256)
        self.assertEqual(clip_mac(key, data), expected)
        self.assertTrue(same_tag(expected, expected))
        self.assertFalse(same_tag(expected, expected[:-1]))
        self.assertFalse(same_tag(expected, bytes(32)))

    def open_request(self, score, now, actual=100, bad=False):
        server = ClipServer(bytes(16), 0)
        self.addCleanup(server.close)
        server.announce(1, actual, 10)
        server.peer = MagicMock()
        server.challenge = b'TCV1' + bytes(16)
        server.phase = 'auth'
        server.deadline = now + 2000
        server.reader = MagicMock()
        server.pending = server.request = b''
        request = bytes([score])+bytes(16)
        key = bytes(32) if bad else clip_mac(server.key, b'client'+server.challenge+request)
        server.peer.recv.return_value = request + key
        with patch.dict(sys.modules, cryptolib=MagicMock()):
            server._step(now)
        return server

    def test_old_unrelated_and_test_events_fail_closed(self):
        for score, now, actual in [(255, 300, 100), (100, 300, 255), (1, 14, 100),
                                   (100, 4011, 100), (100, 1, 100)]:
            server = self.open_request(score, now, actual)
            self.assertFalse(server.event[3])
            self.assertEqual(server.pending, struct.pack('>II', 0, 1))
        denied = self.open_request(100, 400, bad=True)
        self.assertIsNone(denied.peer)
        self.assertFalse(denied.event[3])
        ping = self.open_request(0, 350)
        self.assertFalse(ping.event[3])
        self.assertEqual(ping.pending, bytes(8))

    def test_claim_pinned_across_upgrade_and_next_event(self):
        s = self.open_request(1, 250, 1)
        self.assertTrue(s.event[3])
        self.assertIs(s.claim, s.event)
        s.announce(1,100,600)
        self.assertIs(s.claim, s.event)
        self.assertTrue(s.event[3])
        s.publish(1,('00001-fall.mp4',1200,15000))
        s.announce(2,100,15200)
        s.publish(2,('00002-fall.mp4',900,11000))
        self.assertEqual(s.claim[4][0], '00001-fall.mp4')
        with patch('builtins.open',MagicMock()) as opened:
            s._step(15500)
            opened.assert_called_once_with('/data/tapcall/00001-fall.mp4','rb')
        self.assertEqual(s.pending,struct.pack('>II',1200,15000))

    def test_uart_fires_even_if_storage_and_wifi_are_down(self):
        namespace = dict(PhoneVideo=object)
        exec(Path(__file__).with_name('wifi_video.py').read_text(), namespace)
        adapter = namespace['StandVideo']
        recorder = object.__new__(adapter)
        recorder.uart = MagicMock()
        recorder.server = None
        recorder.emit('EVENT 1 test')
        recorder.uart.write.assert_not_called()
        recorder.emit('EVENT 2 fall')
        recorder.uart.write.assert_called_once_with(b'FALL:100\n')
        recorder.emit('EVENT 3 suspect')
        recorder.uart.write.assert_called_with(b'FALL:1\n')

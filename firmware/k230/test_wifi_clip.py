import hashlib
import hmac
from pathlib import Path
import struct
import sys
from types import ModuleType, SimpleNamespace
import unittest
from unittest.mock import MagicMock, patch

from stand_boot import open_camera_menu
from wifi_clip import ClipServer, clip_mac, same_tag


class WifiStartupTests(unittest.TestCase):
    def setUp(self):
        self.network = MagicMock()
        self.station = self.network.WLAN.return_value
        self.clock = MagicMock()
        self.saved = {'SSID': 'test', 'status': 1}
        self.config = MagicMock()
        self.config.get_section.return_value = self.saved
        config_module = MagicMock()
        config_module.Configuration.load_from_file.return_value = self.config
        modules = patch.dict(sys.modules, {
            'network': self.network,
            'ybUtils': ModuleType('ybUtils'),
            'ybUtils.Configuration': config_module,
        })
        modules.start()
        self.addCleanup(modules.stop)
        self.ns = dict(PhoneVideo=object, time=self.clock, ClipServer=MagicMock())
        exec(Path(__file__).with_name('wifi_video.py').read_text(), self.ns)

    def test_radio_silently_ignores_first_join_then_waits_for_dhcp(self):
        self.station.active.return_value = False
        self.station.isconnected.return_value = False
        self.station.ifconfig.side_effect = [('0.0.0.0',), ('192.168.1.2',)]

        def connect(*args):
            if self.station.connect.call_count == 2:
                self.station.isconnected.return_value = True

        self.station.connect.side_effect = connect
        self.assertEqual(self.ns['camera_wifi'](), (self.station, 'Wi-Fi starting'))
        self.assertEqual(self.station.connect.call_count, 2)
        self.station.active.assert_any_call(True)
        self.station.config.assert_called_with(auto_reconnect=True)
        self.clock.sleep_ms.assert_any_call(750)
        self.assertEqual(self.station.ifconfig.call_count, 2)

    def test_off_or_unconfigured_never_joins(self):
        self.saved['status'] = 0
        self.assertEqual(self.ns['camera_wifi'](), (None, 'Wi-Fi off'))
        self.saved.clear()
        self.assertEqual(self.ns['camera_wifi'](), (None, 'Wi-Fi setup needed'))
        self.network.WLAN.assert_not_called()

    def test_absent_network_returns_to_detection_without_runtime_joins(self):
        self.station.isconnected.return_value = False
        self.assertEqual(self.ns['camera_wifi'](), (self.station, 'Wi-Fi offline'))
        self.assertEqual(self.station.connect.call_count, 2)
        camera = object.__new__(self.ns['StandVideo'])
        camera.button_pair = camera.menu_key = None
        camera.station, camera.key = self.station, bytes(16)
        camera.server = camera.bound_ip = None
        self.station.reset_mock()
        camera.check_link()
        self.assertIsNone(camera.server)
        self.station.isconnected.return_value = True
        self.station.ifconfig.return_value = ('192.168.1.2',)
        factory = self.ns['ClipServer']
        initial, changed = MagicMock(), MagicMock()
        factory.side_effect = [OSError(), initial, changed]
        camera.check_link()
        self.assertIn('Video unavailable', camera.status)
        camera.check_link()
        camera.check_link()
        self.assertIs(camera.server, initial)
        self.station.ifconfig.return_value = ('192.168.1.3',)
        camera.check_link()
        self.assertEqual(camera.status, '192.168.1.3')
        initial.close.assert_called_once()
        self.station.isconnected.return_value = False
        camera.check_link()
        changed.close.assert_called_once()
        self.assertIsNone(camera.server)
        self.station.connect.assert_not_called()

    def test_menu_keeps_switch_and_connection_and_restores_hooks(self):
        vendor = ModuleType('ybMain')
        ui = vendor.main = ModuleType('ybMain.main')
        ui.config = self.config
        ui.ybnet = SimpleNamespace(sta=self.station)
        manager = ui.AppManager = lambda *args: SimpleNamespace(logic_wifi_status=0)
        init = ui.wlan_init = MagicMock()

        def start():
            instance = ui.AppManager(ui.config, None, None, None)
            self.assertEqual(instance.logic_wifi_status, self.saved['status'])
            ui.wlan_init()

        ui.start = start
        with patch.dict(sys.modules, {'ybMain': vendor, 'ybMain.main': ui}):
            for enabled, online in ((1, True), (0, False), (1, False)):
                self.saved['status'] = enabled
                self.station.isconnected.return_value = online
                open_camera_menu()
                self.assertIs(ui.AppManager, manager)
                self.assertIs(ui.wlan_init, init)
        self.station.connect.assert_called_once_with('test', '')
        self.station.disconnect.assert_not_called()
        init.assert_not_called()
        self.config.save_to_file.assert_not_called()


class PairTests(unittest.TestCase):
    def test_menu_waits_for_key_release_recording_and_transfer(self):
        clock = MagicMock()
        namespace = dict(PhoneVideo=object, time=clock)
        exec(Path(__file__).with_name('wifi_video.py').read_text(), namespace)
        adapter = namespace['StandVideo']
        camera = object.__new__(adapter)
        camera.button_pair = None
        camera.release_key = False
        camera.menu_key = MagicMock()
        camera.menu_key.is_pressed.side_effect = [False, True, False, True, True, False, False, False]
        camera.menu_requested = False
        camera.server = None
        camera.video = MagicMock(kind=None)
        camera.key = None
        screen = MagicMock()
        self.assertFalse(camera.overlay(screen, 0))
        self.assertFalse(camera.overlay(screen, 1))  # Switch bounce.
        self.assertFalse(camera.menu_requested)
        self.assertFalse(camera.overlay(screen, 2))  # Still pressed.
        self.assertTrue(camera.menu_requested)
        camera.video.kind = 'fall'
        self.assertFalse(camera.overlay(screen, 3))
        camera.video.kind = None
        camera.server = MagicMock(claim=object())
        self.assertFalse(camera.overlay(screen, 4))
        camera.server.claim = None
        self.assertTrue(camera.overlay(screen, 5))
        self.assertEqual(clock.sleep_ms.call_count, 2)

    def test_missing_or_failing_menu_key_keeps_monitoring(self):
        namespace = dict(PhoneVideo=object)
        exec(Path(__file__).with_name('wifi_video.py').read_text(), namespace)
        adapter = namespace['StandVideo']
        camera = object.__new__(adapter)
        camera.button_pair = None
        camera.release_key = False
        camera.menu_key = MagicMock()
        camera.menu_key.is_pressed.side_effect = OSError('key unavailable')
        self.assertEqual(camera.menu_state(), ('', False))
        self.assertIsNone(camera.menu_key)
        self.assertEqual(camera.menu_state(), ('', False))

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

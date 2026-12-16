"""Only included in stand recording builds. Credentials stay on the camera."""


def camera_address(station):
    if station is not None and station.isconnected():
        ip = station.ifconfig()[0]
        if ip and ip != '0.0.0.0':
            return ip
    return None


def camera_wifi():
    import network
    from ybUtils.Configuration import Configuration
    saved = Configuration.load_from_file('/sdcard/configs/sys_config.json').get_section('WLAN')
    if not saved or not saved.get('SSID'):
        return None, 'Wi-Fi setup needed'
    if not saved.get('status', 1):
        return None, 'Wi-Fi off'

    # This firmware can return from connect before the radio is ready.
    # Even on a Python thread, connect stalls inference. Do explicit joins
    # before the sensor starts, then leave reconnection to the WLAN driver.
    station = None
    for attempt in range(2):
        try:
            station = network.WLAN(network.STA_IF)
            if not station.active():
                station.active(True)
            try:
                station.config(auto_reconnect=True)
            except Exception:
                pass
            if camera_address(station):
                return station, 'Wi-Fi starting'
            if not station.isconnected():
                station.connect(saved['SSID'], saved.get('PASSWORD', ''))
            for _ in range(16):
                if camera_address(station):
                    return station, 'Wi-Fi starting'
                time.sleep_ms(200)
        except Exception:
            print('Wi-Fi join attempt failed', attempt + 1)
        if not attempt:
            time.sleep_ms(750)
    return station, 'Wi-Fi offline'


class StandVideo(PhoneVideo):
    def __init__(self, pre, suspects, trial):
        super().__init__('0'*32, pre, suspects, trial)
        self.server = self.uart = self.station = None
        self.next_link = 0
        self.bound_ip = None
        self.button_pair = None
        self.release_key = False
        self.key = None
        self.status = 'Video link unavailable'
        self.menu_key = None
        self.menu_requested = False
        if not trial:
            try:
                from ybUtils.YbKey import YbKey
                self.menu_key = YbKey()
            except Exception:
                print('Menu key unavailable')
        try:
            if not trial:
                from ybUtils.YbUart import YbUart
                self.uart = YbUart(baudrate=115200)
        except Exception:
            print('Stand serial unavailable')
        try:
            filename = '/data/tapcall.wifi'
            if 'tapcall.wifi' not in os.listdir('/data'):
                with open(filename, 'wb') as f:
                    f.write(os.urandom(16))
            with open(filename, 'rb') as f:
                self.key = f.read(17)
            if len(self.key) != 16:
                self.key = None
                return
            self.station, self.status = camera_wifi()
        except Exception:
            print('Video link offline. Local detection remains available.')

    def emit(self, body):
        parts = body.split()
        if parts[0] == 'EVENT':
            # 100 is the binary confirmation flag. 1 is below all legacy thresholds.
            # 255 is reserved for the wireless self-test and never goes over UART.
            score = {'fall':100, 'suspect':1, 'test':255}[parts[2]]
            if self.uart and score != 255:
                try:
                    self.uart.write(('FALL:%d\n' % score).encode())
                except Exception:
                    print('Stand alert unavailable')
            if self.server:
                self.server.announce(self.sequence, score, self.now)
        elif self.server and parts[0] in ('CLIP', 'MISSING'):
            clip = self.video.writer.published if parts[0] == 'CLIP' else False
            self.server.publish(self.sequence, clip)

    def close_server(self):
        if self.button_pair is not None:
            self.button_pair.close()
            self.button_pair = None
        server = self.server
        self.server = self.bound_ip = None
        if server is not None:
            try:
                server.close()
            except Exception:
                pass

    def check_link(self):
        try:
            ip = camera_address(self.station)
        except Exception:
            ip = None
        if not ip:
            self.close_server()
            self.status = 'Wi-Fi offline'
            return
        if ip != self.bound_ip:
            self.close_server()
        if self.server is None:
            try:
                self.server = ClipServer(self.key)
                self.bound_ip = ip
            except Exception:
                self.status = ip + '  Video unavailable'
                return
        self.status = ip
        if self.menu_key and self.button_pair is None:
            try:
                self.button_pair = ButtonPair(self.key)
            except Exception:
                # An unavailable pairing port must never disable video delivery.
                self.status = ip + '  Pairing unavailable'

    def update(self, t, confirmed, suspect):
        self.now = t
        state = super().update(t, confirmed, suspect)
        if self.station is not None and t >= self.next_link:
            self.next_link = t + 1500
            self.check_link()
        if self.server:
            try:
                self.server.step(t)
            except Exception:
                self.status = self.bound_ip + '  Video unavailable'
                self.close_server()
        return state + '  ' + self.status

    def menu_state(self, t=0):
        if self.menu_key is None:
            return '', False
        try:
            pressed = self.menu_key.is_pressed()
            if self.release_key:
                if not pressed:
                    self.release_key = False
                return 'Release KEY', False
            pair = self.button_pair
            if pair is not None:
                pending = pair.tag is not None
                busy = self.menu_requested or self.video.kind or self.server.claim is not None
                pair.step(t, pressed, busy)
                if pair.tag:
                    return 'Pair  %s    Hold KEY 2s' % pair.tag, False
                if pending and pressed:
                    self.release_key = True
                    return 'Release KEY', False
            if pressed and not self.menu_requested:
                time.sleep_ms(15)
                self.menu_requested = self.menu_key.is_pressed()
        except Exception:
            self.menu_key = None
            return '', False
        if not self.menu_requested:
            return 'KEY: Menu', False
        if self.video.kind:
            return 'Menu after saving', False
        if self.server and self.server.claim is not None:
            return 'Menu after transfer', False
        if pressed:
            return 'Release KEY', False
        return 'Opening menu', True

    def overlay(self, osd, t):
        label, ready = self.menu_state(t)
        if label:
            y = 442
            x = 630 - (12 * len(label) + 16)
            osd.draw_rectangle(x,y,630-x,32,color=(220,16,24,32),fill=True)
            osd.draw_string_advanced(x+8,y+4,18,label,color=(255,255,255,255))
        return ready

    def shutdown(self):
        # CameraVideo.fail() calls close() on card errors. UART must keep working.
        self.close_server()
        if self.uart:
            self.uart.deinit()
            self.uart = None

"""Only included in stand recording builds. Credentials stay on the camera."""


def camera_wifi():
    import network
    from ybUtils.Configuration import Configuration
    station = network.WLAN(network.STA_IF)
    if not station.isconnected():
        settings = Configuration.load_from_file('/sdcard/configs/sys_config.json').get_section('WLAN')
        if settings and settings.get('SSID'):
            station.connect(settings['SSID'], settings['PASSWORD'])
    return station


class StandVideo(PhoneVideo):
    def __init__(self, pre, suspects, trial):
        super().__init__('0'*32, pre, suspects, trial)
        self.server = self.uart = self.station = None
        self.next_link = 0
        self.show_until = 40000 if trial else 0
        self.key = None
        self.status = 'Wi-Fi offline'
        try:
            if not trial:
                from ybUtils.YbUart import YbUart
                self.uart = YbUart(baudrate=115200)
        except Exception:
            print('Stand serial unavailable')
        try:
            import binascii
            filename = '/data/tapcall.wifi'
            if 'tapcall.wifi' not in os.listdir('/data'):
                with open(filename, 'wb') as f:
                    f.write(os.urandom(16))
                self.show_until = 90000
            with open(filename, 'rb') as f:
                self.key = f.read(17)
            if len(self.key) != 16:
                self.key = None
                return
            self.code = binascii.hexlify(self.key).decode()
            self.station = camera_wifi()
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

    def update(self, t, confirmed, suspect):
        self.now = t
        state = super().update(t, confirmed, suspect)
        try:
            if self.station and t >= self.next_link:
                self.next_link = t + 3000
                if self.station.isconnected():
                    if not self.server:
                        self.server = ClipServer(self.key)
                    self.status = self.station.ifconfig()[0]
                else:
                    self.status = 'Wi-Fi offline'
                    if self.server:
                        self.server.close()
                        self.server = None
            if self.server:
                self.server.step(t)
        except Exception:
            self.status = 'Wi-Fi offline'
        return state + '  ' + self.status

    def overlay(self, osd, t):
        if not self.key or t >= self.show_until:
            return
        label = 'Pair  ' + ' '.join([self.code[i:i+4] for i in range(0,32,4)])
        osd.draw_rectangle(0,432,640,48,color=(230,16,24,32),fill=True)
        osd.draw_string_advanced(10,440,21,label,color=(255,255,255,255))

    def shutdown(self):
        # CameraVideo.fail() calls close() on card errors. UART must keep working.
        if self.server:
            self.server.close()
            self.server = None
        if self.uart:
            self.uart.deinit()
            self.uart = None

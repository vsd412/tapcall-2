"""USB session adapter. Included only in the phone build by build_recording."""


class PhoneVideo(CameraVideo):
    def __init__(self, session, pre, suspects, trial):
        if len(session) != 32 or any(c not in '0123456789abcdef' for c in session):
            raise ValueError('Start recording from the paired phone')
        if pre not in (5, 10) or type(suspects) != bool or type(trial) != bool:
            raise ValueError('Invalid session options')
        super().__init__(pre, 10, suspects, 15 if trial else 0)
        writer = self.video.writer
        writer.width, writer.height, writer.bitrate = 320, 240, 80
        self.next_preview = None
        self.session = session
        self.sequence = self.sent = 0
        self.previous = self.active = False
        self.kind = None

    def emit(self, body):
        print('TC1 ' + self.session + ' ' + body)

    def publish(self):
        if self.video.saved != self.sent:
            self.sent = self.video.saved
            name, length, duration = self.video.writer.published
            self.emit('CLIP %d %s %d %d' % (self.sequence, name, length, duration))
            self.kind = None

    def update(self, t, confirmed, suspect):
        if not self.active:
            self.active = True
            self.emit('READY')
        if self.test_mode:
            if self.test_at and t >= self.test_at * 1000:
                self.sequence = 1
                self.emit('EVENT 1 test')
            state = super().update(t, False, False)
            self.publish()
            return state
        # Report immediately, even if the card is full. A later upgrade keeps its event ID.
        rising = suspect and not self.previous and self.video.suspects
        self.previous = suspect
        if self.kind is None and (confirmed or rising):
            self.sequence += 1
            self.kind = 'fall' if confirmed else 'suspect'
            self.emit('EVENT %d %s' % (self.sequence, self.kind))
        elif self.kind == 'suspect' and confirmed:
            self.kind = 'fall'
            self.emit('EVENT %d fall' % self.sequence)
        state = super().update(t, confirmed, suspect)
        self.publish()
        if self.kind and not self.video.kind:
            self.emit('MISSING %d' % self.sequence)
            self.kind = None
        return state

    def end_window(self):
        super().end_window()
        self.publish()
        self.emit('END')

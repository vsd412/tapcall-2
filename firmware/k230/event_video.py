"""Bounded H.264 pre-roll and incremental event writes. Time is in microseconds."""


class EventVideo:
    def __init__(self, writer, pre=10, post=10, suspects=False, limit=1400000):
        if not 1 <= pre <= 15 or not 1 <= post <= 30:
            raise ValueError('Expected 1-15 seconds before and 1-30 seconds after')
        self.writer = writer
        self.pre = pre * 1000000
        self.post = post * 1000000
        self.suspects = suspects
        self.limit = limit
        self.groups = []
        self.size = self.peak = self.frames = self.gap = 0
        self.last = None
        self.was_suspect = False
        self.saved = 0
        self._reset()

    def _reset(self):
        self.pending = []
        self.until = self.start = None
        self.kind = None

    def append(self, stamp, data, key):
        # Only complete groups starting with parameter sets and an IDR can be replayed.
        if self.last is not None:
            delta = stamp - self.last
            if delta <= 0:
                raise ValueError('Video clock did not advance')
            self.gap = max(self.gap, delta)
            if delta > 500000:
                if self.kind:
                    raise ValueError('Video stalled during event')
                self.groups = []
                self.size = 0
        self.last = stamp
        self.frames += 1
        if key:
            self.groups.append([stamp, 0, []])
        if not self.groups:
            return
        frame = (stamp, data)
        group = self.groups[-1]
        group[1] += len(data)
        group[2].append(frame)
        self.size += len(data)
        while ((len(self.groups) > 1 and self.groups[1][0] <= stamp - self.pre)
               or self.size > self.limit):
            if self.pending and (len(self.groups) == 1 or self.pending[0][0] < self.groups[1][0]):
                if self.size > self.limit:
                    raise MemoryError('Video writer fell behind')
                break
            self.size -= self.groups.pop(0)[1]
        self.peak = max(self.peak, self.size)
        if self.kind:
            if not self.groups:
                raise MemoryError('Video writer fell behind')
            self.pending.append(frame)

    def signal(self, confirmed=False, suspect=False, test=False):
        rising = suspect and not self.was_suspect
        self.was_suspect = suspect
        if not self.groups:
            return
        if test:
            kind = 'test'
        elif confirmed:
            kind = 'fall'
        elif self.suspects and rising:
            kind = 'suspect'
        else:
            return
        if self.kind:
            # Several checks can fire on one fall. Keep one file and upgrade its label.
            if self.kind == 'suspect' and confirmed:
                self.kind = 'fall'
                self.until = self.last + self.post
            return
        self.start = self.groups[0][0]
        self.until = self.last + self.post
        self.kind = kind
        for group in self.groups:
            self.pending.extend(group[2])
        self.writer.begin()
        print('Video event', kind, 'pre ms', (self.last-self.start)//1000)

    def step(self):
        # One write per step lets the caller bound SD work per inference.
        if not self.pending:
            return False
        stamp, data = self.pending.pop(0)
        self.writer.write(stamp-self.start, data)
        if stamp >= self.until:
            self._finish()
        return True

    def _finish(self):
        if self.kind:
            self.writer.finish(self.kind)
            self.saved += 1
            self._reset()

    def end_window(self):
        # At normal timeout detection has stopped. Preserve a late event even
        # if only part of the requested post-roll was available.
        while self.step():
            pass
        self._finish()

    def close(self):
        self.groups = []
        self.size = 0
        active = self.kind
        self._reset()
        if active:
            self.writer.abort()

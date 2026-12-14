"""One fresh clip per BLE event. A nonblocking socket is serviced by the camera loop."""
import hashlib
import os
import select
import socket
import struct
import time


class ClipMac:
    # The camera firmware includes sha256 but not hmac. All keys are 16 or 32 bytes.
    def __init__(self, key):
        block = key + bytes(64-len(key))
        self.inner = hashlib.sha256(bytes([v ^ 0x36 for v in block]))
        self.outer = hashlib.sha256(bytes([v ^ 0x5c for v in block]))

    def finish(self):
        self.outer.update(self.inner.digest())
        return self.outer.digest()


def clip_mac(key, value):
    m = ClipMac(key)
    m.inner.update(value)
    return m.finish()


def same_tag(a, b):
    if len(a) != len(b):
        return False
    diff = 0
    for i in range(len(a)):
        diff |= a[i] ^ b[i]
    return diff == 0


class ClipServer:
    def __init__(self, key, port=39462):
        if len(key) != 16:
            raise ValueError('Pair the camera')
        self.key = key
        self.peer = self.file = self.event = self.claim = None
        self.server = socket.socket()
        self.server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.server.bind(('0.0.0.0', port))
        self.server.listen(2)
        self.server.setblocking(False)
        self.listener = select.poll()
        self.listener.register(self.server, select.POLLIN)

    def announce(self, seq, score, now):
        # An upgrade extends the same recording. Never reassign a claimed socket.
        if self.event and self.event[0] == seq:
            self.event[1:3] = [score, now]
        else:
            self.event = [seq, score, now, False, None]

    def publish(self, seq, clip):
        if self.event and self.event[0] == seq:
            self.event[4] = clip

    def drop(self):
        for stream in (self.peer, self.file):
            if stream:
                try:
                    stream.close()
                except OSError:
                    pass
        self.peer = self.file = self.claim = self.pending = self.cipher = None

    def close(self):
        self.drop()
        self.server.close()

    def step(self, now):
        try:
            self._step(now)
        except OSError as err:
            if not err.args or err.args[0] not in (11, 35, 110, 116):
                self.drop()
        except Exception:
            self.drop()

    def _step(self, now):
        if not self.peer:
            if not self.listener.poll(0):
                return
            self.peer, _ = self.server.accept()
            self.peer.setblocking(False)
            self.reader = select.poll()
            self.reader.register(self.peer, select.POLLIN)
            self.deadline = now+2400
            self.challenge = b'TCV1'+os.urandom(16)
            self.pending = self.challenge
            self.request = b''
            self.phase = 'auth'
        if now > self.deadline:
            self.drop()
            return
        if self.pending:
            count = self.peer.send(self.pending)
            if not count:
                self.drop()
                return
            self.pending = self.pending[count:]
            if self.pending:
                return
        if self.phase == 'auth':
            if not self.reader.poll(0):
                return
            data = self.peer.recv(49-len(self.request))
            if not data:
                self.drop()
                return
            self.request += data
            if len(self.request) != 49:
                return
            transcript = self.challenge+self.request[:17]
            if not same_tag(clip_mac(self.key, b'client'+transcript), self.request[17:]):
                self.drop()
                return
            self.mac = ClipMac(clip_mac(self.key, b'server'+transcript))
            score = self.request[0]
            if score == 0:
                self.reply(0, 0)
                return
            event = self.event
            if (not event or score != event[1] or event[3] or
                    not 0 <= now-event[2] <= 4000):
                self.reply(0, 1)
                return
            import cryptolib
            self.cipher = cryptolib.aes(clip_mac(self.key, b'video'+transcript)[:16],
                                        cryptolib.MODE_CTR, bytes(16))
            self.claim = event
            event[3] = True
            self.phase = 'wait'
            self.deadline = now+30000
        if self.phase == 'wait':
            clip = self.claim[4]
            if clip is None:
                return
            if not clip:
                self.reply(0, 1)
                return
            name, length, ms = clip
            if not 16 <= length <= 4000000 or not 1 <= ms <= 60000:
                self.reply(0, 1)
                return
            self.file = open('/data/tapcall/'+name, 'rb')
            self.reply(length, ms)
        elif self.phase == 'file':
            if self.remaining:
                block = self.file.read(min(self.remaining, 8192))
                if not block:
                    self.drop()
                    return
                self.remaining -= len(block)
                self.pending = self.cipher.encrypt(block)
                self.mac.inner.update(self.pending)
            else:
                self.pending = self.mac.finish()
                self.phase = 'done'
        elif self.phase == 'done':
            self.drop()

    def reply(self, size, ms):
        self.phase = 'file'
        self.remaining = size
        self.pending = struct.pack('>II', size, ms)
        self.mac.inner.update(self.pending)

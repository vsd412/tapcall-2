"""Local enrollment. Only a fresh KEY hold releases the encrypted response."""
import binascii
import hashlib
import os
import select
import socket


def pair_mask(value, seed):
    # MGF1-SHA256, RFC 8017 B.2.1. Both masks use fewer than 256 blocks.
    output = bytearray(value)
    for start in range(0, len(value), 32):
        block = hashlib.sha256(seed + bytes((0, 0, 0, start // 32))).digest()
        for i in range(min(32, len(value) - start)):
            output[start + i] ^= block[i]
    return bytes(output)


def seal_pair(modulus, digest, key):
    # RFC 8017 7.1.1, fixed RSA-2048, exponent 65537, empty OAEP label.
    # Bind the existing 16-byte clip key to this request and camera nonce.
    if len(modulus) != 256 or modulus[0] < 128 or not modulus[-1] & 1:
        raise ValueError('Invalid phone key')
    if len(digest) != 32 or len(key) != 16:
        raise ValueError('Invalid pairing input')
    seed = os.urandom(32)
    db = hashlib.sha256(b'').digest() + bytes(142) + b'\x01' + digest + key
    masked = pair_mask(db, seed)
    encoded = b'\x00' + pair_mask(seed, masked) + masked
    result = pow(int.from_bytes(encoded, 'big'), 65537, int.from_bytes(modulus, 'big'))
    return result.to_bytes(256, 'big')


class ButtonPair:
    """Separate nonblocking port so a pending request never occupies the clip socket."""
    def __init__(self, key, port=39463):
        self.key = key
        self.peer = self.tag = None
        self.server = socket.socket()
        try:
            self.server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            self.server.bind(('0.0.0.0', port))
            self.server.listen(1)
            self.server.setblocking(False)
            self.listener = select.poll()
            self.listener.register(self.server, select.POLLIN)
        except Exception:
            self.server.close()
            raise

    def reset(self):
        if self.peer is not None:
            try:
                self.peer.close()
            except OSError:
                pass
        self.peer = self.tag = self.reader = self.held = None
        self.request = self.pending = self.digest = b''

    def close(self):
        self.reset()
        self.server.close()

    def step(self, now, pressed, busy):
        try:
            self._step(now, pressed, busy)
        except OSError as err:
            if not err.args or err.args[0] not in (11, 35, 110, 116):
                self.reset()
        except Exception:
            self.reset()

    def _step(self, now, pressed, busy):
        if self.peer is None:
            if not self.listener.poll(0):
                return
            self.peer, _ = self.server.accept()
            self.peer.setblocking(False)
            self.reader = select.poll()
            self.reader.register(self.peer, select.POLLIN)
            self.deadline = now + 3000
            self.request = self.pending = b''
            self.phase = 'request'
        if busy or now >= self.deadline:
            self.reset()
            return
        if self.phase == 'request':
            if not self.reader.poll(0):
                return
            data = self.peer.recv(260 - len(self.request))
            if not data:
                self.reset()
                return
            self.request += data
            if len(self.request) < 260:
                return
            if (self.request[:4] != b'TCP1' or self.request[4] < 128 or
                    not self.request[-1] & 1):
                self.reset()
                return
            self.pending = os.urandom(16)
            self.digest = hashlib.sha256(self.request + self.pending).digest()
            self.phase = 'nonce'
        if self.phase == 'wait':
            if self.reader.poll(0):
                # Disconnect or unsolicited data cancels the request.
                self.reset()
                return
            if not pressed:
                self.held = None
                return
            if self.held is None:
                self.held = now
                return
            if now - self.held < 2000:
                return
            self.pending = seal_pair(self.request[4:], self.digest, self.key)
            self.phase = 'sealed'
            self.tag = None
            self.deadline = now + 2500
        if self.pending:
            n = self.peer.send(self.pending)
            if not n:
                self.reset()
                return
            self.pending = self.pending[n:]
            if self.pending:
                return
            if self.phase == 'sealed' or pressed:
                self.reset()
                return
            self.phase = 'wait'
            self.deadline = now + 45000
            self.held = None
            label = binascii.hexlify(self.digest[:5]).decode().upper()
            self.tag = label[:5] + '-' + label[5:]

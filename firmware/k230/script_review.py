"""Per-clip comparison with an explicitly selected local Python detector."""
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time


@dataclass(frozen=True)
class Script:
    name: str
    source: str

    @classmethod
    def read(cls, path):
        if path.suffix.lower() != '.py' or not path.is_file() or path.stat().st_size > 262144:
            raise ValueError('请选择不超过 256 KB 的单个 Python 脚本。')
        return cls(path.name, path.read_text(encoding='utf-8-sig'))

    @property
    def digest(self):
        return hashlib.sha256(self.source.encode()).hexdigest()

    def run(self, frames, cancel=lambda: False, timeout=8):
        if sys.platform != 'darwin':
            raise ValueError('脚本对比需要本机系统的隔离环境。')
        # No user filenames in the child process. Use a bounded file for output
        # so even a noisy script cannot fill a pipe or the viewer's memory.
        with tempfile.TemporaryFile() as data, tempfile.TemporaryFile() as result:
            data.write(json.dumps(self.source).encode() + b'\n')
            for t, poses, grid in frames:
                if cancel():
                    raise InterruptedError
                data.write(json.dumps([t, poses, grid.hex()], allow_nan=False).encode() + b'\n')
            data.seek(0)
            with subprocess.Popen([sys.executable, '-ISB', str(Path(__file__).resolve())],
                                  cwd='/', env={}, stdin=data, stdout=result,
                                  stderr=subprocess.DEVNULL) as proc:
                deadline = time.monotonic() + timeout
                try:
                    while proc.poll() is None:
                        if cancel():
                            raise InterruptedError
                        if time.monotonic() > deadline:
                            raise ValueError('脚本运行超时')
                        time.sleep(.02)
                finally:
                    if proc.poll() is None:
                        proc.kill()
                result.seek(0)
                raw = result.read(16385)
                if raw.startswith(b'!'):
                    raise ValueError(raw[1:401].decode(errors='replace'))
                if proc.returncode or len(raw) != len(frames)+1 or raw[:1] != b'+' or set(raw[1:])-set(b'01'):
                    raise ValueError('脚本未完成，请检查隔离环境或资源用量。')
                return [value == ord('1') for value in raw[1:]]


def worker():
    # Load permitted standard helpers before locking down filesystem access.
    import collections, ctypes, math, resource, statistics
    output = sys.stdout.buffer
    sys.stdout = sys.stderr
    resource.setrlimit(resource.RLIMIT_FSIZE, (16384, 16384))
    resource.setrlimit(resource.RLIMIT_CPU, (6, 6))
    sandbox = ctypes.CDLL('/usr/lib/libsandbox.1.dylib')
    if sandbox.sandbox_init(b'(version 1)(deny default)', 0, None) != 0:
        raise RuntimeError('无法启用脚本隔离')
    source = json.loads(sys.stdin.buffer.readline())
    scope = {'__name__': 'local_detector'}
    exec(compile(source, '<detector>', 'exec'), scope)
    detect = scope.get('detect')
    if not callable(detect):
        if not callable(scope.get('PoseFallDetector')):
            raise ValueError('请提供 detect(t_ms, people, grid) 或 PoseFallDetector 类。')
        model = scope['PoseFallDetector']()

        def detect(t, people, grid):
            return bool(model.update(people, t/1000)['triggered_event'])

    bits = bytearray(b'+')
    for line in sys.stdin.buffer:
        t, people, grid = json.loads(line)
        hit = detect(t, people, bytes.fromhex(grid))
        if type(hit) is not bool:
            raise TypeError('detect 必须返回 True 或 False。')
        bits.extend(b'1' if hit else b'0')
    output.write(bits)


if __name__ == '__main__':
    try:
        worker()
    except Exception as exc:
        sys.__stdout__.buffer.write(('!' + type(exc).__name__ + ' ' + str(exc)[:240]).encode())

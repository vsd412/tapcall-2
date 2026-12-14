"""Build a UART-free IDE replay with lossless RGB input for the onboard model."""
import argparse
import base64
import hashlib
import inspect
import json
import zlib
from pathlib import Path

from build_standalone import render


def play_rgb(name, records, landing=None, relative=None):
    """This function runs on the camera. Use recording times, even during slow I/O."""
    import binascii
    import deflate
    import hashlib
    import io

    def show(lines):
        w, h = pl.get_display_size()
        osd = pl.osd_img
        osd.clear()
        osd.draw_rectangle(0, 0, w, h, color=(255, 10, 20, 30), fill=True)
        for i, row in enumerate(lines):
            osd.draw_string_advanced(8, 6+26*i, 18, row[:56], color=(255, 200, 240, 255))
        pl.show_image()

    detector = PoseFallDetector()
    shadow = ShadowMonitor(SHADOW_WEIGHTS)
    review = MotionReview()
    title = 'RGB board replay  UART OFF'
    lines = [title, name]
    pl = PipeLine(rgb888p_size=[640, 480], display_size=[640, 480], display_mode="lcd")
    app = None
    try:
        pl.create(to_ide=True)
        show(lines)
        app = PoseApp()
        app.configure()
        previous = None
        frame = np.zeros((3, 480, 640), dtype=np.uint8)
        boxes = tracked = count = 0
        first_rule = first_nn = first_review = -1
        first_extra = -1
        extra_kind = ''
        first_relative = -1
        relative_kind = ''
        tracked_times = []
        pose_ms = verify_ms = 0
        kind = ''
        for t, digest, chunks in records:
            buf = bytearray()
            for chunk in chunks:
                buf.extend(binascii.a2b_base64(chunk))
            with deflate.DeflateIO(io.BytesIO(buf), deflate.ZLIB) as stream:
                raw = stream.read()
            rgb = np.frombuffer(raw, dtype=np.uint8).reshape((3, 240, 320))
            if previous is not None:
                rgb += previous
            if hashlib.sha256(rgb.tobytes()).digest() != digest:
                raise ValueError('RGB mismatch at %d ms, %d bytes' % (t, len(rgb.tobytes())))
            previous = rgb.copy()
            for y in range(2):
                for x in range(2):
                    frame[:, y::2, x::2] = rgb
            started = time.ticks_ms()
            n, people = parse_people(app.run(frame))
            pose_ms += time.ticks_diff(time.ticks_ms(), started)
            result = detector.update(people, t/1000)
            rows = result['tracks']
            _, last = shadow.update(detector.tracks, rows, t)
            grid = sample_grid(frame)
            signal = review.update(t, detector.tracks, rows, grid, last == t)
            if landing is not None:
                started = time.ticks_ms()
                extra = landing.update(t, detector.tracks, rows, grid, signal)
                verify_ms += time.ticks_diff(time.ticks_ms(), started)
                if rows:
                    tracked_times.append(t)
                if extra and first_extra < 0:
                    first_extra, extra_kind = t, extra[0]
            if relative is not None:
                hit = relative.update(t, detector.tracks, rows, grid)
                if hit and first_relative < 0:
                    first_relative, relative_kind = t, hit
            count += 1
            boxes += int(n > 0)
            tracked += int(bool(rows))
            if first_rule < 0 and result['triggered_event']:
                first_rule = t
            if first_nn < 0 and last == t:
                first_nn = t
            if first_review < 0 and signal:
                first_review, kind = t, signal
            if count % 8 == 0:
                show(lines + ['Frames %d / %d' % (count, len(records))])
            gc.collect()
        lines += ['RGB verified %d   Boxes %d   Tracks %d' % (count, boxes, tracked),
                  'Rule %d ms   NN %d ms' % (first_rule, first_nn),
                  'Review %d ms  %s' % (first_review, kind)]
        if landing is not None:
            print('Tracked times (ms)', tracked_times)
            lines.append('Extra %d ms  %s' % (first_extra, extra_kind))
            lines.append('Pose total %d ms, extra total %d ms' % (pose_ms, verify_ms))
        if relative is not None:
            lines.append('Relative %d ms  %s' % (first_relative, relative_kind))
        lines.append('Done. -1 means no signal.')
    except Exception as exc:
        lines.append('Error ' + repr(exc))
        raise
    finally:
        try:
            for line in lines:
                print(line)
            for _ in range(6):
                show(lines)
                time.sleep_ms(180)
        finally:
            if app:
                app.deinit()
            pl.destroy()
            gc.collect()
            nn.shrink_memory_pool()


def pack_frames(frames):
    """Compress the exact 320x240 BGR samples used for desktop inference."""
    previous = None
    for t, image in frames:
        if image.shape != (240, 320, 3):
            raise ValueError('Expected a 320x240 BGR frame')
        rgb = image[:, :, ::-1].transpose(2, 0, 1)
        digest = hashlib.sha256(rgb.tobytes()).digest()
        delta = rgb if previous is None else rgb - previous
        previous = rgb.copy()
        data = zlib.compress(delta.tobytes())
        chunks = [base64.b64encode(data[j:j+6000]) for j in range(0, len(data), 6000)]
        yield t, digest, chunks


def preview_frames(video, times, start, stop, stride):
    import cv2
    cap = cv2.VideoCapture(str(video))
    try:
        for i in range(stop):
            ok, image = cap.read()
            if not ok or image.shape != (240, 640, 3):
                raise ValueError('Invalid preview at frame %d' % i)
            if i < start or (i-start) % stride:
                continue
            yield times[i], image[:, 320:]
    finally:
        cap.release()


def encode_frames(video, times, start, stop, stride):
    return pack_frames(preview_frames(video, times, start, stop, stride))


def build_rgb(root, weights, clips, cache, name, start, stop, stride, landing=False):
    data = json.loads((cache/(name+'.json')).read_text())
    times = data['times_ms']
    stop = len(times) if stop is None else stop
    if not 0 <= start < stop <= len(times) or stride <= 0:
        raise ValueError('Invalid frame range')
    if any(t <= s for s, t in zip(times, times[1:])):
        raise ValueError('Invalid frame timestamps')
    records = encode_frames(clips/(name+'-cam0.mp4'), times, start, stop, stride)
    tag = '%s_%d_%d_%d' % (name, start, stop, stride)
    if landing:
        tag = 'landing_'+tag
    return write_replay(root/('rgb_'+tag+'.py'), weights, tag, records, landing=landing)


def write_replay(target, weights, tag, records, max_bytes=None, landing=False, relative=False):
    if relative and not landing:
        raise ValueError('Relative comparison needs the landing baseline')
    if target.name.lower() in ('main.py', 'boot.py'):
        raise ValueError('Choose a test filename outside the boot path')
    _, source = render(target.parent, weights, motion=True)
    if source.count('def draw(osd,') != 1 or 'TEST_ONLY = True' not in source:
        raise ValueError('Expected a camera test script')
    # Share preprocessing, pose parsing and decision code. Exclude all UART and live logic.
    source = source.split('def draw(osd,')[0]
    if landing:
        extra = Path(__file__).with_name('landing_evidence.py').read_text()
        source += extra.replace('from motion_review import motion_stats\n', '') + '\n'
    if relative:
        extra = Path(__file__).with_name('relative_review.py').read_text()
        source += extra.replace('from motion_review import motion_stats\n', '') + '\n'
    source += inspect.getsource(play_rgb)
    if 'uart.send' in source or 'YbUart' in source:
        raise ValueError('Unexpected UART code')
    source += '\n\nif __name__ == "__main__":\n    play_rgb(%r, [\n' % tag
    entries = []
    for t, digest, chunks in records:
        entries.append('        (%d, %r, [\n%s\n        ]),\n' %
                       (t, digest, '\n'.join('            %r,' % chunk for chunk in chunks)))
    checks = ', LandingEvidence()' if landing else ''
    if relative:
        checks += ', RelativeReview()'
    source += ''.join(entries) + '    ]' + checks + ')\n'
    if max_bytes and len(source.encode()) > max_bytes:
        raise OverflowError('Replay too large for the IDE')
    compile(source, str(target), 'exec')
    target.write_text(source)
    print(target, len(entries), 'frames,', len(source), 'bytes')
    return target


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('test_dir', type=Path)
    parser.add_argument('weights', type=Path)
    parser.add_argument('clips', type=Path)
    parser.add_argument('cache', type=Path)
    parser.add_argument('name')
    parser.add_argument('--start', type=int, default=0, help='Zero-based first frame')
    parser.add_argument('--stop', type=int, help='Exclusive frame limit')
    parser.add_argument('--stride', type=int, default=2)
    parser.add_argument('--landing', action='store_true', help='Compare the experimental landing check')
    args = parser.parse_args()
    build_rgb(args.test_dir, args.weights, args.clips, args.cache,
              args.name, args.start, args.stop, args.stride, args.landing)

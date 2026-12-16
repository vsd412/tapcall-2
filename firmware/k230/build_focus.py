"""Generate temporary UART-free camera tests and 640x480 replay comparisons."""
import argparse
import base64
import hashlib
import inspect
from itertools import islice
from pathlib import Path
import zlib

from build_standalone import render
from cross_scene import external_entries
from focus_eval import frames
from video_library import discover, observations
from video_review import Engine


def local_pose(app, image, region):
    # Native RGB planar crop. No second model and no resize or border correction.
    left, top = region
    patch = image[:, top:top+320, left:left+320].copy().reshape((1, 3, 320, 320))
    tensor = nn.from_numpy(patch)
    app.kpu.set_input_tensor(0, tensor)
    app.kpu.run()
    output = app.kpu.get_output_tensor(0)
    raw = aidemo.person_kp_postprocess(output.to_numpy(), [320, 320], [320, 320], 0.35, 0.40)
    return parse_people(raw)[1]


class FocusReview:
    def __init__(self):
        self.rules = PoseFallDetector()
        self.shadow = ShadowMonitor(SHADOW_WEIGHTS)
        self.motion = MotionReview()
        self.landing = LandingEvidence()
        self.relative = RelativeReview()
        self.first = [-1, -1, -1]
        self.tracked = self.cost = 0

    def update(self, t, people, grid):
        start = time.ticks_ms()
        result = self.rules.update(people, t/1000)
        tracks = self.rules.tracks
        rows = result['tracks']
        self.tracked += int(bool(rows))
        _, last = self.shadow.update(tracks, rows, t)
        cue = self.motion.update(t, tracks, rows, grid, last == t)
        hit = self.landing.update(t, tracks, rows, grid, cue)
        extra = self.relative.update(t, tracks, rows, grid)
        self.confirmed = bool(result['triggered_event'] or hit or extra)
        for i, value in enumerate((result['triggered_event'], hit, extra)):
            if value and self.first[i] < 0:
                self.first[i] = t
        self.cost += time.ticks_diff(time.ticks_ms(), start)
        return result


def decode_rgb(records):
    import binascii
    import deflate
    import hashlib
    import io

    previous = None
    for stamp, digest, chunks in records:
        buf = bytearray()
        for chunk in chunks:
            buf.extend(binascii.a2b_base64(chunk))
        with deflate.DeflateIO(io.BytesIO(buf), deflate.ZLIB) as stream:
            raw = stream.read()
        rgb = np.frombuffer(raw, dtype=np.uint8).reshape((3, 480, 640))
        rgb[0] += rgb[1]
        rgb[2] += rgb[1]
        if previous is not None:
            rgb += previous
        if hashlib.sha256(rgb.tobytes()).digest() != digest:
            raise ValueError('Frame mismatch at %d ms' % stamp)
        previous = rgb
        yield stamp, rgb


def benchmark(app, records):
    focus = PoseFocus()
    base, rescue, refined = FocusReview(), FocusReview(), FocusReview()
    count = calls = searches = recovered = changed = 0
    full_ms = crop_ms = plan_ms = search_ms = 0
    for t, image in decode_rgb(records):
        t0 = time.ticks_ms()
        _, people = parse_people(app.run(image))
        grid = sample_grid(image)
        t1 = time.ticks_ms()
        full_ms += time.ticks_diff(t1, t0)
        region = focus.plan(t, people, grid)
        t2 = time.ticks_ms()
        plan_ms += time.ticks_diff(t2, t1)
        chosen = people
        if region:
            calls += 1
            chosen = focus.choose(people, region, local_pose(app, image, region))
        cost = time.ticks_diff(time.ticks_ms(), t2)
        crop_ms += cost
        full = base.update(t, people, grid)
        missing = not full['tracks']
        if missing and region:
            searches += 1
            search_ms += cost
        changed += int(chosen is not people)
        recovered += int(missing and chosen is not people)
        rescue.update(t, chosen if missing else people, grid)
        refined.update(t, chosen, grid)
        count += 1
        gc.collect()
    print('Verified calls searches recovered changed', count, calls, searches, recovered, changed)
    print('Full plan crop search ms', full_ms, plan_ms, crop_ms, search_ms)
    for name, mode in (('Base', base), ('Rescue', rescue), ('Focus', refined)):
        print(name, 'tracks rule landing relative cost', mode.tracked, *mode.first, mode.cost)


def live_window(pl, app, mode, seconds, recorder=None):
    """Run one camera diagnostic. Only a separate video build passes a recorder."""
    review = FocusReview()
    focus = PoseFocus(rescue_only=mode == 'rescue')
    size = pl.get_display_size()
    started = time.ticks_ms()
    count = attempts = tracked = accepted = 0
    event = -5000
    prev = 0
    gaps = []
    if recorder:
        os.exitpoint(os.EXITPOINT_ENABLE)
    last_tick = started
    elapsed_ms = 0
    while seconds == 0 or time.ticks_diff(time.ticks_ms(), started) < seconds*1000:
        if recorder:
            os.exitpoint()
        image = pl.get_frame()
        if image is None:
            continue
        tick = time.ticks_ms()
        elapsed_ms += time.ticks_diff(tick, last_tick)
        last_tick = tick
        t = elapsed_ms
        if prev:
            if seconds:
                gaps.append(t-prev)
        prev = t
        _, people = parse_people(app.run(image))
        grid = sample_grid(image)
        region = focus.plan(t, people, grid) if mode in ('rescue', 'focus') else None
        chosen = people
        if region:
            attempts += 1
            chosen = focus.choose(people, region, local_pose(app, image, region))
            accepted += int(chosen is not people)
        elif mode == 'load':
            # Cost of two model passes per frame, ignoring the artificial second result.
            attempts += 1
            local_pose(app, image, (160, 80))
        result = review.update(t, chosen, grid)
        if review.confirmed:
            event = t
        count += 1
        tracked += int(bool(result['tracks']))
        label = ('TEST FALL' if seconds else 'FALL') if t-event < 2500 else mode
        elapsed = t
        draw(pl.osd_img, chosen, result, count*1000/max(1, elapsed), label, size)
        if region:
            w, h = size
            color = (255, 100, 255, 170) if chosen is not people else (255, 255, 220, 80)
            pl.osd_img.draw_rectangle(int(region[0]*w/640), int(region[1]*h/480),
                                      int(w/2), int(320*h/480), color=color, thickness=2)
        if recorder:
            suspect = result['status'] == 'FALL_CANDIDATE' or review.motion.last_hit == t
            state = recorder.update(t, review.confirmed, suspect)
            if seconds:
                state += '   %ds left' % max(0, seconds - t//1000)
        else:
            state = '%s   %d/%d' % (mode, accepted, attempts)
        transport = 'UART OFF'
        open_menu = False
        if recorder and hasattr(recorder, 'overlay'):
            open_menu = recorder.overlay(pl.osd_img, t) is True
            if recorder.uart:
                transport = 'STAND'
        pl.osd_img.draw_string_advanced(6, 32, 17, transport + '   ' + state,
                                        color=(255, 255, 255, 255))
        pl.show_image()
        if open_menu:
            recorder.end_window()
            return 'menu'
        if recorder:
            recorder.progress(t, image, count, result['status'], state)
        if not recorder or count % 5 == 0:
            gc.collect()
    elapsed = time.ticks_diff(time.ticks_ms(), started)
    print('Live', mode, 'ms frames crops accepted tracked', elapsed, count, attempts,
          accepted, tracked)
    if gaps:
        gaps.sort()
        print('Median p95 max heap', gaps[len(gaps)//2], gaps[len(gaps)*95//100],
              gaps[-1], gc.mem_free())
    if recorder:
        recorder.end_window()
        summary = 'saved %d' % recorder.video.saved
        if recorder.error:
            summary = 'VIDEO OFF'
        elif not count:
            summary = 'NO CAMERA FRAMES'
        elif recorder.test_mode and not recorder.video.saved:
            summary = 'NO CLIP'
        pl.osd_img.clear()
        pl.osd_img.draw_rectangle(0, 0, size[0], 60, color=(255, 16, 24, 32), fill=True)
        pl.osd_img.draw_string_advanced(8, 12, 26, 'DONE    '+summary+'    UART OFF',
                                        color=(255, 255, 255, 255))
        pl.show_image()
        recorder.preview(None, 'DONE    ' + summary, 'UART OFF')
        return summary


def live(home, target, mode, seconds):
    if mode not in ('rescue', 'focus', 'speed') or not 1 <= seconds <= 300:
        raise ValueError('Select a live test lasting up to five minutes')
    modes = ('base', 'rescue', 'focus', 'load') if mode == 'speed' else (mode,)
    if seconds*len(modes) > 300:
        raise ValueError('Total runtime must be at most five minutes')
    code = source(target.parent, Engine(home).params)
    camera = Path(__file__).with_name('k230_fall_stand.py').read_text()
    code += '\n'+camera[camera.index('def draw(osd,'):camera.index('def main(')]
    code += inspect.getsource(live_window)
    code += """
print('Local camera test UART OFF')
pl = PipeLine(rgb888p_size=[640,480], display_size=[640,480], display_mode="lcd")
app = None
try:
    pl.create(to_ide=True)
    app = PoseApp()
    app.configure()
    for mode in %r:
        live_window(pl, app, mode, %d)
finally:
    if app:
        app.deinit()
    pl.destroy()
    gc.collect()
    nn.shrink_memory_pool()
""" % (modes, seconds)
    write(target, code)


def pack(window):
    previous = None
    for t, _, _, image in window:
        if image.shape != (480, 640, 3):
            raise ValueError('Expected native 640x480 BGR')
        rgb = image[:, :, ::-1].transpose(2, 0, 1).copy()
        delta = rgb.copy() if previous is None else rgb - previous
        previous = rgb
        # Lossless temporal and green-plane differences reduce the IDE payload.
        delta[0] -= delta[1]
        delta[2] -= delta[1]
        data = zlib.compress(delta.tobytes())
        chunks = [base64.b64encode(data[i:i+6000]) for i in range(0, len(data), 6000)]
        yield t, hashlib.sha256(rgb.tobytes()).digest(), chunks


def source(root, weights):
    if weights is None:
        raise ValueError('Matching temporal weights required')
    _, code = render(root, weights, landing=True)
    code = code.split('def draw(osd,')[0]
    for name in ('relative_review', 'pose_focus'):
        extra = Path(__file__).with_name(name+'.py').read_text()
        code += '\n'+extra.replace('from motion_review import motion_stats\n', '').replace(
            'from fall_logic import FallConfig, _pose\n', '')
    return code+'\n'+inspect.getsource(local_pose)+'\n'+inspect.getsource(FocusReview)


def write(target, code):
    if target.suffix != '.py' or target.name.lower() in ('main.py', 'boot.py'):
        raise ValueError('Use a separate IDE test filename')
    if (len(code.encode()) > 4500000 or 'TEST_ONLY = True' not in code or 'UART OFF' not in code
            or 'YbUart' in code or 'uart.send' in code):
        raise ValueError('Check the test build or shorten the window')
    compile(code, str(target), 'exec')
    with target.open('x', encoding='utf-8') as stream:
        stream.write(code)
    print(target, len(code.encode()), 'bytes')


def replay(home, target, clip, start, count, external=None):
    if start < 0 or not 1 <= count <= 60:
        raise ValueError('Expected a nonnegative start and 1 to 60 samples')
    engine = Engine(home)
    root = external or home
    entries = external_entries(root) if external else discover(root)
    entry = next((e for e in entries if e.key == clip), None)
    if entry is None:
        raise ValueError('Clip not found in this collection')
    obs = observations(root, entry, engine.pose_sha)
    if not obs or start+count > len(obs):
        raise ValueError('Verify the full-view cache and frame range')
    records = list(pack(islice(frames(entry, obs), start, start+count)))
    code = source(target.parent, engine.params)
    code += '\n'+inspect.getsource(decode_rgb)+'\n'+inspect.getsource(benchmark)
    code += """
print('Native RGB focus benchmark UART OFF')
pl = PipeLine(rgb888p_size=[640,480], display_size=[640,480], display_mode="lcd")
app = None
try:
    pl.create(to_ide=True)
    app = PoseApp()
    app.configure()
    benchmark(app, [
"""
    for t, digest, chunks in records:
        code += '        (%d, %r, [\n%s\n        ]),\n' % (
            t, digest, '\n'.join('            %r,' % chunk for chunk in chunks))
    code += """    ])
finally:
    if app:
        app.deinit()
    pl.destroy()
    gc.collect()
    nn.shrink_memory_pool()
"""
    write(target, code)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('target', type=Path)
    parser.add_argument('--external', type=Path)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--clip')
    group.add_argument('--live', choices=('rescue', 'focus', 'speed'))
    parser.add_argument('--seconds', type=int, default=10, help='Seconds per live test mode')
    parser.add_argument('--start', type=int, default=0)
    parser.add_argument('--count', type=int, default=20)
    args = parser.parse_args()
    if args.live:
        live(args.home, args.target, args.live, args.seconds)
    else:
        replay(args.home, args.target, args.clip, args.start, args.count, args.external)

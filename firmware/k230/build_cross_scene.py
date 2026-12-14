"""Build a private desktop comparison or a short UART-disabled RGB replay."""
import argparse
from itertools import islice
from pathlib import Path

from build_rgb_replay import pack_frames, write_replay
from build_standalone import shadow_source
from video_review import Engine, samples

DRIVER = """
_rules = PoseFallDetector()
_shadow = ShadowMonitor(SHADOW_WEIGHTS)
_motion = MotionReview()
_landing = LandingEvidence()
_relative = RelativeReview()


def detect(t_ms, people, grid):
    result = _rules.update(people, t_ms / 1000)
    rows = result['tracks']
    tracks = _rules.tracks
    _, last = _shadow.update(tracks, rows, t_ms)
    cue = _motion.update(t_ms, tracks, rows, grid, last == t_ms)
    landing = _landing.update(t_ms, tracks, rows, grid, cue)
    relative = _relative.update(t_ms, tracks, rows, grid)
    return bool(result['triggered_event'] or landing or relative)
"""


def desktop(weights):
    root = Path(__file__).resolve().parent
    modules = [(root/'fall_logic.py').read_text(), shadow_source(root, weights)]
    for name in ('motion_review', 'landing_evidence', 'relative_review'):
        text = (root/(name+'.py')).read_text()
        modules.append(text.replace('from motion_review import motion_stats\n', ''))
    source = '# Local comparison with embedded parameters. Keep private.\n' + '\n'.join(modules) + DRIVER
    compile(source, '<comparison>', 'exec')
    if len(source.encode()) > 262144:
        raise ValueError('Script exceeds the viewer limit')
    return source


def build(home, target, video=None, start=0, count=36):
    if target.name.lower() in ('main.py', 'boot.py') or target.suffix != '.py' or target.exists():
        raise ValueError('Choose a new .py file outside the boot path')
    weights = Engine(home).params
    if not weights:
        raise ValueError('Provide the matching local temporal model')
    if video is None:
        source = desktop(weights)
        with target.open('x', encoding='utf-8') as stream:
            stream.write(source)
        return
    if start < 0 or not 1 <= count <= 60:
        raise ValueError('Choose a nonnegative start and 1 to 60 samples')
    frames = samples(video, home, 'auto', {}, lambda: False)
    try:
        window = [(t, img) for _, t, img in islice(frames, start, start+count)]
    finally:
        frames.close()
    if len(window) != count:
        raise ValueError('Window extends beyond the video')
    tag = 'paired_%d_%d' % (window[0][0], window[-1][0])
    write_replay(target, weights, tag, pack_frames(window), max_bytes=4500000,
                 landing=True, relative=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('target', type=Path)
    parser.add_argument('--video', type=Path, help='Build a board replay instead of a viewer script')
    parser.add_argument('--start', type=int, default=0, help='Zero-based index in the sampled timeline')
    parser.add_argument('--count', type=int, default=36)
    args = parser.parse_args()
    build(args.home, args.target, args.video, args.start, args.count)

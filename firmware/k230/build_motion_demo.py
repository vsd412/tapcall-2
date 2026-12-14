"""Render a synthetic comparison for the README using the rule simulator."""
import argparse
from pathlib import Path
import subprocess
import tempfile

from sim_test import simulate

CASES = [('sudden_side_fall', 'Rapid side fall', '#ff987d'),
         ('slow_lie_down', 'Slow lie-down', '#55dfca')]
EDGES = ((0,1),(0,2),(1,3),(2,4),(3,5),(4,6),(5,6),(5,7),(7,9),(6,8),
         (8,10),(5,11),(6,12),(11,12),(11,13),(13,15),(12,14),(14,16))
STATES = {'UPRIGHT': 'Upright', 'BENDING_OR_LOW': 'Lowering', 'LYING_SLOW': 'Slow descent',
          'FALL_CANDIDATE': 'Checking', 'FALL_CONFIRMED': 'Fall confirmed'}


def frame_svg(traces, i):
    items = ['<svg width="1080" height="478" xmlns="http://www.w3.org/2000/svg" '
             'font-family="Arial, sans-serif"><rect width="1080" height="478" fill="#0c1928"/>']

    def label(x, y, text, size, color='#f6fafc', weight=400, align='start'):
        items.append(f'<text x="{x}" y="{y}" fill="{color}" font-size="{size}" '
                     f'font-weight="{weight}" text-anchor="{align}">{text}</text>')

    def line(x, y, u, v, color, width=1):
        items.append(f'<path d="M{x} {y} L{u} {v}" stroke="{color}" stroke-width="{width}" '
                     'stroke-linecap="round"/>')

    label(30, 39, 'SYNTHETIC MOTION     /     RULE REPLAY', 17, '#a2bed1', 700)
    label(1050, 39, f'{i/15:.2f} s   /   7 s', 19, '#dceaf5', 700, 'end')
    for col, (_, title, accent) in enumerate(CASES):
        x = 20+col*530
        data = traces[col]
        _, state, angle, speed, points = data[i][0]
        items.append(f'<rect x="{x}" y="59" width="510" height="399" fill="#152a3e" rx="14"/>')
        label(x+22, 100, title, 25, weight=700)
        color = '#ffce77' if state == 'FALL_CANDIDATE' else accent
        label(x+487, 99, STATES[state], 20, color, 700, 'end')
        for y in (146, 199, 252):
            line(x+22, y, x+291, y, '#243d52')
        line(x+22, 305, x+291, 305, '#537085', 2)
        def project(p):
            return x+62+(p[0]-230)*0.77, 305+(p[1]-417)*0.77
        for a, b in EDGES:
            if points[a] and points[b]:
                line(*project(points[a]), *project(points[b]), accent, 4)
        for p in points:
            if p:
                u, v = project(p)
                items.append(f'<circle cx="{u}" cy="{v}" r="3.2" fill="#f1f7fc"/>')
        label(x+322, 154, 'Torso tilt', 17, '#b9cfe0')
        label(x+322, 190, f'{angle:.0f}°', 31, weight=700)
        label(x+322, 233, 'Descent speed', 17, '#b9cfe0')
        label(x+322, 270, f'{speed:.2f} H/s', 26, weight=700)
        label(x+22, 346, 'Descent speed   /   body heights per second', 16, '#b9cfe0')
        line(x+22, 419, x+488, 419, '#537085')
        xy = [(x+22+466*j/(len(data)-1), 417-22*f[0][3]) for j, f in enumerate(data)]
        trace = ' '.join(f'{u:.1f},{v:.1f}' for u,v in xy)
        items.append(f'<polyline points="{trace}" stroke="{accent}" stroke-width="2.8" fill="none"/>')
        u, v = xy[i]
        line(u, 360, u, 421, '#e4edf3', 1.5)
        items.append(f'<circle cx="{u}" cy="{v}" r="5" fill="{accent}" stroke="white"/>')
        label(x+22, 444, '0 s', 15, '#b9cfe0')
        label(x+488, 444, '7 s', 15, '#b9cfe0', align='end')
    return ''.join(items)+'</svg>'


def build(target):
    cases = [simulate(name) for name, _, _ in CASES]
    if not all(ok for ok, _, _ in cases):
        raise ValueError('Rule simulation failed')
    traces = [frames for _, frames, _ in cases]
    with tempfile.TemporaryDirectory() as tmp:
        for i in range(len(traces[0])):
            png = Path(tmp)/f'{i:03}.png'
            subprocess.run(['rsvg-convert', '-o', str(png)], check=True,
                           input=frame_svg(traces, i).encode())
        subprocess.run(['ffmpeg', '-v', 'error', '-n', '-framerate', '15',
                        '-i', str(Path(tmp)/'%03d.png'), '-filter_complex',
                        'split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=none',
                        '-loop', '0', str(target)], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('target', type=Path, help='New GIF output path')
    build(parser.parse_args().target)

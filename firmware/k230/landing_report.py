"""Render a private, offline comparison from landing_eval.py output and local media."""
import argparse
import csv
import json
import os
from pathlib import Path
from urllib.parse import quote

from video_library import discover


def focus_timeline(home, entry, cache, row):
    """Only embed overlay coordinates, never model parameters or source pixels."""
    from fall_logic import FallConfig, _pose
    from video_library import observations, signature
    data = json.loads((cache/(entry.key+'.json')).read_text())
    sig = data['signature'][-1]
    original = observations(home, entry, sig[1])
    if not original or sig != signature(home, entry.path, sig[1]):
        raise ValueError('Source changed for '+entry.key)
    timeline = []
    attempts = searches = rescued = refined = 0
    for (index, stamp, people), (t, _, region, selected) in zip(original, data['frames'], strict=True):
        if stamp != t:
            raise ValueError('Focus timeline does not match video')
        missing = not any(_pose(person, FallConfig) for person in people)
        attempts += bool(region)
        searches += bool(region) and missing
        rescued += bool(selected) and missing
        refined += bool(selected) and not missing
        points = [[round(x), round(y)] if c >= 0.25 else None
                  for x, y, c in selected[0]] if selected else []
        timeline.append([index, t, region, int(missing), points])
    counts = ('frames', 'attempts', 'searches', 'rescued', 'refined')
    if [int(row[k]) for k in counts] != [len(timeline), attempts, searches, rescued, refined]:
        raise ValueError('Focus cache does not match scores for '+entry.key)
    return timeline


def render(home, table, output, cauca=False, focus_cache=None):
    with table.open(newline='', encoding='utf-8-sig') as f:
        rows = list(csv.DictReader(f))
    if not rows:
        raise ValueError('Empty comparison file')
    by_key = {r['clip']: r for r in rows}
    if ('rescue_trial' in rows[0]) != bool(focus_cache):
        raise ValueError('Use --focus-cache only with focus_eval.py output')
    keys = set(by_key)
    media = {}
    if cauca:
        from cross_scene import external_entries
        entries = external_entries(home)
    else:
        entries = discover(home)
    for entry in entries:
        if entry.key not in keys:
            continue
        # Only point at known library videos. The CSV cannot supply a URL.
        path = home/'preview'/entry.path.name if cauca else entry.path
        if cauca and not path.is_file():
            raise FileNotFoundError(path)
        info = dict(path=quote(os.path.relpath(path, output.parent)),
                    preview=entry.source == 'URFD')
        sync = entry.path.with_name(entry.key+'-data.csv')
        if info['preview'] and sync.is_file():
            info['sync'] = [int(r[1]) for r in csv.reader(sync.read_text().splitlines())]
        if focus_cache:
            info['timeline'] = focus_timeline(home, entry, focus_cache, by_key[entry.key])
        media[entry.key] = info
    if keys != set(media):
        raise ValueError('Missing library videos: '+', '.join(sorted(keys-set(media))))
    data = json.dumps([rows, media], separators=(',', ':')).replace('<', r'\u003c')
    template = Path(__file__).with_suffix('.html.in').read_text(encoding='utf-8')
    with output.open('x', encoding='utf-8') as f:
        f.write(template.replace('REPORT_DATA', data))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('table', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--cauca', action='store_true', help='Use external CAUCAFall H.264 previews')
    parser.add_argument('--focus-cache', type=Path, help='Add the matching local crop and pose overlay')
    args = parser.parse_args()
    render(args.home, args.table, args.output, args.cauca, args.focus_cache)

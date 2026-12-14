"""Render a private, offline comparison from landing_eval.py output and local media."""
import argparse
import csv
import json
import os
from pathlib import Path
from urllib.parse import quote

from video_library import discover


def render(home, table, output, cauca=False):
    with table.open(newline='', encoding='utf-8-sig') as f:
        rows = list(csv.DictReader(f))
    if not rows:
        raise ValueError('Empty comparison file')
    keys = {r['clip'] for r in rows}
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
    args = parser.parse_args()
    render(args.home, args.table, args.output, args.cauca)

"""Render a private, offline comparison from landing_eval.py output and local media."""
import argparse
import csv
import json
import os
from pathlib import Path
from urllib.parse import quote

from video_library import discover


def render(home, table, output):
    with table.open(newline='', encoding='utf-8-sig') as f:
        rows = list(csv.DictReader(f))
    if not rows:
        raise ValueError('Empty comparison file')
    keys = {r['clip'] for r in rows}
    media = {}
    for entry in discover(home):
        if entry.key not in keys:
            continue
        # Only point at known library videos. The CSV cannot supply a URL.
        info = dict(path=quote(os.path.relpath(entry.path, output.parent)),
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
    args = parser.parse_args()
    render(args.home, args.table, args.output)

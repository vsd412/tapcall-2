"""Replay the frozen rules, reviews and experimental confirmation on identical samples."""
import argparse
from collections import Counter
import csv
from pathlib import Path
from statistics import median

from fall_logic import PoseFallDetector
from landing_evidence import LandingEvidence
from motion_review import MotionReview
from temporal_pose import ShadowMonitor
from urfd_eval import annotations
from video_library import discover
from video_review import Engine


def evaluate(frames, weights, relative=None):
    """All detector state is per recording. No class or landing labels enter this function."""
    rules = PoseFallDetector()
    neural = ShadowMonitor(weights)
    motion = MotionReview()
    landing = LandingEvidence()
    rule = review = extra = None
    relative_ms, relative_path = None, ''
    source = path = support = ''
    candidate_ms = None
    tracked = count = 0
    for t, people, grid in frames:
        count += 1
        result = rules.update(people, t/1000)
        rows = result['tracks']
        tracked += bool(rows)
        _, last = neural.update(rules.tracks, rows, t)
        cue = motion.update(t, rules.tracks, rows, grid, last == t)
        evidence = landing.update(t, rules.tracks, rows, grid, cue)
        if relative is not None and relative_ms is None:
            kind = relative.update(t, rules.tracks, rows, grid)
            if kind:
                relative_ms, relative_path = t, kind
        if rule is None and result['triggered_event']:
            rule = t
        if review is None and cue:
            review, source = t, cue
        if extra is None and evidence:
            extra, path, support = t, evidence[0], evidence[1]
        for row in rows:
            if row['state'] == 'FALL_CANDIDATE':
                tr = next(tr for tr in rules.tracks if tr.id == row['track_id'])
                candidate_ms = max(candidate_ms or 0, t-round(1000*tr.since))
    if not count:
        raise ValueError('Empty replay schedule')
    combined = min((t for t in (rule, extra) if t is not None), default=None)
    result = dict(frames=count, tracked=tracked, rule_ms=rule, candidate_ms=candidate_ms,
                  review_ms=review, first_review=source, extra_ms=extra, path=path, support=support,
                  combined_ms=combined)
    if relative is not None:
        result.update(relative_ms=relative_ms, relative_path=relative_path,
                      trial_ms=min((t for t in (combined, relative_ms) if t is not None), default=None))
    return result


def score(result, fall, landing_ms):
    """Count the first signal once. Early URFD events are separate from hits."""
    out = {}
    for name in ('rule', 'extra', 'combined'):
        ts = result[name+'_ms']
        if not fall:
            label = 'fp' if ts is not None else 'tn'
        elif ts is None:
            label = 'fn'
        elif landing_ms is not None and ts < landing_ms:
            label = 'early'
        else:
            label = 'tp'
        out[name] = label
    return out


def landing_time(entry, labels, synced):
    if not entry.fall or entry.source != 'URFD' or labels is None:
        return None
    if not synced:
        raise ValueError('Landing evaluation requires synced video: '+entry.key)
    times = entry.path.with_name(entry.key+'-data.csv')
    index = labels[entry.key]['1']
    return int(list(csv.reader(times.read_text().splitlines()))[index][1])


def compare(home, label_file=None, strides=(1, 2, 3)):
    engine = Engine(home)
    if not engine.weights:
        raise ValueError('Provide the matching local temporal model for review')
    labels = annotations(label_file) if label_file else None
    for entry in discover(home):
        info = {}
        samples = [(t, p, grid) for _, t, _, p, grid in
                   engine.extract(entry.path, 'auto', info, entry=entry)]
        target = landing_time(entry, labels, info.get('sync'))
        for stride in strides:
            for offset in range(stride):
                result = evaluate(samples[offset::stride], engine.weights)
                yield dict(clip=entry.key, source=entry.source, fall=int(entry.fall),
                           stride=stride, offset=offset, landing_ms=target,
                           **result, **score(result, entry.fall, target))


def report(rows):
    for stride, offset in sorted({(r['stride'], r['offset']) for r in rows}):
        group = [r for r in rows if (r['stride'], r['offset']) == (stride, offset)]
        print('stride', stride, 'offset', offset, 'falls', sum(r['fall'] for r in group),
              'daily', sum(1-r['fall'] for r in group))
        for key in ('rule', 'extra', 'combined'):
            counts = Counter(r[key] for r in group)
            delays = [r[key+'_ms']-r['landing_ms'] for r in group
                      if r['landing_ms'] is not None and r[key] == 'tp']
            print(' ', key, 'hits', counts['tp'], 'early', counts['early'], 'false', counts['fp'],
                  'URFD median delay ms', median(delays) if delays else '-')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('csv', type=Path)
    parser.add_argument('--labels', type=Path, help='URFD urfall-cam0-falls.csv')
    parser.add_argument('--full-rate-only', action='store_true')
    args = parser.parse_args()
    rows = list(compare(args.home, args.labels, (1,) if args.full_rate_only else (1, 2, 3)))
    if not rows:
        parser.error('No recordings found')
    with args.csv.open('x', newline='', encoding='utf-8') as f:
        writer = csv.DictWriter(f, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    report(rows)


if __name__ == '__main__':
    main()

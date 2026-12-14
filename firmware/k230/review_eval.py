"""Score the local viewer pipeline on the GMDCSA24 v1.1.0 MP4 release."""
import argparse
import csv
from pathlib import Path

from motion_review import MotionReview
from video_review import DEFAULT_HOME, Detector, Engine


def measure(engine, path):
    # Each detector sees the same recording from a cold start, without labels.
    current = Detector(engine.weights)
    before = Detector(engine.weights)
    before.motion = MotionReview(low_review=False, loss_review=False)
    intermediate = Detector(engine.weights)
    intermediate.motion = MotionReview(loss_review=False)
    frames = tracked = 0
    rule = old = low = review = source = None
    for i, t, _, poses, grid in engine.extract(path, 'full', {}):
        f = current.update(i, t, poses, grid)
        previous = before.update(i, t, poses, grid)
        first_revision = intermediate.update(i, t, poses, grid)
        if first_revision.review and low is None:
            low = t
        if f.rule != previous.rule:
            raise AssertionError('Review changed a rule decision')
        if f.rule and rule is None:
            rule = t
        if previous.review and old is None:
            old = t
        if f.review and review is None:
            review, source = t, f.review
        frames += 1
        tracked += int(bool(f.poses))
    return dict(frames=frames, tracked=tracked, rule_ms=rule, previous_ms=old, low_ms=low,
                review_ms=review, source=source)


def dataset(root):
    for actor, counts in enumerate([(16, 16), (14, 26), (20, 20), (17, 21)], 1):
        for category, count in zip(('Fall', 'ADL'), counts):
            paths = sorted((root/('Actor %d' % actor)/category).glob('*.mp4'))
            if len(paths) != count:
                raise ValueError('Expected GMDCSA24 v1.1.0, check actor %d %s' % (actor, category))
            for path in paths:
                yield actor, category, path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('report', type=Path)
    parser.add_argument('--home', type=Path, default=DEFAULT_HOME)
    parser.add_argument('--device', choices=['cpu', 'mps'])
    args = parser.parse_args()
    inputs = list(dataset(args.root))
    engine = Engine(args.home, args.device)
    if not engine.weights:
        parser.error('Local shadow weights are required')
    rows = []
    for actor, category, path in inputs:
        result = measure(engine, path)
        rows.append(dict(actor=actor, category=category, file=path.name, **result))
        if len(rows) % 10 == 0:
            print(len(rows), '/', len(inputs), flush=True)
    with args.report.open('w', newline='') as out:
        writer = csv.DictWriter(out, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    for group in ((1, 2), (3, 4)):
        for category in ['Fall', 'ADL']:
            subset = [r for r in rows if r['actor'] in group and r['category'] == category]
            print(group, category, len(subset),
                  {key: sum(r[key] is not None for r in subset)
                   for key in ('rule_ms', 'previous_ms', 'low_ms', 'review_ms')},
                  'either', sum(r['rule_ms'] is not None or r['review_ms'] is not None for r in subset))


if __name__ == '__main__':
    main()

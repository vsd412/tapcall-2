"""Score URFD cam0 clips without extending, repeating or interpolating frames."""
import argparse
import csv
import json
from pathlib import Path
from statistics import median

from fall_logic import PoseFallDetector


def annotations(path):
    labels = {}
    for name, index, label, *_ in csv.reader(path.read_text().splitlines()):
        labels.setdefault(name, {}).setdefault(label, int(index)-1)
    return labels


def score(name, data, labels, stride):
    times, poses = data['times_ms'], data['poses']
    if not times or len(times) != len(poses):
        raise ValueError(name)
    fall = name.startswith('fall-')
    onset, landing = 0, 0
    if fall:
        onset, landing = (times[labels[name][key]] for key in ('0', '1'))
        if onset > landing:
            raise ValueError(name)
    detector = PoseFallDetector()
    candidates, alerts = [], []
    empty = frames = early = 0
    for i in range(0, len(times), stride):
        t = times[i]
        frame = detector.update(poses[i], t/1000)
        if t >= onset:
            frames += 1
            empty += not frame['tracks']
            if any(row['state'] == 'FALL_CANDIDATE' for row in frame['tracks']):
                candidates.append(t)
        if frame['triggered_event']:
            if t < landing:
                early += 1
            else:
                alerts.append(t)
    return dict(clip=name, fall=int(fall), frames=frames, empty=empty,
                after_landing_ms=t-landing if fall else '',
                candidate_ms=candidates[0]-onset if candidates else '',
                alerts=len(alerts), early=early,
                delay_ms=alerts[0]-landing if alerts and fall else '')


def summarize(rows):
    falls = [r for r in rows if r['fall']]
    daily = [r for r in rows if not r['fall']]
    delays = [r['delay_ms'] for r in falls if r['alerts']]
    tp = len(delays)
    fp = sum(bool(r['alerts']) for r in daily)
    print('Fall candidates %d/%d, ADL candidates %d/%d' % (
        sum(r['candidate_ms'] != '' for r in falls), len(falls),
        sum(r['candidate_ms'] != '' for r in daily), len(daily)))
    print('TP %d FN %d FP %d TN %d, recall %.1f%%, specificity %.1f%%, accuracy %.1f%%' %
          (tp, len(falls)-tp, fp, len(daily)-fp, 100*tp/len(falls),
           100*(1-fp/len(daily)), 100*(tp+len(daily)-fp)/len(rows)))
    print('Early alerts', sum(r['early'] for r in rows),
          'median delay (ms)', median(delays) if delays else 'n/a')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cache', type=Path)
    parser.add_argument('labels', type=Path)
    parser.add_argument('report', type=Path)
    parser.add_argument('--stride', type=int, choices=(1, 2, 3, 6), default=2)
    parser.add_argument('--split', choices=('dev', 'holdout', 'all'), default='all')
    args = parser.parse_args()
    labels = annotations(args.labels)
    rows, weights = [], set()
    for kind, count in [('fall', 30), ('adl', 40)]:
        for number in range(1, count+1):
            if args.split != 'all' and (number % 3 == 0) != (args.split == 'holdout'):
                continue
            name = '%s-%02d' % (kind, number)
            data = json.loads((args.cache / (name+'.json')).read_text())
            weights.add(data['weights'])
            rows.append(score(name, data, labels, args.stride))
    if len(weights) != 1:
        raise ValueError('Inconsistent pose weights')
    print(args.split, 'stride', args.stride, 'weights', weights.pop())
    summarize(rows)
    with args.report.open('w', newline='') as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)


if __name__ == '__main__':
    main()

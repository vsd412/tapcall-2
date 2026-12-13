"""Desktop-only grouped comparison and export for the camera shadow experiment."""
import argparse
import csv
import json
from collections import Counter, defaultdict
from pathlib import Path

import torch
from torch import nn

from fall_logic import PoseFallDetector
from temporal_pose import (CHANNELS, STEPS, HIDDEN, Evidence, THRESHOLD,
                           mlp_score, observations)
from urfd_eval import annotations

STRIDES = (1, 2, 3, 6)


def clips(holdout):
    for kind, count in [('fall', 30), ('adl', 40)]:
        for index in range(1, count+1):
            if (index % 3 == 0) == holdout:
                yield '%s-%02d' % (kind, index)


def fold(name):
    # Adjacent recordings stay together. All versions of a clip share a fold.
    return (int(name[-2:])-1)//(6 if name.startswith('fall') else 8)


def replay(data, stride):
    detector = PoseFallDetector()
    windows = {}
    sequence = []
    first_rule = None
    for i in range(0, len(data['times_ms']), stride):
        t = data['times_ms'][i]
        frame = detector.update(data['poses'][i], t/1000)
        if first_rule is None and frame['triggered_event']:
            first_rule = t
        for tid, x in observations(windows, detector.tracks, frame['tracks'], t):
            sequence.append((t, tid, x))
    return sequence, first_rule


def dataset(cache, labels, holdout):
    records, digests = {}, set()
    for name in clips(holdout):
        data = json.loads((cache/(name+'.json')).read_text())
        digests.add(data['weights'])
        times = data['times_ms']
        if not times or len(times) != len(data['poses']):
            raise ValueError(name)
        landing = times[labels[name]['1']] if name.startswith('fall') else None
        for stride in STRIDES:
            seq, rule = replay(data, stride)
            records[name, stride] = (seq, landing, rule)
    if len(digests) != 1:
        raise ValueError('Mixed pose model weights')
    return records, digests.pop()


class Model(nn.Module):
    def __init__(self, arch):
        super().__init__()
        self.arch = arch
        if arch == 'mlp':
            self.net = nn.Sequential(nn.Linear(STEPS*CHANNELS, HIDDEN),
                                     nn.ReLU(), nn.Linear(HIDDEN, 1))
        elif arch == 'conv':
            self.net = nn.Sequential(nn.Conv1d(CHANNELS, 8, 3), nn.ReLU(),
                                     nn.Conv1d(8, 8, 3), nn.ReLU(), nn.Flatten(),
                                     nn.Linear(8*(STEPS-4), 1))
        elif arch == 'gru':
            self.gru = nn.GRU(CHANNELS, 8, batch_first=True)
            self.net = nn.Linear(8, 1)
        else:
            raise ValueError(arch)

    def forward(self, x):
        if self.arch != 'mlp':
            x = x.view(-1, STEPS, CHANNELS)
            if self.arch == 'conv':
                x = x.transpose(1, 2)
            else:
                x = self.gru(x)[0][:, -1]
        return self.net(x).flatten()


def fit(data, arch):
    torch.manual_seed(17)
    net = Model(arch)
    inputs, keys = [], []
    for (name, _), (seq, landing, _) in data.items():
        if name not in DEV:
            raise ValueError('Reserved clip in training data')
        for t, _, x in seq:
            if x is not None:
                inputs.append(x)
                keys.append((name, int(landing is not None and t >= landing)))
    # Equal total weight per class and per contributing clip in that class.
    totals = Counter(keys)
    groups = Counter(y for _, y in totals)
    weights = torch.tensor([len(keys)/(2*totals[k]*groups[k[1]]) for k in keys])
    features = torch.tensor(inputs)
    labels = torch.tensor([y for _, y in keys], dtype=torch.float)
    opt = torch.optim.AdamW(net.parameters(), lr=0.015, weight_decay=0.025)
    for _ in range(55):
        opt.zero_grad()
        loss = nn.functional.binary_cross_entropy_with_logits(net(features), labels, weight=weights)
        loss.backward()
        opt.step()
    return net.eval()


def export(net):
    w, b, out, bias = [p.detach().tolist() for p in net.parameters()]
    return [w, b, out[0], bias[0]]


def outcome(landing, t):
    if landing is None:
        return 'tn' if t is None else 'fp'
    if t is None:
        return 'fn'
    return 'early' if t < landing else 'tp'


def evaluate(data, weights=None, net=None):
    if weights is None and net is None:
        raise ValueError('A model is required')
    rows = []
    for (name, stride), (seq, landing, rule) in data.items():
        xs = [x for _, _, x in seq if x is not None]
        scores = []
        if net is not None and xs:
            with torch.no_grad():
                scores = net(torch.tensor(xs)).sigmoid().tolist()
        if weights is not None:
            pure = [mlp_score(weights, x) for x in xs]
            if net is not None and any(abs(a-b) > 1e-5 for a, b in zip(pure, scores)):
                raise ValueError('Embedded MLP mismatch')
            scores = pure
        it = iter(scores)
        gates = defaultdict(Evidence)
        first = None
        for t, tid, x in seq:
            score = next(it) if x is not None else 0.0
            if gates[tid].update(t, x, score):
                first = t
                break
        rows.append(dict(clip=name, stride=stride, landing_ms=landing, rule_ms=rule,
                         rule=outcome(landing, rule), shadow_ms=first,
                         shadow=outcome(landing, first),
                         post_observations=sum(t >= landing for t, _, _ in seq)
                         if landing is not None else None))
    return rows


def cross_validate(data, arch):
    results = []
    for f in range(5):
        train = {k: v for k, v in data.items() if fold(k[0]) != f}
        test = {k: v for k, v in data.items() if fold(k[0]) == f}
        net = fit(train, arch)
        results.extend(evaluate(test, export(net) if arch == 'mlp' else None, net))
    return results


def report(rows, path):
    with path.open('w', newline='') as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    for stride in STRIDES:
        samples = [r for r in rows if r['stride'] == stride]
        print(path.stem, stride, 'rule', dict(Counter(r['rule'] for r in samples)),
              'shadow', dict(Counter(r['shadow'] for r in samples)))


DEV = set(clips(False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cache', type=Path)
    parser.add_argument('labels', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--holdout', action='store_true', help='Score saved weights without fitting')
    args = parser.parse_args()
    torch.set_num_threads(1)
    args.output.mkdir(exist_ok=True, parents=True)
    path = args.output/'shadow.json'
    data, digest = dataset(args.cache, annotations(args.labels), args.holdout)
    if args.holdout:
        model = json.loads(path.read_text())
        if (model['pose'] != digest or model['training'] != sorted(DEV)
                or model['threshold'] != THRESHOLD):
            raise ValueError('Incompatible model or data split')
        report(evaluate(data, model['weights']), args.output/'holdout.csv')
        return
    for arch in ('mlp', 'conv', 'gru'):
        report(cross_validate(data, arch), args.output/(arch+'-dev.csv'))
    net = fit(data, 'mlp')
    weights = export(net)
    evaluate(data, weights, net)
    path.write_text(json.dumps(dict(weights=weights, pose=digest, training=sorted(DEV),
                                    threshold=THRESHOLD), allow_nan=False))


if __name__ == '__main__':
    main()

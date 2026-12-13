"""Build a local, UART-disabled camera test with a desktop parity check."""
import argparse
import inspect
import json
from pathlib import Path

from build_standalone import build
from fall_logic import PoseFallDetector
from temporal_pose import ShadowMonitor


def first_signal(records, weights):
    """This function runs unchanged on the desktop and the camera."""
    detector = PoseFallDetector()
    monitor = ShadowMonitor(weights)
    first = -1
    for record in records:
        values = record.split()
        t = int(values[0])
        poses = []
        for i in range(1, len(values), 51):
            poses.append([[float(values[j]), float(values[j+1]), float(values[j+2])]
                          for j in range(i, i+51, 3)])
        frame = detector.update(poses, t/1000)
        _, last = monitor.update(detector.tracks, frame["tracks"], t)
        if first < 0 and last >= 0:
            first = last
    return first


def build_replay(test_dir, weights_file, cache):
    model = json.loads(weights_file.read_text())
    source = build(test_dir, weights_file).read_text()
    start = '    main(ShadowMonitor(SHADOW_WEIGHTS))'
    if source.count(start) != 1 or 'TEST_ONLY = True' not in source:
        raise ValueError('Expected a shadow test script')
    checks = [inspect.getsource(first_signal)]
    for name in ('fall-03', 'fall-12', 'adl-03', 'adl-33'):
        data = json.loads((cache/(name+'.json')).read_text())
        if data['weights'] != model['pose'] or not data['poses'] or len(data['times_ms']) != len(data['poses']):
            raise ValueError(name)
        records = []
        for t, people in zip(data['times_ms'][::2], data['poses'][::2]):
            coords = ' '.join('%.6g' % v for pose in people for point in pose for v in point)
            records.append(str(t)+' '+coords)
        expected = first_signal(records, model['weights'])
        print(name, len(records), 'first signal (ms)', expected)
        checks.append('if first_signal([\n'+',\n'.join(map(repr, records))+
                      '\n], SHADOW_WEIGHTS) != %d:\n    raise ValueError("%s mismatch")' %
                      (expected, name))
    source = source.replace('NN %s  %.2f  UART OFF', 'PASS 4/4  NN %s  %.2f  UART OFF')
    source = source.replace(start, '\n'.join('    '+line for line in '\n'.join(checks).splitlines())+'\n'+start)
    target = test_dir/'board_replay.py'
    target.write_text(source)
    print(target)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('test_dir', type=Path)
    parser.add_argument('weights', type=Path)
    parser.add_argument('cache', type=Path)
    args = parser.parse_args()
    build_replay(args.test_dir, args.weights, args.cache)

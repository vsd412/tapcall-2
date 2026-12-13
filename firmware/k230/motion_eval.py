"""Camera 0 regression using cached poses and RGB preview motion. No training."""
import argparse
import csv
import json
from collections import Counter
from pathlib import Path

from fall_logic import PoseFallDetector
from temporal_pose import ShadowMonitor
from motion_review import MotionReview
from urfd_eval import annotations


def read_grids(video):
    import cv2
    cap = cv2.VideoCapture(str(video))
    grids = []
    try:
        while True:
            ok, image = cap.read()
            if not ok:
                break
            if image.shape[:2] != (240, 640):
                raise ValueError('Expected camera 0 preview: ' + str(video))
            # 320x240 color half. Match cell centers on the camera's 640x480 grid.
            grids.append(image[5::10, 325::10, 1].tobytes())
    finally:
        cap.release()
    return grids


def load_clip(clips, cache, model, name):
    data = json.loads((cache/(name+'.json')).read_text())
    grids = read_grids(clips/(name+'-cam0.mp4'))
    times = data['times_ms']
    if (not times or len(grids) != len(times) or len(data['poses']) != len(times)
            or data['weights'] != model['pose']):
        raise ValueError('Mismatched preview, timestamps or poses: ' + name)
    return list(zip(times, data['poses'], grids))


def replay(frames, weights):
    detector = PoseFallDetector()
    shadow = ShadowMonitor(weights)
    motion = MotionReview()
    neural = fused = source = None
    for t, people, grid in frames:
        rows = detector.update(people, t/1000)['tracks']
        _, last = shadow.update(detector.tracks, rows, t)
        if last == t and neural is None:
            neural = t
        signal = motion.update(t, detector.tracks, rows, grid, last == t)
        if signal and fused is None:
            fused, source = t, signal
    return neural, fused, source


def outcome(t, landing):
    if landing is None:
        return 'tn' if t is None else 'fp'
    if t is None:
        return 'fn'
    return 'early' if t < landing else 'tp'


def evaluate(clips, cache, model):
    labels = annotations(clips/'urfall-cam0-falls.csv')
    for kind, count in [('fall', 30), ('adl', 40)]:
        for number in range(1, count+1):
            name = '%s-%02d' % (kind, number)
            frames = load_clip(clips, cache, model, name)
            landing = frames[labels[name]['1']][0] if kind == 'fall' else None
            for stride in (1, 2, 3, 6):
                for phase in range(stride):
                    neural, fused, source = replay(frames[phase::stride], model['weights'])
                    yield dict(clip=name, training=int(name in model['training']),
                               stride=stride, phase=phase, landing_ms=landing,
                               neural_ms=neural, neural=outcome(neural, landing),
                               fused_ms=fused, fused=outcome(fused, landing), source=source)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('clips', type=Path)
    parser.add_argument('cache', type=Path)
    parser.add_argument('model', type=Path)
    parser.add_argument('report', type=Path)
    args = parser.parse_args()
    model = json.loads(args.model.read_text())
    rows = list(evaluate(args.clips, args.cache, model))
    with args.report.open('w', newline='') as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    for stride in (1, 2, 3, 6):
        for phase in range(stride):
            sample = [r for r in rows if r['stride'] == stride and r['phase'] == phase]
            print('Stride', stride, 'offset', phase,
                  'pose', dict(Counter(r['neural'] for r in sample)),
                  'motion + pose', dict(Counter(r['fused'] for r in sample)))


if __name__ == '__main__':
    main()

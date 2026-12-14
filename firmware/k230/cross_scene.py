"""Paired diagnostic replay. External evaluation stays separate from the demo library."""
import argparse
from collections import Counter
import csv
from pathlib import Path
import subprocess
import tempfile

from landing_eval import evaluate, landing_time, score
from relative_review import RelativeReview
from urfd_eval import annotations
from video_library import Example, discover, save_observations
from video_review import Engine

ACTIVITIES = ('FallBackwards', 'FallForward', 'FallLeft', 'FallRight', 'FallSitting',
              'Hop', 'Kneel', 'Pickupobject', 'SitDown', 'Walk')


def external_entries(root):
    """Fail on an incomplete set. The action labels never enter inference."""
    for subject in range(1, 11):
        for action in ACTIVITIES:
            key = action+'S'+str(subject)
            path = root/'clips'/(key+'.mp4')
            if not path.is_file():
                raise FileNotFoundError(path)
            yield Example(key, path, 'CAUCAFall', action.startswith('Fall'), str(subject))


def remux(folder, root):
    """Use one original video per action. No rescaling or lossy conversion."""
    inputs = {}
    for avi in folder.rglob('*.avi'):
        if avi.stem in inputs:
            raise ValueError('Duplicate recording: '+avi.name)
        inputs[avi.stem] = avi
    expected = {action+'S'+str(n) for n in range(1, 11) for action in ACTIVITIES}
    if set(inputs) != expected:
        raise ValueError('Expected the 100 original CAUCAFall v5 AVI filenames')
    clips = root/'clips'
    clips.mkdir(parents=True, exist_ok=True)
    for key in inputs:
        if (clips/(key+'.mp4')).exists():
            raise FileExistsError(clips/(key+'.mp4'))
    with tempfile.TemporaryDirectory(dir=root) as temp:
        for key, path in inputs.items():
            target = Path(temp)/(key+'.mp4')
            subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-i', str(path),
                            '-map', '0:v:0', '-c:v', 'copy', str(target)], check=True)
        for target in Path(temp).glob('*.mp4'):
            target.replace(clips/target.name)


def samples(engine, entry, external):
    info = {}
    frames = []
    observations = []
    for i, t, image, poses, grid in engine.extract(entry.path, 'auto', info, entry=entry):
        if external and not info['cached']:
            if not observations:
                import cv2
                ok, thumb = cv2.imencode('.jpg', image)
                if not ok:
                    raise ValueError('Thumbnail encoding failed')
            observations.append([i, t, poses])
        frames.append((t, poses, grid))
    if observations:
        save_observations(engine.home, entry, engine.pose_sha, observations, thumb.tobytes())
    return frames, info.get('sync')


def compare(home, external=None, label_file=None, strides=(1,)):
    engine = Engine(home)
    if not engine.weights:
        raise ValueError('The paired benchmark requires matching temporal weights')
    if external is not None:
        if external.resolve() == home.resolve():
            raise ValueError('Keep external clips and caches outside the app data directory')
        engine.home = external
        entries = list(external_entries(external))
    else:
        entries = list(discover(home))
    labels = annotations(label_file) if label_file else None
    for entry in entries:
        frames, sync = samples(engine, entry, external is not None)
        target = landing_time(entry, labels, sync)
        for stride in strides:
            for offset in range(stride):
                result = evaluate(frames[offset::stride], engine.weights, RelativeReview())
                baseline = score(result, entry.fall, target)
                trial = score(dict(result, combined_ms=result['trial_ms']), entry.fall, target)
                yield dict(clip=entry.key, source=entry.source, fall=int(entry.fall),
                           stride=stride, offset=offset, landing_ms=target, **result,
                           **baseline, trial=trial['combined'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path, help='Local model and demo directory')
    parser.add_argument('csv', type=Path)
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--labels', type=Path, help='URFD camera 0 labels')
    group.add_argument('--external', type=Path, help='Separate CAUCAFall v5 working directory')
    parser.add_argument('--avi', type=Path, help='Remux original CAUCAFall folder on first run')
    parser.add_argument('--rates', action='store_true', help='Also run all stride 2 and 3 phases')
    args = parser.parse_args()
    if args.csv.exists():
        parser.error('Choose a new result file')
    if args.avi:
        if not args.external or args.external.resolve() == args.home.resolve():
            parser.error('Use --avi with a separate --external directory')
        remux(args.avi, args.external)
    rows = list(compare(args.home, args.external, args.labels, (1, 2, 3) if args.rates else (1,)))
    if not rows:
        parser.error('No clips found')
    with args.csv.open('x', newline='', encoding='utf-8') as out:
        writer = csv.DictWriter(out, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    for stride, offset in sorted({(r['stride'], r['offset']) for r in rows}):
        batch = [r for r in rows if (r['stride'], r['offset']) == (stride, offset)]
        print('stride', stride, 'offset', offset, 'clips', len(batch))
        for method in ('rule', 'combined', 'trial'):
            print(method, dict(Counter(r[method] for r in batch)))


if __name__ == '__main__':
    main()

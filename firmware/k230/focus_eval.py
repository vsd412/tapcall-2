"""Compare whole-view, missing-only and small-subject refinement on identical frames."""
import argparse
import csv
import json
from pathlib import Path
from statistics import median

from cross_scene import external_entries
from fall_logic import FallConfig, _pose
from landing_eval import evaluate, landing_time, score
from pose_focus import PoseFocus
from relative_review import RelativeReview
from urfd_eval import annotations
from video_library import atomic_write, digest, discover, encode, observations, signature
from video_review import Engine, is_preview, normalize

BATCH = 12


def has_detail(shape, preview):
    """The preview's depth panel contributes no pixels to the color crop."""
    height, width = shape[:2]
    if preview:
        width //= 2
    return max(width, height) > 320


def sensor_image(raw, preview):
    """Preserve native detail within the existing 2x desktop letterbox geometry."""
    import cv2
    if preview:
        raw = raw[:, raw.shape[1]//2:]
    h, w = raw.shape[:2]
    scale = min(320/w, 240/h)
    width, height = max(1, round(w*scale)), max(1, round(h*scale))
    left, top = (320-width)//2*2, (240-height)//2*2
    image = cv2.resize(raw, (width*2, height*2), interpolation=cv2.INTER_AREA)
    return cv2.copyMakeBorder(image, top, 480-height*2-top, left, 640-width*2-left,
                              cv2.BORDER_CONSTANT)


def frames(entry, original):
    import cv2
    cap = cv2.VideoCapture(str(entry.path), cv2.CAP_FFMPEG)
    try:
        index = -1
        for source, t, people in original:
            if source <= index:
                raise ValueError('Expected increasing source indices')
            while index < source:
                if not cap.grab():
                    raise ValueError('Incomplete video')
                index += 1
            ok, raw = cap.retrieve()
            if not ok:
                raise ValueError('Cannot decode frame')
            right = is_preview(entry.path.name, raw.shape[:2], 'auto')
            if not has_detail(raw.shape, right):
                raise ValueError('A native 320 crop needs more source detail')
            grid = normalize(raw, right)[5::10, 5::10, 1].tobytes()
            yield t, people, grid, sensor_image(raw, right)
    finally:
        cap.release()


def observe(entry, original, path, sig):
    focus = PoseFocus()
    results = []
    for t, people, grid, image in frames(entry, original):
        region = focus.plan(t, people, grid)
        accepted = None
        if region:
            x, y = region
            local = yield image[y:y+320, x:x+320].copy()
            chosen = focus.choose(people, region, local)
            if chosen is not people:
                accepted = chosen
        results.append([t, grid.hex(), region, accepted])
    atomic_write(path, encode(dict(signature=sig, frames=results)))


def infer(engine, jobs):
    """One independent recording per slot. No future frames enter a crop decision."""
    if engine.model is None:
        engine.load_model()
    active = []
    jobs = iter(jobs)
    try:
        while True:
            while len(active) < BATCH:
                job = next(jobs, None)
                if job is None:
                    break
                first = next(job, None)
                if first is not None:
                    active.append((job, first))
            if not active:
                return
            images = [item[1] for item in active]
            batch = images + [images[-1]]*(BATCH-len(images))
            preds = engine.model.predict(batch, imgsz=320, conf=0.35, iou=0.40,
                                         device=engine.device, verbose=False)
            pending = []
            for (job, _), result in zip(active, preds[:len(images)], strict=True):
                try:
                    frame = job.send(result.keypoints.data.cpu().numpy().tolist())
                    pending.append((job, frame))
                except StopIteration:
                    pass
            active = pending
    finally:
        for job, _ in active:
            job.close()


def prepare(engine, root, cache, entries):
    import cv2
    for folder in (engine.home, root):
        if cache.resolve() in (folder.resolve(), (folder/'library').resolve()):
            raise ValueError('Use a separate folder for crop results')
    cache.mkdir(parents=True, exist_ok=True)
    version = [digest(Path(__file__).with_name(f+'.py')) for f in
               ('pose_focus', 'motion_review', 'fall_logic')]
    jobs = []
    for entry in entries:
        path = cache/(entry.key+'.json')
        sig = [2, engine.device, version, signature(root, entry.path, engine.pose_sha)]
        try:
            data = json.loads(path.read_text())
            if data['signature'] == sig and data.get('frames'):
                continue
            if not isinstance(data.get('signature'), list) or 'frames' not in data:
                raise ValueError('Unexpected cache entry')
        except FileNotFoundError:
            pass
        original = observations(root, entry, engine.pose_sha)
        if not original:
            raise ValueError('Missing full-view observations for '+entry.key)
        cap = cv2.VideoCapture(str(entry.path), cv2.CAP_FFMPEG)
        try:
            ok, raw = cap.read()
            if not ok:
                raise ValueError('Could not check source dimensions')
            right = is_preview(entry.path.name, raw.shape[:2], 'auto')
            detail = has_detail(raw.shape, right)
        finally:
            cap.release()
        if detail:
            print('Preparing', entry.key, flush=True)
            jobs.append(observe(entry, original, path, sig))
        else:
            # Preserve the original observations and grid without a second pass.
            base = [(t, grid.hex(), None, None) for _, t, _, _, grid in
                    engine.extract(entry.path, 'auto', {}, entry=entry)]
            atomic_write(path, encode(dict(signature=sig, frames=base)))
    if jobs:
        infer(engine, jobs)


def paired(original, crops, weights, fall, target):
    views = {'base': [], 'rescue': [], 'focus': []}
    attempts = rescued = refined = searches = 0
    for (_, t, people), (stamp, grid, region, selected) in zip(original, crops, strict=True):
        if t != stamp:
            raise ValueError('Inconsistent timestamp')
        grid = bytes.fromhex(grid)
        valid = any(_pose(p, FallConfig) for p in people)
        attempts += bool(region)
        searches += bool(region) and not valid
        rescued += bool(selected) and not valid
        refined += bool(selected) and valid
        views['base'].append((t, people, grid))
        views['rescue'].append((t, people if valid else selected or people, grid))
        views['focus'].append((t, selected or people, grid))
    result = dict(frames=len(original), attempts=attempts, searches=searches,
                  rescued=rescued, refined=refined)
    for name, samples in views.items():
        row = evaluate(samples, weights, RelativeReview())
        result[name+'_tracked'] = row['tracked']
        for method in ('combined', 'trial'):
            ms = row[method+'_ms']
            result[name+'_'+method+'_ms'] = ms
            result[name+'_'+method] = score(dict(row, combined_ms=ms), fall, target)['combined']
    return result


def report(rows):
    for name in ('base', 'rescue', 'focus'):
        for method in ('combined', 'trial'):
            group = [r for r in rows if r['fall']]
            key = name+'_'+method
            counts = [sum(r[key] == s for r in rows) for s in ('tp', 'fp', 'early')]
            print(name, method, 'TP FP early', *counts, 'median fall coverage',
                  round(median(r[name+'_tracked']/r['frames'] for r in group), 4))
    print({k: sum(r[k] for r in rows) for k in ('frames','attempts','searches','rescued','refined')})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('cache', type=Path)
    parser.add_argument('csv', type=Path)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--external', type=Path)
    group.add_argument('--labels', type=Path)
    parser.add_argument('--device', choices=('cpu', 'mps'), default='cpu')
    args = parser.parse_args()
    if args.csv.exists():
        parser.error('Choose a new CSV')
    import cv2
    import torch
    cv2.setNumThreads(1)
    torch.set_num_threads(1)
    if args.device == 'mps':
        torch.mps.set_per_process_memory_fraction(0.5)
    engine = Engine(args.home, args.device)
    if not engine.weights:
        parser.error('Matching temporal weights required')
    root = args.external or args.home
    entries = list(external_entries(root) if args.external else discover(root))
    labels = annotations(args.labels) if args.labels else None
    prepare(engine, root, args.cache, entries)
    rows = []
    for entry in entries:
        original = observations(root, entry, engine.pose_sha)
        data = json.loads((args.cache/(entry.key+'.json')).read_text())
        target = landing_time(entry, labels, (root/'clips'/(entry.key+'-data.csv')).exists())
        row = paired(original, data['frames'], engine.weights, entry.fall, target)
        rows.append(dict(clip=entry.key, source=entry.source, fall=int(entry.fall),
                         landing_ms=target, **row))
    with args.csv.open('x', newline='', encoding='utf-8') as f:
        writer = csv.DictWriter(f, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    report(rows)


if __name__ == '__main__':
    main()

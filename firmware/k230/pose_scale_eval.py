"""CAUCAFall diagnostic. Compare two pose input sizes on the workstation."""
import argparse
import csv
import json
from pathlib import Path
from statistics import median

from cross_scene import external_entries
from landing_eval import evaluate
from relative_review import RelativeReview
from video_library import atomic_write, encode, observations, signature
from video_review import Engine, normalize

BATCH = 4


def predict(engine, frames):
    # A fixed small batch bounds the number of inference shapes. Discard padding.
    batch = frames + [frames[-1]]*(BATCH-len(frames))
    predictions = engine.model.predict(batch, imgsz=640, conf=0.35, iou=0.40,
                                       device=engine.device, verbose=False)
    for result in predictions[:len(frames)]:
        points = result.keypoints.data.cpu().numpy().copy()
        points[..., 1] -= 80
        yield points.tolist()


def infer(engine, entry, original):
    import cv2
    if engine.model is None:
        engine.load_model()
    cap = cv2.VideoCapture(str(entry.path), cv2.CAP_FFMPEG)
    frames, inputs = [], []
    try:
        for source in range(original[-1][0]+1):
            ok, raw = cap.read()
            if not ok:
                raise ValueError('Incomplete video')
            if source != original[len(inputs)][0]:
                continue
            if raw.shape[:2] != (480, 720):
                raise ValueError('Unexpected CAUCAFall v5 dimensions')
            _, t, _ = original[len(inputs)]
            grid = normalize(raw, False)[5::10, 5::10, 1].tobytes()
            # Double the original 320x213 content with 13/14 rows of padding.
            # The square input adds another 80 rows on each side vertically.
            resized = cv2.resize(raw, (640, 426), interpolation=cv2.INTER_AREA)
            frames.append(cv2.copyMakeBorder(resized, 106, 108, 0, 0, cv2.BORDER_CONSTANT))
            inputs.append([source, t, grid.hex()])
            if len(frames) == BATCH or len(inputs) == len(original):
                for sample, poses in zip(inputs[-len(frames):], predict(engine, frames), strict=True):
                    sample.append(poses)
                frames.clear()
    finally:
        cap.release()
    if engine.device == 'mps':
        import torch
        torch.mps.empty_cache()
    return inputs


def paired(original, high, weights):
    if not original or [r[:2] for r in original] != [r[:2] for r in high]:
        raise ValueError('Mismatched frame indices or timestamps')
    results = {}
    for size in (320, 640):
        frames = [(t, pose if size == 640 else low[2], bytes.fromhex(grid))
                  for low, (_, t, grid, pose) in zip(original, high)]
        row = evaluate(frames, weights, RelativeReview())
        results['frames'] = row['frames']
        for name in ('tracked', 'rule_ms', 'combined_ms', 'relative_ms', 'trial_ms'):
            results[name+'_'+str(size)] = row[name]
    return results


def compare(home, work, device='cpu'):
    engine = Engine(home, device)
    if not engine.weights:
        raise ValueError('Matching temporal parameters are required')
    root = work/'scale640'
    root.mkdir(exist_ok=True)
    for n, entry in enumerate(external_entries(work), 1):
        original = observations(work, entry, engine.pose_sha)
        if not original:
            raise ValueError('Run the external 320 comparison first')
        path = root/(entry.key+'.json')
        sig = signature(work, entry.path, engine.pose_sha)
        try:
            cache = json.loads(path.read_text())
            high = cache['frames'] if cache['signature'] == sig else None
        except (OSError, KeyError, TypeError, ValueError):
            high = None
        if not high:
            print('Processing', n, entry.key, flush=True)
            high = infer(engine, entry, original)
            atomic_write(path, encode(dict(signature=sig, frames=high)))
        yield dict(clip=entry.key, fall=int(entry.fall), **paired(original, high, engine.weights))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('work', type=Path)
    parser.add_argument('csv', type=Path)
    parser.add_argument('--device', choices=('cpu', 'mps'), default='cpu',
                        help='Device for uncached samples. Use a fresh cache to change devices.')
    args = parser.parse_args()
    if args.csv.exists():
        parser.error('Choose a new output')
    rows = list(compare(args.home, args.work, args.device))
    with args.csv.open('x', newline='', encoding='utf-8') as out:
        writer = csv.DictWriter(out, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    for fall in (1, 0):
        group = [row for row in rows if row['fall'] == fall]
        for size in ('320', '640'):
            coverage = median(r['tracked_'+size]/r['frames'] for r in group)
            print('falls' if fall else 'daily', size, 'clips', len(group),
                  'median coverage', round(coverage, 4),
                  'baseline hits', sum(r['combined_ms_'+size] is not None for r in group),
                  'trial hits', sum(r['trial_ms_'+size] is not None for r in group))


if __name__ == '__main__':
    main()

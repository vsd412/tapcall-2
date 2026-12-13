"""Desktop only. Cache body keypoints from the RGB half of URFD cam0 previews."""
import argparse
import csv
import hashlib
import json
from pathlib import Path

import cv2
from ultralytics import YOLO


def extract(video, model, device):
    sync = video.with_name(video.name.replace('cam0.mp4', 'data.csv'))
    rows = list(csv.reader(sync.read_text().splitlines()))
    times = [int(row[1]) for row in rows]
    if not rows or any(int(row[0]) != i+1 for i, row in enumerate(rows)) or any(
            b <= a for a, b in zip(times, times[1:])):
        raise ValueError(f'Invalid timestamps in {sync}')
    cap = cv2.VideoCapture(str(video))
    fps = cap.get(cv2.CAP_PROP_FPS)
    frames = []
    try:
        while True:
            batch = []
            for _ in range(16):
                ok, image = cap.read()
                if not ok:
                    break
                if image.shape[:2] != (240, 640):
                    raise ValueError(f'Unexpected preview dimensions in {video}')
                batch.append(cv2.copyMakeBorder(image[:, 320:], 40, 40, 0, 0, cv2.BORDER_CONSTANT))
            if not batch:
                break
            results = model.predict(batch, imgsz=320, conf=0.35, iou=0.40,
                                    device=device, verbose=False)
            for result in results:
                points = result.keypoints.data.cpu().numpy().copy()
                points[..., :2] *= 2
                points[..., 1] -= 80
                frames.append(points.tolist())
    finally:
        cap.release()
    # The published ADL-37 preview has 20 more frames than its sync file.
    if video.name == 'adl-37-cam0.mp4' and (len(frames), len(times)) == (350, 330):
        print('ADL-37: using preview FPS for the entire clip')
        times = [round(i*1000/fps) for i in range(len(frames))]
    if len(frames) != len(times):
        raise ValueError(f'{video}: {len(frames)} frames vs {len(times)} timestamps')
    return dict(times_ms=times, poses=frames)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('clips', type=Path)
    parser.add_argument('cache', type=Path)
    parser.add_argument('weights', type=Path)
    parser.add_argument('--device', default='cpu')
    args = parser.parse_args()
    args.cache.mkdir(exist_ok=True, parents=True)
    digest = hashlib.sha256(args.weights.read_bytes()).hexdigest()
    model = YOLO(str(args.weights))
    for video in sorted(args.clips.glob('*-cam0.mp4'), reverse=True):
        target = args.cache / (video.name.split('-cam0')[0]+'.json')
        if target.exists():
            if json.loads(target.read_text())['weights'] != digest:
                raise ValueError('Use separate cache folders for different weights')
            continue
        print(video.name, flush=True)
        data = extract(video, model, args.device)
        data['weights'] = digest
        temp = target.with_suffix('.tmp')
        temp.write_text(json.dumps(data, allow_nan=False))
        temp.replace(target)


if __name__ == '__main__':
    main()

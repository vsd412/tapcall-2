"""Build local thumbnails and measured pose caches for the desktop demo library."""
import argparse
from pathlib import Path

from video_library import (atomic_write, discover, encode, file_times, observations,
                           revision, save_observations)
from video_review import DEFAULT_HOME, Engine, analyze


def prepare(home, rebuild=False):
    import cv2
    entries = list(discover(home))
    if not entries:
        raise ValueError('找不到本地示例视频，请检查 clips 和 external 目录')
    engine = Engine(home)
    for n, entry in enumerate(entries, 1):
        if (not rebuild and (home/'library'/(entry.key+'.jpg')).is_file()
                and observations(home, entry, engine.pose_sha)):
            continue
        frames, info = [], {}
        preview = None
        for i, t, img, people, _ in engine.extract(entry.path, 'auto', info):
            frames.append([i, t, people])
            if preview is None or (people and i <= info['total']*.4):
                preview = img
        ok, thumb = cv2.imencode('.jpg', preview)
        if not ok:
            raise ValueError(f'无法生成预览图 {entry.key}')
        save_observations(home, entry, engine.pose_sha, frames, thumb.tobytes())
        print(n, '/', len(entries), entry.key, len(frames), flush=True)
    clips = {}
    for entry in entries:
        clip = analyze(engine, entry.path, entry=entry)
        try:
            event = next((f for f in clip.frames if f.rule), None)
            result = (event.route if event else 'review' if clip.events else
                      'none' if any(f.poses for f in clip.frames) else 'empty')
            clips[entry.key] = dict(times=file_times(home, entry), result=result)
        finally:
            clip.close()
    atomic_write(home/'library/index.json', encode(dict(revision=revision(home), clips=clips)))
    print(f'已完成 {len(clips)} 段视频的本地分析')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--home', type=Path, default=DEFAULT_HOME)
    parser.add_argument('--rebuild', action='store_true')
    args = parser.parse_args()
    prepare(args.home.resolve(), args.rebuild)

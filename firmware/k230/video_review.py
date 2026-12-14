"""Local video input for desktop review. No camera, network or alert transport."""
from __future__ import annotations

import csv
from dataclasses import astuple, dataclass, fields
import hashlib
import json
import math
import os
from pathlib import Path
import re
import tempfile

from build_standalone import shadow_source
from fall_logic import PoseFallDetector
from landing_evidence import LandingEvidence
from motion_review import MotionReview
from temporal_pose import ShadowMonitor
from video_library import digest, observations

DEFAULT_HOME = Path(__file__).resolve().parents[3] / 'k230-eval'
FRAME_BYTES = 320*240*3
MAX_MS = 600_000


def is_preview(name, shape, mode):
    if mode == 'full':
        return False
    if mode == 'auto':
        return shape == (240, 640) and bool(
            re.fullmatch(r'(fall|adl)-\d{2}-cam0(?: \(\d+\))?\.mp4', name, re.I))
    if mode != 'right' or shape[1] < 2:
        raise ValueError('无法选取右半幅画面')
    return True


def normalize(image, right):
    """Fit the entire selected image in the camera frame without stretching."""
    import cv2
    if right:
        image = image[:, image.shape[1]//2:]
    h, w = image.shape[:2]
    if (w, h) == (320, 240):
        return image.copy()
    scale = min(320/w, 240/h)
    w, h = max(1, round(w*scale)), max(1, round(h*scale))
    small = cv2.resize(image, (w, h), interpolation=cv2.INTER_AREA)
    x, y = (320-w)//2, (240-h)//2
    return cv2.copyMakeBorder(small, y, 240-y-h, x, 320-x-w, cv2.BORDER_CONSTANT)


def source_times(path, home, total):
    """Only consult local sync data for a byte-identical reference preview."""
    reference = home/'clips'/path.name
    sync = reference.with_name(reference.name.replace('cam0.mp4', 'data.csv'))
    if not sync.is_file() or not reference.is_file() or sync == reference:
        return None
    if not path.samefile(reference):
        if path.stat().st_size != reference.stat().st_size:
            return None
        if hashlib.sha256(path.read_bytes()).digest() != hashlib.sha256(reference.read_bytes()).digest():
            return None
    times = [int(row[1]) for row in csv.reader(sync.read_text().splitlines())]
    if (len(times) == total and times and times[0] == 0
            and all(a < b for a, b in zip(times, times[1:]))):
        return times
    return None


def samples(path, home, mode, info, cancel):
    import cv2
    if path.suffix.lower() not in ('.mp4', '.mov', '.m4v') or not path.is_file():
        raise ValueError('请选择本机 MP4、MOV 或 M4V 视频')
    with path.open('rb') as stream:
        if stream.read(8)[4:] not in (b'ftyp', b'moov', b'wide', b'mdat', b'free'):
            raise ValueError('无法识别视频容器，请先导出为 MP4')
    cap = cv2.VideoCapture(str(path), cv2.CAP_FFMPEG)
    try:
        fps, total = cap.get(cv2.CAP_PROP_FPS), int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
        if not cap.isOpened() or not 0 < fps <= 1000:
            raise ValueError('无法读取视频，请尝试 H.264 格式的 MP4')
        if total/fps > MAX_MS/1000 + 1:
            raise ValueError('请截取不超过 10 分钟的片段')
        index = selected = 0
        last = -1
        while not cancel():
            ok, image = cap.read()
            if not ok:
                break
            if index == 0:
                shape = image.shape[:2]
                right = is_preview(path.name, shape, mode)
                sync = source_times(path, home, total) if right else None
                info.update(right=right, fps=fps, total=total, sync=sync is not None,
                            width=shape[1], height=shape[0])
                start = cap.get(cv2.CAP_PROP_POS_MSEC)
            if image.shape[:2] != shape:
                raise ValueError('视频中途改变了分辨率，请分段检测')
            # Regular source-index sampling preserves the exact URFD stride-2 schedule.
            if index == round(selected*max(1., fps/15)):
                ms = cap.get(cv2.CAP_PROP_POS_MSEC)-start
                t = sync[index] if sync else round(ms if math.isfinite(ms) else 0)
                if t <= last:
                    t = max(last+1, round(index*1000/fps))
                    info['estimated'] = True
                if t > MAX_MS or selected >= 9000:
                    raise ValueError('请截取不超过 10 分钟的片段')
                yield index, t, normalize(image, right)
                last = t
                selected += 1
            index += 1
        if cancel():
            raise InterruptedError
        if not selected or (total and index < total-1):
            raise ValueError('视频为空或解码提前中断，请检查文件完整性')
    finally:
        cap.release()


class Engine:
    def __init__(self, home=DEFAULT_HOME, device=None):
        self.home = home
        pose = home/'yolov8n-pose.pt'
        if not pose.is_file():
            raise ValueError('请先在本地模型目录中放入姿态模型 yolov8n-pose.pt')
        self.pose, self.pose_sha = pose, digest(pose)
        self.device, self.model = device, None
        self.params = next((p for p in (home/'temporal/shadow.json', home/'run2/shadow.json')
                            if p.is_file()), None)
        self.weights = None
        if self.params:
            shadow_source(Path(__file__).parent, self.params)
            spec = json.loads(self.params.read_text())
            if spec['pose'] != self.pose_sha:
                raise ValueError('姿态模型与时序模型不匹配，请检查模型目录')
            self.weights = spec['weights']

    def load_model(self):
        os.environ['YOLO_OFFLINE'] = 'true'
        os.environ['YOLO_AUTOINSTALL'] = 'false'
        os.environ['YOLO_TELEMETRY'] = 'false'
        import torch
        from ultralytics import YOLO
        self.device = self.device or ('mps' if torch.backends.mps.is_available() else 'cpu')
        self.model = YOLO(str(self.pose))

    def extract(self, path, mode, info, cancel=lambda: False, entry=None):
        import cv2
        cached = None
        if entry and entry.path == path and mode == 'auto':
            cached = observations(self.home, entry, self.pose_sha)
        info['cached'] = bool(cached)
        offset = 0
        frames = samples(path, self.home, mode, info, cancel)
        try:
            from itertools import islice
            while batch := list(islice(frames, 16)):
                if cached:
                    rows = cached[offset:offset+len(batch)]
                    if [r[:2] for r in rows] != [[i, t] for i, t, _ in batch]:
                        raise ScheduleMismatch
                    for (i, t, img), (_, _, people) in zip(batch, rows):
                        yield i, t, img, people, img[5::10, 5::10, 1].tobytes()
                    offset += len(batch)
                    continue
                if self.model is None:
                    self.load_model()
                images = [cv2.copyMakeBorder(img, 40, 40, 0, 0, cv2.BORDER_CONSTANT)
                          for _, _, img in batch]
                results = self.model.predict(images, imgsz=320, conf=0.35, iou=0.40,
                                             device=self.device, verbose=False)
                for (i, t, img), result in zip(batch, results, strict=True):
                    if cancel():
                        raise InterruptedError
                    points = result.keypoints.data.cpu().numpy().copy()
                    points[..., :2] *= 2
                    points[..., 1] -= 80
                    yield i, t, img, points.tolist(), img[5::10, 5::10, 1].tobytes()
            if cached and offset != len(cached):
                raise ScheduleMismatch
        finally:
            frames.close()


class ScheduleMismatch(Exception):
    """The decoder supplied a different sampling clock. Reanalyze from scratch."""


@dataclass
class Metrics:
    track_id: int
    drop_heights: float
    peak_heights_s: float
    torso_deg: float
    aspect: float
    motion_heights_s: float | None
    candidate_ms: int | None
    stable_samples: int
    stable_ms: int


@dataclass(frozen=True)
class Inference:
    track: int
    features: list
    hidden: list
    score: float


class ReviewLanding(LandingEvidence):
    """Record the actual movement passed to the landing check, even on pose loss."""
    movement = peak_movement = last_seen = None

    def settled(self, t, grid, movement, low):
        self.movement = movement
        self.peak_movement = max(self.peak, movement)
        self.last_seen = self.last_visible
        return super().settled(t, grid, movement, low)


@dataclass
class Frame:
    index: int
    t: int
    state: str
    poses: list
    rule: bool
    review: str
    score: float
    metrics: Metrics | None = None
    route: str = ''
    event_track: int | None = None
    landing: str = ''
    landing_source: str = ''
    landing_track: int | None = None
    landing_ms: int | None = None
    inference: Inference | None = None
    motion_count: int | None = None
    motion_peak: int | None = None
    lost_ms: int | None = None

    @property
    def confirmed(self):
        return self.rule or bool(self.landing)


class Detector:
    def __init__(self, weights):
        self.rule = PoseFallDetector()
        self.nn = ShadowMonitor(weights) if weights else None
        self.motion = MotionReview()
        self.landing = ReviewLanding()

    def capture(self, tid, features, hidden, score):
        self.inference = Inference(tid, features, hidden, score)

    def update(self, i, t, people, grid):
        result = self.rule.update(people, t/1000)
        rows = result['tracks']
        score, review, landing = 0., None, None
        self.inference = None
        if self.nn:
            score, hit = self.nn.update(self.rule.tracks, rows, t, self.capture)
            review = self.motion.update(t, self.rule.tracks, rows, grid, hit == t)
            self.landing.movement = None
            landing = self.landing.update(t, self.rule.tracks, rows, grid, review)
        poses = [people[r['person_index']] for r in rows]
        event = result['triggered_event']
        frame = Frame(i, t, result['status'], poses, bool(event), review or '', score)
        frame.inference = self.inference
        if self.landing.movement is not None:
            frame.motion_count = self.landing.movement
            frame.motion_peak = self.landing.peak_movement
            frame.lost_ms = t-self.landing.last_seen
        if landing:
            frame.landing, frame.landing_source, frame.landing_track, frame.landing_ms = landing
        elif self.landing.pending:
            # Observation continues during brief pose loss. Never fill missing joints.
            frame.landing_ms = t-self.landing.pending[0]
        if event:
            frame.route = 'fast' if event['fast'] else 'normal'
            frame.event_track = event['track_id']
        # Never combine the speed of one person with the posture of another.
        key, value = ('track_id', frame.event_track) if event else ('state', frame.state)
        row = next((r for r in rows if r[key] == value), None)
        if row:
            tr = next(tr for tr in self.rule.tracks if tr.id == row['track_id'])
            elapsed = t-round(1000*tr.since) if event or tr.state == 'FALL_CANDIDATE' else None
            stable = t-round(1000*tr.settled[0][0]) if tr.settled else 0
            frame.metrics = Metrics(tr.id, row['drop_dist'], row['drop_vel'], row['torso_deg'],
                                    row['aspect_ratio'], row['stillness'] if row['stillness'] < 1e6 else None,
                                    elapsed, len(tr.settled), stable)
        return frame


class Clip:
    """Keep short clips in memory. Longer clips spill to a temporary local file."""
    def __init__(self, path, params):
        self.path, self.params = path, params
        self.info = {}
        self.weights = None
        self.frames = []
        self.events = []
        self.first_confirmation = None
        self.pixels = tempfile.SpooledTemporaryFile(max_size=48*1024*1024)
        self.last_review = -10000
        self.script = None
        self.script_error = ''
        self.script_hits = []

    def close(self):
        self.pixels.close()

    @property
    def outcome(self):
        """Keep rule hits together so landing-only detections can be counted."""
        rule = next((f for f in self.frames if f.rule), None)
        if rule:
            return rule.route
        if self.first_confirmation:
            return self.first_confirmation.landing
        if self.events:
            return 'review'
        return 'none' if any(f.poses for f in self.frames) else 'empty'

    def append(self, frame, image):
        if frame.review:
            if not frame.confirmed and frame.t-self.last_review > 1200:
                self.events.append((len(self.frames), frame.review))
            self.last_review = frame.t
        if frame.confirmed:
            if self.first_confirmation is None:
                self.first_confirmation = frame
            self.events.append((len(self.frames), 'RULE' if frame.rule else frame.landing))
        self.frames.append(frame)
        self.pixels.write(image.tobytes())

    def image(self, n):
        import numpy as np
        self.pixels.seek(n*FRAME_BYTES)
        return np.frombuffer(self.pixels.read(FRAME_BYTES), dtype=np.uint8).reshape(240, 320, 3)

    def report(self, path):
        with path.open('w', newline='', encoding='utf-8-sig') as out:
            writer = csv.writer(out)
            columns = [field.name for field in fields(Metrics)]
            writer.writerow(['frame_index', 'time_ms', 'tracks', 'state', 'rule_event',
                             'review', 'model_score', 'right_half', 'sync_csv', 'route',
                             'event_track', *columns, 'landing_path', 'landing_source',
                             'landing_track', 'landing_elapsed_ms', 'confirmed_event',
                             'script_sha256', 'script_detected', 'score_track',
                             'moving_cells', 'peak_moving_cells', 'lost_ms'])
            digest = self.script.digest if self.script else ''
            for index, f in enumerate(self.frames):
                values = astuple(f.metrics) if f.metrics else ['']*len(columns)
                writer.writerow([f.index, f.t, len(f.poses), f.state, int(f.rule), f.review,
                                 round(f.score, 5) if f.inference else '',
                                 int(self.info['right']), int(self.info['sync']), f.route, f.event_track,
                                 *(round(v, 5) if isinstance(v, float) else v for v in values),
                                 f.landing, f.landing_source, f.landing_track, f.landing_ms,
                                 int(f.confirmed), digest,
                                 int(self.script_hits[index]) if self.script_hits else '',
                                 f.inference.track if f.inference else '',
                                 f.motion_count, f.motion_peak, f.lost_ms])

    def board(self, path, focus):
        from build_rgb_replay import pack_frames, write_replay
        if not self.params:
            raise ValueError('板端复测需要本地时序模型')
        # Retain history before the selected frame. Cap the IDE script size.
        start = max(0, focus-30)
        stop = min(len(self.frames), max(40, focus+10))
        while True:
            records = pack_frames((self.frames[i].t, self.image(i)) for i in range(start, stop))
            try:
                write_replay(path, self.params, 'video_%d' % self.frames[focus].t,
                             records, max_bytes=4_500_000, landing=True)
                return self.frames[start].t, self.frames[stop-1].t
            except OverflowError:
                if stop-focus > 2:
                    stop = max(focus+1, stop-6)
                elif start < focus:
                    start = min(focus, start+5)
                else:
                    raise


def analyze(engine, path, mode='auto', progress=lambda n: None, cancel=lambda: False, entry=None,
            script=None):
    clip = Clip(path, engine.params)
    clip.weights = engine.weights
    observations = []
    detector = Detector(engine.weights)
    try:
        args = (entry,) if entry else ()
        for i, t, image, people, grid in engine.extract(path, mode, clip.info, cancel, *args):
            if script:
                observations.append((t, people, grid))
            clip.append(detector.update(i, t, people, grid), image)
            if len(clip.frames) % 16 == 0:
                progress(min(99, int((i+1)*100/max(1, clip.info['total']))))
        if script:
            clip.script = script
            try:
                clip.script_hits = script.run(observations, cancel)
            except InterruptedError:
                raise
            except (ValueError, OSError) as exc:
                clip.script_error = str(exc)
        return clip
    except ScheduleMismatch:
        clip.close()
        if not entry:
            raise
        return analyze(engine, path, mode, progress, cancel, script=script)
    except BaseException:
        clip.close()
        raise

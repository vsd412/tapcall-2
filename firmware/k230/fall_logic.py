"""Temporal pose detector. Image y increases downward. See README for rationale."""
import math


class FallConfig:
    """Distances use upright heights, speeds use upright heights per second."""
    min_conf = 0.25
    min_points = 5
    max_tracks = 4
    stale_sec = 1.5
    window_sec = 0.45
    min_velocity = 0.75
    min_drop = 0.20
    max_stillness = 0.15
    confirm_sec = 1.8
    cooldown_sec = 12.0


def _anchor(points, indices):
    group = [points[i] for i in indices if points[i]]
    if group:
        return tuple(sum(p[k] for p in group) / len(group) for k in (0, 1))


def _pose(raw, cfg):
    if isinstance(raw, dict):
        raw = raw.get("keypoints")
    if not isinstance(raw, (list, tuple)) or len(raw) != 17:
        return
    pts = []
    for p in raw:
        try:
            x, y, c = float(p[0]), float(p[1]), float(p[2])
            valid = abs(x) < 1e7 and abs(y) < 1e7 and cfg.min_conf <= c <= 1
        except (ValueError, TypeError, IndexError, KeyError, OverflowError):
            valid = False
        pts.append((x, y) if valid else None)
    good = [p for p in pts if p]
    a = _anchor(pts, (5, 6)) or _anchor(pts, range(5))
    b = _anchor(pts, (11, 12))
    if len(good) < cfg.min_points or not a or not b:
        return
    dx, dy = a[0]-b[0], a[1]-b[1]
    torso = math.sqrt(dx*dx + dy*dy)
    if torso < 2:
        return
    xs, ys = zip(*good)
    return (pts, ((a[0]+b[0])/2, (a[1]+b[1])/2), torso,
            math.atan2(abs(dx), abs(dy))*180/math.pi, max(xs)-min(xs), max(ys)-min(ys))


class _Track:
    def __init__(self, ident, pose, t):
        self.id = ident
        self.center = pose[1]
        self.height = max(1, pose[2]*2.7)
        self.last = t
        self.history = []
        self.state = "UPRIGHT"
        self.sent = -1e20
        self.since = t
        self.strength = 0

    def observe(self, pose, t, cfg):
        pts, center, torso, angle, width, height = pose
        if angle < 30 and height > 2.1*torso and pts[15:17] != [None, None]:
            self.height += 0.12*(height-self.height)
        ref = self.height
        aspect = width/max(1, height)
        collapsed = (angle > 58 and height < 0.7*ref) or (aspect > 0.9 and height < 0.5*ref)
        low = angle > 38 or height < 0.64*ref
        history = [s for s in self.history if t-s[0] <= cfg.window_sec]
        history.append((t, center[1], pts))
        self.history = history
        velocity = distance = movement = 0
        for j, (end, y, _) in enumerate(history):
            for start, old_y, _ in history[:j]:
                if end-start >= 0.09:
                    velocity = max(velocity, (y-old_y)/((end-start)*ref))
        for start, old_y, _ in history:
            distance = max(distance, (center[1]-old_y)/ref)
        if len(history) > 1:
            start, _, old = history[0]
            shifts = [math.sqrt((p[0]-q[0])**2+(p[1]-q[1])**2)
                      for p, q in zip(pts, old) if p and q]
            movement = sum(shifts)/(len(shifts)*ref*(t-start)) if shifts else 1e6
        self.center, self.last = center, t
        event = None
        if self.state == "FALL_CONFIRMED" and low:
            pass
        elif not collapsed:
            self.state = "BENDING_OR_LOW" if low else "UPRIGHT"
        elif self.state == "FALL_CANDIDATE":
            if t-self.since >= cfg.confirm_sec and movement <= cfg.max_stillness:
                self.state = "FALL_CONFIRMED"
                if t-self.sent >= cfg.cooldown_sec:
                    self.sent = t
                    score = int(min(100, 60+15*self.strength+15*(1-movement/cfg.max_stillness)))
                    event = dict(score=score, track_id=self.id, uart_line="FALL:%d\n"%score,
                                 reason="Rapid descent followed by sustained low posture and stillness")
        elif velocity >= cfg.min_velocity and distance >= cfg.min_drop:
            self.since, self.state = t, "FALL_CANDIDATE"
            self.strength = min(2, velocity/cfg.min_velocity)
        else:
            self.state = "LYING_SLOW"
        return dict(track_id=self.id, state=self.state, torso_deg=angle, aspect_ratio=aspect,
                    drop_vel=velocity, drop_dist=distance, stillness=movement, H_ref=ref), event


class PoseFallDetector:
    """Pass raw COCO lists or dictionaries with keypoints and optional bbox.

    Only observed tracks are returned. person_index indexes the input frame.
    Simultaneous confirmations are queued and delivered one per update.
    """
    def __init__(self, config=None):
        self.cfg = config or FallConfig()
        self.tracks = []
        self.next_id = 1
        self.pending = []
        self.time = None

    def update(self, persons, timestamp_s):
        t, cfg = timestamp_s, self.cfg
        if self.time is not None and t <= self.time:
            raise ValueError("timestamps must increase")
        self.time = t
        self.tracks = [tr for tr in self.tracks if t-tr.last <= cfg.stale_sec]
        poses = [_pose(p, cfg) for p in persons]
        pairs = []
        for i, pose in enumerate(poses):
            if pose:
                for j, tr in enumerate(self.tracks):
                    d = sum((x-y)**2 for x, y in zip(tr.center, pose[1]))
                    if d < (0.85*tr.height)**2:
                        pairs.append((d, i, j))
        matches, used = {}, []
        for _, i, j in sorted(pairs):
            if i not in matches and j not in used:
                matches[i] = self.tracks[j]
                used.append(j)
        result = []
        for i, pose in enumerate(poses):
            if not pose:
                continue
            tr = matches.get(i)
            if tr is None:
                if len(self.tracks) >= cfg.max_tracks:
                    continue
                tr = _Track(self.next_id, pose, t)
                self.next_id += 1
                self.tracks.append(tr)
            row, event = tr.observe(pose, t, cfg)
            row["person_index"] = i
            result.append(row)
            if event:
                self.pending.append(event)
        priority = ("UPRIGHT", "BENDING_OR_LOW", "LYING_SLOW", "FALL_CANDIDATE", "FALL_CONFIRMED")
        status = max((priority.index(r["state"]) for r in result)) if result else -1
        return dict(status=priority[status] if result else "EMPTY", tracks=result,
                    triggered_event=self.pending.pop(0) if self.pending else None)

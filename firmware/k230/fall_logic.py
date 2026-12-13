"""Temporal pose detector. Image y increases downward. See README for rationale."""
import math


class FallConfig:
    """Distances use upright heights, speeds use upright heights per second."""
    min_conf = 0.25
    min_points = 5
    max_tracks = 4
    stale_sec = 2.5
    window_sec = 0.50
    descent_window_sec = 1.80
    min_velocity = 0.46
    min_drop = 0.16
    min_ang_vel = 65.0
    min_angle_delta = 35.0
    min_velocity_ang = 0.35
    min_drop_ang = 0.14
    max_stillness = 0.18
    confirm_sec = 1.8
    gap_sec = 0.55
    strong_velocity = 0.80
    strong_drop = 0.36
    strong_confirm_sec = 0.70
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
            math.atan2(abs(dx), abs(dy))*180/math.pi, max(xs)-min(xs), max(ys)-min(ys), len(good))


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
        self.settled = []
        self.upright_streak = 0

    def observe(self, pose, t, cfg):
        pts, center, torso, angle, width, height, _ = pose
        if angle < 30 and height > 2.1*torso and pts[15:17] != [None, None]:
            self.height += 0.12*(height-self.height)
        ref = self.height
        aspect = width/max(1, height)
        collapsed = (angle > 52 and height < 0.72*ref) or (aspect > 0.88 and height < 0.55*ref)
        low = angle > 36 or height < 0.66*ref
        if t-self.last > cfg.gap_sec:
            self.history = []
            self.settled = []
            if self.state == "FALL_CANDIDATE":
                self.state = "LYING_SLOW"
        history = [s for s in self.history[-63:] if t-s[0] <= cfg.descent_window_sec]
        history.append((t, center[1], angle, pts))
        self.history = history
        # 3-frame median over (y, angle) rejects single-frame keypoint dropout spikes.
        ys = [s[1] for s in history]
        angs = [s[2] for s in history]
        n = len(history)
        med_y = [sorted(ys[max(0,i-1):min(n,i+2)])[len(ys[max(0,i-1):min(n,i+2)])//2] for i in range(n)]
        med_a = [sorted(angs[max(0,i-1):min(n,i+2)])[len(angs[max(0,i-1):min(n,i+2)])//2] for i in range(n)]
        velocity = distance = ang_vel = delta_angle = 0
        movement = 1e6
        for j in range(n):
            end = history[j][0]
            for i in range(j):
                dt = end - history[i][0]
                if 0.25 <= dt <= 1.00:
                    velocity = max(velocity, (med_y[j]-med_y[i])/(dt*ref))
                    ang_vel = max(ang_vel, (med_a[j]-med_a[i])/dt)
        for i in range(n):
            distance = max(distance, (med_y[-1]-med_y[i])/ref)
            delta_angle = max(delta_angle, med_a[-1]-med_a[i])
        recent = [s for s in history if t-s[0] <= cfg.window_sec]
        if len(recent) > 1:
            start, _, _, old = recent[0]
            shifts = [math.sqrt((p[0]-q[0])**2+(p[1]-q[1])**2)
                      for p, q in zip(pts, old) if p and q]
            movement = sum(shifts)/(len(shifts)*ref*(t-start)) if shifts else 1e6
        self.center, self.last = center, t
        event = None
        rapid = (
            (velocity >= cfg.min_velocity and distance >= cfg.min_drop)
            or (ang_vel >= cfg.min_ang_vel and delta_angle >= cfg.min_angle_delta
                and distance >= cfg.min_drop_ang and velocity >= cfg.min_velocity_ang)
        )
        strong = velocity >= cfg.strong_velocity and distance >= cfg.strong_drop
        if collapsed and strong and angle > 50:
            self.settled = [s for s in self.settled if t-s[0] <= 0.40]
            # Ignore earlier descent samples, but never skip an intervening jump.
            for i in range(len(self.settled)-1, -1, -1):
                _, x, y = self.settled[i]
                if (x-center[0])**2+(y-center[1])**2 > (0.10*ref)**2:
                    self.settled = self.settled[i+1:]
                    break
            self.settled.append((t, center[0], center[1]))
        else:
            self.settled = []
        if self.state == "FALL_CONFIRMED":
            if not low and angle < 32:
                self.upright_streak += 1
                if self.upright_streak >= 3:
                    self.state = "UPRIGHT"
                    self.upright_streak = 0
            else:
                self.upright_streak = 0
        elif not collapsed:
            self.upright_streak = 0
            self.state = "BENDING_OR_LOW" if low else "UPRIGHT"
        elif self.state == "FALL_CANDIDATE":
            # Require several observed low poses near the same location.
            # Joint jitter is common when limbs overlap on the ground.
            stable = (len(self.settled) >= 3 and t-self.settled[0][0] >= 0.18)
            fast = stable and t-self.since >= cfg.strong_confirm_sec
            if fast or (t-self.since >= cfg.confirm_sec and movement <= cfg.max_stillness):
                self.state = "FALL_CONFIRMED"
                self.upright_streak = 0
                if t-self.sent >= cfg.cooldown_sec:
                    self.sent = t
                    score = int(min(100, 60+15*self.strength+15*max(0, 1-movement/cfg.max_stillness)))
                    event = dict(score=score, track_id=self.id, uart_line="FALL:%d\n"%score,
                                 fast=fast, reason="Rapid descent followed by sustained low posture and stillness")
        # A person may rotate before descending. Reconsider a slow lie
        # only when a strong downward motion follows.
        elif rapid and (self.state != "LYING_SLOW" or strong):
            self.since, self.state = t, "FALL_CANDIDATE"
            self.strength = min(2, max(velocity/cfg.min_velocity, ang_vel/cfg.min_ang_vel))
        else:
            self.state = "LYING_SLOW"
        return dict(track_id=self.id, state=self.state, torso_deg=angle, aspect_ratio=aspect,
                    drop_vel=velocity, drop_dist=distance, ang_vel=ang_vel, stillness=movement,
                    H_ref=ref), event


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
        raw_poses = [_pose(p, cfg) for p in persons]
        # Suppress duplicate overlapping detections on the same person (e.g. while lying down).
        ranked = sorted([(i, p) for i, p in enumerate(raw_poses) if p],
                        key=lambda item: item[1][6], reverse=True)
        poses = [None] * len(persons)
        kept = []
        for i, pose in ranked:
            dup = False
            for kp in kept:
                dx = pose[1][0] - kp[1][0]
                dy = pose[1][1] - kp[1][1]
                span = max(pose[2], kp[2]) * 2.7
                if dx*dx + dy*dy < (0.35 * span) ** 2:
                    dup = True
                    break
            if not dup:
                poses[i] = pose
                kept.append(pose)
        pairs = []
        for i, pose in enumerate(poses):
            if pose:
                for j, tr in enumerate(self.tracks):
                    d = sum((x-y)**2 for x, y in zip(tr.center, pose[1]))
                    radius = (1.15 if tr.state in ("FALL_CANDIDATE", "FALL_CONFIRMED") else 0.85) * tr.height
                    if d < radius * radius:
                        pairs.append((d, i, j))
        matches, used = {}, []
        for _, i, j in sorted(pairs):
            if i not in matches and j not in used:
                matches[i] = self.tracks[j]
                used.append(j)
        for j, tr in enumerate(self.tracks):
            if j not in used and tr.state == "FALL_CANDIDATE" and t-tr.last > cfg.gap_sec:
                tr.state = "LYING_SLOW"
                tr.history = []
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

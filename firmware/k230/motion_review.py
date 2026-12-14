"""Test-only motion corroboration for a fixed 640x480 camera, y increasing down."""


def sample_grid(image):
    """Copy a sparse green plane from a CHW camera frame before buffer reuse."""
    return bytes(image[1, 10::20, 10::20].copy().tobytes())


def motion_stats(a, b):
    """Count changed cells and locate their centroid on the 32x24 grid."""
    count = sx = sy = bottom = upper = 0
    for index in range(768):
        if abs(a[index]-b[index]) > 24:
            count += 1
            x, y = index % 32, index // 32
            sx += x
            sy += y
            if y >= 20:
                bottom += 1
            if y < 12:
                upper += 1
    # Reject large scene changes such as cuts, exposure jumps or camera motion.
    if count > 192 or upper > 65:
        return None
    return count, sx/max(1, count), sy/max(1, count), bottom


class MotionReview:
    """Independent diagnostic. Never writes to the rule detector or UART."""

    def __init__(self, low_review=True, loss_review=True):
        self.low_review = low_review
        self.loss_review = loss_review
        self.last_hit = -10000
        self.source = ''
        self.multiple_until = -1
        self.last = None
        self.clear_evidence()

    def clear_evidence(self):
        self.grids = []
        self.history = []
        self.changes = []
        self.anchor = None
        self.peak = None
        self.ident = None
        self.pending_low = None
        self.low = []
        self.loss = None
        self.change_since = None

    def after_loss(self, t, grid):
        """Corroborate an interrupted descent away from the image border."""
        if not self.loss:
            return False
        stamp, x, y, h, before = self.loss
        if not 350 <= t-stamp <= 700:
            return False
        stats = motion_stats(before, grid)
        if stats:
            n, cx, cy, _ = stats
            if (n >= 18 and abs(cx*20+10-x) < 0.65*h
                    and cy*20+10 >= max(315, y-35)):
                if self.change_since is None:
                    self.change_since = t
                return t-self.change_since >= 80
        self.change_since = None
        return False

    def observe_low(self, t, track, row, supported):
        """Review sustained low poses, including falls along the camera axis."""
        _, y = track.center
        h = track.height
        if y < 290 or row['state'] == 'UPRIGHT':
            self.low = []
            self.pending_low = None
            return
        if self.pending_low and y < self.pending_low[1]-0.16*h:
            self.pending_low = None
        points = track.history[-1][3]
        ys = [pt[1] for pt in points if pt]
        extent = (max(ys)-min(ys))/h
        aspect = row['aspect_ratio']
        side = row['torso_deg'] >= 52 and aspect >= 1 and extent < 0.62
        # In a frontal fall the torso may remain vertical in the image.
        front = (y >= 330 and extent < 0.55 and aspect > 0.62
                 and row['drop_vel'] >= 0.7 and row['drop_dist'] >= 0.48)
        if not (side or front):
            self.low = []
            return
        if self.low and t-self.low[-1][0] > 180:
            self.low = []
        self.low = [(u, v) for u, v in self.low if t-u <= 450]
        self.low.append((t, y))
        if (not self.pending_low and t-self.last_hit > 1800 and supported
                and row['drop_dist'] >= 0.30 and row['drop_vel'] >= 0.40
                and len(self.low) >= 3 and t-self.low[0][0] >= 120):
            levels = [v for _, v in self.low]
            if max(levels)-min(levels) < 0.15*h:
                self.pending_low = (t, y)

    def observe(self, t, track, row, grid):
        x, y = track.center
        height = track.height
        self.history.append((t, x, y, height, row['torso_deg']))
        self.loss = self.change_since = None
        if (self.loss_review and t-self.last_hit > 1800 and y >= 290 and 96 < x < 544
                and any(200 <= t-u <= 850 and by < 245 and angle < 30
                        and y-by >= 0.45*height and abs(x-bx) < 0.80*height
                        for u, bx, by, _, angle in self.history)):
            self.loss = (t, x, y, height, grid)
        if y < 280 or (row['state'] == 'UPRIGHT' and y < 320):
            self.anchor = self.peak = None
        elif (row['drop_vel'] >= 0.55 and row['drop_dist'] >= 0.18
              and any(180 <= t-u <= 500 and y-by >= 0.20*max(height, bh)
                      and abs(x-bx) < 0.80*height for u, bx, by, bh, _ in self.history)):
            self.anchor = (t, x, height)

    def edge(self, t, stats):
        if not self.anchor:
            return False
        stamp, x, height = self.anchor
        if not 120 <= t-stamp <= 600:
            return False
        count, cx, cy, bottom = stats
        near = abs(cx*20+10-x) < 0.60*height
        if self.peak and t-self.peak[0] > 250:
            self.peak = None
        # Require slowing near the lower edge after concentrated movement there.
        if (self.peak and t-self.peak[0] >= 60 and count <= 0.75*self.peak[1]
                and (count <= 4 or (cy >= 19 and near))):
            self.anchor = self.peak = None
            return True
        if (count >= 12 and cy >= 19.5 and bottom >= 0.60*count and near
                and any(200 <= t-u <= 550 and m >= 10 and cy-oy >= 3 and abs(cx-ox) < 8
                        for u, m, ox, oy in self.changes)):
            if not self.peak or count > self.peak[1]:
                self.peak = (t, count)
        return False

    def update(self, t, tracks, rows, grid, nn_hit):
        """Return a review source for this frame only. Use integer milliseconds."""
        if len(grid) != 768:
            raise ValueError('Expected a 32 by 24 grid')
        if self.last is not None and t <= self.last:
            raise ValueError('Frame time must increase')
        if len(rows) > 1:
            self.multiple_until = t+550
        if t <= self.multiple_until:
            # A global motion map cannot assign movement to one of two people.
            # Preserve the independent track model and disable edge inference.
            self.clear_evidence()
            self.last = t
            if nn_hit and rows:
                self.last_hit = t
                self.source = 'POSE'
                return self.source
            return None
        if ((self.last is not None and t-self.last > 250)
                or (rows and self.ident is not None and rows[0]['track_id'] != self.ident)):
            self.clear_evidence()
        self.last = t
        self.grids = [s for s in self.grids if t-s[0] <= 250]
        prior = min(self.grids, key=lambda p: abs(t-p[0]-140)) if self.grids else None
        self.grids.append((t, grid))
        self.history = [s for s in self.history if t-s[0] <= 850]
        self.changes = [s for s in self.changes if t-s[0] <= 1000]
        stats = None
        if prior and t-prior[0] >= 90:
            stats = motion_stats(prior[1], grid)
            if stats is None:
                self.clear_evidence()
                return None
            self.changes.append((t, stats[0], stats[1], stats[2]))
        signal = None
        if rows:
            self.peak = None
            self.ident = rows[0]['track_id']
            track = next(tr for tr in tracks if tr.id == self.ident)
            self.observe(t, track, rows[0], grid)
            # A near-field review needs visible motion as well as a pose score.
            x, y = track.center
            minimum = 32 if y > 360 else 20
            supported = any(n >= minimum and abs(cx*20+10-x) <= track.height
                            for _, n, cx, _ in self.changes)
            if nn_hit and (y <= 360 or supported):
                signal = 'POSE'
            elif self.low_review:
                self.observe_low(t, track, rows[0], supported)
        elif stats and self.edge(t, stats):
            signal = 'EDGE'
        elif self.after_loss(t, grid):
            signal = 'LOSS'
        # Give a recovery or an earlier review time to supersede this cue.
        if not signal and self.pending_low and t-self.pending_low[0] >= 450:
            signal = 'LOW'
        if not signal:
            return None
        self.pending_low = self.loss = None
        self.source = signal
        self.last_hit = t
        return self.source

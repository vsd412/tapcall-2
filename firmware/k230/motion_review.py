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

    def __init__(self):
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

    def observe(self, t, track, row):
        x, y = track.center
        height = track.height
        self.history.append((t, x, y, height))
        if y < 280 or (row['state'] == 'UPRIGHT' and y < 320):
            self.anchor = self.peak = None
        elif (row['drop_vel'] >= 0.55 and row['drop_dist'] >= 0.18
              and any(180 <= t-u <= 500 and y-by >= 0.20*max(height, bh)
                      and abs(x-bx) < 0.80*height for u, bx, by, bh in self.history)):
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
        self.history = [s for s in self.history if t-s[0] <= 600]
        self.changes = [s for s in self.changes if t-s[0] <= 1000]
        stats = None
        if prior and t-prior[0] >= 90:
            stats = motion_stats(prior[1], grid)
            if stats is None:
                self.clear_evidence()
                return None
            self.changes.append((t, stats[0], stats[1], stats[2]))
        if rows:
            self.peak = None
            self.ident = rows[0]['track_id']
            track = next(tr for tr in tracks if tr.id == self.ident)
            self.observe(t, track, rows[0])
            # A near-field review needs visible motion as well as a pose score.
            if not nn_hit:
                return None
            x, y = track.center
            if y > 360 and not any(n >= 32 and abs(cx*20+10-x) <= track.height
                                   for _, n, cx, _ in self.changes):
                return None
            self.source = 'POSE'
        elif stats and self.edge(t, stats):
            self.source = 'EDGE'
        else:
            return None
        self.last_hit = t
        return self.source

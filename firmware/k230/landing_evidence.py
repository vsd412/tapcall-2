"""Experimental, causal second check for fixed-camera review. No alert transport."""
from motion_review import motion_stats


class LandingEvidence:
    """Combine a recent review with independent observations of descent and settling.

    The input is a 32x24 green grid and the visible tracks for one camera frame.
    Coordinates use the detector's 640x480 plane. Times are integer milliseconds.
    """

    def __init__(self):
        self.last = None
        self.blocked_until = -1
        self.clear()

    def clear(self):
        self.ident = self.last_visible = None
        self.before = []
        self.grids = []
        self.cancel()

    def cancel(self):
        self.pending = None
        self.last_low = None
        self.samples = []
        self.source = ''
        self.peak = 0

    def motion(self, t, grid):
        self.grids = [p for p in self.grids if t-p[0] <= 260]
        prior = min(self.grids, key=lambda p: abs(t-p[0]-150)) if self.grids else None
        if not self.grids or t-self.grids[-1][0] >= 30:
            self.grids.append((t, grid))
        if not prior or t-prior[0] < 90:
            return None
        stats = motion_stats(prior[1], grid)
        if stats is None:
            self.clear()
            return None
        return stats[0]

    def observe(self, t, track, row, grid):
        self.last_visible = t
        x, y = track.center
        height = track.height
        ys = [pt[1] for pt in track.history[-1][3] if pt]
        extent = (max(ys)-min(ys))/height
        angle, ratio = row['torso_deg'], row['aspect_ratio']
        upright = angle < 45 and ratio < 0.85 and extent > 0.65
        low = ((angle > 48 and ratio > 0.78 and extent < 0.80)
               or (extent < 0.58 and ratio > 0.62))
        # Bound grid storage even with a high input frame rate.
        if upright and (not self.before or t-self.before[-1][0] >= 60):
            self.before.append((t, x, y, height, grid))
        if self.pending:
            since, by, h, base, px, py = self.pending
            if y < py-0.16*h or abs(x-px) > h or (upright and y < by+0.32*h):
                self.cancel()
                self.before = []
                return False
            if y > py:
                self.pending = (since, by, h, base, x, y)
        elif row['drop_vel'] >= 0.46 and y >= 260:
            # At least two earlier non-collapsed observations of this person.
            prior = [p for p in self.before if t-p[0] >= 200
                     and abs(x-p[1]) < 1.15*p[3] and y-p[2] >= 0.25*p[3]]
            if len(prior) >= 2 and prior[-1][0]-prior[0][0] >= 90:
                _, _, by, h, base = min(prior, key=lambda p: p[2])
                if low or y-by >= 0.40*h:
                    self.pending = (t, by, h, base, x, y)
        return low

    def settled(self, t, grid, movement, low):
        since, by, h, base, x, y = self.pending
        self.peak = max(self.peak, movement)
        self.samples = [s for s in self.samples if t-s[0] <= 440]
        if self.samples and t-self.samples[-1][0] < 30:
            return
        self.samples.append((t, grid, y, low))
        if (not self.source or self.peak < 12 or t-since < 320
                or movement > 0.8*self.peak):
            return
        # Three observations at distinct times spanning at least 180 ms.
        prior = [s for s in self.samples[:-2] if t-s[0] >= 180]
        if not prior:
            return
        first = prior[-1]
        middle = min(self.samples[1:-1], key=lambda p: abs(2*p[0]-first[0]-t))
        if middle[0] <= first[0]:
            return
        # Count the same pixels displaced from the original upright appearance
        # throughout the interval, below and near the observed descent.
        floor = max(260, by+0.25*h, y-0.18*h)
        changed = persistent = 0
        for i in range(32*int(floor//20), 768):
            if abs(20*(i%32)+10-x) >= 0.72*h or abs(grid[i]-base[i]) <= 24:
                continue
            changed += 1
            if abs(first[1][i]-base[i]) > 24 and abs(middle[1][i]-base[i]) > 24:
                persistent += 1
        if persistent < max(7, min(20, 0.04*(h/20)**2)):
            return
        # Jittering joints need not cancel a persistent low body. If the track
        # is lost, require more pronounced descent and quieter image motion.
        # A pose can disappear before edge motion settles. Retain just the
        # timestamp for the loss window, without extending the pixel history.
        recent_low = (self.last_low is not None
                      and t-self.last_low <= (700 if self.source == 'EDGE' else 440))
        if self.last_visible == t:
            if (low and (first[3] or middle[3]) and y-first[2] < 0.12*h
                    and movement < max(25, 0.75*changed)):
                return 'BODY'
        elif (t-self.last_visible >= 120 and y >= 300 and movement <= max(10, 0.40*changed)
              and (y-by >= 0.36*h or recent_low)):
            return 'OCCLUDED'

    def update(self, t, tracks, rows, grid, review):
        if len(grid) != 768:
            raise ValueError('Expected a 32 by 24 grid')
        if self.last is not None:
            if t <= self.last:
                raise ValueError('Frame time must increase')
            if t-self.last > 250:
                self.clear()
        self.last = t
        if len(rows) > 1:
            self.clear()
            self.blocked_until = t+800
        if t <= self.blocked_until:
            return
        if rows and self.ident is not None and (rows[0]['track_id'] != self.ident
                                                or t-self.last_visible > 550):
            self.clear()
        movement = self.motion(t, grid)
        self.before = [s for s in self.before if t-s[0] <= 2200]
        if self.pending and t-self.pending[0] > 1600:
            self.cancel()
            self.before = []
        low = False
        if rows:
            row = rows[0]
            self.ident = row['track_id']
            track = next(tr for tr in tracks if tr.id == self.ident)
            low = self.observe(t, track, row, grid)
        if not self.pending:
            return
        if low:
            self.last_low = t
        if review and not self.source:
            self.source = review
        if movement is None:
            return
        mode = self.settled(t, grid, movement, low)
        if mode:
            event = (mode, self.source, self.ident, t-self.pending[0])
            self.clear()
            self.blocked_until = t+1800
            return event

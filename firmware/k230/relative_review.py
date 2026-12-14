"""Optional fixed-camera experiment. Uses observed tracks, never emits an alert."""
from motion_review import motion_stats


class RelativeReview:
    """Check collapse relative to the person's own upright pose in a 640x480 view."""

    def __init__(self):
        self.last = None
        self.blocked_until = -1
        self.clear()

    def clear(self):
        self.upright = []
        self.grids = []
        self.ident = self.visible = None
        self.pending = None
        self.flat = []
        self.peak = 0

    def start(self, t, x, y, top, extent, angle, ratio, speed):
        # Anchor the scale before the estimated body height starts shrinking.
        prior = [p for p in self.upright if t-p[0] >= 240 and abs(p[1]-x) < 1.05*p[3]]
        if len(prior) < 2 or prior[-1][0]-prior[0][0] < 100:
            return
        _, _, by, height, high, base = min(prior, key=lambda p: p[4])
        delay = t-prior[-1][0]
        drop = (y-by)/height
        # Away from the camera, rotation can dominate vertical displacement.
        quick = speed >= 0.50 or (delay <= 700 and speed >= 0.28) or delay <= 500
        turn = (quick and angle >= 56 and ratio >= 1.15 and extent < 0.60*height
                and drop > 0.10 and top-high > 0.32*height)
        plunge = (drop > 0.40 and speed > 0.85 and top-high > 0.48*height
                  and extent < 0.68*height)
        if turn or plunge:
            self.pending = (t, x, y, height, by, base, high)
            self.peak = max(s[2] for s in self.grids)

    def observe(self, t, track, row, grid):
        self.ident, self.visible = track.id, t
        x, y = track.center
        height = track.height
        ys = [point[1] for point in track.history[-1][3] if point]
        top = min(ys)
        extent = max(ys)-top
        angle, ratio = row['torso_deg'], row['aspect_ratio']
        if not self.pending:
            if (angle < 40 and extent > 0.72*height and ratio < 0.8 and height > 85
                    and (not self.upright or t-self.upright[-1][0] >= 30)):
                self.upright.append((t, x, y, height, top, grid))
            self.start(t, x, y, top, extent, angle, ratio, row['drop_vel'])
        if not self.pending:
            return
        start, px, py, height, by, base, high = self.pending
        if (abs(x-px) > 0.85*height or y < py-0.15*height or extent > 0.80*height
                or top-high < 0.23*height):
            self.clear()
            return
        self.pending = (start, x, max(y, py), height, by, base, high)
        if angle >= 58 and ratio >= 1.45 and extent < 0.55*height:
            if not self.flat or t-self.flat[-1][0] >= 30:
                self.flat.append((t, y))
        else:
            self.flat = []

    def check(self, t, grid, motion):
        start, x, y, height, by, base, _ = self.pending
        self.peak = max(self.peak, motion)
        self.flat = [p for p in self.flat if t-p[0] <= 600]
        if t-start < 400 or self.peak < 8 or motion > self.peak*0.55:
            return
        # Only count cells close to the observed landing, changed at both times.
        earlier = [s[1] for s in self.grids if t-s[0] >= 200]
        if not earlier:
            return
        old = earlier[-1]
        count = 0
        for i in range(768):
            if (abs(i%32*20+10-x) < 0.78*height and y-0.18*height < i//32*20+10 < y+0.46*height
                    and abs(grid[i]-base[i]) > 24 and abs(old[i]-base[i]) > 24):
                count += 1
        if count < max(5, 0.06*(height/20)**2):
            return
        if self.visible == t:
            if len(self.flat) >= 3 and t-self.flat[0][0] >= 240 and motion <= max(6, count*0.50):
                levels = [p[1] for p in self.flat]
                if max(levels)-min(levels) < 0.16*height:
                    return 'FLAT'
        elif 220 <= t-self.visible <= 780 and motion <= max(5, count*0.40):
            # A descent out of the frame can also be an ordinary exit.
            interior = y-by > 0.45*height and self.peak >= 30 and y < 480-0.36*height
            tilted = len(self.flat) >= 2 and self.flat[-1][0]-self.flat[0][0] >= 60
            if interior or tilted:
                return 'LOST'

    def update(self, t, tracks, rows, grid):
        if len(grid) != 768 or (self.last is not None and t <= self.last):
            raise ValueError('Expected increasing milliseconds and a 32 by 24 grid')
        if self.last is not None and t-self.last > 250:
            self.clear()
        self.last = t
        if len(rows) > 1:
            self.clear()
            self.blocked_until = t+800
        if t <= self.blocked_until:
            return
        if rows and self.ident is not None and (rows[0]['track_id'] != self.ident
                                                or t-self.visible > 550):
            self.clear()
        if self.pending and t-self.pending[0] > 1500:
            self.clear()
        self.grids = [s for s in self.grids if t-s[0] <= 500]
        prior = min(self.grids, key=lambda s: abs(t-s[0]-160)) if self.grids else None
        motion = 0
        if prior and t-prior[0] >= 90:
            stats = motion_stats(grid, prior[1])
            if stats is None:
                self.clear()
                return
            motion = stats[0]
        if not self.grids or t-self.grids[-1][0] >= 30:
            self.grids.append((t, grid, motion))
        self.upright = [p for p in self.upright if t-p[0] <= 1650]
        if rows:
            track = next(tr for tr in tracks if tr.id == rows[0]['track_id'])
            self.observe(t, track, rows[0], grid)
        if self.pending:
            kind = self.check(t, grid, motion)
            if kind:
                self.clear()
                self.blocked_until = t+1800
                return kind

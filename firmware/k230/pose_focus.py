"""Optional single-subject pose refinement. Same 320 square model in both passes."""
from fall_logic import FallConfig, _pose
from motion_review import motion_stats


def focus_box(pose):
    points = [p for p in pose[0] if p]
    xs, ys = zip(*points)
    return ((min(xs)+max(xs))/2, (min(ys)+max(ys))/2, max(pose[4], pose[5]))


class PoseFocus:
    """Choose a crop in a 640x480 view. Only a measured pose can extend a lock."""

    def __init__(self, rescue_only=False):
        self.rescue_only = rescue_only
        self.previous = None
        self.last = self.anchor = None
        self.blocked = -1

    def plan(self, t, people, grid):
        if len(grid) != 768 or (self.last is not None and t <= self.last):
            raise ValueError('Expected increasing timestamps and a 32x24 grid')
        if self.last is not None and t-self.last > 300:
            self.previous = self.anchor = None
        self.last = t
        if self.anchor and t-self.anchor[0] > 850:
            self.anchor = None
        motion = None
        if self.previous and t-self.previous[0] >= 100:
            stats = motion_stats(grid, self.previous[1])
            if stats is None:
                self.anchor = None
                self.blocked = t+200
            elif stats[0] >= 6:
                motion = (stats[1]*20+10, stats[2]*20+10)
            self.previous = None
        if self.previous is None:
            self.previous = (t, grid)
        if len(people) > 1:
            self.blocked = t+550
            self.anchor = None
        if t <= self.blocked:
            return
        full = _pose(people[0], FallConfig) if people else None
        if full:
            x, y, size = focus_box(full)
            self.anchor = (t, x, y, size)
            if self.rescue_only or size > 244:
                return
        elif self.anchor:
            _, x, y, size = self.anchor
            if motion and abs(motion[0]-x) < 160 and abs(motion[1]-y) < 160:
                x, y = (x+motion[0])/2, (y+motion[1])/2
        elif motion:
            x, y = motion
        else:
            return
        # Keep the square aligned and entirely within the sensor plane.
        left = min(320, max(0, int((x-156)//8)*8))
        top = min(160, max(0, int((y-156)//8)*8))
        return left, top

    def choose(self, people, region, local):
        if not region or len(local) != 1 or len(people) > 1:
            return people
        pose = _pose(local[0], FallConfig)
        if not pose or pose[6] < 7:
            return people
        left, top = region
        # A cut through the body can resemble a sudden change in posture.
        for point in pose[0]:
            if point:
                x, y = point
                if ((left > 0 and x < 6) or (left < 320 and x > 314)
                        or (top > 0 and y < 6) or (top < 160 and y > 314)):
                    return people
        x, y, size = focus_box(pose)
        x, y = x+left, y+top
        full = _pose(people[0], FallConfig) if people else None
        if full:
            if (self.rescue_only or pose[6] < full[6]-1 or
                    abs(full[1][0]-pose[1][0]-left) > 42 or
                    abs(full[1][1]-pose[1][1]-top) > 42):
                return people
        elif self.anchor:
            _, ax, ay, extent = self.anchor
            if (x-ax)**2+(y-ay)**2 > max(68, 0.78*extent)**2:
                return people
        if not full:
            self.anchor = (self.last, x, y, size)
        return [[[px+left, py+top, c] for px, py, c in local[0]]]

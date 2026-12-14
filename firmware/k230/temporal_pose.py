"""Causal pose features and a diagnostic-only MLP. Compatible with MicroPython."""
import math

STEPS = 8
CHANNELS = 8
BIN_MS = 150
HIDDEN = 12
THRESHOLD = 0.80


class PoseWindow:
    def __init__(self):
        self.history = []

    def observe(self, t, center, row):
        """Record one visible track at integer milliseconds. No missing-frame fill."""
        if self.history and t-self.history[-1][0] > 550:
            self.history = []
        self.history = [s for s in self.history if t-s[0] < STEPS*BIN_MS]
        self.history.append((t, center[0], center[1], row['torso_deg']/90,
                             min(row['aspect_ratio']/2, 1.5),
                             min(row['drop_dist'], 1), min(row['drop_vel']/1.5, 1)))
        if row['drop_dist'] < 0.14 or t-self.history[0][0] < 250:
            return None
        ref = row['H_ref']
        features = [0.0]*(STEPS*CHANNELS)
        # Use the latest observation per bin. The final channel marks visibility.
        for stamp, x, y, angle, aspect, drop, velocity in self.history:
            index = (STEPS-1-(t-stamp)//BIN_MS)*CHANNELS
            features[index:index+CHANNELS] = [
                min(abs(center[0]-x)/ref, 1), max(-1, min((center[1]-y)/ref, 1)),
                angle, aspect, drop, velocity, (t-stamp)/(STEPS*BIN_MS), 1.0]
        return features


def observations(windows, tracks, rows, t):
    """Keep identities separate and discard histories when the tracker expires them."""
    centers = {tr.id: tr.center for tr in tracks}
    for tid in list(windows):
        if tid not in centers:
            del windows[tid]
    for row in rows:
        tid = row['track_id']
        if tid not in windows:
            windows[tid] = PoseWindow()
        yield tid, windows[tid].observe(t, centers[tid], row)


def mlp_score(weights, features, hidden=None):
    """64 inputs, 12 rectified hidden units, one uncalibrated score."""
    matrix, bias, output, total = weights
    for i in range(HIDDEN):
        z = bias[i]
        row = matrix[i]
        for j in range(STEPS*CHANNELS):
            z += row[j]*features[j]
        if hidden is not None:
            hidden.append(max(0.0, z))
        if z > 0:
            total += output[i]*z
    return 1/(1+math.exp(-max(-30, min(30, total))))


class Evidence:
    """Two qualifying observations of one track, with earlier tilt evidence."""
    def __init__(self):
        self.previous = None

    def update(self, t, x, score):
        prior = self.previous
        self.previous = None
        if x is None or score < THRESHOLD:
            return False
        tilt, aspect, drop, speed = x[-6:-2]
        if (drop < 0.28 or speed < 0.50 or tilt <= 0.40 or aspect < 0.37
                or max(x[2:-6:CHANNELS]) < 0.5):
            return False
        self.previous = t
        return prior is not None and 0 < t-prior <= 350


class ShadowMonitor:
    """Compare decisions without writing to the camera's alert queue."""
    def __init__(self, weights):
        self.weights = weights
        self.windows = {}
        self.evidence = {}
        self.last_hit = -10000

    def update(self, tracks, rows, t, trace=None):
        # Desktop playback can inspect the winning track's actual forward pass.
        # Default camera callers do not allocate or retain activation vectors.
        peak = 0.0
        for tid, x in observations(self.windows, tracks, rows, t):
            if tid not in self.evidence:
                self.evidence[tid] = Evidence()
            hidden = [] if trace is not None and x is not None else None
            score = mlp_score(self.weights, x, hidden) if x is not None else 0.0
            if hidden is not None and score > peak:
                trace(tid, x, hidden, score)
            peak = max(peak, score)
            if self.evidence[tid].update(t, x, score):
                self.last_hit = t
        for tid in list(self.evidence):
            if tid not in self.windows:
                del self.evidence[tid]
        return peak, self.last_hit

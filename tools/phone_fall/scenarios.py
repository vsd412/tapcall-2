"""Deterministic signal probes, not measured biomechanics."""

import math
import random

G = 9.80665
# Peak g, final tilt in degrees, direction in degrees, impact width (s).
FALLS = {
    "forward": (3.8, 88, 0, 0.037),
    "backward": (3.4, 76, 180, 0.04),
    "left": (3.1, 79, 90, 0.033),
    "right": (3.1, 79, -90, 0.033),
    "slide": (1.45, 73, 15, 0.17),
    "kneel": (2.35, 30, 0, 0.055),
    "still": (4.1, 90, 10, 0.04),
    "rise": (3.6, 80, 0, 0.045),
}
TRANSFERS = {
    "sit": (2.55, 38, 15, 0.065),
    "lie": (1.9, 87, 10, 0.09),
    "bend": (1.25, 65, 0, 0.25),
    "dropFloor": (7, 100, 0, 0.009),
    "dropBed": (2.5, 90, 10, 0.05),
    "dropSofa": (3.2, 80, 45, 0.03),
    "table": (2.85, 88, 5, 0.015),
    "transit": (2.05, 6, 30, 0.035),
}
# Step frequency and vertical modulation.
GAITS = {"walk": (1.8, 0.29), "run": (3, 0.82), "up": (1.6, 0.46), "down": (2.1, 0.69)}
PROFILES = {
    "50Hz": {},
    "25Hz": {"hz": 25},
    "100Hz": {"hz": 100},
    "jitter": {"jitter": 0.006},
    "loss": {"loss": 0.2},
    "gap": {"gap": True},
    "noise": {"noise": 0.11},
    "clip2g": {"limit": 2},
    "batch": {"batch": 500},
    "gyro": {"gyro": True},
}


def smooth(t):
    u = min(1, max(0, t))
    return u * u * (3 - 2 * u)


def generate(
    action, seed, *, hz=50, jitter=0, loss=0, gap=False, noise=0.012, limit=16, batch=0, gyro=False
):
    motion = random.Random(seed)
    timing = random.Random(seed + 1000)
    errors = random.Random(seed + 2000)
    impact = 3.5 + motion.uniform(-0.15, 0.15)
    strength = motion.uniform(0.72, 1.25)
    duration = 24 if action == "still" else 8
    phase = motion.random() * math.tau
    if action in GAITS:
        freq, amp = GAITS[action]
        direction = phase
    else:
        peak, angle, az, width = (FALLS | TRANSFERS)[action]
        direction = math.radians(az) + motion.uniform(-0.25, 0.25)
        angle = math.radians(angle + motion.uniform(-12, 12))
        drop = action.startswith("drop")
        span = 1.65 if action in {"slide", "bend", "lie"} else 0.38
        depth = 0.98 if drop else (0.62 if action in FALLS and action != "slide" else 0.22)
    x, y = math.cos(direction), math.sin(direction)
    previous = None
    for i in range(hz * duration):
        t = i / hz + (timing.uniform(-jitter, jitter) if i else 0)
        u = t - impact
        if (gap and -0.15 < u < 0.21) or (i and timing.random() < loss):
            continue
        if action in GAITS:
            cycle = math.tau * t * freq + phase
            tilt = 0.16 * math.sin(cycle / 2)
            mag = 1 + strength * amp * (math.sin(cycle) - 0.32 * math.cos(2 * cycle))
        else:
            tilt = angle * smooth(u / span + 0.76)
            if action in {"rise", "bend"}:
                tilt *= 1 - smooth((u - 0.32) / 1.3)
            mag = 1 + 0.07 * math.sin(t * 11 + phase) * (1 - smooth(u / 0.25 + 1))
            mag -= depth * smooth((u + 0.37) / 0.1) * (1 - smooth((u + 0.08) / 0.075))
            mag += (peak - 1) * strength * math.exp(-0.5 * (u / width) ** 2)
            if drop:
                mag += 1.65 * math.exp(-0.5 * ((u - 0.095) / 0.017) ** 2)
            if action == "rise":
                mag += 0.48 * math.sin(21 * u) * smooth(u * 3) * (1 - smooth(u - 1))
            if action == "transit":
                mag += 0.16 * math.sin(28 * t)
        radial = mag * math.sin(tilt)
        axes = (x * radial, y * radial, mag * math.cos(tilt))
        values = [G * min(limit, max(-limit, a + errors.gauss(0, noise))) for a in axes]
        if gyro:
            rate = 0 if previous is None else (tilt - previous[1]) / (t - previous[0])
            previous = t, tilt
            values.extend((y * rate, -x * rate, 0))
        ns = round(t * 1e9)
        now = (ns + batch * 10**6 - 1) // (batch * 10**6) * batch if batch else ns // 10**6
        yield ns, now, *values


def synthetic():
    for action in FALLS | TRANSFERS | GAITS:
        for seed in range(10):
            for profile, options in PROFILES.items():
                meta = dict(
                    dataset="Synthetic",
                    subject=f"seed{seed}",
                    activity=action,
                    label="fall" if action in FALLS else "adl",
                    profile=profile,
                    sensors="A+G" if options.get("gyro") else "A",
                )
                if action in FALLS:
                    meta["onset_ms"] = round((3.5 + random.Random(seed).uniform(-0.15, 0.15)) * 1000)
                    meta["anchor"] = "impact"
                yield f"sim-{action}-{seed}-{profile}", meta, generate(action, seed, **options)

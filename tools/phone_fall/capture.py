"""Import confirmed recorder trials without adding them to the public or demo catalogs."""

import hashlib
import math
import re
from statistics import mean
import zipfile

import records

FILE = re.compile(
    r"(motion|emulator)_(p[1-9][0-9]{0,3})_([A-Za-z0-9-]{1,128})_"
    r"(desk|pocket|ear|liesit|liestand|sitstand|still)_([0-9]{1,6})_([a-f0-9-]{36})\.csv"
)


def quality(rows, cue, action):
    flags = []
    duration = rows[-1][0] / 1e6
    hz = (len(rows)-1) * 1000 / duration if duration > 0 else 0
    gaps = [(b[0]-a[0])/1e6 for a, b in zip(rows, rows[1:])]
    if min(gaps) <= 0 or max(gaps) > 250:
        flags.append("clock")
    if not 3500 <= cue <= 4500 or not 9500 <= duration - cue <= 10500:
        flags.append("timing")
    if hz < 20:
        flags.append("low_rate")
    pre = [v[2:] for v in rows if 500 <= v[0]/1e6 < cue - 250]
    gravity = [mean(axis) for axis in zip(*pre)]
    if not pre or not 0.8 <= math.hypot(*gravity)/records.G <= 1.2:
        flags.append("gravity")
    elif mean(math.dist(v, gravity)**2 for v in pre) > (0.1*records.G)**2:
        flags.append("early_motion")
    elif action != "still" and not any(
        math.dist(v[2:], gravity) > 0.15*records.G for v in rows if v[0]/1e6 >= cue
    ):
        flags.append("no_motion")
    return dict(quality=" ".join(flags) or "ok", hz=round(hz, 2), gap_ms=round(max(gaps), 2))


def read(paths, emulator=False):
    cases, seen = [], {}
    for path in paths:
        with zipfile.ZipFile(path) as z:
            for f in z.infolist():
                match = FILE.fullmatch(f.filename)
                if not match or f.file_size > 2_000_000:
                    raise ValueError(f"Unexpected recorder entry in {path.name}")
                kind, subject, device, action, cue, trial = match.groups()
                if (kind == "emulator") != emulator:
                    raise ValueError("Keep emulator tests separate from device recordings")
                content = z.read(f)
                fingerprint = hashlib.sha256(content).hexdigest()
                # Re-exporting the same trial in another archive must not increase n.
                if trial in seen:
                    if seen[trial] != (fingerprint, f.filename):
                        raise ValueError("Conflicting trial ID")
                    continue
                seen[trial] = (fingerprint, f.filename)
                if not content.startswith(b"time_ns,callback_ms,ax,ay,az\n"):
                    raise ValueError("Expected raw accelerometer and callback times")
                _, meta, rows = records.parse_upload(content.decode(), "m/s2", "adl", action, subject)
                meta.update(dataset="Emulator" if emulator else "Device", profile=device,
                            cue_ms=int(cue), **quality(rows, int(cue), action))
                if emulator or meta["quality"] != "ok":
                    meta["label"] = "unknown"
                key = f"{kind}-{trial}-{fingerprint[:16]}"
                cases.append(records.save(key, meta, rows))
    if not cases:
        raise ValueError("No trials found")
    return cases

"""Local sample library. Normalized files never belong in the checkout."""

import csv
import hashlib
import io
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

from scenarios import G

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
HOME = Path(os.getenv("PHONE_FALL_HOME", REPO.parent / "phone-fall-eval")).expanduser().resolve()
if HOME == REPO or REPO in HOME.parents:
    raise ValueError("Choose PHONE_FALL_HOME outside the repository")
RAW = HOME / "raw"
LIB = HOME / "library"
SOURCES = {
    "HAR70": (
        "HAR70.zip",
        "https://archive.ics.uci.edu/static/public/780/har70.zip",
        "5db89b85c1a4f494f51fcc6661eb2ad41dd7efbc4799c776e794c56fb439e5c3",
    ),
    # Optional noncommercial external check only. Never included in the demo.
    "HAPT": (
        "HAPT.zip",
        "https://archive.ics.uci.edu/static/public/341/"
        "smartphone+based+recognition+of+human+activities+and+postural+transitions.zip",
        "4ac4ae064227c07045a99551876b54d204837e995e298b6488559e209b3deb09",
    ),
    "UMAFall": (
        "UMAFall.zip",
        "https://ndownloader.figshare.com/files/43076140",
        "927be970946c7ab2cd203ca0ab466dc3f513d7000ae774bad8116904c570bcbc",
    ),
    "IPqM": (
        "IPqM-Fall.zip",
        "https://zenodo.org/records/24654271/files/IPqM-Fall.zip",
        "fac09bb48de282c1cc4cce7aa40f44468202e2a98f1e6416745f970d881cf6a3",
    ),
}


def archive(dataset):
    name, url, checksum = SOURCES[dataset]
    RAW.mkdir(parents=True, exist_ok=True)
    path = RAW / name
    candidate = path if path.exists() else path.with_suffix(".part")
    if candidate != path:
        subprocess.run(["curl", "-fL", "--retry", "3", url, "-o", candidate], check=True)
    with candidate.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256")
    if digest.hexdigest() != checksum:
        raise ValueError(f"Checksum mismatch: {candidate}")
    if candidate != path:
        candidate.replace(path)
    return zipfile.ZipFile(path)


def uma():
    # Corrected v8. Use the smartphone only, with its original row order.
    with archive("UMAFall") as z:
        assert len(z.namelist()) == 746
        for i, name in enumerate(sorted(z.namelist())):
            parts = name.split("_")
            assert parts[3] in ("ADL", "Fall")
            data = z.read(name).splitlines()
            assert any(b"RIGHTPOCKET" in line for line in data[:50])
            samples = [row.split(b";") for row in data if row.rstrip().endswith(b";0;0")]
            start = int(samples[0][0])
            span = int(samples[-1][0]) - start
            for profile in ("recorded", "uniform"):
                meta = dict(
                    dataset="UMAFall",
                    subject=parts[2],
                    activity="_".join(parts[4:-3]),
                    label=parts[3].lower(),
                    sensors="A",
                    profile=profile,
                    source=name,
                )

                def rows():
                    for j, sample in enumerate(samples):
                        ns = (
                            (int(sample[0]) - start) * 10**6
                            if profile == "recorded"
                            else round(j * span * 10**6 / (len(samples) - 1))
                        )
                        yield ns, ns // 10**6, *(float(v) * G for v in sample[2:5])

                yield f"uma-{i:03}-{profile}", meta, rows()


def save(key, meta, rows):
    LIB.mkdir(parents=True, exist_ok=True)
    path = LIB / (key + ".csv")
    with tempfile.NamedTemporaryFile(mode="w", dir=LIB, delete=False) as file:
        tmp = Path(file.name)
        try:
            count = 0
            for row in rows:
                if len(row) not in (5, 8) or not all(math.isfinite(v) for v in row):
                    raise ValueError("Invalid sample")
                file.write(",".join(map(str, row)) + "\n")
                count += 1
            if not count:
                raise ValueError("No samples")
        except Exception:
            tmp.unlink()
            raise
    tmp.replace(path)
    return dict(meta, id=key, samples=count, sha256=hashlib.sha256(path.read_bytes()).hexdigest())


def prepare(name, records):
    items = [save(*item) for item in records]
    if len({r["id"] for r in items}) != len(items):
        raise ValueError("Duplicate record ID")
    path = HOME / (name + ".json")
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(items, ensure_ascii=False))
    tmp.replace(path)
    print(name, len(items), flush=True)


def parse_upload(content, unit, label, activity, subject, continuous=False):
    if unit not in ("g", "m/s2") or label not in ("fall", "adl", "unknown"):
        raise ValueError("Invalid unit or label")
    if not isinstance(continuous, bool) or (continuous and label != "adl"):
        raise ValueError("Continuous monitoring requires ADL only")
    for text in (activity, subject):
        if not isinstance(text, str) or not 1 <= len(text) <= 64 or not text.isprintable():
            raise ValueError("Invalid activity or subject")
    content = content.lstrip("\ufeff").strip()
    rows = json.loads(content) if content.startswith("[") else list(csv.DictReader(io.StringIO(content)))
    if not isinstance(rows, list) or not 2 <= len(rows) <= 180000:
        raise ValueError("Expected 2–180000 samples")
    first = rows[0]
    gyro = any(k in first for k in ("gx", "gy", "gz"))
    axes = ["ax", "ay", "az"] + (["gx", "gy", "gz"] if gyro else [])
    ns_clock = "time_ns" in first
    clock = "time_ns" if ns_clock else "time_ms"

    def stamp(row):
        return int(str(row[clock])) if ns_clock else round(float(row[clock]) * 1e6)

    start = stamp(first)
    scale = G if unit == "g" else 1
    delivery = "callback_ms" in first
    normalized = []
    last_time = last_callback = 0
    for row in rows:
        ns = stamp(row) - start
        now = int(row["callback_ms"]) - start // 10**6 if delivery else ns // 10**6
        values = [float(row[k]) * (scale if k.startswith("a") else 1) for k in axes]
        if (
            ns < 0
            or ns > 3_600_000_000_000
            or now < ns // 10**6
            or now > 3_660_000
            or any(not math.isfinite(v) or abs(v) > 10000 for v in values)
        ):
            raise ValueError("Invalid time or axis")
        if normalized and ns > last_time and now < last_callback:
            raise ValueError("Callback clock moved backwards")
        if not normalized or ns > last_time:
            last_time, last_callback = ns, now
        normalized.append((ns, now, *values))
    meta = dict(
        dataset="Local",
        subject=subject,
        activity=activity,
        label=label,
        sensors="A+G" if gyro else "A",
        profile="continuous" if continuous else "clip",
    )
    key = "local-" + hashlib.sha256((json.dumps(meta) + str(normalized)).encode()).hexdigest()[:20]
    return key, meta, normalized


def chest():
    """Prepared 50 Hz phone columns only, one reset per source recording."""
    import pyarrow.parquet as pq

    def trial(r):
        return r["subject_id"], r["activity"], r["repetition"]

    def include(r):
        return r["activity"].startswith(("ADL", "FALL")) and r["with_rifle"].lower() == "false"

    with archive("IPqM") as z:

        def rows(name):
            return csv.DictReader(io.StringIO(z.read("IPqM-Fall/" + name + ".csv").decode()))

        annotations = {}
        for r in rows("recordings_annotated"):
            if include(r) and r["label"].startswith("fall-"):
                assert trial(r) not in annotations
                annotations[trial(r)] = int(r["start_index"]), int(r["end_index"])

        current = None
        for r in rows("recordings"):
            if not include(r):
                continue
            subject, action, repetition = trial(r)
            if subject != current:
                current = subject
                table = pq.read_table(
                    io.BytesIO(z.read(f"IPqM-Fall/{subject}.parquet")),
                    columns=["chest_" + s for s in ("ax", "ay", "az", "wx", "wy", "wz")],
                )
            start, end = int(r["start_index"]), int(r["end_index"])
            assert 0 <= start < end <= table.num_rows
            fall = action.startswith("FALL")
            meta = dict(
                dataset="IPqM",
                profile="50Hz",
                subject=subject,
                activity=r["label"],
                label="fall" if fall else "adl",
                sensors="A+G",
            )
            if fall:
                first, stop = annotations.pop(trial(r))
                assert start <= first < stop <= end
                meta.update(
                    onset_ms=(first - start) * 20, end_ms=(stop - start - 1) * 20, anchor="interval"
                )
            columns = [c.to_pylist() for c in table.slice(start, end - start).columns]
            samples = ((i * 20_000_000, i * 20, *axes) for i, axes in enumerate(zip(*columns)))
            yield f"ipqm-{subject}-{action}-{repetition}", meta, samples
        assert not annotations

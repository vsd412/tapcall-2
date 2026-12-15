"""Additional motion sources for local evaluation. No training or demo exports."""

import csv
from datetime import datetime
import hashlib
import io
import re
import struct
import subprocess

import records

CALL_URL = ("https://zenodo.org/records/3519213/files/"
            "i-PROGNOSIS_DS2.10_Sub1_IMUdataPhonecalls.zip")
ARCHIVE_SIZE = 1_887_103_603
BLOCK = 6 * 1024 * 1024


def call_blocks():
    # Fixed byte positions, independent of labels, events and model scores.
    folder = records.RAW / "calls"
    folder.mkdir(parents=True, exist_ok=True)
    manifest = (records.HERE / "call-slices.sha256").read_text().splitlines()
    if len(manifest) != 24:
        raise ValueError("Expected 24 checksums")
    for i, line in enumerate(manifest):
        name = f"{i:02d}.dat"
        start = i * ARCHIVE_SIZE // len(manifest)
        path = folder / name
        src = path if path.exists() else path.with_suffix(".part")
        if src != path:
            subprocess.run(["curl", "-fsSL", "--retry", "3", "--range",
                            f"{start}-{start+BLOCK-1}", "--max-filesize", str(BLOCK),
                            CALL_URL, "-o", src], check=True)
        data = src.read_bytes()
        if len(data) != BLOCK or line != hashlib.sha256(data).hexdigest() + "  " + name:
            raise ValueError(f"Check source and byte range for {name}")
        if src != path:
            src.replace(path)
        yield i, data


# The pinned ZIP stores the array bytes uncompressed. Read only complete little-endian
# N x 4 float64 payloads. Never unpickle objects, dates or clinical annotations.
_MEMO = rb"(?:q.|r....)"
_ARRAY = re.compile(rb"\(K\x01(M..|K.)K\x04\x86" + _MEMO +
                    rb"(?:h\x0f|cnumpy\ndtype\n.{1,100}?b)\x89B(.{4})", re.DOTALL)
_END = re.compile(_MEMO + rb"t" + _MEMO + rb"b", re.DOTALL)


def arrays(data):
    for match in _ARRAY.finditer(data):
        count = int.from_bytes(match[1][1:], "little")
        size = int.from_bytes(match[2], "little")
        start = match.end()
        if start + size > len(data):
            continue
        if not count or count * 32 != size or not _END.match(data, start + size):
            raise ValueError("Unexpected array layout")
        yield memoryview(data)[start:start+size]


def phone_samples(payload):
    origin = struct.unpack_from("<d", payload)[0]
    for stamp, x, y, z in struct.iter_unpack("<dddd", payload):
        ns = round(stamp - origin)
        if ns < 0 or ns > 120_000_000_000:
            raise ValueError("Check nanosecond timestamp")
        yield ns, ns // 10**6, x, y, z


def calls():
    cases = []
    seen = set()
    for i, data in call_blocks():
        for j, payload in enumerate(arrays(data)):
            digest = hashlib.sha256(payload).hexdigest()
            if digest in seen:
                raise ValueError("Repeated call")
            seen.add(digest)
            # No fall labels, no guaranteed pickup, no inference about subject identity.
            meta = dict(dataset="i-PROGNOSIS", profile="calls", activity="call",
                        label="unknown", sensors="A", subject="unknown")
            cases.append(records.save(f"call-{i:02d}-{j:03d}", meta, phone_samples(payload)))
    if len(cases) != 394:
        raise ValueError(f"Unexpected call count {len(cases)}")
    return cases


def har70():
    cases = []
    with records.archive("HAR70") as z:
        for name in sorted(z.namelist()):
            if not name.endswith(".csv"):
                continue
            subject = name.rsplit("/", 1)[-1][:-4]
            data, exits = [], []
            last = None
            with z.open(name) as stream:
                reader = csv.reader(io.TextIOWrapper(stream))
                if next(reader) != "timestamp back_x back_y back_z thigh_x thigh_y thigh_z label".split():
                    raise ValueError("Unexpected HAR70+ header")
                for stamp, *axes, label in reader:
                    time = datetime.fromisoformat(stamp)
                    if not data:
                        origin = time
                    ms = round((time - origin).total_seconds() * 1000)
                    if data and ms <= data[-1][0]:
                        raise ValueError("Non-monotonic HAR70+ timestamp")
                    if last == "8" and label != "8":
                        # Record coverage separately. These are label boundaries only.
                        exits.append((ms, ms - data[-1][0]))
                    data.append((ms, [float(v) * records.G for v in axes]))
                    last = label
            for loc, offset in (("back", 0), ("thigh", 3)):
                meta = dict(dataset="HAR70+", activity="protocol", subject=subject,
                            profile=loc, sensors="A", label="adl", exits=exits)
                samples = ((ms * 10**6, ms, *axes[offset:offset+3]) for ms, axes in data)
                cases.append(records.save(f"har70-{subject}-{loc}", meta, samples))
    if len(cases) != 36:
        raise ValueError("Expected 18 paired sessions")
    return cases

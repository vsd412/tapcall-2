"""Replay the USB detector without hardware. Only existing public datasets are accepted."""
import csv
import hashlib
import json
import subprocess
from collections import defaultdict

import evaluate as ev
import lab


def public_cases():
    for row in lab.catalog():
        if (row["dataset"], row["profile"]) in {("UMAFall", "recorded"), ("IPqM", "50Hz")}:
            yield row
    for group in ("hapt", "calls"):
        source = ev.HOME / "validation" / group / "trials.csv"
        if source.exists():
            with source.open() as f:
                yield from csv.DictReader(f)


def run():
    ev.build()
    items = list(public_cases())
    paths = []
    for item in items:
        path = ev.LIB / (item["id"] + ".csv")
        if hashlib.sha256(path.read_bytes()).hexdigest() != item["sha256"]:
            raise ValueError(f"Changed sample: {path}")
        paths.append(str(path))
    output = subprocess.check_output([ev.RUNNER, "--demo"], text=True,
                                     input="".join(p+"\n" for p in paths))
    groups = defaultdict(list)
    for item, line in zip(items,output.splitlines(),strict=True):
        result = json.loads(line)
        if not result["windows"]:
            raise ValueError(f"Incomplete input: {item['id']}")
        groups[item["dataset"],item["label"]].append(result)
    summary = []
    for (dataset, label), rows in sorted(groups.items()):
        counts = [sum(r["raw"] is not None for r in rows), sum(bool(r["hits"]) for r in rows)]
        repeats = sum(len(r["hits"]) for r in rows)
        lost = sum(r["raw"] is not None and not r["hits"] for r in rows)
        print(dataset, label, len(rows), *counts, "events", repeats, "removed",lost)
        summary.append(dict(dataset=dataset, label=label, trials=len(rows), raw_v2=counts[0],
                            reviewed=counts[1], events=repeats, removed=lost))
    out = ev.HOME / "validation" / "usb"
    out.mkdir(parents=True,exist_ok=True)
    (out / "summary.csv").write_text(ev.csv_data(summary))
    (out / "versions.json").write_text(json.dumps(ev.hashes(),indent=2))


if __name__ == "__main__":
    run()

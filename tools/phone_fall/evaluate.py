"""Window-by-window JVM replay and recording-level evaluation."""

from collections import Counter, defaultdict
import csv
import hashlib
import io
import json
from statistics import median
import subprocess

from records import HERE, HOME, LIB, REPO

CLASSIFIER = REPO / "android/app/src/main/kotlin/com/tapcall/FallClassifier.kt"
RUNNER = HERE / "build/install/phone-fall-replay/bin/phone-fall-replay"
THRESHOLDS = ("0.65", "0.8", "0.9")
MODELS = ("neural", "rule")


def build():
    subprocess.run([REPO / "android/gradlew", "-q", "installDist"], cwd=HERE, check=True)


def hashes():
    files = [
        CLASSIFIER,
        CLASSIFIER.with_name("FallMonitorService.kt"),
        *sorted(HERE.glob("*.py")),
        HERE / "Replay.kt",
        HERE / "Review.kt",
        HERE / "DemoCheck.kt",
        HERE / "live/src/main/kotlin/org/motionstudy/live/LiveDetector.kt",
        HERE / "call-slices.sha256",
        HERE / "build.gradle",
        HERE / "baseline.csv",
    ]
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}


def replay(items, trace=False, review=False, phase=False):
    paths = []
    for item in items:
        path = LIB / (item["id"] + ".csv")
        if hashlib.sha256(path.read_bytes()).hexdigest() != item["sha256"]:
            raise ValueError(f"Sample changed: {path}")
        paths.append(str(path))
    output = subprocess.run(
        [RUNNER] + (["--trace"] if trace else []) + (["--review"] if review else [])
        + (["--phase"] if phase else []),
        input="".join(path + "\n" for path in paths),
        stdout=subprocess.PIPE,
        text=True,
        check=True,
    ).stdout
    return [dict(meta, **json.loads(row)) for meta, row in zip(items, output.splitlines(), strict=True)]


def outcome(row, model, threshold):
    events = row[model]["events"][threshold]
    valid = row["windows"] > 0 and row["label"] != "unknown"
    positive = row["label"] == "fall"
    matched = events
    latency = None
    if positive and "onset_ms" in row:
        start = row["onset_ms"]
        end = row.get("end_ms", start) + 2500
        matched = [e for e in events if start <= e[0] <= end]
        if matched:
            latency = matched[0][1] - start
    category = (
        (("TP" if positive else "FP") if matched else ("FN" if positive else "TN")) if valid else "NA"
    )
    return category, latency, len(events) - len(matched)


def ratio(a, b):
    return round(a / b, 6) if b else None


def summarize(rows, model, threshold):
    counts = Counter()
    delays = []
    alarms = exposure = 0
    for row in rows:
        category, latency, unmatched = outcome(row, model, threshold)
        counts[category] += 1
        counts["unmatched"] += unmatched
        if latency is not None:
            delays.append(latency)
        if row["profile"] == "continuous" and row["label"] == "adl":
            alarms += len(row[model]["events"][threshold])
            exposure += row["windows"] / 50
    tp, fn, fp, tn = (counts[key] for key in ("TP", "FN", "FP", "TN"))
    return dict(
        model=model,
        threshold=threshold,
        n=len(rows),
        excluded=counts["NA"],
        TP=tp,
        FN=fn,
        FP=fp,
        TN=tn,
        recall=ratio(tp, tp + fn),
        precision=ratio(tp, tp + fp),
        specificity=ratio(tn, tn + fp),
        f1=ratio(2 * tp, 2 * tp + fp + fn),
        median_latency_ms=median(delays) if delays else None,
        timed_hits=len(delays),
        unmatched=counts["unmatched"],
        monitored_s=round(exposure, 3) if exposure else None,
        false_alarms_per_hour=ratio(alarms * 3600, exposure),
        no_gate_falls=sum(
            r["windows"] > 0 and r["label"] == "fall" and not r["candidates"] for r in rows
        ),
    )


def groups(rows):
    buckets = defaultdict(list)
    for row in rows:
        # Never pool different clocks, subjects' datasets or simulated hardware.
        base = row["dataset"], row["profile"], row["sensors"]
        buckets[base + ("all", "")].append(row)
        for by in ("activity", "subject"):
            buckets[base + (by, row[by])].append(row)
    for (dataset, profile, sensors, group, value), members in buckets.items():
        for model in MODELS:
            for threshold in THRESHOLDS:
                yield dict(
                    dataset=dataset,
                    profile=profile,
                    sensors=sensors,
                    group=group,
                    value=value,
                    **summarize(members, model, threshold),
                )


def csv_data(rows):
    out = io.StringIO()
    writer = csv.DictWriter(out, fieldnames=list(rows[0]))
    writer.writeheader()
    for row in rows:
        writer.writerow(
            {
                k: "'" + v if isinstance(v, str) and v.lstrip().startswith(("=", "+", "-", "@")) else v
                for k, v in row.items()
            }
        )
    return out.getvalue()


def report(rows):
    output = HOME / "reports"
    output.mkdir(parents=True, exist_ok=True)
    metrics = list(groups(rows))
    (output / "metrics.csv").write_text(csv_data(metrics))
    differences = list(delta(rows, metrics))
    (output / "delta.csv").write_text(csv_data(differences) if differences else "")
    trials = []
    for row in rows:
        for model in MODELS:
            for threshold in THRESHOLDS:
                category, ms, unmatched = outcome(row, model, threshold)
                trial = {
                    k: row[k]
                    for k in (
                        "id",
                        "dataset",
                        "profile",
                        "subject",
                        "activity",
                        "label",
                        "sensors",
                        "samples",
                        "duration_ms",
                        "dropped",
                        "resets",
                        "delay_ms",
                        "windows",
                        "candidates",
                    )
                }
                trials.append(
                    dict(
                        **trial,
                        model=model,
                        threshold=threshold,
                        result=category,
                        peak=row[model]["peak"],
                        events=len(row[model]["events"][threshold]),
                        latency_ms=ms,
                        unmatched=unmatched,
                    )
                )
    (output / "trials.csv").write_text(csv_data(trials))
    tmp = output / "results.tmp"
    tmp.write_text(json.dumps(dict(code=hashes(), records=rows)))
    tmp.replace(output / "results.json")
    print(output)
    for m in metrics:
        if m["group"] == "all" and m["threshold"] == "0.8":
            print(
                *(
                    m[k]
                    for k in (
                        "dataset",
                        "profile",
                        "model",
                        "TP",
                        "FN",
                        "FP",
                        "TN",
                        "recall",
                        "precision",
                        "specificity",
                        "f1",
                        "median_latency_ms",
                    )
                )
            )


def snapshot(rows, metrics):
    """Pin the cohort as well as the operating point before computing differences."""
    digests = defaultdict(hashlib.sha256)
    for r in sorted(rows, key=lambda x: x["id"]):
        key = r["dataset"], r["profile"], r["sensors"]
        info = [r.get(k) for k in ("id", "sha256", "label", "activity", "subject", "onset_ms", "end_ms")]
        digests[key].update(json.dumps(info).encode())
    for m in metrics:
        if m["group"] == "all" and m["dataset"] != "Local":
            key = m["dataset"], m["profile"], m["sensors"]
            yield dict(
                dataset=m["dataset"],
                profile=m["profile"],
                sensors=m["sensors"],
                cohort=digests[key].hexdigest(),
                model=m["model"],
                threshold=m["threshold"],
                **{k: m[k] for k in COMPARE},
            )


COMPARE = ("TP", "FN", "FP", "TN", "recall", "precision", "specificity", "f1", "median_latency_ms")


def delta(rows, metrics):
    def key(row):
        return tuple(row[k] for k in ("dataset", "profile", "sensors", "cohort", "model", "threshold"))

    with (HERE / "baseline.csv").open() as file:
        baseline = {key(m): m for m in csv.DictReader(file)}
    for m in snapshot(rows, metrics):
        old = baseline.get(key(m))
        result = {k: v for k, v in m.items() if k not in COMPARE}
        result["matched"] = old is not None
        for k in COMPARE:
            result["delta_" + k] = (
                round(m[k] - float(old[k]), 6) if old and old[k] and m[k] is not None else None
            )
        yield result

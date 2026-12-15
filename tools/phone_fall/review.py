"""Evaluate the offline confirmation rules against the frozen recording-level baseline."""
import argparse
from collections import defaultdict
import csv
import json

import evaluate as ev
import lab
import records


def split(row):
    number = int(row["subject"].removeprefix("ID").removeprefix("seed"))
    return "held" if number % 3 == 0 else "dev"


def paired(rows, model, threshold, reference="neural"):
    delays, removed, lost, gained = [], 0, 0, 0
    for r in rows:
        before = ev.outcome(r, reference, threshold)[0]
        after = ev.outcome(r, model, threshold)[0]
        removed += before == "FP" and after == "TN"
        lost += before == "TP" and after == "FN"
        gained += before == "FN" and after == "TP"
        if before == after == "TP":
            delays.append(r[model]["events"][threshold][0][1] -
                          r[reference]["events"][threshold][0][1])
    return dict(removed_fp=removed, lost_tp=lost, gained_tp=gained,
                delayed_tp=sum(t > 0 for t in delays), max_added_ms=max(delays, default=None))


def comparisons(rows):
    buckets = defaultdict(list)
    for row in rows:
        for part in ("all", split(row)):
            key = (row["dataset"], row["profile"], part)
            buckets[key + ("all",)].append(row)
            buckets[key + (row["activity"],)].append(row)
    for (dataset, profile, part, activity), members in sorted(buckets.items()):
        for threshold in ev.THRESHOLDS:
            for model in ("neural", "review", "axisX", "axisY", "axisZ"):
                yield dict(dataset=dataset, profile=profile, split=part, activity=activity,
                           **ev.summarize(members, model, threshold),
                           **paired(members, model, threshold))


def check_cohort(rows):
    with (ev.HERE / "baseline.csv").open() as file:
        expected = len(list(csv.DictReader(file)))
    changes = list(ev.delta(rows, ev.groups(rows)))
    if len(changes) != expected or any(
        not d["matched"] or any(d["delta_" + key] != 0 for key in ("TP", "FP", "TN", "FN"))
        for d in changes
    ):
        raise ValueError("Cohort or baseline counts changed. Check the frozen baseline before comparing.")


def report(rows):
    check_cohort(rows)
    out = ev.HOME / "review"
    out.mkdir(exist_ok=True)
    metrics = list(comparisons(rows))
    (out / "metrics.csv").write_text(ev.csv_data(metrics))
    summary = [m for m in metrics if m["activity"] == "all" and m["threshold"] == "0.8"]
    (out / "summary.csv").write_text(ev.csv_data(summary))
    trials = []
    for r in rows:
        trial = {k: r[k] for k in ("dataset", "profile", "id", "subject", "activity", "label")}
        trial["split"] = split(r)
        for model in ("neural", "review", "axisX", "axisY", "axisZ"):
            trial[model] = ev.outcome(r, model, "0.8")[0]
            events = r[model]["events"]["0.8"]
            trial[model + "_first_ms"] = events[0][1] if events else None
        trials.append(trial)
    (out / "trials.csv").write_text(ev.csv_data(trials))
    (out / "versions.json").write_text(json.dumps(ev.hashes(), indent=2))
    print(out)
    for m in summary:
        if m["split"] == "all" and m["model"] in ("neural", "review"):
            print(*(m[k] for k in ("dataset", "profile", "model", "TP", "FN", "FP", "TN",
                                   "delayed_tp", "max_added_ms")))


def hapt_cases():
    """Continuous waist-worn ADL trials, kept separate from the frozen cohorts."""
    cases = []
    with records.archive("HAPT") as z:
        labels = defaultdict(list)
        for line in z.read("RawData/labels.txt").splitlines():
            experiment, _, activity, start, end = map(int, line.split())
            labels[experiment].append((activity, start, end))
        for name in sorted(z.namelist()):
            if not name.startswith("RawData/acc_exp") or not name.endswith(".txt"):
                continue
            trial = name.split("/")[1][4:-4]
            meta = dict(dataset="HAPT", profile="continuous", label="adl", sensors="A",
                        subject=trial.split("_user")[1], activity="protocol")
            with z.open(name) as stream:
                rows = ((i*20_000_000, i*20, *(float(x)*records.G for x in line.split()))
                        for i, line in enumerate(stream))
                cases.append(records.save("hapt-"+trial, meta, rows))
    if len(cases) != 61 or len({r["subject"] for r in cases}) != 30:
        raise ValueError("Unexpected HAPT recordings")
    return cases, labels


def hapt():
    cases, labels = hapt_cases()
    rows = ev.replay(cases, review=True)
    metrics = []
    for t in ev.THRESHOLDS:
        for model in ("neural", "review", "rule"):
            events = sum(len(r[model]["events"][t]) for r in rows)
            metrics.append(dict(dataset="HAPT", events=events, **ev.summarize(rows, model, t)))
            print("HAPT", t, model, events, metrics[-1]["monitored_s"], metrics[-1]["false_alarms_per_hour"])
    out = ev.HOME / "review"
    out.mkdir(exist_ok=True)
    (out / "hapt.csv").write_text(ev.csv_data(metrics))
    (out / "hapt-trials.json").write_text(json.dumps(rows))
    events = []
    for r in rows:
        trial = int(r["id"].split("_")[0][-2:])
        for model in ("neural", "review", "rule"):
            for ts, _ in r[model]["events"]["0.8"]:
                # Context only. Do not assign an activity when a label is missing.
                overlap = [str(act) for act, start, end in labels[trial]
                           if start <= ts//20 and end >= ts//20-149]
                events.append(dict(id=r["id"], model=model, time_ms=ts,
                                   window_labels=" ".join(overlap)))
    (out / "hapt-events.csv").write_text(ev.csv_data(events) if events else "")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hapt", action="store_true",
                        help="Run only the additional UCI HAPT test (noncommercial research)")
    args = parser.parse_args()
    ev.build()
    if args.hapt:
        hapt()
    else:
        public = [r for r in lab.catalog() if r["dataset"] in ("UMAFall", "IPqM", "Synthetic")]
        report(ev.replay(public, review=True))

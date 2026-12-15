"""Paired offline evaluation of the neural network, review B and the two additional phase checks."""

import argparse
from collections import defaultdict
import json
from pathlib import Path

import capture
import evaluate as ev
import external
import lab
import review

MODELS = ("neural", "review", "phase")


def groups(rows):
    buckets = defaultdict(list)
    for r in rows:
        for activity in ("all", r["activity"]):
            buckets[r["dataset"], r["profile"], activity].append(r)
    for (dataset, profile, activity), trials in sorted(buckets.items()):
        seconds = sum(r["windows"] for r in trials) / 50
        for threshold in ev.THRESHOLDS:
            for model in MODELS:
                events = [r[model]["events"][threshold] for r in trials]
                # Unlabelled calls and emulator trials have triggers but no TP/FP ground truth.
                stat = ev.summarize(trials, model, threshold)
                reference = "review" if model == "phase" else "neural"
                paired = review.paired(trials, model, threshold, reference=reference)
                if all(r["label"] == "unknown" for r in trials):
                    for key in ("TP", "FP", "TN", "FN", "no_gate_falls"):
                        stat[key] = None
                    paired = dict.fromkeys(paired)
                if dataset == "HAR70+":
                    stat["monitored_s"] = seconds
                    stat["false_alarms_per_hour"] = ev.ratio(sum(map(len, events))*3600, seconds)
                yield dict(dataset=dataset, profile=profile, activity=activity,
                           subjects=len({r["subject"] for r in trials} - {"unknown"}) or None,
                           valid_window_s=seconds, events=sum(map(len, events)),
                           triggered_trials=sum(bool(e) for e in events),
                           pre_cue_events=sum(t < r["cue_ms"] for r, hits in zip(trials, events)
                                              if "cue_ms" in r for t, _ in hits),
                           resets=sum(r["resets"] for r in trials),
                           comparison=reference,
                           **stat, **paired)


def boundaries(rows):
    for row in rows:
        for activity, start, stop in row.get("transitions", []):
            line = dict(id=row["id"], activity=activity, start_ms=start, end_ms=stop)
            for model in MODELS:
                line[model] = sum(start <= t and t - 2980 <= stop
                                  for t, _ in row[model]["events"]["0.8"])
            yield line
        for stamp, gap in row.get("exits", []):
            yield dict(id=row["id"], activity="exit_lying", time_ms=stamp,
                       gap_ms=gap, interrupted=gap > 250)


def report(group, rows):
    out = ev.HOME / "validation" / group
    out.mkdir(parents=True, exist_ok=True)
    metrics = list(groups(rows))
    summary = [r for r in metrics if r["activity"] == "all" and r["threshold"] == "0.8"]
    (out / "metrics.csv").write_text(ev.csv_data(metrics))
    (out / "summary.csv").write_text(ev.csv_data(summary))
    trials = []
    for r in rows:
        line = {key: r.get(key) for key in (
            "dataset", "profile", "subject", "id", "activity", "label", "samples", "duration_ms",
            "cue_ms", "quality", "hz", "gap_ms", "dropped", "resets", "windows", "delay_ms", "sha256"
        )}
        for model in MODELS:
            hits = r[model]["events"]["0.8"]
            line[model] = ev.outcome(r, model, "0.8")[0]
            line[model + "_events_ms"] = " ".join(str(t) for t, _ in hits)
            line[model + "_first_callback_ms"] = hits[0][1] if hits else None
        trials.append(line)
    (out / "trials.csv").write_text(ev.csv_data(trials))
    transitions = list(boundaries(rows))
    if transitions:
        (out / "transitions.csv").write_text(ev.csv_data(transitions))
    (out / "versions.json").write_text(json.dumps(ev.hashes(), indent=2))
    print(out)
    for m in summary:
        if group == "cohort" and m["profile"] not in ("recorded", "50Hz"):
            continue
        print(*(m[k] for k in ("dataset", "profile", "model", "n", "excluded",
                               "TP", "FN", "FP", "TN", "events", "valid_window_s")), flush=True)


def cohort():
    items = [r for r in lab.catalog() if r["dataset"] in ("UMAFall", "IPqM", "Synthetic")]
    rows = ev.replay(items, phase=True)
    review.check_cohort(rows)
    return rows


def hapt():
    cases, labels = review.hapt_cases()
    for case in cases:
        trial = int(case["id"].split("_")[0][-2:])
        case["transitions"] = [
            ("lie_sit" if act == 10 else "lie_stand", start * 20, stop * 20)
            for act, start, stop in labels[trial] if act in (10, 12)
        ]
    return ev.replay(cases, phase=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cohort", action="store_true", help="Existing frozen replay sets")
    parser.add_argument("--hapt", action="store_true", help="UCI HAPT, noncommercial research")
    parser.add_argument("--calls", action="store_true", help="Independent real call sample, no fall labels")
    parser.add_argument("--har70", action="store_true", help="Independent wearable ADL comparison")
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--capture", type=Path, nargs="+", help="Recorder ZIP files from physical phones")
    source.add_argument("--emulator", type=Path, nargs="+", help="Emulator smoke test only")
    args = parser.parse_args()
    if not any(vars(args).values()):
        parser.error("Select one or more data sources")
    ev.build()
    if args.cohort:
        report("cohort", cohort())
    if args.hapt:
        report("hapt", hapt())
    if args.calls:
        report("calls", ev.replay(external.calls(), phase=True))
    if args.har70:
        report("har70", ev.replay(external.har70(), phase=True))
    if args.capture or args.emulator:
        items = capture.read(args.capture or args.emulator, emulator=bool(args.emulator))
        report("device" if args.capture else "emulator", ev.replay(items, phase=True))

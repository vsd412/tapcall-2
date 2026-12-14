import json
import math
import struct
import zipfile
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import threading
from urllib.request import Request, urlopen
from unittest.mock import patch

import evaluate as ev
import records
import lab
import review
import capture
import external
import validate
from scenarios import G, generate, synthetic


class LabTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        ev.build()

    def setUp(self):
        storage = tempfile.TemporaryDirectory()
        self.addCleanup(storage.cleanup)
        for module in (records, ev):
            self.enterContext(patch.object(module, "LIB", Path(storage.name)))

    def trace(self, rows):
        return ev.replay([records.save("case", {}, rows)], trace=True)[0]

    def test_service_contract(self):
        # Flag service changes that might require a corresponding replay update.
        self.assertEqual(
            ev.hashes()["FallMonitorService.kt"],
            "c954b6770ef28d803e1655d98db93e000a0564523f1ac88b328efef774c588cd",
        )
        series = [
            (t * 10**6, t, 0, 0, z * G)
            for t, z in [(0, 1), (40, 3), (40, 0), (20, 0), (290, 1), (541, 1)]
        ]
        row = self.trace(series)
        self.assertEqual((row["dropped"], row["resets"], row["windows"]), (2, 1, 0))
        self.assertEqual([f[0] for f in row["frames"]], list(range(0, 281, 20)) + [541])
        self.assertAlmostEqual(row["frames"][1][4], 2, places=6)
        self.assertEqual(row["frames"][1][1], 40)

    def test_cooldown_uses_callback_time_and_survives_gaps(self):
        def bursts():
            for offset in (0, 15000, 60000):
                for ns, ms, *xyz in generate("forward", 0):
                    yield ns + offset * 10**6, ms + offset, *xyz

        row = self.trace(bursts())
        self.assertEqual(row["resets"], 2)
        for model in ev.MODELS:
            events = row[model]["events"]["0.8"]
            self.assertEqual(len(events), 2)
            self.assertEqual(events[1][1] - events[0][1], 60000)
        batched = self.trace(generate("forward", 0, batch=500))
        ts, now = batched["neural"]["events"]["0.8"][0]
        self.assertEqual(ts, row["neural"]["events"]["0.8"][0][0])
        self.assertEqual(now % 500, 0)
        self.assertTrue(ts <= now < ts + 500)

    def test_dart_classifier_parity(self):
        dart = shutil.which("dart") or str(Path.home() / "Documents/flutter/bin/dart")
        cases = [
            records.save(*case)
            for case in synthetic()
            if case[1]["subject"] == "seed0" and case[1]["profile"] in ("50Hz", "jitter", "gap", "gyro")
        ]
        traces = ev.replay(cases, trace=True)
        for trace in traces:
            self.assertEqual(
                trace["candidates"], sum(1 for f in trace["frames"] if len(f) > 6 and f[6] > 0)
            )
        result = subprocess.run(
            [dart, ev.HERE / "parity.dart"],
            check=True,
            text=True,
            input="".join(json.dumps(t) + "\n" for t in traces),
            stdout=subprocess.PIPE,
        )
        self.assertEqual(int(result.stdout), sum(r["windows"] for r in traces))
        print("JVM and Dart windows checked", result.stdout.strip())

    def test_shadow_review(self):
        # Rotate a held phone by 90 degrees about two different axes. Gravity
        # and impact norms stay fixed. No activity metadata reaches the runner.
        cases = []
        for action in ("forward", "rise", "dropBed", "slide", "table"):
            samples = list(generate(action, 0))
            for n, order in enumerate(((0,1,2), (1,0,2), (0,2,1))):
                def rotated():
                    for ns, ms, *v in samples:
                        yield ns, ms, v[order[0]], (-1 if n else 1)*v[order[1]], v[order[2]]
                cases.append(records.save(f"{action}-{n}", {}, rotated()))
        ordinary = ev.replay(cases, trace=True)
        checked = ev.replay(cases, trace=True, review=True)
        for i, (ref, row) in enumerate(zip(ordinary, checked, strict=True)):
            for key in ev.MODELS:
                self.assertEqual(row[key], ref[key])
            self.assertEqual([f[:10] for f in row["frames"]], ref["frames"])
            self.assertEqual(row["review"]["events"], checked[i-i%3]["review"]["events"])
            for threshold in ev.THRESHOLDS:
                first = next(([f[0], f[1]] for f in row["frames"] if len(f)>10 and
                              f[6] >= float(threshold) and f[10] == 0), None)
                self.assertEqual(row["review"]["events"][threshold], [first] if first else [])
        self.assertTrue(checked[0]["review"]["events"]["0.8"])
        self.assertTrue(checked[6]["neural"]["events"]["0.8"])
        self.assertFalse(checked[6]["review"]["events"]["0.8"])
        self.assertTrue(any(len(f)>10 and f[10] == 1 for f in checked[6]["frames"]))
        self.assertFalse(checked[9]["review"]["events"]["0.8"])

    def test_phase_and_identical_inputs(self):
        # A brief rotation outside the feature subranges cannot be recovered by
        # increasing hidden-layer capacity. The first two traces differ in XYZ.
        def movement(turn, flip, rotate):
            for i in range(150):
                angle = 90 * min(1, max(0, (i-turn)/10))
                if flip:
                    angle += 150 * (min(1, max(0, (i-31)/7)) - min(1, max(0, (i-54)/7)))
                a = math.radians(angle)
                g = 1 + 1.6*math.exp(-0.5*((i-90)/4)**2) - (0.65 if 75 <= i <= 82 else 0)
                y, z = G*g*math.sin(a), G*g*math.cos(a)
                axes = (-y, z, 0) if rotate else (0, y, z)
                yield i*20000000, i*20, *axes

        cases = [records.save(str(i), {}, movement(*args)) for i, args in
                 enumerate([(85, False, False), (85, True, False), (36, False, False),
                            (85, True, True), (36, False, True)])]
        rows = ev.replay(cases, trace=True, phase=True)
        frames = [r["frames"][-1] for r in rows]
        self.assertNotEqual(rows[0]["frames"][45], rows[1]["frames"][45])
        self.assertEqual(frames[0][6:11], frames[1][6:11])
        self.assertEqual([f[11] for f in frames], [0, 5, 4, 5, 4])
        for i, row in enumerate(rows):
            self.assertEqual(row["review"]["events"]["0.8"], [[2980, 2980]])
            self.assertEqual(row["phase"]["events"]["0.8"], [] if i else [[2980, 2980]])

    def test_capture_zip(self):
        path = records.LIB / "trial.zip"
        header = "time_ns,callback_ms,ax,ay,az\n"
        data = header + "".join(f"{i*20000000},{i*20},0,0,{G}\n" for i in range(700))
        def write(kind, activity):
            with zipfile.ZipFile(path, "w") as z:
                z.writestr(f"{kind}_p5_Phone-A_{activity}_4000_{'a'*36}.csv", data)
        write("motion", "still")
        a, = capture.read([path, path])
        self.assertEqual((a["quality"], a["hz"], a["label"]), ("ok", 50, "adl"))
        valid = ev.replay([a], phase=True)
        for m in validate.groups(valid):
            self.assertEqual((m["n"], m["TN"], m["excluded"]), (1, 1, 0))
        quality = capture.quality
        rows = records.parse_upload(data, "m/s2", "adl", "still", "p5")[2]
        self.assertIn("clock", quality(rows[:200]+rows[230:], 4000, "still")["quality"])
        self.assertIn("timing", quality(rows, 2000, "still")["quality"])
        write("motion", "liesit")
        b, = capture.read([path])
        self.assertEqual((b["quality"], b["label"]), ("no_motion", "unknown"))
        write("emulator", "still")
        with self.assertRaises(ValueError):
            capture.read([path])
        row, = ev.replay(capture.read([path], emulator=True), phase=True)
        for m in validate.groups([row]):
            self.assertIsNone(m["FP"])
            self.assertIsNone(m["TN"])
            self.assertEqual(m["excluded"], 1)
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("../outside.csv", data)
        with self.assertRaises(ValueError):
            capture.read([path])

    def test_external_sessions(self):
        raw = struct.pack("<8d", 1e15, 0, 0, G, 1e15+20000000, 0, G, 0)
        head = b"(K\x01M\x02\x00K\x04\x86q\x0bh\x0f\x89B" + struct.pack("<I", len(raw))
        data = head + raw + b"q\x12tq\x13b" + head + raw[:21]
        session, = external.arrays(data)
        self.assertEqual(list(external.phone_samples(session))[-1], (20000000, 20, 0, G, 0))
        row = dict(id="trial", transitions=[("lie_stand", 0, 2000), ("lie_sit", 9000, 10000)])
        for model in validate.MODELS:
            row[model] = dict(events={"0.8": [[4980, 4980]]})
        self.assertEqual([x["phase"] for x in validate.boundaries([row])], [1, 0])

    def test_review_pairing(self):
        self.assertEqual(review.split(dict(subject="ID12")), "held")
        self.assertEqual(review.split(dict(subject="02")), "dev")
        def event(ms):
            return dict(events={"0.8": [] if ms is None else [[ms, ms+10]]})
        rows = [dict(windows=1, label=label, neural=event(3000), review=event(ms))
                for label, ms in (("fall", None), ("fall", 3220), ("adl", None))]
        self.assertEqual(review.paired(rows, "review", "0.8"),
                         dict(removed_fp=1, lost_tp=1, gained_tp=0, delayed_tp=1, max_added_ms=220))

    def test_upload(self):
        args = dict(label="adl", activity="walking", subject="test")
        rows = records.parse_upload("time_ms,ax,ay,az\n10,0,0,1\n30,0,0,1", "g", **args)[2]
        self.assertEqual(rows[-1], (20000000, 20, 0, 0, G))
        data = [dict(time_ns=10000000000000000 + i * 20000000, ax=0, ay=0, az=G) for i in range(2)]
        self.assertEqual(records.parse_upload(json.dumps(data), "m/s2", **args)[2], rows)
        for bad in (
            "",
            "time_ms,ax,ay,az\n0,0,0,1\n20,0,0,nan",
            "time_ms,ax,ay,az\n0,0,0,1\n3600001,0,0,1",
        ):
            with self.assertRaises(ValueError):
                records.parse_upload(bad, "g", **args)

    def test_baseline_and_mismatch(self):
        cohort = [records.save(*case) for case in synthetic() if case[1]["profile"] == "50Hz"]
        rows = ev.replay(cohort)
        diff = list(ev.delta(rows, ev.groups(rows)))
        self.assertEqual(len(diff), 6)
        for d in diff:
            self.assertTrue(d["matched"])
            self.assertEqual(d["delta_FN"], 0)
            self.assertEqual(d["delta_FP"], 0)
        rows[0]["label"] = "unknown"
        changed = next(ev.delta(rows, ev.groups(rows)))
        self.assertFalse(changed["matched"])
        self.assertIsNone(changed["delta_FN"])

    def test_local_import_and_export(self):
        home = records.LIB
        for module in (lab, ev, records):
            self.enterContext(patch.object(module, "HOME", home))
        server = self.enterContext(lab.ThreadingHTTPServer(("127.0.0.1", 0), lab.Handler))
        server.host = f"127.0.0.1:{server.server_port}"
        server.lock = threading.Lock()
        server.rows = []
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.shutdown)
        url = "http://" + server.host
        samples = "time_ms,ax,ay,az\n" + "".join(f"{i*20},0,0,1\n" for i in range(250))
        data = dict(content=samples, unit="g", label="adl", activity="still", subject="S01")
        headers = {"Origin": url, "Content-Type": "application/json"}
        for _ in range(2):
            req = Request(url + "/import", json.dumps(data).encode(), headers)
            with urlopen(req) as response:
                key = json.load(response)
        self.assertEqual(len(lab.catalog()), 1)
        with urlopen(url + "/trace/" + key) as response:
            self.assertEqual(json.load(response)["windows"], 101)
        req = Request(url + "/batch", json.dumps({"ids": [key]}).encode(), headers)
        with urlopen(req) as response:
            self.assertEqual(json.load(response)[0]["TN"], 1)
        with urlopen(url + "/metrics.csv") as response:
            self.assertIn(b"Local,clip", response.read())

    def test_metrics(self):
        adl = dict(
            windows=180000,
            profile="continuous",
            label="adl",
            neural=dict(events={"0.8": [[100, 100], [61000, 61100]]}),
        )
        metrics = ev.summarize([adl], "neural", "0.8")
        self.assertEqual((metrics["FP"], metrics["false_alarms_per_hour"]), (1, 2))
        self.assertIsNone(metrics["recall"])
        fall = dict(adl, profile="clip", label="fall", onset_ms=60000, candidates=2)
        metrics = ev.summarize([fall], "neural", "0.8")
        self.assertEqual(
            (metrics["TP"], metrics["unmatched"], metrics["median_latency_ms"]), (1, 1, 1100)
        )
        self.assertIsNone(metrics["false_alarms_per_hour"])
        self.assertEqual(ev.outcome(dict(fall, onset_ms=30000), "neural", "0.8")[0], "FN")
        for row in (dict(adl, windows=0), dict(adl, label="unknown")):
            self.assertEqual(ev.outcome(row, "neural", "0.8")[0], "NA")


if __name__ == "__main__":
    unittest.main()

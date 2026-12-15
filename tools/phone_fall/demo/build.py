"""Build a self-contained demo using the frozen phone classifier and local cases."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import evaluate
import lab

# Deliberately include errors. Truncate only the tail after checking that all
# decisions for both models at all three operating points are preserved.
CASES = [
    ("forward", "uma-438-recorded", 8),
    ("walk", "uma-018-recorded", 8),
    ("run", "ipqm-ID1-ADL3-1", 9),
    ("right", "ipqm-ID1-FALL4-1", 8),
    ("drop", "sim-dropFloor-0-50Hz", 8),
    ("call", "uma-149-recorded", 11),
    ("back", "uma-435-recorded", 8),
    ("slide", "sim-slide-0-50Hz", 8),
]
OUT = evaluate.HOME / "demo"
NAME = "Motion Replay"


def recordings():
    items = {r["id"]: r for r in lab.catalog()}
    missing = [key for _, key, _ in CASES if key not in items]
    if missing:
        raise RuntimeError(f"Prepare samples with {HERE.parent / 'Open.command'} --fetch --batch first")
    if evaluate.hashes()["FallClassifier.kt"] != (
        "97133a9789fb404ce3b9622f504b2ad9e0b4d795617e34850bdfbacbb03ae365"
    ):
        raise RuntimeError("Review the reference cases and captions before changing the classifier")
    evaluate.build()
    data = evaluate.replay([items[key] for _, key, _ in CASES], trace=True, phase=True)
    for (name, key, seconds), row in zip(CASES, data, strict=True):
        if row["version"] != 2 or row["resets"] or row["id"] != key:
            raise ValueError(f"Unexpected recording or classifier for {key}")
        frames = row["frames"][:seconds * 50]
        if len(frames) != seconds * 50 or any(f[0] != i * 20 for i, f in enumerate(frames)):
            raise ValueError(f"Expected continuous 50 Hz samples for {key}")
        # Scoring uses the original sensor precision. Only display axes are rounded.
        # xyz, neural, rule, candidate gate, eight unrounded inputs, review reason
        values = [[*(round(x, 5) for x in f[2:5]),
                   *([*f[6:10], f[-1]] if f[6:] else [None] * 5)] for f in frames]
        for j, model in enumerate((*evaluate.MODELS, "phase")):
            for threshold in evaluate.THRESHOLDS:
                col = 4 if j == 1 else 3
                first = next((i for i, v in enumerate(values)
                              if v[col] is not None and v[col] >= float(threshold)
                              and (model != "phase" or v[7] == 0)), None)
                events = row[model]["events"][threshold]
                expected = [[frames[first][0], frames[first][1]]] if first is not None else []
                if events != expected:
                    raise ValueError(f"Excerpt changed {name} / {model} / {threshold}")
        yield dict(name=name, source=row["dataset"], id=key, fall=row["label"] == "fall",
                   frames=values)


def run(*args, **opts):
    subprocess.run(args, check=True, **opts)


def phone_app(package):
    live = HERE.parent / "live"
    env = os.environ.copy()
    env.setdefault("ANDROID_HOME", env.get("ANDROID_SDK_ROOT", str(Path.home() / "Library/Android/sdk")))
    run(evaluate.REPO / "android/gradlew", "-q", "testDebugUnitTest", "assembleDebug",
        cwd=live, env=env)
    if (live / "build/generated/v2/FallClassifier.kt").read_bytes() != evaluate.CLASSIFIER.read_bytes():
        raise RuntimeError("The live classifier differs from the replay classifier")
    if (live / "build/generated/v2/Review.kt").read_bytes() != (HERE.parent / "Review.kt").read_bytes():
        raise RuntimeError("The live review differs from the replay review")
    shutil.copyfile(live / "build/outputs/apk/debug/MotionLive-debug.apk", package / "Motion-Live.apk")


def compile_app(app, work, html):
    contents = app / "Contents"
    resources = contents / "Resources"
    executable = contents / "MacOS" / "MotionReplay"
    executable.parent.mkdir(parents=True)
    resources.mkdir()
    shutil.copyfile(html, resources / "index.html")
    info = dict(CFBundleDisplayName=NAME, CFBundleName=NAME,
                CFBundleIdentifier="org.motionreplay.imu.demo",
                CFBundleExecutable=executable.name, CFBundlePackageType="APPL",
                CFBundleShortVersionString="1.5", CFBundleVersion="6",
                CFBundleIconFile="Replay.icns", LSMinimumSystemVersion="12.0",
                NSHighResolutionCapable=True, NSPrincipalClass="NSApplication",
                CFBundleDevelopmentRegion="en", CFBundleLocalizations=["en","zh-Hans","zh-Hant"])
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    flags = ["-fobjc-arc", "-O2", "-Wall", "-Werror", "-Wunguarded-availability",
             "-framework", "Cocoa"]
    run("xcrun", "clang", *flags, HERE / "icon.m", "-o", work / "icon")
    icons = work / "Replay.iconset"
    icons.mkdir()
    run(work / "icon", icons)
    run("iconutil", "-c", "icns", icons, "-o", resources / "Replay.icns")
    run("xcrun", "clang", *flags, "-framework", "WebKit", "-mmacosx-version-min=12.0",
        "-arch", "arm64", "-arch", "x86_64", HERE / "main.m", HERE / "USB.m", "-o", executable)
    archs = subprocess.check_output(["lipo", "-archs", executable], text=True).split()
    if set(archs) != {"arm64", "x86_64"}:
        raise RuntimeError(f"Unexpected architectures: {archs}")
    run("codesign", "--force", "--sign", "-", "--timestamp=none", app)
    run("codesign", "--verify", "--strict", "--deep", app)


def main():
    clips = list(recordings())
    text = (HERE / "index.html").read_text()
    text = text.replace("/*STYLE*/", (HERE / "style.css").read_text())
    text = text.replace("/*CASES*/", json.dumps(clips, separators=(",", ":"), allow_nan=False))
    weights = json.loads(subprocess.check_output([evaluate.RUNNER, "--weights"]))
    text = text.replace("/*WEIGHTS*/", json.dumps(weights, allow_nan=False))
    for file in ("words", "motion", "network", "live", "player"):
        text = text.replace("/*" + file.upper() + "*/", (HERE / (file + ".js")).read_text())
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        work = Path(tmp)
        package = work / NAME
        package.mkdir()
        html = package / "Replay.html"
        html.write_text(text)
        if shutil.which("node"):
            run("node", HERE / "check.js", html)
        shutil.copyfile(HERE / "Guide.txt", package / "Guide.txt")
        phone_app(package)
        compile_app(package / (NAME + ".app"), work, html)
        archive = "Motion-Replay-Mac.zip"
        run("ditto", "-c", "-k", "--keepParent", "--norsrc", package, work / archive)
        run("unzip", "-tq", work / archive)
        (work / archive).replace(OUT / archive)
        shutil.copyfile(html, OUT / "Replay.html")
    print(OUT / archive)


if __name__ == "__main__":
    main()

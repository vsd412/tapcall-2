# Local video review

Open **TapCall 摔倒检测** and drop one MP4 onto the window. You can also click
**选择视频** or **演示片库**. The viewer runs locally without a camera, a phone,
an account or an API. It never sends alerts. Use existing recordings for demos.
Never ask anyone to fall for a test.

## Compare a Python script

This feature uses the macOS sandbox. The Windows preview omits it.

End any rotation. Choose **检测脚本 → 另存示例** for a working copy of the original
pose rules. Edit the copy and choose **检测脚本 → 导入脚本**. The current clip
is reanalyzed. A separate line below the video shows the first positive time.
**定位首次检出** jumps there. In a rotation this stays hidden until playback
reaches the event. The right panel, timeline, gallery and camera export stay
on the built-in detector. CSV adds the script source digest (`script_sha256`)
and a flag per sample (`script_detected`). Blank flags mean no valid comparison.

Use a trusted single UTF-8 Python file up to 256 KiB. Two interfaces are supported.

- A function `detect(t_ms, people, grid)` returns a Python boolean for each sample.
  Time is in milliseconds. Each person has 17 COCO joints with x, y and
  confidence in the 640 by 480 coordinate system. The list can be empty.
  The green grid is 768 bytes in row-major order, 32 columns by 24 rows.
- A class `PoseFallDetector` with a zero-argument constructor and
  `update(people, timestamp_s)` returning a dictionary with `triggered_event`,
  as in [the example](fall_logic.py). Time for this interface is in seconds.
  If both interfaces exist, the function takes precedence.

Each clip starts a new local process with a system sandbox. It receives a
snapshot of the script and sampled inputs. File and network access are blocked.
Use simple Python with preloaded helpers such as `math`, `collections` or
`statistics`. Hardware drivers, complete camera programs and third-party
packages are unsupported. Runs time out after eight seconds. If isolation
fails or the script raises an error, click **查看错误**. Built-in results remain
available. Reimport after edits. **脚本对比中 → 移除脚本** or quitting clears
the selection. Imported code never goes into a board export or the playlist.

## Demo library

Click **开始演示** to loop through eight confirmed falls and eight daily clips
without markers on the reference installation. The two groups alternate,
starting with fall 03, daily 33 and fall 18 in the landing review build. The
player loads the next recording in the background and reveals markers and
decisions only as playback reaches them. Space pauses or resumes. **结束演示**
or Esc exits at the current frame and restores full-clip inspection.

This is a curated demonstration. The player uses the previous evaluation to
choose clips, then runs the detector again. If a result no longer matches, the
loop ends and the new result is shown. A partial installation uses available
pairs. Rebuild the library index after changing the detector or models.

### Custom rotation

Choose **自选轮播**. Select thumbnails to add or remove clips across searches
and filters. Use **添加本机视频** to include personal files, even with no
installed dataset. Move the selected row with **上移** or **下移**. Choose
list order or shuffle and click **保存并播放**. Each shuffle round plays every
selection once. With multiple clips the next round starts with a different clip
from the one that just ended. A single selection repeats.

Custom rotation accepts any outcome, including false positives and missed
falls. A private local file gets fresh inference. The editor stores IDs, local
paths and the shuffle setting in `playlist.json` under the app data directory.
Missing files are skipped when reopening the editor. **清空** followed by
**保存空列表** clears the saved selection without removing any videos.

### Browse and inspect

Press Command-L or click **演示片库**. Select a thumbnail to play it. **上一段**
and **下一段** follow the current selection of clips. Search by number, source
or scene. The title gives the dataset label. The lower right badge summarizes
the last library build. Use **判定说明** for the four confirmation paths and
hover over a tile for its explanation.

Click the star on a thumbnail or beside the video title. **S** toggles the
current video or highlighted tile. **星标收藏** in both the library and the
rotation editor shows these picks. This saves IDs and explicitly starred
local paths in a separate `stars.json`. Missing files are skipped. Unstarring
does not remove a file or edit the saved rotation.

The gallery counts all indexed recordings regardless of filters. Each fall
appears in exactly one category. The current library has 71 confirmed falls
(73.2%), 8 with only a review cue (8.2%) and 18 with no marker (18.6%), out
of 97. When only confirmations count, 26 falls remain unconfirmed. One of
123 daily clips triggered a confirmation (0.8%). Personal files are excluded.
Playback continues through event markers. Try these recordings by number.

| Recording | What to show |
| --- | --- |
| URFD fall 03 | Low-posture evidence and a BODY confirmation at 6.391 s. The original rules alone never confirm this recording. |
| URFD fall 18 | Edge motion at 1.534 s, OCCLUDED confirmation at 1.668 s. Missing joints remain blank while the motion check continues. |
| URFD daily 33 | No event. Use as a daily activity comparison. |
| URFD fall 05 | Pose review at 3.807 s, fast rule event at 4.079 s and a BODY confirmation at 4.215 s. |

The desktop library contains 70 [URFD camera 0 previews](https://fenix.ur.edu.pl/mkepski/ds/uf.html)
and 150 [GMDCSA24 v1.1.0 recordings](https://zenodo.org/records/11216408) when
both collections are installed. URFD specifies non-commercial academic use
under CC BY-NC-SA 4.0. See the [dataset credit](URFD.md) and retain the terms
and attribution for each collection. [Dataset notices](DATASETS.txt) accompany each archive.
Release assets contain public research footage, previews, measured poses and the
matching temporal model. The Git checkout contains code and a checksum catalog.
The installer does not upload videos, camera settings or local playlists.

| Local playback by clip | Fast rule | Normal rule | Landing only | Review only | No marker |
| --- | ---: | ---: | ---: | ---: | ---: |
| URFD falls | 8 | 0 | 18 | 3 | 1 |
| URFD daily | 0 | 0 | 0 | 0 | 40 |
| GMDCSA24 falls | 12 | 3 | 30 | 5 | 17 |
| GMDCSA24 daily | 0 | 1 | 0 | 1 | 81 |

Each clip appears once. A clip with both confirmations counts in its original
rule category. The player shows the earliest confirmation on the timeline.
See the [landing experiment](LANDING.md) for the 71/97 detections and 1/123 false positives.
These are development results on staged recordings. Do not interpret them as
field accuracy or camera alert performance.

## Choose a language

The top-right menu switches between 简体中文, 繁體中文 and English. The
desktop viewer saves the selection in `language.txt` in the local review
folder. A language change keeps the current frame, playback, playlist and
stars. Filenames, external script messages and CSV field names remain intact.
Native file pickers can follow the operating system language.

## Inspect the network

Press **N** or choose **神经网络** without restarting the video. Select
**读图指南 / 讀圖指南 / Read the graph** for a row-by-row explanation.
Hover over a cell for its meaning and click it to pin the reading. The left
panel retains playback, the score history and the event timeline. Click the
curve or **峰值帧** to inspect a scored frame. During rotation, the curve,
peak and verdict stop at the playback clock, including after rewinding.

The pose network supplies 17 keypoints per person. The interactive graph
covers the temporal model. Each feature row has eight 150 ms bins, oldest
first. Select a square to see the model input. Missing bins use zeros and a
visibility mask. Each line to a hidden unit sums the products of the eight
inputs in that row and their learned weights. Mint and orange indicate
positive and negative contributions. Select one of 12 ReLU units to see its
bias, activation and contribution before sigmoid. For multiple people the
graph uses the highest scoring track and identifies it.

A blank interval means no inference. A track must have at least 250 ms
of history and a drop of at least 0.14 standing heights. Neither a high
score nor lost keypoints suffice to confirm a fall. The two checks under
the diagram can still confirm events when there is no current score.

## Reading the result

The top card summarizes the entire recording. The middle card follows playback.
Select an event to pause at its timestamp. The playback bar stays outside the image.
Click the image or press Space to play or pause. Use Left and Right for adjacent
analyzed frames, or select a slower playback speed. Hide the skeleton to inspect
the source. The frame number in the window is one-based.

**判定说明** shows the rules. Each blue bar compares the current value with a
reference. One full bar alone cannot confirm a fall. Measurements follow one
track, prioritizing an event or the highest-priority visible state. Missing
measurements show a dash. The temporal score is the maximum across tracks.

| Live measurement | Meaning |
| --- | --- |
| 下落幅度 and 峰值速度 | Downward displacement and peak descent speed in a trailing 1.8 s window, normalized by estimated upright height. Strong descent requires at least 0.36 heights and 0.80 heights/s. |
| 躯干倾角 | Tilt from vertical. The fast path requires over 50 degrees and a collapsed pose. |
| 观察 | Time since the current low, rapid-descent candidate began. Fast and normal paths require at least 0.70 and 1.80 seconds respectively. |
| 关节移动 | Mean joint displacement per second over up to 0.5 s. Normal confirmation requires at most 0.18 heights/s. |
| 快速稳定 | The fast path also needs at least three qualifying low centers spanning 180 ms within 0.40 s, each within 0.10 heights of the latest center. Loss of qualifying evidence resets the span. |
| 时序分 | An uncalibrated diagnostic score. A pose review also requires tilt, motion and repeated evidence. Other reviews can fire independently. |
| 落地复核观察 | Time since a qualifying descent. At least 320 ms plus sustained local image changes, slowing motion and a review signal are required. |

| Display | Interpretation |
| --- | --- |
| 规则确认摔倒 | The rule detector produced an event in this replay. The tool does not forward it. |
| 复核确认摔倒 | The landing check confirmed sustained low posture (BODY) or evidence after tracking stopped (OCCLUDED). |
| 疑似摔倒 | A diagnostic requested human review. Neither check has confirmed a fall. |
| 未触发检测 | No event was found. Check the fraction of frames with usable tracks. A fall may have been missed. |
| 未追踪到人体 | No usable track was observed. Check cropping, lighting, distance and occlusion. |

The event list groups reviews no more than 1.2 seconds apart. A confirmation
takes precedence over a simultaneous review. For a single visible track the
viewer keeps the confirmation color for up to 1.5 seconds while the same
person remains low. The measurements continue to show the current frame.
CSV export retains both, including
the landing path, its supporting cue, track ID, elapsed time and combined event flag.
The CSV records
every analyzed frame, including zero-based source index, timestamp in milliseconds,
track count, rule state, rule event, diagnostic source, raw model score and input
options, confirmation route, event track and the live measurements. Build 8 leaves the model score and score
track blank on unscored frames. It also exports the number of moving cells,
the peak count during landing observation and time since the last visible
pose in milliseconds when available.

For URFD fall 18 the last tracked pose at 1.334 s shows a 0.445-height drop.
An edge cue appears at 1.534 s. The 32 by 24 grid has 12 moving cells at
1.668 s, down from a peak of 70. The algorithm checks persistent changes near
the landing location across three observations. This confirmation uses
indirect evidence after 334 ms of pose loss. In this development library,
29 falls and no daily clips had an OCCLUDED event. One also triggered a
pose rule, so 28 depend exclusively on this path. Occlusion and objects
moving near the floor remain reasons for human review.

- **POSE** uses the temporal pose model with local motion checks.
- **EDGE** detects motion slowing near the lower edge following a descent.
- **LOW** requires a rapid descent, repeated low body geometry and nearby movement.
  It waits another 450 ms to allow recovery. A fall toward the lens can compress
  the visible body while leaving the torso almost vertical in the image.
- **LOSS** looks for a steep descent from an upright position followed by loss of
  the track. It compares the final visible grid with later images 350 to 700 ms
  after disappearance. A persistent nearby change low in the image must span
  at least 80 ms. Losing a skeleton alone is insufficient.

### Video input

MP4, MOV and M4V clips up to ten minutes are supported when decodable by the
local video backend. Try H.264 MP4 if a recording fails to open. Audio is ignored.
Long clips may require about 2.1 GB of local temporary space. Opening another
clip or closing the window releases the temporary frame buffer. Exported files
and prepared library files persist.

The viewer automatically uses the right color half for 640 by 240 previews named
like `fall-03-cam0.mp4` or `adl-33-cam0.mp4`. Keep the original preview names.
Other videos use the full frame. The selected view fits inside 320 by 240 with padding and preserved
aspect ratio. Processing uses clean decoded pixels before any overlay, at about
15 samples per second or the original rate for slower sources. Sampling uses
nominal source FPS. Time follows the video clock with an estimated fallback
when timestamps are unavailable. Matching reference previews with the original
name and identical bytes can use their local sync CSV. An invalid length, such
as the ADL-37 mismatch, falls back to the video clock.

### Checking the device

Select an event or seek to a time, then click **导出板端复测片段**. The exported
Python file embeds up to 40 nearby frames, with at most 30 preceding frames.
It shortens the window as needed to stay under 4.5 MB. Keep this file local.
It contains images and model parameters. Open it in the camera IDE and run it
temporarily. Verify `UART OFF`. Never install a replay as a startup script.

The board verifies each RGB sample and uses the installed pose model. Read the
first rule, neural, review and landing (Extra) times on its display. Times are on the
recording clock. A value of -1 means no signal. Different model precision,
limited history and a shorter window can change the result. USB timeouts or
an incomplete frame count make a run inconclusive. See the
[earlier onboard checks](URFD.md#onboard-rgb-replay) for the previous algorithm.

## Set up another workstation

### Download the desktop preview

[Mac arm64](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/TapCall-Review-Mac-arm64.zip) · [Windows x64 preview](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/TapCall-Review-Windows-x64.zip) · [Presenter quick start](DEMO.md)

Build 10 includes the network, stars and three UI languages. Extract the entire
folder before setup. Allow about 6 GB free. Close the viewer before installing.

| System | Prepare | Run once | Open for playback |
| --- | --- | --- | --- |
| Mac with Apple silicon, macOS 15+ | Native arm64 Python 3.13 | Setup.command | TapCall 摔倒检测.app |
| Windows x64 preview | Python 3.13 x64 with the py launcher | Setup.cmd | Start.cmd |

The Mac build is unsigned and unnotarized. Use the source instructions if the
system blocks it. The Windows preview was checked for dependency availability
and packaging on Mac. It still needs an on-device Windows test.

1. Read [DATASETS.txt](DATASETS.txt) and the setup script. Setup uses a dedicated
   Python environment and downloads the [pose model](https://github.com/ultralytics/assets/releases/tag/v8.4.0) with SHA-256 verification.
2. For non-commercial academic use press Enter at **[Y/n]** for all 220 clips.
   The installer downloads five verified archives (~1.11 GB plus dependencies)
   with sync files, thumbnails, pose observations and the temporal model.
   Enter **n** to skip the library. A clean installation without these assets
   runs pose rules on local MP4s. Skipping preserves an existing library.
3. Wait for **220 clips ready**. Setup reruns the detector to create the local
   index. The first run can take several minutes. Open the player, choose
   a language and click **Library** or **Start demo**. Playback works offline.
4. If interrupted, run setup again. Verified files are reused. If a different
   file is found at an expected path, inspect it before moving it aside.
   Setup leaves conflicting files and saved choices in place. The data folder
   is `~/Library/Application Support/TapCall Review` on macOS and
   `%LOCALAPPDATA%\TapCall Review` on Windows.
5. For a slow connection, an organizer can place the five unopened data ZIPs
   from the [same release](https://github.com/vsd412/tapcall-2/releases/tag/review-mac-v1.0.0-beta.3)
   beside Setup. The installer verifies these local copies before use. Initial
   dependency and pose model setup still requires internet.

### Source installation

Use Python 3.13 and a separate environment. The pinned packages were tested on
an arm64 Mac. Start from the repository root. Keep the virtual environment,
media, caches and weights outside the checkout. Only load trusted model files.

```sh
work="$HOME/Library/Application Support/TapCall Review"
mkdir -p "$work/clips" "$work/temporal"
python3.13 -m venv "$work/env"
py="$work/env/bin/python"
"$py" -m pip install -r firmware/k230/review-requirements.txt
"$py" -m pip check
```

Place the trusted pose checkpoint at `$work/yolov8n-pose.pt`. The tested
[pose checkpoint digest and preprocessing](URFD.md#reproduce) are recorded
separately. The viewer requires no model downloads at runtime. With the pose
checkpoint alone it shows rules only and disables board export. For all review
modes, supply the matching `$work/temporal/shadow.json` or reproduce it locally
using the [dataset instructions](URFD.md#temporal-shadow-experiment) and the
following commands. The older `run2/shadow.json` layout is also recognized.

```sh
"$py" firmware/k230/urfd_extract.py "$work/clips" "$work/cache" "$work/yolov8n-pose.pt" --device mps
"$py" firmware/k230/train_temporal.py "$work/cache" "$work/clips/urfall-cam0-falls.csv" "$work/temporal"
"$py" firmware/k230/review_app.py --home "$work"
```

Use `--device cpu` for extraction or playback when GPU acceleration is unavailable.
The library appears when local recordings are available. Place the original
URFD camera 0 MP4 and time CSV files in `$work/clips` and the second dataset in
`$work/external/Actor 1/Fall`, `$work/external/Actor 1/ADL` and similarly for
actors 2 through 4. Either dataset can be used alone. Prepare thumbnails,
measured poses and result badges with the same environment as the viewer.

```sh
"$py" -B firmware/k230/prepare_library.py --home "$work"
```

Rerun after changes. Use `--rebuild` to recompute all poses. Playback verifies
the cached data, model and recording hashes, any sync CSV and the frame clock.
It decodes the original pixels and runs a fresh detector each time. Neither
the dataset label nor the result badge enters the decision. **重新分析** skips
the pose cache. An imported file always gets fresh pose inference. The viewer
lists personal imports only when you explicitly star them.

Keep one launcher in `~/Applications` so desktop search opens the tested build.
The command below is for a first installation. For an upgrade, build and check
the app in a temporary directory ending in `.noindex`, then quit the old app
and replace that single launcher. Keep the data folder intact. Store previous
builds as compressed archives, since unpacked copies can appear in search.

```sh
mkdir -p "$HOME/Applications"
"$py" firmware/k230/build_viewer.py "$HOME/Applications/TapCall 摔倒检测.app" --home "$work"
```

The launcher takes a snapshot of the source files and references that user's
interpreter, dependencies and local data. Rebuild it after changing the code or
moving the environment. Use a separate setup when switching Mac users.

To reproduce the release archive on a native arm64 Mac, use a new output
path. The packaged launcher resolves the current user's home at runtime.
The viewer zip omits personal paths, installed packages, checkpoints, recordings
and caches. Its installer uses [a fixed manifest](library-packs.json) for the
separate academic archives. The data builder checks the exact source files,
the cached poses, the model and each thumbnail against the development set.
Only the listed public data is eligible. The GMDCSA24 source commit is
`b5ac9f5e126d442c7411cb53a06ab4e2ba503501` (1.1.0).

```sh
"$py" -B firmware/k230/build_viewer.py "$work/TapCall-Review-Mac-arm64.zip"
"$py" -B firmware/k230/build_viewer.py "$work/TapCall-Review-Windows-x64.zip" --windows
"$py" -B firmware/k230/build_library_packs.py "$work" "$work/release-packs"
cmp "$work/release-packs/library-packs.json" firmware/k230/library-packs.json
```

## Measured behavior

These are desktop experiments on staged clips. The phone and the normal camera
alert path do not use the review signals. Keep the two datasets separate because
the scoring criteria differ.

### URFD camera 0

Using the original pose cache, the viewer dependencies and stride 2 at offset
zero, the first diagnostic reached 29 of 30 falls at or after landing with
0 of 40 daily clips flagged. There were 13 EDGE, 12 POSE and 4 LOW first
signals. Median delay among hits was 167 ms on the recording clock. Fall 14 was
missed. Starting one frame later yielded 26 of 30. At about 5 FPS the six
offsets produced 11, 11, 12, 9, 8 and 9 hits, with one false review on ADL-39
at offset 2. Decoder differences can change motion decisions. All 70 clips have
been used during development. See [URFD details](URFD.md) for earlier results.

### Additional home recordings

We used E. Alam et al., [GMDCSA24 v1.1.0](https://zenodo.org/records/11216408),
from the [authors' tagged release](https://github.com/ekramalam/GMDCSA24-A-Dataset-for-Human-Fall-Detection-in-Videos/tree/1.1.0),
commit `b5ac9f5e126d442c7411cb53a06ab4e2ba503501`. All 150 MP4s were processed
uncropped. Each recording starts with a fresh detector. The directory label
specifies fall or daily activity. We count any signal in a clip once. This
cannot measure landing time or rule out an early signal. Some clips depict
falling onto a bed.

| Output | Actors 1 and 2, falls / 30 | Daily / 42 | Actors 3 and 4, falls / 37 | Daily / 41 |
| --- | ---: | ---: | ---: | ---: |
| Rule event alone | 10 | 0 | 5 | 1 |
| Previous POSE and EDGE review | 14 | 0 | 12 | 1 |
| With LOW | 24 | 0 | 16 | 1 |
| With LOW and LOSS | 26 | 0 | 23 | 1 |
| Any visible marker, rule or review | 26 | 0 | 24 | 2 |

Actors 1 and 2 informed LOW. The first evaluation on actors 3 and 4 was
16/37 with one false review. We examined those misses when designing LOSS.
The final 50/67 marked falls and 2/83 marked daily activities describe
regression performance. Both daily clips showed push-ups, one triggering a
review and the other a rule event. Only 15/67 falls triggered a rule event.
The comparison did not retrain the neural model.

For reproduction, put the release folders under `$work/external/Actor 1/Fall`,
`$work/external/Actor 1/ADL` and similarly for actors 2 through 4.

```sh
"$py" firmware/k230/review_eval.py "$work/external" "$work/home-results.csv" --home "$work"
"$py" -B -m unittest discover -s firmware/k230
"$py" -B firmware/k230/sim_test.py --html "$work/sim.html"
```

## Next experiments

1. Freeze the detector before collecting unseen rooms and subjects. Separate
   people and camera placements across training and evaluation.
2. Measure false alarms per hour on long daily recordings, including exercises,
   kneeling, intentionally lying down, multiple people and leaving the room.
3. Compare original timestamps and actual camera intervals with the same pixels.
   Record missed tracks, jitter, low light and camera placement. Test short
   device replays before considering changes to the alert path.
4. Investigate per-person motion and floor calibration, then compare a temporal
   model trained across datasets against the frozen rules. Retain local review
   until field errors and response times have been measured independently.

# Camera 0 replay

The [UR Fall Detection Dataset](https://fenix.ur.edu.pl/mkepski/ds/uf.html)
contains 30 fall clips and 40 daily activities. The source specifies non-commercial
academic use under CC BY-NC-SA 4.0. Keep media, derived poses and weights outside Git.
See Kwolek and Kepski, *Human fall detection on embedded platform using depth maps
and wireless accelerometer*, Computer Methods and Programs in Biomedicine 117(3),
489–501 (2014).

## Reproduce

From the source page, place each camera 0 MP4 preview and matching
`-data.csv` file under `../k230-eval/clips` with the original names. Include
`urfall-cam0-falls.csv` for frame labels. Supply trusted 320-input compatible
pose weights in the evaluation directory. The desktop test used Python 3.13,
ultralytics 8.4.236, torch 2.8.0, OpenCV 5.1.0 and the MPS backend.
Use a dedicated environment with the desktop dependencies for extraction.
Replay needs only standard Python and the local detector.

```sh
work=../k230-eval
python3 firmware/k230/urfd_extract.py "$work/clips" "$work/cache" "$work/yolov8n-pose.pt" --device mps
python3 firmware/k230/urfd_eval.py "$work/cache" "$work/clips/urfall-cam0-falls.csv" "$work/report.csv" --stride 2 --split all
```

Use `--device cpu` on other hosts. Use a new cache for any change to the
source clips, weights, backend or extraction code. For a historical comparison,
copy the evaluator and the chosen revision's fall_logic.py into a separate
directory and run that copy against the same cache.

The input is the 320 by 240 right-hand RGB half of each preview padded vertically
with black to 320 square. Box confidence is 0.35 and IoU is 0.40. Keypoints
are mapped back to 640 by 480. The desktop floating-point pose model has SHA-256
`c6fa93dd1ee4a2c18c900a45c1d864a1c6f7aba75d84f91648a30b7fb641d212`.
The compressed previews, desktop inference and regular sampling differ from
the physical camera, its compiled model and variable processing delays.

Replay starts a fresh detector per clip and uses sync timestamps in milliseconds.
ADL-37 has 350 preview frames and 330 sync rows so the full preview uses its
30 FPS clock. No frames are appended. Each stride starts at frame 1.
The first frame labeled 0 marks onset and the first 1 marks landing.
These depth-derived labels enter only the scorer. A hit requires an alert at
or after landing. Earlier alerts are counted separately. Any alert in a daily
activity counts as a false positive. Candidate entry alone never counts as a hit.
The CSV records observed and empty frame counts from onset, available post-landing
time, first candidate offset from onset, alert counts and first alert delay from
landing. Daily activity offsets use the clip start.

## Offline results

| Approximate FPS | Stride | Baseline hits / 30 | Revised hits / 30 | Revised candidates / 30 | False alerts / 40 clips, both versions |
| --- | --- | --- | --- | --- | --- |
| 30 | 1 | 2 | 11 | 27 | 0 |
| 15 | 2 | 2 | 8 | 24 | 0 |
| 10 | 3 | 2 | 7 | 20 | 0 |
| 5 | 6 | 1 | 3 | 18 | 0 |

Baseline revision was `2d461af`. No early alerts were observed.
At stride 2, median delay among confirmed falls changed from 1535 to 784 ms.
The two medians cover different sets of clips. The revised detector also
entered candidate state in 15 of 40 daily activities. Preserve confirmation.

For `--split holdout`, sequence numbers divisible by three were reserved
from tuning. The other sequences form `--split dev`. At stride 2, development
hits rose from 1/20 to 7/20. On the reserved clips candidates rose from 4/10
to 7/10 but both versions confirmed just 1/10. This split does not guarantee
different subjects. Generalization remains unproven. Of the 30 original falls,
26 end less than 1.8 seconds after landing. Candidates can begin before landing.
Clip-end misses include short observations and loss of visible joints.
These results cannot establish field reliability or false alerts per hour.
Check longer recordings and board traces before enabling any live alert workflow.

## Temporal shadow experiment

Use the original camera 0 cache with the desktop training environment described above.
The model and generated test files contain local training artifacts. Keep them outside
the repository. The standard tests require only Python.

```sh
work=../k230-eval
out="$work/temporal"
labels="$work/clips/urfall-cam0-falls.csv"
python3 firmware/k230/test_temporal.py
python3 firmware/k230/sim_test.py --html "$work/sim.html"
python3 firmware/k230/train_temporal.py "$work/cache" "$labels" "$out"
python3 firmware/k230/train_temporal.py "$work/cache" "$labels" "$out" --holdout
python3 firmware/k230/build_replay.py "$out" "$out/shadow.json" "$work/cache"
```

The last command generates both `k230_shadow_test.py` for live tests and
`board_replay.py` for a portability check. Both disable UART. To build just the
live test use `python3 firmware/k230/build_standalone.py --test-dir "$out" --shadow-weights "$out/shadow.json"`.
Do not install a test script as the boot program.

### Training and evaluation

We grouped the 47 development recordings by sequence number into five folds
(blocks of six falls and eight activities before removing the reserved clips).
All windows and sampling rates of a recording stay in the same fold. The gate
and model choice used development results. These scores describe tuning.
The final MLP uses only the development set. The separate holdout command loads
saved weights and scores the 23 reserved clips without fitting. This is a clip
split within one dataset. It cannot establish performance for new people or rooms.

The detector supplies per-track features. Eight 150 ms bins store the latest
visible pose in each bin. Each bin contains horizontal and vertical displacement
relative to the current pose, torso tilt, aspect ratio, drop, speed, age and a
visibility mask. Missing bins stay zero. History resets across gaps above 550 ms.
Only windows with at least 250 ms of history and a drop of 0.14 reference heights
enter the model. During training, qualifying samples at or after landing in
fall clips are positives. All other qualifying samples are negatives. Class and
clip weights balance unequal sequence lengths. The trainer uses a fixed seed,
55 full-batch steps and a single CPU thread.

All models use a 0.80 score threshold plus motion and earlier tilt checks.
A review requires two consecutive qualifying observations of the same track
within 350 ms. A missing pose cannot itself cause a review. Reviews do not
require prolonged stillness and can occur before a quick recovery. They do
not enter the alert queue. The CSV records the first signal per clip. A first
signal before landing counts as early and receives no credit for the fall.

| Development model | 15 FPS hits / 20 | 15 FPS false reviews / 27 | 30 FPS hits / 20 | 30 FPS early | 30 FPS false reviews / 27 |
| --- | --- | --- | --- | --- | --- |
| MLP | 13 | 0 | 14 | 0 | 0 |
| 1D convolution | 14 | 0 | 11 | 3 | 1 |
| GRU | 14 | 0 | 13 | 1 | 1 |

The selected 64 by 12 by 1 MLP has 793 parameters. Its low false review count
in development and simple embedded inference favored it over the other candidates.
The trainer checks the exported forward pass against the training framework.

| Reserved clips | Rule confirmations / 10 | MLP reviews after landing / 10 | Early reviews | False reviews / 13 activities |
| --- | --- | --- | --- | --- |
| 30 FPS | 2 | 6 | 1 | 1 |
| 15 FPS | 1 | 6 | 0 | 1 |
| 10 FPS | 1 | 3 | 0 | 0 |
| 5 FPS | 0 | 1 | 0 | 0 |

The rules produced no false alerts here. At 15 FPS the median delay among
the six correct reviews was 300.5 ms. The false review occurred on adl-33.
Three missed falls (18, 21 and 27) had no usable track observations from
landing onwards. Fall 30 had only one. At 30 FPS fall 24 was flagged 67 ms early.
These short clips do not validate automatic escalation. Future evaluations
should use unseen recordings, longer daily activities and camera-derived poses.

### Board parity

The replay script sends only selected cached keypoints and timestamps along with
the code and model. It checks first review times against the desktop computation
before starting the live preview. A successful test displays `PASS 4/4`.
The four checks cover 353 frames at stride 2. Expected first reviews were
6663 ms for fall-03, 1935 ms for fall-12, none for adl-03 and 3807 ms for adl-33.
The last case reproduces a false review. A pass means the two implementations
agree, including their mistakes. Camera capture and onboard pose estimation
are outside this replay check.

## Motion during pose loss

The measurements in this section and the onboard checks below describe revision
`529c5a8`. The current test script adds LOW and LOSS. See the
[local viewer report](VIDEO_REVIEW.md#measured-behavior) for the new results.

This experiment reuses the MLP without retraining. A second diagnostic samples
a 32 by 24 grid from the green channel. When a rapidly descending track vanishes
near the bottom of the frame, it looks for motion shifting down the image near
that track, then slowing at the lower edge. A missing skeleton by itself cannot
trigger it. A low MLP detection also needs recent nearby image motion. A large
scene change, a track switch or a gap above 250 ms clears motion history.
When several tracks are visible, the diagnostic relies on the per-track MLP
alone until 550 ms after the last such frame. A global motion grid cannot tell
which person moved. No review can enqueue an alert.

Use the trained weights above. RGB replay needs OpenCV to read the original
previews. The live test only includes weights and code.

```sh
work=../k230-eval
out="$work/temporal"
python3 -m unittest discover -s firmware/k230
python3 firmware/k230/motion_eval.py "$work/clips" "$work/cache" "$out/shadow.json" "$out/motion.csv"
python3 firmware/k230/build_standalone.py --test-dir "$out" --shadow-weights "$out/shadow.json" --motion
```

The scorer starts each clip at every possible offset within each stride.
It reports the first review per clip and counts early reviews separately.
The 840 rows represent 12 sampling schedules over the same 70 recordings.
The MLP trained on 47 of those recordings. We inspected the earlier reserved
cases to design the motion checks, so all results here are regression measurements.

| Approximate FPS | First frame offsets, zero-based | MLP hits / 30 | Combined hits / 30 | Combined early | Combined false reviews / 40 |
| --- | --- | --- | --- | --- | --- |
| 30 | 0 | 20 | 28 | 1 | 0 |
| 15 | 0, 1 | 19, 16 | 29, 26 | 0, 0 | 0, 0 |
| 10 | 0, 1, 2 | 14, 15, 15 | 21, 24, 22 | 1, 1, 0 | 0, 0, 0 |
| 5 | 0 through 5 | 9, 6, 7, 5, 4, 6 | 11, 10, 11, 6, 5, 9 | all 0 | all 0 |

At stride 2 and offset 0, 17 first reviews came from visible poses and 12
from lower-edge motion. The median delay after landing was 167 ms among hits.
The combined diagnostic missed fall-14 and filtered the MLP review on adl-33.
At offset 1 it missed falls 09, 13, 14 and 17. A fixed camera, adequate coverage
of the floor and sustained frame rate matter. Walking out of frame, occlusion,
moving cameras and other people require further tests on new recordings.

## Onboard RGB replay

```sh
work=../k230-eval
out="$work/temporal"
python3 firmware/k230/build_rgb_replay.py "$out" "$out/shadow.json" "$work/clips" "$work/cache" fall-18
python3 firmware/k230/build_rgb_replay.py "$out" "$out/shadow.json" "$work/clips" "$work/cache" fall-03 --start 138
python3 firmware/k230/build_rgb_replay.py "$out" "$out/shadow.json" "$work/clips" "$work/cache" adl-33 --start 54 --stop 154
```

Open each generated `rgb_*.py` in the IDE, connect and run. The screen shows
progress and then the first signal times in the original recording. A value of
`-1` means no signal. These files embed compressed video frames and model
weights. Keep them local. Choose short windows for large clips to fit board
memory. Frame ranges start at zero and exclude the stop index. Each replay
starts with no tracking history. Stride defaults to 2.

The cache supplies only timestamps. The board reconstructs the color pixels
from lossless frame differences, verifies each image using SHA-256 and doubles
each dimension by pixel replication. The resulting 640 by 480 input uses the
same preprocessing, installed pose model, joint parsing, tracker and review
logic as the live test. The script contains no UART driver or write path.
The decoder and integrity checks slow down replay. All reported delays are on
the video clock. Live camera exposure, perspective, frame drops and end-to-end
response times remain untested by this method.

### Board observations

We ran these three selected windows at stride 2 on firmware 0.4.0. All 122
sampled RGB frames passed the digest check. Counts refer to frames with at least
one usable track. Signal times below are milliseconds from the video start.

| Clip | Frames with tracks / checked | Landing | Rule | MLP | Combined |
| --- | --- | --- | --- | --- | --- |
| fall-18 | 18 / 33 | 1501 | none | none | 1534, edge |
| fall-03 | 38 / 39 | 5949 | 6799 | 6459 | 6459, pose |
| adl-33 | 23 / 50 | n/a | none | none | none |

For the same windows the desktop model gave a combined review at 1534 ms for
fall-18 and 6663 ms for fall-03. Its MLP alone flagged adl-33 at 3807 ms.
The board MLP did not reproduce that false review. These spot checks demonstrate
differences in the pose inputs and do not measure whole-dataset board accuracy.

# Call Stand edge AI camera

## Present on another computer

[Desktop and camera quick start](DEMO.md) covers the full 220-clip installation and the three-minute, UART-disabled demo on the prepared camera. The two demos run independently.

## Start with a recording

For the demo, [open a local MP4](VIDEO_REVIEW.md) in the desktop viewer.
Inspect event times, export a CSV or test a short segment on the device with
UART disabled. The [handoff](HANDOFF.md) lists the current test status.
The [experimental landing comparison](LANDING.md) scores the original rules
and a second check on the same recordings and builds a local video report.
The normal camera script below can send real alerts.

For paired Wi-Fi video and Bluetooth alerts, see the [wireless camera guide](PHONE_VIDEO.md).
Use the separate wireless test script for pairing without real alerts.

The [cross-scene experiment](CROSS_SCENE.md) tests a separate viewer script
on the development set and 100 recordings from a different camera setup.
It also compares two pose input sizes. Its board comparison uses temporary
RGB replay only. The normal camera and installed viewer are unchanged.

The [local crop experiment](FOCUS.md) runs a second 320 x 320 pass when
the full view loses a person. Its reports show search windows, recovered
keypoints and regressions. Temporary camera builds can also measure frame
rates with UART disabled. Use a native input for this test.

The [event recording experiment](RECORDING.md) keeps a rolling ten seconds
of silent video in memory. A local confirmation saves a clip with ten more
seconds on the card. It requires a separate, manually launched script.
There is no automatic startup, messaging or video upload.

## Camera demo

Use **one** of the following ways to run the on-demand crop test.

- On the prepared demo module, open `/sdcard/tapcall_focus_demo.py` in the
  device file browser and run it in the IDE. A power cycle leaves the demo
  on the card. It requires a manual start.
- On another device, follow the [build instructions](FOCUS.md#复现步骤)
  to generate `k230_focus_test.py` with local weights and run it from the IDE.

Check for **UART OFF** on the display. Yellow outlines mark a local search.
Green outlines mean the detector accepted the local pose. **TEST FALL** is
a local indication only. The three-minute run stops automatically. Use the
IDE stop button to end it early. Do not change `boot.py` or `main.py`.
The regular camera entry point below can send alerts.

## Run on the camera

Connect the K230 to CanMV IDE K230 on the Mac. Keep the firmware libraries and `/sdcard/kmodel/yolov8n-pose.kmodel` on the card. Open **k230_fall_stand_ide.py**, connect to the board, and click **Run**. Open **Frame Buffer** for the LCD video and skeleton overlay. The HUD shows the highest-priority visible state, frame rate, torso angle, descent speed, and last event. Watch the Serial Terminal for event lines. Tap the top-left corner or press Ctrl-C to stop.

UART1 uses IO9 TX and IO10 RX at 115200 baud, 8 data bits, no parity, and one stop bit. Connect IO9 to the receiver's 3.3 V UART RX and join grounds. IO10 connects to peer TX if a return path is needed. Each alert is ASCII, for example `FALL:87\n` with a single LF terminator. The score expresses heuristic evidence strength on a 0 to 100 scale. The camera also prints alerts with their local track ID when operating without a receiver.

## Run on the Mac

From the repository root, use Python 3 with its standard library.

```sh
python3 firmware/k230/sim_test.py --html /tmp/sim_report.html
open /tmp/sim_report.html
python3 firmware/k230/build_standalone.py
```

The [animated example](vision-motion.gif) compares two deterministic simulator
traces. To reproduce it, install `rsvg-convert` and FFmpeg and run
`python3 -B firmware/k230/build_motion_demo.py /tmp/vision-motion.gif`
with a new output path. The graphic contains no camera or dataset footage.

The simulator exits with a failure status for a missed or unexpected event. Select a scenario and track, pause, or scrub the timeline to compare posture and descent speed. The default report path is beside the simulator. Rebuild the single-file IDE script after editing the runtime or detector.

## Detection and tuning

The camera letterboxes a 640 by 480 frame for the 320 by 320 pose model. The pure-Python detector consumes COCO joints in original image pixels. Each call to `PoseFallDetector.update(persons, timestamp_s)` requires increasing seconds. Supply a list of skeletons or dictionaries containing `keypoints` and an optional `bbox`. The detector measures its own box around visible joints. It returns frame status, visible tracks with input indices and metrics, and at most one queued UART event.

The algorithm combines rapid descent, shape change, and limited subsequent motion. This follows temporal cues studied by [Rougier and Meunier](https://www.cse.psu.edu/~rtc12/CSE586/papers/ProcrustesFallDetect.pdf). The thresholds here are engineering defaults for a fixed camera. A valid torso and five confident joints admit a detection. Four nearest-centroid tracks retain independent histories for up to 2.5 seconds. Upright observations smooth the reference height. Torso length supplies an initial estimate when feet are missing.

Adjust a `FallConfig` instance and pass it to `PoseFallDetector(config)`.

| Parameter | Default | Effect |
| --- | --- | --- |
| min_conf / min_points | 0.25 / 5 | Raise either to reject weak skeletons. |
| window_sec / descent_window_sec | 0.50 s / 1.80 s | Short window measures stillness; longer window retains rapid descent across delayed floor settling. |
| min_velocity / min_drop | 0.46 heights/s / 0.16 heights | Rapid downward descent trigger (with 3-frame median smoothing). |
| min_ang_vel / min_angle_delta | 65 deg/s / 35 deg | Rapid torso tilt trigger for diagonal or camera-facing falls. |
| confirm_sec | 1.8 s | Standard confirmation with limited joint motion. Recovery cancels the candidate. |
| min_velocity_ang | 0.35 heights/s | Minimum descent speed for the tilt trigger. |
| gap_sec | 0.55 s | Preserve a candidate through brief pose loss. Longer gaps clear descent history. |
| strong_velocity / strong_drop | 0.80 heights/s / 0.36 heights | Reconsider a low posture after a strong descent. |
| strong_confirm_sec | 0.70 s | Earliest fast confirmation after candidate entry. Requires strong descent and at least three observed collapsed poses with torso tilt above 50 degrees and stable centers spanning 0.18 to 0.40 s. |
| max_stillness | 0.18 heights/s | Maximum recent joint speed for confirmation. |
| cooldown_sec | 12 s | Minimum interval between alerts on the same track. Staying down emits once. |

Use the simulator to check threshold changes, then verify performance from the intended camera position. Perspective, overlapping people, and confidently misidentified joints can affect the result. Synthetic passes alone do not establish field accuracy.

## Recorded-video evaluation

See [URFD replay and limitations](URFD.md) for the desktop pipeline and measured results.
For camera tests, generate a separate single-file script with UART disabled.

```sh
python3 firmware/k230/build_standalone.py --test-dir /tmp
```

Run `/tmp/k230_camera_test.py` in the IDE. Check for the UART-disabled startup message.
Each TRACE line contains elapsed milliseconds, frame interval in milliseconds, box count,
usable track count and state. Console output may reduce throughput. Test with recorded
footage using the local viewer or onboard replay. Never stage a physical fall.
The normal IDE script still sends alerts to a connected receiver.

## Temporal model in shadow mode

The experimental [temporal model](URFD.md#temporal-shadow-experiment) runs only in
a separately generated test script. The rule detector remains active for comparison.
The second display line shows the current peak model score and displays
`NN REVIEW` for three seconds after a potential fall. The score is uncalibrated.
Check for `UART OFF` before replaying clips. The default single-file script has
no neural classifier weights and can send real rule alerts.

## Camera test with motion review

Follow [Motion during pose loss](URFD.md#motion-during-pose-loss) to generate
`k230_motion_test.py`. Open that file in the IDE for live testing. Check that
the second line shows `UART OFF`. The first line still shows the rule state.
The second line shows `POSE REVIEW` for a model decision or `EDGE REVIEW`
when the skeleton has disappeared after a rapid descent and movement has slowed
near the bottom of the image. The current test script also shows
`LOW REVIEW` for sustained low body geometry or `LOSS REVIEW` for persistent
local image changes following an interrupted descent. A review stays visible for three seconds.
The NN score is for the current frame and can be zero after pose loss.

Keep the camera stationary and include the floor and the full person in the
frame when possible. For repeatable tests, use [onboard RGB replay](URFD.md#onboard-rgb-replay).
It runs recorded frames through the installed pose model without sending alerts.
Keep generated test scripts off the boot path.

The live diagnostic stops after five minutes. Tap the top-left corner of the
camera display to end it early. The loop checks for IDE interrupts on compatible
firmware. During testing on firmware 0.4.0 the IDE sometimes lost the USB
connection after Stop. Prefer the display control or let the timer expire.
The normal script has no five-minute limit.

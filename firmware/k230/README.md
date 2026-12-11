# Call Stand edge AI camera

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

The simulator exits with a failure status for a missed or unexpected event. Select a scenario and track, pause, or scrub the timeline to compare posture and descent speed. The default report path is beside the simulator. Rebuild the single-file IDE script after editing the runtime or detector.

## Detection and tuning

The camera letterboxes a 640 by 480 frame for the 320 by 320 pose model. The pure-Python detector consumes COCO joints in original image pixels. Each call to `PoseFallDetector.update(persons, timestamp_s)` requires increasing seconds. Supply a list of skeletons or dictionaries containing `keypoints` and an optional `bbox`. The detector measures its own box around visible joints. It returns frame status, visible tracks with input indices and metrics, and at most one queued UART event.

The algorithm combines rapid descent, shape change, and limited subsequent motion. This follows temporal cues studied by [Rougier and Meunier](https://www.cse.psu.edu/~rtc12/CSE586/papers/ProcrustesFallDetect.pdf). The thresholds here are engineering defaults for a fixed camera. A valid torso and five confident joints admit a detection. Four nearest-centroid tracks retain independent histories for up to 1.5 seconds. Upright observations smooth the reference height. Torso length supplies an initial estimate when feet are missing.

Adjust a `FallConfig` instance and pass it to `PoseFallDetector(config)`.

| Parameter | Default | Effect |
| --- | --- | --- |
| min_conf / min_points | 0.25 / 5 | Raise either to reject weak skeletons. |
| window_sec / descent_window_sec | 0.50 s / 1.80 s | Short window measures stillness; longer window retains rapid descent across delayed floor settling. |
| min_velocity / min_drop | 0.46 heights/s / 0.16 heights | Rapid downward descent trigger (with 3-frame median smoothing). |
| min_ang_vel / min_angle_delta | 65 deg/s / 35 deg | Rapid torso tilt trigger for diagonal or camera-facing falls. |
| confirm_sec | 1.8 s | Required duration of collapsed posture. Recovery cancels the candidate. |
| max_stillness | 0.18 heights/s | Maximum recent joint speed for confirmation. |
| cooldown_sec | 12 s | Minimum interval between alerts on the same track. Staying down emits once. |

Use the simulator to check threshold changes, then verify performance from the intended camera position. Perspective, overlapping people, and confidently misidentified joints can affect the result. Synthetic passes alone do not establish field accuracy.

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

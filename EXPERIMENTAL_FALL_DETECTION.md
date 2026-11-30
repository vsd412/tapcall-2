# Dual-mode fall detection in TapCall

A phone in a pocket moves with its wearer. Its accelerometer can register unloading and impact, and its gyroscope can register rotation. Put the same phone on the Call Stand and those sensors measure the stand. A person can fall across the room while the phone continues to measure one gravity and almost no rotation. TapCall therefore lets the caregiver choose which measurement describes the person.

| Caregiver selection | What the phone observes | Where coverage ends |
| --- | --- | --- |
| Carried Mode | Motion and orientation of the handset | A phone left on a table loses coverage. Dropping the phone can resemble a fall. |
| Call Stand Mode | Changes in a foreground silhouette seen by the front camera | The person must be in view. Occlusion, other people, reflections, poor light and moving the stand can invalidate the silhouette. |

Monitoring starts **off**. Mode selection is manual and independent of Bluetooth pairing. The experiment operates while TapCall is in the foreground. Android releases the camera and sensor listeners on pause and starts fresh windows on resume. Screen lock, process death or opening another app interrupts coverage. The hand-set model has no measured clinical sensitivity or specificity.

## Present the two demos

1. Choose a consenting test contact under **Settings → SOS Emergency**. Check the optional SMS setting there. Demo timeout and **Call SOS Now** use the real WhatsApp/SMS path. A missing contact produces TapCall’s usual setup message.
2. Open **Settings → Fall Detection**. Leave live monitoring off for a desk demo. Balanced sensitivity and a 15-second countdown are the defaults.
3. Tap **Simulate Carried Fall (IMU)**. A synthetic sequence turns the gravity vector, unloads the handset to 0.18 g, peaks at 3.8 g, then settles on its side. The classifier scores the samples, and the full-screen countdown shows the mode and score. Tap **I'm OK — Cancel**, or press Contact button 1 on a connected stand. Listen for reassurance and check the canceled demo entry.
4. Tap **Simulate Stand Vision Fall (CV)**. A synthetic upright silhouette moves lower in the frame, flattens and stays there. Let the countdown expire to exercise auto-SOS, or use the red button to exercise immediate SOS. The history records the request as `sos_triggered`. Call connection and SMS delivery depend on TapCall’s existing contact, permission and service configuration.
5. Return to the sub-page to inspect the normalized feature summary and clear the local history. Either demo can run again immediately. Synthetic inputs go through the same feature extraction, weights and sensitivity threshold as live input.

TapCall speaks the prompt and cancellation message through its existing offline TTS engine, with English, Traditional Chinese and Simplified Chinese text selected for the installed voice. These alerts request speech even when routine spoken feedback is muted. An optional **Say “I'm OK” to cancel** setting requests microphone access in advance. On Android 12+ with a supported on-device recognition service and language installed, the app listens for one utterance after the prompt. Say “I'm OK” or “我沒事 / 我没事” in the app language. Only a matching final transcription cancels. Recognition ends on resolution or activity pause. Physical and on-screen cancellation work independently of speech availability.

## From live signals to five numbers

**Carried.** Enable monitoring with the phone on the person. Android samples the accelerometer and gyroscope, pairs acceleration with a gyro reading within 120 ms, converts acceleration to g, and emits at most one sample per 35 ms. A gap above 180 ms clears the IMU window. The Dart adapter scores each full 48-sample window. The first peak magnitude defines impact. At least six earlier and eight subsequent samples are required.

**Vision.** Place the phone on a stationary stand with a clear view of the floor and the person’s full body. Select vision, enable monitoring and grant camera permission. Start with an **empty, well-lit scene** for the background reference. Repeat this setup on resume or toggle monitoring after repositioning the stand. A Camera2 YUV image reader samples a 32 × 24 grid from the luminance plane at roughly 10 Hz. The first grid initializes an in-memory background. Cells differing by more than 28 luminance units describe the foreground. Other cells update the background slowly. The adapter accounts for display and front sensor rotation when computing vertical position and box dimensions.

Flutter receives only vertical centroid, box aspect ratio, quality and a monotonic timestamp. Quality depends on scene brightness, foreground size and how densely it fills its bounding box. A moving shadow or piece of furniture can qualify as foreground. There is no person identity, skeleton or multi-person tracking. Sixteen consecutive measurements are required. A quality below 0.45 or an inter-frame gap above 350 ms invalidates the window.

The following transforms clip every result to [0, 1]. Higher values supply more evidence to the model.

| Input | Carried IMU | Stand vision |
| --- | --- | --- |
| 1 | (1 − minimum pre-impact g) / 0.8 | Maximum downward centroid velocity in frame heights/s, divided by 1.2 |
| 2 | (peak g − 1) / 2.4 | (1 − mean final height/width divided by initial height/width) / 0.7 |
| 3 | Peak angular speed in rad/s, divided by 5 | Fraction of final five centroids below 65% of frame height |
| 4 | Angle between mean first-five and final-eight acceleration vectors, divided by 90° | 1 − final-five vertical centroid range / 0.12 |
| 5 | 1 − summed per-axis acceleration variance over final eight samples / 0.04 g² | Minimum foreground quality across the window |

## Exact classifier and alert policy

Both adapters feed a pure-Dart **5 → 3 → 1 MLP**. Let the table’s column of five normalized measurements be x. The hidden activation is h = ReLU(Wx + b), applied element by element. The output is sigmoid(v·h − 5), with sigmoid(z) = 1 / (1 + exp(−z)).

```text
W = [[1.6, 1.4, 0.4, 0.0, 0.0],
     [0.0, 0.4, 1.2, 1.4, 0.0],
     [0.4, 0.0, 0.0, 0.8, 1.4]]
b = [-1.2, -1.0, -1.0]
v = [ 2.0,  1.8,  1.2]
```

For example, five inputs of 1 give hidden activations [2.2, 2.0, 1.6], a logit of 4.92 and a score of approximately 99.3%. These deterministic weights encode a prototype hypothesis. The displayed percentage is an **uncalibrated model score**. Incomplete or rejected windows produce zero.

| Sensitivity | Score that starts the countdown |
| --- | --- |
| Low | ≥ 90% |
| Balanced | ≥ 80% |
| High | ≥ 65% |

An active alert consumes Contact button 1 and admits only one outcome, including when a touch and a timeout arrive together. Live detections have a 60-second cooldown measured from threshold crossing. The caregiver can choose 10, 15 or 30 seconds to allow cancellation before escalation. If the activity loses foreground during a countdown, a timed-out alert requests SOS when TapCall resumes. Monitoring and pending alerts are process-local.

## What stays on the phone

Camera frames close after measurement. The app holds a small background grid and recent numerical measurements in RAM. It creates no video file, thumbnail, camera upload, voice recording or transcript history. The optional recognizer uses the Android on-device API. Local preferences store the monitoring settings and event time, mode, score, demo flag and outcome. History filters to 30 days and prunes on load and append. **Clear** removes the fall history. Existing SOS logs and any caregiver-configured SMS use TapCall’s normal behavior.

## Camera-free stand roadmap

The current stand needs no firmware change. A future ESP32-S3 stand could read a dedicated mmWave radar module and send timestamped events or measurements over BLE. That would support a dark room without capturing images. Hi-Link lists the **HLK-LD6002C** as a fall-detection module. The **LD2410** family is a presence-sensing candidate. Presence remaining in a room is insufficient by itself to establish that a person fell. Verify the exact module’s mounting geometry, height or motion outputs, update rate and interface before choosing a classifier. [Hi-Link radar module documentation](https://hlktech.net/index.php?cate=cate-63fdaeb91b37b&id=download-center&pageid=1)

Compare both stand sensors in the same rooms, including occluded falls, sitting on the floor, multiple occupants, pets and interrupted BLE. Measure detection delay, missed falls and false alarms per occupied day across light levels. Include installation cost, power, sensing beyond the intended area and caregiver acceptance in the comparison.

## Evidence needed before deployment

- **Establish baselines.** Replay labeled IMU activities and falls through the exact sampling and windowing pipeline. SisFall provides a wearable baseline but uses a waist-mounted device and mostly simulated falls. UP-Fall supplies synchronized visual and wearable observations from healthy young participants. Neither establishes performance for a senior carrying an arbitrary phone or using a TapCall stand. [SisFall study](https://pmc.ncbi.nlm.nih.gov/articles/PMC5298771/) · [UP-Fall study](https://pmc.ncbi.nlm.nih.gov/articles/PMC6539235/)
- **Collect representative negatives and positives.** Include phone placement and orientation, dropping a phone, abrupt sitting, lying down, mobility aids, slow slides and normal transfers. For stand mode, vary floor visibility, room layout, clothing, illumination and bystanders. Obtain consent and independent event labels. Use supervised simulations and ethically collected, adjudicated real events for validation.
- **Fit and calibrate separately by mode.** Split participants, homes and devices before creating overlapping windows. Learn weights on training data, calibrate scores and select thresholds on held-out validation data, then freeze the pipeline. Report event-level sensitivity, false alarms per monitored day, time to alert, calibration and uncertainty on independent people and homes. Count time with inadequate sensor quality or lost coverage separately.
- **Exercise the complete alert chain.** Measure cancellation success under hearing, language and mobility differences, end-to-end SOS latency, battery use, thermal behavior, missing permissions, offline speech availability and call/SMS failures. Prospective evaluation with the target population is needed before relying on this prototype for clinical use.

## Reproduce the software checks

```sh
flutter analyze --no-pub
flutter test --no-pub
(cd android && ./gradlew :app:compileDebugKotlin)
```

The two demos work without camera or IMU access. Device acceptance testing should also cover real Android sensor timing, camera permission denial, camera orientation and resume, an installed offline voice, a connected stand and an agreed test SOS destination. The synthetic tests exercise software behavior and do not measure fall-detection accuracy in a home.

# Dual-mode fall detection in TapCall

A phone in a pocket moves with its wearer. Its three accelerometer axes register unloading, impact and changes in the direction of gravity. Put the same phone on the Call Stand and those sensors measure the stand. A person can fall across the room while the phone continues to measure one gravity and almost no rotation. TapCall therefore lets the caregiver choose which measurement describes the person.

| Caregiver selection | What the phone observes | Where coverage ends |
| --- | --- | --- |
| Carried Mode | Motion and orientation of the handset | A phone left on a table loses coverage. Dropping the phone can resemble a fall. |
| Call Stand Mode | Changes in a foreground silhouette seen by the front camera | The person must be in view. Occlusion, other people, reflections, poor light and moving the stand can invalidate the silhouette. |

Monitoring starts **off**. Mode selection is manual and independent of Bluetooth pairing. Carried monitoring runs in an Android health foreground service and continues when the activity is paused or the screen locks. Stand Vision releases its camera on pause and collects a fresh window on resume. The hand-set model has no measured clinical sensitivity or specificity.

## Present the two demos

1. Choose a consenting test contact under **Settings → SOS Emergency**. Check the optional SMS setting there. Demo timeout and **Call SOS Now** use the real WhatsApp/SMS path. A missing contact produces TapCall’s usual setup message.
2. Open **Settings → Fall Detection**. Leave live monitoring off for a desk demo. Balanced sensitivity and a 30-second countdown are the defaults.
3. Tap **Simulate Carried Fall (IMU)**. A synthetic sequence turns the gravity vector, unloads the handset to 0.18 g, peaks at 3.8 g, then settles on its side. The classifier scores the samples, and the full-screen countdown shows the mode and score. Tap **I'm OK — Cancel**, or press Contact button 1 on a connected stand. Listen for reassurance and check the canceled demo entry.
4. Tap **Simulate Stand Vision Fall (CV)**. A synthetic upright silhouette moves lower in the frame, flattens and stays there. Let the countdown expire to exercise auto-SOS, or use the red button to exercise immediate SOS. The history records the request as `sos_triggered`. Call connection and SMS delivery depend on TapCall’s existing contact, permission and service configuration.
5. Return to the sub-page to inspect the feature summary and clear the local history. Either demo can run again immediately. Synthetic inputs go through the same feature extraction, weights and sensitivity threshold as live input.

TapCall speaks the prompt and cancellation message through its existing offline TTS engine, with English, Traditional Chinese and Simplified Chinese text selected for the installed voice. These alerts request speech even when routine spoken feedback is muted. An optional **Say “I'm OK” to cancel** setting requests microphone access in advance. On Android 12+ with a supported on-device recognition service and language installed, the app listens for one utterance after the prompt. Say “I'm OK” or “我沒事 / 我没事” in the app language. Only a matching final transcription cancels. Recognition ends on resolution or activity pause. Physical and on-screen cancellation work independently of speech availability.

## From live signals to a model score

**Carried.** A dedicated sensor thread requests 20,000 µs accelerometer updates. A wake-up accelerometer can batch up to 500 ms. A non-wake-up accelerometer uses immediate delivery and a partial wake lock while armed. The service converts m/s² to g using 9.80665 and interpolates event timestamps to a regular 50 Hz grid. A gap over 250 ms discards the window. A quiet ongoing notification offers Stop.

Every full 150-sample window uses the earliest peak in indices 25–100. The eight inputs are unloading over the preceding 25 intervals, peak magnitude, mean squared magnitude deviation from 1 g around impact (±5 samples), maximum magnitude step over that interval, angle between the first 25 and final 40 mean vectors, final three-axis variance, initial magnitude energy and absolute change projected on the initial gravity direction. The gate requires ≥2 g with unloading ≥0.22 or tilt ≥35°, or ≥1.55 g with tilt ≥50° and final variance ≤0.08 g². Kotlin and Dart hold the same versioned scaler and 8 → 8 ReLU → 1 sigmoid parameters. For a trained model, copy the scaler mean and scale, transpose the first dense kernel to hidden-by-input order and flatten the output kernel.

### Physical Android handset field check

1. In Fall Detection choose Carried and enable Shadow mode. The target handset reports a non-wake-up acc_bma510 with a 100-event FIFO. Its 200 Hz hardware maximum exceeds the requested 50 Hz. The gyroscope is optional.
2. Grant notifications, full-screen lock alerts and the battery optimization exemption using the readiness card. Where available, enable **Settings → Apps → Permissions → Background autostart** and select **No restrictions** in the app’s battery settings. Menu labels vary by release. [Background autostart](https://www.mi.com/global/support/faq/details/KA-497677/) · [App battery restrictions](https://www.mi.com/global/support/faq/details/KA-538010/)
3. Arm monitoring and note the sample and gap counters. Lock the screen for one minute, then compare counts. Expect roughly 3,000 new samples with few gaps and an active wake lock on this handset. Shadow detections appear in local history when the app resumes.
4. With a consenting test contact, disable Shadow mode and verify lock-screen delivery, both notification actions and cancellation before the deadline. Confirm the ongoing notification’s Stop action releases the wake lock. Full-screen delivery depends on system permission and channel settings. If the activity cannot appear, the pending alert is recovered when the app resumes.

**Vision.** Place the phone on a stationary stand with a clear view of the floor and the person’s full body. Select vision, enable monitoring and grant camera permission. Start with an **empty, well-lit scene** for the background reference. Repeat this setup on resume or toggle monitoring after repositioning the stand. A Camera2 YUV image reader samples a 32 × 24 grid from the luminance plane at roughly 10 Hz. The first grid initializes an in-memory background. Cells differing by more than 28 luminance units describe the foreground. Other cells update the background slowly. The adapter accounts for display and front sensor rotation when computing vertical position and box dimensions.

Flutter receives only vertical centroid, box aspect ratio, quality and a monotonic timestamp. Quality depends on scene brightness, foreground size and how densely it fills its bounding box. A moving shadow or piece of furniture can qualify as foreground. There is no person identity, skeleton or multi-person tracking. Sixteen consecutive measurements are required. A quality below 0.45 or an inter-frame gap above 350 ms invalidates the window.

Stand Vision retains its five-input classifier. Its inputs describe downward speed, flattening, dwell, stability and foreground quality.

## Alert policy

| Sensitivity | Score that starts the countdown |
| --- | --- |
| Low | ≥ 90% |
| Balanced | ≥ 80% |
| High | ≥ 65% |

An active alert consumes Contact button 1 and admits only one outcome, including when a touch and a timeout arrive together. Live detections have a 60-second cooldown measured from threshold crossing. The caregiver can choose 15, 30 or 45 seconds to allow cancellation before escalation. If the activity loses foreground during a countdown, a timed-out alert requests SOS when TapCall resumes. Carried monitoring persists configuration, event ID, features and the elapsed-realtime deadline in native preferences. Shadow mode stores detections silently. A non-shadow detection posts an alarm notification with cancel and immediate SOS actions. Flutter resolves the event ID before escalation.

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
(cd android && ./gradlew :app:testDebugUnitTest)
```

The two demos work without camera or IMU access. Device acceptance testing should also cover real Android sensor timing, camera permission denial, camera orientation and resume, an installed offline voice, a connected stand and an agreed test SOS destination. The synthetic tests exercise software behavior and do not measure fall-detection accuracy in a home.

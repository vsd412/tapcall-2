# TapCall System Mechanism & Architecture Guide

**16 December 2026**   /   Android, Call Stand and desktop demonstrations

TapCall lets an older adult reach a saved contact in one tap. It can also prompt the user to check in, record medication responses and start a cancelable countdown after a possible fall. A caregiver configures these features on the phone. A separate family messaging mode connects two phones.

### Contents

- [Introduction & Two-Layer Architecture](#introduction--two-layer-architecture)
- [1. One-Tap Video Calling Mechanism](#1-one-tap-video-calling-mechanism)
- [2. SOS Emergency Mechanism (Parallel Non-Blocking Pipeline)](#2-sos-emergency-mechanism-parallel-non-blocking-pipeline)
- [3. Fall detection on the phone and edge camera](#3-fall-detection-on-the-phone-and-edge-camera)
- [3.7 Motion Replay and USB Live](#37-motion-replay-and-usb-live)
- [3.8 Edge camera fall detection](#38-edge-camera-fall-detection)
- [3.9 Vision replay results](#39-vision-replay-results)
- [3.10 Camera alerts and optional video sharing](#310-camera-alerts-and-optional-video-sharing)
- [4. Voice assistant and optional LLM](#4-voice-assistant-and-optional-llm)
- [5. Medication, check-ins and daily briefings](#5-medication-check-ins-and-daily-briefings)
- [6. Family messages and receipts](#6-family-messages-and-receipts)
- [7. Key engineering takeaways](#7-key-engineering-takeaways)
- [References](#references)

### What each demonstration shows

| Demonstration | Evidence on screen |
| --- | --- |
| Phone motion | An accelerometer trace, eight input features and the decision for a moving window. |
| Camera replay | A tracked skeleton, a temporal score when available and the evidence for an event. |
| Family messages | A message arriving on the senior phone and a separate acknowledgment by the user. |

### For a live demonstration

Use the [phone presenter guide](./TapCall-Phone-Fall-Guide.pdf) for motion clips 01, 06 and 07. Use the [vision presenter guide](./TapCall-Vision-Fall-Guide.pdf) for fall 03, daily 33 and fall 18. Both guides include diagrams, sample readings and questions to rehearse.

> **Demonstration boundary**
> Both fall detectors are experimental. Use recorded clips and silent test for demonstrations. A live alert can call a real contact or send messages. Never ask a visitor to perform a fall.

## Introduction & Two-Layer Architecture

**TapCall** opens on page 1 with three large action tiles per regular page. Each tile starts a saved contact call or a utility such as SOS, time, weather, combined time and weather, or the voice assistant. The separate medication list sits to the left on page 0. A scheduled safety check-in appears as a prompt, leaving regular tiles available.

### How the Android app divides the work

**Flutter and Dart** draw the interface, manage caregiver settings, match local voice commands and coordinate requests. The home screen waits for asynchronous results without blocking other work. For example, the SOS call starts while the phone looks for a location.

**Native Kotlin services** query contact actions, start calls, sample the accelerometer, request location, handle messaging and use Android speech services. The Android package is `com.tapcall`. Flutter calls native code over a `MethodChannel`. Event streams carry updates back to the interface.

![Figure 1. The phone coordinates local services, optional hardware and network requests.](./mechanism_assets/path_overview.png)

### Where detection runs

The carried monitor runs in an Android foreground service. The optional **edge AI camera** runs its own detector and reports events through the Call Stand. The two detectors can operate independently. TapCall does not combine their scores. The desktop replay tools help explain and test the decisions.

**Trust boundaries.** A contact shortcut passes the intended recipient to the calling app. Weather queries, optional language generation, family messages and carrier messages use different services. Pairing a caregiver for text messages does not grant access to the camera or its recordings.

**Implementation**   [Home controller](../lib/home.dart), [native activity](../android/app/src/main/kotlin/com/tapcall/MainActivity.kt) and [fall monitor](../lib/fall_monitor.dart).

## 1. One-Tap Video Calling Mechanism

A tap on a saved contact starts a video call through the installed calling app. Android supplies a contact shortcut when available. The calling app controls the final connection, and some devices require a permission or confirmation step.

### 1.1 From a saved number to a video shortcut

**Normalize the number.** TapCall strips common formatting characters. An eight-digit local number defaults to the Hong Kong country code 852. The app keeps the selected contact's number and expected display name together for verification.

**Find the action.** With contacts permission, the native activity queries Android's `ContactsContract` for matching phone rows and video MIME types. It checks the associated contact, reads the display name and considers the supported personal and business variants of the calling app.

**Open the shortcut.** With the required permissions, Android launches `ACTION_VIEW` on the matching content URI with a temporary read grant. A launch session records the intended recipient and package. A roughly 2.3-second cover reduces transition flashes and repeat taps.

![Figure 2. A dialog and an unexpected return lead to different checks.](./mechanism_assets/path_call.png)

### 1.2 Optional one-tap confirmation

Launching the shortcut works independently of the optional accessibility service. When enabled, the service has a **4.5-second, single-use window**. It checks the target package, explicit video wording, a matching recipient, a visible cancel action and exactly one enabled video confirmation button.

English, Traditional Chinese and Simplified Chinese prompts are supported. Conflicting numbers, an active call or a chat screen disqualify the external dialog. The service clears authorization before clicking. Without a verified match the user retains control.

**Implementation**   [Contacts](../lib/contacts.dart), [provider interface](../lib/calling.dart) and [launch state](../android/app/src/main/kotlin/com/tapcall/CallLaunchSession.kt).

### 1.3 Early return and recovery

**Missing shortcut.** If the provider reports that no suitable row is available, the user may be offered a manual chat option. Permission issues have their own recovery path. Neither situation proves that a call connected.

**Early return.** Some shortcuts close immediately after launch. The app considers a retry only after it lost focus and returned within **1.8 seconds** without seeing a dialog or call. It checks again after **350 ms** and cancels recovery if focus or the evidence changes. This path does not open a new manual chat prompt.

**Verified retry.** With the optional service enabled, the app opens the same recipient's conversation in the same package. Within **6.5 seconds** it checks for the composer, the correct header and a unique toolbar video button. It rejects conflicting numbers. An in-chat video prompt gets a separate 4.5-second confirmation window. Two verified bounces within ten minutes can select this route for ten minutes after the latest bounce.

**After hang-up.** The service checks that the active call screen has gone and communication audio has returned to normal. It checks immediately, observes audio mode changes on Android 12 or later and keeps a 100 ms fallback poll for up to 50 checks. App updates and device restrictions can affect return behavior.

### 1.4 Physical Call Stand controls

The Call Stand microcontroller sends button codes over Bluetooth Low Energy (BLE). A manual connection shows progress. Background reconnect attempts stay quiet.

| Control | Slot | Behavior |
| --- | --- | --- |
| Contact keys | 1 to 3 | Activate the matching tile on the current regular page. |
| Previous and next | 254 / 255 | Move between pages, including the medication list. |
| Answer | 251 | Request an incoming call action with the GPIO 41 button. |
| Reject or end | 252 | Decline a ringing call or end an active call with the GPIO 40 button. |
| SOS | 253 | Request SOS on a regular home page or expedite an active fall countdown. |

**Incoming calls.** With Notification Access, the service looks for supported call notifications, verifies the action owner and dispatches the appropriate answer or decline action. In a foreground call, the end key can use the visible hang-up control or a supported ongoing-call notification action.

**Page 0.** Only navigation keys operate the medication list. A safety prompt has its own controls. Passive infrared (PIR) wake and activity handling remain paused.

**Implementation**   [Call services](../android/app/src/main/kotlin/com/tapcall/CallServices.kt), [button handling](../lib/home.dart) and [wiring guide](../firmware/WIRING.md).

## 2. SOS Emergency Mechanism (Parallel Non-Blocking Pipeline)

> **The call does not wait for a location fix**
> TapCall attempts to reach the saved SOS contact. The contact must be configured in advance. TapCall does not automatically dispatch public emergency services.

A home SOS action, a confirmed voice request or an uncanceled fall countdown can start the same phone workflow. If no saved contact matches the configured SOS number, the phone logs an attempt and asks for a contact. It has no destination for the call or text.

![Figure 3. The call, optional SMS and history entry can progress independently.](./mechanism_assets/path_sos.png)

### 2.1 Three tasks run in parallel

**Call.** The phone immediately starts the video shortcut flow described in Section 1. A successful handoff means Android opened the target. The recipient may still be unavailable.

**Location and SMS.** If enabled, location lookup first checks for a cached fix up to five minutes old. Depending on permissions and device support, Android can use fused, satellite and network providers. Native lookup has a 2.5-second timeout. Flutter stops waiting after three seconds. A timely fix adds coordinates, a map link and a cached-location indication when applicable. Without a fix the text can still be submitted.

When SMS is enabled and the message is nonempty, the phone uses the system SMS service with the required permission and an active SIM. Longer messages may be split. A submission result alone cannot prove receipt.

**History.** The phone records the timestamp immediately, then attaches coordinates if they arrive. Caregivers can choose 7, 30 or 90 days, or keep the history indefinitely. The default is 30 days.

### 2.2 What changes for a camera event?

Only a matching camera event with explicit video authorization can add a clip. A regular SOS or a phone motion event does not request the most recent camera file. The phone handles optional video MMS separately from ordinary SMS. See Section 3.10 for the transfer and cancellation rules.

**Implementation**   [SOS location](../android/app/src/main/kotlin/com/tapcall/SosLocation.kt), [SMS](../android/app/src/main/kotlin/com/tapcall/SosSms.kt) and [history](../lib/sos_history.dart).

## 3. Fall detection on the phone and edge camera

A phone in a pocket measures its own motion. A sudden pickup, a jump or dropping the phone onto a sofa can produce a strong impact. A person who falls while the phone is on a desk may leave no signal at all. These two cases explain why TapCall also offers a room camera.

![Smartphone-based Fall Detection Overview (Guo & Nakayama, 2025, Fig. 1)](./mechanism_assets/fig_guo2025_overview.png)

### 3.1 Hardware and 50 Hz background sampling

A three-axis accelerometer measures acceleration including gravity along the phone's x, y and z axes. The combined magnitude of a stationary phone is close to 1 g. The carried monitor only requires this sensor. The classifier has no gyroscope inputs.

**Screen off.** A native Android foreground service uses a dedicated sensor thread. It requests samples every 20,000 microseconds. When a hardware wake-up accelerometer is available, the service allows batched delivery. With a non-wake-up accelerometer, it holds a scoped partial wake lock during monitoring to reduce data loss when the screen sleeps.

**Timestamp handling.** The service converts m/s² to g by dividing by 9.80665. It ignores duplicate and backward timestamps. Linear interpolation places samples on a 20 ms grid. If the gap exceeds 250 ms, the service clears its history and starts again. Interpolation cannot reconstruct an impact the sensor missed.

**Sliding window.** The first decision uses all 150 samples, spanning time 0 to 2.98 seconds. At 3.00 seconds the next window uses samples 2 through 151. Adjacent windows share 149 readings. One impact can therefore appear in many windows.

> **Screen-off limits**
> Wake locks cost battery. Device power policies can interrupt monitoring. Android may also restrict launching a third-party call from a locked screen. Verify the specific device in silent mode before relying on its behavior.

**Implementation**   [Native foreground service](../android/app/src/main/kotlin/com/tapcall/FallMonitorService.kt) and [classifier](../android/app/src/main/kotlin/com/tapcall/FallClassifier.kt).

### 3.2 From motion to eight features

A staged fall can include four recognizable phases. The phone's placement, the direction of travel and contact with furniture can change or hide individual phases.

**Before the fall.** Standing, walking and turning usually produce a signal near gravity with some variation.

**Unloading.** During descent, the measured acceleration magnitude can briefly dip below 1 g.

**Impact.** Abrupt deceleration produces a peak. A slow slide may have no strong impact.

**After impact.** The phone may settle at a new angle. Continued motion, bouncing and being picked up can complicate the decision.

![Fall Phases and 3-Axis Accelerometer Waveform (Yu et al., 2021, Fig. 4)](./mechanism_assets/fig_kfall2021_phases.png)

![Real-World FARSEEING Fall Acceleration Trace (Guo & Nakayama, 2025, Fig. 16)](./mechanism_assets/fig_guo2025_farseeing_wave.png)

The two research figures illustrate different recording conditions. The actual phone inputs are computed from the current 150-sample window.

#### What one window contains

The Kotlin classifier searches indices 25 through 100 for the largest magnitude, at index **p**. Indices start at zero. It takes the mean acceleration vector **a** from samples 0 through 24 and **b** from 110 through 149. The impact interval covers p minus 5 through p plus 5 inclusive.

| Feature | Calculation in FallClassifier.kt | What it measures |
| --- | --- | --- |
| f0   unloading | clip(1 − min magnitude over p−25 to p, 0, 1) | Depth of the dip before impact. |
| f1   peakG | Magnitude at p, in g. | Strongest shock in the search interval. |
| f2   impactEnergy | Mean of (magnitude − 1)² over the 11 impact samples. | Disturbance around the peak. |
| f3   maxJerk | Largest absolute change in magnitude from the preceding sample across the impact interval. | Sharpest single step in g, without division by time. |
| f4   tiltDeg | Angle in degrees between vectors a and b. | Phone rotation across the window. |
| f5   postStillness | Average squared distance of the final 40 three-axis samples from b. | Residual motion. Smaller values indicate less movement. |
| f6   preEnergy | Mean of (magnitude − 1)² over the first 25 samples. | Movement at the start of the window. |
| f7   verticalDelta | Absolute difference between the projection of b on the direction of a and the length of a. | Change along the original gravity direction. |

#### Worked example from the phone replay

At the highest-scoring window in clip 01, the impact reaches 2.349 g and the tilt is about 94.6 degrees. The unloading depth is 0.758 g and the final variance is 0.015 g². These values meet the first candidate condition in Section 3.3.

**Standardization.** Each feature uses its own training mean and standard deviation. For tilt, (94.59 − 36.83) / 42.17 gives about 1.37. This lets the network combine angles, acceleration and energy readings on comparable scales.

**What gets lost.** The eight numbers compress 450 raw axis readings. Two windows with similar summaries can differ in the order of changes around the peak. The USB demonstration examines this sequence in an additional check described in Section 3.7.

**Implementation**   [Feature calculation](../android/app/src/main/kotlin/com/tapcall/FallClassifier.kt) and [Dart comparison](../lib/fall_detection.dart).

### 3.3 Two-stage phone detector

#### Stage 1. Candidate selection

In neural mode, a window must pass at least one of the following conditions. Otherwise the classifier returns zero. The first condition allows strong impacts with either unloading or rotation. The second accepts some softer impacts with a large tilt and little residual motion.

```text
Higher-impact path
    peakG >= 2.0  AND  (unloading >= 0.22  OR  tiltDeg >= 35 deg)

Lower-impact path
    peakG >= 1.55 AND  tiltDeg >= 50 deg   AND postStillness <= 0.08
```

#### Stage 2. Compact multi-layer perceptron

Each hidden unit takes the weighted sum of all eight standardized inputs, adds a learned bias and applies ReLU, which sets negative values to zero. The output layer combines eight activations with another set of weights and a bias. A sigmoid maps the result to a score between zero and one.

![Figure 4. The carried phone uses eight features, eight hidden units and one output score.](./mechanism_assets/fig_tapcall_mlp.png)

**Parameter count.** The input layer contributes 8 × 8 weights and 8 biases. The output uses 8 weights and 1 bias. That gives 81 learned parameters, or 648 bytes of double-precision values. Including the 16 normalization constants brings the numeric payload to 776 bytes, excluding runtime objects.

**Reading the output.** Clip 01 reaches 0.9738 at 4.66 seconds. That is a score for one window. It does not establish a 97.38% chance of a real fall. The same network runs directly in Kotlin with a Dart implementation for comparison.

#### From a score to a phone alert

A caregiver selects high sensitivity (0.65), balanced (0.80, the default) or low sensitivity (0.90). A lower threshold admits more events. The carried service also checks the pending state and a 60-second cooldown before opening a new event.

![Figure 5. Both phone detectors use the same sensor window and alert policy.](./mechanism_assets/path_phone.png)

**Silent test.** The phone records a local event and keeps monitoring. The history retains 30 days. A matching desktop demo can synchronize this preference with a debug phone. Check the current value after disconnecting.

**Active monitoring.** The phone offers a countdown of 15, 30 or 45 seconds. The user can cancel, optionally say “I'm OK” when voice cancellation is enabled, or request immediate help. An expired countdown starts the configured SOS flow.

![Research example of a two-stage smartphone detector from Harari et al. (2021), Fig. 1.](./mechanism_assets/fig_harari2021_hybrid.png)

The research diagram illustrates an earlier two-stage approach. Figure 5 above describes the implementation used by TapCall.

### 3.4 Why use a small model on the phone?

The carried detector evaluates overlapping windows throughout the day. A small feature model keeps inference work bounded. The cost of sensor acquisition, keeping the processor awake and displaying alerts still needs to be measured on each device.

**Model capacity.** Santos et al. (2019) compared convolutional architectures and described overfitting with additional layers in some small datasets. A larger network may need more examples to learn motion patterns that generalize across people.

![Deep CNN-3B3Conv Architecture Contrast (Santos et al., 2019, Fig. 4)](./mechanism_assets/fig_santos2019_cnn.png)

**Computation.** Guo and Nakayama (2025) compared feature-based models with convolutional and recurrent alternatives. Their timing table describes their own experiment. TapCall handset latency requires a separate measurement.

![Computational Complexity Comparison on Mobile-Relevant Models (Guo & Nakayama, 2025, Table 10)](./mechanism_assets/fig_guo2025_compute_table.png)

**Battery and data.** Harari et al. (2021) discuss the small number of recorded falls and the cost of continuous computation. TapCall keeps its classifier local and treats delivery, energy use and missed events as separate engineering questions.

### 3.5 Training data and the original window benchmark

The [training notebook](../tools/fall_detection_colab.ipynb) compares models on **18,542 windows that passed the candidate gate**. The 67 groups comprise 57 participant groups and 10 synthetic groups. Activities of daily living (ADLs) provide examples of ordinary movement.

| Source | Windows | Fall | Non-fall | Context |
| --- | ---: | ---: | ---: | --- |
| SisFall | 16,379 | 5,373 | 11,006 | 38 subjects, including 15 older adults contributing daily activities |
| UMAFall | 1,863 | 597 | 1,266 | 19 subjects with a pocket phone |
| Synthetic drops | 300 | 0 | 300 | 10 groups of floor and bed impacts |
| **Total** | **18,542** | **5,970** | **12,572** | **67 groups** |

**Why include phone drops?** The device can hit the floor while the person remains standing. Synthetic drops give the classifier examples of that distinction. The ten groups share one generator.

**Development split.** Keeping a person's overlapping windows together reduces leakage. The original comparison used 11,593 training windows in 42 groups, 3,803 validation windows in 11 groups and 3,146 test windows in 14 groups. The test subset included 957 positive and 2,189 negative windows.

**What counts as a candidate?** The training pipeline samples positive windows near a peak and spaces negative windows a second apart. The phone evaluates a rolling window every 20 ms once enough data is available. A single impact can therefore appear in many more windows on the live phone.

#### Candidate windows at a 0.50 cutoff

| Model | ROC-AUC | Accuracy | Precision | Recall | F1 | Specificity |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Logistic regression | 0.9961 | 96.0% | 89.5% | 98.5% | 93.8% | 94.9% |
| **Phone MLP** | **0.9985** | **98.2%** | **96.5%** | **97.7%** | **97.1%** | **98.4%** |
| Tiny 1D-CNN | 0.9999 | 99.0% | 97.2% | 99.8% | 98.5% | 98.7% |

> **How to report these numbers**
> The comparison excludes windows rejected before scoring. Export refitted the scaler across the data and regrouped participants, so the original test split lost independence. The final phone defaults to 0.80. A 98.2% window accuracy cannot establish how many real falls a phone will detect.

The [baseline audit](../tools/phone_fall/BASELINE.md) also records a difference in export precision. The available artifacts do not establish an exact match between a particular notebook run and the deployed weights. For current recording-level comparisons, use Section 3.7.

### 3.6 Neural network and threshold-only modes

Under Fall Detection, the caregiver can compare the neural network with **Phone Threshold Only (No NN)** on the same phone. When `useNeural` is false, the classifier skips the neural candidate gate and calculates a weighted score from impact, unloading and tilt.

```text
If peakG < 1.8 g:
    score = clip((peakG - 1.0) / 1.6, 0, 0.35)

Otherwise:
    impactTerm = clip((peakG - 1.8) / 1.8, 0, 1)
    unloadTerm = clip(unloading / 0.45,    0, 1)
    tiltTerm   = clip(tiltDeg / 60.0,      0, 1)
    score      = 0.50 * impactTerm + 0.25 * unloadTerm + 0.25 * tiltTerm
```

**Worked comparison.** An impact of 2.7 g, unloading of 0.45 g and tilt of 60 degrees give a score of 0.75. That crosses 0.65 and stays below 0.80. A different level of motion after the impact would leave this score unchanged. The neural model can use that motion as an additional input.

#### What the training comparison tested

The notebook also evaluated a convolutional model on three channels of 150 raw samples. Three 1D convolution stages use 16, 32 and 32 channels with kernel sizes of 7, 5 and 3. The network uses batch normalization, ReLU, pooling, dropout and one final output.

![Training comparison. TinyFallCNN processes raw acceleration with 6,241 trainable parameters.](./mechanism_assets/fig_tapcall_1dcnn.png)

The historical window comparison found a difference of 0.8 percentage points in accuracy between this model and the 81-parameter phone network. TapCall ships the compact feature model. The camera uses a different convolutional network to locate body landmarks.

**Implementation**   [Both phone classifiers](../android/app/src/main/kotlin/com/tapcall/FallClassifier.kt) and [training comparison](../tools/fall_detection_colab.ipynb).

#### What published studies can and cannot tell us

**Controlled tests.** In Yu et al. (2021), a threshold method produced 84 false positives among 507 daily activities. The support vector machine produced 26 and the convolutional recurrent model produced five. These are comparisons on the authors' datasets with their own decision rules.

![Benchmark: Threshold vs SVM vs ConvLSTM on KFall and FARSEEING (Yu et al., 2021, Tables 3 & 4)](./mechanism_assets/fig_kfall2021_benchmark.png)

**Daily use.** Harari et al. (2021) report 27 detections among 37 real falls over 2,070 recording days. The reported sensitivity was 73.0% and precision was 37.5%. A rare event can produce low precision even when most daily activities pass without a warning.

![Prospective Real-Life Fall Detection Performance Across Studies (Harari et al., 2021, Fig. 5)](./mechanism_assets/fig_harari2021_reallife.png)

> **Limits of the TapCall prototype**
> The classifier has been tested on staged movements and selected examples. A loose pocket, a jump, picking up the phone and dropping it on a soft surface can resemble a fall. A slow slide or an unattended phone can leave little evidence. A lack of alerts does not establish that someone is safe.

### 3.7 Motion Replay and USB Live

**On the phone.** The carried service uses the original classifier and alert policy. In the USB demonstration, the separate Motion Live application calculates a score and applies an extra check called **review C**. The Mac displays the decision and reconstructs the hidden layer for inspection. The offline tour replays selected recordings without a phone.

**Why review the motion twice?** Several actions can produce the same eight summary values. Review C examines changes around the impact for low gravity, rebound, phone handling and turns. It groups repeated signals from one impact. It can reject a pickup even when the network gives it a high score.

#### Three recordings to show

| Clip | Observation | Explanation |
| --- | --- | --- |
| 01   Forward fall | First trigger at 3.92 s. Peak score 0.9738 at 4.66 s. | A decision can occur before the highest-scoring window. |
| 06   Taking a call | Peak score 0.9998. Filtered by the demo. | The check detects phone handling from motion alone. It does not read the call state. |
| 07   Backward fall | Peak score about 0.69. | Missed at 0.80. A 0.65 cutoff admits it at the cost of admitting more everyday motion. |

#### Recordings with at least one trigger at 0.80

| Public dataset and activity | Raw network | USB demo with review C |
| --- | ---: | ---: |
| UMAFall daily activities | 38 / 538 | 16 / 538 |
| UMAFall staged falls | 203 / 208 | 203 / 208 |
| IPqM daily activities | 13 / 496 | 1 / 496 |
| IPqM staged falls | 329 / 339 | 329 / 339 |

Review delayed 11 detections by up to 1.32 seconds. Five UMAFall and ten IPqM staged falls remained undetected. The UMAFall source overlaps training and development. Each denominator counts recordings. The recordings do not represent continuous monitoring time.

> **Check silent test before a demonstration**
> A matching TapCall debug build can accept the silent-test setting over USB. Wait for phone sync and check the phone after disconnection. The last setting can persist. A filtered demo event can still appear in TapCall's own silent log.

**Further reading**   [Motion Replay setup](../tools/phone_fall/README.md), [USB evaluation](../tools/phone_fall/LIVE.md), [review logic](../tools/phone_fall/Review.kt) and [presenter guide](./TapCall-Phone-Fall-Guide.pdf).

### 3.8 Edge camera fall detection

The optional camera monitors movement in its field of view. It can observe someone who leaves the phone on a table. The carried detector can work outside that field of view. Each detector makes its own decision.

#### From pixels to a tracked person

A pretrained 2D pose network processes a 640 × 480 RGB frame scaled and padded to 320 × 320. The camera accelerator runs the network locally. Each person has 17 possible landmarks with positions and confidence values. The tracker estimates a torso center and uses standing height in the image as a reference. The estimated distance is relative to the projected body height in the image.

![The pose CNN supplies landmarks to the original rule-based camera detector.](./mechanism_assets/fig_tapcall_vision_cnn.png)

**Recovering a lost pose.** The wireless script can try a single native 320 × 320 crop near recent motion or the last person. It runs the same pose network, checks that the result is plausible and converts coordinates back to the full frame. A missing skeleton alone cannot confirm a fall.

#### What the temporal network sees

Eight time bins of 150 ms cover 1.2 seconds for one track. Each bin takes the last visible observation. The features are horizontal shift, vertical shift, torso tilt, width-to-height ratio, drop, peak descent speed, time since the observation and visibility. An empty column has zeros including a zero visibility flag. It indicates missing evidence.

**64 inputs → 12 ReLU units → one sigmoid score.** This smaller network has 793 learned parameters, excluding the pose CNN. Training used 47 URFD recordings. Another 23 were reserved for a within-dataset check. The live weights remain fixed. The network requires at least 250 ms of history and a drop of at least 0.14 standing heights. Its 0.80 reference value supplies one possible cue.

**Implementation**   [Pose extraction](../firmware/k230/k230_fall_stand.py), [pose recovery](../firmware/k230/pose_focus.py), [temporal model](../firmware/k230/temporal_pose.py) and [training split](../firmware/k230/URFD.md).

#### How the wireless camera confirms a fall

Walking out of frame, doing a push-up and falling near the edge can all produce a low or missing skeleton. The detector keeps separate evidence for the observed descent and for the scene near the landing.

![Figure 6. The wireless monitor can confirm through any of three paths.](./mechanism_assets/path_vision.png)

**1. Pose rules.** The camera looks for a rapid descent and a collapsed posture. A strong descent of at least 0.36 standing heights with a peak speed of at least 0.80 heights per second can qualify for fast confirmation. This route also requires tilt above 50 degrees, at least 0.70 seconds as a candidate and three stable low centers spanning at least 180 ms. The normal route requires a candidate lasting at least 1.80 seconds and average joint movement at most 0.18 heights per second.

**2. Landing review.** A 32 × 24 grid samples the green channel across the image. The check compares movement over time with persistent changes near the observed landing. It needs a supporting cue, at least 320 ms of observation and evidence that motion is settling. A visible low body can confirm through the BODY path. If the track disappears, the OCCLUDED path applies stricter motion checks and requires evidence of descent or recent low posture.

**3. Relative posture.** A separate check compares the person's current position, height and shape with their earlier upright posture. It looks for sustained flattening or a qualifying loss of tracking together with local changes. The grid cannot reliably assign movement to different people. Multiple tracked people temporarily suspend both image-based reviews.

> **Which checks run where?**
> The base camera script sends pose-rule events. The desktop viewer with local review weights uses pose rules and landing review. The wireless monitor adds relative posture review and on-demand crop recovery. A high neural score alone cannot trigger SOS.

**Implementation**   [Pose rules](../firmware/k230/fall_logic.py), [landing evidence](../firmware/k230/landing_evidence.py), [relative posture](../firmware/k230/relative_review.py) and [combined logic](../firmware/k230/build_focus.py).

### 3.9 Vision replay results

The desktop player analyzes local videos and never sends an alert. Press N for the network, Space to pause and the left or right arrow to step through analyzed frames. The demonstration loop is curated. Library statistics include all indexed recordings.

#### Three clips that explain the decision

| URFD clip | What appears on screen | What the viewer can conclude |
| --- | --- | --- |
| Fall 03 | Score 0.9826 at 6.391 s. | Low posture and landing evidence confirm 442 ms after the annotated landing. The score peaks later. |
| Daily 33 | Score peaks at 0.9844 at 3.943 s. | A higher score than the confirmation frame of fall 03 still yields no confirmation. The longest candidate lasts 408 ms. |
| Fall 18 | Last tracked pose at 1.334 s. Edge cue at 1.534 s. Confirmation at 1.668 s. | A drop of 0.445 standing heights preceded track loss. Motion fell from 70 cells to 12 while changes persisted near the landing. |

#### One outcome per recording

| Desktop configuration | Staged falls detected | Daily clips with a false alarm |
| --- | ---: | ---: |
| Original rules on URFD and GMDCSA24 | 23 / 97 (23.7%) | 1 / 123 (0.8%) |
| Viewer with landing review | 71 / 97 (73.2%) | 1 / 123 (0.8%) |
| Relative review and crop on loss | 80 / 97 (82.5%) | 1 / 123 (0.8%) |
| Same experiment on high-angle CAUCAFall | 16 / 50 (32.0%) | 1 / 50 (2.0%) |

**Counting misses.** Of 97 fall clips, the viewer confirmed 71. Eight had a cue only (8.2%) and 18 had no marker (18.6%). Both groups count toward the 26 misses. Push-ups caused the single daily false alarm in the original collection.

**Timing.** URFD scores exclude premature triggers. The viewer's median delay among detected URFD falls was 417 ms after annotated landing. Other collections use clip labels. Neither phone nor carrier delay enters this measurement.

**On the camera.** A separate test replayed six selected windows. A local crop recovered 30 tracked frames, yet the detector still missed two of four falls. Camera angle, people and surroundings varied between datasets. These development results cannot predict performance in a home.

**Evidence**   [Viewer](../firmware/k230/VIDEO_REVIEW.md), [landing study](../firmware/k230/LANDING.md), [crop and board tests](../firmware/k230/FOCUS.md) and [vision presenter guide](./TapCall-Vision-Fall-Guide.pdf).

### 3.10 Camera alerts and optional video sharing

A camera event and its recording travel separately. The phone can start its countdown without waiting for the clip. The camera can save a clip while the phone is disconnected. A saved file does not prove that an alert arrived.

![Figure 7. The stand forwards event codes. The paired phone retrieves video over local Wi-Fi.](./mechanism_assets/path_wireless.png)

**Event.** In the live wireless script, `FALL:100` means confirmed. The optional `FALL:1` means suspected. These are event codes. The camera sends the code from IO9 to the stand’s GPIO 18 over UART with a shared ground. The stand forwards it over BLE. The screen label STAND indicates serial initialization only. The phone must separately connect to the stand and enable vision detection.

**Recording.** The camera holds a rolling buffer of silent H.264 video in memory at 320 × 240, targeting 15 frames per second. Normally the clip includes about ten seconds before confirmation and ten after. No event means no saved clip. Saved files remain unencrypted on the card after cancellation and require manual cleanup.

**Transfer.** With video sharing authorized, the phone requests a fresh, matching event over the local network. The stand message lacks an event ID. Authentication must finish within four seconds of the corresponding camera event. If authentication times out, the phone skips the attachment. The phone verifies the encrypted transfer before using the video.

**Release.** Sharing defaults to off. Canceling the pending alert stops SOS and the pending video send. After an uncanceled SOS, the phone checks authorization, recipient, stand, event age (up to 90 seconds) and carrier size limits. It may submit a video MMS separately from SMS. Only the camera and senior phone need to share Wi-Fi. Carrier acceptance cannot verify playback.

| Camera entry point | What it does |
| --- | --- |
| Focus demo | Runs local detection with UART alerts disabled. |
| tapcall_wireless_test.py | Runs 40 seconds. Saves a real test clip at a timed trigger with UART off. |
| tapcall_wireless.py | Runs until stopped. Can trigger real calls and messages. Start manually after power-up. |

**Before showing a camera**   Obtain consent. Silent test logs phone events without automatic video transfer. The separate manual SMS and sample MMS test sends real messages and can incur fees. See [pairing and transport](../firmware/k230/PHONE_VIDEO.md) and [recording](../firmware/k230/RECORDING.md).

## 4. Voice assistant and optional LLM

One master switch enables voice commands. An optional LLM submenu adds natural conversation and saved personalities. Turning off the master switch disables both levels. Speech output for other app features has separate controls.

### 4.1 Speech recognition and local actions

Android speech recognition can return up to five candidate transcripts. The user can tap an assistant tile or use configured wake phrases while the app is listening. Fast, balanced and slower settings change how long the recognizer waits during pauses.

The local router handles English, Traditional Chinese and Simplified Chinese. It checks for negation, local SOS phrases and saved contacts before sending an eligible request to an external model. Local intent matching works without an LLM. Speech recognition and fresh weather may still need network services.

![Figure 8. Both interpretation paths return to local action checks.](./mechanism_assets/path_voice.png)

**Calling.** A request for an ordinary call uses the phone dialer path. Explicit video requests use the contact shortcut flow. TapCall must resolve the spoken name to one saved contact. An ambiguous name prompts the user to say the full name. A generated number cannot become the destination.

**SOS.** A recognized request opens a confirmation dialog. Only explicit confirmation starts the voice-initiated SOS. The home SOS tile and fall countdown have separate triggers.

**Speech and captions.** The phone uses system text-to-speech with selected language, voice, pitch and rate. Substantive replies and check-in greetings can show large captions. After speech finishes, captions stay for about two seconds. Short page navigation cues do not need captions.

**Implementation**   [Intent router](../lib/ai_voice.dart), [speech input](../android/app/src/main/kotlin/com/tapcall/VoiceInput.kt) and [speech completion](../android/app/src/main/kotlin/com/tapcall/SpeechCompletion.kt).

### 4.2 What an API request contains

An application programming interface (API) defines how the phone asks another program to generate a reply. For a conversation, the app sends an HTTP request and receives structured data. The device does not need to load the language model into memory.

#### Simplified conversation request

```http
POST /v1/chat/completions HTTP/1.1
Host: assistant.example
Authorization: Bearer <API_KEY>
Content-Type: application/json

{
  "model": "chosen-chat-model",
  "response_format": {"type": "json_object"},
  "max_tokens": 300,
  "messages": [
    {"role": "system", "content": "Return JSON with action and reply."},
    {"role": "user", "content": "What is a relaxing activity for this afternoon?"}
  ]
}
```

The address selects the service. A bearer key authorizes use of a configured account. The system message defines reply format and persona. The user message can include the spoken transcript, up to three alternatives, device time and relevant weather context. Conversation requests ask for a JSON object and set a maximum of 300 output tokens.

#### Example response

```json
{
  "choices": [
    {
      "message": {
        "role": "assistant",
        "content": "{\"action\":\"chat\",\"reply\":\"Try some quiet music.\"}"
      }
    }
  ]
}
```

The app parses the JSON string inside `choices[0].message.content`. Supported actions are `chat`, `call_contact`, `tell_time`, `tell_weather` and `trigger_sos`. A proposed contact action needs a name that the app can verify locally. A proposed SOS still requires user confirmation.

> **What leaves the device**
> The optional LLM endpoint receives request text and context. The voice assistant does not send camera video to that endpoint. The system speech recognition service has its own data handling and connectivity requirements.

### 4.3 Saved profiles and optional LLM feedback

**Settings.** Enable the voice assistant first. To use external generation, accept the privacy notice, enable the LLM and choose a saved profile. A profile can store a name, icon or photo, personality instructions, language, voice settings, endpoint, model name and credentials. An assistant tile can select a particular profile.

**Connection modes.** A cloud connection requires HTTPS and an API key. Private network mode allows supported local hostnames and private IPv4 addresses. A local server may accept a blank key. Use a reachable address on the phone's network. The loopback address points to the phone itself unless a developer has set up forwarding.

**Daily budget.** The default is 30 turns per local calendar day. Zero means unlimited. The app reserves a turn before a generation request. The counter tracks turns. Token counts and charges depend on the provider.

**Feedback for other features.** The LLM feedback setting defaults to on. It takes effect only when both assistant levels, consent and a valid active profile are present. Time and weather tiles can use that personality for a short suggestion. A check-in greeting can also use it when a valid weather reading is available. On failure, missing data or an exhausted limit, the app can speak a local reply.

### 4.4 How the two levels work together

| Decision | Local assistant | With optional LLM |
| --- | --- | --- |
| Simple conversation | Select an editable local phrase. | Generate a reply in the selected persona. |
| Time and weather | Use the phone clock and available readings. | Supply relevant facts and personalize wording. |
| Contact request | Resolve one saved contact and choose ordinary or video calling. | Interpret natural language. The phone still resolves the destination. |
| SOS | Detect local keywords and ask for confirmation. | A model request opens the same local confirmation. |
| Connectivity | Routing and clock stay local. Recognition and weather have their own dependencies. | Cloud requires internet. A private endpoint needs a reachable server. |
| Cost and privacy | No LLM tokens. Preset text stays local. | Requests can leave the phone and incur charges. |

**When the master switch is off**, independent utility tiles and scheduled prompts can still use local speech when their own speech settings allow it.

**Implementation**   [Profiles and limits](../lib/voice_profiles.dart), [local phrases](../lib/warm_reminders.dart) and [check-in briefing](../lib/morning_briefing.dart).

## 5. Medication, check-ins and daily briefings

### 5.1 One tap to record a dose

The medication list occupies page 0, to the left of the first regular page. Each visible card shows the medication name, scheduled time and dose note. The list scrolls independently of the three-tile home pages. Caregivers add and edit reminders in settings.

The app checks due reminders while in the foreground and when it resumes. It handles one eligible prompt at a time, allowing safety dialogs to take priority. A medication reminder is not a guaranteed lock-screen alarm.

| Response | What the phone records | Notification behavior |
| --- | --- | --- |
| Taken | Completes this reminder for the day. | Records the user's response locally. |
| Snooze | Defers by ten minutes. | Makes the reminder eligible again later. |
| Skip | Completes the entry as skipped. | Can notify selected contacts by SMS if live alerts are enabled. |
| No response | A configured missed-dose check can record an unconfirmed entry. | The missed-dose SMS path is simulated locally. |

A tap records a self-report. It cannot verify that a dose was swallowed. The phone stores schedules and history locally and skips invalid entries when it loads saved data.

### 5.2 Check-in prompts and the timeout clock

Caregivers choose daily prompt times and a separate timeout, **24 hours by default**. The timeout runs from activation or the latest genuine confirmation, whichever came later. A prompt or practice response does not reset it. Missed prompt times collapse into one prompt when the app resumes.

The native alarm checks the current deadline and claims a window before attempting a timeout notification. This limits duplicate submissions. Android may delay alarm delivery. Check-in and skip alerts have separate recipient groups and live SMS options. Changing recipients requires a new opt-in. Without live permission the app can simulate the alert.

### 5.3 A greeting after confirmation

A genuine confirmation is saved before the optional spoken greeting. The briefing can use time of day, temperature, humidity and conditions. Weather lookup has a five-second limit here. If unavailable, a time-based greeting still works. Separate time, weather and combined utility tiles use editable phrases. The weather panel normally refreshes every ten minutes while the home screen is active. A local forecast request uses the phone’s location. The default regional feed covers Hong Kong.

**Implementation**   [Medication state](../lib/medications.dart), [check-in clock](../lib/checkin.dart), [recipient controls](../lib/care_alerts.dart) and [native alarm](../android/app/src/main/kotlin/com/tapcall/CareAlarm.kt).

## 6. Family messages and receipts

The same app can show the senior home on one phone and a caregiver view on another. Keep the senior phone in its usual role when it runs reminders and fall monitoring. The family service currently handles messages and receipts. It does not provide a remote dashboard of location, medication or fall history.

### 6.1 Pair two phones

In the preview, connect both phones to the same private Wi-Fi or phone hotspot and open **Family & caregiver mode → Local Wi-Fi**. The senior phone creates a single-use, 12-digit invitation valid for ten minutes. The caregiver enters the code. Both people compare a six-digit verification number and the senior confirms the match. Each phone supports one paired family member at a time.

### 6.2 What a receipt means

Messages can contain up to 500 characters. The senior home shows pending messages in order, with large text and a button for local speech. The user can acknowledge a message without listening. A fall alert can take priority, and in cloud mode an unconfirmed message can return after the app restarts.

| Receipt | Evidence available to the caregiver |
| --- | --- |
| Device sync | The senior device obtained the message. |
| Displayed | The app presented it on screen. |
| Read aloud | Local text-to-speech finished playback. |
| Acknowledged | The senior tapped the confirmation button. |

Only the last action acknowledges the message. None of these receipts establishes comprehension or safety. In cloud mode, offline operations synchronize after reconnection and the service records receipt times. In the service design, messages still unconfirmed after 30 minutes become eligible for a reminder at a subsequent five-minute check.

### 6.3 Deployment and privacy limits

**Local Wi-Fi.** Keep both apps open and return the senior phone to its home screen to display messages. The phones exchange messages and receipts directly over an encrypted connection. The invitation identifies a device on the same private IPv4 network. Session data clears on disconnection, unpairing or app restart. Local mode has no push or overdue alerts.

**Cloud tests.** The separate USB test app uses a service emulator on a computer and forwarded connections. A shortened timeout was used to exercise reminder logic. Cross-network delivery, real push and reliable background notification behavior remain unverified.

**Cloud data.** The service stores message text, receipts, pairing records, device identifiers, language and push information. The messages lack end-to-end encryption. Unpairing revokes future access but can leave cached copies and service history. Family playback uses local speech without an LLM request.

**Separate delivery paths.** Check-in and skip alerts use the configured SMS recipients. A camera clip can go to the authorized SOS number via MMS. Neither path uses the family message queue.

**Implementation**   [Pairing and service setup](../cloud/README.md), [session](../lib/family_session.dart), [caregiver view](../lib/family_panel.dart) and [senior view](../lib/family_popup.dart).

## 7. Key engineering takeaways

**Keep the call independent.** Location, history and optional video have separate completion states. A call can start without a fix or clip. Submission, carrier acceptance and confirmed delivery are distinct outcomes.

**Identify the detector and the unit of measurement.** A phone window, a staged video and a day of household monitoring answer different questions. Report the dataset and denominator with each result. The USB phone review and the desktop camera viewer have different checks from their live counterparts.

**Make uncertainty visible.** The phone can move without its owner. A camera can lose the person behind furniture. Neither score is calibrated to an individual's risk. Testing on new people, rooms and continuous recordings would help quantify misses, delay and false alerts per hour.

**Check the demonstration mode.** Rehearse with local files or UART-disabled detection. Check silent test on the phone, avoid real SOS actions and obtain consent before recording. Keep credentials, private clips and personal contact details out of presentation materials.

### References

1. Guo, P., & Nakayama, M. (2025). A feature engineering method for smartphone-based fall detection. *Sensors*, 25(20), 6500. https://doi.org/10.3390/s25206500
2. Yu, X., Jang, J., & Xiong, S. (2021). A large-scale open motion dataset (KFall) and benchmark algorithms for detecting pre-impact fall of the elderly using wearable inertial sensors. *Frontiers in Aging Neuroscience*, 13, 692865. https://doi.org/10.3389/fnagi.2021.692865
3. Harari, Y., Shawen, N., Mummidisetty, C. K., Albert, M. V., Kording, K. P., & Jayaraman, A. (2021). A smartphone-based online system for fall detection with alert notifications and contextual information of real-life falls. *Journal of NeuroEngineering and Rehabilitation*, 18, 124. https://doi.org/10.1186/s12984-021-00918-z
4. Santos, G. L., Endo, P. T., Monteiro, K. H. de C., Rocha, E. da S., Silva, I., & Lynn, T. (2019). Accelerometer-based human fall detection using convolutional neural networks. *Sensors*, 19(7), 1644. https://doi.org/10.3390/s19071644
5. Sucerquia, A., López, J. D., & Vargas-Bonilla, J. F. (2017). SisFall: A fall and movement dataset. *Sensors*, 17(1), 198. https://doi.org/10.3390/s17010198
6. Casilari, E., Santoyo-Ramón, J. A., & Cano-García, J. M. (2017). UMAFall: A multisensor dataset for the research on automatic fall detection. *Procedia Computer Science*, 110, 32–39. https://doi.org/10.1016/j.procs.2017.06.110

### Evaluation sources and reproduction

Phone recordings and protocols are documented in the [baseline audit](../tools/phone_fall/BASELINE.md) and [USB evaluation](../tools/phone_fall/LIVE.md). The [URFD notes](../firmware/k230/URFD.md), [GMDCSA24 notes](../firmware/k230/VIDEO_REVIEW.md) and [CAUCAFall notes](../firmware/k230/CROSS_SCENE.md) provide attribution, usage conditions and evaluation procedures. The published repository excludes private footage, local caches and trained camera weights.

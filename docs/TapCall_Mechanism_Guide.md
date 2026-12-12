# TapCall System Mechanism & Architecture Guide

> [!NOTE]
> **Overview**
> This technical guide explains **how TapCall works under the hood**. Every diagram, formula, and benchmark below comes directly from the actual TapCall Android/Flutter codebase, Google Colab training experiments, and four peer-reviewed fall-detection papers.

### Contents
- [Introduction & Two-Layer Architecture](#introduction--two-layer-architecture)
- [1. One-Tap Video Calling Mechanism](#1-one-tap-video-calling-mechanism)
- [2. SOS Emergency Mechanism (Parallel Non-Blocking Pipeline)](#2-sos-emergency-mechanism-parallel-non-blocking-pipeline)
- [3. Phone-Based Fall Detection (Neural Network vs. Threshold-Only)](#3-phone-based-fall-detection-neural-network-vs-threshold-only)
- [4. Voice Assistant Mechanism (Local vs. External LLM & What Is an API?)](#4-voice-assistant-mechanism-local-vs-external-llm--what-is-an-api)
- [5. Key Engineering Takeaways](#5-key-engineering-takeaways)
- [References](#references)

---

## Introduction & Two-Layer Architecture

**TapCall** is a senior-friendly Android communication and safety app built around a clean, high-contrast interface with **three large action tiles per Home page**. Each tile represents either a family contact (for one-tap video calling) or a utility action (Time, Weather, SOS, or Voice Assistant).

Behind that simple three-button screen, two software layers divide the work cleanly:

1. **Flutter / Dart UI & Logic Layer (`lib/`):** Draws the big accessible buttons, manages pages and caregiver settings, parses local voice intents, and communicates with external LLM APIs when enabled.
2. **Kotlin Native Android OS & Hardware Layer (`android/.../com/tapcall/two/`):** Talks directly to Android system APIs and phone sensors — querying the Contacts database, launching WhatsApp intents, reading GPS/network location, sending background SMS, sampling the accelerometer at 50 Hz even when the screen is off, and bridging Android's Speech-to-Text (STT) and Text-to-Speech (TTS) engines.

The two layers communicate across an Android **`MethodChannel`** — think of it as a dedicated intercom line between Flutter and Android. Dart sends a command name and arguments (for example, *"find a video-call shortcut for this phone number"*), Kotlin executes the native Android operation, and returns the result asynchronously so the user interface never freezes. Continuous safety tasks like fall monitoring live inside a native Android **Foreground Service** so they keep running even when the Flutter screen is closed or locked.

```mermaid
flowchart TD
    UI["Flutter and Dart Layer: 3-Tile Home UI, Caregiver Settings, and App Logic"]
    Bridge["Android MethodChannel Bridge"]
    Native["Kotlin Native Android OS and Hardware Layer"]

    UI <--> Bridge
    Bridge <--> Native

    Native --> Call["1. One-Tap Video Calling: ContactsContract and WhatsApp Intents"]
    Native --> SOS["2. SOS Emergency: Fused Location and Background SmsManager"]
    Native --> Fall["3. Fall Detection: 50 Hz Accelerometer Foreground Service"]
    Native --> Voice["4. Speech Hardware: Android SpeechRecognizer and Offline TTS"]
    UI --> LLM["Optional External LLM via HTTPS or Private LAN API"]
```

---

## 1. One-Tap Video Calling Mechanism

Normally, making a video call requires unlocking the phone, opening a messaging app, scrolling through a list of chats, checking the right person, and pressing a small camera icon. For older adults with vision, tremor, or memory challenges, any one of those steps can cause confusion.

TapCall compresses that entire workflow into **a single tap** by using an official Android contact-integration mechanism rather than brittle screen automation:

1. **Phone Number Normalization (`lib/contacts.dart`):**
   TapCall strips spaces, parentheses, periods, and hyphens from the saved number. An 8-digit local number defaults to Hong Kong's `852` country code (for example, `9123 4567` is stored internally as `85291234567`) so contact lookups match consistently.
2. **Contacts Database Shortcut Lookup (`MainActivity.kt`):**
   With `READ_CONTACTS` permission, Kotlin queries Android's `ContactsContract` database (`Data.CONTACT_ID IS NOT NULL`, enumerating all exact matching rows in descending `Data._ID` order) for rows belonging to that phone number, while reading the row's Contacts `DISPLAY_NAME`. Apps like WhatsApp publish special **action rows** tagged by MIME type:

    - `vnd.android.cursor.item/vnd.com.whatsapp.video.call` (WhatsApp)
    - `vnd.android.cursor.item/vnd.com.whatsapp.w4b.video.call` (WhatsApp Business)

3. **Direct Android Intent Handoff:**
   When a matching row is found and `CALL_PHONE` permission is granted, Kotlin starts a native **`CallLaunchSession`** state machine (`CallLaunchSession.kt`) and fires an Android `Intent.ACTION_VIEW` pointing to that row's content URI along with `FLAG_GRANT_READ_URI_PERMISSION` (a temporary, scoped pass letting WhatsApp read that contact row). Launching the shortcut requires no Accessibility permission.
4. **Trilingual Auto-Confirm for External Video Dialog (Optional Accessibility, `CallServices.kt`):**
   Recent Android builds of WhatsApp display a confirmation dialog (*"Start video call?"* / *"開始視像通話嗎？"* / *"開始視訊通話嗎？"* / *"开始视频通话吗？"*) when an external app launches a video-call shortcut. When the caregiver enables the optional **One-tap video confirm & return after calls** Accessibility service (`ReturnService`), TapCall arms a strict **4.5-second** single-shot window immediately upon dispatch. It inspects WhatsApp's dialog window and confirms **only** when all checks pass:

    - The window belongs to the targeted WhatsApp package and is neither a chat screen (no message input field) nor an already-active call screen.
    - Explicit video-call confirmation wording appears in **English**, **Traditional Chinese (HK/TW)**, or **Simplified Chinese**, alongside a visible Cancel button and **exactly one** enabled, clickable Video Call confirmation button.
    - The dialog text matches either the normalized target phone number or the contact's expected display name (with word-boundary protection for short names).
    - Pending authorization is cleared atomically **before** performing the single confirmation click, restoring true one-tap dialing without risking stray taps.

5. **Fast-Bounce Detection & Verified In-Chat Fallback (`CallLaunchSession.kt` & `CallServices.kt`):**
   On some OEM Android / WhatsApp combinations, adding a structured display name or reaggregating a contact causes WhatsApp's `CallContactLandingActivity` to exit within ~130–285 ms (even when launched from the phone's own Contacts app). Rather than assuming `startActivity()` succeeded, TapCall's native launch state machine monitors the transition:

    - **Conservative Bounce Detection:** If TapCall returns to the foreground within **1.8 seconds** without observing a confirmation dialog or active call screen, it waits **350 ms** to confirm a stable foreground return (preventing false triggers during normal trampoline flashes or manual cancellations).
    - **Seamless Package-Bound Chat Handoff:** When `ReturnService` is enabled and a genuine fast bounce is confirmed, TapCall automatically opens that exact recipient's conversation in the same WhatsApp package (`whatsapp://send?phone=<digits>` with `https://wa.me/<digits>` fallback) and arms a strict **6.5-second** single-shot chat-video token.
    - **Recipient-Verified Video Tap & In-Chat Confirmation:** `ReturnService` confirms the active window is a chat screen (editable message composer present, no active call), verifies the top title row matches the expected contact name or phone number (rejecting conflicting numbers), locates the **unique** top-toolbar Video Call button across Simplified Chinese, Traditional Chinese, and English (excluding voice-call buttons), atomically clears the token before tapping once, and immediately arms a 4.5-second in-chat confirmation token. Because the recipient was just verified in the chat header, this in-chat confirmation accepts WhatsApp's shorter in-chat dialog (*"开始视频通话吗？"* / *"Start video call?"* with **Call / 通话 / 通話** + **Cancel / 取消**) while still strictly requiring explicit video-call wording and rejecting voice-call dialogs or conflicting numbers.
    - **Adaptive Short-Term Routing:** If a phone number hits two confirmed direct-shortcut bounces within **10 minutes**, TapCall temporarily routes that number directly to the verified chat fallback for **10 minutes** after the latest bounce (while Accessibility is enabled), eliminating the brief bounce flash altogether.

6. **Hiding Transition Flash (`lib/home.dart`):**
   During the brief handoff (and any 350 ms bounce-confirmation fallback), TapCall displays a clean `"Connecting..."` cover overlay (~2.3 seconds) to keep the screen calm and prevent accidental double taps.
7. **Manual Chat Fallback & Fast Post-Call Auto-Return (`CallServices.kt`):**
   If a contact has no published video-call row yet, TapCall offers a clean manual **Open chat** prompt (trying `whatsapp://send?phone=<digits>` first, then `https://wa.me/<digits>`). When the optional Accessibility service is enabled, it watches calls initiated from TapCall and **automatically returns to TapCall when the call ends**. Auto-return never uses a fixed call-duration timer; instead, it waits until WhatsApp leaves the active call screen (hang-up control gone, post-call chat visible) **and** Android releases the communication audio mode (`AudioManager.MODE_NORMAL`). As soon as the post-call screen appears, `ReturnService` checks immediately (`0 ms`), registers Android 12+ (API 31+) `AudioManager.OnModeChangedListener` for instant wake-up the millisecond audio returns to `MODE_NORMAL`, and keeps a lightweight **100 ms** fallback poll (up to 50 checks) so TapCall returns as soon as the system finishes releasing the call.

```mermaid
sequenceDiagram
    participant UI as Flutter Home UI
    participant MC as MethodChannel
    participant MA as MainActivity & LaunchSession
    participant DB as Android ContactsContract
    participant WA as WhatsApp
    participant CS as Optional ReturnService

    UI->>MC: Request video call for contact number and name
    MC->>MA: Enumerate matching video-call shortcut rows
    MA->>DB: Query attached contact rows by number and video MIME type
    DB-->>MA: Shortcut URI and display name or none found

    alt Video shortcut row found and permissions granted
        MA->>WA: Launch ACTION_VIEW with row URI and temporary read grant
        Note over UI,WA: Flutter shows Connecting cover during handoff
        alt WhatsApp stays open and shows external video dialog
            WA-->>CS: Video confirmation dialog (EN / Trad ZH / Simp ZH)
            CS->>CS: Verify recipient, video wording, Cancel, and unique confirm button (4.5s)
            CS->>WA: Clear token and tap Video Call once
        else Fast bounce within 1.8s plus 350ms stable foreground (Accessibility enabled)
            MA->>WA: Open same-package chat (whatsapp://send or wa.me)
            WA-->>CS: Chat screen opens (6.5s single-shot window)
            CS->>CS: Verify composer, header recipient, and unique toolbar Video button
            CS->>WA: Clear token and tap toolbar Video button once
            opt WhatsApp shows in-chat video confirmation dialog
                WA-->>CS: Video prompt with Call / 通话 / 通話 and Cancel (4.5s)
                CS->>WA: Verify video wording, clear token, and tap confirm once
            end
        end
    else Shortcut unavailable
        UI->>UI: Offer clean manual Open chat prompt (whatsapp://send or wa.me)
    end

    opt Optional Return-to-TapCall enabled
        WA-->>CS: Call screen exits
        CS->>CS: Immediate check + API 31+ AudioMode listener + 100ms poll for MODE_NORMAL
        CS->>UI: Bring TapCall back to foreground
    end
```

### Physical Call Stand Answer, Reject, and Hang-Up Control

When paired with the optional **ESP32-S3 Call Stand** over Bluetooth Low Energy (BLE), physical **Accept (`GPIO 41`, slot 251)** and **Reject / End (`GPIO 40`, slot 252)** buttons route through `DeviceTools.kt` using a layered, privacy-scoped Android dispatch chain:

1. **Live Incoming Calls via Official Notification Access (`CallNotificationService`):** Modern Android builds and customized OEM overlays (such as floating island/banner UIs) do not reliably expose incoming call heads-up banners to Accessibility window trees. Instead, when the user enables Android's optional **Notification Access** permission, `CallNotificationService` (`NotificationListenerService`) queries Android's live `NotificationManagerService` at button-press time, filtering strictly to `com.whatsapp` / `com.whatsapp.w4b` notifications tagged `CATEGORY_CALL` (never reading chat messages or other apps). It verifies action ownership (`creatorPackage`), extracts WhatsApp's `CallStyle` or localized answer/decline `PendingIntent`, and dispatches it with Android 14–16 background-activity launch opt-in for Answer.
2. **Active-Call Hang-Up & Fallback (`BoardCallService`):** Once a call is active in the foreground, pressing **End (`GPIO 40`)** triggers the in-call hang-up control via `BoardCallService`, with `CallNotificationService`'s live ongoing-call hang-up `PendingIntent` acting as a clean fallback if on-screen call buttons are auto-hidden.

> **Engineering Note (Contact Storage & Shortcut Resilience):** On some OEM Android systems, storing contacts exclusively under a vendor-cloud account or adding a structured display name that reaggregates the contact can cause WhatsApp's external `CallContactLandingActivity` shortcut to exit immediately — even when launched from the system Contacts app. Storing family contacts under a **Google account** keeps contact sync predictable, and TapCall's built-in fast-bounce detection plus verified in-chat fallback ensures one-tap dialing still succeeds reliably when the shortcut exits early.

---

## 2. SOS Emergency Mechanism (Parallel Non-Blocking Pipeline)

> [!IMPORTANT]
> **Core Safety Engineering Rule: Never block an emergency call waiting for GPS.**
> Indoors or near tall buildings, a phone's GPS receiver can take several seconds to lock onto satellites — or fail altogether. If the app waited for coordinates before dialing, a person in danger would stare at a frozen screen.

When the user activates **SOS**, `lib/home.dart` launches **three parallel tracks** that overlap in time instead of waiting in a single line:

```mermaid
flowchart LR
    Start["SOS Activated"] --> A["Track A (Immediate): Launch WhatsApp video call to SOS contact"]
    Start --> B["Track B (Parallel): Check SMS and Location settings"]
    Start --> C["Track C (Local Log): Create timestamped SOS History entry"]

    B --> Fix["SosLocation.kt: Instant cached fix or live GPS/Network lookup with 2.5s timeout"]
    Fix --> SMS["SosSms.kt: Submit background SMS via SmsManager with text and optional map link"]
    Fix --> Update["Attach coordinates to SOS History entry if fix arrived"]
    C --> Update
```

- **Track A — Immediate Video Call:** TapCall triggers the WhatsApp video call to the caregiver-configured SOS contact right away using the same direct-handoff pipeline from Section 1. (Note: this dials the user's chosen family/caregiver contact, not a public 999/911 emergency dispatcher.)
- **Track B — Bounded Location Lookup & Background SMS:**

    - If location sharing is enabled, `SosLocation.kt` first checks for a fresh cached location (up to **5 minutes / 300 s** old for an instant hit). Otherwise it queries enabled Android location providers (Fused on API 31+, GPS when fine permission is granted, Network when coarse permission is granted) under a **2.5-second native timeout** paired with a **3-second Flutter outer timeout**.
    - If coordinates arrive in time, TapCall appends latitude, longitude (5 decimal places), and a tappable Google Maps link (`https://maps.google.com/?q=...`) to the SOS text. If the timeout expires indoors, the SMS still goes out immediately with the emergency message alone rather than hanging.
    - When SMS is enabled with a configured recipient, active default SIM, and non-empty message (up to 500 characters), `SosSms.kt` submits the SMS directly in the background through Android's `SmsManager` (automatically splitting long messages), so no messaging composer window steals screen focus from the live video call.

- **Track C — Local SOS History (`lib/sos_history.dart` & `lib/sos_log_view.dart`):**
  TapCall immediately records the event timestamp locally and updates that entry with coordinates if Track B acquires a fix. Caregivers can inspect the log and configure automatic pruning retention (**7 days**, **30 days** [default], **90 days**, or **Never**).

---

## 3. Phone-Based Fall Detection (Neural Network vs. Threshold-Only)

Detecting a fall using only a pocketed smartphone is much harder than it looks. A phone does not have eyes — it only feels its own motion. Dropping a phone onto a sofa, sitting down abruptly in a chair, or climbing into a car can all create sharp shock spikes that look surprisingly similar to a person falling.

![Smartphone-based Fall Detection Overview (Guo & Nakayama, 2025, Fig. 1)](./mechanism_assets/fig_guo2025_overview.png)

### 3.1 Hardware Reality & 50 Hz Background Sensor Acquisition

A **three-axis accelerometer** (`Sensor.TYPE_ACCELEROMETER`) measures three-axis acceleration including gravity along the phone's `x`, `y`, and `z` axes. When a phone lies completely still on a desk, Earth's gravity still pulls on it, so the combined magnitude equals **`1 g`** (approximately `9.81 m/s²`).

TapCall's Carried Mode (`FallMonitorService.kt`) was engineered around **two real-world hardware constraints** observed on entry-level Android phones:

1. **No Gyroscope Required (Accelerometer-Only):** Many budget and senior-friendly Android phones omit a hardware gyroscope chip. TapCall therefore runs entirely on the 3-axis accelerometer — never feeding fake zeros into a 6-axis model.
2. **Surviving Screen-Off Sleep (`non-wakeUp` Sensor Trap):**
   When the phone screen locks, Android puts the main CPU into deep sleep to save battery. If the phone's accelerometer is a **`non-wakeUp`** sensor with a small hardware FIFO buffer (for example, 100 samples = only `2.0 seconds` at 50 Hz), Android will **silently overwrite older sensor readings while the CPU sleeps**, even inside a normal Foreground Service!

> [!TIP]
> **How TapCall Solves Locked-Screen Monitoring (`FallMonitorService.kt`)**
> 1. Runs a dedicated native Android `health` Foreground Service with a separate sensor thread requesting samples every **20,000 microseconds (50 Hz)**.
> 2. Probes for a hardware wake-up accelerometer first; when only a `non-wakeUp` sensor exists, it acquires a scoped **`PARTIAL_WAKE_LOCK`** while armed (keeping the CPU awake for sensor reads while the screen stays off, and releasing it immediately when monitoring stops).
> 3. Converts raw `m/s²` to `g` (`÷ 9.80665`) and linearly interpolates irregular hardware timestamps onto an exact **150-sample (3.0-second) 50 Hz grid**. Any timing gap exceeding **250 ms** invalidates that window so corrupted data never triggers a false alarm.

### 3.2 Physics of a Fall & TapCall's 8 Engineered Features

A typical human fall unfolds across four distinct physical stages:

1. **Pre-Fall Activity:** Standing, walking, or turning (~`1 g` baseline with rhythmic walking ripples).
2. **Unloading (Free-Fall Dip):** As the person loses balance and accelerates downward, measured acceleration briefly drops **below `1 g`**.
3. **High-G Impact:** Hitting the ground decelerates the body suddenly, creating a sharp acceleration spike (often `> 2 g` to `5+ g`).
4. **Post-Fall Orientation Change & Stillness:** After landing, the phone typically rests at a new tilt angle relative to gravity and remains noticeably quieter than during normal walking.

Notice how clearly these phases appear in real sensor traces from the KFall (Yu et al., 2021) and real-world FARSEEING (Guo & Nakayama, 2025) studies below:

![Fall Phases and 3-Axis Accelerometer Waveform (Yu et al., 2021, Fig. 4)](./mechanism_assets/fig_kfall2021_phases.png)

![Real-World FARSEEING Fall Acceleration Trace (Guo & Nakayama, 2025, Fig. 16)](./mechanism_assets/fig_guo2025_farseeing_wave.png)

For every full 150-sample (3.0 s) window, `FallClassifier.kt` locates the peak impact sample `p` inside indices `25..100`, uses samples `0..24` (first 0.5 s) as the **before** reference and samples `110..149` (final 0.8 s) as the **after** reference, and extracts **8 engineered numerical features**:

| Feature | Exact Computation in `FallClassifier.kt` | Physical Meaning |
|---|---|---|
| **`f0: unloading`** | `clip(1 − min_mag(p−25..p), 0, 1)` | How strongly acceleration dipped below `1 g` just before impact (free-fall depth). |
| **`f1: peakG`** | `mag[p]` (in `g`) | Peak shock magnitude at the moment of impact. |
| **`f2: impactEnergy`** | Mean of `(mag[i] − 1)²` across `p−5..p+5` | Signal disturbance energy around impact (sustained impact scores higher than a 1-sample glitch). |
| **`f3: maxJerk`** | `max |mag[i] − mag[i−1]|` across `p−5..p+5` | Sharpest single-step jump in acceleration (how abrupt the impact is). |
| **`f4: tiltDeg`** | Angle (degrees) between pre-fall mean vector `a` and post-fall mean vector `b` | How much the phone rotated relative to gravity (standing upright vs. lying down). |
| **`f5: postStillness`** | Mean squared 3-axis variance over final 40 samples (`110..149`) | **Lower = stiller.** Helps separate a person lying still after a fall from continued walking/bouncing. |
| **`f6: preEnergy`** | Mean of `(mag[i] − 1)²` over first 25 samples (`0..24`) | How vigorously the person was moving right before the event. |
| **`f7: verticalDelta`** | `|projection(b onto unit(a)) − norm(a)|` | How much the gravity component along the original upright axis disappeared after impact. |

### 3.3 Two-Stage Hybrid Architecture & Our Neural Network (`v2` MLP: `8 → 8 → 1`)

Following the two-stage smartphone architecture validated by Harari et al. (2021) — where a fast first-stage threshold filters out most ordinary daily motion before running a learned classifier — TapCall splits detection into **Stage 1 (Broad Gate)** and **Stage 2 (Tiny Neural Network)**:

![Two-Stage Hybrid Smartphone Fall Detection Pipeline (Harari et al., 2021, Fig. 1)](./mechanism_assets/fig_harari2021_hybrid.png)

#### Stage 1: Broad Candidate Gate (`FallClassifier.kt`)
Only windows meeting **either** path enter the neural network; all other windows immediately score `0.0`:
```text
Hard-Impact Path:
    peakG >= 2.0  AND  (unloading >= 0.22  OR  tiltDeg >= 35 deg)

Softer-Fall Path (catches slower/cushioned falls):
    peakG >= 1.55 AND  tiltDeg >= 50 deg   AND postStillness <= 0.08
```

#### Stage 2: Compact Multi-Layer Perceptron (`8 → 8 → 1` MLP)
A **Multi-Layer Perceptron (MLP)** is the classic feedforward neural network. Each neuron multiplies its inputs by learned **weights**, adds a learned **bias**, and passes the result through a non-linear activation function so the network can learn complex combinations (for example: *"high impact + large tilt + very low post-fall motion = likely fall; high impact + high post-fall bouncing = likely dropped phone"*).

![Figure 4. Compact 8 -> 8 -> 1 Multi-Layer Perceptron (MLP) deployed on the phone in TapCall v2](./mechanism_assets/fig_tapcall_mlp.png)

- **Total Learnable Parameters:** `(8 × 8 weights + 8 biases) + (8 weights + 1 bias)` = **only 81 floating-point parameters** (`648 bytes` of `Double` weights, or `776 bytes` total including the 16 Z-score mean/std normalization constants!).
- **Zero External ML Runtime Bloat:** Written directly in ~30 lines of pure Kotlin (`FallClassifier.kt`) and mirrored identically in Dart (`lib/fall_detection.dart`) — no multi-megabyte TFLite or PyTorch Mobile library needed.
- **Alert & Safety Policy:** The probability score is checked against caregiver-chosen sensitivity (**High ≥ 65%**, **Balanced ≥ 80%**, **Low ≥ 90%**) with a **60-second cooldown**. In active mode, a cancelable **15 / 30 / 45-second countdown** gives the user time to tap **"I'm OK — Cancel"** (or optionally say *"I'm OK"* if voice cancellation is enabled in settings) before escalating to SOS. **Shadow Mode** logs triggers silently for safe testing.

```mermaid
flowchart TD
    Sensor["50 Hz 3-Axis Accelerometer Service"] --> Grid["Interpolate to 150-Sample 3.0s Grid and Reject Gaps > 250ms"]
    Grid --> Feat["Extract 8 Engineered Features (f0..f7)"]
    Feat --> Mode{"Selected Mode in Settings"}

    Mode -->|"Neural Network v2 MLP"| Gate{"Stage-1 Candidate Gate Passes?"}
    Gate -->|"No"| Zero["Score = 0.0"]
    Gate -->|"Yes"| MLP["Z-Score Standardize then 8 -> 8 ReLU -> 1 Sigmoid"]
    MLP --> Score["Fall Score (0.0 to 1.0)"]

    Mode -->|"Threshold Only No NN"| Rule["Fixed 3-Feature Linear Formula: Impact, Unloading, Tilt"]
    Rule --> Score

    Score --> Policy{"Score >= Sensitivity Threshold and Cooldown Clear?"}
    Policy -->|"No"| Keep["Keep Monitoring"]
    Policy -->|"Yes"| Shadow{"Shadow Mode Enabled?"}
    Shadow -->|"Yes"| Log["Log Silently to Local 30-Day History"]
    Shadow -->|"No"| Count["Launch Full-Screen Cancelable Countdown"]
    Count -->|"User Cancels or Says I'm OK"| Keep
    Count -->|"Countdown Expires"| SOS["Escalate to TapCall SOS Pipeline"]
```

### 3.4 Why Use a Tiny MLP Instead of a Deep CNN or ConvLSTM?

A common design question is: *"Deep learning models like CNNs and LSTMs are widely used — why does TapCall run a compact MLP on the phone instead of a large CNN?"* The four peer-reviewed studies provide three concrete engineering reasons:

1. **Deeper Models Overfit Small Fall Datasets (Santos et al., 2019):**
   Santos et al. built **`CNN-3B3Conv`** (6 convolutional layers + 2 max-pooling layers + 64-32-2 dense layers), assuming inference would be offloaded to an external **fog server (such as a Raspberry Pi)** rather than running continuously on a low-RAM phone. Without data augmentation, accuracy on the small URFD dataset dropped sharply from **99.86% down to 85.71%**. Even more tellingly, on the SmartWatch dataset, a simpler 1-layer **`CNN-1Conv` (99.92%) beat the deeper `CNN-3Conv` (98.43%)**:
   > *"When one increases the model complexity (adding more layers and blocks), overfitting also increases. As in this case, simple models can be more accurate."* — Santos et al. (2019), *Sensors* 19(7), 1644, p. 9.

   ![Deep CNN-3B3Conv Architecture Contrast (Santos et al., 2019, Fig. 4)](./mechanism_assets/fig_santos2019_cnn.png)

2. **Superior Speed & Tiny Memory Footprint for Mobile Devices (Guo & Nakayama, 2025):**
   Guo & Nakayama compared engineered-feature models directly against 1D-CNN and CNN-BiGRU (Table 10 below). Feature-engineered models ran in **0.015–0.069 ms per window** with compact footprints (`< 0.4 MB` for SVM), whereas CNN-BiGRU took up to **55× longer to train** and up to **3.47 MB** — yet their lightweight feature pipeline still reached **95.35% sensitivity and 98.12% specificity** when tested cross-dataset on real-world FARSEEING falls.

   ![Computational Complexity Comparison on Mobile-Relevant Models (Guo & Nakayama, 2025, Table 10)](./mechanism_assets/fig_guo2025_compute_table.png)

3. **Small Real-World Datasets & 24/7 Battery Budget (Harari et al., 2021):**
   > *"Fall detection datasets are relatively small (i.e., including only tens/hundreds of falls) which may be more suitable for a different machine learning model... Further, while it is feasible to apply deep learning applications on a smartphone, continuously running such models (as required in a real-time fall detection system) might result in expensive computational cost."* — Harari et al. (2021), *J. NeuroEngineering & Rehabilitation* 18:124, pp. 10–11.

### 3.5 Training Datasets & TapCall's Real Colab `v2` Results

Real-world falls are rare and unethical to stage on frail seniors — Harari et al. (2021) note that capturing **just one real fall can require ~1,400 recording days**, and the largest public real-world repository (**FARSEEING**) has released only **22 verified fall files**. Therefore, researchers train on open simulated fall + Activities of Daily Living (ADL) datasets (such as **SisFall**, **UMAFall**, **UniMiB SHAR**, **MobiAct**, and **KFall**) while explicitly accounting for hard negatives.

In TapCall's reproducible training notebook (`tools/fall_detection_colab.ipynb`), we combined three sources (total **18,542 Stage-1 candidate windows** across **67 subject groups**):

| Training Data Source | Candidate Windows | Fall Windows | Non-Fall Windows | Subjects / Context |
|---|---:|---:|---:|---|
| **SisFall** (Sucerquia et al., 2017) | 16,379 | 5,373 | 11,006 | 38 subjects (includes real ADLs from **15 older adults**) |
| **UMAFall** (Casilari et al., 2017) | 1,863 | 597 | 1,266 | 19 subjects (smartphone carried in **trouser pocket**) |
| **Synthetic Phone Drops** | 300 | 0 | 300 | 10 hard-negative groups (floor & bed bounce waveforms) |
| **Total** | **18,542** | **5,970** | **12,572** | **67 subject groups** |

> [!TIP]
> **Why Include Synthetic Phone Drops?**
> In Harari et al.'s 2,070-day real-life study, **16 of the 26 non-stumble false positives (62%) were simply people dropping their phone**! Teaching the classifier explicit phone-drop negatives directly targets the biggest source of everyday false alarms.

#### Why Subject-Wise Splitting Matters (Preventing Data Leakage)
If you randomly shuffle 3-second windows across training and testing sets, overlapping clips from the **same person** end up in both sets. The model memorizes that person's walking style (**data leakage**) and looks artificially accurate. Instead, TapCall splits strictly **by subject**:
- **Training set:** 11,593 windows (42 subjects)
- **Validation set:** 3,803 windows (11 unseen subjects — used to select the best epoch)
- **Held-out Test set:** 3,146 windows (14 completely unseen subjects: 957 falls, 2,189 non-falls)

#### Actual Colab Held-Out Unseen-Subject Benchmark (Candidate Windows at Threshold 0.50)

To verify how much accuracy is traded off by running a tiny 81-parameter MLP instead of a raw-waveform convolutional network on the phone, our Colab notebook (`tools/fall_detection_colab.ipynb`) benchmarks the `8 → 8 → 1` MLP directly against PyTorch's **`TinyFallCNN`** (`3×150` raw XYZ input → `Conv1D(16, k=7)` + BN + ReLU + `MaxPool1D(2)` → `Conv1D(32, k=5)` + BN + ReLU + `MaxPool1D(2)` → `Conv1D(32, k=3)` + BN + ReLU → `AdaptiveAvgPool1D(1)` → `Dropout(0.2)` → `Linear(32→1)` + Sigmoid; **6,241 trainable parameters**):

![Colab Benchmark 1D-CNN Architecture (TinyFallCNN on Raw 50 Hz XYZ Accelerometer Waveforms)](./mechanism_assets/fig_tapcall_1dcnn.png)

| Model (Evaluated on Unseen Subjects after Stage-1 Gate, Threshold 0.50) | ROC-AUC | Accuracy | Fall Precision | Fall Recall (Sensitivity) | Fall F1 | Non-Fall Specificity |
|---|---:|---:|---:|---:|---:|---:|
| Logistic Regression (Linear on 8 features) | 0.9961 | 96.0% | 89.5% | 98.5% | 93.8% | 94.9% |
| **TapCall `v2` MLP Architecture (`8 → 8 → 1`)** | **0.9985** | **98.2%** | **96.5%** | **97.7%** | **97.1%** | **98.4%** |
| Tiny 1D-CNN (`TinyFallCNN`, Raw 50 Hz, 16-32-32 channels) | 0.9999 | 99.0% | 97.2% | 99.8% | 98.5% | 98.7% |

*(Note: The benchmark table evaluates held-out Stage-1 candidate windows at decision threshold `0.50`, whereas the deployed app defaults to a more conservative **Balanced ≥ 0.80** threshold after refitting the export scaler and weights across the training groups.)*

**Takeaway:** Our 81-parameter MLP captures almost all of the 1D-CNN's performance (**only 0.8 percentage points accuracy / 0.0014 ROC-AUC gap**) while slashing complexity from 6,241 parameters down to 648 bytes of learned parameters (776 bytes with normalization constants) in pure Kotlin math with zero ML library overhead.

### 3.6 Neural Network (`v2` MLP) vs. Non-Neural-Network (`Phone Threshold Only / No NN`)

TapCall includes a live toggle in **Settings → Fall Detection** to compare **Neural Network (`v2`)** directly against **Phone Threshold Only (No NN)** on the exact same phone and sensor stream.

When `useNeural = false`, `FallClassifier.kt` skips the Stage-1 gate and MLP and runs a simple 3-variable hand-tuned formula:

```text
If peakG < 1.8 g:
    score = clip((peakG - 1.0) / 1.6, 0, 0.35)

Otherwise:
    impactTerm = clip((peakG - 1.8) / 1.8, 0, 1)
    unloadTerm = clip(unloading / 0.45,    0, 1)
    tiltTerm   = clip(tiltDeg / 60.0,      0, 1)
    score      = 0.50 * impactTerm + 0.25 * unloadTerm + 0.25 * tiltTerm
```

#### Why Threshold-Only Struggles Compared to Machine Learning
Notice what the threshold formula **cannot see**: it completely ignores **post-fall stillness (`f5`)**, **impact energy (`f2`)**, **jerk (`f3`)**, **pre-fall energy (`f6`)**, and **vertical projection change (`f7`)**. Worse, adding more rigid `if/else` rules quickly breaks: making thresholds looser floods the user with false alarms, while tightening them misses soft or cushioned falls.

Peer-reviewed benchmarks show this gap starkly:

1. **Controlled Benchmark (Yu, Jang & Xiong, 2021 — KFall, Table 3):**
   On 444 falls and 507 ADLs, the **Threshold** method suffered **84 false alarms out of 507 ADLs (83.43% specificity)**, whereas **SVM** reached **94.87% specificity** (26 FP) and **ConvLSTM** reached **99.01% specificity** (5 FP). Yu et al. also highlight Bagalà et al. (2012), who tested **13 published threshold algorithms on 29 real-world falls** and found they averaged only **57% sensitivity and 83% specificity**.

   ![Benchmark: Threshold vs SVM vs ConvLSTM on KFall and FARSEEING (Yu et al., 2021, Tables 3 & 4)](./mechanism_assets/fig_kfall2021_benchmark.png)

2. **Prospective Real-World Reality Check (Harari et al., 2021 — Fig. 5 & p. 10):**
   Comparing prospective real-life accelerometer studies, **machine-learning models beat threshold-based models across every metric**:
   - **Sensitivity:** `76.5%` (ML) vs. `61.7%` (Threshold)
   - **Precision:** `29.9%` (ML) vs. `19.9%` (Threshold)
   - **F1-Score:** `0.421` (ML) vs. `0.204` (Threshold)

   At the same time, Harari et al.'s own 2,070-day clinical trial (14,904,000 clips, 23 patients) is a vital lesson on the **Lab-to-Real-World Gap**: a model with **0.995 lab AUROC** achieved **73.0% sensitivity** (27 of 37 real falls detected) and **37.5% precision** (1 false alarm every 46 days; >99.9% specificity) in daily life!

   ![Prospective Real-Life Fall Detection Performance Across Studies (Harari et al., 2021, Fig. 5)](./mechanism_assets/fig_harari2021_reallife.png)

> [!WARNING]
> **Honest Limitations of TapCall's Experimental Fall Detection**
> - **Not clinically validated:** Trained on public simulated fall datasets + older-adult ADLs + synthetic drops, not prospective elderly clinical trials.
> - **Phone drops & pocket looseness:** Hard drops can still resemble falls; always test in **Shadow Mode** first.
> - **Android lock-screen restriction:** While the 50 Hz background service keeps detecting falls and posts a full-screen alarm countdown when the screen is off, **automatically launching a third-party WhatsApp video call while the phone is locked remains device- and OS-policy-dependent**.

### 3.7 Optional Edge AI Camera Vision Module (2D-CNN `YOLOv8n-pose`)

While the **carried smartphone** runs the lightweight `8 → 8 → 1` MLP on 50 Hz accelerometer data, TapCall's optional standalone **edge AI camera module** (`firmware/k230/k230_fall_stand.py` & `fall_logic.py`) uses a **2D Convolutional Neural Network (CNN)** running locally on its dedicated hardware NPU — no video ever leaves the room:

1. **2D-CNN Pose Extraction (`YOLOv8n-pose`):** Captures `640×480` RGB frames, resizes/letterboxes them to `320×320×3`, and runs the quantized `yolov8n-pose.kmodel` 2D-CNN (multi-scale convolutional backbone + PANet feature fusion + pose detection head) to output person bounding boxes and **17 COCO body keypoints** (head, shoulders, hips, knees, ankles).
2. **Temporal Pose Fall Logic (`fall_logic.py`):** Tracks each person across frames, monitoring torso tilt angle, sudden downward center-of-mass drop, and sustained post-fall stillness on the floor.
3. **Hardware Escalation:** When a fall is confirmed, the vision module sends an alert over UART to the ESP32-S3 Call Stand, which relays the trigger over BLE to TapCall's cancelable SOS countdown.

![Optional Edge AI Vision Module: 2D-CNN (YOLOv8n-pose) + Temporal Pose Fall Logic](./mechanism_assets/fig_tapcall_vision_cnn.png)

---

## 4. Voice Assistant Mechanism (Local vs. External LLM & What Is an API?)

TapCall supports two complementary voice modes: an always-available **Built-In Local Voice Assistant** and an optional **External LLM AI Assistant**.

### 4.1 Built-In Local Voice Assistant (Offline-First & Deterministic)

1. **Speech-to-Text (`VoiceInput.kt`):**
   Calls Android's `SpeechRecognizer` and collects up to **5 N-best candidates** (alternative guesses of what the user said). If the #1 guess mishears a Mandarin/Cantonese homophone, candidate #2–#5 often preserves the true command. The caregiver's **Response Speed** setting (**Fast / Balanced / Slower**) adjusts Android's silence-detection timers so slower speakers are not cut off mid-sentence. Optional hands-free wake phrases (such as `Assistant / 助手`) display a compact listening pill in the top bar without pushing down the three Home tiles.
2. **Deterministic Local Intent Router (`lib/ai_voice.dart`):**
   Matches commands across English, Traditional Chinese, and Simplified Chinese using explicit, auditable rules — including **negation safety guards** (saying *"don't call SOS"* is explicitly blocked from triggering SOS). Calling saved contacts, checking the time/weather, and opening SOS confirmation all run locally without ever needing an LLM.
3. **Text-to-Speech (`DeviceTools.kt`):**
   Uses Android's built-in `TextToSpeech` with user-chosen language (`en-US`, `zh-CN`, `zh-HK`/`yue-HK`), preferring installed offline voices (falling back to a matching system voice if needed), custom voice tone presets (pitch and speech rate), and granular spoken-feedback toggles (e.g., turning off page-switch chatter while keeping SOS announcements on). Kotlin caches the installed TTS voice list in memory so turning pages stays instant instead of stalling on repeated Android Binder IPC calls.

### 4.2 What Is an API? (How External Requests Work)

An **API (Application Programming Interface)** is a structured contract that lets two completely separate computer programs talk to each other over a network.

> [!TIP]
> **The Restaurant Waiter Analogy**
> - **TapCall App (on your phone)** = The **Customer** at a table.
> - **The API** = The **Waiter** who writes down your order in a strict menu format and carries it to the kitchen.
> - **External LLM Server (in the cloud or on a home PC)** = The **Kitchen** with big ovens (GPUs) that cooks the reply.
> - **JSON Response** = The **Finished Dish** carried back to your table.
>
> Your phone does not need a giant kitchen inside it — it only needs to know the **address (Endpoint URL)**, the **passcode (API Key)**, and the **menu format (JSON)**.

Here is an illustrative **HTTPS POST** request matching TapCall's actual `lib/ai_voice.dart` schema (`https://assistant.example/v1/chat/completions`):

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
    {"role": "system", "content": "You are a warm, gentle companion. Return JSON with action and reply."},
    {"role": "user", "content": "What is a relaxing activity for this afternoon?"}
  ]
}
```

- **`HTTPS`:** Encrypts the message in transit between the phone and server.
- **`Authorization: Bearer <API_KEY>`:** Proves the user has permission to call that server (and tells the provider which account to bill).
- **`response_format: json_object` & `max_tokens: 300`:** Instructs the model to return concise, machine-parseable JSON rather than long essays.
- **`system` message:** Sets the assistant's personality and strict JSON output rules.
- **`user` message:** Carries the user's spoken transcript (plus up to 3 alternative STT candidates, real device time when available, and weather data when a weather intent is detected).

The server returns a structured **JSON** reply whose `choices[0].message.content` contains a JSON payload with `action` (`chat`, `call_contact`, `tell_time`, `tell_weather`, or `trigger_sos`) and `reply`:

```json
{
  "choices": [
    {
      "message": {
        "role": "assistant",
        "content": "{\"action\":\"chat\",\"reply\":\"You could put on some soft music and enjoy a warm cup of tea.\"}"
      }
    }
  ]
}
```

TapCall parses the JSON inside `choices[0].message.content`, keeps local contact matching and explicit SOS confirmation in charge of safety actions, and hands `reply` to Android TTS to speak aloud while displaying optional frosted subtitles.

```mermaid
sequenceDiagram
    actor User as Older Adult
    participant STT as Android SpeechRecognizer
    participant Router as Local Safety and Intent Router
    participant API as TapCall HTTPS API Client
    participant Server as External LLM Server
    participant Out as Android TTS and Subtitles

    User->>STT: Speaks request
    STT->>Router: Returns up to 5 N-best transcript candidates
    alt Critical local command or negation detected
        Router->>Router: Verify negation guards, contact match, or SOS confirmation
        Router->>Out: Execute action and speak deterministic response
    else External LLM enabled and within daily turn limit
        Router->>API: Attach persona, device time, conditional weather, and transcript plus up to 3 alternatives
        API->>Server: HTTPS POST JSON (response_format: json_object, max_tokens: 300)
        Server-->>API: JSON response containing structured action and reply
        API->>Out: Parse JSON, enforce local safety rules, speak reply and show subtitles
    end
    Out-->>User: Spoken answer and clear large subtitles
```

### 4.3 External LLM Voice Assistant in TapCall

- **Multiple Custom AI Personalities (`lib/voice_profiles.dart`):** Caregivers can save multiple assistants — each with its own name, custom cropped photo avatar or icon, personality instructions (*system prompt*), and individual voice tone preset — and place separate tiles for them directly on the Home screen.
- **Two Flexible Endpoint Modes:**
  1. **Cloud HTTPS (BYOK — Bring Your Own Key):** Connects to any standard chat-completions cloud LLM API using the user's own endpoint URL, model name, and API key.
  2. **Private LAN Self-Hosted Mode:** Connects to a local server (`localhost`, `127.0.0.1`, `.local`, or private IPv4 ranges) running on a home computer/mini-PC (allowing a blank API key, in which case TapCall omits the `Authorization` header).
- **Real-Time Grounding & Usage Safeguards:** Before sending a request, TapCall injects the phone's verified real clock (when available), conditional weather reading (when a weather query is matched), and the transcript plus up to 3 alternative STT candidates so the LLM can answer naturally in character without hallucinating. A configurable **daily turn limit** (default **30 turns/day**, or `0` for unlimited) guards against runaway token bills, especially if hands-free listening is enabled.
- **Explicit Privacy Boundary:** Before external LLM chat can be switched on, TapCall displays a trilingual **Privacy & Non-Handling Notice** requiring consent: spoken transcripts go directly to the user's configured provider (or LAN server) and are **not collected or handled by the TapCall team**.

> [!IMPORTANT]
> **Why Doesn't TapCall Run an LLM Directly on the Phone?**
> An entry-level Android phone with **4 GB total RAM** typically has only **~1.2–1.3 GB free memory** and no dedicated NPU. Even a compact 4-bit quantized 1.5B–3B parameter LLM requires **~0.75–1.5 GB just for weights**, plus KV-cache and runtime overhead — risking Android **OOM-killing** the background 50 Hz Fall Detection service while causing heavy heat and battery drain. Offloading optional conversation over an API keeps the phone responsive and protects life-critical safety monitoring.

### 4.4 Side-by-Side Comparison: Local Voice Assistant vs. External LLM

| Comparison Dimension | Built-In Local Voice Assistant | External LLM Voice Assistant |
|---|---|---|
| **Internet Requirement** | Intent routing and device time work fully offline (STT/weather depend on system service). | Cloud mode requires internet; Private LAN mode requires reachable local server on Wi-Fi. |
| **Response Latency** | Near-instant once speech recognition finishes. | Slower (network round-trip + LLM token generation time). |
| **Cost & Token Usage** | Free (0 LLM tokens). | Cloud APIs bill per input/output token; LAN self-hosting costs local PC power/hardware. |
| **Privacy Boundary** | Intent routing stays completely on the device. | Spoken transcript + prompt context are transmitted to the user's chosen LLM endpoint. |
| **Conversation Flexibility** | Limited to predefined commands (calling, time, weather, SOS). | Open-ended conversation, custom personas, storytelling, and homophone error recovery. |
| **Reliability & Hallucination Risk** | Deterministic & reproducible; strict negation guards prevent accidental SOS. | Grounding reduces mistakes, but LLMs are probabilistic and can still misstate facts. |
| **Role in TapCall's Hybrid Design** | **Always owns safety & core actions** (direct contact calls, SOS confirmation, offline fallback). | **Optional companion layer** for natural conversation and personalized replies. |

---

## 5. Key Engineering Takeaways

1. **Never Block Critical Paths with Slow I/O:** SOS places the video call immediately while running location lookup on a bounded 2.5-second native timer (with a 3-second Flutter outer timeout) in parallel.
2. **Design for Real Hardware, Not Ideal Simulators:** An 81-parameter MLP is fast, but without a native Foreground Service and `PARTIAL_WAKE_LOCK` for `non-wakeUp` accelerometers, Android deep sleep would drop the fall before the model ever saw it.
3. **Avoid Data Leakage and Respect the Lab-to-Real-World Gap:** Always split wearable datasets by **subject** (not randomly by window), add real-world hard negatives like **phone drops**, and expect lower precision in real life than in lab benchmarks.
4. **Right-Size Your AI (Hybrid Beats Hype):** Use deterministic rules for safety-critical commands, a 648-byte MLP (776 bytes with Z-score constants) for continuous 50 Hz phone sensing, a dedicated NPU 2D-CNN (`YOLOv8n-pose`) when optional room vision is attached, and an optional external API for open-ended LLM conversation.
5. **Build Accessibility and Privacy into the Architecture:** Three large tiles, clear listening indicators, cancelable fall countdowns, and explicit API privacy notices are core engineering features — not afterthoughts.

---

### References

1. Guo, P., & Nakayama, M. (2025). A feature engineering method for smartphone-based fall detection. *Sensors*, 25(20), 6500. https://doi.org/10.3390/s25206500
2. Yu, X., Jang, J., & Xiong, S. (2021). A large-scale open motion dataset (KFall) and benchmark algorithms for detecting pre-impact fall of the elderly using wearable inertial sensors. *Frontiers in Aging Neuroscience*, 13, 692865. https://doi.org/10.3389/fnagi.2021.692865
3. Harari, Y., Shawen, N., Mummidisetty, C. K., Albert, M. V., Kording, K. P., & Jayaraman, A. (2021). A smartphone-based online system for fall detection with alert notifications and contextual information of real-life falls. *Journal of NeuroEngineering and Rehabilitation*, 18, 124. https://doi.org/10.1186/s12984-021-00918-z
4. Santos, G. L., Endo, P. T., Monteiro, K. H. de C., Rocha, E. da S., Silva, I., & Lynn, T. (2019). Accelerometer-based human fall detection using convolutional neural networks. *Sensors*, 19(7), 1644. https://doi.org/10.3390/s19071644
5. Sucerquia, A., López, J. D., & Vargas-Bonilla, J. F. (2017). SisFall: A fall and movement dataset. *Sensors*, 17(1), 198. https://doi.org/10.3390/s17010198
6. Casilari, E., Santoyo-Ramón, J. A., & Cano-García, J. M. (2017). UMAFall: A multisensor dataset for the research on automatic fall detection. *Procedia Computer Science*, 110, 32–39. https://doi.org/10.1016/j.procs.2017.06.110

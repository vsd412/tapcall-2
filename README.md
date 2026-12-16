# TapCall

**TapCall** gives older adults one-tap video calling on an Android phone. The phone can also monitor motion using its accelerometer. An optional Bluetooth Call Stand adds physical buttons and an edge AI camera. Both fall detectors are experimental.

**[Watch the TapCall film](https://vsd412.github.io/tapcall-2/film/)** · 繁體中文 0:00 · English 1:00 · [Download the 4K or 1080p video, offline player and editable project](https://github.com/vsd412/tapcall-2/releases/tag/tapcall-film-hant-en)

> Open the [showcase and handoff guide](docs/index.html) for UI previews, experimental branches and the Call Stand hardware checklist.
>
> Download the [Android preview installer](https://github.com/vsd412/tapcall-2/blob/android-preview/TapCall-arm64.apk) from the `android-preview` branch.

Contacts, photos and SOS history stay on the phone.

[System mechanism and architecture guide](docs/TapCall_Mechanism_Guide.md) · [Illustrated PDF](docs/TapCall_Mechanism_Guide.pdf). Pages 15–19 explain how the phone and camera detect falls, what the replay results measure and when the phone can share a clip.

## Phone IMU demo · Motion Replay

[Download the Mac kit](https://github.com/vsd412/tapcall-2/releases/download/motion-replay-demo/Motion-Replay-Mac.zip) · [Download the 10-second video](https://github.com/vsd412/tapcall-2/releases/download/motion-replay-demo/Motion-Replay.mp4) · [简体中文 / 繁體中文 / English](tools/phone_fall/demo/Guide.txt)

[Presenter guide and Q&A · 中英答辩图解 (PDF)](docs/TapCall-Phone-Fall-Guide.pdf) · Follow clips **01 → 06 → 07** to explain an accepted fall, a filtered pickup and a missed backward fall. In clip 01 the first trigger is at 3.92 s. **P** jumps to the highest score at 4.66 s.

**Why can picking up a phone look like a fall?** In these two pocket recordings, taking a call scores **0.9998**, higher than the staged forward fall at **0.9738**. Both exceed 0.80. The demo checks the motion around the impact and filters the pickup. A high score alone cannot tell you the probability someone fell.

![A sliding window over a phone accelerometer trace feeds eight features into eight ReLU units and one score. Review C accepts the staged forward fall and filters the call.](tools/phone_fall/demo/network.gif)

*Animated excerpts from [UMAFall v8](https://doi.org/10.6084/m9.figshare.4214283.v8) by E. Casilari and J. A. Santoyo-Ramón, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Converted to g and resampled at 50 Hz. The [animation](tools/phone_fall/demo/diagram.js) slows the replay and holds each peak.*

### Try it on a Mac

1. **Offline tour**. Unzip the kit on macOS 12 or later. Open `Motion Replay.app` on Apple silicon or Intel. The build is locally signed without Apple notarization. If macOS blocks it, open `Replay.html` for the offline tour. Play the eight clips continuously or select 01 and 06 and press **P** for their peak scores. Click any input or hidden unit for details.
2. **USB Live**. Install Android Platform Tools and the included `Motion-Live.apk` on an Android 8+ phone with an accelerometer. Follow the [USB guide](tools/phone_fall/demo/Guide.txt) and select **USB Live** in the Mac app. Guests can explore TapCall while Motion Live runs in the background. The Mac displays the latest accepted event and its timestamp. The demo keeps live samples in memory.
3. **Silent test**. Every Mac launch starts with silent test on and demo tone off. With a [matching TapCall debug build](tools/phone_fall/README.md#pairing), the Mac sets the phone preference on connection, reconnection and every change. Wait for **Phone synced**. The phone keeps the setting after disconnect. **Demo only** or **Not synced** means you must check any phone monitor separately. Turning silent test off can allow an enabled monitor to send a real SOS. Sync does not start monitoring or cancel an existing alert.

### How the phone decides

At 50 Hz, the first window uses **samples 1–150**. After 20 ms it uses **2–151**. All 150 readings contribute to eight motion features. When a window passes the initial movement check, [the neural network](android/app/src/main/kotlin/com/tapcall/FallClassifier.kt) standardizes the features and runs **8 ReLU units → 1 sigmoid score**.

- In **USB Live**, [Motion Live](tools/phone_fall/live/src/main/kotlin/org/motionstudy/live/LiveDetector.kt) makes the decision on Android. At or above the selected threshold, [review C](tools/phone_fall/Review.kt) checks for low gravity, rebound, handling and turns. The Mac displays the data, reconstructs the hidden activations and shows the phone's verdict. Offline replay uses precomputed results from the same classifier and review.
- **TapCall's carried monitor** independently uses the [original Android alert logic](android/app/src/main/kotlin/com/tapcall/FallMonitorService.kt). It does not apply review C. The paired debug build shares the silent-test setting. A filtered demo event can still appear in TapCall's local silent log.

| Public recordings at 0.80 | Network alone | Demo with review C |
| --- | ---: | ---: |
| UMAFall daily activities with a false alarm | 38 / 538 | 16 / 538 |
| IPqM daily activities with a false alarm | 13 / 496 | 1 / 496 |
| UMAFall staged falls detected | 203 / 208 | 203 / 208 |
| IPqM staged falls detected | 329 / 339 | 329 / 339 |

Each recording counts once. Review delayed 11 detections by up to 1.32 seconds. UMAFall overlaps training and some recordings informed the checks. These results describe the [public-data replay](tools/phone_fall/LIVE.md). Performance during natural falls remains unknown.

## Local video demo

**[Presenter quick start · 简中 / 繁中 / English](firmware/k230/DEMO.md)** · [Mac arm64](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/TapCall-Review-Mac-arm64.zip) · [Windows x64 preview](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/TapCall-Review-Windows-x64.zip) · [Camera launcher](https://github.com/vsd412/tapcall-2/releases/download/review-mac-v1.0.0-beta.3/Run-K230-Demo.py)

For desktop playback, extract one viewer zip, install Python 3.13 and open **Setup.command** on Mac or **Setup.cmd** on Windows. For a non-commercial academic demo, review the [credits](firmware/k230/DATASETS.txt) and press Enter at **[Y/n]**. Setup fetches all 220 videos (~1.11 GB), checks them and builds the index. Wait for **220 clips ready** before going offline. [Installation and recovery](firmware/k230/VIDEO_REVIEW.md#set-up-another-workstation).

For the prepared camera alone, open the small camera launcher in **CanMV IDE K230** and click **Run**. The card contains the three-minute local demo. Look for **UART OFF**. No phone, stand or desktop replay library is needed.

[Vision presenter guide and Q&A · 视觉摔倒检测中英答辩图解 (PDF)](docs/TapCall-Vision-Fall-Guide.pdf) · On the prepared Mac, play **URFD fall 03 → daily 33 → fall 18**. Press **N** to inspect the temporal network. **Space** pauses playback and the arrow keys step through samples.

**Does a higher score always trigger an alert?** At 6.391 s in fall 03, the score is **0.9826** and the landing check confirms a fall. Daily 33 peaks at **0.9844** at 3.943 s but never confirms. In fall 18 the tracker loses the skeleton before confirmation. The detector still has evidence from the descent and the image near the landing point. The [replay notes](firmware/k230/VIDEO_REVIEW.md#reading-the-result) explain each check.

Drag a local MP4 into **TapCall 摔倒检测**. With the demonstration library installed,
choose **开始演示** for a loop of falls and everyday activities or **自选轮播**
to [choose the clips and order](firmware/k230/VIDEO_REVIEW.md#custom-rotation).
The player keeps analysis local and sends no alerts.

![Synthetic pose replay showing a rapid side fall confirmed at 2.07 seconds and a slow lie-down without a fall event](firmware/k230/vision-motion.gif)

Both poses end up horizontal. The [rule simulator](firmware/k230/sim_test.py)
checks how the person got there. The fast descent becomes a candidate at
1.33 seconds and is confirmed after a sustained low posture at 2.07 seconds.
The slow movement never triggers a fall. This illustration uses synthetic joints
and exercises the rules directly. [Replay all 13 scenarios](firmware/k230/README.md#run-on-the-mac).

### What runs on the vision module

The camera estimates 17 body landmarks per person and tracks movement over time. The phone's accelerometer detector runs independently. The diagram follows the **wireless recording script**.

```mermaid
flowchart TD
    A["640 × 480 camera frame"] --> B["320 × 320 pose CNN"]
    B --> C["Track 17 keypoints per person"]
    B -. "Lost pose" .-> D["Try one local crop with the same CNN"]
    D -. "Map back to frame" .-> C
    C --> E["Pose rules · rapid descent and sustained low posture"]
    C --> F["8 features × 8 time bins → 12 ReLU units → 1 score"]
    A --> G["32 × 24 grid of image changes"]
    F -. "One possible cue" .-> H["Landing review"]
    C --> H
    G --> H
    C --> I["Relative posture review"]
    G --> I
    E --> J["Any confirmation"]
    H --> J
    I --> J
    J --> K["UART → Call Stand → Bluetooth → phone"]
    J --> L["Save event clip on camera"]
    L -. "Paired and enabled" .-> M["Local Wi-Fi → phone"]
    classDef model fill:#183653,stroke:#537fa9,color:#ffffff
    classDef check fill:#dbf5ed,stroke:#12816a,color:#08483a
    classDef output fill:#fff2d5,stroke:#ac6d11,color:#5b390e
    class B,F model
    class E,H,I check
    class K,M output
```

| Entry point | What it evaluates | Can it alert the phone? |
| --- | --- | --- |
| [Desktop viewer](firmware/k230/VIDEO_REVIEW.md) with local review weights | Pose rules and landing review | No |
| [Base camera script](firmware/k230/k230_fall_stand.py) | Original pose rules | Yes, via the stand |
| [Focus demo](firmware/k230/README.md#camera-demo) | Local crop, pose rules, landing and relative posture checks | No, UART is off |
| [Wireless self-test](firmware/k230/PHONE_VIDEO.md) · `tapcall_wireless_test.py` | Saves a timed test clip during a 40 s run | No, UART is off |
| [Wireless monitor](firmware/k230/build_recording.py) · `tapcall_wireless.py` | [On-demand crop and three confirmation paths](firmware/k230/build_focus.py) with rolling video | Yes, via the stand |

The [temporal network](firmware/k230/temporal_pose.py) summarizes 1.2 seconds of one track. Its score alone cannot trigger SOS. The [wireless monitor](firmware/k230/PHONE_VIDEO.md) normally retains about 10 seconds before and 10 seconds after confirmation. Bluetooth carries the alert without waiting for the clip. A paired phone can retrieve the video over local Wi-Fi and submit an MMS after an uncancelled SOS if sharing is enabled. Sharing defaults to off. The camera keeps saved clips on the card even after cancellation.

**Pair a camera with TapCall 2.2.3.** On the same trusted Wi-Fi, open **Settings → Fall Detection (Experimental) → SOS video and messaging → Pair camera**. Enter the IP shown on the camera. When both displays show the same label, hold KEY on the camera for two seconds and release. No code entry or computer is needed. A short KEY press during monitoring opens settings. Press RST to resume. [Camera setup, video sharing and troubleshooting](firmware/k230/PHONE_VIDEO.md)

For a presentation, use local replay or the UART-off demo. The live monitor can trigger real calls and messages. Check silent test on the phone before any live rehearsal. The manual SMS and synthetic video MMS test can incur charges.

### Results on staged recordings

| Desktop configuration | Falls detected | Daily clips flagged |
| --- | ---: | ---: |
| [Installed preview with local review weights](firmware/k230/LANDING.md) · original collection | 71 / 97 | 1 / 123 |
| [Relative posture and on-demand crop](firmware/k230/FOCUS.md) · original collection | 80 / 97 | 1 / 123 |
| Same crop experiment · high-angle collection | 16 / 50 | 1 / 50 |

The desktop viewer confirmed 71 falls (73.2%). Another 8 (8.2%) had a review cue only and 18 (18.6%) had no marker. The single false alert (0.8% of daily clips) came from push-ups. Each clip counts once. The 80/97 and 16/50 results include relative posture review and a second pose pass on lost tracks.

These are desktop development results. The optional academic library includes recordings
and temporal weights in separate release assets. The crop experiment needs the original pixels and runs
separately from the preview. The [device replay](firmware/k230/FOCUS.md#设备复测)
recovered 30 tracked frames across six selected windows. Two of four falls were
still missed. These results cannot establish reliability in a home.

**After the demonstration**, freeze this baseline and reserve unseen people and rooms.
Compare a new temporal model with the current rules, including missed falls,
false alerts per hour, confirmation delay and on-device speed.
See the [evaluation notes](firmware/k230/VIDEO_REVIEW.md#next-experiments) and
[handoff](firmware/k230/HANDOFF.md).

## Family messaging demo and remote rollout

### Two phones on the same Wi-Fi

Install the [ARM64 preview](https://github.com/vsd412/tapcall-2/raw/refs/heads/android-preview/TapCall-arm64.apk) on both phones. Connect them to the same private Wi-Fi or let one phone join the other’s hotspot. Keep both apps open. Direct messaging works without a computer, internet, USB debugging or Firebase.

1. Hold the settings icon for two seconds on each phone. Open **Family & caregiver mode** and check that **Local Wi-Fi** appears.
2. Keep the first phone in senior mode. Tap **Create invitation**. Only share the 12 digits with your caregiver. They expire in ten minutes.
3. On the other phone, choose **Use this phone as caregiver** and confirm the switch. Enter the 12 digits and tap **Request pairing**.
4. Compare the six digits on both screens. If they match, approve on the senior phone. Otherwise cancel. Return to the senior home screen and send a test message from the caregiver phone.
5. The caregiver sees separate receipts for delivery, display, completed speech and **I got it**. Only the last step confirms the message. Use **Unpair** on either phone to finish.

This is a foreground demo. The phones keep the pairing and messages in memory. If the connection ends or either app restarts, create a new invitation. Local mode has no cloud history, background push or overdue reminders. Use fictional text, never urgent requests. Both phones need private IPv4 addresses with the same first two octets and direct TCP access on port 39463. If guest Wi-Fi isolates devices, try a phone hotspot.

### Optional cloud tests

The separate [USB test setup](cloud/README.md) runs the Firebase emulators on a computer for testing cloud-specific behavior. Configured builds offer **Use cloud service** when unpaired.

**For future use across networks**, register the Android app as `com.tapcall`, enable anonymous authentication and keep the default database private. The client and functions target Hong Kong (`asia-east2`). After approving usage-based billing and setting budget alerts, deploy the [access rules and functions](cloud/README.md), enable push delivery and rebuild without the test flag. Verify pairing, revocation, offline recovery, locked-screen delivery and overdue alerts on separate networks. The cloud service stores message text, receipts, pairing records, device identifiers and notification language. Review retention, deletion, access controls and abuse limits before using personal data. Local SOS remains independent of this service.


---

## Key Features

### Home Screen (Senior Interface)
- **3 Large Action Tiles per Page:** Clean, high-contrast, equal-height tiles designed for effortless tapping and 1-to-1 alignment with the 3 physical buttons on the Call Stand.
- **Unified Configurable Tiles:** Every slot can be assigned to a **Contact** (one-tap WhatsApp video call) or a built-in utility action: **Time**, **Weather**, **Time & Weather**, **SOS**, or **Voice Assistant** (local voice commands and/or individual saved AI assistant profiles with custom avatars).
- **Pagination:** Supports multiple pages of 3 tiles via on-screen controls or the Call Stand's Previous/Next buttons, while keeping partial pages cleanly aligned.
- **Minimal Top Bar:** Displays the **Call Stand** connection status pill on the top left, an optional compact **Hands-Free Voice** indicator pill when enabled, and the protected **Settings** button on the top right (with a circular hold-progress ring).
- **Theme-Aware Splash Animation:** Launches with a monochrome vector forming-logo animation (black on light background in Light Mode; white on matte black in Dark Mode) that matches Android's native day/night launch theme.

The app opens on page 1. Use the previous-page button to reach the scrollable medication list on page 0. The Call Stand can switch pages, but only a screen tap can log a dose from the list.

### Caregiver Settings (Multi-Layer Menu)
Protected by an **Elderly Lock** (enabled by default with a 2-second hold; short taps show a quiet visual hint without triggering voice chatter). Settings are organized into dedicated sub-pages:

1. **Contacts & Home Buttons:** Add, edit, or remove contacts (with an interactive zoom/pan photo cropper, round vs. rounded-square avatar shape selector, and ~25%-area home button photos), add or remove utility tiles (choose Time, Weather, or both from one menu, or add SOS), and **press-and-hold drag-and-drop** to reorder tiles with clear page/slot badges (`P1 · 1`, `P1 · 2`, etc.).
2. **Elderly Lock:** Enable or disable long-press protection and adjust the required hold duration from **1 to 5 seconds**.
3. **Appearance & Language:**
   - **Theme:** Follow System (default), Light, or Dark / Night.
   - **Language:** Follow System (default), Traditional Chinese (`繁體中文`), Simplified Chinese (`简体中文`), or English.
4. **Voice Assistant & Spoken Feedback:** Unified offline spoken announcements (Android built-in TTS) and local-first trilingual voice commands (call contacts, time, weather, SOS confirmation) with customizable spoken feedback items (page switching, time/weather, assistant replies, notices), response speed (**Fast / Balanced / Slower**), custom voice tone presets, optional hands-free wake phrases on the Home screen, and optional user-configured **AI Assistant** profiles (BYOK cloud HTTPS or private LAN LLM endpoints, with explicit privacy notices and multiple custom-avatar Home tiles). See [EXPERIMENTAL_VOICE_AI.md](EXPERIMENTAL_VOICE_AI.md).
5. **Call Stand & Call Controls:** Pair, reconnect, or forget the Bluetooth Call Stand, with a quick link to the Permissions page.
6. **SOS Emergency:**
   - Choose an SOS contact and customize the emergency text message.
   - Delivery checkbox for **SMS** (automatic background send without interrupting the simultaneous video call).
   - Optional **phone location coordinates** checkbox (appends latitude/longitude and a tappable Google Maps link).
   - **SOS History Log** recording timestamp and location for each trigger, with configurable auto-clear retention (**7 days**, **30 days** [default], **90 days**, or **Never**) plus a confirmed **Clear now** action.
7. **Permissions:** Centralized live status view and quick setup shortcuts for Contacts, Phone Calls, SMS, Location, Bluetooth / Nearby Devices, optional **Notification Access** (incoming call control), and optional Android Accessibility services.
8. **Time & Weather** defaults to Hong Kong. Choose **Add utility** and then **Time & Weather** to add either panel or one combined panel. Weather panels refresh silently on the Home screen every 10 minutes. They show conditions, temperature and humidity. Only time and combined panels display the clock. Enable **Use phone location for weather** to share approximate coordinates with the weather service for local readings and check-in greetings.
   - Under **Local presets**, choose a time, weather or temperature category and edit one line per reply. The app shuffles phrases and avoids consecutive repeats when several are available. Each language has its own list.
   - **Voice Assistant** is the master switch. Turn it on for local voice calls, SOS confirmation, time, weather and everyday conversation. In **LLM AI Assistant**, enable external chat and select a saved profile. **Use the LLM for other spoken feedback** defaults to on and applies to time, weather and check-in greetings. These requests share the daily limit. Automatic weather refresh never contacts the LLM. Local presets take over if either switch is off or generation fails.
9. **Fall Detection (Experimental):** Off by default. Supports **Carried Mode** (50 Hz pure-accelerometer background/lock-screen monitoring via an Android `health` foreground service — no gyroscope required) with a real-time toggle between the Colab-trained **Neural Network** (`8 → 8 → 1` MLP) and **Phone Threshold Only (No NN)** for direct on-device A/B comparison, **Shadow mode** (silent local logging without SOS), configurable sensitivity and 15/30/45s cancellation countdown, plus an early **Call Stand Vision** front-camera prototype. See [EXPERIMENTAL_FALL_DETECTION.md](EXPERIMENTAL_FALL_DETECTION.md) and [tools/fall_detection_colab.ipynb](tools/fall_detection_colab.ipynb).

---

## How Calling, Auto-Return, and SOS Work

### 1. One-Tap WhatsApp Video Calling
- TapCall queries Android's Contacts database (`Data._ID DESC`, preferring the newest attached contact row) for the WhatsApp (`com.whatsapp`) or WhatsApp Business (`com.whatsapp.w4b`) video-call contact shortcut matching the contact's international phone number (8-digit numbers default to Hong Kong `+852`) and reads its Contacts display name.
- When found, TapCall launches the shortcut directly via Android `Intent.ACTION_VIEW` with `CALL_PHONE` permission and temporary URI read grant (`FLAG_GRANT_READ_URI_PERMISSION`), handing off to WhatsApp.
- During the brief handoff transition, TapCall displays a short "Connecting…" cover so WhatsApp's trampoline activity does not flash the contact list back on screen.
- **Fallback:** If the video shortcut is unavailable, choose **Open chat** to start the call manually.
- **Contact storage tip:** Save contacts to a **Google account** (or WhatsApp directly) rather than vendor-cloud contact accounts (for example, Xiaomi account contacts on HyperOS, where WhatsApp's external contact shortcut exits immediately even from the system Contacts app), and avoid keeping duplicate copies across multiple contact stores.

### 2. One-Tap Video Confirmation & Return After Calls (Optional)
- Launching a shortcut requires no Accessibility service. On recent WhatsApp builds that show an external confirmation dialog (`"Start video call?"` / `"開始視像通話嗎？"` / `"開始視訊通話嗎？"` / `"开始视频通话吗？"`), enable **One-tap video confirm & return after calls** in Android Accessibility to restore true one-tap calling.
- Within a strict **4.5-second window** after a TapCall-initiated dial, the service verifies the foreground WhatsApp dialog (package, non-chat/non-call window, visible Cancel button, unique actionable Video Call button, explicit trilingual video-call wording in English / Traditional Chinese HK & TW / Simplified Chinese, and exact recipient number or display-name match), clears pending authorization atomically, and confirms once.
- The same service watches calls initiated from TapCall, detects when WhatsApp exits the active call screen and releases call audio, and brings TapCall back to the foreground without ever interrupting an active call on a timer.
- TapCall can also be set as Android's default **Home app** (`Settings → Apps → Default apps → Home app`) so pressing Home always returns to the contact screen.

### 3. SOS Call & Messaging
- Triggering SOS immediately launches the WhatsApp video call to the configured SOS contact.
- In parallel—without ever blocking or delaying the call—TapCall fetches the device's location (up to a 2.5-second live timeout, instant on cache hit) if enabled, submits the preset **SMS** via Android's `SmsManager`, and logs the timestamp and coordinates in **SOS History**. SMS submission waits for the system send result. A pending result means the outcome is unknown. The app does not automatically resend the message. Submission does not confirm delivery.

---

## Current Known Issues & Limitations

- **Lock-screen barriers (PIR wake & background fall-detection dialing):**
  - PIR wake and activity tracking are temporarily disabled. The Call Stand buttons remain available.
  - Carried-mode fall detection continues running in the background and with the screen locked or off, firing the alarm notification/countdown when a fall is detected. However, **Android lock-screen security blocks automatically placing a third-party video call (such as WhatsApp) while the device is locked / on a black screen** — the phone must be unlocked for the video call to go through.
- **Fall detection is experimental (not clinically validated):** The carried neural network was trained on public datasets (SisFall + UMAFall + synthetic phone drops) rather than prospective elderly clinical trials. False alarms (e.g., hard drops) or missed slow falls can still occur. Enable **Shadow mode** first to test safely without triggering SOS, or toggle **Phone Threshold Only (No NN)** to compare rule-based vs. neural-network behavior directly on your phone.
- **Standby battery & OEM background restrictions (Carried fall detection):** On phones whose accelerometer is `non-wakeUp`, TapCall holds a scoped `PARTIAL_WAKE_LOCK` while fall monitoring is armed so 50 Hz sampling does not drop during sleep. Aggressive OEM battery savers may still restrict background monitoring unless battery optimization exemption and background autostart are enabled.
- **Call Stand vision is experimental.** The edge AI camera sends events to the Call Stand microcontroller, which relays them to the phone over Bluetooth. Furniture, an incomplete view of the person and steep camera angles can hide falls. Use the [UART-disabled demo](firmware/k230/FOCUS.md) for rehearsals. The test script leaves the camera startup files unchanged. Standalone startup packaging is still pending. The prototype uses a writable 16 GB or 32 GB Class 10 card. Some 64 GB cards failed to initialize in earlier tests.
- **Voice Assistant speech recognition & TTS voice quality depend on Android's system speech engines:** TapCall uses Android's built-in speech recognizer and offline system TTS to stay lightweight and avoid extra RAM usage on entry-level phones. As a result, speech-to-text accuracy varies by language pack/device service and built-in TTS voices sound synthetic compared to neural cloud/local voices. External LLM chat requires a user-provided API key or private LAN server; spoken text sent to an external endpoint is handled directly by that provider, not by the TapCall team.

---

## ESP32-S3 Call Stand Hardware & Firmware

> **Verification Status:** Core Android calling (including trilingual one-tap confirmation & auto-return), SOS fused-location SMS + history, contact photo cropping, carried-mode background/lock-screen fall detection, Voice Assistant (local commands, hands-free wake phrases & optional external LLM profiles), **ESP32-S3 Call Stand physical buttons (Contact 1–3, Page Prev/Next, SOS, incoming Accept/Reject via Notification Access, active-call End) & PIR motion wake**, and the **K230 Edge-AI Vision → ESP32-S3 UART2/BLE → TapCall** fall-alert pipeline (with independent Phone Carried & Call Stand Vision switches) have been verified on physical hardware. Volume slider/knob testing and full enclosure assembly remain pending.

The companion firmware lives in [firmware/src/main.cpp](firmware/src/main.cpp) (PlatformIO project in `firmware/`), the step-by-step wiring guide lives in [firmware/WIRING.md](firmware/WIRING.md), and the K230 edge-AI vision detector lives in [firmware/k230/](firmware/k230/).

| Physical Control | ESP32-S3 Pin | Behavior |
| --- | --- | --- |
| Volume slider / knob | `GPIO 1` | Establishes a baseline on connection. Moving the knob adjusts media volume, or call volume during active communication. |
| Motion sensor | `GPIO 4` | Holding high for ~3 seconds requests a brief screen wake while connected |
| Contact buttons 1, 2, 3 | `GPIO 6`, `GPIO 8`, `GPIO 13` | Triggers slot 1, 2, or 3 on the currently displayed home page |
| Previous page | `GPIO 15` | Moves to the previous page of tiles |
| Vision camera UART (`Serial2` TX / RX) | `GPIO 17` (TX), `GPIO 18` (RX) | Receives `FALL:<0-100>\n` at 115200 8N1 from the K230 edge-AI camera (`IO9` TX / `IO10` RX + common `GND`) and forwards over BLE |
| Next page | `GPIO 16` | Moves to the next page of tiles |
| End / Reject call | `GPIO 40` | Declines ringing calls via optional Notification Access (`CallNotificationService`, WhatsApp call alerts only) or hangs up active calls via Accessibility / Notification Access |
| Accept / Answer call | `GPIO 41` | Answers incoming calls via optional Notification Access (`CallNotificationService`, WhatsApp call alerts only) with Accessibility fallback |
| SOS button | `GPIO 42` | Triggers the configured SOS call, optional SMS/location, and history entry while on TapCall's home screen |

---

## Project Structure

```text
tapcall-2/
├── lib/
│   ├── main.dart            # App entry, theme setup, and splash wiring
│   ├── splash.dart          # Theme-aware monochrome forming-logo splash overlay
│   ├── home.dart            # 3-tile home screen, pagination, and navigation
│   ├── contact_tile.dart    # Unified Contact / Utility tile model & card UI
│   ├── caregiver.dart       # Settings sub-pages (lock, appearance, speech, SOS, stand, weather)
│   ├── settings_hub.dart    # Multi-layer Settings hub
│   ├── permissions.dart     # Centralized Permissions management sub-page
│   ├── sos_log_view.dart    # SOS history storage, retention pruning, and UI
│   ├── fall_detection.dart  # Carried 50Hz MLP / threshold-only classifier & vision prototype
│   ├── fall_monitor.dart    # Fall detection state, native bridge & 30-day history
│   ├── fall_settings.dart   # Fall Detection (Experimental) settings, readiness & telemetry UI
│   ├── fall_alert.dart      # Full-screen cancelable SOS countdown overlay
│   ├── checkin.dart         # Daily prompt times, confirmations and alert deadlines
│   ├── morning_briefing.dart # Local and personalized check-in greetings
│   ├── speech_subtitle.dart # Scrollable speech captions
│   ├── ai_voice.dart        # Local-first voice command parser & optional external LLM client
│   ├── voice_profiles.dart  # AI assistant profiles, tone presets & speech categories
│   ├── voice_settings.dart  # AI Assistant privacy, profiles & safeguard settings UI
│   ├── voice_sheet.dart     # Voice assistant test/simulation sheet
│   ├── ui_sheets.dart       # Unified frosted sheets, dialogs & keyboard-safe inset padding
│   ├── avatar.dart          # Contact avatar display & geometric shape selector
│   ├── photo_cropper.dart   # Interactive pan/zoom contact photo cropper
│   ├── calling.dart         # WhatsApp call bridge & provider interface
│   ├── board.dart           # Bluetooth Call Stand protocol & reconnect logic
│   ├── contacts.dart        # Local contact storage & number normalization
│   ├── weather.dart         # Current conditions in Hong Kong or at an approximate location
│   ├── preferences.dart     # Persistent settings & appearance state
│   └── words.dart           # EN / 繁體中文 / 简体中文 localization helpers
├── android/app/src/main/kotlin/com/tapcall/
│   ├── MainActivity.kt      # WhatsApp shortcut lookup, permissions, and method channels
│   ├── CallServices.kt      # Optional Notification Access (incoming Answer/Reject) & Accessibility services (hang-up, video confirm & auto-return)
│   ├── DeviceTools.kt       # Offline TTS engine, volume, wake, and permission checks
│   ├── FallClassifier.kt    # Native 50Hz accel-only MLP & threshold-only classifier
│   ├── FallMonitorService.kt# Native Android health foreground service for background/lock-screen IMU
│   ├── FallSensors.kt       # Front-camera silhouette adapter for Stand Vision prototype
│   ├── FallVoice.kt         # On-device voice cancellation recognizer ("I'm OK")
│   ├── SosSms.kt            # Background SMS submission
│   ├── VoiceInput.kt        # Android speech recognizer bridge with N-best candidates
│   └── WeatherLocation.kt   # Device location lookup for SOS & local weather
├── tools/
│   ├── phone_fall/          # Motion Replay, USB companion and public-data evaluation
│   └── fall_detection_colab.ipynb # Shareable Colab pipeline for training & exporting MLP weights
├── firmware/
│   ├── WIRING.md            # Step-by-step GPIO wiring diagrams, voltage notes & troubleshooting
│   ├── platformio.ini       # ESP32-S3 PlatformIO configuration
│   ├── src/main.cpp         # Call Stand BLE firmware, UART2 vision bridge & pin mappings
│   ├── src/inputs.h         # Debounce, input state handling & UART FALL:<score> parser
│   ├── test/stress.cpp      # Firmware input & UART parser unit tests
│   └── k230/                # K230 edge-AI pose fall detector, CanMV IDE bundle & Mac simulator
└── test/                    # Flutter unit and widget test suites
```

---

## Development & Installation

### Requirements
- **Flutter** (Dart SDK) + **Android SDK** + **JDK 21**
- **PlatformIO IDE** (optional, for building/flashing `firmware/` to an ESP32-S3-DevKitC-1)

### Run on an Android Phone (USB Debugging)
```sh
flutter pub get
flutter analyze
flutter test
flutter run
```
Or open the repository root in **VS Code**, open [lib/main.dart](lib/main.dart), select your connected Android phone in the bottom-right status bar, and press **F5**.

### Build a Release APK
```sh
flutter build apk --release --split-per-abi
```
Install the APK matching your device architecture (typically `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`):
```sh
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```
*(Release builds use the local test signing key by default; configure a production signing key before public distribution.)*

### Flash the ESP32-S3 Firmware
Open the `firmware/` folder in VS Code with the **PlatformIO IDE** extension, connect the ESP32-S3 via its USB-to-UART port, and click **Build** or **Upload**.

---

## Feature guides on `main`

| Feature | Behavior | Guide |
| --- | --- | --- |
| Voice assistant | Local commands, optional LLM profiles and hands-free listening | [Guide](EXPERIMENTAL_VOICE_AI.md) |
| Fall detection (experimental) | Carried phone motion monitoring and Call Stand vision | [Guide](EXPERIMENTAL_FALL_DETECTION.md) |
| Phone IMU demo | Motion Replay, USB Live and false alarm analysis | [Setup](tools/phone_fall/README.md) · [Evaluation](tools/phone_fall/LIVE.md) |
| Medication reminders | Scrollable medication list on page 0, one-tap logging and optional caregiver SMS on skip | [Guide](EXPERIMENTAL_MEDICATION.md) |
| Scheduled check-ins | Confirm with **I'm OK** or use **Call SOS** for help. Only confirmation resets the alert timer. | [Guide](EXPERIMENTAL_CHECKIN.md) |
| Family messaging | Senior and caregiver roles, queued messages, local read-aloud and confirmation receipts | [Demo and deployment](cloud/README.md) |
| Check-in greetings | Time and weather greetings after confirmation, with optional LLM personalization | [Guide](EXPERIMENTAL_MORNING_BRIEFING.md) |

**Settings → Voice Assistant → Show response subtitles** controls captions for replies, greetings, time and weather. Long captions scroll and stay on screen until two seconds after speech ends. Page changes have no captions.

## Separate experiments and reports

The original [morning briefing experiment](https://github.com/vsd412/tapcall-2/tree/experimental/morning-briefing) includes a standalone tile and morning schedule. The integrated greeting on `main` runs after a confirmed check-in.

| Branch | Feature | Guide |
| --- | --- | --- |
| [`experimental/smartwatch-companion`](https://github.com/vsd412/tapcall-2/tree/experimental/smartwatch-companion) | Universal smartwatch notification actions (check-in, ring phone, opt-in SOS) | [Guide](https://github.com/vsd412/tapcall-2/blob/experimental/smartwatch-companion/EXPERIMENTAL_SMARTWATCH.md) |
| [`experimental/caregiver-web-dashboard`](https://github.com/vsd412/tapcall-2/tree/experimental/caregiver-web-dashboard) | Built-in LAN Caregiver Web Dashboard with 6-digit PIN | [Guide](https://github.com/vsd412/tapcall-2/blob/experimental/caregiver-web-dashboard/EXPERIMENTAL_WEB_DASHBOARD.md) |
| [`experimental/photo-memory-frame`](https://github.com/vsd412/tapcall-2/tree/experimental/photo-memory-frame) | Standby family photo frame + giant clock & weather | [Guide](https://github.com/vsd412/tapcall-2/blob/experimental/photo-memory-frame/EXPERIMENTAL_PHOTO_FRAME.md) |
| [`experimental/family-voice-notes`](https://github.com/vsd412/tapcall-2/tree/experimental/family-voice-notes) | Family messages with big unread popup & TTS playback | [Guide](https://github.com/vsd412/tapcall-2/blob/experimental/family-voice-notes/EXPERIMENTAL_VOICE_NOTES.md) |
| [`experimental/code-audit-report`](https://github.com/vsd412/tapcall-2/tree/experimental/code-audit-report) | Engineering code audit & SOS GPS diagnosis report | [Report](https://github.com/vsd412/tapcall-2/blob/experimental/code-audit-report/AUDIT_REPORT.md) |

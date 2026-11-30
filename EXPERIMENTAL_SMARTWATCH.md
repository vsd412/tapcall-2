# Experimental: Smartwatch Companion (`experimental/smartwatch-companion`)

This experimental branch adds **universal smartwatch companion controls** to TapCall—specifically engineered to work on a **Huawei Smartwatch** (as well as Wear OS, Xiaomi Watch, Amazfit, and Garmin) **without requiring proprietary vendor SDK approval**.

---

## Why Android Notification Actions (and Huawei Security Boundaries)

Huawei smartwatches (HarmonyOS / LiteOS) encrypt raw Bluetooth sensor streams (accelerometer, real-time heart rate) behind **Huawei Health**'s private protocol. Direct third-party access via Huawei Wear Engine / Health Kit requires enterprise developer qualification, app review, and a separate HarmonyOS watch app.

Instead, this branch uses **standard Android Notification Actions (`Notification.Action` + `BroadcastReceiver`)**, which Android and **Huawei Health (`华为运动健康`)** automatically mirror to the watch with zero enterprise approval:
- TapCall posts a wearable-friendly notification with clear action buttons.
- The watch vibrates and displays the buttons right on the senior's wrist.
- Tapping a button on the watch sends the action back to TapCall on the phone (even if TapCall is in the background, events are safely queued and drained on resume).

---

## Supported Watch Actions

1. **I'm OK (`我很好`):** Records a wrist check-in in TapCall's Watch History and dismisses the notification.
2. **Ring Phone (`找手机`):** Plays a loud spoken prompt on the phone (*"TapCall phone is right here!"*) if the senior misplaced the phone around the house (toggleable in Settings).
3. **Need Help — SOS (`需要帮助`):** **Off by default** for safety. When explicitly enabled by a caregiver, tapping **Need Help** on the watch opens TapCall's SOS confirmation prompt and logs the request.

---

## How to Test on a Huawei Smartwatch + Redmi Phone

1. Pair your Huawei Watch with your Android phone in **Huawei Health (`华为运动健康`)**.
2. In Huawei Health, go to **Devices → Your Watch → Notifications (`消息通知`)** and turn ON notifications for **TapCall**.
3. Open **TapCall → Settings → Permissions** and grant **Notifications (`通知权限`)**.
4. Open **TapCall → Settings → Smartwatch Companion (`智能手表联动`)**:
   - Turn ON **Enable companion**.
   - Tap **Send Check-In Ping to Watch** or **Send Quick Control Card to Watch**.
   - Raise your Huawei Watch, tap **I'm OK** or **Ring Phone**, and verify the action appears in **Watch history** (and speaks aloud for **Ring Phone**).
5. You can also test on an emulator without a watch using **Simulate watch "I'm OK"** and **Simulate watch "Find Phone"**.

---

## Future Roadmap
- **Android Health Connect:** Optional read-only integration for passive daily step count and resting heart-rate summaries once synced by Huawei Health (note: Health Connect sync is periodic rather than real-time, so it complements—rather than replaces—live emergency features).

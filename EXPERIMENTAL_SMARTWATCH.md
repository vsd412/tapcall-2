# Experimental: Smartwatch Companion (`experimental/smartwatch-companion`)

This experimental branch adds **universal smartwatch companion controls** to TapCall—engineered to work across mainstream Android-paired smartwatches **without requiring proprietary vendor SDK or enterprise approval**.

---

## Why Standard Android Notification Actions

Many smartwatches encrypt raw Bluetooth sensor streams (accelerometer, real-time heart rate) behind proprietary companion-app protocols, and vendor wearable SDKs typically require enterprise developer review plus a separate watch-side app.

Instead, this branch uses **standard Android Notification Actions (`Notification.Action` + `BroadcastReceiver`)**, which Android and smartwatch companion apps automatically mirror to the wrist:
- TapCall posts a wearable-friendly notification with clear action buttons.
- The watch vibrates and displays the buttons right on the senior's wrist.
- Tapping a button on the watch sends the action back to TapCall on the phone (even if TapCall is in the background, events are safely queued and drained on resume).

---

## Supported Watch Actions

1. **I'm OK (`我很好`):** Records a wrist check-in in TapCall's Watch History and dismisses the notification.
2. **Ring Phone (`找手机`):** Plays a loud spoken prompt on the phone (*"TapCall phone is right here!"*) if the senior misplaced the phone around the house (toggleable in Settings).
3. **Need Help — SOS (`需要帮助`):** **Off by default** for safety. When explicitly enabled by a caregiver, tapping **Need Help** on the watch opens TapCall's SOS confirmation prompt and logs the request.

---

## How to Test on a Paired Smartwatch + Android Phone

1. Pair your smartwatch with your Android phone via its companion app.
2. In the watch companion app's **Notifications** settings, enable notifications for **TapCall**.
3. Open **TapCall → Settings → Permissions** and grant **Notifications (`通知权限`)**.
4. Open **TapCall → Settings → Smartwatch Companion (`智能手表联动`)**:
   - Turn ON **Enable companion**.
   - Tap **Send Check-In Ping to Watch** or **Send Quick Control Card to Watch**.
   - Raise your watch, tap **I'm OK** or **Ring Phone**, and verify the action appears in **Watch history** (and speaks aloud for **Ring Phone**).
5. You can also test on an emulator without a watch using **Simulate watch "I'm OK"** and **Simulate watch "Find Phone"**.

---

## Future Roadmap
- **Android Health Connect:** Optional read-only integration for passive daily step count and resting heart-rate summaries synced from wearable companion apps (note: Health Connect sync is periodic rather than real-time, so it complements—rather than replaces—live emergency features).

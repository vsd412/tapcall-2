# TapCall for Android · ARM64 preview

**[Download TapCall-arm64.apk](https://github.com/vsd412/tapcall-2/raw/refs/heads/android-preview/TapCall-arm64.apk)** · [SHA-256](TapCall-arm64.apk.sha256) · [Source at 101975e](https://github.com/vsd412/tapcall-2/tree/101975e23308781b3d43951f34a791a1a448276b)

This preview includes family and caregiver roles, the voice assistant, medication reminders, daily check-ins and experimental phone and camera fall detection.

## Install on a phone

1. Download the APK on a 64-bit ARM Android phone and open it with the Android package installer.
2. Keep the older preview installed if you still need its data. The Android package changed from `com.tapcall.two` to `com.tapcall`. Both icons say **TapCall**. The new installation starts with its own contacts, settings and permissions.
3. Hold the settings icon for two seconds, then open **Family & caregiver mode**. Keep the senior phone in senior mode. On a separate phone, select **Use this phone as caregiver** and confirm the switch.

## 在手機上安裝

1. 在 ARM64 Android 手機上[下載 APK](https://github.com/vsd412/tapcall-2/raw/refs/heads/android-preview/TapCall-arm64.apk)，開啟下載的檔案，按「安裝」，再按「開啟」。
2. 舊版和新版都叫 TapCall，可以同時保留。聯絡人、設定和權限不會自動轉移，請保留仍在使用的舊版。
3. 長者手機維持原有模式。要查看照護者主頁，請在另一部手機長按右上角的設定圖示兩秒，再選「家人與照護者模式 → 此手機用作照護者端」。

## Family messaging

You can switch roles and explore the caregiver dashboard. This public build has no Firebase project configured. Pairing, sending messages, delivery receipts and push notifications require a separate [family service setup and client build](https://github.com/vsd412/tapcall-2/blob/101975e23308781b3d43951f34a791a1a448276b/cloud/README.md). The guide also covers the two-phone USB demo with a local emulator.

公開預覽版可切換角色及查看照護者主頁。兩部手機配對、留言、回執和推送通知需要另行設定家人服務並編譯用戶端。

## Build details

- TapCall 2.2.1 · Android version code 2006 · `arm64-v8a` · Android 7.0 or later
- Flutter 3.50.1, release mode, signed with the project's local test key for preview use
- Built from a clean copy of the linked source without local service configuration

```sh
flutter pub get --enforce-lockfile
flutter build apk --release --split-per-abi --target-platform android-arm64 --build-number 6 --no-pub
```

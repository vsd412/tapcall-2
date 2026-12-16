# TapCall 2.2.3 · Android ARM64

**[Download TapCall-arm64.apk](https://github.com/vsd412/tapcall-2/raw/refs/heads/android-preview/TapCall-arm64.apk)** · [SHA-256](TapCall-arm64.apk.sha256) · [Source at d02922d](https://github.com/vsd412/tapcall-2/tree/d02922d03736bda371e7adc3fd29886efc2607fc)

Install this update on **both** phones. It uses the same package and signing key as build 2007. If you still use the older `com.tapcall.two` preview, keep it installed until you have copied what you need. That app has separate data and permissions.

## Pair a K230 camera

Use the [matching camera programs](https://github.com/vsd412/tapcall-2/releases/download/exhibition-kit-2026-12-17/TapCall-K230-2.2.3.zip). On the same trusted Wi-Fi, open **Settings → Fall Detection (Experimental) → SOS video and messaging → Pair camera**. Enter the camera IP. When both labels match, hold KEY on the camera for two seconds and release. Existing pairings can reuse the saved key. Sharing video after SOS requires separate authorization.

手机和相机连接同一可信 Wi-Fi。在「摔倒检测（实验）→ 求助视频与消息 → 配对相机」输入 IP。看到两边标识一致后，长按相机 KEY 两秒，再松开。无需输入配对码。

手機和相機連接同一可信 Wi-Fi。在「跌倒偵測（實驗）→ 求救影片與訊息 → 配對相機」輸入 IP。標記相同時長按相機 KEY 兩秒再放開。毋須輸入配對碼。

## Pair two phones over local Wi-Fi

1. Join the same private Wi-Fi or connect one phone to the other’s hotspot. No internet, computer, USB or cloud setup is required.
2. Hold the settings icon for two seconds on each phone and open **Family & caregiver mode**. Check that both show **Local Wi-Fi**.
3. On the senior phone, tap **Create invitation**. The 12 digits are valid for ten minutes. Leave the senior phone in senior mode, even if its role switch is disabled.
4. On the other phone, choose **Use this phone as caregiver** and confirm. Enter the 12 digits and tap **Request pairing**.
5. Compare the six digits on both phones. If they match, tap **Digits match, pair now** on the senior phone. Otherwise cancel.
6. Return to the senior home screen. Send a test message from the caregiver phone. The senior can tap **Read aloud** and **I got it**. The caregiver sees each receipt separately.

Keep both apps open. Unpairing, losing the connection or restarting the app clears the local session and messages. Use a new code to reconnect. Guest networks can block direct communication. Try a phone hotspot if pairing fails.

## 本地 Wi-Fi 配對

兩部手機都要安裝此版本。可直接更新 2007 版。舊版 `com.tapcall.two` 的資料及權限獨立，請先保留仍在使用的舊版。

1. 兩部手機連接同一個私人 Wi-Fi，或讓其中一部連接另一部的手機熱點。毋須上網、電腦、USB 或雲端設定。
2. 分別長按設定圖示兩秒，開啟「家人與照護者模式」，確認兩邊均顯示「本地 Wi-Fi」。
3. 長者手機按「產生邀請碼」。12 位數字有效期為 10 分鐘。長者端無須切換角色。
4. 另一部手機按「此手機用作照護者端」並確認切換，輸入 12 位邀請碼，再按「申請配對」。
5. 核對兩邊的 6 位數字。相同才在長者手機按「號碼相同，確認配對」，否則請取消。
6. 長者手機返回主畫面，照護者手機傳送測試留言。長者可按「朗讀留言」及「我收到了」，照護者可查看各項回執。

請保持兩部手機的應用程式開啟。解除配對、斷線或重啟應用程式後會清除本地配對及留言，請重新產生邀請碼。若訪客網絡阻止裝置互連，請改用手機熱點。

## Preview limits

Use fictional messages for demos. Local mode supports private IPv4 networks with matching first two address octets and direct TCP port 39463 access. The app keeps the pairing and messages in memory. Cloud delivery, push, offline sync and overdue alerts require a [separate service configuration](https://github.com/vsd412/tapcall-2/blob/d02922d03736bda371e7adc3fd29886efc2607fc/cloud/README.md). Do not rely on family messaging for urgent help.

Android 7.0 or later · arm64-v8a · version code 2008 · Flutter 3.50.1 release build signed with the project's local test key. Built without a Firebase project.

```sh
flutter pub get --enforce-lockfile
flutter build apk --release --split-per-abi --target-platform android-arm64 --no-pub
```

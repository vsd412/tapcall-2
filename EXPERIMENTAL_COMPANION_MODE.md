# Caregiver Companion Mode

One TapCall installation remembers which role to open. **Senior Mode** is the default and provides the existing home buttons, Call Stand controls and SOS flow. **Caregiver Mode** opens a dashboard for viewing another phone and sending a family notice. Each phone keeps its own contacts and settings.

## Try it on one phone

1. Open **Settings** on the senior home screen. If Elderly Lock is enabled, hold the settings button for the configured duration.
2. Choose **App Mode (Senior / Caregiver)** and confirm **Switch to Caregiver Mode**.
3. **Demo Preview** starts automatically on an unconfigured phone. Explore two pages of sample buttons, copy the sample SOS map link or send a family notice. Demo notices appear in the local feed for the current preview session.
4. Use **Switch to Senior Mode** in the top bar and confirm to return to your home buttons.

## Connect two phones

On the senior phone, run the separate `experimental/caregiver-web-dashboard` build, enable its LAN dashboard and keep TapCall in the foreground. Connect both phones to the same trusted Wi-Fi network.

On the caregiver phone, open **Connection settings**, turn off **Demo Preview**, and enter the URL shown by the senior phone (for example, `http://192.168.1.42:8765`) and its six-digit PIN. **Test & connect** verifies the status response before saving. Use **Refresh** to read the latest snapshot. A rejected PIN requires checking the digits on the senior phone. For a connection error, check the displayed address, Wi-Fi and dashboard switch.

| Request | Purpose |
| --- | --- |
| `GET /api/status` | Call Stand connection, Elderly Lock, language, theme and button count |
| `GET /api/contacts` | Contacts and utility buttons in home-screen page and slot order |
| `GET /api/sos` | Recent alerts with timestamps and available coordinates |
| `POST /api/notice` | JSON fields `sender` (1–40 characters) and `message` (1–400 characters) |

Every live request carries the PIN in the `X-TapCall-Pin` header. The app masks the PIN during entry and stores it in local SharedPreferences. The dashboard server uses plain HTTP, so use a trusted LAN. An open family notice on the senior screen must be dismissed before another can be delivered.

## Experimental limits

This branch implements the companion client. Live use requires a reachable senior phone running the dashboard server. Data refreshes on entry, connection changes and manual refresh. SOS history is a snapshot, without push alerts or background monitoring. A cloud relay for remote access is a future roadmap item.

# Local caregiver web dashboard

TapCall serves a small web page directly from the senior’s phone. A caregiver can use a current browser on iPhone, Mac, Windows, or Android on the same home Wi-Fi. The dashboard needs no second app, account, cloud hosting, or internet connection. Opening a Google Maps link is optional and sends the selected coordinates to Google.

## Try it at home

1. Connect both devices to the same trusted Wi-Fi. Keep TapCall open on the senior’s phone.
2. Open **Settings → Web Dashboard**. If Elderly Lock is on, hold the settings button for the configured duration.
3. Tap **Test Incoming Notice** to preview the large message. With Spoken Feedback enabled, the phone also reads it aloud. Tap **Done** to dismiss it.
4. Enable **Local Web Dashboard** and use **Copy URL**. On the caregiver’s device, open the exact address shown, including `http://` and the port, for example `http://192.168.1.42:8765`. Enter the six-digit PIN shown on the phone.
5. Return TapCall to its home buttons. In the browser, check the Call Stand status, page and slot assignments, and recent SOS entries. The visible page refreshes every five seconds.
6. Enter a sender name and a short message, then select **Send to Senior’s Screen**. The message stays on screen until dismissed. A second notice can be sent after dismissal.
7. Turn the dashboard off and close the caregiver’s browser tab when finished.

If the page fails to open, check the displayed address and the **Running** status. Guest Wi-Fi may isolate devices from one another. If the phone changes networks, toggle the dashboard off and on to bind its new address.

## Access and data

The listener starts off. Settings binds it to a detected Wi-Fi IPv4 address on port 8765. The Dart service also accepts an explicit address and port, including IPv4 loopback and port 0. Hiding or closing TapCall stops the listener. Returning to the app requires enabling it again.

TapCall generates the PIN with a secure random generator and keeps it in memory for the app session. The caregiver can replace it with six digits, including leading zeroes, or regenerate it. The browser keeps it in page memory and sends it in the `X-TapCall-Pin` header on each API request. Refreshing the tab requires entering it again. Changing the PIN invalidates the old value immediately. After ten failed checks in a one-minute window the API returns 429 until the window expires.

HTTP carries the PIN, messages, and responses in cleartext. Use trusted home Wi-Fi and leave router port forwarding disabled. Anyone with network access and the PIN can read the dashboard and send a notice.

| Method and path | Result |
| --- | --- |
| GET / and GET /dashboard.js | Public sign-in shell and local browser script |
| GET /api/status | Stand connection, effective locale and theme, lock state and hold seconds, home-button count |
| GET /api/contacts | Ordered contacts and utility tiles with one-based page and slot, name, and contact number where applicable |
| GET /api/sos | Up to 50 retained events, newest first, with UTC time and optional coordinates |
| POST /api/notice | Accepts JSON such as `{"sender":"Lin","message":"I’ll visit after lunch."}`. Returns `{"sent":true}` after the app accepts the notice |

All four API endpoints require the PIN. Missing or incorrect credentials return 401. Notices require `Content-Type: application/json`, a sender of 1–40 characters, and a message of 1–400 characters after trimming (measured in UTF-16 code units). Invalid fields return 400, unsupported content types return 415, bodies over 4 KiB return 413, and an existing open notice returns 409. Delivery confirms the popup was requested. Audible playback depends on the phone’s speech settings, TTS engine, and volume.

## Scope of the experiment

The phone hosts the page while TapCall is in the foreground. Messages are transient, and the viewer uses the existing on-device contact order and SOS retention policy. A remote companion mode would require authenticated pairing and a secure relay or companion app for use away from home. Those are future design options.

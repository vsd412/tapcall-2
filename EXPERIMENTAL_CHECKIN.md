# Daily Check-In & Inactivity Guardian

TapCall records home-screen touches and call attempts. Each starts a fresh inactivity window. The optional **I'm OK** tile lets the resident explicitly check in and see today’s check-in time. The matching stand button does the same. Passive activity updates the last-seen time without marking a manual check-in.

## From inactivity to a local alert

1. In **Settings → Daily Check-In**, turn on monitoring and choose an inactivity threshold (6, 12, 18, or 24 hours). Monitoring defaults to off and the threshold defaults to 12 hours.
2. When the threshold expires, TapCall opens a full-screen prompt and speaks in the selected language if spoken feedback is enabled. **I'm OK** or stand button 1 dismisses it. **Call SOS** starts the existing SOS flow immediately.
3. After 5, 15, or 30 minutes without a response (default 15), TapCall logs an inactivity alert. The optional SMS simulation writes a local debug log without contact details. No check-in SMS is sent. Further alerts wait for new activity.
4. The settings page shows the latest activity source and time. The local 30-day history records manual check-ins, prompts and alerts. An alert entry records the timeout, regardless of SMS delivery.

## Demo

Open **Settings → Contacts & Home Buttons → Add utility → I'm OK** to place the tile. Tap it or press its stand button to hear confirmation and see today’s time.

Open **Settings → Daily Check-In → Simulate Inactivity Prompt** to skip the inactivity threshold. Try **I'm OK**, then repeat and press button 1 on the connected stand. For a timeout demo, choose **5m** and leave the prompt unanswered. SMS is off by default. A practice timeout does not suppress the next regular alert. The SOS button still initiates the normal emergency flow.

## Operating limits

Timers run while TapCall is in the foreground. On resume or relaunch, TapCall checks the saved timestamps. An overdue inactivity window opens a prompt with its full grace period. An already-issued prompt whose grace period expired can escalate immediately. Android WorkManager is a possible future background watchdog.

PIR input is temporarily disabled. Movement does not wake the phone, reset inactivity, or dismiss a prompt. This experiment supplements personal check-ins and cannot establish a resident’s condition.

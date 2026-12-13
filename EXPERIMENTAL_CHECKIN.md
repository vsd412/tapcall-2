# Scheduled safety check-ins

Open **Settings → Daily Check-In**. The feature starts off. Tap a time to edit it or use **Add time** for more daily prompts. The default is 09:00 local time. **Alert after** accepts a whole number of hours from 1 to 8760 and defaults to 24.

## Confirmation and timeout

- The timer starts when monitoring is enabled. Each **I'm OK** response or Call Stand button 1 on a real prompt starts a fresh window.
- The two actions are **I'm OK** and **Call SOS**. SOS leaves the deadline unchanged. The preview only offers **I'm OK** and never records a check-in.
- Phone touches, calls, medication responses and motion cannot confirm safety. PIR input remains paused.
- Prompt times and the timeout are independent. Pick a timeout longer than the largest gap between prompts to leave time to respond. Changing the timeout changes the deadline for the current window, so shortening it can trigger an immediate alert.
- Prompts appear in the foreground. On resume, missed times collapse into one prompt. The app keeps 30 days of local history. Clearing history preserves the active window.

## Spoken greeting

Open [**Check-in greeting**](EXPERIMENTAL_MORNING_BRIEFING.md) to preview a time and weather greeting after confirmation. Local presets are the default. You can also choose a saved LLM profile or give it a separate greeting personality. The timer resets independently of weather and speech.

## Caregiver SMS

Add contacts in **Settings → Contacts & Home Buttons**. Expand **Caregivers** in Daily Check-In and select one or more contacts. Simulation is the default. Enable **Send real SMS** and grant SMS permission to use the phone's default SMS SIM. Changing the recipient list switches the feature back to simulation. Medication alerts have separate selections.

Android schedules a wake-up alarm for the deadline and restores it after reboot. Power management can delay it. Force-stopping the app can prevent delivery until it runs again. Each window allows one submission attempt per selected number. A simulated or failed alert is never replayed automatically. A submitted message does not confirm delivery. SMS requires service and carrier charges may apply.

The previous inactivity experiment's home tile and passive timers are retired. The new schedule must be enabled explicitly. Existing check-in history is retained.

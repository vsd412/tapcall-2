# One-tap medication reminders

## Set up the home screen

Open **Settings → Medication Reminders → Add reminder**. Enter the name, the dose including its unit, and the daily time. Create a separate entry for each scheduled dose. Two entries with the same name have independent records. The app displays the entered dose without inferring missing units.

- **Show on home screen** controls each entry. Turning off its schedule also hides the card.
- **Full medication page** combines three slots into one scrollable page after the regular pages. The first three cards have numbered Call Stand controls. Use touch for additional entries. A stand key is ignored when its card is scrolled out of view.
- Turn off **Full medication page** to append individual cards in time order to the normal three-slot layout. The old generic checklist tile is removed on upgrade.

## Respond to a reminder

Tap a home card once to record that dose as taken. A completed card shows its status for the rest of the local day. On a full-screen prompt, **Taken** or stand button 1 records a dose. **Remind me in 10 min** or button 2 snoozes it. **Skip this dose** records a separate skipped status and stops reminders for that dose today.

If **Missed after** is enabled, passing that interval without a response records a missed check-in. A snooze does not extend this deadline. Missed entries allow a later response. The optional missed-check log stays local. The app retains 30 days of history. Clearing visible history preserves today's progress and prevents duplicate alerts.

## Skipped dose SMS

Select one or more contacts under **Caregivers** in Medication Reminders. **Send real SMS** requires explicit opt-in and SMS permission. Changing recipients restores simulation mode. A skip includes the medication name and scheduled time in the SMS. The dosage and phone numbers are excluded from diagnostic logs. The app records the skip before attempting submission. It does not retry failed attempts or guarantee delivery. Carrier charges may apply.

**Simulate Reminder Now** uses an independent practice record and never sends SMS. Scheduled alerts use local time while the app is in the foreground. On resume, the app checks today's pending reminders. Snoozes end at midnight. A check-in records a response and cannot verify that a dose was taken.

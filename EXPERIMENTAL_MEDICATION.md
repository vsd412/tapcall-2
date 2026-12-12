# One-tap medication reminders

## Set up the home screen

Open **Settings → Medication Reminders → Add reminder**. Enter the name, the dose including its unit, and the daily time. Create a separate entry for each scheduled dose. Two entries with the same name have independent records. The app displays the entered dose without inferring missing units.

TapCall opens on regular page 1. Tap the left arrow or swipe right to open the medication list on page 0. Swipe up or down to see more entries. The list grows without shrinking the cards. Tap the right arrow or swipe left to return to page 1.

- **Show in medication list** controls each entry. Turning off its schedule also hides the card.
- The Call Stand can turn pages. Only touch can mark a dose on page 0. All other stand buttons are ignored on the list.
- Home retains the current page when the stand disconnects or retries. Automatic retries are silent. Tap the offline badge to see connection progress.

## Respond to a reminder

Tap a medication card once to record that dose as taken. A completed card shows its status for the rest of the local day. On a full-screen prompt, **Taken** records a dose and **Remind me in 10 min** snoozes it. On regular pages, stand buttons 1 and 2 also perform those actions during the prompt. **Skip this dose** records a separate skipped status and stops reminders for that dose today.

If **Missed after** is enabled, passing that interval without a response records a missed check-in. A snooze does not extend this deadline. Missed entries allow a later response. The optional missed-check log stays local. The app retains 30 days of history. Clearing visible history preserves today's progress and prevents duplicate alerts.

## Skipped dose SMS

Select one or more contacts under **Caregivers** in Medication Reminders. **Send real SMS** requires explicit opt-in and SMS permission. Changing recipients restores simulation mode. A skip includes the medication name and scheduled time in the SMS. The dosage and phone numbers are excluded from diagnostic logs. The app records the skip before attempting submission. It does not retry failed attempts or guarantee delivery. Carrier charges may apply.

**Simulate Reminder Now** uses an independent practice record and never sends SMS. Scheduled alerts use local time while the app is in the foreground. On resume, the app checks today's pending reminders. Snoozes end at midnight. A check-in records a response and cannot verify that a dose was taken.

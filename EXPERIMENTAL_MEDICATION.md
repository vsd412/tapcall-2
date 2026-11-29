# Medication & routine reminders

TapCall can give a spoken reminder for a named daily task, such as a breakfast pill or an evening walk. A senior who keeps the phone on its Call Stand can check in with a familiar physical button. The caregiver can review the time of each response on the phone.

## Try it now

1. Open **Settings → Medication Reminders** (Experimental). Use the configured Settings hold if Elderly Lock is on.
2. With an empty list, tap **Simulate Reminder Now** for a sample. For a named reminder, tap **Add reminder**, enter the medication or routine name, select its daily time, and optionally add a dosage note. Save and tap **Simulate Reminder Now** on its card.
3. The full-screen alert shows the name, note, and scheduled time. With Spoken Feedback enabled, TapCall reads the reminder using the existing offline voice settings in English, Traditional Chinese, or Simplified Chinese.
4. Tap **Taken** or press **Contact 1** on the connected stand. TapCall records the check-in, speaks a confirmation, and closes the alert. **Remind me in 10 min** and **Contact 2** snooze the reminder. A simulated check-in on a saved reminder affects that reminder’s real progress for today. The empty-list sample appears in history and adds no daily schedule.
5. To show progress on the home screen, open **Settings → Contacts & Home Buttons → Add utility → Medications**. Move it to the desired slot. Its count includes enabled reminders only. Opening it announces the next outstanding reminder, or that everything is complete. Each outstanding checklist row has a **Taken** button.

## Timing and history

TapCall checks the phone’s local date and time at startup, on return to the foreground, and every 15 seconds while a reminder is enabled or a sample snooze is pending. A reminder whose time has passed can appear on return to the app. Alerts appear one at a time. A check-in prevents further automatic reminders for that dose that day. Snoozing delays the next prompt by ten minutes. Disabling a schedule pauses its automatic prompts.

Schedules and timestamped check-ins are stored locally in SharedPreferences. The history includes taken, snoozed, and missed entries with the name at the time of the event. Old entries are pruned after 30 days. **Clear** empties the visible history while retaining the state needed for today’s progress, snoozes, and SMS duplicate suppression.

## Missed check-ins and SMS

Choose **Missed after** when editing each schedule. **Off** disables missed tracking for that reminder. With **15**, **30**, or **60** minutes selected, the first check after the deadline records a missed check-in if the senior has not selected Taken. The grace period starts at the scheduled time and continues during snoozes. The senior can still check in afterward.

For a caregiver text, choose a contact under **Settings → SOS Emergency**, enable **Notify SOS contact by SMS if a dose is missed** under Medication Reminders, and grant Android SMS access. At the deadline TapCall checks permission and submits a message naming the reminder through its existing SOS SMS service. The message asks the caregiver to check in. A missing response tells the caregiver only that TapCall has no confirmation.

TapCall saves the missed entry before submitting the text, so another check, history clear, or restart cannot submit it twice for that reminder and local day. Missing permission, a missing contact, interruption during submission, or a carrier failure can leave a missed entry without a delivered text. TapCall makes no automatic retries. Android needs a working default SMS SIM, and carrier charges may apply.

## Foreground experiment

Keep TapCall open and the phone awake for timely prompts. This version has no Android background alarm, notification, or lock-screen wake guarantee. Switching apps, locking the phone, Doze, or process termination can delay both the voice alert and the caregiver text. Checks resume for the **current local day**. Previous days are not backfilled, and a snooze or grace period extending past midnight expires with its scheduled day. A future background implementation would need Android alarm scheduling, permission and reboot handling, and device-level Doze testing.

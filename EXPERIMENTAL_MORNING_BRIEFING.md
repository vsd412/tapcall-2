# Check-in greetings

Open **Settings → Daily Check-In → Check-in greeting**. Use **Preview greeting** to hear the current draft and see the text. Tap **Save** to apply it. Leaving without saving discards edits.

A real **I'm OK** response, including Call Stand button 1 on the check-in prompt, saves the check-in and resets its alert timer immediately. The greeting follows independently. Opening the app, choosing SOS or practicing the check-in does not start a greeting. There is no additional morning schedule or home tile.

**Show response subtitles** in **Voice Assistant** also controls check-in greetings. The caption stays visible through playback and for two more seconds. Scroll to read a long reply or close the caption to keep listening without text.

## Local presets

Use **Local presets** to edit the check-in lines. Time and weather lines are shared with **Time & Weather**. The app uses the phone's time and the configured weather source. No LLM key is required. Add an optional personal message to the local greeting. The spoken text includes the date, time and available temperature and humidity readings. Suggestions cover clothing, water or bringing an umbrella. High humidity alone does not establish that it will rain.

Weather requires a network connection. The default source covers Hong Kong. For local weather, enable the location option in weather settings and grant approximate location access. Automatic greetings skip the location request if permission is missing. Without a usable reading, the app gives a time-based greeting and says weather is unavailable.

## Personalized LLM greeting

In **Voice Assistant → LLM AI Assistant**, select a saved profile and enable external chat. Greetings use that profile when **Use the LLM for other spoken feedback** is on. Turn it off to use local lines for all three features. There is no separate profile selection in the check-in menu.

- The selected service receives the local date and time, temperature, humidity and personality prompt. Keep personal information out of the prompt. The app does not attach contacts, coordinates, check-in history or the local greeting to the LLM request.
- Previews and automatic greetings share the voice assistant's daily limit. A request counts once it is reserved, even if the service fails.
- Missing profiles, disabled external access, exhausted limits, unavailable weather, request failures and invalid responses fall back to local presets. Generated replies cannot trigger calls or SOS.
- With speech off, automatic greetings are skipped. A manual preview still displays text. Closing the preview or leaving the app cancels pending playback.

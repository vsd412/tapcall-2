# Experimental AI assistant

Open **Settings → Voice Assistant**. The master switch enables the microphone buttons, typed commands and optional hands-free mode. Turning it off pauses the assistant and all automatic LLM use. The Home contact, SOS, time and weather buttons still work.

- **Local commands** can call a saved contact, confirm SOS, report the time or weather and respond to simple greetings, thanks and questions about well-being. In **Local presets → Daily conversation**, edit each language separately and save. With no internet, speech recognition depends on the phone’s offline language support. Fresh weather requires a connection.
- Say “Call Mary” to make an ordinary phone call or “Video call Mary” to start a video call. The app resolves names against saved contacts. An LLM cannot supply a phone number. The Home contact button continues to start a video call. Voice SOS uses local keywords and requires a tap on **Start SOS**.
- **LLM AI Assistant** adds personalized answers. The selected service receives the current utterance, possible alternate transcriptions, profile instructions, device time and any weather requested. Tap a saved profile on Home to speak to that assistant. Tap again to cancel. The default assistant uses the active profile when enabled.
- **Use the LLM for other spoken feedback** is on by default. Time and weather buttons and check-in greetings use the active profile and shared daily allowance. Turn it off for local presets while keeping LLM conversation. Failures and exhausted allowances fall back to local phrases.

Under **Settings → Voice Assistant**, spoken feedback and local commands share one speech language and voice tone preset. Choose **Follow app** to use the app language, or preview a specific language and tone.

## Saved AI assistants

Choose **Add AI Assistant**. Give each assistant a name, icon and color. Personality instructions guide the style of its replies. Select a language and an installed speech voice, adjust pitch and speed, and use **Preview Voice** before saving. Choose a voice tone preset or create a named custom tone with your preferred pitch and speaking rate.

In **Appearance & Personality**, choose a gallery photo and crop it with the contact photo cropper. Round and rounded-square shapes apply to photos and curated colored icons. Removing a photo restores the selected icon.

Enter the complete compatible chat completions endpoint and model name. Cloud API requires HTTPS and an API key. Local server mode accepts HTTP or HTTPS on localhost, private IPv4 addresses or a .local host, and permits an empty key. Use a trusted LAN with HTTP. Save the profile, accept the privacy notice and enable external chat. Test Connection sends a fixed test message. An existing saved connection becomes a profile automatically.

The senior can select an assistant above the microphone. Turning off external chat leaves the local assistant available while the master switch is on. Profiles stay saved. When external chat is enabled, request text and personality instructions go directly to the selected provider. The app team does not host, route, store or handle this data. Credentials stay on the phone. Billing and privacy terms are between you and the provider.

In Contacts & Home Buttons, select **Add utility → Voice Assistant**. With saved assistants, a centered picker offers the default assistant and each saved profile. Checked entries are already on the board. Repeat to give each assistant its own Home button. Activating a profile button by touch or Call Stand starts listening directly on Home with that profile.

## Advanced Settings

Expand **Advanced Settings** to check recognition support or enable hands-free listening. Select local commands for zero external turns, or select a saved profile. While the assistant screen is open, listening restarts after replies. Use Pause Listening to stop it. Keyboard mode, leaving the screen, and backgrounding the app stop listening.

Continuous listening increases battery use. TV, radio and nearby conversations can be transcribed and sent to the selected provider, consuming tokens quickly. Keep the wake phrase and daily limit enabled to reduce accidental charges. The default wake phrase is “Assistant” in English and “助手” in Chinese. Enter multiple wake phrases separated by /, for example “Assistant / Guide”. Chips preview the recognized phrases as you type. Submitting or leaving the field automatically formats spacing and removes duplicates. The selected assistant’s name also works. With local commands enabled, emergency SOS commands can reach the confirmation screen without a wake phrase.

The default daily limit is 30 external chat attempts across profiles. The counter resets each local calendar day. Once the limit is reached, local commands continue working. Provider charges depend on request and response length. Under **API Usage Safeguards**, type a daily external turn limit. Enter **0** for unlimited turns.

On the main menu, a compact speaker pill beside Settings shows the listening state without moving the three home tiles. Tap it to pause or resume. Say “Assistant, what time is it” in one breath, or say “Assistant” and wait for “Listening” and the **Speak…** indicator before giving the command. The second turn allows a longer pause. Silence returns the pill to standby. Enable **Show response subtitles** for assistant replies, check-in greetings, time and weather. Page changes stay audio-only. Scroll long replies or close a caption without stopping speech. Captions remain for two seconds after speech completes.

## Response speed and spoken feedback

In Settings → Voice Assistant, **Response speed** adjusts how long recognition waits after a pause and how soon hands-free standby listens again. Choose **Fast** for short pauses, **Balanced** (default), or **Slower** for longer pauses. Android speech services may vary in how they handle silence timing.

Under **Customize spoken items**, independently enable page numbers, time and weather buttons, assistant replies, and notices and lock hints. All four start enabled. Calls and SOS launch silently. Voice-triggered SOS still asks for confirmation, and missing permissions or call failures can still be announced. The master Spoken feedback switch preserves these choices when muted. Fall Detection prompts retain their independent behavior.

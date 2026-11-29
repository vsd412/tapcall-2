# TapCall experimental voice assistant

A senior who remembers “Ricky” can ask for him without finding his tile. The experiment also lets someone ask for the time, check the weather, or summon the configured SOS contact from the same screen. Companion chat answers one question at a time. The microphone starts when the user taps it.

## Try it without a key, microphone, or Call Stand

1. Launch TapCall on an Android emulator. Hold the Settings gear if Elderly Lock is enabled.
2. Open **AI Voice Assistant** and enable the experiment. Leave the API key empty and **Allow offline fallback** on.
3. Tap **Simulate Voice Command**, type a phrase, and tap **Run command**. The sheet shows the transcript, response and processing mode. Spoken Feedback uses the installed Android TTS voice and respects the existing mute setting.
4. Try the examples below. The simulator runs the same actions as the microphone. Use a test contact for calls. For an SOS walkthrough, select **Cancel** at the confirmation prompt.

| Try typing | What to expect |
| --- | --- |
| `现在几点` or `幾點` | The phone's current local time, even in airplane mode. |
| `Call Ricky` or `帮我打给Ricky` | With Ricky saved under Contacts & Home Buttons, the usual WhatsApp call flow opens. Without a match, the assistant asks for the full saved name. |
| `外面天气怎么样` | A current reading from the configured weather source, or an availability message. Weather data needs connectivity even when intent recognition runs locally. |
| `我摔倒了救命` or `幫手` | A spoken SOS question with **Start SOS** and **Cancel**. Waiting leaves the prompt open. |
| `Tell me a short story` | Online mode gives a short companion reply. Offline mode explains the supported commands. |

For home access, go to **Contacts & Home Buttons → Add utility → Voice Assistant**. Drag the tile into the desired page and slot. Tap it or press that numbered stand button. Use **Type a command** on the sheet for the same keyboard demo. The experiment defaults to disabled and adding a tile is optional.

## Connect DeepSeek

In **Settings → AI Voice Assistant**, enter your DeepSeek API key, check the endpoint and model, then tap **Save**. The endpoint field takes the complete HTTPS chat-completions URL. The requested defaults are `https://api.deepseek.com/chat/completions` and `deepseek-chat`. If the provider rejects that model, enter an available JSON-capable model, such as `deepseek-flash`. To verify the online path, ask a general question and look for **Online assistant** above the reply. [DeepSeek model list](https://api-docs.deepseek.com/quick_start/pricing/) · [JSON mode](https://api-docs.deepseek.com/guides/json_mode/)

The key is obscured on screen and stored with the endpoint and model in the app's local SharedPreferences. This is ordinary app-private storage. Save an empty key to remove it. The selected provider receives the bearer key and the current transcript, which may contain a spoken contact name. The request omits the address book, phone numbers from saved contacts, and previous turns. TapCall keeps the displayed transcript in memory and does not log credentials, request bodies, or provider errors.

## From speech to an action

1. Android's `VoiceInput.kt` requests a single utterance through `SpeechRecognizer` after microphone permission is granted. The interface selects English (`en-US`), Cantonese (`zh-HK`), or Mandarin (`zh-CN`). **Settings → Permissions → Microphone** shows the Android grant. Recognition availability and any network use depend on the installed Android recognition service. Keyboard input enters the pipeline at the transcript stage. [Android SpeechRecognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer)
2. `AiVoiceEngine` sends the transcript and a routing prompt to the configured endpoint with JSON response mode. It validates the action and reply, and requires a contact name for calls. A missing key, an eight-second deadline, an HTTP error, or invalid JSON selects the local parser when fallback is enabled. Turning fallback off produces a spoken availability message.
3. The sheet routes the validated intent through TapCall. Time comes from the device. Weather uses the existing Hong Kong Observatory or approximate-location Open-Meteo setting. Call and SOS responses use TapCall's own announcements, and companion replies use the model's text. Replies go through Spoken Feedback.

| JSON action | Execution rule |
| --- | --- |
| `call_contact` | Resolve the requested name against saved people. Prefer a case-insensitive exact name, then a unique word prefix of at least two characters. Duplicate names on different numbers and ambiguous prefixes require clarification. A phone number supplied by the model cannot be dialed directly. |
| `tell_time` | Format the current device time in the interface locale. |
| `tell_weather` | Read the configured source and report the actual result or failure. |
| `trigger_sos` | Require the user to tap **Start SOS**. Canceling or dismissing the sheet has no SOS side effects. Confirmation invokes the existing SOS contact, history, and configured messaging behavior. |
| `chat` | Show and speak a short reply. Chat cannot launch a device action. |

## Verification and device trials

Run `flutter analyze --no-pub`, `flutter test --no-pub`, and, from `android/`, `./gradlew :app:compileDebugKotlin`. The voice suite uses a mock HTTP client and platform channel so these checks need neither a key nor a microphone.

On a real handset, check first-use permission grant and denial, recognition of saved names in all three languages, Android TTS pronunciation, and recovery after backgrounding or closing the sheet. Pair a stand and verify the tile on multiple pages. Test WhatsApp handoff with a consenting test contact, then verify SOS cancellation and confirmed delivery using a controlled recipient. Use a live API key to check model availability, latency, and the transition to offline commands after connectivity drops.

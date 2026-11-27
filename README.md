# TapCall 2

Tap a familiar name or photo to start a WhatsApp video call on Android. Hold the gear for two seconds to open caregiver settings. Add, edit, remove or long-press and drag contacts into calling order. Names, numbers, and optional photo thumbnails stay in the app's local storage. Theme and language follow the phone until a caregiver chooses an override. Caregivers can disable the settings lock or choose a hold of one to five seconds.

## Open the editable project

Use the [main branch](https://github.com/vsd412/tapcall-2/tree/main) for the source. The [Android preview branch](https://github.com/vsd412/tapcall-2/tree/android-preview) contains the installer. In VS Code choose **Command Palette → Git: Clone**, paste `https://github.com/vsd412/tapcall-2.git`, choose a folder and click **Open**. Sign in to GitHub with an account that has access to this private repository.

| To change | Open | VS Code extension |
| --- | --- | --- |
| Phone screens and contact buttons | [lib/home.dart](lib/home.dart) | Flutter (includes Dart support) |
| Bluetooth connection and button messages | [lib/board.dart](lib/board.dart) | Flutter |
| ESP32 pins and button behavior | [firmware/src/main.cpp](firmware/src/main.cpp) | PlatformIO IDE |

Open the repository root to run Flutter. For PlatformIO, open the **firmware** folder in a second VS Code window. PlatformIO reads [platformio.ini](firmware/platformio.ini) there. Choose **Build** (check mark) to compile without hardware. Choose **Upload** (arrow) with the ESP32-S3-DevKitC-1 connected using a USB data cable.

## First test on Android

1. In Android Studio open **Device Manager**, create a virtual phone with an Android 14 (API 34) image, and press its play button.
2. In VS Code open the repository root. Run `flutter pub get` in its terminal, select the running emulator using **Flutter: Select Device**, then press **F5**.
3. Open **Manage contacts**, add two sample people, close settings and tap a contact. On an emulator without WhatsApp, expect a setup message and a usable contact list. Tap **Connect TapCall board** under **Manage contacts** to exercise Bluetooth permission and the missing-board path.
4. Run `flutter test` for simulated board presses, page changes, alternating taps, failed calls, and contact editing.

## Test the physical buttons

Power the board and enable Bluetooth on the phone. Open **Manage contacts → Connect TapCall board**, allow the Android permission prompt, then close settings. If there are multiple boards in range, choose the device identifier for yours. The three contact buttons select the first, second and third person on the displayed page. The previous and next buttons switch pages. TapCall remembers the selected board and retries after a disconnect or app restart. Disconnect in settings to forget the board.

The original harness assigns Next to GPIO19, which also carries native USB D−. Use the board’s USB-to-UART connector for flashing and testing with that harness. Check the module marking before using the end-call input on GPIO36. Some DevKitC-1 modules reserve this pin for octal flash or PSRAM. On those variants, move the wire and update the pin assignment in `firmware/src/main.cpp` before flashing. [ESP32-S3 USB pinout](https://docs.espressif.com/projects/esp-idf/en/stable/esp32s3/api-guides/usb-serial-jtag-console.html) · [DevKitC-1 hardware guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s3/esp-dev-kits-en-master-esp32s3.pdf)

For a hardware check, add four contacts with consent to test. Verify GPIO 6, 8 and 13 select the correct visible people, GPIO 19 advances to the fourth person, GPIO 14 goes back, and unused slots on the last page do nothing. Try two rapid presses, unplug the board, check that touch still works and reconnect. Verify real call outcomes on a signed-in WhatsApp phone.

Select a saved person as the SOS contact. In caregiver settings, **Also send an SOS text message** lets you edit and save a preset and grant Android SMS permission ahead of time. Sending is off by default. Set a default SMS SIM on dual-SIM phones. Each SOS press starts the usual call attempt independently of SMS. Repeated SOS attempts to the same number within 30 seconds in the running app submit one text. The **Last SOS text message** row reports the carrier submission result and can be refreshed. Delivery and reading are unconfirmed. SMS can incur carrier charges, including multiple parts for long messages. SOS calls that person on WhatsApp. The board can adjust media or communication volume and request a brief screen wake. Enable **TapCall board answer and end buttons** in Android Accessibility to use Answer and End/Reject on recognizable WhatsApp call controls. This permission is separate from automatic return. Time and weather are available on the contact screen. With the board connected, press Next after the final contact page. On the tools page, the first key reads the time and the second reads the weather. The dedicated SOS key calls the saved person on any home page. Weather defaults to Hong Kong Observatory observations. If the caregiver enables local weather, the Weather button asks Android for an approximate location and sends rounded coordinates to Open-Meteo. Both providers require internet access. Choose an installed offline speech voice in settings and use Preview to hear it.

### Repeat the firmware stress test

From the repository root on macOS or Linux, compile and run the same input logic used by the board:

```sh
c++ -std=c++11 -O2 -fsanitize=address,undefined firmware/test/stress.cpp -o /tmp/tapcall-firmware-stress
/tmp/tapcall-firmware-stress
```

The test drives all eight key positions with simulated bounce, overlapping presses, held keys across reconnects, and variable polling intervals. It also checks noisy volume input, motion glitches, and the 32-bit timer rollover. For the physical check, reconnect while holding a contact key. The phone should stay idle until all keys have been released and one is deliberately pressed again. Pressing two keys together should leave the selected person and page unchanged.

## Calling behavior

1. Install and sign in to WhatsApp or WhatsApp Business. Save the person's number in Android Contacts and let WhatsApp sync it. Add the same number in TapCall. Eight digits are interpreted as a Hong Kong local number. For other regions enter the full international number beginning with +.
2. When asked, allow contact lookup for one-tap video. TapCall searches for one WhatsApp video action with the exact international number and opens that action in its owning WhatsApp client. Contact access is optional.
3. WhatsApp's Android contact actions depend on its version and sync settings. If an action is absent or ambiguous, TapCall offers **Open chat**. The caller can then use WhatsApp's video button. WhatsApp controls the call screen and may ask for confirmation.

Dialing uses Android contact shortcuts. Two optional accessibility services handle return and physical call controls. TapCall 2 installs alongside the original app under its own Android application ID and has a separate contact list.

## Development

Use Flutter 3.50.1, JDK 21 and an Android SDK. Gradle uses JDK 21 for Android release lint and targets Java 17 bytecode. From the repository root:

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

For smaller, locally installable test builds, run `flutter build apk --release --split-per-abi`. Pick the APK matching the phone's CPU under `build/app/outputs/flutter-apk/`. These builds use the local Android debug signing key. Configure a production signing key before distribution.

## Implementation

- `lib/contacts.dart` owns local contact records and phone-number normalization.
- `lib/home.dart`, `lib/contact_tile.dart`, and `lib/editor.dart` implement calling and caregiver editing. `lib/words.dart` contains interface translations.
- `lib/calling.dart` defines the provider interface and the WhatsApp bridge. Android resolves the native contact action in `android/app/src/main/kotlin/com/tapcall/two/MainActivity.kt`. Only Android WhatsApp is implemented. An iOS implementation or another calling client needs its own verified launch mechanism.
- `test/calling_test.dart` exercises contact persistence, rapid taps, permission denial and fallback behavior.

The WhatsApp video contact MIME type is an integration detail, not a guaranteed public API. Recheck after WhatsApp updates. The fallback uses [WhatsApp's documented click-to-chat link](https://faq.whatsapp.com/5913398998672934).

## Device verification

On a real Android phone, confirm that one tap reaches the intended person, that an unavailable shortcut offers the correct chat, and that a denied contacts permission still allows chat. Check large system text and TalkBack focus. An emulator can verify Android intent routing with a test receiver; only a signed-in WhatsApp installation and a consenting recipient can verify a real call.

## Dedicated calling phone

On the calling phone, open Android **Settings → Apps → Default apps → Home app** and choose **TapCall 2**. The exact menu name varies by manufacturer. The Home button or Home gesture now opens TapCall. A caregiver can restore the original launcher in the same setting. This is optional and is not kiosk lockdown.

A failure to launch leaves the caller in TapCall. After Android hands off to WhatsApp, WhatsApp owns ringing, connection, errors, and hang-up. If its activity closes back to TapCall, the contact buttons are ready again. For automatic return, enable **Return to TapCall after a call** in Android Accessibility. The service recognizes call and post-call controls for the WhatsApp client launched by TapCall. Where detection is unavailable, use Home. TapCall does not use a timer to interrupt a call.

To check a new WhatsApp or device version, try back-to-back calls to two consenting contacts, repeated taps on both buttons, a declined call, an unanswered call, loss of network during ringing, and hang-up from each end. Verify the recipient, the number of outgoing attempts, which screen remains, and that Home returns to the contact list.

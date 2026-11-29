# Joystick navigation

Three stand buttons give direct access to three visible tiles. A five-way joystick lets someone find and activate any contact or utility by touch, using the same movements as the caregiver adds pages. The screen highlights the current tile and the phone can say its name.

## Try it on a phone or emulator

1. Open Settings (hold the gear if Elderly Lock is enabled). Under **Contacts & Home Buttons**, add a Time tile for a quick demo. Add enough contacts or utilities to reach four tiles to try page changes.
2. Open **Settings → Joystick Navigation**. Turn on **Enable joystick navigation** and **Show virtual joystick on Home**. Both switches start off. **Speak focused button name** starts on and uses the existing Spoken Feedback and voice settings.
3. Return to Home. Tap **↓** to hear the first tile and see its ring and Selected badge. Tap **↓** again to move down, or **↑** to move back. Movement wraps within the populated slots on that page. Starting with **↑** selects the last visible tile.
4. Tap **→** or **←** to change pages. The first tile receives focus and the phone announces the page and tile. At the first or last page, moving past the boundary does nothing.
5. Highlight **Time** and press **OK** to hear the time. A center press with no prior focus highlights the first tile. Once a tile is selected, OK performs its normal action immediately, including placing a contact call or starting SOS. Turning the simulator off leaves the physical joystick available.

## Call Stand firmware and BLE

Pair through **Settings → Call Stand & Call Controls**. Each gesture sends one uppercase ASCII line in one notification on the existing service `4fafc201-1fb5-459e-8fcc-c5c9c331914b`, characteristic `beb5483e-36e1-4688-b7f5-ea07361b26a8`. Below, `\n` denotes one LF byte (0x0A).

| Gesture | Packet | Home action |
| --- | --- | --- |
| Up | `JOY:UP\n` | Previous populated tile |
| Down | `JOY:DOWN\n` | Next populated tile |
| Left | `JOY:LEFT\n` | Previous page |
| Right | `JOY:RIGHT\n` | Next page |
| Center press | `JOY:PRESS\n` | Activate selected tile |

The stand continues sending its existing BTN, REL, VOL and PIR notifications. The joystick uses the same debounce logic as the stand keys. After subscribing, both axes must be centered and SW released for 45 ms to arm. Deflecting either 12-bit ADC reading more than 850 counts from 2048 selects the dominant axis. Low X means left and low Y means up. A stable direction or press lasting 25 ms emits one event. Holding it emits no repeats. Return both axes to the deadzone and release SW for 45 ms before the next gesture.

### ESP32-S3-DevKitC-1 wiring

| Joystick module | Stand pin |
| --- | --- |
| VCC | 3V3 (use a module suitable for 3.3 V) |
| GND | GND |
| VRx | GPIO5 (ADC1_CH4) |
| VRy | GPIO7 (ADC1_CH6) |
| SW | GPIO9 (internal pull-up, push connects to ground) |

Check the board revision and axis orientation before mounting the stick. [Espressif DevKitC-1 pin reference](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s3/esp32-s3-devkitc-1/user_guide_v1.0.html)

Build from the repository root with the experiment enabled:

```sh
PLATFORMIO_BUILD_FLAGS='-DCONFIG_BT_NIMBLE_MAX_CONNECTIONS=1 -DTAPCALL_JOYSTICK' pio run -d firmware
```

For the standard stand build, run `pio run -d firmware`. Only builds with `TAPCALL_JOYSTICK` sample the joystick pins.

# TapCall ESP32-S3 Call Stand Wiring Guide

This guide explains how to wire the physical buttons, volume knob/slider, PIR motion sensor, and optional edge AI camera to the **ESP32-S3 Call Stand** running [firmware/src/main.cpp](src/main.cpp).

All assigned pins below have been chosen to avoid **every** boot-strapping, native USB, Octal PSRAM/Flash, UART0, and onboard RGB LED conflict across ESP32-S3-DevKitC-1 board revisions (v1.0 and v1.1, including `N8`, `N8R2`, `N8R8`, and `N16R8`).

---

## 1. Read First: Critical Electrical Rules

1. **3.3 V logic only:** All ESP32-S3 GPIO, ADC, and UART pins are strictly **3.3 V**. Never feed a `5 V` signal into any GPIO pin. Always power 3-pin button modules and 3.3 V-capable PIR modules from **`3V3`**, not `5V`.
2. **Buttons are Active-HIGH (`INPUT_PULLDOWN`) by default:**
   - The firmware configures all 8 button pins and the PIR pin with `INPUT_PULLDOWN` and triggers when a pin reads **`HIGH` (`3.3 V`)**.
   - If your 3-pin button module outputs `LOW` (`0 V`) when pressed (Active-LOW), see [Section 4.3](#43-switching-to-active-low-buttons) for the 2-line firmware toggle.
3. **Do not leave `GPIO 1` (Volume ADC) floating if no slider/knob is attached:**
   - On BLE connect, `VolumeSensor` captures the initial 3-sample median as its baseline without changing your phone's current volume, then emits `VOL:<0-100>\n` whenever the reading shifts by `3%` or more.
   - An unconnected floating ADC pin picks up ambient noise and can drift past `3%`, causing random volume jumps. When testing without a volume slider, simply jumper `GPIO 1` to **`GND`** (or **`3V3`**) so the baseline stays rock-steady and your phone's volume is untouched.

---

## 2. Complete GPIO Pinout Reference (Conflict-Free Map)

| Control / Peripheral | ESP32-S3 Pin | Signal Type | Active State / Range | BLE Packet | App Behavior | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Volume knob / slider | `GPIO 1` | Analog ADC1 (12-bit, 11 dB) | `0 V` to `3.3 V` (`0%` to `100%`) | `VOL:<0-100>\n` | Media volume normally; call volume during active calls | Baseline captured on connect (no initial jump); `>= 3%` delta |
| PIR motion sensor | `GPIO 4` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V` for `>= 3 s`) | `PIR:1\n` | Requests brief phone screen wake | Re-arms after staying `LOW` for `>= 200 ms` |
| Tile / Contact Button 1 | `GPIO 6` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:1\n` | Activates Tile 1 on current page; cancels Fall Alert countdown ("I'm OK") | `25 ms` press / `45 ms` release debounce |
| Tile / Contact Button 2 | `GPIO 8` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:2\n` | Activates Tile 2 on current page | `25 ms` press / `45 ms` release debounce |
| Tile / Contact Button 3 | `GPIO 13` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:3\n` | Activates Tile 3 on current page | `25 ms` press / `45 ms` release debounce |
| Previous Page | `GPIO 15` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:254\n` | Moves to previous page of tiles | Home screen only; safe on all 44-pin DevKitC-1 headers |
| Next Page | `GPIO 16` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:255\n` | Moves to next page of tiles | Adjacent to `GPIO 15`; safe on all 44-pin DevKitC-1 headers |
| Edge AI Camera UART TX | `GPIO 17` | `Serial2` TX (115200 8N1) | 3.3 V UART | — | Optional return path to camera RX (`IO10`) | Connect common `GND` |
| Edge AI Camera UART RX | `GPIO 18` | `Serial2` RX (115200 8N1) | 3.3 V UART | `FALL:<0-100>\n` | Receives `FALL:<score>\n` from camera TX (`IO9`) | Connect common `GND` |
| End / Reject Call | `GPIO 40` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:252\n` | Rejects ringing calls (Notification Access) or ends active calls (Accessibility / Notification Access) | Safe on Octal PSRAM (`N16R8`/`N8R8`) |
| Accept / Answer Call | `GPIO 41` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:251\n` | Answers incoming calls via optional Notification Access (`CallNotificationService`) | Safe on DevKitC-1 v1.0 and v1.1 |
| SOS Button | `GPIO 42` | Digital Input (`INPUT_PULLDOWN`) | Active-HIGH (`3.3 V`) | `BTN:253\n` | Triggers SOS call + SMS from Home screen; sends SOS immediately during Fall Alert countdown | Adjacent to `GPIO 40` and `GPIO 41` |

---

## 3. Pins That Cannot Be Used on ESP32-S3-DevKitC-1

Do **not** wire external buttons, potentiometers, or sensors to the following pins when building or customizing a Call Stand:

| ESP32-S3 Pin(s) | Reason Cannot / Should Not Be Used |
| --- | --- |
| `GPIO 0` | **Boot strapping pin** (`BOOT` button). Pulling it low during reset enters ROM download mode instead of running firmware. |
| `GPIO 3` | **JTAG signal source strapping pin.** External pull-ups or active outputs can alter boot strapping behavior. |
| `GPIO 14` | **Not broken out on standard 44-pin ESP32-S3-DevKitC-1 headers.** Avoid in standard Call Stand pin maps so wiring works across 44-pin boards. |
| `GPIO 19`, `GPIO 20` | **Native USB OTG (`D-` / `D+`).** Using these pins breaks native USB connectivity and can cause erratic reads when USB is connected. |
| `GPIO 26` – `GPIO 32` | **Internal SPI Flash.** Connected directly to the onboard flash chip (not broken out on standard DevKitC-1 headers). |
| `GPIO 33` – `GPIO 37` | **Octal SPI Flash / Octal PSRAM.** Reserved internally on Octal PSRAM modules such as `N8R8` and `N16R8` (note `GPIO 35`, `36`, `37` appear on DevKitC-1 headers and will cause crashes or boot loops if driven on `R8` boards). |
| `GPIO 38` | **Onboard RGB LED (`RGB_BUILTIN`) on DevKitC-1 v1.1.** Shared with the addressable LED; avoid for external inputs. |
| `GPIO 43`, `GPIO 44` | **`UART0 TX / RX`.** Wired to the onboard USB-to-UART bridge used for flashing and serial logs. |
| `GPIO 45` | **`VDD_SPI` flash voltage strapping pin.** Driving it `HIGH` at boot switches flash voltage from `3.3 V` to `1.8 V` and can prevent the board from booting. |
| `GPIO 46` | **Boot mode / ROM log strapping pin.** Must remain `LOW` at reset; avoid for external peripherals. |
| `GPIO 48` | **Onboard RGB LED (`RGB_BUILTIN`) on DevKitC-1 v1.0.** Shared with the addressable LED; avoid for external inputs. |

**Safe spare GPIOs still available** (if you ever add extra switches or remap a pin):
- Analog ADC1 + Digital: `GPIO 2`, `GPIO 5`, `GPIO 7`, `GPIO 9`, `GPIO 10`
- Digital only (ADC2 is unavailable while BLE is active, so use for digital I/O only): `GPIO 11`, `GPIO 12`, `GPIO 21`, `GPIO 39`, `GPIO 47`

---

## 4. Wiring the Pushbuttons (8 Buttons)

Only one button can trigger at a time (pressing two buttons simultaneously disarms input until all buttons are released for `45 ms`).

### 4.1 3-Pin Button Modules (`VCC`, `OUT`, `GND`)

Wire every 3-pin button module to **`3V3`** and **`GND`**, and connect its **`OUT`** pin to the target GPIO:

```text
3-Pin Button Module        ESP32-S3
-------------------        --------
VCC                 ---->  3V3
GND                 ---->  GND
OUT                 ---->  Assigned GPIO (6, 8, 13, 15, 16, 40, 41, or 42)
```

**Important polarity check for 3-pin modules:**
- Most 3-pin modules are either **Active-HIGH** (`OUT = 0 V` idle, `3.3 V` pressed — works out of the box with the default firmware) or **Active-LOW** (`OUT = 3.3 V` idle, `0 V` pressed — common on pull-up tactile breakout boards).
- If pressing the button does nothing (or triggers only when you release it), your module is **Active-LOW** — apply the 2-line change in [Section 4.3](#43-switching-to-active-low-buttons).

### 4.2 Bare 2-Pin or 4-Pin Tactile Pushbuttons

Connect one side of each switch to **`3V3`** and the other side to its assigned **`GPIO`** pin. No external pull-down resistor is required for short bench leads because the firmware enables internal `INPUT_PULLDOWN`. *(For long enclosure wires > 20 cm, adding an external `10 kOhm` resistor from each GPIO to `GND` improves noise immunity.)*

```text
ESP32-S3 3V3 rail ----+----+----+----+----+----+----+----+
                      |    |    |    |    |    |    |    |
                    [SW1][SW2][SW3][PRV][NXT][END][ANS][SOS]
                      |    |    |    |    |    |    |    |
                      v    v    v    v    v    v    v    v
                    GPIO6  8   13   15   16   40   41   42
```

**4-pin tactile switch tip:** Always wire to **diagonally opposite legs** so you do not accidentally connect across a permanently shorted pair.

### 4.3 Switching to Active-LOW Buttons

If your 3-pin button modules output `LOW` (`0 V`) when pressed, or your bare switches connect `GPIO` to `GND`, update two lines in [firmware/src/main.cpp](src/main.cpp):

1. Change `pinMode(button.pin, INPUT_PULLDOWN);` to:
   ```cpp
   pinMode(button.pin, INPUT_PULLUP);
   ```
2. Change `if (digitalRead(buttons[i].pin) == HIGH)` to:
   ```cpp
   if (digitalRead(buttons[i].pin) == LOW)
   ```

Then re-flash the firmware. Leave `motionPin` (`GPIO 4`) as `INPUT_PULLDOWN` / `HIGH` because standard PIR sensors output `HIGH` on motion.

---

## 5. Wiring the PIR Motion Sensor (`GPIO 4`)

- **3.3 V – 5 V wide-voltage PIR module (Active-HIGH output):**
  Always power from **`3V3`** so the `OUT` signal stays safely at `3.3 V`:
  ```text
  PIR VCC        ---->  ESP32-S3 3V3
  PIR GND        ---->  ESP32-S3 GND
  PIR OUT / S    ---->  ESP32-S3 GPIO 4
  ```
- **5 V-only PIR module (e.g., `HC-SR501`, 3.3 V logic output):**
  Power `VCC` from `5V (VBUS)`, `GND` to `GND`, `OUT` to `GPIO 4` *(verify `OUT` does not exceed `3.3 V` with a multimeter first)*.
- **Trigger behavior:** The firmware waits until `GPIO 4` stays continuously `HIGH` for **3 seconds** before sending `PIR:1\n` to wake the phone screen, then re-arms once `GPIO 4` returns `LOW` for at least `200 ms`. Note that PIR sensors typically need **30–60 seconds of warm-up** after power-on before readings stabilize.

---

## 6. Wiring the Volume Knob / Slider (`GPIO 1`) — Optional

Use a **`10 kOhm` linear (`B10K`)** rotary potentiometer or linear slide potentiometer when ready:

```text
                   10 kOhm Linear Potentiometer
                 +------------------------------+
  ESP32-S3 GND --| Pin 1 (Min / 0%)             |
  ESP32-S3 GPIO1 | Pin 2 (Wiper / Middle)       |
  ESP32-S3 3V3 --| Pin 3 (Max / 100%)           |
                 +------------------------------+
```

- **Direction reversed?** Swap the `GND` and `3V3` outer pins.
- **No slider/knob attached yet?** Jumper `GPIO 1` directly to **`GND`** (or **`3V3`**). Because `VolumeSensor` records the starting level as its baseline on connect and only sends `VOL:` when the reading changes by `>= 3%`, tying `GPIO 1` to `GND` keeps your phone's current volume completely unchanged.

---

## 7. Optional Edge AI Camera UART (`GPIO 17` / `GPIO 18`)

Connect the edge AI camera's `UART1` (`115200 8N1`, 3.3 V logic) to ESP32-S3 `Serial2` with **TX/RX crossed** and a **shared ground**:

```text
Edge AI Camera                ESP32-S3
--------------                --------
IO9  (UART1 TX)  ---------->  GPIO 18 (Serial2 RX)
IO10 (UART1 RX)  <----------  GPIO 17 (Serial2 TX, optional)
GND              -----------  GND (required)
```

For camera setup and standalone scripts, see [firmware/k230/README.md](k230/README.md).

---

## 8. Minimal Bench Setup (Buttons + PIR, No Slider)

1. Plug the ESP32-S3 into your Mac via the **USB-to-UART (`UART` / `COM`)** port.
2. Jumper **`GPIO 1` -> `GND`** so the unused volume ADC stays silent.
3. Wire your 3-pin button module: `VCC -> 3V3`, `GND -> GND`, `OUT -> GPIO 6` (Tile 1; you can move `OUT` to `GPIO 8`, `13`, `15`, `16`, `40`, `41`, or `42` to test every slot one by one).
4. Wire your PIR module: `VCC -> 3V3`, `GND -> GND`, `OUT -> GPIO 4`.
5. All other unused button pins are internally pulled `LOW` and can remain disconnected.

---

## 9. Build, Flash, Pair & Troubleshoot

### 9.1 Build & Flash Firmware (PlatformIO)

```bash
cd firmware
pio run -t upload
```

### 9.2 Pair with TapCall

1. Do **not** pair the board in Android's system Bluetooth settings. The firmware intentionally advertises an **empty device name** (`""`) with no bonding so Android does not hijack the link.
2. Open **TapCall** on your physical Android phone.
3. Long-press **Settings** -> **Call Stand & Call Controls** -> scan and connect. TapCall discovers the stand by BLE Service UUID `4fafc201-1fb5-459e-8fcc-c5c9c331914b`.
4. Confirm the top-left pill on TapCall's Home screen shows **Connected**.

### 9.3 Quick Troubleshooting

| Symptom | Likely Cause | Fix |
| --- | --- | --- |
| 3-pin button press does nothing, or triggers on release | Button module is Active-LOW (`OUT` goes `LOW` on press) | Switch `main.cpp` to `INPUT_PULLUP` + `== LOW` (Section 4.3) and re-flash |
| Phone volume jumps randomly on its own | `GPIO 1` left floating without a potentiometer | Jumper `GPIO 1` to `GND` (or attach a `10 kOhm` pot) |
| PIR wakes screen repeatedly right after power-on | Normal PIR 30–60 s warm-up | Wait ~1 minute after powering the board before testing |
| PIR waves don't wake screen | Output pulse shorter than 3 seconds | Stay in front of PIR so `OUT` stays `HIGH` for `>= 3 s` |
| Answer (`GPIO 41`) / End (`GPIO 40`) do not control calls | Optional Notification Access or Accessibility Service not enabled | Enable **Notification access (Incoming calls)** and **Answer and end calls** in **Settings -> Permissions** |
| Stand not found during scan | Missing Bluetooth/Nearby Devices permission, or phone still connected elsewhere | Check **Settings -> Permissions**, power-cycle ESP32-S3, retry scan |

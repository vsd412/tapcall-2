#include <Arduino.h>
#include <NimBLEDevice.h>
#include "nimble/porting/nimble/include/nimble/nimble_port.h"
#include "inputs.h"

namespace {
constexpr char serviceId[] = "4fafc201-1fb5-459e-8fcc-c5c9c331914b";
constexpr char outputId[] = "beb5483e-36e1-4688-b7f5-ea07361b26a8";
struct Button { uint8_t pin, slot; };
constexpr Button buttons[] = {{6, 1}, {8, 2}, {13, 3}, {15, 254}, {16, 255},
                              {40, 252}, {41, 251}, {42, 253}};
constexpr uint8_t volumePin = 1, motionPin = 4;
constexpr uint8_t visionRxPin = 18, visionTxPin = 17;
constexpr unsigned visionBaud = 115200;
VisionSensor vision;
SemaphoreHandle_t visionLock;

bool pinInUse(uint8_t pin) {
  for (const auto& button : buttons) if (pin == button.pin) return true;
  return pin == volumePin || pin == motionPin || pin == visionRxPin || pin == visionTxPin;
}

void drainVision() {
  for (int count = Serial2.available(); count > 0; --count) Serial2.read();
}

Keypad keypad;
MotionSensor motion;
VolumeSensor volume;
uint32_t lastAdc;
ble_npl_callout timer;
NimBLECharacteristic* output;
bool subscribed = false;

void send(const char* kind, unsigned value) {
  char line[16];
  int length = snprintf(line, sizeof(line), "%s:%u\n", kind, value);
  output->notify(reinterpret_cast<const uint8_t*>(line), length);
}

// Sample on the BLE host event queue so notifications, subscription changes,
// and disconnects run in order. Never queue or replay an old keypress.
void poll(ble_npl_event*) {
  if (!subscribed) return;
  for (int i = 0; i < 64 && Serial2.available(); ++i) {
    const int score = vision.feed(Serial2.read());
    if (score >= 0) send("FALL", static_cast<unsigned>(score));
  }
  const uint32_t now = millis();
  uint8_t mask = 0;
  for (unsigned i = 0; i < sizeof(buttons) / sizeof(buttons[0]); ++i) {
    if (digitalRead(buttons[i].pin) == HIGH) mask |= 1u << i;
  }
  const int key = keypad.sample(mask, now);
  if (key > 0) send("BTN", buttons[key - 1].slot);
  if (motion.sample(digitalRead(motionPin) == HIGH, now)) send("PIR", 1);
  if (now - lastAdc >= 50) {
    lastAdc = now;
    const int percent = volume.sample(analogRead(volumePin), now);
    if (percent >= 0) send("VOL", percent);
  }
  ble_npl_callout_reset(&timer, pdMS_TO_TICKS(5) ? pdMS_TO_TICKS(5) : 1);
}

void setSubscription(bool enabled) {
  if (!visionLock || enabled == subscribed) return;
  xSemaphoreTake(visionLock, portMAX_DELAY);
  vision.reset();
  drainVision();
  subscribed = enabled;
  xSemaphoreGive(visionLock);
  if (!enabled) {
    ble_npl_callout_stop(&timer);
    return;
  }
  keypad = Keypad{};
  motion = MotionSensor{};
  volume = VolumeSensor{};
  lastAdc = millis();
  ble_npl_callout_reset(&timer, 1);
}

class Subscription : public NimBLECharacteristicCallbacks {
  void onSubscribe(NimBLECharacteristic*, ble_gap_conn_desc*, uint16_t flags) override {
    setSubscription((flags & 1u) != 0);
  }
} subscription;

class Connection : public NimBLEServerCallbacks {
  void onDisconnect(NimBLEServer*) override { setSubscription(false); }
} connection;
}  // namespace

void setup() {
  visionLock = xSemaphoreCreateMutex();
  if (!visionLock) return;
  Serial2.begin(visionBaud, SERIAL_8N1, visionRxPin, visionTxPin);
  // Active-high modules drive these lines; disconnected inputs should read low.
  for (const auto& button : buttons) pinMode(button.pin, INPUT_PULLDOWN);
  pinMode(motionPin, INPUT_PULLDOWN);
  analogSetAttenuation(ADC_11db);
  analogReadResolution(12);
#ifdef RGB_BUILTIN
  if (!pinInUse(RGB_BUILTIN)) neopixelWrite(RGB_BUILTIN, 0, 0, 0);
#endif
  // Omit a public device name and bonding so Android Bluetooth settings does
  // not list or hold the BLE link; TapCall discovers the stand by service UUID.
  NimBLEDevice::init("");
  NimBLEDevice::setSecurityAuth(false, false, false);
  ble_npl_callout_init(&timer, nimble_port_get_dflt_eventq(), poll, nullptr);
  auto* server = NimBLEDevice::createServer();
  server->setCallbacks(&connection, false);
  server->advertiseOnDisconnect(true);
  auto* service = server->createService(serviceId);
  output = service->createCharacteristic(outputId, NIMBLE_PROPERTY::NOTIFY);
  output->setCallbacks(&subscription);
  service->start();
  auto* advertising = NimBLEDevice::getAdvertising();
  advertising->addServiceUUID(serviceId);
  advertising->setScanResponse(false);
  advertising->start();
}

void loop() {
  if (!visionLock) { delay(1000); return; }
  xSemaphoreTake(visionLock, portMAX_DELAY);
  if (!subscribed) drainVision();
  xSemaphoreGive(visionLock);
  delay(5);
}

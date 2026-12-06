#include <Arduino.h>
#include <esp_arduino_version.h>

// Standalone SG90 test: signal GPIO17, external 5V, common GND.
// Serial Monitor: 115200 baud. Send 'o' to open for 3 seconds or 'c' to close.
constexpr int SERVO_PIN = 17;
constexpr int PWM_CHANNEL = 2;
constexpr int CLOSED_ANGLE = 90;
constexpr int OPEN_ANGLE = 180;
bool ready = false;
bool opened = false;
unsigned long openedAt = 0;

void setAngle(int angle) {
  const uint32_t pulseUs = 600 + constrain(angle, 0, 180) * 1800 / 180;
  const uint32_t duty = pulseUs * 65535UL / 20000UL;
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWrite(SERVO_PIN, duty);
#else
  ledcWrite(PWM_CHANNEL, duty);
#endif
  Serial.printf("[PWM] angle=%d pulse=%lu us (movement requires visual check)\n",
                angle, (unsigned long)pulseUs);
}

void setup() {
  Serial.begin(115200);
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ready = ledcAttachChannel(SERVO_PIN, 50, 16, PWM_CHANNEL);
#else
  ready = ledcSetup(PWM_CHANNEL, 50, 16) > 0;
  if (ready) ledcAttachPin(SERVO_PIN, PWM_CHANNEL);
#endif
  if (!ready) {
    Serial.println("[FAIL] Cannot initialize PWM on GPIO17");
    return;
  }
  setAngle(CLOSED_ANGLE);
  Serial.printf("[READY] Send o: %d degrees then return to %d after 3s; c: %d degrees\n",
                OPEN_ANGLE, CLOSED_ANGLE, CLOSED_ANGLE);
}

void loop() {
  if (!ready) { delay(20); return; }
  if (Serial.available()) {
    const char command = Serial.read();
    if (command == 'o' || command == 'O') {
      setAngle(OPEN_ANGLE);
      opened = true;
      openedAt = millis();
    } else if (command == 'c' || command == 'C') {
      setAngle(CLOSED_ANGLE);
      opened = false;
    }
  }
  if (opened && millis() - openedAt >= 3000) {
    setAngle(CLOSED_ANGLE);
    opened = false;
  }
  delay(10);
}

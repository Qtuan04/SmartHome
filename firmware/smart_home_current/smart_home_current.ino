#include <Arduino.h>
#include <time.h>
#include <esp_random.h>
#include <atomic>
#include <freertos/semphr.h>
#include <esp_arduino_version.h>
#include <WiFi.h>
#include <WiFiManager.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <DHT.h>
#include <SPI.h>
#include <MFRC522.h>
#include <Preferences.h>
#include <Wire.h>
#include <hd44780.h>
#include <hd44780ioClass/hd44780_I2Cexp.h>

/* ================= WIFI ================= */
WiFiManager wifiManager;

/* ================= MQTT ================= */
const char* MQTT_HOST = "broker.emqx.io";
const int   MQTT_PORT = 1883;

/* ======= TOPICS ======= */
const char* TOPIC_CMD        = "esp32/light/cmd";
const char* TOPIC_DHT        = "esp32/dht22/data";
const char* TOPIC_MQ         = "esp32/mqsensor/data";
const char* TOPIC_FLAME      = "esp32/flamesensor/data";
const char* TOPIC_SYS        = "esp32/sys/status";
const char* TOPIC_STATE      = "esp32/device/state";

String CLIENT_ID = "esp32_smarthome_" + String((uint32_t)ESP.getEfuseMac(), HEX);

/* ================= PIN ================= */
#define LED_PIN       25

#define DHTPIN   4
#define DHTTYPE  DHT22
DHT dht(DHTPIN, DHTTYPE);

#define MQ_AO_PIN 34
#define MQ_DO_PIN 21
#define USE_MQ_DO 1

#define BUZZER_PIN        18
#define BUZZER_ACTIVE_LOW 1

/* ================= FAN (BTS7960) ================= */
#define FAN_PWM_PIN  19
#define FAN_PWM_FREQ 5000
#define FAN_PWM_RES  8

/* ================= FLAME SENSOR ================= */
#define FLAME_A0 35
#define FLAME_D0 39 // VN: input-only, driven by the flame module's DO output.

/* ================= LOGIC ================= */
#define MQ_THRESHOLD    1500

// ✅ FIX: Ngưỡng flame — giá trị THẤP = có lửa (ngược với MQ)
// Khi không có lửa, cảm biến trả về giá trị cao (>2000)
// Khi có lửa, giá trị giảm xuống dưới ngưỡng này
// Đo Serial Monitor thực tế và chỉnh nếu cần
#define FLAME_THRESHOLD 2000
const unsigned long FLAME_CLEAR_MS = 1500;

#define BEEP_MS        200

/* ================= TIMER ================= */
unsigned long lastPublishMs   = 0;
const unsigned long PUBLISH_MS   = 5000;

/* ================= MQTT & WIFI ================= */
WiFiClient   espClient;
PubSubClient client(espClient);

/* ================= STATE ================= */
void publishDeviceState();
String lastRequestId;
bool lightState = false;
uint32_t lightOnDeadline = 0;
uint32_t lightOffDeadline = 0;
// Independent porch lamp output; active HIGH for an LED/driver.
const int PORCH_LIGHT_PIN = 2;
const bool PORCH_ACTIVE_LOW = false;
std::atomic<bool> porchLightState{false};
std::atomic<bool> porchAuto{true};
uint8_t lightSensorAddress = 0;
std::atomic<float> ambientLux{-1};
const float LIGHT_ON_LUX = 60.0f;
const float LIGHT_OFF_LUX = 80.0f;
const unsigned long LIGHT_READ_MS = 30;
const unsigned long LIGHT_RETRY_MS = 1000;
SemaphoreHandle_t lightBusMutex = nullptr;
TaskHandle_t lightTaskHandle = nullptr;
std::atomic<bool> porchPublishPending{false};
unsigned long lastLightMs = 0;
bool fanState   = false;
int  fanSpeed   = 255;
// Raise this floor if the actual fan still stalls at the lowest setting.
const int FAN_MIN_DUTY = 215;
const uint32_t FAN_START_MS = 600;
uint32_t fanKickDeadline = 0;
uint32_t fanOnDeadline = 0;
uint32_t fanOffDeadline = 0;
int fanTimerSpeed = 255;
bool fanPwmReady = false;

volatile bool isGasDetected  = false;
volatile bool isFireDetected = false;
TaskHandle_t alarmTaskHandle = nullptr;

// RC522: SS=13, SCK=14, MOSI=23, MISO=32, RST=33. Servo=17.
MFRC522 cardReader(13, 33);
Preferences doorSettings;
struct DoorCardRecord { String uid; String name; };
const int MAX_DOOR_CARDS = 8;
DoorCardRecord doorCards[MAX_DOOR_CARDS];
int doorCardCount = 0;
bool doorAutoClose = true;
bool doorHold = false;
uint32_t doorCloseSeconds = 5;
uint32_t enrollmentDeadline = 0;
String enrollmentName;
String doorError;
String doorEventQueue[16];
int doorEventCount = 0;
uint32_t doorEventSequence = 0;
String doorBootId;
bool doorReady = false;
bool rfidReady = false;
byte rfidVersion = 0;
MFRC522::StatusCode rfidLastStatus = MFRC522::STATUS_TIMEOUT;
String rfidLastUid;
String rfidPresentedUid;
uint32_t rfidLastSeenMs = 0;
uint32_t rfidScanCount = 0;
bool rfidLatched = false;
const uint8_t DOOR_DENIED_LIMIT = 3;
const uint32_t DOOR_DENIED_WINDOW_MS = 60000;
const uint32_t DOOR_ALARM_MS = 10000;
uint8_t doorDeniedCount = 0;
uint32_t doorDeniedWindowMs = 0;
std::atomic<uint32_t> doorAlarmUntil{0};
bool cardStorageReady = false;
bool doorOpen = false;
unsigned long doorOpenedMs = 0;
const int DOOR_SERVO_PIN = 17;
const int DOOR_CLOSED_DEG = 90;
const int DOOR_OPEN_DEG = 180;

// BH1750 at 0x23 shares this bus; never auto-locate the LCD expander.
// Auto-location selects 0x23 before the actual LCD backpack at 0x27.
hd44780_I2Cexp lcd(0x27);
bool lcdReady = false;
char lcdPrevious[2][17] = {};
unsigned long lastLcdAttemptMs = 0;

void lcdLine(uint8_t row, const char* text) {
  char padded[17];

  snprintf(padded, sizeof(padded), "%-16.16s", text);
  if (strcmp(lcdPrevious[row], padded) == 0) return;
  if (lightBusMutex && xSemaphoreTake(lightBusMutex, pdMS_TO_TICKS(10)) != pdTRUE) return;
  lcd.setCursor(0, row);
  lcd.print(padded);
  if (lightBusMutex) xSemaphoreGive(lightBusMutex);
  strcpy(lcdPrevious[row], padded);
}

void initLcd() {
  lastLcdAttemptMs = millis();
  if (lightBusMutex && xSemaphoreTake(lightBusMutex, pdMS_TO_TICKS(100)) != pdTRUE) return;
  Serial.println("[LCD] Target=0x27 | I2C scan SDA=16 SCL=15:");
  int devices = 0;
  for (uint8_t address = 8; address < 120; ++address) {
    Wire.beginTransmission(address);
    if (Wire.endTransmission() == 0) {
      Serial.printf("[LCD] I2C device 0x%02X\n", address);
      ++devices;
    }
  }
  const int status = lcd.begin(16, 2);
  lcdReady = status == 0;
  if (lcdReady) {
    lcd.display();
    lcd.backlight();
    lcd.clear();
    memset(lcdPrevious, 0, sizeof(lcdPrevious));
  }
  if (lightBusMutex) xSemaphoreGive(lightBusMutex);
  Serial.printf("[LCD] init=%d | I2C devices=%d | SDA=16 SCL=15\n", status, devices);
  if (lcdReady) {
    lcdLine(0, "NHA CUA TUAN");
    lcdLine(1, "LCD OK");
  } else {
    Serial.println("[LCD] Init failed; retry in 5s. Check SDA/SCL, backpack and contrast.");
  }
}
void handleLcd() {
  if (!lcdReady) {
    if (millis() - lastLcdAttemptMs >= 5000) initLcd();
    return;
  }
  static float temperature = NAN, humidity = NAN;
  static unsigned long lastReadMs = 0;
  const unsigned long now = millis();
  if (now - lastReadMs >= 2500) {
    lastReadMs = now;
    temperature = dht.readTemperature();
    humidity = dht.readHumidity();
  }
  char top[32], bottom[32];
  if (isGasDetected || isFireDetected) {
    snprintf(top, sizeof(top), "!! CANH BAO !!");
    snprintf(bottom, sizeof(bottom), "%s", isGasDetected && isFireDetected ?
             "GAS VA LUA!" : isFireDetected ? "PHAT HIEN LUA!" : "PHAT HIEN GAS!");
  } else if (doorAlarmActive()) {
    snprintf(top, sizeof(top), "CANH BAO CUA!");
    snprintf(bottom, sizeof(bottom), "THE LA 3 LAN");
  } else if (doorOpen) {
    snprintf(top, sizeof(top), "CUA DANG MO");
    snprintf(bottom, sizeof(bottom), "%s", doorHold ? "Dang giu cua mo" : doorAutoClose ? "Se tu dong dong" : "Tu dong dong:OFF");
  } else if ((now / 3000) % 3 == 0) {
    if (isnan(temperature) || isnan(humidity)) snprintf(top, sizeof(top), "DHT: CHUA CO DL");
    else snprintf(top, sizeof(top), "T:%.1fC H:%.0f%%", temperature, humidity);
    snprintf(bottom, sizeof(bottom), "WiFi:%s MQTT:%s",
             WiFi.isConnected() ? "OK" : "--", client.connected() ? "OK" : "--");
  } else if ((now / 3000) % 3 == 1) {
    snprintf(top, sizeof(top), "Den:%s Quat:%s", lightState ? "ON" : "OFF", fanState ? "ON" : "OFF");
    snprintf(bottom, sizeof(bottom), "Den san:%s", porchLightState ? "ON" : "OFF");
  } else {
    if (ambientLux < 0) snprintf(top, sizeof(top), "Lux: CHUA CO DL");
    else snprintf(top, sizeof(top), "Lux:%.0f", ambientLux.load());
    snprintf(bottom, sizeof(bottom), "Den san:%s", porchLightState ? "ON" : "OFF");
  }
  lcdLine(0, top);
  lcdLine(1, bottom);
}

void writeDoorAngle(int angle) {
  // SG90 calibration: 600-2400 us, 50 Hz. Verify travel without load.
  const uint32_t pulseUs = 600 + constrain(angle, 0, 180) * 1800 / 180;
  const uint32_t duty = pulseUs * 65535UL / 20000UL;
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWrite(DOOR_SERVO_PIN, duty);
#else
  ledcWrite(2, duty);
#endif
}

bool initCardReader() {
  digitalWrite(13, HIGH);
  digitalWrite(33, LOW);
  delay(10);
  digitalWrite(33, HIGH);
  delay(50);
  cardReader.PCD_Init();
  pinMode(33, OUTPUT); digitalWrite(33, HIGH); // Keep reset released.
  delay(50);
  cardReader.PCD_AntennaOn();
  cardReader.PCD_SetAntennaGain(MFRC522::RxGain_max);
  const byte version = cardReader.PCD_ReadRegister(MFRC522::VersionReg);
  rfidVersion = version;
  Serial.printf("[RFID] SPI SS=13 SCK=14 MOSI=23 MISO=32 RST=33 | version=0x%02X\n", version);
  if (version == 0 || version == 0xFF) {
    Serial.println("[RFID] No SPI response; will retry in 5 seconds");
    return false;
  }
  const byte ask = cardReader.PCD_ReadRegister(MFRC522::TxASKReg);
  const byte antenna = cardReader.PCD_ReadRegister(MFRC522::TxControlReg) & 0x03;
  if (cardReader.PCD_ReadRegister(MFRC522::VersionReg) != version || ask != 0x40 || antenna != 0x03) {
    Serial.printf("[RFID] Register check FAILED: ASK=0x%02X antenna=0x%02X\n", ask, antenna);
    return false;
  }
  Serial.printf("[RFID] Reader ready | SPI=%lu Hz | antenna=ON | gain=48dB\n", (unsigned long)MFRC522_SPICLOCK);
  return true;
}

int findDoorCard(const String& uid) {
  for (int i = 0; i < doorCardCount; ++i) if (doorCards[i].uid == uid) return i;
  return -1;
}

bool saveDoorCards() {
  StaticJsonDocument<2048> doc;
  JsonArray cards = doc.to<JsonArray>();
  for (int i = 0; i < doorCardCount; ++i) {
    JsonObject card = cards.createNestedObject();
    card["uid"] = doorCards[i].uid;
    card["name"] = doorCards[i].name;
  }
  String serialized;
  serializeJson(doc, serialized);
  return cardStorageReady && doorSettings.putString("cards_v2", serialized) > 0;
}

void flushDoorEvents() {
  while (client.connected() && doorEventCount > 0) {
    if (!client.publish("esp32/door/event", doorEventQueue[0].c_str())) break;
    for (int i = 1; i < doorEventCount; ++i) doorEventQueue[i-1] = doorEventQueue[i];
    doorEventQueue[--doorEventCount] = "";
  }
}

void publishDoorEvent(const char* event, const char* source, const String& name) {
  StaticJsonDocument<512> doc;
  doc["device"] = CLIENT_ID;
  doc["event_id"] = doorBootId + "_" + String(++doorEventSequence);
  doc["event"] = event;
  doc["source"] = source;
  doc["name"] = name;
  doc["ts"] = millis() / 1000;
  const time_t wallTime = time(nullptr);
  if (wallTime > 1700000000) doc["epoch_s"] = (uint32_t)wallTime;
  String payload;
  serializeJson(doc, payload);
  if (doorEventCount == 16) {
    for (int i = 1; i < 16; ++i) doorEventQueue[i-1] = doorEventQueue[i];
    --doorEventCount;
  }
  doorEventQueue[doorEventCount++] = payload;
  flushDoorEvents();
}

bool doorAlarmActive() {
  const uint32_t until = doorAlarmUntil.load();
  return until != 0 && (int32_t)(until - millis()) > 0;
}

void rejectUnknownDoorCard() {
  const uint32_t now = millis();
  const bool active = doorAlarmActive();
  if (!active) {
    if (doorDeniedCount == 0 || now - doorDeniedWindowMs >= DOOR_DENIED_WINDOW_MS) {
      doorDeniedCount = 0; doorDeniedWindowMs = now;
    }
    ++doorDeniedCount;
  }
  publishDoorEvent("denied", "rfid", "");
  Serial.printf("[RFID] ACCESS DENIED %u/%u\n", doorDeniedCount, DOOR_DENIED_LIMIT);
  if (!active && doorDeniedCount >= DOOR_DENIED_LIMIT) {
    uint32_t until = now + DOOR_ALARM_MS;
    doorAlarmUntil.store(until ? until : 1);
    publishDoorEvent("security_alarm", "rfid", "");
  }
  publishDeviceState();
}

void handleDoorAlarm() {
  const uint32_t until = doorAlarmUntil.load();
  if (until && (int32_t)(millis() - until) >= 0) {
    doorAlarmUntil.store(0);
    doorDeniedCount = 0; doorDeniedWindowMs = 0;
    publishDoorEvent("security_cleared", "auto", "");
    publishDeviceState();
  } else if (!until && doorDeniedCount && millis() - doorDeniedWindowMs >= DOOR_DENIED_WINDOW_MS) {
    doorDeniedCount = 0; doorDeniedWindowMs = 0;
    publishDeviceState();
  }
}
void setDoor(bool open, const char* source, const String& name, bool hold) {
  if (!doorReady) { doorError = "Servo chua san sang"; return; }
  doorOpen = open;
  doorHold = open && hold;
  if (open) doorOpenedMs = millis();
  writeDoorAngle(open ? DOOR_OPEN_DEG : DOOR_CLOSED_DEG);
  publishDoorEvent(open ? "opened" : "closed", source, name);
  publishDeviceState();
}

void initDoor() {
  doorBootId = String((uint32_t)ESP.getEfuseMac(), HEX) + "_" + String(esp_random(), HEX);
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  doorReady = ledcAttachChannel(DOOR_SERVO_PIN, 50, 16, 2);
#else
  doorReady = ledcSetup(2, 50, 16) > 0;
  ledcAttachPin(DOOR_SERVO_PIN, 2);
#endif
  Serial.println(doorReady ? "[SERVO] PWM D17 ready" : "[SERVO] PWM attach FAILED");
  if (doorReady) writeDoorAngle(DOOR_CLOSED_DEG);
  pinMode(13, OUTPUT); digitalWrite(13, HIGH);
  pinMode(33, OUTPUT); digitalWrite(33, HIGH);
  SPI.begin(14, 32, 23, 13);
  rfidReady = initCardReader();
  cardStorageReady = doorSettings.begin("door-rfid", false);
  if (!cardStorageReady) { doorError = "Khong mo duoc bo nho the"; return; }
  doorAutoClose = doorSettings.getBool("auto_close", true);
  doorCloseSeconds = constrain(doorSettings.getUInt("close_s", 5), 1U, 300U);
  const String saved = doorSettings.getString("cards_v2", "");
  if (saved.length()) {
    StaticJsonDocument<2048> doc;
    if (deserializeJson(doc, saved) || !doc.is<JsonArray>() || doc.size() > MAX_DOOR_CARDS) {
      doorError = "Du lieu the loi; khong tu dang ky the";
    } else {
      for (JsonObject card : doc.as<JsonArray>()) {
        const String uid = card["uid"] | "";
        const String name = card["name"] | "";
        if (uid.length() && name.length()) doorCards[doorCardCount++] = {uid, name};
      }
    }
  } else {
    const String oldUid = doorSettings.getString("allowed", "");
    if (oldUid.length()) {
      doorCards[doorCardCount++] = {oldUid, "The da luu"};
      if (!saveDoorCards()) { doorError = "Khong luu duoc the cu"; doorCardCount = 0; }
    }
  }
  Serial.printf("[RFID] %d cards loaded; enroll new cards from app\n", doorCardCount);
}

void handleDoorCommand(JsonDocument& doc) {
  if (!doc.containsKey("door") && !doc.containsKey("door_hold") && !doc.containsKey("door_auto_close") &&
      !doc.containsKey("door_close_s") && !doc.containsKey("rfid_enroll") && !doc.containsKey("rfid_delete") && !doc.containsKey("rfid_rename") && !doc.containsKey("door_alarm_clear")) return;
  doorError = "";
  if (doc["door_alarm_clear"] == true) {
    doorAlarmUntil.store(0);
    doorDeniedCount = 0; doorDeniedWindowMs = 0;
    publishDoorEvent("security_cleared", "app", "");
  }
  if (doc["door_auto_close"].is<bool>()) {
    const bool next = doc["door_auto_close"].as<bool>();
    if (cardStorageReady && doorSettings.putBool("auto_close", next) > 0) {
      doorAutoClose = next;
      if (doorOpen) doorOpenedMs = millis();
    } else doorError = "Khong luu duoc cai dat tu dong dong";
  }
  if (doc["door_close_s"].is<int>()) {
    const uint32_t seconds = constrain(doc["door_close_s"].as<int>(), 1, 300);
    if (cardStorageReady && doorSettings.putUInt("close_s", seconds) > 0) {
      doorCloseSeconds = seconds;
      if (doorOpen) doorOpenedMs = millis();
    } else doorError = "Khong luu duoc thoi gian dong";
  }
  if (doc["door_hold"].is<bool>()) {
    const bool hold = doc["door_hold"].as<bool>();
    if (hold) setDoor(true, "app", "", true);
    else { doorHold = false; if (doorOpen) doorOpenedMs = millis(); }
  }
  if (doc["door"] == "open") setDoor(true, "app", "", false);
  if (doc["door"] == "close") setDoor(false, "app", "", false);
  if (doc["rfid_enroll"].is<bool>() && !doc["rfid_enroll"].as<bool>()) { enrollmentDeadline = 0; enrollmentName = ""; }
  if (doc["rfid_enroll"] == true) {
    String name = doc["rfid_name"] | "";
    name.trim();
    if (!cardStorageReady || !rfidReady) doorError = "Dau doc hoac bo nho the chua san sang";
    else if (doorCardCount >= MAX_DOOR_CARDS) doorError = "Da du 8 the";
    else if (!name.length() || name.length() > 64) doorError = "Ten the can tu 1 den 20 ky tu";
    else { enrollmentName = name; enrollmentDeadline = millis() + 30000UL; if (!enrollmentDeadline) enrollmentDeadline = 1; }
  }
  if (doc["rfid_delete"].is<const char*>() || doc["rfid_rename"].is<const char*>()) {
    const bool deleting = doc["rfid_delete"].is<const char*>();
    String uid = deleting ? doc["rfid_delete"].as<String>() : doc["rfid_rename"].as<String>();
    uid.toUpperCase();
    const int index = findDoorCard(uid);
    String name = doc["rfid_name"] | ""; name.trim();
    if (index < 0) doorError = "Khong tim thay the";
    else if (!deleting && (!name.length() || name.length() > 64)) doorError = "Ten the khong hop le";
    else {
      DoorCardRecord backup[MAX_DOOR_CARDS];
      const int oldCount = doorCardCount;
      for (int i = 0; i < oldCount; ++i) backup[i] = doorCards[i];
      const String previousName = doorCards[index].name;
      if (deleting) { for (int i = index + 1; i < doorCardCount; ++i) doorCards[i-1] = doorCards[i]; --doorCardCount; }
      else doorCards[index].name = name;
      if (!saveDoorCards()) {
        doorCardCount = oldCount;
        for (int i = 0; i < oldCount; ++i) doorCards[i] = backup[i];
        doorError = "Khong luu duoc thay doi the";
      } else publishDoorEvent(deleting ? "deleted" : "renamed", "app", deleting ? previousName : name);
    }
  }
}

void handleDoor() {
  const uint32_t now = millis();
  if (doorReady && doorOpen && doorAutoClose && !doorHold && now - doorOpenedMs >= doorCloseSeconds * 1000UL)
    setDoor(false, "auto", "", false);
  if (enrollmentDeadline && (int32_t)(now - enrollmentDeadline) >= 0) {
    enrollmentDeadline = 0; enrollmentName = "";
    publishDoorEvent("enroll_expired", "app", ""); publishDeviceState();
  }
  if (!cardStorageReady) return;
  if (!rfidReady) {
    static uint32_t lastRetryMs = 0;
    if (now - lastRetryMs >= 5000) { lastRetryMs = now; rfidReady = initCardReader(); }
    return;
  }
  static uint32_t lastPollMs = 0, lastHealthMs = 0;
  if (now - lastPollMs < 75) return;
  lastPollMs = now;
  if (now - lastHealthMs >= 5000) {
    lastHealthMs = now;
    rfidVersion = cardReader.PCD_ReadRegister(MFRC522::VersionReg);
    const byte ask = cardReader.PCD_ReadRegister(MFRC522::TxASKReg);
    const byte antenna = cardReader.PCD_ReadRegister(MFRC522::TxControlReg) & 0x03;
    Serial.printf("[RFID] LIVE version=0x%02X ASK=0x%02X antenna=0x%02X scans=%lu lastUID=%s status=",
        rfidVersion, ask, antenna, (unsigned long)rfidScanCount, rfidLastUid.length() ? rfidLastUid.c_str() : "NONE");
    Serial.println(MFRC522::GetStatusCodeName(rfidLastStatus));
    if (rfidVersion == 0 || rfidVersion == 0xFF || ask != 0x40 || antenna != 0x03) {
      rfidReady = false;
      Serial.println("[RFID] Reader lost configuration; reinitializing");
      publishDeviceState();
      return;
    }
  }
  // Wake both new and halted cards. Latch a presentation until removal,
  // so holding a valid card does not repeatedly reopen the door.
  cardReader.PCD_WriteRegister(MFRC522::TxModeReg, 0x00);
  cardReader.PCD_WriteRegister(MFRC522::RxModeReg, 0x00);
  cardReader.PCD_WriteRegister(MFRC522::ModWidthReg, 0x26);
  byte atqa[2];
  byte atqaSize = sizeof(atqa);
  rfidLastStatus = cardReader.PICC_WakeupA(atqa, &atqaSize);
  if (rfidLastStatus != MFRC522::STATUS_OK && rfidLastStatus != MFRC522::STATUS_COLLISION) {
    if (now - rfidLastSeenMs >= 700) rfidLatched = false;
    return;
  }
  rfidLastStatus = cardReader.PICC_Select(&cardReader.uid);
  if (rfidLastStatus != MFRC522::STATUS_OK) {
    cardReader.PICC_HaltA(); cardReader.PCD_StopCrypto1();
    return;
  }
  String uid;
  for (byte i = 0; i < cardReader.uid.size; ++i) {
    if (cardReader.uid.uidByte[i] < 16) uid += '0';
    uid += String(cardReader.uid.uidByte[i], HEX);
  }
  uid.toUpperCase();
  cardReader.PICC_HaltA(); cardReader.PCD_StopCrypto1();
  rfidLastSeenMs = now;
  rfidLastUid = uid;
  if (rfidLatched && rfidPresentedUid == uid) return;
  rfidLatched = true;
  rfidPresentedUid = uid;
  ++rfidScanCount;
  const int index = findDoorCard(uid);
  Serial.printf("[RFID] UID=%s | known=%s | enrolling=%s\n", uid.c_str(), index >= 0 ? "YES" : "NO", enrollmentDeadline ? "YES" : "NO");
  if (enrollmentDeadline) {
    if (index >= 0) { doorError = "The nay da duoc dang ky"; publishDeviceState(); return; }
    if (doorCardCount >= MAX_DOOR_CARDS) { doorError = "Da du 8 the"; publishDeviceState(); return; }
    doorCards[doorCardCount++] = {uid, enrollmentName};
    if (!saveDoorCards()) { --doorCardCount; doorError = "Khong luu duoc the"; publishDeviceState(); return; }
    enrollmentDeadline = 0; enrollmentName = ""; doorError = "";
    publishDoorEvent("registered", "rfid", doorCards[doorCardCount-1].name);
    publishDeviceState(); return;
  }
  if (index < 0) { rejectUnknownDoorCard(); return; }
  doorDeniedCount = 0; doorDeniedWindowMs = 0;
  setDoor(true, "rfid", doorCards[index].name, doorHold);
}
/* ================================================
   BUZZER
   ================================================ */
void buzzerWrite(bool on) {
#if BUZZER_ACTIVE_LOW
  digitalWrite(BUZZER_PIN, on ? LOW : HIGH);
#else
  digitalWrite(BUZZER_PIN, on ? HIGH : LOW);
#endif
}

void buzzerBeep(bool enable, unsigned long interval = BEEP_MS) {
  static unsigned long last  = 0;
  static bool          state = false;
  static bool wasEnabled = false;
  static unsigned long previousInterval = 0;
  if (!enable) {
    buzzerWrite(false);
    state = false;
    wasEnabled = false;
    return;
  }
  unsigned long now = millis();
  if (!wasEnabled || previousInterval != interval) {
    previousInterval = interval;
    wasEnabled = true;
    state = true;
    last = now;
    buzzerWrite(true);
    return;
  }
  if (now - last >= interval) {
    last  = now;
    state = !state;
    buzzerWrite(state);
  }
}

/* ================================================
   SYS / STATE PUBLISH
   ================================================ */
void publishSysKV(const char* key, const char* value) {
  StaticJsonDocument<200> doc;
  doc["device"] = CLIENT_ID;
  doc["ts"]     = millis() / 1000;
  doc[key]      = value;
  doc["rssi"]   = WiFi.isConnected() ? WiFi.RSSI() : 0;
  char buf[200];
  serializeJson(doc, buf);
  client.publish(TOPIC_SYS, buf);
}

void publishDeviceState() {
  StaticJsonDocument<3072> doc;
  doc["porch_light"] = porchLightState ? "ON" : "OFF";
  doc["device"] = CLIENT_ID;
  doc["ts"]     = millis() / 1000;
  doc["light"]  = lightState ? "ON" : "OFF";
  doc["fan"]    = fanState   ? "ON" : "OFF";
  doc["fan_speed"] = fanSpeed;
  doc["manual_controls_version"] = 1;
  doc["light_timer_version"] = 1;
  doc["fan_timer_version"] = 1;
  doc["fan_min_duty"] = FAN_MIN_DUTY;
  doc["fan_starting"] = fanKickDeadline != 0;
  const uint32_t timerNow = millis();
  doc["light_on_remaining_s"] = lightOnDeadline && (int32_t)(lightOnDeadline - timerNow) > 0 ? (lightOnDeadline - timerNow + 999) / 1000 : 0;
  doc["light_off_remaining_s"] = lightOffDeadline && (int32_t)(lightOffDeadline - timerNow) > 0 ? (lightOffDeadline - timerNow + 999) / 1000 : 0;
  doc["fan_on_remaining_s"] = fanOnDeadline && (int32_t)(fanOnDeadline - timerNow) > 0 ? (fanOnDeadline - timerNow + 999) / 1000 : 0;
  doc["fan_off_remaining_s"] = fanOffDeadline && (int32_t)(fanOffDeadline - timerNow) > 0 ? (fanOffDeadline - timerNow + 999) / 1000 : 0;
  doc["fan_timer_speed"] = fanTimerSpeed;
  doc["fan_ready"] = fanPwmReady;
  doc["firmware"] = "home-remote-v8-shared-alarm";
  doc["porch_auto"] = porchAuto.load();
  doc["door_open"] = doorOpen;
  doc["door_ready"] = doorReady;
  doc["door_controls_version"] = 1;
  doc["door_alarm_version"] = 1;
  doc["door_alarm"] = doorAlarmActive();
  doc["door_denied_count"] = doorDeniedCount;
  const uint32_t alarmUntil = doorAlarmUntil.load();
  doc["door_alarm_remaining_s"] = alarmUntil && (int32_t)(alarmUntil - timerNow) > 0 ? (alarmUntil - timerNow + 999) / 1000 : 0;
  doc["door_auto_close"] = doorAutoClose;
  doc["door_close_s"] = doorCloseSeconds;
  doc["door_hold"] = doorHold;
  doc["door_close_remaining_s"] = doorOpen && doorAutoClose && !doorHold ?
      (doorCloseSeconds * 1000UL > timerNow - doorOpenedMs ? (doorCloseSeconds * 1000UL - (timerNow - doorOpenedMs) + 999) / 1000 : 0) : 0;
  doc["rfid_ready"] = rfidReady;
  doc["rfid_version"] = rfidVersion;
  doc["rfid_last_uid"] = rfidLastUid;
  doc["rfid_scan_count"] = rfidScanCount;
  doc["rfid_last_status"] = (int)rfidLastStatus;
  doc["card_storage_ready"] = cardStorageReady;
  doc["rfid_enrolling"] = enrollmentDeadline != 0;
  doc["rfid_enroll_remaining_s"] = enrollmentDeadline && (int32_t)(enrollmentDeadline - timerNow) > 0 ? (enrollmentDeadline - timerNow + 999) / 1000 : 0;
  doc["rfid_registered"] = doorCardCount > 0;
  doc["door_error"] = doorError;
  JsonArray cards = doc.createNestedArray("rfid_cards");
  for (int i = 0; i < doorCardCount; ++i) {
    JsonObject card = cards.createNestedObject();
    card["uid"] = doorCards[i].uid; card["name"] = doorCards[i].name;
  }
  doc["request_id"] = lastRequestId;
  doc["rssi"]   = WiFi.isConnected() ? WiFi.RSSI() : 0;
  static char buf[3072];
  serializeJson(doc, buf);
  client.publish(TOPIC_STATE, buf, true);
  Serial.print("PUB STATE -> "); Serial.println(buf);
}

/* ================================================
   LIGHT
   ================================================ */
void setLight(bool on) {
  lightState = on;
  digitalWrite(LED_PIN, on ? HIGH : LOW);
  Serial.print("LIGHT => "); Serial.println(on ? "ON" : "OFF");
  publishSysKV("light", on ? "ON" : "OFF");
  publishDeviceState();
}

// One-shot timers run locally even when WiFi or the app is disconnected.
uint32_t timerDeadline(int seconds) {
  if (seconds <= 0) return 0;
  const uint32_t deadline = millis() + (uint32_t)constrain(seconds, 1, 86400) * 1000UL;
  return deadline ? deadline : 1; // Zero is reserved for a cancelled timer.
}

void handleLightTimers() {
  const uint32_t now = millis();
  if (lightOnDeadline && (int32_t)(now - lightOnDeadline) >= 0) {
    lightOnDeadline = 0;
    Serial.println("[LIGHT TIMER] ON");
    setLight(true);
  }
  if (lightOffDeadline && (int32_t)(now - lightOffDeadline) >= 0) {
    lightOffDeadline = 0;
    Serial.println("[LIGHT TIMER] OFF");
    setLight(false);
  }
}
void setPorchLight(bool on) {
  porchLightState = on;
  digitalWrite(PORCH_LIGHT_PIN, (on != PORCH_ACTIVE_LOW) ? HIGH : LOW);
  Serial.printf("[PORCH] %s\n", on ? "ON" : "OFF");
  // MQTT is owned by loop(); never wait for the network in the light task.
  porchPublishPending.store(true);
}

// BH1750 and LCD share I2C: SDA=16, SCL=15.
// Retry missing sensors; never treat a failed reading as darkness.
void handleAutoLight() {
  const unsigned long now = millis();
  if (now - lastLightMs < (lightSensorAddress ? LIGHT_READ_MS : LIGHT_RETRY_MS)) return;
  lastLightMs = now;
  if (!lightSensorAddress) {
    for (uint8_t address : {0x23, 0x5C}) {
      Wire.beginTransmission(address);
      Wire.write(uint8_t(0x13)); // Continuous low resolution: max. 24 ms conversion.
      if (Wire.endTransmission() == 0) {
        lightSensorAddress = address;
        Serial.printf("[BH1750] Ready 0x%02X | SDA=16 SCL=15\n", address);
        return; // Allow first conversion to complete before reading.
      }
    }
    // Retry promptly after reconnecting without flooding the serial monitor.
    static unsigned long lastMissingLogMs = 0;
    if (lastMissingLogMs == 0 || now - lastMissingLogMs >= 5000) {
      lastMissingLogMs = now;
      Serial.println("[BH1750] Not found; check VCC=3V3 GND SDA=16 SCL=15");
    }
    return;
  }
  if (Wire.requestFrom(lightSensorAddress, uint8_t(2)) != 2) {
    while (Wire.available()) Wire.read();
    lightSensorAddress = 0;
    ambientLux = -1;
    Serial.println("[BH1750] Read failed; keeping lamp state");
    return;
  }
  const uint16_t high = Wire.read();
  const uint16_t low = Wire.read();
  ambientLux = ((high << 8) | low) / 1.2f;
  if (porchAuto && !porchLightState && ambientLux < LIGHT_ON_LUX) setPorchLight(true);
  else if (porchAuto && porchLightState && ambientLux >= LIGHT_OFF_LUX) setPorchLight(false);
  static unsigned long lastLogMs = 0;
  if (now - lastLogMs >= 2000) {
    lastLogMs = now;
    Serial.printf("[BH1750] %.1f lux | porch=%s\n", ambientLux.load(),
                  porchLightState ? "ON" : "OFF");
  }
}

void lightTask(void*) {
  for (;;) {
    if (xSemaphoreTake(lightBusMutex, pdMS_TO_TICKS(10)) == pdTRUE) {
      handleAutoLight();
      xSemaphoreGive(lightBusMutex);
    }
    vTaskDelay(pdMS_TO_TICKS(5));
  }
}

void publishLightSensor() {
  StaticJsonDocument<256> doc;
  doc["device"] = CLIENT_ID;
  doc["ts"] = millis() / 1000;
  doc["status"] = ambientLux >= 0 ? "OK" : "FAIL";
  if (ambientLux >= 0) doc["lux"] = ambientLux.load();
  doc["mode"] = "AUTO";
  doc["porch_light"] = porchLightState ? "ON" : "OFF";
  char buf[256];
  serializeJson(doc, buf);
  client.publish("esp32/bh1750/data", buf);
}

/* ================================================
   FAN (BTS7960 PWM)
   ================================================ */
void writeFanPwm(int duty) {
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWrite(FAN_PWM_PIN, duty);
#else
  ledcWrite(0, duty);
#endif
}

void fanInit() {
  pinMode(FAN_PWM_PIN, OUTPUT);
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  fanPwmReady = ledcAttach(FAN_PWM_PIN, FAN_PWM_FREQ, FAN_PWM_RES);
#else
  fanPwmReady = ledcSetup(0, FAN_PWM_FREQ, FAN_PWM_RES) > 0;
  ledcAttachPin(FAN_PWM_PIN, 0);
#endif
  if (fanPwmReady) writeFanPwm(0);
  Serial.println(fanPwmReady ? "[FAN] PWM ready" : "[FAN] PWM attach FAILED");
}

void setFan(bool on, int speed = 255) {
  const bool wasOn = fanState;
  const int previousSpeed = fanSpeed;
  fanState = on && speed > 0 && fanPwmReady;
  // Keep the last usable speed when stopped, for the next timed start.
  if (fanState) fanSpeed = constrain(speed, FAN_MIN_DUTY, 255);
  const bool kick = fanState && (!wasOn || previousSpeed != fanSpeed);
  fanKickDeadline = kick ? millis() + FAN_START_MS : 0;
  if (kick && fanKickDeadline == 0) fanKickDeadline = 1;
  const int duty = fanState ? (kick ? 255 : fanSpeed) : 0;
  if (fanPwmReady) writeFanPwm(duty);
  Serial.printf("[FAN] %s target=%d PWM=%d kick=%s\n", fanState ? "ON" : "OFF", fanSpeed, duty, kick ? "YES" : "NO");
  publishSysKV("fan", fanState ? "ON" : "OFF");
  publishDeviceState();
}

void handleFan() {
  const uint32_t now = millis();
  if (fanOnDeadline && (int32_t)(now - fanOnDeadline) >= 0) {
    fanOnDeadline = 0;
    Serial.println("[FAN TIMER] ON");
    setFan(true, fanTimerSpeed);
  }
  if (fanOffDeadline && (int32_t)(now - fanOffDeadline) >= 0) {
    fanOffDeadline = 0;
    Serial.println("[FAN TIMER] OFF");
    setFan(false);
  }
  if (fanKickDeadline && (int32_t)(millis() - fanKickDeadline) >= 0) {
    fanKickDeadline = 0;
    if (fanPwmReady) writeFanPwm(fanState ? fanSpeed : 0);
    Serial.printf("[FAN] Settled PWM=%d\n", fanState ? fanSpeed : 0);
    publishDeviceState();
  }
}

/* ================================================
   WIFI / MQTT
   ================================================ */
void connectWiFi() {
  WiFi.onEvent([](WiFiEvent_t event, WiFiEventInfo_t info) {
    if (event == ARDUINO_EVENT_WIFI_STA_DISCONNECTED) {
      Serial.print("[WIFI] Disconnected, reason=");
      Serial.println(info.wifi_sta_disconnected.reason);
    }
    if (event == ARDUINO_EVENT_WIFI_STA_GOT_IP) {
      Serial.print("[WIFI] Connected, IP=");
      Serial.println(WiFi.localIP());
    }
  });
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);
  WiFi.setAutoReconnect(true);
  Serial.println("[WIFI] Available 2.4 GHz networks:");
  const int networks = WiFi.scanNetworks();
  for (int i = 0; i < networks; ++i) {
    Serial.printf("[WIFI] SSID=%s channel=%d RSSI=%d\n",
                  WiFi.SSID(i).c_str(), (int)WiFi.channel(i), (int)WiFi.RSSI(i));
  }
  WiFi.scanDelete();
  wifiManager.setConfigPortalBlocking(false);
  wifiManager.setConnectTimeout(30);
  wifiManager.setSaveConnectTimeout(30);
  wifiManager.setConfigPortalTimeout(0);
  Serial.println("WiFi setup: connect to ESP32-Home-Setup, password: home12345");
  Serial.println("Open http://192.168.4.1 and choose Configure WiFi.");
  wifiManager.autoConnect("ESP32-Home-Setup", "home12345");
}

void handleWiFi() {
  static unsigned long disconnectedSince = 0;
  static bool wasConnected = false;
  wifiManager.process();
  if (WiFi.status() == WL_CONNECTED) {
    if (!wasConnected) {
      Serial.print("WiFi connected. IP: ");
      Serial.println(WiFi.localIP());
    }
    wasConnected = true;
    disconnectedSince = 0;
    if (wifiManager.getConfigPortalActive()) wifiManager.stopConfigPortal();
    return;
  }
  wasConnected = false;
  if (disconnectedSince == 0) disconnectedSince = millis();
  if (!wifiManager.getConfigPortalActive() && millis() - disconnectedSince >= 15000) {
    wifiManager.startConfigPortal("ESP32-Home-Setup", "home12345");
  }
}
void connectMQTT() {
  if (WiFi.status() != WL_CONNECTED || client.connected()) return;
  static unsigned long lastAttempt = 0;
  if (millis() - lastAttempt < 5000) return;
  lastAttempt = millis();
  {
    Serial.print("MQTT connecting... ");
    if (client.connect(CLIENT_ID.c_str())) {
      Serial.println("OK ✅");
      client.subscribe(TOPIC_CMD);
      Serial.print("SUB: "); Serial.println(TOPIC_CMD);
      publishSysKV("mqtt", "CONNECTED");
      publishDeviceState();
    } else {
      Serial.print("FAIL rc="); Serial.println(client.state());

    }
  }
}

/* ================================================
   MQTT CALLBACK
   ================================================ */
void callback(char* topic, byte* payload, unsigned int length) {
  String msg;
  msg.reserve(length + 1);
  for (unsigned int i = 0; i < length; i++) msg += (char)payload[i];
  msg.trim();

  Serial.print("MQTT RX | "); Serial.print(topic);
  Serial.print(" => "); Serial.println(msg);

  String lower = msg; lower.toLowerCase();
  if (lower == "light:on"  || lower == "on")  { setLight(true); return; }
  if (lower == "light:off" || lower == "off") { setLight(false); return; }

  StaticJsonDocument<768> doc;
  if (deserializeJson(doc, msg) == DeserializationError::Ok) {
    const char* target = doc["device"] | "";
    // Public demo topics may also carry commands from unrelated projects.
    // Never accept a broadcast command without this ESP32's exact device ID.
    if (!target[0] || CLIENT_ID != target) return;
    lastRequestId = doc["request_id"] | "";
    if (doc["fan_on_timer_s"].is<int>()) {
      fanOnDeadline = timerDeadline(doc["fan_on_timer_s"].as<int>());
      if (fanOnDeadline) fanTimerSpeed = constrain(fanSpeed, FAN_MIN_DUTY, 255);
    }
    if (doc["fan_off_timer_s"].is<int>()) fanOffDeadline = timerDeadline(doc["fan_off_timer_s"].as<int>());
    if (doc["light_on_timer_s"].is<int>()) lightOnDeadline = timerDeadline(doc["light_on_timer_s"].as<int>());
    if (doc["light_off_timer_s"].is<int>()) lightOffDeadline = timerDeadline(doc["light_off_timer_s"].as<int>());
    if (doc["porch_auto"].is<bool>() || doc["porch_light"] == "on" || doc["porch_light"] == "off") {
      if (lightBusMutex && xSemaphoreTake(lightBusMutex, pdMS_TO_TICKS(50)) != pdTRUE) return;
      if (doc["porch_auto"].is<bool>()) porchAuto = doc["porch_auto"].as<bool>();
      if (doc["porch_light"] == "on" || doc["porch_light"] == "off") {
        porchAuto = false;
        setPorchLight(doc["porch_light"] == "on");
      }
      if (lightBusMutex) xSemaphoreGive(lightBusMutex);
    }
    handleDoorCommand(doc);
    if (doc["light"].is<const char*>()) {
      const char* v = doc["light"];
      if (strcmp(v, "on") == 0) { setLight(true); }
      if (strcmp(v, "off") == 0) { setLight(false); }
    }
    if (doc["fan"].is<const char*>()) {
      const char* v = doc["fan"];
      int sp = doc.containsKey("fan_speed") ? (int)doc["fan_speed"] : 255;
      Serial.print("DEBUG fan="); Serial.print(v);
      Serial.print(" speed="); Serial.println(sp);
      if (strcmp(v, "on") == 0)  setFan(true,  sp);
      if (strcmp(v, "off") == 0) setFan(false, sp);
    }
    publishDeviceState();
  }
}

/* ================================================
   SENSOR PUBLISH & LOGIC
   ================================================ */
void checkAlarms() {
  // --- Gas ---
  int mq = analogRead(MQ_AO_PIN);
  isGasDetected = (mq >= MQ_THRESHOLD);

  // --- Flame ---
  int flameAO = analogRead(FLAME_A0);

  // ✅ FIX 1: Dùng INPUT thường (không INPUT_PULLUP)
  //           Module flame đã có pull-up riêng trên board
  int fireD0 = digitalRead(FLAME_D0);

  // ✅ FIX 2: Đảo logic analog — giá trị THẤP mới là có lửa
  //           (ngược với MQ sensor)
  // ✅ FIX 3: Dùng && thay vì || để tránh false positive
  //           Cần cả D0=LOW VÀ analog < ngưỡng mới tính là lửa
  const bool flameNow = (fireD0 == LOW) && (flameAO < FLAME_THRESHOLD);
  static unsigned long lastFlameMs = 0;
  const unsigned long now = millis();
  if (flameNow) {
    lastFlameMs = now;
    isFireDetected = true;
  } else if (isFireDetected && now - lastFlameMs >= FLAME_CLEAR_MS) {
    isFireDetected = false;
  }

  // Limit serial output without slowing sensor checks or buzzer updates.
  static unsigned long lastLogMs = 0;
  if (now - lastLogMs < 1000) return;
  lastLogMs = now;

  // Debug realtime — xem Serial Monitor để kiểm tra ngưỡng thực tế
  Serial.print("[FLAME] A0="); Serial.print(flameAO);
  Serial.print("/4095 | D0="); Serial.print(fireD0);
  Serial.print(" | fire="); Serial.println(isFireDetected ? "FIRE! 🔥" : "normal");
  Serial.print("[GAS]   MQ="); Serial.print(mq);
  Serial.print("/4095 | gas="); Serial.println(isGasDetected ? "DETECTED!" : "normal");
}

// Own the buzzer here so network, LCD and RFID waits cannot hold it ON.
void handleAlarms() {
  checkAlarms();
  const bool safety = isGasDetected || isFireDetected;
  const bool security = doorAlarmActive();
  static bool previousSafety = false, previousSecurity = false;
  if (safety != previousSafety || security != previousSecurity) {
    Serial.printf("[ALARM] gas=%s fire=%s door=%s\n", isGasDetected ? "YES" : "NO",
        isFireDetected ? "YES" : "NO", security ? "YES" : "NO");
    previousSafety = safety; previousSecurity = security;
  }
  // Single owner of the physical buzzer. Gas/fire always takes priority.
  buzzerBeep(safety || security, safety ? BEEP_MS : 500);
}
void alarmTask(void*) {
  for (;;) {
    handleAlarms();
    vTaskDelay(pdMS_TO_TICKS(20));
  }
}

void publishDHT() {
  float t = dht.readTemperature();
  float h = dht.readHumidity();
  bool ok = !(isnan(t) || isnan(h));

  Serial.println("----- SENSORS -----");
  if (ok) {
    Serial.print("Temp: "); Serial.print(t, 1); Serial.println(" °C");
    Serial.print("Hum : "); Serial.print(h, 1); Serial.println(" %");
  } else {
    Serial.println("DHT FAIL ❌");
  }

  StaticJsonDocument<220> doc;
  doc["device"] = CLIENT_ID;
  doc["ts"]     = millis() / 1000;
  if (ok) { doc["status"] = "OK"; doc["temp_c"] = t; doc["hum_pct"] = h; }
  else      doc["status"] = "FAIL";
  char buf[220]; serializeJson(doc, buf);
  client.publish(TOPIC_DHT, buf);
  Serial.print("PUB DHT -> "); Serial.println(buf);
}

void publishMQ() {
  int mq = analogRead(MQ_AO_PIN);
#if USE_MQ_DO
  int mq_do = digitalRead(MQ_DO_PIN);
#endif

  StaticJsonDocument<240> doc;
  doc["device"]    = CLIENT_ID;
  doc["ts"]        = millis() / 1000;
  doc["mq_ao"]     = mq;
  doc["threshold"] = MQ_THRESHOLD;
  doc["gas"]       = isGasDetected ? "DETECTED" : "NORMAL";
#if USE_MQ_DO
  doc["mq_do"] = mq_do;
#endif
  char buf[240]; serializeJson(doc, buf);
  client.publish(TOPIC_MQ, buf);
  Serial.print("PUB MQ  -> "); Serial.println(buf);
}

void publishFlame() {
  int a0 = analogRead(FLAME_A0);
  int d0 = digitalRead(FLAME_D0);

  StaticJsonDocument<260> doc;
  doc["device"]    = CLIENT_ID;
  doc["ts"]        = millis() / 1000;
  doc["flame_a0"]  = a0;
  doc["flame_d0"]  = d0;
  doc["threshold"] = FLAME_THRESHOLD;
  doc["fire"]      = isFireDetected ? "DETECTED" : "NORMAL";

  char buf[260]; serializeJson(doc, buf);
  client.publish(TOPIC_FLAME, buf);
  Serial.print("PUB FLAME -> "); Serial.println(buf);
  Serial.println("-------------------");
}

/* ================================================
   SETUP
   ================================================ */
void setup() {
  Serial.begin(115200);
  Serial.println("[FIRMWARE] home-remote-v8-shared-alarm | LCD=0x27 SDA16 SCL15");
  delay(100);

  // Đèn
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, LOW);
  digitalWrite(PORCH_LIGHT_PIN, PORCH_ACTIVE_LOW ? HIGH : LOW);
  pinMode(PORCH_LIGHT_PIN, OUTPUT);

  // Buzzer
  pinMode(BUZZER_PIN, OUTPUT);
  buzzerWrite(false);

  // Cảm biến khí
  pinMode(MQ_AO_PIN, INPUT);
#if USE_MQ_DO
  pinMode(MQ_DO_PIN, INPUT);
#endif

  // ✅ FIX: Cảm biến lửa — dùng INPUT thường, KHÔNG INPUT_PULLUP
  //         Module flame sensor đã có pull-up resistor trên board rồi
  //         INPUT_PULLUP cũ sẽ xung đột và gây D0 đọc sai
  pinMode(FLAME_A0, INPUT);
  pinMode(FLAME_D0, INPUT);  // ✅ Đã sửa: INPUT thay vì INPUT_PULLUP

  if (xTaskCreate(alarmTask, "alarms", 3072, nullptr, 1, &alarmTaskHandle) != pdPASS) {
    alarmTaskHandle = nullptr;
    Serial.println("[ALARM] Task creation failed; using main loop");
  }

  dht.begin();
  fanInit();
  setFan(false, 0);
  initDoor();
  Wire.begin(16, 15, 100000);
  Wire.setTimeOut(20);
  lightBusMutex = xSemaphoreCreateMutex();
  delay(100); // Allow the LCD backpack power to stabilize.
  initLcd();

  if (!lightBusMutex ||
      xTaskCreate(lightTask, "auto-light", 3072, nullptr, 1, &lightTaskHandle) != pdPASS) {
    lightTaskHandle = nullptr;
    Serial.println("[BH1750] Task unavailable; using main loop");
  }

  connectWiFi();
  configTime(7 * 3600, 0, "pool.ntp.org", "time.nist.gov");
  client.setServer(MQTT_HOST, MQTT_PORT);
  client.setCallback(callback);
  client.setBufferSize(4096);

  Serial.println("SYSTEM READY ✅");
  Serial.println("=== FLAME SENSOR CALIBRATION ===");
  Serial.println("Quan sat gia tri A0 duoi day khi KHONG co lua:");
  Serial.println("FLAME_THRESHOLD nen dat thap hon gia tri binh thuong ~200-300");
  Serial.println("================================");
}

/* ================================================
   LOOP
   ================================================ */
void loop() {
  handleLightTimers();
  handleFan();
  if (!alarmTaskHandle) handleAlarms();
  handleDoor();
  handleDoorAlarm();
  if (!lightTaskHandle) handleAutoLight();
  {
    handleWiFi();
    if (!client.connected()) connectMQTT();
  }
  client.loop();
  flushDoorEvents();
  if (client.connected() && porchPublishPending.exchange(false)) {
    publishSysKV("porch_light", porchLightState ? "ON" : "OFF");
    publishDeviceState();
  }

  unsigned long now = millis();
  static unsigned long lastStatusMs = 0;
  if (now - lastStatusMs >= 5000) {
    lastStatusMs = now;
    Serial.print("[STATUS] WiFi=");
    Serial.print(WiFi.status() == WL_CONNECTED ? "CONNECTED" : "DISCONNECTED");
    Serial.print(" | MQTT=");
    Serial.print(client.connected() ? "CONNECTED" : "DISCONNECTED");
    Serial.print(" | mqtt_rc=");
    Serial.println(client.state());
  }

  handleLcd();

  // Publish lên MQTT mỗi 5 giây
  if (client.connected() && now - lastPublishMs >= PUBLISH_MS) {
    lastPublishMs = now;
    publishDeviceState();
    publishDHT();
    publishLightSensor();
    publishMQ();
    publishFlame();
  }
}

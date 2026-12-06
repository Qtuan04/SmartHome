#include <Arduino.h>
#include <SPI.h>
#include <MFRC522.h>

// Isolated reader test. No Wi-Fi, servo, card enrollment or stored-card changes.
constexpr int CS_PIN = 13, RST_PIN = 33, SCK_PIN = 14;
constexpr int MISO_PIN = 32, MOSI_PIN = 23;
MFRC522 reader(CS_PIN, MFRC522::UNUSED_PIN);
bool ready = false;
unsigned long lastProbe = 0;

byte readVersion(uint32_t speed) {
  SPI.beginTransaction(SPISettings(speed, MSBFIRST, SPI_MODE0));
  digitalWrite(CS_PIN, LOW);
  SPI.transfer(0x80 | (MFRC522::VersionReg & 0x7E));
  const byte value = SPI.transfer(0);
  digitalWrite(CS_PIN, HIGH);
  SPI.endTransaction();
  return value;
}

void probe() {
  pinMode(CS_PIN, OUTPUT);
  digitalWrite(CS_PIN, HIGH);
  pinMode(RST_PIN, OUTPUT);
  digitalWrite(RST_PIN, LOW);
  delay(20);
  digitalWrite(RST_PIN, HIGH);
  delay(150);
  bool responds = false;
  for (uint32_t speed : {100000u, 500000u, 1000000u, 4000000u}) {
    const byte first = readVersion(speed);
    const byte second = readVersion(speed);
    Serial.printf("[RC522 TEST] SPI=%lu Hz version=0x%02X/0x%02X\n",
                  (unsigned long)speed, first, second);
    if (speed == MFRC522_SPICLOCK && first == second && first != 0 && first != 0xFF)
      responds = true;
  }
  if (!responds) {
    Serial.println("[RC522 TEST] FAIL: no stable reader response; no Wi-Fi/servo code is running");
    return;
  }
  reader.PCD_Init();
  delay(100);
  ready = reader.PCD_ReadRegister(MFRC522::TxASKReg) == 0x40;
  Serial.println(ready ? "[RC522 TEST] READY: register read/write OK; present card"
                       : "[RC522 TEST] FAIL: configuration register readback mismatch");
}

void setup() {
  Serial.begin(115200);
  SPI.begin(SCK_PIN, MISO_PIN, MOSI_PIN, CS_PIN);
  Serial.println("[RC522 TEST] isolated build: CS13 SCK14 MOSI23 MISO32 RST33");
  probe();
  lastProbe = millis();
}

void loop() {
  if (!ready) {
    if (millis() - lastProbe >= 5000) { lastProbe = millis(); probe(); }
    delay(10);
    return;
  }
  if (reader.PICC_IsNewCardPresent() && reader.PICC_ReadCardSerial()) {
    Serial.print("[RC522 TEST] CARD UID:");
    for (byte i = 0; i < reader.uid.size; i++) Serial.printf(" %02X", reader.uid.uidByte[i]);
    Serial.println();
    reader.PICC_HaltA();
    reader.PCD_StopCrypto1();
  }
  delay(10);
}

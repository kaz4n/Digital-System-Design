// ============================================================================
// Step 1: receive the counting bytes from the FPGA and check them.
//
// Board : Arduino Nano ESP32  (Arduino IDE: "Arduino Nano ESP32")
// Wiring: FPGA Pmod JA1 (uart_tx_pmod) -> Nano D0 (RX0)
//         FPGA Pmod JA GND             -> Nano GND        <-- don't forget
//
// The FPGA sends 0x00, 0x01, 0x02, ... 0xFF, 0x00, ... every 10 ms (100 bytes/s).
// Every second this sketch prints how many bytes arrived and how many were
// NOT "previous + 1" (sequence errors). Good link = ~100 bytes/s, 0 errors.
// Open Serial Monitor at 115200.
// ============================================================================

const uint32_t FPGA_BAUD = 115200;

uint32_t bytesThisSecond = 0;
uint32_t totalBytes      = 0;
uint32_t seqErrors       = 0;
int      lastByte        = -1;     // -1 = nothing received yet
uint32_t lastPrintMs     = 0;

void setup() {
  Serial.begin(115200);                               // USB to laptop
  Serial1.begin(FPGA_BAUD, SERIAL_8N1, D0, D1);       // RX = D0, TX = D1 (TX unused)
  delay(1000);
  Serial.println("Step 1: waiting for bytes from the FPGA on D0 ...");
}

void loop() {
  while (Serial1.available()) {
    int b = Serial1.read();
    if (lastByte >= 0 && b != ((lastByte + 1) & 0xFF)) {
      seqErrors++;
      Serial.printf("  sequence error: got 0x%02X after 0x%02X\n", b, lastByte);
    }
    lastByte = b;
    bytesThisSecond++;
    totalBytes++;
  }

  if (millis() - lastPrintMs >= 1000) {
    lastPrintMs = millis();
    if (lastByte < 0) {
      Serial.println("no data yet (check wiring, GND, baud rate, FPGA programmed?)");
    } else {
      Serial.printf("bytes/s: %3lu   last: 0x%02X   total: %lu   seq errors: %lu\n",
                    (unsigned long)bytesThisSecond, lastByte,
                    (unsigned long)totalBytes, (unsigned long)seqErrors);
    }
    bytesThisSecond = 0;
  }
}

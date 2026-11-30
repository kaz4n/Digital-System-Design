// ============================================================================
// CubeSat telemetry bridge: FPGA (UART) -> Arduino Nano ESP32 -> Wi-Fi web page
//
// Board  : Arduino Nano ESP32   (Arduino IDE board: "Arduino Nano ESP32")
// Libs   : none (only WiFi + WebServer that come with the ESP32 core)
// Wiring : FPGA Pmod JA1 -> Nano D0 (RX0),  FPGA GND -> Nano GND
//
// Wi-Fi:
//   - If WIFI_SSID below is filled in, the board joins that network
//     (e.g. your phone hotspot / home Wi-Fi). Its IP is printed on Serial.
//   - If it's empty or joining fails within 15 s, the board makes its OWN
//     network "CubeSat-FPGA" (password "cubesat123"); open http://192.168.4.1
//
// Web:
//   GET /        dashboard page (dashboard.h, works offline, no internet needed)
//   GET /data    latest frame as JSON (the page asks ~20 times per second)
//
// Frame from the FPGA (see docs/telemetry_frame.md):
//   0xAA 0x55 LEN(46) payload[46] CHK     CHK = (LEN + payload bytes) mod 256
//   payload = 23 little-endian int16 words
// ============================================================================
#include <WiFi.h>
#include <WebServer.h>
#include "dashboard.h"

// ---------------------------------------------------------------- settings
const char *WIFI_SSID = "";              // your network name, or "" for own access point
const char *WIFI_PASS = "";
const char *AP_SSID   = "CubeSat-FPGA";
const char *AP_PASS   = "cubesat123";    // at least 8 characters
const uint32_t FPGA_BAUD = 115200;

// ---------------------------------------------------------------- frame
const int N_WORDS = 23;
const int LEN     = N_WORDS * 2;

enum Word {
  W_AX, W_AY, W_AZ, W_TEMP, W_GX, W_GY, W_GZ, W_MX, W_MY, W_MZ, W_LIGHT,
  W_ROLL, W_PITCH, W_YAW, W_ACC_ROLL, W_ACC_PITCH, W_MAG_YAW,
  W_TGT_ROLL, W_TGT_YAW, W_CMD_A, W_CMD_B, W_STATUS, W_COUNT
};

int16_t  words[N_WORDS];           // last good frame
uint32_t framesOk = 0, framesBad = 0, lastFrameMs = 0;
uint32_t framesThisSecond = 0, frameRate = 0, rateMs = 0;
bool     haveFrame = false;

// parser state
uint8_t  rxState = 0, rxLen = 0, rxIdx = 0, rxSum = 0;
uint8_t  rxBuf[LEN];

void parseByte(uint8_t b) {
  switch (rxState) {
    case 0: if (b == 0xAA) rxState = 1; break;
    case 1: rxState = (b == 0x55) ? 2 : (b == 0xAA ? 1 : 0); break;
    case 2:
      if (b == LEN) { rxLen = b; rxSum = b; rxIdx = 0; rxState = 3; }
      else rxState = (b == 0xAA) ? 1 : 0;
      break;
    case 3:
      rxBuf[rxIdx++] = b; rxSum += b;
      if (rxIdx == rxLen) rxState = 4;
      break;
    case 4:
      if (b == rxSum) {
        for (int i = 0; i < N_WORDS; i++)
          words[i] = (int16_t)(rxBuf[2 * i] | (rxBuf[2 * i + 1] << 8));
        framesOk++; framesThisSecond++;
        lastFrameMs = millis();
        haveFrame = true;
      } else {
        framesBad++;
      }
      rxState = 0;
      break;
  }
}

// ---------------------------------------------------------------- web
WebServer server(80);

void handleRoot() { server.send_P(200, "text/html", DASHBOARD_HTML); }

void handleData() {
  // q7 = degrees * 128
  auto deg = [](int16_t v) { return v / 128.0f; };
  uint16_t st = (uint16_t)words[W_STATUS];
  char json[900];
  snprintf(json, sizeof(json),
    "{\"ok\":%s,\"age\":%lu,\"fps\":%lu,\"good\":%lu,\"bad\":%lu,"
    "\"roll\":%.2f,\"pitch\":%.2f,\"yaw\":%.2f,"
    "\"accRoll\":%.2f,\"accPitch\":%.2f,\"magYaw\":%.2f,"
    "\"tgtRoll\":%.2f,\"tgtYaw\":%.2f,"
    "\"ax\":%d,\"ay\":%d,\"az\":%d,\"gx\":%d,\"gy\":%d,\"gz\":%d,"
    "\"mx\":%d,\"my\":%d,\"mz\":%d,\"temp\":%.2f,\"light\":%d,"
    "\"cmdA\":%d,\"cmdB\":%d,\"count\":%u,"
    "\"mpuOk\":%d,\"magOk\":%d,\"cal\":%d,\"enA\":%d,\"enB\":%d,\"invA\":%d,\"invB\":%d,"
    "\"kp\":%d,\"kd\":%d}",
    haveFrame ? "true" : "false", (unsigned long)(millis() - lastFrameMs), (unsigned long)frameRate,
    (unsigned long)framesOk, (unsigned long)framesBad,
    deg(words[W_ROLL]), deg(words[W_PITCH]), deg(words[W_YAW]),
    deg(words[W_ACC_ROLL]), deg(words[W_ACC_PITCH]), deg(words[W_MAG_YAW]),
    deg(words[W_TGT_ROLL]), deg(words[W_TGT_YAW]),
    words[W_AX], words[W_AY], words[W_AZ], words[W_GX], words[W_GY], words[W_GZ],
    words[W_MX], words[W_MY], words[W_MZ], words[W_TEMP] / 340.0f + 36.53f, words[W_LIGHT],
    words[W_CMD_A], words[W_CMD_B], (uint16_t)words[W_COUNT],
    st & 1, (st >> 1) & 1, (st >> 2) & 1, (st >> 3) & 1, (st >> 4) & 1, (st >> 5) & 1, (st >> 6) & 1,
    ((st >> 8) & 0xF) * 16, ((st >> 12) & 0xF) * 4);
  server.sendHeader("Cache-Control", "no-store");
  server.send(200, "application/json", json);
}

void startWifi() {
  if (strlen(WIFI_SSID) > 0) {
    Serial.printf("Joining Wi-Fi \"%s\" ", WIFI_SSID);
    WiFi.mode(WIFI_STA);
    WiFi.begin(WIFI_SSID, WIFI_PASS);
    for (int i = 0; i < 30 && WiFi.status() != WL_CONNECTED; i++) { delay(500); Serial.print('.'); }
    if (WiFi.status() == WL_CONNECTED) {
      Serial.printf("\nConnected. Open http://%s\n", WiFi.localIP().toString().c_str());
      return;
    }
    Serial.println("\nCould not join, starting own access point instead.");
  }
  WiFi.mode(WIFI_AP);
  WiFi.softAP(AP_SSID, AP_PASS);
  Serial.printf("Access point \"%s\" (password \"%s\"). Open http://%s\n",
                AP_SSID, AP_PASS, WiFi.softAPIP().toString().c_str());
}

// ---------------------------------------------------------------- main
void setup() {
  Serial.begin(115200);
  Serial1.setRxBufferSize(1024);
  Serial1.begin(FPGA_BAUD, SERIAL_8N1, D0, D1);   // RX = D0 (from FPGA), TX = D1 unused
  delay(500);
  Serial.println("\nCubeSat telemetry bridge");
  startWifi();
  server.on("/", handleRoot);
  server.on("/data", handleData);
  server.begin();
}

void loop() {
  while (Serial1.available()) parseByte((uint8_t)Serial1.read());
  server.handleClient();

  if (millis() - rateMs >= 1000) {
    rateMs = millis();
    frameRate = framesThisSecond;
    framesThisSecond = 0;
    if (haveFrame)
      Serial.printf("frames/s %lu  ok %lu  bad %lu  roll %.1f pitch %.1f yaw %.1f  light %d\n",
                    (unsigned long)frameRate, (unsigned long)framesOk, (unsigned long)framesBad,
                    words[W_ROLL] / 128.0f, words[W_PITCH] / 128.0f, words[W_YAW] / 128.0f, words[W_LIGHT]);
    else
      Serial.println("no frames from FPGA yet (wiring? GND? FPGA programmed?)");
  }
}

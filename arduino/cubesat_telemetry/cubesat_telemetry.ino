// ============================================================================
// CubeSat telemetry bridge: FPGA (UART) -> Arduino Nano ESP32 -> Wi-Fi web page
//
// Board  : Arduino Nano ESP32   (Arduino IDE board: "Arduino Nano ESP32")
// Libs   : none (only WiFi + WebServer that come with the ESP32 core)
// Wiring : FPGA Pmod JA1 -> Nano D0 (RX0),  FPGA GND -> Nano GND
//          Motor driver L9110S (dual H-bridge module):
//            D9 -> A-IA   D8 -> A-IB     (motor A = wheel A, yaw)
//            D4 -> B-IA   D5 -> B-IB     (motor B = wheel B, roll)
//
// Motors:
//   The FPGA computes the wheel commands (PD controller, fixed point) and sends
//   them in every frame: cmd_a / cmd_b = -4095 .. +4095, plus "wheel enabled"
//   bits in the status word. This sketch only turns them into PWM + direction.
//   The L9110 has no separate enable/PWM pin, just two inputs per motor:
//     IA = PWM, IB = 0  -> forward          IA = 0, IB = PWM -> backward
//     IA = 0,   IB = 0  -> coast (stop)
//   so all four inputs are PWM outputs.
//   Safety: if no good frame arrives for MOTOR_TIMEOUT_MS, both motors stop.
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
//   0xAA 0x55 LEN(60) payload[60] CHK     CHK = (LEN + payload bytes) mod 256
//   payload = 30 little-endian int16 words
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

// motor driver pins and PWM
const int PIN_A_IA = D9, PIN_A_IB = D8;    // L9110 motor A inputs
const int PIN_B_IA = D4, PIN_B_IB = D5;    // L9110 motor B inputs
const uint32_t PWM_HZ   = 20000;   // 20 kHz: above hearing, no motor whine
const int      PWM_BITS = 10;      // duty 0..1023 (cmd 0..4095 is divided by 4)
const uint32_t MOTOR_TIMEOUT_MS = 200;

// ---------------------------------------------------------------- frame
const int N_WORDS = 30;
const int LEN     = N_WORDS * 2;

enum Word {
  W_AX, W_AY, W_AZ, W_TEMP, W_GX, W_GY, W_GZ, W_MX, W_MY, W_MZ, W_LIGHT,
  W_ROLL, W_PITCH, W_YAW, W_ACC_ROLL, W_ACC_PITCH, W_MAG_YAW,
  W_TGT_ROLL, W_TGT_YAW, W_CMD_A, W_CMD_B, W_STATUS, W_COUNT,
  W_LIGHT_RAW, W_DAC, W_DAC_MEAS, W_XADC_RATE, W_DAC_RATE, W_STATUS2, W_CONV_RATE
};

int16_t  words[N_WORDS];           // last good frame
uint32_t framesOk = 0, framesBad = 0, lastFrameMs = 0;
uint32_t framesThisSecond = 0, frameRate = 0, rateMs = 0;
bool     haveFrame = false;

void motorsUpdate();      // defined further down, called by the parser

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
        motorsUpdate();
      } else {
        framesBad++;
      }
      rxState = 0;
      break;
  }
}

// ---------------------------------------------------------------- motors
// The ESP32 Arduino core changed its PWM (LEDC) functions in version 3.
#if ESP_ARDUINO_VERSION_MAJOR >= 3
void pwmSetup(int pin, int channel) { ledcAttach(pin, PWM_HZ, PWM_BITS); }
void pwmWrite(int pin, int channel, uint32_t duty) { ledcWrite(pin, duty); }
#else
void pwmSetup(int pin, int channel) { ledcSetup(channel, PWM_HZ, PWM_BITS); ledcAttachPin(pin, channel); }
void pwmWrite(int pin, int channel, uint32_t duty) { ledcWrite(channel, duty); }
#endif

bool motorsOn = false;    // shown on the dashboard

// One wheel: cmd > 0 -> PWM on IA ("forward"); cmd < 0 -> PWM on IB;
// cmd = 0 or disabled -> both inputs low (motor coasts).
void driveWheel(int ia, int chA, int ib, int chB, int16_t cmd, bool enabled) {
  if (!enabled) cmd = 0;
  int mag = cmd < 0 ? -cmd : cmd;
  if (mag > 4095) mag = 4095;
  uint32_t duty = (uint32_t)mag >> (12 - PWM_BITS);
  pwmWrite(ia, chA, cmd > 0 ? duty : 0);
  pwmWrite(ib, chB, cmd < 0 ? duty : 0);
}

void motorsSetup() {
  int pins[] = {PIN_A_IA, PIN_A_IB, PIN_B_IA, PIN_B_IB};
  for (int ch = 0; ch < 4; ch++) {
    pwmSetup(pins[ch], ch);
    pwmWrite(pins[ch], ch, 0);           // all inputs low = motors off
  }
}

// Called after every good frame, and from loop() to catch a silent FPGA.
void motorsUpdate() {
  uint16_t st = (uint16_t)words[W_STATUS];
  bool fresh = haveFrame && (millis() - lastFrameMs) < MOTOR_TIMEOUT_MS;
  bool enA = fresh && ((st >> 3) & 1);     // status bit 3: wheel A enabled (SW0, sensors ok)
  bool enB = fresh && ((st >> 4) & 1);     // status bit 4: wheel B enabled (SW1, sensors ok)
  motorsOn = enA || enB;
  driveWheel(PIN_A_IA, 0, PIN_A_IB, 1, words[W_CMD_A], enA);
  driveWheel(PIN_B_IA, 2, PIN_B_IB, 3, words[W_CMD_B], enB);
}

// ---------------------------------------------------------------- web
WebServer server(80);

void handleRoot() { server.send_P(200, "text/html", DASHBOARD_HTML); }

void handleData() {
  // q7 = degrees * 128
  auto deg = [](int16_t v) { return v / 128.0f; };
  uint16_t st = (uint16_t)words[W_STATUS];
  char json[1200];
  snprintf(json, sizeof(json),
    "{\"ok\":%s,\"age\":%lu,\"fps\":%lu,\"good\":%lu,\"bad\":%lu,"
    "\"roll\":%.2f,\"pitch\":%.2f,\"yaw\":%.2f,"
    "\"accRoll\":%.2f,\"accPitch\":%.2f,\"magYaw\":%.2f,"
    "\"tgtRoll\":%.2f,\"tgtYaw\":%.2f,"
    "\"ax\":%d,\"ay\":%d,\"az\":%d,\"gx\":%d,\"gy\":%d,\"gz\":%d,"
    "\"mx\":%d,\"my\":%d,\"mz\":%d,\"temp\":%.2f,\"light\":%d,"
    "\"cmdA\":%d,\"cmdB\":%d,\"count\":%u,"
    "\"mpuOk\":%d,\"magOk\":%d,\"cal\":%d,\"enA\":%d,\"enB\":%d,\"invA\":%d,\"invB\":%d,"
    "\"kp\":%d,\"kd\":%d,\"motors\":%d,"
    "\"lightRaw\":%d,\"dac\":%d,\"dacMeas\":%d,\"xadcRate\":%d,\"dacRate\":%d,\"convRate\":%u,"
    "\"dacSrc\":%d,\"sun\":%d,\"tilt\":%d}",
    haveFrame ? "true" : "false", (unsigned long)(millis() - lastFrameMs), (unsigned long)frameRate,
    (unsigned long)framesOk, (unsigned long)framesBad,
    deg(words[W_ROLL]), deg(words[W_PITCH]), deg(words[W_YAW]),
    deg(words[W_ACC_ROLL]), deg(words[W_ACC_PITCH]), deg(words[W_MAG_YAW]),
    deg(words[W_TGT_ROLL]), deg(words[W_TGT_YAW]),
    words[W_AX], words[W_AY], words[W_AZ], words[W_GX], words[W_GY], words[W_GZ],
    words[W_MX], words[W_MY], words[W_MZ], words[W_TEMP] / 340.0f + 36.53f, words[W_LIGHT],
    words[W_CMD_A], words[W_CMD_B], (uint16_t)words[W_COUNT],
    st & 1, (st >> 1) & 1, (st >> 2) & 1, (st >> 3) & 1, (st >> 4) & 1, (st >> 5) & 1, (st >> 6) & 1,
    ((st >> 8) & 0xF) * 16, ((st >> 12) & 0xF) * 4, motorsOn ? 1 : 0,
    words[W_LIGHT_RAW], words[W_DAC], words[W_DAC_MEAS], words[W_XADC_RATE], words[W_DAC_RATE],
    (uint16_t)words[W_CONV_RATE], words[W_STATUS2] & 3, (words[W_STATUS2] >> 2) & 1, (words[W_STATUS2] >> 3) & 1);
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
  motorsSetup();                                  // driver pins low = motors off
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

  // FPGA went silent (unplugged, reprogrammed, reset): stop the wheels
  if (motorsOn && millis() - lastFrameMs >= MOTOR_TIMEOUT_MS) motorsUpdate();

  if (millis() - rateMs >= 1000) {
    rateMs = millis();
    frameRate = framesThisSecond;
    framesThisSecond = 0;
    if (haveFrame) {
      Serial.printf("frames/s %lu  ok %lu  bad %lu  roll %.1f pitch %.1f yaw %.1f  light %d  dac %d (src %d) meas %d  xadc %d/s dac %d/s conv %u/s  %s%s\n",
                    (unsigned long)frameRate, (unsigned long)framesOk, (unsigned long)framesBad,
                    words[W_ROLL] / 128.0f, words[W_PITCH] / 128.0f, words[W_YAW] / 128.0f, words[W_LIGHT],
                    words[W_DAC], words[W_STATUS2] & 3, words[W_DAC_MEAS], words[W_XADC_RATE], words[W_DAC_RATE],
                    (uint16_t)words[W_CONV_RATE], (words[W_STATUS2] & 4) ? "SUN" : "ECLIPSE",
                    (words[W_STATUS2] & 8) ? " TILT-ALARM" : "");
      // what the motor driver gets right now (which input has PWM, duty 0..1023)
      uint16_t st = (uint16_t)words[W_STATUS];
      bool fresh = (millis() - lastFrameMs) < MOTOR_TIMEOUT_MS;
      bool enA = fresh && ((st >> 3) & 1), enB = fresh && ((st >> 4) & 1);
      int16_t ca = enA ? words[W_CMD_A] : 0, cb = enB ? words[W_CMD_B] : 0;
      Serial.printf("  motors: A %s cmd %5d -> %s duty %4d   B %s cmd %5d -> %s duty %4d\n",
                    enA ? "on " : "off", words[W_CMD_A], ca > 0 ? "D9(IA)" : ca < 0 ? "D8(IB)" : "none  ",
                    (ca < 0 ? -ca : ca) >> (12 - PWM_BITS),
                    enB ? "on " : "off", words[W_CMD_B], cb > 0 ? "D4(IA)" : cb < 0 ? "D5(IB)" : "none  ",
                    (cb < 0 ? -cb : cb) >> (12 - PWM_BITS));
    }
    else
      Serial.println("no frames from FPGA yet (wiring? GND? FPGA programmed?)");
  }
}

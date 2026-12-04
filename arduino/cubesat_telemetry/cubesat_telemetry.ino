// ============================================================================
// CubeSat telemetry bridge: FPGA (UART) -> Arduino Nano ESP32 -> Wi-Fi (MQTT + web page)
//
// Board  : Arduino Nano ESP32   (arduino-cli FQBN arduino:esp32:nano_nora, core 2.0.18)
// Libs   : PubSubClient 2.8 (arduino-cli lib install PubSubClient); WiFi, WebServer from the core
// Wiring : FPGA Pmod JA1 -> Nano D0 (RX0),  FPGA GND -> Nano GND
//          FPGA Pmod JA4 -> Nano D2 (latency strobe, optional); Nano D3 = "frame parsed" debug output
//          Motor driver L9110S (dual H-bridge module):
//            D9 -> A-IA   D8 -> A-IB     (motor A = wheel A, pitch)
//            D4 -> B-IA   D5 -> B-IB     (motor B = wheel B, roll)
//
// Structure (two FreeRTOS tasks, so Wi-Fi / MQTT can never stall the UART):
//   uartTask (priority 3): reads Serial1, runs the frame parser (frame_parser.h:
//     sync AA 55, LEN, CRC-8, resync, counters), measures latency, drives the motors,
//     copies the newest frame into a shared snapshot (spinlock protected).
//   loop()  (priority 1): web server, MQTT (reconnect with back-off, publish JSON
//     at 2 Hz), 1 Hz status line on USB Serial.
//
// Motors:
//   The FPGA computes the wheel commands (PD controller, fixed point) and sends
//   them in every frame: cmd_a / cmd_b = -4095 .. +4095, plus "wheel enabled"
//   bits in the status word. This sketch only turns them into PWM + direction.
//   L9110: IA = PWM, IB = 0 -> forward; IA = 0, IB = PWM -> backward; 0/0 -> coast.
//   Duty is capped at MAX_DUTY (80 %) because the motors run from USB 5 V.
//   Safety: if no good frame arrives for MOTOR_TIMEOUT_MS, both motors stop.
//
// Latency: the FPGA raises JA4 for 100 us when it latches the data of a frame.
//   An interrupt on D2 stores micros(); when that frame has been parsed and
//   checked, latency_us = now - strobe time (FPGA sample latch -> ESP32 has it).
//
// Wi-Fi / MQTT: put the network and broker in secrets.h (copy secrets.example.h,
//   it is git-ignored). The board always also opens its own access point
//   "CubeSat-FPGA" (password "cubesat123", dashboard at http://192.168.4.1).
//   MQTT topic: ccen408/cubesat/telemetry (JSON, 2 Hz), ccen408/cubesat/status
//   (retained "online"/"offline").
//
// USB Serial commands: 'L' toggles a per-frame log line
//   F,<frame_count>,<latency_us>,<frames_ok>,<crc_errors>,<header_errors>,<lost_frames>
//   (used by tools/loss_test.py)
//   'A' toggles the "slow scope": A0 (the DAC RC node) sampled at 1 kHz, lines
//   A,<micros>,<millivolts>   (used by tools/esp32_scope.py)
// ============================================================================
#include <WiFi.h>
#include <WebServer.h>
#include <PubSubClient.h>
#include "frame_parser.h"
#include "dashboard.h"

#if __has_include("secrets.h")
#include "secrets.h"
#endif
#ifndef WIFI_SSID
#define WIFI_SSID ""            // "" = only the board's own access point, no MQTT
#define WIFI_PASS ""
#endif
#ifndef MQTT_HOST
#define MQTT_HOST "192.168.3.105"
#endif
#ifndef MQTT_PORT
#define MQTT_PORT 1883
#endif

// ---------------------------------------------------------------- settings
const char *AP_SSID   = "CubeSat-FPGA";
const char *AP_PASS   = "cubesat123";    // at least 8 characters
const char *TOPIC     = "ccen408/cubesat/telemetry";
const char *TOPIC_ST  = "ccen408/cubesat/status";
const uint32_t FPGA_BAUD = 460800;     // FPGA UART: 66-byte frame in 1.43 ms
const uint32_t MQTT_PERIOD_MS = 500;     // 2 Hz (brief: at least 1 Hz)
const int PIN_STROBE = D2;
const int PIN_DEBUG  = D3;               // high ~1 ms after each good frame (scope: JA4 -> D3 = latency)

// motor driver pins and PWM
const int PIN_A_IA = D9, PIN_A_IB = D8;    // L9110 motor A inputs
const int PIN_B_IA = D4, PIN_B_IB = D5;    // L9110 motor B inputs
const uint32_t PWM_HZ   = 2000;    // 2 kHz: the L9110S switches too slowly for 20 kHz (lost torque, heat)
const int      PWM_BITS = 10;      // duty 0..1023 (cmd 0..4095 is divided by 4)
const uint32_t MAX_DUTY = 818;     // 80 % of 1023 (USB-C 5 V module)
const uint32_t MIN_DUTY = 614;     // 60 %: the self-test duty that starts the motors in the cube (45 % was not enough)
const int      CMD_DEADBAND = 40;  // |cmd| below this = wheel off (about 0.3 deg at Kp = 128/deg)
const uint32_t TEST_DUTY = 818;    // 80 %: motor self-test (Serial 'M')
const uint32_t MOTOR_TIMEOUT_MS = 200;

// ---------------------------------------------------------------- frame words
enum Word {
  W_AX, W_AY, W_AZ, W_TEMP, W_GX, W_GY, W_GZ, W_MX, W_MY, W_MZ, W_LIGHT,
  W_ROLL, W_PITCH, W_YAW, W_ACC_ROLL, W_ACC_PITCH, W_MAG_YAW,
  W_TGT_ROLL, W_TGT_YAW, W_CMD_A, W_CMD_B, W_STATUS, W_COUNT,
  W_LIGHT_RAW, W_DAC, W_DAC_MEAS, W_XADC_RATE, W_DAC_RATE, W_STATUS2, W_CONV_RATE, W_INJ
};

// ---------------------------------------------------------------- shared state
struct Snapshot {
  int16_t  words[FP_N_WORDS];
  bool     haveFrame;
  uint32_t lastFrameMs, framesOk, crcErrors, headerErrors, bytesSkipped, lostFrames, restarts;
  uint32_t latencyUs, latMinUs, latMaxUs, frameRate;
  bool     motorsOn;
};
Snapshot shared = {};
portMUX_TYPE lock = portMUX_INITIALIZER_UNLOCKED;
volatile bool frameLog = false;
volatile bool scopeOn = false;
const int PIN_SCOPE = A0;

Snapshot snapshot() {                     // consistent copy for loop()
  Snapshot s;
  portENTER_CRITICAL(&lock); s = shared; portEXIT_CRITICAL(&lock);
  return s;
}

// ---------------------------------------------------------------- latency strobe
volatile uint32_t strobeUs = 0;
void IRAM_ATTR onStrobe() { strobeUs = micros(); }

// ---------------------------------------------------------------- motors
#if ESP_ARDUINO_VERSION_MAJOR >= 3
void pwmSetup(int pin, int channel) { ledcAttach(pin, PWM_HZ, PWM_BITS); }
void pwmWrite(int pin, int channel, uint32_t duty) { ledcWrite(pin, duty); }
#else
void pwmSetup(int pin, int channel) { ledcSetup(channel, PWM_HZ, PWM_BITS); ledcAttachPin(pin, channel); }
void pwmWrite(int pin, int channel, uint32_t duty) { ledcWrite(channel, duty); }
#endif

// Static-friction compensation: |cmd| 40..4095 maps to MIN_DUTY..MAX_DUTY, so a small
// error still gives a duty that actually turns the geared motor (slowly).
uint32_t dutyOf(int16_t cmd) {
  int mag = cmd < 0 ? -cmd : cmd;
  if (mag > 4095) mag = 4095;
  if (mag < CMD_DEADBAND) return 0;
  return MIN_DUTY + (uint32_t)(mag - CMD_DEADBAND) * (MAX_DUTY - MIN_DUTY) / (4095 - CMD_DEADBAND);
}

// Motor self-test (Serial 'M'): A forward, A backward, B forward, B backward, 1.5 s each
// at TEST_DUTY, independent of the FPGA. Checks driver wiring and motor power.
volatile uint32_t motorTestStart = 0;   // millis() when started, 0 = off
bool motorTestStep() {                  // called by uartTask; true while the test owns the motors
  if (!motorTestStart) return false;
  uint32_t t = millis() - motorTestStart;
  int step = t / 1500;
  pwmWrite(PIN_A_IA, 0, step == 0 ? TEST_DUTY : 0);
  pwmWrite(PIN_A_IB, 1, step == 1 ? TEST_DUTY : 0);
  pwmWrite(PIN_B_IA, 2, step == 2 ? TEST_DUTY : 0);
  pwmWrite(PIN_B_IB, 3, step == 3 ? TEST_DUTY : 0);
  if (step >= 4) { motorTestStart = 0; return false; }
  return true;
}

// One wheel: cmd > 0 -> PWM on IA ("forward"); cmd < 0 -> PWM on IB; else coast.
void driveWheel(int ia, int chA, int ib, int chB, int16_t cmd, bool enabled) {
  if (!enabled) cmd = 0;
  uint32_t duty = dutyOf(cmd);
  pwmWrite(ia, chA, cmd > 0 ? duty : 0);
  pwmWrite(ib, chB, cmd < 0 ? duty : 0);
}

void motorsSetup() {
  int pins[] = {PIN_A_IA, PIN_A_IB, PIN_B_IA, PIN_B_IB};
  for (int ch = 0; ch < 4; ch++) { pwmSetup(pins[ch], ch); pwmWrite(pins[ch], ch, 0); }
}

// only called from uartTask
bool motorsUpdate(const int16_t *w, bool fresh) {
  uint16_t st = (uint16_t)w[W_STATUS];
  bool enA = fresh && ((st >> 3) & 1);     // status bit 3: wheel A enabled (SW0, sensors ok, SUN)
  bool enB = fresh && ((st >> 4) & 1);     // status bit 4: wheel B enabled
  driveWheel(PIN_A_IA, 0, PIN_A_IB, 1, w[W_CMD_A], enA);
  driveWheel(PIN_B_IA, 2, PIN_B_IB, 3, w[W_CMD_B], enB);
  return enA || enB;
}

// ---------------------------------------------------------------- UART task
FrameParser parser;
TaskHandle_t uartTaskHandle = nullptr;
void onUartData() { if (uartTaskHandle) xTaskNotifyGive(uartTaskHandle); }   // UART driver: data arrived

struct LogRec { uint16_t count; uint32_t lat, ok, crc, hdr, lost; };
const int LOG_N = 64;
LogRec logBuf[LOG_N];
volatile uint32_t logHead = 0;
uint32_t logTail = 0;

void uartTask(void *) {
  uint32_t lastGoodMs = 0, rateMs = millis(), nThisSecond = 0, rate = 0;
  uint32_t latMin = UINT32_MAX, latMax = 0, latMinShown = 0, latMaxShown = 0;
  bool motorsOn = false, have = false;
  for (;;) {
    while (Serial1.available()) {
      if (!parser.feed((uint8_t)Serial1.read())) continue;
      // ---- a good frame
      uint32_t now = micros();
      uint32_t lat = now - strobeUs;
      if (lat > 20000) lat = 0;              // no strobe wired / missed: 0 = unknown
      if (lat) { if (lat < latMin) latMin = lat; if (lat > latMax) latMax = lat; }
      digitalWrite(PIN_DEBUG, HIGH);
      lastGoodMs = millis(); have = true; nThisSecond++;
      if (!motorTestStep()) motorsOn = motorsUpdate(parser.words, true);
      portENTER_CRITICAL(&lock);
      memcpy(shared.words, parser.words, sizeof(shared.words));
      shared.haveFrame = true; shared.lastFrameMs = lastGoodMs; shared.latencyUs = lat;
      shared.framesOk = parser.frames_ok; shared.crcErrors = parser.crc_errors;
      shared.headerErrors = parser.header_errors; shared.bytesSkipped = parser.bytes_skipped;
      shared.lostFrames = parser.lost_frames; shared.restarts = parser.restarts;
      shared.motorsOn = motorsOn;
      portEXIT_CRITICAL(&lock);
      if (frameLog) {                       // printed by loop(), so USB never delays parsing
        LogRec &r = logBuf[logHead % LOG_N];
        r = {(uint16_t)parser.words[W_COUNT], lat, parser.frames_ok, parser.crc_errors,
             parser.header_errors, parser.lost_frames};
        logHead++;
      }
    }
    // error counters also change without a good frame
    portENTER_CRITICAL(&lock);
    shared.crcErrors = parser.crc_errors; shared.headerErrors = parser.header_errors;
    shared.bytesSkipped = parser.bytes_skipped;
    portEXIT_CRITICAL(&lock);
    // FPGA went silent (unplugged, reprogrammed, reset): stop the wheels
    if (motorsOn && (!have || millis() - lastGoodMs >= MOTOR_TIMEOUT_MS)) {
      motorsOn = motorsUpdate(parser.words, false);
      portENTER_CRITICAL(&lock); shared.motorsOn = false; portEXIT_CRITICAL(&lock);
    }
    if (millis() - rateMs >= 1000) {
      rateMs += 1000; rate = nThisSecond; nThisSecond = 0;
      latMinShown = latMin == UINT32_MAX ? 0 : latMin; latMaxShown = latMax;
      latMin = UINT32_MAX; latMax = 0;
      portENTER_CRITICAL(&lock);
      shared.frameRate = rate; shared.latMinUs = latMinShown; shared.latMaxUs = latMaxShown;
      portEXIT_CRITICAL(&lock);
    }
    ulTaskNotifyTake(pdTRUE, 1);            // woken by onReceive (or after 1 ms for the watchdog)
    digitalWrite(PIN_DEBUG, LOW);
  }
}

// ---------------------------------------------------------------- slow scope (A0, 1 kHz)
// Burst mode (Serial 'B'): 10 000 samples of A0 at 10 kS/s into RAM, then dumped as
//   S,<period_us>,<n>  followed by one millivolt value per line, then E
// (sampling first and printing afterwards keeps the 100 us spacing exact).
volatile bool burstReq = false;
const int BURST_N = 10000, BURST_US = 100;
uint16_t burstBuf[BURST_N];

void scopeTask(void *) {
  TickType_t next = xTaskGetTickCount();
  for (;;) {
    vTaskDelayUntil(&next, 1);                      // 1 ms tick -> 1 kHz
    if (burstReq) {
      burstReq = false;
      int64_t t0 = esp_timer_get_time();
      for (int i = 0; i < BURST_N; i++) {
        while (esp_timer_get_time() - t0 < (int64_t)i * BURST_US) { }
        burstBuf[i] = analogReadMilliVolts(PIN_SCOPE);
      }
      int64_t dt = esp_timer_get_time() - t0;
      Serial.printf("S,%lld,%d\n", dt / BURST_N, BURST_N);
      for (int i = 0; i < BURST_N; i++) Serial.printf("%u\n", burstBuf[i]);
      Serial.println("E");
      next = xTaskGetTickCount();
    }
    if (!scopeOn) continue;
    uint32_t mv = analogReadMilliVolts(PIN_SCOPE);  // calibrated by the ESP32 core
    Serial.printf("A,%lu,%lu\n", (unsigned long)micros(), (unsigned long)mv);
  }
}

// ---------------------------------------------------------------- JSON (web + MQTT)
WiFiClient   net;
PubSubClient mqtt(net);
uint32_t     mqttSeq = 0, mqttFails = 0;

// ---------------------------------------------------------------- sun sensor -> orbit position
// The FPGA's SUN/ECLIPSE FSM (status2 bit 2) says whether the Sun is visible. In orbit the
// satellite enters the Earth's shadow once per revolution, so the timing of the transitions
// tells where we are: sunrise = leaving the shadow, sunset = entering it.
//   period   = last sunlit time + last eclipse time
//   phase    = time since the last sunrise / period  (0 deg = sunrise, Sun-relative)
//   sunlit fraction = sunlit time / period
// (A 400 km LEO orbit: ~92 min period, ~36 min eclipse. The demo compresses an "orbit"
//  into seconds: covering the LDR = the Earth's shadow.)
struct Orbit {
  bool     known = false, sun = false;
  uint32_t tChange = 0, tSunrise = 0, sunMs = 0, eclMs = 0, orbits = 0;
} orbit;

void orbitUpdate(bool sunNow) {
  uint32_t now = millis();
  if (!orbit.known) { orbit.known = true; orbit.sun = sunNow; orbit.tChange = now; return; }
  if (sunNow == orbit.sun) return;
  uint32_t dur = now - orbit.tChange;
  if (sunNow) { orbit.eclMs = dur; orbit.tSunrise = now; orbit.orbits++; }   // sunrise
  else        { orbit.sunMs = dur; }                                         // sunset
  orbit.sun = sunNow; orbit.tChange = now;
}

int buildJson(char *out, size_t n, const Snapshot &s) {
  auto deg = [](int16_t v) { return v / 128.0f; };
  const int16_t *w = s.words;
  uint16_t st = (uint16_t)w[W_STATUS], st2 = (uint16_t)w[W_STATUS2];
  float orbitState  = orbit.known ? (millis() - orbit.tChange) / 1000.0f : 0;     // time in the current state
  float orbitPeriod = (orbit.sunMs && orbit.eclMs) ? (orbit.sunMs + orbit.eclMs) / 1000.0f : 0;
  float orbitPhase  = -1, orbitSunPct = -1;
  if (orbitPeriod > 0 && orbit.orbits) {
    orbitPhase  = fmodf((millis() - orbit.tSunrise) / 1000.0f / orbitPeriod, 1.0f) * 360.0f;
    orbitSunPct = 100.0f * orbit.sunMs / 1000.0f / orbitPeriod;
  }
  return snprintf(out, n,
    "{\"seq\":%u,\"timestamp_ms\":%lu,\"mqtt_seq\":%lu,"
    "\"ok\":%s,\"age\":%lu,\"fps\":%lu,"
    "\"roll\":%.2f,\"pitch\":%.2f,\"yaw\":%.2f,"
    "\"accRoll\":%.2f,\"accPitch\":%.2f,\"magYaw\":%.2f,\"tgtRoll\":%.2f,\"tgtPitch\":%.2f,"
    "\"ax\":%d,\"ay\":%d,\"az\":%d,\"gx\":%d,\"gy\":%d,\"gz\":%d,\"mx\":%d,\"my\":%d,\"mz\":%d,"
    "\"temp\":%.2f,\"light\":%d,\"light_raw\":%d,"
    "\"dac_value\":%d,\"dac_source\":%d,\"dac_meas\":%d,"
    "\"sun\":%d,\"tilt_alarm\":%d,\"fault_acc\":%d,\"fault_mag\":%d,\"fault_shake\":%d,\"fault_imu\":%d,\"fault_inject\":%d,\"fault_dac\":%d,"
    "\"cmd_a\":%d,\"cmd_b\":%d,\"cmdA\":%d,\"cmdB\":%d,"
    "\"status\":%u,\"status2\":%u,\"mpuOk\":%d,\"magOk\":%d,\"cal\":%d,\"enA\":%d,\"enB\":%d,\"invA\":%d,\"invB\":%d,"
    "\"kp\":%d,\"kd\":%d,\"motors\":%d,"
    "\"frames_ok\":%lu,\"crc_errors\":%lu,\"header_errors\":%lu,\"resyncs\":%lu,\"bytes_skipped\":%lu,"
    "\"lost_frames\":%lu,\"fpga_restarts\":%lu,\"good\":%lu,\"bad\":%lu,"
    "\"inj_crc\":%d,\"inj_sync\":%d,"
    "\"xadc_rate_hz\":%d,\"dac_rate_hz\":%d,\"conv_rate_hz\":%u,"
    "\"latency_us\":%lu,\"latency_min_us\":%lu,\"latency_max_us\":%lu,"
    "\"mqtt\":%d,\"rssi\":%d,"
    "\"orbit_state_s\":%.1f,\"orbit_sun_s\":%.1f,\"orbit_eclipse_s\":%.1f,\"orbit_period_s\":%.1f,"
    "\"orbit_phase_deg\":%.0f,\"orbit_sunlit_pct\":%.0f,\"orbits\":%lu}",
    (uint16_t)w[W_COUNT], (unsigned long)millis(), (unsigned long)mqttSeq,
    s.haveFrame ? "true" : "false", (unsigned long)(millis() - s.lastFrameMs), (unsigned long)s.frameRate,
    deg(w[W_ROLL]), deg(w[W_PITCH]), deg(w[W_YAW]),
    deg(w[W_ACC_ROLL]), deg(w[W_ACC_PITCH]), deg(w[W_MAG_YAW]), deg(w[W_TGT_ROLL]), deg(w[W_TGT_YAW]),
    w[W_AX], w[W_AY], w[W_AZ], w[W_GX], w[W_GY], w[W_GZ], w[W_MX], w[W_MY], w[W_MZ],
    w[W_TEMP] / 333.87f + 21.0f, w[W_LIGHT], w[W_LIGHT_RAW],
    w[W_DAC], st2 & 3, w[W_DAC_MEAS],
    (st2 >> 2) & 1, (st2 >> 3) & 1, (st2 >> 4) & 1, (st2 >> 5) & 1, (st2 >> 6) & 1, (st2 >> 7) & 1, (st2 >> 8) & 1, (st2 >> 9) & 1,
    w[W_CMD_A], w[W_CMD_B], w[W_CMD_A], w[W_CMD_B],
    st, st2, st & 1, (st >> 1) & 1, (st >> 2) & 1, (st >> 3) & 1, (st >> 4) & 1, (st >> 5) & 1, (st >> 6) & 1,
    ((st >> 8) & 0xF) * 16, ((st >> 12) & 0xF) * 4, s.motorsOn ? 1 : 0,
    (unsigned long)s.framesOk, (unsigned long)s.crcErrors, (unsigned long)s.headerErrors,
    (unsigned long)s.headerErrors, (unsigned long)s.bytesSkipped,
    (unsigned long)s.lostFrames, (unsigned long)s.restarts,
    (unsigned long)s.framesOk, (unsigned long)(s.crcErrors + s.headerErrors),
    w[W_INJ] & 0xFF, (w[W_INJ] >> 8) & 0xFF,
    w[W_XADC_RATE], w[W_DAC_RATE], (uint16_t)w[W_CONV_RATE],
    (unsigned long)s.latencyUs, (unsigned long)s.latMinUs, (unsigned long)s.latMaxUs,
    mqtt.connected() ? 1 : 0, WiFi.status() == WL_CONNECTED ? WiFi.RSSI() : 0,
    orbitState, orbit.sunMs / 1000.0f, orbit.eclMs / 1000.0f, orbitPeriod, orbitPhase, orbitSunPct,
    (unsigned long)orbit.orbits);
}

// ---------------------------------------------------------------- web
WebServer server(80);
void handleRoot() { server.send_P(200, "text/html", DASHBOARD_HTML); }
void handleData() {
  static char json[2200];
  Snapshot s = snapshot();
  buildJson(json, sizeof(json), s);
  server.sendHeader("Cache-Control", "no-store");
  server.send(200, "application/json", json);
}

// ---------------------------------------------------------------- Wi-Fi + MQTT
void startWifi() {
  WiFi.mode(WIFI_AP_STA);
  WiFi.softAP(AP_SSID, AP_PASS);
  Serial.printf("Access point \"%s\" (password \"%s\"): http://%s\n", AP_SSID, AP_PASS,
                WiFi.softAPIP().toString().c_str());
  if (strlen(WIFI_SSID) > 0) {
    WiFi.setAutoReconnect(true);
    WiFi.setSleep(false);                  // no modem sleep: otherwise packets wait for the next beacon (bunched MQTT)
    WiFi.begin(WIFI_SSID, WIFI_PASS);      // does not wait: loop() reports when it is connected
    Serial.printf("Joining Wi-Fi \"%s\" in the background\n", WIFI_SSID);
  }
}

uint32_t mqttNextTry = 0, mqttBackoff = 1000;
void mqttService() {
  if (WiFi.status() != WL_CONNECTED) return;
  if (mqtt.connected()) { mqtt.loop(); return; }
  if (millis() < mqttNextTry) return;
  // blocking for at most the socket timeout, but only in loop(): the UART task keeps running
  net.setNoDelay(true);                    // send each publish at once (no Nagle buffering)
  if (mqtt.connect("cubesat-esp32", TOPIC_ST, 0, true, "offline")) {
    mqtt.publish(TOPIC_ST, "online", true);
    Serial.printf("MQTT connected to %s:%d\n", MQTT_HOST, MQTT_PORT);
    mqttBackoff = 1000;
  } else {
    mqttFails++;
    Serial.printf("MQTT connect failed (state %d), retry in %lu ms\n", mqtt.state(), (unsigned long)mqttBackoff);
    mqttNextTry = millis() + mqttBackoff;
    mqttBackoff = mqttBackoff < 16000 ? mqttBackoff * 2 : 16000;
  }
}

// ---------------------------------------------------------------- main
void setup() {
  Serial.begin(115200);
  motorsSetup();                                  // driver pins low = motors off
  pinMode(PIN_STROBE, INPUT_PULLDOWN);
  pinMode(PIN_DEBUG, OUTPUT);
  attachInterrupt(digitalPinToInterrupt(PIN_STROBE), onStrobe, RISING);
  Serial1.setRxBufferSize(1024);
  Serial1.begin(FPGA_BAUD, SERIAL_8N1, D0, D1);   // RX = D0 (from FPGA), TX = D1 unused
  Serial1.setRxTimeout(1);                        // hand bytes over after 1 idle symbol (default ~10): lower latency
  xTaskCreatePinnedToCore(uartTask, "uart", 6144, nullptr, 3, &uartTaskHandle, 1);   // start reading at once
  Serial1.onReceive(onUartData);
  analogSetPinAttenuation(PIN_SCOPE, ADC_0db);       // 0 .. ~0.95 V range: the RC node is 0 .. 0.825 V
  xTaskCreatePinnedToCore(scopeTask, "scope", 3072, nullptr, 2, nullptr, 0);
  delay(500);
  Serial.println("\nCubeSat telemetry bridge (CRC-8 frames, MQTT)");
  startWifi();
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setBufferSize(2048);
  mqtt.setSocketTimeout(2);
  server.on("/", handleRoot);
  server.on("/data", handleData);
  server.begin();
}

void loop() {
  server.handleClient();
  { Snapshot o = snapshot(); if (o.haveFrame) orbitUpdate((o.words[W_STATUS2] >> 2) & 1); }
  mqttService();

  while (logTail != logHead) {                     // per-frame log lines queued by uartTask
    if (logHead - logTail > LOG_N) logTail = logHead - LOG_N;   // overrun: skip the oldest
    LogRec r = logBuf[logTail % LOG_N];
    logTail++;
    Serial.printf("F,%u,%lu,%lu,%lu,%lu,%lu\n", r.count, (unsigned long)r.lat, (unsigned long)r.ok,
                  (unsigned long)r.crc, (unsigned long)r.hdr, (unsigned long)r.lost);
  }
  while (Serial.available()) {
    char c = Serial.read();
    if (c == 'L' || c == 'l') frameLog = !frameLog;
    if (c == 'A' || c == 'a') scopeOn = !scopeOn;
    if (c == 'B' || c == 'b') burstReq = true;
    if (c == 'M' || c == 'm') { Serial.println("motor self-test: A fwd, A back, B fwd, B back, 1.5 s each at 80 %"); motorTestStart = millis() | 1; }
  }

  static uint32_t pubMs = 0, statMs = 0;
  static bool wasConnected = false;
  if (WiFi.status() == WL_CONNECTED && !wasConnected)
    Serial.printf("Wi-Fi connected, IP %s (dashboard also here)\n", WiFi.localIP().toString().c_str());
  wasConnected = WiFi.status() == WL_CONNECTED;

  if (millis() - pubMs >= MQTT_PERIOD_MS) {
    pubMs += MQTT_PERIOD_MS;
    Snapshot s = snapshot();
    if (mqtt.connected() && s.haveFrame) {
      static char json[2200];
      int n = buildJson(json, sizeof(json), s);
      if (mqtt.publish(TOPIC, (const uint8_t *)json, n, false)) mqttSeq++;
    }
  }

  if (!frameLog && !scopeOn && millis() - statMs >= 1000) {
    statMs = millis();
    Snapshot s = snapshot();
    if (!s.haveFrame) { Serial.println("no frames from FPGA yet (wiring? GND? FPGA programmed?)"); return; }
    const int16_t *w = s.words;
    Serial.printf("fps %lu ok %lu crc_err %lu hdr_err %lu lost %lu skipped %lu | lat %lu us (%lu..%lu) | "
                  "roll %.1f pitch %.1f yaw %.1f light %d dac %d(src %d) meas %d | xadc %d/s dac %d/s | %s%s | "
                  "inj crc %d sync %d | mqtt %s #%lu\n",
                  (unsigned long)s.frameRate, (unsigned long)s.framesOk, (unsigned long)s.crcErrors,
                  (unsigned long)s.headerErrors, (unsigned long)s.lostFrames, (unsigned long)s.bytesSkipped,
                  (unsigned long)s.latencyUs, (unsigned long)s.latMinUs, (unsigned long)s.latMaxUs,
                  w[W_ROLL] / 128.0f, w[W_PITCH] / 128.0f, w[W_YAW] / 128.0f, w[W_LIGHT],
                  w[W_DAC], w[W_STATUS2] & 3, w[W_DAC_MEAS], w[W_XADC_RATE], w[W_DAC_RATE],
                  (w[W_STATUS2] & 4) ? "SUN" : "ECLIPSE", (w[W_STATUS2] & 8) ? " TILT" : "",
                  w[W_INJ] & 0xFF, (w[W_INJ] >> 8) & 0xFF,
                  mqtt.connected() ? "up" : "down", (unsigned long)mqttSeq);
    uint16_t st = (uint16_t)w[W_STATUS];
    bool fresh = millis() - s.lastFrameMs < MOTOR_TIMEOUT_MS;
    bool enA = fresh && ((st >> 3) & 1), enB = fresh && ((st >> 4) & 1);
    int16_t ca = enA ? w[W_CMD_A] : 0, cb = enB ? w[W_CMD_B] : 0;
    Serial.printf("  motors: A %s cmd %5d -> %s duty %4lu   B %s cmd %5d -> %s duty %4lu\n",
                  enA ? "on " : "off", w[W_CMD_A], ca > 0 ? "D9(IA)" : ca < 0 ? "D8(IB)" : "none  ",
                  (unsigned long)dutyOf(ca),
                  enB ? "on " : "off", w[W_CMD_B], cb > 0 ? "D4(IA)" : cb < 0 ? "D5(IB)" : "none  ",
                  (unsigned long)dutyOf(cb));
  }
}

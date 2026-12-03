# MQTT telemetry

The ESP32 publishes one JSON message every **500 ms** (2 Hz; the brief requires at least 1 Hz) to a Mosquitto broker on the team laptop.

| | |
|---|---|
| Broker | Mosquitto 2 on the laptop, port 1883, anonymous (lab network only) |
| Topic | `ccen408/cubesat/telemetry` (JSON, QoS 0) |
| Status topic | `ccen408/cubesat/status`: retained `online`; the broker publishes `offline` (last will) if the ESP32 disappears |
| Client id | `cubesat-esp32` |

## Start the broker (no sudo needed with Docker)

```bash
mkdir -p ~/mqtt && printf 'listener 1883 0.0.0.0\nallow_anonymous true\n' > ~/mqtt/mosquitto.conf
docker run -d --name ccen408-mqtt --restart unless-stopped -p 1883:1883 \
  -v ~/mqtt/mosquitto.conf:/mosquitto/config/mosquitto.conf:ro eclipse-mosquitto:2
```
(Or `sudo apt install mosquitto mosquitto-clients` with the same two config lines: Mosquitto 2 only listens on localhost unless a listener is configured.)

ESP32 side: copy `arduino/cubesat_telemetry/secrets.example.h` to `secrets.h` (git-ignored), set the Wi-Fi name/password and the laptop's IP (`ip -4 addr`), upload.

## Watch / log

```bash
docker exec ccen408-mqtt mosquitto_sub -t 'ccen408/#' -v          # raw messages
python3 tools/mqtt_logger.py --seconds 120                         # CSV + period statistics
```

## JSON fields

| Field | Meaning |
|---|---|
| `seq` | FPGA frame counter of the newest frame |
| `timestamp_ms` | ESP32 `millis()` when the message was built |
| `mqtt_seq` | messages published so far (gaps = lost publishes) |
| `roll`, `pitch`, `yaw` | fused attitude, degrees |
| `light`, `light_raw` | XADC light (moving average / raw), 0..4095 = 0..1 V |
| `dac_value`, `dac_source`, `dac_meas` | DAC code, source (0 roll, 1 light, 2 wheel A, 3 triangle), loopback reading |
| `sun`, `tilt_alarm` | FSM states (1 = SUN / ALARM) |
| `fault_acc`, `fault_mag`, `fault_shake`, `fault_imu`, `fault_inject` | sensor-fusion fault flags (see docs/telemetry_frame.md, status2) |
| `cmd_a`, `cmd_b`, `enA`, `enB` | wheel commands (−4095..4095) and enables |
| `status`, `status2` | raw status words |
| `frames_ok`, `crc_errors`, `header_errors` (= `resyncs`), `bytes_skipped`, `lost_frames` | ESP32 parser counters |
| `inj_crc`, `inj_sync` | faults injected by the FPGA (BTND / BTNL) |
| `xadc_rate_hz`, `dac_rate_hz`, `conv_rate_hz` | FPGA-measured rates |
| `latency_us`, `latency_min_us`, `latency_max_us` | FPGA sample latch → ESP32 parsed (JA4 strobe) |
| `mqtt`, `rssi`, `fps` | link status |

The UART parser runs in its own FreeRTOS task, so a slow or reconnecting MQTT connection (back-off 1 s → 16 s) never delays frame parsing or the motor watchdog.

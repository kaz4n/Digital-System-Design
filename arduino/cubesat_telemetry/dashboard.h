// GENERATED from dashboard.html by make_dashboard_h.py - edit the .html, not this file.
#pragma once
#include <pgmspace.h>
const char DASHBOARD_HTML[] PROGMEM = R"==DASH==(<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>CubeSat Telemetry</title>
<style>
  :root {
    --bg: #0f1419; --panel: #182029; --line: #2a3542; --text: #e6edf3; --muted: #8b98a5;
    --roll: #ff7b72; --pitch: #7ee787; --yaw: #79c0ff; --warn: #f0b72f; --ok: #3fb950; --bad: #f85149;
    --face: rgba(56, 80, 110, .88); --face-top: rgba(210, 160, 40, .9);
  }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--text);
         font: 14px/1.4 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
  header { display: flex; flex-wrap: wrap; gap: 8px 16px; align-items: center;
           padding: 12px 16px; border-bottom: 1px solid var(--line); }
  header h1 { font-size: 17px; margin: 0; margin-right: auto; }
  .pill { padding: 2px 10px; border-radius: 99px; font-size: 12px; font-weight: 600; background: var(--line); }
  .pill.ok { background: rgba(63,185,80,.2); color: var(--ok); }
  .pill.bad { background: rgba(248,81,73,.2); color: var(--bad); }
  .pill.warn { background: rgba(240,183,47,.2); color: var(--warn); }
  .muted { color: var(--muted); }
  main { display: grid; gap: 12px; padding: 12px 16px; grid-template-columns: 1fr; max-width: 1200px; margin: 0 auto; }
  @media (min-width: 900px) { main { grid-template-columns: 1.1fr 1fr; } .wide { grid-column: 1 / -1; } }
  .panel { background: var(--panel); border: 1px solid var(--line); border-radius: 10px; padding: 12px 14px; min-width: 0; }
  .panel h2 { font-size: 12px; text-transform: uppercase; letter-spacing: .06em; color: var(--muted); margin: 0 0 10px; }
  table { width: 100%; border-collapse: collapse; font-variant-numeric: tabular-nums; }
  td, th { padding: 4px 6px; text-align: right; white-space: nowrap; }
  th { color: var(--muted); font-weight: 500; font-size: 12px; }
  td:first-child, th:first-child { text-align: left; }
  .big { display: flex; justify-content: space-around; text-align: center; font-variant-numeric: tabular-nums; margin-top: 8px; }
  .big div b { display: block; font-size: 26px; }
  .roll { color: var(--roll); } .pitch { color: var(--pitch); } .yaw { color: var(--yaw); }

  /* ---------- 3D cube (pure CSS, no libraries) ---------- */
  .viewport { height: 280px; perspective: 900px; display: flex; align-items: center; justify-content: center; overflow: hidden; }
  .camera { transform-style: preserve-3d; transform: rotateX(-22deg) rotateY(-35deg); }
  .cube { width: 140px; height: 140px; position: relative; transform-style: preserve-3d; }
  .face { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center;
          border: 2px solid rgba(255,255,255,.35); background: var(--face); font-weight: 700; font-size: 15px;
          background-image: linear-gradient(90deg, rgba(255,255,255,.07) 1px, transparent 1px),
                            linear-gradient(rgba(255,255,255,.07) 1px, transparent 1px);
          background-size: 35px 35px; }
  .f-right  { transform: rotateY(90deg)  translateZ(70px); background-color: rgba(160, 60, 60, .9); }
  .f-left   { transform: rotateY(-90deg) translateZ(70px); }
  .f-top    { transform: rotateX(90deg)  translateZ(70px); background-color: var(--face-top); color: #222; }
  .f-bottom { transform: rotateX(-90deg) translateZ(70px); }
  .f-front  { transform: translateZ(70px); }
  .f-back   { transform: rotateY(180deg) translateZ(70px); background-color: rgba(60, 130, 80, .9); }
  .axisnote { font-size: 12px; text-align: center; }

  canvas { width: 100%; height: 200px; display: block; }
  .legend span { margin-right: 14px; font-size: 12px; }
  .bar { position: relative; height: 16px; background: var(--line); border-radius: 8px; overflow: hidden; }
  .bar i { position: absolute; top: 0; bottom: 0; background: var(--warn); }
  .bar.center::after { content: ""; position: absolute; left: 50%; top: 0; bottom: 0; width: 1px; background: var(--muted); }
  .row { display: grid; grid-template-columns: 90px 1fr 70px; gap: 10px; align-items: center; margin: 8px 0; }
  .row span:last-child { text-align: right; font-variant-numeric: tabular-nums; }
  .flags { display: flex; flex-wrap: wrap; gap: 6px; }
</style>
</head>
<body>
<header>
  <h1>CubeSat Telemetry</h1>
  <span id="conn" class="pill">connecting…</span>
  <span class="muted"><span id="fps">0</span> frames/s</span>
  <span class="muted">good <span id="good">0</span> · bad <span id="bad">0</span></span>
</header>

<main>
  <section class="panel">
    <h2>Orientation</h2>
    <div class="viewport"><div class="camera"><div class="cube" id="cube">
      <div class="face f-front">−Y</div><div class="face f-back">+Y</div>
      <div class="face f-right">+X</div><div class="face f-left">−X</div>
      <div class="face f-top">+Z top</div><div class="face f-bottom">−Z</div>
    </div></div></div>
    <div class="axisnote muted">red face = +X (roll axis) · gold face = +Z (yaw axis) · green = +Y</div>
    <div class="big">
      <div class="roll">roll<b id="roll">–</b></div>
      <div class="pitch">pitch<b id="pitch">–</b></div>
      <div class="yaw">yaw<b id="yaw">–</b></div>
    </div>
  </section>

  <section class="panel">
    <h2>Attitude (degrees)</h2>
    <table>
      <tr><th></th><th>fused</th><th>sensor only</th><th>target</th><th>error</th></tr>
      <tr><td class="roll">roll</td><td id="t-roll"></td><td id="t-accRoll"></td><td id="t-tgtRoll"></td><td id="t-errRoll"></td></tr>
      <tr><td class="pitch">pitch</td><td id="t-pitch"></td><td id="t-accPitch"></td><td id="t-tgtPitch"></td><td id="t-errPitch"></td></tr>
      <tr><td class="yaw">yaw</td><td id="t-yaw"></td><td id="t-magYaw"></td><td>–</td><td>–</td></tr>
    </table>
    <p class="muted" style="font-size:12px;margin:8px 0 0">
      sensor only = accelerometer (roll, pitch) and magnetometer (yaw).
      fused = complementary filter on the FPGA.</p>
    <h2 style="margin-top:14px">Status</h2>
    <div class="flags" id="flags"></div>
  </section>

  <section class="panel wide">
    <h2>History (last 10 s)</h2>
    <canvas id="chart"></canvas>
    <div class="legend"><span class="roll">■ roll</span><span class="pitch">■ pitch</span><span class="yaw">■ yaw</span></div>
  </section>

  <section class="panel wide">
    <h2>Sun sensor → where are we in the orbit?</h2>
    <div style="display:grid;grid-template-columns:minmax(220px,320px) 1fr;gap:16px;align-items:center">
      <canvas id="orbitCanvas" style="height:260px"></canvas>
      <div>
        <div class="big" style="justify-content:flex-start;gap:28px;text-align:left">
          <div>state<b id="o-state">–</b></div>
          <div>for<b id="o-time">–</b></div>
          <div>orbit position<b id="o-phase">–</b></div>
        </div>
        <table style="margin-top:10px">
          <tr><td>last sunlit time</td><td id="o-sun">–</td></tr>
          <tr><td>last eclipse time</td><td id="o-ecl">–</td></tr>
          <tr><td>measured orbit period (sunlit + eclipse)</td><td id="o-per">–</td></tr>
          <tr><td>sunlit fraction of the orbit</td><td id="o-pct">–</td></tr>
          <tr><td>orbits counted (sunrises)</td><td id="o-n">–</td></tr>
        </table>
        <p class="muted" style="font-size:12px;margin:8px 0 0">
          The LDR is the CubeSat's sun sensor. The FPGA's hysteresis FSM turns the light level into SUN / ECLIPSE.
          Once per orbit the satellite passes through the Earth's shadow, so <b>sunrise</b> (leaving the shadow) and
          <b>sunset</b> mark fixed points of the orbit: time since sunrise ÷ orbit period = position relative to the Sun.
          A real 400 km LEO orbit lasts ~92 min with ~36 min of eclipse; the demo compresses it: cover the LDR = Earth's shadow.
          In eclipse the FPGA switches the reaction wheels off (low-power mode).</p>
      </div>
    </div>
  </section>

  <section class="panel">
    <h2>Control state (FPGA FSMs + fault policy)</h2>
    <div class="flags" id="ctrlflags"></div>
    <p class="muted" style="font-size:12px;margin:8px 0 0">
      SUN/ECLIPSE: light hysteresis FSM (eclipse = wheels off). Tilt alarm: |roll| or |pitch| &gt; 20° (clears &lt; 15°).
      ACC DISAGREE: accelerometer vs fused angle &gt; 10° for 0.2 s → wheels off. MAG FAULT → yaw from gyro only.
      SHAKE → gyro only. IMU FAULT → wheels off. SW12 injects a gyro bias.</p>
  </section>

  <section class="panel">
    <h2>DAC output (PWM DAC on JB1, loopback on VAUX10)</h2>
    <div class="row"><span>code</span><div class="bar"><i id="dacbar" style="left:0;width:0"></i></div><span id="dac">–</span></div>
    <table>
      <tr><th></th><th>value</th></tr>
      <tr><td>source (BTNR)</td><td id="dacsrc">–</td></tr>
      <tr><td>commanded at RC node</td><td id="dacv">–</td></tr>
      <tr><td>measured by XADC (loopback)</td><td id="dacmv">–</td></tr>
      <tr><td>DAC updates / s (FPGA counter)</td><td id="dacrate">–</td></tr>
    </table>
    <canvas id="dacChart" style="height:120px;margin-top:8px"></canvas>
    <div class="legend"><span style="color:var(--warn)">■ commanded (V)</span><span style="color:var(--yaw)">■ measured loopback (V)</span></div>
  </section>

  <section class="panel wide">
    <h2>Communication</h2>
    <table>
      <tr><th>UART link (ESP32 parser)</th><th>frames/s</th><th>frames ok</th><th>CRC errors</th><th>header errors</th><th>lost frames</th><th>bytes skipped</th><th>injected CRC / sync</th></tr>
      <tr><td></td><td id="c-fps"></td><td id="c-ok"></td><td id="c-crc"></td><td id="c-hdr"></td><td id="c-lost"></td><td id="c-skip"></td><td id="c-inj"></td></tr>
      <tr><th>latency / rates</th><th>latency (ms)</th><th>min..max (1 s)</th><th>XADC samples/s</th><th>XADC conv/s</th><th>MQTT</th><th>MQTT msgs</th><th>Wi-Fi RSSI</th></tr>
      <tr><td></td><td id="c-lat"></td><td id="c-latr"></td><td id="c-xadc"></td><td id="c-conv"></td><td id="c-mqtt"></td><td id="c-mseq"></td><td id="c-rssi"></td></tr>
    </table>
  </section>

  <section class="panel">
    <h2>Digital sensors (I²C)</h2>
    <table>
      <tr><th></th><th>x</th><th>y</th><th>z</th></tr>
      <tr><td>accel (g)</td><td id="ax"></td><td id="ay"></td><td id="az"></td></tr>
      <tr><td>gyro (°/s)</td><td id="gx"></td><td id="gy"></td><td id="gz"></td></tr>
      <tr><td>mag (raw)</td><td id="mx"></td><td id="my"></td><td id="mz"></td></tr>
    </table>
    <p style="margin:8px 0 0">MPU6500 temperature: <b id="temp">–</b> °C</p>
  </section>

  <section class="panel">
    <h2>Analog sensor (LDR via XADC)</h2>
    <div class="row"><span>light</span><div class="bar"><i id="lightbar" style="left:0;width:0"></i></div><span id="light">–</span></div>
    <p class="muted" style="font-size:12px;margin:0 0 12px">0 … 4095 = 0 … 1 V on the XADC input (16-sample moving average, raw <b id="lightraw">–</b>). Higher = brighter.
      <b id="sun"></b></p>
    <h2>Reaction wheels</h2>
    <div class="row"><span>A (pitch)</span><div class="bar center"><i id="barA"></i></div><span id="cmdA">–</span></div>
    <div class="row"><span>B (roll)</span><div class="bar center"><i id="barB"></i></div><span id="cmdB">–</span></div>
    <p class="muted" style="font-size:12px;margin:4px 0 0">PWM command −4095 … +4095 · Kp <b id="kp">–</b>/° · Kd <b id="kd">–</b>/(°/s)</p>
  </section>
</main>

<script>
// ------------------------------------------------------------------ settings
const POLL_MS = 50;                       // ask the ESP32 for data 20x per second
const HISTORY = 200;                      // points in the chart (10 s)
const DAC_SRC = ['roll angle', 'light', 'wheel A command', '1 Hz triangle'];
const VNODE_FS = 0.825;                   // RC node full scale: 3.3 V x 10k / 40k
// flip a sign here if the 3D cube turns the wrong way compared to the real one
const SIGN = { roll: 1, pitch: 1, yaw: 1 };

// demo mode: page opened from disk (not from the ESP32), or ...?demo in the address
const demo = !location.protocol.startsWith('http') || new URLSearchParams(location.search).has('demo');
const $ = id => document.getElementById(id);
const hist = { roll: [], pitch: [], yaw: [] };
const dacHist = { cmd: [], meas: [] };

// ------------------------------------------------------------------ demo data
let t0 = performance.now();
function demoFrame() {
  const t = (performance.now() - t0) / 1000;
  const roll = 25 * Math.sin(t * 0.7), pitch = 15 * Math.sin(t * 0.45 + 1), yaw = ((t * 20) % 360) - 180;
  const r = roll * Math.PI / 180, p = pitch * Math.PI / 180, h = yaw * Math.PI / 180;
  const light = Math.round(2000 + 1800 * Math.sin(t * 0.3));
  const d = {
    ok: true, age: 0, fps: 50, good: Math.round(t * 50), bad: 0,
    roll, pitch, yaw, accRoll: roll + (Math.random() - .5), accPitch: pitch + (Math.random() - .5),
    magYaw: yaw + (Math.random() - .5) * 2, tgtRoll: 0, tgtPitch: 0,
    ax: Math.round(-16384 * Math.sin(p)), ay: Math.round(16384 * Math.cos(p) * Math.sin(r)),
    az: Math.round(16384 * Math.cos(p) * Math.cos(r)),
    gx: Math.round(131 * 17.5 * Math.cos(t * 0.7)), gy: Math.round(131 * 6.75 * Math.cos(t * 0.45 + 1)), gz: 131 * 20,
    mx: Math.round(3000 * Math.cos(h)), my: Math.round(-3000 * Math.sin(h)), mz: 500, temp: 27.4, light,
    cmdA: Math.max(-4095, Math.min(4095, Math.round(-yaw * 32))), cmdB: Math.round(-roll * 64), count: 0,
    mpuOk: 1, magOk: 1, cal: 0, enA: 1, enB: 1, invA: 0, invB: 0, kp: 64, kd: 8, motors: 1,
    light_raw: light + Math.round((Math.random() - .5) * 40),
    dac_value: Math.round(2048 + 2047 * (2 * Math.abs(((t % 1.024) / 1.024) - 0.5) * 2 - 1)), dac_source: 3,
    dac_meas: 0, dac_rate_hz: 1000, xadc_rate_hz: 1000, conv_rate_hz: 18601,
    sun: light > 500 ? 1 : 0, tilt_alarm: Math.abs(roll) > 20 ? 1 : 0, fault_acc: 0, fault_mag: 0, fault_shake: 0,
    fault_imu: 0, fault_inject: 0, fault_dac: 0, frames_ok: Math.round(t * 50), crc_errors: 0, header_errors: 0, lost_frames: 0,
    bytes_skipped: 0, inj_crc: 0, inj_sync: 0, latency_us: 6300, latency_min_us: 6200, latency_max_us: 6500,
    mqtt: 1, mqtt_seq: Math.round(t * 2), rssi: -55,
    orbit_state_s: 0, orbit_sun_s: 0, orbit_eclipse_s: 0, orbit_period_s: 0, orbit_phase_deg: -1,
    orbit_sunlit_pct: -1, orbits: 0
  };
  d.dac_meas = Math.round(d.dac_value * 0.658);
  // demo orbit: 30 s "period", 40 % eclipse
  const ph = (t % 30) / 30;
  d.sun = ph < 0.6 ? 1 : 0; d.light = d.sun ? 1800 : 80;
  d.orbit_state_s = d.sun ? ph * 30 : (ph - 0.6) * 30; d.orbit_sun_s = 18; d.orbit_eclipse_s = 12;
  d.orbit_period_s = 30; d.orbit_phase_deg = ph * 360; d.orbit_sunlit_pct = 60; d.orbits = Math.floor(t / 30);
  return d;
}

// ------------------------------------------------------------------ drawing
const f1 = v => v.toFixed(1), f2 = v => v.toFixed(2);
const wrap = a => ((a + 540) % 360) - 180;

function flag(text, on, kind) {
  return `<span class="pill ${on ? kind : ''}">${text}</span>`;
}

function show(d) {
  $('fps').textContent = d.fps; $('good').textContent = d.good; $('bad').textContent = d.bad;
  const conn = $('conn');
  if (demo)               { conn.textContent = 'DEMO DATA'; conn.className = 'pill warn'; }
  else if (!d.ok)         { conn.textContent = 'ESP32 OK · no FPGA frames'; conn.className = 'pill bad'; }
  else if (d.age > 500)   { conn.textContent = `FPGA silent ${(d.age / 1000).toFixed(1)} s`; conn.className = 'pill bad'; }
  else                    { conn.textContent = 'LIVE'; conn.className = 'pill ok'; }
  if (!d.ok) return;

  // cube: body rotation Rz(yaw) Ry(pitch) Rx(roll) mapped to CSS axes
  $('cube').style.transform =
    `rotateY(${SIGN.yaw * d.yaw}deg) rotateZ(${SIGN.pitch * d.pitch}deg) rotateX(${-SIGN.roll * d.roll}deg)`;

  $('roll').textContent = f1(d.roll) + '°'; $('pitch').textContent = f1(d.pitch) + '°'; $('yaw').textContent = f1(d.yaw) + '°';
  $('t-roll').textContent = f2(d.roll); $('t-pitch').textContent = f2(d.pitch); $('t-yaw').textContent = f2(d.yaw);
  $('t-accRoll').textContent = f2(d.accRoll); $('t-accPitch').textContent = f2(d.accPitch);
  $('t-magYaw').textContent = d.magOk ? f2(d.magYaw) : 'no mag';
  $('t-tgtRoll').textContent = f2(d.tgtRoll); $('t-tgtPitch').textContent = f2(d.tgtPitch);
  $('t-errRoll').textContent = f2(wrap(d.tgtRoll - d.roll)); $('t-errPitch').textContent = f2(wrap(d.tgtPitch - d.pitch));

  for (const k of ['ax', 'ay', 'az']) $(k).textContent = (d[k] / 16384).toFixed(3);
  for (const k of ['gx', 'gy', 'gz']) $(k).textContent = (d[k] / 131).toFixed(1);
  for (const k of ['mx', 'my', 'mz']) $(k).textContent = d[k];
  $('temp').textContent = d.temp.toFixed(1);

  $('light').textContent = d.light; $('lightraw').textContent = d.light_raw;
  $('lightbar').style.width = (100 * d.light / 4095) + '%';
  $('sun').textContent = d.sun ? '☀ SUN' : '● ECLIPSE (wheels off)';

  // orbit (sun sensor)
  $('o-state').textContent = d.sun ? '☀ SUN' : '● ECLIPSE';
  $('o-time').textContent = d.orbit_state_s.toFixed(1) + ' s';
  $('o-phase').textContent = d.orbit_phase_deg >= 0 ? d.orbit_phase_deg.toFixed(0) + '°' : 'needs 1 orbit';
  $('o-sun').textContent = d.orbit_sun_s ? d.orbit_sun_s.toFixed(1) + ' s' : '–';
  $('o-ecl').textContent = d.orbit_eclipse_s ? d.orbit_eclipse_s.toFixed(1) + ' s' : '–';
  $('o-per').textContent = d.orbit_period_s ? d.orbit_period_s.toFixed(1) + ' s' : '–';
  $('o-pct').textContent = d.orbit_sunlit_pct >= 0 ? d.orbit_sunlit_pct.toFixed(0) + ' %' : '–';
  $('o-n').textContent = d.orbits;
  drawOrbit(d);

  // control state
  $('ctrlflags').innerHTML =
    flag(d.sun ? 'SUN' : 'ECLIPSE', 1, d.sun ? 'ok' : 'warn') +
    flag(d.tilt_alarm ? 'TILT ALARM' : 'tilt ok', 1, d.tilt_alarm ? 'bad' : 'ok') +
    flag('ACC DISAGREE', d.fault_acc, 'bad') + flag('MAG FAULT', d.fault_mag, 'bad') +
    flag('SHAKE', d.fault_shake, 'warn') + flag('IMU FAULT', d.fault_imu, 'bad') +
    flag('DAC LOOP-BACK FAULT', d.fault_dac, 'bad') +
    flag('SW12 injection ' + (d.fault_inject ? 'ON' : 'off'), d.fault_inject, 'warn') +
    flag('wheel A ' + (d.enA ? 'enabled' : 'off'), d.enA, 'ok') +
    flag('wheel B ' + (d.enB ? 'enabled' : 'off'), d.enB, 'ok');

  // DAC
  const vcmd = d.dac_value / 4096 * VNODE_FS, vmeas = d.dac_meas / 4096;
  $('dac').textContent = d.dac_value;
  $('dacbar').style.width = (100 * d.dac_value / 4095) + '%';
  $('dacsrc').textContent = d.dac_source + ' · ' + DAC_SRC[d.dac_source];
  $('dacv').textContent = vcmd.toFixed(3) + ' V';
  $('dacmv').textContent = vmeas.toFixed(3) + ' V (code ' + d.dac_meas + ')';
  $('dacrate').textContent = d.dac_rate_hz;
  dacHist.cmd.push(vcmd); dacHist.meas.push(vmeas);
  if (dacHist.cmd.length > HISTORY) { dacHist.cmd.shift(); dacHist.meas.shift(); }

  // communication
  $('c-fps').textContent = d.fps; $('c-ok').textContent = d.frames_ok; $('c-crc').textContent = d.crc_errors;
  $('c-hdr').textContent = d.header_errors; $('c-lost').textContent = d.lost_frames;
  $('c-skip').textContent = d.bytes_skipped; $('c-inj').textContent = d.inj_crc + ' / ' + d.inj_sync;
  $('c-lat').textContent = d.latency_us ? (d.latency_us / 1000).toFixed(2) : 'no strobe';
  $('c-latr').textContent = (d.latency_min_us / 1000).toFixed(2) + '..' + (d.latency_max_us / 1000).toFixed(2);
  $('c-xadc').textContent = d.xadc_rate_hz; $('c-conv').textContent = d.conv_rate_hz;
  $('c-mqtt').innerHTML = flag(d.mqtt ? 'connected' : 'down', 1, d.mqtt ? 'ok' : 'bad');
  $('c-mseq').textContent = d.mqtt_seq; $('c-rssi').textContent = d.rssi ? d.rssi + ' dBm' : '–';

  for (const [k, bar] of [['cmdA', 'barA'], ['cmdB', 'barB']]) {
    const v = d[k], pct = 50 * Math.abs(v) / 4095;
    $(k).textContent = v;
    $(bar).style.left = (v >= 0 ? 50 : 50 - pct) + '%';
    $(bar).style.width = pct + '%';
  }
  $('kp').textContent = d.kp; $('kd').textContent = d.kd;

  $('flags').innerHTML =
    flag('MPU6500', d.mpuOk, 'ok') + flag('magnetometer', d.magOk, 'ok') +
    flag(d.cal ? 'calibrating gyro…' : 'gyro calibrated', !d.cal, 'ok') +
    flag('wheel A ' + (d.enA ? 'on' : 'off'), d.enA, 'warn') +
    flag('wheel B ' + (d.enB ? 'on' : 'off'), d.enB, 'warn') +
    flag('motor driver ' + (d.motors ? 'driving' : 'idle'), d.motors, 'warn') +
    (d.invA ? flag('A inverted', 1, '') : '') + (d.invB ? flag('B inverted', 1, '') : '');

  for (const k of ['roll', 'pitch', 'yaw']) { hist[k].push(d[k]); if (hist[k].length > HISTORY) hist[k].shift(); }
  drawChart();
  drawDac();
}

function drawOrbit(d) {
  const c = $('orbitCanvas'), dpr = window.devicePixelRatio || 1;
  const w = c.clientWidth, h = c.clientHeight;
  if (c.width !== w * dpr) { c.width = w * dpr; c.height = h * dpr; }
  const g = c.getContext('2d');
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.clearRect(0, 0, w, h);
  const cx = w / 2 + 10, cy = h / 2, R = Math.min(w, h) * 0.36, re = R * 0.42;
  // Sun on the left, rays
  g.fillStyle = '#f0b72f';
  g.beginPath(); g.arc(14, cy, 10, 0, 2 * Math.PI); g.fill();
  g.strokeStyle = 'rgba(240,183,47,.35)';
  for (const dy of [-40, -20, 0, 20, 40]) { g.beginPath(); g.moveTo(28, cy + dy); g.lineTo(cx - re - 6, cy + dy * 0.4); g.stroke(); }
  // Earth's shadow (to the right)
  g.fillStyle = 'rgba(0,0,0,.45)';
  g.fillRect(cx, cy - re, w - cx, 2 * re);
  // eclipse arc: sunlit fraction f -> eclipse spans (1-f)*360 deg around the anti-sun direction
  const f = d.orbit_sunlit_pct >= 0 ? d.orbit_sunlit_pct / 100 : 0.6;
  const E = (1 - f) * 2 * Math.PI;
  g.lineWidth = 3;
  g.strokeStyle = '#3fb950'; g.beginPath(); g.arc(cx, cy, R, E / 2, 2 * Math.PI - E / 2); g.stroke();
  g.strokeStyle = '#8b98a5'; g.setLineDash([5, 4]); g.beginPath(); g.arc(cx, cy, R, -E / 2, E / 2); g.stroke(); g.setLineDash([]);
  g.lineWidth = 1;
  // Earth
  g.fillStyle = '#2f6fb5'; g.beginPath(); g.arc(cx, cy, re, 0, 2 * Math.PI); g.fill();
  g.fillStyle = 'rgba(0,0,0,.55)'; g.beginPath(); g.arc(cx, cy, re, -Math.PI / 2, Math.PI / 2); g.fill();
  // satellite: angle measured on screen (y down) from the anti-sun direction; sunrise at +E/2
  let a;
  if (d.orbit_phase_deg >= 0) a = E / 2 + d.orbit_phase_deg * Math.PI / 180;
  else a = d.sun ? Math.PI : 0;
  const sx = cx + R * Math.cos(a), sy = cy - R * Math.sin(a);
  g.fillStyle = d.sun ? '#f0b72f' : '#e6edf3';
  g.fillRect(sx - 6, sy - 6, 12, 12);
  g.strokeStyle = '#0f1419'; g.strokeRect(sx - 6, sy - 6, 12, 12);
  const css = getComputedStyle(document.documentElement);
  g.fillStyle = css.getPropertyValue('--muted'); g.font = '11px system-ui';
  g.fillText('Sun', 4, cy + 26); g.fillText('Earth', cx - 14, cy + 4);
  g.fillText('sunrise', cx + R * Math.cos(E / 2) + 6, cy - R * Math.sin(E / 2) - 4);
  g.fillText('sunset', cx + R * Math.cos(-E / 2) + 6, cy - R * Math.sin(-E / 2) + 12);
  g.fillText('shadow', w - 46, cy + re + 14);
}

function drawDac() {
  const c = $('dacChart'), dpr = window.devicePixelRatio || 1;
  const w = c.clientWidth, h = c.clientHeight;
  if (c.width !== w * dpr) { c.width = w * dpr; c.height = h * dpr; }
  const g = c.getContext('2d');
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.clearRect(0, 0, w, h);
  const css = getComputedStyle(document.documentElement);
  const y = v => h - 4 - (v / 1.0) * (h - 8);
  g.strokeStyle = css.getPropertyValue('--line'); g.lineWidth = 1;
  g.fillStyle = css.getPropertyValue('--muted'); g.font = '11px system-ui';
  for (const v of [0, 0.5, 1.0]) { g.beginPath(); g.moveTo(32, y(v)); g.lineTo(w, y(v)); g.stroke(); g.fillText(v.toFixed(1) + 'V', 0, y(v) + 4); }
  for (const [k, col] of [['cmd', '--warn'], ['meas', '--yaw']]) {
    const pts = dacHist[k];
    g.strokeStyle = css.getPropertyValue(col); g.lineWidth = 2; g.beginPath();
    pts.forEach((v, i) => { const x = 32 + (w - 32) * i / (HISTORY - 1); i ? g.lineTo(x, y(v)) : g.moveTo(x, y(v)); });
    g.stroke();
  }
}

function drawChart() {
  const c = $('chart'), dpr = window.devicePixelRatio || 1;
  const w = c.clientWidth, h = c.clientHeight;
  if (c.width !== w * dpr) { c.width = w * dpr; c.height = h * dpr; }
  const g = c.getContext('2d');
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.clearRect(0, 0, w, h);
  const css = getComputedStyle(document.documentElement);
  const y = v => h / 2 - (v / 180) * (h / 2 - 6);
  g.strokeStyle = css.getPropertyValue('--line'); g.lineWidth = 1;
  g.fillStyle = css.getPropertyValue('--muted'); g.font = '11px system-ui';
  for (const v of [-180, -90, 0, 90, 180]) {
    g.beginPath(); g.moveTo(32, y(v)); g.lineTo(w, y(v)); g.stroke();
    g.fillText(v + '°', 0, y(v) + 4);
  }
  for (const k of ['roll', 'pitch', 'yaw']) {
    const pts = hist[k];
    g.strokeStyle = css.getPropertyValue('--' + k); g.lineWidth = 2; g.beginPath();
    pts.forEach((v, i) => {
      const x = 32 + (w - 32) * i / (HISTORY - 1);
      // don't draw a vertical line when yaw wraps from +180 to -180
      if (i === 0 || Math.abs(v - pts[i - 1]) > 180) g.moveTo(x, y(v)); else g.lineTo(x, y(v));
    });
    g.stroke();
  }
}

// ------------------------------------------------------------------ polling
async function poll() {
  try {
    if (demo) show(demoFrame());
    else {
      const r = await fetch('/data', { cache: 'no-store' });
      show(await r.json());
    }
  } catch (e) {
    $('conn').textContent = 'ESP32 not reachable'; $('conn').className = 'pill bad';
  }
  setTimeout(poll, POLL_MS);
}
poll();
</script>
</body>
</html>
)==DASH==";

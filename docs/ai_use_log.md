# AI-use record

The team used an AI coding assistant (Claude, Anthropic, through Claude Code) during the final phase.
This log lists the significant prompts, what the AI produced that we kept, how each piece was verified, and the corrections made.
Every generated module was simulated with a self-checking testbench and checked on the board before it was committed.

| # | Date | Prompt (summary) | What was generated / used | How we verified it | Corrections made |
|---|---|---|---|---|---|
| 1 | 2026-12-03 | "Read the brief and the repo, report status and a task list." | Status check, gap list vs. the brief | Ran all 8 existing testbenches (PASS) and the existing bitstream on the board (50 frames/s, 0 errors) | Newer Verilator (5.055) rejected `fp_mult.sv` (parameter used before declaration, legal for Vivado): added `-Wno-USEBEFOREDECL` to `sim/run.sh` instead of editing our module |
| 2 | 2026-12-03 | "Add the XADC `sample_valid` path, moving average, hysteresis FSMs, DAC (PWM + Pmod DA2 driver)." | `xadc_reader`, `light_sensor` (rewritten), `moving_average`, `hysteresis_fsm`, `debounce`, `rate_counter`, `pwm_dac`, `da2_driver`, `dac_source`; new tbs `tb_xadc`, `tb_fsm`, `tb_dac` | New tbs PASS (bit-exact moving-average model, DAC121S101 receiver model, chatter count), all 11 tbs PASS, Vivado build WNS +8.16 ns, 0 critical warnings; on the board the FPGA counters report 1000 samples/s, 1000 DAC updates/s, 18 601 VAUX3 conversions/s | Testbench bugs found by running them: races between checker and stimulus on the same clock edge; SystemVerilog static initialisers inside loops (`int x = ...` runs once) made the "noise" constant; signed/unsigned mix in the triangle check; the simulation XADC ramp wrapped past 4095. Pin numbers checked against the Digilent master XDC before use |

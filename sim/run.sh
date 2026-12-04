#!/bin/bash
# run the testbenches with Verilator (Ubuntu / WSL)
#   bash sim/run.sh uart        (one test)
#   bash sim/run.sh all         (every test)
# builds go to sim/build/<test>/ (Verilator make cannot build inside folders with space in name, like "UART Controller")
# waveforms: sim/build/<test>/<tb>.vcd -> gtkwave
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIM="$ROOT/sim"
FX="$ROOT/fixed point"
UART="$ROOT/UART Controller"

FX_FILES=("$FX/fixed_point_converter.sv" "$FX/fp_mult.sv")
UART_FILES=("$UART/uart_transmitter.sv" "$UART/UART_TX.sv" "$UART/UART_BAUD_GENERATOR_Simple.sv")
I2C_FILES=("$ROOT/I2C/i2c_master.sv" "$ROOT/I2C/sensor_reader.sv")
ATT_FILES=("$ROOT/Attitude/cordic_atan2.sv" "$ROOT/Attitude/attitude_filter.sv" "$ROOT/Attitude/fault_monitor.sv")
MOTOR_FILES=("$ROOT/Motor/attitude_controller.sv")
XADC_FILES=("$ROOT/XADC/light_sensor.sv" "$ROOT/Filter/moving_average.sv")
FSM_FILES=("$ROOT/Control/hysteresis_fsm.sv" "$ROOT/Filter/moving_average.sv")
DAC_FILES=("$ROOT/DAC/da2_driver.sv" "$ROOT/DAC/pwm_dac.sv" "$ROOT/DAC/dac_source.sv" "$ROOT/DAC/dac_monitor.sv")
TOP_FILES=("$ROOT/XADC/xadc_reader.sv" "$ROOT/XADC/light_sensor.sv" "$ROOT/Filter/moving_average.sv"
           "$ROOT/Control/hysteresis_fsm.sv" "$ROOT/Control/debounce.sv" "$ROOT/Control/rate_counter.sv"
           "${DAC_FILES[@]}" "$ROOT/Telemetry/telemetry_framer.sv" "$ROOT/Display/seven_seg_display.sv" "$ROOT/top/cubesat_core.sv")

run_test() {
  local name="$1"; shift
  local top="$1"; shift
  local dir="$SIM/build/$name"
  echo "================================================ $name"
  rm -rf "$dir"; mkdir -p "$dir"
  verilator --binary --timing ${TRACE:---trace} -Wno-fatal -Wno-lint -Wno-style -Wno-USEBEFOREDECL \
    --Mdir "$dir/obj" --top-module "$top" "$@" > "$dir/build.log" 2>&1 \
    || { tail -30 "$dir/build.log"; echo "BUILD FAILED: $name"; return 1; }
  (cd "$dir" && ./obj/V"$top") | tee "$dir/result.log"
  if grep -q '^FAIL:' "$dir/result.log" || ! grep -q '^PASS:' "$dir/result.log"; then
    echo "No passing verdict for $name" >&2
    return 1
  fi
}

case "${1:-all}" in
  uart)     run_test uart     tb_uart_transmitter "$SIM/tb_uart_transmitter.sv" "${UART_FILES[@]}" ;;
  sensor)   run_test sensor   tb_sensor_reader    "$SIM/tb_sensor_reader.sv" "$SIM/i2c_slave_model.sv" "${I2C_FILES[@]}" ;;
  cordic)   run_test cordic   tb_cordic           "$SIM/tb_cordic.sv" "$ROOT/Attitude/cordic_atan2.sv" ;;
  attitude) run_test attitude tb_attitude         "$SIM/tb_attitude.sv" "${ATT_FILES[@]}" "${FX_FILES[@]}" ;;
  motor)    run_test motor    tb_motor            "$SIM/tb_motor.sv" "${MOTOR_FILES[@]}" "${FX_FILES[@]}" ;;
  display)  run_test display  tb_display          "$SIM/tb_display.sv" "$ROOT/Display/seven_seg_display.sv" ;;
  xadc)     run_test xadc     tb_xadc             "$SIM/tb_xadc.sv" "${XADC_FILES[@]}" ;;
  fsm)      run_test fsm      tb_fsm              "$SIM/tb_fsm.sv" "${FSM_FILES[@]}" ;;
  dac)      run_test dac      tb_dac              "$SIM/tb_dac.sv" "${DAC_FILES[@]}" ;;
  wheel)    run_test wheel    tb_wheel_loop       "$SIM/tb_wheel_loop.sv" "${MOTOR_FILES[@]}" "${FX_FILES[@]}" ;;
  dacmon)   run_test dacmon   tb_dacmon           "$SIM/tb_dacmon.sv" "$ROOT/DAC/dac_monitor.sv" ;;
  fault)    run_test fault    tb_fault            "$SIM/tb_fault.sv" "$ROOT/Attitude/fault_monitor.sv" ;;
  framer)   run_test framer   tb_framer           "$SIM/tb_framer.sv" "$ROOT/Telemetry/telemetry_framer.sv" "${UART_FILES[@]}" ;;
  top)      TRACE=" " run_test top      tb_top              "$SIM/tb_top.sv" "$SIM/i2c_slave_model.sv" "${TOP_FILES[@]}" \
                              "${I2C_FILES[@]}" "${ATT_FILES[@]}" "${MOTOR_FILES[@]}" "${UART_FILES[@]}" "${FX_FILES[@]}" ;;
  ship)     TRACE=" " run_test ship     tb_top_ship         "$SIM/tb_top_ship.sv" "$SIM/i2c_slave_model.sv" "${TOP_FILES[@]}" \
                              "${I2C_FILES[@]}" "${ATT_FILES[@]}" "${MOTOR_FILES[@]}" "${UART_FILES[@]}" "${FX_FILES[@]}" ;;
  all)      for t in uart sensor cordic attitude motor xadc fsm dac dacmon fault wheel framer display top ship; do bash "$0" "$t"; done ;;
  *)        echo "unknown test '$1' (uart sensor cordic attitude motor xadc fsm dac dacmon fault wheel framer display top ship all)"; exit 1 ;;
esac

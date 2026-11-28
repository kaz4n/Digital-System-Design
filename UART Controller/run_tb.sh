#!/bin/bash
# Run the UART testbench with Verilator (Ubuntu).
#   cd "UART Controller" && bash run_tb.sh
# Waveform: gtkwave tb_uart_transmitter.vcd
#
# The file list below assumes you saved your modules as:
#   uart_transmitter.sv  (the wrapper)
#   UART_TX.sv           (module uart_tx)
#   UART_BAUD_GENERATOR_Simple.sv (module uart_baud_gen)
set -e
cd "$(dirname "$0")"
rm -rf obj_dir
verilator --binary --timing --trace -Wno-fatal \
  --top-module tb_uart_transmitter \
  tb_uart_transmitter.sv uart_transmitter.sv UART_TX.sv UART_BAUD_GENERATOR_Simple.sv
./obj_dir/Vtb_uart_transmitter

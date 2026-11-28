## ============================================================================
## Nexys A7 (-100T / -50T) constraints for this project.
## Only the pins we actually use are here. Pin numbers are from the
## Digilent Nexys-A7 master XDC. Add more sections as later steps need them.
## ============================================================================

## 100 MHz clock
set_property -dict { PACKAGE_PIN E3  IOSTANDARD LVCMOS33 } [get_ports { CLK100MHZ }];
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { CLK100MHZ }];

## CPU RESET button (red, active low)
set_property -dict { PACKAGE_PIN C12 IOSTANDARD LVCMOS33 } [get_ports { CPU_RESETN }];

## LEDs
set_property -dict { PACKAGE_PIN H17 IOSTANDARD LVCMOS33 } [get_ports { LED[0] }];
set_property -dict { PACKAGE_PIN K15 IOSTANDARD LVCMOS33 } [get_ports { LED[1] }];

## On-board USB-UART: FPGA -> laptop (shows up as a COM port / /dev/ttyUSB1)
set_property -dict { PACKAGE_PIN D4  IOSTANDARD LVCMOS33 } [get_ports { UART_RXD_OUT }];

## Pmod JA pin 1 (top row, leftmost when looking at the board): UART TX -> Arduino D0 (RX)
## Pmod JA pin 5 = GND, pin 6 = 3.3V. Connect GND to the Arduino GND!
set_property -dict { PACKAGE_PIN C17 IOSTANDARD LVCMOS33 } [get_ports { uart_tx_pmod }];

## Nexys A7: clock, reset, USB-UART and the 8 Pmod JA signal pins (no pull-ups: the
## sensor breakout boards' own resistors must pull the lines high).
set_property -dict { PACKAGE_PIN E3  IOSTANDARD LVCMOS33 } [get_ports { CLK100MHZ }];
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { CLK100MHZ }];
set_property -dict { PACKAGE_PIN C12 IOSTANDARD LVCMOS33 } [get_ports { CPU_RESETN }];
set_property -dict { PACKAGE_PIN D4  IOSTANDARD LVCMOS33 } [get_ports { UART_RXD_OUT }];
set_property -dict { PACKAGE_PIN C17 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[0] }];  # JA1
set_property -dict { PACKAGE_PIN D18 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[1] }];  # JA2
set_property -dict { PACKAGE_PIN E18 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[2] }];  # JA3
set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[3] }];  # JA4
set_property -dict { PACKAGE_PIN D17 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[4] }];  # JA7
set_property -dict { PACKAGE_PIN E17 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[5] }];  # JA8
set_property -dict { PACKAGE_PIN F18 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[6] }];  # JA9
set_property -dict { PACKAGE_PIN G18 IOSTANDARD LVCMOS33 PULLUP PULLUP_VAL } [get_ports { ja[7] }];  # JA10

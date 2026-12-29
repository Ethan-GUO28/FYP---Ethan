## ============================================================================
## Xilinx Artix-7 Master Constraints (artix7_constraints.xdc)
## Default pinout matches Digilent Arty A7-35T / Arty A7-100T (XC7A35TICSG324-1L / XC7A100TCSG324-1).
## Uncomment the Nexys A7 block below if using Digilent Nexys A7-100T (XC7A100TCSG324-1).
## ============================================================================

## 1. 100 MHz On-Board Oscillator Clock (Arty A7: E3 | Nexys A7: E3)
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { clk_100mhz }];
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_100mhz }];

## 2. Reset Button (Active-Low CK_RST on Arty A7: C2 | CPU_RESETN on Nexys A7: C12)
set_property -dict { PACKAGE_PIN C2    IOSTANDARD LVCMOS33 } [get_ports { btn_rst_n }];
## For Nexys A7-100T uncomment next line instead:
# set_property -dict { PACKAGE_PIN C12   IOSTANDARD LVCMOS33 } [get_ports { btn_rst_n }];

## 3. Start / Re-run Push Button (BTN0 on Arty A7: D9 | BTNC on Nexys A7: N17)
set_property -dict { PACKAGE_PIN D9    IOSTANDARD LVCMOS33 } [get_ports { btn_start }];
# set_property -dict { PACKAGE_PIN N17   IOSTANDARD LVCMOS33 } [get_ports { btn_start }];

## 4. RNS Mode Slide Switches (SW0, SW1 on Arty A7: A8, C11 | Nexys A7: J15, L16)
set_property -dict { PACKAGE_PIN A8    IOSTANDARD LVCMOS33 } [get_ports { sw_rns_mode[0] }];
set_property -dict { PACKAGE_PIN C11   IOSTANDARD LVCMOS33 } [get_ports { sw_rns_mode[1] }];
# set_property -dict { PACKAGE_PIN J15   IOSTANDARD LVCMOS33 } [get_ports { sw_rns_mode[0] }];
# set_property -dict { PACKAGE_PIN L16   IOSTANDARD LVCMOS33 } [get_ports { sw_rns_mode[1] }];

## 5. Status LEDs (LD4..LD7 on Arty A7: H5, J5, T9, T10 | LD0..LD3 on Nexys A7: H17, K15, J13, N14)
##    led[0]=Heartbeat, led[1]=Busy, led[2]=PASS, led[3]=Error
set_property -dict { PACKAGE_PIN H5    IOSTANDARD LVCMOS33 } [get_ports { led[0] }];
set_property -dict { PACKAGE_PIN J5    IOSTANDARD LVCMOS33 } [get_ports { led[1] }];
set_property -dict { PACKAGE_PIN T9    IOSTANDARD LVCMOS33 } [get_ports { led[2] }];
set_property -dict { PACKAGE_PIN T10   IOSTANDARD LVCMOS33 } [get_ports { led[3] }];
# set_property -dict { PACKAGE_PIN H17   IOSTANDARD LVCMOS33 } [get_ports { led[0] }];
# set_property -dict { PACKAGE_PIN K15   IOSTANDARD LVCMOS33 } [get_ports { led[1] }];
# set_property -dict { PACKAGE_PIN J13   IOSTANDARD LVCMOS33 } [get_ports { led[2] }];
# set_property -dict { PACKAGE_PIN N14   IOSTANDARD LVCMOS33 } [get_ports { led[3] }];

## 6. USB-UART TX (FPGA -> PC FTDI Serial, 115200 8N1 | Arty A7: D10 | Nexys A7: D4)
set_property -dict { PACKAGE_PIN D10   IOSTANDARD LVCMOS33 } [get_ports { uart_tx }];
# set_property -dict { PACKAGE_PIN D4    IOSTANDARD LVCMOS33 } [get_ports { uart_tx }];

## Bitstream Configuration for Artix-7 SPI Flash / JTAG
set_property CFGBVS VCCO [current_design];
set_property CONFIG_VOLTAGE 3.3 [current_design];
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design];

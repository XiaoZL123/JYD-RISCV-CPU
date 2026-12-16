# ==============================================================================
# ALINX AX7020 (xc7z020clg400-2) Pure-PL Physical Board Constraints
# Verified against official ALINX AX7020 Schematic & User Manual
# ==============================================================================

# --- 50 MHz PL System Clock (Bank 34 MRCC) ---
set_property -dict { PACKAGE_PIN U18 IOSTANDARD LVCMOS33 } [get_ports sys_clk]
create_clock -period 20.000 -name sys_clk -waveform {0.000 10.000} [get_ports sys_clk]

# --- PL User Keys (Active-Low: 0 = Pressed, 1 = Released) ---
set_property -dict { PACKAGE_PIN N15 IOSTANDARD LVCMOS33 } [get_ports key_rst_n]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports {key_n[0]}]
set_property -dict { PACKAGE_PIN T17 IOSTANDARD LVCMOS33 } [get_ports {key_n[1]}]
set_property -dict { PACKAGE_PIN R17 IOSTANDARD LVCMOS33 } [get_ports {key_n[2]}]

# --- PL User LEDs (Active-Low: 0 = ON, 1 = OFF, Bank 35) ---
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports {led_n[0]}]
set_property -dict { PACKAGE_PIN M15 IOSTANDARD LVCMOS33 } [get_ports {led_n[1]}]
set_property -dict { PACKAGE_PIN K16 IOSTANDARD LVCMOS33 } [get_ports {led_n[2]}]
set_property -dict { PACKAGE_PIN J16 IOSTANDARD LVCMOS33 } [get_ports {led_n[3]}]

# --- PL Expansion Header J10 Pin 34 (EX_IO1_16P, Bank 35, 3.3V TTL) ---
# Connect USB-TTL RXD -> J10 Pin 34 (B19), USB-TTL GND -> J10 Pin 38 (GND)
set_property -dict { PACKAGE_PIN B19 IOSTANDARD LVCMOS33 } [get_ports uart_tx]

# --- False Paths for Asynchronous Human Pushbuttons & Slow LED/UART IOs ---
set_false_path -from [get_ports {key_rst_n key_n[*]}]
set_false_path -to   [get_ports {led_n[*] uart_tx}]

# --- Configuration & Bitstream Settings ---
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]

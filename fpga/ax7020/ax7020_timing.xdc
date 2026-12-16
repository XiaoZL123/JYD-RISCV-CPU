# 200 MHz target clock constraint for Vivado baseline timing evaluation (xc7z020clg400-2)
create_clock -period 5.000 -name sys_clk [get_ports clk]
set_input_delay  -clock sys_clk 0.500 [get_ports rst]
set_output_delay -clock sys_clk 0.500 [get_ports {led_out[*] seg_out[*]}]

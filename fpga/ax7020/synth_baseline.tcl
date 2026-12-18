# Non-project batch Vivado 2026.1 Synthesis + Implementation Timing Baseline Script
# Target: xc7z020clg400-2 (AX7020 PL) @ 200 MHz (5.0 ns)

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/../.."]
set rpt_dir    "$script_dir/build_rpt"
file mkdir $rpt_dir

set_param general.maxThreads 4
set_part xc7z020clg400-2

# Provide a valid dummy init hex in current working dir if needed
set init_hex "$rpt_dir/irom_init.hex"
if {[file exists "$root_dir/sw/build/sum100/sum100_irom.hex"]} {
    file copy -force "$root_dir/sw/build/sum100/sum100_irom.hex" $init_hex
} else {
    set fp [open $init_hex w]
    puts $fp "00000013"
    close $fp
}

read_verilog -sv [list \
    "$root_dir/rtl/core/jyd_pkg.sv" \
    "$root_dir/rtl/core/regfile.sv" \
    "$root_dir/rtl/core/alu.sv" \
    "$root_dir/rtl/core/mul_pipe.sv" \
    "$root_dir/rtl/core/mul_div.sv" \
    "$root_dir/rtl/core/bpu.sv" \
    "$root_dir/rtl/core/if_stage.sv" \
    "$root_dir/rtl/core/id_stage.sv" \
    "$root_dir/rtl/core/ex_stage.sv" \
    "$root_dir/rtl/core/mem_stage.sv" \
    "$root_dir/rtl/core/mem2_stage.sv" \
    "$root_dir/rtl/core/wb_stage.sv" \
    "$root_dir/rtl/core/hazard_ctrl.sv" \
    "$root_dir/rtl/core/jyd_core.sv" \
    "$script_dir/ax7020_bench_top.sv" \
]
set target_mhz 200.0
if {[llength $argv] >= 1 && [lindex $argv 0] ne ""} {
    set target_mhz [expr {double([lindex $argv 0])}]
}
set target_period [expr {1000.0 / $target_mhz}]

if {$target_mhz != 200.0} {
    set dyn_xdc "$rpt_dir/target_timing.xdc"
    set xfp [open $dyn_xdc w]
    puts $xfp [format "create_clock -period %.3f -name sys_clk \[get_ports clk\]" $target_period]
    puts $xfp "set_input_delay  -clock sys_clk 0.500 \[get_ports rst\]"
    puts $xfp "set_output_delay -clock sys_clk 0.500 \[get_ports {led_out\[*\] seg_out\[*\]}\]"
    close $xfp
    read_xdc $dyn_xdc
} else {
    read_xdc "$script_dir/ax7020_timing.xdc"
}

# Out-of-context mode avoids 66-pin IOB placement skew while measuring true internal Fmax
synth_design -top ax7020_bench_top -part xc7z020clg400-2 -mode out_of_context -include_dirs [list $rpt_dir]
opt_design
# Keep all 64 DRAM RAMB36E1 tiles in the compact central X2..X5 BRAM array (72 sites for 64 tiles)
set dram_brams [get_cells -quiet -hier -filter {PRIMITIVE_TYPE =~ BMEM.bram.* && NAME =~ *dram*}]
if {[llength $dram_brams] > 0} {
    create_pblock pblock_dram_center
    resize_pblock pblock_dram_center -add {RAMB36_X2Y6:RAMB36_X5Y23}
    add_cells_to_pblock pblock_dram_center $dram_brams
    puts "Applied compact central DRAM floorplan to [llength $dram_brams] RAMB36E1 tiles (X2Y6:X5Y23)."
}
place_design -directive ExtraTimingOpt
phys_opt_design -directive AggressiveExplore
route_design -directive Explore
# Avoid Vivado 2026.1 multithreaded post-route phys_opt crash when WNS < 0
set pre_wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
if {$pre_wns < 0.0} {
    set_param general.maxThreads 1
    phys_opt_design -directive AggressiveExplore
}

report_timing_summary -delay_type max -max_paths 15 -file "$rpt_dir/timing_summary.rpt"
report_utilization -file "$rpt_dir/utilization.rpt"

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set fmax [expr {1000.0 / ($target_period - $wns)}]
puts "============================================================"
puts [format "  VIVADO BASELINE RESULT (xc7z020clg400-2 @ %.1fMHz target)" $target_mhz]
puts [format "  WNS  : %.3f ns" $wns]
puts [format "  Fmax : %.2f MHz" $fmax]
puts "============================================================"

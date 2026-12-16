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
read_xdc "$script_dir/ax7020_timing.xdc"

# Out-of-context mode avoids 66-pin IOB placement skew while measuring true internal Fmax
synth_design -top ax7020_bench_top -part xc7z020clg400-2 -mode out_of_context -include_dirs [list $rpt_dir]
opt_design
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
set fmax [expr {1000.0 / (5.0 - $wns)}]
puts "============================================================"
puts [format "  VIVADO BASELINE RESULT (xc7z020clg400-2 @ 200MHz target)"]
puts [format "  WNS  : %.3f ns" $wns]
puts [format "  Fmax : %.2f MHz" $fmax]
puts "============================================================"

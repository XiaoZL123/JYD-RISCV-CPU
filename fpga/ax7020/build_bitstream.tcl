# ==============================================================================
# Vivado 2026.1 Non-Project Batch Bitstream Builder for ALINX AX7020 (Pure PL)
# Usage:
#   vivado -mode batch -nojournal -source fpga/ax7020/build_bitstream.tcl -tclargs coremark_rv32im [50|200]
# Supported workloads: sum100, rv32i_full, bench_65521, coremark_rv32i, coremark_rv32im, rv32im_full
# Optional 2nd arg   : 50 (default, direct U18 clock) or 200 (PLLE2_BASE 200 MHz real silicon!)
# ==============================================================================

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/../.."]
set rpt_dir    "$script_dir/build_rpt"
file mkdir $rpt_dir

set workload "sum100"
set freq_mhz "50"
if {[llength $argv] >= 1 && [lindex $argv 0] ne ""} {
    set workload [lindex $argv 0]
}
if {[llength $argv] >= 2 && [lindex $argv 1] ne ""} {
    set freq_mhz [lindex $argv 1]
}

set use_pll_200m 0
set clk_freq_hz  50000000
set pll_mult     32
set pll_div      8
set freq_tag     ""
if {$freq_mhz eq "200"} {
    set use_pll_200m 1
    set clk_freq_hz  200000000
    set pll_mult     32
    set pll_div      8
    set freq_tag     "_200m"
} elseif {$freq_mhz eq "206"} {
    set use_pll_200m 1
    set clk_freq_hz  206250000
    set pll_mult     33
    set pll_div      8
    set freq_tag     "_206m"
} elseif {$freq_mhz eq "208"} {
    set use_pll_200m 1
    set clk_freq_hz  208333333
    set pll_mult     25
    set pll_div      6
    set freq_tag     "_208m"
} elseif {$freq_mhz eq "210"} {
    set use_pll_200m 1
    set clk_freq_hz  210000000
    set pll_mult     21
    set pll_div      5
    set freq_tag     "_210m"
} elseif {$freq_mhz eq "212"} {
    set use_pll_200m 1
    set clk_freq_hz  212500000
    set pll_mult     34
    set pll_div      8
    set freq_tag     "_212m"
} elseif {$freq_mhz eq "214"} {
    set use_pll_200m 1
    set clk_freq_hz  214285714
    set pll_mult     30
    set pll_div      7
    set freq_tag     "_214m"
} elseif {$freq_mhz eq "216"} {
    set use_pll_200m 1
    set clk_freq_hz  216666667
    set pll_mult     26
    set pll_div      6
    set freq_tag     "_216m"
} elseif {$freq_mhz eq "220"} {
    set use_pll_200m 1
    set clk_freq_hz  220000000
    set pll_mult     22
    set pll_div      5
    set freq_tag     "_220m"
}

puts "============================================================"
puts "  AX7020 Bitstream Build -- Workload: $workload @ ${freq_mhz} MHz"
puts "============================================================"

# Locate workload IROM & DRAM .hex files
if {$workload eq "coremark_rv32i" || $workload eq "coremark_rv32im"} {
    set irom_src "$root_dir/sw/build/$workload/coremark_irom.hex"
    set dram_src "$root_dir/sw/build/$workload/coremark_dram.hex"
} else {
    set irom_src "$root_dir/sw/build/$workload/${workload}_irom.hex"
    set dram_src "$root_dir/sw/build/$workload/${workload}_dram.hex"
}

if {![file exists $irom_src]} {
    error "IROM hex not found: $irom_src (build software in WSL first!)"
}

# Prepare irom_init.hex (padded to 16384 words with NOP 0x00000013)
set irom_hex "$rpt_dir/irom_init.hex"
set in_fp  [open $irom_src r]
set lines  [split [string trim [read $in_fp]] "\n"]
close $in_fp
set out_fp [open $irom_hex w]
set count 0
foreach ln $lines {
    set ln [string trim $ln]
    if {$ln ne ""} {
        puts $out_fp $ln
        incr count
    }
}
while {$count < 16384} {
    puts $out_fp "00000013"
    incr count
}
close $out_fp

# Split 32-bit little-endian DRAM hex into 2 un-cascaded banks x 4 byte lanes (32768 bytes each)
set dram_lines {}
if {[file exists $dram_src]} {
    set dfp [open $dram_src r]
    set dram_lines [split [string trim [read $dfp]] "\n"]
    close $dfp
}
set b0_f0 [open "$rpt_dir/dram0_b0.hex" w]
set b0_f1 [open "$rpt_dir/dram0_b1.hex" w]
set b0_f2 [open "$rpt_dir/dram0_b2.hex" w]
set b0_f3 [open "$rpt_dir/dram0_b3.hex" w]
set b1_f0 [open "$rpt_dir/dram1_b0.hex" w]
set b1_f1 [open "$rpt_dir/dram1_b1.hex" w]
set b1_f2 [open "$rpt_dir/dram1_b2.hex" w]
set b1_f3 [open "$rpt_dir/dram1_b3.hex" w]

set dcnt 0
foreach ln $dram_lines {
    set ln [string trim $ln]
    if {[string length $ln] == 8 && $dcnt < 65536} {
        set byte3 [string range $ln 0 1]
        set byte2 [string range $ln 2 3]
        set byte1 [string range $ln 4 5]
        set byte0 [string range $ln 6 7]
        if {$dcnt < 32768} {
            puts $b0_f3 $byte3; puts $b0_f2 $byte2; puts $b0_f1 $byte1; puts $b0_f0 $byte0
        } else {
            puts $b1_f3 $byte3; puts $b1_f2 $byte2; puts $b1_f1 $byte1; puts $b1_f0 $byte0
        }
        incr dcnt
    }
}
while {$dcnt < 65536} {
    if {$dcnt < 32768} {
        puts $b0_f0 "00"; puts $b0_f1 "00"; puts $b0_f2 "00"; puts $b0_f3 "00"
    } else {
        puts $b1_f0 "00"; puts $b1_f1 "00"; puts $b1_f2 "00"; puts $b1_f3 "00"
    }
    incr dcnt
}
close $b0_f0; close $b0_f1; close $b0_f2; close $b0_f3
close $b1_f0; close $b1_f1; close $b1_f2; close $b1_f3

set_param general.maxThreads 4
set_part xc7z020clg400-2

set rtl_files [list \
    "$root_dir/rtl/core/jyd_pkg.sv" \
    "$root_dir/rtl/core/regfile.sv" \
    "$root_dir/rtl/core/alu.sv" \
    "$root_dir/rtl/core/mul_pipe.sv" \
    "$root_dir/rtl/core/bpu.sv" \
    "$root_dir/rtl/core/if_stage.sv" \
    "$root_dir/rtl/core/id_stage.sv" \
    "$root_dir/rtl/core/ex_stage.sv" \
    "$root_dir/rtl/core/mem_stage.sv" \
    "$root_dir/rtl/core/mem2_stage.sv" \
    "$root_dir/rtl/core/wb_stage.sv" \
    "$root_dir/rtl/core/hazard_ctrl.sv" \
    "$root_dir/rtl/core/jyd_core.sv" \
    "$root_dir/rtl/periph/uart_tx.sv" \
    "$script_dir/ax7020_board_top.sv" \
]
if {[file exists "$root_dir/rtl/core/mul_div.sv"]} {
    lappend rtl_files "$root_dir/rtl/core/mul_div.sv"
}

read_verilog -sv $rtl_files
read_xdc "$script_dir/ax7020_board.xdc"

synth_design -top ax7020_board_top -part xc7z020clg400-2 \
    -include_dirs [list $rpt_dir] \
    -generic "USE_PLL_200M=${use_pll_200m}" \
    -generic "CLK_FREQ_HZ=${clk_freq_hz}" \
    -generic "PLL_MULT=${pll_mult}" \
    -generic "PLL_DIV=${pll_div}"

opt_design
if {$use_pll_200m == 1} {
    # Keep all 64 DRAM RAMB36E1 tiles in the compact central X2..X5 BRAM array (72 sites for 64 tiles),
    # avoiding far-left under-PS X0/X1 columns & extreme top/bottom corners for >210 MHz closure!
    set dram_brams [get_cells -quiet -hier -filter {PRIMITIVE_TYPE =~ BMEM.bram.* && NAME =~ *dram*}]
    if {[llength $dram_brams] > 0} {
        create_pblock pblock_dram_center
        resize_pblock pblock_dram_center -add {RAMB36_X2Y6:RAMB36_X5Y23}
        add_cells_to_pblock pblock_dram_center $dram_brams
        puts "Applied compact central DRAM floorplan to [llength $dram_brams] RAMB36E1 tiles (X2Y6:X5Y23)."
    }
    place_design -directive ExtraTimingOpt
    phys_opt_design -directive Explore
    route_design -directive Explore
    set pre_wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
    if {$pre_wns < 0.0} {
        set_param general.maxThreads 1
        phys_opt_design -directive Explore
    }
} else {
    place_design
    route_design
}

report_timing_summary -delay_type min_max -max_paths 10 -file "$rpt_dir/board_${workload}${freq_tag}_timing.rpt"
report_utilization -file "$rpt_dir/board_${workload}${freq_tag}_util.rpt"

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
set bit_path "$rpt_dir/ax7020_${workload}${freq_tag}.bit"

puts "============================================================"
puts [format "  AX7020 ${freq_mhz}MHz Setup WNS : %.3f ns" $wns]
puts [format "  AX7020 ${freq_mhz}MHz Hold  WHS : %.3f ns" $whs]
puts "============================================================"
if {$wns < 0.0 || $whs < 0.0} {
    error "TIMING VIOLATION ON AX7020 ${freq_mhz}MHz BITSTREAM! (WNS=$wns, WHS=$whs)"
}

write_bitstream -force $bit_path
puts "============================================================"
puts [format "  AX7020 BITSTREAM READY : %s" $bit_path]
puts "============================================================"

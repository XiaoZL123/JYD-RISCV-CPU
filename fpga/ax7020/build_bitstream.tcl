# ==============================================================================
# Vivado 2026.1 Non-Project Batch Bitstream Builder for ALINX AX7020 (Pure PL)
# Usage:
#   vivado -mode batch -nojournal -source fpga/ax7020/build_bitstream.tcl -tclargs sum100
# Supported workloads: sum100, rv32i_full, bench_65521, coremark_rv32i, coremark_rv32im, rv32im_full
# ==============================================================================

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/../.."]
set rpt_dir    "$script_dir/build_rpt"
file mkdir $rpt_dir

set workload "sum100"
if {[llength $argv] >= 1 && [lindex $argv 0] ne ""} {
    set workload [lindex $argv 0]
}

puts "============================================================"
puts "  AX7020 Bitstream Build — Workload: $workload"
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

# Prepare irom_init.hex (padded to 16384 words with NOP 0x00000013 to avoid Vivado warning)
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

# Split 32-bit little-endian DRAM hex into 4 byte-lane hex files (65536 bytes each)
set dram_lines {}
if {[file exists $dram_src]} {
    set dfp [open $dram_src r]
    set dram_lines [split [string trim [read $dfp]] "\n"]
    close $dfp
}
set f0 [open "$rpt_dir/dram_b0.hex" w]
set f1 [open "$rpt_dir/dram_b1.hex" w]
set f2 [open "$rpt_dir/dram_b2.hex" w]
set f3 [open "$rpt_dir/dram_b3.hex" w]
set dcnt 0
foreach ln $dram_lines {
    set ln [string trim $ln]
    if {[string length $ln] == 8} {
        puts $f3 [string range $ln 0 1]
        puts $f2 [string range $ln 2 3]
        puts $f1 [string range $ln 4 5]
        puts $f0 [string range $ln 6 7]
        incr dcnt
    }
}
while {$dcnt < 65536} {
    puts $f0 "00"
    puts $f1 "00"
    puts $f2 "00"
    puts $f3 "00"
    incr dcnt
}
close $f0; close $f1; close $f2; close $f3

set_param general.maxThreads 4
set_part xc7z020clg400-2

set rtl_files [list \
    "$root_dir/rtl/core/jyd_pkg.sv" \
    "$root_dir/rtl/core/regfile.sv" \
    "$root_dir/rtl/core/alu.sv" \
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

synth_design -top ax7020_board_top -part xc7z020clg400-2 -include_dirs [list $rpt_dir]
opt_design
place_design
route_design

report_timing_summary -delay_type min_max -max_paths 5 -file "$rpt_dir/board_${workload}_timing.rpt"
report_utilization -file "$rpt_dir/board_${workload}_util.rpt"

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
set bit_path "$rpt_dir/ax7020_${workload}.bit"

write_bitstream -force $bit_path

puts "============================================================"
puts [format "  AX7020 BITSTREAM READY : %s" $bit_path]
puts [format "  50MHz Setup WNS        : %.3f ns" $wns]
puts [format "  50MHz Hold  WHS        : %.3f ns" $whs]
puts "============================================================"
if {$wns < 0.0 || $whs < 0.0} {
    error "TIMING VIOLATION ON AX7020 BOARD BITSTREAM!"
}

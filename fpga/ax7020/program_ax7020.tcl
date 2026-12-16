# ==============================================================================
# One-Click JTAG Bitstream Programmer for ALINX AX7020 (xc7z020_1)
# Usage:
#   vivado -mode batch -nojournal -source fpga/ax7020/program_ax7020.tcl -tclargs fpga/ax7020/build_rpt/ax7020_sum100.bit
# ==============================================================================

set script_dir [file dirname [file normalize [info script]]]
set bit_file "$script_dir/build_rpt/ax7020_sum100.bit"
if {[llength $argv] >= 1 && [lindex $argv 0] ne ""} {
    set bit_file [file normalize [lindex $argv 0]]
}

if {![file exists $bit_file]} {
    error "Bitstream not found: $bit_file"
}

open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target

set devs [get_hw_devices xc7z020*]
if {[llength $devs] == 0} {
    error "No xc7z020 JTAG device detected! Check AX7020 power & JTAG cable."
}
set dev [lindex $devs 0]
current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev

set_property PROGRAM.FILE $bit_file $dev
program_hw_devices $dev
refresh_hw_device $dev

puts "============================================================"
puts "  PROGRAMMED AX7020 SUCCESSFULLY: $bit_file"
puts "============================================================"

close_hw_target
disconnect_hw_server
close_hw_manager

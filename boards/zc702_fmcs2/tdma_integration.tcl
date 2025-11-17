# TDMA Integration TCL Script for Vivado
# This script adds TDMA modules to the OpenWiFi FPGA project
# Usage: source tdma_integration.tcl in Vivado TCL console

puts "=========================================="
puts "TDMA Integration Script for OpenWiFi"
puts "Board: zc702_fmcs2"
puts "=========================================="

# Add TDMA Verilog source files to project
puts "\n[1/4] Adding TDMA Verilog modules to project..."

set tdma_files [list \
    "../../ip/xpu/src/hw_timestamp.v" \
    "../../ip/xpu/src/ptp_sync.v" \
    "../../ip/xpu/src/tdma_scheduler.v" \
    "../../ip/xpu/src/tx_control_hybrid.v" \
]

foreach file $tdma_files {
    if {[file exists $file]} {
        add_files -norecurse $file
        puts "  Added: $file"
    } else {
        puts "  WARNING: File not found: $file"
    }
}

# Update compile order
puts "\n[2/4] Updating compile order..."
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "\n[3/4] Setting file properties..."
set_property file_type Verilog [get_files hw_timestamp.v]
set_property file_type Verilog [get_files ptp_sync.v]
set_property file_type Verilog [get_files tdma_scheduler.v]
set_property file_type Verilog [get_files tx_control_hybrid.v]

puts "\n[4/4] TDMA modules integration complete!"
puts ""
puts "Next steps:"
puts "1. Manually integrate TDMA modules into xpu.v (see tdma_integration_instructions.md)"
puts "2. Run synthesis: launch_runs synth_1"
puts "3. Run implementation: launch_runs impl_1"
puts "4. Generate bitstream: launch_runs impl_1 -to_step write_bitstream"
puts "5. Export hardware with bitstream"
puts ""
puts "=========================================="

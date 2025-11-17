# Automated TDMA Build Script for Vivado
# This script automates the entire build process for TDMA-enabled OpenWiFi
# Usage: vivado -mode batch -source build_tdma.tcl

puts "=========================================="
puts "OpenWiFi TDMA Build Script"
puts "Board: zc702_fmcs2"
puts "=========================================="

# Check if project exists
if {![file exists "openwifi.xpr"]} {
    puts "ERROR: openwifi.xpr not found in current directory"
    puts "Please run this script from boards/zc702_fmcs2/"
    exit 1
}

# Open the project
puts "\n[Step 1/8] Opening Vivado project..."
open_project openwifi.xpr

# Add TDMA source files
puts "\n[Step 2/8] Adding TDMA Verilog modules..."
set tdma_files [list \
    "../../ip/xpu/src/hw_timestamp.v" \
    "../../ip/xpu/src/ptp_sync.v" \
    "../../ip/xpu/src/tdma_scheduler.v" \
    "../../ip/xpu/src/tx_control_hybrid.v" \
]

foreach file $tdma_files {
    if {[file exists $file]} {
        if {[catch {add_files -norecurse $file} err]} {
            puts "  Note: $file may already be in project"
        } else {
            puts "  Added: $file"
        }
    } else {
        puts "  ERROR: File not found: $file"
        exit 1
    }
}

# Update compile order
puts "\n[Step 3/8] Updating compile order..."
update_compile_order -fileset sources_1

# Set file properties
puts "\n[Step 4/8] Setting file properties..."
set_property file_type Verilog [get_files hw_timestamp.v]
set_property file_type Verilog [get_files ptp_sync.v]
set_property file_type Verilog [get_files tdma_scheduler.v]
set_property file_type Verilog [get_files tx_control_hybrid.v]

# Check if xpu.v has been modified for TDMA
puts "\n[Step 5/8] Checking xpu.v integration..."
set xpu_file "../../ip/xpu/src/xpu.v"
set xpu_content [read [open $xpu_file r]]

if {[string match "*hw_timestamp*" $xpu_content] && \
    [string match "*tdma_scheduler*" $xpu_content]} {
    puts "  ✓ xpu.v appears to have TDMA integration"
} else {
    puts "  ⚠ WARNING: xpu.v may not have TDMA modules integrated"
    puts "  Please manually integrate TDMA modules into xpu.v"
    puts "  See: boards/zc702_fmcs2/tdma_integration_instructions.md"
    puts ""
    puts "  You can continue with synthesis to check for errors,"
    puts "  but the TDMA functionality will not work until xpu.v is updated."
    puts ""
    puts "  Press Ctrl+C to abort, or the script will continue in 10 seconds..."
    after 10000
}

# Reset and run synthesis
puts "\n[Step 6/8] Running synthesis..."
reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1

# Check synthesis status
set synth_status [get_property STATUS [get_runs synth_1]]
set synth_progress [get_property PROGRESS [get_runs synth_1]]
puts "  Synthesis status: $synth_status ($synth_progress)"

if {$synth_status != "synth_design Complete!"} {
    puts "  ERROR: Synthesis failed!"
    puts "  Check synthesis log for details"
    exit 1
}

# Run implementation
puts "\n[Step 7/8] Running implementation and generating bitstream..."
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

# Check implementation status
set impl_status [get_property STATUS [get_runs impl_1]]
set impl_progress [get_property PROGRESS [get_runs impl_1]]
puts "  Implementation status: $impl_status ($impl_progress)"

if {$impl_status != "write_bitstream Complete!"} {
    puts "  ERROR: Implementation failed!"
    puts "  Check implementation log for details"
    exit 1
}

# Export hardware with bitstream
puts "\n[Step 8/8] Exporting hardware definition (.xsa)..."

# Get the implementation directory
set impl_dir [get_property DIRECTORY [get_runs impl_1]]
set bit_file "$impl_dir/system_top.bit"

if {![file exists $bit_file]} {
    puts "  ERROR: Bitstream file not found: $bit_file"
    exit 1
}

# Export hardware
set xsa_file "system_top.xsa"
write_hw_platform -fixed -force -include_bit -file $xsa_file

if {[file exists $xsa_file]} {
    puts "  ✓ Hardware definition exported: $xsa_file"
    
    # Get file size
    set xsa_size [file size $xsa_file]
    set xsa_size_mb [expr {$xsa_size / 1048576.0}]
    puts "  File size: [format "%.2f" $xsa_size_mb] MB"
} else {
    puts "  ERROR: Failed to export hardware definition"
    exit 1
}

# Print resource utilization summary
puts "\n=========================================="
puts "Build Summary"
puts "=========================================="

# Open implemented design to get utilization
open_run impl_1

puts "\nResource Utilization:"
puts "--------------------"
report_utilization -hierarchical -hierarchical_depth 1

puts "\nTiming Summary:"
puts "---------------"
report_timing_summary -max_paths 10 -report_unconstrained -file timing_summary.rpt

puts "\n=========================================="
puts "Build Complete!"
puts "=========================================="
puts ""
puts "Output files:"
puts "  - Bitstream: $impl_dir/system_top.bit"
puts "  - XSA file: $xsa_file"
puts ""
puts "Next steps:"
puts "1. Copy $xsa_file to openwifi-hw-img:"
puts "   cp $xsa_file \$OPENWIFI_HW_IMG_DIR/boards/zc702_fmcs2/sdk/system_top.xsa"
puts ""
puts "2. Generate boot binary:"
puts "   cd \$OPENWIFI_DIR/user_space"
puts "   ./boot_bin_gen.sh \$XILINX_DIR zc702_fmcs2 \\"
puts "       \$OPENWIFI_HW_IMG_DIR/boards/zc702_fmcs2/sdk/system_top.xsa"
puts ""
puts "3. Deploy to board:"
puts "   scp ./system_top.bit.bin root@192.168.10.122:openwifi/"
puts ""
puts "=========================================="

# Close project
close_project

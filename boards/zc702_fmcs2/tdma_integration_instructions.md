# TDMA Integration Instructions for zc702_fmcs2

## Overview

This document provides step-by-step instructions for integrating TDMA modules into the OpenWiFi FPGA design for the zc702_fmcs2 board and generating the .xsa file.

## Prerequisites

- Vivado 2022.2 installed
- Environment variables set:
  - `XILINX_DIR` (e.g., /opt/Xilinx)
  - `OPENWIFI_HW_IMG_DIR` (path to openwifi-hw-img repository)
  - `BOARD_NAME=zc702_fmcs2`

## Step 1: TDMA Modules Added

The following TDMA Verilog modules have been added to `ip/xpu/src/`:
- `hw_timestamp.v` - Hardware timestamp module
- `ptp_sync.v` - PTP clock synchronization module
- `tdma_scheduler.v` - TDMA scheduler with AXI interface
- `tx_control_hybrid.v` - Hybrid TX controller

## Step 2: Modify xpu.v (Manual Integration Required)

**IMPORTANT**: The xpu.v file needs to be manually modified to integrate TDMA modules. Due to the complexity of the existing design, automatic patching may cause issues.

### 2.1 Add TDMA Module Declarations

Add the following wire declarations after line 299 in `ip/xpu/src/xpu.v`:

```verilog
// TDMA module wires
wire [63:0] tx_timestamp, rx_timestamp;
wire tx_timestamp_valid, rx_timestamp_valid;
wire [63:0] ptp_clock;
wire signed [31:0] clock_offset, path_delay;
wire ptp_sync_valid, ptp_sync_locked;
wire tdma_mode_active;
wire [3:0] tdma_current_slot;
wire tdma_tx_trigger, tdma_tx_allowed;
wire [3:0] tdma_slot_queue_idx;
wire tdma_slot_boundary;
wire tdma_tx_enable, tdma_rx_enable;
wire [31:0] tdma_slot_counter, tdma_cycle_counter;
wire [63:0] tdma_next_slot_time;
wire [2:0] tx_mode;
wire [3:0] tx_state_hybrid;
wire tx_in_progress, waiting_for_slot;
wire [31:0] csma_tx_count, tdma_tx_count, tx_blocked_count;
wire tx_start_from_hybrid;
```

### 2.2 Add TDMA Module Instantiations

Add the following module instantiations after the tx_control module (around line 650):

```verilog
// ============================================
// TDMA Module Instantiations
// ============================================

// Hardware Timestamp Module
hw_timestamp #(
    .TIMESTAMP_WIDTH(64)
) hw_timestamp_inst (
    .clk(s00_axi_aclk),
    .rstn(s00_axi_aresetn),
    .tsf_runtime_val(tsf_runtime_val),
    .tsf_pulse_1M(tsf_pulse_1M),
    .tx_start(phy_tx_start),
    .rx_start(sig_valid),
    .tx_done(phy_tx_done),
    .rx_done(fcs_valid),
    .phy_tx_started(phy_tx_started),
    .tx_timestamp(tx_timestamp),
    .rx_timestamp(rx_timestamp),
    .tx_timestamp_valid(tx_timestamp_valid),
    .rx_timestamp_valid(rx_timestamp_valid),
    .last_tx_timestamp(),
    .last_rx_timestamp(),
    .timestamp_read_strobe(1'b0),
    .timestamp_readback()
);

// PTP Synchronization Module
ptp_sync #(
    .CLOCK_WIDTH(64),
    .OFFSET_WIDTH(32)
) ptp_sync_inst (
    .clk(s00_axi_aclk),
    .rstn(s00_axi_aresetn),
    .tsf_runtime_val(tsf_runtime_val),
    .tsf_pulse_1M(tsf_pulse_1M),
    // PTP message inputs - connect to frame parser when available
    .ptp_sync_valid(1'b0),
    .ptp_follow_up_valid(1'b0),
    .ptp_delay_req_valid(1'b0),
    .ptp_delay_resp_valid(1'b0),
    .ptp_sync_timestamp(64'h0),
    .ptp_follow_up_timestamp(64'h0),
    .ptp_delay_req_timestamp(64'h0),
    .ptp_delay_resp_timestamp(64'h0),
    .rx_timestamp(rx_timestamp),
    .tx_timestamp(tx_timestamp),
    .ptp_clock(ptp_clock),
    .clock_offset(clock_offset),
    .path_delay(path_delay),
    .sync_valid(ptp_sync_valid),
    .sync_locked(ptp_sync_locked),
    .ptp_enable(1'b1),
    .ptp_master_mode(1'b0),
    .sync_interval(8'd1),
    .sync_count(),
    .error_count()
);

// TDMA Scheduler Module
// Note: This module has its own AXI slave interface
// It should be connected to the AXI interconnect in the block design
// For now, we instantiate it with minimal connections
tdma_scheduler #(
    .CLOCK_WIDTH(64),
    .MAX_SLOTS(16),
    .C_S00_AXI_DATA_WIDTH(32),
    .C_S00_AXI_ADDR_WIDTH(8)
) tdma_scheduler_inst (
    .clk(s00_axi_aclk),
    .rstn(s00_axi_aresetn),
    .ptp_clock(ptp_clock),
    .tsf_runtime_val(tsf_runtime_val),
    .ptp_sync_valid(ptp_sync_locked),
    .tsf_pulse_1M(tsf_pulse_1M),
    .tdma_mode_active(tdma_mode_active),
    .slot_tx_enable(tdma_tx_enable),
    .slot_rx_enable(tdma_rx_enable),
    .slot_boundary(tdma_slot_boundary),
    .cycle_start(),
    .current_slot_id(tdma_current_slot),
    .slot_queue_idx(tdma_slot_queue_idx),
    .tdma_tx_trigger(tdma_tx_trigger),
    .tdma_tx_allowed(tdma_tx_allowed),
    .slot_counter(tdma_slot_counter),
    .cycle_counter(tdma_cycle_counter),
    .next_slot_time(tdma_next_slot_time),
    // AXI Slave Interface - to be connected in block design
    .s00_axi_aclk(s00_axi_aclk),
    .s00_axi_aresetn(s00_axi_aresetn),
    .s00_axi_awaddr(8'h0),
    .s00_axi_awprot(3'b0),
    .s00_axi_awvalid(1'b0),
    .s00_axi_awready(),
    .s00_axi_wdata(32'h0),
    .s00_axi_wstrb(4'hF),
    .s00_axi_wvalid(1'b0),
    .s00_axi_wready(),
    .s00_axi_bresp(),
    .s00_axi_bvalid(),
    .s00_axi_bready(1'b1),
    .s00_axi_araddr(8'h0),
    .s00_axi_arprot(3'b0),
    .s00_axi_arvalid(1'b0),
    .s00_axi_arready(),
    .s00_axi_rdata(),
    .s00_axi_rresp(),
    .s00_axi_rvalid(),
    .s00_axi_rready(1'b1)
);

// Hybrid TX Control Module
tx_control_hybrid #(
    .CLOCK_WIDTH(64)
) tx_control_hybrid_inst (
    .clk(s00_axi_aclk),
    .rstn(s00_axi_aresetn),
    .csma_backoff_done(backoff_done),
    .csma_ch_idle(ch_idle_final),
    .csma_retrans_trigger(retrans_trigger),
    .tdma_mode_active(tdma_mode_active),
    .tdma_tx_trigger(tdma_tx_trigger),
    .tdma_tx_allowed(tdma_tx_allowed),
    .tdma_slot_queue_idx(tdma_slot_queue_idx),
    .tdma_slot_boundary(tdma_slot_boundary),
    .tx_queue_idx(tx_queue_idx),
    .tx_queue_empty(tx_iq_fifo_empty),
    .tx_pkt_ready(high_trigger),
    .tx_start(tx_start_from_hybrid),
    .tx_started(phy_tx_started),
    .tx_done(phy_tx_done),
    .hybrid_mode_enable(1'b1),  // Can be controlled via register
    .force_csma_mode(1'b0),
    .force_tdma_mode(1'b0),
    .tx_mode(tx_mode),
    .tx_state(tx_state_hybrid),
    .tx_in_progress(tx_in_progress),
    .waiting_for_slot(waiting_for_slot),
    .csma_tx_count(csma_tx_count),
    .tdma_tx_count(tdma_tx_count),
    .tx_blocked_count(tx_blocked_count)
);
```

### 2.3 Important Notes

1. **TX Control Integration**: The hybrid TX controller provides `tx_start_from_hybrid` signal. You may need to multiplex this with the original tx_control output based on whether TDMA mode is enabled.

2. **AXI Interface**: The tdma_scheduler module has its own AXI slave interface. In a complete integration, this should be connected to the AXI interconnect in the Vivado block design to allow driver access.

3. **Register Space**: Consider adding TDMA control/status registers to the xpu_s_axi module for basic enable/disable control.

## Step 3: Build FPGA Bitstream

### 3.1 Set Environment Variables

```bash
export XILINX_DIR=/opt/Xilinx  # Adjust to your installation
export OPENWIFI_HW_IMG_DIR=/path/to/openwifi-hw-img-user
export BOARD_NAME=zc702_fmcs2
```

### 3.2 Run Vivado Build

```bash
cd /path/to/openwifi-hw-user/boards/zc702_fmcs2
source $XILINX_DIR/Vivado/2022.2/settings64.sh

# Create Vivado project
vivado -mode batch -source ../openwifi.tcl

# Or open GUI for manual build
vivado &
```

### 3.3 In Vivado GUI

1. Open the project: `boards/zc702_fmcs2/openwifi.xpr`
2. Update compile order: Tools → Update Compile Order
3. Run Synthesis: Flow → Run Synthesis
4. Run Implementation: Flow → Run Implementation
5. Generate Bitstream: Flow → Generate Bitstream
6. Export Hardware: File → Export → Export Hardware
   - Include bitstream: Yes
   - Output file: `system_top.xsa`

### 3.4 Copy .xsa to openwifi-hw-img

```bash
cp boards/zc702_fmcs2/openwifi.runs/impl_1/system_top.xsa \
   $OPENWIFI_HW_IMG_DIR/boards/zc702_fmcs2/sdk/system_top.xsa
```

## Step 4: Generate system_top.bit.bin

Once the .xsa file is updated in openwifi-hw-img:

```bash
cd /path/to/openwifi/user_space
./boot_bin_gen.sh $XILINX_DIR $BOARD_NAME $OPENWIFI_HW_IMG_DIR/boards/$BOARD_NAME/sdk/system_top.xsa
```

This will generate `system_top.bit.bin` which can be loaded onto the board.

## Step 5: Deploy to Board

```bash
scp ./system_top.bit.bin root@192.168.10.122:openwifi/
```

## Troubleshooting

### Synthesis Errors

If you encounter synthesis errors related to TDMA modules:
1. Check that all TDMA .v files are included in the project
2. Verify wire declarations match module ports
3. Check for naming conflicts with existing signals

### Timing Issues

If timing closure fails:
1. The TDMA modules are designed to run at 100MHz (same as XPU)
2. Consider adding timing constraints if needed
3. Check critical paths in timing report

### AXI Interface Issues

The tdma_scheduler module has an AXI slave interface that needs proper connection:
1. In block design, add the tdma_scheduler as an IP
2. Connect to AXI interconnect
3. Assign address range (e.g., 0x83C20000)
4. Update device tree accordingly

## Alternative: Simplified Integration

If full AXI integration is complex, you can:
1. Comment out the tdma_scheduler AXI interface connections
2. Use simple register-based control through xpu_s_axi
3. Add basic enable/disable control via existing registers

## Verification

After loading the new bitstream:
1. Check that FPGA loads successfully
2. Verify existing OpenWiFi functionality still works
3. Test TDMA driver loading (if driver is integrated)
4. Monitor kernel logs for any issues

## Support

For issues or questions:
- Check OpenWiFi documentation
- Review TDMA architecture document
- Consult integration guide in openwifi-tdma-csma project

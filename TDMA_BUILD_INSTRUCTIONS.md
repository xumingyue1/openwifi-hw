# TDMA/CSMA Hybrid System - Build Instructions

## Overview

This document provides instructions for building the OpenWiFi FPGA with TDMA/CSMA hybrid support for the zc702_fmcs2 board.

## Prerequisites

- Vivado 2022.2 with Vitis installed
- Environment variables set:
  - `XILINX_DIR`: Your Xilinx installation directory (e.g., `/opt/Xilinx`)
  - `OPENWIFI_HW_IMG_DIR`: Path to openwifi-hw-img repository
  - `BOARD_NAME`: Set to `zc702_fmcs2`

## Build Process

### Step 1: Rebuild the XPU IP Core

The TDMA modules have been integrated into the XPU IP core. You need to rebuild this IP to include the new TDMA functionality.

```bash
cd ip/xpu
../create_vivado_proj.sh $XILINX_DIR xpu.tcl
```

This will:
- Create/update the XPU IP project in Vivado
- Include the 4 new TDMA Verilog modules:
  - `hw_timestamp.v` - Hardware timestamp generation
  - `ptp_sync.v` - PTP clock synchronization
  - `tdma_scheduler.v` - TDMA slot scheduling
  - `tx_control_hybrid.v` - Hybrid TX control (TDMA/CSMA)
- Package the updated IP core

### Step 2: Refresh the Board IP Repository

After rebuilding the XPU IP, you need to refresh the board-level IP repository to pick up the changes.

```bash
cd ../../boards/zc702_fmcs2
../create_ip_repo.sh $XILINX_DIR
```

This will:
- Run `ip_repo_gen.tcl` to refresh the IP repository
- Regenerate the top-level FPGA design
- Update the block design with the modified XPU IP

### Step 3: Build the FPGA Bitstream

The `create_ip_repo.sh` script should generate the updated design. You can then:

**Option A: Use the generated Vivado project**
```bash
# Open the generated project in Vivado GUI
vivado <generated_project>.xpr

# In Vivado:
# 1. Run Synthesis
# 2. Run Implementation
# 3. Generate Bitstream
# 4. Export Hardware (with bitstream) to generate system_top.xsa
```

**Option B: Use command-line build (if available)**
```bash
# Check if there's a build script in the board directory
./build_fpga.sh  # or similar script name
```

### Step 4: Generate Deployment Bitstream

Once you have the `system_top.xsa` file, use the OpenWiFi boot_bin_gen.sh script:

```bash
cd $OPENWIFI_HW_IMG_DIR/../openwifi/user_space
./boot_bin_gen.sh $XILINX_DIR $BOARD_NAME $OPENWIFI_HW_IMG_DIR/boards/$BOARD_NAME/sdk/system_top.xsa
```

This generates `system_top.bit.bin` which can be deployed to the board.

### Step 5: Deploy to Board

```bash
scp ./system_top.bit.bin root@<board_ip>:openwifi/
```

When you run `wgd.sh` on the board, it will automatically load this new FPGA image.

## What Changed

### Hardware Modifications

1. **XPU IP Core (`ip/xpu/`)**:
   - Added 4 new TDMA Verilog modules in `src/`
   - Updated `xpu.tcl` to include new source files
   - Extended `xpu_s_axi.v` with TDMA configuration registers (slv_reg32-38)
   - Modified `xpu.v` to instantiate and connect TDMA modules

2. **TDMA Configuration Registers** (accessible via XPU's AXI interface):
   - REG32 (0x80): TDMA_CTRL - Control register
   - REG33 (0x84): TDMA_CYCLE_US - Cycle duration in microseconds
   - REG34 (0x88): TDMA_GUARD_US - Guard interval in microseconds
   - REG35 (0x8C): TDMA_SLOT_INDEX - Slot index for configuration (0-15)
   - REG36 (0x90): TDMA_SLOT_START_US - Slot start offset
   - REG37 (0x94): TDMA_SLOT_LEN_US - Slot length in microseconds
   - REG38 (0x98): TDMA_STATUS - Status register (read-only)

### Build Flow Changes

**Old (Incorrect) Flow**:
```
boards/zc702_fmcs2/build_tdma.tcl  # ❌ This doesn't work!
```

**New (Correct) Flow**:
```
ip/xpu/create_vivado_proj.sh       # ✓ Rebuild IP
boards/zc702_fmcs2/create_ip_repo.sh  # ✓ Refresh board design
```

## Verification

After deployment, you can verify TDMA functionality by:

1. Loading the driver (you will implement this)
2. Configuring TDMA slots via the registers
3. Monitoring TDMA operation through the status register

## Troubleshooting

### Issue: Vivado can't find TDMA modules
**Solution**: Ensure you ran `create_vivado_proj.sh` in the `ip/xpu` directory first.

### Issue: Board design doesn't include updated XPU
**Solution**: Run `create_ip_repo.sh` from the board directory to refresh the IP repository.

### Issue: Synthesis errors about missing signals
**Solution**: Check that all wire declarations in `xpu.v` are uncommented and properly connected.

## Next Steps

After successfully building and deploying the FPGA:

1. **Driver Integration** (you will do this):
   - Implement driver code to configure TDMA slots
   - Use the register map documented in `TDMA_REGISTER_MAP.md`

2. **User Space Integration** (you will do this):
   - Create configuration tools
   - Implement slot table management

3. **Testing**:
   - Verify TDMA slot timing
   - Test hybrid TDMA/CSMA operation
   - Validate PTP synchronization

## Reference

- OpenWiFi Documentation: https://github.com/open-sdr/openwifi
- TDMA Register Map: See `TDMA_REGISTER_MAP.md`
- Original PR: https://github.com/xumingyue1/openwifi-hw/pull/1

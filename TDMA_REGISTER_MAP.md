# TDMA Register Map for Driver Implementation

## Overview

The TDMA functionality is accessible through the XPU's AXI-Lite slave interface using registers 32-38. These registers allow the driver to configure TDMA operation, program slot tables, and monitor status.

## Base Address

The XPU base address in the zc702_fmcs2 design can be found in the device tree or Vivado Address Editor. Typical base address: `0x83C00000` (verify in your system).

## Register Map

| Register | Offset | Name | Type | Description |
|----------|--------|------|------|-------------|
| REG32 | 0x80 | TDMA_CTRL | R/W | Control register |
| REG33 | 0x84 | TDMA_CYCLE_US | R/W | Cycle duration (microseconds) |
| REG34 | 0x88 | TDMA_GUARD_US | R/W | Guard interval (microseconds) |
| REG35 | 0x8C | TDMA_SLOT_INDEX | R/W | Slot index for configuration (0-15) |
| REG36 | 0x90 | TDMA_SLOT_CONFIG | R/W | Slot configuration data |
| REG37 | 0x94 | TDMA_SLOT_LEN_US | R/W | Slot length (microseconds) |
| REG38 | 0x98 | TDMA_STATUS | RO | Status register |

## Register Details

### REG32: TDMA_CTRL (Offset 0x80)

Control register for TDMA operation.

**Bit Fields:**

| Bits | Name | Type | Description |
|------|------|------|-------------|
| [0] | ENABLE | R/W | TDMA enable: 0=disabled, 1=enabled |
| [1] | USE_PTP | R/W | Clock source: 0=TSF, 1=PTP |
| [2] | SLOT_WRITE | R/W | Slot write commit (write 1 to commit slot config) |
| [3] | Reserved | - | Reserved for future use |
| [7:4] | NUM_SLOTS | R/W | Number of active slots (0-15) |
| [31:8] | Reserved | - | Reserved for future use |

**Usage:**
- Set NUM_SLOTS to define how many slots are in the TDMA cycle
- Set USE_PTP to choose between TSF timer or PTP clock
- Write SLOT_WRITE=1 after configuring each slot to commit the configuration
- Set ENABLE=1 to start TDMA operation

### REG33: TDMA_CYCLE_US (Offset 0x84)

TDMA cycle duration in microseconds.

**Bit Fields:**

| Bits | Name | Type | Description |
|------|------|------|-------------|
| [31:0] | CYCLE_US | R/W | Cycle duration in microseconds |

**Usage:**
- Set the total duration of one TDMA cycle
- Example: 10000 = 10ms cycle
- Must be larger than the sum of all slot durations plus guard intervals

### REG34: TDMA_GUARD_US (Offset 0x88)

Guard interval duration in microseconds.

**Bit Fields:**

| Bits | Name | Type | Description |
|------|------|------|-------------|
| [15:0] | GUARD_US | R/W | Guard interval in microseconds |
| [31:16] | Reserved | - | Reserved for future use |

**Usage:**
- Set the guard time at the end of each slot
- TX is disabled during the guard interval to prevent slot overlap
- Example: 10 = 10μs guard time

### REG35: TDMA_SLOT_INDEX (Offset 0x8C)

Slot index for configuration.

**Bit Fields:**

| Bits | Name | Type | Description |
|------|------|------|-------------|
| [3:0] | SLOT_INDEX | R/W | Slot index (0-15) |
| [31:4] | Reserved | - | Reserved for future use |

**Usage:**
- Write the slot index (0-15) before configuring slot parameters
- Used in conjunction with REG36 and REG37 to configure individual slots

### REG36: TDMA_SLOT_CONFIG (Offset 0x90)

Slot configuration data.

**Bit Fields:**

| Bits | Name | Type | Description |
|------|------|------|-------------|
| [3:0] | QUEUE_ID | R/W | Queue ID for this slot (0-15) |
| [4] | TX_ENABLE | R/W | TX allowed in this slot: 0=no, 1=yes |
| [5] | RX_ENABLE | R/W | RX allowed in this slot: 0=no, 1=yes |
| [15:6] | Reserved | - | Reserved for future use |
| [31:16] | START_OFFSET | R/W | Slot start offset in microseconds |

**Usage:**
- QUEUE_ID: Maps this slot to a specific TX queue
- TX_ENABLE: Set to 1 to allow transmission during this slot
- RX_ENABLE: Set to 1 to allow reception during this slot
- START_OFFSET: Offset from cycle start (currently not used, slots are sequential)

### REG37: TDMA_SLOT_LEN_US (Offset 0x94)

Slot length in microseconds.

**Bit Fields:**

| Bits | Name | Type | Description |
|------|------|------|-------------|
| [15:0] | SLOT_LEN_US | R/W | Slot length in microseconds |
| [31:16] | Reserved | - | Reserved for future use |

**Usage:**
- Set the duration of the slot in microseconds
- Example: 1000 = 1ms slot

### REG38: TDMA_STATUS (Offset 0x98)

Status register (read-only).

**Bit Fields:**

| Bits | Name | Type | Description |
|------|------|------|-------------|
| [3:0] | CURRENT_SLOT | RO | Current active slot ID (0-15) |
| [7:4] | Reserved | - | Reserved |
| [8] | SLOT_ACTIVE | RO | Slot is active: 0=no, 1=yes |
| [9] | TX_ALLOWED | RO | TX currently allowed: 0=no, 1=yes |
| [31:10] | Reserved | - | Reserved |

**Usage:**
- Read this register to monitor TDMA operation
- CURRENT_SLOT: Which slot is currently active
- SLOT_ACTIVE: Whether TDMA is in an active slot (vs guard/idle)
- TX_ALLOWED: Whether transmission is currently permitted

## Programming Sequence

### Initialize TDMA

```c
// 1. Configure cycle parameters
write_reg(TDMA_CYCLE_US, 10000);     // 10ms cycle
write_reg(TDMA_GUARD_US, 10);        // 10μs guard

// 2. Set number of slots
uint32_t ctrl = read_reg(TDMA_CTRL);
ctrl = (ctrl & ~0xF0) | (4 << 4);    // 4 slots
write_reg(TDMA_CTRL, ctrl);

// 3. Configure each slot
for (int i = 0; i < 4; i++) {
    write_reg(TDMA_SLOT_INDEX, i);
    
    // Slot config: queue_id=i, tx_enable=1, rx_enable=1
    uint32_t config = i | (1 << 4) | (1 << 5);
    write_reg(TDMA_SLOT_CONFIG, config);
    
    // Slot length: 2500μs (2.5ms)
    write_reg(TDMA_SLOT_LEN_US, 2500);
    
    // Commit this slot configuration
    ctrl = read_reg(TDMA_CTRL);
    write_reg(TDMA_CTRL, ctrl | (1 << 2));  // Set SLOT_WRITE
    write_reg(TDMA_CTRL, ctrl & ~(1 << 2)); // Clear SLOT_WRITE
}

// 4. Enable TDMA
ctrl = read_reg(TDMA_CTRL);
write_reg(TDMA_CTRL, ctrl | 1);  // Set ENABLE
```

### Monitor TDMA Status

```c
uint32_t status = read_reg(TDMA_STATUS);
uint8_t current_slot = status & 0xF;
bool slot_active = (status >> 8) & 1;
bool tx_allowed = (status >> 9) & 1;

printk("TDMA: slot=%d active=%d tx_allowed=%d\n",
       current_slot, slot_active, tx_allowed);
```

### Disable TDMA

```c
uint32_t ctrl = read_reg(TDMA_CTRL);
write_reg(TDMA_CTRL, ctrl & ~1);  // Clear ENABLE
```

## Example: 4-Slot Configuration

Configure a 10ms cycle with 4 equal slots (2.5ms each):

| Slot | Duration | Queue | TX | RX | Purpose |
|------|----------|-------|----|----|---------|
| 0 | 2.5ms | 0 | Yes | Yes | Beacon/Management |
| 1 | 2.5ms | 1 | Yes | Yes | Data Queue 1 |
| 2 | 2.5ms | 2 | Yes | Yes | Data Queue 2 |
| 3 | 2.5ms | 3 | Yes | Yes | Data Queue 3 |

## Notes for Driver Implementation

1. **Register Access**: Use standard Linux `ioread32()`/`iowrite32()` functions with proper memory mapping.

2. **Synchronization**: Ensure proper locking when accessing TDMA registers from multiple contexts.

3. **Slot Configuration**: Always write SLOT_INDEX before writing SLOT_CONFIG and SLOT_LEN_US.

4. **Commit Mechanism**: The SLOT_WRITE bit (CTRL[2]) must be toggled (set then clear) to commit each slot configuration.

5. **Timing Constraints**: 
   - Sum of all slot lengths should be less than CYCLE_US
   - Leave margin for guard intervals
   - Minimum slot length: ~100μs (hardware dependent)

6. **Clock Selection**:
   - TSF timer: Use for standalone operation
   - PTP clock: Use for synchronized multi-node operation

7. **Status Polling**: The STATUS register can be polled to verify TDMA operation and debug timing issues.

## Integration with OpenWiFi Driver

The TDMA registers should be integrated into the existing OpenWiFi driver's register map. Add these definitions to your driver header:

```c
#define TDMA_CTRL_REG       0x80
#define TDMA_CYCLE_US_REG   0x84
#define TDMA_GUARD_US_REG   0x88
#define TDMA_SLOT_INDEX_REG 0x8C
#define TDMA_SLOT_CONFIG_REG 0x90
#define TDMA_SLOT_LEN_US_REG 0x94
#define TDMA_STATUS_REG     0x98

// Control register bits
#define TDMA_CTRL_ENABLE    BIT(0)
#define TDMA_CTRL_USE_PTP   BIT(1)
#define TDMA_CTRL_SLOT_WRITE BIT(2)
#define TDMA_CTRL_NUM_SLOTS(n) (((n) & 0xF) << 4)

// Status register bits
#define TDMA_STATUS_CURRENT_SLOT(s) ((s) & 0xF)
#define TDMA_STATUS_SLOT_ACTIVE BIT(8)
#define TDMA_STATUS_TX_ALLOWED  BIT(9)
```

## Verification

After implementing the driver:

1. Write and read back configuration registers to verify access
2. Enable TDMA and monitor STATUS register for slot transitions
3. Use logic analyzer or oscilloscope to verify TX timing
4. Test packet transmission in different slots
5. Verify guard interval prevents slot overlap

## References

- OpenWiFi Register Map: See openwifi driver source
- TDMA Scheduler RTL: `ip/xpu/src/tdma_scheduler.v`
- XPU AXI Interface: `ip/xpu/src/xpu_s_axi.v`

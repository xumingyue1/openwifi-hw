
`timescale 1 ns / 1 ps

module tdma_scheduler #
(
    parameter integer CLOCK_WIDTH = 64,
    parameter integer MAX_SLOTS = 16,
    parameter integer SLOT_CONFIG_WIDTH = 32,
    parameter integer C_S00_AXI_DATA_WIDTH = 32,
    parameter integer C_S00_AXI_ADDR_WIDTH = 8
)
(
    input wire clk,
    input wire rstn,
    
    input wire [(CLOCK_WIDTH-1):0] ptp_clock,
    input wire ptp_sync_valid,
    
    input wire [(CLOCK_WIDTH-1):0] tsf_runtime_val,
    input wire tsf_pulse_1M,
    
    output reg tdma_mode_active,
    output reg [3:0] current_slot_id,
    output reg slot_tx_enable,
    output reg slot_rx_enable,
    output reg [3:0] slot_queue_idx,
    output reg slot_boundary,
    output reg cycle_start,
    
    output reg tdma_tx_trigger,
    output reg tdma_tx_allowed,
    
    output reg [31:0] slot_counter,
    output reg [31:0] cycle_counter,
    output reg [(CLOCK_WIDTH-1):0] next_slot_time,
    
    input wire s00_axi_aclk,
    input wire s00_axi_aresetn,
    input wire [C_S00_AXI_ADDR_WIDTH-1:0] s00_axi_awaddr,
    input wire [2:0] s00_axi_awprot,
    input wire s00_axi_awvalid,
    output reg s00_axi_awready,
    input wire [C_S00_AXI_DATA_WIDTH-1:0] s00_axi_wdata,
    input wire [(C_S00_AXI_DATA_WIDTH/8)-1:0] s00_axi_wstrb,
    input wire s00_axi_wvalid,
    output reg s00_axi_wready,
    output reg [1:0] s00_axi_bresp,
    output reg s00_axi_bvalid,
    input wire s00_axi_bready,
    input wire [C_S00_AXI_ADDR_WIDTH-1:0] s00_axi_araddr,
    input wire [2:0] s00_axi_arprot,
    input wire s00_axi_arvalid,
    output reg s00_axi_arready,
    output reg [C_S00_AXI_DATA_WIDTH-1:0] s00_axi_rdata,
    output reg [1:0] s00_axi_rresp,
    output reg s00_axi_rvalid,
    input wire s00_axi_rready
);

    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_ctrl_reg;           // 0x00: Control register
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_cycle_duration;     // 0x04: Cycle duration (μs)
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_cycle_start_low;    // 0x08: Cycle start time (low)
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_cycle_start_high;   // 0x0C: Cycle start time (high)
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_guard_interval;     // 0x10: Guard interval (μs)
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_beacon_interval;    // 0x14: Beacon interval (μs)
    
    reg [SLOT_CONFIG_WIDTH-1:0] slot_table [0:MAX_SLOTS-1];
    
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_status;             // 0x40: Status register
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_current_slot;       // 0x44: Current slot info
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_cycle_count;        // 0x48: Cycle counter
    reg [C_S00_AXI_DATA_WIDTH-1:0] tdma_slot_count;         // 0x4C: Slot counter
    
    wire tdma_enable;
    wire slot_table_enable;
    wire beacon_mode;
    wire [3:0] num_slots;
    wire use_ptp_clock;
    wire hybrid_mode;
    
    assign tdma_enable = tdma_ctrl_reg[0];
    assign slot_table_enable = tdma_ctrl_reg[1];
    assign beacon_mode = tdma_ctrl_reg[2];
    assign hybrid_mode = tdma_ctrl_reg[3];
    assign num_slots = tdma_ctrl_reg[7:4];
    assign use_ptp_clock = tdma_ctrl_reg[8];
    
    wire [15:0] slot_duration [0:MAX_SLOTS-1];
    wire [7:0] slot_queue [0:MAX_SLOTS-1];
    wire slot_tx_en [0:MAX_SLOTS-1];
    wire slot_rx_en [0:MAX_SLOTS-1];
    wire slot_beacon [0:MAX_SLOTS-1];
    
    genvar i;
    generate
        for (i = 0; i < MAX_SLOTS; i = i + 1) begin : slot_config_decode
            assign slot_duration[i] = slot_table[i][15:0];
            assign slot_queue[i] = slot_table[i][23:16];
            assign slot_tx_en[i] = slot_table[i][24];
            assign slot_rx_en[i] = slot_table[i][25];
            assign slot_beacon[i] = slot_table[i][26];
        end
    endgenerate
    
    wire [(CLOCK_WIDTH-1):0] time_reference;
    assign time_reference = (use_ptp_clock && ptp_sync_valid) ? ptp_clock : tsf_runtime_val;
    
    localparam [2:0] TDMA_IDLE = 3'b000,
                     TDMA_WAIT_CYCLE_START = 3'b001,
                     TDMA_SLOT_ACTIVE = 3'b010,
                     TDMA_SLOT_GUARD = 3'b011,
                     TDMA_CYCLE_END = 3'b100;
    
    reg [2:0] tdma_state;
    reg [3:0] slot_index;
    reg [(CLOCK_WIDTH-1):0] cycle_start_time;
    reg [(CLOCK_WIDTH-1):0] slot_start_time;
    reg [(CLOCK_WIDTH-1):0] slot_end_time;
    reg [31:0] time_in_slot;
    
    reg beacon_tx_pending;
    reg beacon_tx_done;
    
    reg [C_S00_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg axi_awready_int;
    reg axi_wready_int;
    reg [1:0] axi_bresp_int;
    reg axi_bvalid_int;
    
    always @(posedge s00_axi_aclk) begin
        if (!s00_axi_aresetn) begin
            s00_axi_awready <= 0;
            s00_axi_wready <= 0;
            s00_axi_bvalid <= 0;
            axi_awaddr <= 0;
        end else begin
            if (!s00_axi_awready && s00_axi_awvalid && s00_axi_wvalid) begin
                s00_axi_awready <= 1;
                axi_awaddr <= s00_axi_awaddr;
            end else begin
                s00_axi_awready <= 0;
            end
            
            if (!s00_axi_wready && s00_axi_wvalid && s00_axi_awvalid) begin
                s00_axi_wready <= 1;
            end else begin
                s00_axi_wready <= 0;
            end
            
            if (!s00_axi_bvalid && s00_axi_wready) begin
                s00_axi_bvalid <= 1;
                s00_axi_bresp <= 2'b00; // OKAY response
            end else if (s00_axi_bready && s00_axi_bvalid) begin
                s00_axi_bvalid <= 0;
            end
        end
    end
    
    integer j;
    always @(posedge s00_axi_aclk) begin
        if (!s00_axi_aresetn) begin
            tdma_ctrl_reg <= 0;
            tdma_cycle_duration <= 10000; // Default 10ms
            tdma_cycle_start_low <= 0;
            tdma_cycle_start_high <= 0;
            tdma_guard_interval <= 10; // Default 10μs guard
            tdma_beacon_interval <= 100000; // Default 100ms beacon
            for (j = 0; j < MAX_SLOTS; j = j + 1) begin
                slot_table[j] <= 0;
            end
        end else begin
            if (s00_axi_wready && s00_axi_wvalid && s00_axi_awready && s00_axi_awvalid) begin
                case (axi_awaddr[7:2])
                    6'h00: tdma_ctrl_reg <= s00_axi_wdata;
                    6'h01: tdma_cycle_duration <= s00_axi_wdata;
                    6'h02: tdma_cycle_start_low <= s00_axi_wdata;
                    6'h03: tdma_cycle_start_high <= s00_axi_wdata;
                    6'h04: tdma_guard_interval <= s00_axi_wdata;
                    6'h05: tdma_beacon_interval <= s00_axi_wdata;
                    6'h08: slot_table[0] <= s00_axi_wdata;
                    6'h09: slot_table[1] <= s00_axi_wdata;
                    6'h0A: slot_table[2] <= s00_axi_wdata;
                    6'h0B: slot_table[3] <= s00_axi_wdata;
                    6'h0C: slot_table[4] <= s00_axi_wdata;
                    6'h0D: slot_table[5] <= s00_axi_wdata;
                    6'h0E: slot_table[6] <= s00_axi_wdata;
                    6'h0F: slot_table[7] <= s00_axi_wdata;
                    6'h10: slot_table[8] <= s00_axi_wdata;
                    6'h11: slot_table[9] <= s00_axi_wdata;
                    6'h12: slot_table[10] <= s00_axi_wdata;
                    6'h13: slot_table[11] <= s00_axi_wdata;
                    6'h14: slot_table[12] <= s00_axi_wdata;
                    6'h15: slot_table[13] <= s00_axi_wdata;
                    6'h16: slot_table[14] <= s00_axi_wdata;
                    6'h17: slot_table[15] <= s00_axi_wdata;
                    default: ;
                endcase
            end
        end
    end
    
    reg [C_S00_AXI_ADDR_WIDTH-1:0] axi_araddr;
    
    always @(posedge s00_axi_aclk) begin
        if (!s00_axi_aresetn) begin
            s00_axi_arready <= 0;
            axi_araddr <= 0;
        end else begin
            if (!s00_axi_arready && s00_axi_arvalid) begin
                s00_axi_arready <= 1;
                axi_araddr <= s00_axi_araddr;
            end else begin
                s00_axi_arready <= 0;
            end
        end
    end
    
    always @(posedge s00_axi_aclk) begin
        if (!s00_axi_aresetn) begin
            s00_axi_rvalid <= 0;
            s00_axi_rresp <= 0;
            s00_axi_rdata <= 0;
        end else begin
            if (s00_axi_arready && s00_axi_arvalid && !s00_axi_rvalid) begin
                s00_axi_rvalid <= 1;
                s00_axi_rresp <= 2'b00; // OKAY
                case (axi_araddr[7:2])
                    6'h00: s00_axi_rdata <= tdma_ctrl_reg;
                    6'h01: s00_axi_rdata <= tdma_cycle_duration;
                    6'h02: s00_axi_rdata <= tdma_cycle_start_low;
                    6'h03: s00_axi_rdata <= tdma_cycle_start_high;
                    6'h04: s00_axi_rdata <= tdma_guard_interval;
                    6'h05: s00_axi_rdata <= tdma_beacon_interval;
                    6'h08: s00_axi_rdata <= slot_table[0];
                    6'h09: s00_axi_rdata <= slot_table[1];
                    6'h0A: s00_axi_rdata <= slot_table[2];
                    6'h0B: s00_axi_rdata <= slot_table[3];
                    6'h0C: s00_axi_rdata <= slot_table[4];
                    6'h0D: s00_axi_rdata <= slot_table[5];
                    6'h0E: s00_axi_rdata <= slot_table[6];
                    6'h0F: s00_axi_rdata <= slot_table[7];
                    6'h10: s00_axi_rdata <= slot_table[8];
                    6'h11: s00_axi_rdata <= slot_table[9];
                    6'h12: s00_axi_rdata <= slot_table[10];
                    6'h13: s00_axi_rdata <= slot_table[11];
                    6'h14: s00_axi_rdata <= slot_table[12];
                    6'h15: s00_axi_rdata <= slot_table[13];
                    6'h16: s00_axi_rdata <= slot_table[14];
                    6'h17: s00_axi_rdata <= slot_table[15];
                    6'h20: s00_axi_rdata <= tdma_status;
                    6'h21: s00_axi_rdata <= tdma_current_slot;
                    6'h22: s00_axi_rdata <= tdma_cycle_count;
                    6'h23: s00_axi_rdata <= tdma_slot_count;
                    default: s00_axi_rdata <= 0;
                endcase
            end else if (s00_axi_rvalid && s00_axi_rready) begin
                s00_axi_rvalid <= 0;
            end
        end
    end
    
    always @(posedge clk) begin
        if (!rstn || !tdma_enable) begin
            tdma_state <= TDMA_IDLE;
            tdma_mode_active <= 0;
            current_slot_id <= 0;
            slot_tx_enable <= 0;
            slot_rx_enable <= 0;
            slot_queue_idx <= 0;
            slot_boundary <= 0;
            cycle_start <= 0;
            tdma_tx_trigger <= 0;
            tdma_tx_allowed <= 0;
            slot_counter <= 0;
            cycle_counter <= 0;
            slot_index <= 0;
            cycle_start_time <= 0;
            slot_start_time <= 0;
            slot_end_time <= 0;
            time_in_slot <= 0;
            beacon_tx_pending <= 0;
            beacon_tx_done <= 0;
            next_slot_time <= 0;
        end else begin
            slot_boundary <= 0;
            cycle_start <= 0;
            tdma_tx_trigger <= 0;
            
            case (tdma_state)
                TDMA_IDLE: begin
                    tdma_mode_active <= 0;
                    if (tdma_enable && slot_table_enable) begin
                        cycle_start_time <= {tdma_cycle_start_high, tdma_cycle_start_low};
                        if (cycle_start_time == 0) begin
                            cycle_start_time <= time_reference;
                        end
                        tdma_state <= TDMA_WAIT_CYCLE_START;
                    end
                end
                
                TDMA_WAIT_CYCLE_START: begin
                    if (time_reference >= cycle_start_time) begin
                        tdma_mode_active <= 1;
                        cycle_start <= 1;
                        slot_index <= 0;
                        slot_start_time <= time_reference;
                        slot_end_time <= time_reference + slot_duration[0];
                        cycle_counter <= cycle_counter + 1;
                        
                        current_slot_id <= 0;
                        slot_tx_enable <= slot_tx_en[0];
                        slot_rx_enable <= slot_rx_en[0];
                        slot_queue_idx <= slot_queue[0][3:0];
                        tdma_tx_allowed <= slot_tx_en[0];
                        
                        if (beacon_mode && slot_beacon[0]) begin
                            beacon_tx_pending <= 1;
                            tdma_tx_trigger <= 1;
                        end
                        
                        tdma_state <= TDMA_SLOT_ACTIVE;
                    end
                end
                
                TDMA_SLOT_ACTIVE: begin
                    time_in_slot <= time_reference - slot_start_time;
                    
                    if (time_reference >= (slot_end_time - tdma_guard_interval[15:0])) begin
                        tdma_tx_allowed <= 0;
                        slot_tx_enable <= 0;
                        tdma_state <= TDMA_SLOT_GUARD;
                    end
                end
                
                TDMA_SLOT_GUARD: begin
                    if (time_reference >= slot_end_time) begin
                        slot_boundary <= 1;
                        slot_counter <= slot_counter + 1;
                        
                        if (slot_index < (num_slots - 1)) begin
                            slot_index <= slot_index + 1;
                            slot_start_time <= time_reference;
                            slot_end_time <= time_reference + slot_duration[slot_index + 1];
                            
                            current_slot_id <= slot_index + 1;
                            slot_tx_enable <= slot_tx_en[slot_index + 1];
                            slot_rx_enable <= slot_rx_en[slot_index + 1];
                            slot_queue_idx <= slot_queue[slot_index + 1][3:0];
                            tdma_tx_allowed <= slot_tx_en[slot_index + 1];
                            
                            tdma_state <= TDMA_SLOT_ACTIVE;
                        end else begin
                            tdma_state <= TDMA_CYCLE_END;
                        end
                    end
                end
                
                TDMA_CYCLE_END: begin
                    tdma_mode_active <= 0;
                    tdma_tx_allowed <= 0;
                    
                    cycle_start_time <= cycle_start_time + tdma_cycle_duration;
                    next_slot_time <= cycle_start_time + tdma_cycle_duration;
                    
                    tdma_state <= TDMA_WAIT_CYCLE_START;
                end
                
                default: begin
                    tdma_state <= TDMA_IDLE;
                end
            endcase
        end
    end
    
    always @(posedge clk) begin
        if (!rstn) begin
            tdma_status <= 0;
            tdma_current_slot <= 0;
            tdma_cycle_count <= 0;
            tdma_slot_count <= 0;
        end else begin
            tdma_status[0] <= tdma_mode_active;
            tdma_status[1] <= slot_tx_enable;
            tdma_status[2] <= slot_rx_enable;
            tdma_status[3] <= tdma_tx_allowed;
            tdma_status[7:4] <= current_slot_id;
            tdma_status[10:8] <= tdma_state;
            
            tdma_current_slot[3:0] <= current_slot_id;
            tdma_current_slot[7:4] <= slot_queue_idx;
            tdma_current_slot[31:16] <= time_in_slot[15:0];
            
            tdma_cycle_count <= cycle_counter;
            tdma_slot_count <= slot_counter;
        end
    end

endmodule

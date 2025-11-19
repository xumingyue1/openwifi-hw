`timescale 1 ns / 1 ps

module tdma_scheduler #
(
    parameter integer CLOCK_WIDTH = 64,
    parameter integer MAX_SLOTS = 16
)
(
    input wire clk,
    input wire rstn,
    
    input wire [(CLOCK_WIDTH-1):0] ptp_clock,
    input wire ptp_sync_valid,
    
    input wire [(CLOCK_WIDTH-1):0] tsf_runtime_val,
    input wire tsf_pulse_1M,
    
    input wire tdma_enable,
    input wire use_ptp_clock,
    input wire [31:0] cycle_duration_us,
    input wire [15:0] guard_interval_us,
    input wire [3:0] num_slots,
    
    input wire slot_config_write,
    input wire [3:0] slot_write_index,
    input wire [15:0] slot_duration_us,
    input wire [3:0] slot_queue_id,
    input wire slot_tx_enable_cfg,
    input wire slot_rx_enable_cfg,
    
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
    output reg [31:0] cycle_counter
);

    reg [15:0] slot_duration [0:MAX_SLOTS-1];
    reg [3:0] slot_queue [0:MAX_SLOTS-1];
    reg slot_tx_en [0:MAX_SLOTS-1];
    reg slot_rx_en [0:MAX_SLOTS-1];
    
    integer i;
    always @(posedge clk) begin
        if (!rstn) begin
            for (i = 0; i < MAX_SLOTS; i = i + 1) begin
                slot_duration[i] <= 1000;
                slot_queue[i] <= 0;
                slot_tx_en[i] <= 0;
                slot_rx_en[i] <= 0;
            end
        end else if (slot_config_write && slot_write_index < MAX_SLOTS) begin
            slot_duration[slot_write_index] <= slot_duration_us;
            slot_queue[slot_write_index] <= slot_queue_id;
            slot_tx_en[slot_write_index] <= slot_tx_enable_cfg;
            slot_rx_en[slot_write_index] <= slot_rx_enable_cfg;
        end
    end
    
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
        end else begin
            slot_boundary <= 0;
            cycle_start <= 0;
            tdma_tx_trigger <= 0;
            
            case (tdma_state)
                TDMA_IDLE: begin
                    tdma_mode_active <= 0;
                    if (tdma_enable && num_slots > 0) begin
                        cycle_start_time <= time_reference;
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
                        slot_queue_idx <= slot_queue[0];
                        tdma_tx_allowed <= slot_tx_en[0];
                        
                        tdma_state <= TDMA_SLOT_ACTIVE;
                    end
                end
                
                TDMA_SLOT_ACTIVE: begin
                    if (time_reference >= (slot_end_time - guard_interval_us)) begin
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
                            slot_queue_idx <= slot_queue[slot_index + 1];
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
                    
                    cycle_start_time <= cycle_start_time + cycle_duration_us;
                    
                    tdma_state <= TDMA_WAIT_CYCLE_START;
                end
                
                default: begin
                    tdma_state <= TDMA_IDLE;
                end
            endcase
        end
    end

endmodule

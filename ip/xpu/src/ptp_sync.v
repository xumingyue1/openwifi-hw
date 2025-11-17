
`timescale 1 ns / 1 ps

module ptp_sync #
(
    parameter integer CLOCK_WIDTH = 64,
    parameter integer OFFSET_WIDTH = 32
)
(
    input wire clk,
    input wire rstn,
    
    input wire [(CLOCK_WIDTH-1):0] tsf_runtime_val,
    input wire tsf_pulse_1M,
    
    input wire ptp_sync_valid,
    input wire [(CLOCK_WIDTH-1):0] ptp_sync_timestamp,
    input wire ptp_follow_up_valid,
    input wire [(CLOCK_WIDTH-1):0] ptp_follow_up_timestamp,
    input wire ptp_delay_req_valid,
    input wire [(CLOCK_WIDTH-1):0] ptp_delay_req_timestamp,
    input wire ptp_delay_resp_valid,
    input wire [(CLOCK_WIDTH-1):0] ptp_delay_resp_timestamp,
    
    input wire [(CLOCK_WIDTH-1):0] rx_timestamp,
    input wire [(CLOCK_WIDTH-1):0] tx_timestamp,
    
    output reg [(CLOCK_WIDTH-1):0] ptp_clock,
    output reg signed [(OFFSET_WIDTH-1):0] clock_offset,
    output reg signed [(OFFSET_WIDTH-1):0] path_delay,
    output reg sync_valid,
    output reg sync_locked,
    
    input wire ptp_enable,
    input wire ptp_master_mode,
    input wire [7:0] sync_interval,  // Sync message interval in 2^n seconds
    
    output reg [31:0] sync_count,
    output reg [31:0] error_count
);

    localparam [2:0] PTP_IDLE = 3'b000,
                     PTP_WAIT_FOLLOW_UP = 3'b001,
                     PTP_WAIT_DELAY_RESP = 3'b010,
                     PTP_CALCULATE_OFFSET = 3'b011,
                     PTP_UPDATE_CLOCK = 3'b100;
    
    reg [2:0] ptp_state;
    
    reg [(CLOCK_WIDTH-1):0] t1_master_tx;      // Master TX timestamp (from Follow_Up)
    reg [(CLOCK_WIDTH-1):0] t2_slave_rx;       // Slave RX timestamp (captured locally)
    reg [(CLOCK_WIDTH-1):0] t3_slave_tx;       // Slave TX timestamp (captured locally)
    reg [(CLOCK_WIDTH-1):0] t4_master_rx;      // Master RX timestamp (from Delay_Resp)
    
    reg signed [(CLOCK_WIDTH-1):0] offset_from_master;
    reg signed [(CLOCK_WIDTH-1):0] mean_path_delay;
    
    reg signed [(OFFSET_WIDTH-1):0] clock_adjustment;
    reg clock_update_pending;
    
    reg [31:0] sync_interval_counter;
    reg sync_interval_expired;
    
    reg signed [(OFFSET_WIDTH-1):0] offset_history [0:7];
    reg [2:0] offset_history_idx;
    reg signed [(OFFSET_WIDTH+3-1):0] offset_sum;
    reg signed [(OFFSET_WIDTH-1):0] offset_filtered;
    
    integer i;
    
    always @(posedge clk) begin
        if (!rstn || !ptp_enable) begin
            sync_interval_counter <= 0;
            sync_interval_expired <= 0;
        end else begin
            if (tsf_pulse_1M) begin
                if (sync_interval_counter >= (1000000 << sync_interval)) begin
                    sync_interval_counter <= 0;
                    sync_interval_expired <= 1;
                end else begin
                    sync_interval_counter <= sync_interval_counter + 1;
                    sync_interval_expired <= 0;
                end
            end else begin
                sync_interval_expired <= 0;
            end
        end
    end
    
    always @(posedge clk) begin
        if (!rstn || !ptp_enable) begin
            ptp_state <= PTP_IDLE;
            t1_master_tx <= 0;
            t2_slave_rx <= 0;
            t3_slave_tx <= 0;
            t4_master_rx <= 0;
            offset_from_master <= 0;
            mean_path_delay <= 0;
            clock_adjustment <= 0;
            clock_update_pending <= 0;
            sync_count <= 0;
            error_count <= 0;
            sync_valid <= 0;
            sync_locked <= 0;
        end else begin
            case (ptp_state)
                PTP_IDLE: begin
                    if (ptp_sync_valid && !ptp_master_mode) begin
                        t2_slave_rx <= rx_timestamp;
                        ptp_state <= PTP_WAIT_FOLLOW_UP;
                    end
                end
                
                PTP_WAIT_FOLLOW_UP: begin
                    if (ptp_follow_up_valid) begin
                        t1_master_tx <= ptp_follow_up_timestamp;
                        ptp_state <= PTP_WAIT_DELAY_RESP;
                    end else if (sync_interval_expired) begin
                        ptp_state <= PTP_IDLE;
                        error_count <= error_count + 1;
                    end
                end
                
                PTP_WAIT_DELAY_RESP: begin
                    if (ptp_delay_req_valid) begin
                        t3_slave_tx <= tx_timestamp;
                    end
                    
                    if (ptp_delay_resp_valid) begin
                        t4_master_rx <= ptp_delay_resp_timestamp;
                        ptp_state <= PTP_CALCULATE_OFFSET;
                    end else if (sync_interval_expired) begin
                        ptp_state <= PTP_IDLE;
                        error_count <= error_count + 1;
                    end
                end
                
                PTP_CALCULATE_OFFSET: begin
                    
                    mean_path_delay <= (((t2_slave_rx - t1_master_tx) + (t4_master_rx - t3_slave_tx)) >>> 1);
                    offset_from_master <= (((t2_slave_rx - t1_master_tx) - (t4_master_rx - t3_slave_tx)) >>> 1);
                    
                    clock_update_pending <= 1;
                    ptp_state <= PTP_UPDATE_CLOCK;
                    sync_count <= sync_count + 1;
                end
                
                PTP_UPDATE_CLOCK: begin
                    if (clock_update_pending) begin
                        clock_adjustment <= offset_filtered;
                        clock_update_pending <= 0;
                        sync_valid <= 1;
                        
                        if (offset_filtered < 100 && offset_filtered > -100) begin
                            sync_locked <= 1;
                        end
                    end
                    ptp_state <= PTP_IDLE;
                end
                
                default: begin
                    ptp_state <= PTP_IDLE;
                end
            endcase
        end
    end
    
    always @(posedge clk) begin
        if (!rstn || !ptp_enable) begin
            offset_history_idx <= 0;
            offset_sum <= 0;
            offset_filtered <= 0;
            for (i = 0; i < 8; i = i + 1) begin
                offset_history[i] <= 0;
            end
        end else begin
            if (ptp_state == PTP_CALCULATE_OFFSET) begin
                offset_history[offset_history_idx] <= offset_from_master[OFFSET_WIDTH-1:0];
                offset_history_idx <= offset_history_idx + 1;
                
                offset_sum <= offset_history[0] + offset_history[1] + offset_history[2] + offset_history[3] +
                              offset_history[4] + offset_history[5] + offset_history[6] + offset_history[7];
                
                offset_filtered <= offset_sum >>> 3;  // Divide by 8
            end
        end
    end
    
    always @(posedge clk) begin
        if (!rstn || !ptp_enable) begin
            ptp_clock <= 0;
            clock_offset <= 0;
            path_delay <= 0;
        end else begin
            if (sync_valid) begin
                clock_offset <= clock_adjustment;
                path_delay <= mean_path_delay[OFFSET_WIDTH-1:0];
            end
            
            ptp_clock <= tsf_runtime_val + {{(CLOCK_WIDTH-OFFSET_WIDTH){clock_offset[OFFSET_WIDTH-1]}}, clock_offset};
        end
    end

endmodule

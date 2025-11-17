
`timescale 1 ns / 1 ps

module tx_control_hybrid #
(
    parameter integer CLOCK_WIDTH = 64
)
(
    input wire clk,
    input wire rstn,
    
    input wire csma_backoff_done,
    input wire csma_ch_idle,
    input wire csma_retrans_trigger,
    
    input wire tdma_mode_active,
    input wire tdma_tx_trigger,
    input wire tdma_tx_allowed,
    input wire [3:0] tdma_slot_queue_idx,
    input wire tdma_slot_boundary,
    
    input wire [3:0] tx_queue_idx,
    input wire tx_queue_empty,
    input wire tx_pkt_ready,
    
    output reg tx_start,
    input wire tx_started,
    input wire tx_done,
    
    input wire hybrid_mode_enable,
    input wire force_csma_mode,
    input wire force_tdma_mode,
    
    output reg [2:0] tx_mode,  // 0=IDLE, 1=CSMA, 2=TDMA, 3=HYBRID
    output reg [3:0] tx_state,
    output reg tx_in_progress,
    output reg waiting_for_slot,
    
    output reg [31:0] csma_tx_count,
    output reg [31:0] tdma_tx_count,
    output reg [31:0] tx_blocked_count
);

    localparam [2:0] MODE_IDLE = 3'b000,
                     MODE_CSMA = 3'b001,
                     MODE_TDMA = 3'b010,
                     MODE_HYBRID = 3'b011;
    
    localparam [3:0] TX_IDLE = 4'b0000,
                     TX_WAIT_CSMA_BACKOFF = 4'b0001,
                     TX_WAIT_TDMA_SLOT = 4'b0010,
                     TX_CHECK_QUEUE = 4'b0011,
                     TX_START_PHY = 4'b0100,
                     TX_WAIT_PHY_DONE = 4'b0101,
                     TX_COMPLETE = 4'b0110,
                     TX_RETRY = 4'b0111;
    
    reg [3:0] tx_state_reg;
    reg [3:0] tx_state_next;
    
    reg [2:0] current_mode;
    
    always @(*) begin
        if (force_csma_mode) begin
            current_mode = MODE_CSMA;
        end else if (force_tdma_mode) begin
            current_mode = MODE_TDMA;
        end else if (hybrid_mode_enable) begin
            current_mode = MODE_HYBRID;
        end else if (tdma_mode_active) begin
            current_mode = MODE_TDMA;
        end else begin
            current_mode = MODE_CSMA;
        end
    end
    
    wire queue_uses_tdma;
    assign queue_uses_tdma = (tx_queue_idx <= 1);
    
    wire csma_can_tx;
    wire tdma_can_tx;
    wire can_transmit;
    
    assign csma_can_tx = (csma_backoff_done && csma_ch_idle);
    assign tdma_can_tx = (tdma_tx_allowed && (tdma_slot_queue_idx == tx_queue_idx));
    
    always @(*) begin
        case (current_mode)
            MODE_CSMA: begin
                can_transmit = csma_can_tx;
            end
            MODE_TDMA: begin
                can_transmit = tdma_can_tx;
            end
            MODE_HYBRID: begin
                if (queue_uses_tdma) begin
                    can_transmit = tdma_can_tx;
                end else begin
                    can_transmit = csma_can_tx && !tdma_mode_active;
                end
            end
            default: begin
                can_transmit = 0;
            end
        endcase
    end
    
    always @(posedge clk) begin
        if (!rstn) begin
            tx_state_reg <= TX_IDLE;
        end else begin
            tx_state_reg <= tx_state_next;
        end
    end
    
    always @(*) begin
        tx_state_next = tx_state_reg;
        
        case (tx_state_reg)
            TX_IDLE: begin
                if (tx_pkt_ready && !tx_queue_empty) begin
                    tx_state_next = TX_CHECK_QUEUE;
                end
            end
            
            TX_CHECK_QUEUE: begin
                case (current_mode)
                    MODE_CSMA: begin
                        tx_state_next = TX_WAIT_CSMA_BACKOFF;
                    end
                    MODE_TDMA: begin
                        tx_state_next = TX_WAIT_TDMA_SLOT;
                    end
                    MODE_HYBRID: begin
                        if (queue_uses_tdma) begin
                            tx_state_next = TX_WAIT_TDMA_SLOT;
                        end else begin
                            tx_state_next = TX_WAIT_CSMA_BACKOFF;
                        end
                    end
                    default: begin
                        tx_state_next = TX_IDLE;
                    end
                endcase
            end
            
            TX_WAIT_CSMA_BACKOFF: begin
                if (can_transmit) begin
                    tx_state_next = TX_START_PHY;
                end else if (tx_queue_empty) begin
                    tx_state_next = TX_IDLE;
                end
            end
            
            TX_WAIT_TDMA_SLOT: begin
                if (can_transmit || tdma_tx_trigger) begin
                    tx_state_next = TX_START_PHY;
                end else if (!tdma_mode_active && current_mode == MODE_TDMA) begin
                    tx_state_next = TX_IDLE;
                end else if (tx_queue_empty) begin
                    tx_state_next = TX_IDLE;
                end
            end
            
            TX_START_PHY: begin
                if (tx_started) begin
                    tx_state_next = TX_WAIT_PHY_DONE;
                end
            end
            
            TX_WAIT_PHY_DONE: begin
                if (tx_done) begin
                    tx_state_next = TX_COMPLETE;
                end
            end
            
            TX_COMPLETE: begin
                if (csma_retrans_trigger) begin
                    tx_state_next = TX_RETRY;
                end else begin
                    tx_state_next = TX_IDLE;
                end
            end
            
            TX_RETRY: begin
                if (current_mode == MODE_CSMA || (current_mode == MODE_HYBRID && !queue_uses_tdma)) begin
                    tx_state_next = TX_WAIT_CSMA_BACKOFF;
                end else begin
                    tx_state_next = TX_WAIT_TDMA_SLOT;
                end
            end
            
            default: begin
                tx_state_next = TX_IDLE;
            end
        endcase
    end
    
    always @(posedge clk) begin
        if (!rstn) begin
            tx_start <= 0;
            tx_in_progress <= 0;
            waiting_for_slot <= 0;
            tx_mode <= MODE_IDLE;
            tx_state <= TX_IDLE;
            csma_tx_count <= 0;
            tdma_tx_count <= 0;
            tx_blocked_count <= 0;
        end else begin
            tx_state <= tx_state_reg;
            tx_mode <= current_mode;
            
            case (tx_state_reg)
                TX_IDLE: begin
                    tx_start <= 0;
                    tx_in_progress <= 0;
                    waiting_for_slot <= 0;
                end
                
                TX_CHECK_QUEUE: begin
                    tx_in_progress <= 1;
                end
                
                TX_WAIT_CSMA_BACKOFF: begin
                    waiting_for_slot <= 0;
                    if (!can_transmit && tx_pkt_ready) begin
                        tx_blocked_count <= tx_blocked_count + 1;
                    end
                end
                
                TX_WAIT_TDMA_SLOT: begin
                    waiting_for_slot <= 1;
                    if (!can_transmit && !tdma_tx_trigger && tx_pkt_ready) begin
                        tx_blocked_count <= tx_blocked_count + 1;
                    end
                end
                
                TX_START_PHY: begin
                    tx_start <= 1;
                    waiting_for_slot <= 0;
                    
                    if (current_mode == MODE_CSMA || (current_mode == MODE_HYBRID && !queue_uses_tdma)) begin
                        csma_tx_count <= csma_tx_count + 1;
                    end else begin
                        tdma_tx_count <= tdma_tx_count + 1;
                    end
                end
                
                TX_WAIT_PHY_DONE: begin
                    tx_start <= 0;
                end
                
                TX_COMPLETE: begin
                    tx_in_progress <= 0;
                end
                
                TX_RETRY: begin
                end
                
                default: begin
                    tx_start <= 0;
                end
            endcase
        end
    end

endmodule

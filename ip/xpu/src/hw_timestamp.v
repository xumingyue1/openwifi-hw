
`timescale 1 ns / 1 ps

module hw_timestamp #
(
    parameter integer TIMESTAMP_WIDTH = 64
)
(
    input wire clk,
    input wire rstn,
    
    input wire [(TIMESTAMP_WIDTH-1):0] tsf_runtime_val,
    input wire tsf_pulse_1M,
    
    input wire tx_start,
    input wire tx_done,
    input wire rx_start,
    input wire rx_done,
    input wire phy_tx_started,
    
    output reg [(TIMESTAMP_WIDTH-1):0] tx_timestamp,
    output reg [(TIMESTAMP_WIDTH-1):0] rx_timestamp,
    output reg tx_timestamp_valid,
    output reg rx_timestamp_valid,
    
    output reg [(TIMESTAMP_WIDTH-1):0] last_tx_timestamp,
    output reg [(TIMESTAMP_WIDTH-1):0] last_rx_timestamp,
    
    input wire timestamp_read_strobe,
    output reg [(TIMESTAMP_WIDTH-1):0] timestamp_readback
);

    reg [(TIMESTAMP_WIDTH-1):0] timestamp_counter;
    
    reg tx_start_reg;
    reg rx_start_reg;
    reg tx_done_reg;
    reg rx_done_reg;
    
    wire tx_start_edge;
    wire rx_start_edge;
    wire tx_done_edge;
    wire rx_done_edge;
    
    assign tx_start_edge = tx_start && !tx_start_reg;
    assign rx_start_edge = rx_start && !rx_start_reg;
    assign tx_done_edge = tx_done && !tx_done_reg;
    assign rx_done_edge = rx_done && !rx_done_reg;
    
    always @(posedge clk) begin
        if (!rstn) begin
            timestamp_counter <= 0;
        end else begin
            timestamp_counter <= tsf_runtime_val;
        end
    end
    
    always @(posedge clk) begin
        if (!rstn) begin
            tx_start_reg <= 0;
            rx_start_reg <= 0;
            tx_done_reg <= 0;
            rx_done_reg <= 0;
        end else begin
            tx_start_reg <= tx_start;
            rx_start_reg <= rx_start;
            tx_done_reg <= tx_done;
            rx_done_reg <= rx_done;
        end
    end
    
    always @(posedge clk) begin
        if (!rstn) begin
            tx_timestamp <= 0;
            tx_timestamp_valid <= 0;
            last_tx_timestamp <= 0;
        end else begin
            if (tx_start_edge || phy_tx_started) begin
                tx_timestamp <= timestamp_counter;
                tx_timestamp_valid <= 1;
                last_tx_timestamp <= timestamp_counter;
            end else if (tx_done_edge) begin
                tx_timestamp_valid <= 0;
            end
        end
    end
    
    always @(posedge clk) begin
        if (!rstn) begin
            rx_timestamp <= 0;
            rx_timestamp_valid <= 0;
            last_rx_timestamp <= 0;
        end else begin
            if (rx_start_edge) begin
                rx_timestamp <= timestamp_counter;
                rx_timestamp_valid <= 1;
                last_rx_timestamp <= timestamp_counter;
            end else if (rx_done_edge) begin
                rx_timestamp_valid <= 0;
            end
        end
    end
    
    always @(posedge clk) begin
        if (!rstn) begin
            timestamp_readback <= 0;
        end else begin
            if (timestamp_read_strobe) begin
                timestamp_readback <= timestamp_counter;
            end
        end
    end

endmodule

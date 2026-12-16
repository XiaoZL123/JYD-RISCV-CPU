`timescale 1ns / 1ps
// =============================================================================
// Pure Standard SystemVerilog UART Transmitter (8N1, valid/ready handshake)
// Reusable across AX7020 PL verification and Stage 3 SoC console.
// =============================================================================

module uart_tx #(
    parameter int unsigned CLK_FREQ_HZ = 50_000_000,
    parameter int unsigned BAUD_RATE   = 115_200
) (
    input  logic       clk,
    input  logic       rst,
    input  logic       tx_valid,
    output logic       tx_ready,
    input  logic [7:0] tx_data,
    output logic       tx_pin
);

    localparam int unsigned DIVIDER = (CLK_FREQ_HZ + (BAUD_RATE / 2)) / BAUD_RATE;
    localparam int unsigned CNT_W   = $clog2(DIVIDER);

    logic             busy;
    logic [CNT_W-1:0] baud_cnt;
    logic [3:0]       bit_idx;
    logic [9:0]       shift_reg; // {stop(1), data[7:0], start(0)}

    assign tx_ready = !busy;
    assign tx_pin   = busy ? shift_reg[0] : 1'b1;

    always_ff @(posedge clk) begin
        if (rst) begin
            busy      <= 1'b0;
            baud_cnt  <= '0;
            bit_idx   <= 4'd0;
            shift_reg <= 10'h3FF;
        end else if (!busy) begin
            if (tx_valid) begin
                busy      <= 1'b1;
                baud_cnt  <= '0;
                bit_idx   <= 4'd0;
                shift_reg <= {1'b1, tx_data, 1'b0};
            end
        end else begin
            if (baud_cnt == CNT_W'(DIVIDER - 1)) begin
                baud_cnt <= '0;
                if (bit_idx == 4'd9) begin
                    busy <= 1'b0;
                end else begin
                    bit_idx   <= bit_idx + 4'd1;
                    shift_reg <= {1'b1, shift_reg[9:1]};
                end
            end else begin
                baud_cnt <= baud_cnt + CNT_W'(1);
            end
        end
    end

endmodule

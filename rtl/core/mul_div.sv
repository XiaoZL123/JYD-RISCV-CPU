`timescale 1ns / 1ps
// =============================================================================
// RV32M Hardware Radix-4 Divider Unit (>225 MHz Timing Closed)
//   (Multiply moved to dedicated zero-stall 3-stage DSP48E1 mul_pipe.sv!)
//   - S_IDLE      : pure operand capture (zero combo overhead after EX forward mux)
//   - S_DIV_PREP1 : edge-case check (div-by-0, INT_MIN/-1) + register |a|, |b|
//   - S_DIV_PREP2 : |a|<|b| early-out + unconditionally compute d1/d2/d3
//   - S_DIV_RUN   : 16x Radix-4 restoring step (2 bits/cycle)
//   - S_DIV_FIX   : sign restoration -> result_r
// =============================================================================

module mul_div
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    input  logic        req_valid,
    input  logic        mem_ready,
    input  muldiv_op_e  op,
    input  logic [31:0] op_a,
    input  logic [31:0] op_b,

    output logic        busy,
    output logic [31:0] result
);

    typedef enum logic [2:0] {
        S_IDLE      = 3'd0,
        S_DIV_PREP1 = 3'd1,
        S_DIV_PREP2 = 3'd2,
        S_DIV_RUN   = 3'd3,
        S_DIV_FIX   = 3'd4,
        S_DONE      = 3'd5
    } state_e;

    state_e      state;
    logic [31:0] result_r;

    // Radix-4 Divider Registers
    logic [31:0] div_a_r, div_b_r;
    logic [31:0] div_abs_a_r, div_abs_b_r;
    logic        div_signed_r, div_is_rem_r, div_neg_q_r, div_neg_r_r;
    logic [31:0] div_quot_r, div_rem_r;
    logic [33:0] div_d1_r, div_d2_r, div_d3_r;
    logic [3:0]  div_cnt_r;

    logic div_req_signed, div_req_rem;
    assign div_req_signed = (op == MD_DIV) || (op == MD_REM);
    assign div_req_rem    = (op == MD_REM) || (op == MD_REMU);

    // Magnitude conversion in S_DIV_PREP1
    logic [31:0] abs_a, abs_b;
    assign abs_a = (div_signed_r && div_a_r[31]) ? (~div_a_r + 32'd1) : div_a_r;
    assign abs_b = (div_signed_r && div_b_r[31]) ? (~div_b_r + 32'd1) : div_b_r;

    // Parallel 3-way Radix-4 subtraction in S_DIV_RUN
    logic [33:0] div_trial;
    logic [34:0] div_diff1, div_diff2, div_diff3;
    logic [31:0] div_next_rem;
    logic [1:0]  div_q_bits;

    always_comb begin
        div_trial = {div_rem_r, div_quot_r[31:30]};
        div_diff1 = {1'b0, div_trial} - {1'b0, div_d1_r};
        div_diff2 = {1'b0, div_trial} - {1'b0, div_d2_r};
        div_diff3 = {1'b0, div_trial} - {1'b0, div_d3_r};

        if (!div_diff3[34]) begin
            div_next_rem = div_diff3[31:0];
            div_q_bits   = 2'b11;
        end else if (!div_diff2[34]) begin
            div_next_rem = div_diff2[31:0];
            div_q_bits   = 2'b10;
        end else if (!div_diff1[34]) begin
            div_next_rem = div_diff1[31:0];
            div_q_bits   = 2'b01;
        end else begin
            div_next_rem = div_trial[31:0];
            div_q_bits   = 2'b00;
        end
    end

    // Sign restoration for S_DIV_FIX
    logic [31:0] div_final_q, div_final_r;
    assign div_final_q = div_neg_q_r ? (~div_quot_r + 32'd1) : div_quot_r;
    assign div_final_r = div_neg_r_r ? (~div_rem_r  + 32'd1) : div_rem_r;

    assign busy   = req_valid && (state != S_DONE);
    assign result = result_r;

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
        end else begin
            unique case (state)
                S_IDLE: begin
                    if (req_valid && mem_ready) begin
                        div_a_r      <= op_a;
                        div_b_r      <= op_b;
                        div_signed_r <= div_req_signed;
                        div_is_rem_r <= div_req_rem;
                        div_neg_q_r  <= div_req_signed && (op_a[31] ^ op_b[31]);
                        div_neg_r_r  <= div_req_signed && op_a[31];
                        state        <= S_DIV_PREP1;
                    end
                end

                S_DIV_PREP1: begin
                    div_abs_a_r <= abs_a;
                    div_abs_b_r <= abs_b;
                    if (div_b_r == 32'd0) begin
                        result_r <= div_is_rem_r ? div_a_r : 32'hFFFF_FFFF;
                        state    <= S_DONE;
                    end else if (div_signed_r && (div_a_r == 32'h8000_0000) && (div_b_r == 32'hFFFF_FFFF)) begin
                        result_r <= div_is_rem_r ? 32'd0 : 32'h8000_0000;
                        state    <= S_DONE;
                    end else begin
                        state <= S_DIV_PREP2;
                    end
                end

                S_DIV_PREP2: begin
                    div_quot_r <= div_abs_a_r;
                    div_rem_r  <= 32'd0;
                    div_d1_r   <= {2'b00, div_abs_b_r};
                    div_d2_r   <= {1'b0, div_abs_b_r, 1'b0};
                    div_d3_r   <= {2'b00, div_abs_b_r} + {1'b0, div_abs_b_r, 1'b0};
                    div_cnt_r  <= 4'd15;
                    if (div_abs_a_r < div_abs_b_r) begin
                        result_r <= div_is_rem_r ? div_a_r : 32'd0;
                        state    <= S_DONE;
                    end else begin
                        state <= S_DIV_RUN;
                    end
                end

                S_DIV_RUN: begin
                    div_rem_r  <= div_next_rem;
                    div_quot_r <= {div_quot_r[29:0], div_q_bits};
                    if (div_cnt_r == 4'd0) begin
                        state <= S_DIV_FIX;
                    end else begin
                        div_cnt_r <= div_cnt_r - 4'd1;
                    end
                end

                S_DIV_FIX: begin
                    result_r <= div_is_rem_r ? div_final_r : div_final_q;
                    state    <= S_DONE;
                end

                S_DONE: begin
                    if (mem_ready) begin
                        state <= S_IDLE;
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule

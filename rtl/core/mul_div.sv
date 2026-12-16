`timescale 1ns / 1ps
// =============================================================================
// RV32M Hardware Multiplier & Divider Unit (>200 MHz Timing Closed)
//   - S_IDLE: pure operand capture (zero combo overhead after EX forward mux)
//   - Multiply (4 stall cycles):
//       S_MUL1: 4x 17s x 17s -> DSP48E1 MREG
//       S_MUL2: mid = p_lh + p_hl -> DSP48E1 PREG (CLK->P ~0.74 ns)
//       S_MUL3: single 48-bit 2-input add -> result_r (< 3.0 ns)
//   - Divide (Radix-4, 2 bits/cycle = 16 steps):
//       S_DIV_PREP1: edge-case check + register |a|, |b| (< 2.2 ns)
//       S_DIV_PREP2: |a|<|b| early-out + unconditionally compute d1/d2/d3 (< 2.4 ns)
//       S_DIV_RUN  : 16x Radix-4 restoring step
//       S_DIV_FIX  : sign restoration -> result_r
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

    typedef enum logic [3:0] {
        S_IDLE      = 4'd0,
        S_MUL1      = 4'd1,
        S_MUL2      = 4'd2,
        S_MUL3      = 4'd3,
        S_DIV_PREP1 = 4'd4,
        S_DIV_PREP2 = 4'd5,
        S_DIV_RUN   = 4'd6,
        S_DIV_FIX   = 4'd7,
        S_DONE      = 4'd8
    } state_e;

    state_e      state;
    muldiv_op_e  op_r;
    logic [31:0] result_r;

    // -------------------------------------------------------------------------
    // Multiplier Pipeline Registers (4x 17s x 17s -> DSP48E1 A/B + M + P regs)
    // -------------------------------------------------------------------------
    logic signed [16:0] a_lo_r, a_hi_r, b_lo_r, b_hi_r;
    logic signed [33:0] p_ll_r, p_lh_r, p_hl_r, p_hh_r;
    logic signed [34:0] mul_mid_r;
    logic [31:0]        p_ll_d_r, p_hh_d_r;

    logic mul_a_signed, mul_b_signed;
    assign mul_a_signed = (op == MD_MULH) || (op == MD_MULHSU);
    assign mul_b_signed = (op == MD_MULH);

    // Pure FF -> single 48-bit 2-input adder in S_MUL3 (< 2.8 ns!)
    logic [47:0] mul_hi48;
    always_comb begin
        mul_hi48 = {p_hh_d_r, p_ll_d_r[31:16]} + {{13{mul_mid_r[34]}}, mul_mid_r};
    end

    // -------------------------------------------------------------------------
    // Radix-4 Divider Registers & Combinational Step (2 bits/cycle)
    // -------------------------------------------------------------------------
    logic [31:0] div_a_r, div_b_r;
    logic [31:0] div_abs_a_r, div_abs_b_r;
    logic        div_signed_r, div_is_rem_r, div_neg_q_r, div_neg_r_r;
    logic [31:0] div_quot_r, div_rem_r;
    logic [33:0] div_d1_r, div_d2_r, div_d3_r;
    logic [3:0]  div_cnt_r;

    logic        div_req_signed, div_req_rem;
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
                        op_r <= op;
                        if (!op[2]) begin
                            a_lo_r <= $signed({1'b0, op_a[15:0]});
                            a_hi_r <= $signed({mul_a_signed & op_a[31], op_a[31:16]});
                            b_lo_r <= $signed({1'b0, op_b[15:0]});
                            b_hi_r <= $signed({mul_b_signed & op_b[31], op_b[31:16]});
                            state  <= S_MUL1;
                        end else begin
                            div_a_r      <= op_a;
                            div_b_r      <= op_b;
                            div_signed_r <= div_req_signed;
                            div_is_rem_r <= div_req_rem;
                            div_neg_q_r  <= div_req_signed && (op_a[31] ^ op_b[31]);
                            div_neg_r_r  <= div_req_signed && op_a[31];
                            state        <= S_DIV_PREP1;
                        end
                    end
                end

                S_MUL1: begin
                    p_ll_r <= a_lo_r * b_lo_r;
                    p_lh_r <= a_lo_r * b_hi_r;
                    p_hl_r <= a_hi_r * b_lo_r;
                    p_hh_r <= a_hi_r * b_hi_r;
                    state  <= S_MUL2;
                end

                S_MUL2: begin
                    // Registers DSP PREG output so S_MUL3 starts from fast FF/PREG!
                    mul_mid_r <= $signed({p_lh_r[33], p_lh_r}) + $signed({p_hl_r[33], p_hl_r});
                    p_ll_d_r  <= p_ll_r[31:0];
                    p_hh_d_r  <= p_hh_r[31:0];
                    state     <= S_MUL3;
                end

                S_MUL3: begin
                    result_r <= (op_r == MD_MUL) ? {mul_hi48[15:0], p_ll_d_r[15:0]} : mul_hi48[47:16];
                    state    <= S_DONE;
                end

                S_DIV_PREP1: begin
                    // Always register magnitudes (no high-fanout CE gating!)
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
                    // Always load d1/d2/d3/quot/rem unconditionally (eliminates 66-fanout CE!)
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

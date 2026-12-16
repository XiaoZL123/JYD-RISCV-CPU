`timescale 1ns / 1ps
// =============================================================================
// RV32M Hardware Multiplier & Divider Unit (Pure Standard SystemVerilog)
//
// Microarchitecture (High-Frequency >200 MHz FPGA Oriented):
//   - Multiply (MUL/MULH/MULHSU/MULHU):
//       3-cycle stall (4 cycles total in EX), decomposed into four independent
//       17s x 17s partial products -> 4x Xilinx DSP48E1 with A/B & M/P regs
//       (zero DSP cascade, >250 MHz friendly).
//   - Divide / Remainder (DIV/DIVU/REM/REMU):
//       Radix-4 restoring divider (2 bits/cycle = 16 iterations), plus 1-cycle
//       fast-path for div-by-0, -2^31/-1 signed overflow, and |a| < |b|.
//       100% compliant with RISC-V Unprivileged ISA v2.2/20191213 M-extension.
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
        S_IDLE     = 3'd0,
        S_MUL1     = 3'd1,
        S_MUL2     = 3'd2,
        S_DIV_PREP = 3'd3,
        S_DIV_RUN  = 3'd4,
        S_DIV_FIX  = 3'd5,
        S_DONE     = 3'd6
    } state_e;

    state_e      state;
    muldiv_op_e  op_r;
    logic [31:0] result_r;

    // -------------------------------------------------------------------------
    // Multiplier Pipeline Registers (4x 17-bit signed x 17-bit signed -> DSP48E1)
    // -------------------------------------------------------------------------
    logic signed [16:0] a_lo_r, a_hi_r, b_lo_r, b_hi_r;
    logic signed [33:0] p_ll_r, p_lh_r, p_hl_r, p_hh_r;

    logic mul_a_signed, mul_b_signed;
    assign mul_a_signed = (op == MD_MULH) || (op == MD_MULHSU);
    assign mul_b_signed = (op == MD_MULH);

    // Partial product recombination (pure combinational from registered DSP outputs)
    logic signed [34:0] mul_mid;
    logic [63:0]        mul_term_ll, mul_term_mid, mul_term_hh, mul_full_prod;

    always_comb begin
        mul_mid       = $signed({p_lh_r[33], p_lh_r}) + $signed({p_hl_r[33], p_hl_r});
        mul_term_ll   = {{30{p_ll_r[33]}}, p_ll_r};
        mul_term_mid  = {{13{mul_mid[34]}}, mul_mid, 16'd0};
        mul_term_hh   = {p_hh_r[31:0], 32'd0};
        mul_full_prod = mul_term_ll + mul_term_mid + mul_term_hh;
    end

    // -------------------------------------------------------------------------
    // Radix-4 Divider Registers & Combinational Step (2 bits/cycle)
    // -------------------------------------------------------------------------
    logic [31:0] div_a_r, div_b_r;
    logic        div_signed_r, div_is_rem_r, div_neg_q_r, div_neg_r_r;
    logic [31:0] div_quot_r, div_rem_r;
    logic [33:0] div_d1_r, div_d2_r, div_d3_r;
    logic [3:0]  div_cnt_r;

    logic        div_req_signed, div_req_rem;
    assign div_req_signed = (op == MD_DIV) || (op == MD_REM);
    assign div_req_rem    = (op == MD_REM) || (op == MD_REMU);

    // Magnitude conversion for S_DIV_PREP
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

    // -------------------------------------------------------------------------
    // Outputs (Pure registered state check -> 0 combinational loop, 1 LUT delay)
    // -------------------------------------------------------------------------
    assign busy   = req_valid && (state != S_DONE);
    assign result = result_r;

    // -------------------------------------------------------------------------
    // Main Sequential FSM (Sync reset ONLY on FSM control state!)
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
        end else begin
            unique case (state)
                S_IDLE: begin
                    if (req_valid && mem_ready) begin
                        op_r <= op;
                        if (!op[2]) begin
                            // Multiply path: latch 17-bit signed inputs for DSP48E1
                            a_lo_r <= $signed({1'b0, op_a[15:0]});
                            a_hi_r <= $signed({mul_a_signed & op_a[31], op_a[31:16]});
                            b_lo_r <= $signed({1'b0, op_b[15:0]});
                            b_hi_r <= $signed({mul_b_signed & op_b[31], op_b[31:16]});
                            state  <= S_MUL1;
                        end else begin
                            // Divide / Remainder path: check RISC-V mandatory edge cases
                            if (op_b == 32'd0) begin
                                result_r <= div_req_rem ? op_a : 32'hFFFF_FFFF;
                                state    <= S_DONE;
                            end else if (div_req_signed && (op_a == 32'h8000_0000) && (op_b == 32'hFFFF_FFFF)) begin
                                result_r <= div_req_rem ? 32'd0 : 32'h8000_0000;
                                state    <= S_DONE;
                            end else begin
                                div_a_r      <= op_a;
                                div_b_r      <= op_b;
                                div_signed_r <= div_req_signed;
                                div_is_rem_r <= div_req_rem;
                                div_neg_q_r  <= div_req_signed && (op_a[31] ^ op_b[31]);
                                div_neg_r_r  <= div_req_signed && op_a[31];
                                state        <= S_DIV_PREP;
                            end
                        end
                    end
                end

                S_MUL1: begin
                    // 4 independent 17s x 17s multiplies -> 4x DSP48E1 with PREG
                    p_ll_r <= a_lo_r * b_lo_r;
                    p_lh_r <= a_lo_r * b_hi_r;
                    p_hl_r <= a_hi_r * b_lo_r;
                    p_hh_r <= a_hi_r * b_hi_r;
                    state  <= S_MUL2;
                end

                S_MUL2: begin
                    result_r <= (op_r == MD_MUL) ? mul_full_prod[31:0] : mul_full_prod[63:32];
                    state    <= S_DONE;
                end

                S_DIV_PREP: begin
                    if (abs_a < abs_b) begin
                        // Fast early-out: quotient = 0, remainder = dividend
                        result_r <= div_is_rem_r ? div_a_r : 32'd0;
                        state    <= S_DONE;
                    end else begin
                        div_quot_r <= abs_a;
                        div_rem_r  <= 32'd0;
                        div_d1_r   <= {2'b00, abs_b};
                        div_d2_r   <= {1'b0, abs_b, 1'b0};
                        div_d3_r   <= {2'b00, abs_b} + {1'b0, abs_b, 1'b0};
                        div_cnt_r  <= 4'd15;
                        state      <= S_DIV_RUN;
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

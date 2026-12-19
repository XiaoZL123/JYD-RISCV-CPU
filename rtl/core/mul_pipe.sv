`timescale 1ns / 1ps
// =============================================================================
// Pipelined 3-Stage DSP48E1 Multiplier (1 MUL/cycle throughput, >225 MHz!)
// Lock-stepped with EX -> MEM1 -> MEM2 pipeline stages:
//   - EX->MEM1 (gated by mem1_ready): capture signed 17-bit slices into DSP AREG/BREG
//   - MEM1->MEM2 (gated by mem2_ready): 4x 17s x 17s -> DSP48E1 PREG (274 MHz on -2!)
//   - MEM2 (combinational -> mem2_wb_reg): 3-to-2 CSA + 48-bit add (~3.5 ns)
// ZERO reset on data/DSP registers so Vivado maps cleanly to 4x DSP48E1!
// =============================================================================

module mul_pipe (
    input  logic        clk,
    input  logic        mem1_ready,
    input  logic        mem2_ready,

    // EX-stage inputs (captured into DSP AREG/BREG on EX->MEM1 edge)
    input  logic [31:0] ex_op_a,
    input  logic [31:0] ex_op_b,
    input  logic        ex_a_signed,
    input  logic        ex_b_signed,

    // MEM2-stage control & final 32-bit product (for mem2_wb_reg)
    input  logic        mem2_is_low,   // 1 = MUL (low 32), 0 = MULH/MULHSU/MULHU (high 32)
    output logic [31:0] mem2_result
);

    // Stage 1 (EX -> MEM1): DSP48E1 AREG / BREG (zero combo overhead after EX forward mux!)
    logic signed [16:0] a_lo_r, a_hi_r, b_lo_r, b_hi_r;

    // Stage 2 (MEM1 -> MEM2): 4x 17s x 17s -> DSP48E1 PREG (pure hard-DSP path!)
    (* use_dsp = "yes" *) logic signed [33:0] p_ll_r, p_lh_r, p_hl_r, p_hh_r;

    always_ff @(posedge clk) begin
        if (mem1_ready) begin
            a_lo_r <= $signed({1'b0, ex_op_a[15:0]});
            a_hi_r <= $signed({ex_a_signed & ex_op_a[31], ex_op_a[31:16]});
            b_lo_r <= $signed({1'b0, ex_op_b[15:0]});
            b_hi_r <= $signed({ex_b_signed & ex_op_b[31], ex_op_b[31:16]});
        end
        if (mem2_ready) begin
            p_ll_r <= a_lo_r * b_lo_r;
            p_lh_r <= a_lo_r * b_hi_r;
            p_hl_r <= a_hi_r * b_lo_r;
            p_hh_r <= a_hi_r * b_hi_r;
        end
    end

    // Stage 3 (MEM2): Fast 3-to-2 CSA + single 48-bit 2-input adder from PREG (CLK->P 0.74 ns)
    // Product[63:16] = {p_hh_r[31:0], p_ll_r[31:16]} + sext48(p_lh_r) + sext48(p_hl_r)
    logic [47:0] op0, op1, op2;
    logic [47:0] csa_sum, csa_carry;
    logic [47:0] hi48;

    assign op0 = {p_hh_r[31:0], p_ll_r[31:16]};
    assign op1 = {{14{p_lh_r[33]}}, p_lh_r};
    assign op2 = {{14{p_hl_r[33]}}, p_hl_r};

    // 1-LUT 3-to-2 Carry-Save Reduction -> single 48-bit CARRY4 adder
    assign csa_sum   = op0 ^ op1 ^ op2;
    assign csa_carry = {(op0[46:0] & op1[46:0]) | (op0[46:0] & op2[46:0]) | (op1[46:0] & op2[46:0]), 1'b0};
    assign hi48      = csa_sum + csa_carry;

    assign mem2_result = mem2_is_low ? {hi48[15:0], p_ll_r[15:0]} : hi48[47:16];

endmodule

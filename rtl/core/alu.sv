`timescale 1ns / 1ps
// =============================================================================
// RV32I High-Frequency 32-bit ALU (>220 MHz Target)
//   - Unified ADD/SUB carry chain (1-bit FF alu_sub)
//   - Two ultra-fast 2-Stage 8x4 Barrel Shifters (shamt[4:2] in LUT6+F7MUX ->
//     shamt[1:0] in LUT6 -> cuts 1 full inter-SLICE routing hop vs 4x4x2!)
//   - SINGLE unified 33-bit signed/unsigned comparator shared by SLT & Branches
// =============================================================================

module alu
    import jyd_pkg::*;
(
    input  alu_op_e     op,
    input  logic        alu_sub,
    input  logic        alu_is_sra,
    input  logic        is_cmp_signed,
    input  logic [31:0] a,
    input  logic [31:0] b,

    output logic [31:0] add_sub_res,
    output logic [31:0] sll_res,
    output logic [31:0] srla_res,
    output logic [31:0] logic_res,
    output logic        slt_bit,

    input  logic [2:0]  branch_f3,
    output logic        branch_taken
);

    // -------------------------------------------------------------------------
    // 1. Unified 32-bit Adder / Subtractor (reused directly for JALR when alu_sub=0)
    // -------------------------------------------------------------------------
    logic [31:0] b_eff;
    assign b_eff       = alu_sub ? ~b : b;
    assign add_sub_res = a + b_eff + {31'd0, alu_sub};

    // -------------------------------------------------------------------------
    // 2. Two 2-Stage 8x4 Barrel Shifters (cuts 1 full LUT + routing hop -> 220MHz+!)
    //    Stage 1: shamt[4:2] -> 0/4/8/12/16/20/24/28 (1 SLICE LUT6+F7MUX)
    //    Stage 2: shamt[1:0] -> 0/1/2/3              (1 LUT6)
    // -------------------------------------------------------------------------
    logic [4:0]  shamt;
    logic [31:0] sll_s1, sr_s1;
    logic        sh_fill;

    assign shamt   = b[4:0];
    assign sh_fill = alu_is_sra && a[31];

    always_comb begin
        unique case (shamt[4:2])
            3'd0: sll_s1 = a;
            3'd1: sll_s1 = {a[27:0],  4'd0};
            3'd2: sll_s1 = {a[23:0],  8'd0};
            3'd3: sll_s1 = {a[19:0], 12'd0};
            3'd4: sll_s1 = {a[15:0], 16'd0};
            3'd5: sll_s1 = {a[11:0], 20'd0};
            3'd6: sll_s1 = {a[7:0],  24'd0};
            3'd7: sll_s1 = {a[3:0],  28'd0};
        endcase
        unique case (shamt[1:0])
            2'd0: sll_res = sll_s1;
            2'd1: sll_res = {sll_s1[30:0], 1'd0};
            2'd2: sll_res = {sll_s1[29:0], 2'd0};
            2'd3: sll_res = {sll_s1[28:0], 3'd0};
        endcase
    end

    always_comb begin
        unique case (shamt[4:2])
            3'd0: sr_s1 = a;
            3'd1: sr_s1 = {{4{sh_fill}},  a[31:4]};
            3'd2: sr_s1 = {{8{sh_fill}},  a[31:8]};
            3'd3: sr_s1 = {{12{sh_fill}}, a[31:12]};
            3'd4: sr_s1 = {{16{sh_fill}}, a[31:16]};
            3'd5: sr_s1 = {{20{sh_fill}}, a[31:20]};
            3'd6: sr_s1 = {{24{sh_fill}}, a[31:24]};
            3'd7: sr_s1 = {{28{sh_fill}}, a[31:28]};
        endcase
        unique case (shamt[1:0])
            2'd0: srla_res = sr_s1;
            2'd1: srla_res = {{1{sh_fill}}, sr_s1[31:1]};
            2'd2: srla_res = {{2{sh_fill}}, sr_s1[31:2]};
            2'd3: srla_res = {{3{sh_fill}}, sr_s1[31:3]};
        endcase
    end

    // -------------------------------------------------------------------------
    // 3. Fast Bitwise Logic + PASS_B (1 LUT)
    // -------------------------------------------------------------------------
    always_comb begin
        unique case (op)
            ALU_XOR:    logic_res = a ^ b;
            ALU_OR:     logic_res = a | b;
            ALU_AND:    logic_res = a & b;
            ALU_PASS_B: logic_res = b;
            default:    logic_res = 32'd0;
        endcase
    end

    // -------------------------------------------------------------------------
    // 4. Unified 33-bit Signed/Unsigned Comparator (Shared by SLT/SLTU & Branches!)
    // -------------------------------------------------------------------------
    logic signed [32:0] cmp_a, cmp_b;
    logic               cmp_lt, eq_ab;

    assign cmp_a   = $signed({is_cmp_signed & a[31], a});
    assign cmp_b   = $signed({is_cmp_signed & b[31], b});
    assign cmp_lt  = (cmp_a < cmp_b);
    assign eq_ab   = (a == b);

    assign slt_bit      = cmp_lt;
    assign branch_taken = (branch_f3[2] ? cmp_lt : eq_ab) ^ branch_f3[0];

endmodule

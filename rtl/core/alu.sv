`timescale 1ns / 1ps
// =============================================================================
// RV32I High-Frequency 32-bit ALU (>200 MHz Timing Closed)
//   - Unified ADD/SUB carry chain (1-bit FF alu_sub)
//   - Two clean 3-level Radix-4x4x2 shifters (SLL & SRL/SRA, zero bitrev LUTs!)
//   - Unified 33-bit signed/unsigned comparator for fast 1-LUT SLT bit-0 path
// =============================================================================

module alu
    import jyd_pkg::*;
(
    input  alu_op_e     op,
    input  logic        alu_sub,
    input  logic        alu_is_sra,
    input  logic        is_slt_signed,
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
    // 2. Two 3-Level Balanced Shifters (zero input/output bitrev LUT overhead!)
    //    Stage 1: shamt[4:3] (0/8/16/24)
    //    Stage 2: shamt[2:1] (0/2/4/6)
    //    Stage 3: shamt[0]   (0/1)
    // -------------------------------------------------------------------------
    logic [4:0]  shamt;
    logic [31:0] sll_s1, sll_s2;
    logic [31:0] sr_s1,  sr_s2;
    logic        sh_fill;

    assign shamt   = b[4:0];
    assign sh_fill = alu_is_sra && a[31];

    always_comb begin
        unique case (shamt[4:3])
            2'b00: sll_s1 = a;
            2'b01: sll_s1 = {a[23:0], 8'd0};
            2'b10: sll_s1 = {a[15:0], 16'd0};
            2'b11: sll_s1 = {a[7:0],  24'd0};
        endcase
        unique case (shamt[2:1])
            2'b00: sll_s2 = sll_s1;
            2'b01: sll_s2 = {sll_s1[29:0], 2'd0};
            2'b10: sll_s2 = {sll_s1[27:0], 4'd0};
            2'b11: sll_s2 = {sll_s1[25:0], 6'd0};
        endcase
    end
    assign sll_res = shamt[0] ? {sll_s2[30:0], 1'b0} : sll_s2;

    always_comb begin
        unique case (shamt[4:3])
            2'b00: sr_s1 = a;
            2'b01: sr_s1 = {{8{sh_fill}},  a[31:8]};
            2'b10: sr_s1 = {{16{sh_fill}}, a[31:16]};
            2'b11: sr_s1 = {{24{sh_fill}}, a[31:24]};
        endcase
        unique case (shamt[2:1])
            2'b00: sr_s2 = sr_s1;
            2'b01: sr_s2 = {{2{sh_fill}}, sr_s1[31:2]};
            2'b10: sr_s2 = {{4{sh_fill}}, sr_s1[31:4]};
            2'b11: sr_s2 = {{6{sh_fill}}, sr_s1[31:6]};
        endcase
    end
    assign srla_res = shamt[0] ? {sh_fill, sr_s2[31:1]} : sr_s2;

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
    // 4. Unified 33-bit Signed/Unsigned Comparator for SLT/SLTU + Branch Compare
    // -------------------------------------------------------------------------
    logic signed [32:0] cmp_a_slt, cmp_b_slt;
    assign cmp_a_slt = $signed({is_slt_signed & a[31], a});
    assign cmp_b_slt = $signed({is_slt_signed & b[31], b});
    assign slt_bit   = (cmp_a_slt < cmp_b_slt);

    logic eq_ab, lt_signed, lt_unsigned;
    assign eq_ab       = (a == b);
    assign lt_signed   = ($signed(a) < $signed(b));
    assign lt_unsigned = (a < b);

    always_comb begin
        unique case (branch_f3)
            3'b000:  branch_taken = eq_ab;
            3'b001:  branch_taken = !eq_ab;
            3'b100:  branch_taken = lt_signed;
            3'b101:  branch_taken = !lt_signed;
            3'b110:  branch_taken = lt_unsigned;
            3'b111:  branch_taken = !lt_unsigned;
            default: branch_taken = 1'b0;
        endcase
    end

endmodule

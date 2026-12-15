`timescale 1ns / 1ps
// =============================================================================
// RV32I 32-bit ALU + Branch Comparator
// =============================================================================

module alu
    import jyd_pkg::*;
(
    input  alu_op_e     op,
    input  logic [31:0] a,
    input  logic [31:0] b,
    output logic [31:0] result,

    input  logic [2:0]  branch_f3,
    output logic        branch_taken
);

    logic [4:0] shamt;
    assign shamt = b[4:0];

    always_comb begin
        unique case (op)
            ALU_ADD:    result = a + b;
            ALU_SUB:    result = a - b;
            ALU_SLL:    result = a << shamt;
            ALU_SLT:    result = {31'd0, ($signed(a) < $signed(b))};
            ALU_SLTU:   result = {31'd0, (a < b)};
            ALU_XOR:    result = a ^ b;
            ALU_SRL:    result = a >> shamt;
            ALU_SRA:    result = $signed(a) >>> shamt;
            ALU_OR:     result = a | b;
            ALU_AND:    result = a & b;
            ALU_PASS_B: result = b;
            default:    result = 32'd0;
        endcase
    end

    always_comb begin
        unique case (branch_f3)
            3'b000:  branch_taken = (a == b);                   // BEQ
            3'b001:  branch_taken = (a != b);                   // BNE
            3'b100:  branch_taken = ($signed(a) < $signed(b));  // BLT
            3'b101:  branch_taken = ($signed(a) >= $signed(b)); // BGE
            3'b110:  branch_taken = (a < b);                    // BLTU
            3'b111:  branch_taken = (a >= b);                   // BGEU
            default: branch_taken = 1'b0;
        endcase
    end

endmodule

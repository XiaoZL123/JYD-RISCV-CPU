`timescale 1ns / 1ps
// =============================================================================
// JYD-RISCV-CPU Shared Package (Pure Standard SystemVerilog)
// =============================================================================

package jyd_pkg;

    localparam logic [31:0] RESET_PC = 32'h8000_0000;
    localparam logic [31:0] INST_NOP = 32'h0000_0013; // addi x0, x0, 0

    // RV32I Base Opcodes (bits [6:0])
    localparam logic [6:0] OPC_LUI    = 7'b0110111;
    localparam logic [6:0] OPC_AUIPC  = 7'b0010111;
    localparam logic [6:0] OPC_JAL    = 7'b1101111;
    localparam logic [6:0] OPC_JALR   = 7'b1100111;
    localparam logic [6:0] OPC_BRANCH = 7'b1100011;
    localparam logic [6:0] OPC_LOAD   = 7'b0000011;
    localparam logic [6:0] OPC_STORE  = 7'b0100011;
    localparam logic [6:0] OPC_OP_IMM = 7'b0010011;
    localparam logic [6:0] OPC_OP     = 7'b0110011;
    localparam logic [6:0] OPC_MISC   = 7'b0001111; // FENCE (reserved)
    localparam logic [6:0] OPC_SYSTEM = 7'b1110011; // Zicsr/ECALL/EBREAK/MRET (reserved)

    typedef enum logic [3:0] {
        ALU_ADD    = 4'd0,
        ALU_SUB    = 4'd1,
        ALU_SLL    = 4'd2,
        ALU_SLT    = 4'd3,
        ALU_SLTU   = 4'd4,
        ALU_XOR    = 4'd5,
        ALU_SRL    = 4'd6,
        ALU_SRA    = 4'd7,
        ALU_OR     = 4'd8,
        ALU_AND    = 4'd9,
        ALU_PASS_B = 4'd10
    } alu_op_e;

    typedef enum logic [2:0] {
        MD_MUL    = 3'b000,
        MD_MULH   = 3'b001,
        MD_MULHSU = 3'b010,
        MD_MULHU  = 3'b011,
        MD_DIV    = 3'b100,
        MD_DIVU   = 3'b101,
        MD_REM    = 3'b110,
        MD_REMU   = 3'b111
    } muldiv_op_e;

    typedef enum logic [1:0] {
        MEM_BYTE = 2'b00,
        MEM_HALF = 2'b01,
        MEM_WORD = 2'b10
    } mem_size_e;

    typedef enum logic [1:0] {
        FWD_NONE = 2'b00,
        FWD_MEM  = 2'b01,
        FWD_WB   = 2'b10
    } fwd_sel_e;

    // IF -> ID stage packet
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] inst;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } if_id_t;

    // ID -> EX stage packet (pre-reserved fields for M-ext / FPU / CSR / Exceptions)
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] pc_plus4;
        logic [31:0] inst;
        logic [4:0]  rs1;
        logic [4:0]  rs2;
        logic [4:0]  rd;
        logic        uses_rs1;
        logic        uses_rs2;
        logic        rd_we;
        logic [31:0] rs1_data;
        logic [31:0] rs2_data;
        logic [31:0] imm;
        alu_op_e     alu_op;
        logic        is_muldiv;
        muldiv_op_e  muldiv_op;
        logic        alu_src_a_pc;   // 1: PC (AUIPC), 0: rs1
        logic        alu_src_b_imm;  // 1: imm, 0: rs2
        logic        is_branch;
        logic [2:0]  branch_f3;
        logic        is_jal;
        logic        is_jalr;
        logic        is_load;
        logic        is_store;
        mem_size_e   mem_size;
        logic        mem_unsigned;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } id_ex_t;

    // EX -> MEM stage packet
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] inst;
        logic [4:0]  rd;
        logic        rd_we;
        logic [31:0] alu_result;     // Also holds PC+4 for JAL/JALR, or byte addr for Load/Store
        logic [31:0] store_data;
        logic        is_load;
        logic        is_store;
        mem_size_e   mem_size;
        logic        mem_unsigned;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } ex_mem_t;

    // MEM -> WB stage packet
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] inst;
        logic [4:0]  rd;
        logic        rd_we;
        logic [31:0] alu_result;
        logic [1:0]  byte_off;
        logic        is_load;
        mem_size_e   mem_size;
        logic        mem_unsigned;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } mem_wb_t;

endpackage

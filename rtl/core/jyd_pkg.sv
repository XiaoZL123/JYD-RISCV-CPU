`timescale 1ns / 1ps
// =============================================================================
// JYD-RISCV-CPU Shared Package (Pure Standard SystemVerilog)
// 6-Stage High-Frequency Pipeline: IF -> ID -> EX -> MEM1 -> MEM2 -> WB
// With 200MHz-Safe BTB + 2-bit GShare BHT + 8-Entry RAS Branch Prediction
// =============================================================================

package jyd_pkg;

    localparam logic [31:0] RESET_PC = 32'h8000_0000;
    localparam logic [31:0] INST_NOP = 32'h0000_0013; // addi x0, x0, 0

    // Branch Predictor Parameters (zero-bubble single-level RAM64M, >200MHz safe)
    localparam int BTB_IDX_W = 6;   // 64-entry BTB (single-level RAM64M, zero bank mux!)
    localparam int BTB_TAG_W = 16;  // 16-bit PC tag [23:8] (16 MB alias-free code window)
    localparam int BHT_IDX_W = 8;   // 256-entry 2-bit GShare PHT (RAM256X1D)
    localparam int RAS_DEPTH = 8;   // 8-entry Pure-FF Shift-Register RAS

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
        EX_RES_ADD  = 2'b00,
        EX_RES_SLL  = 2'b01,
        EX_RES_SRLA = 2'b10,
        EX_RES_FAST = 2'b11
    } ex_res_sel_e;

    typedef enum logic [1:0] {
        FWD_NONE = 2'b00,
        FWD_MEM1 = 2'b01,
        FWD_MEM2 = 2'b10,
        FWD_WB   = 2'b11
    } fwd_sel_e;

    typedef enum logic [1:0] {
        BTB_BR   = 2'b00, // Conditional branch (direction from GShare BHT)
        BTB_JUMP = 2'b01, // Unconditional JAL/JALR (always taken -> BTB target)
        BTB_CALL = 2'b10, // Unconditional CALL (always taken + push RAS)
        BTB_RET  = 2'b11  // Unconditional RET  (always taken + pop RAS target)
    } btb_type_e;

    // Prediction metadata carried down pipeline for fast verification & update
    typedef struct packed {
        logic                 taken;
        logic [29:0]          target;     // Word-aligned target PC [31:2]
        logic                 bht_valid;  // 0 if fetched on redirect cycle (no BHT lookup)
        logic [1:0]           bht_cnt;    // 2-bit counter snapshot read in IF
        logic [BHT_IDX_W-1:0] ghr;        // GHR snapshot used to index GShare in IF
    } bpu_pred_t;

    // Registered BPU training packet (latched into EX/MEM1 -> pure-FF update)
    typedef struct packed {
        logic                 valid;        // Control inst or false-positive BTB hit
        logic                 is_ctrl;      // True if BRANCH / JAL / JALR
        logic                 is_branch;    // True if conditional BRANCH
        logic                 actual_taken; // True branch/jump direction
        logic                 pred_taken;   // What IF predicted
        btb_type_e            btype;        // BTB entry type (BR/JUMP/CALL/RET)
        logic                 bht_valid;
        logic [1:0]           bht_cnt;
        logic [BHT_IDX_W-1:0] ghr;
        logic [29:0]          target;       // Actual taken target [31:2]
        logic [29:0]          pc_plus4;     // Return address [31:2] for CALL push
    } bpu_upd_t;

    // IF -> ID stage packet
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] inst;
        bpu_pred_t   pred;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } if_id_t;

    // ID -> EX stage packet (pre-folded operands + pre-computed forwarding selects -> >200MHz EX!)
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] pc_plus4;
        logic [31:0] br_jal_target;
        logic [31:0] inst;
        logic [4:0]  rs1;
        logic [4:0]  rs2;
        logic [4:0]  rd;
        logic        uses_rs1;
        logic        uses_rs2;
        logic        rd_we;
        logic [31:0] rs1_or_pc;      // Already holds PC for AUIPC, else rf_rdata1
        logic [31:0] rs2_or_imm;     // Already holds imm for alu_src_b_imm, else rf_rdata2
        logic [31:0] rs2_raw;        // Raw rf_rdata2 for STORE data path
        fwd_sel_e    fwd_b_store;    // Pure-FF registered forwarding select for store_data
        alu_op_e     alu_op;
        ex_res_sel_e ex_res_sel;     // Pre-decoded 4-way EX mux select (ADD/SLL/SRLA/FAST)
        logic        alu_sub;        // Pre-decoded 1-bit FF for unified add/sub
        logic        alu_is_sra;     // Pre-decoded 1-bit FF for arithmetic right shift
        logic        is_slt;         // Pre-decoded 1-bit FF for SLT/SLTU bit-0 direct mux
        logic        is_cmp_signed;  // Unified 1-bit FF for 33-bit comparator (SLT or BLT/BGE)
        logic        is_mul;         // Pipelined 3-stage DSP48E1 multiply (0 ex_busy stall!)
        logic        is_mul_low;     // 1 = MD_MUL, 0 = MD_MULH/MULHSU/MULHU
        logic        mul_a_signed;   // Pre-decoded operand A signedness for mul_pipe
        logic        mul_b_signed;   // Pre-decoded operand B signedness for mul_pipe
        logic        is_div;         // Multi-cycle Radix-4 divider (DIV/DIVU/REM/REMU)
        muldiv_op_e  muldiv_op;
        logic        alu_src_a_pc;   // Used in ID for pre-folding
        logic        alu_src_b_imm;  // Used in ID for pre-folding
        logic        is_branch;
        logic [2:0]  branch_f3;
        logic        is_jal;
        logic        is_jalr;
        logic        is_jump;        // Pre-decoded (is_jal || is_jalr) -> 1-LUT6 actual_taken!
        logic        is_call;        // Pre-decoded CALL hint for RAS
        logic        is_ret;         // Pre-decoded RET hint for RAS
        logic        jalr_imm_zero;  // 1 when JALR imm_i==0 (enables parallel alu_a==pred check!)
        bpu_pred_t   pred;           // IF prediction metadata
        logic        pred_match_bj;  // Pre-computed (pred.target == br_jal_target[31:2]) in ID
        logic        is_load;
        logic        is_store;
        logic        is_long_op;     // Pre-decoded (is_load || is_mul) FF for 0-LUT hazard_ctrl!
        mem_size_e   mem_size;
        logic        mem_unsigned;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } id_ex_t;

    // EX -> MEM1 stage packet (carries registered redirect & BPU update for >200MHz IF decoupling)
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] inst;
        logic [4:0]  rd;
        logic        rd_we;
        logic [31:0] alu_result;     // Also holds PC+4 for JAL/JALR, or byte addr for Load/Store
        logic [31:0] store_data;     // Already lane-replicated in EX for fast MEM1!
        logic [3:0]  dbus_wstrb;     // Pre-computed in EX from add_sub_res[1:0] -> cuts 2 LUTs on BRAM WEA!
        logic        is_load;
        logic        is_store;
        logic        mem_req_valid;  // Dedicated low-fanout (valid && (is_load || is_store)) FF for MEM1 WEA!
        logic        is_mul;
        logic        is_mul_low;
        logic        is_long_op;     // Pre-decoded (is_load || is_mul) FF for 0-LUT hazard_ctrl!
        mem_size_e   mem_size;
        logic        mem_unsigned;
        logic        redirect_valid;
        logic        redirect_bit1;  // Preserves JALR target[1]; redirect_pc muxed in MEM1 from pure FFs!
        bpu_upd_t    bpu_upd;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } ex_mem1_t;

    // MEM1 -> MEM2 stage packet (pre-decoded sign_sel & load masks -> 220MHz+ MEM2!)
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] inst;
        logic [4:0]  rd;
        logic        rd_we;
        logic [31:0] alu_result;
        logic [1:0]  byte_off;
        logic [1:0]  sign_sel;        // Pre-decoded: HALF ? {byte_off[1], 1'b1} : byte_off
        logic [1:0]  b1_sel;          // 00: non_load/LBU(0), 01: rdata[15:8], 10: rdata[31:24], 11: raw_sign (LB)
        logic        ld_b1_zero;      // 1 for LBU (pre-zeros non_load_data[15:8] before final LUT6!)
        logic        ld_hi16_zero;    // 1 for LBU/LHU (pre-zeros non_load_data[31:16] before final LUT5!)
        logic        ld_hi16_sign;    // 1 for signed LB/LH (selects raw_sign on [31:16])
        logic        ld_hi16_word;    // 1 for LW (selects rdata[31:16] on [31:16])
        logic        is_load;
        logic        is_mul;
        logic        is_mul_low;
        mem_size_e   mem_size;
        logic        mem_unsigned;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } mem1_mem2_t;

    // MEM2 -> WB stage packet (100% pure registered wb_data -> zero-LUT forwarding/writeback)
    typedef struct packed {
        logic        valid;
        logic [31:0] pc;
        logic [31:0] inst;
        logic [4:0]  rd;
        logic        rd_we;
        logic [31:0] wb_data;
        logic        exc_valid;
        logic [3:0]  exc_code;
    } mem2_wb_t;

endpackage

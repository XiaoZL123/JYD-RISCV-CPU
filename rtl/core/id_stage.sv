`timescale 1ns / 1ps
// =============================================================================
// ID Stage — RV32IM Decoder, Pre-Computed Branch/JAL Target & Operand Pre-Folding
// =============================================================================

module id_stage
    import jyd_pkg::*;
(
    input  if_id_t      id_in,
    input  logic [31:0] rf_rdata1,
    input  logic [31:0] rf_rdata2,

    output logic [4:0]  rf_raddr1,
    output logic [4:0]  rf_raddr2,
    output id_ex_t      id_out
);

    logic [31:0] inst;
    logic [6:0]  opc;
    logic [2:0]  f3;
    logic [6:0]  f7;

    assign inst      = id_in.inst;
    assign opc       = inst[6:0];
    assign f3        = inst[14:12];
    assign f7        = inst[31:25];
    assign rf_raddr1 = inst[19:15];
    assign rf_raddr2 = inst[24:20];

    // Immediate extraction for all 5 RV32I formats
    logic [31:0] imm_i, imm_s, imm_b, imm_u, imm_j;
    assign imm_i = {{20{inst[31]}}, inst[31:20]};
    assign imm_s = {{20{inst[31]}}, inst[31:25], inst[11:7]};
    assign imm_b = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
    assign imm_u = {inst[31:12], 12'd0};
    assign imm_j = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};

    logic [31:0] pc_rel_imm, imm_sel;
    assign pc_rel_imm = (opc == OPC_JAL) ? imm_j : imm_b;

    always_comb begin
        id_out  = '0;
        imm_sel = 32'd0;

        id_out.valid         = id_in.valid;
        id_out.pc            = id_in.pc;
        id_out.pc_plus4      = id_in.pc + 32'd4;
        id_out.br_jal_target = id_in.pc + pc_rel_imm;
        id_out.inst          = inst;
        id_out.rs1           = inst[19:15];
        id_out.rs2           = inst[24:20];
        id_out.rd            = inst[11:7];
        id_out.rs2_raw       = rf_rdata2;
        id_out.branch_f3     = f3;
        id_out.alu_op        = ALU_ADD;
        id_out.muldiv_op     = MD_MUL;
        id_out.mem_size      = MEM_WORD;
        id_out.pred          = id_in.pred;
        id_out.pred_match_bj = (id_in.pred.target == id_out.br_jal_target[31:2]);
        id_out.exc_valid     = id_in.exc_valid;
        id_out.exc_code      = id_in.exc_code;

        unique case (opc)
            OPC_LUI: begin
                id_out.rd_we         = 1'b1;
                id_out.alu_op        = ALU_PASS_B;
                id_out.alu_src_b_imm = 1'b1;
                imm_sel              = imm_u;
            end

            OPC_AUIPC: begin
                id_out.rd_we         = 1'b1;
                id_out.alu_op        = ALU_ADD;
                id_out.alu_src_a_pc  = 1'b1;
                id_out.alu_src_b_imm = 1'b1;
                imm_sel              = imm_u;
            end

            OPC_JAL: begin
                id_out.rd_we         = 1'b1;
                id_out.is_jal        = 1'b1;
                imm_sel              = imm_j;
            end

            OPC_JALR: begin
                id_out.uses_rs1      = 1'b1;
                id_out.rd_we         = 1'b1;
                id_out.is_jalr       = 1'b1;
                id_out.alu_op        = ALU_ADD;
                id_out.alu_src_b_imm = 1'b1;
                imm_sel              = imm_i;
            end

            OPC_BRANCH: begin
                id_out.uses_rs1      = 1'b1;
                id_out.uses_rs2      = 1'b1;
                id_out.is_branch     = 1'b1;
                imm_sel              = imm_b;
            end

            OPC_LOAD: begin
                id_out.uses_rs1      = 1'b1;
                id_out.rd_we         = 1'b1;
                id_out.is_load       = 1'b1;
                id_out.alu_op        = ALU_ADD;
                id_out.alu_src_b_imm = 1'b1;
                imm_sel              = imm_i;
                id_out.mem_unsigned  = f3[2];
                unique case (f3[1:0])
                    2'b00:   id_out.mem_size = MEM_BYTE;
                    2'b01:   id_out.mem_size = MEM_HALF;
                    default: id_out.mem_size = MEM_WORD;
                endcase
            end

            OPC_STORE: begin
                id_out.uses_rs1      = 1'b1;
                id_out.uses_rs2      = 1'b1;
                id_out.is_store      = 1'b1;
                id_out.alu_op        = ALU_ADD;
                id_out.alu_src_b_imm = 1'b1;
                imm_sel              = imm_s;
                unique case (f3[1:0])
                    2'b00:   id_out.mem_size = MEM_BYTE;
                    2'b01:   id_out.mem_size = MEM_HALF;
                    default: id_out.mem_size = MEM_WORD;
                endcase
            end

            OPC_OP_IMM: begin
                id_out.uses_rs1      = 1'b1;
                id_out.rd_we         = 1'b1;
                id_out.alu_src_b_imm = 1'b1;
                imm_sel              = imm_i;
                unique case (f3)
                    3'b000: id_out.alu_op = ALU_ADD;
                    3'b010: id_out.alu_op = ALU_SLT;
                    3'b011: id_out.alu_op = ALU_SLTU;
                    3'b100: id_out.alu_op = ALU_XOR;
                    3'b110: id_out.alu_op = ALU_OR;
                    3'b111: id_out.alu_op = ALU_AND;
                    3'b001: id_out.alu_op = ALU_SLL;
                    3'b101: id_out.alu_op = f7[5] ? ALU_SRA : ALU_SRL;
                endcase
            end

            OPC_OP: begin
                id_out.uses_rs1      = 1'b1;
                id_out.uses_rs2      = 1'b1;
                id_out.rd_we         = 1'b1;
                if (f7 == 7'b0000001) begin
                    id_out.muldiv_op    = muldiv_op_e'(f3);
                    id_out.is_mul       = !f3[2];
                    id_out.is_mul_low   = (f3 == 3'b000);
                    id_out.mul_a_signed = (f3 == 3'b001) || (f3 == 3'b010); // MULH, MULHSU
                    id_out.mul_b_signed = (f3 == 3'b001);                   // MULH
                    id_out.is_div       = f3[2];
                end else begin
                    unique case (f3)
                        3'b000: id_out.alu_op = f7[5] ? ALU_SUB : ALU_ADD;
                        3'b001: id_out.alu_op = ALU_SLL;
                        3'b010: id_out.alu_op = ALU_SLT;
                        3'b011: id_out.alu_op = ALU_SLTU;
                        3'b100: id_out.alu_op = ALU_XOR;
                        3'b101: id_out.alu_op = f7[5] ? ALU_SRA : ALU_SRL;
                        3'b110: id_out.alu_op = ALU_OR;
                        3'b111: id_out.alu_op = ALU_AND;
                    endcase
                end
            end

            default: begin
                id_out.rd_we = 1'b0;
            end
        endcase

        // Pre-decode CALL / RET hints & zero-offset JALR fast check (cuts adder->eq chain!)
        id_out.is_jump       = id_out.is_jal || id_out.is_jalr;
        id_out.is_call       = id_out.is_jump && ((id_out.rd == 5'd1) || (id_out.rd == 5'd5));
        id_out.is_ret        = id_out.is_jalr && (id_out.rd == 5'd0) &&
                               ((id_out.rs1 == 5'd1) || (id_out.rs1 == 5'd5));
        id_out.jalr_imm_zero = (inst[31:20] == 12'd0);

        // Pre-fold PC / immediate and pre-decode 1-bit ALU control flags for >220MHz EX
        id_out.rs1_or_pc     = id_out.alu_src_a_pc  ? id_in.pc : rf_rdata1;
        id_out.rs2_or_imm    = id_out.alu_src_b_imm ? imm_sel  : rf_rdata2;
        id_out.alu_sub       = (id_out.alu_op == ALU_SUB);
        id_out.alu_is_sra    = (id_out.alu_op == ALU_SRA);
        id_out.is_slt        = !id_out.is_jal && !id_out.is_jalr && !id_out.is_mul && !id_out.is_div &&
                               ((id_out.alu_op == ALU_SLT) || (id_out.alu_op == ALU_SLTU));
        // Unified 33-bit comparator signedness: BRANCH (BLT/BGE -> f3[1]==0) or ALU_SLT
        id_out.is_cmp_signed = id_out.is_branch ? !f3[1] : (id_out.alu_op == ALU_SLT);
        // Pre-fold (rd != 0) ONCE in ID to remove 6 redundant 5-bit zero-checks in hazard_ctrl!
        id_out.rd_we         = id_out.rd_we && (id_out.rd != 5'd0);
        id_out.is_long_op    = (id_out.is_load || id_out.is_mul) && (id_out.rd != 5'd0);

        if (id_out.is_jal || id_out.is_jalr || id_out.is_div) begin
            id_out.ex_res_sel = EX_RES_FAST;
        end else if ((id_out.alu_op == ALU_ADD) || (id_out.alu_op == ALU_SUB)) begin
            id_out.ex_res_sel = EX_RES_ADD;
        end else if (id_out.alu_op == ALU_SLL) begin
            id_out.ex_res_sel = EX_RES_SLL;
        end else if ((id_out.alu_op == ALU_SRL) || (id_out.alu_op == ALU_SRA)) begin
            id_out.ex_res_sel = EX_RES_SRLA;
        end else begin
            id_out.ex_res_sel = EX_RES_FAST;
        end
    end

endmodule

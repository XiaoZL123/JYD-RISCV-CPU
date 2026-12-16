`timescale 1ns / 1ps
// =============================================================================
// EX Stage — Operand Forwarding, ALU, Branch/Jump Resolution, Multi-Cycle Hook
// =============================================================================

module ex_stage
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    input  id_ex_t      ex_in,
    input  fwd_sel_e    fwd_a,
    input  fwd_sel_e    fwd_b,
    input  logic [31:0] mem_fwd_data,
    input  logic [31:0] wb_fwd_data,
    input  logic        mem_ready,

    output logic        ex_busy,
    output logic        redirect_valid,
    output logic [31:0] redirect_pc,
    output ex_mem_t     ex_out
);

    // Forwarding muxes for rs1 and rs2
    logic [31:0] fwd_rs1, fwd_rs2;
    always_comb begin
        unique case (fwd_a)
            FWD_MEM: fwd_rs1 = mem_fwd_data;
            FWD_WB:  fwd_rs1 = wb_fwd_data;
            default: fwd_rs1 = ex_in.rs1_data;
        endcase

        unique case (fwd_b)
            FWD_MEM: fwd_rs2 = mem_fwd_data;
            FWD_WB:  fwd_rs2 = wb_fwd_data;
            default: fwd_rs2 = ex_in.rs2_data;
        endcase
    end

    // RV32M Hardware Multiplier / Divider (drives ex_busy automatically)
    logic        muldiv_busy;
    logic [31:0] muldiv_res;

    mul_div u_mul_div (
        .clk       (clk),
        .rst       (rst),
        .req_valid (ex_in.valid && ex_in.is_muldiv),
        .mem_ready (mem_ready),
        .op        (ex_in.muldiv_op),
        .op_a      (fwd_rs1),
        .op_b      (fwd_rs2),
        .busy      (muldiv_busy),
        .result    (muldiv_res)
    );

    assign ex_busy = muldiv_busy;

    // ALU operand selection
    logic [31:0] alu_a, alu_b, alu_res;
    logic        branch_taken;

    assign alu_a = ex_in.alu_src_a_pc  ? ex_in.pc  : fwd_rs1;
    assign alu_b = ex_in.alu_src_b_imm ? ex_in.imm : fwd_rs2;

    alu u_alu (
        .op           (ex_in.alu_op),
        .a            (alu_a),
        .b            (alu_b),
        .result       (alu_res),
        .branch_f3    (ex_in.branch_f3),
        .branch_taken (branch_taken)
    );

    // Branch / Jump target calculation
    logic [31:0] jalr_target, br_jal_target;
    assign jalr_target   = (fwd_rs1 + ex_in.imm) & 32'hFFFF_FFFE;
    assign br_jal_target = ex_in.pc + ex_in.imm;

    assign redirect_valid = ex_in.valid && !ex_busy && mem_ready &&
                            (ex_in.is_jal || ex_in.is_jalr || (ex_in.is_branch && branch_taken));
    assign redirect_pc    = ex_in.is_jalr ? jalr_target : br_jal_target;

    // Pack EX -> MEM output
    always_comb begin
        ex_out = '0;
        ex_out.valid        = ex_in.valid && !ex_busy;
        ex_out.pc           = ex_in.pc;
        ex_out.inst         = ex_in.inst;
        ex_out.rd           = ex_in.rd;
        ex_out.rd_we        = ex_in.rd_we;
        ex_out.alu_result   = (ex_in.is_jal || ex_in.is_jalr) ? ex_in.pc_plus4 :
                              ex_in.is_muldiv                 ? muldiv_res     :
                                                                alu_res;
        ex_out.store_data   = fwd_rs2;
        ex_out.is_load      = ex_in.is_load;
        ex_out.is_store     = ex_in.is_store;
        ex_out.mem_size     = ex_in.mem_size;
        ex_out.mem_unsigned = ex_in.mem_unsigned;
        ex_out.exc_valid    = ex_in.exc_valid;
        ex_out.exc_code     = ex_in.exc_code;
    end

endmodule

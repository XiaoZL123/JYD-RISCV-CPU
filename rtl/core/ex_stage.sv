`timescale 1ns / 1ps
// =============================================================================
// EX Stage — Registered-Select Pure-FF Forwarding, 3-Level Shifters & Fast Mux
// =============================================================================

module ex_stage
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    input  id_ex_t      ex_in,
    input  logic        kill_ex,
    input  logic [31:0] mem1_fwd_data,
    input  logic [31:0] mem2_fwd_data,
    input  logic [31:0] wb_fwd_data,
    input  logic        mem1_ready,

    output logic        ex_busy,
    output ex_mem1_t    ex_out
);

    logic ex_eff_valid;
    assign ex_eff_valid = ex_in.valid && !kill_ex;

    // Single-level 4-to-1 muxes driven directly by PURE FF forwarding selects
    logic [31:0] alu_a, alu_b, store_data;
    always_comb begin
        unique case (ex_in.fwd_a)
            FWD_MEM1: alu_a = mem1_fwd_data;
            FWD_MEM2: alu_a = mem2_fwd_data;
            FWD_WB:   alu_a = wb_fwd_data;
            default:  alu_a = ex_in.rs1_or_pc;
        endcase

        unique case (ex_in.fwd_b_alu)
            FWD_MEM1: alu_b = mem1_fwd_data;
            FWD_MEM2: alu_b = mem2_fwd_data;
            FWD_WB:   alu_b = wb_fwd_data;
            default:  alu_b = ex_in.rs2_or_imm;
        endcase

        unique case (ex_in.fwd_b_store)
            FWD_MEM1: store_data = mem1_fwd_data;
            FWD_MEM2: store_data = mem2_fwd_data;
            FWD_WB:   store_data = wb_fwd_data;
            default:  store_data = ex_in.rs2_raw;
        endcase
    end

    // RV32M Hardware Multiplier / Divider
    logic        muldiv_busy;
    logic [31:0] muldiv_res;

    mul_div u_mul_div (
        .clk       (clk),
        .rst       (rst),
        .req_valid (ex_eff_valid && ex_in.is_muldiv),
        .mem_ready (mem1_ready),
        .op        (ex_in.muldiv_op),
        .op_a      (alu_a),
        .op_b      (alu_b),
        .busy      (muldiv_busy),
        .result    (muldiv_res)
    );

    assign ex_busy = muldiv_busy;

    logic [31:0] add_sub_res, sll_res, srla_res, logic_res;
    logic        slt_bit, branch_taken;

    alu u_alu (
        .op            (ex_in.alu_op),
        .alu_sub       (ex_in.alu_sub),
        .alu_is_sra    (ex_in.alu_is_sra),
        .is_slt_signed (ex_in.is_slt_signed),
        .a             (alu_a),
        .b             (alu_b),
        .add_sub_res   (add_sub_res),
        .sll_res       (sll_res),
        .srla_res      (srla_res),
        .logic_res     (logic_res),
        .slt_bit       (slt_bit),
        .branch_f3     (ex_in.branch_f3),
        .branch_taken  (branch_taken)
    );

    // Pre-mux all fast non-carry results in parallel with adder & shifters
    logic [31:0] fast_res;
    always_comb begin
        if (ex_in.is_jal || ex_in.is_jalr) begin
            fast_res = ex_in.pc_plus4;
        end else if (ex_in.is_muldiv) begin
            fast_res = muldiv_res;
        end else begin
            fast_res = logic_res; // 32'd0 for SLT/SLTU!
        end
    end

    // Final 4-to-1 output mux driven by pre-decoded FF ex_res_sel
    logic [31:0] mux_res, final_ex_res;
    always_comb begin
        unique case (ex_in.ex_res_sel)
            EX_RES_ADD:  mux_res = add_sub_res;
            EX_RES_SLL:  mux_res = sll_res;
            EX_RES_SRLA: mux_res = srla_res;
            default:     mux_res = fast_res;
        endcase
        // Direct 1-LUT tap for SLT/SLTU bit 0 (eliminates comparator -> fast_res -> mux chain!)
        final_ex_res    = mux_res;
        final_ex_res[0] = ex_in.is_slt ? slt_bit : mux_res[0];
    end

    // Direct tap of add_sub_res for JALR (alu_sub=0 for JALR)
    logic [31:0] jalr_target, target_pc;
    logic        is_ctrl, actual_taken, jalr_target_match, target_match, mispredict;
    btb_type_e   ctrl_btype;

    assign jalr_target       = {add_sub_res[31:1], 1'b0};
    assign target_pc         = ex_in.is_jalr ? jalr_target : ex_in.br_jal_target;
    assign is_ctrl           = ex_in.is_branch || ex_in.is_jal || ex_in.is_jalr;
    assign actual_taken      = ex_in.is_jal || ex_in.is_jalr || (ex_in.is_branch && branch_taken);
    // Parallel JALR target check (imm==0 covers 100% of ret & indirect calls, cuts 8x CARRY4!)
    // Non-zero JALR imm conservatively falls back to exact redirect_pc = jalr_target.
    assign jalr_target_match = ex_in.jalr_imm_zero && (alu_a[31:2] == ex_in.pred.target) && !alu_a[1];
    assign target_match      = ex_in.is_jalr ? jalr_target_match : ex_in.pred_match_bj;
    assign mispredict        = (actual_taken != ex_in.pred.taken) || (actual_taken && !target_match);

    always_comb begin
        if (ex_in.is_branch)     ctrl_btype = BTB_BR;
        else if (ex_in.is_call)  ctrl_btype = BTB_CALL;
        else if (ex_in.is_ret)   ctrl_btype = BTB_RET;
        else                     ctrl_btype = BTB_JUMP;
    end

    always_comb begin
        ex_out = '0;
        ex_out.valid          = ex_eff_valid && !ex_busy;
        ex_out.pc             = ex_in.pc;
        ex_out.inst           = ex_in.inst;
        ex_out.rd             = ex_in.rd;
        ex_out.rd_we          = ex_in.rd_we;
        ex_out.alu_result     = final_ex_res;
        ex_out.store_data     = store_data;
        ex_out.is_load        = ex_in.is_load;
        ex_out.is_store       = ex_in.is_store;
        ex_out.mem_size       = ex_in.mem_size;
        ex_out.mem_unsigned   = ex_in.mem_unsigned;
        ex_out.redirect_valid = ex_eff_valid && !ex_busy && mispredict;
        ex_out.redirect_bit1  = target_pc[1];

        ex_out.bpu_upd.valid        = ex_eff_valid && !ex_busy && (is_ctrl || ex_in.pred.taken);
        ex_out.bpu_upd.is_ctrl      = is_ctrl;
        ex_out.bpu_upd.is_branch    = ex_in.is_branch;
        ex_out.bpu_upd.actual_taken = actual_taken;
        ex_out.bpu_upd.pred_taken   = ex_in.pred.taken;
        ex_out.bpu_upd.btype        = ctrl_btype;
        ex_out.bpu_upd.bht_valid    = ex_in.pred.bht_valid;
        ex_out.bpu_upd.bht_cnt      = ex_in.pred.bht_cnt;
        ex_out.bpu_upd.ghr          = ex_in.pred.ghr;
        ex_out.bpu_upd.target       = target_pc[31:2];
        ex_out.bpu_upd.pc_plus4     = ex_in.pc_plus4[31:2];

        ex_out.exc_valid      = ex_in.exc_valid;
        ex_out.exc_code       = ex_in.exc_code;
    end

endmodule

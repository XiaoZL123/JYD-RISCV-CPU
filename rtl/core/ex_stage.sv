`timescale 1ns / 1ps
// =============================================================================
// EX Stage — Registered-Select Forwarding, Zero-Stall Pipelined MUL Tap,
//            Pre-Computed Store wstrb/Lane Replication & Fast Branch Verify
// =============================================================================

module ex_stage
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    input  id_ex_t      ex_in,
    input  fwd_sel_e    fwd_a_b0,
    input  fwd_sel_e    fwd_a_b1,
    input  fwd_sel_e    fwd_a_b2,
    input  fwd_sel_e    fwd_a_b3,
    input  fwd_sel_e    fwd_b_lo,
    input  fwd_sel_e    fwd_b_hi,
    input  logic        kill_ex,
    input  logic [31:0] mem1_fwd_data,
    input  logic [31:0] mem2_fwd_data,
    input  logic [31:0] wb_fwd_data,
    input  logic        mem1_ready,

    // Pipelined DSP48E1 multiplier operand tap (captured on EX->MEM1 edge)
    output logic [31:0] mul_op_a,
    output logic [31:0] mul_op_b,
    output logic        mul_a_signed,
    output logic        mul_b_signed,

    output logic        ex_busy,
    output ex_mem1_t    ex_out
);

    logic ex_eff_valid;
    assign ex_eff_valid = ex_in.valid && !kill_ex;

    // Single-level 4-to-1 muxes driven directly by replicated PURE FF forwarding selects
    // (4x 8-bit fwd_a + 2x 16-bit fwd_b cuts fanout 37 -> 8 for >215 MHz EX!)
    logic [31:0] alu_a, alu_b, store_data;
    always_comb begin
        unique case (fwd_a_b0)
            FWD_MEM1: alu_a[7:0] = mem1_fwd_data[7:0];
            FWD_MEM2: alu_a[7:0] = mem2_fwd_data[7:0];
            FWD_WB:   alu_a[7:0] = wb_fwd_data[7:0];
            default:  alu_a[7:0] = ex_in.rs1_or_pc[7:0];
        endcase
        unique case (fwd_a_b1)
            FWD_MEM1: alu_a[15:8] = mem1_fwd_data[15:8];
            FWD_MEM2: alu_a[15:8] = mem2_fwd_data[15:8];
            FWD_WB:   alu_a[15:8] = wb_fwd_data[15:8];
            default:  alu_a[15:8] = ex_in.rs1_or_pc[15:8];
        endcase
        unique case (fwd_a_b2)
            FWD_MEM1: alu_a[23:16] = mem1_fwd_data[23:16];
            FWD_MEM2: alu_a[23:16] = mem2_fwd_data[23:16];
            FWD_WB:   alu_a[23:16] = wb_fwd_data[23:16];
            default:  alu_a[23:16] = ex_in.rs1_or_pc[23:16];
        endcase
        unique case (fwd_a_b3)
            FWD_MEM1: alu_a[31:24] = mem1_fwd_data[31:24];
            FWD_MEM2: alu_a[31:24] = mem2_fwd_data[31:24];
            FWD_WB:   alu_a[31:24] = wb_fwd_data[31:24];
            default:  alu_a[31:24] = ex_in.rs1_or_pc[31:24];
        endcase

        unique case (fwd_b_lo)
            FWD_MEM1: alu_b[15:0] = mem1_fwd_data[15:0];
            FWD_MEM2: alu_b[15:0] = mem2_fwd_data[15:0];
            FWD_WB:   alu_b[15:0] = wb_fwd_data[15:0];
            default:  alu_b[15:0] = ex_in.rs2_or_imm[15:0];
        endcase
        unique case (fwd_b_hi)
            FWD_MEM1: alu_b[31:16] = mem1_fwd_data[31:16];
            FWD_MEM2: alu_b[31:16] = mem2_fwd_data[31:16];
            FWD_WB:   alu_b[31:16] = wb_fwd_data[31:16];
            default:  alu_b[31:16] = ex_in.rs2_or_imm[31:16];
        endcase

        unique case (ex_in.fwd_b_store)
            FWD_MEM1: store_data = mem1_fwd_data;
            FWD_MEM2: store_data = mem2_fwd_data;
            FWD_WB:   store_data = wb_fwd_data;
            default:  store_data = ex_in.rs2_raw;
        endcase
    end

    // Drive pipelined DSP48E1 multiplier directly from EX forward muxes
    assign mul_op_a     = alu_a;
    assign mul_op_b     = alu_b;
    assign mul_a_signed = ex_in.mul_a_signed;
    assign mul_b_signed = ex_in.mul_b_signed;

    // RV32M Hardware Radix-4 Divider (ONLY DIV/DIVU/REM/REMU stall EX!)
    logic        div_busy;
    logic [31:0] div_res;

    mul_div u_mul_div (
        .clk       (clk),
        .rst       (rst),
        .req_valid (ex_eff_valid && ex_in.is_div),
        .mem_ready (mem1_ready),
        .op        (ex_in.muldiv_op),
        .op_a      (alu_a),
        .op_b      (alu_b),
        .busy      (div_busy),
        .result    (div_res)
    );

    assign ex_busy = div_busy;

    logic [31:0] add_sub_res, sll_res, srla_res, logic_res;
    logic        slt_bit, branch_taken;

    alu u_alu (
        .op            (ex_in.alu_op),
        .alu_sub       (ex_in.alu_sub),
        .alu_is_sra    (ex_in.alu_is_sra),
        .is_cmp_signed (ex_in.is_cmp_signed),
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
    // (* keep = "true" *) keeps fast_res out of the final 4:1 LUT6 so add_sub_res stays 1 LUT!
    (* keep = "true" *) logic [31:0] fast_res;
    always_comb begin
        if (ex_in.is_jump) begin
            fast_res = ex_in.pc_plus4;
        end else if (ex_in.is_div) begin
            fast_res = div_res;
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
        final_ex_res    = mux_res;
        final_ex_res[0] = ex_in.is_slt ? slt_bit : mux_res[0];
    end

    // Pre-compute store lane replication & 4-bit wstrb in EX (from fast LSB add_sub_res[1:0])
    // Cuts 2 LUT levels from MEM1 -> 64x RAMB36E1/WEA[0] critical path!
    logic [31:0] store_wdata_rep;
    logic [3:0]  store_wstrb;
    always_comb begin
        unique case (ex_in.mem_size)
            MEM_BYTE: begin
                store_wdata_rep = {4{store_data[7:0]}};
                store_wstrb     = 4'b0001 << add_sub_res[1:0];
            end
            MEM_HALF: begin
                store_wdata_rep = {2{store_data[15:0]}};
                store_wstrb     = add_sub_res[1] ? 4'b1100 : 4'b0011;
            end
            default: begin
                store_wdata_rep = store_data;
                store_wstrb     = 4'b1111;
            end
        endcase
    end

    // Direct tap of add_sub_res for JALR (alu_sub=0 for JALR)
    logic [31:0] jalr_target, target_pc;
    logic        is_ctrl, actual_taken, jalr_target_match, target_match, mispredict;
    btb_type_e   ctrl_btype;

    assign jalr_target       = {add_sub_res[31:1], 1'b0};
    assign target_pc         = ex_in.is_jalr ? jalr_target : ex_in.br_jal_target;
    assign is_ctrl           = ex_in.is_branch || ex_in.is_jump;
    assign actual_taken      = ex_in.is_jump || (ex_in.is_branch && branch_taken);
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
        ex_out.store_data     = store_wdata_rep;
        ex_out.dbus_wstrb     = store_wstrb;
        ex_out.is_load        = ex_in.is_load;
        ex_out.is_store       = ex_in.is_store;
        ex_out.mem_req_valid  = ex_eff_valid && !ex_busy && (ex_in.is_load || ex_in.is_store);
        ex_out.is_mul         = ex_in.is_mul;
        ex_out.is_mul_low     = ex_in.is_mul_low;
        ex_out.is_long_op     = ex_in.is_long_op;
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

`timescale 1ns / 1ps
// =============================================================================
// JYD-RISCV-CPU Top-Level Pure Core (6-Stage High-Freq RV32IM: IF-ID-EX-MEM1-MEM2-WB)
// Pure standard SystemVerilog — ZERO Vivado IP / board pin dependencies.
// =============================================================================

module jyd_core
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    // Instruction Bus (valid/ready handshake)
    output logic        ibus_req_valid,
    input  logic        ibus_req_ready,
    output logic [31:0] ibus_req_addr,
    input  logic        ibus_rsp_valid,
    input  logic [31:0] ibus_rsp_rdata,

    // Data Bus (valid/ready handshake, native 4-bit byte strobe)
    output logic        dbus_req_valid,
    input  logic        dbus_req_ready,
    output logic        dbus_req_we,
    output logic [31:0] dbus_req_addr,
    output logic [31:0] dbus_req_wdata,
    output logic [3:0]  dbus_req_wstrb,
    output logic [1:0]  dbus_req_size,
    input  logic        dbus_rsp_valid,
    input  logic [31:0] dbus_rsp_rdata,

    // DiffTest Commit Observation Ports
    output logic        commit_valid,
    output logic [31:0] commit_pc,
    output logic [31:0] commit_inst,
    output logic        commit_rd_we,
    output logic [4:0]  commit_rd_addr,
    output logic [31:0] commit_rd_wdata
);

    // Stage packets & inter-stage pipeline registers
    if_id_t     if_out,   if_id_reg;
    id_ex_t     id_out,   id_ex_reg;
    ex_mem1_t   ex_out,   ex_mem1_reg;
    mem1_mem2_t mem1_out, mem1_mem2_reg;
    mem2_wb_t   mem2_out, mem2_wb_reg;

    // Control & handshake signals
    logic        wb_ready, mem2_ready, mem1_ready, ex_ready, id_ready;
    logic        ex_busy, mem1_busy, mem2_busy;
    logic        kill_ex, flush_id, flush_ex;
    logic        mem1_ctrl_sent_r;
    logic        redirect_valid;
    logic        bpu_upd_fire;
    logic [31:0] redirect_pc;
    fwd_sel_e    id_fwd_a, id_fwd_b_alu, id_fwd_b_store;

    // BPU lookup / recovery wires
    logic [BTB_IDX_W-1:0] bpu_lookup_btb_idx;
    logic [BTB_TAG_W-1:0] bpu_lookup_btb_tag;
    logic [BHT_IDX_W-1:0] bpu_lookup_bht_pc;
    bpu_pred_t            bpu_pred;
    logic [BHT_IDX_W-1:0] bpu_rec_ghr;

    // Register file wires
    logic [4:0]  rf_raddr1, rf_raddr2, rf_waddr;
    logic [31:0] rf_rdata1, rf_rdata2, rf_wdata;
    logic        rf_we;

    // Registered redirect & BPU training fired cleanly once from MEM1 stage
    // Mux redirect_pc in MEM1 from pure FFs (cuts branch_taken -> 32-bit EX mux!)
    assign redirect_valid = ex_mem1_reg.valid && ex_mem1_reg.redirect_valid && !mem1_ctrl_sent_r;
    assign bpu_upd_fire   = ex_mem1_reg.valid && ex_mem1_reg.bpu_upd.valid  && !mem1_ctrl_sent_r;
    assign redirect_pc    = ex_mem1_reg.bpu_upd.actual_taken
                          ? {ex_mem1_reg.bpu_upd.target, ex_mem1_reg.redirect_bit1, 1'b0}
                          : {ex_mem1_reg.bpu_upd.pc_plus4, 2'b00};

    always_ff @(posedge clk) begin
        if (rst) begin
            mem1_ctrl_sent_r <= 1'b0;
        end else if (mem1_ready) begin
            mem1_ctrl_sent_r <= 1'b0;
        end else if (redirect_valid || bpu_upd_fire) begin
            mem1_ctrl_sent_r <= 1'b1;
        end
    end

    // -------------------------------------------------------------------------
    // Branch Prediction Unit (64-Entry RAM64M BTB + 256-Entry GShare BHT + 8-Entry FF RAS)
    // -------------------------------------------------------------------------
    bpu u_bpu (
        .clk            (clk),
        .rst            (rst),
        .lookup_btb_idx (bpu_lookup_btb_idx),
        .lookup_btb_tag (bpu_lookup_btb_tag),
        .lookup_bht_pc  (bpu_lookup_bht_pc),
        .pred_out       (bpu_pred),
        .upd_fire       (bpu_upd_fire),
        .upd_pc         (ex_mem1_reg.pc),
        .upd_info       (ex_mem1_reg.bpu_upd),
        .rec_ghr        (bpu_rec_ghr)
    );

    // -------------------------------------------------------------------------
    // Stage 1: IF (Instruction Fetch)
    // -------------------------------------------------------------------------
    if_stage u_if (
        .clk                (clk),
        .rst                (rst),
        .redirect_valid     (redirect_valid),
        .redirect_pc        (redirect_pc),
        .bpu_lookup_btb_idx (bpu_lookup_btb_idx),
        .bpu_lookup_btb_tag (bpu_lookup_btb_tag),
        .bpu_lookup_bht_pc  (bpu_lookup_bht_pc),
        .bpu_pred_in        (bpu_pred),
        .bpu_rec_ghr        (bpu_rec_ghr),
        .id_ready           (id_ready),
        .if_out             (if_out),
        .ibus_req_valid     (ibus_req_valid),
        .ibus_req_ready     (ibus_req_ready),
        .ibus_req_addr      (ibus_req_addr),
        .ibus_rsp_valid     (ibus_rsp_valid),
        .ibus_rsp_rdata     (ibus_rsp_rdata)
    );

    always_ff @(posedge clk) begin
        if (rst || flush_id) begin
            if_id_reg.valid <= 1'b0;
        end else if (id_ready) begin
            if_id_reg <= if_out;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 2: ID (Decode, Register Read & Pre-Computed EX Forwarding Selects)
    // -------------------------------------------------------------------------
    regfile u_regfile (
        .clk    (clk),
        .we     (rf_we),
        .waddr  (rf_waddr),
        .wdata  (rf_wdata),
        .raddr1 (rf_raddr1),
        .raddr2 (rf_raddr2),
        .rdata1 (rf_rdata1),
        .rdata2 (rf_rdata2)
    );

    id_stage u_id (
        .id_in     (if_id_reg),
        .rf_rdata1 (rf_rdata1),
        .rf_rdata2 (rf_rdata2),
        .rf_raddr1 (rf_raddr1),
        .rf_raddr2 (rf_raddr2),
        .id_out    (id_out)
    );

    // Replicated EX forwarding select FFs (equivalent_register_removal = "no" prevents
    // Vivado merging -> guarantees fanout=8 on fwd_a & fanout=16 on fwd_b_alu!)
    (* equivalent_register_removal = "no" *) fwd_sel_e ex_fwd_a_b0, ex_fwd_a_b1, ex_fwd_a_b2, ex_fwd_a_b3;
    (* equivalent_register_removal = "no" *) fwd_sel_e ex_fwd_b_lo, ex_fwd_b_hi;

    always_ff @(posedge clk) begin
        if (ex_ready) begin
            ex_fwd_a_b0 <= id_fwd_a;
            ex_fwd_a_b1 <= id_fwd_a;
            ex_fwd_a_b2 <= id_fwd_a;
            ex_fwd_a_b3 <= id_fwd_a;
            ex_fwd_b_lo <= id_fwd_b_alu;
            ex_fwd_b_hi <= id_fwd_b_alu;
        end else begin
            if ((ex_fwd_a_b0 == FWD_WB) && wb_ready) begin
                ex_fwd_a_b0 <= FWD_NONE;
                ex_fwd_a_b1 <= FWD_NONE;
                ex_fwd_a_b2 <= FWD_NONE;
                ex_fwd_a_b3 <= FWD_NONE;
            end else if ((ex_fwd_a_b0 == FWD_MEM2) && mem2_ready) begin
                ex_fwd_a_b0 <= FWD_WB;
                ex_fwd_a_b1 <= FWD_WB;
                ex_fwd_a_b2 <= FWD_WB;
                ex_fwd_a_b3 <= FWD_WB;
            end else if ((ex_fwd_a_b0 == FWD_MEM1) && mem1_ready) begin
                ex_fwd_a_b0 <= FWD_MEM2;
                ex_fwd_a_b1 <= FWD_MEM2;
                ex_fwd_a_b2 <= FWD_MEM2;
                ex_fwd_a_b3 <= FWD_MEM2;
            end

            if ((ex_fwd_b_lo == FWD_WB) && wb_ready) begin
                ex_fwd_b_lo <= FWD_NONE;
                ex_fwd_b_hi <= FWD_NONE;
            end else if ((ex_fwd_b_lo == FWD_MEM2) && mem2_ready) begin
                ex_fwd_b_lo <= FWD_WB;
                ex_fwd_b_hi <= FWD_WB;
            end else if ((ex_fwd_b_lo == FWD_MEM1) && mem1_ready) begin
                ex_fwd_b_lo <= FWD_MEM2;
                ex_fwd_b_hi <= FWD_MEM2;
            end
        end
    end

    // ID/EX register: ONLY id_ex_reg.valid is gated by rst / redirect_valid / flush_ex!
    // All ~280 payload FFs have CE = ex_ready only (completely removes load_use_hazard
    // from high-fanout CE paths -> cuts 2 LUT levels + 0.7ns route + CE setup penalty!)
    always_ff @(posedge clk) begin
        if (ex_ready) begin
            id_ex_reg             <= id_out;
            id_ex_reg.valid       <= (rst || redirect_valid || flush_ex) ? 1'b0 : id_out.valid;
            id_ex_reg.fwd_b_store <= id_fwd_b_store;
        end else begin
            if (rst || redirect_valid) begin
                id_ex_reg.valid <= 1'b0;
            end
            // Track advancing downstream producers while EX instruction stays frozen
            if ((ex_fwd_a_b0 == FWD_WB) && wb_ready) begin
                id_ex_reg.rs1_or_pc <= mem2_wb_reg.wb_data;
            end
            if ((ex_fwd_b_lo == FWD_WB) && wb_ready) begin
                id_ex_reg.rs2_or_imm <= mem2_wb_reg.wb_data;
            end
            if ((id_ex_reg.fwd_b_store == FWD_WB) && wb_ready) begin
                id_ex_reg.rs2_raw     <= mem2_wb_reg.wb_data;
                id_ex_reg.fwd_b_store <= FWD_NONE;
            end else if ((id_ex_reg.fwd_b_store == FWD_MEM2) && mem2_ready) begin
                id_ex_reg.fwd_b_store <= FWD_WB;
            end else if ((id_ex_reg.fwd_b_store == FWD_MEM1) && mem1_ready) begin
                id_ex_reg.fwd_b_store <= FWD_MEM2;
            end
        end
    end

    // Pipelined DSP48E1 multiplier wires (EX -> MEM1 -> MEM2)
    logic [31:0] mul_op_a, mul_op_b, mul_mem2_res;
    logic        mul_a_signed, mul_b_signed;

    // -------------------------------------------------------------------------
    // Stage 3: EX (Execute, Radix-4 Divider & Branch Verification)
    // -------------------------------------------------------------------------
    ex_stage u_ex (
        .clk           (clk),
        .rst           (rst),
        .ex_in         (id_ex_reg),
        .fwd_a_b0      (ex_fwd_a_b0),
        .fwd_a_b1      (ex_fwd_a_b1),
        .fwd_a_b2      (ex_fwd_a_b2),
        .fwd_a_b3      (ex_fwd_a_b3),
        .fwd_b_lo      (ex_fwd_b_lo),
        .fwd_b_hi      (ex_fwd_b_hi),
        .kill_ex       (kill_ex),
        .mem1_fwd_data (ex_mem1_reg.alu_result),
        .mem2_fwd_data (mem1_mem2_reg.alu_result),
        .wb_fwd_data   (mem2_wb_reg.wb_data),
        .mem1_ready    (mem1_ready),
        .mul_op_a      (mul_op_a),
        .mul_op_b      (mul_op_b),
        .mul_a_signed  (mul_a_signed),
        .mul_b_signed  (mul_b_signed),
        .ex_busy       (ex_busy),
        .ex_out        (ex_out)
    );

    // Zero-Stall 3-Stage Pipelined DSP48E1 Multiplier (1 MUL/cycle throughput!)
    mul_pipe u_mul_pipe (
        .clk         (clk),
        .mem1_ready  (mem1_ready),
        .mem2_ready  (mem2_ready),
        .ex_op_a     (mul_op_a),
        .ex_op_b     (mul_op_b),
        .ex_a_signed (mul_a_signed),
        .ex_b_signed (mul_b_signed),
        .mem2_is_low (mem1_mem2_reg.is_mul_low),
        .mem2_result (mul_mem2_res)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            ex_mem1_reg.valid          <= 1'b0;
            ex_mem1_reg.mem_req_valid  <= 1'b0;
            ex_mem1_reg.redirect_valid <= 1'b0;
            ex_mem1_reg.bpu_upd.valid  <= 1'b0;
        end else if (mem1_ready) begin
            ex_mem1_reg <= ex_out;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 4: MEM1 (D-Bus Request Launch & Registered Redirect Dispatch)
    // -------------------------------------------------------------------------
    mem_stage u_mem1 (
        .mem1_in        (ex_mem1_reg),
        .mem2_ready     (mem2_ready),
        .dbus_req_valid (dbus_req_valid),
        .dbus_req_ready (dbus_req_ready),
        .dbus_req_we    (dbus_req_we),
        .dbus_req_addr  (dbus_req_addr),
        .dbus_req_wdata (dbus_req_wdata),
        .dbus_req_wstrb (dbus_req_wstrb),
        .dbus_req_size  (dbus_req_size),
        .mem1_busy      (mem1_busy),
        .mem1_out       (mem1_out)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            mem1_mem2_reg.valid <= 1'b0;
        end else if (mem2_ready) begin
            mem1_mem2_reg <= mem1_out;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 5: MEM2 (D-Bus Response Capture, Load Alignment & Pipelined MUL Merge)
    // -------------------------------------------------------------------------
    mem2_stage u_mem2 (
        .mem2_in        (mem1_mem2_reg),
        .dbus_rsp_valid (dbus_rsp_valid),
        .dbus_rsp_rdata (dbus_rsp_rdata),
        .mul_result     (mul_mem2_res),
        .mem2_busy      (mem2_busy),
        .mem2_out       (mem2_out)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            mem2_wb_reg.valid <= 1'b0;
        end else if (wb_ready) begin
            mem2_wb_reg <= mem2_out;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 6: WB (Pure Registered RegFile Writeback & DiffTest Commit)
    // -------------------------------------------------------------------------
    wb_stage u_wb (
        .wb_in           (mem2_wb_reg),
        .rf_we           (rf_we),
        .rf_waddr        (rf_waddr),
        .rf_wdata        (rf_wdata),
        .commit_valid    (commit_valid),
        .commit_pc       (commit_pc),
        .commit_inst     (commit_inst),
        .commit_rd_we    (commit_rd_we),
        .commit_rd_addr  (commit_rd_addr),
        .commit_rd_wdata (commit_rd_wdata)
    );

    // -------------------------------------------------------------------------
    // Unified 6-Stage Hazard & Flow Controller
    // -------------------------------------------------------------------------
    hazard_ctrl u_hazard (
        .id_valid         (if_id_reg.valid),
        .ex_valid         (id_ex_reg.valid),
        .mem1_valid       (ex_mem1_reg.valid),
        .mem2_valid       (mem1_mem2_reg.valid),
        .ex_busy          (ex_busy),
        .mem1_busy        (mem1_busy),
        .mem2_busy        (mem2_busy),
        .id_rs1           (id_out.rs1),
        .id_rs2           (id_out.rs2),
        .id_uses_rs1      (id_out.uses_rs1),
        .id_uses_rs2      (id_out.uses_rs2),
        .id_alu_src_a_pc  (id_out.alu_src_a_pc),
        .id_alu_src_b_imm (id_out.alu_src_b_imm),
        .id_is_store      (id_out.is_store),
        .ex_rd            (id_ex_reg.rd),
        .ex_rd_we         (id_ex_reg.rd_we),
        .ex_is_load       (id_ex_reg.is_long_op),
        .mem1_rd          (ex_mem1_reg.rd),
        .mem1_rd_we       (ex_mem1_reg.rd_we),
        .mem1_is_load     (ex_mem1_reg.is_long_op),
        .mem2_rd          (mem1_mem2_reg.rd),
        .mem2_rd_we       (mem1_mem2_reg.rd_we),
        .redirect_valid   (redirect_valid),
        .wb_ready         (wb_ready),
        .mem2_ready       (mem2_ready),
        .mem1_ready       (mem1_ready),
        .ex_ready         (ex_ready),
        .id_ready         (id_ready),
        .kill_ex          (kill_ex),
        .flush_id         (flush_id),
        .flush_ex         (flush_ex),
        .id_fwd_a         (id_fwd_a),
        .id_fwd_b_alu     (id_fwd_b_alu),
        .id_fwd_b_store   (id_fwd_b_store)
    );

endmodule

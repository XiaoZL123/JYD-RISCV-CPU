`timescale 1ns / 1ps
// =============================================================================
// IF Stage — High-Freq Synchronous BRAM + Zero-Bubble BTB/BHT/RAS Prediction
// Dedicated shadow PC index registers isolate BPU RAM64M fanout from pc_reg!
// =============================================================================

module if_stage
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    // Registered redirect from MEM1 stage (pure FF -> cuts EX->IF critical path)
    input  logic        redirect_valid,
    input  logic [31:0] redirect_pc,

    // Branch Predictor Lookup Interface (dedicated low-fanout shadow PC FFs)
    output logic [BTB_IDX_W-1:0] bpu_lookup_btb_idx,
    output logic [BTB_TAG_W-1:0] bpu_lookup_btb_tag,
    output logic [BHT_IDX_W-1:0] bpu_lookup_bht_pc,
    input  bpu_pred_t            bpu_pred_in,
    input  logic [BHT_IDX_W-1:0] bpu_rec_ghr,

    // Downstream handshake (to IF/ID register)
    input  logic        id_ready,
    output if_id_t      if_out,

    // Instruction Bus (synchronous 1-cycle BRAM or multi-cycle I-Cache)
    output logic        ibus_req_valid,
    input  logic        ibus_req_ready,
    output logic [31:0] ibus_req_addr,
    input  logic        ibus_rsp_valid,
    input  logic [31:0] ibus_rsp_rdata
);

    logic [31:0] pc_reg;
    // Dedicated low-fanout shadow copies of pc_reg slices for BPU lookup (>200MHz!)
    (* equivalent_register_removal = "no" *) logic [BTB_IDX_W-1:0] bpu_btb_idx_r;
    (* equivalent_register_removal = "no" *) logic [BTB_TAG_W-1:0] bpu_btb_tag_r;
    (* equivalent_register_removal = "no" *) logic [BHT_IDX_W-1:0] bpu_bht_pc_r;

    logic        inflight_valid;
    logic [31:0] inflight_pc;
    bpu_pred_t   inflight_pred;

    // 1-entry skid buffer captures an in-flight BRAM response if ID stalls
    logic        skid_valid;
    logic [31:0] skid_pc;
    logic [31:0] skid_inst;
    bpu_pred_t   skid_pred;

    // Parallel +4 adders & pre-muxed early non-taken PC keep bpu_pred_in.taken
    // strictly 1 single LUT3 before pc_reg & BPU shadow FFs (>215 MHz closure!)
    logic        can_issue, issue_fire, pc_we;
    (* max_fanout = 12 *) logic use_pred_target;
    logic [31:0] pc_plus4, redirect_plus4, next_pc_final;
    (* keep = "true" *) logic [31:0] next_pc_non_taken;

    // Issue immediately when id_ready=1 even while draining skid buffer (eliminates 1-cycle post-stall bubble!)
    assign can_issue      = redirect_valid || id_ready;
    assign ibus_req_valid = !rst && can_issue;
    assign ibus_req_addr  = redirect_valid ? redirect_pc : pc_reg;
    assign issue_fire     = ibus_req_valid && ibus_req_ready;
    assign pc_we          = issue_fire || redirect_valid;

    assign pc_plus4          = pc_reg      + 32'd4;
    assign redirect_plus4    = redirect_pc + 32'd4;
    assign next_pc_non_taken = redirect_valid ? (ibus_req_ready ? redirect_plus4 : redirect_pc) : pc_plus4;
    assign use_pred_target   = !redirect_valid && bpu_pred_in.taken;
    assign next_pc_final     = use_pred_target ? {bpu_pred_in.target, 2'b00} : next_pc_non_taken;

    // Drive BPU from dedicated shadow FFs (cuts pc_reg fanout from 146 to ~20!)
    assign bpu_lookup_btb_idx = bpu_btb_idx_r;
    assign bpu_lookup_btb_tag = bpu_btb_tag_r;
    assign bpu_lookup_bht_pc  = bpu_bht_pc_r;

    // Conservative prediction packet used for instructions fetched directly on a redirect cycle
    bpu_pred_t redirect_pred_pkt;
    always_comb begin
        redirect_pred_pkt           = '0;
        redirect_pred_pkt.taken     = 1'b0;
        redirect_pred_pkt.target    = 30'd0;
        redirect_pred_pkt.bht_valid = 1'b0;
        redirect_pred_pkt.bht_cnt   = 2'b01;
        redirect_pred_pkt.ghr       = bpu_rec_ghr;
    end

    // Output to IF/ID register
    always_comb begin
        if_out = '0;
        if (!rst && !redirect_valid) begin
            if (skid_valid) begin
                if_out.valid = 1'b1;
                if_out.pc    = skid_pc;
                if_out.inst  = skid_inst;
                if_out.pred  = skid_pred;
            end else if (inflight_valid && ibus_rsp_valid) begin
                if_out.valid = 1'b1;
                if_out.pc    = inflight_pc;
                if_out.inst  = ibus_rsp_rdata;
                if_out.pred  = inflight_pred;
            end
        end
    end

    // Sequential state update
    always_ff @(posedge clk) begin
        if (rst) begin
            pc_reg         <= RESET_PC;
            bpu_btb_idx_r  <= RESET_PC[2 +: BTB_IDX_W];
            bpu_btb_tag_r  <= RESET_PC[2 + BTB_IDX_W +: BTB_TAG_W];
            bpu_bht_pc_r   <= RESET_PC[2 +: BHT_IDX_W];
            inflight_valid <= 1'b0;
            inflight_pc    <= RESET_PC;
            inflight_pred  <= '0;
            skid_valid     <= 1'b0;
            skid_pc        <= RESET_PC;
            skid_inst      <= INST_NOP;
            skid_pred      <= '0;
        end else begin
            // Single unified PC + BPU shadow update (1 LUT3 after bpu_pred_in.taken!)
            if (pc_we) begin
                pc_reg        <= next_pc_final;
                bpu_btb_idx_r <= next_pc_final[2 +: BTB_IDX_W];
                bpu_btb_tag_r <= next_pc_final[2 + BTB_IDX_W +: BTB_TAG_W];
                bpu_bht_pc_r  <= next_pc_final[2 +: BHT_IDX_W];
            end

            // Track issued request -> next cycle's in-flight response
            if (issue_fire) begin
                inflight_valid <= 1'b1;
                inflight_pc    <= ibus_req_addr;
                inflight_pred  <= redirect_valid ? redirect_pred_pkt : bpu_pred_in;
            end else if (redirect_valid) begin
                inflight_valid <= 1'b0;
            end else if (inflight_valid && ibus_rsp_valid) begin
                inflight_valid <= 1'b0;
            end

            // Skid buffer management
            if (redirect_valid) begin
                skid_valid <= 1'b0;
            end else if (skid_valid && id_ready) begin
                skid_valid <= 1'b0;
            end else if (!id_ready && !skid_valid && inflight_valid && ibus_rsp_valid) begin
                skid_valid <= 1'b1;
                skid_pc    <= inflight_pc;
                skid_inst  <= ibus_rsp_rdata;
                skid_pred  <= inflight_pred;
            end
        end
    end

endmodule

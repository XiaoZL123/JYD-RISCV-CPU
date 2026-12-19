`timescale 1ns / 1ps
// =============================================================================
// 200 MHz-Safe Zero-Bubble Branch Prediction Unit (Pure Standard SystemVerilog)
//   - 64-entry Direct-Mapped BTB (single-level RAM64M LUTRAM, NO array reset!)
//     Stores {btype[1:0], tag[15:0], target[29:0]} (48 bits) + 64-bit valid FFs
//   - 256-entry 2-bit Saturating GShare BHT (RAM256X1D, pc[9:2] ^ ghr)
//   - 8-entry Pure-FF Shift-Register RAS (ras[0] = top-of-stack, 0-LUT read!)
//   - ALL stateful updates (BTB, BHT, GHR, RAS) are driven strictly from pure
//     registered EX/MEM1 flip-flops -> ZERO speculative IF->BPU write paths!
// =============================================================================

module bpu
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    // IF-Stage Combinational Prediction Lookup (from dedicated low-fanout PC FFs)
    input  logic [BTB_IDX_W-1:0] lookup_btb_idx,
    input  logic [BTB_TAG_W-1:0] lookup_btb_tag,
    input  logic [BHT_IDX_W-1:0] lookup_bht_pc,
    output bpu_pred_t            pred_out,

    // MEM1-Stage Registered Update (pure FFs — zero combinational EX/IF dependency)
    input  logic                 upd_fire,
    input  logic [31:0]          upd_pc,
    input  bpu_upd_t             upd_info,
    output logic [BHT_IDX_W-1:0] rec_ghr
);

    localparam int BTB_ENTRIES = (1 << BTB_IDX_W);   // 64
    localparam int BHT_ENTRIES = (1 << BHT_IDX_W);   // 256
    localparam int BTB_DATA_W  = 2 + BTB_TAG_W + 30; // 48 bits

    // -------------------------------------------------------------------------
    // Storage Arrays (ZERO reset on memory arrays -> clean Xilinx RAM64M/RAM128!)
    // Split 256-entry BHT into 2x128 banks so bht_msb bank-mux + btb_hit + is_uncond
    // pack into ONE single 5-input LUT5 -> cuts 0.8ns from IF BPU critical path!
    // -------------------------------------------------------------------------
    localparam int BHT_HALF = BHT_ENTRIES / 2; // 128

    (* ram_style = "distributed" *) logic [BTB_DATA_W-1:0] btb_mem [0:BTB_ENTRIES-1];
    (* ram_style = "distributed" *) logic [1:0]            bht_lo  [0:BHT_HALF-1];
    (* ram_style = "distributed" *) logic [1:0]            bht_hi  [0:BHT_HALF-1];

    logic [BTB_ENTRIES-1:0] btb_valid;
    logic [BHT_IDX_W-1:0]   ghr;

    // 8-entry pure-FF shift-register RAS (ras[0] is ALWAYS top of stack -> 0-LUT read!)
    logic [29:0] ras [0:RAS_DEPTH-1];

    initial begin
        for (int i = 0; i < BTB_ENTRIES; i++) btb_mem[i] = '0;
        for (int i = 0; i < BHT_HALF;    i++) begin
            bht_lo[i] = 2'b10; // Weakly Taken default
            bht_hi[i] = 2'b10;
        end
        for (int i = 0; i < RAS_DEPTH;   i++) ras[i]     = '0;
    end

    // -------------------------------------------------------------------------
    // 1. Zero-Cycle IF Prediction Lookup (1-level RAM64M + direct ras[0] FF!)
    // -------------------------------------------------------------------------
    logic [BTB_DATA_W-1:0] rd_btb_raw;
    btb_type_e             rd_btype;
    logic [BTB_TAG_W-1:0]  rd_tag;
    logic [29:0]           rd_target;
    logic                  btb_hit;
    logic                  is_uncond;

    logic [BHT_IDX_W-1:0]  rd_bht_idx;
    logic [1:0]            rd_bht_lo, rd_bht_hi, rd_bht_cnt;

    assign rd_btb_raw = btb_mem[lookup_btb_idx];
    assign rd_btype   = btb_type_e'(rd_btb_raw[BTB_DATA_W-1 -: 2]);
    assign rd_tag     = rd_btb_raw[30 +: BTB_TAG_W];
    assign rd_target  = rd_btb_raw[29:0];
    assign btb_hit    = btb_valid[lookup_btb_idx] && (rd_tag == lookup_btb_tag);
    assign is_uncond  = (rd_btype != BTB_BR);

    assign rd_bht_idx = lookup_bht_pc ^ ghr;
    assign rd_bht_lo  = bht_lo[rd_bht_idx[BHT_IDX_W-2:0]];
    assign rd_bht_hi  = bht_hi[rd_bht_idx[BHT_IDX_W-2:0]];
    assign rd_bht_cnt = rd_bht_idx[BHT_IDX_W-1] ? rd_bht_hi : rd_bht_lo;

    always_comb begin
        // Express taken via taken_hi/taken_lo so Vivado does NOT CSE rd_bht_cnt[1] into
        // a separate LUT4 before taken -> all 5 inputs pack into ONE single LUT5 (+0.8ns!)
        logic taken_lo, taken_hi;
        taken_lo = btb_hit && (is_uncond || rd_bht_lo[1]);
        taken_hi = btb_hit && (is_uncond || rd_bht_hi[1]);
        pred_out.taken     = rd_bht_idx[BHT_IDX_W-1] ? taken_hi : taken_lo;
        pred_out.target    = (rd_btype == BTB_RET) ? ras[0] : rd_target;
        pred_out.bht_valid = 1'b1;
        pred_out.bht_cnt   = rd_bht_cnt;
        pred_out.ghr       = ghr;
    end

    // -------------------------------------------------------------------------
    // 2. Pure Registered MEM1 Update (BTB, BHT, GHR, Shift-Register RAS)
    // -------------------------------------------------------------------------
    logic [BTB_IDX_W-1:0] upd_btb_idx;
    logic [BTB_TAG_W-1:0] upd_btb_tag;
    logic [BHT_IDX_W-1:0] upd_bht_idx;
    logic [1:0]           upd_next_cnt;

    assign upd_btb_idx = upd_pc[2 +: BTB_IDX_W];
    assign upd_btb_tag = upd_pc[2 + BTB_IDX_W +: BTB_TAG_W];
    assign upd_bht_idx = upd_pc[2 +: BHT_IDX_W] ^ upd_info.ghr;
    assign rec_ghr     = (upd_fire && upd_info.is_branch) ? {ghr[BHT_IDX_W-2:0], upd_info.actual_taken} : ghr;

    always_comb begin
        if (!upd_info.bht_valid) begin
            upd_next_cnt = upd_info.actual_taken ? 2'b10 : 2'b01;
        end else if (upd_info.actual_taken) begin
            upd_next_cnt = (upd_info.bht_cnt == 2'b11) ? 2'b11 : (upd_info.bht_cnt + 2'b01);
        end else begin
            upd_next_cnt = (upd_info.bht_cnt == 2'b00) ? 2'b00 : (upd_info.bht_cnt - 2'b01);
        end
    end

    // Synchronous array & shift-register RAS writes (NO reset -> zero fanout overhead)
    always_ff @(posedge clk) begin
        if (upd_fire && upd_info.is_ctrl && upd_info.actual_taken) begin
            btb_mem[upd_btb_idx] <= {upd_info.btype, upd_btb_tag, upd_info.target};
        end
        if (upd_fire && upd_info.is_branch) begin
            if (upd_bht_idx[BHT_IDX_W-1]) begin
                bht_hi[upd_bht_idx[BHT_IDX_W-2:0]] <= upd_next_cnt;
            end else begin
                bht_lo[upd_bht_idx[BHT_IDX_W-2:0]] <= upd_next_cnt;
            end
        end
        if (upd_fire && upd_info.is_ctrl) begin
            if (upd_info.btype == BTB_CALL) begin
                ras[0] <= upd_info.pc_plus4;
                for (int i = 1; i < RAS_DEPTH; i++) begin
                    ras[i] <= ras[i - 1];
                end
            end else if (upd_info.btype == BTB_RET) begin
                for (int i = 0; i < RAS_DEPTH - 1; i++) begin
                    ras[i] <= ras[i + 1];
                end
            end
        end
    end

    // Control registers only (64-bit btb_valid + 8-bit ghr)
    always_ff @(posedge clk) begin
        if (rst) begin
            btb_valid <= '0;
            ghr       <= '0;
        end else begin
            if (upd_fire) begin
                if (upd_info.is_ctrl && upd_info.actual_taken) begin
                    btb_valid[upd_btb_idx] <= 1'b1;
                end else if (!upd_info.is_ctrl && upd_info.pred_taken) begin
                    btb_valid[upd_btb_idx] <= 1'b0;
                end
            end
            if (upd_fire && upd_info.is_branch) begin
                ghr <= {ghr[BHT_IDX_W-2:0], upd_info.actual_taken};
            end
        end
    end

endmodule

`timescale 1ns / 1ps
// =============================================================================
// Hazard & Flow Controller — 6-Stage Unified valid/ready/flush + ID-Stage
// Pre-Computed Forwarding Selects (registered into ID/EX for >200MHz EX!)
// =============================================================================

module hazard_ctrl
    import jyd_pkg::*;
(
    // Stage valid / busy flags
    input  logic       id_valid,
    input  logic       ex_valid,
    input  logic       mem1_valid,
    input  logic       mem2_valid,
    input  logic       ex_busy,
    input  logic       mem1_busy,
    input  logic       mem2_busy,

    // ID decoded source info (for Load-Use AND next-cycle EX forwarding selects!)
    input  logic [4:0] id_rs1,
    input  logic [4:0] id_rs2,
    input  logic       id_uses_rs1,
    input  logic       id_uses_rs2,
    input  logic       id_alu_src_a_pc,
    input  logic       id_alu_src_b_imm,
    input  logic       id_is_store,

    // Producers in EX (becomes MEM1), MEM1 (becomes MEM2), MEM2 (becomes WB)
    input  logic [4:0] ex_rd,
    input  logic       ex_rd_we,
    input  logic       ex_is_load,
    input  logic [4:0] mem1_rd,
    input  logic       mem1_rd_we,
    input  logic       mem1_is_load,
    input  logic [4:0] mem2_rd,
    input  logic       mem2_rd_we,

    // Registered branch / jump redirect fired from MEM1
    input  logic       redirect_valid,

    // Unified pipeline ready & flush outputs
    output logic       wb_ready,
    output logic       mem2_ready,
    output logic       mem1_ready,
    output logic       ex_ready,
    output logic       id_ready,
    output logic       kill_ex,
    output logic       flush_id,
    output logic       flush_ex,

    // Pre-computed forwarding selects to latch into ID/EX pipeline register
    output fwd_sel_e   id_fwd_a,
    output fwd_sel_e   id_fwd_b_alu,
    output fwd_sel_e   id_fwd_b_store
);

    assign kill_ex = redirect_valid;

    // Load-Use hazard: Load in EX or MEM1 writing non-zero rd needed by ID
    // (Simplified without ex_ov gating to cut 2 LUT levels from id_ready -> if_id_reg/CE!)
    logic ex_eff;
    assign ex_eff = ex_valid && !kill_ex;

    logic ex_ld_rs1, ex_ld_rs2;
    logic mem1_ld_rs1, mem1_ld_rs2;
    logic load_use_hazard;

    assign ex_ld_rs1   = ex_eff && ex_is_load && (ex_rd != 5'd0) && id_uses_rs1 && (id_rs1 == ex_rd);
    assign ex_ld_rs2   = ex_eff && ex_is_load && (ex_rd != 5'd0) && id_uses_rs2 && (id_rs2 == ex_rd);

    assign mem1_ld_rs1 = mem1_valid && mem1_is_load && (mem1_rd != 5'd0) && id_uses_rs1 && (id_rs1 == mem1_rd);
    assign mem1_ld_rs2 = mem1_valid && mem1_is_load && (mem1_rd != 5'd0) && id_uses_rs2 && (id_rs2 == mem1_rd);

    assign load_use_hazard = id_valid && (ex_ld_rs1 || ex_ld_rs2 || mem1_ld_rs1 || mem1_ld_rs2);

    // Unified valid/ready backpressure chain
    assign wb_ready   = 1'b1;
    assign mem2_ready = !mem2_valid || (wb_ready   && !mem2_busy);
    assign mem1_ready = !mem1_valid || (mem2_ready && !mem1_busy);
    assign ex_ready   = !ex_valid   || kill_ex     || (mem1_ready && !ex_busy);
    assign id_ready   = !id_valid   || (ex_ready   && !load_use_hazard);

    assign flush_id   = redirect_valid;
    assign flush_ex   = redirect_valid || load_use_hazard;

    // Pre-compute forwarding selects for NEXT cycle when ID instruction enters EX:
    //   current EX   -> next-cycle MEM1 (FWD_MEM1)
    //   current MEM1 -> next-cycle MEM2 (FWD_MEM2)
    //   current MEM2 -> next-cycle WB   (FWD_WB, includes aligned Loads!)
    fwd_sel_e raw_fwd_rs1, raw_fwd_rs2;
    always_comb begin
        if (ex_eff && ex_rd_we && !ex_is_load && (ex_rd != 5'd0) && (ex_rd == id_rs1)) begin
            raw_fwd_rs1 = FWD_MEM1;
        end else if (mem1_valid && mem1_rd_we && !mem1_is_load && (mem1_rd != 5'd0) && (mem1_rd == id_rs1)) begin
            raw_fwd_rs1 = FWD_MEM2;
        end else if (mem2_valid && mem2_rd_we && (mem2_rd != 5'd0) && (mem2_rd == id_rs1)) begin
            raw_fwd_rs1 = FWD_WB;
        end else begin
            raw_fwd_rs1 = FWD_NONE;
        end

        if (ex_eff && ex_rd_we && !ex_is_load && (ex_rd != 5'd0) && (ex_rd == id_rs2)) begin
            raw_fwd_rs2 = FWD_MEM1;
        end else if (mem1_valid && mem1_rd_we && !mem1_is_load && (mem1_rd != 5'd0) && (mem1_rd == id_rs2)) begin
            raw_fwd_rs2 = FWD_MEM2;
        end else if (mem2_valid && mem2_rd_we && (mem2_rd != 5'd0) && (mem2_rd == id_rs2)) begin
            raw_fwd_rs2 = FWD_WB;
        end else begin
            raw_fwd_rs2 = FWD_NONE;
        end
    end

    assign id_fwd_a       = (!id_alu_src_a_pc  && id_uses_rs1) ? raw_fwd_rs1 : FWD_NONE;
    assign id_fwd_b_alu   = (!id_alu_src_b_imm && id_uses_rs2) ? raw_fwd_rs2 : FWD_NONE;
    assign id_fwd_b_store = (id_is_store       && id_uses_rs2) ? raw_fwd_rs2 : FWD_NONE;

endmodule

`timescale 1ns / 1ps
// =============================================================================
// Hazard & Flow Controller — Unified valid/ready/flush + Forwarding + Load-Use
// =============================================================================

module hazard_ctrl
    import jyd_pkg::*;
(
    // Stage valid / busy flags
    input  logic     id_valid,
    input  logic     ex_valid,
    input  logic     mem_valid,
    input  logic     wb_valid,
    input  logic     ex_busy,
    input  logic     mem_busy,
    input  logic     wb_busy,

    // ID source registers (for Load-Use detection)
    input  logic [4:0] id_rs1,
    input  logic [4:0] id_rs2,
    input  logic       id_uses_rs1,
    input  logic       id_uses_rs2,

    // EX registers & Load flag
    input  logic [4:0] ex_rs1,
    input  logic [4:0] ex_rs2,
    input  logic [4:0] ex_rd,
    input  logic       ex_is_load,

    // MEM / WB writeback info (for EX forwarding)
    input  logic [4:0] mem_rd,
    input  logic       mem_rd_we,
    input  logic       mem_is_load,
    input  logic [4:0] wb_rd,
    input  logic       wb_rd_we,

    // Branch / Jump redirect from EX
    input  logic       redirect_valid,

    // Unified pipeline ready & flush outputs
    output logic       wb_ready,
    output logic       mem_ready,
    output logic       ex_ready,
    output logic       id_ready,
    output logic       flush_id,
    output logic       flush_ex,

    // Forwarding selects for EX stage
    output fwd_sel_e   fwd_a,
    output fwd_sel_e   fwd_b
);

    // Load-Use hazard: EX has valid Load writing non-zero rd needed by ID
    logic load_use_hazard;
    assign load_use_hazard = id_valid && ex_valid && ex_is_load && (ex_rd != 5'd0) &&
                             ((id_uses_rs1 && (id_rs1 == ex_rd)) ||
                              (id_uses_rs2 && (id_rs2 == ex_rd)));

    // Unified valid/ready backpressure chain
    assign wb_ready  = !wb_valid  || !wb_busy;
    assign mem_ready = !mem_valid || (wb_ready  && !mem_busy);
    assign ex_ready  = !ex_valid  || (mem_ready && !ex_busy);
    assign id_ready  = !id_valid  || (ex_ready  && !load_use_hazard);

    // Flush wrong-path instruction in ID on EX redirect; insert bubble in EX on Load-Use or redirect
    assign flush_id  = redirect_valid;
    assign flush_ex  = redirect_valid || load_use_hazard;

    // EX operand forwarding (MEM ALU result > WB writeback result > RegFile)
    // Note: Load in MEM has not returned data yet (handled by 1-cycle Load-Use stall -> forwarded from WB)
    always_comb begin
        if (mem_valid && mem_rd_we && !mem_is_load && (mem_rd != 5'd0) && (mem_rd == ex_rs1)) begin
            fwd_a = FWD_MEM;
        end else if (wb_valid && wb_rd_we && (wb_rd != 5'd0) && (wb_rd == ex_rs1)) begin
            fwd_a = FWD_WB;
        end else begin
            fwd_a = FWD_NONE;
        end

        if (mem_valid && mem_rd_we && !mem_is_load && (mem_rd != 5'd0) && (mem_rd == ex_rs2)) begin
            fwd_b = FWD_MEM;
        end else if (wb_valid && wb_rd_we && (wb_rd != 5'd0) && (wb_rd == ex_rs2)) begin
            fwd_b = FWD_WB;
        end else begin
            fwd_b = FWD_NONE;
        end
    end

endmodule

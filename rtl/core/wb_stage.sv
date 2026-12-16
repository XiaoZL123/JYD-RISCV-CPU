`timescale 1ns / 1ps
// =============================================================================
// WB Stage — Pure Registered RegFile Writeback & DiffTest Commit Tap
// =============================================================================

module wb_stage
    import jyd_pkg::*;
(
    input  mem2_wb_t    wb_in,

    output logic        rf_we,
    output logic [4:0]  rf_waddr,
    output logic [31:0] rf_wdata,

    // DiffTest commit tap
    output logic        commit_valid,
    output logic [31:0] commit_pc,
    output logic [31:0] commit_inst,
    output logic        commit_rd_we,
    output logic [4:0]  commit_rd_addr,
    output logic [31:0] commit_rd_wdata
);

    assign rf_we    = wb_in.valid && wb_in.rd_we && (wb_in.rd != 5'd0);
    assign rf_waddr = wb_in.rd;
    assign rf_wdata = wb_in.wb_data;

    assign commit_valid    = wb_in.valid;
    assign commit_pc       = wb_in.pc;
    assign commit_inst     = wb_in.inst;
    assign commit_rd_we    = rf_we;
    assign commit_rd_addr  = rf_waddr;
    assign commit_rd_wdata = rf_wdata;

endmodule

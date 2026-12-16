`timescale 1ns / 1ps
// =============================================================================
// WB Stage — Single-Shift Load Alignment/Extension, RegFile Writeback & Commit
// =============================================================================

module wb_stage
    import jyd_pkg::*;
(
    input  mem_wb_t     wb_in,
    input  logic        dbus_rsp_valid,
    input  logic [31:0] dbus_rsp_rdata,

    output logic        wb_busy,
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

    // Wait if Load response is delayed (e.g., future multi-cycle D-Cache Miss)
    assign wb_busy = wb_in.valid && wb_in.is_load && !dbus_rsp_valid;

    // Single-shift byte/halfword extraction with exact selected-lane sign bit
    logic [7:0]  sel_byte;
    logic [15:0] sel_half;
    logic [31:0] load_data;

    always_comb begin
        unique case (wb_in.byte_off)
            2'b00: sel_byte = dbus_rsp_rdata[7:0];
            2'b01: sel_byte = dbus_rsp_rdata[15:8];
            2'b10: sel_byte = dbus_rsp_rdata[23:16];
            2'b11: sel_byte = dbus_rsp_rdata[31:24];
        endcase

        sel_half = wb_in.byte_off[1] ? dbus_rsp_rdata[31:16] : dbus_rsp_rdata[15:0];

        unique case (wb_in.mem_size)
            MEM_BYTE: load_data = wb_in.mem_unsigned ? {24'd0, sel_byte} : {{24{sel_byte[7]}}, sel_byte};
            MEM_HALF: load_data = wb_in.mem_unsigned ? {16'd0, sel_half} : {{16{sel_half[15]}}, sel_half};
            default:  load_data = dbus_rsp_rdata;
        endcase
    end

    logic        wb_fire;
    logic [31:0] final_wdata;

    assign wb_fire     = wb_in.valid && !wb_busy;
    assign final_wdata = wb_in.is_load ? load_data : wb_in.alu_result;

    assign rf_we    = wb_fire && wb_in.rd_we && (wb_in.rd != 5'd0);
    assign rf_waddr = wb_in.rd;
    assign rf_wdata = final_wdata;

    assign commit_valid    = wb_fire;
    assign commit_pc       = wb_in.pc;
    assign commit_inst     = wb_in.inst;
    assign commit_rd_we    = rf_we;
    assign commit_rd_addr  = rf_waddr;
    assign commit_rd_wdata = rf_wdata;

endmodule

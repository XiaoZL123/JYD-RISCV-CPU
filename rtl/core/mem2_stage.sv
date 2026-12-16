`timescale 1ns / 1ps
// =============================================================================
// MEM2 Stage — D-Bus Load Response Receive & Single-Shift Byte/Half Alignment
// Registers aligned wb_data into MEM2/WB so WB forwarding is 100% pure FF!
// =============================================================================

module mem2_stage
    import jyd_pkg::*;
(
    input  mem1_mem2_t  mem2_in,
    input  logic        dbus_rsp_valid,
    input  logic [31:0] dbus_rsp_rdata,

    output logic        mem2_busy,
    output mem2_wb_t    mem2_out
);

    // Wait if Load response is delayed (e.g., future multi-cycle D-Cache Miss)
    assign mem2_busy = mem2_in.valid && mem2_in.is_load && !dbus_rsp_valid;

    // Single-shift byte/halfword extraction with exact selected-lane sign bit
    logic [7:0]  sel_byte;
    logic [15:0] sel_half;
    logic [31:0] load_data;

    always_comb begin
        unique case (mem2_in.byte_off)
            2'b00: sel_byte = dbus_rsp_rdata[7:0];
            2'b01: sel_byte = dbus_rsp_rdata[15:8];
            2'b10: sel_byte = dbus_rsp_rdata[23:16];
            2'b11: sel_byte = dbus_rsp_rdata[31:24];
        endcase

        sel_half = mem2_in.byte_off[1] ? dbus_rsp_rdata[31:16] : dbus_rsp_rdata[15:0];

        unique case (mem2_in.mem_size)
            MEM_BYTE: load_data = mem2_in.mem_unsigned ? {24'd0, sel_byte} : {{24{sel_byte[7]}}, sel_byte};
            MEM_HALF: load_data = mem2_in.mem_unsigned ? {16'd0, sel_half} : {{16{sel_half[15]}}, sel_half};
            default:  load_data = dbus_rsp_rdata;
        endcase
    end

    always_comb begin
        mem2_out = '0;
        mem2_out.valid     = mem2_in.valid && !mem2_busy;
        mem2_out.pc        = mem2_in.pc;
        mem2_out.inst      = mem2_in.inst;
        mem2_out.rd        = mem2_in.rd;
        mem2_out.rd_we     = mem2_in.rd_we;
        mem2_out.wb_data   = mem2_in.is_load ? load_data : mem2_in.alu_result;
        mem2_out.exc_valid = mem2_in.exc_valid;
        mem2_out.exc_code  = mem2_in.exc_code;
    end

endmodule

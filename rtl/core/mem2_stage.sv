`timescale 1ns / 1ps
// =============================================================================
// MEM2 Stage — D-Bus Load Response Receive & Fast 2-Level Byte/Half Alignment
// Exploits RV32I alignment invariants + per-byte-lane sign-bit replication
// (fanout 8 instead of 25) for clean >200 MHz timing closure with real PLL!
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

    logic [7:0]  sel_byte;
    logic [7:0]  sel_half_hi;
    logic        is_byte, is_half;
    logic [31:0] load_data;

    // Replicate sign bits per byte lane (fanout=8 each instead of 25/16)
    (* keep = "true" *) logic byte_sign_b1, byte_sign_b2, byte_sign_b3;
    (* keep = "true" *) logic half_sign_b2, half_sign_b3;

    assign is_byte = (mem2_in.mem_size == MEM_BYTE);
    assign is_half = (mem2_in.mem_size == MEM_HALF);

    always_comb begin
        unique case (mem2_in.byte_off)
            2'b00: sel_byte = dbus_rsp_rdata[7:0];
            2'b01: sel_byte = dbus_rsp_rdata[15:8];
            2'b10: sel_byte = dbus_rsp_rdata[23:16];
            2'b11: sel_byte = dbus_rsp_rdata[31:24];
        endcase

        sel_half_hi = mem2_in.byte_off[1] ? dbus_rsp_rdata[31:24] : dbus_rsp_rdata[15:8];

        byte_sign_b1 = !mem2_in.mem_unsigned && sel_byte[7];
        byte_sign_b2 = !mem2_in.mem_unsigned && sel_byte[7];
        byte_sign_b3 = !mem2_in.mem_unsigned && sel_byte[7];

        half_sign_b2 = !mem2_in.mem_unsigned && sel_half_hi[7];
        half_sign_b3 = !mem2_in.mem_unsigned && sel_half_hi[7];

        load_data[7:0]   = sel_byte;
        load_data[15:8]  = is_byte ? {8{byte_sign_b1}} : sel_half_hi;
        load_data[23:16] = is_byte ? {8{byte_sign_b2}} :
                           is_half ? {8{half_sign_b2}} : dbus_rsp_rdata[23:16];
        load_data[31:24] = is_byte ? {8{byte_sign_b3}} :
                           is_half ? {8{half_sign_b3}} : dbus_rsp_rdata[31:24];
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

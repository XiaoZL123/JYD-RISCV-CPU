`timescale 1ns / 1ps
// =============================================================================
// MEM2 Stage — 220 MHz+ Load Alignment + Pipelined DSP Multiplier Merge
// Uses pre-decoded MEM1/MEM2 sign_sel[1:0] so BOTH LB and LH share ONE 4:1
// sign-bit LUT6, and every output bit [31:8] folds into a single 6-input LUT6!
// =============================================================================

module mem2_stage
    import jyd_pkg::*;
(
    input  mem1_mem2_t  mem2_in,
    input  logic        dbus_rsp_valid,
    input  logic [31:0] dbus_rsp_rdata,
    input  logic [31:0] mul_result,

    output logic        mem2_busy,
    output mem2_wb_t    mem2_out
);

    // Wait if Load response is delayed (e.g., future multi-cycle D-Cache Miss)
    assign mem2_busy = mem2_in.valid && mem2_in.is_load && !dbus_rsp_valid;

    logic [7:0]  sel_byte;
    (* max_fanout = 8 *) logic raw_sign;
    logic [31:0] non_load_data;
    (* keep = "true" *) logic [7:0]  early_b1_data;
    (* keep = "true" *) logic [15:0] early_hi16_data;
    logic [31:0] wb_data_mux;

    // Pre-fold non-load (ALU/MUL) + unsigned-load zero-mask EARLY (in parallel with BRAM!)
    assign non_load_data   = mem2_in.is_mul ? mul_result : mem2_in.alu_result;
    assign early_b1_data   = mem2_in.ld_b1_zero   ? 8'd0  : non_load_data[15:8];
    assign early_hi16_data = mem2_in.ld_hi16_zero ? 16'd0 : non_load_data[31:16];

    always_comb begin
        unique case (mem2_in.byte_off)
            2'b00: sel_byte = dbus_rsp_rdata[7:0];
            2'b01: sel_byte = dbus_rsp_rdata[15:8];
            2'b10: sel_byte = dbus_rsp_rdata[23:16];
            2'b11: sel_byte = dbus_rsp_rdata[31:24];
        endcase

        // Single unified 4:1 LUT6 selects exact sign bit for BOTH LB (00..11) and LH (01/11)
        unique case (mem2_in.sign_sel)
            2'b00: raw_sign = dbus_rsp_rdata[7];
            2'b01: raw_sign = dbus_rsp_rdata[15];
            2'b10: raw_sign = dbus_rsp_rdata[23];
            2'b11: raw_sign = dbus_rsp_rdata[31];
        endcase

        // Byte 0 [7:0]: 4:1 sel_byte + is_load -> LUT6 + MUXF7 (same SLICE, 0ns route!)
        wb_data_mux[7:0] = mem2_in.is_load ? sel_byte : non_load_data[7:0];

        // Byte 1 [15:8]: exact 6-input 4:1 mux -> ONE SINGLE LUT6 (0.105ns)!
        unique case (mem2_in.b1_sel)
            2'b00: wb_data_mux[15:8] = early_b1_data;
            2'b01: wb_data_mux[15:8] = dbus_rsp_rdata[15:8];
            2'b10: wb_data_mux[15:8] = dbus_rsp_rdata[31:24];
            2'b11: wb_data_mux[15:8] = {8{raw_sign}};
        endcase

        // Upper 16 [31:16]: exact 5-input mux -> ONE SINGLE LUT5 (0.105ns)!
        wb_data_mux[31:16] = mem2_in.ld_hi16_sign
                           ? {16{raw_sign}}
                           : (mem2_in.ld_hi16_word ? dbus_rsp_rdata[31:16] : early_hi16_data);
    end

    always_comb begin
        mem2_out = '0;
        mem2_out.valid     = mem2_in.valid && !mem2_busy;
        mem2_out.pc        = mem2_in.pc;
        mem2_out.inst      = mem2_in.inst;
        mem2_out.rd        = mem2_in.rd;
        mem2_out.rd_we     = mem2_in.rd_we;
        mem2_out.wb_data   = wb_data_mux;
        mem2_out.exc_valid = mem2_in.exc_valid;
        mem2_out.exc_code  = mem2_in.exc_code;
    end

endmodule

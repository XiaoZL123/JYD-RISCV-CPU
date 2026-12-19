`timescale 1ns / 1ps
// =============================================================================
// MEM1 Stage — Pure-FF D-Bus Request Launcher (Zero wstrb/wdata LUTs in MEM1!)
// =============================================================================

module mem_stage
    import jyd_pkg::*;
(
    input  ex_mem1_t    mem1_in,
    input  logic        mem2_ready,

    // D-Bus request channel (valid/ready handshake)
    output logic        dbus_req_valid,
    input  logic        dbus_req_ready,
    output logic        dbus_req_we,
    output logic [31:0] dbus_req_addr,
    output logic [31:0] dbus_req_wdata,
    output logic [3:0]  dbus_req_wstrb,
    output logic [1:0]  dbus_req_size,

    output logic        mem1_busy,
    output mem1_mem2_t  mem1_out
);

    // Pure registered D-Bus outputs (mem_req_valid, wdata & wstrb pre-computed in EX!)
    assign dbus_req_valid = mem1_in.mem_req_valid && mem2_ready;
    assign dbus_req_we    = mem1_in.is_store;
    assign dbus_req_addr  = mem1_in.alu_result;
    assign dbus_req_wdata = mem1_in.store_data;
    assign dbus_req_wstrb = mem1_in.dbus_wstrb;
    assign dbus_req_size  = mem1_in.mem_size;

    assign mem1_busy = mem1_in.mem_req_valid && !dbus_req_ready;

    always_comb begin
        mem1_out = '0;
        mem1_out.valid        = mem1_in.valid && !mem1_busy;
        mem1_out.pc           = mem1_in.pc;
        mem1_out.inst         = mem1_in.inst;
        mem1_out.rd           = mem1_in.rd;
        mem1_out.rd_we        = mem1_in.rd_we;
        mem1_out.alu_result   = mem1_in.alu_result;
        mem1_out.byte_off     = mem1_in.alu_result[1:0];
        mem1_out.sign_sel     = (mem1_in.mem_size == MEM_HALF) ? {mem1_in.alu_result[1], 1'b1} : mem1_in.alu_result[1:0];
        // Pre-decode MEM2 byte-1 & upper-16 mux selects so ALL bits [31:8] pack into 1 LUT6/LUT5!
        mem1_out.ld_b1_zero   = mem1_in.is_load && (mem1_in.mem_size == MEM_BYTE) && mem1_in.mem_unsigned;
        mem1_out.ld_hi16_zero = mem1_in.is_load && (mem1_in.mem_size != MEM_WORD) && mem1_in.mem_unsigned;
        mem1_out.ld_hi16_sign = mem1_in.is_load && (mem1_in.mem_size != MEM_WORD) && !mem1_in.mem_unsigned;
        mem1_out.ld_hi16_word = mem1_in.is_load && (mem1_in.mem_size == MEM_WORD);
        if (!mem1_in.is_load || mem1_out.ld_b1_zero) begin
            mem1_out.b1_sel = 2'b00; // non_load_data[15:8] or zero (LBU)
        end else if (mem1_in.mem_size == MEM_BYTE) begin
            mem1_out.b1_sel = 2'b11; // raw_sign (signed LB)
        end else if ((mem1_in.mem_size == MEM_HALF) && mem1_in.alu_result[1]) begin
            mem1_out.b1_sel = 2'b10; // dbus_rsp_rdata[31:24] (upper LH/LHU)
        end else begin
            mem1_out.b1_sel = 2'b01; // dbus_rsp_rdata[15:8] (LW or lower LH/LHU)
        end
        mem1_out.is_load      = mem1_in.is_load;
        mem1_out.is_mul       = mem1_in.is_mul;
        mem1_out.is_mul_low   = mem1_in.is_mul_low;
        mem1_out.mem_size     = mem1_in.mem_size;
        mem1_out.mem_unsigned = mem1_in.mem_unsigned;
        mem1_out.exc_valid    = mem1_in.exc_valid;
        mem1_out.exc_code     = mem1_in.exc_code;
    end

endmodule

`timescale 1ns / 1ps
// =============================================================================
// MEM1 Stage — Registered D-Bus Request Launcher (Native 4-bit wstrb[3:0])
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

    logic       is_mem_op;
    logic [1:0] byte_off;

    assign is_mem_op = mem1_in.valid && (mem1_in.is_load || mem1_in.is_store);
    assign byte_off  = mem1_in.alu_result[1:0];

    // Only issue D-Bus request when MEM2 can accept the incoming response next cycle
    assign dbus_req_valid = is_mem_op && mem2_ready;
    assign dbus_req_we    = mem1_in.is_store;
    assign dbus_req_addr  = mem1_in.alu_result;
    assign dbus_req_size  = mem1_in.mem_size;

    // Replicate byte/halfword across 32-bit lanes + generate native 4-bit write strobe
    always_comb begin
        unique case (mem1_in.mem_size)
            MEM_BYTE: begin
                dbus_req_wdata = {4{mem1_in.store_data[7:0]}};
                dbus_req_wstrb = 4'b0001 << byte_off;
            end
            MEM_HALF: begin
                dbus_req_wdata = {2{mem1_in.store_data[15:0]}};
                dbus_req_wstrb = byte_off[1] ? 4'b1100 : 4'b0011;
            end
            default: begin
                dbus_req_wdata = mem1_in.store_data;
                dbus_req_wstrb = 4'b1111;
            end
        endcase
    end

    assign mem1_busy = is_mem_op && !dbus_req_ready;

    always_comb begin
        mem1_out = '0;
        mem1_out.valid        = mem1_in.valid && !mem1_busy;
        mem1_out.pc           = mem1_in.pc;
        mem1_out.inst         = mem1_in.inst;
        mem1_out.rd           = mem1_in.rd;
        mem1_out.rd_we        = mem1_in.rd_we;
        mem1_out.alu_result   = mem1_in.alu_result;
        mem1_out.byte_off     = byte_off;
        mem1_out.is_load      = mem1_in.is_load;
        mem1_out.mem_size     = mem1_in.mem_size;
        mem1_out.mem_unsigned = mem1_in.mem_unsigned;
        mem1_out.exc_valid    = mem1_in.exc_valid;
        mem1_out.exc_code     = mem1_in.exc_code;
    end

endmodule

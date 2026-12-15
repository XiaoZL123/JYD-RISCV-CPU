`timescale 1ns / 1ps
// =============================================================================
// MEM Stage — Registered D-Bus Request Launcher (Native 4-bit wstrb[3:0])
// =============================================================================

module mem_stage
    import jyd_pkg::*;
(
    input  ex_mem_t     mem_in,
    input  logic        wb_ready,

    // D-Bus request channel (valid/ready handshake)
    output logic        dbus_req_valid,
    input  logic        dbus_req_ready,
    output logic        dbus_req_we,
    output logic [31:0] dbus_req_addr,
    output logic [31:0] dbus_req_wdata,
    output logic [3:0]  dbus_req_wstrb,
    output logic [1:0]  dbus_req_size,

    output logic        mem_busy,
    output mem_wb_t     mem_out
);

    logic       is_mem_op;
    logic [1:0] byte_off;

    assign is_mem_op = mem_in.valid && (mem_in.is_load || mem_in.is_store);
    assign byte_off  = mem_in.alu_result[1:0];

    // Only issue D-Bus request when WB can accept the incoming response next cycle
    assign dbus_req_valid = is_mem_op && wb_ready;
    assign dbus_req_we    = mem_in.is_store;
    assign dbus_req_addr  = mem_in.alu_result;
    assign dbus_req_size  = mem_in.mem_size;

    // Replicate byte/halfword across 32-bit lanes + generate native 4-bit write strobe
    always_comb begin
        unique case (mem_in.mem_size)
            MEM_BYTE: begin
                dbus_req_wdata = {4{mem_in.store_data[7:0]}};
                dbus_req_wstrb = 4'b0001 << byte_off;
            end
            MEM_HALF: begin
                dbus_req_wdata = {2{mem_in.store_data[15:0]}};
                dbus_req_wstrb = byte_off[1] ? 4'b1100 : 4'b0011;
            end
            default: begin
                dbus_req_wdata = mem_in.store_data;
                dbus_req_wstrb = 4'b1111;
            end
        endcase
    end

    // Stall MEM if bus slave cannot accept request yet
    assign mem_busy = is_mem_op && !dbus_req_ready;

    always_comb begin
        mem_out = '0;
        mem_out.valid        = mem_in.valid && !mem_busy;
        mem_out.pc           = mem_in.pc;
        mem_out.inst         = mem_in.inst;
        mem_out.rd           = mem_in.rd;
        mem_out.rd_we        = mem_in.rd_we;
        mem_out.alu_result   = mem_in.alu_result;
        mem_out.byte_off     = byte_off;
        mem_out.is_load      = mem_in.is_load;
        mem_out.mem_size     = mem_in.mem_size;
        mem_out.mem_unsigned = mem_in.mem_unsigned;
        mem_out.exc_valid    = mem_in.exc_valid;
        mem_out.exc_code     = mem_in.exc_code;
    end

endmodule

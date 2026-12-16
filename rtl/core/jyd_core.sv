`timescale 1ns / 1ps
// =============================================================================
// JYD-RISCV-CPU Top-Level Pure Core (5-Stage Pipelined RV32I, High-Freq Ready)
// Pure standard SystemVerilog — ZERO Vivado IP / board pin dependencies.
// =============================================================================

module jyd_core
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    // Instruction Bus (valid/ready handshake)
    output logic        ibus_req_valid,
    input  logic        ibus_req_ready,
    output logic [31:0] ibus_req_addr,
    input  logic        ibus_rsp_valid,
    input  logic [31:0] ibus_rsp_rdata,

    // Data Bus (valid/ready handshake, native 4-bit byte strobe)
    output logic        dbus_req_valid,
    input  logic        dbus_req_ready,
    output logic        dbus_req_we,
    output logic [31:0] dbus_req_addr,
    output logic [31:0] dbus_req_wdata,
    output logic [3:0]  dbus_req_wstrb,
    output logic [1:0]  dbus_req_size,
    input  logic        dbus_rsp_valid,
    input  logic [31:0] dbus_rsp_rdata,

    // DiffTest Commit Observation Ports
    output logic        commit_valid,
    output logic [31:0] commit_pc,
    output logic [31:0] commit_inst,
    output logic        commit_rd_we,
    output logic [4:0]  commit_rd_addr,
    output logic [31:0] commit_rd_wdata
);

    // Stage packets & inter-stage pipeline registers
    if_id_t  if_out,  if_id_reg;
    id_ex_t  id_out,  id_ex_reg;
    ex_mem_t ex_out,  ex_mem_reg;
    mem_wb_t mem_out, mem_wb_reg;

    // Control & handshake signals
    logic        wb_ready, mem_ready, ex_ready, id_ready;
    logic        ex_busy, mem_busy, wb_busy;
    logic        flush_id, flush_ex;
    logic        redirect_valid;
    logic [31:0] redirect_pc;
    fwd_sel_e    fwd_a, fwd_b;

    // Register file wires
    logic [4:0]  rf_raddr1, rf_raddr2, rf_waddr;
    logic [31:0] rf_rdata1, rf_rdata2, rf_wdata;
    logic        rf_we;

    // -------------------------------------------------------------------------
    // Stage 1: IF (Instruction Fetch)
    // -------------------------------------------------------------------------
    if_stage u_if (
        .clk            (clk),
        .rst            (rst),
        .redirect_valid (redirect_valid),
        .redirect_pc    (redirect_pc),
        .id_ready       (id_ready),
        .if_out         (if_out),
        .ibus_req_valid (ibus_req_valid),
        .ibus_req_ready (ibus_req_ready),
        .ibus_req_addr  (ibus_req_addr),
        .ibus_rsp_valid (ibus_rsp_valid),
        .ibus_rsp_rdata (ibus_rsp_rdata)
    );

    // IF/ID pipeline register (sync reset on valid control bit)
    always_ff @(posedge clk) begin
        if (rst || flush_id) begin
            if_id_reg.valid <= 1'b0;
        end else if (id_ready) begin
            if_id_reg <= if_out;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 2: ID (Decode & Register File Read)
    // -------------------------------------------------------------------------
    regfile u_regfile (
        .clk    (clk),
        .we     (rf_we),
        .waddr  (rf_waddr),
        .wdata  (rf_wdata),
        .raddr1 (rf_raddr1),
        .raddr2 (rf_raddr2),
        .rdata1 (rf_rdata1),
        .rdata2 (rf_rdata2)
    );

    id_stage u_id (
        .id_in     (if_id_reg),
        .rf_rdata1 (rf_rdata1),
        .rf_rdata2 (rf_rdata2),
        .rf_raddr1 (rf_raddr1),
        .rf_raddr2 (rf_raddr2),
        .id_out    (id_out)
    );

    // ID/EX pipeline register
    always_ff @(posedge clk) begin
        if (rst) begin
            id_ex_reg.valid <= 1'b0;
        end else if (ex_ready) begin
            if (flush_ex) begin
                id_ex_reg.valid <= 1'b0;
            end else begin
                id_ex_reg <= id_out;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Stage 3: EX (Execute & Branch Resolution)
    // -------------------------------------------------------------------------
    ex_stage u_ex (
        .clk            (clk),
        .rst            (rst),
        .ex_in          (id_ex_reg),
        .fwd_a          (fwd_a),
        .fwd_b          (fwd_b),
        .mem_fwd_data   (ex_mem_reg.alu_result),
        .wb_fwd_data    (rf_wdata),
        .mem_ready      (mem_ready),
        .ex_busy        (ex_busy),
        .redirect_valid (redirect_valid),
        .redirect_pc    (redirect_pc),
        .ex_out         (ex_out)
    );

    // EX/MEM pipeline register
    always_ff @(posedge clk) begin
        if (rst) begin
            ex_mem_reg.valid <= 1'b0;
        end else if (mem_ready) begin
            ex_mem_reg <= ex_out;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 4: MEM (Memory Request Launch)
    // -------------------------------------------------------------------------
    mem_stage u_mem (
        .mem_in         (ex_mem_reg),
        .wb_ready       (wb_ready),
        .dbus_req_valid (dbus_req_valid),
        .dbus_req_ready (dbus_req_ready),
        .dbus_req_we    (dbus_req_we),
        .dbus_req_addr  (dbus_req_addr),
        .dbus_req_wdata (dbus_req_wdata),
        .dbus_req_wstrb (dbus_req_wstrb),
        .dbus_req_size  (dbus_req_size),
        .mem_busy       (mem_busy),
        .mem_out        (mem_out)
    );

    // MEM/WB pipeline register
    always_ff @(posedge clk) begin
        if (rst) begin
            mem_wb_reg.valid <= 1'b0;
        end else if (wb_ready) begin
            mem_wb_reg <= mem_out;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 5: WB (Load Alignment, RegFile Writeback & DiffTest Commit)
    // -------------------------------------------------------------------------
    wb_stage u_wb (
        .wb_in           (mem_wb_reg),
        .dbus_rsp_valid  (dbus_rsp_valid),
        .dbus_rsp_rdata  (dbus_rsp_rdata),
        .wb_busy         (wb_busy),
        .rf_we           (rf_we),
        .rf_waddr        (rf_waddr),
        .rf_wdata        (rf_wdata),
        .commit_valid    (commit_valid),
        .commit_pc       (commit_pc),
        .commit_inst     (commit_inst),
        .commit_rd_we    (commit_rd_we),
        .commit_rd_addr  (commit_rd_addr),
        .commit_rd_wdata (commit_rd_wdata)
    );

    // -------------------------------------------------------------------------
    // Unified Hazard & Flow Controller
    // -------------------------------------------------------------------------
    hazard_ctrl u_hazard (
        .id_valid       (if_id_reg.valid),
        .ex_valid       (id_ex_reg.valid),
        .mem_valid      (ex_mem_reg.valid),
        .wb_valid       (mem_wb_reg.valid),
        .ex_busy        (ex_busy),
        .mem_busy       (mem_busy),
        .wb_busy        (wb_busy),
        .id_rs1         (id_out.rs1),
        .id_rs2         (id_out.rs2),
        .id_uses_rs1    (id_out.uses_rs1),
        .id_uses_rs2    (id_out.uses_rs2),
        .ex_rs1         (id_ex_reg.rs1),
        .ex_rs2         (id_ex_reg.rs2),
        .ex_rd          (id_ex_reg.rd),
        .ex_is_load     (id_ex_reg.is_load),
        .mem_rd         (ex_mem_reg.rd),
        .mem_rd_we      (ex_mem_reg.rd_we),
        .mem_is_load    (ex_mem_reg.is_load),
        .wb_rd          (mem_wb_reg.rd),
        .wb_rd_we       (mem_wb_reg.rd_we),
        .redirect_valid (redirect_valid),
        .wb_ready       (wb_ready),
        .mem_ready      (mem_ready),
        .ex_ready       (ex_ready),
        .id_ready       (id_ready),
        .flush_id       (flush_id),
        .flush_ex       (flush_ex),
        .fwd_a          (fwd_a),
        .fwd_b          (fwd_b)
    );

endmodule

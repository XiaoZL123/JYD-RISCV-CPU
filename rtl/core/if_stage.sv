`timescale 1ns / 1ps
// =============================================================================
// IF Stage — High-Freq Synchronous BRAM / I-Cache Ready + Parallel PC+4 Adders
// =============================================================================

module if_stage
    import jyd_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    // Registered redirect from MEM1 stage (pure FF -> cuts EX->IF critical path)
    input  logic        redirect_valid,
    input  logic [31:0] redirect_pc,

    // Downstream handshake (to IF/ID register)
    input  logic        id_ready,
    output if_id_t      if_out,

    // Instruction Bus (synchronous 1-cycle BRAM or multi-cycle I-Cache)
    output logic        ibus_req_valid,
    input  logic        ibus_req_ready,
    output logic [31:0] ibus_req_addr,
    input  logic        ibus_rsp_valid,
    input  logic [31:0] ibus_rsp_rdata
);

    logic [31:0] pc_reg;
    logic        inflight_valid;
    logic [31:0] inflight_pc;

    // 1-entry skid buffer captures an in-flight BRAM response if ID stalls
    logic        skid_valid;
    logic [31:0] skid_pc;
    logic [31:0] skid_inst;

    // Parallel +4 adders keep redirect mux AFTER carry chains (200MHz+ friendly)
    logic [31:0] pc_plus4, redirect_plus4, next_pc_after_issue;
    assign pc_plus4            = pc_reg      + 32'd4;
    assign redirect_plus4      = redirect_pc + 32'd4;
    assign next_pc_after_issue = redirect_valid ? redirect_plus4 : pc_plus4;

    logic        can_issue;
    assign can_issue      = redirect_valid || (id_ready && !skid_valid);
    assign ibus_req_valid = !rst && can_issue;
    assign ibus_req_addr  = redirect_valid ? redirect_pc : pc_reg;

    // Output to IF/ID register
    always_comb begin
        if_out = '0;
        if (!rst && !redirect_valid) begin
            if (skid_valid) begin
                if_out.valid = 1'b1;
                if_out.pc    = skid_pc;
                if_out.inst  = skid_inst;
            end else if (inflight_valid && ibus_rsp_valid) begin
                if_out.valid = 1'b1;
                if_out.pc    = inflight_pc;
                if_out.inst  = ibus_rsp_rdata;
            end
        end
    end

    // Sequential state update
    always_ff @(posedge clk) begin
        if (rst) begin
            pc_reg         <= RESET_PC;
            inflight_valid <= 1'b0;
            inflight_pc    <= RESET_PC;
            skid_valid     <= 1'b0;
            skid_pc        <= RESET_PC;
            skid_inst      <= INST_NOP;
        end else begin
            // Track issued request -> next cycle's in-flight response
            if (ibus_req_valid && ibus_req_ready) begin
                inflight_valid <= 1'b1;
                inflight_pc    <= ibus_req_addr;
                pc_reg         <= next_pc_after_issue;
            end else if (redirect_valid) begin
                inflight_valid <= 1'b0;
                pc_reg         <= redirect_pc;
            end else if (inflight_valid && ibus_rsp_valid) begin
                inflight_valid <= 1'b0;
            end

            // Skid buffer management
            if (redirect_valid) begin
                skid_valid <= 1'b0;
            end else if (skid_valid && id_ready) begin
                skid_valid <= 1'b0;
            end else if (!id_ready && !skid_valid && inflight_valid && ibus_rsp_valid) begin
                skid_valid <= 1'b1;
                skid_pc    <= inflight_pc;
                skid_inst  <= ibus_rsp_rdata;
            end
        end
    end

endmodule

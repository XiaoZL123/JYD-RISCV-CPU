`timescale 1ns / 1ps
// =============================================================================
// AX7020 (xc7z020clg400-2) Pure-PL Timing & Resource Benchmark Shell
// Pairs jyd_core with real synchronous BRAM IROM (64KB) + 4-bit byte-write
// synchronous BRAM DRAM (256KB) + MMIO registers for truthful Vivado Fmax.
// =============================================================================

module ax7020_bench_top (
    input  logic        clk,
    input  logic        rst,
    output logic [31:0] led_out,
    output logic [31:0] seg_out
);

    logic        ibus_req_valid;
    logic        ibus_req_ready;
    logic [31:0] ibus_req_addr;
    logic        ibus_rsp_valid;
    logic [31:0] ibus_rsp_rdata;

    logic        dbus_req_valid;
    logic        dbus_req_ready;
    logic        dbus_req_we;
    logic [31:0] dbus_req_addr;
    logic [31:0] dbus_req_wdata;
    logic [3:0]  dbus_req_wstrb;
    logic [1:0]  dbus_req_size;
    logic        dbus_rsp_valid;
    logic [31:0] dbus_rsp_rdata;

    // -------------------------------------------------------------------------
    // 64 KB Synchronous Block RAM IROM (16384 x 32-bit) — No reset on array!
    // -------------------------------------------------------------------------
    (* ram_style = "block" *) logic [31:0] irom_mem [0:16383];
    initial begin
        $readmemh("irom_init.hex", irom_mem);
    end

    assign ibus_req_ready = 1'b1;
    always_ff @(posedge clk) begin
        ibus_rsp_valid <= !rst && ibus_req_valid;
        ibus_rsp_rdata <= irom_mem[ibus_req_addr[15:2]];
    end

    // -------------------------------------------------------------------------
    // 256 KB Synchronous Block RAM DRAM — Split into TWO un-cascaded 128 KB
    // banks (32768 x 8 per byte lane -> 64x standalone RAMB36E1, ZERO cascade!).
    // Eliminates RAMB36E1 CASCADEOUTA penalty (2.88 ns -> 2.12 ns, 1-cycle latency).
    // -------------------------------------------------------------------------
    (* ram_style = "block" *) logic [7:0] dram0_b0 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram0_b1 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram0_b2 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram0_b3 [0:32767];

    (* ram_style = "block" *) logic [7:0] dram1_b0 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram1_b1 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram1_b2 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram1_b3 [0:32767];

    logic        is_dram_req, is_mmio_req;
    logic        dram_bank;
    logic [14:0] dram_widx;
    assign is_dram_req    = (dbus_req_addr[31:18] == 14'b1000_0000_0001_00); // 0x8010_0000..0x8013_FFFF
    assign is_mmio_req    = (dbus_req_addr[31:16] == 16'h8020);
    assign dram_bank      = dbus_req_addr[17];
    assign dram_widx      = dbus_req_addr[16:2];
    assign dbus_req_ready = 1'b1;

    logic [31:0] dram0_rdata_r, dram1_rdata_r, dram_rdata_r;
    logic [31:0] mmio_rdata_r;
    logic        rsp_bank_r;
    logic        rsp_from_mmio_r;
    logic [31:0] led_reg, seg_reg, cnt_reg;

    // Clean 2-LUT write-enable decode with max_fanout=6 (allows local replication next to each BRAM!)
    (* max_fanout = 6 *) logic dram_hi0, dram_hi1, dram_wr_en;
    assign dram_hi0   = (dbus_req_addr[31:26] == 6'b1000_00);
    assign dram_hi1   = (dbus_req_addr[25:20] == 6'b00_0001);
    assign dram_wr_en = (dbus_req_addr[19:18] == 2'b00) && dbus_req_valid && dbus_req_we;

    logic dram0_we_b0, dram0_we_b1, dram0_we_b2, dram0_we_b3;
    logic dram1_we_b0, dram1_we_b1, dram1_we_b2, dram1_we_b3;
    assign dram0_we_b0 = dram_hi0 && dram_hi1 && dram_wr_en && !dram_bank && dbus_req_wstrb[0];
    assign dram0_we_b1 = dram_hi0 && dram_hi1 && dram_wr_en && !dram_bank && dbus_req_wstrb[1];
    assign dram0_we_b2 = dram_hi0 && dram_hi1 && dram_wr_en && !dram_bank && dbus_req_wstrb[2];
    assign dram0_we_b3 = dram_hi0 && dram_hi1 && dram_wr_en && !dram_bank && dbus_req_wstrb[3];
    assign dram1_we_b0 = dram_hi0 && dram_hi1 && dram_wr_en &&  dram_bank && dbus_req_wstrb[0];
    assign dram1_we_b1 = dram_hi0 && dram_hi1 && dram_wr_en &&  dram_bank && dbus_req_wstrb[1];
    assign dram1_we_b2 = dram_hi0 && dram_hi1 && dram_wr_en &&  dram_bank && dbus_req_wstrb[2];
    assign dram1_we_b3 = dram_hi0 && dram_hi1 && dram_wr_en &&  dram_bank && dbus_req_wstrb[3];

    always_ff @(posedge clk) begin
        if (dram0_we_b0) dram0_b0[dram_widx] <= dbus_req_wdata[7:0];
        if (dram0_we_b1) dram0_b1[dram_widx] <= dbus_req_wdata[15:8];
        if (dram0_we_b2) dram0_b2[dram_widx] <= dbus_req_wdata[23:16];
        if (dram0_we_b3) dram0_b3[dram_widx] <= dbus_req_wdata[31:24];
        dram0_rdata_r <= {
            dram0_b3[dram_widx],
            dram0_b2[dram_widx],
            dram0_b1[dram_widx],
            dram0_b0[dram_widx]
        };
    end

    always_ff @(posedge clk) begin
        if (dram1_we_b0) dram1_b0[dram_widx] <= dbus_req_wdata[7:0];
        if (dram1_we_b1) dram1_b1[dram_widx] <= dbus_req_wdata[15:8];
        if (dram1_we_b2) dram1_b2[dram_widx] <= dbus_req_wdata[23:16];
        if (dram1_we_b3) dram1_b3[dram_widx] <= dbus_req_wdata[31:24];
        dram1_rdata_r <= {
            dram1_b3[dram_widx],
            dram1_b2[dram_widx],
            dram1_b1[dram_widx],
            dram1_b0[dram_widx]
        };
    end

    always_ff @(posedge clk) begin
        if (dbus_req_valid && is_dram_req) begin
            rsp_bank_r <= dram_bank;
        end
    end
    assign dram_rdata_r = rsp_bank_r ? dram1_rdata_r : dram0_rdata_r;

    // Simple MMIO registers (aligned to official JYD 0x8020_xxxx)
    always_ff @(posedge clk) begin
        if (rst) begin
            led_reg         <= 32'd0;
            seg_reg         <= 32'd0;
            cnt_reg         <= 32'd0;
            dbus_rsp_valid  <= 1'b0;
            rsp_from_mmio_r <= 1'b0;
            mmio_rdata_r    <= 32'd0;
        end else begin
            cnt_reg         <= cnt_reg + 32'd1;
            dbus_rsp_valid  <= dbus_req_valid;
            rsp_from_mmio_r <= is_mmio_req;
            if (dbus_req_valid && is_mmio_req) begin
                if (dbus_req_we) begin
                    case (dbus_req_addr[7:0])
                        8'h20: seg_reg <= dbus_req_wdata;
                        8'h40: led_reg <= dbus_req_wdata;
                        default: ;
                    endcase
                end else begin
                    case (dbus_req_addr[7:0])
                        8'h20: mmio_rdata_r <= seg_reg;
                        8'h40: mmio_rdata_r <= led_reg;
                        8'h50: mmio_rdata_r <= cnt_reg;
                        default: mmio_rdata_r <= 32'd0;
                    endcase
                end
            end
        end
    end

    assign dbus_rsp_rdata = rsp_from_mmio_r ? mmio_rdata_r : dram_rdata_r;
    assign led_out        = led_reg;
    assign seg_out        = seg_reg;

    // -------------------------------------------------------------------------
    // Pure RV32I Core Instance
    // -------------------------------------------------------------------------
    jyd_core u_core (
        .clk             (clk),
        .rst             (rst),
        .ibus_req_valid  (ibus_req_valid),
        .ibus_req_ready  (ibus_req_ready),
        .ibus_req_addr   (ibus_req_addr),
        .ibus_rsp_valid  (ibus_rsp_valid),
        .ibus_rsp_rdata  (ibus_rsp_rdata),
        .dbus_req_valid  (dbus_req_valid),
        .dbus_req_ready  (dbus_req_ready),
        .dbus_req_we     (dbus_req_we),
        .dbus_req_addr   (dbus_req_addr),
        .dbus_req_wdata  (dbus_req_wdata),
        .dbus_req_wstrb  (dbus_req_wstrb),
        .dbus_req_size   (dbus_req_size),
        .dbus_rsp_valid  (dbus_rsp_valid),
        .dbus_rsp_rdata  (dbus_rsp_rdata),
        .commit_valid    (),
        .commit_pc       (),
        .commit_inst     (),
        .commit_rd_we    (),
        .commit_rd_addr  (),
        .commit_rd_wdata ()
    );

endmodule

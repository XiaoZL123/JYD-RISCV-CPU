`timescale 1ns / 1ps
// =============================================================================
// ALINX AX7020 (xc7z020clg400-2) Pure-PL On-Board Verification Shell
//
// Features:
//   - 100% Pure PL (no Zynq PS IP, no .xci lock-in)
//   - Configurable clock: 50 MHz direct (U18) or 200 MHz via pure-PL PLLE2_BASE
//     (USE_PLL_200M=1, CLK_FREQ_HZ=200_000_000: 50 MHz * 32 / 8 = 200.000 MHz)
//   - 64 KB sync BRAM IROM + 256 KB 2-Bank un-cascaded sync BRAM DRAM (64x RAMB36E1)
//   - 1-cycle pipelined hardware execution monitor (isolates MEM1 bus at 200 MHz)
//   - 4 onboard active-low PL LEDs (M14, M15, K16, J16) + KEY2..4 inspection modes
//   - Auto-reporting 115200 8N1 UART TX telemetry on J10 Pin 34 (B19)
// =============================================================================

module ax7020_board_top #(
    parameter int unsigned CLK_FREQ_HZ  = 50_000_000,
    parameter int unsigned BAUD_RATE    = 115_200,
    parameter bit          USE_PLL_200M = 1'b0,
    parameter int unsigned PLL_MULT     = 32,          // 50 * 32 / 8 = 200 MHz; 50 * 34 / 8 = 212.5 MHz
    parameter int unsigned PLL_DIV      = 8
) (
    input  logic       sys_clk,    // U18: 50 MHz PL crystal oscillator
    input  logic       key_rst_n,  // N15: PL KEY1 (active-low reset)
    input  logic [2:0] key_n,      // N16/T17/R17: PL KEY2..KEY4 (active-low)
    output logic [3:0] led_n,      // M14/M15/K16/J16: PL LED1..LED4 (active-low)
    output logic       uart_tx     // B19: J10 Pin 34 (3.3V TTL UART TX, 115200 8N1)
);

    // -------------------------------------------------------------------------
    // Clock Generation: Direct 50 MHz or Pure-PL PLLE2_BASE 200.000 MHz
    //   50 MHz * 32 / 1 = 1600 MHz VCO (within xc7z020-2 800..1866 MHz spec)
    //   1600 MHz / 8    = 200.000 MHz (lowest discrete jitter @ high VCO)
    // -------------------------------------------------------------------------
    logic core_clk;
    logic pll_locked;

`ifdef SYNTHESIS
    generate
        if (USE_PLL_200M) begin : gen_pll_200m
            logic clk_in_buf;
            logic pll_fb_unbuf, pll_fb_buf;
            logic clk_200m_unbuf;

            IBUF u_clk_ibuf (
                .I (sys_clk),
                .O (clk_in_buf)
            );

            PLLE2_BASE #(
                .BANDWIDTH          ("OPTIMIZED"),
                .CLKFBOUT_MULT      (PLL_MULT),
                .CLKFBOUT_PHASE     (0.0),
                .CLKIN1_PERIOD      (20.000),
                .CLKOUT0_DIVIDE     (PLL_DIV),
                .CLKOUT0_DUTY_CYCLE (0.5),
                .CLKOUT0_PHASE      (0.0),
                .DIVCLK_DIVIDE      (1),
                .REF_JITTER1        (0.010),
                .STARTUP_WAIT       ("FALSE")
            ) u_pll_200m (
                .CLKIN1   (clk_in_buf),
                .CLKFBIN  (pll_fb_buf),
                .CLKFBOUT (pll_fb_unbuf),
                .CLKOUT0  (clk_200m_unbuf),
                .CLKOUT1  (),
                .CLKOUT2  (),
                .CLKOUT3  (),
                .CLKOUT4  (),
                .CLKOUT5  (),
                .LOCKED   (pll_locked),
                .PWRDWN   (1'b0),
                .RST      (1'b0)
            );

            BUFG u_pll_fb_bufg (
                .I (pll_fb_unbuf),
                .O (pll_fb_buf)
            );

            BUFG u_clk_200m_bufg (
                .I (clk_200m_unbuf),
                .O (core_clk)
            );
        end else begin : gen_clk_50m
            assign core_clk   = sys_clk;
            assign pll_locked = 1'b1;
        end
    endgenerate
`else
    assign core_clk   = sys_clk;
    assign pll_locked = 1'b1;
`endif

    // -------------------------------------------------------------------------
    // Synchronous Reset Generator (PLL Lock + Power-On Reset + Debounced KEY1)
    // Pure registered reset outputs (rst_core_r / rst_shell_r) for 200 MHz timing
    // -------------------------------------------------------------------------
    localparam logic [21:0] BTN_DEBOUNCE_MAX = (CLK_FREQ_HZ >= 150_000_000) ? 22'h3F_FFFF : 22'h0F_FFFF;

    (* ASYNC_REG = "TRUE" *) logic [1:0] lock_sync    = 2'b00;
    (* ASYNC_REG = "TRUE" *) logic [1:0] rst_btn_sync = 2'b00;
    logic [19:0] por_cnt       = 20'd0;
    logic [21:0] btn_cnt       = 22'd0;
    logic        rst_btn_clean = 1'b0;
    logic        por_done;
    logic        locked_sync;
    (* keep = "true" *) logic rst_core_r  = 1'b1;
    (* keep = "true" *) logic rst_shell_r = 1'b1;

    assign locked_sync = lock_sync[1];
    assign por_done    = (por_cnt == 20'h000FF); // Short POR (sim-friendly, ~1.3 us @ 200 MHz)

    always_ff @(posedge core_clk) begin
        lock_sync    <= {lock_sync[0], pll_locked};
        rst_btn_sync <= {rst_btn_sync[0], ~key_rst_n};

        if (!locked_sync) begin
            por_cnt <= 20'd0;
        end else if (!por_done) begin
            por_cnt <= por_cnt + 20'd1;
        end

        // ~20 ms glitch filter for KEY1
        if (rst_btn_sync[1] != rst_btn_clean) begin
            if (btn_cnt == BTN_DEBOUNCE_MAX) begin
                rst_btn_clean <= rst_btn_sync[1];
                btn_cnt       <= 22'd0;
            end else begin
                btn_cnt <= btn_cnt + 22'd1;
            end
        end else begin
            btn_cnt <= 22'd0;
        end

        rst_core_r  <= !locked_sync || !por_done || rst_btn_clean;
        rst_shell_r <= !locked_sync || !por_done || rst_btn_clean;
    end

    // Synchronize KEY2..KEY4 for LED inspection modes
    (* ASYNC_REG = "TRUE" *) logic [2:0] key_sync1, key_sync2;
    always_ff @(posedge core_clk) begin
        key_sync1 <= ~key_n;
        key_sync2 <= key_sync1;
    end

    // -------------------------------------------------------------------------
    // Core Interconnect Signals
    // -------------------------------------------------------------------------
    logic        ibus_req_valid, ibus_req_ready, ibus_rsp_valid;
    logic [31:0] ibus_req_addr,  ibus_rsp_rdata;

    logic        dbus_req_valid, dbus_req_ready, dbus_req_we, dbus_rsp_valid;
    logic [31:0] dbus_req_addr,  dbus_req_wdata, dbus_rsp_rdata;
    logic [3:0]  dbus_req_wstrb;
    logic [1:0]  dbus_req_size;

    logic        commit_valid;
    logic [31:0] commit_pc;

    // -------------------------------------------------------------------------
    // 64 KB Synchronous Block RAM IROM (16384 x 32-bit)
    // -------------------------------------------------------------------------
    (* ram_style = "block" *) logic [31:0] irom_mem [0:16383];
    initial begin
        $readmemh("irom_init.hex", irom_mem);
    end

    assign ibus_req_ready = 1'b1;
    always_ff @(posedge core_clk) begin
        ibus_rsp_valid <= !rst_shell_r && ibus_req_valid;
        // Unconditional sync read (ENARDEN=1) cuts ibus_req_valid -> 16x BRAM EN path!
        ibus_rsp_rdata <= irom_mem[ibus_req_addr[15:2]];
    end

    // -------------------------------------------------------------------------
    // 256 KB Synchronous Block RAM DRAM — TWO un-cascaded 128 KB Banks
    //   Bank 0 (0x8010_0000..0x8011_FFFF): 32768 x 4 byte lanes (32x RAMB36E1)
    //   Bank 1 (0x8012_0000..0x8013_FFFF): 32768 x 4 byte lanes (32x RAMB36E1)
    // Eliminates RAMB36E1 CASCADEOUTA penalty for clean 200 MHz closure!
    // -------------------------------------------------------------------------
    (* ram_style = "block" *) logic [7:0] dram0_b0 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram0_b1 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram0_b2 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram0_b3 [0:32767];

    (* ram_style = "block" *) logic [7:0] dram1_b0 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram1_b1 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram1_b2 [0:32767];
    (* ram_style = "block" *) logic [7:0] dram1_b3 [0:32767];

    initial begin
        $readmemh("dram0_b0.hex", dram0_b0);
        $readmemh("dram0_b1.hex", dram0_b1);
        $readmemh("dram0_b2.hex", dram0_b2);
        $readmemh("dram0_b3.hex", dram0_b3);
        $readmemh("dram1_b0.hex", dram1_b0);
        $readmemh("dram1_b1.hex", dram1_b1);
        $readmemh("dram1_b2.hex", dram1_b2);
        $readmemh("dram1_b3.hex", dram1_b3);
    end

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

    always_ff @(posedge core_clk) begin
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

    always_ff @(posedge core_clk) begin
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

    always_ff @(posedge core_clk) begin
        if (dbus_req_valid && is_dram_req) begin
            rsp_bank_r <= dram_bank;
        end
    end
    assign dram_rdata_r = rsp_bank_r ? dram1_rdata_r : dram0_rdata_r;

    // -------------------------------------------------------------------------
    // MMIO Registers + 1-Cycle Pipelined Verification Snoop & Counters
    // -------------------------------------------------------------------------
    localparam int unsigned CYCLES_PER_MS = CLK_FREQ_HZ / 1000;
    localparam int          HB_BIT        = (CLK_FREQ_HZ >= 150_000_000) ? 26 : 24;
    localparam int          HB_FAST_BIT   = (CLK_FREQ_HZ >= 150_000_000) ? 23 : 21;
    localparam logic [27:0] RPT_MASK      = (CLK_FREQ_HZ >= 150_000_000) ? 28'hFFF_FFFF : 28'h3FF_FFFF;

    logic [31:0] mmio_led, mmio_seg;
    logic        cnt_en;
    logic [17:0] ms_div_cnt;
    logic [31:0] cnt_ms;

    // 1-cycle snoop pipeline isolates 100+ monitor FFs from MEM1 critical path
    logic        snoop_we_r;
    logic [15:0] snoop_widx_r;
    logic [31:0] snoop_wdata_r;

    logic        done_flag, pass_flag, fail_flag;
    logic [31:0] dmem0_val, dmem1_val, tohost_val;
    logic [31:0] run_cycles, retired_insts;
    logic [27:0] heartbeat_cnt;

    logic        sw_uart_valid;
    logic [7:0]  sw_uart_data;
    logic        uart_valid, uart_ready;
    logic [7:0]  uart_data;

    always_ff @(posedge core_clk) begin
        if (rst_shell_r) begin
            mmio_led        <= 32'd0;
            mmio_seg        <= 32'd0;
            cnt_en          <= 1'b0;
            ms_div_cnt      <= 18'd0;
            cnt_ms          <= 32'd0;
            dbus_rsp_valid  <= 1'b0;
            rsp_from_mmio_r <= 1'b0;
            mmio_rdata_r    <= 32'd0;
            snoop_we_r      <= 1'b0;
            snoop_widx_r    <= 16'd0;
            snoop_wdata_r   <= 32'd0;
            done_flag       <= 1'b0;
            pass_flag       <= 1'b0;
            fail_flag       <= 1'b0;
            dmem0_val       <= 32'd0;
            dmem1_val       <= 32'd0;
            tohost_val      <= 32'd0;
            run_cycles      <= 32'd0;
            retired_insts   <= 32'd0;
            heartbeat_cnt   <= 28'd0;
            sw_uart_valid   <= 1'b0;
            sw_uart_data    <= 8'd0;
        end else begin
            heartbeat_cnt   <= heartbeat_cnt + 28'd1;
            dbus_rsp_valid  <= dbus_req_valid;
            rsp_from_mmio_r <= is_mmio_req;
            sw_uart_valid   <= 1'b0;

            // Millisecond counter scaled cleanly to CLK_FREQ_HZ
            if (cnt_en) begin
                if (ms_div_cnt == 18'(CYCLES_PER_MS - 1)) begin
                    ms_div_cnt <= 18'd0;
                    cnt_ms     <= cnt_ms + 32'd1;
                end else begin
                    ms_div_cnt <= ms_div_cnt + 18'd1;
                end
            end

            // Hardware benchmark counters freeze once tohost signals completion
            if (!done_flag) begin
                run_cycles <= run_cycles + 32'd1;
                if (commit_valid) begin
                    retired_insts <= retired_insts + 32'd1;
                end
            end

            // Stage 1: Lightweight snoop tap on full-word DRAM writes
            snoop_we_r    <= dbus_req_valid && is_dram_req && dbus_req_we && (dbus_req_wstrb == 4'b1111);
            snoop_widx_r  <= dbus_req_addr[17:2];
            snoop_wdata_r <= dbus_req_wdata;

            // Stage 2: Decode key DRAM addresses (0x8010_0000, 0x8010_0004, tohost @ 0x8013_FF00)
            if (snoop_we_r) begin
                if (snoop_widx_r == 16'h0000) begin
                    dmem0_val <= snoop_wdata_r;
                end else if (snoop_widx_r == 16'h0001) begin
                    dmem1_val <= snoop_wdata_r;
                end else if ((snoop_widx_r == 16'hFFC0) && !done_flag && (snoop_wdata_r != 32'd0)) begin
                    done_flag  <= 1'b1;
                    tohost_val <= snoop_wdata_r;
                    pass_flag  <= (snoop_wdata_r == 32'd1);
                    fail_flag  <= (snoop_wdata_r != 32'd1);
                end
            end

            // MMIO read/write (0x8020_xxxx)
            if (dbus_req_valid && is_mmio_req) begin
                if (dbus_req_we) begin
                    case (dbus_req_addr[7:0])
                        8'h20: mmio_seg <= dbus_req_wdata;
                        8'h40: mmio_led <= dbus_req_wdata;
                        8'h50: begin
                            if (dbus_req_wdata == 32'h8000_0000)      cnt_en <= 1'b1;
                            else if (dbus_req_wdata == 32'hFFFF_FFFF) cnt_en <= 1'b0;
                        end
                        8'h60: begin
                            sw_uart_valid <= 1'b1;
                            sw_uart_data  <= dbus_req_wdata[7:0];
                        end
                        default: ;
                    endcase
                end else begin
                    case (dbus_req_addr[7:0])
                        8'h10: mmio_rdata_r <= {29'd0, key_sync2};
                        8'h20: mmio_rdata_r <= mmio_seg;
                        8'h40: mmio_rdata_r <= mmio_led;
                        8'h50: mmio_rdata_r <= cnt_ms;
                        8'h64: mmio_rdata_r <= {31'd0, uart_ready};
                        default: mmio_rdata_r <= 32'd0;
                    endcase
                end
            end
        end
    end

    assign dbus_rsp_rdata = rsp_from_mmio_r ? mmio_rdata_r : dram_rdata_r;

    // -------------------------------------------------------------------------
    // Pure RV32IM 6-Stage Core Instance (Zero Vivado IP inside rtl/core/)
    // -------------------------------------------------------------------------
    jyd_core u_core (
        .clk             (core_clk),
        .rst             (rst_core_r),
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
        .commit_valid    (commit_valid),
        .commit_pc       (commit_pc),
        .commit_inst     (),
        .commit_rd_we    (),
        .commit_rd_addr  (),
        .commit_rd_wdata ()
    );

    // -------------------------------------------------------------------------
    // 4 Onboard PL LEDs (Active-Low: 0=ON, 1=OFF)
    //   Default (no KEY pressed):
    //     LED1 (M14): ~1.5 Hz heartbeat
    //     LED2 (M15): PASS (solid ON when tohost == 1)
    //     LED3 (K16): FAIL (solid ON when tohost != 0 && != 1)
    //     LED4 (J16): DONE (solid ON when done; fast blink while executing)
    //   Inspection modes (hold keys):
    //     KEY2        : dmem1_val[3:0]
    //     KEY3        : dmem1_val[7:4]
    //     KEY2 + KEY3 : dmem1_val[11:8]
    //     KEY4        : dmem1_val[15:12]
    //     KEY2 + KEY4 : run_cycles[19:16]  (CoreMark 392,132 cyc = 0x5 -> LED1+LED3)
    //     KEY3 + KEY4 : Clock/PLL status   ({locked_sync, USE_PLL_200M, 2'b00} -> 200M locked = LED4+LED3)
    // -------------------------------------------------------------------------
    logic [3:0] led_active_high;
    always_comb begin
        unique case (key_sync2)
            3'b001:  led_active_high = dmem1_val[3:0];
            3'b010:  led_active_high = dmem1_val[7:4];
            3'b011:  led_active_high = dmem1_val[11:8];
            3'b100:  led_active_high = dmem1_val[15:12];
            3'b101:  led_active_high = run_cycles[19:16];
            3'b110:  led_active_high = {locked_sync, USE_PLL_200M, 2'b00};
            default: led_active_high = {
                done_flag ? 1'b1 : heartbeat_cnt[HB_FAST_BIT],
                fail_flag,
                pass_flag,
                heartbeat_cnt[HB_BIT]
            };
        endcase
    end
    assign led_n = ~led_active_high;

    // -------------------------------------------------------------------------
    // Auto-Reporting UART Telemetry FSM (115200 8N1, repeats every ~1.34s)
    // Format: "JYD PASS CYC=XXXXXXXX RET=XXXXXXXX D1=XXXXXXXX\r\n" (48 bytes)
    // -------------------------------------------------------------------------
    function automatic logic [7:0] hex_ascii(input logic [3:0] nib);
        return (nib < 4'd10) ? (8'h30 + {4'd0, nib}) : (8'h41 + {4'd0, nib - 4'd10});
    endfunction

    logic       rpt_active;
    logic [5:0] rpt_idx;
    logic       done_d1;

    logic [7:0] rpt_char;
    always_comb begin
        case (rpt_idx)
            6'd0:  rpt_char = "J";
            6'd1:  rpt_char = "Y";
            6'd2:  rpt_char = "D";
            6'd3:  rpt_char = " ";
            6'd4:  rpt_char = pass_flag ? "P" : "F";
            6'd5:  rpt_char = "A";
            6'd6:  rpt_char = pass_flag ? "S" : "I";
            6'd7:  rpt_char = pass_flag ? "S" : "L";
            6'd8:  rpt_char = " ";
            6'd9:  rpt_char = "C";
            6'd10: rpt_char = "Y";
            6'd11: rpt_char = "C";
            6'd12: rpt_char = "=";
            6'd13: rpt_char = hex_ascii(run_cycles[31:28]);
            6'd14: rpt_char = hex_ascii(run_cycles[27:24]);
            6'd15: rpt_char = hex_ascii(run_cycles[23:20]);
            6'd16: rpt_char = hex_ascii(run_cycles[19:16]);
            6'd17: rpt_char = hex_ascii(run_cycles[15:12]);
            6'd18: rpt_char = hex_ascii(run_cycles[11:8]);
            6'd19: rpt_char = hex_ascii(run_cycles[7:4]);
            6'd20: rpt_char = hex_ascii(run_cycles[3:0]);
            6'd21: rpt_char = " ";
            6'd22: rpt_char = "R";
            6'd23: rpt_char = "E";
            6'd24: rpt_char = "T";
            6'd25: rpt_char = "=";
            6'd26: rpt_char = hex_ascii(retired_insts[31:28]);
            6'd27: rpt_char = hex_ascii(retired_insts[27:24]);
            6'd28: rpt_char = hex_ascii(retired_insts[23:20]);
            6'd29: rpt_char = hex_ascii(retired_insts[19:16]);
            6'd30: rpt_char = hex_ascii(retired_insts[15:12]);
            6'd31: rpt_char = hex_ascii(retired_insts[11:8]);
            6'd32: rpt_char = hex_ascii(retired_insts[7:4]);
            6'd33: rpt_char = hex_ascii(retired_insts[3:0]);
            6'd34: rpt_char = " ";
            6'd35: rpt_char = "D";
            6'd36: rpt_char = "1";
            6'd37: rpt_char = "=";
            6'd38: rpt_char = hex_ascii(dmem1_val[31:28]);
            6'd39: rpt_char = hex_ascii(dmem1_val[27:24]);
            6'd40: rpt_char = hex_ascii(dmem1_val[23:20]);
            6'd41: rpt_char = hex_ascii(dmem1_val[19:16]);
            6'd42: rpt_char = hex_ascii(dmem1_val[15:12]);
            6'd43: rpt_char = hex_ascii(dmem1_val[11:8]);
            6'd44: rpt_char = hex_ascii(dmem1_val[7:4]);
            6'd45: rpt_char = hex_ascii(dmem1_val[3:0]);
            6'd46: rpt_char = 8'h0D; // '\r'
            6'd47: rpt_char = 8'h0A; // '\n'
            default: rpt_char = 8'h20;
        endcase
    end

    always_ff @(posedge core_clk) begin
        if (rst_shell_r) begin
            done_d1    <= 1'b0;
            rpt_active <= 1'b0;
            rpt_idx    <= 6'd0;
        end else begin
            done_d1 <= done_flag;
            if (!rpt_active) begin
                if ((done_flag && !done_d1) || (done_flag && ((heartbeat_cnt & RPT_MASK) == RPT_MASK))) begin
                    rpt_active <= 1'b1;
                    rpt_idx    <= 6'd0;
                end
            end else if (uart_ready) begin
                if (rpt_idx == 6'd47) begin
                    rpt_active <= 1'b0;
                    rpt_idx    <= 6'd0;
                end else begin
                    rpt_idx <= rpt_idx + 6'd1;
                end
            end
        end
    end

    assign uart_valid = rpt_active ? 1'b1     : sw_uart_valid;
    assign uart_data  = rpt_active ? rpt_char : sw_uart_data;

    uart_tx #(
        .CLK_FREQ_HZ (CLK_FREQ_HZ),
        .BAUD_RATE   (BAUD_RATE)
    ) u_uart_tx (
        .clk      (core_clk),
        .rst      (rst_shell_r),
        .tx_valid (uart_valid),
        .tx_ready (uart_ready),
        .tx_data  (uart_data),
        .tx_pin   (uart_tx)
    );

endmodule

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

#include "Vjyd_core.h"
#include "verilated.h"
#if VM_TRACE
#include "verilated_vcd_c.h"
#endif

static constexpr uint32_t IROM_BASE   = 0x80000000u;
static constexpr uint32_t IROM_WORDS  = 16384u;       // 64 KB
static constexpr uint32_t DRAM_BASE   = 0x80100000u;
static constexpr uint32_t DRAM_WORDS  = 65536u;       // 256 KB
static constexpr uint32_t TOHOST_ADDR = 0x8013FF00u;
static constexpr uint32_t MMIO_BASE   = 0x80200000u;

static bool load_hex(const std::string &path, std::vector<uint32_t> &mem) {
    if (path.empty()) return true;
    std::ifstream f(path);
    if (!f.is_open()) {
        std::cerr << "[TB ERROR] Cannot open hex file: " << path << "\n";
        return false;
    }
    std::string line;
    size_t idx = 0;
    while (std::getline(f, line) && idx < mem.size()) {
        if (line.empty()) continue;
        mem[idx++] = static_cast<uint32_t>(std::stoul(line, nullptr, 16));
    }
    return true;
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);

    std::string irom_path;
    std::string dram_path;
    std::string trace_path;
    std::string vcd_path;
    uint64_t max_cycles = 200000;

    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--irom" && i + 1 < argc) irom_path = argv[++i];
        else if (arg == "--dram" && i + 1 < argc) dram_path = argv[++i];
        else if (arg == "--trace" && i + 1 < argc) trace_path = argv[++i];
        else if (arg == "--vcd" && i + 1 < argc) vcd_path = argv[++i];
        else if (arg == "--max-cycles" && i + 1 < argc) max_cycles = std::stoull(argv[++i]);
    }

    std::vector<uint32_t> irom(IROM_WORDS, 0x00000013u); // NOP fill
    std::vector<uint32_t> dram(DRAM_WORDS, 0x00000000u);

    if (!load_hex(irom_path, irom) || !load_hex(dram_path, dram)) {
        return 2;
    }

    std::ofstream trace_out;
    if (!trace_path.empty()) {
        trace_out.open(trace_path);
        if (!trace_out.is_open()) {
            std::cerr << "[TB ERROR] Cannot open trace output: " << trace_path << "\n";
            return 2;
        }
    }

    Vjyd_core *dut = new Vjyd_core;
#if VM_TRACE
    VerilatedVcdC *tfp = nullptr;
    if (!vcd_path.empty()) {
        Verilated::traceEverOn(true);
        tfp = new VerilatedVcdC;
        dut->trace(tfp, 99);
        tfp->open(vcd_path.c_str());
    }
#endif

    // Synchronous 1-cycle BRAM response registers
    uint8_t  ibus_rsp_v = 0;
    uint32_t ibus_rsp_d = 0x00000013u;
    uint8_t  dbus_rsp_v = 0;
    uint32_t dbus_rsp_d = 0;

    // MMIO registers (aligned with official JYD perip_bridge)
    uint32_t mmio_led = 0;
    uint32_t mmio_seg = 0;
    bool     cnt_en   = false;
    uint64_t cnt_cyc  = 0;

    uint64_t cycles = 0;
    uint64_t retired = 0;
    bool     tohost_written = false;
    uint32_t tohost_val = 0;
    uint64_t post_tohost_cycles = 0;

    auto eval_and_dump = [&](uint64_t t) {
        dut->eval();
#if VM_TRACE
        if (tfp) tfp->dump(t);
#else
        (void)t;
#endif
    };

    // Reset sequence (5 cycles)
    dut->clk = 0;
    dut->rst = 1;
    dut->ibus_req_ready = 1;
    dut->ibus_rsp_valid = 0;
    dut->ibus_rsp_rdata = 0x00000013u;
    dut->dbus_req_ready = 1;
    dut->dbus_rsp_valid = 0;
    dut->dbus_rsp_rdata = 0;

    for (int r = 0; r < 5; ++r) {
        dut->clk = 0; eval_and_dump(cycles * 2);
        dut->clk = 1; eval_and_dump(cycles * 2 + 1);
        ++cycles;
    }
    dut->rst = 0;

    uint64_t run_cycles = 0;
    while (run_cycles < max_cycles) {
        // Drive registered BRAM responses BEFORE posedge so DUT samples them cleanly
        dut->ibus_req_ready = 1;
        dut->ibus_rsp_valid = ibus_rsp_v;
        dut->ibus_rsp_rdata = ibus_rsp_d;
        dut->dbus_req_ready = 1;
        dut->dbus_rsp_valid = dbus_rsp_v;
        dut->dbus_rsp_rdata = dbus_rsp_d;

        dut->clk = 0;
        eval_and_dump(cycles * 2);

        // Capture synchronous memory requests active at posedge
        uint8_t  next_ibus_v = 0;
        uint32_t next_ibus_d = 0x00000013u;
        if (dut->ibus_req_valid && dut->ibus_req_ready) {
            next_ibus_v = 1;
            uint32_t addr = dut->ibus_req_addr;
            if (addr >= IROM_BASE && addr < IROM_BASE + IROM_WORDS * 4u) {
                next_ibus_d = irom[(addr - IROM_BASE) >> 2];
            } else {
                next_ibus_d = 0x00000013u;
            }
        }

        uint8_t  next_dbus_v = 0;
        uint32_t next_dbus_d = 0;
        if (dut->dbus_req_valid && dut->dbus_req_ready) {
            next_dbus_v = 1;
            uint32_t addr  = dut->dbus_req_addr;
            uint32_t wdata = dut->dbus_req_wdata;
            uint8_t  wstrb = dut->dbus_req_wstrb;
            bool     we    = dut->dbus_req_we != 0;

            if (addr >= DRAM_BASE && addr < DRAM_BASE + DRAM_WORDS * 4u) {
                uint32_t widx = (addr - DRAM_BASE) >> 2;
                if (we) {
                    uint32_t cur = dram[widx];
                    if (wstrb & 0x1) cur = (cur & 0xFFFFFF00u) | (wdata & 0x000000FFu);
                    if (wstrb & 0x2) cur = (cur & 0xFFFF00FFu) | (wdata & 0x0000FF00u);
                    if (wstrb & 0x4) cur = (cur & 0xFF00FFFFu) | (wdata & 0x00FF0000u);
                    if (wstrb & 0x8) cur = (cur & 0x00FFFFFFu) | (wdata & 0xFF000000u);
                    dram[widx] = cur;
                    if ((addr & ~3u) == TOHOST_ADDR && !tohost_written && cur != 0) {
                        tohost_written = true;
                        tohost_val = cur;
                    }
                } else {
                    next_dbus_d = dram[widx];
                }
            } else if ((addr & 0xFFFF0000u) == MMIO_BASE) {
                uint32_t off = addr & 0xFFu;
                if (we) {
                    if (off == 0x20) mmio_seg = wdata;
                    else if (off == 0x40) mmio_led = wdata;
                    else if (off == 0x50) {
                        if (wdata == 0x80000000u) cnt_en = true;
                        else if (wdata == 0xFFFFFFFFu) cnt_en = false;
                    }
                } else {
                    if (off == 0x20) next_dbus_d = mmio_seg;
                    else if (off == 0x40) next_dbus_d = mmio_led;
                    else if (off == 0x50) next_dbus_d = static_cast<uint32_t>(cnt_cyc / 200000u);
                }
            }
        }

        if (cnt_en) ++cnt_cyc;

        // Observe committing instruction right BEFORE posedge (exact instant regfile latches rf_wdata)
        if (dut->commit_valid) {
            ++retired;
            if (trace_out.is_open()) {
                trace_out << std::hex << std::setw(8) << std::setfill('0') << dut->commit_pc
                          << " " << std::setw(8) << std::setfill('0') << dut->commit_inst
                          << " " << static_cast<int>(dut->commit_rd_we)
                          << " " << std::dec << static_cast<int>(dut->commit_rd_addr)
                          << " " << std::hex << std::setw(8) << std::setfill('0') << dut->commit_rd_wdata
                          << "\n";
            }
        }

        // Rising edge
        dut->clk = 1;
        eval_and_dump(cycles * 2 + 1);

        // Advance registered BRAM outputs for next cycle
        ibus_rsp_v = next_ibus_v;
        ibus_rsp_d = next_ibus_d;
        dbus_rsp_v = next_dbus_v;
        dbus_rsp_d = next_dbus_d;

        ++cycles;
        ++run_cycles;

        if (tohost_written) {
            ++post_tohost_cycles;
            // Drain 4 cycles so the tohost store instruction itself retires in WB
            if (post_tohost_cycles >= 4) break;
        }
    }

#if VM_TRACE
    if (tfp) { tfp->close(); delete tfp; }
#endif
    delete dut;

    double ipc = (run_cycles > 0) ? (static_cast<double>(retired) / static_cast<double>(run_cycles)) : 0.0;
    if (!tohost_written) {
        std::cerr << "[TB FAIL] Timeout after " << run_cycles << " cycles (retired=" << retired << ")\n";
        return 1;
    }
    if (tohost_val == 1u) {
        std::cout << "[TB PASS] cycles=" << run_cycles
                  << " retired=" << retired
                  << " IPC=" << std::fixed << std::setprecision(3) << ipc
                  << " DMEM[0]=0x" << std::hex << dram[0]
                  << " DMEM[1]=0x" << dram[1] << std::dec << "\n";
        return 0;
    } else {
        std::cerr << "[TB FAIL] tohost=0x" << std::hex << tohost_val
                  << " (errcode=" << std::dec << (tohost_val >> 1) << ")"
                  << " cycles=" << run_cycles << " retired=" << retired << "\n";
        return 1;
    }
}

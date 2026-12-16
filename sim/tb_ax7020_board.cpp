#include <cstdint>
#include <iostream>
#include <string>
#include "Vax7020_board_top.h"
#include "verilated.h"

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    auto *dut = new Vax7020_board_top;

    // 50MHz / 115200 = 434 cycles per UART bit
    constexpr int BIT_CYCLES = 434;
    dut->sys_clk   = 0;
    dut->key_rst_n = 1; // Not pressed
    dut->key_n     = 0x7;

    bool rx_busy = false;
    int  rx_cnt  = 0;
    int  rx_bit  = 0;
    uint8_t rx_byte = 0;
    uint8_t prev_tx = 1;
    std::string uart_out;

    // Run ~300,000 cycles (enough for POR + sum100 + full 48-byte UART banner)
    for (int cyc = 0; cyc < 300000; ++cyc) {
        dut->sys_clk = 0; dut->eval();
        dut->sys_clk = 1; dut->eval();

        uint8_t tx = dut->uart_tx;
        if (!rx_busy) {
            if (prev_tx == 1 && tx == 0) {
                rx_busy = true;
                rx_cnt  = BIT_CYCLES + BIT_CYCLES / 2; // sample middle of bit 0
                rx_bit  = 0;
                rx_byte = 0;
            }
        } else {
            if (--rx_cnt == 0) {
                if (rx_bit < 8) {
                    rx_byte |= (tx << rx_bit);
                    ++rx_bit;
                    rx_cnt = BIT_CYCLES;
                } else {
                    // Stop bit
                    uart_out.push_back(static_cast<char>(rx_byte));
                    rx_busy = false;
                    if (rx_byte == '\n') break;
                }
            }
        }
        prev_tx = tx;
    }

    // Verify LED default mode (PASS=bit1 active-low -> bit1==0, FAIL=bit2 -> bit2==1, DONE=bit3 -> bit3==0)
    uint8_t led_default = (~dut->led_n) & 0xF;
    // Check KEY2..KEY4 nibble inspection of DMEM[1] = 5050 (0x13BA)
    auto read_led_with_key = [&](uint8_t k_pressed_mask) -> uint8_t {
        dut->key_n = (~k_pressed_mask) & 0x7;
        for (int i = 0; i < 4; ++i) {
            dut->sys_clk = 0; dut->eval();
            dut->sys_clk = 1; dut->eval();
        }
        return (~dut->led_n) & 0xF;
    };
    uint8_t nib0 = read_led_with_key(0b001); // 0xA
    uint8_t nib1 = read_led_with_key(0b010); // 0xB
    uint8_t nib2 = read_led_with_key(0b011); // 0x3
    uint8_t nib3 = read_led_with_key(0b100); // 0x1
    uint16_t observed_d1 = (nib3 << 12) | (nib2 << 8) | (nib1 << 4) | nib0;

    std::cout << "[AX7020 BOARD SIM] UART Banner : " << uart_out;
    std::cout << "[AX7020 BOARD SIM] LED Default : 0x" << std::hex << int(led_default)
              << " (PASS=" << ((led_default >> 1) & 1)
              << " FAIL=" << ((led_default >> 2) & 1)
              << " DONE=" << ((led_default >> 3) & 1) << ")\n";
    std::cout << "[AX7020 BOARD SIM] KEY Readout : 0x" << std::hex << observed_d1
              << std::dec << " (" << observed_d1 << ")\n";

    delete dut;
    bool ok = (((led_default >> 1) & 1) == 1) &&
              (((led_default >> 2) & 1) == 0) &&
              (((led_default >> 3) & 1) == 1) &&
              (observed_d1 == 5050) &&
              (uart_out.find("JYD PASS") != std::string::npos) &&
              (uart_out.find("D1=000013BA") != std::string::npos);
    if (!ok) {
        std::cerr << "[AX7020 BOARD SIM] VERIFICATION FAILED!\n";
        return 1;
    }
    std::cout << "[AX7020 BOARD SIM] ALL LED + KEY + UART CHECKS PASSED!\n";
    return 0;
}

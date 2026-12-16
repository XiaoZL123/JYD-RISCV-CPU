# ALINX AX7020 (`xc7z020clg400-2`) 纯 PL 上板验证指南

本目录包含两套纯 PL 外壳（**严禁使用 Zynq PS ARM 核，完全兼容核壳分离规范**）：
1. **`ax7020_bench_top.sv` + `synth_baseline.tcl`**：Out-of-Context 200 MHz 极限主频与资源摸底脚本。
2. **`ax7020_board_top.sv` + `ax7020_board.xdc` + `build_bitstream.tcl` + `program_ax7020.tcl`**：真机上板比特流构建与 JTAG 一键下载套件（50 MHz PL 直驱，自带上电自动复位、BRAM IROM/DRAM 初始化、硬件 PASS/FAIL 监控、LED/按键结果回读与 115200 UART 自动播报）。

## 1. 硬件引脚分配（对照黑金 AX7020 官方原理图）

| 功能 | 端口名 | FPGA 引脚 | 电平/极性 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| PL 50 MHz 晶振 | `sys_clk` | `U18` | `LVCMOS33` | Bank 34 全局时钟输入 |
| 复位按键 (KEY1) | `key_rst_n` | `N15` | `LVCMOS33` 低有效 | 按下重新复位并重跑程序（上电后会自动复位运行，无需手动按） |
| 观测按键 (KEY2~4) | `key_n[0..2]` | `N16 / T17 / R17` | `LVCMOS33` 低有效 | 按住查看 `DRAM[1]` 16 位结果的各个半字节 |
| 用户 LED (LED1~4) | `led_n[0..3]` | `M14 / M15 / K16 / J16` | `LVCMOS33` 低有效 | `0`=亮，`1`=灭 |
| PL 串口发送 (UART TX) | `uart_tx` | `B19` (J10 Pin 34) | `LVCMOS33` 3.3V TTL | `115200 8N1`；USB-TTL 接 `RXD -> J10 Pin 34`, `GND -> J10 Pin 38` |

## 2. 上板现象与验收方式

### 方式 A：纯板载 LED + 按键（无需串口线即可验收）
- **默认状态（不按任何按键）**：
  - **LED1 (`M14`)**：约 1.5 Hz 稳定闪烁（确认时钟与比特流正常）；
  - **LED2 (`M15`)**：**常亮 = PASS**（CPU 已向 `tohost = 0x8013_FF00` 写入 `1`）；
  - **LED3 (`K16`)**：**常亮 = FAIL**（正常情况应熄灭）；
  - **LED4 (`J16`)**：运行时快闪，**完成后常亮**。
- **按键回读 `DRAM[1]`（例如 `sum100` 计算结果 `5050 = 0x13BA`）**：
  - 按住 **KEY2**：LED4..LED1 显示 `DRAM[1][3:0]`（`0xA = 1010`）
  - 按住 **KEY3**：LED4..LED1 显示 `DRAM[1][7:4]`（`0xB = 1011`）
  - 同时按住 **KEY2+KEY3**：LED4..LED1 显示 `DRAM[1][11:8]`（`0x3 = 0011`）
  - 按住 **KEY4**：LED4..LED1 显示 `DRAM[1][15:12]`（`0x1 = 0001`）

### 方式 B：USB-TTL 串口监视器（115200 bps, 8N1）
程序完成后硬件监视器自动每 1.34 秒周期打印一行 ASCII 结果：
```text
JYD PASS CYC=00000203 RET=00000138 D1=000013BA
```
（包含 PASS/FAIL 状态、精确运行周期数 `CYC`、提交指令数 `RET` 以及 `DRAM[1]` 十六进制结果，支持 `sum100`、`rv32i_full`、`rv32im_full`、`bench_65521`、`coremark_rv32i`、`coremark_rv32im`。）

## 3. 一键构建比特流与下载命令（PowerShell）

```powershell
# 1. 构建任意负载的 AX7020 比特流（可选：sum100 / rv32i_full / rv32im_full / bench_65521 / coremark_rv32im）
& "D:\gctools\FPGA\2026.1\Vivado\bin\vivado.bat" -mode batch -nojournal `
  -log "fpga\ax7020\build_rpt\vivado_board.log" `
  -source "fpga\ax7020\build_bitstream.tcl" -tclargs sum100

# 2. 接上 AX7020 电源与 JTAG 下载线后一键烧录 PL 比特流
& "D:\gctools\FPGA\2026.1\Vivado\bin\vivado.bat" -mode batch -nojournal `
  -source "fpga\ax7020\program_ax7020.tcl" -tclargs "fpga\ax7020\build_rpt\ax7020_sum100.bit"
```

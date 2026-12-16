# 时序、资源与性能量化迭代台账

> **用途**：记录每次里程碑及单点优化前后的 Vivado 主频（WNS）、资源占用（LUT/FF/DSP/BRAM）与仿真/上板实测耗时，直接支撑分赛区“设计创新性（10 分）”与全国总决赛答辩。

| 日期 | 分支 / Commit | 目标平台 | 最高主频 (MHz) | WNS (ns) | LUT / FF / DSP / BRAM | 基准负载与耗时 / CPI | 变更说明 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-12-14 | `main` (init) | `xc7z020clg400-2` | - | - | - | - | 初始空仓基线 |
| 2026-12-16 | `feat/rv32i-pipe5` (`fae4f46`, Baseline #1) | `xc7z020clg400-2` (Vivado 2026.1 OOC @ 200MHz) + Verilator 5.020 + Spike | **78.30 MHz** | **-7.771 ns** | `1715` / `729` / `0` / `64.5` (0 Latch) | `riscv-tests rv32ui`: **37/37 PASS (100% Spike 1:1)**；`CoreMark v1.0 (-O2, ITER=1)`: **1,149,600 cyc / 793,346 inst / IPC=0.690 / 实测耗时 14.682 ms**；`bench_65521`: **1,310,616 cyc / 982,928 inst / IPC=0.750 / 实测耗时 16.738 ms** | RV32I 5 级同步 BRAM 无分支预测初版基线；关键路径 `12.728 ns (22 级逻辑)`：`DRAM RAMB36E1 级联无输出寄存器 (4.36 ns) → WB 字节对齐 (2.61 ns) → EX 前递+分支比较 (3.90 ns) → IF 重定向+PC+4 (1.86 ns)` |
| 2026-12-16 | `feat/rv32m` (RV32IM #2) | `xc7z020clg400-2` (Vivado 2026.1 OOC @ 200MHz) + Verilator 5.020 + Spike | **81.12 MHz** (+3.6%) | **-7.328 ns** (+0.443 ns) | `2328` / `1018` / `4` / `64.5` (0 Latch) | `riscv-tests rv32ui+rv32um`: **45/45 PASS (100% Spike 1:1)**；`CoreMark v1.0 (-O2, -march=rv32im, ITER=1)`: **439,581 cyc / 303,744 inst / IPC=0.691 / 实测耗时 5.419 ms（较基线提速 2.71×，耗时 -63.1%）**；`bench_65521`: **1,310,616 cyc / 982,928 inst / IPC=0.750 / 16.156 ms**；`rv32im_full`: **15,458 cyc / 2,747 inst PASS** | 接入 RV32M 硬件乘除法单元（4×DSP48E1 17s×17s 3 拍流水乘法 + Radix-4 2bit/拍除法与除零/溢出/早退快路径），**主频零退化**，关键路径仍位于 `DRAM 级联→WB→EX→IF` |

# 时序、资源与性能量化迭代台账

> **用途**：记录每次里程碑及单点优化前后的 Vivado 主频（WNS）、资源占用（LUT/FF/DSP/BRAM）与仿真/上板实测耗时，直接支撑分赛区“设计创新性（10 分）”与全国总决赛答辩。

| 日期 | 分支 / Commit | 目标平台 | 最高主频 (MHz) | WNS (ns) | LUT / FF / DSP / BRAM | 基准负载与耗时 / CPI | 变更说明 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-12-14 | `main` (init) | `xc7z020clg400-2` | - | - | - | - | 初始空仓基线 |
| 2026-12-16 | `feat/rv32i-pipe5` (Baseline #1) | Verilator 5.020 + Spike | 待纯英文路径 Vivado 复测 | - | - | `riscv-tests rv32ui`: **37/37 PASS (100% Spike 1:1)**；`CoreMark v1.0 (-O2, ITER=1)`: **1,149,600 cyc / 793,346 inst / IPC=0.690**；`bench_65521`: **1,310,616 cyc / 982,928 inst / IPC=0.750** | RV32I 5 级同步 BRAM 无分支预测初版基线（暴露软件乘除与无分支预测瓶颈） |

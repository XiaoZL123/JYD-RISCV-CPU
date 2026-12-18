# AI 辅助开发合规记录台账

> **依据**：官方赛题规则第 8 条第 7 款 —— 允许使用 AI 辅助学习、设计、编程与调试；须在技术文档中简要说明 AI 使用范围，明确参考、移植、自主设计与修改内容，且团队成员须能独立解释和验证全部关键实现。

| 日期 | 模块 / 文件范围 | AI 辅助用途 | 团队自主设计、修改与验证说明 | 责任人 |
| :--- | :--- | :--- | :--- | :--- |
| 2026-12-14 | 仓库初始化（`.gitignore`、`.gitattributes`、目录骨架） | 辅助生成跨 Windows/WSL2 工程配置与目录模板 | 团队结合赛题三阶段要求与 AX7020 平台审定工程约束 | 全员 |
| 2026-12-15 | `scripts/` 工具链脚本与 `集创赛要求.md`（第 3.5 节） | 辅助编写 D 盘 WSL2 工具链自动化部署脚本，并复盘往届材料提炼时序与官方数字孪生接口约束 | 团队明确初赛官方远程板强制要求、50 MHz 基准时钟保护与同步 BRAM 高主频路线 | 全员 |
| 2026-12-16 | `docs/arch_spec.md`、`rtl/core/`（RV32I 5 级核心）、`sw/` 与 `sim/` DiffTest 框架 | 辅助生成全同步上升沿 `valid/ready` 五级 RV32I 骨架、裸机编译脚本及 Verilator+Spike 差分回归平台 | 团队采用正向高主频微架构路线，经 Verilator `-Wall` 零告警与 Spike 逐指令比对全绿验证 | 全员 |
| 2026-12-16 | `fpga/ax7020/`（物理上板外壳与比特流脚本）、`rtl/periph/uart_tx.sv`、`rtl/core/mul_div.sv`（RV32M） | 辅助生成 AX7020 纯 PL 真机外壳（LED/按键回读+115200 UART 播报）、DSP48E1 17×17 拆分乘法器与 Radix-4 除法器及自动化回归用例 | 团队核对 ALINX AX7020 官方原理图引脚约束，经 Vivado 2026.1 综合布局布线、比特流生成及官方 `riscv-tests` 45/45 + CoreMark v1.0 100% 校验通过 | 全员 |
| 2026-12-16 | `rtl/core/`（6 级高主频流水线与 `mem2_stage.sv`、`alu.sv`、`mul_div.sv`、`hazard_ctrl.sv`）、`fpga/ax7020/ax7020_bench_top.sv` | 辅助定位 Vivado 关键路径并迭代实施 6 轮微架构时序收敛（MEM1/MEM2 拆分、2-Bank 无级联 BRAM、ID 级前递预计算、DSP PREG 流水与双独立 3 级移位器） | 团队主导主频 200 MHz 收敛策略与硬件边界约束，经 Verilator `-Wall` 零告警、官方 `riscv-tests` 45/45 + CoreMark v1.0 100% Spike 1:1 校验及 Vivado 2026.1 布局布线后 200.08 MHz（WNS +0.002 ns）实测验证 | 全员 |
| 2026-12-17 | `rtl/core/bpu.sv`、`if_stage.sv`、`id_stage.sv`、`ex_stage.sv`、`jyd_core.sv`、`fpga/ax7020/ax7020_board_top.sv`（200 MHz PLL 真机壳） | 辅助实现纯 PL 200 MHz `PLLE2_BASE` 真机外壳与零气泡分支预测器（64 项 `RAM64M` BTB + 256 项 GShare BHT + 8 项纯寄存器移位 RAS）并完成 200 MHz 时序收敛 | 团队完成 AX7020 200 MHz 真机上板实测确认、全套官方 `riscv-tests` 45/45 + CoreMark v1.0 100% Spike 1:1 回归及 Vivado 2026.1 OOC/真机双 200 MHz 零违例签核 | 全员 |
| 2026-12-19 | `rtl/core/mul_pipe.sv`（新增）、`rtl/core/` 全链路时序重构、`fpga/ax7020/`（动态 PLL 与中心 DRAM 布局约束） | 辅助开展停顿量化画像、编写 3 级零停顿 `DSP48E1` 流水乘法器 `mul_pipe.sv`、消除 IF 取指后停顿气泡及深度 6-LUT 时序重构 | 团队主导 CPI 与主频折中决策（否决破坏 200 MHz 主频的 Load-Use 直通与退化精度的 128 项 BHT），经 Verilator `-Wall` 零告警、45/45 `riscv-tests` + Spike 1:1 + CoreMark v1.0（392,132 cyc / IPC 0.775）+ Vivado 2026.1 209.13 MHz OOC 及 206.250 MHz AX7020 真机比特流双零违例验证 | 全员 |

# JYD-RISCV-CPU · 第十一届集创赛“竞业达”赛道工程仓库

本仓库为第十一届全国大学生集成电路创新创业大赛**“竞业达”赛道（本科生 A 组 · 基于 RISC-V 的 CPU 设计与系统性能测评）**团队主工程仓库。

> 最高工程约束与分阶段实施指南请严格参阅：[集创赛要求.md](./集创赛要求.md)

## 一、目录与“核壳分离”规范

```text
.
├── rtl/
│   ├── core/          # 【纯核心】100% 标准 Verilog，严禁出现任何 Vivado IP、Zynq PS 或物理引脚
│   └── periph/        # 【通用外设】纯 Verilog（UART、Timer、Cache 等）
├── fpga/
│   ├── ax7020/        # 黑金 ALINX AX7020 过渡平台外壳（仅使用 PL 端 xc7z020clg400-2）
│   └── jyd_official/  # 竞业达官方实验箱与数字孪生空壳封装
├── sim/               # Verilator + Spike DiffTest 自动化仿真与一键回归脚本
├── sw/                # C / 汇编测试用例及 .hex / .coe 编译构建脚本
├── docs/              # 接口规范、架构文档、时序/性能量化对比记录、AI 辅助合规台账
└── 集创赛要求.md       # 团队最高工程约束与行动总纲
```

## 二、Git 分支与合入红线

1. **`main` 分支保护**：`main` 永远保持“全回归测试通过 + Vivado 时序达标”的可交付稳定态，**严禁直接在 `main` 分支提交未经验证的开发或激进优化代码**。
2. **分支命名规范**：
   - 功能开发：`feat/<topic>`（如 `feat/minimal-loop`、`feat/rv32i-pipe5`、`feat/rv32m`、`feat/fpu`）
   - 性能与时序优化：`opt/<topic>`（如 `opt/btb-pred`、`opt/fma-pipe`、`opt/timing-200m`）
   - 缺陷修复：`fix/<topic>`
   - 文档/工程配置：`chore/<topic>` 或 `docs/<topic>`
3. **合入准入条件**：新分支合入 `main` 前必须同时满足：
   - 一键自动化回归测试 100% 全绿；
   - Vivado 综合实现时序（WNS / 主频）不退化，并将量化对比数据登记至 `docs/perf_log.md`。

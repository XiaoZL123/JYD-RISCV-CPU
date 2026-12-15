# JYD-RISCV-CPU 微架构与接口规范（Architecture Spec v1.0）

> **目标**：为第十一届集创赛“竞业达”赛道（初赛 RV32IM → 分赛区 RV32IMF+Zicsr >200MHz → 总决赛 RT-Thread + CoreMark-Pro + Linux）冻结一套**零返工、高主频、可扩展**的核心接口与微架构契约。

---

## 一、统一物理地址空间（1:1 对齐竞业达官方数字孪生平台）

| 区域 | 地址范围 | 容量 | 说明 |
| :--- | :--- | :--- | :--- |
| **IROM（指令空间）** | `0x8000_0000 ~ 0x8000_FFFF` | 64 KB（初赛 16~64 KB） | PC 复位起始地址 `0x8000_0000`，加载 `irom.coe` |
| **DRAM（数据空间）** | `0x8010_0000 ~ 0x8013_FFFF` | 256 KB | 加载 `dram.coe`；仿真监控 `0x8010_0000` / `0x8013_FFFC` 判 PASS/FAIL |
| **MMIO 外设空间** | `0x8020_0000 ~ 0x8020_FFFF` | 64 KB | 虚拟外设与硬件计时器（`SW0=0x00, SW1=0x04, KEY=0x10, SEG=0x20, LED=0x40, CNT=0x50`） |

---

## 二、纯核心 `jyd_core` 顶层端口契约（核壳分离）

`rtl/core/jyd_core.sv` 为 100% 纯标准 SystemVerilog，严禁出现 Vivado IP 或物理引脚。

### 2.1 时钟与复位
- `clk`：全片统一 **上升沿触发（`posedge clk`）**，严禁 `negedge clk`。
- `rst`：**高有效同步复位**（仅对 PC、FSM、级间 `valid` 控制位清零；数据通道和存储阵列不加复位，保障 Xilinx BRAM/DSP 推断与 >200 MHz 时序收敛）。

### 2.2 取指总线（I-Bus，`valid/ready` 握手，支持同步 BRAM 与未来 I-Cache）
| 信号 | 方向 | 位宽 | 语义 |
| :--- | :--- | :--- | :--- |
| `ibus_req_valid` | output | 1 | 取指请求有效 |
| `ibus_req_ready` | input | 1 | 从设备可接收请求（片上 BRAM 恒置 `1`；I-Cache Miss 时拉 `0`） |
| `ibus_req_addr` | output | 32 | 4 字节对齐取指地址 |
| `ibus_rsp_valid` | input | 1 | 指令返回有效（同步 BRAM 为请求后下一拍返回，组合 ROM 为同拍返回） |
| `ibus_rsp_rdata` | input | 32 | 返回的 32 位指令机器码 |

> **关键设计**：采用“地址在 IF1 发出 → 同步 BRAM 下一拍在 IF2/ID 级返回”或标准 1 拍响应协议，使 `IROM` 和未来 `I-Cache` 均可零代价映射为高速同步 Block RAM，彻底消除组合读 IROM 长路径。

### 2.3 访存总线（D-Bus，`valid/ready` 握手，支持同步 BRAM、MMIO 与未来 D-Cache）
| 信号 | 方向 | 位宽 | 语义 |
| :--- | :--- | :--- | :--- |
| `dbus_req_valid` | output | 1 | 访存请求有效（Load 或 Store） |
| `dbus_req_ready` | input | 1 | 从设备可接收请求 |
| `dbus_req_we` | output | 1 | `1`=Store 写，`0`=Load 读 |
| `dbus_req_addr` | output | 32 | 字节物理地址（低 2 位由核内 LSU 与外壳按需使用） |
| `dbus_req_wdata` | output | 32 | 已按字节通道对齐复制的写数据 |
| `dbus_req_wstrb` | output | 4 | 原生 4-bit 字节写使能（对应 Xilinx BRAM `wea[3:0]`，彻底废除读-改-写） |
| `dbus_req_size` | output | 2 | 访问宽度（`00`=Byte, `01`=Half, `10`=Word，供官方 `perip_bridge` 适配层使用） |
| `dbus_rsp_valid` | input | 1 | 访存响应有效（同步 BRAM/MMIO 下一拍有效；D-Cache Miss 时等待拉高） |
| `dbus_rsp_rdata` | input | 32 | 原始 32 位对齐字数据（统一由核内 WB/LSU 单次移位并做符号/零扩展，杜绝双重移位） |

### 2.4 DiffTest 提交追踪观测口（`commit_*`，供 Verilator + Spike 逐指令比对）
| 信号 | 位宽 | 说明 |
| :--- | :--- | :--- |
| `commit_valid` | 1 | 本拍 WB 级提交了一条真实有效指令 |
| `commit_pc` | 32 | 提交指令的 PC |
| `commit_inst` | 32 | 提交指令的 32 位机器码 |
| `commit_rd_we` | 1 | 整数寄存器写使能（`rd != 0` 且指令写回整数寄存器） |
| `commit_rd_addr` | 5 | 写入目的寄存器号 |
| `commit_rd_wdata` | 32 | 写入目的寄存器的最终 32 位值 |

---

## 三、5 级流水线控流与扩展伏笔（IF → ID → EX → MEM → WB）

1. **统一级间 `valid / ready / flush` 反压公式**：
   - `wb_ready  = 1'b1`（WB 级单拍提交）；
   - `mem_ready = !mem_valid || (wb_ready && !mem_busy)`；
   - `ex_ready  = !ex_valid  || (mem_ready && !ex_busy)`；
   - `id_ready  = !id_valid  || (ex_ready && !load_use_hazard)`；
   - 分支/跳转重定向或异常冲刷时，统一清零上游级间寄存器的 `valid` 位，绝不污染下游已提交指令。
2. **数据前递与冒险处理**：
   - `regfile` 为纯上升沿写、异步读，并内置 **WB→ID 同拍写穿旁路（Write-Through Bypass）**；
   - EX 级操作数支持三级前递：**MEM 级 ALU 结果 > WB 级最终写回结果 > ID 级读出值**，且严格守卫 `rd != 5'd0` 与 `valid == 1'b1`；
   - Load-Use 冒险在 ID 级检测：`ex_valid && ex_is_load && (ex_rd != 5'd0) && ((id_uses_rs1 && id_rs1 == ex_rd) || (id_uses_rs2 && id_rs2 == ex_rd))`，暂停 IF/ID 并在 EX 级插入气泡。
3. **预留扩展槽位（零结构重构支撑三阶段演进）**：
   - **初赛 RV32M**：EX 级挂接 `mul_div` 模块，驱动 `ex_busy` 自动反压上游；
   - **分赛区 RV32IMF + Zicsr + 异常**：译码包预留 `rs3` / `is_fp` 标志与 `csr_op`；级间流水包全程携带 `exc_valid / exc_code / exc_tval`，在 WB 级统一精确提交异常与中断；
   - **总决赛 Cache + RT-Thread + Linux**：通过 `ibus/dbus` 的 `valid/ready` 握手无缝挂接 I-Cache、D-Cache、CLINT 定时器中断与 UART 外设。

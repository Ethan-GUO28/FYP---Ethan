# RV-AsconFHE 纯 Verilog-2001 代码说明与 Vivado 上板 Artix-7 实操指南

本目录下的所有硬件代码已全部重写为 **100% 纯正 IEEE 1364-2001 Verilog（`.v`）**（不含任何 `logic`、`always_ff`、`always_comb`、`typedef enum` 或多维打包端口等 SystemVerilog 语法），既可直接作为顶层工程烧录到 **Xilinx Artix-7** 开发板，也可直接在 **Vivado IP Integrator (Block Design)** 中右键 `Add Module...` 挂载到 RISC-V 软核总线上。

---

## 一、纯 Verilog-2001 文件清单与模块映射

| 路径 | 作用与对应 FYP 创新点 |
|---|---|
| `rtl/solinas31_reconfig_mul.v` | **核心共享算术阵列**：含 `solinas31_mod_add`、`solinas31_mod_sub`、5 级流水线可重构超稀疏 Solinas-31 模乘器（$P_m = 2^{31}-2^{s_m}+1, s_m \in \{17,19,24,25\}$，无约减乘法器，Artix-7 每个蝶形仅占 4 个 `DSP48E1`）及统一 CT/GS 正逆 NTT 蝶形 `solinas31_unified_butterfly`。 |
| `rtl/stochastic_ms_prng.v` | **硬件在线随机模切换单元**：内嵌 128-bit `xoshiro128pp_prng` 与 `stochastic_ms_unit`，单周期/系数在线完成无偏随机舍入（0 额外周期开销，省去软件 17.16 MiB 随机流）。 |
| `rtl/mo_pbs_extractor.v` | **Track 1（MO-PBS）与直接扩散单元**：单遍流式双步长抽取器 `mo_pbs_sample_extractor`（同时抽取 $h=0,1$，支撑 `640 → 416 BR/轮`）与 3 项直接抽取 LWE 扩散单元 `direct_extract_diffusion_alu`。 |
| `rtl/cbs_automorph_unit.v` | **Track 2（3-Selector CBS）单元**：零乘法移位加 12 级 `HomTrace` 自同构置换器 `cbs_automorph_perm`（$X \to X^{(N/2^{i-1})+1}$）与第 1 层 body 行旁路复用器 `cbs_row_reuse_tap`。 |
| `rtl/rocc_ascon_fhe_top.v` | **RISC-V RoCC 协处理器顶层**（`custom-0`, Opcode `0x0B`，支持全部 10 条 `fhe.*` 指令、片上 `BRAM36` 累加器、并行 `NUM_BF` 蝶形通道与 128-bit AXI/DMA 流接口）。 |
| `rtl/artix7_board_top.v` | **Artix-7 一键上板自检顶层（BIST + LED + UART 串口汇报）**：内置 8 条 RoCC 指令硬件自检序列，上电自动运行 MO-PBS 与 3-Selector CBS 全通路测试，驱动 4 颗 LED 并通过 `115200 8N1` USB-UART 向电脑串口打印 `PASS:<周期数十六进制>`。 |
| `tb/tb_rv_asconfhe.v` | **Vivado `xsim` 自校验仿真 Testbench**：逐拍比对 4 个 Solinas 素数的模乘精确性并验证 `artix7_board_top` 全流程 BIST 通过。 |
| `constraints/artix7_constraints.xdc` | **Artix-7 物理引脚与 `100 MHz` 时钟约束**：默认启用 Digilent **Arty A7-35T / 100T** 引脚，文件内已附 **Nexys A7-100T** 注释引脚，取消注释即可切换。 |
| `sim_golden/riscv_fhe_sim.cpp` | **C++17 位精确黄金模型与 NIST SP 800-232 端到端验证器**：校验 2,000,256 次 Solinas-31 模乘、$N=4096$ RNS-NTT 零漂移卷积，以及 12 轮 MO-PBS-416 和官方 `KAT 35 / KAT 579`（`sim_golden/vectors/kat.txt`）加密 $\rightarrow$ 同态转密 $\rightarrow$ 解密还原与篡改标签全零保护。 |
| `scripts/run_golden_e2e.ps1` | **一键编译运行 C++17 端到端加密-转密-解密还原校验脚本**。 |
| `scripts/run_xsim.ps1` | **一键运行 Vivado `xsim` 纯 Verilog-2001 行为级仿真脚本**。 |
| `scripts/vivado_artix7_flow.tcl` | **一键 Vivado 批处理脚本**（也可通过 `scripts/run_vivado_flow.ps1` 调用）：自动建工程 → 跑 `xsim` 仿真 → 综合 → 布局布线 → 导出 **LUT / DSP48E1 / BRAM36 / Fmax / Power 报告** → 生成 `.bit` 比特流。 |

---

## 二、上板前确认 2 个参数（按你手头的具体 Artix-7 板卡）

1. **确认芯片型号（Part Number）**：
   - **Digilent Arty A7-100T / Nexys A7-100T**：`xc7a100tcsg324-1`（可在 `artix7_board_top.v` 中将 `NUM_BF` 设为 `8` 快速综合，或设为 `32` 测满配 128–160 DSP48E1 资源报告）。
   - **Digilent Arty A7-35T**：`xc7a35ticsg324-1L`（保持默认 `NUM_BF = 8`，仅占 32 个 `DSP48E1` ≈ 35.6%）。
   - **Digilent Basys 3**：`xc7a35tcpg236-1`（保持 `NUM_BF = 8`，把 `artix7_constraints.xdc` 中的引脚改为 Basys 3 的 `W5` 时钟与 `U16/E19/U19/V19` LED 即可）。
   - **Digilent Nexys Video (Artix-7 200T)**：`xc7a200tsbg484-1`（可将 `NUM_BF` 设为 `64`，测满配 256–320 DSP48E1）。
2. **确认复位按键极性**：
   - Arty A7 的 `CK_RST` (`C2`) 和 Nexys A7 的 `CPU_RESETN` (`C12`) 均为 **按下低电平有效（Active-Low）**，直接匹配 `btn_rst_n`。若你的开发板复位键是按下高电平（如 Basys 3 的 `BTNC`），只需在 `artix7_board_top.v` 第 41 行把 `btn_rst_n` 改为 `~btn_rst_n`。

---

## 三、方法 A：命令行一键端到端验证 + 仿真 + 综合生成 `.bit`（推荐先跑）

在克隆下来的仓库根目录下打开 **PowerShell**（或 **Vivado Tcl Shell**），依次执行：

```powershell
# 1. 运行 C++17 位精确黄金模型 & NIST SP 800-232 端到端加密 -> 同态转密 -> 解密还原校验（约 3 秒）
powershell -ExecutionPolicy Bypass -File scripts/run_golden_e2e.ps1

# 2. 单独运行 Vivado xsim 纯 Verilog-2001 行为级仿真（约 10 秒）
powershell -ExecutionPolicy Bypass -File scripts/run_xsim.ps1

# 3. 全流程综合 + 布局布线 + 导出 PPA 报告 + 生成 Artix-7 比特流 .bit（约 3~4 分钟）
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_flow.ps1
# （或在 Vivado Tcl Shell 中直接执行：vivado -mode batch -source scripts/vivado_artix7_flow.tcl）
```

运行完成后，`vivado_out/` 目录下会自动生成你可以直接写进 FYP 论文和发给 Prof. Ray 的 **4 份官方实测文件**：
1. `artix7_rv_asconfhe.bit` —— 直接烧录 Artix-7 的比特流文件；
2. `artix7_post_impl_utilization.rpt` —— 布局布线后精确 **Slice LUTs / Flip-Flops / DSP48E1 / RAMB36E1** 资源表；
3. `artix7_post_impl_timing.rpt` —— 精确 **WNS（Worst Negative Slack）** 与最高工作频率 $F_{\max} = \frac{1000}{10.0 - \mathrm{WNS}}\text{ MHz}$；
4. `artix7_post_impl_power.rpt` —— 精确片上动态功耗与静态功耗报告。

---

## 四、方法 B：Vivado 图形界面（GUI）一步步仿真与烧录上板

1. **新建工程**：
   - 打开 Vivado → 点击 **Create Project** → 命名 `rv_asconfhe_artix7` → 选择 **RTL Project**（不勾选 *Do not specify sources*）。
   - **Add Sources**：点击 `Add Files`，进入仓库 `rtl/` 目录选中以下 **6 个 `.v` 设计文件**：
     `rtl/solinas31_reconfig_mul.v`、`rtl/stochastic_ms_prng.v`、`rtl/mo_pbs_extractor.v`、`rtl/cbs_automorph_unit.v`、`rtl/rocc_ascon_fhe_top.v`、`rtl/artix7_board_top.v`。
   - **Add Constraints**：点击 `Add Files`，选中 `constraints/artix7_constraints.xdc`。
   - **Default Part**：搜索并选择你的 Artix-7 型号（例如 `xc7a100tcsg324-1`），点击 **Finish**。
   - 在 `Sources` 面板点击 `+` → `Add or create simulation sources` → 添加 `tb/tb_rv_asconfhe.v`。

2. **运行 RTL 行为级仿真（验证波形）**：
   - 左侧导航栏点击 **SIMULATION → Run Simulation → Run Behavioral Simulation**。
   - 在下方 **Tcl Console** 输入 `run all`，你会看到输出：
     ```text
     [PASS] Artix-7 RoCC BIST completed! LED=010x (led[2]=PASS)
     === ALL VERILOG-2001 ARTIX-7 TESTS PASSED (0 ERRORS) ===
     ```

3. **综合、实现与生成比特流**：
   - 左侧导航栏直接点击 **PROGRAM AND DEBUG → Generate Bitstream**（Vivado 会自动依次完成 `Run Synthesis` → `Run Implementation` → `Write Bitstream`）。
   - 弹出完成对话框后，选择 **Open Implemented Design**，即可在底部 **Project Summary** 截图保存 **Utilization（LUT / DSP / BRAM）**、**Timing（WNS）** 和 **Power** 面板（导师最想看到的实测硬件截图！）。

4. **USB 连接 Artix-7 开发板烧录与上板实测**：
   - 用 Micro-USB 数据线将 Artix-7 开发板（`PROG/UART` 口）连上电脑并打开电源开关。
   - 在 Vivado 左侧点击 **Open Hardware Manager → Open Target → Auto Connect**（会自动识别 `xc7a100t_0` 或 `xc7a35t_0`）。
   - 点击顶部绿色横幅的 **Program device**，确认 Bitstream file 为 `artix7_board_top.bit`，点击 **Program**。
   - **观察板载现象（可直接拍照片/视频放进 FYP 答辩 PPT）**：
     - **`LED[0]`** 以约 1.5 Hz 稳定闪烁（说明 `100 MHz` 主时钟工作正常）；
     - **`LED[2]`（PASS 灯）** 常亮，**`LED[3]`（Error 灯）** 熄灭；
     - 打开任意串口助手（PuTTY / MobaXterm / VS Code Serial Monitor），选择板卡对应的 COM 口，波特率设为 **`115200`（8N1, 无流控）**，拨动拨码开关 `SW[1:0]` 切换 `00`（2-prime MO-PBS）、`01`（3-prime 3-Selector CBS）、`10`（4-prime Payload PBS）并按下 `BTN0`（`btn_start`），串口终端每次都会实时打印：
       ```text
       PASS:000002BC
       ```
       （冒号后为硬件性能计数器 `perf_cycles_total` 实测执行的精确时钟周期数十六进制值！）

---

## 五、进阶：与 RISC-V 软核（Rocket / CVA6 / PicoRV32）+ MIG DDR3 联调

当上述单板硬件 BIST 验证跑通后，要接入完整 RISC-V 软核：
- **若使用 Chipyard / Rocket 或 CVA6 RoCC**：直接将 `rocc_ascon_fhe_top.v` 的 `rocc_cmd_*` 与 `rocc_resp_*` 信号绑到 RocketTile 的 `LazyRoCCModuleImp` BlackBox 接口，并将 `dma_req_* / dma_rsp_*` 通过 AXI4 Master 状态机接到 Vivado **MIG 7 Series（DDR3 128-bit UI/AXI4 接口）**。
- **若使用 Vivado Block Design（MicroBlaze-V / PicoRV32 AXI-Lite）**：因为所有代码已经是纯 Verilog-2001，直接在 Block Design 画布右键 **Add Module...** 选择 `rocc_ascon_fhe_top`，用 AXI GPIO / AXI FIFO 喂入 `rocc_cmd_*` 即可在板载 RISC-V C 程序里驱动硬件协处理器。

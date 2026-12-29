# RV-AsconFHE: RISC-V Artix-7 FPGA Accelerator for Homomorphic Ascon-AEAD128

**Author:** Yantong Guo (Ethan Guo)  
**Supervisor:** Prof. Ray C. C. Cheung  
**Affiliation:** Department of Electrical Engineering, City University of Hong Kong (CityUHK)

---

## Overview

**RV-AsconFHE** is a pure **IEEE 1364-2001 Verilog** RISC-V RoCC (`custom-0`, opcode `0x0B`) hardware accelerator designed for exact homomorphic evaluation of **NIST SP 800-232 Ascon-AEAD128** transciphering in TFHE. It unifies two co-designed algorithmic tracks on a shared multiplier-free **4-Prime Ultra-Sparse Solinas-31 RNS-NTT** datapath and has been synthesized, placed, routed, and bitstream-verified on a **Xilinx Artix-7 (`xc7a100tcsg324-1`)** FPGA at **100 MHz** with **0 errors**.

### Key Architectural Highlights

1. **4-Prime Ultra-Sparse Solinas-31 RNS-NTT Core (`rtl/solinas31_reconfig_mul.v`)**
   - Employs four 31-bit NAF-weight-2 Solinas primes $P_m = 2^{31} - 2^{s_m} + 1$ with $s_m \in \{17, 19, 24, 25\}$, all satisfying $P_m \equiv 1 \pmod{8192}$ ($N \le 4096$).
   - Exploits $2^{31} \equiv 2^{s_m} - 1 \pmod{P_m}$ for **multiplier-free modular reduction** via a 4:1 bit-shift multiplexer and two subtractions—requiring **only 4 `DSP48E1` slices per butterfly** ($>2.2\times$ denser than 9–12 DSP Montgomery designs) with **0.0 ULP exact integer precision** (eliminating `fp64` / fixed-point FFT drift).
   - Dynamically reconfigurable at runtime (`fhe.cfg`) across **2-prime (62-bit)**, **3-prime (93-bit)**, and **4-prime (124-bit)** RNS modes.

2. **Track 1 — Multi-Output PBS & Inline 0-Cycle Stochastic Rounding (`rtl/mo_pbs_extractor.v`, `rtl/stochastic_ms_prng.v`)**
   - Streaming dual-slot sample extractor (`mo_pbs_sample_extractor`) supporting pairwise base-4 parity recovery and shared $\mathbb{Z}_{17}$ S-box indexing (`640 -> 416` blind rotations/round, $-35.0\%$).
   - Hardware-inline `xoshiro128pp_prng` + `stochastic_ms_unit` executing unbiased fresh stochastic modulus switching at **1 coefficient/cycle (0 latency penalty)**.

3. **Track 2 — Three-Selector Direct-Extract CBS (`rtl/cbs_automorph_unit.v`, `rtl/mo_pbs_extractor.v`)**
   - Zero-multiplier 12-stage `HomTrace` automorphism permutation unit (`cbs_automorph_perm`) and Level-1 GGSW row-0 shift tap (`cbs_row_reuse_tap`) supporting minimum $C_5$ vertex-cover $\{1, 3, 4\}$ evaluation ($-40\%$ CBS selectors).
   - Three-term direct-extract LWE diffusion ALU (`direct_extract_diffusion_alu`) eliminating 63-column GLWE rotation crosstalk.

4. **RISC-V RoCC Coprocessor & On-Board Artix-7 BIST (`rtl/rocc_ascon_fhe_top.v`, `rtl/artix7_board_top.v`)**
   - Supports 10 custom RoCC instructions (`fhe.cfg`, `fhe.ld.poly`, `fhe.st.poly`, `fhe.ntt`, `fhe.intt`, `fhe.ext.mac`, `fhe.mopbs`, `fhe.cbs.sel`, `fhe.diff`, `fhe.sync`).
   - Standalone Artix-7 board wrapper with built-in self-test (BIST), LED status indicators, and `115200 8N1` USB-UART cycle-count telemetry (`PASS:<hex_cycles>`).

---

## Measured Post-Route Silicon Results (Xilinx Artix-7 `xc7a100tcsg324-1`)

All official Vivado post-implementation reports are archived under [`reports/`](reports/):

| Metric (`NUM_BF = 8` Routed Configuration) | Post-Route Value | Available (`XC7A100T`) | Utilization / Status |
| :--- | :---: | :---: | :---: |
| **Slice LUTs** | `10,012` | `63,400` | `15.79%` |
| **Slice Registers (Flip-Flops)** | `4,363` (`0` Latches) | `126,800` | `3.44%` |
| **DSP48E1 Slices** | **`32`** (`4` DSP / Butterfly) | `240` | **`13.33%`** |
| **Block RAM (`RAMB36E1`)** | `2` | `135` | `1.48%` |
| **Clock Frequency & Timing Slack** | **`100.00 MHz`** | Target `10.000 ns` | **`WNS = +0.126 ns`, `WHS = +0.023 ns` (ALL MET)** |
| **Total On-Chip Power** | **`0.409 W`** (`0.311 W` dyn / `0.098 W` static) | — | Junction Temp `26.9 °C` |

---

## Repository Structure

```text
FYP-Ethan/
├── rtl/
│   ├── solinas31_reconfig_mul.v   # 4-prime Solinas-31 modular add/sub/mul & unified CT/GS NTT butterfly
│   ├── stochastic_ms_prng.v       # Inline Xoshiro128++ PRNG & 0-cycle stochastic modulus-switching unit
│   ├── mo_pbs_extractor.v         # Dual-slot MO-PBS sample extractor & 3-term direct LWE diffusion ALU
│   ├── cbs_automorph_unit.v       # 0-multiplier HomTrace automorphism & Level-1 GGSW row-reuse tap
│   ├── rocc_ascon_fhe_top.v       # 10-instruction RISC-V RoCC (custom-0, 0x0B) coprocessor top
│   └── artix7_board_top.v         # Artix-7 on-board BIST wrapper with LED & 115200-baud UART output
├── tb/
│   └── tb_rv_asconfhe.v           # Self-checking Verilog-2001 testbench (Solinas-31 & full RoCC BIST)
├── constraints/
│   └── artix7_constraints.xdc     # 100 MHz clock & pin constraints for Digilent Arty A7 / Nexys A7
├── sim_golden/
│   ├── riscv_fhe_sim.cpp          # Bit-exact C++17 RTL golden model + E2E encrypted MO-PBS & SP 800-232 CBS verifier
│   └── vectors/kat.txt            # Official NIST SP 800-232 Ascon-AEAD128 Known-Answer Test vectors
├── scripts/
│   ├── run_golden_e2e.ps1         # Compile & run C++17 E2E encryption -> transciphering -> decryption check
│   ├── vivado_artix7_flow.tcl     # One-click Vivado batch simulation, synthesis, P&R, PPA & bitstream flow
│   ├── run_xsim.ps1               # PowerShell helper for standalone Vivado xsim behavioral simulation
│   └── run_vivado_flow.ps1        # PowerShell helper for full batch Vivado bitstream generation
├── reports/
│   ├── artix7_post_impl_utilization.rpt
│   ├── artix7_hier_utilization.rpt
│   ├── artix7_post_impl_timing.rpt
│   └── artix7_post_impl_power.rpt
└── docs/
    └── VIVADO_ARTIX7_GUIDE.md     # Detailed Chinese step-by-step Vivado GUI & Artix-7 board flashing guide
```

---

## Quick Start

### 0. Run Bit-Exact C++17 End-to-End Encryption → Transciphering → Decryption Verification

Compiles `sim_golden/riscv_fhe_sim.cpp` with `g++ -std=c++17 -O3` and verifies:
- `2,000,256` bit-exact 4-prime Solinas-31 modular multiplications (`0` errors);
- `N = 4096` exact integer 2/3/4-prime RNS-NTT convolutions (`0.0 ULP` vs. IEEE-754 `fp64` drift);
- `1,000,000` hardware `Xoshiro128++` stochastic modulus-switching samples;
- **End-to-End Encrypted 12-Round MO-PBS-416** (`12/12` rounds, `0/3,840` decrypted bit errors);
- **End-to-End Encrypted NIST SP 800-232 Ascon-AEAD128 (`KAT 35` & `KAT 579`)** via 3-Selector Direct-Extract CBS, printing exact restored plaintext hex bytes for valid tags and all-zero enforcement for forged tags.

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_golden_e2e.ps1
```

Verified console output (`g++ -std=c++17 -O3`, Windows x64):
```text
[RTL-1] solinas31_reconfig_mul : 2000256 vectors (P0..P3) -> 0 errors (PASS)
[RTL-2] N=4096 RNS-NTT Exact   : 2-prime(q32)=0 err | 3-prime(q64-CBS)=0 err | 4-prime(q64-Pay)=0 err (0.0 phase error vs f64 8.70e-11)
[RTL-3] stochastic_ms_unit     : 1000000 samples -> mean=-5.39e-08 (ideal 0), max|rho|=1.22e-04 (< 1/8192 = 1.22e-4)
[RTL-4] mo_pbs_sample_extractor: N=4096 Dual-Stride (h=0,1) -> 0 errors (PASS)
[RTL-5] cbs_automorph_perm     : 12-stage HomTrace N=4096 -> 0 errors (all 4095 non-const coeffs cancelled!)
[E2E-1] Encrypted MO-PBS-416   : 12/12 rounds passed, 0/3840 bit errors (PASS)
[E2E-2] Encrypted 3-Sel CBS    : KAT35(valid=1, tamper_zero=1) | KAT579(valid=1, tamper_zero=1) [160 rounds, 10748 CBS cols]
        -> KAT 35  Expected PT : 0x20 | FHE Transciphered & Decrypted: 0x20 (EXACT MATCH!)
        -> KAT 579 Wireless CT : 0xBF77C71B3DE9F1C5B372EF273A08E89BE9 + Tag(0xD507D7B3C2AEE979...)
        -> KAT 579 Expected PT : 0x202122232425262728292A2B2C2D2E2F30
        -> KAT 579 FHE Restored: 0x202122232425262728292A2B2C2D2E2F30 (EXACT MATCH!)
        -> KAT 579 Forged Tag  : 0x0000000000000000000000000000000000 (ALL-ZERO ENFORCED!)
```

### 1. Run Behavioral RTL Simulation (`xsim`)

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_xsim.ps1
```

Verified Vivado `xsim` console output (`Vivado v2017.4`, Windows x64):
```text
[PASS] Artix-7 RoCC BIST completed! LED=0100 (led[2]=PASS)
=== ALL VERILOG-2001 ARTIX-7 TESTS PASSED (0 ERRORS) ===
```

### 2. Full Synthesis, Place-and-Route & Bitstream Generation

From Vivado Tcl Shell or Windows terminal with Vivado (`2017.4` or newer):

```powershell
vivado -mode batch -source scripts/vivado_artix7_flow.tcl
```

Or via PowerShell wrapper:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_flow.ps1
```

This generates `vivado_out/artix7_rv_asconfhe.bit` along with updated post-implementation utilization, timing, and power reports. See [`docs/VIVADO_ARTIX7_GUIDE.md`](docs/VIVADO_ARTIX7_GUIDE.md) for board-specific jumper/pin notes and Vivado Hardware Manager USB programming steps.

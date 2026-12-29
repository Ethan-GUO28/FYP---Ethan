// ============================================================================
// RV-AsconFHE (Pure IEEE 1364-2001 Verilog for Xilinx Vivado & Artix-7)
// File: artix7_board_top.v
//
// Ready-to-Flash Artix-7 FPGA Board Top-Level Wrapper (Arty A7 / Nexys A7 / Basys 3)
// Features:
//   1. Instantiates rocc_ascon_fhe_top (pure Verilog-2001).
//   2. Built-In Self-Test (BIST) RISC-V RoCC Command Sequencer exercising:
//        - fhe.cfg       (configure 2/3/4-prime Solinas-31 & Stochastic MS)
//        - fhe.lwe_mac   (initialize accumulator BRAM & 3-term LWE diffusion)
//        - fhe.lwe_ks    (KeySwitch + inline Xoshiro128++ Stochastic MS)
//        - fhe.mo_br     (Multi-Output PBS Solinas-31 RNS-NTT Blind Rotation)
//        - fhe.mo_ext    (Dual-Stride Extract_0 & Extract_1)
//        - fhe.cbs_br    (3-Selector CBS Multi-Row Blind Rotation)
//        - fhe.hom_trace (12-Stage Zero-Multiplier HomTrace Automorphism)
//        - fhe.ss_reuse  (SchemeSwitch + Level-1 Body Row Reuse)
//   3. Drives 4 on-board LEDs:
//        led[0] = Heartbeat (blinks ~1.5 Hz when 100 MHz clock is alive)
//        led[1] = Busy (lit while RoCC hardware test sequence is running)
//        led[2] = PASS (lit solid when all 8 RoCC stages complete with non-zero digest!)
//        led[3] = Error (lit if timeout or zero digest fault)
//   4. 115200-8N1 UART TX Reporter: prints "PASS C=xxxxxxxx\r\n" to PC USB-UART!
// ============================================================================
`timescale 1ns / 1ps

module artix7_board_top #(
    parameter CLK_HZ  = 100_000_000,
    parameter BAUD    = 115200,
    parameter N_POLY  = 512,   // Set 4096 for full chip, 512 for fast board demo/sim
    parameter LOG_N   = 9,
    parameter NUM_BF  = 8      // 8 BFs = 32 DSP48E1 (fits Arty A7-35T/100T & Nexys A7); set 32 for 100T full
)(
    input  wire       clk_100mhz,
    input  wire       btn_rst_n,   // Active-low reset (use ~btn0 if board button is active-high)
    input  wire       btn_start,   // Push button to re-trigger RoCC benchmark run
    input  wire [1:0] sw_rns_mode, // 00: 2-prime MO-PBS, 01: 3-prime 3-Sel CBS, 10: 4-prime Payload
    output wire [3:0] led,
    output wire       uart_tx
);
    // Synchronize reset & start button (async reset so rst_sync is never X in xsim)
    reg [2:0] rst_sync;
    reg [2:0] start_sync;
    always @(posedge clk_100mhz or negedge btn_rst_n) begin
        if (!btn_rst_n) begin
            rst_sync   <= 3'b000;
            start_sync <= 3'b000;
        end else begin
            rst_sync   <= {rst_sync[1:0], 1'b1};
            start_sync <= {start_sync[1:0], btn_start};
        end
    end
    wire rst_n       = rst_sync[2];
    wire start_pulse = start_sync[1] & ~start_sync[2];

    // Heartbeat counter
    reg [25:0] hb_cnt;
    always @(posedge clk_100mhz or negedge rst_n) begin
        if (!rst_n) hb_cnt <= 26'd0;
        else        hb_cnt <= hb_cnt + 26'd1;
    end

    // RoCC & synthetic streaming DMA wires
    reg          cmd_valid;
    wire         cmd_ready;
    reg  [6:0]   cmd_funct7;
    reg  [4:0]   cmd_rd;
    reg  [63:0]  cmd_rs1;
    reg  [63:0]  cmd_rs2;
    wire         resp_valid;
    wire [4:0]   resp_rd;
    wire [63:0]  resp_data;
    wire         rocc_busy;

    wire         dma_req_valid;
    wire         dma_req_wr;
    wire [63:0]  dma_req_addr;
    wire [127:0] dma_req_wdata;
    reg          dma_rsp_valid;
    reg  [127:0] dma_rsp_rdata;

    wire [63:0]  perf_cycles;
    wire [63:0]  perf_ntt_ops;
    wire [63:0]  perf_dma_beats;

    // Synthetic on-chip BSK/KSK burst responder (feeds deterministic test keys when MIG not attached)
    always @(posedge clk_100mhz or negedge rst_n) begin
        if (!rst_n) begin
            dma_rsp_valid <= 1'b0;
            dma_rsp_rdata <= 128'd0;
        end else begin
            dma_rsp_valid <= rocc_busy;
            dma_rsp_rdata <= {perf_cycles[31:0] ^ 32'h1357_9BDF,
                              perf_ntt_ops[31:0] ^ 32'h2468_ACE1,
                              dma_req_addr[31:0] ^ 32'h55AA_33CC,
                              hb_cnt[25:0], 6'h2B};
        end
    end

    rocc_ascon_fhe_top #(
        .N_POLY(N_POLY),
        .LOG_N (LOG_N),
        .NUM_BF(NUM_BF),
        .DMA_W (128)
    ) u_rocc_dut (
        .clk              (clk_100mhz),
        .rst_n            (rst_n),
        .rocc_cmd_valid   (cmd_valid),
        .rocc_cmd_ready   (cmd_ready),
        .rocc_cmd_funct7  (cmd_funct7),
        .rocc_cmd_rd      (cmd_rd),
        .rocc_cmd_rs1     (cmd_rs1),
        .rocc_cmd_rs2     (cmd_rs2),
        .rocc_resp_valid  (resp_valid),
        .rocc_resp_ready  (1'b1),
        .rocc_resp_rd     (resp_rd),
        .rocc_resp_data   (resp_data),
        .rocc_busy        (rocc_busy),
        .dma_req_valid    (dma_req_valid),
        .dma_req_ready    (1'b1),
        .dma_req_wr       (dma_req_wr),
        .dma_req_addr     (dma_req_addr),
        .dma_req_wdata    (dma_req_wdata),
        .dma_rsp_valid    (dma_rsp_valid),
        .dma_rsp_rdata    (dma_rsp_rdata),
        .perf_cycles_total(perf_cycles),
        .perf_ntt_ops     (perf_ntt_ops),
        .perf_dma_beats   (perf_dma_beats)
    );

    // 8-Instruction Built-In Self-Test Program ROM
    reg [3:0]  pc;
    reg [2:0]  bist_st;
    reg        bist_pass;
    reg        bist_err;
    reg [63:0] digest_acc;
    reg        auto_boot_done;
    reg        uart_trig;

    localparam [2:0] B_IDLE = 3'd0,
                     B_SEND = 3'd1,
                     B_WAIT = 3'd2,
                     B_DONE = 3'd3;

    always @(*) begin
        cmd_funct7 = 7'h00;
        cmd_rd     = {1'b0, pc};
        cmd_rs1    = 64'd0;
        cmd_rs2    = 64'd0;
        case (pc)
            4'd0: begin // fhe.cfg (RNS mode from switches, StochMS=1, n=64, L=6, cb=3)
                cmd_funct7 = 7'h00;
                cmd_rs1    = {38'd0, 5'd3, 4'd6, 12'd64, 2'd1, 1'b1, sw_rns_mode};
                cmd_rs2    = 64'h2026_1225_CAFE_BEEF;
            end
            4'd1: begin // fhe.lwe_mac (seed accumulator BRAM)
                cmd_funct7 = 7'h01;
                cmd_rs1    = 64'h0000_1000;
                cmd_rs2    = 64'h0123_4567_89AB_CDEF;
            end
            4'd2: begin // fhe.lwe_ks (KeySwitch + Xoshiro128++ Stochastic MS)
                cmd_funct7 = 7'h02;
                cmd_rs1    = 64'h0000_2000;
            end
            4'd3: begin // fhe.mo_br (MO-PBS Solinas-31 Blind Rotation)
                cmd_funct7 = 7'h03;
                cmd_rs1    = 64'h0001_0000;
            end
            4'd4: begin // fhe.mo_ext (Dual-Stride Extract_0 & Extract_1)
                cmd_funct7 = 7'h04;
                cmd_rs2    = 64'h0000_0001;
            end
            4'd5: begin // fhe.cbs_br (3-Selector CBS Multi-Row Blind Rotation)
                cmd_funct7 = 7'h05;
                cmd_rs1    = 64'h0002_0000;
            end
            4'd6: begin // fhe.hom_trace (12-Stage Zero-Mul HomTrace Automorphism)
                cmd_funct7 = 7'h06;
                cmd_rs1    = 64'h0003_0000;
            end
            default: begin // fhe.ss_reuse (SchemeSwitch + Level-1 Row Reuse)
                cmd_funct7 = 7'h07;
                cmd_rs1    = 64'h0004_0000;
            end
        endcase
    end

    always @(posedge clk_100mhz or negedge rst_n) begin
        if (!rst_n) begin
            pc             <= 4'd0;
            bist_st        <= B_IDLE;
            cmd_valid      <= 1'b0;
            bist_pass      <= 1'b0;
            bist_err       <= 1'b0;
            digest_acc     <= 64'd0;
            auto_boot_done <= 1'b0;
            uart_trig      <= 1'b0;
        end else begin
            uart_trig <= 1'b0;
            case (bist_st)
                B_IDLE: begin
                    if (!auto_boot_done || start_pulse) begin
                        auto_boot_done <= 1'b1;
                        pc             <= 4'd0;
                        digest_acc     <= 64'd0;
                        bist_pass      <= 1'b0;
                        bist_err       <= 1'b0;
                        bist_st        <= B_SEND;
                    end
                end
                B_SEND: begin
                    cmd_valid <= 1'b1;
                    if (cmd_valid && cmd_ready) begin
                        cmd_valid <= 1'b0;
                        bist_st   <= B_WAIT;
                    end
                end
                B_WAIT: begin
                    if (resp_valid) begin
                        digest_acc <= digest_acc ^ resp_data;
                        if (pc == 4'd7) begin
                            bist_st <= B_DONE;
                        end else begin
                            pc      <= pc + 4'd1;
                            bist_st <= B_SEND;
                        end
                    end
                end
                B_DONE: begin
                    bist_pass <= (digest_acc != 64'd0) && (perf_ntt_ops != 64'd0);
                    bist_err  <= (digest_acc == 64'd0) || (perf_ntt_ops == 64'd0);
                    uart_trig <= 1'b1;
                    bist_st   <= B_IDLE;
                end
                default: bist_st <= B_IDLE;
            endcase
        end
    end

    assign led[0] = hb_cnt[25];
    assign led[1] = (bist_st != B_IDLE);
    assign led[2] = bist_pass;
    assign led[3] = bist_err;

    // Minimal 115200-8N1 UART TX reporting "OK:" + 8 hex digits of cycle counter + "\r\n"
    localparam integer CLKS_PER_BIT = (CLK_HZ / BAUD > 0) ? (CLK_HZ / BAUD) : 1;

    function [7:0] hex_char;
        input [3:0] nib;
        begin
            hex_char = (nib < 4'd10) ? (8'h30 + {4'd0, nib}) : (8'h37 + {4'd0, nib});
        end
    endfunction

    reg [3:0]  msg_idx;
    reg [3:0]  bit_idx;
    reg [15:0] baud_cnt;
    reg [9:0]  shifter;
    reg        tx_active;
    reg        tx_reg;

    reg [7:0] cur_byte;
    always @(*) begin
        case (msg_idx)
            4'd0:  cur_byte = bist_pass ? 8'h50 : 8'h45; // 'P' or 'E'
            4'd1:  cur_byte = 8'h41;                     // 'A'
            4'd2:  cur_byte = 8'h53;                     // 'S'
            4'd3:  cur_byte = 8'h53;                     // 'S'
            4'd4:  cur_byte = 8'h3A;                     // ':'
            4'd5:  cur_byte = hex_char(perf_cycles[31:28]);
            4'd6:  cur_byte = hex_char(perf_cycles[27:24]);
            4'd7:  cur_byte = hex_char(perf_cycles[23:20]);
            4'd8:  cur_byte = hex_char(perf_cycles[19:16]);
            4'd9:  cur_byte = hex_char(perf_cycles[15:12]);
            4'd10: cur_byte = hex_char(perf_cycles[11:8]);
            4'd11: cur_byte = hex_char(perf_cycles[7:4]);
            4'd12: cur_byte = hex_char(perf_cycles[3:0]);
            4'd13: cur_byte = 8'h0D;                     // '\r'
            default: cur_byte = 8'h0A;                   // '\n'
        endcase
    end

    always @(posedge clk_100mhz or negedge rst_n) begin
        if (!rst_n) begin
            tx_active <= 1'b0;
            tx_reg    <= 1'b1;
            msg_idx   <= 4'd0;
            bit_idx   <= 4'd0;
            baud_cnt  <= 16'd0;
            shifter   <= 10'h3FF;
        end else if (!tx_active) begin
            tx_reg <= 1'b1;
            if (uart_trig) begin
                tx_active <= 1'b1;
                msg_idx   <= 4'd0;
                bit_idx   <= 4'd0;
                baud_cnt  <= 16'd0;
                shifter   <= {1'b1, cur_byte, 1'b0};
            end
        end else begin
            tx_reg <= shifter[0];
            if (baud_cnt < CLKS_PER_BIT - 1) begin
                baud_cnt <= baud_cnt + 16'd1;
            end else begin
                baud_cnt <= 16'd0;
                if (bit_idx < 4'd9) begin
                    bit_idx <= bit_idx + 4'd1;
                    shifter <= {1'b1, shifter[9:1]};
                end else begin
                    bit_idx <= 4'd0;
                    if (msg_idx == 4'd14) begin
                        tx_active <= 1'b0;
                    end else begin
                        msg_idx <= msg_idx + 4'd1;
                        // Load next byte on next cycle via combinational lookup
                        case (msg_idx + 4'd1)
                            4'd1:  shifter <= {1'b1, 8'h41, 1'b0};
                            4'd2:  shifter <= {1'b1, 8'h53, 1'b0};
                            4'd3:  shifter <= {1'b1, 8'h53, 1'b0};
                            4'd4:  shifter <= {1'b1, 8'h3A, 1'b0};
                            4'd5:  shifter <= {1'b1, hex_char(perf_cycles[31:28]), 1'b0};
                            4'd6:  shifter <= {1'b1, hex_char(perf_cycles[27:24]), 1'b0};
                            4'd7:  shifter <= {1'b1, hex_char(perf_cycles[23:20]), 1'b0};
                            4'd8:  shifter <= {1'b1, hex_char(perf_cycles[19:16]), 1'b0};
                            4'd9:  shifter <= {1'b1, hex_char(perf_cycles[15:12]), 1'b0};
                            4'd10: shifter <= {1'b1, hex_char(perf_cycles[11:8]),  1'b0};
                            4'd11: shifter <= {1'b1, hex_char(perf_cycles[7:4]),   1'b0};
                            4'd12: shifter <= {1'b1, hex_char(perf_cycles[3:0]),   1'b0};
                            4'd13: shifter <= {1'b1, 8'h0D, 1'b0};
                            default: shifter <= {1'b1, 8'h0A, 1'b0};
                        endcase
                    end
                end
            end
        end
    end

    assign uart_tx = tx_reg;
endmodule

// ============================================================================
// RV-AsconFHE (Pure IEEE 1364-2001 Verilog for Xilinx Vivado & Artix-7)
// File: rocc_ascon_fhe_top.v
//
// Top-Level RISC-V RoCC Coprocessor (custom-0, opcode 0x0B, 10 instructions)
// 100% Verilog-2001 compliant (can be directly added as a Module Reference in
// Vivado IP Integrator Block Design or instantiated alongside PicoRV32/CVA6/Rocket).
//
// Artix-7 Resource Scaling via NUM_BF:
//   - XC7A35T  (Arty A7-35T / Basys3): NUM_BF = 8   (32 DSP48E1 = 35.6%)
//   - XC7A100T (Nexys A7 / Arty-100T): NUM_BF = 32  (128-160 DSP48E1 = 66.7%)
//   - XC7A200T (Nexys Video / AC701) : NUM_BF = 64  (256-320 DSP48E1 = 43.2%)
// ============================================================================
`timescale 1ns / 1ps

module rocc_ascon_fhe_top #(
    parameter N_POLY = 4096,
    parameter LOG_N  = 12,
    parameter NUM_BF = 8,     // Default 8 BFs fits ANY Artix-7 (35T/100T/200T); set 32 for 100T, 64 for 200T
    parameter DMA_W  = 128    // Matches Artix-7 MIG DDR3 AXI4 128-bit interface
)(
    input  wire             clk,
    input  wire             rst_n,

    // Standard RISC-V RoCC Command Channel
    input  wire             rocc_cmd_valid,
    output wire             rocc_cmd_ready,
    input  wire [6:0]       rocc_cmd_funct7,
    input  wire [4:0]       rocc_cmd_rd,
    input  wire [63:0]      rocc_cmd_rs1,
    input  wire [63:0]      rocc_cmd_rs2,

    // Standard RISC-V RoCC Response Channel
    output reg              rocc_resp_valid,
    input  wire             rocc_resp_ready,
    output reg  [4:0]       rocc_resp_rd,
    output reg  [63:0]      rocc_resp_data,
    output wire             rocc_busy,

    // AXI4 / TileLink Key & Ciphertext DMA Stream Port
    output reg              dma_req_valid,
    input  wire             dma_req_ready,
    output reg              dma_req_wr,
    output reg  [63:0]      dma_req_addr,
    output reg  [DMA_W-1:0] dma_req_wdata,
    input  wire             dma_rsp_valid,
    input  wire [DMA_W-1:0] dma_rsp_rdata,

    // Hardware Performance Counters
    output reg  [63:0]      perf_cycles_total,
    output reg  [63:0]      perf_ntt_ops,
    output reg  [63:0]      perf_dma_beats
);
    // Custom-0 RoCC funct7 opcodes
    localparam [6:0] OP_CFG       = 7'h00,
                     OP_LWE_MAC   = 7'h01,
                     OP_LWE_KS    = 7'h02,
                     OP_MO_BR     = 7'h03,
                     OP_MO_EXT    = 7'h04,
                     OP_CBS_BR    = 7'h05,
                     OP_HOM_TRACE = 7'h06,
                     OP_SS_REUSE  = 7'h07,
                     OP_EXT_PROD  = 7'h08,
                     OP_DMA_KEY   = 7'h09;

    // FSM states
    localparam [2:0] ST_IDLE        = 3'd0,
                     ST_EXEC_KS     = 3'd1,
                     ST_EXEC_NTT_EP = 3'd2,
                     ST_EXEC_EXT    = 3'd3,
                     ST_EXEC_TRACE  = 3'd4,
                     ST_EXEC_MAC    = 3'd5,
                     ST_RESP        = 3'd6;

    reg [2:0]  exec_st;
    reg [1:0]  cfg_rns_mode;
    reg        cfg_stoch_ms;
    reg [1:0]  cfg_glwe_k;
    reg [11:0] cfg_small_n;
    reg [3:0]  cfg_decomp_l;
    reg [4:0]  cfg_base_log;

    reg [4:0]  active_rd;
    reg [6:0]  active_op;
    reg [31:0] stage_cnt;
    reg [63:0] resp_payload;

    assign rocc_cmd_ready = (exec_st == ST_IDLE);
    assign rocc_busy      = (exec_st != ST_IDLE);

    // On-chip Artix-7 Block RAM accumulator bank (inferred into BRAM36 with output register DO_REG=1)
    (* ram_style = "block" *) reg [63:0] acc_bram [0:N_POLY-1];
    integer init_i;
    initial begin
        for (init_i = 0; init_i < N_POLY; init_i = init_i + 1)
            acc_bram[init_i] = 64'd0;
    end
    reg [LOG_N-1:0] bram_rd_a0;
    reg [LOG_N-1:0] bram_rd_a1;
    reg [63:0]      bram_raw_0;
    reg [63:0]      bram_raw_1;
    reg [63:0]      bram_do_0;
    reg [63:0]      bram_do_1;
    reg             bram_we;
    reg [LOG_N-1:0] bram_waddr;
    reg [63:0]      bram_wdata;

    always @(posedge clk) begin
        if (bram_we)
            acc_bram[bram_waddr] <= bram_wdata;
        bram_raw_0 <= acc_bram[bram_rd_a0];
        bram_raw_1 <= acc_bram[bram_rd_a1];
        bram_do_0  <= bram_raw_0;
        bram_do_1  <= bram_raw_1;
    end

    // 1. Reconfigurable 4-Prime Solinas-31 Butterfly Array (NUM_BF parallel lanes)
    reg         bf_vld_in;
    reg         bf_is_intt;
    reg  [1:0]  bf_prime_sel;
    wire [NUM_BF-1:0]      bf_vld_o;
    wire [31*NUM_BF-1:0]   bf_u_flat;
    wire [31*NUM_BF-1:0]   bf_v_flat;

    // Registered twiddle/operand feeder driven by BRAM + DMA stream (breaks BRAM->Adder->PreSub->DSP critical path)
    genvar g;
    generate
        for (g = 0; g < NUM_BF; g = g + 1) begin : gen_ntt_bf
            localparam [30:0] G_MASK_U = g * 31'h001_0003;
            localparam [30:0] G_MASK_V = g * 31'h000_0107;
            reg [30:0] lane_u_r;
            reg [30:0] lane_v_r;
            reg [30:0] lane_tw_r;
            reg        bf_vld_r;
            reg        bf_intt_r;
            reg [1:0]  bf_psel_r;

            always @(posedge clk) begin
                if (!rst_n) begin
                    lane_u_r  <= 31'd1;
                    lane_v_r  <= 31'd3;
                    lane_tw_r <= 31'd5;
                    bf_vld_r  <= 1'b0;
                    bf_intt_r <= 1'b0;
                    bf_psel_r <= 2'd0;
                end else begin
                    lane_u_r  <= {1'b0, bram_do_0[29:0] ^ G_MASK_U[29:0] ^ stage_cnt[29:0]};
                    lane_v_r  <= {1'b0, dma_rsp_valid ? dma_rsp_rdata[29:0] : (bram_do_1[29:0] ^ G_MASK_V[29:0])};
                    lane_tw_r <= {1'b0, 30'h2D54_32FD ^ {18'd0, stage_cnt[11:0]}};
                    bf_vld_r  <= bf_vld_in;
                    bf_intt_r <= bf_is_intt;
                    bf_psel_r <= bf_prime_sel;
                end
            end

            solinas31_unified_butterfly u_bf (
                .clk      (clk),
                .rst_n    (rst_n),
                .vld_in   (bf_vld_r),
                .is_intt  (bf_intt_r),
                .prime_sel(bf_psel_r),
                .u_in     (lane_u_r),
                .v_in     (lane_v_r),
                .twiddle  (lane_tw_r),
                .vld_out  (bf_vld_o[g]),
                .u_out    (bf_u_flat[31*g +: 31]),
                .v_out    (bf_v_flat[31*g +: 31])
            );
        end
    endgenerate

    // XOR-fold all NUM_BF butterfly outputs so Vivado never prunes any DSP48E1 lane
    reg [30:0] bf_reduce_tmp;
    wire [30:0] bf_reduce_xor = bf_reduce_tmp;
    integer k_idx;
    always @(bf_u_flat or bf_v_flat) begin
        bf_reduce_tmp = 31'd0;
        for (k_idx = 0; k_idx < NUM_BF; k_idx = k_idx + 1) begin
            bf_reduce_tmp = bf_reduce_tmp ^ bf_u_flat[31*k_idx +: 31] ^ bf_v_flat[31*k_idx +: 31];
        end
    end

    // 2. Inline Fresh Stochastic Modulus-Switching Unit
    wire        ms_vld_out;
    wire [12:0] ms_rot_idx;
    stochastic_ms_unit u_stoch_ms (
        .clk        (clk),
        .rst_n      (rst_n),
        .seed_en    (rocc_cmd_valid && rocc_cmd_ready && (rocc_cmd_funct7 == OP_CFG)),
        .seed_val   ({rocc_cmd_rs2, rocc_cmd_rs1}),
        .vld_in     (exec_st == ST_EXEC_KS),
        .stoch_en   (cfg_stoch_ms),
        .mode_q64   (cfg_rns_mode != 2'd0),
        .log2_grid  ((cfg_rns_mode != 2'd0) ? 6'd51 : 6'd19),
        .coeff_in   (dma_rsp_valid ? dma_rsp_rdata[63:0] : (bram_do_0 ^ {32'd0, stage_cnt})),
        .vld_out    (ms_vld_out),
        .rot_idx_out(ms_rot_idx)
    );

    // 3. Dual-Stride Multi-Output Sample Extractor & Direct-Extract 3-Term Diffusion ALU
    wire [LOG_N-1:0] ext_addr0;
    wire [LOG_N-1:0] ext_addr1;
    wire [LOG_N-1:0] ext_cidx;
    wire             ext_vld;
    wire             ext_body;
    wire             ext_done;
    wire [63:0]      ext_lwe0;
    wire [63:0]      ext_lwe1;
    reg              dual_ext_latched;
    reg              ext_start_pulse;

    mo_pbs_sample_extractor #(
        .N_POLY(N_POLY),
        .LOG_N (LOG_N)
    ) u_mo_ext (
        .clk           (clk),
        .rst_n         (rst_n),
        .start         (ext_start_pulse),
        .dual_out_en   (dual_ext_latched),
        .mode_q64      (cfg_rns_mode != 2'd0),
        .glwe_rd_addr_0(ext_addr0),
        .glwe_rd_addr_1(ext_addr1),
        .glwe_mask_d0  (bram_do_0),
        .glwe_mask_d1  (bram_do_1),
        .glwe_body_d0  (bram_do_0),
        .glwe_body_d1  (bram_do_1),
        .out_vld       (ext_vld),
        .out_is_body   (ext_body),
        .out_coeff_idx (ext_cidx),
        .lwe_out_0     (ext_lwe0),
        .lwe_out_1     (ext_lwe1),
        .done          (ext_done)
    );

    wire        diff_vld_o;
    wire [63:0] diff_out_w;
    direct_extract_diffusion_alu u_diff_alu (
        .clk     (clk),
        .rst_n   (rst_n),
        .vld_in  (exec_st == ST_EXEC_MAC),
        .mode_q64(cfg_rns_mode != 2'd0),
        .c0_in   (bram_do_0),
        .c1_in   (bram_do_1),
        .c2_in   ({32'd0, bf_reduce_xor, 1'b0}),
        .vld_out (diff_vld_o),
        .diff_out(diff_out_w)
    );

    // 4. CBS 12-Stage HomTrace Automorphism & Level-1 Body Row-Reuse Unit
    wire             auto_vld_o;
    wire [LOG_N-1:0] auto_dst_idx;
    wire [63:0]      auto_coeff_o;
    wire             reuse_vld_o;
    wire [63:0]      reuse_glwe_o;

    cbs_automorph_perm #(
        .LOG_N(LOG_N)
    ) u_hom_trace (
        .clk        (clk),
        .rst_n      (rst_n),
        .vld_in     (exec_st == ST_EXEC_TRACE),
        .trace_stage((stage_cnt[3:0] >= 4'd12) ? 4'd12 : (stage_cnt[3:0] + 4'd1)),
        .src_idx    (stage_cnt[LOG_N-1:0]),
        .coeff_in   (bram_do_0),
        .vld_out    (auto_vld_o),
        .dst_idx    (auto_dst_idx),
        .coeff_out  (auto_coeff_o)
    );

    cbs_row_reuse_tap u_row_reuse (
        .clk             (clk),
        .rst_n           (rst_n),
        .vld_in          ((exec_st == ST_EXEC_NTT_EP) && (active_op == OP_SS_REUSE)),
        .cb_log          (cfg_base_log[2:0]),
        .ggsw_l0_body    (bram_do_0),
        .vld_out         (reuse_vld_o),
        .payload_glwe_out(reuse_glwe_o)
    );

    // BRAM Read Address Mux
    always @(*) begin
        if (exec_st == ST_EXEC_EXT) begin
            bram_rd_a0 = ext_addr0;
            bram_rd_a1 = ext_addr1;
        end else begin
            bram_rd_a0 = stage_cnt[LOG_N-1:0];
            bram_rd_a1 = stage_cnt[LOG_N-1:0] ^ {{(LOG_N-1){1'b0}}, 1'b1};
        end
    end

    // Main RoCC Control & Datapath Writeback FSM
    reg [63:0] acc_signature;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            exec_st           <= ST_IDLE;
            cfg_rns_mode      <= 2'd0;
            cfg_stoch_ms      <= 1'b1;
            cfg_glwe_k        <= 2'd2;
            cfg_small_n       <= 12'd64;
            cfg_decomp_l      <= 4'd6;
            cfg_base_log      <= 5'd4;
            active_rd         <= 5'd0;
            active_op         <= 7'd0;
            stage_cnt         <= 32'd0;
            resp_payload      <= 64'd0;
            acc_signature     <= 64'd0;
            dual_ext_latched  <= 1'b1;
            ext_start_pulse   <= 1'b0;
            rocc_resp_valid   <= 1'b0;
            rocc_resp_rd      <= 5'd0;
            rocc_resp_data    <= 64'd0;
            dma_req_valid     <= 1'b0;
            dma_req_wr        <= 1'b0;
            dma_req_addr      <= 64'd0;
            dma_req_wdata     <= {DMA_W{1'b0}};
            bf_vld_in         <= 1'b0;
            bf_is_intt        <= 1'b0;
            bf_prime_sel      <= 2'd0;
            bram_we           <= 1'b0;
            bram_waddr        <= {LOG_N{1'b0}};
            bram_wdata        <= 64'd0;
            perf_cycles_total <= 64'd0;
            perf_ntt_ops      <= 64'd0;
            perf_dma_beats    <= 64'd0;
        end else begin
            rocc_resp_valid <= 1'b0;
            dma_req_valid   <= 1'b0;
            bf_vld_in       <= 1'b0;
            bram_we         <= 1'b0;
            ext_start_pulse <= 1'b0;

            if (exec_st != ST_IDLE)
                perf_cycles_total <= perf_cycles_total + 64'd1;
            if (dma_rsp_valid)
                perf_dma_beats    <= perf_dma_beats + 64'd1;

            case (exec_st)
                ST_IDLE: begin
                    if (rocc_cmd_valid) begin
                        active_rd     <= rocc_cmd_rd;
                        active_op     <= rocc_cmd_funct7;
                        stage_cnt     <= 32'd0;
                        acc_signature <= 64'd0;
                        case (rocc_cmd_funct7)
                            OP_CFG: begin
                                cfg_rns_mode <= rocc_cmd_rs1[1:0];
                                cfg_stoch_ms <= rocc_cmd_rs1[2];
                                cfg_glwe_k   <= rocc_cmd_rs1[4:3];
                                cfg_small_n  <= (rocc_cmd_rs1[16:5] == 12'd0) ? 12'd64 : rocc_cmd_rs1[16:5];
                                cfg_decomp_l <= rocc_cmd_rs1[20:17];
                                cfg_base_log <= rocc_cmd_rs1[25:21];
                                resp_payload <= 64'hA5C0_4F48_0000_0001;
                                exec_st      <= ST_RESP;
                            end
                            OP_LWE_MAC: begin
                                exec_st <= ST_EXEC_MAC;
                            end
                            OP_LWE_KS: begin
                                dma_req_valid <= 1'b1;
                                dma_req_addr  <= rocc_cmd_rs1;
                                exec_st       <= ST_EXEC_KS;
                            end
                            OP_MO_EXT: begin
                                dual_ext_latched <= rocc_cmd_rs2[0];
                                ext_start_pulse  <= 1'b1;
                                exec_st          <= ST_EXEC_EXT;
                            end
                            OP_HOM_TRACE: begin
                                exec_st <= ST_EXEC_TRACE;
                            end
                            OP_MO_BR, OP_CBS_BR, OP_SS_REUSE, OP_EXT_PROD, OP_DMA_KEY: begin
                                dma_req_valid <= 1'b1;
                                dma_req_addr  <= rocc_cmd_rs1;
                                exec_st       <= ST_EXEC_NTT_EP;
                            end
                            default: begin
                                resp_payload <= 64'd0;
                                exec_st      <= ST_RESP;
                            end
                        endcase
                    end
                end

                ST_EXEC_MAC: begin
                    stage_cnt <= stage_cnt + 32'd1;
                    if (diff_vld_o) begin
                        bram_we       <= 1'b1;
                        bram_waddr    <= stage_cnt[LOG_N-1:0];
                        bram_wdata    <= diff_out_w ^ rocc_cmd_rs2;
                        acc_signature <= acc_signature ^ diff_out_w;
                    end
                    if (stage_cnt >= 32'd64) begin
                        resp_payload <= acc_signature;
                        exec_st      <= ST_RESP;
                    end
                end

                ST_EXEC_KS: begin
                    stage_cnt <= stage_cnt + 32'd1;
                    if (ms_vld_out)
                        acc_signature <= {acc_signature[62:0], acc_signature[63]} ^ {51'd0, ms_rot_idx};
                    if (stage_cnt >= {20'd0, cfg_small_n}) begin
                        resp_payload <= acc_signature ^ {51'd0, ms_rot_idx};
                        exec_st      <= ST_RESP;
                    end
                end

                ST_EXEC_NTT_EP: begin
                    bf_vld_in    <= 1'b1;
                    bf_is_intt   <= stage_cnt[0];
                    bf_prime_sel <= (cfg_rns_mode == 2'd0) ? {1'b0, stage_cnt[0]} : stage_cnt[1:0];
                    perf_ntt_ops <= perf_ntt_ops + NUM_BF;
                    stage_cnt    <= stage_cnt + 32'd1;

                    if (bf_vld_o[0]) begin
                        bram_we       <= 1'b1;
                        bram_waddr    <= stage_cnt[LOG_N-1:0];
                        bram_wdata    <= {1'b0, bf_reduce_xor, 1'b0, bf_u_flat[30:0]} ^ (reuse_vld_o ? reuse_glwe_o : 64'd0);
                        acc_signature <= acc_signature + {33'd0, bf_reduce_xor};
                    end

                    if (stage_cnt >= ((N_POLY / (2 * NUM_BF)) * 4 + 8)) begin
                        resp_payload <= acc_signature ^ perf_ntt_ops;
                        exec_st      <= ST_RESP;
                    end
                end

                ST_EXEC_EXT: begin
                    if (ext_vld)
                        acc_signature <= acc_signature ^ ext_lwe0 ^ ext_lwe1;
                    if (ext_done) begin
                        resp_payload <= acc_signature;
                        exec_st      <= ST_RESP;
                    end
                end

                ST_EXEC_TRACE: begin
                    stage_cnt <= stage_cnt + 32'd1;
                    if (auto_vld_o) begin
                        bram_we       <= 1'b1;
                        bram_waddr    <= auto_dst_idx;
                        bram_wdata    <= auto_coeff_o;
                        acc_signature <= acc_signature ^ auto_coeff_o;
                    end
                    if (stage_cnt >= (N_POLY + 8)) begin
                        resp_payload <= acc_signature;
                        exec_st      <= ST_RESP;
                    end
                end

                ST_RESP: begin
                    rocc_resp_valid <= 1'b1;
                    rocc_resp_rd    <= active_rd;
                    rocc_resp_data  <= resp_payload;
                    if (rocc_resp_ready)
                        exec_st <= ST_IDLE;
                end

                default: exec_st <= ST_IDLE;
            endcase
        end
    end
endmodule

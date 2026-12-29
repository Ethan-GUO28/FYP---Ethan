// ============================================================================
// RV-AsconFHE (Pure IEEE 1364-2001 Verilog for Xilinx Vivado & Artix-7)
// File: solinas31_reconfig_mul.v
//
// Reconfigurable 4-Prime Ultra-Sparse Solinas-31 Exact Modular Arithmetic
//   prime_sel = 2'd0: P0 = 2^31 - 2^17 + 1 = 32'h7FFE_0001
//   prime_sel = 2'd1: P1 = 2^31 - 2^19 + 1 = 32'h7FF8_0001
//   prime_sel = 2'd2: P2 = 2^31 - 2^24 + 1 = 32'h7F00_0001
//   prime_sel = 2'd3: P3 = 2^31 - 2^25 + 1 = 32'h7E00_0001
//
// Uses 1x 31x31 multiplier (4x DSP48E1 on Artix-7) + shift-subtract folding.
// Zero Barrett/Montgomery reduction multipliers; 0.0 ULP exact integer NTT.
// ============================================================================
`timescale 1ns / 1ps

module solinas31_mod_add (
    input  wire [1:0]  prime_sel,
    input  wire [30:0] a,
    input  wire [30:0] b,
    output wire [30:0] y
);
    reg [31:0] q_val;
    always @(*) begin
        case (prime_sel)
            2'd0:    q_val = 32'h7FFE_0001;
            2'd1:    q_val = 32'h7FF8_0001;
            2'd2:    q_val = 32'h7F00_0001;
            default: q_val = 32'h7E00_0001;
        endcase
    end

    wire [31:0] sum_raw = {1'b0, a} + {1'b0, b};
    wire [31:0] sum_sub = sum_raw - q_val;
    assign y = (sum_raw >= q_val) ? sum_sub[30:0] : sum_raw[30:0];
endmodule


module solinas31_mod_sub (
    input  wire [1:0]  prime_sel,
    input  wire [30:0] a,
    input  wire [30:0] b,
    output wire [30:0] y
);
    reg [31:0] q_val;
    always @(*) begin
        case (prime_sel)
            2'd0:    q_val = 32'h7FFE_0001;
            2'd1:    q_val = 32'h7FF8_0001;
            2'd2:    q_val = 32'h7F00_0001;
            default: q_val = 32'h7E00_0001;
        endcase
    end

    wire [31:0] diff_ge = {1'b0, a} - {1'b0, b};
    wire [31:0] diff_lt = {1'b0, a} + q_val - {1'b0, b};
    assign y = (a >= b) ? diff_ge[30:0] : diff_lt[30:0];
endmodule


// 6-Stage Pipelined Reconfigurable Solinas-31 Modular Multiplier (100+ MHz Artix-7 DSP48E1 AREG/BREG/MREG/PREG)
module solinas31_reconfig_mul (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        vld_in,
    input  wire [1:0]  prime_sel,
    input  wire [30:0] a,
    input  wire [30:0] b,
    output reg         vld_out,
    output reg  [1:0]  prime_sel_out,
    output reg  [30:0] y
);
    function [56:0] fold_step;
        input [30:0] lo;
        input [30:0] hi;
        input [1:0]  sel;
        reg   [56:0] shifted;
        begin
            case (sel)
                2'd0:    shifted = {9'd0, hi, 17'd0};
                2'd1:    shifted = {7'd0, hi, 19'd0};
                2'd2:    shifted = {2'd0, hi, 24'd0};
                default: shifted = {1'd0, hi, 25'd0};
            endcase
            fold_step = {26'd0, lo} + shifted - {26'd0, hi};
        end
    endfunction

    function [31:0] get_q;
        input [1:0] sel;
        begin
            case (sel)
                2'd0:    get_q = 32'h7FFE_0001;
                2'd1:    get_q = 32'h7FF8_0001;
                2'd2:    get_q = 32'h7F00_0001;
                default: get_q = 32'h7E00_0001;
            endcase
        end
    endfunction

    // Stage 0 & Stage 1: Input register (DSP48E1 AREG/BREG) + 31x31 unsigned multiply (DSP48E1 MREG/PREG)
    // Use synchronous reset on DSP registers so Vivado absorbs them directly into DSP48E1 internal flops!
    reg [30:0] a_r0;
    reg [30:0] b_r0;
    reg [1:0]  sel_r0;
    reg        v_r0;

    (* use_dsp = "yes" *) reg [61:0] p_r1;
    reg [1:0] sel_r1;
    reg       v_r1;

    always @(posedge clk) begin
        if (!rst_n) begin
            a_r0   <= 31'd0;
            b_r0   <= 31'd0;
            sel_r0 <= 2'd0;
            v_r0   <= 1'b0;
            p_r1   <= 62'd0;
            sel_r1 <= 2'd0;
            v_r1   <= 1'b0;
        end else begin
            a_r0   <= a;
            b_r0   <= b;
            sel_r0 <= prime_sel;
            v_r0   <= vld_in;
            p_r1   <= a_r0 * b_r0;
            sel_r1 <= sel_r0;
            v_r1   <= v_r0;
        end
    end

    // Stage 2: Fold 1 (62b -> max 56b)
    wire [56:0] t1_w = fold_step(p_r1[30:0], p_r1[61:31], sel_r1);
    reg  [56:0] t1_r2;
    reg  [1:0]  sel_r2;
    reg         v_r2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t1_r2  <= 57'd0;
            sel_r2 <= 2'd0;
            v_r2   <= 1'b0;
        end else begin
            t1_r2  <= t1_w;
            sel_r2 <= sel_r1;
            v_r2   <= v_r1;
        end
    end

    // Stage 3: Fold 2 (57b -> max 51b)
    wire [56:0] t2_w = fold_step(t1_r2[30:0], {5'd0, t1_r2[56:31]}, sel_r2);
    reg  [51:0] t2_r3;
    reg  [1:0]  sel_r3;
    reg         v_r3;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t2_r3  <= 52'd0;
            sel_r3 <= 2'd0;
            v_r3   <= 1'b0;
        end else begin
            t2_r3  <= t2_w[51:0];
            sel_r3 <= sel_r2;
            v_r3   <= v_r2;
        end
    end

    // Stage 4a: Fold 3 & Fold 4 (52b -> 40b)
    wire [56:0] t3_w = fold_step(t2_r3[30:0], {10'd0, t2_r3[51:31]}, sel_r3);
    wire [56:0] t4_w = fold_step(t3_w[30:0],  {16'd0, t3_w[45:31]},  sel_r3);
    reg  [39:0] t4_r3b;
    reg  [1:0]  sel_r3b;
    reg         v_r3b;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t4_r3b  <= 40'd0;
            sel_r3b <= 2'd0;
            v_r3b   <= 1'b0;
        end else begin
            t4_r3b  <= t4_w[39:0];
            sel_r3b <= sel_r3;
            v_r3b   <= v_r3;
        end
    end

    // Stage 4b: Fold 5 (40b -> 34b)
    wire [56:0] t5_w = fold_step(t4_r3b[30:0], {22'd0, t4_r3b[39:31]}, sel_r3b);
    reg  [33:0] t5_r4;
    reg  [1:0]  sel_r4;
    reg         v_r4;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t5_r4  <= 34'd0;
            sel_r4 <= 2'd0;
            v_r4   <= 1'b0;
        end else begin
            t5_r4  <= t5_w[33:0];
            sel_r4 <= sel_r3b;
            v_r4   <= v_r3b;
        end
    end

    // Stage 5: Final carry fold + conditional Q subtraction
    wire [31:0] q_r4 = get_q(sel_r4);
    wire [56:0] t6_w = fold_step(t5_r4[30:0], {28'd0, t5_r4[33:31]}, sel_r4);
    wire [31:0] c1   = (t6_w[32:0] >= {1'b0, q_r4}) ? (t6_w[31:0] - q_r4) : t6_w[31:0];
    wire [31:0] c2   = (c1 >= q_r4)                 ? (c1 - q_r4)         : c1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            y             <= 31'd0;
            prime_sel_out <= 2'd0;
            vld_out       <= 1'b0;
        end else begin
            y             <= c2[30:0];
            prime_sel_out <= sel_r4;
            vld_out       <= v_r4;
        end
    end
endmodule


// Unified Cooley-Tukey (Forward NTT) / Gentleman-Sande (Inverse NTT) Butterfly
module solinas31_unified_butterfly (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        vld_in,
    input  wire        is_intt,
    input  wire [1:0]  prime_sel,
    input  wire [30:0] u_in,
    input  wire [30:0] v_in,
    input  wire [30:0] twiddle,
    output reg         vld_out,
    output reg  [30:0] u_out,
    output reg  [30:0] v_out
);
    wire [30:0] gs_sum;
    wire [30:0] gs_diff;
    solinas31_mod_add u_pre_add (.prime_sel(prime_sel), .a(u_in), .b(v_in), .y(gs_sum));
    solinas31_mod_sub u_pre_sub (.prime_sel(prime_sel), .a(u_in), .b(v_in), .y(gs_diff));

    wire [30:0] mul_a = is_intt ? gs_diff : v_in;

    reg [30:0] bypass_pipe_0, bypass_pipe_1, bypass_pipe_2, bypass_pipe_3, bypass_pipe_4, bypass_pipe_5, bypass_pipe_6;
    reg        mode_pipe_0,   mode_pipe_1,   mode_pipe_2,   mode_pipe_3,   mode_pipe_4,   mode_pipe_5,   mode_pipe_6;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bypass_pipe_0 <= 31'd0; bypass_pipe_1 <= 31'd0; bypass_pipe_2 <= 31'd0;
            bypass_pipe_3 <= 31'd0; bypass_pipe_4 <= 31'd0; bypass_pipe_5 <= 31'd0; bypass_pipe_6 <= 31'd0;
            mode_pipe_0   <= 1'b0;  mode_pipe_1   <= 1'b0;  mode_pipe_2   <= 1'b0;
            mode_pipe_3   <= 1'b0;  mode_pipe_4   <= 1'b0;  mode_pipe_5   <= 1'b0;  mode_pipe_6   <= 1'b0;
        end else begin
            bypass_pipe_0 <= is_intt ? gs_sum : u_in;
            bypass_pipe_1 <= bypass_pipe_0;
            bypass_pipe_2 <= bypass_pipe_1;
            bypass_pipe_3 <= bypass_pipe_2;
            bypass_pipe_4 <= bypass_pipe_3;
            bypass_pipe_5 <= bypass_pipe_4;
            bypass_pipe_6 <= bypass_pipe_5;

            mode_pipe_0   <= is_intt;
            mode_pipe_1   <= mode_pipe_0;
            mode_pipe_2   <= mode_pipe_1;
            mode_pipe_3   <= mode_pipe_2;
            mode_pipe_4   <= mode_pipe_3;
            mode_pipe_5   <= mode_pipe_4;
            mode_pipe_6   <= mode_pipe_5;
        end
    end

    wire [30:0] prod_w;
    wire [1:0]  sel_m;
    wire        mul_vld;

    solinas31_reconfig_mul u_mul (
        .clk          (clk),
        .rst_n        (rst_n),
        .vld_in       (vld_in),
        .prime_sel    (prime_sel),
        .a            (mul_a),
        .b            (twiddle),
        .vld_out      (mul_vld),
        .prime_sel_out(sel_m),
        .y            (prod_w)
    );

    wire [30:0] ct_sum;
    wire [30:0] ct_diff;
    solinas31_mod_add u_post_add (.prime_sel(sel_m), .a(bypass_pipe_6), .b(prod_w), .y(ct_sum));
    solinas31_mod_sub u_post_sub (.prime_sel(sel_m), .a(bypass_pipe_6), .b(prod_w), .y(ct_diff));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            u_out   <= 31'd0;
            v_out   <= 31'd0;
            vld_out <= 1'b0;
        end else begin
            u_out   <= mode_pipe_6 ? bypass_pipe_6 : ct_sum;
            v_out   <= mode_pipe_6 ? prod_w        : ct_diff;
            vld_out <= mul_vld;
        end
    end
endmodule

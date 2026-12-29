// ============================================================================
// RV-AsconFHE (Pure IEEE 1364-2001 Verilog for Xilinx Vivado & Artix-7)
// File: stochastic_ms_prng.v
//
// Hardware Fresh Stochastic Modulus-Switching Unit (Xoshiro128++ CSPRNG)
//   Q_U(x) = g * (k + 1[U < r]) mod q,  E[rho_U(x) | history] = 0
//   1 coefficient/cycle inline throughput (0 cycle latency overhead).
// ============================================================================
`timescale 1ns / 1ps

module xoshiro128pp_prng (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         seed_en,
    input  wire [127:0] seed_val,
    input  wire         next_en,
    output wire [31:0]  rand_u32
);
    reg [31:0] s0, s1, s2, s3;

    wire [31:0] sum_03  = s0 + s3;
    wire [31:0] rot7    = {sum_03[24:0], sum_03[31:25]};
    assign rand_u32     = rot7 + s0;

    wire [31:0] t       = {s1[22:0], 9'd0};
    wire [31:0] x2      = s2 ^ s0;
    wire [31:0] x3      = s3 ^ s1;
    wire [31:0] ns1     = s1 ^ x2;
    wire [31:0] ns0     = s0 ^ x3;
    wire [31:0] ns2     = x2 ^ t;
    wire [31:0] ns3     = {x3[20:0], x3[31:21]};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s0 <= 32'h9E37_79B9;
            s1 <= 32'h243F_6A88;
            s2 <= 32'hB7E1_5162;
            s3 <= 32'h85A3_08D3;
        end else if (seed_en) begin
            s0 <= (seed_val[31:0]   == 32'd0) ? 32'h9E37_79B9 : seed_val[31:0];
            s1 <= (seed_val[63:32]  == 32'd0) ? 32'h243F_6A88 : seed_val[63:32];
            s2 <= (seed_val[95:64]  == 32'd0) ? 32'hB7E1_5162 : seed_val[95:64];
            s3 <= (seed_val[127:96] == 32'd0) ? 32'h85A3_08D3 : seed_val[127:96];
        end else if (next_en) begin
            s0 <= ns0;
            s1 <= ns1;
            s2 <= ns2;
            s3 <= ns3;
        end
    end
endmodule


module stochastic_ms_unit (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         seed_en,
    input  wire [127:0] seed_val,
    input  wire         vld_in,
    input  wire         stoch_en,
    input  wire         mode_q64,
    input  wire [5:0]   log2_grid,
    input  wire [63:0]  coeff_in,
    output reg          vld_out,
    output reg  [12:0]  rot_idx_out
);
    wire [31:0] prng_lo;
    wire [31:0] prng_hi;

    xoshiro128pp_prng u_prng0 (
        .clk     (clk),
        .rst_n   (rst_n),
        .seed_en (seed_en),
        .seed_val(seed_val),
        .next_en (vld_in & stoch_en),
        .rand_u32(prng_lo)
    );

    xoshiro128pp_prng u_prng1 (
        .clk     (clk),
        .rst_n   (rst_n),
        .seed_en (seed_en),
        .seed_val(seed_val ^ 128'hA5A5_5A5A_F0F0_0F0F_C3C3_3C3C_9696_6969),
        .next_en (vld_in & stoch_en & mode_q64),
        .rand_u32(prng_hi)
    );

    wire [63:0] x_norm    = mode_q64 ? coeff_in : {32'd0, coeff_in[31:0]};
    wire [63:0] grid_mask = (64'd1 << log2_grid) - 64'd1;
    wire [63:0] half_grid = 64'd1 << (log2_grid - 6'd1);
    wire [63:0] rem       = x_norm & grid_mask;
    wire [63:0] coin      = {prng_hi, prng_lo} & grid_mask;
    wire        round_up  = stoch_en ? (coin < rem) : (rem >= half_grid);
    wire [63:0] q_quot    = (x_norm >> log2_grid) + {63'd0, round_up};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vld_out     <= 1'b0;
            rot_idx_out <= 13'd0;
        end else begin
            vld_out     <= vld_in;
            rot_idx_out <= q_quot[12:0];
        end
    end
endmodule

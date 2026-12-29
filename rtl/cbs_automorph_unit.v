// ============================================================================
// RV-AsconFHE (Pure IEEE 1364-2001 Verilog for Xilinx Vivado & Artix-7)
// File: cbs_automorph_unit.v
//
// Zero-Multiplier 12-Stage HomTrace Galois Automorphism (X -> X^(N/2^(i-1)+1))
// and Level-1 Body Row-Reuse Tap for 3-Selector CBS.
// ============================================================================
`timescale 1ns / 1ps

module cbs_automorph_perm #(
    parameter LOG_N = 12
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             vld_in,
    input  wire [3:0]       trace_stage,   // 1..12
    input  wire [LOG_N-1:0] src_idx,       // k in [0, N-1]
    input  wire [63:0]      coeff_in,
    output reg              vld_out,
    output reg  [LOG_N-1:0] dst_idx,
    output reg  [63:0]      coeff_out
);
    wire [3:0]    shamt      = (LOG_N + 1) - trace_stage;
    wire [LOG_N:0] prod_mod2n = ({1'b0, src_idx} << shamt) + {1'b0, src_idx};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vld_out   <= 1'b0;
            dst_idx   <= {LOG_N{1'b0}};
            coeff_out <= 64'd0;
        end else begin
            vld_out   <= vld_in;
            dst_idx   <= prod_mod2n[LOG_N-1:0];
            coeff_out <= prod_mod2n[LOG_N] ? (64'd0 - coeff_in) : coeff_in;
        end
    end
endmodule


module cbs_row_reuse_tap (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        vld_in,
    input  wire [2:0]  cb_log,
    input  wire [63:0] ggsw_l0_body,
    output reg         vld_out,
    output reg  [63:0] payload_glwe_out
);
    wire [2:0] shift_amt = (cb_log >= 3'd1) ? (cb_log - 3'd1) : 3'd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vld_out          <= 1'b0;
            payload_glwe_out <= 64'd0;
        end else begin
            vld_out          <= vld_in;
            payload_glwe_out <= ggsw_l0_body << shift_amt;
        end
    end
endmodule

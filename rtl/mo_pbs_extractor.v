// ============================================================================
// RV-AsconFHE (Pure IEEE 1364-2001 Verilog for Xilinx Vivado & Artix-7)
// File: mo_pbs_extractor.v
//
// Dual-Stride Multi-Output Sample Extractor (Extract_0 & Extract_1)
// and Direct-Extract 3-Term LWE Linear Diffusion ALU.
// ============================================================================
`timescale 1ns / 1ps

module mo_pbs_sample_extractor #(
    parameter N_POLY = 4096,
    parameter LOG_N  = 12
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             start,
    input  wire             dual_out_en,
    input  wire             mode_q64,
    output reg  [LOG_N-1:0] glwe_rd_addr_0,
    output reg  [LOG_N-1:0] glwe_rd_addr_1,
    input  wire [63:0]      glwe_mask_d0,
    input  wire [63:0]      glwe_mask_d1,
    input  wire [63:0]      glwe_body_d0,
    input  wire [63:0]      glwe_body_d1,
    output reg              out_vld,
    output reg              out_is_body,
    output reg  [LOG_N-1:0] out_coeff_idx,
    output reg  [63:0]      lwe_out_0,
    output reg  [63:0]      lwe_out_1,
    output reg              done
);
    localparam [1:0] ST_IDLE   = 2'd0,
                     ST_MASK   = 2'd1,
                     ST_BODY   = 2'd2,
                     ST_DONE   = 2'd3;

    reg [1:0]       st;
    reg [LOG_N-1:0] idx;
    reg             neg_0;
    reg             neg_1;

    always @(*) begin
        if (st == ST_MASK) begin
            glwe_rd_addr_0 = (idx == {LOG_N{1'b0}}) ? {LOG_N{1'b0}} : ({LOG_N{1'b0}} - idx);
            neg_0          = (idx != {LOG_N{1'b0}});
            glwe_rd_addr_1 = ({{(LOG_N-1){1'b0}}, 1'b1} - idx);
            neg_1          = (idx > {{(LOG_N-1){1'b0}}, 1'b1});
        end else begin
            glwe_rd_addr_0 = {LOG_N{1'b0}};
            glwe_rd_addr_1 = {{(LOG_N-1){1'b0}}, 1'b1};
            neg_0          = 1'b0;
            neg_1          = 1'b0;
        end
    end

    function [63:0] cond_neg;
        input [63:0] x;
        input        neg;
        input        q64;
        reg   [31:0] neg32;
        begin
            neg32 = 32'd0 - x[31:0];
            if (!neg)
                cond_neg = q64 ? x : {32'd0, x[31:0]};
            else
                cond_neg = q64 ? (64'd0 - x) : {32'd0, neg32};
        end
    endfunction

    reg             rd_vld_r;
    reg             rd_body_r;
    reg             neg0_r;
    reg             neg1_r;
    reg [LOG_N-1:0] idx_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st            <= ST_IDLE;
            idx           <= {LOG_N{1'b0}};
            rd_vld_r      <= 1'b0;
            rd_body_r     <= 1'b0;
            neg0_r        <= 1'b0;
            neg1_r        <= 1'b0;
            idx_r         <= {LOG_N{1'b0}};
            out_vld       <= 1'b0;
            out_is_body   <= 1'b0;
            out_coeff_idx <= {LOG_N{1'b0}};
            lwe_out_0     <= 64'd0;
            lwe_out_1     <= 64'd0;
            done          <= 1'b0;
        end else begin
            done      <= 1'b0;
            rd_vld_r  <= (st == ST_MASK) || (st == ST_BODY);
            rd_body_r <= (st == ST_BODY);
            neg0_r    <= neg_0;
            neg1_r    <= neg_1;
            idx_r     <= idx;

            case (st)
                ST_IDLE: begin
                    idx <= {LOG_N{1'b0}};
                    if (start) st <= ST_MASK;
                end
                ST_MASK: begin
                    if (idx == N_POLY - 1)
                        st <= ST_BODY;
                    else
                        idx <= idx + {{(LOG_N-1){1'b0}}, 1'b1};
                end
                ST_BODY: begin
                    st <= ST_DONE;
                end
                default: begin
                    done <= 1'b1;
                    st   <= ST_IDLE;
                end
            endcase

            out_vld       <= rd_vld_r;
            out_is_body   <= rd_body_r;
            out_coeff_idx <= idx_r;
            if (rd_vld_r) begin
                if (rd_body_r) begin
                    lwe_out_0 <= mode_q64 ? glwe_body_d0 : {32'd0, glwe_body_d0[31:0]};
                    lwe_out_1 <= dual_out_en ? (mode_q64 ? glwe_body_d1 : {32'd0, glwe_body_d1[31:0]}) : 64'd0;
                end else begin
                    lwe_out_0 <= cond_neg(glwe_mask_d0, neg0_r, mode_q64);
                    lwe_out_1 <= dual_out_en ? cond_neg(glwe_mask_d1, neg1_r, mode_q64) : 64'd0;
                end
            end
        end
    end
endmodule


module direct_extract_diffusion_alu (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        vld_in,
    input  wire        mode_q64,
    input  wire [63:0] c0_in,
    input  wire [63:0] c1_in,
    input  wire [63:0] c2_in,
    output reg         vld_out,
    output reg  [63:0] diff_out
);
    wire [63:0] s64 = c0_in + c1_in + c2_in;
    wire [31:0] s32 = c0_in[31:0] + c1_in[31:0] + c2_in[31:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vld_out  <= 1'b0;
            diff_out <= 64'd0;
        end else begin
            vld_out  <= vld_in;
            diff_out <= mode_q64 ? s64 : {32'd0, s32};
        end
    end
endmodule

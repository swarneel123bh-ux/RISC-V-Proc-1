`timescale 1ns / 1ps

// Single-cycle 32x32 multiplier for all four RV32M multiplies, built as ONE
// signed 33x33 product so synthesis maps it to a single DSP macro
// (MULT36X36 on GW2A) instead of one per signedness.
//
// Each operand is extended to 33 bits: with its sign bit when that operand is
// signed, with 0 when unsigned. An unsigned value with a 0 on top is the same
// number read as signed, so the signed 33x33 product is exact in every mode:
//
//   op       a_signed  b_signed  result
//   MUL      x         x         product[31:0]   (low half is mode-independent)
//   MULH     1         1         product[63:32]
//   MULHSU   1         0         product[63:32]
//   MULHU    0         0         product[63:32]

module alu_mult (
  input  wire [31:0] a,
  input  wire [31:0] b,
  input  wire        a_signed,
  input  wire        b_signed,
  output wire [63:0] product
);

  wire signed [32:0] a_ext = {a_signed & a[31], a};
  wire signed [32:0] b_ext = {b_signed & b[31], b};
  wire signed [65:0] full  = a_ext * b_ext;

  assign product = full[63:0];

endmodule

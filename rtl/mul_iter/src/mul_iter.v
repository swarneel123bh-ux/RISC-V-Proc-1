`timescale 1ns / 1ps

// Iterative shift-add multiplier, 1 multiplier bit per cycle (32 cycles).
// Area: one 34-bit adder/subtractor + 33+32+33-bit registers + counter.
//
// Handles all RV32M flavours with two sign flags:
//   MUL    -> a_signed=x, b_signed=x  (low half is the same either way)
//   MULH   -> a_signed=1, b_signed=1
//   MULHSU -> a_signed=1, b_signed=0
//   MULHU  -> a_signed=0, b_signed=0
//
// Algorithm (signed sequential multiply, no pre/post negation):
//   M = a extended to 33 bits (sign- or zero-extended)
//   {H, L} = {0, b}
//   repeat 32 times:
//     addend = L[0] ? M : 0
//     on the last step with b_signed, b's MSB has weight -2^31, so SUBTRACT
//     sum(34b) = H +/- addend            (exact, no overflow)
//     {H, L}   = {sum, L} >> 1           (arithmetic, sum carries the sign)
//   product = {H[31:0], L}
//
// Handshake matches div_iter: ready=1 while idle; start (sampled while idle)
// drops ready; ready rises again when product is valid. product holds its
// value until the next start.

module mul_iter (
  input  wire        clk,
  input  wire        rstb,
  input  wire        start,
  input  wire        a_signed,
  input  wire        b_signed,
  input  wire [31:0] a,
  input  wire [31:0] b,
  output wire [63:0] product,
  output reg         ready
);

  reg [32:0] M;           // multiplicand, 33-bit (sign/zero extended)
  reg [32:0] H;           // upper partial product, 33-bit signed
  reg [31:0] L;           // lower product bits / remaining multiplier bits
  reg [ 4:0] count;       // iterations done
  reg        b_sgn;       // latched b_signed
  reg        busy;

  wire        last   = (count == 5'd31);
  wire [33:0] h_ext  = {H[32], H};
  wire [33:0] m_ext  = L[0] ? {M[32], M} : 34'd0;
  wire        do_sub = last & b_sgn;
  wire [33:0] sum    = do_sub ? (h_ext - m_ext) : (h_ext + m_ext);

  assign product = {H[31:0], L};

  always @(posedge clk or negedge rstb) begin
    if (!rstb) begin
      M     <= 33'd0;
      H     <= 33'd0;
      L     <= 32'd0;
      count <= 5'd0;
      b_sgn <= 1'b0;
      busy  <= 1'b0;
      ready <= 1'b1;
    end else if (!busy) begin
      if (start) begin
        M     <= {a_signed & a[31], a};
        H     <= 33'd0;
        L     <= b;
        b_sgn <= b_signed;
        count <= 5'd0;
        busy  <= 1'b1;
        ready <= 1'b0;
      end
    end else begin
      H     <= sum[33:1];
      L     <= {sum[0], L[31:1]};
      count <= count + 5'd1;
      if (last) begin
        busy  <= 1'b0;
        ready <= 1'b1;
      end
    end
  end

endmodule

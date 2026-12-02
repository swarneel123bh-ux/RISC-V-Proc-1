// ============================================================
// SCAFFOLDING — written by Claude, NOT swarneel's code.
// mul_iter testbench: directed corner cases + random sweep for
// uu / su / ss sign modes against a 64-bit reference product.
// Also checks the handshake: ready drops after start, rises
// once, product holds until the next start, back-to-back starts.
// ============================================================
`timescale 1ns / 1ps

module mul_iter_tb ();
  reg         clk = 1'b0, rstb = 1'b0;
  reg         start = 1'b0, a_signed = 1'b0, b_signed = 1'b0;
  reg  [31:0] a = 32'd0, b = 32'd0;
  wire [63:0] product;
  wire        ready;
  integer     errors = 0, checks = 0, i, cyc, max_cyc = 0, seed;
  reg  [31:0] ra, rb;

  localparam TIMEOUT = 100;

  mul_iter DUT (.clk(clk), .rstb(rstb), .start(start),
                .a_signed(a_signed), .b_signed(b_signed),
                .a(a), .b(b), .product(product), .ready(ready));

  always #5 clk = ~clk;

  function [63:0] ref_mul(input [31:0] x, input [31:0] y, input xs, input ys);
    reg [63:0] xe, ye;
    begin
      xe = xs ? {{32{x[31]}}, x} : {32'd0, x};
      ye = ys ? {{32{y[31]}}, y} : {32'd0, y};
      ref_mul = xe * ye;            // mod 2^64 is exact for the 64-bit product
    end
  endfunction

  // apply operands, pulse start for one cycle, wait for ready, check
  task run(input [31:0] x, input [31:0] y, input xs, input ys, input quiet);
    reg [63:0] exp;
    begin
      exp = ref_mul(x, y, xs, ys);
      @(negedge clk);
      a = x; b = y; a_signed = xs; b_signed = ys; start = 1'b1;
      @(negedge clk);
      start = 1'b0;
      // scramble inputs: the unit must have latched them at start
      a = ~x; b = ~y; a_signed = ~xs; b_signed = ~ys;
      if (ready !== 1'b0) begin
        errors = errors + 1;
        $display("FAIL ready did not drop after start");
      end
      cyc = 1;
      while (ready !== 1'b1 && cyc < TIMEOUT) begin
        @(negedge clk); cyc = cyc + 1;
      end
      if (cyc > max_cyc) max_cyc = cyc;
      checks = checks + 1;
      if (cyc >= TIMEOUT) begin
        errors = errors + 1;
        $display("FAIL timeout a=%08h b=%08h", x, y);
        $finish;
      end
      if (product !== exp) begin
        errors = errors + 1;
        $display("FAIL %s%s a=%08h b=%08h -> %016h exp %016h",
                 xs ? "s" : "u", ys ? "s" : "u", x, y, product, exp);
      end else if (!quiet)
        $display("PASS %s%s a=%08h b=%08h -> %016h (%0d cyc)",
                 xs ? "s" : "u", ys ? "s" : "u", x, y, product, cyc);
      // product must hold while idle
      @(negedge clk); @(negedge clk);
      if (product !== exp) begin
        errors = errors + 1;
        $display("FAIL product did not hold after ready");
      end
    end
  endtask

  task corners(input xs, input ys);
    begin
      run(32'd3,        32'd7,        xs, ys, 0);
      run(32'd0,        32'hDEADBEEF, xs, ys, 0);
      run(32'hDEADBEEF, 32'd0,        xs, ys, 0);
      run(32'd1,        32'hFFFFFFFF, xs, ys, 0);
      run(32'hFFFFFFFF, 32'd1,        xs, ys, 0);
      run(32'hFFFFFFFF, 32'hFFFFFFFF, xs, ys, 0);
      run(32'h80000000, 32'h80000000, xs, ys, 0);
      run(32'h80000000, 32'hFFFFFFFF, xs, ys, 0);
      run(32'hFFFFFFFF, 32'h80000000, xs, ys, 0);
      run(32'h7FFFFFFF, 32'h7FFFFFFF, xs, ys, 0);
      run(32'h7FFFFFFF, 32'h80000000, xs, ys, 0);
      run(32'hFFFFFFFE, 32'd3,        xs, ys, 0);
      run(32'h00010000, 32'h00010000, xs, ys, 0);
    end
  endtask

  initial begin
    if ($test$plusargs("dump")) begin
      $dumpfile("build/vcd/mul_iter_tb.vcd");
      $dumpvars(0, mul_iter_tb);
    end
    #12 rstb = 1'b1;
    if (ready !== 1'b1) begin
      errors = errors + 1;
      $display("FAIL ready not high after reset");
    end

    $display("=== unsigned x unsigned (MULHU / MUL) ===");  corners(1'b0, 1'b0);
    $display("=== signed x unsigned (MULHSU) ===");         corners(1'b1, 1'b0);
    $display("=== signed x signed (MULH) ===");            corners(1'b1, 1'b1);
    $display("=== unsigned x signed (not an RV op, still exact) ==="); corners(1'b0, 1'b1);

    seed = 32'hC0FFEE01;
    for (i = 0; i < 3000; i = i + 1) begin
      ra = $random(seed); rb = $random(seed);
      run(ra, rb, i[0], i[1], 1);
    end
    $display("INFO random sweep: 3000 vectors across all sign modes");
    $display("INFO latency start->ready: %0d cycles", max_cyc);

    if (errors == 0) $display("\nRESULT: PASS (%0d checks)", checks);
    else             $display("\nRESULT: FAIL (%0d errors / %0d checks)", errors, checks);
    $finish;
  end
endmodule

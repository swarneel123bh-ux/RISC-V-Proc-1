`timescale 1ns / 1ps

// instruction_mem_tb.v -- harness, Claude-authored (rewritten 3 Dec 2026).
//
// instruction_mem is a pass-through to unified_memory's instruction port since
// the split-array design (12 Sep 2026): the array and its fetch latency live in
// unified_memory and are covered by unified_memory_tb. The old testbench
// checked a private ROM array and a SYNC parameter that no longer exist. This
// one checks the wiring: address and enable out, data back, unmodified.

module instruction_mem_tb ();
  reg  [31:0] addr;
  reg         imem_en;
  reg  [31:0] umem_rdata;
  wire [31:0] instr, umem_addr;
  wire        umem_imem_en;
  integer     errors = 0;
  integer     k;

  instruction_mem DUT (
    .clk          (1'b0),
    .addr         (addr),
    .imem_en      (imem_en),
    .instr        (instr),
    .umem_addr    (umem_addr),
    .umem_imem_en (umem_imem_en),
    .umem_rdata   (umem_rdata)
  );

  task chk(input [31:0] a, input en, input [31:0] d);
  begin
    addr = a; imem_en = en; umem_rdata = d; #1;
    if (umem_addr !== a || umem_imem_en !== en || instr !== d) begin
      errors = errors + 1;
      $display("FAIL addr=%08h en=%b rdata=%08h -> umem_addr=%08h en=%b instr=%08h",
               a, en, d, umem_addr, umem_imem_en, instr);
    end
  end endtask

  initial begin
    if ($test$plusargs("dump")) begin
      $dumpfile("build/vcd/instruction_mem_tb.vcd");
      $dumpvars(0, instruction_mem_tb);
    end
    chk(32'h0000_0000, 1'b1, 32'h0000_0013);
    chk(32'h0000_1ffc, 1'b1, 32'hdead_beef);
    chk(32'h0000_0003, 1'b0, 32'h1234_5678);   // byte offset passes through untouched
    chk(32'hffff_fffc, 1'b1, 32'h0000_0000);
    for (k = 0; k < 32; k = k + 1)              // walking ones on every bus
      chk(32'h1 << k, k[0], 32'h8000_0000 >> k);

    if (errors == 0) $display("RESULT: PASS (36 vectors)");
    else             $display("RESULT: FAIL (%0d errors)", errors);
    $finish;
  end
endmodule

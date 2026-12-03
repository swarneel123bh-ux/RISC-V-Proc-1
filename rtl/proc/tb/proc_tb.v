`timescale 1ns/1ps

// ============================================================================
// proc_tb.v -- Claude-authored harness, NOT Swarneel's RTL.
//
// Headless / console testbench for `proc`. The interactive serial console lives
// in uart_host.v (rtl/uart/tb/), shared with sim_tb.v.
//
// Plusargs:
//   +cycles=<n>       run length in clock cycles; 0 = run until ESC (default 0)
//   +mem=<hex> +n=<w> memory dump window
//   +dump             write build/vcd/proc_tb.vcd
//   +noregs           skip the register-file dump on exit
//
// Compile-time:
//   -DSLOW_UART       leave the DUT at its real 115200 divisor (234 clks/bit).
// ============================================================================

module proc_tb();

  // --------------------------------------------------------------------------
  // Sim-speed baud override.
  //
  // 27 MHz / 115200 = 234 clocks per bit, 2340 per byte: a program printing 200
  // characters would cost ~470,000 simulated cycles. The divisor is a runtime
  // register (CTL[16 +: CW]) and the real value is exercised on hardware, so
  // sim runs at the DIV_MIN floor of 4 instead -- the documented lowest
  // reliably-sampling divisor. BAUD_MIN is untouched, so CW and the CTL field
  // positions do not move.
  // --------------------------------------------------------------------------
  localparam integer CLK_HZ = 27_000_000;
`ifdef SLOW_UART
  localparam integer SIM_DIV = 234;
`else
  localparam integer SIM_DIV = 4;
`endif

  // TB-only retune of the DUT's uart_top. No source file is edited.
  defparam uut.dataMem.uartInst_.BAUD_RATE = CLK_HZ / SIM_DIV;

  // --------------------------------------------------------------------------
  // DUT + host console
  // --------------------------------------------------------------------------
  reg  rstb;
  wire dut_ser_tx, host_ser_tx, quit;

  reg clk;
  always begin #5; clk = ~clk; end
  proc uut(
  	.clk 		(clk),
    .rstb   (rstb),
    .ser_rx (host_ser_tx),
    .ser_tx (dut_ser_tx)
  );

  uart_host #(
    .CLK_FREQ  (CLK_HZ),
    .SIM_DIV   (SIM_DIV),
    .ESC_QUITS (1)
  ) console (
    .clk    (clk),
    .rstb   (rstb),
    .dut_tx (dut_ser_tx),
    .dut_rx (host_ser_tx),
    .quit   (quit)
  );

  always @(posedge quit) finish_up;

  // --------------------------------------------------------------------------
  // Reporting
  // --------------------------------------------------------------------------
  integer j, memaddr, memwords, widx, ncycles;
  localparam integer NS_PER_CYCLE = 10;   // proc.v drives clk with #5 half-periods

  // ---- HARNESS: halt-on-sentinel watch. Claude-authored, not mine. ----
  // Armed only with +halt_watch, so pong.c and interactive runs are unaffected.
  reg halt_watch = 0;
  integer cycles = 0;
  initial halt_watch = $test$plusargs("halt_watch");
  // exit_() only waits for the UART TX *buffer* to empty, so the last byte or
  // two are still on the wire when the sentinel is written. Latch the stats at
  // the sentinel (so cycle counts are unaffected), then keep simulating for a
  // few character times so the host console prints the tail of the output.
  localparam integer DRAIN_CYCLES = 3 * 10 * SIM_DIV + 64;   // 3 chars x 10 bits
  reg     halting = 1'b0;
  integer drain = 0;
  integer h_cycles, h_cyc, h_br, h_mp;
  always @(posedge clk) begin
  	cycles <= cycles + 1;
    if (halt_watch && !halting &&
        uut.dataMem.addr  == 32'hFFFDFFFC &&
        uut.dataMem.wstrb == 4'b1111 &&
        uut.dataMem.wdata == 32'hC0DEDEAD) begin
      halting  <= 1'b1;
      drain    <= DRAIN_CYCLES;
      h_cycles <= cycles;
      h_cyc    <= uut.cyc_count;
      h_br     <= uut.branch_count;
      h_mp     <= uut.mispredict_count;
    end
    if (halting && drain > 0) drain <= drain - 1;
    if (halting && drain == 1) begin
      $display("");
      $display("***PROGRAM EXITED ***");
      $display("HALT cycle=%0d ***", h_cycles);
      if (h_br == 0)
        $display("cycles=%0d branches=0 mispredicts=%0d percentage_mispredicts=n/a",
                 h_cyc, h_mp);
      else
        $display("cycles=%0d branches=%0d mispredicts=%0d percentage_mispredicts=%0d%%",
                 h_cyc, h_br, h_mp, (h_mp * 100 / h_br));
      // self-checking asm tests report through registers (e.g. m_ext_test.s)
      if (!$test$plusargs("noregs"))
        for (j = 0; j <= 31; j = j + 1)
          $display("x%0d = %08h", j, uut.registerfile.registers[j]);
      $finish;
    end
  end

  task finish_up;
    begin
      $display("");
      if (!$test$plusargs("noregs"))
        for (j = 0; j <= 31; j = j + 1)
          $display("x%0d = %08h", j, uut.registerfile.registers[j]);

      if (memwords > 0) begin
        $display("");
        $display("memory dump: %0d words from 0x%08h", memwords, memaddr);
        for (j = 0; j < memwords; j = j + 1) begin
          widx = (memaddr >> 2) + j;
          $display("  [0x%08h] = %08h  (%0d)",
                   memaddr + 4*j,
                   uut.unifiedMemory.memory[widx],
                   $signed(uut.unifiedMemory.memory[widx]));
        end
      end

      $display("");
      if (uut.branch_count == 0)
        $display("cycles=%0d branches=0 mispredicts=%0d percentage_mispredicts=n/a",
                 uut.cyc_count, uut.mispredict_count);
      else
        $display("cycles=%0d branches=%0d mispredicts=%0d percentage_mispredicts=%0d%%",
                 uut.cyc_count, uut.branch_count, uut.mispredict_count,
                 (uut.mispredict_count * 100 / uut.branch_count));
      $finish;
    end
  endtask

  initial begin

    if ($test$plusargs("dump")) begin
      $dumpfile("build/vcd/proc_tb.vcd");
      $dumpvars(0, proc_tb);
    end
    clk = 0;
    ncycles  = 0;                         // 0 = run until ESC
    memaddr  = 0;
    memwords = 0;
    void'($value$plusargs("cycles=%d", ncycles));
    void'($value$plusargs("mem=%h",    memaddr));
    void'($value$plusargs("n=%d",      memwords));

    rstb = 0;
    #30;
    rstb = 1;

    if (ncycles > 0) begin
      #(ncycles * NS_PER_CYCLE);
      finish_up;
    end
  end

  // ---- HARNESS: retirement trace for Spike diffing. Claude-authored, not mine. ----
  // +trace=<file> writes one line per instruction retiring from WB, in the
  // format tools/cosim/spike_proc prints (see tools/cosim/trace_diff.py):
  //   PPPPPPPP | PPPPPPPP xN VVVVVVVV | PPPPPPPP xN VVVVVVVV @AAAAAAAA
  // A WB slot holds a real instruction iff memwb_pcPlus4 != 0: every flush,
  // stall and alubusy bubble zeroes pcPlus4. A device load (address outside
  // RAM) carries @addr and is logged even with rd == 0; spike_proc replays
  // those values. With +halt_watch the trace ends with the sentinel store.
  integer trace_fd = 0;
  reg     trace_done = 1'b0;
  reg [8*256-1:0] trace_path;
  initial if ($value$plusargs("trace=%s", trace_path)) trace_fd = $fopen(trace_path, "w");

  wire [31:0] wb_pc      = uut.memwb_pcPlus4 - 32'd4;
  wire        wb_valid   = (uut.memwb_pcPlus4 != 32'd0);
  wire        wb_dev_ld  = (uut.memwb_cu_wb_sel == 2'b01) && (uut.memwb_alu_out >= 32'h8000);

  always @(posedge clk) begin
    if (trace_fd != 0 && rstb === 1'b1 && !trace_done && wb_valid) begin
      if (wb_dev_ld)
        $fdisplay(trace_fd, "%08h x%0d %08h @%08h", wb_pc, uut.memwb_rd, uut.wb_mux, uut.memwb_alu_out);
      else if (uut.memwb_cu_reg_write && uut.memwb_rd != 0)
        $fdisplay(trace_fd, "%08h x%0d %08h", wb_pc, uut.memwb_rd, uut.wb_mux);
      else
        $fdisplay(trace_fd, "%08h", wb_pc);
    end
    // `halting` rises at the edge where the sentinel store is in MEM; the
    // store reaches WB one edge later and is the last line written.
    if (halting) trace_done <= 1'b1;
  end

  // Harness, Claude-suggested — not mine. Decision 17: only the low
  // IMEM_WORDS*4 bytes are fetchable; above it the fetch aliases back
  // into the mirror and the program appears to restart.
  localparam IMEM_WORDS = 2048;
  reg ceiling_hit = 1'b0;

  always @(posedge clk) begin
    if (rstb === 1'b1 && !ceiling_hit &&
        uut.pcout >= (IMEM_WORDS * 4)) begin
      ceiling_hit <= 1'b1;
      $display("FATAL: PC %h above fetch ceiling %h",
               uut.pcout, IMEM_WORDS * 4);
    end
  end
endmodule

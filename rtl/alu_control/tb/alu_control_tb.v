`timescale 1ns / 1ps

module alu_control_tb ();
  reg  [1:0] aluOp;
  reg  [2:0] funct3;
  reg  [6:0] funct7;
  wire [4:0] alu_control_out;
  integer    errors = 0;

  alu_control DUT (.aluOp(aluOp), .funct3(funct3), .funct7(funct7),
                   .alu_control_out(alu_control_out));

  // Base RV32I opcodes
  localparam ALUOP_ADD=5'b00000, ALUOP_SUB=5'b00001, ALUOP_SLL=5'b00010,
             ALUOP_SLT=5'b00011, ALUOP_SLTU=5'b00100, ALUOP_XOR=5'b00101,
             ALUOP_SRL=5'b00110, ALUOP_SRA=5'b00111, ALUOP_OR=5'b01000,
             ALUOP_AND=5'b01001;

  // M extension opcodes
  localparam ALUOP_MUL=5'b01010, ALUOP_MULH=5'b01011, ALUOP_MULHU=5'b01100,
             ALUOP_MULHSU=5'b01101, ALUOP_DIV=5'b01110, ALUOP_DIVU=5'b01111,
             ALUOP_REM=5'b11110, ALUOP_REMU=5'b11111;

  // funct7 values
  localparam F7_ZERO = 7'b0000000;   // RV32I base
  localparam F7_ALT  = 7'b0100000;   // SUB/SRA
  localparam F7_M    = 7'b0000001;   // M extension
  localparam F7_M1   = 7'b1111111;   // imm=-1
  localparam F7_2047 = 7'b0111111;   // imm=2047

  task chk(input [1:0] ao, input [2:0] f3, input [6:0] f7,
           input [4:0] exp, input [80*8:1] name);
  begin
    aluOp = ao; funct3 = f3; funct7 = f7; #1;
    if (alu_control_out !== exp) begin
      errors = errors + 1;
      $display("FAIL %-28s aluOp=%b f3=%b f7=%b -> %b  exp %b",
               name, ao, f3, f7, alu_control_out, exp);
    end else
      $display("PASS %-28s aluOp=%b f3=%b f7=%b -> %b", name, ao, f3, f7, alu_control_out);
  end endtask

  initial begin
    if ($test$plusargs("dump")) begin
      $dumpfile("build/vcd/alu_control_tb.vcd");
      $dumpvars(0, alu_control_tb);
    end

    $display("=== aluOp=00 : force ADD, funct3/funct7 must be ignored ===");
    chk(2'b00, 3'b000, F7_ZERO, ALUOP_ADD, "LUI/AUIPC/LOAD");
    chk(2'b00, 3'b101, F7_ALT,  ALUOP_ADD, "STORE (f3/f7 ignored)");
    chk(2'b00, 3'b111, F7_M1,   ALUOP_ADD, "JALR (f3/f7 ignored)");

    $display("=== aluOp=01 : force SUB ===");
    chk(2'b01, 3'b000, F7_ZERO, ALUOP_SUB, "BEQ");
    chk(2'b01, 3'b101, F7_ALT,  ALUOP_SUB, "BGE (f3/f7 ignored)");

    $display("=== aluOp=10 : R-type (RV32I base) ===");
    chk(2'b10, 3'b000, F7_ZERO, ALUOP_ADD,  "ADD");
    chk(2'b10, 3'b000, F7_ALT,  ALUOP_SUB,  "SUB");
    chk(2'b10, 3'b001, F7_ZERO, ALUOP_SLL,  "SLL");
    chk(2'b10, 3'b010, F7_ZERO, ALUOP_SLT,  "SLT");
    chk(2'b10, 3'b011, F7_ZERO, ALUOP_SLTU, "SLTU");
    chk(2'b10, 3'b100, F7_ZERO, ALUOP_XOR,  "XOR");
    chk(2'b10, 3'b101, F7_ZERO, ALUOP_SRL,  "SRL");
    chk(2'b10, 3'b101, F7_ALT,  ALUOP_SRA,  "SRA");
    chk(2'b10, 3'b110, F7_ZERO, ALUOP_OR,   "OR");
    chk(2'b10, 3'b111, F7_ZERO, ALUOP_AND,  "AND");

    $display("=== aluOp=10 : R-type (M extension, funct7=0x01) ===");
    chk(2'b10, 3'b000, F7_M, ALUOP_MUL,    "MUL");
    chk(2'b10, 3'b001, F7_M, ALUOP_MULH,   "MULH");
    chk(2'b10, 3'b010, F7_M, ALUOP_MULHSU, "MULHSU");
    chk(2'b10, 3'b011, F7_M, ALUOP_MULHU,  "MULHU");
    chk(2'b10, 3'b100, F7_M, ALUOP_DIV,    "DIV");
    chk(2'b10, 3'b101, F7_M, ALUOP_DIVU,   "DIVU");
    chk(2'b10, 3'b110, F7_M, ALUOP_REM,    "REM");
    chk(2'b10, 3'b111, F7_M, ALUOP_REMU,   "REMU");

    $display("=== aluOp=11 : OP-IMM (bit30 used ONLY for funct3=101) ===");
    chk(2'b11, 3'b000, F7_ZERO, ALUOP_ADD,  "ADDI +5");
    chk(2'b11, 3'b000, F7_M1,   ALUOP_ADD,  "ADDI -1   (bit30=1!)");
    chk(2'b11, 3'b000, F7_2047, ALUOP_ADD,  "ADDI 2047 (bit30=1!)");
    chk(2'b11, 3'b001, F7_ZERO, ALUOP_SLL,  "SLLI");
    chk(2'b11, 3'b010, F7_ZERO, ALUOP_SLT,  "SLTI +n");
    chk(2'b11, 3'b010, F7_M1,   ALUOP_SLT,  "SLTI -1  (bit30=1!)");
    chk(2'b11, 3'b011, F7_M1,   ALUOP_SLTU, "SLTIU -1 (bit30=1!)");
    chk(2'b11, 3'b100, F7_M1,   ALUOP_XOR,  "XORI -1  (bit30=1!)");
    chk(2'b11, 3'b101, F7_ZERO, ALUOP_SRL,  "SRLI");
    chk(2'b11, 3'b101, F7_ALT,  ALUOP_SRA,  "SRAI");
    chk(2'b11, 3'b110, F7_M1,   ALUOP_OR,   "ORI -1   (bit30=1!)");
    chk(2'b11, 3'b111, F7_M1,   ALUOP_AND,  "ANDI -1  (bit30=1!)");
    // OP-IMM whose imm[11:5] happens to equal 0000001 must NOT decode as M
    chk(2'b11, 3'b000, F7_M,    ALUOP_ADD,  "ADDI 32 (imm=f7_M)");
    chk(2'b11, 3'b100, F7_M,    ALUOP_XOR,  "XORI 32 (imm=f7_M)");
    chk(2'b11, 3'b110, F7_M,    ALUOP_OR,   "ORI 32  (imm=f7_M)");

    $display("=== Latch check: prime, then feed X input ===");
    chk(2'b10, 3'b111, F7_ZERO, ALUOP_AND, "prime with AND");
    aluOp = 2'bxx; funct3 = 3'b000; funct7 = F7_ZERO; #1;
    if (alu_control_out === ALUOP_AND) begin
      errors = errors + 1;
      $display("FAIL %-28s retained AND -> latch (add default)", "X aluOp");
    end else
      $display("PASS %-28s -> %b (no stale hold)", "X aluOp", alu_control_out);

    $display("\n========================================");
    if (errors == 0) $display("RESULT: ALL PASS");
    else             $display("RESULT: FAIL (%0d errors)", errors);
    $display("========================================\n");
    $finish;
  end
endmodule

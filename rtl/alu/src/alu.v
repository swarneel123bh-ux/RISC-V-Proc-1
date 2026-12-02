`timescale 1ns / 1ps
module alu (
  input clk,
  input rstb,
  input [4:0] aluop_ctrl,
  input [31:0] alu_a,
  input [31:0] alu_b,
  output reg [31:0] alu_out,
  output alu_zero,
  output alu_busy
);

  // All Outputs from alu_control
  localparam ALUOP_ADD = 5'b00000;
  localparam ALUOP_SUB = 5'b00001;
  localparam ALUOP_SLL = 5'b00010;
  localparam ALUOP_SLT = 5'b00011;
  localparam ALUOP_SLTU = 5'b00100;
  localparam ALUOP_XOR = 5'b00101;
  localparam ALUOP_SRL = 5'b00110;
  localparam ALUOP_SRA = 5'b00111;
  localparam ALUOP_OR = 5'b01000;
  localparam ALUOP_AND = 5'b01001;
  localparam ALUOP_MUL = 5'b01010;
  localparam ALUOP_MULH = 5'b01011;
  localparam ALUOP_MULHU = 5'b01100;
  localparam ALUOP_MULHSU = 5'b01101;
  localparam ALUOP_DIV = 5'b01110;
  localparam ALUOP_DIVU = 5'b01111;  // Note: DIV for signed, DIVU for unsigned; same for REM
  localparam ALUOP_REM = 5'b11110;
  localparam ALUOP_REMU = 5'b11111;  // Note: DIV for signed, DIVU for unsigned; same for REM
  // (funct3 distinguishes DIV vs REM)

  // ---------------- M extension ----------------
  // MUL*: single-cycle, one signed 33x33 product (one DSP macro).
  // DIV*/REM*: iterative divider behind a multi-cycle FSM:
  // IDLE -> (start) WAITING -> (ready) DONE -> IDLE.
  // alu_busy is high from the first cycle of a divide until DONE, which stalls
  // the pipeline with the op held in EX (operands stable via ID/EX hold).
  wire is_div = (aluop_ctrl == ALUOP_DIV) || (aluop_ctrl == ALUOP_DIVU) ||
                (aluop_ctrl == ALUOP_REM) || (aluop_ctrl == ALUOP_REMU);
  wire is_multicycle = is_div;

  localparam DIV_STATE_IDLE = 2'b00;
  localparam DIV_STATE_WAITING = 2'b01;
  localparam DIV_STATE_DONE = 2'b10;
  reg qsign, rsign;
  reg [1:0] div_state;
  wire div_start = (div_state == DIV_STATE_IDLE) && is_div;

  // Multiplier: combinational. MUL uses the low half, which is the same for
  // any signedness, so only MULH/MULHSU/MULHU need the sign flags.
  wire [63:0] mul_product;
  alu_mult multiplier (
    .a       (alu_a),
    .b       (alu_b),
    .a_signed((aluop_ctrl == ALUOP_MULH) || (aluop_ctrl == ALUOP_MULHSU)),
    .b_signed(aluop_ctrl == ALUOP_MULH),
    .product (mul_product)
  );

  // Divider: unsigned core, signs fixed up around it
  wire [31:0] div_quotient;
  wire [31:0] div_remainder;
  wire div_ready;
  wire div_dbz;
  wire is_signed_div = (aluop_ctrl == ALUOP_DIV) || (aluop_ctrl == ALUOP_REM);
  wire [31:0] div_a = (is_signed_div & alu_a[31]) ? -alu_a : alu_a;
  wire [31:0] div_b = (is_signed_div & alu_b[31]) ? -alu_b : alu_b;
  div_iter div_iter (
    .clk      (clk),
    .rstb     (rstb),
    .start    (div_start),
    .dividend (div_a),
    .divisor  (div_b),
    .quotient (div_quotient),
    .remainder(div_remainder),
    .ready    (div_ready),
    .dbz      (div_dbz)
  );


  // Shared multi-cycle FSM
  always @(posedge clk or negedge rstb) begin
    if (!rstb) begin
      div_state <= DIV_STATE_IDLE;
      qsign <= 0;
      rsign <= 0;
    end else begin
      case (div_state)
        DIV_STATE_IDLE: begin
          if (is_multicycle) begin
            qsign <= is_signed_div & (alu_a[31] ^ alu_b[31]);
            rsign <= is_signed_div & alu_a[31];
            div_state <= DIV_STATE_WAITING;
          end
        end

        DIV_STATE_WAITING: begin
          if (div_ready) div_state <= DIV_STATE_DONE;
          else div_state <= DIV_STATE_WAITING;
        end

        DIV_STATE_DONE: begin
          div_state <= DIV_STATE_IDLE;
        end

        default: div_state <= DIV_STATE_IDLE;
      endcase
    end
  end

  always @(*) begin
    case (aluop_ctrl)
      ALUOP_ADD:    alu_out = alu_a + alu_b;
      ALUOP_SUB:    alu_out = alu_a - alu_b;
      ALUOP_SLL:    alu_out = alu_a << alu_b[4:0];
      ALUOP_SLT:    alu_out = ($signed(alu_a) < $signed(alu_b)) ? 32'd1 : 32'd0;
      ALUOP_SLTU:   alu_out = (alu_a < alu_b) ? 32'd1 : 32'd0;
      ALUOP_XOR:    alu_out = alu_a ^ alu_b;
      ALUOP_SRL:    alu_out = alu_a >> alu_b[4:0];
      ALUOP_SRA:    alu_out = $signed(alu_a) >>> alu_b[4:0];
      ALUOP_OR:     alu_out = alu_a | alu_b;
      ALUOP_AND:    alu_out = alu_a & alu_b;
      ALUOP_MUL:    alu_out = mul_product[31:0];
      ALUOP_MULH:   alu_out = mul_product[63:32];
      ALUOP_MULHU:  alu_out = mul_product[63:32];
      ALUOP_MULHSU: alu_out = mul_product[63:32];
      ALUOP_DIV:    alu_out = (qsign & ~div_dbz) ? -div_quotient : div_quotient;
      ALUOP_DIVU:   alu_out = div_quotient;
      ALUOP_REM:    alu_out = rsign ? -div_remainder : div_remainder;
      ALUOP_REMU:   alu_out = div_remainder;
      default:      alu_out = 32'h0;
    endcase
  end

  assign alu_zero = (alu_out == 0);
  assign alu_busy = is_multicycle && (div_state != DIV_STATE_DONE);

endmodule

`timescale 1ns / 1ps

module alu_control (
  input [1:0] aluOp,
  input [2:0] funct3,
  input [6:0] funct7,
  output reg [4:0] alu_control_out
);

  // All possible outputs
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

  always @(*) begin
    alu_control_out = ALUOP_ADD;
    case (aluOp)
      2'b00: begin
        alu_control_out = ALUOP_ADD;
      end
      2'b01: begin
        alu_control_out = ALUOP_SUB;
      end
      2'b10: begin
        if (funct7 == 7'b0000001) begin  // M extension
          case (funct3)
            3'b000: alu_control_out = ALUOP_MUL;
            3'b001: alu_control_out = ALUOP_MULH;
            3'b010: alu_control_out = ALUOP_MULHSU;
            3'b011: alu_control_out = ALUOP_MULHU;
            // funct3[1:0] == 00 :: DIV (signed or unsigned based on funct7)
            3'b100: alu_control_out = ALUOP_DIV;
            3'b101: alu_control_out = ALUOP_DIVU;  // func3[1:0] == 01 :: DIVU
            3'b110: alu_control_out = ALUOP_REM;  // REM
            3'b111: alu_control_out = ALUOP_REMU;  // REMU
          endcase
        end else
          case (funct3)
            3'b000: begin
              alu_control_out = (funct7[5]) ? ALUOP_SUB : ALUOP_ADD;
            end
            3'b001: begin
              alu_control_out = ALUOP_SLL;
            end
            3'b010: begin
              alu_control_out = ALUOP_SLT;
            end
            3'b011: begin
              alu_control_out = ALUOP_SLTU;
            end
            3'b100: begin
              alu_control_out = ALUOP_XOR;
            end
            3'b101: begin
              alu_control_out = (funct7[5]) ? ALUOP_SRA : ALUOP_SRL;
            end
            3'b110: begin
              alu_control_out = ALUOP_OR;
            end
            3'b111: begin
              alu_control_out = ALUOP_AND;
            end
          endcase
      end
      2'b11: begin
        case (funct3)
          3'b000: begin
            alu_control_out = ALUOP_ADD;
          end
          3'b001: begin
            alu_control_out = ALUOP_SLL;
          end
          3'b010: begin
            alu_control_out = ALUOP_SLT;
          end
          3'b011: begin
            alu_control_out = ALUOP_SLTU;
          end
          3'b100: begin
            alu_control_out = ALUOP_XOR;
          end
          3'b101: begin
            alu_control_out = (funct7[5]) ? ALUOP_SRA : ALUOP_SRL;
          end
          3'b110: begin
            alu_control_out = ALUOP_OR;
          end
          3'b111: begin
            alu_control_out = ALUOP_AND;
          end
        endcase
      end
    endcase
  end

endmodule

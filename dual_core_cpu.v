`default_nettype none

// ============================================================================
// Dual-Core 8-Bit Turing-Complete CPU (Silicon Tape-Out Edition)
// - Sized for Tiny Tapeout (64 x 16-bit Program Store + 64 x 8-bit Shared RAM)
//   so the full dual-core processor + hardware RAM arbiter fits in ~4 tiles!
// ============================================================================

module dual_core_cpu (
    input  wire        clk,
    input  wire        rst,

    // External Program Loader Bus
    input  wire        prog_mode,
    input  wire        prog_we,
    input  wire [7:0]  prog_addr,
    input  wire [15:0] prog_data,

    // Debug / Observable Pins
    output wire [7:0]  core0_pc,
    output wire [7:0]  core1_pc,
    output wire [7:0]  core0_r0,
    output wire [7:0]  core1_r0,
    output reg  [7:0]  out_port0,
    output reg  [7:0]  out_port1
);

    // 64 x 16-bit Program Memory (Addresses 0x00 - 0x3F)
    reg [15:0] eeprom [0:63];

    // 64 x 8-bit Shared Data RAM (Addresses 0x00 - 0x3F; 0xFF = Output Port)
    reg [7:0] ram [0:63];

    integer i;

    reg [5:0] pc0, pc1;
    reg [7:0] reg0 [0:3];
    reg [7:0] reg1 [0:3];
    reg       z0, z1;
    reg       c0, c1;
    reg       turn;

    assign core0_pc = {2'b00, pc0};
    assign core1_pc = {2'b00, pc1};
    assign core0_r0 = reg0[0];
    assign core1_r0 = reg1[0];

    wire [15:0] instr0 = eeprom[pc0];
    wire [15:0] instr1 = eeprom[pc1];

    wire [3:0] op0  = instr0[15:12];
    wire [1:0] rd0  = instr0[11:10];
    wire [1:0] rs0  = instr0[9:8];
    wire [7:0] imm0 = instr0[7:0];

    wire [3:0] op1  = instr1[15:12];
    wire [1:0] rd1  = instr1[11:10];
    wire [1:0] rs1  = instr1[9:8];
    wire [7:0] imm1 = instr1[7:0];

    localparam OP_NOP = 4'h0;
    localparam OP_LDI = 4'h1;
    localparam OP_MOV = 4'h2;
    localparam OP_ADD = 4'h3;
    localparam OP_SUB = 4'h4;
    localparam OP_AND = 4'h5;
    localparam OP_OR  = 4'h6;
    localparam OP_XOR = 4'h7;
    localparam OP_LD  = 4'h8;
    localparam OP_ST  = 4'h9;
    localparam OP_LDP = 4'hA;
    localparam OP_STP = 4'hB;
    localparam OP_JMP = 4'hC;
    localparam OP_JZ  = 4'hD;
    localparam OP_JNZ = 4'hE;
    localparam OP_CID = 4'hF;

    wire c0_mem   = (op0 == OP_LD) || (op0 == OP_ST) || (op0 == OP_LDP) || (op0 == OP_STP);
    wire c1_mem   = (op1 == OP_LD) || (op1 == OP_ST) || (op1 == OP_LDP) || (op1 == OP_STP);
    wire c0_stall = c0_mem && c1_mem && (turn == 1'b1);
    wire c1_stall = c0_mem && c1_mem && (turn == 1'b0);

    reg [8:0] alu0;
    reg [8:0] alu1;
    reg [7:0] addr0;
    reg [7:0] addr1;

    always @(posedge clk) begin
        if (rst) begin
            pc0       <= 6'd0;
            pc1       <= 6'd0;
            z0        <= 1'b0;
            z1        <= 1'b0;
            c0        <= 1'b0;
            c1        <= 1'b0;
            turn      <= 1'b0;
            out_port0 <= 8'h00;
            out_port1 <= 8'h00;

            for (i = 0; i < 4; i = i + 1) begin
                reg0[i] <= 8'h00;
                reg1[i] <= 8'h00;
            end
            for (i = 0; i < 64; i = i + 1) begin
                ram[i] <= 8'h00;
            end
        end else if (prog_mode) begin
            pc0 <= 6'd0;
            pc1 <= 6'd0;
            if (prog_we) begin
                eeprom[prog_addr[5:0]] <= prog_data;
            end
        end else begin
            if (c0_mem && c1_mem) begin
                turn <= ~turn;
            end

            // CORE 0
            if (!c0_stall) begin
                case (op0)
                    OP_NOP: pc0 <= pc0 + 6'd1;
                    OP_LDI: begin
                        reg0[rd0] <= imm0;
                        z0        <= (imm0 == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_MOV: begin
                        reg0[rd0] <= reg0[rs0];
                        z0        <= (reg0[rs0] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_ADD: begin
                        alu0      = {1'b0, reg0[rd0]} + {1'b0, reg0[rs0]};
                        reg0[rd0] <= alu0[7:0];
                        c0        <= alu0[8];
                        z0        <= (alu0[7:0] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_SUB: begin
                        alu0      = {1'b0, reg0[rd0]} - {1'b0, reg0[rs0]};
                        reg0[rd0] <= alu0[7:0];
                        c0        <= alu0[8];
                        z0        <= (alu0[7:0] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_AND: begin
                        alu0[7:0] = reg0[rd0] & reg0[rs0];
                        reg0[rd0] <= alu0[7:0];
                        z0        <= (alu0[7:0] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_OR: begin
                        alu0[7:0] = reg0[rd0] | reg0[rs0];
                        reg0[rd0] <= alu0[7:0];
                        z0        <= (alu0[7:0] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_XOR: begin
                        alu0[7:0] = reg0[rd0] ^ reg0[rs0];
                        reg0[rd0] <= alu0[7:0];
                        z0        <= (alu0[7:0] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_LD: begin
                        reg0[rd0] <= ram[imm0[5:0]];
                        z0        <= (ram[imm0[5:0]] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_ST: begin
                        if (imm0 == 8'hFF)
                            out_port0 <= reg0[rd0];
                        else
                            ram[imm0[5:0]] <= reg0[rd0];
                        pc0 <= pc0 + 6'd1;
                    end
                    OP_LDP: begin
                        addr0     = reg0[rs0];
                        reg0[rd0] <= ram[addr0[5:0]];
                        z0        <= (ram[addr0[5:0]] == 8'h00);
                        pc0       <= pc0 + 6'd1;
                    end
                    OP_STP: begin
                        addr0 = reg0[rs0];
                        if (addr0 == 8'hFF)
                            out_port0 <= reg0[rd0];
                        else
                            ram[addr0[5:0]] <= reg0[rd0];
                        pc0 <= pc0 + 6'd1;
                    end
                    OP_JMP: pc0 <= imm0[5:0];
                    OP_JZ:  pc0 <= z0 ? imm0[5:0] : (pc0 + 6'd1);
                    OP_JNZ: pc0 <= (!z0) ? imm0[5:0] : (pc0 + 6'd1);
                    OP_CID: begin
                        reg0[rd0] <= 8'h00;
                        z0        <= 1'b1;
                        pc0       <= pc0 + 6'd1;
                    end
                    default: pc0 <= pc0 + 6'd1;
                endcase
            end

            // CORE 1
            if (!c1_stall) begin
                case (op1)
                    OP_NOP: pc1 <= pc1 + 6'd1;
                    OP_LDI: begin
                        reg1[rd1] <= imm1;
                        z1        <= (imm1 == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_MOV: begin
                        reg1[rd1] <= reg1[rs1];
                        z1        <= (reg1[rs1] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_ADD: begin
                        alu1      = {1'b0, reg1[rd1]} + {1'b0, reg1[rs1]};
                        reg1[rd1] <= alu1[7:0];
                        c1        <= alu1[8];
                        z1        <= (alu1[7:0] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_SUB: begin
                        alu1      = {1'b0, reg1[rd1]} - {1'b0, reg1[rs1]};
                        reg1[rd1] <= alu1[7:0];
                        c1        <= alu1[8];
                        z1        <= (alu1[7:0] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_AND: begin
                        alu1[7:0] = reg1[rd1] & reg1[rs1];
                        reg1[rd1] <= alu1[7:0];
                        z1        <= (alu1[7:0] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_OR: begin
                        alu1[7:0] = reg1[rd1] | reg1[rs1];
                        reg1[rd1] <= alu1[7:0];
                        z1        <= (alu1[7:0] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_XOR: begin
                        alu1[7:0] = reg1[rd1] ^ reg1[rs1];
                        reg1[rd1] <= alu1[7:0];
                        z1        <= (alu1[7:0] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_LD: begin
                        reg1[rd1] <= ram[imm1[5:0]];
                        z1        <= (ram[imm1[5:0]] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_ST: begin
                        if (imm1 == 8'hFF)
                            out_port1 <= reg1[rd1];
                        else
                            ram[imm1[5:0]] <= reg1[rd1];
                        pc1 <= pc1 + 6'd1;
                    end
                    OP_LDP: begin
                        addr1     = reg1[rs1];
                        reg1[rd1] <= ram[addr1[5:0]];
                        z1        <= (ram[addr1[5:0]] == 8'h00);
                        pc1       <= pc1 + 6'd1;
                    end
                    OP_STP: begin
                        addr1 = reg1[rs1];
                        if (addr1 == 8'hFF)
                            out_port1 <= reg1[rd1];
                        else
                            ram[addr1[5:0]] <= reg1[rd1];
                        pc1 <= pc1 + 6'd1;
                    end
                    OP_JMP: pc1 <= imm1[5:0];
                    OP_JZ:  pc1 <= z1 ? imm1[5:0] : (pc1 + 6'd1);
                    OP_JNZ: pc1 <= (!z1) ? imm1[5:0] : (pc1 + 6'd1);
                    OP_CID: begin
                        reg1[rd1] <= 8'h01;
                        z1        <= 1'b0;
                        pc1       <= pc1 + 6'd1;
                    end
                    default: pc1 <= pc1 + 6'd1;
                endcase
            end
        end
    end

endmodule

`default_nettype none

// ============================================================================
// Tiny Tapeout Top-Level Wrapper for Dual-Core 8-Bit CPU
// Maps the Tiny Tapeout 24-pin standard interface (8 in, 8 out, 8 bidir)
// to our Dual-Core CPU + Serial Byte-Loader for EEPROM programming.
//
// Pinout:
//   ui_in[7:0]  : Data byte input (when prog_mode=1) OR General Input Port (when prog_mode=0)
//   uo_out[7:0] : Output Port (shows Core 0 out_port0 when uio_in[2]=0, Core 1 out_port1 when uio_in[2]=1)
//   uio_in[0]   : prog_mode (1 = Program EEPROM mode, 0 = Run Dual-Core CPU)
//   uio_in[1]   : prog_write_strobe (pulse 0->1->0 to latch ui_in byte into EEPROM)
//   uio_in[2]   : out_select (0 = view Core 0 output/PC, 1 = view Core 1 output/PC)
//   uio_in[3]   : pc_view (0 = uo_out shows out_port, 1 = uo_out shows Program Counter)
//   uio_out[7:4]: Lower 4 bits of Core 0 R0 (live debug)
// ============================================================================

module tt_um_dual_core_cpu (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (1=output, 0=input)
    input  wire       ena,      // always 1 when the design is powered
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

    wire rst = ~rst_n;

    // Control signals on bidirectional pins [3:0] = inputs, [7:4] = debug outputs
    assign uio_oe = 8'b1111_0000;

    wire prog_mode   = uio_in[0];
    wire prog_strobe = uio_in[1];
    wire out_select  = uio_in[2];
    wire pc_view     = uio_in[3];

    // Two-byte serial loader so 16-bit instructions load cleanly over 8-bit ui_in
    reg        strobe_prev;
    wire       strobe_rise = prog_strobe && !strobe_prev;
    reg        byte_phase;   // 0 = high byte [15:8], 1 = low byte [7:0]
    reg  [7:0] high_byte;
    reg  [7:0] write_addr;
    reg        prog_we;
    reg [15:0] prog_data;

    always @(posedge clk) begin
        if (rst) begin
            strobe_prev <= 1'b0;
            byte_phase  <= 1'b0;
            high_byte   <= 8'h00;
            write_addr  <= 8'h00;
            prog_we     <= 1'b0;
            prog_data   <= 16'h0000;
        end else begin
            strobe_prev <= prog_strobe;
            prog_we     <= 1'b0;

            if (!prog_mode) begin
                byte_phase <= 1'b0;
                write_addr <= 8'h00;
            end else if (strobe_rise) begin
                if (byte_phase == 1'b0) begin
                    high_byte  <= ui_in;
                    byte_phase <= 1'b1;
                end else begin
                    prog_data  <= {high_byte, ui_in};
                    prog_we    <= 1'b1;
                    byte_phase <= 1'b0;
                    write_addr <= write_addr + 8'd1;
                end
            end
        end
    end

    // Core outputs
    wire [7:0] core0_pc, core1_pc;
    wire [7:0] core0_r0, core1_r0;
    wire [7:0] out_port0, out_port1;

    dual_core_cpu cpu_inst (
        .clk       (clk),
        .rst       (rst),
        .prog_mode (prog_mode),
        .prog_we   (prog_we),
        .prog_addr (write_addr - 8'd1),
        .prog_data (prog_data),
        .core0_pc  (core0_pc),
        .core1_pc  (core1_pc),
        .core0_r0  (core0_r0),
        .core1_r0  (core1_r0),
        .out_port0 (out_port0),
        .out_port1 (out_port1)
    );

    // Multiplexed 8-bit output port
    wire [7:0] selected_port = out_select ? out_port1 : out_port0;
    wire [7:0] selected_pc   = out_select ? core1_pc  : core0_pc;

    assign uo_out  = pc_view ? selected_pc : selected_port;
    assign uio_out = {core0_r0[3:0], 4'b0000};

    // Tie off unused inputs to avoid synthesis warnings
    wire _unused = &{ena, uio_in[7:4], core0_r0[7:4], core1_r0, 1'b0};

endmodule

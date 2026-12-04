/*
 * Copyright (c) 2026 Eva S., Fatma J.
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_fft_dsp_accelerator_eva_fatma (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
    // ------------------------------------------------------------------
    // Pin mapping
    // ------------------------------------------------------------------
    wire wr_strobe = ui_in[0];
    wire cmd_sel   = ui_in[1];
    wire rd_strobe = ui_in[2];

    wire       busy, done, overflow;
    wire [7:0] data_out;

    assign uo_out[0]   = busy;
    assign uo_out[1]   = done;
    assign uo_out[2]   = overflow;
    assign uo_out[3]   = 1'b0;
    assign uo_out[7:4] = 4'b0;
    assign uio_out     = data_out;
    assign uio_oe      = {8{rd_strobe}};


    // ------------------------------------------------------------------
    // Internal wires
    // ------------------------------------------------------------------

    // bus_interface <-> sample_buffer
    wire [7:0] sample_data;         // Sample data
    wire [2:0] wr_addr;             // Address to write sample data
    wire       wr_en;               // Write ena for sample Data
    wire [7:0] mag_rd_data;         // Magnitude data
    wire [2:0] mag_rd_addr;         // Address of magnitude to retrieve

    // bus_interface <-> control
    wire start;                     // Signals to control that CMD_START received from Raspberry Pi
    wire flag;                      // Signals to bus that magnitudes are ready

    // control <-> sample_buffer
    wire       start_fft;           // Signals Sample Buff to start FFT
    wire       expand_ready;        // Signals to control that 8-point FFT results ready to be retrieved
    wire       butterfly_done;      // Signals to control that system is on the final stage of 4-point FFT
    wire [2:0] mag_index;           // Tells Sample Buff which FFT result to calculate and store magnitude of
    wire       mag_store_en;        // Ena signal from control for storing magnitude

    // sample_buffer <-> butterfly_unit
    wire signed [7:0] in_1_real, in_1_imag, in_2_real, in_2_imag; // Butterfly inputs
    wire signed [7:0] out_real, out_imag;                         // Butterfly output
    wire              butterfly_phase, twiddle_swap;              // Which butterfly to perform

    // sample_buffer <-> mag_block
    wire signed [7:0] buff_real, buff_imag;                       // Result to compute magnitude of
    wire        [7:0] magnitude;                                  // Magnitude of inputed buffer


    // ------------------------------------------------------------------
    // Module instances
    // ------------------------------------------------------------------

    bus_interface u_bus_interface (
        .clk           (clk),
        .rst_n         (rst_n),

        .data_in       (uio_in),
        .data_out      (data_out),

        .wr_strobe     (wr_strobe),
        .cmd_sel       (cmd_sel),
        .rd_strobe     (rd_strobe),

        .busy          (busy),
        .done          (done),
        .overflow      (overflow),

        .sample_data   (sample_data),
        .wr_addr       (wr_addr),
        .wr_en         (wr_en),

        .magnitudes    (mag_rd_data),
        .mag_rd_addr   (mag_rd_addr),

        .flag          (flag),
        .start         (start)
    );

    control u_control (
        .start         (start),
        .flag          (flag),

        .start_fft      (start_fft),
        .expand_ready   (expand_ready),
        .butterfly_done (butterfly_done),
        .mag_index      (mag_index),

        .mag_store_en  (mag_store_en),

        .clk           (clk),
        .rst_n         (rst_n)
    );

    sample_buffer u_sample_buffer (
        .wr_en      (wr_en),
        .data       (sample_data),
        .wr_addr    (wr_addr),

        .buff_real  (buff_real),
        .buff_imag  (buff_imag),

        .out_real (out_real),
        .out_imag (out_imag),

        .in_1_real       (in_1_real),
        .in_1_imag       (in_1_imag),
        .in_2_real       (in_2_real),
        .in_2_imag       (in_2_imag),
        .butterfly_phase (butterfly_phase),
        .twiddle_swap    (twiddle_swap),

        .start_fft      (start_fft),
        .mag_index      (mag_index),   
        .mag_store_en   (mag_store_en),
        .expand_ready   (expand_ready),
        .butterfly_done (butterfly_done),

        .magnitude      (magnitude),    
        .mag_rd_addr    (mag_rd_addr),
        .mag_rd_data    (mag_rd_data),

        .clk        (clk),
        .rst_n      (rst_n)
    );

    butterfly_unit u_butterfly_unit (
        .in_1_real       (in_1_real),
        .in_1_imag       (in_1_imag),
        .in_2_real       (in_2_real),
        .in_2_imag       (in_2_imag),
        .out_real        (out_real),
        .out_imag        (out_imag),
        .butterfly_phase (butterfly_phase),
        .twiddle_swap    (twiddle_swap),

        .clk             (clk)
    );

    mag_block u_mag_block (
        .buff_real (buff_real),
        .buff_imag (buff_imag),
        .magnitude (magnitude),
        
        .clk       (clk)
    );

    wire _unused = &{ena, ui_in[7:3], 1'b0};

    endmodule
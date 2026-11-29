/*
 * Copyright (c) 2026 Eva S., Fatma J.
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module butterfly_unit (
    // Sample Buffer wires
    input  signed [7:0] in_1_real,
    input  signed [7:0] in_1_imag,
    input  signed [7:0] in_2_real,
    input  signed [7:0] in_2_imag,

    input  wire sub_r, sub_i,

    output signed [7:0] out_real,
    output signed [7:0] out_imag

);

    /* verilator lint_off UNUSEDSIGNAL */
    wire [8:0] r = {in_1_real, 1'b1} + {in_2_real ^ {8{sub_r}}, sub_r};
    wire [8:0] i = {in_1_imag, 1'b1} + {in_2_imag ^ {8{sub_i}}, sub_i};
    /* verilator lint_on UNUSEDSIGNAL */
    assign out_real = r[8:1];
    assign out_imag = i[8:1];

endmodule

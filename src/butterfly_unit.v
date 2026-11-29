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

    input  wire w2,     // 1: twiddle -j, 0: twiddle 1
    input  wire sub,    // 0: out_1 = in_1 + W*in_2, 1: out_2 = in_1 - W*in_

    output signed [7:0] out_real,
    output signed [7:0] out_imag

);
    wire signed [7:0] t1 = w2 ? in_2_imag : in_2_real;
    wire signed [7:0] t2 = w2 ? in_2_real : in_2_imag;
    wire sub_i = sub ^ w2;

    // one adder each, using carry-in for the subtract
    /* verilator lint_off UNUSEDSIGNAL */
    wire [8:0] r = {in_1_real, 1'b1} + {t1 ^ {8{sub}},   sub};
    wire [8:0] i = {in_1_imag, 1'b1} + {t2 ^ {8{sub_i}}, sub_i};
    /* verilator lint_on UNUSEDSIGNAL */
    assign out_real = r[8:1];
    assign out_imag = i[8:1];

endmodule

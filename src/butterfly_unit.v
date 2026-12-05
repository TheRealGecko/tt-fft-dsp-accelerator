/*
 * Copyright (c) 2026 Eva S., Fatma J.
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module butterfly_unit (
    input  signed [7:0] in_1_real,
    input  signed [7:0] in_1_imag,
    input  signed [7:0] in_2_real,
    input  signed [7:0] in_2_imag,

    input  wire         butterfly_phase,
    input  wire         twiddle_swap,

    output signed [7:0] out_real,
    output signed [7:0] out_imag,

    input  wire         clk
);
    wire signed [7:0] operand_2_real = twiddle_swap ? in_2_imag : in_2_real;
    wire signed [7:0] operand_2_imag = twiddle_swap ? in_2_real : in_2_imag;

    reg sub_r;
    reg sub_i;

    always @(posedge clk) begin
        sub_r <= ~butterfly_phase;
        sub_i <= ~butterfly_phase ^ twiddle_swap;
    end

    // sub_x = 0 -> (2A + 1) + 2B = 2(A + B) + 1
    // sub_x = 1 -> 2A + ~(2B) + 1 = 2(A - B)
    wire [8:0] r = {in_1_real, 1'b1} + {operand_2_real ^ {8{sub_r}}, sub_r};
    wire [8:0] i = {in_1_imag, 1'b1} + {operand_2_imag ^ {8{sub_i}}, sub_i};
    
    // Drop the LSB to undo the scaling by 2:
    // out_real = Re{A} +/- Re{B}
    // out_imag = Im{A} +/- Im{B}
    assign out_real = r[8:1];
    assign out_imag = i[8:1];

    wire _unused = &{r[0], i[0]};

endmodule

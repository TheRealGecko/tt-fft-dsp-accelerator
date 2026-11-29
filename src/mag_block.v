/*
 * Copyright (c) 2026 Eva S., Fatma J.
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// mag ~= max(|x|,|y|) + 3/8 * min(|x|,|y|)   (about -3% / +6% error)
// |x| is approximated by ones' complement (x ^ sign),
module mag_block (
    input  wire signed [7:0] buff_real,
    input  wire signed [7:0] buff_imag,
    output reg         [7:0] magnitude,

    input wire clk
);
    wire _unused = &{mn_reg[1:0], mx[7]};

    wire [7:0] ax, ay;

    assign ax = {1'b0, buff_real[6:0] ^ {7{buff_real[7]}}};      // max 127
    assign ay = {1'b0, buff_imag[6:0] ^ {7{buff_imag[7]}}};


    wire       x_gt = (ax > ay);
    wire [7:0] mx   = x_gt ? ax : ay;
    wire [6:0] mn   = x_gt ? ay[6:0] : ax[6:0]; // ax and ay max val is 127 -> mn needs 7 bits

    // Pipeline boundry
    reg [6:0] mn_reg;
    reg [6:0] mx_reg;

    always @(posedge clk) begin
        mx_reg <= mx[6:0]; // mx can never exceed 127
        mn_reg <= mn;
    end

    // max 127 + 47 = 174, fits in 8 bits
    wire [7:0] magnitude_next = {1'b0, mx_reg} + {3'b000, mn_reg[6:2]} + {4'b0000, mn_reg[6:3]};

    always @(posedge clk) begin
        magnitude <= magnitude_next;
    end

endmodule

/*
 * Copyright (c) 2026 Eva S., Fatma J.
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module sample_buffer (
    // Parallel bus interface wires
    input wire wr_en,
    input signed [7:0] data,
    input wire [2:0] wr_addr,

    // Magnitude block wires
    output signed [7:0] buff_real,
    output signed [7:0] buff_imag,

    // Butterfly unit wires
    input signed [7:0] out_real,
    input signed [7:0] out_imag,

    output signed [7:0] in_1_real,  
    output signed [7:0] in_1_imag,
    output signed [7:0] in_2_real,  
    output signed [7:0] in_2_imag, 

    output wire sub_r,
    output wire sub_i,

    // Control FSM wires 
    input wire start_fft,
    input wire [2:0] mag_index,
    output wire expand_ready,
    output wire butterfly_done,

    input wire mag_store_en,
    input wire [7:0] mag_store_data,
    input wire [2:0] mag_rd_addr,
    output reg [7:0] mag_rd_data,

    // Control wires
    input wire clk,
    input wire rst_n
);
    wire _unused = &{interm_result[9:8], odd_r_full[8], odd_i_full[8]};

    wire w2      = &fft_cycle[3:2];   
    reg         sub_r_q, sub_i_q;  

    always @(posedge clk) begin
        sub_r_q <= ~fft_cycle[0];
        sub_i_q <= ~fft_cycle[0] ^ w2;
    end
    assign sub_r = sub_r_q;
    assign sub_i = sub_i_q;
    // Reg for final vals and for x1/x3 complex odd value
    reg signed [7:0] x_real_odd;
    reg signed [7:0] x_imag_odd;

    // Reg for running fft
    localparam [2:0] RUN_FFT      = 3'd0;
    localparam [2:0] EXPAND_EVEN_ODD = 3'd1;
    localparam [2:0] CALC_INTERM1   = 3'd2;
    localparam [2:0] CALC_INTERM2   = 3'd3;
    localparam [2:0] EXPAND_X   = 3'd4;
    localparam [2:0] IDLE   = 3'd5;
    reg [2:0] state;

    // Reg for splitting read/writes of butterfly results between 4 cycles
    (* fsm_encoding = "binary" *)
    reg [3:0] fft_cycle;

    assign expand_ready = (state == EXPAND_X);
    assign butterfly_done = (state == RUN_FFT) && (fft_cycle == 4'b1111);

    // Sample registers. Only 4 complex numbers needed for 4-point packed FFT
    reg signed [15:0] samples [0:3];

    wire signed [7:0] s0_real = $signed(samples[0][15:8]);
    wire signed [7:0] s0_imag = $signed(samples[0][7:0]);
    wire signed [7:0] s1_real = $signed(samples[1][15:8]);
    wire signed [7:0] s1_imag = $signed(samples[1][7:0]);
    wire signed [7:0] s2_real = $signed(samples[2][15:8]);
    wire signed [7:0] s2_imag = $signed(samples[2][7:0]);
    wire signed [7:0] s3_real = $signed(samples[3][15:8]);
    wire signed [7:0] s3_imag = $signed(samples[3][7:0]);

    // Reversed bit address
    wire [1:0] wr_addr_rev = {wr_addr[1], wr_addr[2]}; // Which index to write at, reversed
    wire wr_addr_part = wr_addr[0]; // Whether to write in real or imag

    // Host write, butterfly, intermediate, and magnitude data share one address/data bus
    wire fft_write = (state == RUN_FFT) && fft_cycle[1];
    wire [1:0] fft_waddr = (fft_cycle[1:0] == 2'b10) ? addr_1 : addr_2;
    wire signed [15:0] fft_wdata = {out_real, out_imag};   

    reg mem_wr;
    reg [1:0] mem_waddr;
    reg [1:0] mem_wmask;
    reg signed [15:0] mem_wdata;

    always @(*) begin
        mem_wr = 1'b0;
        mem_waddr = 2'd0;
        mem_wmask = 2'b00;
        mem_wdata = 16'd0;

        if (wr_en) begin
            mem_wr = 1'b1;
            mem_waddr = wr_addr_rev;
            if (!wr_addr_part) begin
                mem_wmask = 2'b10;
                mem_wdata[15:8] = data;
            end
            else begin
                mem_wmask = 2'b01;
                mem_wdata[7:0] = data;
            end
        end
        else if (fft_write) begin
            mem_wr = 1'b1;
            mem_waddr = fft_waddr;
            mem_wmask = 2'b11;
            mem_wdata = fft_wdata;
        end
        else if (state == CALC_INTERM1) begin
            mem_wr = 1'b1;
            mem_waddr = 2'd1;
            mem_wmask = 2'b01;
            mem_wdata[7:0] = interm_result[7:0];
        end
        else if (state == CALC_INTERM2) begin
            mem_wr = 1'b1;
            mem_waddr = 2'd3;
            mem_wmask = 2'b01;
            mem_wdata[7:0] = interm_result[7:0];
        end
        else if (mag_store_en) begin
            mem_wr = 1'b1;
            case (mag_index)
                3'd0: begin
                    mem_waddr = 2'd1;
                    mem_wmask = 2'b10;
                    mem_wdata[15:8] = mag_store_data;
                end
                3'd1: begin
                    mem_waddr = 2'd3;
                    mem_wmask = 2'b10;
                    mem_wdata[15:8] = mag_store_data;
                end
                3'd2: begin
                    mem_waddr = 2'd2;
                    mem_wmask = 2'b10;
                    mem_wdata[15:8] = mag_store_data;
                end
                3'd3: begin
                    mem_waddr = 2'd1;
                    mem_wmask = 2'b01;
                    mem_wdata[7:0] = mag_store_data;
                end
                3'd4: begin
                    mem_waddr = 2'd0;
                    mem_wmask = 2'b10;
                    mem_wdata[15:8] = mag_store_data;
                end
                default: begin
                    mem_wr = 1'b0;
                    mem_wmask = 2'b00;
                end
            endcase
        end
    end

    genvar k;
    generate
        for (k = 0; k < 4; k = k + 1) begin : g_word
            wire hit = (mem_waddr == k);

            // Higher byte of samples
            always @(posedge clk) begin
                if (mem_wr && hit && mem_wmask[1])
                    samples[k][15:8] <= mem_wdata[15:8];
            end

            // Lower byte of samples
            always @(posedge clk) begin
                if (mem_wr && hit && mem_wmask[0])
                    samples[k][7:0] <= mem_wdata[7:0];
            end
        end
    endgenerate

    // Controls which mag to give when requested
    always @(*) begin
        case (mag_rd_addr)
            3'd0:
                mag_rd_data = samples[1][15:8];
            3'd1, 3'd7:
                mag_rd_data = samples[3][15:8];
            3'd2, 3'd6:
                mag_rd_data = samples[2][15:8];
            3'd3, 3'd5:
                mag_rd_data = samples[1][7:0];
            3'd4:
                mag_rd_data = samples[0][15:8];
            default:
                mag_rd_data = 8'd0;
        endcase
    end



    // Addresses for butterfly unit inputs
    wire [1:0] addr_1 = {(~fft_cycle[3]) & fft_cycle[2], fft_cycle[3] & fft_cycle[2]};
    wire [1:0] addr_2 = {fft_cycle[3] | fft_cycle[2], (~fft_cycle[3]) | fft_cycle[2]};

    // Select butterfly unit inputs
    assign in_1_real = x_real_odd;
    assign in_1_imag = x_imag_odd;
    assign in_2_real = even[0][7:0];
    assign in_2_imag = even[1][7:0];

    // Select magnitude block inputs
    assign buff_real = x_real_odd; // Stores complex odd part of x1 and x3, then the x_real value
    assign buff_imag = x_imag_odd;

    // Intermediates/helpers for calculating x1 and x3
    reg signed [8:0] even [1:0]; // Complex even part of x1 and x3
    wire signed [7:0] interm1 = $signed(samples[1][7:0]); // Reuse sample 1 space
    wire signed [7:0] interm2 = $signed(samples[3][7:0]); // Reuse sample 3 space
    wire signed [9:0] interm_input = (state == CALC_INTERM2) ? ($signed({{2{x_imag_odd[7]}}, x_imag_odd}) - $signed({{2{x_real_odd[7]}}, x_real_odd})) : ($signed({{2{x_real_odd[7]}}, x_real_odd}) + $signed({{2{x_imag_odd[7]}}, x_imag_odd}));
    wire signed [9:0] interm_result = mul_sqrt2_over_2_approx(interm_input);

    wire signed [8:0] odd_r_full = ($signed({s1_imag[7], s1_imag}) + $signed({s3_imag[7], s3_imag})) >>> 1;
    wire signed [8:0] odd_i_full = ($signed({s3_real[7], s3_real}) - $signed({s1_real[7], s1_real})) >>> 1;

    // Calculated x1 and x3
    wire x3_sel = (mag_index == 3'd3);
    wire signed [7:0] x1_x3_real = x3_sel ? (even[0][7:0] - interm1) : (even[0][7:0] + interm1);
    wire signed [7:0] x1_x3_imag = x3_sel ? (-even[1][7:0] + interm2) : ( even[1][7:0] + interm2);

    // mux for samples select
    wire [1:0]  rd_sel  = fft_cycle[0] ? addr_2 : addr_1;
    wire [15:0] rd_word = samples[rd_sel];

    always @(posedge clk)
    begin  
        if(!rst_n) // Reset values
        begin
            state <= IDLE;
            fft_cycle <= 4'd0;
        end 
        else
        begin
            case (state)
                IDLE: begin
                    if(!wr_en && start_fft) begin
                        state <= RUN_FFT;  
                        fft_cycle <= 4'd0;
                    end
                end

                RUN_FFT: begin
                    case (fft_cycle[1:0])
                        2'b00: begin
                            x_real_odd <= rd_word[15:8];
                            x_imag_odd <= rd_word[7:0];
                        end
                        2'b01: begin
                            even[0][7:0] <= w2 ? rd_word[7:0]  : rd_word[15:8];   // t1
                            even[1][7:0] <= w2 ? rd_word[15:8] : rd_word[7:0];    // t2
                        end
                        2'b10: begin
                            // Write occurs through existing fft_write logic
                        end
                        2'b11: begin
                            // Write occurs through existing fft_write logic
                            if (fft_cycle == 4'hF)
                                state <= EXPAND_EVEN_ODD;
                        end
                    endcase

                    if (fft_cycle != 4'b1111)
                        fft_cycle <= fft_cycle + 4'd1;
                end

                EXPAND_EVEN_ODD: begin
                    // Set up even/odd for x1 and x3
                    even[0] <= ($signed({s1_real[7], s1_real}) + $signed({s3_real[7], s3_real})) >>> 1;
                    even[1] <= ($signed({s1_imag[7], s1_imag}) - $signed({s3_imag[7], s3_imag})) >>> 1;
                    x_real_odd <= odd_r_full[7:0];
                    x_imag_odd <= odd_i_full[7:0];
                    state <= CALC_INTERM1;
                end

                CALC_INTERM1: begin
                    state <= CALC_INTERM2;
                end

                CALC_INTERM2: begin
                    state <= EXPAND_X;
                end

                // Supply final fft (x) values when they are requested
                EXPAND_X: begin
                    case(mag_index)
                        3'd0: begin
                            x_real_odd <= s0_real + s0_imag; // a0 + b0
                            x_imag_odd <= 0; // 0
                        end
                        3'd1: begin
                            x_real_odd <= x1_x3_real;
                            x_imag_odd <= x1_x3_imag;
                        end
                        3'd2: begin
                            x_real_odd <= s2_real; // a2
                            x_imag_odd <= -s2_imag; // -b2
                        end
                        3'd3: begin
                            x_real_odd <= x1_x3_real[7:0];
                            x_imag_odd <= x1_x3_imag[7:0];
                        end
                        3'd4: begin
                            x_real_odd <= s0_real - s0_imag; // a0 - b0
                            x_imag_odd <= 0; // 0
                            state <= IDLE;
                        end
                        default: state <= IDLE;
                    endcase
                end

                default: state <= IDLE;
            endcase
        end
    end

    function automatic signed [9:0] mul_sqrt2_over_2_approx; // ~= multiplying by sqrt(2)/2
        input signed [9:0] val;
        reg signed [14:0] val_ext;
        reg signed [14:0] product;
        reg _func_unused;
        begin
            _func_unused = &{product[4:0]};
            val_ext = {{5{val[9]}}, val};
            product = (val_ext << 4) + (val_ext << 3) - val_ext;
            mul_sqrt2_over_2_approx = product[14:5];
        end
    endfunction
endmodule
/*
 * Copyright (c) 2026 Eva S., Fatma J.
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module sample_buffer (
    // Parallel bus interface wires
    input wire          wr_en,
    input signed  [7:0] data,
    input wire    [2:0] wr_addr,
    input wire    [2:0] mag_rd_addr,
    output reg    [7:0] mag_rd_data,

    // Magnitude block wires
    input wire    [7:0] magnitude,
    output signed [7:0] buff_real,
    output signed [7:0] buff_imag,

    // Butterfly unit wires
    input signed  [7:0] out_real,
    input signed  [7:0] out_imag,
    output signed [7:0] in_1_real,  
    output signed [7:0] in_1_imag,
    output signed [7:0] in_2_real,  
    output signed [7:0] in_2_imag, 
    output wire         butterfly_phase,
    output wire         twiddle_swap,

    // Control FSM wires 
    input wire          start_fft,
    input wire    [2:0] mag_index,
    input wire          mag_store_en,
    output wire         expand_ready,
    output wire         butterfly_done,
    
    // Control wires
    input wire          clk,
    input wire          rst_n
);
    // ------------------------------------------------------------------
    // Parameters/State Definitions
    // ------------------------------------------------------------------
    localparam [3:0] RUN_FFT      = 4'd0;           // Perform 4-point FFT
    localparam [3:0] WAIT_FFT_WRITE      = 4'd1;
    localparam [3:0] CALC_EVEN_ODD = 4'd2;          // Prepare intermediates for X1 and X3
    localparam [3:0] CALC_TWIDDLE_TERM_1   = 4'd3;  // Store twiddle for term 1
    localparam [3:0] WAIT_TWIDDLE_TERM_1   = 4'd4;
    localparam [3:0] CALC_TWIDDLE_TERM_2   = 4'd5;  // Store twiddle for term 2
    localparam [3:0] WAIT_TWIDDLE_TERM_2   = 4'd6;
    localparam [3:0] EXPAND_BINS   = 4'd7;          // Generate X0, ..., X4
    localparam [3:0] IDLE   = 4'd8;                 // Idle state


    // ------------------------------------------------------------------
    // Storage/Registers
    // ------------------------------------------------------------------
    reg [3:0] state;                // Current FSM state
    (* fsm_encoding = "binary" *)
    reg [3:0] fft_cycle;            // Current FFT sub-cycle, each FFT butterfly/stage takes 4 cycles

    reg signed [7:0] fft_bin_real, fft_bin_imag;

    reg signed [8:0] even_part [1:0]; // Complex even part for X1 and X3

    reg signed [15:0] fft_mem [0:3];  // Main memory for operations
                                      // [15:8] = real, [7:0] = imaginary
                                      // Reused for samples, FFT results, intermediate values, and magnitudes

    reg s0_mem_wr_en;
    reg [1:0] s0_mem_wr_addr;
    reg [1:0] s0_mem_wr_mask;
    reg signed [15:0] s0_mem_wr_data;

    reg s1_mem_wr_en;
    reg [1:0] s1_mem_wr_addr;
    reg [1:0] s1_mem_wr_mask;
    reg signed [15:0] s1_mem_wr_data;


    // ------------------------------------------------------------------
    // Address Generation
    // ------------------------------------------------------------------
    wire [1:0] bit_rev_wr_addr = {wr_addr[1], wr_addr[2]}; // Which complex word to write (in reverse-bit order)
    wire       wr_imag_sel = wr_addr[0];                   // Whether to write the real or imag byte

    wire [1:0] bfly_addr_1 = {(~fft_cycle[3]) & fft_cycle[2], fft_cycle[3] & fft_cycle[2]};
    wire [1:0] bfly_addr_2 = {fft_cycle[3] | fft_cycle[2], (~fft_cycle[3]) | fft_cycle[2]};

    wire [1:0]  fft_rd_addr  = fft_cycle[0] ? bfly_addr_2 : bfly_addr_1;
    wire [15:0] sample_rd_word = fft_mem[fft_rd_addr];

    wire               fft_write_en = (state == RUN_FFT) && fft_cycle[1];
    wire [1:0]         fft_wr_addr = (fft_cycle[1:0] == 2'b10) ? bfly_addr_1 : bfly_addr_2;
    wire signed [15:0] fft_wr_data = {out_real, out_imag};  


    // ------------------------------------------------------------------
    // Write Mux
    // ------------------------------------------------------------------
    // Determines who is allowed to write to fft_mem
    // Order is sample data -> FFT results -> twiddle intermediates -> magnitudes
    always @(*) begin
        s0_mem_wr_en = 1'b0;
        s0_mem_wr_addr = 2'd0;
        s0_mem_wr_mask = 2'b00;
        s0_mem_wr_data = 16'd0;

        // Write incoming samples
        if (wr_en) begin
            s0_mem_wr_en = 1'b1;
            s0_mem_wr_addr = bit_rev_wr_addr;
            if (!wr_imag_sel) begin
                s0_mem_wr_mask = 2'b10;
                s0_mem_wr_data[15:8] = data;
            end
            else begin
                s0_mem_wr_mask = 2'b01;
                s0_mem_wr_data[7:0] = data;
            end
        end

        // 4-point FFT butterfly writeback
        else if (fft_write_en) begin
            s0_mem_wr_en = 1'b1;
            s0_mem_wr_addr = fft_wr_addr;
            s0_mem_wr_mask = 2'b11;
            s0_mem_wr_data = fft_wr_data;
        end

        // Store FFT expansion twiddle terms
        else if (state == CALC_TWIDDLE_TERM_1) begin
            s0_mem_wr_en = 1'b1;
            s0_mem_wr_addr = 2'd1;
            s0_mem_wr_mask = 2'b01;
            s0_mem_wr_data[7:0] = twiddle_result[7:0];
        end
        else if (state == CALC_TWIDDLE_TERM_2) begin
            s0_mem_wr_en = 1'b1;
            s0_mem_wr_addr = 2'd3;
            s0_mem_wr_mask = 2'b01;
            s0_mem_wr_data[7:0] = twiddle_result[7:0];
        end

        // Store calculated magnitude
        else if (mag_store_en) begin
            s0_mem_wr_en = 1'b1;
            case (mag_index)
                3'd0: begin
                    s0_mem_wr_addr = 2'd1;
                    s0_mem_wr_mask = 2'b10;
                end
                3'd1: begin
                    s0_mem_wr_addr = 2'd3;
                    s0_mem_wr_mask = 2'b10;
                end
                3'd2: begin
                    s0_mem_wr_addr = 2'd2;
                    s0_mem_wr_mask = 2'b10;
                end
                3'd3: begin
                    s0_mem_wr_addr = 2'd1;
                    s0_mem_wr_mask = 2'b01;
                end
                3'd4: begin
                    s0_mem_wr_addr = 2'd0;
                    s0_mem_wr_mask = 2'b10;
                end
                default: begin
                    s0_mem_wr_en = 1'b0;
                    s0_mem_wr_mask = 2'b00;
                end
            endcase

            if (s0_mem_wr_mask[1])
                s0_mem_wr_data[15:8] = magnitude;

            if (s0_mem_wr_mask[0])
                s0_mem_wr_data[7:0] = magnitude;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if(!rst_n)
            s1_mem_wr_en <= 1'b0;
        else begin
            s1_mem_wr_en <= s0_mem_wr_en;
            s1_mem_wr_addr <= s0_mem_wr_addr;
            s1_mem_wr_mask <= s0_mem_wr_mask;
            s1_mem_wr_data <= s0_mem_wr_data;

            if (s1_mem_wr_en) begin
                if (s1_mem_wr_mask[0])
                    fft_mem[s1_mem_wr_addr][7:0] <= s1_mem_wr_data[7:0];
                if (s1_mem_wr_mask[1])
                    fft_mem[s1_mem_wr_addr][15:8] <= s1_mem_wr_data[15:8];
            end
        end
    end


    // ------------------------------------------------------------------
    // Read Mux
    // ------------------------------------------------------------------
    wire signed [7:0] s0_real = $signed(fft_mem[0][15:8]);
    wire signed [7:0] s0_imag = $signed(fft_mem[0][7:0]);
    wire signed [7:0] s1_real = $signed(fft_mem[1][15:8]);
    wire signed [7:0] s1_imag = $signed(fft_mem[1][7:0]);
    wire signed [7:0] s2_real = $signed(fft_mem[2][15:8]);
    wire signed [7:0] s2_imag = $signed(fft_mem[2][7:0]);
    wire signed [7:0] s3_real = $signed(fft_mem[3][15:8]);
    wire signed [7:0] s3_imag = $signed(fft_mem[3][7:0]); 
    
    // Controls which mag to give when requested
    always @(*) begin
        case (mag_rd_addr)
            3'd0:
                mag_rd_data = fft_mem[1][15:8];
            3'd1, 3'd7:
                mag_rd_data = fft_mem[3][15:8];
            3'd2, 3'd6:
                mag_rd_data = fft_mem[2][15:8];
            3'd3, 3'd5:
                mag_rd_data = fft_mem[1][7:0];
            3'd4:
                mag_rd_data = fft_mem[0][15:8];
            default:
                mag_rd_data = 8'd0;
        endcase
    end
    

    // ------------------------------------------------------------------
    // FFT Datapath
    // ------------------------------------------------------------------
    assign butterfly_phase = fft_cycle[0];    // TODO
    assign twiddle_swap    = &fft_cycle[3:2]; // Whether to swap real/imag components of 2nd operand

    assign in_1_real = fft_bin_real;
    assign in_1_imag = fft_bin_imag;
    assign in_2_real = even_part[0][7:0];
    assign in_2_imag = even_part[1][7:0];

    assign butterfly_done = (state == WAIT_FFT_WRITE) && (fft_cycle == 4'b1111);


    // ------------------------------------------------------------------
    // 4-point to 8-point Datapath
    // ------------------------------------------------------------------
    wire signed [8:0] odd_r_full = ($signed({s1_imag[7], s1_imag}) + $signed({s3_imag[7], s3_imag})) >>> 1;
    wire signed [8:0] odd_i_full = ($signed({s3_real[7], s3_real}) - $signed({s1_real[7], s1_real})) >>> 1;

    wire signed [9:0] twiddle_input = 
        (state == CALC_TWIDDLE_TERM_2) 
            ? ($signed({{2{fft_bin_imag[7]}}, fft_bin_imag}) - 
               $signed({{2{fft_bin_real[7]}}, fft_bin_real})) 
            : ($signed({{2{fft_bin_real[7]}}, fft_bin_real}) + 
               $signed({{2{fft_bin_imag[7]}}, fft_bin_imag}));
    wire signed [9:0] twiddle_result = mul_sqrt2_over_2_approx(twiddle_input);

    wire signed [7:0] twiddle_term_1 = $signed(fft_mem[1][7:0]);
    wire signed [7:0] twiddle_term_2 = $signed(fft_mem[3][7:0]);

    assign buff_real = fft_bin_real;
    assign buff_imag = fft_bin_imag;

    assign expand_ready = (state == EXPAND_BINS);


    // ------------------------------------------------------------------
    // Main FSM
    // ------------------------------------------------------------------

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
                    if(!s0_mem_wr_en && !s1_mem_wr_en && start_fft) begin // If no pending write and FFT start request received, begin FFT
                        state <= RUN_FFT;  
                        fft_cycle <= 4'd0;
                    end
                end

                RUN_FFT: begin
                    case (fft_cycle[1:0])
                        2'b00: begin
                            fft_bin_real <= sample_rd_word[15:8];
                            fft_bin_imag <= sample_rd_word[7:0];
                            fft_cycle <= fft_cycle + 4'd1;
                        end
                        2'b01: begin
                            even_part[0][7:0] <= sample_rd_word[15:8]; // Stores 2nd complex operand
                            even_part[1][7:0] <= sample_rd_word[7:0];  // Stores 2nd complex operand
                            fft_cycle <= fft_cycle + 4'd1;
                        end
                        2'b10: begin
                            // Write occurs through existing fft_write logic
                            fft_cycle <= fft_cycle + 4'd1;
                        end
                        2'b11: begin
                            // Write occurs through existing fft_write logic
                            state <= WAIT_FFT_WRITE;
                        end
                    endcase
                end

                WAIT_FFT_WRITE: begin
                    if (fft_cycle == 4'b1111)
                        state <= CALC_EVEN_ODD;
                    else begin
                        fft_cycle <= fft_cycle + 1'b1;
                        state <= RUN_FFT;
                    end
                end

                CALC_EVEN_ODD: begin
                    // Set up even/odd for x1 and x3
                    even_part[0] <= ($signed({s1_real[7], s1_real}) + $signed({s3_real[7], s3_real})) >>> 1;
                    even_part[1] <= ($signed({s1_imag[7], s1_imag}) - $signed({s3_imag[7], s3_imag})) >>> 1;
                    fft_bin_real <= odd_r_full[7:0];
                    fft_bin_imag <= odd_i_full[7:0];
                    state <= CALC_TWIDDLE_TERM_1;
                end

                CALC_TWIDDLE_TERM_1: begin
                    state <= WAIT_TWIDDLE_TERM_1;
                end

                WAIT_TWIDDLE_TERM_1: begin
                    state <= CALC_TWIDDLE_TERM_2;
                end

                CALC_TWIDDLE_TERM_2: begin
                    state <= WAIT_TWIDDLE_TERM_2;
                end

                WAIT_TWIDDLE_TERM_2: begin
                    state <= EXPAND_BINS;
                end

                // Supply final fft (x) values when they are requested
                EXPAND_BINS: begin
                    case(mag_index)
                        3'd0: begin
                            fft_bin_real <= s0_real + s0_imag; // a0 + b0
                            fft_bin_imag <= 0; // 0
                        end
                        3'd1: begin
                            fft_bin_real <= even_part[0][7:0] + twiddle_term_1;
                            fft_bin_imag <= even_part[1][7:0] + twiddle_term_2;
                        end
                        3'd2: begin
                            fft_bin_real <= s2_real; // a2
                            fft_bin_imag <= -s2_imag; // -b2
                        end
                        3'd3: begin
                            fft_bin_real <= even_part[0][7:0] - twiddle_term_1;
                            fft_bin_imag <= -even_part[1][7:0] + twiddle_term_2;
                        end
                        3'd4: begin
                            fft_bin_real <= s0_real - s0_imag; // a0 - b0
                            fft_bin_imag <= 0; // 0
                            state <= IDLE;
                        end
                        default: state <= IDLE;
                    endcase
                end

                default: state <= IDLE;
            endcase
        end
    end


    // ------------------------------------------------------------------
    // Helper functions
    // ------------------------------------------------------------------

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

    wire _unused = &{twiddle_result[9:8], odd_r_full[8], odd_i_full[8]};
endmodule
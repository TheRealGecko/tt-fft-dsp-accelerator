# Sample Buffer Documentation
Stores sample data, 4-point FFT values, 8-point FFT intermediates, and final magnitudes. Also generates expanded 8-point FFT bins. 

## Inputs/Outputs
**Inputs:**
- `wr_en`: sample write enable
- `data[7:0]`: input sample
- `wr_addr[2:0]`: sample address
- `out_real`, `out_imag`: butterfly results
- `start_fft`: begins FFT
- `mag_index[2:0]`: selects FFT bin
- `mag_store_en`: stores magnitude
- `magnitude[7:0]`: magnitude result
- `mag_rd_addr[2:0]`: magnitude read address
- `clk`: system clock
- `rst_n`: reset

**Outputs:**
- `in_1_real`, `in_1_imag`: first butterfly operand
- `in_2_real`, `in_2_imag`: second butterfly operand
- `butterfly_phase`, `twiddle_swap`: butterfly add/subtract controls
- `buff_real`, `buff_imag`: complex bin sent to magnitude block
- `expand_ready`: reconstruction ready
- `butterfly_done`: 4-point FFT finished
- `mag_rd_data[7:0]`: stored magnitude returned to bus interface

## Overall Workflow
Terms:
- Let x0, x1, ..., x7 represent the sample inputs
- Let y0, ..., y3 represent the 4 packed complex values
- Let Y0, ..., Y3 represent the results of the 4-point FFT
- Let X0, X1, ..., X7 represent the final 8-point FFT results

1. **Load 8 real samples**
    - Host writes samples (x0 to x7)
    - ``bit_rev_wr_addr`` stores them as 4 complex values (y0, ..., y3) in bit-reversed order inside fft_mem
2. **Run 4-point FFT**
    - ``fft_cycle`` controls which 2 complex values butterfly (bfly) is performed on
    - Sample Buffer sends them to Butterfly Unit
    - Result of bfly comes back as ``out_real`` and ``out_imag``
    - Result written back into ``fft_mem``
3. **Expand to 8-point FFT**
    - After 4-point FFT finishes, ``CALC_EVEN_ODD`` computes even/odd parts for X1/X3
    - Two twiddle terms are calculated using ``sqrt(2)/2 ~= 23/32``
    - In ``EXPAND_BINS``, mag_index selects X0 to X4
4. **Send bins to Magnitude Block**
    - Selected bins show on ``buff_real`` and ``buff_imag``
    - Magnitude Block calculates the approximate magnitude
5. **Store magnitudes**
    - ``mag_store_en`` stores magnitudes in ``fft_mem``
6. **Read magnitudes**
    - ``mag_rd_addr`` selects stored magnitude that is returned as ``mag_rd_data``

## FSM
1. **IDLE**
    - Waits for processing to start (when samples aren't being written AND ``start_fft`` signal is high)
2. **RUN_FFT**
    - Each butterfly takes 4 clock cycles/phases. Phase is dictated by ``fft_cycle[1:0]``:
        1. Phase ``00``: Load operand 1
        2. Phase ``01``: Load operand 2
        3. Phase ``10``: First bfly result written
        4. Phase ``11``: Second bfly result written
    - If ``fft_cycle = 1111`` (4 bflies finished * 4 phases per bfly = 16), the 4-point FFT is finished
3. **CALC_EVEN_ODD**
    - Calculates the complex even/odd parts for expanding X1 and X3
4. **CALC_TWIDDLE_TERM_1**
    - Calculate and store first term for X1 and X3
5. **CALC_TWIDDLE_TERM_2**
    - Calculate and store second term for X1 and X3
6. **EXPAND_BINS**
    - ``mag_index`` selects which FFT bin (which X) to produce
    - Send that bin to Magnitude Block
    - Return to IDLE after X4 is produced and sent

## Butterfly Address Selection
 ``bfly_addr_1`` and ``bfly_addr_2`` show the addresses where the butterfly operands are stored. They are computed based on the butterfly pairings needed to compute a 4-point FFT. They are derived from ``fft_cycle[3:2]``. Their values are show below:
| fft_cycle[3:2] | bfly_addr_1 | bfly_addr_2 |
|---|---|---|
| 00 | 00 = 0 | 01 = 1 |
| 01 | 10 = 2 | 11 = 3 |
| 10 | 00 = 0 | 10 = 2 |
| 11 | 01 = 1 | 11 = 3 |

## Design Decisions
### 4-point to 8-point FFT Expansion
Because sample data is real, can compute a 4-point FFT and then use that to compute an 8-point FFT, rather than computing an 8-point FFT from the start. This was done to reduce utilization, as computing a 4-point FFT requires:
- Fewer butterfly operations (4 instead of 12)
- Less storage (4 complex bins instead of 8)

This requires more latency, as now we need paths for:
- Separating the even/odd parts of the 4-point FFT
- Performing extra twiddle operations

But considering limited space, it was a worthwhile tradeoff.

#### Steps
1. Pack 8 real samples into 4 complex values:
    ```
    y0 = x0 + jx1
    y1 = x2 + jx3
    y2 = x4 + jx5
    y3 = x6 + jx7
    ```
2. Run 4-point FFT to get Y0, ..., Y3
3. Reconstruct 8-point FFT bins/results from the Ys:
    - ``X0 = Re{Y0} + Im{Y0}``
    - ``X4 = Re{Y0} - Im{Y0}``
    - ``X2 = Re{Y2} - jIm{Y2}``
    - For X1 and X3:
        1. Take Y1 and Y3
        2. Calculate their "even" and "odd" parts
        3. Rotate odd part by 8-point FFT twiddle factor W1 -> multiply combinations of the real/imag odd parts by ``sqrt(2)/2 ~= 23/32``
            - Multiplying by ``sqrt(2)/2`` requires more hardware. Approx to    ``23/32`` since ``23x = 16x + 8x - x`` and ``23x/32 = (23x) >>> 5``
        - So:
            ```
            Re{X1} = Re{Even} + twiddle_term_1
            Im{X1} = Im{Even} + twiddle_term_2
            Re{X3} = Re{Even} - twiddle_term_1
            Im{X3} = -Im{Even} + twiddle_term_2
            ```
    
### Only expanding bins X0, ..., X4 of the 8-point FFT and not X5, ..., X7
Because sample data is real, bins X5, ..., X7 are redundant. Real-valued signals have conjugate symmetry for their FFT:
```
X[N-k] = X[k]^*
```
And so
```
X7 = X1*
X6 = X2*
X5 = X3*
```

This allows us to have
- Fewer magnitude calculations/writes
- Fewer computations for the 8-point FFT bins

This reduces the number of reconstruction operations, magnitude calculations, and stored outputs.

### Shared memory between operations
Rather than having separate storage for
- Sample data
- Intermediate 4-point results
- Twiddle/intermediate values for 8-point expansion
- Final magnitudes
We reuse the same ``fft_mem`` since the above data are needed during different steps of the process.

``fft_mem`` during each phase:

**Loading samples**
| Memory | [15:8] real | [7:0] imag |
|---|---|---|
| fft_mem[0] | x0 | x1 |
| fft_mem[1] | x4 | x5 |
| fft_mem[2] | x2 | x3 |
| fft_mem[3] | x6 | x7 |


**4-point FFT results**
| Memory | [15:8] real | [7:0] imag |
|---|---|---|
| fft_mem[0] | Re{Y0} | Im{Y0} |
| fft_mem[1] | Re{Y1} | Im{Y1} |
| fft_mem[2] | Re{Y2} | Im{Y2} |
| fft_mem[3] | Re{Y3} | Im{Y3} |


**Twiddle terms for expansion**
| Memory | [15:8] real | [7:0] imag |
|---|---|---|
| fft_mem[0] | Re{Y0} | Im{Y0} |
| fft_mem[1] | Re{Y1} | twiddle_term_1 |
| fft_mem[2] | Re{Y2} | Im{Y2} |
| fft_mem[3] | Re{Y3} | twiddle_term_2 |


**Magnitudes**
| Memory | [15:8] | [7:0] |
|---|---|---|
| fft_mem[0] | $\lvert X_4\rvert$ | Im{Y0} (stale) |
| fft_mem[1] | $\lvert X_0\rvert$ | $\lvert X_3\rvert$ |
| fft_mem[2] | $\lvert X_2\rvert$ | Im{Y2} (stale) |
| fft_mem[3] | $\lvert X_1\rvert$ | twiddle_term_2 (stale) |
(The irregular layout allows the design to reuse bytes whose previous FFT/intermediate values are no longer needed)

### Write Mux
Handles writes to ``fft_mem``

**Registers**:
- ``mem_wr_en``: whether a write happens
- ``mem_wr_addr``: which of the 4 words
- ``mem_wr_mask``: which byte(s)
- ``mem_wr_data``: data to write

### Having Sample buffer dictate the fft_cycle
Keeping ``fft_cycle`` local to the Sample Buffer avoids distributing separate butterfly/stage control signals throughout the design. This reduces control-signal fanout and simplifies FFT scheduling.

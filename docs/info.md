<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

8-point FFT DSP accelerator for processing accelerometer data. Eight real, signed, 8-bit samples in Q3.5 format are written one at a time via a parallel bus interface.
The eight samples are packed into four complex values and processed using a 4-point FFT. The resulting four complex FFT outputs are then expanded into the five unique frequency bins of the original 8-point FFT.
The magnitude of each frequency bin is then approximated and stored. Once processing is complete, the magnitudes are read back one at a time through the parallel bus interface.

### Specifications
- **Clock Frequency:** 40 MHz
- **Input Data Width:** 8 bits
- **Input Format:** Signed Q3.5 fixed-point
- **Input Range:** -0.5 to 0.46875 (inclusive)
- **Output:** 8-bit approximate magnitudes for FFT bins

### GDS Render
<img src="./imgs/gds_render.png">

### Architecture
<img src="./imgs/system_diagram.png">

### Pinout

| Pin No. | `ui_in` | `uo_out` | `uio` |
|---|---|---|---|
| 0 | `wr_strobe` | `busy` | `data[0]` |
| 1 | `cmd_sel` | `done` | `data[1]` |
| 2 | `rd_strobe` | `overflow` | `data[2]` |
| 3 | - | - | `data[3]` |
| 4 | - | - | `data[4]` |
| 5 | - | - | `data[5]` |
| 6 | - | - | `data[6]` |
| 7 | - | - | `data[7]` |

### Block Descriptions
- **Parallel Bus Interface**
  - Handles communication between the Raspberry Pi and the FFT accelerator
  - Receives input samples and commands from Raspberry Pi
  - Sends system status and calculated magnitudes to Raspberry Pi
  - **Inputs:**
    - `data_in[7:0]`: data from Raspberry Pi
    - `wr_strobe`: write request
    - `cmd_sel`: whether data received is a command or sample
    - `rd_strobe`: read request
    - `magnitudes[7:0]`: magnitude from sample buffer
    - `flag`: signal for processing complete from control FSM
  - **Outputs:**
    - `data_out[7:0]`: data to Raspberry Pi
    - `busy`: system is processing
    - `done`: magnitude results ready
    - `overflow`: invalid write occurred
    - `sample_data[7:0]`: sample sent to sample buffer
    - `wr_addr[2:0]`: address to write sample
    - `wr_en`: enable write for sample
    - `mag_rd_addr[2:0]`: address to read magnitude from
    - `start`: start FFT process

- **Sample Buffer**
  - Stores sample data, 4-point FFT values, 8-point FFT intermediates, and final magnitudes. 
  - Also generates expanded 8-point FFT bins.
  - **Inputs:**
    - `wr_en`: sample write enable
    - `data[7:0]`: input sample
    - `wr_addr[2:0]`: sample address
    - `out_real`, `out_imag`: butterfly results
    - `start_fft`: begins FFT
    - `mag_index[2:0]`: selects FFT bin
    - `mag_store_en`: stores magnitude
    - `magnitude[7:0]`: magnitude result
    - `mag_rd_addr[2:0]`: magnitude read address
  - **Outputs:**
    - `in_1_real`, `in_1_imag`: first butterfly operand
    - `in_2_real`, `in_2_imag`: second butterfly operand
    - `butterfly_phase`, `twiddle_swap`: butterfly add/subtract controls
    - `buff_real`, `buff_imag`: complex bin sent to magnitude block
    - `expand_ready`: reconstruction ready
    - `butterfly_done`: 4-point FFT finished
    - `mag_rd_data[7:0]`: stored magnitude returned to bus interface

- **Butterfly Unit**
  - Performs complex addition/subtraction required for the FFT
  - **Inputs:**
    - `in_1_real`, `in_1_imag`: first complex operand
    - `in_2_real`, `in_2_imag`: second complex operand
    - `butterfly_phase`: controls which butterfly output phase is being generated
    - ``twiddle_swap``: controls whether the real and imaginary parts of the second operand are swapped
  - **Outputs:**
    - `out_real`, `out_imag`: butterfly result

- **Magnitude Block**
  - Calculates an approximate magnitude from the real and imaginary components of each FFT bin
  - **Inputs:**
    - `buff_real`: real component
    - `buff_imag`: imaginary component
    - `clk`: system clock
  - **Outputs:**
    - `magnitude[7:0]`: approximate magnitude

- **Control FSM**
  - Coordinates FFT execution, magnitude calculation, result storage, and general signalling
  - **Inputs:**
    - `start`: begin processing
    - `expand_ready`: reconstruction ready
    - `butterfly_done`: FFT complete
    - `clk`: system clock
    - `rst_n`: reset
  - **Outputs:**
    - `start_fft`: starts FFT
    - `mag_index[2:0]`: selects current FFT bin
    - `mag_store_en`: stores current magnitude
    - `flag`: processing complete

### Overview of Full Process
1. **Load input samples**
    - Raspberry Pi signals that data being sent is sample data
    - Inputs restricted to range [-0.5, 0.46875] to provide headroom for value growth through the 8-point FFT and prevent overflow in the 8-bit datapath.
      - Most negative value Q3.5 can represent is -4 -> 8x = -4 -> x = -0.5
      - Most positive value Q3.5 can represent is 3.96875 -> 8x = 3.96875 -> x = 0.49609375. Largest representable value below this is 0.46875
    - Parallel Bus gives Sample Buffer the sample to write and the number of the sample
    - Sample Buffer stores the 8 real samples as 4 complex values. Let ``xi`` be a real sample, where ``i`` is a number from 0 to 7:
        - ``y0 = x0 + jx1``
        - ``y1 = x2 + jx3``
        - ``y2 = x4 + jx5``
        - ``y3 = x6 + jx7``
    - The 4 complex values are stored in bit-reversed order (e.g., y1 would be stored in bin 2) for the FFT
2. **Signal system to start processing**
    - Raspberry Pi sends `CMD_START` -> Parallel Bus sets ``busy`` and tells Control FSM to start
    - Control FSM pulses ``start_fft`` to Sample Buffer -> Sample Buffer enters `RUN_FFT`
3. **Perform 4-point FFT**
    - In Sample Buffer, select butterfly inputs and send them through `in_1_real`, `in_1_imag`, `in_2_real`, `in_2_imag`
    - In Butterfly Unit: perform complex addition/subtraction and return result as ``out_real`` and ``out_imag``
    - Sample Buffer writes result back into buffer
4. **Expand 4-point FFT to 8-point**
    - Sample Buffer uses the "even" and "odd" components of the 4-point FFT results to determine the 8-point FFT (see https://www.ti.com/lit/an/spra291/spra291.pdf page 56 for more info)
5. **Calculate and store magnitudes**
    - Sample Buffer asserts ``expand_ready`` when reconstructed FFT bins are ready to be selected for magnitude calculation
    - ``mag_index`` selects the complex result to calculate the magnitude of. Only the magnitudes of the first 5 results are calculated because a real-input FFT has conjugate symmetry, therefore the remaining 3 magnitudes are redundant
    - Magnitude Block calculates an approximation of the magnitudes of the results given to it
    -  The five magnitudes are stored in Sample Buffer
6. **Signal that processing is complete**
    - After the final magnitude is calculated, Control FSM asserts ``flag``
    - Parallel bus clears ``busy`` and asserts ``done``
7. **Read results**
    - Raspberry Pi asserts `rd_strobe`
    - Sample buffer sends each of the magnitudes to the Parallel Bus
    - The magnitude appears on `data_out`
8. **Cleanup**
    - Raspberry Pi sends `CMD_CLEAR` -> parallel Bus resets signals


Other implementation notes:
- For the FFT, ``sqrt(2)/2`` is approximated as ``23/32``.
- In Magnitude Block, the magnitude is approximated as ``max(|Re|,|Im|) + (1/4)min(|Re|,|Im|) + (1/8)min(|Re|,|Im|)``


## How to test

### System-Level Tests

To perform system-level tests, run the following commands

```bash
cd test
make
```

#### Sample waveforms for each system-level test

**`test_all_samples_0`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_all_samples_0/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_all_samples_0/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_all_pos_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_all_pos_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_all_pos_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_all_neg_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_all_neg_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_all_neg_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_mixed_pos_neg_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_mixed_pos_neg_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_mixed_pos_neg_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_max_pos_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_max_pos_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_max_pos_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_min_neg_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_min_neg_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_min_neg_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_impulse_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_impulse_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_impulse_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_sinusoid_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_sinusoid_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_sinusoid_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_constant_samples`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_constant_samples/load_samples.png"></td>
<td><img src="./imgs/waveforms/test_constant_samples/fft_and_wb_mag.png"></td>
</tr>
</table>

**`test_back_to_back_fft`**
<table>
<tr>
<td><img src="./imgs/waveforms/test_back_to_back_fft/fft1.png"></td>
<td><img src="./imgs/waveforms/test_back_to_back_fft/fft2.png"></td>
</tr>
</table>

**List of tests**
- ``test_all_samples_0``: verifies an all-zero input produces zero magnitudes
- ``test_all_pos_samples``: verifies FFT with varying positive samples
- ``test_all_neg_samples``: verifies FFT with varying negative samples
- ``test_mixed_pos_neg_samples``: verifies FFT with mixed positive and negative samples
- ``test_max_pos_samples``: all samples set to the maximum positive Q3.5 test value
- ``test_min_neg_samples``: all samples set to the minimum negative Q3.5 test value
- ``test_impulse_samples``: verifies response to an impulse input
- ``test_sinusoid_samples``: verifies response to a sinusoidal input
- ``test_constant_samples``: verifies response from a constant input
- ``test_back_to_back_fft``: runs two FFT operations with a CMD_CLEAR signal between them


### Block-Level Tests

RTL tests for each block can be found under:
```text
./test/block_level_tests
```

#### List of block-level tests
**Parallel Bus Interface**
- `test_reset_state`: verifies reset/default outputs
- `test_fill_sample_buffer`: verifies 8 sequential sample writes
- `test_ninth_write_overflows`: verifies overflow on a 9th sample write
- `test_clear_resets_pointer_and_overflow`: verifies `CMD_CLEAR`
- `test_command_does_not_write_buffer`: commands must not enter sample memory
- `test_unknown_command_is_ignored`: invalid command has no effect
- `test_start_busy_done_cycle`: verifies START -> busy -> done sequence
- `test_start_ignored_while_busy`: prevents restart while active
- `test_sample_write_while_busy_overflows`: blocks writes during processing
- `test_clear_clears_done`: CLEAR removes `done`
- `test_long_strobe_writes_once`: long write strobe creates one write
- `test_minimum_strobe_widths`: verifies short strobes
- `test_data_may_change_when_strobe_drops`: checks input capture timing
- `test_data_out_reads_magnitude`: verifies magnitude readback
- `test_read_pointer_increments_and_wraps`: verifies magnitude read pointer
- `test_long_read_strobe_increments_once`: long read pulse counts once
- `test_fast_read_strobes`: verifies rapid read requests
- `test_clear_resets_read_pointer`: CLEAR resets magnitude address
- `test_reset_mid_operation`: verifies reset during activity

**Control FSM**
- `test_reset_state`: verifies reset to IDLE
- `test_idle_stays_idle`: verifies no activity without START
- `test_full_run`: verifies complete processing sequence
- `test_mag_sweep`: verifies one write for each of 5 bins
- `test_start_ignored_while_busy`: ignores extra START pulses
- `test_back_to_back_runs`: verifies repeated operations
- `test_flag_and_strobes`: checks single-cycle control pulses
- `test_reset_mid_run`: aborts processing and returns to IDLE

**Butterfly Unit**
- `test_add_add`: test real add, imaginary add
- `test_sub_sub`: test real subtract, imaginary subtract
- `test_add_sub`: test real add, imaginary subtract with swapped second operand
- `test_sub_add`: test real subtract, imaginary add with swapped second operand

**Magnitude Block**
- `test_mag_inputs_zero`: test zero input
- `test_mag_first_input_neg`: test negative real input
- `test_mag_second_input_neg`: test negative imaginary input
- `test_mag_both_input_neg`: test both components negative
- `test_non_perfect_square`: test general complex value
- `test_max_mag`: test extreme input magnitude case

**Sample Buffer**
- `test_reset`: verifies reset state
- `test_load_samples_positive`: verifies positive sample packing and bit-reversed placement
- `test_load_samples_negative_and_positive`: verifies signed sample storage
- `test_start_fft`: verifies transition into FFT processing
- `test_fft_writeback`: verifies butterfly results are written to correct locations
- `test_butterfly_done`: verifies end-of-FFT indication
- `test_magnitude_storage`: verifies storing and reading the 5 magnitudes
- `test_two_consecutive_workflows`: verifies two complete operations
- `test_rst_while_fft_running`: verifies reset during FFT execution 


## External hardware

N/A

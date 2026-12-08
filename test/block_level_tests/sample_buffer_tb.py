from __future__ import annotations

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, FallingEdge, Timer

samples = [1, 2, 3, 4, 5, 6, 7, 8]
samples_neg = [-128, -64, -1, 0, 1, 32, 64, 127]

WRITE_ADDR = {
    2: 0,
    3: 1,
    6: 2,
    7: 3,
    10: 0,
    11: 2,
    14: 1,
    15: 3,
}

def signed_conv(x):
    x &= 0xFF
    return x - 256 if x & 0x80 else x


async def init_input_wires(dut):
    dut.wr_en.value = 0
    dut.wr_addr.value = 0
    dut.data.value = 0

    dut.start_fft.value = 0

    dut.mag_index.value = 0
    dut.mag_store_en.value = 0
    dut.magnitude.value = 0
    dut.mag_rd_addr.value = 0

    dut.out_real.value = 0
    dut.out_imag.value = 0


async def reset(dut):
    # Keep the reset signal low for 3 clock cycles.
    dut.rst_n.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


async def load_8_samples(samples, dut):
    await FallingEdge(dut.clk)
    
    for i in range(0, 8):
        await FallingEdge(dut.clk)
        dut.wr_en.value = 1
        dut.wr_addr.value = i
        dut.data.value = samples[i]

    await FallingEdge(dut.clk)
    dut.wr_en.value = 0


async def start_fft(dut):
    # Signal start fft
    await FallingEdge(dut.clk)
    dut.start_fft.value = 1
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")
    dut.start_fft.value = 0


def butterfly_model(a, b, sub):
    result =  a - b if sub else a + b
    return result


async def drive_butterfly(dut):
    a_r = dut.in_1_real.value.signed_integer
    a_i = dut.in_1_imag.value.signed_integer
    b_r = dut.in_2_real.value.signed_integer
    b_i = dut.in_2_imag.value.signed_integer

    butterfly_phase = int(dut.butterfly_phase.value)
    twiddle_swap = int(dut.twiddle_swap.value)

    sub_r = int(not butterfly_phase)
    sub_i = sub_r ^ twiddle_swap

    if twiddle_swap:
        b_r, b_i = b_i, b_r

    dut.out_real.value = butterfly_model(a_r, b_r, sub_r)
    dut.out_imag.value = butterfly_model(a_i, b_i, sub_i)


async def run_fft(dut):
    count = 0
    while not int(dut.expand_ready.value):
        await FallingEdge(dut.clk)
        await drive_butterfly(dut)
        count += 1
        assert count < 40, "Packed FFT did not reach EXPAND_X" # timeout

    await Timer(1, unit="ns")


@cocotb.test
async def test_reset(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    await init_input_wires(dut)
    # Reset registers
    await reset(dut)
    
    assert dut.expand_ready.value == 0
    assert dut.butterfly_done.value == 0

@cocotb.test
async def test_load_samples_positive(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    await init_input_wires(dut)
    # Reset registers
    await reset(dut)

    # Load 8 samples into sample buffer
    # Confirm all 8 samples are loaded into samples_real at their reverse-bit indices 
    # (Required for the FFT algorithm)
    await load_8_samples(samples, dut)

    # Check if samples are loaded in bit-reversed order, and each loaded in right real/imag position in buffer
    assert dut.s0_real.value.signed_integer == samples[0]
    assert dut.s0_imag.value.signed_integer == samples[1]
    assert dut.s1_real.value.signed_integer == samples[4]
    assert dut.s1_imag.value.signed_integer == samples[5]
    assert dut.s2_real.value.signed_integer == samples[2]
    assert dut.s2_imag.value.signed_integer == samples[3]
    assert dut.s3_real.value.signed_integer == samples[6]
    assert dut.s3_imag.value.signed_integer == samples[7]


@cocotb.test
async def test_load_samples_negative_and_positive(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    await init_input_wires(dut)
    # Reset registers
    await reset(dut)

    # Load 8 samples into sample buffer
    await load_8_samples(samples_neg, dut)

    # Confirm negative values are loaded as signed
    assert dut.s0_real.value.signed_integer == samples_neg[0]
    assert dut.s0_imag.value.signed_integer == samples_neg[1]
    assert dut.s1_real.value.signed_integer == samples_neg[4]
    assert dut.s1_imag.value.signed_integer == samples_neg[5]
    assert dut.s2_real.value.signed_integer == samples_neg[2]
    assert dut.s2_imag.value.signed_integer == samples_neg[3]
    assert dut.s3_real.value.signed_integer == samples_neg[6]
    assert dut.s3_imag.value.signed_integer == samples_neg[7]

    return


@cocotb.test
async def test_start_fft(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    await init_input_wires(dut)
    # Reset registers
    await reset(dut)

    # Load 8 samples into sample buffer
    await load_8_samples(samples, dut)

    await start_fft(dut)

    # Check if state = RUN_FFT (0)
    assert int(dut.state.value) == 0


@cocotb.test
async def test_fft_writeback(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    await init_input_wires(dut)
    # Reset registers
    await reset(dut)

    # Load 8 samples into sample buffer
    await load_8_samples(samples, dut)

    await start_fft(dut)

    # Check if sample buffer writeback to proper addresses/writesback proper values from butterfly
    for i in range(16):
        await FallingEdge(dut.clk)

        a_r = dut.in_1_real.value.signed_integer
        a_i = dut.in_1_imag.value.signed_integer
        b_r = dut.in_2_real.value.signed_integer
        b_i = dut.in_2_imag.value.signed_integer

        butterfly_phase = int(dut.butterfly_phase.value)
        twiddle_swap = int(dut.twiddle_swap.value)

        sub_r = int(not butterfly_phase)
        sub_i = sub_r ^ twiddle_swap

        if twiddle_swap:
            b_r, b_i = b_i, b_r

        expected_r = butterfly_model(a_r, b_r, sub_r)
        expected_i = butterfly_model(a_i, b_i, sub_i)

        dut.out_real.value = expected_r
        dut.out_imag.value = expected_i

        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")

        # Check if values written to corrent location
        # Check on the cycle where it should be written
        write_addr = WRITE_ADDR.get(i)
        if write_addr is not None:
            word = int(dut.fft_mem[write_addr].value) & 0xFFFF
            real_part = signed_conv((word >> 8) & 0xFF)
            imag_part = signed_conv(word & 0xFF)
            assert real_part == expected_r
            assert imag_part == expected_i

    for _ in range(3):
        await RisingEdge(dut.clk)
    await Timer(1, unit="ns")

    assert dut.expand_ready.value == 1


@cocotb.test()
async def test_butterfly_done(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    await init_input_wires(dut)
    await reset(dut)
    await load_8_samples(samples, dut)
    await start_fft(dut)

    found_done = False
    for _ in range(30):
        await FallingEdge(dut.clk)
        await drive_butterfly(dut)
        if int(dut.butterfly_done.value):
            found_done = True
            break

    assert found_done


@cocotb.test()
async def test_magnitude_storage(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await init_input_wires(dut)
    await reset(dut)

    test_mags = [10, 20, 30, 40, 50]

    for i, value in enumerate(test_mags):
        dut.mag_index.value = i
        dut.magnitude.value = value
        dut.mag_store_en.value = 1

        await RisingEdge(dut.clk)

        dut.mag_store_en.value = 0

    expected_mags = [10, 20, 30, 40, 50, 40, 30, 20]

    for i, expected in enumerate(expected_mags):
        dut.mag_rd_addr.value = i
        await Timer(1, unit="ns")

        assert int(dut.mag_rd_data.value) == expected


@cocotb.test
async def test_two_consecutive_workflows(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    await init_input_wires(dut)
    # Reset registers
    await reset(dut)

    # Load 8 samples into sample buffer
    await load_8_samples(samples, dut)

    await start_fft(dut)

    await run_fft(dut)

    for i in range(0, 8):
        dut.mag_index.value = i
        await Timer(2, units="ns")
        await RisingEdge(dut.clk)

    # Load 8 samples into sample buffer
    await load_8_samples(samples, dut)

    assert dut.s0_real.value == samples[0]
    assert dut.s0_imag.value == samples[1]
    assert dut.s1_real.value == samples[4]
    assert dut.s1_imag.value == samples[5]
    assert dut.s2_real.value == samples[2]
    assert dut.s2_imag.value == samples[3]
    assert dut.s3_real.value == samples[6]
    assert dut.s3_imag.value == samples[7]

    await start_fft(dut)
    assert dut.state.value == 0

    await run_fft(dut)
    await Timer(2, units="ns")
    assert dut.expand_ready.value == 1

    for i in range(0, 5):
        dut.mag_index.value = i
        await Timer(2, units="ns")
        await RisingEdge(dut.clk)

    return


@cocotb.test
async def test_rst_while_fft_running(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    await init_input_wires(dut)
    # Reset registers
    await reset(dut)

    # Load 8 samples into sample buffer
    await load_8_samples(samples, dut)

    await start_fft(dut)

    # Simulate butterfly module behaviour
    await FallingEdge(dut.clk)
    await drive_butterfly(dut)
    await RisingEdge(dut.clk)
    await Timer(5, units="ns")

    await reset(dut)

    # Confirm FFT state is reset
    assert dut.state.value == 5
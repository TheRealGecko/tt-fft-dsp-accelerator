from __future__ import annotations

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge


def init_input_wires(dut):
    dut.in_1_real.value = 0
    dut.in_1_imag.value = 0
    dut.in_2_real.value = 0
    dut.in_2_imag.value = 0
    dut.butterfly_phase.value = 0
    dut.twiddle_swap.value = 0


def calculate_butterfly(a, b, sub):
    return a - b if sub else a + b


async def check_butterfly(dut, in_vals, butterfly_phase, twiddle_swap):
    operand_2_real = in_vals[3] if twiddle_swap else in_vals[2]
    operand_2_imag = in_vals[2] if twiddle_swap else in_vals[3]

    sub_r = int(not butterfly_phase)
    sub_i = sub_r ^ twiddle_swap

    expected_real = calculate_butterfly(in_vals[0], operand_2_real, sub_r)
    expected_imag = calculate_butterfly(in_vals[1], operand_2_imag, sub_i)

    dut.in_1_real.value = in_vals[0]
    dut.in_1_imag.value = in_vals[1]
    dut.in_2_real.value = in_vals[2]
    dut.in_2_imag.value = in_vals[3]

    dut.butterfly_phase.value = butterfly_phase
    dut.twiddle_swap.value = twiddle_swap

    await RisingEdge(dut.clk)
    await Timer(2, units="ns")

    assert dut.out_real.value.signed_integer == expected_real
    assert dut.out_imag.value.signed_integer == expected_imag


@cocotb.test()
async def test_add_add(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    init_input_wires(dut)
    await check_butterfly(dut, [8, 4, 4, 2], 1, 0)


@cocotb.test()
async def test_sub_sub(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    init_input_wires(dut)
    await check_butterfly(dut, [8, 4, 4, 2], 0, 0)


@cocotb.test()
async def test_add_sub(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    init_input_wires(dut)
    await check_butterfly(dut, [8, 4, 4, 2], 1, 1)


@cocotb.test()
async def test_sub_add(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    init_input_wires(dut)
    await check_butterfly(dut, [8, 4, 4, 2], 0, 1)
from __future__ import annotations

import cocotb
from cocotb.triggers import Timer


def init_input_wires(dut):
    dut.in_1_real.value = 0
    dut.in_1_imag.value = 0
    dut.in_2_real.value = 0
    dut.in_2_imag.value = 0
    dut.sub_r.value = 0
    dut.sub_i.value = 0


def calculate_butterfly(a, b, sub):
    return a - b if sub else a + b


async def check_butterfly(dut, in_vals, sub_r, sub_i):
    expected_real = calculate_butterfly(in_vals[0], in_vals[2], sub_r)
    expected_imag = calculate_butterfly(in_vals[1], in_vals[3], sub_i)

    dut.in_1_real.value = in_vals[0]
    dut.in_1_imag.value = in_vals[1]
    dut.in_2_real.value = in_vals[2]
    dut.in_2_imag.value = in_vals[3]

    dut.sub_r.value = sub_r
    dut.sub_i.value = sub_i

    await Timer(2, units="ns")

    assert dut.out_real.value.signed_integer == expected_real
    assert dut.out_imag.value.signed_integer == expected_imag


@cocotb.test
async def test_add_add(dut):
    await check_butterfly(dut, [8, 4, 4, 2], 0, 0)


@cocotb.test
async def test_sub_sub(dut):
    await check_butterfly(dut, [8, 4, 4, 2], 1, 1)


@cocotb.test
async def test_add_sub(dut):
    await check_butterfly(dut, [8, 4, 4, 2], 0, 1)


@cocotb.test
async def test_sub_add(dut):
    await check_butterfly(dut, [8, 4, 4, 2], 1, 0)
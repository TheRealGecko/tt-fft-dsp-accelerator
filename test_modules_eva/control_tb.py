import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, Timer

N_BINS = 5


# --------------------------------------------------------------------------- #
# Helpers
# --------------------------------------------------------------------------- #

async def init(dut):
    """Start clock, apply reset, release it, and leave the DUT in IDLE."""
    cocotb.start_soon(Clock(dut.clk, 10, "ns").start())
    dut.start.value = 0
    dut.butterfly_done.value = 0
    dut.expand_ready.value = 0
    dut.rst_n.value = 0
    for _ in range(3):
        await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await FallingEdge(dut.clk)


def sample(dut):
    return {
        "flag": int(dut.flag.value),
        "start_fft": int(dut.start_fft.value),
        "mag_index": int(dut.mag_index.value),
        "result_wr_en": int(dut.result_wr_en.value),
        "state": int(dut.state.value),
    }


async def check_idle(dut, cycles=3, msg="", settle=0):
    """All strobes low and counters zero for a few cycles."""
    dut.start.value = 0
    dut.butterfly_done.value = 0
    dut.expand_ready.value = 0

    for n in range(cycles):
        await FallingEdge(dut.clk)
        await Timer(1, "ns")
        s = sample(dut)

        assert s["flag"] == 0, f"{msg}flag high in IDLE: {s}"
        assert s["start_fft"] == 0, f"{msg}start_fft high in IDLE: {s}"
        assert s["result_wr_en"] == 0, f"{msg}result_wr_en high in IDLE: {s}"
        assert s["state"] == 0, f"{msg}state not IDLE: {s}"

        allowed = (0, 4) if n < settle else (0,)
        assert s["mag_index"] in allowed, \
            f"{msg}mag_index {s['mag_index']} not in {allowed} in IDLE: {s}"


async def run_transaction(dut, spurious_start=()):
    """
    Pulse `start` once and run one full transaction.
    """

    max_cycles = 100

    await FallingEdge(dut.clk)
    dut.start.value = 1
    await FallingEdge(dut.clk)
    dut.start.value = 0

    trace = []

    for i in range(max_cycles):
        if i > 0:
            await FallingEdge(dut.clk)

        dut.start.value = 1 if i in spurious_start else 0

        # Signal FFT completion when control is waiting for it
        if int(dut.state.value) == 2:
            dut.butterfly_done.value = 1
        else:
            dut.butterfly_done.value = 0

        # Signal expansion completion when control is waiting for it
        if int(dut.state.value) == 3:
            dut.expand_ready.value = 1
        else:
            dut.expand_ready.value = 0

        await Timer(1, "ns")

        s = sample(dut)
        trace.append(s)

        if s["flag"]:
            break
    else:
        raise AssertionError(f"flag never asserted within {max_cycles} cycles")

    dut.start.value = 0
    dut.butterfly_done.value = 0
    dut.expand_ready.value = 0

    return trace


def check_trace(trace):
    """Check a full transaction."""

    mag_cycles = [t for t in trace if t["result_wr_en"] == 1]

    assert len(mag_cycles) == N_BINS, \
        f"expected {N_BINS} magnitude writes, got {len(mag_cycles)}"

    assert [t["mag_index"] for t in mag_cycles] == list(range(N_BINS)), \
        f"magnitude sweep indices {[t['mag_index'] for t in mag_cycles]}"

    assert sum(t["start_fft"] for t in trace) == 1
    assert sum(t["flag"] for t in trace) == 1

    assert trace[-1]["flag"] == 1


# --------------------------------------------------------------------------- #
# Tests
# --------------------------------------------------------------------------- #

@cocotb.test()
async def test_reset_state(dut):
    """After reset the FSM sits in IDLE with everything quiet."""
    await init(dut)
    await check_idle(dut, cycles=5, msg="after reset: ")


@cocotb.test()
async def test_idle_stays_idle(dut):
    """No start pulse -> nothing happens."""
    await init(dut)

    for _ in range(10):
        await FallingEdge(dut.clk)
        await Timer(1, "ns")

        s = sample(dut)

        assert s["result_wr_en"] == 0, f"wr_en in IDLE: {s}"
        assert s["start_fft"] == 0 and s["flag"] == 0


@cocotb.test()
async def test_full_run(dut):
    """Run one complete FFT and magnitude sweep."""
    await init(dut)

    trace = await run_transaction(dut)

    check_trace(trace)

    await check_idle(dut, msg="after run: ", settle=1)


@cocotb.test()
async def test_mag_sweep(dut):
    """Magnitude sweep writes exactly once for each of the 5 bins."""
    await init(dut)

    trace = await run_transaction(dut)

    check_trace(trace)

    mag_cycles = [t for t in trace if t["result_wr_en"] == 1]

    assert len(mag_cycles) == N_BINS, \
        f"expected 5 magnitude writes, got {len(mag_cycles)}"

    assert [t["mag_index"] for t in mag_cycles] == list(range(N_BINS)), \
        f"magnitude sweep indices {[t['mag_index'] for t in mag_cycles]}"


@cocotb.test()
async def test_start_ignored_while_busy(dut):
    """Extra start pulses while busy must not restart."""
    await init(dut)

    trace = await run_transaction(
        dut,
        spurious_start={0, 1, 5, 12, 15, 20}
    )

    check_trace(trace)

    await check_idle(dut, settle=1)


@cocotb.test()
async def test_back_to_back_runs(dut):
    """Several consecutive runs behave identically."""
    await init(dut)

    for _ in range(4):
        trace = await run_transaction(dut)

        check_trace(trace)

        await FallingEdge(dut.clk)


@cocotb.test()
async def test_flag_and_strobes(dut):
    """flag / start_fft are single-cycle pulses."""
    await init(dut)

    trace = await run_transaction(dut)

    assert sum(t["flag"] for t in trace) == 1
    assert sum(t["start_fft"] for t in trace) == 1
    assert sum(t["result_wr_en"] for t in trace) == N_BINS

    assert trace[-1]["flag"] == 1

    await FallingEdge(dut.clk)
    await Timer(1, "ns")

    assert int(dut.flag.value) == 0, \
        "flag stayed high for more than one cycle"


@cocotb.test()
async def test_reset_mid_run(dut):
    """Asynchronous reset aborts the run and returns to IDLE."""
    await init(dut)

    await FallingEdge(dut.clk)
    dut.start.value = 1

    await FallingEdge(dut.clk)
    dut.start.value = 0

    for _ in range(3):
        await FallingEdge(dut.clk)

    dut.rst_n.value = 0
    await FallingEdge(dut.clk)
    await Timer(1, "ns")

    s = sample(dut)

    assert s["state"] == 0, f"state not IDLE after reset: {s}"
    assert s["mag_index"] == 0, f"mag_index not cleared: {s}"
    assert s["flag"] == 0
    assert s["start_fft"] == 0
    assert s["result_wr_en"] == 0

    await FallingEdge(dut.clk)

    dut.rst_n.value = 1

    await check_idle(dut, msg="after mid-run reset: ")

    trace = await run_transaction(dut)

    check_trace(trace)
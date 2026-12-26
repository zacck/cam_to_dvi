import os
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.runner import get_runner
from cocotb.triggers import ClockCycles, FallingEdge, Timer
test_file = Path(__file__).stem

CLK_NS = 5
PCLK_PS = 20_013 # intentionally not make a clean divisible by CLK so sampling point drifts
WIDTH = 32
ROWS = 6

def pixel(row, x):
    """Every pixel is different so makes issues pop"""
    return(((row * 37 + x) & 0xFF) << 8) | ((x * 7 + row + 3) & 0xFF)

def expected_frame():
    """ what should be reported as a frame:  (v_count, h_count, data)"""
    return [(r, x + 1, pixel(r, x)) for r in range(ROWS) for x in range(WIDTH) ]

class Camera:
    """data changes after PCLK falls and will be read on the next rise"""
    def __init__(self, dut, high_ns=10.0, delay_ns=1.0):
        self.dut = dut
        self.high = round(high_ns * 1000)
        self.delay = round(delay_ns * 1000)
        assert self.delay < PCLK_PS - self.high, "Data should settle before PCLK rises"

    async def cycle(self, hs, vs, data=0, glitch=None): # Glitch between/ edge pulls HSYNC low briefly
        """ A PCLK period """
        d = self.dut
        low = PCLK_PS - self.high
        d.camera_pclk.value = 0
        if self.delay:
            await Timer(self.delay, "ps")
        d.camera_h_sync.value = hs
        d.camera_v_sync.value = vs
        d.camera_data.value = data 
        if glitch == "edge":
            await Timer(low - self.delay - 3000, "ps")
            d.camera_h_sync.value = 0
            await Timer(3000, "ps")
        else:
            await Timer(low - self.delay, "ps")
        d.camera_pclk.value = 1
        if glitch == "edge":
            await Timer(6000, "ps")
            d.camera_h_sync.value = hs
            await Timer(self.high - 6000, "ps")
        elif glitch == "between":
            await Timer(self.high - 6000, "ps")
            d.camera_h_sync.value = 0
            await Timer(5500, "ps")
            d.camera_h_sync.value = hs 
            await Timer(500, "ps")
        else:
            await Timer(self.high, "ps")

    async def blank(self, cycles, vs=1):
        for _ in range(cycles):
            await self.cycle(0, vs)

    async def row(self, row, drop_byte=None, glitches=None):
        glitches = glitches or {}
        for i in range(WIDTH * 2):
            if i == drop_byte:
                continue
            p = pixel(row, i // 2)
            byte = p & 0xFF if i % 2 else p >> 8
            await self.cycle(1, 1, byte, glitches.get(i))

    async def frame(self, drop=None, glitches=None):
        """ drop=(row, byte); glitches={row: {byte: kind}}"""
        await self.blank(10, vs=0)
        await self.blank(10)
        for r in range(ROWS):
            await self.row(r,
                           drop_byte=drop[1] if drop and drop[0] == r else None,
                           glitches=(glitches or {}).get(r))
            await self.blank(12)


class Monitor:
    """ Records evceryt pixel the dut reports as valid"""

    def __init__(self, dut):
        self.dut = dut 
        self.pixels = []
        cocotb.start_soon(self._run())


    async def _run(self):
        d = self.dut
        while True:
            await FallingEdge(d.clk)
            if d.pixel_valid.value  == 1:
                self.pixels.append((int(d.pixel_v_count.value), 
                                    int(d.pixel_h_count.value), 
                                    int(d.pixel_data.value)))

    def take(self):
        got, self.pixels = self.pixels, []
        return got



async def start(dut, **timing):
    cocotb.start_soon(Clock(dut.clk, CLK_NS, units="ns").start())
    for sig in (dut.camera_pclk, dut.camera_h_sync, dut.camera_v_sync, dut.camera_data):
        sig.value = 0
    dut.rst.value = 1 
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0 
    return Camera(dut, **timing), Monitor(dut)

def check(got, want, what):
    """Compare pixel lists, and describe the first difference."""
    for i, (g, w) in enumerate(zip(got, want)):
        assert g == w, (f"{what}: pixel {i}: got v={g[0]} h={g[1]} data={g[2]:04x}, "
                        f"want v={w[0]} h={w[1]} data={w[2]:04x}")
    assert len(got) == len(want), f"{what}: got {len(got)} pixels, want {len(want)}"


async def timing_case(dut, high_ns, delay_ns):
    cam, mon = await start(dut, high_ns=high_ns, delay_ns=delay_ns)
    for f in range(3):
        await cam.frame()
        check(mon.take(), expected_frame(), f"high={high_ns} delay={delay_ns} frame {f}")


@cocotb.test()
async def timing_nominal(dut):
    await timing_case(dut, 10, 1)

@cocotb.test()
async def timing_short_high(dut):
    """ Data anbd Hsync change only 7ns after PCLK edge"""
    await timing_case(dut, 7, 0)

@cocotb.test()
async def timing_late_data(dut):
    """Data dn hsync settle only about 2ns before PCLK rising edge"""
    await timing_case(dut, 10, 8)


"""Realign after a lost byte"""
@cocotb.test()
async def dropped_byte_only_hurts_its_own_row(dut):
    cam, mon = await start(dut)
    bad = 2
    await cam.frame(drop=(bad, 21))
    got = mon.take()
    check([p for p in got if p[0] != bad], 
          [p for p in expected_frame() if p[0] != bad], "rows around the bad one")
    await cam.frame()
    check(mon.take(), expected_frame(), "next frame")

""" Count rows only once """
@cocotb.test()
async def hsync_glitch_between_edges(dut):
    cam, mon = await start(dut)
    for f in range(2):
        await cam.frame(glitches={1: {20: "between"}, 3: {9: "between", 40: "between"}})
        check(mon.take(), expected_frame(), f"frame {f}")

@cocotb.test()
async def hsync_glitch_on_edge(dut):
    cam, mon = await start(dut)
    for f in range(2):
        await cam.frame(glitches={1: {20: "edge"}, 4: {33: "edge"}})
        check(mon.take(), expected_frame(), f"frame {f}")


@cocotb.test()
async def row_count_holds_then_resets(dut):
    "v_count increments onec per row and holds during blanking, resets on vsync"""
    cam, _ = await start(dut)
    await cam.blank(10, vs=0)
    await cam.blank(10)
    for r in range(ROWS):
        await cam.row(r)
        for wait in (6, 100):
            await cam.blank(wait)
            got = int(dut.pixel_v_count.value)
            assert got == r + 1, f"after row {r} and blanking: v_count={got}, want {r + 1}"
    await cam.blank(10, vs=0)
    assert int(dut.pixel_v_count.value) == 0, "v_count did not reset on VSYNC"









def runner():
    proj = Path(__file__).resolve().parent.parent
    sim = get_runner(os.getenv("SIM", "verilator"))
    sim.build(sources=[proj / "hdl" / "pixel_reconstruct.sv"],
              hdl_toplevel="pixel_reconstruct", always=True,
              build_args=["-Wall"], timescale=("1ns", "1ps"), waves=True)
    sim.test(hdl_toplevel="pixel_reconstruct", test_module=test_file, waves=True)


if __name__ == "__main__":
    runner()

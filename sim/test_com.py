import cocotb 
import os
import random 
import sys 
import logging
from pathlib import Path
from cocotb.clock import Clock
from cocotb.triggers import Timer, ClockCycles, RisingEdge, FallingEdge 
from cocotb.utils import get_sim_time as gst 
from cocotb.runner import get_runner
# get the name of current file for the runner
test_file = os.path.basename(__file__).replace(".py","")

async def drive_and_wait(dut, x, y):
    dut.pixel_x.value = x
    dut.pixel_y.value = y
    await FallingEdge(dut.clk)

async def check_drive_results(dut, expected_x, expected_y):
    dut.pixel_valid.value = 0
    await FallingEdge(dut.clk)
    dut.calculate.value = 1
    await FallingEdge(dut.clk)
    await FallingEdge(dut.clk)
    assert dut.state.value == 2, "Expected the state to be Averaging(3)"
    assert dut.x_com_total.value == 0, "x_com_total should be cleared after calculate"
    assert dut.y_com_total.value == 0, "y_com_total should be cleared after calculate"
    assert dut.m_total.value == 0, "m_total should be cleared after calculate"
    dut.calculate.value = 0
    await RisingEdge(dut.divide_done)
    await FallingEdge(dut.divide_done)
    assert dut.state.value == 3, "Expected the state to be done(3)"
    assert dut.com_x.value == expected_x, f"Expected the com x to be {expected_x}"
    assert dut.com_y.value == expected_y, f"Expecterd the com y to be {expected_y}"


@cocotb.test()
async def test_com(dut):
    """ Test the COM module """
    dut._log.info("Starting COM...")
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    dut._log.info("Holding  Reset")
    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    assert dut.local_valid.value == 0, "Expected com_valid to be 0#"
    assert dut.m_total.value == 0, "Expected m_total to be 0"
    assert dut.x_com_total.value == 0, "Expected x_com_total to be 1"
    assert dut.y_com_total.value == 0, "Expected y_com_total to be 0"
    dut._log.info("Letting of  RESET")
    dut.rst.value = 0
    num_cycles = 3 
    await ClockCycles(dut.clk, 1)
    await FallingEdge(dut.clk)
    assert dut.state.value == 1,"Expected state to be TALLYING(1)"
    dut.pixel_valid.value = 1 
    await ClockCycles(dut.clk, num_cycles)
    await FallingEdge(dut.clk)
    assert dut.m_total.value == num_cycles, f"Expected m_total to be {num_cycles}"
    dut.rst.value = 1
    await ClockCycles(dut.clk, 1)
    await FallingEdge(dut.clk)

@cocotb.test()
async def test_x_average(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    dut.rst.value = 0
    dut.pixel_valid.value = 1 
    for x in range(700):
        await drive_and_wait(dut, x, 0)
    await check_drive_results(dut,349, 0)

@cocotb.test()
async def test_y_average(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    dut.rst.value = 0
    dut.pixel_valid.value = 1 
    for y in range(700):
        await drive_and_wait(dut, 0, 10)
    await check_drive_results(dut,0, 10)

@cocotb.test()
async def test_x_and_y_average(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    dut.rst.value = 0
    dut.pixel_valid.value = 1 
    for y in range(700):
        await drive_and_wait(dut, y, y)
    await check_drive_results(dut, 350, 350)


    
    
def com_runner():
    """ Simulate the counter using the python runner """
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "verilator")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "center_of_mass.sv"]
    sources += [ proj_path / "hdl" / "divider.sv"]
    hdl_toplevel = "center_of_mass"
    build_test_args = ["-Wall"]
    parameters = {}
    sys.path.append(str(proj_path / "sim"))
    runner = get_runner(sim)
    runner.build(
            sources = sources, 
            hdl_toplevel = hdl_toplevel, 
            always=True,
            build_args=build_test_args, 
            parameters=parameters, 
            timescale=('1ns','1ps'),
            waves=True
    )
    run_test_args =  []
    runner.test(
            hdl_toplevel=hdl_toplevel,
            test_module=test_file,
            test_args=run_test_args,
            waves=True
    )

if __name__ == "__main__":
    com_runner()


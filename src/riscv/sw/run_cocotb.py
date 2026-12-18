#------------------------------------------------------------------------------
# Module      : run_cocotb
# Description : Load one prog.hex into the memory models, boot core_top, wait
#               for the TEST_STATUS store. Writes next to the hex:
#               result.txt, pc_trace.txt, dmem_log.txt.
# Author      : Viet Nguyen To Quoc
# Date        : 2026-12-18
#------------------------------------------------------------------------------

import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tb" / "exploratory"))

import cocotb  # noqa: E402
from cocotb.triggers import FallingEdge, Timer  # noqa: E402

from xp_core_harness import Core, TEST_STATUS  # noqa: E402
from xp_obi_memory import SAMPLE_NS  # noqa: E402
from xp_sw import load_image  # noqa: E402


async def trace_pc(dut, pcs):
    # (edge, pc) of each instruction entering EX
    edge, last = 0, None
    while True:
        await FallingEdge(dut.clk)
        await Timer(SAMPLE_NS, unit="ns")
        edge += 1
        pc = int(dut.id_ex_reg_pc.value) if int(dut.id_ex_reg_valid.value) else None
        if pc is not None and pc != last:
            pcs.append((edge, pc))
        last = pc


@cocotb.test()
async def run_hex(dut):
    hexf = Path(os.environ["SW_HEX"])
    code, data = load_image(hexf)

    core = Core(dut, [], data=data, total_limit=int(os.environ["SW_LIMIT"]), keep_trace=False)
    core.imem.words.update(code)
    pcs = []
    await core.boot()
    tracer = cocotb.start_soon(trace_pc(dut, pcs))
    status = await core.run()
    tracer.cancel()

    # a bus or pipeline rule violation overrides the program's own pass
    broken = core.mon.violations
    verdict = "monitor violation" if status == "pass" and broken else status

    out = hexf.parent
    (out / "result.txt").write_text(
        f"status      : {verdict}\n"
        f"cycles      : {core.edge}\n"
        f"TEST_STATUS : {core.word(TEST_STATUS):#010x}\n"
        + "".join(f"violation   : {v}\n" for v in broken[:5]))
    (out / "pc_trace.txt").write_text(
        "# edge  pc (instruction in EX)\n" + "".join(f"{e:7d}  {pc:08x}\n" for e, pc in pcs))
    (out / "dmem_log.txt").write_text(
        "# edge  R/W  addr      be  data (R: value read, W: value written)\n"
        + "".join(f"{a['edge']:7d}  {'W' if a['we'] else 'R'}    {a['addr']:08x}  {a['be']:x}   "
                  f"{a['wdata'] if a['we'] else a['rdata']:08x}\n" for a in core.dmem.log))

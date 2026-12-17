#------------------------------------------------------------------------------
# Module      : core_ci_cocotb
# Description : core_top CI path with an asm program and a fake accelerator on
#               the dil port: decode, IMM-D1, operand forwarding, load-use around
#               a CI, flush of a CI behind a taken branch, mem_wait stall and
#               write-back of dil_status (extension section 9, CI-A2). BASE runs
#               the same program as CUSTOM-1 no-ops.
# Author      : Claude Code (Anthropic)
# Date        : 2026-12-16
#------------------------------------------------------------------------------

import os

from xp_core_harness import Core, finish
from xp_helpers import check, xp_test
from xp_rv32i import add, addi, beq, ci, lui, lw, sw

PROFILE = int(os.environ.get("XP_PROFILE", "0"))
D0 = 0x0001_0000
X1, A0, A1, A2, A3, T0, T1 = 1, 10, 11, 12, 13, 5, 6

PROGRAM = [
    lui(X1, 0x10),
    addi(A0, 0, 7),             # sentinel A
    addi(A2, 0, 7),             # sentinel B
    addi(A3, 0, 7),             # sentinel C
    addi(T0, 0, 0x123),         # rs1 of A
    lw(T1, 16, X1),             # rs2 of A = 0x456, load-use into A
    ci(A0, T0, T1, 0x2D, 3),    # A: imm must stay 0 (funct7 and rs2 nonzero)
    ci(A2, A0, T1, 0x01, 6),    # B: rs1 = result of A (load-use between two CIs)
    add(A1, A2, 0),             # load-use after a CI
    beq(0, 0, 8),               # taken: skips C
    ci(A3, T0, T1, 0x02, 0),    # C: flushed, never sent
    sw(A0, 0, X1),
    sw(A1, 4, X1),
    sw(A2, 8, X1),
    sw(A3, 12, X1),
] + finish(1)
DATA = {D0 + 16: 0x456}
# (group, op, src, dst) per transfer, from the program and the scripted status
TRANSFERS = [(0x2D, 3, 0x123, 0x456), (0x01, 6, 5, 0x456)]


def check_clean(core):
    check("monitor violations", len(core.mon.violations), 0)


def first_presented(core, tx, prev_end):
    # first edge after prev_end where dil_req shows this transfer's payload
    for e in range(prev_end + 1, tx["edge"] + 1):
        s = core.at(e)
        if s["dil_req"] and (s["dil_group"], s["dil_op"], s["dil_src"], s["dil_dst"]) == \
                (tx["group"], tx["op"], tx["src"], tx["dst"]):
            return e
    return tx["edge"]


async def run_ci(dut, gnt_delay, latency):
    core = Core(dut, PROGRAM, data=DATA, profile=1, dil=dict(gnt_delay=gnt_delay, latency=latency, status=[5, 2]))
    await core.boot()
    check("status pass", int(await core.run() == "pass"), 1)
    log = core.dil.log
    check("transfer count", len(log), len(TRANSFERS))
    for k, (group, op, src, dst) in enumerate(TRANSFERS[:len(log)]):
        for f, v in (("group", group), ("op", op), ("src", src), ("dst", dst)):
            check(f"tx{k} {f}", log[k][f], v)
    for k, v in enumerate((5, 2, 2, 7)):
        check(f"word D0+{4 * k}", core.word(D0 + 4 * k), v)
    check("data accesses (lw, 4 sw, status)", len(core.dmem.log), 6)
    prev = 0
    for k, tx in enumerate(log):
        er = core.dil.responses[k]["edge"]
        start = first_presented(core, tx, prev)
        check(f"tx{k} grant wait", tx["edge"] - start, gnt_delay)
        check(f"tx{k} latency", er - tx["edge"], latency)
        for e in range(start, er):
            check(f"tx{k} edge {e} mem_wait", core.at(e)["mem_wait"], 1)
        check(f"tx{k} response edge mem_wait", core.at(er)["mem_wait"], 0)
        prev = er
    check_clean(core)


@xp_test(skip=PROFILE != 1)
async def test_ci_fast(dut):
    # BASE_CI, gnt at once, response one cycle after the transfer
    await run_ci(dut, gnt_delay=0, latency=1)


@xp_test(skip=PROFILE != 1)
async def test_ci_slow(dut):
    # BASE_CI, gnt after 2 waiting edges, response 4 cycles after the transfer
    await run_ci(dut, gnt_delay=2, latency=4)


@xp_test(skip=PROFILE != 0)
async def test_ci_base_noop(dut):
    # BASE: CUSTOM-1 words do nothing; no dil activity (M6), sentinels survive
    core = Core(dut, PROGRAM, data=DATA)
    await core.boot()
    check("status pass", int(await core.run() == "pass"), 1)
    for k in range(4):
        check(f"word D0+{4 * k}", core.word(D0 + 4 * k), 7)
    check("data accesses (lw, 4 sw, status)", len(core.dmem.log), 6)
    check_clean(core)

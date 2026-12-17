#------------------------------------------------------------------------------
# Module      : xp_dil_model
# Description : Fake accelerator on the dil port (dilithium-compute-extension
#               section 9): scripted grant delay, response latency and status
#               per transfer, transfer log. No computation.
# Author      : Claude Code (Anthropic)
# Date        : 2026-12-16
#------------------------------------------------------------------------------

import cocotb
from cocotb.triggers import FallingEdge, RisingEdge, Timer

from xp_obi_memory import SAMPLE_NS, policy

PAYLOAD = ("group", "op", "src", "dst")


class DilModel:
    def __init__(self, dut, gnt_delay=0, latency=1, status=0):
        self.dut = dut
        self.gnt_delay = policy(gnt_delay)
        self.latency = policy(latency)
        self.status = policy(status)
        self.log = []        # transfers (req && gnt at an edge): dict(edge, group, op, src, dst)
        self.responses = []  # dict(edge, status)
        self.pending = None  # dict(status, left)
        self.waiting = 0     # edges with req=1, gnt=0 for the presented request
        self.index = 0       # transfer count
        self.edge = 0
        self._rvalid_now = 0

    def start(self):
        self._drive_idle()
        self.tasks = [cocotb.start_soon(self._run()), cocotb.start_soon(self._reset_watch())]

    def stop(self):
        for t in self.tasks:
            t.cancel()

    def _drive_idle(self):
        self.dut.dil_gnt.value = 0
        self.dut.dil_rvalid.value = 0
        self.dut.dil_status.value = 0
        self._rvalid_now = 0

    def flush(self):
        self.pending = None
        self.waiting = 0
        self._drive_idle()

    async def _reset_watch(self):
        while True:
            await FallingEdge(self.dut.rst_n)
            self.flush()

    def _drive(self):
        # outputs for the coming rising edge; gnt does not look at dil_req (section 9)
        rst = int(self.dut.rst_n.value)
        rvalid = int(bool(rst and self.pending and self.pending["left"] == 1))
        free = self.pending is None or rvalid == 1
        gnt = int(rst and free and self.waiting >= self.gnt_delay(self.index))
        self.dut.dil_gnt.value = gnt
        self.dut.dil_rvalid.value = rvalid
        self.dut.dil_status.value = self.pending["status"] if rvalid else 0
        self._rvalid_now = rvalid

    def _snapshot(self):
        s = {f: int(getattr(self.dut, f"dil_{f}").value) for f in PAYLOAD}
        s["req"] = int(self.dut.dil_req.value)
        s["gnt"] = int(self.dut.dil_gnt.value)
        s["status"] = int(self.dut.dil_status.value)
        return s

    def _commit(self, snap):
        self.edge += 1
        if not int(self.dut.rst_n.value):
            self.waiting = 0
            return
        if self._rvalid_now:
            self.responses.append(dict(edge=self.edge, status=snap["status"]))
            self.pending = None
        elif self.pending:
            self.pending["left"] -= 1
        if snap["req"] and snap["gnt"]:
            self.log.append(dict(edge=self.edge, **{f: snap[f] for f in PAYLOAD}))
            self.pending = dict(status=self.status(self.index), left=self.latency(self.index))
            self.index += 1
            self.waiting = 0
        elif snap["req"]:
            self.waiting += 1

    async def _run(self):
        while True:
            await FallingEdge(self.dut.clk)
            self._drive()
            await Timer(SAMPLE_NS, unit="ns")
            snap = self._snapshot()
            await RisingEdge(self.dut.clk)
            self._commit(snap)

"""Use installed AMD functional simulation models with driven two-state inputs."""
import hashlib
import os
from pathlib import Path
import re
import shutil

from .case import require


def prepare_unisim(out, primitive):
    installation = os.environ.get("XILINX_VIVADO")
    vivado = shutil.which("vivado")
    if not installation and vivado:
        installation = Path(vivado).resolve().parents[1]
    require(installation, f"Set XILINX_VIVADO to the Vivado installation for {primitive}")
    source = Path(installation) / f"data/verilog/src/unisims/{primitive}.v"
    original = source.read_bytes()

    # Verilator 5.022 cannot elaborate the floating-input defaults. The RTL
    # drives all inputs. Preserve the model's datapath and attribute checks.
    pattern = r"\([A-Za-z0-9_]+(?:\[[A-Za-z0-9_]+\])? ([!=])== 1'bz\)"
    text, changes = re.subn(pattern, lambda match: "(1'b1)" if match[1] == "!" else "(1'b0)",
                            original.decode())
    require("1'bz" not in text, f"Unhandled floating-input check in {source}")
    array_writes = 0
    if primitive == "RAMB36E2":
        # Verilator 5.022 cannot schedule all indexed nonblocking writes
        # within these loops. The W RAM reads and writes distinct addresses
        # when both ports are enabled, so immediate array updates are safe.
        text, array_writes = re.subn(r"(\bmem(?:p)?\s*\[[^\n;]+?\])\s*<=", r"\1 =", text)
        require(array_writes > 0, "RAMB36E2 array write compatibility pattern did not match")
    local = out / f"{primitive}.v"
    local.write_text(text)
    evidence = {"source": str(source), "source_sha256": hashlib.sha256(original).hexdigest(),
                "simulation_sha256": hashlib.sha256(local.read_bytes()).hexdigest(),
                "floating_input_checks_replaced": changes}
    if array_writes:
        evidence["array_write_loop_assignments_replaced"] = array_writes
    return ["tb/sim/unisim.vlt", "tb/sim/unisim_globals.sv", str(local)], evidence

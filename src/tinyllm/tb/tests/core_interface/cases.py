"""Elaborated port and type checks against sections 0.2, 2, 8.5.3 and 9."""
import os
import subprocess
import xml.etree.ElementTree as ET

from ...sim.case import ROOT, execute, require

from ...sim.rtl import core_sources
from ...sim.unisim import prepare_unisim

PKG = "rtl/tinyllm_pkg.sv"


def expected_ports(dw, aw, length):
    inputs = {
        "cmd_valid": 1, "cmd_load_desc": 1, "cmd_model_addr": aw,
        "cmd_l_prev": 10, "cmd_t": 10, "cmd_logits_en": 1, "cmd_logits_addr": aw,
        "tok_in_valid": 1, "tok_in_id": 16, "tok_out_ready": 1,
        "mem_rd_req_ready": 1, "mem_rd_valid": 1, "mem_rd_data": dw,
        "mem_rd_last": 1, "mem_rd_err": 2, "mem_wr_req_ready": 1,
        "mem_wr_ready": 1, "mem_wr_resp_valid": 1, "mem_wr_resp_err": 2,
        "err_clr": 1, "perf_req": 1, "perf_index": 9, "clk": 1, "rst_n": 1,
    }
    outputs = {
        "cmd_ready": 1, "tok_in_ready": 1, "tok_out_valid": 1, "tok_out_id": 16,
        "mem_rd_req_valid": 1, "mem_rd_req_addr": aw, "mem_rd_req_len": length,
        "mem_rd_ready": 1, "mem_wr_req_valid": 1, "mem_wr_req_addr": aw,
        "mem_wr_req_len": length, "mem_wr_valid": 1, "mem_wr_data": dw,
        "mem_wr_last": 1, "mem_wr_resp_ready": 1,
        "st_busy": 1, "st_done": 1, "st_err": 1, "st_err_code": 3,
        "st_err_layer": 5, "st_err_op": 4, "st_err_addr": aw, "st_cache_len": 10,
        "perf_valid": 1, "perf_data": 32, "perf_overflow": 1,
    }
    return {name: (direction, width, False)
            for direction, ports in (("input", inputs), ("output", outputs))
            for name, width in ports.items()}


def integer(const):
    return int(const.get("name").replace("'sh", "'h").split("'h", 1)[1], 16)


def check_xml(path, dw, aw, length):
    netlist = ET.parse(path).getroot().find("netlist")
    dtype = {entry.get("id"): entry for entry in netlist.find("typetable")}

    def shape(type_id):
        entry = dtype[type_id]
        return (int(entry.get("left", 0)) - int(entry.get("right", 0)) + 1,
                entry.get("signed") == "true")

    module = netlist.find("module[@origName='tinyllm_core']")
    actual = {port.get("name"): (port.get("dir"), *shape(port.get("dtype_id")))
              for port in module.findall("var") if port.get("dir")}
    expected = expected_ports(dw, aw, length)
    require(actual == expected, f"port signature mismatch: {actual.items() ^ expected.items()}")

    package = netlist.find("package[@name='tinyllm_pkg']")
    types = {entry.get("name"): entry.get("dtype_id") for entry in package.findall("typedef")}
    expected_types = {f"s{width}_t": (width, True) for width in (8, 12, 16, 30, 32, 48)}
    expected_types.update(u8_t=(8, False), scale_mul_t=(16, False), nonlinear_mul_t=(25, True),
                          ddr_shift_t=(7, True), op_t=(4, False), error_t=(3, False),
                          mem_resp_t=(2, False))
    for name, fmt in expected_types.items():
        require(shape(types[name]) == fmt, f"{name} width or signedness")

    for name, fields in {
        "drain_tag_t": [("layer", 5), ("op", 4), ("split", 1), ("token", 9), ("index", 8)],
        "mm_desc_t": [("op", 4), ("layer", 5), ("split", 1), ("row_en", 9),
                      ("first", 9), ("count", 10), ("k_len", 11), ("keys", 10),
                      ("base", 5), ("span", 9)],
    }.items():
        structure = dtype[types[name]]
        actual_fields = [(member.get("name"), *shape(member.get("sub_dtype_id")))
                         for member in structure.findall("memberdtype")]
        require(structure.tag == "structdtype" and actual_fields ==
                [(field, width, False) for field, width in fields], f"{name} layout")

    for name, codes in {
        "op_t": "OP_CMD OP_DESC OP_GLOBAL OP_EMB OP_NORM_ATTN OP_Q OP_K OP_V OP_QK "
                "OP_PV OP_O OP_NORM_FFN OP_GATE OP_UP OP_DOWN OP_HEAD",
        "error_t": "ERR_NONE ERR_CMD ERR_ADDR ERR_DESC ERR_TOKEN ERR_READ ERR_WRITE",
        "mem_resp_t": "MEM_OK MEM_RESERVED MEM_SLAVE_ERR MEM_DECODE_ERR",
    }.items():
        enumeration = netlist.find(f"typetable/enumdtype[@name='tinyllm_pkg::{name}']")
        actual_codes = {item.get("name"): integer(item.find("const")) for item in enumeration}
        require(actual_codes == dict(zip(codes.split(), range(len(codes.split())))), f"{name} codes")

    for name, value in {
        "ARR_ROWS": 9, "ARR_COLS": 64, "ARR_GROUPS": 3, "ARR_GROUP_ROWS": 3, "L_MAX": 512,
        "PREFETCH_BYTES": 196608, "DMA_STAGE_WORDS": 64, "A_TREE_LAT": 1, "DRN_FIFO_DEPTH": 128,
        "MEM_AW": 31, "MEM_DW": 512, "RD_OUTSTANDING": 8, "WR_OUTSTANDING": 2,
        "A_LAT": 12, "B_LAT": 12, "W_LAT": 12, "KV_LAT": 12,
    }.items():
        const = package.find(f"var[@name='{name}']/const")
        require(integer(const) == value, f"package default {name}")


def interface(out, _artifact):
    verilator = os.environ.get("VERILATOR", "verilator")
    result = {"backend": "Verilator elaboration", "tool": subprocess.check_output(
        [verilator, "--version"], cwd=ROOT, text=True).strip()}
    uram_sources, result["uram_model"] = prepare_unisim(out, "URAM288")
    bram_sources, result["bram_model"] = prepare_unisim(out, "RAMB36E2")
    for dw, aw, length, overrides in (
        (512, 31, 6, []), (256, 31, 7, ["-GMEM_DW=256"]),
        (128, 28, 8, ["-GMEM_DW=128", "-GMEM_AW=28", "-GA_TREE_LAT=2", "-GDRN_FIFO_DEPTH=256"]),
    ):
        name = f"interface-{dw}"
        xml = out / f"{name}.xml"
        cmd = [verilator, "--xml-only", "--timing", "--top-module", "core_interface_tb",
               "--xml-output", str(xml), *overrides, *uram_sources, bram_sources[-1], *core_sources(),
               "tb/sim/dsp_mac_functional.sv", "-Wno-UNOPTFLAT",
               "tb/tests/core_interface/core_interface_tb.sv"]
        result[name] = execute(name, cmd, out)
        check_xml(xml, dw, aw, length)
        netlist = ET.parse(xml).getroot().find("netlist")
        for module in ("tinyllm_core", "tinyllm_execution", "tinyllm_compute_datapath", "tinyllm_matmul"):
            entry = netlist.find(f"module[@origName='{module}']")
            for parameter, default, override in (("A_TREE_LAT", 1, 2), ("DRN_FIFO_DEPTH", 128, 256)):
                value = integer(entry.find(f"var[@name='{parameter}']/const"))
                require(value == (override if dw == 128 else default), f"{module}.{parameter}={value}")
        result[name]["checked"] = "all 50 ports, constant defaults, signed types, structs and enums"

    # DR-01-08: an unsupported capacity stops elaboration with its own message.
    package = (ROOT / PKG).read_text()
    unsupported = out / "unsupported_pkg.sv"
    unsupported.write_text(package.replace("localparam int L_MAX = 512;", "localparam int L_MAX = 576;"))
    require(unsupported.read_text() != package, "L_MAX definition not found in the package")
    sources = [str(unsupported) if path == PKG else path for path in core_sources()]
    cmd = [verilator, "--lint-only", "--timing", "--top-module", "core_interface_tb",
           *uram_sources, bram_sources[-1], *sources, "tb/sim/dsp_mac_functional.sv",
           "-Wno-UNOPTFLAT", "tb/tests/core_interface/core_interface_tb.sv",
           # Stop after elaboration; a full lint of the core needs several GB.
           "-Werror-USERERROR"]
    result["unsupported_capacity"] = execute(
        "interface-unsupported", cmd, out, expected=1,
        match="the RoPE correction table and DDR format 1 hold 512 positions")
    return result

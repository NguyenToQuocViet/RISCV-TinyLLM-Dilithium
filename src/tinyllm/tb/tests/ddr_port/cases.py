"""Exercise the default DDR port with a fake request source in Verilator."""
import json

from tb.sim.case import simulate


def run(out, selector):
    image = out / "ddr/model.bin"
    meta = json.loads(image.with_suffix(".bin.json").read_text())
    args = [selector, str(image), *(str(meta[key]) for key in
            ("load_address", "descriptor_address", "image_size"))]
    result = simulate(selector, "tb/tests/ddr_port/ddr_sample.sv", "tb/tests/ddr_port/ddr.cpp",
                      args, out, match=f"PASS {selector}")
    result["port"] = {"MEM_DW": 512, "MEM_AW": 31, "MEM_LEN_W": 6,
                      "RD_OUTSTANDING": 8, "WR_OUTSTANDING": 2}
    return result


def read_write(out, _artifact):
    return run(out, "ddr-read-write")


def stalls_error(out, _artifact):
    return run(out, "ddr-stalls-error")

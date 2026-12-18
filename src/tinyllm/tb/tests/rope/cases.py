from ...sim.case import simulate
from tools.ddr_image.source import load_source, sha


def rope(out, artifact):
    _, _, coeff = load_source(artifact)
    path = out / "rope.bin"
    with (out / "ddr/model.bin").open("rb") as image, path.open("wb") as fixture:
        descriptor = image.read(4096)
        for offset in range(64, 4096, 16):
            if descriptor[offset] == 11:
                address = int.from_bytes(descriptor[offset+4:offset+12], "little")
                break
        else:
            raise ValueError("global model parameters absent")
        fixture.write(coeff["rope.cos"].astype("<i2").tobytes())
        fixture.write(coeff["rope.sin"].astype("<i2").tobytes())
        image.seek(address-65536)
        fixture.write(image.read(12288))

    result = simulate(
        "rope", "tb/tests/rope/rope_tb.sv", "tb/tests/rope/rope.cpp", [str(path)], out,
        match="PASS 5E-03/09", verilator_args=("-Wno-UNOPTFLAT",),
        sources=["rtl/tinyllm_pkg.sv", "rtl/common/tinyllm_pipe.sv", "rtl/common/tinyllm_rshift_rne.sv",
                 "rtl/common/tinyllm_requant_datapath.sv", "rtl/common/tinyllm_sat.sv",
                 "rtl/common/tinyllm_bram_sdp.sv", "rtl/common/tinyllm_bram_tdp.sv",
                 "rtl/common/tinyllm_bram_rope_bits.sv", "rtl/memory/tinyllm_global_tables.sv",
                 "rtl/postprocess/tinyllm_rope.sv"],
    )
    result["fixture_sha256"] = sha(path)
    return result

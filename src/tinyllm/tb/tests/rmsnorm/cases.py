from ...sim.case import simulate
from tools.ddr_image.source import sha


def rmsnorm(out, artifact):
    path = out / "rmsnorm.bin"
    with (out / "ddr/model.bin").open("rb") as image, path.open("wb") as fixture:
        descriptor = image.read(4096)
        for kind, layer, length in ((11, 255, 3072), (7, 29, 9216)):
            for offset in range(64, 4096, 16):
                if descriptor[offset:offset+2] == bytes((kind, layer)):
                    address = int.from_bytes(descriptor[offset+4:offset+12], "little")
                    break
            else:
                raise ValueError(f"RMSNorm record {kind}, layer {layer} absent")
            image.seek(address-65536)
            fixture.write(image.read(length*4))

    result = simulate(
        "rmsnorm", "tb/tests/rmsnorm/rmsnorm_tb.sv", "tb/tests/rmsnorm/rmsnorm.cpp", [str(path)], out,
        match="PASS 5E-02 kind=2", verilator_args=("-Wno-UNOPTFLAT",),
        sources=["rtl/tinyllm_pkg.sv", *(
            f"rtl/common/{name}.sv" for name in ("tinyllm_pipe", "tinyllm_rshift_rne",
            "tinyllm_requant_datapath", "tinyllm_sat", "tinyllm_bram_sdp", "tinyllm_bram_tdp",
            "tinyllm_bram_rope_bits", "tinyllm_reserved_fifo")),
            "rtl/memory/tinyllm_global_tables.sv", "rtl/memory/tinyllm_coefficients.sv",
            "rtl/postprocess/tinyllm_rmsnorm.sv", "rtl/postprocess/tinyllm_square_sum.sv"],
    )
    result["fixture_sha256"] = sha(path)
    return result

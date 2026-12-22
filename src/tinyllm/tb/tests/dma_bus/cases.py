from ...sim.case import simulate


def bus(out, _artifact):
    result = {}
    for width, outstanding in ((128, 1), (256, 3), (512, 8)):
        name = f"dma-bus-{width}"
        base = "tb/tests/dma_bus"
        result[name] = simulate(name, f"{base}/dma_bus_tb.sv", f"{base}/dma_bus.cpp", [], out,
                                match="PASS DMA bus", sources=["rtl/tinyllm_pkg.sv", "rtl/dma/tinyllm_dma_read.sv",
                                                               "rtl/dma/tinyllm_dma_write.sv"],
                                verilator_args=(f"-GMEM_DW={width}",
                                                f"-GRD_OUTSTANDING={outstanding}",
                                                f"-GWR_OUTSTANDING={min(outstanding, 3)}"))
    return result

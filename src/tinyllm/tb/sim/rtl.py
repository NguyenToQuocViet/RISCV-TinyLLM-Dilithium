"""Source order for the compute core and its subassemblies."""
from .case import ROOT


def transport_sources():
    return ["rtl/tinyllm_pkg.sv", "rtl/tinyllm_transport.sv", *(
        str(path.relative_to(ROOT)) for directory in ("common", "control", "dma", "memory")
        for path in sorted((ROOT / "rtl" / directory).glob("*.sv"))
    )]


def datapath_sources():
    return ["rtl/tinyllm_compute_datapath.sv", "rtl/tinyllm_execution.sv", *(
        str(path.relative_to(ROOT)) for directory in ("matmul", "postprocess")
        for path in sorted((ROOT / "rtl" / directory).glob("*.sv"))
    )]


def core_sources():
    return [*transport_sources(), *datapath_sources(), "rtl/tinyllm_core.sv"]

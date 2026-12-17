"""Check that the Verilator runner propagates a pass and a failed comparison."""
from tb.sim.case import simulate


def pipe(out, _artifact):
    sv = "tb/tests/sim_runner/pipe_sample.sv"
    cpp = "tb/tests/sim_runner/pipe.cpp"
    return {
        "correct": simulate("pipe-correct", sv, cpp, ["correct"], out, match="PASS sim-runner"),
        "intentionally_wrong": simulate("pipe-wrong", sv, cpp, ["wrong-value"], out,
                                        expected_run=1, match="out_data mismatch at edge 3"),
    }

#pragma once

#include <verilated.h>

#include <cstdint>
#include <stdexcept>
#include <string>

inline void check(bool condition, const std::string& explanation) {
    if (!condition) {
        throw std::runtime_error(explanation);
    }
}

// Drive inputs with clk low, settle, and sample them before rising().
template <class Top>
class Clock {
    VerilatedContext context;

public:
    Top dut{&context};
    uint64_t edge = 0;

    Clock() { dut.clk = 0; }
    ~Clock() { dut.final(); }

    void settle() { dut.eval(); }

    void rising() {
        dut.clk = 1;
        dut.eval();
        context.timeInc(1);
        ++edge;
        dut.clk = 0;
        dut.eval();
        context.timeInc(1);
    }
};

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

inline void check(bool condition, const char* explanation) {
    if (!condition) {
        throw std::runtime_error(explanation);
    }
}

// Drive inputs with clk low, settle, and sample them before rising().
template <class Top, uint64_t half_period = 1>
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
        advance();
        ++edge;
        dut.clk = 0;
        dut.eval();
        advance();
    }

private:
    void advance() {
        if constexpr (half_period == 1) {
            context.timeInc(1);
        } else {
            const auto target = context.time() + half_period;
            while (dut.eventsPending() && dut.nextTimeSlot() <= target) {
                context.time(dut.nextTimeSlot());
                dut.eval();
            }
            context.time(target);
        }
    }
};

#pragma once

#include <verilated.h>
#include <verilated_vcd_c.h>

#include <cstdint>
#include <iostream>
#include <optional>
#include <stdexcept>
#include <string>

inline void check(bool ok, const std::string& message) {
    if (!ok) throw std::runtime_error(message);
}

template<class Top>
struct Clock {
    VerilatedContext context;
    Top dut{&context};
    VerilatedVcdC trace;
    uint64_t edge = 0;

    explicit Clock(const char* wave) {
        context.traceEverOn(true);
        dut.trace(&trace, 8);
        trace.open(wave);
        dut.clk = 0;
    }

    ~Clock() { dut.final(); }

    void settle() { dut.eval(); }

    void tick() {
        trace.dump(context.time());
        trace.flush();
        context.timeInc(1);
        dut.clk = 1;
        dut.eval();
        trace.dump(context.time());
        context.timeInc(1);
        dut.clk = 0;
        dut.eval();
        trace.dump(context.time());
        context.timeInc(1);
        ++edge;
    }
};

// Sample before the edge, and clear history only at an effective reset/kill.
template<class Payload>
struct Handshake {
    std::optional<Payload> held;

    bool sample(bool enabled, bool valid, bool ready, const Payload& data,
                const std::string& label) {
        if (enabled && held)
            check(valid && data == *held, label + " changed under stall");
        held = enabled && valid && !ready ? std::optional<Payload>{data} : std::nullopt;
        return enabled && valid && ready;
    }
};

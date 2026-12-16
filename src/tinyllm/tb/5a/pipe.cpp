#include "Vpipe_sample.h"
#include "sim.hpp"

#include <deque>
#include <random>
#include <utility>

namespace {
using Sample = std::pair<uint64_t, uint16_t>;

void run(Clock<Vpipe_sample>& clock, int lat, const std::string& scenario, unsigned seed) {
    auto& dut = clock.dut;
    std::deque<Sample> due;
    std::optional<uint16_t> pending;
    std::optional<uint16_t> source;
    Handshake<uint16_t> input, output;
    std::mt19937 random(seed);
    unsigned accepted = 0, fixed = 0, delivered = 0, stalled = 0, cancelled = 0;
    unsigned cancelled_due = 0;
    const bool flush = scenario == "reset" || scenario == "kill";
    for (unsigned n = 0; n < 64; ++n) {
        // At 4, 12, 20, 28, cancel a sample at ages 1, 2, 3, 4 respectively.
        const bool clear = flush && (n == 4 || n == 12 || n == 20 || n == 28);
        const bool produce = flush ? n == 3 || n == 10 || n == 17 || n == 24 ||
                                      (n >= 30 && n < 40)
                                   : n < 40 && (scenario != "bubbles" || n % 3 != 0);
        if (!source && produce) source = 1 + random() % 65535;
        dut.rst_n = n != 0 && !(clear && scenario == "reset");
        dut.kill = clear && scenario == "kill";
        dut.inject_assertion = n == 2 && scenario == "assertion";
        dut.in_valid = source.has_value();
        dut.in_data = source.value_or(0xdead);
        dut.out_ready = scenario != "stall" || !(n >= 8 && n < 15);
        // Hold the handshake result during cancellation as well.
        if (flush && n < 29) dut.out_ready = 0;
        clock.settle();

        const bool enabled = dut.rst_n && !dut.kill;
        const auto where = " edge=" + std::to_string(n);
        check(dut.in_ready == (!pending || dut.out_ready), "in_ready" + where);
        check(bool(dut.out_valid) == pending.has_value(), "out_valid before edge" + where);
        if (pending) check(dut.out_data == *pending, "out_data" + where);
        const bool take = input.sample(enabled, dut.in_valid, dut.in_ready, dut.in_data, "in" + where);
        const bool give = output.sample(enabled, dut.out_valid, dut.out_ready, dut.out_data, "out" + where);

        if (!enabled) {
            cancelled += pending.has_value();
            cancelled_due += due.size();
            pending.reset();
            due.clear();
            source.reset();
        } else {
            stalled += dut.out_valid && !dut.out_ready;
            if (give) {
                ++delivered;
                pending.reset();
            }
            if (take) {
                ++accepted;
                pending = *source;
                due.emplace_back(n + lat, uint16_t(*source ^ 0x5ac3));
                source.reset();
            }
        }

        if (scenario == "wrong-edge") clock.tick();
        if (enabled) {
            const bool expected = !due.empty() && due.front().first == n;
            check(expected == bool(dut.fixed_valid), "A_LAT_VALID" + where +
                  " expected=" + std::to_string(expected) + " actual=" + std::to_string(dut.fixed_valid));
            if (expected) {
                check(dut.fixed_data == due.front().second, "A_LAT_PAYLOAD" + where +
                      " expected=" + std::to_string(due.front().second) +
                      " actual=" + std::to_string(dut.fixed_data));
                due.pop_front();
                ++fixed;
            }
        }
        if (scenario != "wrong-edge") clock.tick();
        if (!enabled)
            check(!dut.out_valid && (lat == 0 || !dut.fixed_valid), "sync clear after edge" + where);
    }
    check(due.empty() && !pending && !source && accepted > 0 && fixed > 0 &&
          delivered + cancelled == accepted, "pipeline did not retire all samples");
    check(fixed + cancelled_due == accepted, "fixed samples were lost");
    if (scenario == "stall") check(stalled == 7, "stall did not run seven edges");
    if (flush) check(cancelled == 4 && cancelled_due == unsigned(lat), "flush ages were not covered");
    std::cout << "accepted=" << accepted << " fixed=" << fixed << " delivered=" << delivered
              << " stalled=" << stalled << " cancelled=" << cancelled
              << " cancelled_due=" << cancelled_due << '\n';
}
}

int main(int argc, char** argv) {
    if (argc != 5) return 2;
    try {
        Clock<Vpipe_sample> clock(argv[4]);
        run(clock, std::stoi(argv[1]), argv[2], std::stoul(argv[3]));
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

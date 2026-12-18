#include "Vpe_tb.h"
#include "../../sim/clock.hpp"

#include <deque>
#include <iostream>
#include <string_view>

struct Step {
    int a = 0, w = 0, control = 0;
};

int main(int argc, char** argv) {
    try {
        Clock<Vpe_tb> clock;
        auto& dut = clock.dut;
        std::deque<Step> scheduled(2);
        constexpr uint64_t mask48 = (uint64_t{1} << 48) - 1;
        constexpr uint32_t mask30 = (1u << 30) - 1;
        int64_t sum = 0;
        int buffer = 0;
        bool sum_known = false, buffer_known = false;
        int captures = 0;

        auto step = [&](Step input = {}, bool row_en = true, bool shift = false, int next = 0,
                        bool reset = false, bool kill = false) {
            dut.rst_n = !reset;
            dut.kill = kill;
            dut.row_en = row_en;
            dut.activation = input.a & 4095;
            dut.weight = input.w & 255;
            dut.acc = (input.control >> 2) & 1;
            dut.first = (input.control >> 1) & 1;
            dut.cap = input.control & 1;
            dut.drain_shift = shift;
            dut.drain_next = uint32_t(next) & mask30;
            dut.eval();
            const bool advance = row_en && !reset && !kill;
            const auto retired = scheduled.front();
            const bool capture = advance && (retired.control & 1);
            check(dut.cap_valid == capture, "cap_valid at edge " + std::to_string(clock.edge));
            if (advance) {
                if (capture) {
                    check(sum_known, "captured an uninitialized accumulator");
                    buffer = int(sum);
                    buffer_known = true;
                    ++captures;
                } else if (shift) {
                    buffer = next;
                    buffer_known = true;
                }
                if (retired.control & 2) {
                    sum_known = true;
                    sum = 0;
                }
                if (retired.control & 4) sum += int64_t(retired.a) * retired.w;
                scheduled.pop_front();
                scheduled.push_back(input);
            }
            const auto edge = clock.edge;
            clock.rising();
            if (sum_known)
                check(dut.observed_p == (uint64_t(sum) & mask48), "P after edge " + std::to_string(edge));
            if (buffer_known)
                check(dut.drain_data == (uint32_t(buffer) & mask30),
                      "drain buffer after edge " + std::to_string(edge));
            if (reset || kill) {
                scheduled.assign(2, {});
            }
        };

        check(argc == 2, "expected selector");
        const std::string_view selector(argv[1]);
        step({}, true, false, 0, true);
        if (selector == "overflow") {
            step({-2048, -128, 6});
            for (int i = 1; i < 2048; ++i) step({-2048, -128, 4});
            step({0, 0, 3});
            step();
            step();
            throw std::runtime_error("missing S30 assertion");
        }
        check(selector == "normal", "unknown selector");

        // Seed both operand registers after reset, then exercise all control words.
        step();
        step();
        step({-2048, -128, 6});       // A12 * W8, tile start
        step({2047, -128, 4});
        step({-2048, 127, 4});
        step();                      // Bubble holds P
        step({-128, -128, 7});        // Capture A12, start Q8 * K8
        step({127, -128, 4});
        step({-128, 127, 4}, false, true, -901);  // Freeze row even as neighbor shifts
        step({-128, 127, 4}, true, true, -902);   // Capture has priority over shift
        step({255, -128, 7});         // Capture Q8, start U8 * V8
        step({255, 127, 4}, true, true, -903);
        step({128, -128, 4}, true, true, 904);
        step({0, 0, 3});              // Capture last tile and clear P
        step();
        step();
        for (int col = 1; col < 64; ++col) step({}, true, true, col * -173);
        step();

        for (bool reset : {false, true}) {
            step({-2048, -128, 6});
            step({0, 0, 3});
            step({}, true, true, 999, reset, !reset);
            step();
            step();
            step({255, -128, 6});
            step({0, 0, 3});
            step();
            step();
        }
        check(captures == 5, "exact number of captures");
        std::cout << "PASS PE: signed A12/W8, Q8/K8, unsigned E8 into signed PE, all five controls, "
                  << "old P, 63 shifts, row enable, reset and kill\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

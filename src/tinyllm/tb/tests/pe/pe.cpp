#include "Vpe_tb.h"
#include "../../sim/clock.hpp"

#include <array>
#include <deque>
#include <iostream>
#include <string_view>

struct Step {
    int a = 0, w = 0, control = 0;
    bool valid = true;
};

// Column c multiplies a different weight, so a swapped column cannot pass.
int column_weight(int w, int c) { return c == 0 ? w : int(int8_t(w ^ (c * 9))); }

int main(int argc, char** argv) {
    try {
        Clock<Vpe_tb> clock;
        auto& dut = clock.dut;
        std::deque<Step> scheduled(3);
        constexpr uint64_t mask48 = (uint64_t{1} << 48) - 1;
        std::array<int64_t, 8> sum{};
        std::array<int, 8> result{};
        bool sum_known = false, result_known = false;
        int captures = 0;
        int read_col = -1, drained = 0;
        bool drained_known = false;

        auto step = [&](Step input = {}, int col = -1, bool reset = false, bool kill = false) {
            dut.rst_n = !reset;
            dut.kill = kill;
            dut.in_valid = input.valid;
            dut.activation = input.a & 4095;
            uint64_t weights = 0;
            for (int c = 0; c < 8; ++c)
                weights |= uint64_t(uint8_t(column_weight(input.w, c))) << (8 * c);
            dut.weight = weights;
            dut.acc = (input.control >> 2) & 1;
            dut.first = (input.control >> 1) & 1;
            dut.cap = input.control & 1;
            dut.drain = col >= 0;
            dut.drain_col = col & 7;
            dut.eval();
            // A step that passed its enable stage completes even at the kill edge.
            const auto retired = scheduled.front();
            scheduled.pop_front();
            scheduled.push_back(input.valid ? input : Step{});
            const bool capture = retired.control & 1;
            check(dut.capture == capture, "capture at edge " + std::to_string(clock.edge));
            const auto old_result = result;
            if (capture) {
                check(sum_known, "captured an uninitialized accumulator");
                for (int c = 0; c < 8; ++c) result[c] = int(sum[c]);
                result_known = true;
                ++captures;
            }
            if (retired.control & 2) {
                sum_known = true;
                sum.fill(0);
            }
            if (retired.control & 4)
                for (int c = 0; c < 8; ++c) sum[c] += int64_t(retired.a) * column_weight(retired.w, c);
            if (read_col >= 0 && result_known) {
                drained = old_result[read_col];
                drained_known = true;
            }
            read_col = reset || kill ? -1 : col;
            const auto edge = clock.edge;
            clock.rising();
            for (int c = 0; c < 8; ++c) {
                const auto at = " col " + std::to_string(c) + " after edge " + std::to_string(edge);
                if (sum_known) check((dut.observed_p[2*c] | uint64_t(dut.observed_p[2*c+1]) << 32) == (uint64_t(sum[c]) & mask48), "P" + at);
                if (result_known) check(int(dut.observed_result[c]) == result[c], "result register" + at);
            }
            if (drained_known)
                check(int(dut.drain_data) == drained, "drain word after edge " + std::to_string(edge));
            if (reset || kill) scheduled.assign(3, {});
        };

        check(argc == 2, "expected selector");
        const std::string_view selector(argv[1]);
        step({}, -1, true);
        step({}, -1, true);
        step({}, -1, true);
        if (selector == "overflow") {
            step({-2048, -128, 6});
            for (int i = 1; i < 2048; ++i) step({-2048, -128, 4});
            step({0, 0, 3});
            for (int i = 0; i < 4; ++i) step();
            throw std::runtime_error("missing S30 assertion");
        }
        check(selector == "normal", "unknown selector");

        step({-2048, -128, 6});       // A12 * W8, tile start
        step({2047, -128, 4});
        step({-2048, 127, 4});
        step();                       // Bubble holds P
        step({-128, -128, 7});        // Capture A12, start Q8 * K8
        step({127, -128, 4});
        step({-128, 127, 4, false});  // A row that is off ignores the operand
        step({-128, 127, 4});
        step({255, -128, 7}, 0);      // Capture Q8, start U8 * V8; drain the A12 tile
        for (int col = 1; col < 4; ++col) step({255, 127, 4}, col);
        step({128, -128, 4});
        step({0, 0, 3});              // Capture last tile and clear P
        for (int i = 0; i < 4; ++i) step();
        for (int col = 0; col < 8; ++col) step({}, col);
        step();
        step();

        // Back-to-back tiles: column 7 is read at the edge that loads the next tile.
        step({77, 55, 6});
        for (int i = 1; i < 8; ++i) step({77 + i, 55 - i, 4});
        for (int i = 0; i < 8; ++i) step({-99 + i, 31 + i, i ? 4 : 7}, i >= 3 ? i - 3 : -1);
        step({0, 0, 3}, 5);
        step({}, 6);
        step({}, 7);
        for (int i = 0; i < 10; ++i) step({}, i < 8 ? i : -1);

        for (bool reset : {false, true}) {
            step({-2048, -128, 6});
            step({0, 0, 3});
            step({}, 2, reset, !reset);
            for (int i = 0; i < 4; ++i) step();
            step({255, -128, 6});
            step({0, 0, 3});
            for (int i = 0; i < 5; ++i) step();
        }
        check(captures == 7, "exact number of captures");
        std::cout << "PASS PE: signed A12/W8, Q8/K8, unsigned E8 into signed PE, all five controls, "
                  << "old P, column select, row off, reset and kill\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

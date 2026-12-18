#include "Varithmetic_tb.h"
#include "../../sim/clock.hpp"

#include <algorithm>
#include <array>
#include <iostream>
#include <limits>

struct Expected {
    int64_t small = 0, wide = 0, sat8 = 0, sat12 = 0, sat16 = 0;
    int64_t scale = 0, nonlinear = 0, fixed = 0, left = 0;
    bool valid = false;
};

// Reference uses quotient and remainder on absolute values.
int64_t requant(int64_t product, int shift) {
    if (shift < 0) return product * (int64_t{1} << -shift);
    if (shift > 62) return 0;
    const int64_t divisor = int64_t{1} << shift;
    const int64_t absolute = product < 0 ? -product : product;
    int64_t q = absolute / divisor;
    const int64_t residue = absolute % divisor;
    if (2 * residue > divisor || (2 * residue == divisor && q % 2)) ++q;
    return product < 0 ? -q : q;
}

int main() {
    try {
        Clock<Varithmetic_tb> clock;
        auto& dut = clock.dut;
        std::array<Expected, 4> expected{};
        int checked = 0;
        auto step = [&](bool valid, int small, int wide, int amount, int q, unsigned mul,
                        int s, int nonlinear, int ns, bool reset = false, bool kill = false) {
            dut.rst_n = !reset;
            dut.kill = kill;
            dut.in_valid = valid;
            dut.src_s8 = small & 255;
            dut.wide = uint32_t(wide);
            dut.amount = amount;
            dut.q = q & 4095;
            dut.scale = mul;
            dut.nonlinear = nonlinear & 0x1ffffff;
            dut.scale_offset = s + 4;
            dut.nonlinear_offset = ns + 6;
            if (reset || kill) expected.fill({});
            expected[0] = {
                requant(small, amount), requant(wide, amount), std::clamp(wide, -128, 127),
                std::clamp(wide, -2048, 2047), std::clamp(wide, -32768, 32767),
                requant(int64_t(q) * mul, s), requant(int64_t(q) * nonlinear, ns),
                requant(int64_t(q) * mul, 2), requant(int64_t(q) * mul, -4),
                valid && !reset && !kill
            };
            clock.settle();
            auto compare = [&](const char* name, int lat, bool got_valid, uint64_t bits,
                               int width, int64_t Expected::*value) {
                const std::string edge = " at edge " + std::to_string(clock.edge);
                check(got_valid == expected[lat].valid, std::string(name) + " valid" + edge);
                const uint64_t mask = (uint64_t{1} << width) - 1;
                if (got_valid) {
                    check(bits == (uint64_t(expected[lat].*value) & mask),
                          std::string(name) + " data" + edge);
                    ++checked;
                }
            };
            compare("rne0", 0, dut.r0_valid, dut.r0, 8, &Expected::small);
            compare("rne3", 3, dut.r3_valid, dut.r3, 32, &Expected::wide);
            compare("sat0", 0, dut.s0_valid, dut.s0, 8, &Expected::sat8);
            compare("sat1", 1, dut.s1_valid, dut.s1, 8, &Expected::sat8);
            compare("sat12", 0, dut.s12_valid, dut.s12, 12, &Expected::sat12);
            compare("sat16", 1, dut.s16_valid, dut.s16, 16, &Expected::sat16);
            compare("scale0", 0, dut.a0_valid, dut.a0, 32, &Expected::scale);
            compare("scale2", 2, dut.a2_valid, dut.a2, 32, &Expected::scale);
            compare("nonlinear3", 3, dut.n3_valid, dut.n3, 42, &Expected::nonlinear);
            compare("fixed-right1", 1, dut.f1_valid, dut.f1, 28, &Expected::fixed);
            compare("fixed-left0", 0, dut.left0_valid, dut.left0, 32, &Expected::left);
            clock.rising();
            for (int i = 3; i > 0; --i) expected[i] = expected[i-1];
        };

        constexpr std::array wide{
            std::numeric_limits<int>::min(), std::numeric_limits<int>::max(),
            -32769, -32768, -32767, 32766, 32767, 32768,
            -2049, -2048, -2047, 2046, 2047, 2048,
            -129, -128, -127, 126, 127, 128, -5, -3, -1, 0, 1, 3, 5, 7
        };
        constexpr std::array q_values{-2048, 2047, -7, -5, -3, -1, 0, 1, 3, 5, 7};
        constexpr std::array<unsigned, 6> scale{0, 1, 32768, 32769, 40000, 65535};
        constexpr std::array nonlinear{0, 8388608, -8388608, 16777215, -16777215};
        step(false, 0, 0, 0, 0, 0, 0, 0, 0, true);
        for (int s = 0; s < 128; ++s) {
            for (int i = 0; i < 256; ++i) {
                const unsigned position = s * 256 + i;
                step(true, i - 128, wide[position % wide.size()], s,
                     q_values[position % q_values.size()], scale[(position / 7) % scale.size()],
                     int(position % 38) - 4, nonlinear[(position / 11) % nonlinear.size()],
                     int(position % 39) - 6);
                if (position % 31 == 10) step(false, 0, 0, 0, 0, 0, 0, 0, 0);
            }
        }
        for (bool reset : {false, true}) {
            step(true, -1, 128, 2, -2048, 65535, -4, -16777215, -6);
            step(true, 5, 7, 2, 7, 1, 2, 16777215, 2);
            step(true, 7, 5, 2, 5, 1, 2, 8388608, 0, reset, !reset);
            for (int i = 0; i < 4; ++i) step(false, 0, 0, 0, 0, 0, 0, 0, 0);
        }
        std::cout << "PASS arithmetic: " << checked
                  << " bitwise results; LAT=0/1/2/3; bubbles, reset and kill; "
                  << "all S8 inputs and all 7-bit right shifts; S8/S12/S16 saturation and both coefficient classes\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

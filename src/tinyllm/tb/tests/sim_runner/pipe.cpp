#include "Vpipe_sample.h"
#include "../../sim/clock.hpp"

#include <iostream>
#include <string_view>

int main(int argc, char** argv) {
    try {
        check(argc == 2, "expected selector: correct or wrong-value");
        const std::string_view selector = argv[1];
        check(selector == "correct" || selector == "wrong-value", "unknown selector");
        Clock<Vpipe_sample> clock;
        auto& dut = clock.dut;
        dut.rst_n = 0;
        dut.in_valid = 0;
        dut.in_data = 0;
        clock.settle();
        clock.rising();
        dut.rst_n = 1;
        for (int edge = 1; edge <= 5; ++edge) {
            dut.in_valid = edge == 2 || edge == 3;
            dut.in_data = edge == 2 ? 0x1234 : 0xabcd;
            clock.settle();
            const bool expected_valid = edge == 3 || edge == 4;
            check(dut.out_valid == expected_valid, "out_valid at edge " + std::to_string(edge));
            if (expected_valid) {
                const unsigned expected = edge == 4 ? 0xf10e :
                    (selector == "correct" ? 0x48f7 : 0x48f6);
                check(dut.out_data == expected, "out_data mismatch at edge " +
                      std::to_string(edge) + " expected=" + std::to_string(expected) +
                      " actual=" + std::to_string(dut.out_data));
            }
            clock.rising();
        }
        std::cout << "PASS sim-runner: out_valid at edges 3 and 4; both output values matched\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL sim-runner: " << error.what() << '\n';
        return 1;
    }
}

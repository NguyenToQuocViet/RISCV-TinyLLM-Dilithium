#include "Vcore_run_tb.h"
#include "sim/clock.hpp"
#include "sim/ddr.hpp"

#include <iostream>
#include <vector>

namespace {
constexpr int vocabulary = 49152;
constexpr int context_limit = 512;
constexpr uint32_t model_address = 0x10000;

class Demo {
    Clock<Vcore_run_tb, 2000> clock;
    Vcore_run_tb& dut = clock.dut;
    Ddr ddr;
    const Ddr::Gates gates{};

    void tick() {
        ddr.drive(dut, gates);
        clock.settle();
        ddr.commit(dut);
        clock.rising();
        if (dut.rst_n && dut.st_err) {
            throw std::runtime_error("Loi RTL " + std::to_string(dut.st_err_code)
                + ", layer " + std::to_string(dut.st_err_layer)
                + ", op " + std::to_string(dut.st_err_op)
                + ", dia chi DDR " + std::to_string(dut.st_err_addr));
        }
    }

public:
    explicit Demo(const char* image) : ddr(image, model_address) {
        dut.rst_n = 0;
        tick();
        dut.rst_n = 1;
        tick();
    }

    int run(const std::vector<int>& input, int previous) {
        check(dut.cmd_ready, "core is not ready for a command");
        const auto first_edge = clock.edge;
        const auto deadline = first_edge + 6000000 + 400000 * uint64_t(input.size());
        dut.cmd_valid = 1;
        dut.cmd_load_desc = previous == 0;
        dut.cmd_model_addr = model_address;
        dut.cmd_l_prev = previous;
        dut.cmd_t = input.size();
        tick();
        dut.cmd_valid = 0;
        for (const int token : input) {
            dut.tok_in_id = token;
            dut.tok_in_valid = 1;
            clock.settle();
            while (!dut.tok_in_ready) {
                check(clock.edge < deadline, "timeout waiting for token input");
                tick();
            }
            tick();
            dut.tok_in_valid = 0;
        }
        while (!dut.tok_out_valid) {
            check(clock.edge < deadline, "timeout waiting for RTL output");
            tick();
        }
        const int token = dut.tok_out_id;
        dut.tok_out_ready = 1;
        tick();
        dut.tok_out_ready = 0;
        check(dut.st_done && dut.st_cache_len == previous + input.size() && ddr.idle(),
              "unexpected completion state");
        check(token < vocabulary, "RTL token is outside the model vocabulary");
        std::cout << "TOKEN " << token << ' ' << dut.st_cache_len << ' '
                  << clock.edge - first_edge << std::endl;
        return token;
    }
};

int number(const char* arg, int low, int high) {
    size_t consumed;
    const int value = std::stoi(arg, &consumed);
    check(arg[consumed] == '\0' && value >= low && value <= high, "argument outside its valid range");
    return value;
}
}

int main(int argc, char** argv) {
    try {
        check(argc >= 5 && argc <= 4 + context_limit, "usage: sim IMAGE LIMIT EOS ID [ID ...]");
        const int limit = number(argv[2], 1, context_limit);
        const int eos = number(argv[3], 0, vocabulary - 1);
        std::vector<int> input;
        for (int i = 4; i < argc; ++i)
            input.push_back(number(argv[i], 0, vocabulary - 1));

        Demo demo(argv[1]);
        int previous = 0;
        for (int i = 0; i < limit; ++i) {
            const int token = demo.run(input, previous);
            previous += input.size();
            if (token == eos || previous == context_limit || i + 1 == limit) {
                std::cout << "STOP " << (token == eos ? "EOS" :
                              previous == context_limit ? "context" : "limit") << std::endl;
                return 0;
            }
            input.assign(1, token);
        }
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << std::endl;
        return 1;
    }
    return 1;
}

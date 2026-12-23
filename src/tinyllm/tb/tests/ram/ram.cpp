#include "Vram_tb.h"
#include "../../sim/clock.hpp"

#include <array>
#include <iostream>
#include <map>

using Word72 = std::array<uint32_t, 3>;

int main() {
    try {
        Clock<Vram_tb> clock;
        auto& dut = clock.dut;
        std::map<int, Word72> sdp;
        std::map<int, uint32_t> rope;
        std::map<int, uint64_t> tdp, uram;
        struct Response {
            bool s_valid = false, r_valid = false;
            Word72 s_data{};
            unsigned r_data = 0, t_valid = 0, u_valid = 0;
            std::array<uint64_t, 2> t_data{}, u_data{};
        };
        std::array<Response, 6> due{};
        auto step = [&] {
            const bool run = dut.rst_n && !dut.kill;
            if (!run) due.fill({});
            dut.eval();
            auto edge = " at edge " + std::to_string(clock.edge);
            const auto& first = due[1];
            const auto& fourth = due[4];
            const auto& fifth = due[5];
            check(dut.s_valid == first.s_valid && dut.r_valid == first.r_valid &&
                  dut.t_valid == first.t_valid && dut.u_valid == first.u_valid &&
                  dut.u4_valid == fourth.u_valid && dut.u5_valid == fifth.u_valid, "RAM valid" + edge);
            if (first.s_valid)
                for (int word = 0; word < 3; ++word)
                    check(dut.s_data[word] == first.s_data[word], "BRAM SDP word" + edge);
            if (first.r_valid) check(dut.r_data == first.r_data, "RoPE bit pair" + edge);
            if (first.t_valid & 1) check(dut.t_data_a == first.t_data[0], "BRAM TDP A" + edge);
            if (first.t_valid & 2) check(dut.t_data_b == first.t_data[1], "BRAM TDP B" + edge);
            if (first.u_valid & 1) check(dut.u_data_a == first.u_data[0], "URAM A" + edge);
            if (first.u_valid & 2) check(dut.u_data_b == first.u_data[1], "URAM B" + edge);
            if (fourth.u_valid & 1) check(dut.u4_data_a == fourth.u_data[0], "URAM delayed A" + edge);
            if (fourth.u_valid & 2) check(dut.u4_data_b == fourth.u_data[1], "URAM delayed B" + edge);
            if (fifth.u_valid & 1) check(dut.u5_data_a == fifth.u_data[0], "URAM deep A" + edge);
            if (fifth.u_valid & 2) check(dut.u5_data_b == fifth.u_data[1], "URAM deep B" + edge);

            Response current;
            if (run) {
                if (dut.s_rd) {
                    current.s_valid = true;
                    current.s_data = sdp.at(dut.s_raddr);
                }
                if (dut.s_wr)
                    sdp[dut.s_waddr] = {dut.s_word[0], dut.s_word[1], dut.s_word[2]};
                if (dut.r_rd) {
                    current.r_valid = true;
                    current.r_data = (rope.at(dut.r_raddr / 16) >> (2 * (dut.r_raddr % 16))) & 3;
                }
                if (dut.r_wr) rope[dut.r_waddr] = dut.r_word;
                const std::array t_addr{dut.t_addr_a, dut.t_addr_b};
                const std::array t_word{dut.t_word_a, dut.t_word_b};
                const std::array u_addr{dut.u_addr_a, dut.u_addr_b};
                const std::array u_word{dut.u_word_a, dut.u_word_b};
                const std::array bytes{dut.u_mask_a, dut.u_mask_b};
                for (int port = 0; port < 2; ++port) {
                    const unsigned bit = 1u << port;
                    if (dut.t_req & bit) {
                        if (dut.t_wr & bit) tdp[t_addr[port]] = t_word[port];
                        else {
                            current.t_valid |= bit;
                            current.t_data[port] = tdp.at(t_addr[port]);
                        }
                    }
                    if (dut.u_req & bit) {
                        if (dut.u_wr & bit) {
                            uint64_t selected = 0;
                            for (int lane = 0; lane < 8; ++lane)
                                if (bytes[port] & (1u << lane)) selected |= uint64_t{255} << (8 * lane);
                            auto& word = uram[u_addr[port]];
                            word = (word & ~selected) | (u_word[port] & selected);
                        } else {
                            current.u_valid |= bit;
                            current.u_data[port] = uram.at(u_addr[port]);
                        }
                    }
                }
            }
            clock.rising();
            for (int age = 5; age > 1; --age) due[age] = due[age-1];
            due[1] = current;
        };

        dut.rst_n = 0;
        step();
        dut.rst_n = 1;
        dut.t_req = dut.u_req = 3;
        dut.t_wr = dut.u_wr = 3;
        dut.u_mask_a = dut.u_mask_b = 255;
        dut.s_wr = dut.r_wr = 1;
        for (int index = 0; index < 12; ++index) {
            dut.s_waddr = index;
            dut.s_word[0] = 0x9754be31u + index;
            dut.s_word[1] = 0x21eab86du - index;
            dut.s_word[2] = 0xa4 + index;
            dut.r_waddr = index;
            dut.r_word = 0x9da713e4u ^ (index * 0x21212121u);
            dut.t_addr_a = index;
            dut.t_addr_b = 1023 - index;
            dut.t_word_a = 0xace000123ull + index;
            dut.t_word_b = 0xf80cccc00ull - index;
            dut.u_addr_a = 4096 * (index % 3) + index;       // Every block of the cascade.
            dut.u_addr_b = 12287 - 4096 * (index % 3) - index;
            dut.u_word_a = 0x0123456789abcdefull + index;
            dut.u_word_b = 0xfedcba9876543210ull - index;
            step();
        }
        for (int i = 0; i < 24; ++i) {
            dut.s_wr = i % 3 == 0;
            dut.s_waddr = 32 + i;
            dut.s_raddr = i % 12;
            dut.s_rd = dut.r_rd = 1;
            dut.r_raddr = 11 * 16 + i % 16;
            dut.r_wr = i % 2;
            dut.r_waddr = 1023;
            dut.t_addr_a = 2;
            dut.t_addr_b = 1018;
            dut.t_wr = i % 3 == 0 ? 2 : i % 3 == 1 ? 1 : 0;
            dut.t_word_a += 7;
            dut.t_word_b -= 9;
            dut.u_addr_a = 4096 * (4 % 3) + 4;
            dut.u_addr_b = 12287 - 4096 * (5 % 3) - 5;
            dut.u_wr = dut.t_wr;
            dut.u_mask_a = 1u << (i % 8);
            dut.u_mask_b = 0xffu ^ (1u << (i % 8));
            dut.u_word_a ^= 0xdeadbeefdeadbeefull;
            dut.u_word_b ^= 0xabcd1234abcd1234ull;
            step();
        }
        for (bool reset : {false, true}) {
            dut.t_wr = dut.u_wr = 0;
            dut.s_wr = dut.r_wr = 0;
            step();
            dut.kill = !reset;
            dut.rst_n = !reset;
            dut.t_wr = dut.u_wr = 3;
            dut.u_mask_a = dut.u_mask_b = 255;
            dut.s_wr = dut.r_wr = 1;
            dut.s_waddr = dut.s_raddr;
            dut.r_waddr = dut.r_raddr / 16;
            dut.s_word[0] = dut.r_word = dut.t_word_a = dut.t_word_b = dut.u_word_a = dut.u_word_b = 0;
            step();              // Killed read and write requests have no effect.
            dut.rst_n = 1;
            dut.kill = 0;
            dut.t_wr = dut.u_wr = 0;
            dut.s_wr = dut.r_wr = 0;
            for (int i = 0; i < 8; ++i) step();
        }
        std::cout << "PASS RAM: SDP 72, TDP 36, RoPE 32-to-2, masked URAM cascade both ports, "
                  << "LAT=1/4/5, gating and retained memory after reset/kill\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

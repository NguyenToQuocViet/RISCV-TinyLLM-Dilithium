#include "Vrope_tb.h"
#include "../../sim/clock.hpp"

#include <algorithm>
#include <array>
#include <deque>
#include <fstream>
#include <iostream>

namespace {
int round_rope(int n) {
    const int magnitude = std::abs(n);
    const int q = (magnitude+16383)/32767;
    return n < 0 ? -q : q;
}

struct Work {
    uint64_t odd_edge;
    unsigned token, j;
    std::array<int,9> a, b;
};

struct Test {
    Clock<Vrope_tb> clock;
    Vrope_tb& dut = clock.dut;
    std::array<int16_t,512*32> c{}, s{};
    std::deque<int> expected_phases, expected_rotations;
    std::deque<Work> pending;
    unsigned seen_phases=0, seen_pairs=0, seen_rotations=0;

    int c_for(int token,int j) const {return c[(token%512)*32+j];}
    int s_for(int token,int j) const {return s[(token%512)*32+j];}

    void tick() {
        clock.settle();
        if (dut.rst_n && !dut.clear) {
            if (dut.cs_valid) {
                check(!expected_phases.empty() && int16_t(dut.cs) == expected_phases.front(),
                      "RoPE C/S at sample "+std::to_string(seen_phases));
                check(bool(dut.sine)==bool(seen_phases%2),"RoPE phase order");
                expected_phases.pop_front();
                ++seen_phases;
            }
            if (dut.rotation_valid) {
                const int result = dut.rotation < 512 ? dut.rotation : dut.rotation-1024;
                check(!expected_rotations.empty() && result==expected_rotations.front(),
                      "RoPE widened division before requantization");
                expected_rotations.pop_front();
                ++seen_rotations;
            }
            check(bool(dut.result_valid) == (!pending.empty() && clock.edge==pending.front().odd_edge+26),
                  "RoPE pair latency");
            if (dut.result_valid) {
                auto item=pending.front();
                check(dut.result_token==item.token && dut.result_column==2*item.j+1,"RoPE result tag");
                for (int m=0; m<9; ++m) {
                    const auto c0=c_for(item.token+m,item.j), s0=s_for(item.token+m,item.j);
                    const auto a=item.a[m], b=item.b[m];
                    const auto expected_a=std::clamp(round_rope(a*c0-b*s0),-128,127);
                    const auto expected_b=std::clamp(round_rope(b*c0+a*s0),-128,127);
                    const uint16_t word=dut.result_data[m/2]>>(16*(m%2));
                    check(int8_t(word)==expected_a && int8_t(word>>8)==expected_b,"RoPE output pair");
                }
                pending.pop_front();
                ++seen_pairs;
            }
        }
        clock.rising();
    }

    void write_codes(const std::array<int,9>& values) {
        dut.codes[0]=dut.codes[1]=dut.codes[2]=0;
        for (int m=0; m<9; ++m)
            dut.codes[m/4] |= unsigned(uint8_t(values[m])) << (8*(m%4));
    }

    void pair(unsigned p,unsigned j) {
        Work item{clock.edge+1,p,j,{},{}};
        for (unsigned m=0; m<9; ++m) {
            item.a[m]=int((83*p+17*j+31*m)%256)-128;
            item.b[m]=int((179*p+19*j+7*m)%256)-128;
            const int c0=c_for(p+m,j), s0=s_for(p+m,j);
            expected_phases.push_back(c0);
            expected_phases.push_back(s0);
            expected_rotations.push_back(round_rope(item.a[m]*c0-item.b[m]*s0));
            expected_rotations.push_back(round_rope(item.b[m]*c0+item.a[m]*s0));
        }
        dut.token=p;
        dut.column=2*j;
        dut.sat_valid=1;
        write_codes(item.a);
        tick();
        dut.column=2*j+1;
        write_codes(item.b);
        pending.push_back(item);
        tick();
        dut.sat_valid=0;
        for (int delay=0; delay<16; ++delay) tick();
    }

    void run(const char* fixture) {
        std::ifstream file(fixture,std::ios::binary);
        auto load = [&](auto& value) {
            check(bool(file.read(reinterpret_cast<char*>(&value),sizeof(value))),"short RoPE fixture");
        };
        load(c);
        load(s);
        dut.rst_n=0;
        tick();
        dut.rst_n=1;
        dut.param_valid=1;
        for (unsigned i=0; i<3072; ++i) {
            uint32_t word;
            load(word);
            dut.param_index=i;
            dut.param_data=word;
            tick();
        }
        dut.param_valid=0;
        for (unsigned p=0; p<512; ++p)
            for (unsigned j=0; j<32; ++j) pair(p,j);
        while (!pending.empty()) tick();
        check(seen_pairs==16384 && seen_phases==16384*18 && seen_rotations==seen_phases,
              "all RoPE coordinates covered");
        const auto steady_pairs=seen_pairs, steady_phases=seen_phases;
        pair(511,29);
        dut.clear=1;
        tick();
        dut.clear=0;
        pending.clear();
        expected_phases.clear();
        expected_rotations.clear();
        seen_phases=0;
        for (int i=0; i<30; ++i) tick();
        pair(0,0);
        while (!pending.empty()) tick();
        check(seen_pairs==steady_pairs+1,"clear discarded the pending RoPE pair");
        std::cout << "PASS 5E-03/09 ROPE_LAT=26 P0_DELAY=5 pairs=" << steady_pairs
                  << " C/S and widened rotation samples=" << steady_phases << " clear=in-flight pair\n";
    }
};
}

int main(int argc,char** argv) {
    try {
        check(argc==2,"RoPE fixture argument");
        Test test;
        test.run(argv[1]);
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        return 1;
    }
}

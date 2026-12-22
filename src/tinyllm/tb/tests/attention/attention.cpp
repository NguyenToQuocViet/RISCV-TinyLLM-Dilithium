#include "Vattention_tb.h"
#include "../../sim/clock.hpp"

#include <algorithm>
#include <array>
#include <deque>
#include <iostream>
#include <type_traits>
#include <vector>

namespace {
template<class Bus> unsigned field(const Bus& bus, unsigned offset, unsigned bits) {
    unsigned value=0;
    for (unsigned bit=0; bit<bits; ++bit) {
        const unsigned index=offset+bit;
        if constexpr (std::is_integral_v<Bus>) value |= ((bus >> index) & 1u) << bit;
        else value |= ((bus[index/32] >> (index%32)) & 1u) << bit;
    }
    return value;
}

std::pair<unsigned,unsigned> normalization(unsigned sum) {
    if (sum<255 || sum>130560) sum=255;
    unsigned k = 5;
    for (auto s=sum; s>1; s>>=1) ++k;
    const auto num = uint64_t{4095}<<k;
    const auto q = num/sum;
    const auto rem = num%sum;
    return {k,q+(2*rem>sum || (2*rem==sum && q%2))};
}

int score(int token, int l, int h) {
    switch (h%3) {
        case 0: return -78-token%21;
        case 1: {
            constexpr std::array<int,5> extremes{127,0,-1,-128,126};
            return extremes[l%extremes.size()];
        }
        default: return l == 0 ? -10 : -11-(l*17+token)%117;
    }
}
unsigned exp_code(int delta) {
    return delta >= 128 ? 0 : 255-delta*2;
}

struct Row {
    unsigned token, keys;
    std::array<int,9> maximum{};
    std::array<unsigned,9> sums{};
    std::vector<std::array<unsigned,9>> e;
    Row(unsigned t,unsigned length): token(t),keys(length),e(length) {
        maximum.fill(-128);
        for (unsigned k=0; k<keys; ++k)
            for (int h=0; h<9; ++h) maximum[h] = std::max(maximum[h],score(token,k,h));
        for (unsigned k=0; k<keys; ++k)
            for (int h=0; h<9; ++h) {
                e[k][h] = exp_code(maximum[h]-score(token,k,h));
                sums[h] += e[k][h];
            }
    }
};

struct Bench {
    Clock<Vattention_tb> clock;
    Vattention_tb& dut = clock.dut;
    unsigned max_used=0, full_cycles=0, row_checks=0, den_checks=0, released=0;
    unsigned position=0, output_rows=0;
    std::deque<Row> outputs, ready_rows, den_rows;
    std::deque<std::pair<uint64_t,unsigned>> div_expected;
    unsigned divide_count=0;

    void tick() {
        clock.settle();
        if (dut.rst_n && !dut.clear) {
            const auto used = dut.reserved+dut.queued;
            max_used = std::max(max_used,unsigned(used));
            check(used <= 32,"exponential FIFO capacity");
            if (used == 32) {
                ++full_cycles;
                check(!dut.score_rd,"read issued without a free exponential slot");
            }
            if (dut.exp_valid && dut.exp_ready) {
                check(!outputs.empty(),"unexpected exponential");
                for (int h=0; h<9; ++h)
                    check(field(dut.exp_data,8*h,8) == outputs.front().e[position][h],"E mismatch");
                if (++position == outputs.front().keys) {
                    outputs.pop_front();
                    position=0;
                    ++output_rows;
                }
            }
            if (dut.row_valid) {
                check(!ready_rows.empty(),"unexpected max row");
                for (int h=0; h<9; ++h)
                    check(int8_t(field(dut.row_max,8*h,8)) == ready_rows.front().maximum[h],"max mismatch");
                ++row_checks;
            }
            if (dut.score_free) {
                ready_rows.pop_front();
                ++released;
            }
            if (dut.den_valid) {
                check(!den_rows.empty(),"unexpected den row");
                for (int h=0; h<9; ++h)
                    check(field(dut.den,17*h,17) == den_rows.front().sums[h],"den omitted or repeated key");
                ++den_checks;
                den_rows.pop_front();
            }
            if (dut.div_valid) div_expected.emplace_back(clock.edge+18,dut.div_sum);
            check(bool(dut.div_out) == (!div_expected.empty() && div_expected.front().first==clock.edge),
                  "division latency");
            if (dut.div_out) {
                const auto [k,r] = normalization(div_expected.front().second);
                check(dut.div_power == k && dut.div_recip == r,"division value");
                div_expected.pop_front();
                ++divide_count;
            }
        }
        clock.rising();
    }

    template<class Predicate> void until(Predicate done,const char* what) {
        clock.settle();
        for (int i=0; i<4000 && !done(); ++i) tick();
        check(done(),what);
    }

    void clear() {
        dut.clear = true;
        tick();
        dut.clear = false;
        position=0;
        outputs.clear();
        ready_rows.clear();
        den_rows.clear();
        div_expected.clear();
        tick();
        check(dut.score_ready && !dut.exp_valid && !dut.pv_ok && !dut.div_out,"clear leaked valid state");
    }

    void load() {
        dut.rst_n=0;
        tick();
        dut.rst_n=1;
        dut.lut_wr_valid=1;
        for (unsigned word=0; word<288; ++word) {
            dut.lut_wr_index=word;
            dut.lut_wr_data=0;
            for (unsigned i=0; i<4; ++i) dut.lut_wr_data |= exp_code((word%32)*4+i) << (8*i);
            tick();
        }
        dut.lut_wr_valid=0;
    }

    void issue(const Row& row) {
        until([&]{return dut.score_ready;},"score ownership");
        outputs.push_back(row);
        ready_rows.push_back(row);
        den_rows.push_back(row);
        dut.token=row.token;
        dut.qk_valid=1;
        dut.reserve=1;
        for (unsigned k=0; k<(row.keys+63)/64*64; ++k) {
            dut.block_index=k/64;
            dut.col=k%64;
            dut.scores[0]=dut.scores[1]=dut.scores[2]=0;
            for (int h=0; h<9; ++h)
                dut.scores[h/4] |= unsigned(uint8_t(k < row.keys ? score(row.token,k,h) : 127)) << (8*(h%4));
            tick();
            dut.reserve=0;
        }
        dut.qk_valid=0;
    }

    void check_pv(const Row& row) {
        until([&]{return dut.pv_ok;},"pv normalization available");
        check(dut.pv_token==row.token,"pv row tag");
        for (int h=0; h<9; ++h) {
            const auto [k,r] = normalization(row.sums[h]);
            check(field(dut.power,5*h,5)==k && field(dut.recip,17*h,17)==r,"pv normalization values");
        }
    }

    void free_pv() {
        dut.pv_free=1;
        tick();
        dut.pv_free=0;
        until([&]{return !dut.pv_ok;},"pv normalization released");
    }

    void run() {
        load();
        for (const unsigned length : {1u,63u,64u,65u,511u,512u}) {
            dut.previous=length-1;
            dut.exp_ready=0;
            const Row row(0,length);
            issue(row);
            if (length>32)
                until([&]{return dut.queued==32 && dut.reserved==0;},"FIFO did not fill");
            dut.exp_ready=1;
            check_pv(row);
            free_pv();
            until([&]{return outputs.empty();},"attention output");
        }
        dut.previous=62;
        const Row first(0,63), second(1,64), third(2,65), fourth(3,66);
        issue(first);
        check_pv(first);
        issue(second);
        until([&]{return outputs.empty();},"second row E consumed while first owns normalization");
        check_pv(first);
        free_pv();
        check_pv(second);
        free_pv();
        issue(third);
        check_pv(third);
        issue(fourth);
        free_pv();
        check_pv(fourth);
        free_pv();
        until([&]{return outputs.empty();},"fourth row E consumed");
        check(max_used==32 && full_cycles && output_rows==10 && den_checks==10 && released==10,
              "attention coverage");

        dut.previous=64;
        dut.exp_ready=0;
        issue(Row(0,65));
        until([&]{return dut.queued==32;},"pending exponentials before clear");
        clear();
        dut.exp_ready=1;
        issue(Row(0,65));
        until([&]{return dut.den_valid;},"pending denominator before clear");
        for (int i=0; i<8; ++i) tick();
        clear();
        issue(Row(0,65));
        check_pv(Row(0,65));
        free_pv();
        until([&]{return outputs.empty();},"attention after clear");

        // The maximum key now contributes zero for all heads, including key 0.
        dut.previous=0;
        dut.lut_wr_valid=1;
        dut.lut_wr_data=0;
        for (unsigned head=0; head<9; ++head) {
            dut.lut_wr_index=32*head;
            tick();
        }
        dut.lut_wr_valid=0;
        Row damaged(0,1);
        damaged.e[0].fill(0);
        damaged.sums.fill(0);
        issue(damaged);
        check_pv(damaged);
        free_pv();
        check(outputs.empty() && den_rows.empty(),"damaged row did not retire");

        for (unsigned sum=0; sum<131072; ++sum) {
            // The next division loads on the edge that delivers the previous quotient.
            dut.div_sum=sum;
            dut.div_valid=1;
            tick();
            dut.div_valid=0;
            for (int step=1; step<18; ++step) {
                check(!dut.div_ready,"divider ready while busy");
                tick();
            }
            check(dut.div_ready,"divider not ready with its result");
        }
        until([&]{return div_expected.empty();},"divider exhaustiveness");
        check(divide_count==131072,"division sample count");
        std::cout << "PASS 5E-04/05/09/11 zero-LUT and softmax rows=10 max_PV_E_FIFO=" << max_used
                  << " full_cycles=" << full_cycles << " DIV_LAT=18 denominators=" << divide_count
                  << " clear=E_FIFO,divider\n";
    }
};
}

int main() {
    try {
        Bench bench;
        bench.run();
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        return 1;
    }
}

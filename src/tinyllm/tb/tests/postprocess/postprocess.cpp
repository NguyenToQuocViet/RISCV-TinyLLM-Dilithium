#include "Vpostprocess_tb.h"
#include "../../sim/clock.hpp"

#include <algorithm>
#include <array>
#include <cstdlib>
#include <deque>
#include <iostream>
#include <vector>

namespace {
constexpr int q = 5, k = 6, v = 7, qk = 8, pv = 9, o = 10, gate = 12, up = 13, down = 14, head = 15;
constexpr int coef_latency = 8, lane_latency = 11, rope_latency = 19;
// Edges from a handshake to the coefficient request and to the release of its storage.
constexpr int request_latency = 4, release_latency = 5, product_latency = 9;
constexpr int p = coef_latency + lane_latency;

struct Coef { int mul, shift; };
Coef factor(int index, int layer) {
    const int shift = index%7 == 0 ? -7 : index%7 == 1 ? 51 : 18 + (index+layer)%16;
    return {32768 + (index*17 + layer*19)%32768, shift};
}

uint32_t word(int index, int layer) {
    if (index >= 5824 && index < 6112) return 0x864233e1 ^ (index*13 + layer*57);
    auto [mul, shift] = factor(index,layer);
    return (uint32_t(shift) << 25) | unsigned(mul);
}

int64_t rne(int64_t value, unsigned shift) {
    const auto mag = uint64_t(std::abs(value));
    const uint64_t denominator = uint64_t{1}<<shift;
    auto quotient = mag / denominator;
    const auto remainder = mag % denominator;
    if (remainder*2 > denominator || (remainder*2 == denominator && quotient%2)) ++quotient;
    return value < 0 ? -int64_t(quotient) : int64_t(quotient);
}

int recip(int lane, int token) { return 66000 + lane*3201 + token*17; }
int power(int lane) { return 12 + lane; }

template<class Bus>
void set(Bus& bus, unsigned offset, unsigned width, unsigned value) {
    for (unsigned i = 0; i < width; ++i) {
        const auto bit = uint32_t{1} << ((offset+i)%32);
        auto& limb = bus[(offset+i)/32];
        if (value & (uint32_t{1}<<i)) limb |= bit;
        else limb &= ~bit;
    }
}

template<class Bus>
unsigned get(const Bus& bus, unsigned offset, unsigned width) {
    unsigned value = 0;
    for (unsigned i = 0; i < width; ++i)
        value |= ((bus[(offset+i)/32] >> ((offset+i)%32)) & 1u) << i;
    return value;
}

struct Item {
    int op, layer, split, token, index, col;
    int mask = 511;
    unsigned tag() const { return layer<<22 | op<<18 | split<<17 | token<<8 | index; }
    int acc(int lane) const {
        const std::array<int,9> values{1, -1, 524288, -524288, 536870911, -536870912, 2143, -9314, 0};
        return op == pv ? (lane&1 ? -251 : 238) * (col+1) : values[(col+lane)%9];
    }
    int segment(int lane) const { return split ? index*3 + lane/3 : index; }
    int cf_index(int lane) const {
        if (op == qk) return 5760 + lane;
        if (op == pv) return 5184 + lane*64 + col;
        if (op == head) return (index%16)*192 + (lane/3)*64 + col;
        const int base = op == q ? 0 : op == k ? 576 : op == v ? 768 : op == o ? 960 :
                         op == gate ? 1536 : op == up ? 3072 : 4608;
        return base + 64*segment(lane) + col;
    }
    int normalized(int lane) const { return int(rne(int64_t(acc(lane))*recip(lane,token),power(lane))); }
    int expected(int lane) const {
        const auto [mul, shift] = factor(cf_index(lane),layer);
        const auto value = rne(int64_t(op == pv ? normalized(lane) : acc(lane))*mul,std::clamp(shift,18,33));
        int bits = op == o || op == down ? 16 : op == pv || op == gate || op == up ? 12 : 8;
        return int(std::clamp<int64_t>(value,-(1<<(bits-1)),(1<<(bits-1))-1));
    }
    bool rope() const { return op == q || op == k; }
    bool output() const { return op != qk && op != head && (!rope() || col%2); }
    int extra() const { return rope() ? rope_latency : op == v || op == pv ? 0 : op == head || op == qk ? 1 : 6; }
};

struct Event { Item item; uint64_t when; };
struct Read { uint64_t when; unsigned banks; int lm; };

class Test {
public:
    Clock<Vpostprocess_tb> clock;
    Vpostprocess_tb& dut = clock.dut;
    std::deque<Event> sats, pvs, frees, products;
    std::deque<Read> reads;
    std::vector<Event> results;
    std::deque<Item> outputs;
    unsigned lut_words = 0, sats_seen = 0, high_water = 0, overlaps = 0, halves = 0, lms = 0;
    bool second = false;
    uint64_t residual_take = 0;
    bool residual_taken = false;
    int copy_layer = 0;

    Test() {
        dut.rst_n = 0;
        dut.half_ok = 3;
        dut.half_layer = 32;
        dut.lm_written = 48;
        dut.branch_ready = 1;
        dut.copy_allowed = 1;
        dut.count = 10;
        clock.rising();
        dut.rst_n = 1;
    }

    void norm(int layer, int t) {
        for (int i = 0; i < 7; ++i) dut.pv_norm[i] = 0;
        set(dut.pv_norm,212,1,1);
        set(dut.pv_norm,207,5,layer);
        set(dut.pv_norm,198,9,t);
        for (int lane = 0; lane < 9; ++lane) {
            set(dut.pv_norm,45+17*lane,17,recip(lane,t));
            set(dut.pv_norm,5*lane,5,power(lane));
        }
    }

    bool tick(const Item* in = nullptr) {
        dut.drn_valid = in != nullptr;
        if (in) {
            dut.drn_tag = in->tag();
            dut.drn_mask = in->mask;
            dut.drn_col = in->col;
            for (int lane = 0; lane < 9; ++lane)
                dut.sums[lane] = uint32_t(in->acc(lane));
        }
        clock.settle();
        const uint64_t now = clock.edge;
        bool take = in && dut.drn_ready;
        if (take) {
            check(!residual_taken || now-residual_take > 5, "entry taken while the sat codes are in use");
            residual_taken = in->op == o || in->op == down || in->op == gate || in->op == up;
            residual_take = now;
            const unsigned num = in->op == qk || in->op == head ? 0 : in->op == pv ? 9 : in->split ? 3 : 1;
            reads.push_back({now+request_latency,num,in->op == head ? (in->index%16)*64+in->col : -1});
            if (in->op == up) {
                reads.push_back({now+request_latency+1,num,-1});
                products.push_back({*in,now+product_latency});
            }
            check(dut.pv_free == (in->op == pv && in->col == 63), "PV handoff");
            sats.push_back({*in, now+p});
            if (in->op == pv) pvs.push_back({*in, now+coef_latency+5});
            if (in->output()) results.push_back({*in, now+p+in->extra()});
            if ((in->op == head && in->col == 63 && (3*(in->index+1))%16 <= 2) ||
                (in->op == down && in->col == 63 && in->index == 8 && in->token == 9))
                frees.push_back({*in,now+release_latency});
        }
        const bool reading = !reads.empty() && reads.front().when == now;
        const int lm_address = reading ? reads.front().lm : -1;
        if (!dut.copying)
            check(unsigned(__builtin_popcount(dut.coef_en)) == (reading ? reads.front().banks : 0),
                  "coefficient bank count");
        check(dut.lm_rd_valid == (lm_address >= 0), "LM read select");
        if (dut.lm_rd_valid) check(int(dut.lm_rd_addr) == lm_address, "LM read address");
        if (reading) reads.pop_front();
        check(dut.prod_valid == (!products.empty() && products.front().when == now),
              "product coefficient valid");
        if (dut.prod_valid) {
            const auto item = products.front().item;
            products.pop_front();
            for (int g = 0; g < 3; ++g) {
                const auto [mul, shift] = factor(7360+item.segment(g*3)*64+item.col,item.layer);
                const unsigned expected = mul | ((std::clamp(shift,20,27)-20)<<16);
                check(((dut.prod >> (19*g)) & 524287) == expected, "product coefficient");
            }
        }
        check(dut.sat_valid == (!sats.empty() && sats.front().when == now), "fixed sat latency");
        if (dut.sat_valid) {
            Item item = sats.front().item;
            sats.pop_front();
            ++sats_seen;
            check(dut.sat_tag == item.tag() && dut.sat_mask == item.mask && dut.sat_col == item.col, "sat metadata");
            for (int lane = 0; lane < 9; ++lane) {
                const auto actual = int16_t(get(dut.sat_data,16*lane,16));
                check(actual == item.expected(lane), "sat data at op " + std::to_string(item.op) +
                      " col " + std::to_string(item.col) + " lane " + std::to_string(lane) +
                      " actual " + std::to_string(actual) + " expected " + std::to_string(item.expected(lane)));
            }
        }
        if (!pvs.empty() && pvs.front().when == now) {
            const auto item = pvs.front().item;
            pvs.pop_front();
            for (int lane = 0; lane < 9; ++lane)
                check(int32_t(dut.normalized[lane]) == item.normalized(lane), "PV first RNE");
        }
        auto done = std::find_if(results.begin(), results.end(), [now](const Event& e){return e.when == now;});
        check(dut.result_valid == (done != results.end()), "result edge");
        check(dut.out_valid == !outputs.empty(), "FIFO output visibility");
        if (dut.out_valid) {
            const auto item = outputs.front();
            check(dut.out_tag == item.tag() && dut.out_col == item.col, "FIFO head stability and order");
            if (item.op == pv) {
                check(dut.write_valid && dut.write_mask == item.mask, "PV write");
                for (int m=0; m<9; ++m)
                    check(get(dut.write_k,11*m,11) == unsigned(64*m+item.col) &&
                          get(dut.write_t,9*m,9) == unsigned(item.token), "context write coordinates");
            }
            if (!dut.block_dest) {
                if (!item.rope() || second) outputs.pop_front();
                if (item.rope()) second = !second;
            }
        }
        if (done != results.end()) {
            outputs.push_back(done->item);
            results.erase(done);
        }
        const bool free = !frees.empty() && frees.front().when == now;
        check((dut.half_free || dut.lm_free) == free, "coefficient storage release edge");
        if (free) {
            const auto& item = frees.front().item;
            check(dut.half_free == (item.op == down), "half vs LM free");
            if (dut.half_free) {
                ++halves;
                check(dut.half_free_layer == item.layer, "released half layer");
            } else ++lms;
            frees.pop_front();
        }
        if (dut.lut_wr_valid) {
            check(dut.lut_wr_index == lut_words && dut.lut_wr_data == word(5824+lut_words,copy_layer),
                  "LUT copy order and data");
            ++lut_words;
        }
        high_water = std::max(high_water,unsigned(dut.queued+dut.in_flight));
        overlaps += dut.returned_both;
        clock.rising();
        return take;
    }

    void idle(int cycles) { while (cycles--) tick(); }

    void send(Item item) {
        for (int i = 0; i < 512; ++i) if (tick(&item)) return;
        throw std::runtime_error("timeout on drn");
    }

    void copy(int layer) {
        copy_layer = layer;
        lut_words = 0;
        dut.copy_layer = layer;
        dut.copy_valid = 1;
        clock.settle();
        check(dut.copy_ready, "copy acceptance");
        tick();
        dut.copy_valid = 0;
        Item early{v,layer,0,0,0,0};
        for (int cycle = 0; cycle < 320; ++cycle) check(!tick(&early), "decoder item taken before copy");
        check(lut_words == 288 && dut.scale_ok && dut.scale_layer == layer, "copy completed");
        for (int i = 0; i < 25; ++i) {
            const auto index = i < 21 ? 5760+i : 7298+i-21;
            check(dut.scale_data[i] == word(index,layer), "copied register data");
        }
    }

    void abort(bool reset) {
        dut.block_dest = 1;
        send(Item{v,copy_layer,1,0,0,0});
        idle(p+5);
        send(Item{v,copy_layer,1,0,0,1});
        // Kill a valid reconstructed product and reset a valid rounded result.
        idle(p-(reset ? 2 : 3));
        dut.kill = !reset;
        dut.rst_n = !reset;
        dut.drn_valid = 0;
        clock.settle();
        check(!dut.out_valid && !dut.sat_valid && !dut.collect_valid, "abort suppresses output");
        clock.rising();
        sats.clear();
        outputs.clear();
        results.clear();
        reads.clear();
        dut.rst_n = 1;
        dut.kill = 0;
        dut.block_dest = 0;
        idle(p+5);
        check(!dut.scale_ok, "abort clears scale");
        copy(copy_layer);
        send(Item{v,copy_layer,1,0,2,12});
        idle(p+5);
    }
};
}

int main() {
    try {
        Test test;
        test.copy(0);
        test.dut.block_dest = 1;
        for (int col = 0; col < 32; ++col) test.send(Item{v,0,1,0,0,col,73});
        Item held{v,0,1,0,0,32,73};
        for (int i = 0; i < 40; ++i) check(!test.tick(&held), "took item with all slots held");
        test.dut.block_dest = 0;
        test.send(held);
        test.idle(2*p+32);
        check(test.high_water == 32, "output FIFO was never full");
        std::cout << "PASS output FIFO admission and stable head at 32 occupied entries\n";

        test.send(Item{q,0,0,0,0,0});
        test.send(Item{q,0,0,0,0,1});
        test.idle(rope_latency-1);
        test.send(Item{q,0,0,0,0,2});
        test.send(Item{q,0,0,0,0,3});
        test.send(Item{v,0,0,0,0,1});
        test.idle(p+5);
        check(test.overlaps > 0, "did not return both FIFO and no-FIFO entries");
        std::cout << "PASS branch latency switch, RoPE pair and simultaneous FIFO/discard returns\n";

        for (int op : {qk,o,gate,up,down})
            for (int col : {0,1,2,33,63})
                for (int split : {0,1})
                    test.send(Item{op,0,split,9,op == down ? (split ? 1 : 8) : 2,col});
        test.idle(p+10);
        check(test.halves == 1, "down did not release coefficient half");

        test.dut.lm_written = 1;
        for (int col : {0,31,63}) test.send(Item{head,31,1,9,4,col});
        Item lm_wait{head,31,1,9,5,0};
        check(!test.tick(&lm_wait),"LM read before next block was written");
        test.dut.lm_written = 48;
        for (int index : {5,10,15,16,255})
            for (int col : {0,1,63}) test.send(Item{head,31,1,9,index,col});
        test.idle(p+10);
        check(test.lms == 4, "LM releases across the ring");
        std::cout << "PASS split/common coefficient banks, up product, down half and LM ring release\n";

        test.send(Item{v,0,1,0,0,0});
        test.copy(1);
        std::cout << "PASS two layers of 25 scale words and 288 LUT words, older bank read still in flight\n";
        test.norm(0,7);
        Item pv_item{pv,1,1,7,0,0};
        check(!test.tick(&pv_item), "accepted wrong PV layer");
        test.norm(1,6);
        check(!test.tick(&pv_item), "accepted wrong PV token");
        test.norm(1,7);
        for (int col = 0; col < 64; ++col) {
            const Item item{pv,1,1,7,0,col};
            check(test.tick(&item), "PV must take one item per edge with the destination ready");
        }
        test.idle(coef_latency);
        test.norm(1,8);
        test.send(Item{pv,1,1,8,0,0});
        test.idle(p+5);
        test.abort(false);
        test.abort(true);
        std::cout << "PASS PV normalization handoff and reset/kill with held output credits\n";
        std::cout << "PASS postprocess COEF_LAT=" << coef_latency
                  << " PP_LANE_LAT=" << lane_latency << " saturation=" << test.sats_seen
                  << " high_water=" << test.high_water << " simultaneous_returns=" << test.overlaps << "\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << "\n";
        return 1;
    }
}

#include "Vmatmul_tb.h"
#include "../../sim/clock.hpp"

#include <algorithm>
#include <array>
#include <deque>
#include <iostream>
#include <optional>
#include <vector>

namespace {
constexpr int q = 5, v = 7, qk = 8, pv = 9, down = 14, head = 15;

struct Op {
    int code, layer, first, count, k, keys, span, seed;
    bool split() const { return count <= 3 || code == head; }
    int rows() const {
        if (!split() || code == qk || code == pv) return 511;
        const int group = (1 << (code == head ? 1 : count)) - 1;
        return group * 73;
    }
    std::array<uint32_t,3> encoded() const {
        std::array<uint32_t,3> value{unsigned(code),0,0};
        for (auto [bits, field] : {std::pair{5, layer}, {1, int(split())}, {9, rows()},
                                   {9, first}, {10, count}, {11, k}, {10, keys}, {5, 0}, {9, span}})
        {
            value[2] = (value[2] << bits) | (value[1] >> (32-bits));
            value[1] = (value[1] << bits) | (value[0] >> (32-bits));
            value[0] = (value[0] << bits) | field;
        }
        return value;
    }
    int tiles() const { return span * (split() ? 1 : (count+8)/9); }
};

int activation(const Op& op, int token, int row, int k) {
    if (op.code == pv) return 255 - (k*29 + row*11 + op.seed) % 180;
    if (op.code == qk) return (token*71 + row*47 + k*19 + op.seed) % 256 - 128;
    if (!k) return -2048;
    if (k == 1) return 2047;
    if (k == 2) return 1;
    return (token*83 + k*177 + op.seed*13) % 4096 - 2048;
}

int weight(const Op& op, int tile, int row, int k, int col) {
    if (op.code == qk || op.code == pv) {
        if (op.code == qk && tile*64+col >= op.keys) return 0;
        int addr = op.code == qk ? tile*64+k : 512+k;
        return (addr*31 + col*13 + (row/3)*67 + op.seed*7) % 256 - 128;
    }
    const int physical = op.split() ? tile*3 + row/3 : tile;
    if (!col) return 0;
    if (col == 1) return k <= 2 ? 127 : 0;
    if (!k) return -128;
    if (k == 1) return 127;
    return (physical*11 + k*97 + col*17 + op.seed*23) % 256 - 128;
}

struct Column {
    unsigned tag, mask;
    int col;
    std::array<int, 9> sums{};
};

void append(std::deque<Column>& expected, const Op& op) {
    for (int tile = 0; tile < op.span; ++tile)
        for (int block = 0; block < (op.split() ? 1 : (op.count+8)/9); ++block) {
            const int token = op.first+9*block;
            const int mask = op.split() ? op.rows() : (1 << std::min(9, op.count-9*block))-1;
            const unsigned tag = (op.layer<<22)|(op.code<<18)|(op.split()<<17)|(token<<8)|tile;
            for (int col = 0; col < 64; ++col) {
                Column result{tag, unsigned(mask), col};
                for (int row = 0; row < 9; ++row) if (mask & (1<<row)) {
                    int t = token + (op.split() ? row%3 : row);
                    if (op.code == pv || op.code == qk) t = token;
                    for (int k = 0; k < op.k; ++k)
                        result.sums[row] += activation(op,t,row,k)*weight(op,tile,row,k,col);
                }
                expected.push_back(result);
            }
        }
}

class Test {
public:
    Clock<Vmatmul_tb> clock;
    Vmatmul_tb& dut = clock.dut;
    std::deque<Column> expected;
    std::deque<uint64_t> roots, caps, writes;
    std::array<int,8> events{};
    int h = 0, d, depth;
    int count = 0;
    int held_banks = 0;
    bool stalled_drain = false;
    std::optional<uint64_t> last_cap, last_finish;
    std::optional<Op> configuration;

    Test(int d, int depth) : d(d), depth(depth) {
        dut.rst_n = 0;
        for (int cycle = 0; cycle < 4; ++cycle) clock.rising();
        dut.rst_n = 1;
        dut.drn_ready = 1;
        clock.settle();
        h = dut.read_latency;
    }

    void tick() {
        clock.settle();
        const auto now = clock.edge;
        ++events[dut.array_event];
        if (dut.array_event == 1 || dut.array_event == 7) roots.push_back(now+h);
        if (dut.left_cap) {
            caps.push_back(now+d);
            for (int col = 0; col < 64; ++col) writes.push_back(now+d+5+col);
        }
        check(bool(dut.left_valid) == due(roots), "reservation to left edge");
        check(bool(dut.capture) == due(caps), "left to P capture edge");
        check(bool(dut.push) == due(writes), "capture to drain column edge");
        check(!dut.w_take || dut.act_a_valid, "W consumed without activation");
        check(!stalled_drain || dut.drn_valid, "drain valid dropped while blocked");
        stalled_drain = dut.drn_valid && !dut.drn_ready;
        if (dut.drn_valid) {
            check(!expected.empty(), "unexpected drain item");
            const auto& item = expected.front();
            check(dut.tag == item.tag && dut.mask == item.mask && dut.col == item.col,
                  "tag, mask or column at edge " + std::to_string(now));
            for (int row = 0; row < 9; ++row) if (item.mask & (1<<row)) {
                check(int32_t(dut.sums[row]) == item.sums[row],
                      "S30 mismatch at col " + std::to_string(dut.col) + " row " + std::to_string(row) +
                      " actual " + std::to_string(int32_t(dut.sums[row])) + " expected " +
                      std::to_string(item.sums[row]) + " edge " + std::to_string(now));
            }
            if (dut.drn_ready) {
                ++count;
                if (dut.col == 63) --held_banks;
                expected.pop_front();
            }
        }
        clock.rising();
    }

    void run(const std::vector<Op>& ops, bool stall) {
        for (const auto& op : ops) append(expected, op);
        int next = 0, issued = 0, finished = 0;
        const int start_count = count;
        uint64_t pv_first = 0;
        for (int cycle = 0; cycle < 550000; ++cycle) {
            dut.mm_valid = next < int(ops.size());
            if (dut.mm_valid) drive(ops[next]);
            const auto& op = ops[finished < int(ops.size()) ? finished : ops.size()-1];
            dut.pattern = op.seed;
            dut.block_a = stall && cycle%31 == 3;
            dut.block_w = stall && cycle%23 == 2;
            dut.exp_valid = !stall || cycle%9 != 0;
            for (int word = 0; word < 3; ++word) dut.exp_data[word] = 0;
            for (int row = 0; row < 9; ++row)
                dut.exp_data[row/4] |= unsigned(activation(op,op.first,row,issued)) << (8*(row%4));
            clock.settle();
            dut.drn_ready = !stall || !(dut.drn_valid && dut.col == 63 && cycle%850 < 760);
            clock.settle();
            const auto event = dut.array_event;
            const auto now = clock.edge;
            bool finish = issued == op.tiles()*op.k;
            bool cap = finish || (issued != 0 && issued % op.k == 0);
            const bool retry = !op.split() && (issued/op.k)%((op.count+8)/9) != 0;
            const bool change = configuration && (configuration->split() != op.split() ||
                                                   configuration->rows() != op.rows());
            int expected_event = 0;
            if (next > finished) {   // Accepted on an earlier edge.
                if (change && last_finish && now-*last_finish < unsigned(h+d+69)) expected_event = 6;
                else if (cap && ((last_cap && now-*last_cap < 64) ||
                                 (op.code == pv && now-pv_first < 64))) expected_event = 5;
                else if (cap && held_banks == depth/64) expected_event = 3;
                else if (finish) expected_event = 7;
                else if (op.code != qk && op.code != pv && dut.block_w && !retry) expected_event = 2;
                else if (op.code == pv && !dut.exp_valid) expected_event = 4;
                else if (op.code == pv || !dut.block_a) expected_event = 1;
            }
            check(event == expected_event,"array event priority at edge " + std::to_string(now) +
                  " expected " + std::to_string(expected_event) + " got " + std::to_string(event));
            if (event == 1 || event == 7) {
                configuration = op;
                if (cap) {
                    ++held_banks;
                    last_cap = now;
                }
                if (finish) last_finish = now;
            }
            if (dut.mm_ready && dut.mm_valid) ++next;
            if (event == 1 && op.code == pv && issued == 0) pv_first = now;
            if (event == 1 && op.code == pv) check(dut.exp_ready && dut.kv_rd_valid, "E and V handshake");
            if (op.code == pv && (!dut.exp_valid || event != 1))
                check(!dut.kv_rd_valid, "PV read without E");
            tick();
            if (event == 1) ++issued;
            if (event == 7) {
                check(issued == op.tiles()*op.k, "wrong number of MAC steps");
                if (op.code == pv) check(now-pv_first >= 64, "short PV finish distance");
                issued = 0;
                ++finished;
            }
            if (finished == int(ops.size()) && expected.empty()) {
                check(next == finished && roots.empty() && caps.empty() && writes.empty(), "pending work");
                std::cout << "PASS matmul " << count-start_count << " columns";
                for (const auto& entry : ops) std::cout << " op=" << entry.code << " C=" << entry.count
                    << " K=" << entry.k << " L=" << entry.keys << " span=" << entry.span;
                std::cout << "\n";
                return;
            }
        }
        throw std::runtime_error("matrix campaign exceeded edge budget");
    }

    void abort(bool after_capture, bool reset) {
        Op op{v,0,0,3,128,0,1,17};
        append(expected,op);
        dut.mm_valid = 1;
        drive(op);
        dut.pattern = op.seed;
        dut.block_a = 0;
        dut.block_w = 0;
        dut.drn_ready = 0;
        tick();
        dut.mm_valid = 0;
        for (int i = 0; after_capture && i < 170; ++i) tick();
        expected.clear();
        caps.clear();
        writes.clear();
        roots.clear();
        held_banks = 0;
        stalled_drain = false;
        last_cap.reset();
        last_finish.reset();
        configuration.reset();
        dut.rst_n = !reset;
        dut.kill = !reset;
        clock.settle();
        check(!dut.array_event && !dut.drn_valid && !dut.push, "activity at abort");
        clock.rising();
        dut.kill = 0;
        dut.rst_n = 1;
        dut.drn_ready = 1;
        for (int i = 0; i < 100; ++i) tick();
        run({Op{v,1,0,1,576,0,1,83}}, false);
        std::cout << "PASS matmul " << (reset ? "reset" : "kill") << " and restart\n";
    }

private:
    void drive(const Op& op) {
        const auto words = op.encoded();
        for (int w = 0; w < 3; ++w) dut.mm[w] = words[w];
    }

    bool due(std::deque<uint64_t>& edges) {
        if (edges.empty() || edges.front() != clock.edge) return false;
        edges.pop_front();
        return true;
    }
};
}

int main(int argc, char** argv) {
    try {
        check(argc == 3, "expected D and FIFO depth");
        Test test(std::stoi(argv[1]),std::stoi(argv[2]));
        for (int c : {1,3,4,9,10})
            test.run({Op{v,2,0,c,576,0,c<=3 ? 1 : 3,43}}, c==10);
        test.run({Op{down,2,0,10,1536,0,9,49}}, false);
        test.run({Op{head,31,9,1,576,0,256,11}}, false);
        test.run({Op{v,2,0,1,576,0,1,13}, Op{v,2,0,1,576,0,1,15},
                  Op{v,2,0,3,576,0,1,17}, Op{q,2,0,4,576,0,9,19}}, true);
        for (int l : {1,63,64,65,512}) {
            test.run({Op{qk,3,7,1,64,l,(l+63)/64,72}}, true);
            test.run({Op{pv,3,7,1,l,l,1,77}}, true);
        }
        test.abort(false,false);
        test.abort(true,false);
        test.abort(true,true);
        for (int event = 1; event <= 7; ++event)
            check(test.events[event] > 0, "missing event " + std::to_string(event));
        std::cout << "PASS matmul H=" << test.h << " D=" << test.d << " depth=" << test.depth << " events";
        for (int event = 1; event <= 7; ++event) std::cout << " " << test.events[event];
        std::cout << "\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << "\n";
        return 1;
    }
}

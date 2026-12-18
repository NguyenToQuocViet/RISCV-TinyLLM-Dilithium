#include "Vfifo_tb.h"
#include "../../sim/clock.hpp"

#include <algorithm>
#include <array>
#include <deque>
#include <iostream>

void fixed_latency() {
    struct Item {
        uint32_t data;
        bool drop;
        uint64_t due;
    };
    Clock<Vfifo_tb> clock;
    auto& dut = clock.dut;
    std::deque<Item> in_flight, completed;
    unsigned next = 0, accepted = 0, returned = 0, blocked = 0;
    auto step = [&](bool request, bool ready, bool reset = false, bool kill = false) {
        const bool running = !reset && !kill;
        dut.rst_n = !reset;
        dut.kill = kill;
        dut.issue_valid = request;
        dut.done_ready = ready;
        dut.issue_data = next * 0x1bd39ca7u;
        dut.issue_drop = next % 7 == 4;
        if (!running) {
            check(!in_flight.empty() || clock.edge == 0, "cancellation must have outstanding data");
            in_flight.clear();
            completed.clear();
        }
        clock.settle();
        const auto edge = " at edge " + std::to_string(clock.edge);
        const bool expect_ready = running && in_flight.size() + completed.size() < 6;
        check(dut.issue_ready == expect_ready, "reservation readiness" + edge);
        check(dut.done_valid == !completed.empty(), "fixed FIFO valid" + edge);
        if (!completed.empty()) {
            check(dut.done_data == completed.front().data, "fixed FIFO order/data" + edge);
            if (ready) {
                completed.pop_front();
                ++returned;
            }
        }
        if (running && !in_flight.empty() && in_flight.front().due == clock.edge) {
            if (!in_flight.front().drop) {
                completed.push_back(in_flight.front());
            }
            in_flight.pop_front();
        }
        if (running && request && expect_ready) {
            ++next;
            ++accepted;
            in_flight.push_back({dut.issue_data, bool(dut.issue_drop), clock.edge + 3});
        }
        if (running && request && !expect_ready) ++blocked;
        clock.rising();
    };
    step(false, false, true);
    for (int i = 0; i < 14; ++i) step(true, i >= 12);
    for (int i = 0; i < 25; ++i) step(i % 5 != 2, i % 6 != 0);
    for (int i = 0; i < 12; ++i) step(false, true);
    for (bool reset : {true, false}) {
        step(true, false);
        step(true, false);
        step(true, false, reset, !reset);
        for (int i = 0; i < 5; ++i) step(false, true);
        step(true, false);
        for (int i = 0; i < 6; ++i) step(false, true);
    }
    check(accepted > returned && returned > 10 && blocked > 4, "fixed FIFO campaign coverage");
    std::cout << "PASS fixed FIFO: " << accepted << " issued, " << returned
              << " taken, " << blocked << " blocked, LAT=3 depth=6, discard, reset and kill\n";
}

uint32_t lane_bits(const VlWide<9>& bits, unsigned lane) {
    const unsigned bit = lane * 30;
    uint64_t value = bits[bit / 32];
    if (bit / 32 + 1 < 9) value |= uint64_t(bits[bit / 32 + 1]) << 32;
    return (value >> (bit % 32)) & 0x3fffffffu;
}

void drain(unsigned banks) {
    struct Tile {
        unsigned id;
        unsigned written = 0, taken = 0;
        std::array<uint64_t, 64> available{};
    };
    auto tag = [](unsigned id) {
        return ((id * 3726311u) ^ 0x714895cu) & 0x7ffffffu;
    };
    auto mask = [](unsigned id) { return ((id * 49u) ^ 0x157u) & 511u; };
    auto pattern = [](unsigned id, unsigned column) {
        return (id * 393988119u + column * 998749313u) & 0x3fffffffu;
    };

    Clock<Vfifo_tb> clock;
    auto& dut = clock.dut;
    std::deque<Tile> tiles;
    unsigned id = 0, consumed = 0, held_at_last = 0, blocked = 0;
    uint64_t next_output = 0;
    auto step = [&](bool request, bool write, bool ready, bool reset = false, bool kill = false) {
        const bool running = !reset && !kill;
        dut.rst_n = !reset;
        dut.kill = kill;
        if (!running) {
            check(clock.edge == 0 || (!tiles.empty() && tiles.front().taken < 64),
                  "reset/kill must clear a held bank");
            tiles.clear();
            next_output = 0;
        }

        dut.reserve_valid = request;
        dut.reserve_tag = tag(id);
        dut.reserve_mask = mask(id);
        dut.drn_ready = ready;
        auto writing = std::find_if(tiles.begin(), tiles.end(),
                                    [](const Tile& tile) { return tile.written < 64; });
        dut.col_valid = write && writing != tiles.end();
        if (dut.col_valid) dut.col_pattern = pattern(writing->id, writing->written);
        clock.settle();

        const auto edge = " at edge " + std::to_string(clock.edge);
        const bool reserve_ready = running && tiles.size() < banks;
        check(dut.reserve_ready == reserve_ready, "bank reservation readiness" + edge);
        bool take = false;
        if (!tiles.empty()) {
            const auto& head = tiles.front();
            const bool available = head.written > head.taken &&
                clock.edge >= std::max(head.available[head.taken], next_output);
            check(dut.drn_valid == available, "drain valid/prefetch" + edge);
            if (available) {
                check(dut.drn_col == head.taken && dut.drn_last == (head.taken == 63) &&
                      dut.drn_tag == tag(head.id) && dut.drn_mask == mask(head.id), "drain header" + edge);
                for (unsigned lane = 0; lane < 9; ++lane)
                    check(lane_bits(dut.drn_data, lane) ==
                          ((pattern(head.id, head.taken) + lane * 49999991u) & 0x3fffffffu),
                          "drain lane " + std::to_string(lane) + edge);
                take = ready;
                if (!ready && head.taken == 63 && request && !reserve_ready) ++held_at_last;
            }
        } else check(!dut.drn_valid, "empty drain valid" + edge);
        if (dut.col_valid) {
            writing->available[writing->written] = clock.edge + 2;
            ++writing->written;
        }
        if (take) {
            next_output = clock.edge + 1;
            if (++tiles.front().taken == 64) {
                tiles.pop_front();
                ++consumed;
            }
        }
        if (request && reserve_ready) tiles.push_back({id++});
        if (request && running && !reserve_ready) ++blocked;
        clock.rising();
    };

    step(false, false, false, true);
    for (unsigned bank = 0; bank < banks; ++bank) step(true, false, false);
    step(true, false, false);
    for (int i = 0; i < 70; ++i) {
        const bool stall_last = !tiles.empty() && tiles.front().taken == 63;
        step(true, true, !stall_last);
    }
    for (int i = 0; i < 5; ++i) step(true, true, false);
    step(true, true, true);       // Releases the bank, but cannot reserve it on this edge.
    step(true, true, true);       // The continuously asserted request can now reserve it.
    for (unsigned i = 0; i < 64 * (banks + 1) + 64; ++i)
        step(false, i % 13 != 3, i % 11 != 3);
    check(tiles.empty() && consumed == banks + 1 && held_at_last >= 5 && blocked > 60,
          "drain campaign must cross bank boundary and stall at column 63");
    for (bool reset : {true, false}) {
        step(true, false, false);
        for (int i = 0; i < 8; ++i) step(false, true, false);
        step(true, true, true, reset, !reset);
        step(true, false, true);
        for (int i = 0; i < 67; ++i) step(false, true, true);
    }
    check(tiles.empty() && consumed == banks + 3, "reset/kill must permit reuse");
    std::cout << "PASS drain FIFO: banks=" << banks << ", " << consumed << " complete tiles, "
              << held_at_last << " blocked edges at column 63, ordered 270-bit columns/masks/tags, reset and kill\n";
}

int main(int argc, char** argv) {
    try {
        check(argc == 2, "expected bank count");
        fixed_latency();
        drain(std::stoul(argv[1]));
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

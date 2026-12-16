#include "Vddr_sample.h"
#include "ddr.hpp"

#include <sstream>

namespace {
constexpr unsigned limit = 8192;

template<class Port>
void drive_word(Port& port, const Word& word) {
    for (unsigned i = 0; i < word.size(); i += 4) {
        port[i / 4] = uint32_t(word[i]) | uint32_t(word[i + 1]) << 8 |
                      uint32_t(word[i + 2]) << 16 | uint32_t(word[i + 3]) << 24;
    }
}

Word sample_word(const VlWide<16>& port) {
    Word word;
    for (unsigned i = 0; i < word.size(); ++i) word[i] = uint8_t(port[i / 4] >> (8 * (i % 4)));
    return word;
}

Word write_word(unsigned tx, unsigned beat) {
    Word word;
    for (unsigned i = 0; i < word.size(); ++i) word[i] = uint8_t(41 * tx + 73 * beat + i);
    return word;
}

void legal(const Request& req, const std::string& where) {
    check(req.address % beat_bytes == 0, "ADDR_ALIGN" + where);
    check(req.beats >= 1 && req.beats <= 64 && req.address < (uint64_t{1} << 31),
          "ADDR_RANGE" + where);
    check((req.address & 4095) + req.beats * beat_bytes <= 4096, "ADDR_4K" + where);
}

struct ReadDebt {
    Request req;
    unsigned id, started, transferred = 0;
};

struct WriteDebt {
    unsigned id, completed;
};

struct Source {
    std::deque<ReadDebt> rd;
    std::deque<WriteDebt> wr;
    std::map<uint32_t, Word> written;
    unsigned ar_count = 0, r_count = 0, b_count = 0, w_count = 0, aw_count = 0;
    unsigned expected_ar = 0, expected_writes = 0;
    unsigned aw_edge = 0, first_w_edge = 0, last_w_edge = 0, w_beat = 0;
    unsigned wr_tx = 0;
    unsigned fault_count = 0, first_fault = 0, r_codes = 0, b_codes = 0;
    unsigned ar_max = 0, b_max = 0;
    unsigned write_next = 0;
    unsigned order_mask = 0;
    unsigned ar_after_error = 0, w_after_error = 0;
    unsigned first_r_delta = 0, first_b_delta = 0;
    unsigned min_r_delta = limit, min_b_delta = limit;
    std::array<unsigned, 5> stalls{};

    bool draining() const { return first_fault != 0; }

    bool done() const {
        return ar_count == expected_ar && b_count == expected_writes && rd.empty() &&
               wr.empty() && !aw_edge && !last_w_edge && !w_beat;
    }

    void fault(unsigned n, unsigned code, unsigned& codes) {
        if (code) {
            ++fault_count;
            if (!first_fault) first_fault = n;
            codes |= 1u << code;
        }
    }

    void response_read(const Response& observed, const Word& word, unsigned n,
                       const std::optional<Word>& probe, const std::string& where) {
        check(!rd.empty(), "R_EARLY_OR_EXTRA" + where);
        auto& debt = rd.front();
        check(n > debt.started, "R_EARLY" + where);
        const unsigned delta = n - debt.started;
        if (!r_count) first_r_delta = delta;
        min_r_delta = std::min(min_r_delta, delta);
        check(observed.tx == debt.id && observed.beat == debt.transferred,
              "R_ORDER" + where + " expected_tx=" + std::to_string(debt.id) +
              " observed_tx=" + std::to_string(observed.tx));
        check(observed.last == (debt.transferred + 1 == debt.req.beats), "R_LAST" + where);
        const auto address = debt.req.address + beat_bytes * debt.transferred;
        for (unsigned i = 0; i < word.size(); ++i) {
            const uint8_t expected = probe ? (*probe)[i] : written.count(address)
                                      ? written.at(address)[i] : uint8_t(7 + 29 * (address + i));
            check(word[i] == expected, "R_BYTE" + where + " address=" +
                  std::to_string(address + i) + " expected=" + std::to_string(expected) +
                  " actual=" + std::to_string(word[i]));
        }
        fault(n, observed.code, r_codes);
        ++r_count;
        if (++debt.transferred == debt.req.beats) rd.pop_front();
    }

    void response_write(const Response& observed, unsigned n, const std::string& where) {
        check(!wr.empty(), "B_EARLY_OR_EXTRA" + where);
        auto debt = wr.front();
        check(n > debt.completed, "B_EARLY" + where);
        const unsigned delta = n - debt.completed;
        if (!b_count) first_b_delta = delta;
        min_b_delta = std::min(min_b_delta, delta);
        check(observed.tx == debt.id, "B_ORDER" + where + " expected_tx=" +
              std::to_string(debt.id) + " observed_tx=" + std::to_string(observed.tx));
        ++b_count;
        fault(n, observed.code, b_codes);
        wr.pop_front();
    }
};

std::optional<Word> probe_word(const std::string& text) {
    if (text == "-") return std::nullopt;
    check(text.size() == 2 * beat_bytes, "invalid probe word");
    Word word;
    for (unsigned i = 0; i < word.size(); ++i)
        word[i] = std::stoul(text.substr(2 * i, 2), nullptr, 16);
    return word;
}

void run(Clock<Vddr_sample>& clock, Ddr& ddr, const std::string& scenario,
         uint32_t probe_addr, const std::optional<Word>& probe) {
    auto& dut = clock.dut;
    Source source;
    const bool reset_test = scenario == "reset";
    const bool replay = scenario == "replay";
    const bool drain = scenario == "drain";
    const bool matrix_errors = scenario == "response-codes";
    const bool order_aw = scenario == "aw-first";
    const bool order_w = scenario == "w-first";
    const bool order_same = scenario == "same-edge";
    const bool writes_only = order_aw || order_w || order_same || scenario.rfind("w-", 0) == 0 ||
                             scenario.rfind("b-", 0) == 0;
    const unsigned initial_reads = probe ? 1 : writes_only ? 0 : matrix_errors ? 3 : 2;
    const unsigned writes = probe ? 0 : matrix_errors ? 3 : drain || replay || reset_test ||
                                      scenario == "b-reorder" ? 2 : writes_only ? 1 : 0;
    const bool readback = order_aw || order_w || order_same || replay || reset_test;
    unsigned idle = 0, reset_debt = 0;
    bool first_epoch = reset_test;
    bool selected_read = false;
    bool selected_write = false;
    for (unsigned n = 0; n <= limit; ++n) {
        const bool reset = n == 0 || (reset_test && n == 5);
        const auto where = " edge=" + std::to_string(n);
        source.expected_ar = initial_reads + readback;
        source.expected_writes = writes;
        const bool may_select = !drain || !source.draining();
        const unsigned fire_before_drive = dut.fire;
        std::optional<Request> ar, aw;
        std::optional<WriteBeat> w;
        if (n > 0 && source.ar_count < initial_reads && (may_select || selected_read)) {
            ar = Request{probe ? probe_addr : source.ar_count == 0 ? 0xf80u :
                         0x1000u + (source.ar_count - 1) * beat_bytes,
                         (probe || source.ar_count != 0) ? 1u : 2u};
            selected_read = true;
            if (scenario == "page-cross") ar->address = 0xfc0;
            if (scenario == "unaligned") ++ar->address;
        } else if (readback && !first_epoch && source.b_count == writes &&
                   source.ar_count == initial_reads && source.wr_tx == writes) {
            ar = Request{0x2000, 2};
        }
        const bool further_write_available = drain && source.wr_tx == writes;
        if (n > 0 && (source.wr_tx < writes || further_write_available) &&
            (may_select || selected_write)) {
            selected_write = true;
            const auto address = 0x2000 + source.wr_tx * beat_bytes * 2;
            const unsigned delay_aw = order_w ? 3 : 0;
            const unsigned delay_w = order_aw ? 2 : 0;
            if (!source.aw_edge && n > source.write_next + delay_aw) aw = Request{address, 2};
            if (!source.last_w_edge && n > source.write_next + delay_w) {
                const bool last = source.w_beat == 1;
                w = WriteBeat{write_word(source.wr_tx, source.w_beat),
                              (scenario == "w-missing-last" || scenario == "w-early-last") ?
                                  scenario == "w-early-last" : last};
                if (order_same && source.w_beat == 0) w->last = true;
                if (order_same && aw) aw->beats = 1;
            }
        }

        dut.rst_n = !reset;
        dut.mem_rd_req_valid = ar.has_value();
        dut.mem_rd_req_addr = ar ? ar->address : 0;
        dut.mem_rd_req_len = ar ? ar->beats - 1 : 0;
        dut.mem_rd_req_ready = !ddr.schedule.blocked('a', n) && source.rd.size() < 8;
        dut.mem_wr_req_valid = aw.has_value();
        dut.mem_wr_req_addr = aw ? aw->address : 0;
        dut.mem_wr_req_len = aw ? aw->beats - 1 : 0;
        dut.mem_wr_req_ready = !ddr.schedule.blocked('h', n) && source.wr.size() < 2;
        dut.mem_wr_valid = w.has_value();
        dut.mem_wr_last = w && w->last;
        dut.mem_wr_ready = !ddr.schedule.blocked('w', n);
        if (w) drive_word(dut.mem_wr_data, w->data);
        ddr.drive(n, ar, aw);
        dut.mem_rd_ready = !ddr.schedule.blocked('x', n);
        dut.mem_wr_resp_ready = !ddr.schedule.blocked('y', n);
        dut.mem_rd_valid = ddr.r.has_value();
        dut.mem_rd_last = ddr.r && ddr.r->last;
        dut.mem_rd_err = ddr.r ? ddr.r->code : 0;
        if (ddr.r) drive_word(dut.mem_rd_data, ddr.r->data);
        dut.mem_wr_resp_valid = ddr.b.has_value();
        dut.mem_wr_resp_err = ddr.b ? ddr.b->code : 0;

        clock.settle();
        const std::array valid{dut.mem_rd_req_valid, dut.mem_wr_req_valid, dut.mem_wr_valid,
                               dut.mem_rd_valid, dut.mem_wr_resp_valid};
        const std::array ready{dut.mem_rd_req_ready, dut.mem_wr_req_ready, dut.mem_wr_ready,
                               dut.mem_rd_ready, dut.mem_wr_resp_ready};
        unsigned f = 0;
        for (unsigned i = 0; i < valid.size(); ++i) {
            f |= unsigned(!reset && valid[i] && ready[i]) << i;
            source.stalls[i] += !reset && valid[i] && !ready[i];
        }
        check(dut.fire == fire_before_drive, "registered fire changed before edge" + where);
        clock.tick();
        check(dut.fire == f, "sampled handshake mismatch" + where);

        if (reset) {
            if (n != 0) {
                reset_debt = source.rd.size() + source.wr.size();
                check(reset_debt >= 2 && !ddr.empty() && fire_before_drive != 0,
                      "reset did not cancel live transactions after a live edge");
                first_epoch = false;
            }
            selected_read = false;
            selected_write = false;
            source = Source{};
        } else {
            if (f) std::cout << "edge=" << n << " fire=" << f
                             << " ar=" << dut.mem_rd_req_addr << '/' << unsigned(dut.mem_rd_req_len)
                             << " aw=" << dut.mem_wr_req_addr << '/' << unsigned(dut.mem_wr_req_len)
                             << " r_tx=" << (ddr.r ? int(ddr.r->tx) : -1)
                             << " r_last=" << unsigned(dut.mem_rd_last)
                             << " r_err=" << unsigned(dut.mem_rd_err)
                             << " b_tx=" << (ddr.b ? int(ddr.b->tx) : -1)
                             << " b_err=" << unsigned(dut.mem_wr_resp_err) << std::endl;
            if (f & 8) source.response_read(*ddr.r, sample_word(dut.mem_rd_data), n, probe, where);
            if (f & 16) source.response_write(*ddr.b, n, where);
            if (f & 1) {
                const Request sampled{dut.mem_rd_req_addr, unsigned(dut.mem_rd_req_len) + 1};
                legal(sampled, where);
                selected_read = false;
                source.ar_after_error += source.draining();
                source.rd.push_back({sampled, source.ar_count++, n});
                source.ar_max = std::max(source.ar_max, unsigned(source.rd.size()));
                check(source.rd.size() <= 8, "RD_LIMIT" + where);
            }
            if (f & 2) {
                legal({dut.mem_wr_req_addr, unsigned(dut.mem_wr_req_len) + 1}, where);
                source.aw_edge = n;
                ++source.aw_count;
            }
            if (f & 4) {
                source.w_after_error += source.draining();
                if (!source.w_beat) source.first_w_edge = n;
                if (dut.mem_wr_last) source.last_w_edge = n;
                ++source.w_beat;
                ++source.w_count;
            }
            if (source.aw_edge && source.last_w_edge) {
                const unsigned bit = source.aw_edge < source.first_w_edge ? 1 :
                                     source.aw_edge > source.first_w_edge ? 2 : 4;
                source.order_mask |= bit;
                // Independent expected bytes for subsequent bus reads.
                for (unsigned i = 0; i < source.w_beat; ++i)
                    source.written[0x2000 + source.wr_tx * beat_bytes * 2 + i * beat_bytes] =
                        write_word(source.wr_tx, i);
                source.wr.push_back({source.wr_tx++, n});
                source.b_max = std::max(source.b_max, unsigned(source.wr.size()));
                check(source.wr.size() <= 2, "WR_LIMIT" + where);
                selected_write = false;
                source.aw_edge = source.first_w_edge = source.last_w_edge = source.w_beat = 0;
                source.write_next = n;
            }
        }
        ddr.commit(reset, f, ar, aw, w);
        if (reset_test && n == 5)
            check(ddr.empty() && ddr.memory.load(0x2000 + beat_bytes) == write_word(0, 1),
                  "reset must clear bus queues and preserve bytes");
        if (!first_epoch && source.done() && ddr.empty()) {
            if (++idle == 4) break;
        } else {
            idle = 0;
        }
        check(n < limit, "timeout" + where + " rd=" + std::to_string(source.rd.size()) +
              " wr=" + std::to_string(source.wr.size()));
    }
    if (order_aw) check(source.order_mask == 1, "AW-first order did not hit");
    if (order_w) check(source.order_mask == 2, "W-first order did not hit");
    if (order_same) check(source.order_mask == 4, "simultaneous order did not hit");
    if (scenario == "read-order")
        check(source.r_count == 3 && source.min_r_delta == 1, "read timing or beat count");
    if (writes_only && readback)
        check(source.first_b_delta == 1 && source.r_count == 2, "write timing/readback");
    if (drain)
        check(source.fault_count == 2 && source.b_count == 2 && source.r_count == 3 &&
              source.ar_after_error == 1 && source.w_after_error == 1,
              "drain did not retire all committed work");
    if (matrix_errors) check(source.r_codes == 14 && source.b_codes == 14, "missing response codes");
    if (reset_test) check(reset_debt > 0 && source.r_count > 0, "reset recovery was not exercised");
    for (const auto& fault : ddr.schedule.faults) check(fault.used, "scheduled fault did not fire");
    std::cout << "AR=" << source.ar_count << " R=" << source.r_count << " AW=" << source.aw_count
              << " W=" << source.w_count << " B=" << source.b_count
              << " max_read_debt=" << source.ar_max << " max_write_debt=" << source.b_max
              << " first_r_delay=" << source.first_r_delta << " first_b_delay=" << source.first_b_delta
              << " errors=" << source.fault_count << " first_error=" << source.first_fault
              << " ar_after_error=" << source.ar_after_error << " w_after_error=" << source.w_after_error
              << " reset_debt=" << reset_debt << " order_mask=" << source.order_mask << " stalls=";
    for (auto count : source.stalls) std::cout << count << ',';
    std::cout << " last_edge=" << clock.edge - 1 << '\n';
    if (probe) std::cout << "matched_ddr_bytes=" << beat_bytes << " addr=" << probe_addr << '\n';
}
}

int main(int argc, char** argv) {
    if (argc != 7) return 2;
    try {
        auto schedule = Schedule(argv[2]);
        Ddr ddr(schedule, argv[3]);
        Clock<Vddr_sample> clock(argv[4]);
        run(clock, ddr, argv[1], std::stoul(argv[5]), probe_word(argv[6]));
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

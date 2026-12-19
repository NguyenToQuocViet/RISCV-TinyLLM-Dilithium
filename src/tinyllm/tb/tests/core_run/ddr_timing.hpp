#pragma once

#include "../../sim/ddr.hpp"

#include <iostream>

inline constexpr Ddr::ReadTiming s2[] = {{70, 300}, {85, 150}, {90, 30}, {90, 300}};

class ReadTimingAudit {
    struct Burst {
        uint64_t accepted;
        uint32_t address;
        unsigned beats;
        unsigned beat = 0;
    };
    unsigned latency;
    std::deque<Burst> pending;
    unsigned short_requests = 0, long_requests = 0, stalls = 0, peak = 0;

public:
    explicit ReadTimingAudit(unsigned expected_latency) : latency(expected_latency) {}

    template<class Port>
    void sample(const Port& d, uint64_t cycle, const Ddr* image = nullptr) {
        if (d.mem_rd_valid && d.mem_rd_ready) {
            check(!pending.empty(), "read response without accepted request");
            auto& req = pending.front();
            if (!req.beat)
                check(cycle - req.accepted == latency, "S2 first-beat latency mismatch");
            if (image) {
                check(Ddr::sample_word(d.mem_rd_data) == image->readback(req.address + 64*req.beat),
                      "calibration read data out of order");
            }
            const bool last = ++req.beat == req.beats;
            check(bool(d.mem_rd_last) == last, "S2 read last mismatch");
            if (last) {
                long_requests += req.beats == 64;
                short_requests += req.beats < 64;
                pending.pop_front();
            }
        }
        if (d.mem_rd_req_valid) {
            if (d.mem_rd_req_ready) {
                pending.push_back({cycle, d.mem_rd_req_addr, 1u+d.mem_rd_req_len});
                peak = std::max(peak, unsigned(pending.size()));
                check(peak <= Ddr::read_limit, "S2 outstanding reads exceeded");
            } else {
                ++stalls;
            }
        }
    }

    void report() const {
        check(pending.empty() && long_requests, "S2 audit incomplete");
        std::cout << "latency_cycles=" << latency << " long_requests=" << long_requests
                  << " short_requests=" << short_requests << " rd_ready_wait=" << stalls
                  << " rd_outstanding_peak=" << peak << std::endl;
    }
};

inline void calibrate_ddr(const char* image) {
    struct Port {
        bool rst_n = true;
        bool mem_rd_req_valid = true, mem_rd_req_ready = false;
        uint32_t mem_rd_req_addr = 65536;
        unsigned mem_rd_req_len = 63;
        bool mem_rd_ready = true, mem_rd_valid = false, mem_rd_last = false;
        uint8_t mem_rd_err = 0;
        std::array<uint32_t,16> mem_rd_data{};
        bool mem_wr_req_ready = false, mem_wr_ready = false, mem_wr_resp_valid = false;
        unsigned mem_wr_resp_err = 0;
        bool mem_wr_resp_ready = true, mem_wr_req_valid = false, mem_wr_valid = false;
        uint32_t mem_wr_req_addr = 0;
        unsigned mem_wr_req_len = 0;
        bool mem_wr_last = false;
        std::array<uint32_t,16> mem_wr_data{};
    };
    Ddr ddr(image, 65536);
    for (const auto timing : s2) {
        Port d;
        // Distinguish every beat and request in a rotating 16-page window.
        for (unsigned i=0; i<16*64; ++i) {
            Ddr::Word word{};
            word[0] = i & 255;
            word[1] = i >> 8;
            ddr.initialize(d.mem_rd_req_addr + 64*i, word);
        }
        ddr.set_read_timing(timing);
        ReadTimingAudit audit(timing.latency);
        unsigned count = 0;
        for (uint64_t cycle=0; cycle<11000 || !ddr.idle(); ++cycle) {
            check(cycle < 12000, "calibration drain timeout");
            d.mem_rd_req_valid = cycle < 11000;
            ddr.drive(d, {});
            audit.sample(d, cycle, &ddr);
            count += cycle >= 1000 && cycle < 11000 && d.mem_rd_valid && d.mem_rd_ready;
            ddr.commit(d);
            if (d.mem_rd_req_valid && d.mem_rd_req_ready)
                d.mem_rd_req_addr = 65536 + ((d.mem_rd_req_addr - 65536 + 4096) % 65536);
        }
        check(count == 100*timing.percent, "S2 sustained bandwidth mismatch");
        std::cout << "6D-01 rate=" << timing.percent << " window=10000 beats=" << count << ' ';
        audit.report();
    }
}

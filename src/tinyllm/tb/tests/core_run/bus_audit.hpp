#pragma once

#include "../../sim/ddr.hpp"

#include <map>
#include <tuple>

struct Burst {
    uint32_t addr;
    unsigned beats;

    bool operator==(const Burst& other) const { return addr == other.addr && beats == other.beats; }
    bool operator<(const Burst& other) const {
        return std::tie(addr, beats) < std::tie(other.addr, other.beats);
    }
};

inline void split_bursts(std::vector<Burst>& bursts, uint32_t addr, unsigned bytes) {
    while (bytes) {
        const unsigned span = std::min(bytes, 4096 - (addr % 4096));
        bursts.push_back({addr, span / 64});
        addr += span;
        bytes -= span;
    }
}

inline std::ostream& operator<<(std::ostream& out, const Burst& burst) {
    return out << "{addr=" << burst.addr << ",len=" << burst.beats-1 << '}';
}

struct BusAudit {
    struct Read {
        Burst req;
        unsigned beat = 0;
    };
    std::deque<Read> pending;
    std::vector<Burst> reads, write_addresses;
    std::vector<unsigned> write_lengths;
    unsigned written = 0, replies = 0, rd_peak = 0, wr_peak = 0;
    bool data_first = false, address_first = false;
    unsigned read_stalls = 0, address_stalls = 0, data_stalls = 0, reply_stalls = 0;
    std::optional<Burst> held_read, held_address;
    std::optional<std::pair<Ddr::Word, bool>> held_data;

    void sample(const Vcore_run_tb& d) {
        const Burst read{d.mem_rd_req_addr, 1u+d.mem_rd_req_len};
        const Burst write{d.mem_wr_req_addr, 1u+d.mem_wr_req_len};
        const bool reading = d.mem_rd_req_valid && d.mem_rd_req_ready;
        const bool addressing = d.mem_wr_req_valid && d.mem_wr_req_ready;
        const bool writing = d.mem_wr_valid && d.mem_wr_ready;

        if (held_read) check(d.mem_rd_req_valid && *held_read == read, "stalled read address changed");
        if (held_address) check(d.mem_wr_req_valid && *held_address == write, "stalled write address changed");
        held_read.reset();
        held_address.reset();
        if (d.mem_rd_req_valid && !reading) {
            held_read = read;
            ++read_stalls;
        }
        if (d.mem_wr_req_valid && !addressing) {
            held_address = write;
            ++address_stalls;
        }

        if (held_data || (d.mem_wr_valid && !writing)) {
            const auto payload = std::make_pair(Ddr::sample_word(d.mem_wr_data), bool(d.mem_wr_last));
            if (held_data) check(d.mem_wr_valid && *held_data == payload, "stalled write data changed");
            held_data.reset();
            if (d.mem_wr_valid && !writing) {
                held_data = payload;
                ++data_stalls;
            }
        }

        if (d.mem_rd_valid && d.mem_rd_ready) {
            check(!pending.empty(), "read beat with no accepted address");
            auto& head = pending.front();
            const bool last = ++head.beat == head.req.beats;
            check(last == bool(d.mem_rd_last), "read last at wrong beat");
            if (last) pending.pop_front();
        }
        if (reading) {
            reads.push_back(read);
            pending.push_back({read});
        }
        if (pending.size() > rd_peak) rd_peak = pending.size();

        if (d.mem_wr_resp_valid && d.mem_wr_resp_ready) {
            check(replies < write_addresses.size() && replies < write_lengths.size(),
                  "write response before address and all data");
            check(write_addresses[replies].beats == write_lengths[replies], "write burst length");
            ++replies;
        }
        if (write_addresses.size() > replies && write_lengths.size() > replies && !d.mem_wr_resp_valid)
            ++reply_stalls;
        if (addressing) {
            data_first |= write_lengths.size() > write_addresses.size() ||
                          (write_lengths.size() == write_addresses.size() && written != 0);
            write_addresses.push_back(write);
        }
        if (writing) {
            address_first |= !addressing && !written && write_addresses.size() > write_lengths.size();
            ++written;
            if (d.mem_wr_last) {
                write_lengths.push_back(written);
                written = 0;
            }
        }
        const auto outstanding = std::max(write_addresses.size(), write_lengths.size()+(written != 0))-replies;
        if (outstanding > wr_peak) wr_peak = outstanding;
        check(rd_peak <= Ddr::read_limit && wr_peak <= Ddr::write_limit, "external outstanding limit");
    }

    void check_drained() const {
        check(pending.empty() && write_addresses.size() == replies && write_lengths.size() == replies &&
              !written && !held_read && !held_address && !held_data, "transactions left at completion");
    }
};

#pragma once

#include "clock.hpp"

#include <algorithm>
#include <array>
#include <deque>
#include <fstream>
#include <functional>
#include <optional>
#include <unordered_map>
#include <utility>
#include <vector>

// Model of the default core port from §0.2.4. The image is read-only on disk.
class Ddr {
public:
    static constexpr unsigned word_bytes = 64;
    static constexpr unsigned read_limit = 8;
    static constexpr unsigned write_limit = 2;
    using Word = std::array<uint8_t, word_bytes>;

    struct ReadTiming {
        unsigned percent;
        unsigned latency;
    };

    void set_read_timing(ReadTiming timing) {
        check(idle(), "DDR timing can only change on an idle bus");
        check(timing.percent && timing.percent <= 100 && timing.latency,
              "invalid DDR read timing");
        read_timing = timing;
        reserved_through = 0;
    }

    struct Gates {
        bool read_address = true;
        bool write_address = true;
        bool write_data = true;
        bool read_reply = true;
        bool write_reply = true;
    };

    struct ResponseCode {
        bool write;
        uint64_t transaction;
        unsigned beat;
    };
    using Error = std::function<uint8_t(ResponseCode)>;

    Ddr(const char* path, uint32_t load_address, Error error = {})
        : base(load_address), error_code(std::move(error)) {
        std::ifstream stream(path, std::ios::binary | std::ios::ate);
        check(bool(stream), "cannot open DDR image");
        const auto size = stream.tellg();
        check(base % word_bytes == 0 && size > 0 && size % word_bytes == 0 &&
              uint64_t(base) + uint64_t(size) <= address_limit, "DDR image range/alignment");
        image.resize(size);
        stream.seekg(0);
        check(bool(stream.read(reinterpret_cast<char*>(image.data()), size)), "short DDR image");
    }

    Word readback(uint32_t address) const {
        check(address % word_bytes == 0, "unaligned DDR readback");
        return load(address);
    }

    // Host initialization of a test region, without editing the image on disk.
    void initialize(uint32_t address, const Word& word) {
        check(idle() && address % word_bytes == 0 && address < address_limit,
              "DDR initialization requires an aligned address and idle bus");
        changes[address] = word;
    }

    bool idle() const {
        return reads.empty() && writes.empty() && write_data.empty() && replies.empty();
    }

    // Drive with clk low. After the DUT settles, commit from the signals
    // sampled for the rising edge, before evaluating that edge in the DUT.
    template <class Port>
    void drive(Port& port, const Gates& gates) {
        port.mem_rd_req_ready = gates.read_address && reads.size() < read_limit;
        if (read_timing) {
            const auto first = edge + read_timing->latency;
            port.mem_rd_req_ready &= read_slot(first) && slots(first+1) > reserved_through;
        }
        port.mem_wr_req_ready = gates.write_address && writes.size() + replies.size() < write_limit;
        port.mem_wr_ready = gates.write_data && write_data.size() < write_limit * 64;
        if (!read_response && gates.read_reply && !reads.empty() &&
            (!read_timing || (read_slot(edge) && slots(edge+1) >= reads.front().first_slot + reads.front().beat))) {
            const auto& request = reads.front();
            read_response = ReadResponse{load(request.address + request.beat * word_bytes),
                                         request.beat+1 == request.beats,
                                         code(false, request.id, request.beat)};
        }
        if (gates.write_reply && !replies.empty()) {
            write_response = true;
        }
        port.mem_rd_valid = read_response.has_value();
        port.mem_rd_last = read_response && read_response->last;
        port.mem_rd_err = read_response ? read_response->code : 0;
        drive_word(port.mem_rd_data, read_response ? read_response->data : Word{});
        port.mem_wr_resp_valid = write_response;
        port.mem_wr_resp_err = write_response ? replies.front() : 0;
    }

    template <class Port>
    void commit(const Port& port) {
        const auto cycle = edge++;

        if (!port.rst_n) {
            reads.clear();
            writes.clear();
            write_data.clear();
            replies.clear();
            read_response.reset();
            write_response = false;
            next_read = next_write = 0;
            reserved_through = 0;
            return;
        }
        if (port.mem_rd_valid && port.mem_rd_ready) {
            if (++reads.front().beat == reads.front().beats) {
                reads.pop_front();
            }
            read_response.reset();
        }
        if (port.mem_wr_resp_valid && port.mem_wr_resp_ready) {
            replies.pop_front();
            write_response = false;
        }
        if (port.mem_rd_req_valid && port.mem_rd_req_ready) {
            auto req = request(port.mem_rd_req_addr, port.mem_rd_req_len, next_read++);
            if (read_timing) {
                // Reserve consecutive eligible slots, including the first beat.
                req.first_slot = slots(cycle + read_timing->latency + 1);
                reserved_through = req.first_slot + req.beats - 1;
            }
            reads.push_back(req);
        }
        if (port.mem_wr_req_valid && port.mem_wr_req_ready) {
            writes.push_back(request(port.mem_wr_req_addr, port.mem_wr_req_len, next_write++));
        }
        if (port.mem_wr_valid && port.mem_wr_ready) {
            write_data.push_back({sample_word(port.mem_wr_data), bool(port.mem_wr_last)});
        }

        // Address and data arrive independently. Pair them in order by burst.
        while (!writes.empty() && !write_data.empty()) {
            auto& target = writes.front();
            const auto& word = write_data.front();
            const bool last = target.beat+1 == target.beats;
            check(word.last == last, "DDR write last disagrees with request length");
            changes[target.address + target.beat * word_bytes] = word.data;
            write_data.pop_front();
            ++target.beat;
            if (last) {
                replies.push_back(code(true, target.id, 0));
                writes.pop_front();
            }
        }
    }

    template <class Bus>
    static void drive_word(Bus& bus, const Word& word) {
        for (unsigned lane = 0; lane < word_bytes/4; ++lane) {
            bus[lane] = 0;
            for (unsigned byte = 0; byte < 4; ++byte) {
                bus[lane] |= uint32_t(word[4*lane+byte]) << (8*byte);
            }
        }
    }

    template <class Bus>
    static Word sample_word(const Bus& bus) {
        Word word{};
        for (unsigned i = 0; i < word_bytes; ++i) {
            word[i] = uint8_t(bus[i/4] >> (8*(i%4)));
        }
        return word;
    }

private:
    static constexpr uint64_t address_limit = uint64_t{1} << 31;

    struct Request {
        uint32_t address;
        unsigned beats;
        uint64_t id;
        unsigned beat = 0;
        uint64_t first_slot = 0;
    };

    struct WriteBeat {
        Word data;
        bool last;
    };

    struct ReadResponse {
        Word data;
        bool last;
        uint8_t code;
    };

    uint32_t base;
    Error error_code;
    std::vector<uint8_t> image;
    std::unordered_map<uint32_t, Word> changes;
    std::deque<Request> reads;
    std::deque<Request> writes;
    std::deque<WriteBeat> write_data;
    std::deque<uint8_t> replies;
    std::optional<ReadResponse> read_response;
    bool write_response = false;
    uint64_t next_read = 0;
    uint64_t next_write = 0;

    std::optional<ReadTiming> read_timing;
    uint64_t edge = 0;
    uint64_t reserved_through = 0;

    uint64_t slots(uint64_t cycles) const {
        return cycles * read_timing->percent / 100;
    }

    bool read_slot(uint64_t cycle) const {
        return slots(cycle+1) != slots(cycle);
    }

    uint8_t code(bool write, uint64_t id, unsigned beat) const {
        const auto response = error_code ? error_code({write, id, beat}) : 0;
        check(response <= 3, "DDR response code exceeds two bits");
        return response;
    }

    static Request request(uint32_t address, unsigned length, uint64_t id) {
        const unsigned bytes = (length+1) * word_bytes;
        check(address % word_bytes == 0 && (address % 4096) + bytes <= 4096 &&
              uint64_t(address) + bytes <= address_limit, "DDR burst range/alignment");
        return {address, length+1, id};
    }

    Word load(uint32_t address) const {
        if (const auto edited = changes.find(address); edited != changes.end()) {
            return edited->second;
        }
        Word word{};
        if (address >= base && uint64_t(address-base) + word_bytes <= image.size()) {
            std::copy_n(image.begin() + (address-base), word_bytes, word.begin());
        }
        return word;
    }
};

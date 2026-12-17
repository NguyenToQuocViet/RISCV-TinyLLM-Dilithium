#include "Vddr_sample.h"
#include "../../sim/ddr.hpp"

#include <iostream>
#include <string_view>

namespace {

constexpr unsigned read_address = 1;
constexpr unsigned write_address = 2;
constexpr unsigned write_data = 4;
constexpr unsigned read_reply = 8;
constexpr unsigned write_reply = 16;

struct Bus {
    Clock<Vddr_sample> clock;
    Vddr_sample& port = clock.dut;
    Ddr memory;

    Bus(const char* image, uint32_t base, Ddr::Error error = {}) : memory(image, base, error) {
        port.rst_n = 0;
        port.mem_rd_req_valid = 0;
        port.mem_rd_req_addr = 0;
        port.mem_rd_req_len = 0;
        port.mem_rd_ready = 1;
        port.mem_wr_req_valid = 0;
        port.mem_wr_req_addr = 0;
        port.mem_wr_req_len = 0;
        port.mem_wr_valid = 0;
        port.mem_wr_last = 0;
        Ddr::drive_word(port.mem_wr_data, {});
        port.mem_wr_resp_ready = 1;
        tick(0);
        port.rst_n = 1;
    }

    void tick(unsigned expected, Ddr::Gates gates = {}) {
        memory.drive(port, gates);
        clock.settle();
        memory.commit(port);
        clock.rising();
        const unsigned got = port.fire;
        if (got != expected) {
            throw std::runtime_error("edge " + std::to_string(clock.edge-1) + " handshakes " +
                                     std::to_string(got) + " expected " + std::to_string(expected));
        }
    }

    void request_read(uint32_t address, unsigned beats) {
        port.mem_rd_req_valid = 1;
        port.mem_rd_req_addr = address;
        port.mem_rd_req_len = beats - 1;
    }

    void request_write(uint32_t address, unsigned beats) {
        port.mem_wr_req_valid = 1;
        port.mem_wr_req_addr = address;
        port.mem_wr_req_len = beats - 1;
    }

    void send(const Ddr::Word& data, bool last) {
        port.mem_wr_valid = 1;
        port.mem_wr_last = last;
        Ddr::drive_word(port.mem_wr_data, data);
    }

    void expect_read(const Ddr::Word& data, bool last, unsigned error = 0) {
        // Compare individual byte lanes independently of the model's bus conversion.
        for (unsigned i = 0; i < data.size(); ++i) {
            const unsigned byte = (port.mem_rd_data[i >> 2] >> ((i & 3) * 8)) & 255;
            if (byte != data[i]) {
                throw std::runtime_error("read data mismatch at edge " +
                                         std::to_string(clock.edge-1) + " byte " + std::to_string(i));
            }
        }
        check(port.mem_rd_last == last, "read last mismatch");
        check(port.mem_rd_err == error, "read response code mismatch");
    }
};

Ddr::Word file_word(std::istream& file) {
    Ddr::Word word;
    if (!file.read(reinterpret_cast<char*>(word.data()), word.size())) {
        throw std::runtime_error("short image in test oracle");
    }
    return word;
}

void check_image_and_write(const char* image, uint32_t base, uint32_t descriptor, uint32_t size) {
    Bus bus(image, base);
    auto& port = bus.port;
    std::ifstream oracle(image, std::ios::binary | std::ios::ate);
    check(oracle.tellg() == size && size % 4096 == 0, "invalid image size");
    oracle.seekg(descriptor-base);
    const auto first = file_word(oracle);
    check(first[0] == 'T' && first[1] == 'L' && first[2] == 'L' && first[3] == 'M',
          "missing model descriptor at supplied address");
    oracle.seekg(0);

    // Queue two bursts at a time. Check the descriptor and every other byte
    // against sequential file reads, using the original image as the oracle.
    for (uint32_t offset = 0; offset < size; offset += 8192) {
        const bool second = size-offset > 4096;
        bus.request_read(base+offset, 64);
        bus.tick(read_address);
        if (second) {
            bus.request_read(base+offset+4096, 64);
        } else {
            port.mem_rd_req_valid = 0;
        }
        const unsigned beats = second ? 128 : 64;
        for (unsigned i = 0; i < beats; ++i) {
            bus.tick(read_reply | (second && i == 0 ? read_address : 0));
            bus.expect_read(file_word(oracle), i % 64 == 63);
            port.mem_rd_req_valid = 0;
        }
        bus.tick(0);
    }
    std::cout << "Checked image bytes=" << size << " bursts=" << size/4096
              << " descriptor_address=" << descriptor << '\n';

    const auto scratch = base+size;
    Ddr::Word a{}, b{}, c{};
    for (unsigned i = 0; i < a.size(); ++i) {
        a[i] = uint8_t(i * 3 + 13);
        b[i] = uint8_t(255 - i);
        c[i] = uint8_t(i ^ 0xa5);
    }
    const auto write_start = bus.clock.edge;
    bus.send(a, false);
    bus.tick(write_data);                     // data first
    port.mem_wr_valid = 0;
    bus.tick(0);
    bus.request_write(scratch, 2);
    bus.tick(write_address);
    bus.request_write(scratch+128, 1);
    bus.tick(write_address);                 // second address before its data
    port.mem_wr_req_valid = 0;
    bus.tick(0);                             // first burst still lacks last
    bus.send(b, true);
    bus.tick(write_data);
    port.mem_wr_valid = 0;
    bus.tick(write_reply);
    check(port.mem_wr_resp_err == 0, "first write failed");
    bus.tick(0);                             // no second reply before its data
    bus.send(c, true);
    bus.tick(write_data);
    port.mem_wr_valid = 0;
    bus.tick(write_reply);
    check(port.mem_wr_resp_err == 0, "second write failed");
    bus.tick(0);

    bus.request_read(scratch, 3);
    bus.tick(read_address);
    port.mem_rd_req_valid = 0;
    const std::array<Ddr::Word, 3> written{a, b, c};
    for (unsigned i = 0; i < written.size(); ++i) {
        bus.tick(read_reply);
        bus.expect_read(written[i], i+1 == written.size());
    }
    bus.tick(0);
    check(bus.memory.idle(), "DDR not idle after readback");
    std::cout << "PASS ddr-read-write: write address edges " << write_start+2 << ", " << write_start+3
              << "; data edges " << write_start << ", " << write_start+5 << ", " << write_start+8
              << "; response edges " << write_start+6 << ", " << write_start+9
              << "; 192 bytes read back at address " << scratch << '\n';
}

void check_stalls_and_error(const char* image, uint32_t base, uint32_t descriptor) {
    Bus bus(image, base, [](Ddr::ResponseCode word) {
        return !word.write && word.transaction == 0 && word.beat == 1 ? 2 : 0;
    });
    auto& port = bus.port;
    std::ifstream oracle(image, std::ios::binary);
    oracle.seekg(descriptor-base);
    const auto first = file_word(oracle);
    const auto second = file_word(oracle);
    const auto third = file_word(oracle);

    bus.request_read(descriptor, 2);
    Ddr::Gates gates;
    gates.read_address = false;
    for (unsigned i = 0; i < 3; ++i) {
        bus.tick(0, gates);
    }
    gates.read_address = true;
    bus.tick(read_address, gates);             // edge 4
    bus.request_read(descriptor+128, 1);
    bus.tick(read_address | read_reply, gates); // edge 5
    bus.expect_read(first, false);
    port.mem_rd_req_valid = 0;
    gates.read_reply = false;
    for (unsigned i = 0; i < 3; ++i) {
        bus.tick(0, gates);
    }
    gates.read_reply = true;
    bus.tick(read_reply, gates);               // edge 9
    bus.expect_read(second, true, 2);
    bus.tick(read_reply, gates);               // edge 10
    bus.expect_read(third, true);
    bus.tick(0);
    check(bus.memory.idle(), "accepted requests did not drain after error");
    std::cout << "PASS ddr-stalls-error: request stall edges 1-3, accepted 4/5, read beat at 5, "
                 "reply stalled 6-8, error 10b at 9, accepted second request drained at 10\n";
}

} // namespace

int main(int argc, char** argv) {
    try {
        check(argc == 6, "expected case, image, load address, descriptor address, image size");
        const std::string_view selector = argv[1];
        const auto base = std::stoul(argv[3]);
        const auto descriptor = std::stoul(argv[4]);
        const auto size = std::stoul(argv[5]);
        check(base <= descriptor && descriptor+4096 <= base+size && base+size+4096 <= (1ull << 31),
              "invalid addresses for DDR testcase");
        if (selector == "ddr-read-write") {
            check_image_and_write(argv[2], base, descriptor, size);
        } else if (selector == "ddr-stalls-error") {
            check_stalls_and_error(argv[2], base, descriptor);
        } else {
            throw std::runtime_error("unknown DDR testcase");
        }
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL DDR: " << error.what() << '\n';
        return 1;
    }
}

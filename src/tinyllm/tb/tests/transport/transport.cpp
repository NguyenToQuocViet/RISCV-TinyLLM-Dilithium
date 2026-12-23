#include "Vtransport_tb.h"
#include "../../sim/ddr.hpp"

#include <array>
#include <deque>
#include <iostream>
#include <string>

namespace {
constexpr uint32_t base = 0x10000;
constexpr uint32_t logits = 0x20000000;
constexpr unsigned vocabulary = 49152;

struct Image {
    std::vector<uint8_t> data;
    std::array<uint32_t,244> item{};
    explicit Image(const char* file) {
        std::ifstream stream(file, std::ios::binary | std::ios::ate);
        check(bool(stream), "image open");
        data.resize(stream.tellg());
        stream.seekg(0);
        check(bool(stream.read(reinterpret_cast<char*>(data.data()), data.size())), "image load");
        for (unsigned i = 0; i < item.size(); ++i) {
            const uint32_t start = base + 64 + 16*i;
            const auto kind = word(start) & 255;
            const auto layer = (word(start) >> 8) & 255;
            item[kind < 8 ? 8*layer+kind : 240+kind-8] = word(start+4);
        }
    }
    uint8_t byte(uint32_t addr) const { return data.at(addr-base); }
    uint32_t word(uint32_t addr) const {
        uint32_t result = 0;
        for (unsigned b = 0; b < 4; ++b) result |= uint32_t(byte(addr+b)) << (8*b);
        return result;
    }
};

using Burst = std::pair<uint32_t,unsigned>;
struct Bus {
    Clock<Vtransport_tb, 2000> clock;
    Vtransport_tb& p = clock.dut;
    const Image& image;
    unsigned error_read = ~0u, error_write = ~0u, error_code = 3, error_beat = 0;
    Ddr memory;
    Ddr::Gates gates;
    std::vector<Burst> reads, writes;
    std::vector<uint8_t> written;
    uint64_t rd_bytes = 0, wr_bytes = 0;
    unsigned done_pulses = 0, dma_pulses = 0, w_full_cycles = 0;
    unsigned descriptor_copies = 0;
    unsigned inject_read = 0, inject_write = 0;
    bool stress = false, lookup_due = false;
    unsigned lookup_index = 0;
    uint32_t desc_copy = 0, bad_word = ~0u, bad_data = 0;

    Bus(const char* file, const Image& oracle)
        : image(oracle), memory(file, base, [&](Ddr::ResponseCode code) {
            return (code.write ? code.transaction == error_write :
                   (code.transaction == error_read && code.beat == error_beat)) ?
                   uint8_t(error_code) : uint8_t(0);
        }) { reset(); }

    void step() {
        auto current_gates=gates;
        if (stress) {
            current_gates.read_address &= clock.edge%11!=3;
            current_gates.read_reply &= clock.edge%17!=4;
            current_gates.write_address &= clock.edge%13>2;
            current_gates.write_data &= clock.edge%9!=2;
        }
        memory.drive(p, current_gates);
        if (p.mem_rd_valid && inject_read) p.mem_rd_err = inject_read;
        if (p.mem_wr_resp_valid && inject_write) p.mem_wr_resp_err = inject_write;
        clock.settle();
        if (desc_copy && p.mem_rd_valid) {
            // The test relocates only the descriptor, keeping all model addresses.
            for (unsigned w = 0; w < 16; ++w) {
                const auto index = descriptor_copies * 16 + w;
                p.mem_rd_data[w] = index == bad_word ? bad_data : image.word(base + 4 * index);
            }
            clock.settle();
        }
        if (p.rst_n) {
            check(bool(p.page_valid)==lookup_due,"layer address table latency");
            if (lookup_due) check(p.page_addr==image.item[lookup_index],"layer address table lookup");
            lookup_due=p.lookup_valid;
            lookup_index=p.lookup_u;
            if (p.observe_kill) check(!p.kv_wr_valid,"late KV write on kill");
            if (p.mem_rd_req_valid && p.mem_rd_req_ready)
                reads.emplace_back(p.mem_rd_req_addr, 64*(p.mem_rd_req_len+1));
            if (p.mem_wr_req_valid && p.mem_wr_req_ready)
                writes.emplace_back(p.mem_wr_req_addr, 64*(p.mem_wr_req_len+1));
            if (p.mem_rd_ready && p.mem_rd_valid) {
                rd_bytes += 64;
                if (desc_copy) {
                    if (++descriptor_copies == 64) desc_copy = 0;
                }
            }
            if (p.mem_wr_ready && p.mem_wr_valid) {
                wr_bytes += 64;
                const auto word = Ddr::sample_word(p.mem_wr_data);
                written.insert(written.end(), word.begin(), word.end());
            }
            dma_pulses += p.dma_complete;
            w_full_cycles += p.write_buffer_full;
        }
        memory.commit(p);
        clock.rising();
        done_pulses += p.st_done;
    }
    void reset() {
        lookup_due = false;
        p.rst_n = 0;
        p.cmd_valid = p.tok_in_valid = p.tok_out_ready = p.err_clr = p.perf_req = 0;
        p.drive_emb_ready = 1;
        p.drive_emb_done = p.drive_mm_valid = p.drive_mm_ready = p.drive_arg_done = 0;
        p.drive_w_take = p.drive_w_repeat = p.drive_w_last_use = 0;
        p.drive_lm_free = p.drive_lm_rd_valid = p.drive_half_free = p.drive_logits_valid = 0;
        p.drive_record_rd_valid = p.drive_omega_rd_valid = p.drive_tau_rd_en = 0;
        p.drive_correction_rd_valid = p.drive_r192_rd_valid = p.drive_gamma_rd_valid = 0;
        p.drive_coef_rd_en = p.drive_silu_rd_en = p.drive_write_valid = 0;
        p.drive_act_a_valid = p.drive_act_b_valid = p.drive_collect_valid = p.drive_kv_rd_valid = 0;
        p.drive_attn_end = p.drive_layer_end = p.drive_drn_valid = p.drive_array_event = 0;
        step();
        p.rst_n = 1;
        step();
        check(p.cmd_ready && !p.st_busy && !p.st_err && !p.observe_model_ok, "reset");
    }
    template <typename Predicate>
    void until(Predicate goal, unsigned count, const char* name) {
        for (unsigned t = 0; !goal() && t < count; ++t) step();
        check(goal(), std::string(name) + " at edge " + std::to_string(clock.edge));
    }
    void command(bool load, unsigned prev, unsigned count, bool with_logits,
                 uint32_t address = base, uint32_t output = logits) {
        check(p.cmd_ready, "command while busy");
        p.cmd_load_desc = load;
        p.cmd_l_prev = prev;
        p.cmd_t = count;
        p.cmd_logits_en = with_logits;
        p.cmd_model_addr = address;
        p.cmd_logits_addr = output;
        p.cmd_valid = 1;
        step();
        p.cmd_valid = 0;
    }
    void error(unsigned code, unsigned op, uint32_t address = 0) {
        until([&]{return p.st_err;}, 5000, "error not delivered");
        check(p.st_err_code == code && p.st_err_op == op && p.st_err_addr == address,
              "error metadata");
        check(!p.st_busy && !p.cmd_ready && !p.st_done, "error status flags");
        p.err_clr = 1;
        step();
        p.err_clr = 0;
        check(p.cmd_ready && !p.st_err, "clear error");
    }
    void token(unsigned id) {
        until([&]{return p.tok_in_ready;}, 20000, "token ready");
        p.tok_in_id = id;
        p.tok_in_valid = 1;
        step();
        p.tok_in_valid = 0;
    }
    unsigned perf(unsigned index) {
        p.perf_index = index;
        p.perf_req = 1;
        step();
        p.perf_req = 0;
        step();
        check(p.perf_valid, "statistics read latency");
        return p.perf_data;
    }
};

uint8_t log_byte(unsigned n) { return uint8_t(n * 73 + n/192 * 19 + 33); }

void check_global(Bus& b) {
    auto& p = b.p;
    const auto addr = b.image.item[243];
    for (unsigned n = 0; n < 16384; ++n) {
        p.drive_omega_rd_valid = n < 32;
        p.drive_omega_rd_addr = n & 31;
        p.drive_tau_rd_en = n < 256 ? 3 : 0;
        p.drive_tau_rd_addr = ((n+1) << 9) | n;
        p.drive_correction_rd_valid = 1;
        p.drive_correction_rd_addr = n;
        p.drive_r192_rd_valid = n < 192;
        p.drive_r192_rd_addr = n;
        p.drive_gamma_rd_valid = n < 576;
        p.drive_gamma_rd_addr = n;
        b.step();
        check(p.observe_correction_q_valid && p.observe_correction_q_data ==
            ((b.image.word(addr+4*(384+n/16)) >> (2*(n%16))) & 3), "RoPE correction");
        if (n < 32)
            check(p.observe_omega_q_valid && p.observe_omega_q_data == b.image.word(addr+4*n), "Omega");
        if (n < 256) {
            const uint64_t lo = b.image.word(addr+4*(64+n));
            const uint64_t hi = b.image.word(addr+4*(65+n));
            check(p.observe_tau_q_en == 3 && p.observe_tau_q_data == (lo | (hi<<17)), "tau both ports");
        }
        if (n < 192) {
            const auto lo = b.image.word(addr+4*(1408+n));
            const auto hi = b.image.word(addr+4*(1409+n));
            check(p.observe_r192_q_valid && p.observe_r192_q_data == (lo | (hi<<14)), "R192 both banks");
        }
        if (n < 576)
            check(p.observe_gamma_q_valid && p.observe_gamma_q_data == b.image.word(addr+4*(1664+n)), "gamma");
    }
    p.drive_correction_rd_valid = 0;
    check(p.observe_final_scale == b.image.word(addr+2240*4)
          && p.observe_epsilon == b.image.word(addr+2241*4), "global scalars");
}

void get_record(Bus& b, unsigned t, unsigned id) {
    auto& p = b.p;
    const unsigned slot = t%2;
    b.until([&]{return p.observe_record_ready & (1u<<slot);},12000,"embedding record");
    p.drive_record_rd_slot = slot;
    p.drive_record_rd_valid = 1;
    const auto address = b.image.item[242] + 640*id;
    for (unsigned k = 0; k < 576; ++k) {
        p.drive_record_rd_index = k;
        b.step();
        check(p.observe_record_q_valid && p.observe_record_q_data == b.image.byte(address+k) &&
            p.observe_record_q_scale == b.image.word(address+576), "record byte or scale");
    }
    p.drive_record_rd_valid = 0;
    check(!(p.observe_record_ready & (1u<<slot)), "record free");
}

template <class Wide>
void packed_put(Wide& data, unsigned width, unsigned index, uint32_t val) {
    const unsigned bit = width * index;
    const uint32_t mask = (uint32_t{1} << width)-1;
    data[bit/32] = (data[bit/32] & ~(mask << (bit%32))) | ((val & mask) << (bit%32));
    if ((bit%32)+width > 32) {
        const unsigned shift = 32-bit%32;
        data[bit/32+1] = (data[bit/32+1] & ~(mask >> shift)) | ((val & mask)>>shift);
    }
}
template<class Wide>
uint64_t packed_get64(const Wide& data, unsigned index) {
    return uint64_t(data[2*index+1])<<32 | data[2*index];
}

template <class Wide>
unsigned packed_get(const Wide& data, unsigned width, unsigned index) {
    const unsigned bit = width*index;
    uint64_t value = data[bit/32];
    if (bit%32+width > 32) value |= uint64_t(data[bit/32+1]) << 32;
    return (value >> (bit%32)) & ((uint32_t{1} << width)-1);
}

void layer_coefficients(Bus& b, unsigned layer) {
    auto& p = b.p;
    const unsigned half = layer%2;
    b.until([&]{return ((p.observe_half_ok>>half)&1) &&
                    ((p.observe_half_layer>>(half*5))&31)==layer;}, 26000, "layer coefficients ready");
    p.drive_coef_rd_layer = layer;
    p.drive_silu_rd_layer = layer;
    p.drive_silu_rd_half = half;
    p.drive_coef_rd_en = 511;
    p.drive_silu_rd_en = 3;
    const auto addr = b.image.item[8*layer+7];
    // One address per cycle. SiLU words return after one cycle, coefficients after two.
    auto check_word = [&](unsigned k) {
        const unsigned group = k % 1024;
        check(p.observe_coef_q_en==511, "coefficient valid");
        for (unsigned bank = 0; bank < 9; ++bank)
            check(p.observe_coef_q_data[bank] == b.image.word(addr+4*((9*(group/64)+bank)*64+group%64)),
                  "layer coefficient bank");
    };
    for (unsigned k = 0; k < 2048; ++k) {
        const unsigned group = k % 1024;
        for (unsigned bank = 0; bank < 9; ++bank)
            packed_put(p.drive_coef_rd_addr,11,bank,half*1024+group);
        p.drive_silu_rd_addr = (2*k+1)<<12 | (2*k);
        b.step();
        if (k) check_word(k-1);
        check(p.observe_silu_q_en==3, "SiLU valid");
        const auto silu = b.image.word(addr+4*(9216+k));
        check(p.observe_silu_q_data == ((silu & 4095) | ((silu >> 16 & 4095)<<12)), "SiLU packing");
    }
    p.drive_coef_rd_layer = (layer+2)%30;
    p.drive_silu_rd_layer = p.drive_coef_rd_layer;
    b.step();
    check_word(2047);
    b.step();
    check(!p.observe_coef_q_en && !p.observe_silu_q_en,"coefficient reads must select the loaded layer");
    p.drive_coef_rd_en = p.drive_silu_rd_en = 0;
}

void weight_step(Bus& b, const std::array<uint32_t,3>& addresses, unsigned k,
                 unsigned width, bool split, bool repeat, bool last,
                 std::array<std::deque<std::pair<uint64_t,uint32_t>>,3>& expected) {
    auto& p = b.p;
    const bool take = b.clock.edge%23 != 6 && p.observe_w_split == split &&
        (split ? p.observe_w_present == 7 : (repeat || (p.observe_w_present & 1)));
    if (take) {
        for (unsigned lane = 0; lane < (split ? 3u : 1u); ++lane)
            expected[lane].emplace_back(b.clock.edge + p.weight_latency + lane, addresses[lane] + 64*k);
    }
    p.drive_w_take = take;
    p.drive_w_k_len = width;
    p.drive_w_repeat = repeat;
    p.drive_w_last_use = last;
    b.step();
    for (unsigned lane = 0; lane < 3; ++lane) {
        auto& queue = expected[lane];
        const bool valid = !queue.empty() && queue.front().first == b.clock.edge;
        check(bool(p.observe_w_g_valid & (1u<<lane)) == valid, "weight read latency or lane skew");
        if (valid) {
            const auto address = queue.front().second;
            queue.pop_front();
            for (unsigned w = 0; w < 16; ++w) {
                const auto got=p.observe_w_g_data[16*lane+w];
                const auto expected_word=b.image.word(address+4*w);
                if (got!=expected_word)
                    throw std::runtime_error("W mismatch at edge "+std::to_string(b.clock.edge)+
                        " lane "+std::to_string(lane)+" address "+std::to_string(address+4*w)+
                        " got "+std::to_string(got)+" expected "+std::to_string(expected_word));
            }
        }
    }
}

void weights(Bus& b, unsigned layer, unsigned t, std::vector<Burst>& request_list) {
    auto& p = b.p;
    std::array<std::deque<std::pair<uint64_t,uint32_t>>,3> expected;
    auto run = [&](unsigned kind, unsigned first_tile, unsigned tiles, unsigned count) {
        const bool split = count <= 3;
        const unsigned stride = split ? 3 : 1;
        const unsigned width = kind == 6 ? 1536 : 576;
        const uint32_t root = b.image.item[layer == 30 ? 240 : layer*8+kind];
        for (unsigned i = first_tile; i < first_tile+tiles; i += stride) {
            std::array<uint32_t,3> addr{};
            for (unsigned lane = 0; lane < stride; ++lane) addr[lane] = root+64*width*(i+lane);
            for (unsigned chunk = 0; chunk < width/64; ++chunk)
                for (unsigned lane = 0; lane < stride; ++lane)
                    request_list.emplace_back(addr[lane]+4096*chunk,4096);
            const unsigned uses = split ? 1 : (t+8)/9;
            for (unsigned use = 0; use < uses; ++use)
                for (unsigned k = 0; k < width; ++k) {
                    unsigned timeout = 12000;
                    do {
                        weight_step(b,addr,k,width,split,use!=0,
                                    !split && use+1==uses && k+1==width,expected);
                        check(--timeout != 0,"weight take timeout");
                    } while (!p.drive_w_take);
                }
        }
    };
    if (layer == 30) run(0,0,768,1);
    else {
        const unsigned qcount = layer == 29 ? 1 : t;
        if (layer < 29 || t == 1) run(0,0,9,qcount);
        run(1,0,3,t);
        run(2,0,3,t);
        if (layer == 29 && t > 1) run(0,0,9,qcount);
        run(3,0,9,qcount);
        const unsigned stride = qcount<=3 ? 3 : 1;
        for (unsigned tile = 0; tile < 24; tile += stride) {
            run(4,tile,stride,qcount);
            run(5,tile,stride,qcount);
        }
        run(6,0,9,qcount);
    }
    p.drive_w_take = 0;
    for (unsigned offset = 1; offset < p.weight_latency+3u; ++offset) {
        b.step();
        for (unsigned lane = 0; lane < 3; ++lane) {
            auto& queue = expected[lane];
            const bool valid = !queue.empty() && queue.front().first == b.clock.edge;
            check(bool(p.observe_w_g_valid & (1u<<lane)) == valid, "weight tail skew");
            if (valid) {
                for (unsigned w = 0; w < 16; ++w)
                    check(p.observe_w_g_data[16*lane+w] == b.image.word(queue.front().second+4*w),
                          "weight tail data");
                queue.pop_front();
            }
        }
    }
}

void complete_rounds(Bus& b, bool enabled) {
    auto& p = b.p;
    for (unsigned round = 0, freed = 0; round < 256; ++round) {
        b.until([&]{return 192*(round+1) <= 1024*p.observe_lm_written;},10000,"LM coefficients");
        if (enabled) {
            p.drive_logits_slot = round % 2;
            b.clock.settle();
            b.until([&]{return p.observe_logits_ready;},10000,"logit bank ready");
        }
        auto check_words = [&](unsigned c) {
            check(p.observe_lm_q_valid,"LM coefficient valid");
            for (unsigned lane = 0; lane < 3; ++lane)
                check(p.observe_lm_q_data[lane] ==
                    b.image.word(b.image.item[241]+4*(192*round+64*lane+c)), "LM wrap/crossing data");
        };
        for (unsigned c = 0; c < 64; ++c) {
            p.drive_lm_rd_valid = 1;
            p.drive_lm_rd_addr = (64*round+c)%1024;
            if (enabled) {
                p.drive_logits_valid = 1;
                p.drive_logits_col = c;
                const unsigned n = 192*round+c;
                p.drive_logits_data = uint32_t(log_byte(n)) |
                    (uint32_t(log_byte(n+64))<<8) | (uint32_t(log_byte(n+128))<<16);
            }
            b.step();
            if (c) check_words(c-1);
        }
        p.drive_logits_valid = 0;
        p.drive_lm_rd_valid = 0;
        b.step();
        check_words(63);
        if (freed < (192*(round+1))/1024) {
            ++freed;
            p.drive_lm_free = 1;
            b.step();
            p.drive_lm_free = 0;
        }
    }
}

void kv(Bus& b, unsigned prev, unsigned count, unsigned layer, bool split);

void integrated(Bus& b, unsigned t, bool load, unsigned prev, bool enabled, bool arg_first) {
    auto& p = b.p;
    b.stress = true;
    b.reads.clear();
    b.writes.clear();
    b.written.clear();
    b.rd_bytes = b.wr_bytes = b.dma_pulses = b.done_pulses = 0;
    const std::vector<unsigned> ids{6,49151,55,2,19,12,241,854,40,1};
    std::vector<Burst> weight_reads;
    b.command(load, prev, t, enabled, load ? base : 1, enabled ? logits : 3);
    check(p.st_busy && p.st_cache_len == prev, "accepted command state");
    b.until([&]{return p.observe_model_ok;},7000,"model ready");
    p.cmd_valid=1;
    p.cmd_t=0;
    p.cmd_l_prev=512;
    b.clock.settle();
    check(!p.cmd_ready,"no command queue while busy");
    b.step();
    p.cmd_valid=0;
    check(p.observe_start_count==t && p.observe_start_prev==prev && !p.st_err,
          "busy command must not modify the latched configuration");
    if (load) check_global(b);
    b.token(ids[0]);
    if (t>1) b.token(ids[1]);
    if (t>2) {
        b.token(ids[2]); // Pending while both embedding slots remain occupied.
        for (unsigned i=0; i<30; ++i) b.step();
        if (t>3) check(!p.tok_in_ready,"held ID allows no further transfer while slots are busy");
    }
    for (unsigned n = 0; n < t; ++n) {
        get_record(b,n,ids[n]);
        if (n+3 < t) b.token(ids[n+3]);
    }
    if (t==1) kv(b,prev,t,0,true);
    p.drive_emb_done = 1;
    b.step();
    p.drive_emb_done = 0;
    for (unsigned layer = 0; layer < 30; ++layer) {
        layer_coefficients(b,layer);
        weights(b,layer,t,weight_reads);
        p.drive_half_free = 1;
        p.drive_half_free_layer = layer;
        b.step();
        p.drive_half_free = 0;
    }

    p.drive_mm_layer = 31;
    p.drive_mm_op = 15;
    p.drive_mm_valid = p.drive_mm_ready = 1;
    b.step();
    p.drive_mm_valid = 0;
    weights(b,30,t,weight_reads);
    complete_rounds(b,enabled);
    if (arg_first) {
        b.gates.write_reply = false;
        p.drive_best_id = 23456;
        p.drive_arg_done = 1;
        b.step();
        p.drive_arg_done = 0;
        for (unsigned i=0; i<10; ++i) b.step();
        check(!p.tok_out_valid && b.dma_pulses == 0,"DMA must await final response");
        b.gates.write_reply = true;
    } else {
        b.until([&]{return b.dma_pulses != 0;}, 25000, "DMA done");
        check(!p.tok_out_valid,"DMA alone must not complete command");
        p.drive_best_id = 23456;
        p.drive_arg_done = 1;
        b.step();
        p.drive_arg_done = 0;
    }
    b.until([&]{return p.tok_out_valid;},25000,"token output");
    for (unsigned i = 0; i < 5; ++i) {
        check(p.tok_out_valid && p.tok_out_id == 23456 && p.st_cache_len == prev && p.st_busy,
              "stable token under stall");
        b.step();
    }
    p.tok_out_ready = 1;
    b.step();
    p.tok_out_ready = 0;
    check(p.st_cache_len == prev+t && p.st_done && p.cmd_ready,"token retires command");
    check(b.dma_pulses == 1 && b.done_pulses == 1,"one-shot completion");

    const auto expected_bytes = uint64_t(136028160)+640*t+(load ? 61440 : 0);
    check(b.rd_bytes == expected_bytes && b.perf(8) == expected_bytes,"read byte total");
    check(b.wr_bytes == (enabled ? vocabulary : 0) && b.perf(9) == b.wr_bytes,"write byte total");
    check(b.perf(14) == 5 && b.perf(21) == 6 && b.perf(30) == 0,"output statistics");
    std::vector<Burst> actual_weights, actual_emb, actual_coef, actual_lm, actual_setup;
    std::vector<Burst> actual_logits;
    for (const auto& burst : b.reads) {
        if (burst.first==base || (burst.first>=b.image.item[243] && burst.first<b.image.item[243]+12288)) {
            actual_setup.push_back(burst);
            continue;
        }
        if (burst.first>=b.image.item[242] && burst.first<b.image.item[242]+31457280)
            actual_emb.push_back(burst);
        if (burst.first>=b.image.item[241] && burst.first<b.image.item[241]+196608)
            actual_lm.push_back(burst);
        for (unsigned layer=0; layer<30; ++layer)
            if (burst.first>=b.image.item[layer*8+7] && burst.first<b.image.item[layer*8+7]+45056)
                actual_coef.push_back(burst);
        for (unsigned id = 0; id < 241; ++id) {
            if (id != 240 && id%8 == 7) continue;
            const unsigned kind = id%8;
            const auto size = id==240 ? 28311552 : (kind==0 || kind==3) ? 331776 :
                (kind==1 || kind==2) ? 110592 : 884736;
            if (burst.first >= b.image.item[id] && burst.first < b.image.item[id]+size) {
                actual_weights.push_back(burst);
                break;
            }
        }
    }
    check(actual_weights == weight_reads,"W request traversal");
    std::vector<Burst> expected_setup, expected_emb, expected_coef, expected_lm;
    if (load) {
        expected_setup.emplace_back(base,4096);
        for (unsigned r=0; r<3; ++r) expected_setup.emplace_back(b.image.item[243]+4096*r,4096);
    }
    for (unsigned n=0; n<t; ++n) {
        const auto addr=b.image.item[242]+640*ids[n];
        const unsigned first=std::min(640u,4096-addr%4096);
        expected_emb.emplace_back(addr,first);
        if (first<640) expected_emb.emplace_back(addr+first,640-first);
    }
    for (unsigned i=load ? 0u : 1u; i<=30; ++i)
        for (unsigned r=0; r<11; ++r)
            expected_coef.emplace_back(b.image.item[8*(i%30)+7]+4096*r,4096);
    for (unsigned r=0; r<48; ++r) expected_lm.emplace_back(b.image.item[241]+4096*r,4096);
    check(actual_setup==expected_setup && actual_emb==expected_emb &&
          actual_coef==expected_coef && actual_lm==expected_lm,"non-W request traversal");
    if (enabled) {
        for (unsigned n = 0; n < vocabulary; ++n) check(b.written[n] == log_byte(n),"logit bytes");
        for (unsigned p = 0; p<256; ++p) {
            const uint32_t address = logits+192*p;
            const auto first = std::min(192u,4096-(address%4096));
            actual_logits.emplace_back(address,first);
            if (first < 192) actual_logits.emplace_back(address+first,192-first);
        }
    }
    check(b.writes == actual_logits && b.memory.idle(),"logit segments or DDR retirement");
    std::cout << "T=" << t << " reload=" << load << " read=" << b.rd_bytes
              << " write=" << b.wr_bytes << " W full cycles=" << b.w_full_cycles << '\n';
}

void commands(Bus& b) {
    auto& p = b.p;
    b.command(true,0,0,true,3,5);
    b.error(1,0);
    b.command(true,0,513,false);
    b.error(1,0);
    b.command(false,0,1,false);
    b.error(1,0);
    b.command(true,1,1,false);
    b.error(1,0);
    b.command(true,0,1,false,base+1);
    b.error(2,0);
    b.command(true,0,1,true,base,(1u<<31)-49152+64);
    b.error(2,0);
    check(b.reads.empty() && b.writes.empty(),"rejected command touched memory");

    const std::array<std::pair<unsigned,uint32_t>,17> corrupt{{
        {0,0}, {1,2}, {2,0}, {3,243}, {4,29}, {11,1}, {16,12},
        {20,b.image.word(base+4*16)}, {17,0xf000}, {18,0xffffffff},
        {19,1}, {992,1}, {1023,1}, {16,0x1e00}, {21,0xf000},
        // Last entry: isolate alignment and end overflow from successor overlap.
        {989,b.image.item[243]+1}, {989,(1u<<31)-8192},
    }};
    for (auto [index,value] : corrupt) {
        b.desc_copy = 0xe040;
        b.descriptor_copies = 0;
        b.bad_word = index;
        b.bad_data = value;
        const auto start = b.reads.size();
        b.command(true,0,1,false,b.desc_copy);
        try {
            b.error(3,1);
        } catch (const std::exception& e) {
            throw std::runtime_error("descriptor word " + std::to_string(index) + ": " + e.what());
        }
        check(b.reads.size() == start+2 && !p.observe_model_ok,"bad descriptor escaped validation");
    }
    b.desc_copy = 0xe040;
    b.descriptor_copies = 0;
    b.bad_word = ~0u;
    b.command(true,0,512,false,b.desc_copy);
    b.until([&]{return p.observe_model_ok;},7000,"relocated descriptor");
    b.token(49152);
    b.error(4,3);
    check(p.observe_model_ok && p.st_cache_len==0,"valid model preservation");
    // The fault falls on the first busy edge, together with the start pulse.
    b.command(false,0,1,false,3,5);
    check(p.observe_start_valid && p.tok_in_ready,"start pulse and first token slot");
    b.token(49152);
    b.error(4,3);
    check(p.observe_model_ok && p.st_cache_len==0,"valid model after a fault at the start pulse");
    b.command(false,0,2,false,3,5);
    b.token(49151);
    get_record(b,0,49151);
    b.token(49152);
    b.error(4,3);
    b.desc_copy=0xe040;
    b.descriptor_copies=0;
    b.bad_word=0;
    b.bad_data=0;
    b.command(true,0,1,false,b.desc_copy);
    b.error(3,1);
    check(!p.observe_model_ok,"failed reload invalidates old model");
    b.command(false,0,1,false);
    b.error(1,0);
    b.reset();
    b.bad_word=~0u;
    b.desc_copy = (1u<<31)-4096;
    b.descriptor_copies = 0;
    b.command(true,0,1,false,b.desc_copy);
    b.until([&]{return p.observe_model_ok;},7000,"descriptor ending at address limit");
    b.reset();
    b.desc_copy=0xe040;
    b.descriptor_copies=0;
    b.bad_word=16+4*243+1;
    b.bad_data=(1u<<31)-12288;
    b.command(true,0,1,false,b.desc_copy);
    b.until([&]{return p.observe_model_ok;},7000,"descriptor entry ending at address limit");
    check(b.reads.back().first==(1u<<31)-4096,"last global page at the address limit");
    b.reset();
}

void read_fault(Bus& b) {
    auto& p = b.p;
    for (unsigned error = 1; error <= 3; ++error) {
        b.error_read = 0;
        b.error_code = error;
        b.error_beat = 2;
        b.command(true,0,1,false);
        b.until([&]{return p.command_state == 7;},5000,"enter DRAIN");
        check(p.st_busy && !p.st_err,"error hidden while draining");
        p.err_clr = 1;
        b.step();
        p.err_clr = 0;
        b.error(5,1,base);
        check(!p.observe_model_ok && b.memory.idle(),"read fault retirement");
        b.reset();
    }
    b.command(true,0,1,false);
    b.until([&]{return p.command_state == 7;},5000,"enter DRAIN before reset");
    check(!b.memory.idle(),"reset during drain needs a live transfer");
    b.error_read = ~0u;
    b.reset();
    check(b.memory.idle(),"reset during drain");
    b.command(true,0,1,false);
    b.until([&]{return p.observe_model_ok;},7000,"model after a reset during drain");
    b.reset();
}


void drain_faults(Bus& b) {
    auto& p=b.p;
    b.error_read=~0u;
    b.command(true,0,3,true);
    b.until([&]{return p.command_state==2;},6000,"GLOBAL begins");
    b.inject_read=2;
    b.until([&]{return p.command_state==7;},3000,"GLOBAL fault");
    b.inject_read=0;
    b.error(5,2,b.image.item[243]);
    check(!p.observe_model_ok,"global load failure invalidates the model");

    b.command(true,0,3,true);
    b.until([&]{return p.observe_model_ok;},7000,"model after reload");
    // Let at least one normal read start, then stop accepting new read addresses.
    b.until([&]{return p.mem_rd_req_valid;},5000,"data read offered");
    b.step();
    const auto read_address=b.reads.back().first;
    b.gates.read_address=false;
    b.gates.read_reply=false;
    b.gates.write_reply=false;
    p.drive_logits_valid=1;
    p.drive_logits_slot=0;
    for (unsigned c=0; c<64; ++c) {
        p.drive_logits_col=c;
        p.drive_logits_data=uint32_t(log_byte(c)) |
            (uint32_t(log_byte(c+64))<<8) | (uint32_t(log_byte(c+128))<<16);
        b.step();
    }
    p.drive_logits_valid=0;
    b.until([&]{return b.written.size()==192;},100,"first logit segment sent");
    p.drive_logits_valid=1;
    p.drive_logits_slot=1;
    for (unsigned c=0; c<64; ++c) {
        p.drive_logits_col=c;
        p.drive_logits_data=uint32_t(log_byte(c+192)) |
            (uint32_t(log_byte(c+256))<<8) | (uint32_t(log_byte(c+320))<<16);
        b.step();
    }
    p.drive_logits_valid=0;
    b.gates.write_data=false;
    b.until([&]{return p.mem_wr_valid;},100,"next write committed");
    b.inject_read=1;
    b.inject_write=3;
    b.gates.write_reply=b.gates.read_reply=true;
    b.step();
    b.inject_read=b.inject_write=0;
    const auto pending_read=p.mem_rd_req_addr;
    const auto pending_data=Ddr::sample_word(p.mem_wr_data);
    for (unsigned i=0; i<4; ++i) {
        // The flush leaves a register one cycle after the errors are recorded.
        check((p.command_state==7)==(i>=2) && p.observe_kill==(i==1) && p.st_busy,
              "simultaneous errors start drain");
        check(p.mem_rd_req_valid && p.mem_rd_req_addr==pending_read && p.mem_wr_valid &&
              Ddr::sample_word(p.mem_wr_data)==pending_data && !p.st_err, "committed channels stable during kill");
        b.step();
    }
    b.gates.read_address=true;
    b.gates.write_data=true;
    b.error(5,3,read_address);
    check(p.observe_model_ok && p.st_cache_len==0 && b.memory.idle(),"drain preserves valid model");
    b.command(false,0,1,true);
    b.gates.write_reply=false;
    p.drive_logits_slot=0;
    p.drive_logits_valid=1;
    for (unsigned c=0; c<64; ++c) {
        p.drive_logits_col=c;
        b.step();
    }
    p.drive_logits_valid=0;
    b.until([&]{return b.writes.size()>=3;},100,"write after reuse");
    b.inject_write=2;
    b.gates.write_reply=true;
    b.error(6,3,logits);
    b.inject_write=0;
    check(p.observe_model_ok && b.memory.idle(),"write fault drains");

    // The argmax result arrives on the same edge as the failing response.
    b.command(false,0,1,true);
    b.until([&]{return p.observe_run_enable;},10,"run enable");
    p.drive_emb_done=1;
    b.step();
    p.drive_emb_done=0;
    p.drive_mm_layer=31;
    p.drive_mm_op=15;
    p.drive_mm_valid=p.drive_mm_ready=1;
    b.step();
    p.drive_mm_valid=0;
    check(p.command_state==5,"HEAD state");
    b.gates.write_reply=false;
    const auto writes=b.writes.size();
    p.drive_logits_valid=1;
    for (unsigned c=0; c<64; ++c) {
        p.drive_logits_col=c;
        b.step();
    }
    p.drive_logits_valid=0;
    b.until([&]{return b.writes.size()>writes && !p.mem_wr_valid;},100,"write before the last fault");
    b.step();
    b.inject_write=3;
    b.gates.write_reply=true;
    p.drive_arg_done=1;
    b.step();
    p.drive_arg_done=0;
    b.inject_write=0;
    b.error(6,15,logits);
    check(p.observe_model_ok && b.memory.idle(),"argmax result on the fault edge is dropped");
    b.command(false,0,1,false);
    b.gates.read_reply=false;
    b.until([&]{return p.mem_rd_req_valid;},5000,"read for synchronous reset");
    b.step();
    check(!b.memory.idle(),"live transfer at reset");
    b.reset();
    b.gates={};
    check(b.memory.idle() && !p.observe_model_ok,"reset synchronizes DDR and model state");
    std::cout << "Checked global fault, simultaneous read/write fault, stalled committed channels and reset\n";
}

void activation(Bus& b) {
    auto& p = b.p;
    const auto value = [](unsigned region, unsigned token, unsigned channel) {
        const unsigned n = 33*region + 89*token + 17*channel;
        if (region == 0) return uint16_t(n ^ 0x8000);
        if (region == 2) return uint16_t(int16_t(int8_t(n)));
        return uint16_t(int16_t(int(n%4096)-2048));
    };
    auto write = [&](unsigned region, unsigned first, unsigned channel, unsigned mask, unsigned layout) {
        p.drive_write_region = region;
        p.drive_write_mask = mask;
        p.drive_write_valid = 1;
        for (unsigned lane=0; lane<9; ++lane) {
            const auto t = first + (layout==0 ? lane : layout==1 ? lane%3 : 0);
            const auto k = channel + (layout==0 ? 0 : 64*(layout==1 ? lane/3 : lane));
            packed_put(p.drive_write_t,9,lane,t);
            packed_put(p.drive_write_k,11,lane,k);
            packed_put(p.drive_write_data,16,lane,value(region,t,k));
        }
        b.step();
        p.drive_write_valid = 0;
    };
    auto read_a = [&](unsigned region, unsigned first, unsigned k, unsigned mask) {
        p.drive_act_a_region = region;
        p.drive_act_a_first = first;
        p.drive_act_a_k = k;
        p.drive_act_a_mask = mask;
        p.drive_act_a_valid = 1;
        b.step();
        p.drive_act_a_valid = 0;
        for (unsigned n=1; n<p.act_a_latency; ++n) {
            check(!p.observe_act_q_valid,"early activation A data");
            b.step();
        }
        check(p.observe_act_q_valid,"activation A latency");
        for (unsigned m=0; m<9; ++m)
            check(packed_get(p.observe_act_q_data,16,m) ==
                ((mask>>m&1) ? value(region,first+(region==2 ? 0 : m),k+(region==2 ? 64*m : 0)) : 0),
                "activation A map/mask/sign");
    };
    auto old_data = [&] {
        for (unsigned n=1; n<p.act_b_latency; ++n) {
            check(!p.observe_old_valid,"early activation B data");
            b.step();
        }
        check(p.observe_old_valid,"activation B latency");
    };
    for (const auto region : {0u,1u,3u,4u}) {
        const auto last = region==4 ? 1535u : 575u;
        for (const auto token : {0u,9u,504u}) {
            const auto mask = token==504 ? 255u : 511u;
            for (const auto channel : {0u,1u,3u,4u,63u,64u,191u,192u,last}) {
                write(region,token,channel,mask,0);
                read_a(region,token,channel,mask);
            }
        }
    }
    p.drive_act_b_valid = 1;
    p.drive_act_b_region = 4;
    p.drive_act_b_mask = 255;
    for (unsigned m=0; m<8; ++m) {
        packed_put(p.drive_act_b_t,9,m,504+m);
        packed_put(p.drive_act_b_k,11,m,1535);
    }
    b.step();
    p.drive_act_b_valid = 0;
    old_data();
    for (unsigned m=0; m<8; ++m)
        check(packed_get(p.observe_old_data,16,m)==value(4,504+m,1535),"product readback order");
    for (unsigned d=0; d<64; ++d) {
        write(2,511,d,511,2);
        read_a(2,511,d,511);
    }
    write(1,509,447,511,1);
    for (unsigned g=0; g<3; ++g) read_a(1,509,447+64*g,7);

    write(0,0,4,511,0);
    p.drive_act_b_region = 0;
    p.drive_act_b_mask = 511;
    for (unsigned lane=0; lane<9; ++lane) {
        packed_put(p.drive_act_b_t,9,lane,lane);
        packed_put(p.drive_act_b_k,11,lane,4);
        packed_put(p.drive_write_t,9,lane,lane);
        packed_put(p.drive_write_k,11,lane,4);
        packed_put(p.drive_write_data,16,lane,0x5544);
    }
    p.drive_act_b_valid = p.drive_write_valid = 1;
    p.drive_write_mask = 1;
    b.clock.settle();
    check(!p.observe_write_ready,"activation port B read priority");
    // Read, the write that it held back, then a second read of the same word.
    b.step();
    p.drive_act_b_valid = 0;
    b.step();
    p.drive_write_valid = 0;
    p.drive_act_b_valid = 1;
    b.step();
    p.drive_act_b_valid = 0;
    for (unsigned n=3; n<p.act_b_latency; ++n) b.step();
    check(p.observe_old_valid && packed_get(p.observe_old_data,16,0)==value(0,0,4),"port B read result");
    b.step();
    check(!p.observe_old_valid,"port B read pulse");
    b.step();
    check(p.observe_old_valid && packed_get(p.observe_old_data,16,0)==0x5544 &&
          packed_get(p.observe_old_data,16,1)==value(0,1,4),"B write handshake mask");
    std::cout << "Checked activation regions, shared Q/product lifetime, A/B lane addresses and byte masks\n";
}

void kv(Bus& b, unsigned prev, unsigned count, unsigned layer, bool split) {
    auto& p = b.p;
    unsigned stalls = 0;
    const auto sample = [](unsigned op, unsigned head, unsigned pos, unsigned dim) {
        return uint8_t(op*113 + head*31 + pos*13 + dim*19);
    };
    unsigned done = 0, physical_bytes = 0;
    std::vector<uint8_t> seen(2*3*512*64);
    auto step = [&] {
        b.clock.settle();
        for (unsigned g=0; g<3; ++g) {
            if (!(p.kv_wr_valid>>g&1)) continue;
            const auto address=(p.kv_wr_addr>>(15*g))&32767;
            check(address/1024==layer,"KV physical write layer");
            const auto low=address%1024;
            const bool is_v=low>=512;
            unsigned mask_bytes=0;
            for (unsigned lane=0; lane<64; ++lane) {
                if (!packed_get(p.kv_wr_mask,1,64*g+lane)) continue;
                ++mask_bytes;
                const unsigned pos=is_v ? low-512 : (low/64)*64+lane;
                const unsigned dim=is_v ? lane : low%64;
                check(pos>=prev && pos<prev+count,"KV physical prefix or padding overwritten");
                const auto index=(((unsigned(is_v)*3+g)*512+pos)*64+dim);
                check(!seen[index]++,"duplicate physical KV byte");
                check(packed_get(p.kv_wr_data,8,64*g+lane)==sample(is_v ? 7 : 6,g,pos,dim),
                      "physical KV write data");
                ++physical_bytes;
            }
            // V arrives in aligned chunks of 16 dimensions.
            const auto bytes=packed_get64(p.kv_wr_mask,g);
            const bool aligned=bytes==0xffffULL || bytes==0xffffULL<<16 ||
                               bytes==0xffffULL<<32 || bytes==0xffffULL<<48;
            check(mask_bytes>0 && (!is_v || aligned),"KV byte mask");
        }
        if (p.observe_kv_done) {
            check(p.kv_wr_valid!=0 && physical_bytes==2*3*64*count,"kv_done at final write");
            ++done;
        }
        b.step();
    };
    for (const unsigned op : {6u,7u}) {
        for (unsigned head=0; head<(split ? 1u : 3u); ++head) {
            for (unsigned block=0; block<count; block+=9) {
                const unsigned num = std::min(count-block,9u);
                p.drive_collect_tag = (layer<<22) | (op<<18) | (unsigned(split)<<17) | (block<<8) | head;
                p.drive_collect_valid = 1;
                p.drive_collect_mask = split ? (((1u<<num)-1)*73) : ((1u<<num)-1);
                for (unsigned d=0; d<64; ++d) {
                    p.drive_collect_dim = d;
                    for (unsigned m=0; m<9; ++m)
                        packed_put(p.drive_collect_data,8,m,
                                   sample(op,split ? m/3 : head,prev+block+(split ? m%3 : m),d));
                    b.clock.settle();
                    unsigned timeout=1000;
                    while (!p.observe_collect_ready) {
                        ++stalls;
                        step();
                        check(--timeout != 0,"KV collect ready");
                    }
                    step();
                }
            }
        }
    }
    p.drive_collect_valid = 0;
    for (unsigned i=0; i<400 && done==0; ++i) step();
    check(done==1,"KV completion");
    struct Read { uint64_t edge; bool value; unsigned pos, dim; };
    std::array<std::deque<Read>,3> pending;
    auto read = [&](bool enable, bool value, unsigned pos, unsigned dim) {
        p.drive_kv_rd_valid=enable;
        p.drive_kv_rd_addr=1024*layer+(value ? 512+pos : 64*(pos/64)+dim);
        // Bank g answers g cycles after bank 0.
        for (unsigned g=0; g<3 && enable; ++g)
            pending[g].push_back({b.clock.edge+p.kv_latency+g,value,pos,dim});
        step();
        check(bool(p.observe_kv_q_valid)==(!pending[0].empty() && pending[0].front().edge==b.clock.edge),
              "KV read latency");
        for (unsigned g=0; g<3; ++g) {
            if (pending[g].empty() || pending[g].front().edge!=b.clock.edge) continue;
            const auto item=pending[g].front();
            pending[g].pop_front();
            if (!item.value)
                check(packed_get(p.observe_kv_q_data,8,64*g+item.pos%64)==sample(6,g,item.pos,item.dim),"KV K byte");
            else for (unsigned d=0; d<64; ++d)
                check(packed_get(p.observe_kv_q_data,8,64*g+d)==sample(7,g,item.pos,d),"KV V byte");
        }
    };
    for (unsigned pos=0; pos<prev+count; ++pos) {
        for (unsigned d=0; d<64; ++d) read(true,false,pos,d);
        read(true,true,pos,0);
    }
    for (unsigned n=0; n<p.kv_latency+3u; ++n) read(false,false,0,0);
    check(pending[2].empty(),"missing KV read data");
    check(done==1,"KV done pulse count");
    std::cout << "KV layer=" << layer << " prev=" << prev << " count=" << count
              << " split=" << split << " collect stalls=" << stalls << '\n';
}

void cancel_kv(Bus& b) {
    auto& p=b.p;
    // Tokens 63..65 of a shared tile straddle a key-block boundary, so every column
    // takes two writes in all three banks and the entry behind it has to wait.
    p.drive_collect_valid=1;
    p.drive_collect_tag=(6u<<18)|(1u<<17)|(63u<<8);
    p.drive_collect_mask=511;
    unsigned accepted=0, writes=0, waits=0;
    for (unsigned cycle=0; cycle<40; ++cycle) {
        p.drive_collect_dim=accepted;
        b.clock.settle();
        if (p.kv_wr_valid) {
            check(p.kv_wr_valid==7,"KV banks must store a shared entry together");
            const unsigned dim=writes/2, block=1+writes%2;
            for (unsigned g=0; g<3; ++g) {
                check(((p.kv_wr_addr>>(15*g))&32767)==64*(block-1)+dim,"KV split entry address");
                check(packed_get64(p.kv_wr_mask,g)==(block==1 ? 1ull<<63 : 3ull),"KV split entry mask");
            }
            ++writes;
        }
        if (p.observe_collect_ready) ++accepted;
        else ++waits;
        check(writes<=2*accepted,"KV write without an accepted entry");
        b.step();
    }
    check(waits>=18 && accepted>=19 && writes>=2*accepted-6,"KV backpressure of a two-block entry");
    b.token(49152);
    p.drive_collect_valid=0;
    b.error(4,3);
    for (unsigned i=0; i<130; ++i) {
        check(!p.kv_wr_valid && !p.observe_kv_done,"late KV store or completion after cancellation");
        b.step();
    }
    std::cout << "KV atomic two-block writes, backpressure and cancellation\n";
}

// A fault while the nine rows of a V chunk are being written drops the rest of the chunk.
void cancel_v(Bus& b) {
    auto& p=b.p;
    p.drive_collect_tag=(7u<<18)|(1u<<17);
    p.drive_collect_mask=511;
    p.drive_collect_valid=1;
    unsigned dim=0, rows=0;
    bool killed=false, faulted=false;
    for (unsigned cycle=0; cycle<60 && !killed; ++cycle) {
        p.drive_collect_dim=dim%64;
        if (rows && !faulted) {
            check(p.tok_in_ready,"token slot for the fault");
            p.tok_in_id=49152;
            p.tok_in_valid=1;
            faulted=true;
        }
        b.clock.settle();
        rows+=p.kv_wr_valid!=0;
        if (p.observe_collect_ready) ++dim;
        killed=p.observe_kill;
        b.step();
        p.tok_in_valid=0;
    }
    check(killed && rows>0 && rows<9,"kill did not cut a V chunk write, rows "+std::to_string(rows));
    p.drive_collect_valid=0;
    // kill is a single pulse; the rows still queued would be written right after it.
    for (unsigned i=0; i<12; ++i) {
        check(!p.kv_wr_valid,"V row written after kill");
        b.step();
    }
    b.error(4,3);
    for (unsigned i=0; i<40; ++i) {
        check(!p.kv_wr_valid && !p.observe_kv_done,"late V store or completion after cancellation");
        b.step();
    }
    std::cout << "KV cancellation inside a V chunk after " << rows << " of 9 rows\n";
}
}  // namespace

int main(int argc, char** argv) {
    std::cout << std::unitbuf;
    try {
        check(argc==3,"expected image and scenario");
        Image image(argv[1]);
        Bus b(argv[1],image);
        const std::string mode = argv[2];
        if (mode=="smoke") {
            check(b.p.cmd_ready && b.memory.idle(),"transport reset");
        } else if (mode=="commands") {
            commands(b);
            read_fault(b);
            drain_faults(b);
        } else if (mode=="decode") {
            integrated(b,1,true,0,true,true);
            b.command(false,2,1,false);
            b.error(1,0);
            b.command(false,1,512,false);
            b.error(1,0);
            integrated(b,1,false,1,false,false);
        } else if (mode=="storage") {
            activation(b);
            b.command(true,0,76,false);
            b.until([&]{return b.p.observe_run_enable;},7000,"storage model");
            kv(b,0,76,0,false);
            b.reset();
            b.command(true,0,76,false);
            b.until([&]{return b.p.observe_run_enable;},7000,"cancellation model");
            cancel_kv(b);
            b.reset();
            b.command(true,0,76,false);
            b.until([&]{return b.p.observe_run_enable;},7000,"V cancellation model");
            cancel_v(b);
            // Without a reset, the next run must start with empty collectors.
            b.command(false,0,76,false);
            b.until([&]{return b.p.observe_run_enable;},7000,"run after cancellation");
            kv(b,0,76,0,false);
            b.reset();
            b.command(true,0,512,false);
            b.until([&]{return b.p.observe_run_enable;},7000,"storage model");
            // Real KV config uses the last token block for the shared case.
            kv(b,0,512,29,false);
        } else if (mode=="prefill-3" || mode=="prefill-4" || mode=="prefill-10") {
            integrated(b,unsigned(std::stoi(mode.substr(8))),true,0,false,false);
        } else throw std::runtime_error("unknown scenario");
        std::cout << "PASS transport " << mode << '\n';
    } catch (const std::exception& error) {
        std::cerr << "FAIL: " << error.what() << '\n';
        return 1;
    }
}

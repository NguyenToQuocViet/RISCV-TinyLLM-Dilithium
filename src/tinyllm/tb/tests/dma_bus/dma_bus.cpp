#include "Vdma_bus_tb.h"
#include "../../sim/clock.hpp"

#include <array>
#include <deque>
#include <iostream>
#include <optional>
#include <vector>

namespace {
struct Request {
    unsigned flow, bank, addr, len, pos;
};
unsigned memory_word(unsigned address) { return (address*27011u)^0x10aabb77u; }
unsigned log_word(unsigned round, unsigned position) { return 0x42517b20u+round*1601u+position*3; }

template <std::size_t N>
void set_field(VlWide<N>& dest, unsigned bit, unsigned val) {
    const unsigned off = bit % 32;
    dest[bit/32] |= val << off;
    if (off != 0 && bit/32+1 < N) dest[bit/32+1] |= val >> (32-off);
}
void read_test(Clock<Vdma_bus_tb>& c) {
    auto& p=c.dut;
    const unsigned beat=p.bus_bytes;
    std::array<std::deque<Request>,5> pending{{
        {{0,0,0x10000+beat,4096-beat,0},{0,0,0x11000,beat,4096-beat}},
        {{1,1,0x20f00,256,0},{1,1,0x21000,384,256}},
        {{2,1,0x30000,4096,4096}},
        {{3,0,0x40000,4096,0}},
        {{4,2,0x50000,4096,0},{4,0,0x51000,4096,0}},
    }};
    std::deque<Request> inflight;
    std::deque<Request> expected_wide, expected_narrow;
    std::optional<Request> selected;
    p.req_narrow=13;
    unsigned offset=0, accepted=0, narrow=0, selected_count=0, wide=0, simultaneous=0, withheld=0;
    bool end=false;
    unsigned held=0;
    for (unsigned cycle=0; cycle<18000 && !end; ++cycle) {
        p.eligible=0;
        p.req_addr={};
        p.req_bytes={};
        p.req_offset={};
        p.req_bank=0;
        for (unsigned f=0; f<5; ++f) {
            if (pending[f].empty()) continue;
            const auto& req=pending[f].front();
            p.eligible|=1u<<f;
            set_field(p.req_addr,31*f,req.addr);
            set_field(p.req_bytes,13*f,req.len);
            set_field(p.req_offset,18*f,req.pos);
            p.req_bank|=req.bank<<(2*f);
        }
        p.mem_rd_req_ready=cycle>14 && cycle%7!=1;
        p.mem_rd_valid=!inflight.empty() && cycle>40 && cycle%11!=2;
        if (p.mem_rd_valid) {
            const auto& req=inflight.front();
            for (unsigned w=0; w<beat/4; ++w) p.mem_rd_data[w]=memory_word(req.addr+offset+4*w);
            p.mem_rd_last=offset+beat==req.len;
        }
        if (accepted==1 && p.rd_limit>1)
            p.mem_rd_req_ready=p.mem_rd_valid && p.mem_rd_last;
        c.settle();
        if (p.word_valid) {
            check(!expected_wide.empty(),"unexpected wide write");
            auto& req=expected_wide.front();
            check(p.word_flow==req.flow && p.word_bank==req.bank && p.word_pos==req.pos/64,"wide route");
            for (unsigned w=0; w<16; ++w) check(p.word_data[w]==memory_word(req.addr+4*w),"wide data");
            req.addr+=64;
            req.pos+=64;
            req.len-=64;
            ++wide;
            if (req.len==0) expected_wide.pop_front();
        }
        if (p.narrow_valid) {
            check(!expected_narrow.empty(),"unexpected staged word");
            auto& req=expected_narrow.front();
            check(p.narrow_flow==req.flow && p.narrow_bank==req.bank &&
                  p.narrow_index==req.pos/4 && p.narrow_data==memory_word(req.addr),"staged routing/byte pairing");
            req.addr+=4;
            req.pos+=4;
            req.len-=4;
            ++narrow;
            if (req.len==0) expected_narrow.pop_front();
        }
        const bool issue=p.mem_rd_req_valid && p.mem_rd_req_ready;
        const bool retire=p.mem_rd_valid && p.mem_rd_last;
        if (p.mem_rd_req_valid) {
            check(selected && p.mem_rd_req_addr==selected->addr &&
                  (p.mem_rd_req_len+1u)*beat==selected->len,"request stable while stalled");
            if (!p.mem_rd_req_ready) ++withheld;
        }
        auto reserve = [&](const Request& req) {
            if (!(p.req_narrow>>req.flow&1)) return 0u;
            return (req.pos%64+req.len+63)/64-unsigned(req.pos%64!=0);
        };
        unsigned expected_select=0;
        if (!selected && inflight.size()<p.rd_limit)
            for (unsigned f=0; f<5; ++f) {
                if (!pending[f].empty() && held+reserve(pending[f].front())<=64) {
                    expected_select=1u<<f;
                    break;
                }
            }
        check(p.select_req==expected_select,"selection priority and stage/outstanding reservation");
        if (p.select_req) {
            const unsigned f=__builtin_ctz(p.select_req);
            check(!pending[f].empty(),"arbiter selected absent flow");
            if (selected_count<2) check(f==0,"descriptor split priority");
            selected=pending[f].front();
            held+=reserve(*selected);
            pending[f].pop_front();
            ++selected_count;
        }
        if (p.stage_pop) {
            check(held>0,"stage release without a reservation");
            --held;
        }
        if (p.mem_rd_valid) {
            check(p.mem_rd_ready,"read ready");
            offset+=beat;
            if (retire) {
                inflight.pop_front();
                offset=0;
            }
        }
        if (issue) {
            ++accepted;
            if (retire) ++simultaneous;
            auto req=*selected;
            inflight.push_back(req);
            if (p.req_narrow>>req.flow&1) expected_narrow.push_back(req);
            else expected_wide.push_back(req);
            selected.reset();
        }
        end=accepted==8 && inflight.empty() && expected_wide.empty() && expected_narrow.empty();
        c.rising();
    }
    check(end && held==0 && narrow==3072 && wide==138 && withheld>0,"read totals or address backpressure");
    check((p.rd_limit==1 && simultaneous==0) || (p.rd_limit>1 && simultaneous>0),
          "read append/retire on the same edge");
    std::cout << "read bytes/beat=" << beat << " outstanding=" << unsigned(p.rd_limit)
              << " assembled narrow words=" << narrow << " simultaneous edges=" << simultaneous << '\n';
}

void write_test(Clock<Vdma_bus_tb>& c) {
    auto& p=c.dut;
    const unsigned beat=p.bus_bytes;
    // The first page splits a 64-byte internal word on the narrow ports.
    const unsigned base=0x40000-beat;
    p.start_logits_addr=base;
    p.start_logits=1;
    p.start_valid=1;
    c.rising();
    p.start_valid=0;
    unsigned produced=0, requests=0, n=0, freed=0, responses=0, data_segments=0;
    unsigned first_data=0, first_addr=0;
    bool address_first=false, was_stalled_address=false, was_stalled_data=false, last=false;
    std::pair<unsigned,unsigned> held_address;
    std::array<uint32_t,16> held_data{};
    std::deque<unsigned> expected_addr;
    std::vector<std::pair<unsigned,unsigned>> segments;
    for (unsigned r=0; r<22; ++r) {
        const unsigned addr=base+192*r;
        const unsigned first=std::min(192u,4096-addr%4096);
        segments.emplace_back(addr,first);
        if (first<192) segments.emplace_back(addr+first,192-first);
    }
    for (unsigned cycle=0; cycle<7000 && responses<segments.size(); ++cycle) {
        c.settle();
        p.log_full=produced<22 && !(p.log_occupied>>(produced%2)&1);
        p.log_full_slot=produced%2;
        p.mem_wr_req_ready=cycle>12 && cycle%5!=4;
        p.mem_wr_ready=cycle%9<3;
        p.mem_wr_resp_valid=!expected_addr.empty() && cycle%11==3;
        for (unsigned w=0; w<16; ++w) p.log_data[w]=log_word(freed,p.log_word*16+w);
        c.settle();
        if (p.mem_wr_resp_valid) {
            check(p.mem_wr_resp_ready && p.wr_addr==expected_addr.front(),"write address retention");
            expected_addr.pop_front();
            ++responses;
        }
        if (was_stalled_address)
            check(p.mem_wr_req_valid && p.mem_wr_req_addr==held_address.first &&
                  p.mem_wr_req_len==held_address.second,"write address stable after a stall");
        if (was_stalled_data) {
            check(p.mem_wr_valid && p.mem_wr_last==last,"write framing stable after a stall");
            for (unsigned w=0; w<beat/4; ++w)
                check(p.mem_wr_data[w]==held_data[w],"write data stable after a stall");
        }
        was_stalled_address=p.mem_wr_req_valid && !p.mem_wr_req_ready;
        was_stalled_data=p.mem_wr_valid && !p.mem_wr_ready;
        if (was_stalled_address) held_address={p.mem_wr_req_addr,p.mem_wr_req_len};
        if (was_stalled_data) {
            last=p.mem_wr_last;
            for (unsigned w=0; w<beat/4; ++w) held_data[w]=p.mem_wr_data[w];
        }
        if (p.mem_wr_req_valid && p.mem_wr_req_ready) {
            if (!first_addr) first_addr=cycle;
            address_first |= base+n==p.mem_wr_req_addr && !(p.mem_wr_valid && p.mem_wr_ready);
            check(requests<segments.size() && p.mem_wr_req_addr==segments[requests].first &&
                (p.mem_wr_req_len+1u)*beat==segments[requests].second,"write page segments");
            ++requests;
        }
        if (p.mem_wr_valid && p.mem_wr_ready) {
            if (!first_data) first_data=cycle;
            for (unsigned w=0; w<beat/4; ++w)
                check(p.mem_wr_data[w]==log_word(n/192,((n%192)/4)+w),"write data subword");
            n+=beat;
            const auto& [addr,size]=segments[data_segments];
            const bool last=base+n==addr+size;
            check(p.mem_wr_last==last,"last per segment");
            data_segments+=last;
            check(p.log_free==(n%192==0),"free after all 192 bytes");
        }
        while (responses+expected_addr.size()<std::min(requests,data_segments))
            expected_addr.push_back(segments[responses+expected_addr.size()].first);
        freed+=p.log_free;
        produced+=p.log_full;
        c.rising();
    }
    check(freed==22 && n==22*192 && responses==segments.size() && first_data<first_addr && address_first,"write completion and channel ordering");
    std::cout << "write segments=" << requests << " both channel orders, free before response\n";
}
}  // namespace

int main() {
    try {
        Clock<Vdma_bus_tb> c;
        auto& p=c.dut;
        p.rst_n=0;
        c.settle();
        c.rising();
        p.rst_n=1;
        c.settle();
        read_test(c);
        p.eligible=p.mem_rd_valid=0;
        c.rising();
        write_test(c);
        std::cout << "PASS DMA bus\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL: " << e.what() << '\n';
        return 1;
    }
}

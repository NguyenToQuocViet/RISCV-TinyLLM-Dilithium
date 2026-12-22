#include "Vexecution_tb.h"
#include "../../sim/ddr.hpp"
#include "../../sim/tensors.hpp"

#include <array>
#include <deque>
#include <iostream>
#include <string_view>

namespace {
constexpr uint32_t base = 65536, logits_address = 0x10000fc0;
constexpr int pp_latency = 19;
constexpr int q = 5, k = 6, v = 7, qk = 8, pv = 9, o = 10, gate = 12, up = 13, down = 14, head = 15;
const std::array<std::string, 16> opname = {
    "", "", "", "", "", "q", "k", "v", "qk", "pv", "o", "", "gate", "up", "down", "head"
};

struct Observations {
    std::array<unsigned,16> drains{}, sats{}, streak{}, max_streak{};
    std::array<std::deque<uint64_t>,16> sat_due;
    std::deque<uint64_t> qk_due, arg_due;
    unsigned embeddings=0, norms=0, queries=0, kvs=0, contexts=0, products=0, residuals=0, totals=0;
    unsigned arg_results=0, logged=0, freed=0, records_freed=0, head_reads=0;
    unsigned e_row=0, e_key=0, den_row=0, stalls=0, max_slots=0, log_stalls=0, bursts=0;
    uint64_t last_odd=0, last_log=0, arg_edge=0, last_response=0;
    unsigned pv_mask=0;
    bool hold_final_reply=false, hold_logits=false;
    bool expect_fault=false, saw_kill=false, seeding=false, inject_read=false;
    unsigned qk_operand_rows=0, full_drain_stalls=0;
    int last_context_written=-1;
    bool attn_overlap=false;
    unsigned norm_first=0, full_slots=0, data_beats=0, pp_peak=0, next_record_edges=0;
    uint64_t record_last=0;
    unsigned emb_same_edge=0;
    bool emb_total=false, emb_write=false;
    uint64_t res_edge=0, sum_edge=0, half_free_due=0;
    unsigned half_freed=0, rope_even_tag=0, rope_even_mask=0, rope_even_col=0;
    bool have_even=false;
    std::string write_tensor = "embed";

    unsigned score_row=0, score_key=0, sigma_count=0;
    std::deque<std::pair<uint64_t,std::array<int,9>>> sigma_due;
};

class Test : private Observations {
    Clock<Vexecution_tb, 2000> clock;
    Vexecution_tb& dut = clock.dut;
    Ddr ddr;
    Fixture golden;
    const int count, previous;
    const bool logits;
    Ddr::Gates gates;
    void equal(const std::string& name, unsigned offset, int64_t value) const {
        const auto expected = golden(name, offset);
        check(expected == value, name + "[" + std::to_string(offset) + "] expected " +
              std::to_string(expected) + ", got " + std::to_string(value) +
              " at edge " + std::to_string(clock.edge));
    }

    template<class Bus>
    void mac(unsigned tag, int column, int mask, const Bus& data, bool accumulator) {
        const int op = (tag >> 18) & 15;
        const int index = tag & 255;
        const int first = (tag >> 8) & 511;
        const bool split = tag & (1<<17);
        for (int lane=0; lane<9; ++lane) {
            if (!(mask & (1<<lane))) continue;
            const int token = first + (split ? lane%3 : lane);
            const int channel = 64*(split ? 3*index + lane/3 : index) + column;
            int offset;
            switch (op) {
                case qk: {
                    const int key = 64*index + column;
                    if (key > previous+first) {
                        check(get(data, accumulator ? 32*lane : 16*lane, accumulator ? 32 : 16) == 0,
                              "masked key accumulator/code");
                        continue;
                    }
                    offset = (first*(count+previous) + key)*9 + lane;
                    break;
                }
                case pv: offset = first*576 + lane*64 + column; break;
                case head: offset = channel; break;
                case k: case v: offset = 192*token + channel; break;
                case gate: case up: offset = 1536*token + channel; break;
                default: offset = 576*token + channel;
            }
            const int actual = accumulator ? int32_t(get(data,32*lane,32)) : int16_t(get(data,16*lane,16));
            equal(opname[op] + (accumulator ? ".acc" : ".sat"),offset,actual);
        }
    }

    void tick() {
        gates.read_address = clock.edge%11 != 5;
        gates.read_reply = clock.edge%17 != 11;
        gates.write_address = logits && !hold_logits && clock.edge%13 != 6;
        gates.write_reply = logits && !(hold_final_reply || clock.edge%43 < 15);
        gates.write_data = logits && !hold_logits && clock.edge%7 != 2 &&
                           !(expect_fault && hold_final_reply && data_beats != 0);
        ddr.drive(dut,gates);
        if (inject_read && dut.mem_rd_valid) dut.mem_rd_err=3;
        clock.settle();
        if (dut.rst_n) {
            check(!dut.st_err || expect_fault,"unexpected command error " + std::to_string(dut.st_err_code));
            if (dut.kill) {
                saw_kill = true;
                have_even = false;
                inject_read = false;
                for (auto& due : sat_due) due.clear();
                qk_due.clear();
                arg_due.clear();
                check(expect_fault && !dut.arg_done && !dut.sat_valid && !dut.log_full &&
                      !dut.norm_done && !dut.q_done && !dut.write_valid,"stale output during kill");
            }
            if (dut.cap_stalled) ++full_drain_stalls;
            if (dut.qk_issue && !(qk_operand_rows&(1u<<dut.qk_issue_token))) {
                qk_operand_rows |= 1u<<dut.qk_issue_token;
                if (last_context_written+1 < dut.qk_issue_token) attn_overlap=true;
            }
            const auto drain_op=(dut.drn_tag>>18)&15;
            for (int op : {qk,pv,head}) {
                streak[op] = dut.drn_take && drain_op==unsigned(op) ? streak[op]+1 : 0;
                max_streak[op] = std::max(max_streak[op],streak[op]);
            }
            pp_peak=std::max(pp_peak,unsigned(dut.pp_used));
            check(dut.pp_used <= 32,"postprocess reservation overflow");
            if (dut.drn_take) {
                sat_due[drain_op].push_back(clock.edge+pp_latency);
                if (drain_op==qk) qk_due.push_back(clock.edge+pp_latency+1);
                if (drain_op==head) arg_due.push_back(clock.edge+pp_latency+1);
                if (drain_op==down && dut.drn_col==63) {
                    const int index=dut.drn_tag&255;
                    const int first=(dut.drn_tag>>8)&511;
                    const bool split=dut.drn_tag&(1<<17);
                    if ((split && index==2) || (!split && index==8 && first+9>=count))
                        half_free_due=clock.edge+5;
                }
                mac(dut.drn_tag,dut.drn_col,dut.drn_mask,dut.sums,true);
                ++drains[(dut.drn_tag>>18)&15];
            }
            if (dut.half_free) {
                check(half_free_due==clock.edge,"half release after the last coefficient read");
                ++half_freed;
            }
            if (dut.sat_valid) {
                const auto sat_op=(dut.sat_tag>>18)&15;
                if (sat_op==q || sat_op==k) {
                    if (dut.sat_col&1) {
                        check(have_even && dut.sat_col==rope_even_col+1 && dut.sat_tag==rope_even_tag &&
                              dut.sat_mask==rope_even_mask,"RoPE paired column metadata");
                        have_even=false;
                    } else {
                        check(!have_even,"unpaired RoPE even column");
                        have_even=true;
                        rope_even_tag=dut.sat_tag;
                        rope_even_mask=dut.sat_mask;
                        rope_even_col=dut.sat_col;
                    }
                }
                auto& expected=sat_due[(dut.sat_tag>>18)&15];
                check(!expected.empty() && expected.front()==clock.edge,"postprocess lane latency");
                expected.pop_front();
                mac(dut.sat_tag,dut.sat_col,dut.sat_mask,dut.sat_data,false);
                ++sats[(dut.sat_tag>>18)&15];
            }
            for (auto [valid, pending] : {std::pair<bool,std::deque<uint64_t>*>{bool(dut.qk_item_done),&qk_due},
                                          {bool(dut.arg_item_done),&arg_due}}) {
                check(valid == (!pending->empty() && pending->front()==clock.edge),"QK/ARG retirement latency");
                if (valid) pending->pop_front();
            }
            if (dut.rope_odd_take) {
                if (last_odd) check(clock.edge-last_odd >= 18,"RoPE spacing");
                last_odd = clock.edge;
            }
            if (dut.write_valid && !dut.write_ready) ++stalls;
            if (dut.write_valid && dut.write_ready) {
                if (dut.write_region==3 && get(dut.write_k,0,11)==63)
                    last_context_written=get(dut.write_t,0,9);
                for (int lane=0; lane<9; ++lane) if (dut.write_mask & (1<<lane)) {
                    const auto token = get(dut.write_t,9*lane,9);
                    const auto channel = get(dut.write_k,11*lane,11);
                    auto name = write_tensor;
                    int offset = 576*token+channel;
                    if (dut.write_region == 2) name = "q.ram";
                    if (dut.write_region == 3) name = "pv.sat";
                    if (dut.write_region == 4) {
                        name = dut.write_op == gate ? "silu" : "product";
                        offset = 1536*token+channel;
                    }
                    if (name == "norm.final") offset = channel;
                    equal(name,offset,int16_t(get(dut.write_data,16*lane,16)));
                }
            }
            if (dut.score_return) {
                check(score_row<unsigned(count),"unexpected score RAM return");
                for (int h=0; h<9; ++h)
                    equal("qk.sat",(score_row*(count+previous)+score_key)*9+h,
                          int8_t(get(dut.score_point,8*h,8)));
                if (++score_key == unsigned(previous)+score_row+1) { ++score_row; score_key=0; }
            }
            // The up item reads its SiLU operand, which returns B_LAT cycles later.
            if (dut.kill) sigma_due.clear();
            else {
                check(bool(dut.sigma_return)==(!sigma_due.empty() && sigma_due.front().first==clock.edge),"SiLU read latency");
                if (dut.sigma_return) {
                    for (int lane=0; lane<9; ++lane) {
                        const int offset=sigma_due.front().second[lane];
                        if (offset<0) continue;
                        equal("silu",offset,int16_t(get(dut.sigma_data,16*lane,16)));
                        ++sigma_count;
                    }
                    sigma_due.pop_front();
                }
                if (dut.sat_valid && ((dut.sat_tag>>18)&15)==up) {
                    std::array<int,9> offsets;
                    const bool split=dut.sat_tag & (1<<17);
                    for (int lane=0; lane<9; ++lane) {
                        const int t=((dut.sat_tag>>8)&511)+(split ? lane%3 : lane);
                        const int tile=dut.sat_tag&255;
                        const int k=64*(split ? tile*3+lane/3 : tile)+dut.sat_col;
                        offsets[lane]=(dut.sat_mask>>lane)&1 ? t*1536+k : -1;
                    }
                    sigma_due.emplace_back(clock.edge+dut.act_b_latency,offsets);
                }
            }
            if (dut.exp_take) {
                for (int h=0; h<9; ++h)
                    equal("exp",(e_row*(count+previous)+e_key)*9+h,get(dut.exp_data,8*h,8));
                if (++e_key == unsigned(previous)+e_row+1) { ++e_row; e_key = 0; }
            }
            if (dut.pv_u_valid)
                for (int h=0; h<9; ++h)
                    equal("pv.u",dut.pv_u_token*576+h*64+dut.pv_u_col,
                          int32_t(get(dut.pv_u_data,32*h,32)));
            if (dut.den_valid) {
                for (int h=0; h<9; ++h) {
                    equal("den",den_row*9+h,get(dut.den,17*h,17));
                    equal("max",den_row*9+h,int8_t(get(dut.score_max,8*h,8)));
                }
                ++den_row;
            }
            if (dut.pv_ok && !(pv_mask & (1u << dut.pv_token))) {
                for (int h=0; h<9; ++h) {
                    const uint64_t sum = golden("den",9*dut.pv_token+h);
                    unsigned power = 5;
                    for (auto s = sum; s > 1; s >>= 1) ++power;
                    const uint64_t dividend = uint64_t{4095} << power;
                    const uint64_t quotient = dividend/sum, rem = dividend%sum;
                    const auto nearest = quotient + (2*rem > sum || (2*rem == sum && quotient%2));
                    check(get(dut.pv_power,5*h,5) == power &&
                          get(dut.pv_recip,17*h,17) == nearest,"PV reciprocal");
                }
                pv_mask |= 1u << dut.pv_token;
            }
            if (dut.total_valid)
                equal("sum."+write_tensor,dut.total_token-norm_first,dut.total_value);
            if (dut.mean_valid) {
                const unsigned offset = 5*(dut.mean_token-norm_first);
                equal(write_tensor+".factors",offset,get(dut.mean_value,0,31));
                equal(write_tensor+".factors",offset+1,get(dut.mean_value,31,31));
                equal(write_tensor+".factors",offset+2,get(dut.mean_value,62,8));
            }
            if (dut.factor_valid) {
                const unsigned offset = 5*(dut.factor_token-norm_first);
                const int exponent = dut.factor_exponent >= 16 ? dut.factor_exponent-32 : dut.factor_exponent;
                equal(write_tensor+".factors",offset+3,exponent);
                equal(write_tensor+".factors",offset+4,dut.factor_value);
            }
            // Completion follows the later of the last total and the last write by one edge.
            if (dut.emb_done) {
                check(emb_total || emb_write,"embedding completion edge");
                emb_same_edge += emb_total && emb_write;
                ++embeddings;
            }
            emb_total = dut.square_valid;
            emb_write = dut.write_valid && dut.write_ready && get(dut.write_k,0,11) == 575;
            if (dut.norm_done) check(dut.write_valid && dut.write_ready && dut.write_region == 1,"norm completion edge");
            if (dut.q_done) check(dut.write_valid && dut.write_ready && dut.write_region == 2,"Q completion edge");
            if (dut.ctx_done) check(dut.write_valid && dut.write_ready && dut.write_region == 3,"context completion edge");
            if (dut.product_done) check(dut.write_valid && dut.write_ready && dut.write_op == up,"product completion edge");
            if (dut.res_write_done) check(dut.write_valid && dut.write_ready && dut.write_region == 0,"residual completion edge");
            if (dut.sum_done) check(dut.square_valid,"sum completion edge");
            norms += dut.norm_done;
            queries += dut.q_done;
            kvs += dut.kv_done && !seeding;
            contexts += dut.ctx_done;
            products += dut.product_done;
            residuals += dut.res_write_done;
            totals += dut.sum_done;
            if (dut.res_write_done) res_edge=clock.edge;
            if (dut.sum_done) sum_edge=clock.edge;
            if (dut.record_read && dut.record_index==0 && record_last+1==clock.edge)
                ++next_record_edges;
            if (dut.record_free) {
                check(dut.record_read && dut.record_index==575,"record release edge");
                record_last=clock.edge;
                ++records_freed;
            }
            head_reads += dut.head_take;
            if (dut.log_full) {
                ++logged;
                last_log = clock.edge;
                // The buffer stores the last column three cycles after argmax takes it.
                check((logged == 256) == (arg_edge && last_log == arg_edge+3),"arg_done/log_full edge");
            }
            if (dut.log_free) {
                check(dut.mem_wr_valid && dut.mem_wr_ready && dut.mem_wr_last,"log_free edge");
                ++freed;
            }
            if (dut.arg_done) {
                ++arg_results;
                arg_edge = clock.edge;
                check(!logits || (logged == 255 && !dut.log_full),"arg_done before the last segment");
                check(!dut.dma_done,"5E head completes before full-model DMA");
            }
            if (dut.log_occupied == 3) {
                ++log_stalls;
                if (hold_logits && ++full_slots == 19) hold_logits = false;
            }
            max_slots = std::max(max_slots,unsigned((dut.log_occupied&1) + (dut.log_occupied>>1)));
            if (dut.mem_wr_req_valid && dut.mem_wr_req_ready) ++bursts;
            if (dut.mem_wr_valid && dut.mem_wr_ready) ++data_beats;
            if (dut.mem_wr_resp_valid && dut.mem_wr_resp_ready) last_response = clock.edge;
        }
        ddr.commit(dut);
        clock.rising();
    }

    template<class Predicate>
    void wait(Predicate predicate, unsigned limit, const std::string& label) {
        clock.settle();
        for (unsigned cycle=0; !predicate() && cycle<limit; ++cycle) tick();
        check(predicate(),label + " timeout at edge " + std::to_string(clock.edge));
    }

    void norm(int kind, int first, int tokens, const char* tensor) {
        write_tensor = tensor;
        norm_first = first;
        const auto prior = norms;
        dut.norm = uint32_t(tokens | (first << 10) | (kind << 24));
        dut.norm_valid = 1;
        wait([&]{return dut.norm_ready;},40000,"norm ready");
        tick();
        dut.norm_valid = 0;
        wait([&]{return norms == prior+1;},40000,"norm done");
    }

    void mm(int op, int first, int tokens, int width, int keys, bool split, int span, int first_tile=0) {
        for (int w=0; w<3; ++w) dut.mm[w] = 0;
        const int mask = op == qk || op == pv || !split ? 511 : ((1<<tokens)-1)*73;
        unsigned offset = 0;
        for (const auto [bits, value] : {std::pair{9,span}, {5,first_tile}, {10,keys}, {11,width}, {10,tokens},
                {9,first}, {9,mask}, {1,int(split)}, {5,op == head ? 31 : 0}, {4,op}}) {
            put(dut.mm,offset,bits,value);
            offset += bits;
        }
        dut.mm_valid = 1;
        wait([&]{return dut.mm_ready;},200000,"mm ready for "+opname[op]);
        tick();
        dut.mm_valid = 0;
    }

    void read_region(int region, int first, int tokens, int width, const std::string& tensor) {
        dut.read_region = region;
        const int reads = tokens*width;
        for (int issue=0; issue<reads+dut.act_b_latency-1; ++issue) {
            dut.read_activation = issue<reads;
            dut.read_token = first+issue/width;
            dut.read_channel = issue%width;
            tick();
            const int item = issue-(dut.act_b_latency-1);
            if (item<0) continue;
            const int t = first+item/width;
            equal(tensor,(tensor == "norm.final" ? 0 : t)*width+item%width,int16_t(dut.read_data));
        }
        dut.read_activation = 0;
    }

    void seed_prefix() {
        if (!previous) return;
        seeding = true;
        for (int t=0; t<previous; ++t) {
            dut.seed_token = t;
            for (const bool is_value : {false,true}) {
                dut.seed_v = is_value;
                const auto name = is_value ? "v.prefix" : "k.prefix";
                for (int dim=0; dim<64; ++dim) {
                    dut.seed_dim = dim;
                    for (int h=0; h<3; ++h) put(dut.seed_data,24*h,8,golden(name,192*t+64*h+dim));
                    dut.seed_valid = 1;
                    wait([&]{return dut.seed_ready;},300,"seed KV cache");
                    tick();
                }
            }
            dut.seed_valid = 0;
            wait([&]{return dut.kv_done;},300,"physical seed K/V complete");
            tick();
        }
        seeding = false;
        dut.seeded_previous = previous;
    }

    void check_kv(bool prefix_only=false) {
        const int length=previous+(prefix_only ? 0 : count);
        const int k_reads = 64*((length+63)/64), reads = k_reads+length;
        // The testbench aligns the banks to the last one, two cycles after bank 0.
        const int delay = dut.kv_latency+1;
        for (int issue=0; issue<reads+delay; ++issue) {
            dut.read_kv = issue<reads;
            dut.kv_addr = issue<k_reads ? issue : 512+issue-k_reads;
            tick();
            const int item = issue-delay;
            if (item<0) continue;
            for (int h=0; h<3; ++h)
                for (int c=0; c<64; ++c) {
                    const auto code = int8_t(get(dut.kv_q,512*h+8*c,8));
                    const bool is_k = item<k_reads;
                    const int t = is_k ? item/64*64+c : item-k_reads;
                    const int dim = is_k ? item%64 : c;
                    if (t >= length) continue;
                    if (t < previous) equal(is_k ? "k.prefix" : "v.prefix",192*t+64*h+dim,code);
                    else equal(is_k ? "k.ram" : "v.sat",192*(t-previous)+64*h+dim,code);
                }
        }
        dut.read_kv = 0;
    }

    uint32_t address_for(int kind) const {
        for (unsigned n=0; n<244; ++n) {
            const auto word = ddr.readback(base+64+(n/4)*64);
            unsigned offset = (n%4)*16;
            if (word[offset] == kind) {
                uint32_t address = 0;
                for (int i=0; i<4; ++i) address |= uint32_t(word[offset+4+i]) << (8*i);
                return address;
            }
        }
        throw std::runtime_error("missing descriptor kind");
    }

public:
    Test(const char* image, const char* fixture, bool logits_enabled)
        : ddr(image,base,[this](Ddr::ResponseCode code) {
                  return expect_fault && code.write && code.transaction == 0 ? 2 : 0;
              }), golden(fixture), count(golden.tensors.at("ids").size()), previous(golden("previous",0)),
          logits(logits_enabled) {
        dut.rst_n = 0;
        tick();
        dut.rst_n = 1;
        tick();
    }

    void run(bool fault, bool rope_fault, bool reuse=false) {
        const bool split = count <= 3;
        const int groups = split ? 3 : 1;
        dut.cmd_model_addr = base;
        dut.cmd_load_desc = !reuse;
        dut.cmd_t = count;
        dut.cmd_logits_en = logits;
        dut.cmd_logits_addr = logits_address;
        dut.cmd_valid = 1;
        tick();
        dut.cmd_valid = 0;
        for (int t=0; t<count; ++t) {
            for (int delay=0; delay<13*(t+1); ++delay) tick();
            wait([&]{return dut.tok_in_ready;},30000,"token ready");
            dut.tok_in_valid = 1;
            dut.tok_in_id = golden("ids",t);
            tick();
            dut.tok_in_valid = 0;
        }
        for (int cycle=0; embeddings == 0 && cycle<40000; ++cycle) {
            dut.block_write = cycle%91 >= 74;
            tick();
        }
        dut.block_write = 0;
        check(embeddings == 1 && records_freed == unsigned(count),"embedding count and record release");
        read_region(0,0,count,576,"embed");
        std::cout << "PASS 5E-01 T=" << count << " tokens, bytes=" << count*576 << " stalls=" << stalls
                  << " next_record_edges=" << next_record_edges << " emb_same_edge=" << emb_same_edge << "\n";
        wait([&]{return dut.half0_ready;},30000,"layer parameters");
        norm(0,0,count,"norm.attn");
        read_region(1,0,count,576,"norm.attn");
        seed_prefix();

        dut.copy_valid = 1;
        wait([&]{return dut.copy_ready;},1000,"copy ready");
        mm(q,0,count,576,0,split,9/groups);
        dut.copy_valid = 0;
        wait([&]{return dut.write_valid && dut.write_region==2 && (get(dut.write_k,0,11)&1);},
             30000,"first RoPE second coordinate");
        dut.block_write = 1;
        const auto pending_column = get(dut.write_k,0,11);
        if (rope_fault) {
            expect_fault=true;
            inject_read=true;
            wait([&]{return dut.st_err && ddr.idle();},20000,"RoPE abort on real DDR read error");
            check(saw_kill && queries==0 && dut.st_err_code==5,"no Q confirmation after half a pair and kill");
            check_kv(true);
            dut.block_write=0;
            restart();
            std::cout << "PASS 5E-09 abort after first RoPE coordinate; preserved "
                      << previous << " prefix tokens; retry through norm\n";
            return;
        }
        for (unsigned delay=0; delay<9; ++delay) {
            tick();
            check(dut.write_valid && get(dut.write_k,0,11)==pending_column && queries==0,
                  "RoPE second coordinate did not stay pending");
        }
        dut.block_write = 0;
        mm(k,0,count,576,0,split,3/groups);
        mm(v,0,count,576,0,split,3/groups);
        wait([&]{return queries==1 && kvs==1;},50000,"Q and KV physical writes");
        read_region(2,0,count,576,"q.ram");
        check_kv();
        std::cout << "PASS 5E-03 T=" << count << " previous=" << previous << " Q/K/V and KV readback\n";

        for (int t=0; t<count; ++t) {
            const int keys=previous+t+1;
            const bool pressure=previous==62 && t==2;
            if (pressure) {
                wait([&]{return last_context_written==t-2;},30000,"earlier context written before the stall");
                dut.block_write=1;
            }
            mm(qk,t,1,64,keys,true,(keys+63)/64);
            if (pressure) {
                const auto old_stalls=full_drain_stalls;
                wait([&]{return dut.pp_used==32 && full_drain_stalls>old_stalls;},
                     30000,"context stall fills both postprocess and drain queues");
                check(attn_overlap && last_context_written<t-1,"next QK enters before previous PV commits");
                dut.block_write=0;
            }
            mm(pv,t,1,keys,keys,true,1);
            if (t==0 && keys>32) {
                dut.block_exp=1;
                wait([&]{return dut.exp_used==32;},30000,"full E FIFO in QK/PV integration");
                for (int delay=0; delay<16; ++delay) tick();
                check(e_row==0 && e_key==0 && dut.exp_used==32,"E was consumed during explicit stall");
                dut.block_exp=0;
            }
        }
        wait([&]{return contexts == 1;},30000,"context ready");
        check(score_row==unsigned(count) && !score_key,"score RAM row coverage");
        check(e_row == unsigned(count) && den_row == unsigned(count) && pv_mask == (1u<<count)-1,
              "all attention rows consumed and normalized");
        read_region(3,0,count,576,"pv.sat");
        std::cout << "PASS 5E-04 T=" << count << " L=" << previous+1 << ".." << previous+count
                  << " QK-softmax-PV and context readback"
                  << " QK_run=" << max_streak[qk] << " PV_run=" << max_streak[pv]
                  << " PP_peak=" << pp_peak << " P=19 QK_LAT=1"
                  << " overlap=" << attn_overlap << " cap_stalls=" << full_drain_stalls << "\n";
        check(max_streak[qk]>=64 && max_streak[pv]==64,"one item per cycle in QK and PV");
        if (previous) return;

        write_tensor = "res.attn";
        mm(o,0,count,576,0,split,9/groups);
        bool held_residual = false;
        for (unsigned cycle=0; cycle<50000 && (!residuals || !totals); ++cycle) {
            if (!held_residual && dut.write_valid && dut.write_region==0 &&
                (get(dut.write_k,split ? 66 : 0,11)==575) &&
                (split || int(get(dut.write_t,0,9))+9>=count)) {
                held_residual = true;
                dut.block_write = 1;
                for (unsigned delay=0; delay<12; ++delay) tick();
                check(totals == 1 && residuals == 0,"sum did not finish before blocked residual");
                dut.block_write = 0;
            }
            tick();
        }
        check(held_residual && residuals==1 && totals==1 && sum_edge < res_edge,"attention residual completion order");
        read_region(0,0,count,576,"res.attn");
        norm(1,0,count,"norm.ffn");
        read_region(1,0,count,576,"norm.ffn");
        for (int tile=0; tile<24/groups; ++tile) {
            mm(gate,0,count,576,0,split,1,tile);
            mm(up,0,count,576,0,split,1,tile);
            if (tile==0) {
                wait([&]{return dut.write_valid && dut.write_region==4 && dut.write_op==gate &&
                                get(dut.write_k,0,11)==63 &&
                                (split || int(get(dut.write_t,0,9))+9>=count);},
                     30000,"final SiLU write of pair zero");
                dut.block_write = 1;
                wait([&]{return dut.drn_valid && ((dut.drn_tag>>18)&15)==up && dut.drn_col==0;},
                     30000,"up waits behind its last SiLU write");
                for (unsigned delay=0; delay<5; ++delay) {
                    check(!dut.drn_take,"up took a drain before SiLU committed");
                    tick();
                }
                dut.block_write = 0;
            }
        }
        wait([&]{return products == 1;},10000,"FFN product ready");
        check(sigma_due.empty() && sigma_count==unsigned(count*1536),"SiLU RAM coverage");
        read_region(4,0,count,1536,"product");
        write_tensor = "res.ffn";
        mm(down,0,count,1536,0,split,9/groups);
        wait([&]{return residuals == 2 && totals == 2;},50000,"FFN residual");
        check(half_freed==1 && half_free_due < res_edge && res_edge < sum_edge,
              "coefficient release, destination write and unblocked down sum order");
        read_region(0,0,count,576,"res.ffn");
        std::cout << "PASS 5E-06/07 T=" << count << " O, residual, gate/up and down, completion orders=both\n";

        // The final norm takes the first total of the previous residual operation.
        norm(2,0,1,"norm.final");
        read_region(1,0,1,576,"norm.final");
        if (count>1) read_region(1,1,count-1,576,"norm.ffn");
        check(norms == 3,"three norm completion pulses");
        std::cout << "PASS 5E-02 T=" << count << " all norm kinds, RAM readback\n";
        if (count == 1) run_head(fault);
    }

    void run_head(bool fault) {
        const auto weight_address = address_for(8);
        dut.head_mode = 1;
        mm(head,0,1,576,0,true,256);
        expect_fault = fault;
        hold_final_reply = fault;
        for (unsigned round=0; round<256; ++round) {
            if (logits && !fault && round==5) hold_logits = true;
            dut.head_load = 1;
            for (int lane=0; lane<3; ++lane) {
                dut.head_lane = lane;
                for (unsigned row=0; row<576; ++row) {
                    dut.head_pos = row;
                    Ddr::drive_word(dut.head_word,ddr.readback(weight_address +
                                    ((3*round+lane)*576+row)*64));
                    tick();
                }
            }
            dut.head_load = 0;
            dut.head_present = 1;
            if (round == 255) hold_final_reply = true;
            wait([&]{return head_reads == (round+1)*576;},10000,"LM head round");
            dut.head_present = 0;
            for (int cycle=0; cycle<3; ++cycle) tick();
            if (fault && round==2) {
                // The first two segments use both outstanding write credits.
                // Release the faulty response while the second segment owns data.
                wait([&]{return bursts >= 2;},5000,"committed logits write segments");
                hold_final_reply = false;
                wait([&]{return dut.st_err && ddr.idle();},10000,"write error drain");
                check(saw_kill && dut.st_err_code==6 && dut.st_err_addr==logits_address &&
                      arg_results==0,"write fault identity and no argmax completion");
                for (unsigned i=0; i<192; i+=64) {
                    const auto word=ddr.readback(logits_address+i);
                    for (unsigned j=0; j<64; ++j)
                        equal("head.sat",i+j,int8_t(word[j]));
                }
                std::cout << "5E-09 logits write fault, committed segments drained\n";
                return;
            }
        }
        wait([&]{return arg_results == 1;},5000,"argmax done");
        const auto& codes = golden.tensors.at("head.sat");
        const auto best = std::max_element(codes.begin(),codes.end())-codes.begin();
        check(dut.best_id == best && drains[head] == 256*64 && sats[head] == 256*64 &&
              max_streak[head]==64,"LM codes, continuous rounds and best ID");
        hold_final_reply = false;
        if (logits) {
            wait([&]{return freed == 256 && ddr.idle();},10000,"logits DDR drain");
            check(last_response > arg_edge && bursts > 256 && max_slots==2 && full_slots==19,
                  "response independence, both slots full, and 4 KiB split");
        }
        for (unsigned i=0; i<49152; i+=64) {
            const auto word = ddr.readback(logits_address+i);
            for (unsigned j=0; j<64; ++j)
                check(int8_t(word[j]) == (logits ? codes[i+j] : 0),"DDR logits readback");
        }
        for (const auto guard : {logits_address-64,logits_address+49152}) {
            const auto word = ddr.readback(guard);
            check(std::all_of(word.begin(),word.end(),[](auto byte){return byte == 0;}),"DDR guard word");
        }
        std::cout << "PASS 5E-08 logits=" << logits << " best_id=" << best
                  << " log_full=" << logged << " log_free=" << freed << " bursts=" << bursts
                  << " max_slots=" << max_slots << " two_full_cycles=" << log_stalls
                  << " arg_edge=" << arg_edge << " last_response=" << last_response
                  << " LM_run=" << max_streak[head] << " PP_peak=" << pp_peak << " ARG_LAT=1\n";
    }

    void retry_logits(const char* fixture) {
        check(dut.st_err && dut.cmd_ready==0 && ddr.idle(),"write error state before retry");
        dut.err_clr=1;
        tick();
        dut.err_clr=0;
        dut.head_mode=0;
        dut.mm=VlWide<3>{};
        // Reset only the checker. Keep the DUT, DDR and loaded model intact.
        static_cast<Observations&>(*this)=Observations{};
        const auto old_id=golden("ids",0);
        golden=Fixture(fixture);
        check(golden("ids",0)!=old_id && count==1 && !previous,"new retry input");
        run(false,false,true);
        std::cout<<"PASS 5E-09 retry ID="<<golden("ids",0)<<" through argmax and 49152 DDR logits\n";
    }

    void restart() {
        dut.err_clr=1;
        tick();
        dut.err_clr=0;
        expect_fault=false;
        dut.head_mode=0;
        dut.mm=VlWide<3>{};
        dut.cmd_load_desc=0;
        dut.cmd_logits_en=0;
        dut.cmd_t=1;
        dut.seeded_previous=0;
        dut.cmd_valid=1;
        tick();
        dut.cmd_valid=0;
        wait([&]{return dut.tok_in_ready;},30000,"retry token ready");
        dut.tok_in_valid=1;
        dut.tok_in_id=6;
        write_tensor="embed.retry";
        tick();
        dut.tok_in_valid=0;
        wait([&]{return embeddings==2;},30000,"embedding after abort");
        read_region(0,0,1,576,"embed.retry");
        norm(0,0,1,"norm.retry");
        read_region(1,0,1,576,"norm.retry");
    }
};
}

int main(int argc, char** argv) {
    try {
        std::cout << std::unitbuf;
        check(argc == 4 || argc == 5,"execution fixture, image and logits flag required");
        const std::string_view mode(argv[3]);
        Test test(argv[1],argv[2],mode == "logits" || mode == "fault");
        test.run(mode == "fault",mode == "rope-fault");
        if (mode=="fault") {
            check(argc==5,"missing retry fixture");
            test.retry_logits(argv[4]);
        }
        std::cout << "PASS execution campaign\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << "FAIL " << e.what() << '\n';
        return 1;
    }
}

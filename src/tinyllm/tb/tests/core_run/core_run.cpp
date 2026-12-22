#include "Vcore_run_tb.h"
#include "coverage.hpp"
#include "bus_audit.hpp"
#include "ddr_timing.hpp"
#include "../scheduler/schedule.hpp"

#include <deque>
#include <iostream>
#include <set>
#include <string_view>

namespace {
constexpr uint32_t base = 65536, logits_base = 0x10000fc0, relocated_table = 0x11000fc0;
constexpr unsigned logit_bytes = 49152;
struct Trace {
    std::array<uint64_t,512> counters{};
    int layer=0, op=N_ATTN;
    void sample(const Vcore_run_tb& d) {
        if (!d.st_busy) return;
        ++counters[0];
        const bool read = d.mem_rd_valid && d.mem_rd_ready;
        const bool write = d.mem_wr_valid && d.mem_wr_ready;
        counters[8] += 64*read;
        counters[9] += 64*write;
        counters[10] += !read && !write;
        counters[11] += d.rd_pending && !read;
        if (d.command_state!=7 && !d.kill) {
            if (d.array_event) ++counters[d.array_event];
            counters[12] += d.w_full;
            counters[13] += d.drn_stall;
        }
        if (d.command_state==4) {
            if (!d.kill && d.mm_fire) {
                op = get(d.mm,69,4);
                layer = get(d.mm,64,5);
            }
            ++counters[layer==31 ? (op==HEAD ? 20 : 19) : 32+16*layer+op];
            if (!d.kill && d.attn_end) op=N_FFN;
            if (!d.kill && d.layer_end) {
                layer = layer==29 ? 31 : layer+1;
                op=N_ATTN;
            }
        } else if (d.command_state==6) {
            ++counters[21];
            counters[14] += !d.tok_out_ready;
        } else {
            const int phases[] = {0,16,17,18,0,20,21,15};
            ++counters[phases[d.command_state]];
        }
    }
};

class Test {
    Clock<Vcore_run_tb,2000> clock;
    Vcore_run_tb& d = clock.dut;
    Ddr ddr;
    Ddr::Gates gates;
    const Fixture* data=nullptr;
    bool inject=false, fault=false, timing=false, block_after_pv=false, stall_reads=false;
    bool last_response_held=false, overlap=false, saw_split_change=false, kept_half=false;
    int n=0, prev=0, norms=0, copies=0, layers=0, attns=0, frees=0, out_phase=0, norm_kind=0;
    int emb_pulses=0, dmas=0, args=0, peak=0, last_context=-1, contexts=0;
    int err_layer=0, err_op=0;
    uint32_t err_addr=0;
    unsigned context_stalls=0, split_full=0;
    std::array<unsigned,16> full_by_op{};
    std::array<uint32_t,30> coefficient_base{};
    std::set<uint32_t> delayed_coefficients;
    unsigned coefficient_delay=0;
    std::deque<std::pair<uint64_t,unsigned>> kv_reads;
    struct Readback { uint64_t edge; int layer; bool context; };
    std::deque<Readback> readbacks;
    bool saw_kill=false, seen_res=false, seen_sum=false;
    bool previous_split=true, saw_reload_zero=false;
    std::set<uint32_t> weights;
    std::map<uint32_t,unsigned> read_pages;
    std::deque<uint32_t> read_requests;
    std::vector<Descriptor> expected;
    size_t next_mm=0;
    std::vector<uint64_t> first_w, last_w;
    std::vector<unsigned> w_steps;
    std::array<std::array<uint32_t,7>,30> matrix_base{};
    unsigned qk_steps=0, pv_steps=0, w_stalls=0, delay_context=0;
    uint64_t qk_start=0, qk_last=0, pv_start=0, pv_last=0;
    int w_desc=-1;
    uint64_t final_reply=0, dma_edge=0;
    unsigned final_reply_wait=0;
    Trace trace;
    bool baseline_met=true, segment_readback=false;
    Coverage coverage;
    bool damaged=false, head_wait=false;
    using Events = std::vector<std::array<uint64_t,5>>;
    Events* control=nullptr;
public:
    enum class Fault { none, global, read, write, reset };
private:
    Fault stage_fault=Fault::none;
    bool stage6=false, bus_stalls=false, address_held=false;
    BusAudit bus;
    bool measuring=false;
    std::optional<ReadTimingAudit> read_audit;
    int cmd_count=0, in_count=0, out_count=0, done_count=0, emb_ids=0;
    int last_accepted_mm=0;
    uint64_t detected_edge=0, kv_first=0, kv_last=0;
    size_t reads_at_fault=0, writes_at_fault=0;
    bool expect_late_read=false, expect_late_write=false;
    unsigned fault_kv_bytes=0;
    Ddr::Word logit_guard{};


    // Compare cycles as well as transaction totals for clean and damaged images.
    void sample_control() {
        const bool read=d.mem_rd_req_valid && d.mem_rd_req_ready;
        check(!d.mem_wr_req_valid && !d.mem_wr_valid && !d.kill && !d.st_err &&
              !d.st_done && !d.tok_out_valid,"unexpected activity in layer comparison");
        const uint64_t events=d.command_state | (d.op<<4) | (d.array_event<<8) |
            (d.emb_fire<<12) | (d.norm_fire<<13) | (d.copy_fire<<14) | (d.mm_fire<<15) |
            (d.sat_valid<<16) | (d.write_fire<<17) | (d.collect_fire<<18) | (d.exp_take<<19) |
            (d.kv_read<<20) | (d.kv_wr_valid<<21) | (d.attn_end<<24) | (d.layer_end<<25) |
            (d.norm_done<<26) | (d.ctx_done<<27) | (d.sum_done<<28) | (d.w_take<<29);
        control->push_back({events,read ? (uint64_t(d.mem_rd_req_addr)<<8)+d.mem_rd_req_len+1 : 0,
            d.kv_read ? uint64_t(d.kv_addr) : 0,
            d.write_fire ? uint64_t(d.write_mask)+(d.write_region<<9) : 0,
            d.sat_valid ? (uint64_t(d.sat_tag)<<6)+d.sat_col : 0});
    }

    static int tag_op(uint32_t tag) { return (tag>>18)&15; }
    static int tag_layer(uint32_t tag) { return tag>>22; }
    static int tag_first(uint32_t tag) { return (tag>>8)&511; }
    static bool tag_split(uint32_t tag) { return tag & (1<<17); }

    static std::string prefix(int layer) { return "model.layers."+std::to_string(layer)+"."; }

    void equal(const std::string& key, size_t index, int64_t actual) const {
        // DR-02-28 excludes numerical comparisons only for the damaged image.
        if (damaged) return;
        const auto want = (*data)(key,index);
        if (want != actual)
            throw std::runtime_error(key+"["+std::to_string(index)+"] expected "+std::to_string(want)+
                ", got "+std::to_string(actual)+" at edge "+std::to_string(clock.edge));
    }

    void observe(const std::string& key, size_t index, int actual, const char* source="") {
        coverage.mark(source+key,index);
        equal(key,index,actual);
    }

    void compare_physical_kv() {
        if (stage6) {
            if (!kv_first) kv_first=clock.edge;
            kv_last=clock.edge;
        }
        for (int bank=0;bank<3;++bank) if ((d.kv_wr_valid>>bank)&1) {
            const int addr=get(d.kv_wr_addr,15*bank,15);
            const bool value=addr&512;
            const auto key=std::string(value ? "v." : "k.")+std::to_string(addr>>10);
            for (int byte=0;byte<64;++byte) if (get(d.kv_wr_mask,64*bank+byte,1)) {
                const int pos=value ? addr&511 : (addr&448)+byte;
                const int dim=value ? byte : addr&63;
                check(pos>=prev && pos<prev+n,"physical KV write outside append");
                observe(key,pos*192+bank*64+dim,int8_t(get(d.kv_wr_data,512*bank+8*byte,8)),"ram.");
                if (fault) ++fault_kv_bytes;
            }
        }
    }

    void compare_write() {
        const bool norm = d.write_region==1;
        const auto layer = prefix(d.layer);
        std::string name;
        int width=576, first=0;
        switch (d.write_region) {
            case 0:
                if (out_phase==O) name=layer+"residual_after_attention";
                else if (out_phase==DOWN) name=layer+"residual_after_ffn";
                else name="model.embed_tokens.output";
                break;
            case 1:
                if (norm_kind==0) name=layer+"input_layernorm.output";
                else if (norm_kind==1) name=layer+"post_attention_layernorm.output";
                else { name="model.norm.output"; first=n-1; }
                break;
            case 2: name=layer+"self_attn.query_post_rope"; break;
            case 3: name=layer+"self_attn.context"; break;
            case 4:
                width=1536;
                name=layer+"mlp."+(tag_op(d.out_tag)==GATE ? "silu_output" : "gate_product");
                break;
            default: throw std::runtime_error("unexpected activation region");
        }
        for (int lane=0; lane<9; ++lane) if ((d.write_mask>>lane)&1) {
            const auto t = get(d.write_t,9*lane,9);
            const auto k = get(d.write_k,11*lane,11);
            check(t>=unsigned(first) && t<unsigned(n) && k<unsigned(width),"activation write coordinates");
            const bool last_only = d.layer==29 && n>1 && (d.write_region>=2 ||
                (d.write_region==0 && out_phase!=0) || (norm && norm_kind==1));
            check(!last_only || t==unsigned(n-1),"write to skipped token in layer 29");
            observe(name, (t-first)*width+k, int16_t(get(d.write_data,16*lane,16)));
        }
    }

    void compare_sat() {
        const int op=tag_op(d.sat_tag), layer=tag_layer(d.sat_tag), first=tag_first(d.sat_tag);
        const auto p=prefix(layer);
        for (int lane=0; lane<9; ++lane) if ((d.sat_mask>>lane)&1) {
            const int key_tile=d.sat_tag&255;
            const int col=d.sat_col;
            const int actual=int16_t(get(d.sat_data,16*lane,16));
            const int token=first+(tag_split(d.sat_tag)?lane%3:lane);
            const int channel=64*(tag_split(d.sat_tag)?3*key_tile+lane/3:key_tile)+col;
            if (op==Q || op==K) {
                // Packed projection columns interleave the two halves of each head.
                const int dim=channel-col+32*(col%2)+col/2;
                observe(p+(op==Q ? "self_attn.q_proj.output" : "self_attn.k_proj.output"),
                        token*(op==Q ? 576 : 192)+dim,actual);
            } else if (op==V)
                observe("v."+std::to_string(layer),(prev+token)*192+channel,actual,"sat.");
            else if (op==HEAD) observe("lm_head.output",channel,actual);
            else if (op==QK && 64*key_tile+col<=prev+first)
                observe(p+"self_attn.score",(first*(n+prev)+64*key_tile+col)*9+lane,actual);
            else if (op==PV) observe(p+"self_attn.context",first*576+lane*64+col,actual,"sat.");
            else if (op==O) observe(p+"self_attn.o_proj.output",token*576+channel,actual);
            else if (op==DOWN) observe(p+"mlp.down_proj.output",token*576+channel,actual);
            else if (op==GATE || op==UP)
                observe(p+"mlp."+(op==GATE ? "gate_proj.output" : "up_proj.output"),token*1536+channel,actual);
        }
    }

    void compare_kv_word() {
        check(!kv_reads.empty() && kv_reads.front().first==clock.edge,"KV read response without request");
        const int a=kv_reads.front().second, layer=a>>10;
        kv_reads.pop_front();
        const bool value=a&512;
        const auto name=std::string(value?"v.":"k.")+std::to_string(layer);
        const auto& tensor=data->tensors.at(name);
        for (int group=0; group<3; ++group) for (int byte=0; byte<64; ++byte) {
            const int token=value ? a&511 : (a&448)+byte;
            if (token>=n+prev) continue;
            const int dim=value ? byte : a&63;
            const size_t index=token*192+group*64+dim;
            const int actual=int8_t(get(d.kv_data,512*group+8*byte,8));
            if (tensor.at(index)!=actual) equal(name,index,actual);
        }
    }

    void compare_collect() {
        const auto tag=d.collect_tag;
        const bool split=tag_split(tag);
        const auto key=std::string(tag_op(tag)==V?"v.":"k.")+std::to_string(tag_layer(tag));
        for (int lane=0; lane<9; ++lane) if ((d.collect_mask>>lane)&1) {
            const int token = prev+tag_first(tag)+(split?lane%3:lane);
            const int head = split?lane/3:int(tag&255);
            check(token>=prev && token<prev+n,"KV writes outside append");
            observe(key,192*token+64*head+d.collect_dim,int8_t(get(d.collect_data,8*lane,8)));
        }
    }

    // The stored total of a token slot.
    int64_t total(int slot) {
        d.read_slot=slot;
        clock.settle();
        return d.read_total;
    }

    void check_halves(unsigned layer) const {
        check((d.half_ok&(1u<<(layer%2))) && get(d.half_layer,5*(layer%2),5)==layer,
              "wrong coefficient half on acceptance");
    }

    void schedule_events() {
        if (d.emb_fire) ++emb_pulses;
        if (d.emb_done) {
            for (int t=0;t<n;++t) equal("sum.model.embed_tokens.output",t,total(t));
        }
        if (d.norm_fire) {
            const int layer = get(d.norm,19,5), kind = get(d.norm,24,2);
            const int first = kind==2 || (kind==1 && layer==29 && n>1) ? n-1 : 0;
            check(kind==norms%2 || (norms==60 && kind==2),"norm order");
            check(layer==(kind==2 ? 31 : norms/2) &&
                  get(d.norm,10,9)==unsigned(first) &&
                  get(d.norm,0,10)==unsigned(n-first),"norm descriptor");
            if (kind!=2) check_halves(layer);
            norm_kind=kind;
            ++norms;
        }
        if (d.copy_fire) {
            check(d.copy_layer==copies,"copy layer not sequential");
            check_halves(d.copy_layer);
            ++copies;
        }
        if (d.mm_fire) {
            check(next_mm<expected.size(),"extra mm descriptor");
            const auto& mm=expected[next_mm];
            mm.check_port(d.mm);
            w_desc=int(next_mm++);
            if (mm.op==PV && mm.first==0) check(!d.pv_ok && !d.exp_take,"PV acceptance waits for E or reciprocal");
            if (mm.op==QK && mm.first>0 && last_context<mm.first-1) overlap=true;
            if (mm.op==O) check(last_context==n-1,"O accepted before last context");
            if (mm.op==O || mm.op==DOWN) out_phase=mm.op;
        }
        if (d.w_take) {
            check(w_desc>=0,"W taken without descriptor");
            if (!first_w[w_desc]) first_w[w_desc]=clock.edge;
            last_w[w_desc]=clock.edge;
            ++w_steps[w_desc];
        }
        if (d.half_free) {
            check(d.half_free_layer==frees && d.half_free_layer==layers,
                  "coefficient half_free does not follow the down label");
            ++frees;
        }
        // The step ends exactly one edge after the later of its two completions.
        if (d.attn_end || d.layer_end) {
            check(seen_res && seen_sum && d.layer==layers,"completion edge before both events");
            seen_res=seen_sum=false;
            if (d.attn_end) ++attns;
            if (d.layer_end) {
                ++layers;
                last_context=-1;
            }
        } else if (seen_res && seen_sum) throw std::runtime_error("late O/down completion");
        if (d.res_done) { check(!seen_res,"duplicate residual completion"); seen_res=true; }
        if (d.sum_done) { check(!seen_sum,"duplicate square completion"); seen_sum=true; }
    }

    void record_bus() {
        if (d.mem_rd_valid && d.mem_rd_ready && d.mem_rd_last) {
            check(!read_requests.empty(),"read response without accepted request");
            read_requests.pop_front();
        }
        if (d.mem_rd_req_valid && d.mem_rd_req_ready) {
            const auto a=d.mem_rd_req_addr;
            read_requests.push_back(a);
            ++read_pages[a];
            if (weights.count(a)) check(read_pages[a]==1,"duplicate W request");
        }
        if (d.mem_wr_req_valid && d.mem_wr_req_ready) {
            const auto a=d.mem_wr_req_addr;
            check(d.cmd_logits_en && a>=logits_base &&
                  a+64u*(1+d.mem_wr_req_len)<=logits_base+49152,"write outside logits span");
        }
        if (d.mem_wr_resp_valid && d.mem_wr_resp_ready) final_reply=clock.edge;
    }

    void drive_stage6() {
        if (bus_stalls) {
            gates.read_address=clock.edge%23>=3;
            gates.write_address=!bus.write_addresses.empty() || !bus.write_lengths.empty();
            gates.write_data=bus.write_lengths.size()!=1 || bus.write_addresses.size()>=2;
            if (trace.counters[9]<logit_bytes) gates.write_reply=clock.edge%17>=5;
        }
        if (stage_fault==Fault::read && !detected_edge && !address_held &&
            d.layer==1 && d.op>=K && d.op<=V && !bus.pending.empty() &&
            bus.pending.front().req.beats-bus.pending.front().beat>8) {
            // Leave a selected address on the bus at the failing data beat.
            gates.read_address=false;
            address_held=d.mem_rd_req_valid;
        }
        if (stage_fault==Fault::read && detected_edge)
            gates.read_address=clock.edge>=detected_edge+6;
        if ((stage_fault==Fault::write || stage_fault==Fault::reset) && !detected_edge) {
            gates.write_data=bus.write_addresses.size()<2 && bus.write_lengths.empty();
            gates.write_reply=stage_fault==Fault::write && bus.write_addresses.size()>=2 && d.mem_wr_valid;
            // The first segment has one beat. Hold the second segment from its first beat.
        } else if (stage_fault==Fault::write && detected_edge) {
            gates.write_data=clock.edge>=detected_edge+5;
        }
    }

    void sample_stage6() {
        if (!d.st_err)
            check(!(d.st_err_code || d.st_err_layer || d.st_err_op || d.st_err_addr),
                  "error fields exposed outside ERROR");
        cmd_count+=d.cmd_valid && d.cmd_ready;
        in_count+=d.tok_in_valid && d.tok_in_ready;
        out_count+=d.tok_out_valid && d.tok_out_ready;
        done_count+=d.st_done;
        emb_ids+=d.embedding_id_fire;
        if (fault) check(!d.tok_out_valid && !d.st_done,"failed command signaled success");
        if (d.command_state==7) {
            check(!d.tok_in_ready && !d.mm_fire && !d.norm_fire && !d.copy_fire &&
                  !d.write_fire && !d.kv_wr_valid && !d.dma_write_internal && !d.embedding_id_fire,
                  "work committed during drain");
            check(bus.reads.size()+unsigned(d.mem_rd_req_valid && d.mem_rd_req_ready) <=
                    reads_at_fault+expect_late_read &&
                  bus.write_addresses.size()+unsigned(d.mem_wr_req_valid && d.mem_wr_req_ready) <=
                    writes_at_fault+expect_late_write, "new request selected during drain");
        }
        if (d.fault_detect) {
            // The error registers take the address and the operation on this edge.
            check(fault && !detected_edge,"unexpected fault");
            detected_edge=clock.edge;
            if (stage_fault==Fault::global || stage_fault==Fault::read)
                err_addr=bus.pending.front().req.addr;
            if (stage_fault==Fault::write) err_addr=bus.write_addresses.at(bus.replies).addr;
            if (stage_fault==Fault::read) {
                check(d.layer==1 && last_accepted_mm>=Q && last_accepted_mm<=V &&
                      d.mem_rd_valid && !d.mem_rd_last && d.mem_rd_req_valid &&
                      !d.mem_rd_req_ready && fault_kv_bytes==384,"read fault setup");
                // The scheduler exposes the next Q/K/V offer while issuing the trio.
                err_op=std::min(last_accepted_mm+1,int(V));
                check(d.op==err_op,"fault does not coincide with expected trio step");
            }
        }
        if (d.kill) {
            check(clock.edge==detected_edge+2 && !d.layer_end && !d.attn_end &&
                  !d.write_fire && !d.kv_wr_valid && !d.dma_write_internal, "unexpected commit on kill");
            reads_at_fault=bus.reads.size();
            writes_at_fault=bus.write_addresses.size();
            expect_late_read=d.mem_rd_req_valid;
            expect_late_write=d.mem_wr_req_valid;
            std::cout<<"kill edge="<<clock.edge<<" reads_pending="<<bus.pending.size()
                     <<" writes_pending="<<bus.write_addresses.size()-bus.replies;
            for (const auto& read:bus.pending)
                std::cout<<" read="<<read.req<<" next_beat="<<read.beat;
            for (size_t i=bus.replies;i<bus.write_addresses.size();++i)
                std::cout<<" write="<<bus.write_addresses[i];
            if (expect_late_read)
                std::cout<<" pending_read="<<Burst{d.mem_rd_req_addr,1u+d.mem_rd_req_len};
            if (expect_late_write)
                std::cout<<" pending_write="<<Burst{d.mem_wr_req_addr,1u+d.mem_wr_req_len};
            std::cout<<std::endl;
        }
        if (d.mm_fire && !d.kill) last_accepted_mm=get(d.mm,69,4);
        if (stage_fault==Fault::read && d.kv_wr_valid && d.layer==0) compare_physical_kv();
        bus.sample(d);
        if (read_audit) read_audit->sample(d, clock.edge);
    }

    void tick() {
        if (stall_reads && !coefficient_delay && !read_requests.empty()) {
            const auto address=read_requests.front();
            if ((address==coefficient_base[1]+40960 || address==coefficient_base[29]+40960) &&
                delayed_coefficients.insert(address).second)
                coefficient_delay=97;
        }
        gates.read_reply=!stall_reads || (!coefficient_delay && clock.edge%11!=0);
        if (coefficient_delay) --coefficient_delay;
        if (final_reply_wait) {
            gates.write_reply=--final_reply_wait==0;
            last_response_held=true;
        }
        if (stage6) drive_stage6();
        ddr.drive(d,gates);
        if (inject && d.mem_rd_valid && d.layer<30 && d.command_state==4 &&
            (d.mm_offer || d.norm_offer || d.norm_done)) d.mem_rd_err=2;
        if (!detected_edge && d.mem_rd_valid &&
            ((stage_fault==Fault::global && d.command_state==2) ||
             (stage_fault==Fault::read && address_held && !d.mem_rd_last))) d.mem_rd_err=2;
        if (stage_fault==Fault::write && !detected_edge && d.mem_wr_resp_valid)
            d.mem_wr_resp_err=2;
        clock.settle();
        if (stage6 && d.rst_n) sample_stage6();
        if (control) sample_control();
        if (timing && d.w_take) {
            const int kinds[16]={-1,-1,-1,-1,-1,0,1,2,-1,-1,3,-1,4,5,6,-1};
            const auto address=matrix_base[d.operand_layer][kinds[d.array_op]];
            for (int g=0;g<3;++g) {
                const auto word=ddr.readback(address+64*((3*d.operand_tile+g)*d.operand_k_len+d.operand_k));
                auto* lane=&d.feeder_w[g*16];
                Ddr::drive_word(lane,word);
            }
            clock.settle();
        }
        if (d.rst_n && data) {
            if (!fault && d.st_err)
                throw std::runtime_error("core error " + std::to_string(d.st_err_code) +
                    " layer " + std::to_string(d.st_err_layer) + " op " + std::to_string(d.st_err_op));
            trace.sample(d);
            if (!stage6 && d.fault_detect) {
                check(fault && inject && !read_requests.empty(),"unexpected fault");
                inject=false;
                // The fault is scheduled during the first attention norm, before Q.
                check(d.command_state==4 && !next_mm && !layers,"unexpected injection phase");
                err_layer=0;
                err_op=N_ATTN;
                err_addr=read_requests.front();
            }
            if (!stage6 && d.kill) {
                check(fault && !inject && !saw_kill,"unexpected kill");
                saw_kill=true;
                check(!d.layer_end && !d.attn_end && !d.arg_done && !d.tok_out_valid,
                      "commit on kill");
            }
            if (!stage6 || !fault) record_bus();
            if (!fault) {
                if (d.sum_done) {
                    const auto key=prefix(d.layer)+(out_phase==O ? "residual_after_attention" : "residual_after_ffn");
                    const int first=d.layer==29 ? n-1 : 0;
                    for (int t=first;t<n;++t) equal("sum."+key,t,total(t-first));
                }
                schedule_events();
                // A timing segment covers embedding and layer 0. Only the next
                // norm (layer 1) lies beyond the single-layer reference.
                if (d.write_fire && (!timing || d.command_state==3 || d.layer==0)) compare_write();
                if (d.sat_valid) compare_sat();
                if (d.collect_fire) compare_collect();
                if (d.kv_wr_valid) compare_physical_kv();
                if (d.array_op==HEAD && d.array_event==2 && !first_w.back()) head_wait=true;
                if (d.kv_valid) compare_kv_word();
                if (d.out_fire && tag_op(d.out_tag)==PV && d.out_col==63) {
                    last_context=tag_first(d.out_tag);
                    ++contexts;
                }
                if (d.dma_done) {
                    check((d.half_ok&1) && (d.half_layer&31)==0,"DMA done without layer zero");
                    dma_edge=clock.edge;
                    ++dmas;
                }
                if (d.arg_done) ++args;
                if (d.w_split!=previous_split && d.command_state==4) {
                    check(n>=4 && d.w_split && d.w_layer==29 && d.w_kind==0,"unexpected W mode change");
                    saw_split_change=true;
                }
                if (frees>=29 && (d.half_ok&1) && (d.half_layer&31)==0) saw_reload_zero=true;
                previous_split=d.w_split;
                peak=std::max(peak,int(d.w_slots));
                check(peak<=16,"W slot overflow");
                split_full+=d.w_full;
                if (d.w_full) ++full_by_op[d.command_state==5 ? HEAD : int(d.op)];
                if (!timing) {
                    const bool would_select = d.command_state>=3 && d.command_state<=5 &&
                        d.w_split && d.w_group==0 && d.w_slots==16 && !d.w_issued_all &&
                        (d.w_layer==30 || d.w_has_page) && d.read_slot_available && !d.other_read_ready;
                    check(bool(d.w_full)==would_select,"W-full priority/capacity accounting");
                    check(!d.w_full || !d.w_select,"DMA selected a full W slot");
                }
                if (d.array_event==1 && d.array_op==QK) {
                    if (!qk_steps) qk_start=clock.edge;
                    ++qk_steps;
                    qk_last=clock.edge;
                }
                if (d.array_event==1 && d.array_op==PV) {
                    if (!pv_steps) pv_start=clock.edge;
                    ++pv_steps;
                    pv_last=clock.edge;
                }
                w_stalls+=d.array_event==2;
                context_stalls+=d.ctx_stalled;
                // The testbench lines up the banks two cycles after the first one answers.
                if (d.kill) kv_reads.clear();
                else if (d.kv_read) kv_reads.emplace_back(clock.edge+d.kv_latency+2,d.kv_addr);
            }
        }
        ddr.commit(d);
        const bool pv_accepted=d.mm_fire && get(d.mm,69,4)==PV;
        const bool layer_completed=d.layer_end && !fault && data;
        const bool context_written=d.ctx_done && !fault && data && d.layer==0;
        clock.rising();
        if (layer_completed) {
            check(d.layer==unsigned(layers==30 ? 31 : layers) && d.op==N_ATTN,
                  "layer did not advance after down completion");
            coverage.finish();
            coverage.begin(layers,n,prev);
            readbacks.push_back({clock.edge+d.act_b_latency,layers-1,false});
            if (stage6 && n>=511 && layers%5==0)
                std::cout<<"layers checked="<<layers<<" edge="<<clock.edge<<std::endl;
        }
        if (segment_readback && context_written)
            readbacks.push_back({clock.edge+d.act_b_latency,0,true});
        // The last write reaches the RAM a few cycles after it is accepted.
        if (!readbacks.empty() && readbacks.front().edge<=clock.edge) {
            read_activation(readbacks.front().layer,readbacks.front().context);
            readbacks.pop_front();
        }
        if (block_after_pv && pv_accepted) {
            block_after_pv=false;
            delay_context=9000;
            d.block_context=1;
        }
        if (delay_context && --delay_context==0) d.block_context=0;
    }

    template<class Predicate>
    void until(Predicate limit, uint64_t budget, const char* explanation) {
        const auto end=clock.edge+budget;
        clock.settle();
        while (!limit() && clock.edge<end) tick();
        clock.settle();
        if (!limit()) throw std::runtime_error(std::string(explanation)+" at edge "+std::to_string(clock.edge)+
            ", cmd="+std::to_string(d.command_state)+", layer="+std::to_string(d.layer)+
            ", op="+std::to_string(d.op)+", mm="+std::to_string(next_mm)+
            ", Wwait="+std::to_string(d.w_wait)+", Wslots="+std::to_string(d.w_slots));
    }

    void read_activation(int layer,bool context) {
        d.read_activation=1;
        d.read_context=context;
        for (int t=0;t<n;++t) {
            const int source_layer=layer==29 && t<n-1 ? 28 : layer;
            const auto name=prefix(source_layer)+(context ? "self_attn.context" : "residual_after_ffn");
            d.read_t=t;
            for (int k=0;k<576;++k) {
                d.read_k=k;
                clock.settle();
                equal(name,576*t+k,int16_t(d.read_value));
            }
        }
        // The last layer of a prefill stores the total of its only token in slot 0. Slots 1 and 2
        // share its row and are not valid afterwards; later rows keep the previous layer.
        if (!context) for (int slot=0;slot<n;++slot) {
            const bool only=layer==29 && n>1;
            if (only && (slot==1 || slot==2)) continue;
            equal("sum."+prefix(only && slot ? 28 : layer)+"residual_after_ffn",
                  only && !slot ? n-1 : slot,total(slot));
        }
        d.read_activation=0;
        clock.settle();
    }

    void verify_perf() {
        uint64_t sum=0;
        // Reads are pipelined: the response follows its request by two edges.
        d.perf_req=1;
        d.perf_index=0;
        tick();
        for (int idx=0;idx<512;++idx) {
            d.perf_req=idx<511;
            d.perf_index=idx+1;
            tick();
            check(d.perf_valid && !d.perf_overflow,"counter response timing or overflow");
            check(d.perf_data==trace.counters[idx],"perf mismatch at index "+std::to_string(idx));
            if (idx>=15) sum+=d.perf_data;
        }
        check(sum==trace.counters[0],"phase partition");
    }

    void seed_prefix(const Fixture& fixture,const std::string& path) {
        d.seed_previous=fixture("previous",0);
        d.seed_directory=path+"-kv";
        d.seed_valid=1;
        tick();
        d.seed_valid=0;
    }

    void start(bool load, bool logits, unsigned count, unsigned previous, uint32_t model_addr,
               uint32_t logit_addr=logits_base) {
        bus={};
        gates={};
        cmd_count=in_count=out_count=done_count=emb_ids=last_accepted_mm=0;
        detected_edge=kv_first=kv_last=0;
        expect_late_read=expect_late_write=address_held=false;
        reads_at_fault=writes_at_fault=0;
        fault_kv_bytes=0;
        err_addr=0;
        d.cmd_load_desc=load;
        d.cmd_logits_en=logits;
        d.cmd_logits_addr=logit_addr;
        d.cmd_model_addr=model_addr;
        d.cmd_l_prev=previous;
        d.cmd_t=count;
        d.tok_out_ready=measuring;
        d.preload_w=timing;
        check(d.cmd_ready,"command port not idle");
        d.cmd_valid=1;
        tick();
        d.cmd_valid=0;
    }

    void input_token(int id) {
        if (!measuring) until([&]{return d.tok_in_ready;},12000,"token input timeout");
        d.tok_in_id=id;
        d.tok_in_valid=1;
        if (measuring) until([&]{return d.tok_in_ready;},12000,"token input timeout");
        tick();
        d.tok_in_valid=0;
    }

    void prepare(const Fixture& f, bool load, bool logits, int layer_limit, bool seeded,
                 uint32_t model_addr=base, bool delay_token=false, int first_id=-1) {
        data=&f;
        n=f.tensors.at("ids").size();
        prev=f("previous",0);
        coverage.begin(0,n,prev);
        head_wait=false;
        norms=copies=layers=attns=frees=contexts=out_phase=norm_kind=emb_pulses=dmas=args=peak=0;
        last_context=-1;
        trace={};
        kv_reads.clear();
        readbacks.clear();
        saw_kill=saw_reload_zero=saw_split_change=overlap=seen_res=seen_sum=false;
        context_stalls=split_full=qk_steps=pv_steps=w_stalls=coefficient_delay=0;
        delayed_coefficients.clear();
        full_by_op.fill(0);
        qk_start=qk_last=pv_start=pv_last=0;
        next_mm=0;
        w_desc=-1;
        previous_split=n<4;
        dma_edge=final_reply=0;
        last_response_held=false;
        expected=schedule(n,prev,layer_limit);
        first_w.assign(expected.size(),0);
        last_w.assign(expected.size(),0);
        w_steps.assign(expected.size(),0);
        weights.clear();
        read_pages.clear();
        const auto& table=f.tensors.at("ddr");
        for (size_t offset=0;offset<table.size();offset+=4) {
            const auto kind=table[offset+1], address=table[offset+2], length=table[offset+3];
            if (kind<7) matrix_base[table[offset]][kind]=address;
            if (kind==7) coefficient_base[table[offset]]=address;
            if (kind<7 || kind==8) for (int i=0;i<length;i+=4096) weights.insert(address+i);
        }
        kept_half=!load && (d.half_ok&1) && (d.half_layer&31)==0;
        start(load,logits,n,seeded?0:prev,model_addr);
        const auto& ids=f.tensors.at("ids");
        for (int i=0;i<n;++i) {
            if (delay_token && i==1) {
                for (int delay=0;delay<87;++delay) tick();
                std::cout<<"input token 1 delayed 87 cycles"<<std::endl;
            }
            const int id=i==0 && first_id>=0 ? first_id : ids[i];
            check(id==ids[i],"feedback token differs from independent golden input");
            input_token(id);
        }
    }

    void inspect_cache(const Fixture& fixture, int length) {
        const auto* old=data;
        data=&fixture;
        d.inspect_kv=1;
        for (int layer=0;layer<30;++layer) {
            for (bool value : {false,true}) {
                const auto key=std::string(value?"v.":"k.")+std::to_string(layer);
                const auto& tensor=fixture.tensors.at(key);
                const int words=value ? length : 64*((length+63)/64);
                for (int word=0;word<words;++word) {
                    d.inspect_kv_addr=layer*1024+512*value+word;
                    clock.settle();
                    for (int bank=0;bank<3;++bank) for (int byte=0;byte<64;++byte) {
                        const int token=value ? word : (word&448)+byte;
                        if (token>=length) continue;
                        const int dim=value ? byte : word&63;
                        const size_t index=token*192+bank*64+dim;
                        const int actual=int8_t(get(d.inspect_kv_data,512*bank+byte*8,8));
                        if (tensor.at(index)!=actual) equal(key,index,actual);
                    }
                }
            }
        }
        d.inspect_kv=0;
        data=old;
        std::cout<<"cache readback bytes="<<30*length*384<<std::endl;
    }

    uint32_t block_address(int kind) const {
        const auto& table=data->tensors.at("ddr");
        for (size_t i=0;i<table.size();i+=4)
            if (table[i+1]==kind) return table[i+2];
        throw std::runtime_error("missing image block");
    }

    void verify_bus(const Fixture& f, bool load, bool logits, uint32_t model_addr) const {
        bus.check_drained();
        std::vector<Burst> descriptor, embeddings, reads, writes;
        if (load) split_bursts(descriptor,model_addr,4096);
        const auto embedding=block_address(10);
        for (auto id : f.tensors.at("ids")) split_bursts(embeddings,embedding+640*id,640);
        reads=descriptor;
        reads.insert(reads.end(),embeddings.begin(),embeddings.end());
        const auto& table=f.tensors.at("ddr");
        for (size_t i=0;i<table.size();i+=4) {
            const auto kind=table[i+1];
            if (kind==10 || (kind==11 && !load)) continue;
            split_bursts(reads,table[i+2],table[i+3]);
            if (kind==7 && table[i]==0 && !kept_half) split_bursts(reads,table[i+2],table[i+3]);
        }
        check(bus.reads.size()>=descriptor.size() &&
              std::equal(descriptor.begin(),descriptor.end(),bus.reads.begin()),"descriptor burst sequence");
        std::vector<Burst> actual_embeddings;
        for (const auto& burst:bus.reads)
            if (burst.addr>=embedding && burst.addr<embedding+640*49152)
                actual_embeddings.push_back(burst);
        check(actual_embeddings==embeddings,"embedding burst sequence");
        auto actual=bus.reads;
        std::sort(reads.begin(),reads.end());
        std::sort(actual.begin(),actual.end());
        check(reads==actual,"read burst addresses, lengths or counts differ from image");
        if (logits)
            for (unsigned i=0;i<logit_bytes;i+=192) split_bursts(writes,logits_base+i,192);
        check(writes==bus.write_addresses,"write burst addresses, lengths or counts");
        std::cout<<"bus rd_requests="<<reads.size()<<" wr_requests="<<writes.size()
                 <<" rd_peak="<<bus.rd_peak<<" wr_peak="<<bus.wr_peak<<" layer0_retained="<<kept_half;
        for (const auto& burst:descriptor) std::cout<<" descriptor="<<burst;
        if (n==1) for (const auto& burst:embeddings) std::cout<<" embedding="<<burst;
        if (logits) std::cout<<" first_logits="<<writes[0]<<writes[1];
        std::cout<<std::endl;
        if (bus_stalls) {
            check(bus.read_stalls && bus.address_stalls && bus.data_stalls && bus.reply_stalls &&
                  bus.data_first && bus.address_first,"missing bus backpressure or channel order");
            std::cout<<"stalls AR="<<bus.read_stalls<<" AW="<<bus.address_stalls
                     <<" W="<<bus.data_stalls<<" B="<<bus.reply_stalls
                     <<" data-before-address="<<bus.data_first
                     <<" address-before-data="<<bus.address_first<<std::endl;
        }
    }

    void report_gaps() {
        if (n!=1) return;
        unsigned count=0;
        uint64_t maximum=0;
        for (size_t i=1;i<expected.size();++i) {
            if (!first_w[i] || !last_w[i-1]) continue;
            const auto gap=first_w[i]-last_w[i-1]-1;
            if ((expected[i-1].op==Q && expected[i].op==K) ||
                (expected[i-1].op==K && expected[i].op==V) ||
                (expected[i-1].op==GATE && expected[i].op==UP) ||
                (expected[i-1].op==UP && expected[i].op==GATE)) {
                ++count;
                maximum=std::max(maximum,gap);
            }
        }
        std::cout<<" W transitions="<<count<<" raw max gap="<<maximum;
    }

public:
    explicit Test(const char* image, bool stage=false) : ddr(image,base), stage6(stage) {
        d.rst_n=0;
        tick();
        d.rst_n=1;
        tick();
        if (stage6) {
            logit_guard.fill(0xa5);
            for (int i=-64;i<=int(logit_bytes);i+=64) ddr.initialize(logits_base+i,logit_guard);
        }
    }

    int complete(const Fixture& f, bool load, bool logits, bool stall, bool baseline=false,
                 uint32_t model_addr=base, bool stress=false, int first_id=-1) {
        stall_reads=stall;
        bus_stalls=stress;
        std::vector<Ddr::Word> untouched;
        if (stage6 && !logits)
            for (unsigned i=0;i<logit_bytes;i+=64) untouched.push_back(ddr.readback(logits_base+i));
        prepare(f,load,logits,30,false,model_addr,stress,first_id);
        const uint64_t budget=6000000+400000*uint64_t(n);
        if (stage6) std::cout<<"command T="<<n<<" L_prev="<<prev<<" cycle_budget="<<budget<<std::endl;
        if (logits && !measuring) {
            until([&]{return trace.counters[9]==49152;},budget,"last logit beat timeout");
            final_reply_wait=47;
            for (int i=0;i<46;++i) {
                check(!d.tok_out_valid && !d.dma_done,"completion before final write response");
                tick();
            }
            check(last_response_held,"last write response gate not exercised");
        }
        until([&]{return d.tok_out_valid || d.st_err;},budget,"token output timeout");
        check(!d.st_err && d.tok_out_valid && d.st_busy && d.st_cache_len==prev,
              "token output state incorrect, error "+std::to_string(d.st_err_code));
        coverage.finish();
        check(d.tok_out_id==f("best",0),"argmax ID");
        const auto token=d.tok_out_id;
        for (int i=0;!measuring && i<13;++i) {
            tick();
            check(d.tok_out_valid && d.tok_out_id==token && d.st_cache_len==prev && !d.st_done,
                  "token changed under backpressure");
        }
        // dma_done comes from registers, one edge after the last response.
        check(dmas==1 && args==1 && (!logits || dma_edge==final_reply+1) && ddr.idle(),
              "DMA or argmax completion");
        check(norms==61 && copies==30 && next_mm==expected.size() && layers==30 &&
              attns==30 && frees==30 && emb_pulses==1 && contexts==29*n+1,
              "full-run schedule totals");
        check(saw_reload_zero && (n<4 || saw_split_change),"missing layer 0 reload or final W mode switch");
        for (auto a:weights) check(read_pages[a]==1,"missing W request");
        const auto& table=f.tensors.at("ddr");
        uint64_t bytes = 640*n + (load ? 4096 : 0);
        for (size_t i=0;i<table.size();i+=4) {
            const auto kind=table[i+1];
            if (kind<=9 || (kind==11 && load)) bytes+=table[i+3];
            if (kind!=7) continue;
            const auto reads=unsigned(table[i]==0 && !kept_half ? 2 : 1);
            for (uint32_t a=table[i+2];a<table[i+2]+table[i+3];a+=4096)
                check(read_pages[a]==reads,"coefficient pages not read as scheduled");
            bytes+=(reads-1)*table[i+3];
        }
        check(trace.counters[8]==bytes,"read byte count disagrees with the model image and command");
        check(trace.counters[9]==(logits?49152:0),"logit byte count");
        if (logits) {
            for (int i=0;i<49152;i+=64) {
                const auto word=ddr.readback(logits_base+i);
                for (int b=0;b<64;++b) equal("lm_head.output",i+b,int8_t(word[b]));
            }
        }
        check(ddr.readback(logits_base-64)==logit_guard &&
              ddr.readback(logits_base+49152)==logit_guard,"logits guard");
        d.tok_out_ready=1;
        tick();
        check(d.st_done && d.cmd_ready && !d.st_busy && d.st_cache_len==prev+n,"done/cache on token edge");
        tick();
        check(!d.st_done,"repeated st_done pulse");
        verify_perf();
        if (stage6) {
            check(cmd_count==1 && in_count==n && out_count==1 && done_count==1 && emb_ids==n,
                  "token or command handshake counts");
            verify_bus(f,load,logits,model_addr);
            for (size_t i=0;i<untouched.size();++i)
                check(untouched[i]==ddr.readback(logits_base+64*i),"disabled logits changed DDR");
            inspect_cache(f,d.st_cache_len);
            check(kv_first && kv_first<=kv_last,"missing physical KV write timing");
            std::cout<<"token inputs="<<in_count<<" token outputs="<<out_count<<" done="<<done_count
                     <<" KV write edges="<<kv_first<<".."<<kv_last<<std::endl;
            bus_stalls=false;
            data=nullptr;
        }
        check(trace.counters[21]==trace.counters[14]+1,"output wait accounting");
        std::cout<<"PASS 5F-04/05/07 T="<<n<<" L_prev="<<prev<<" load="<<load<<" logits="<<logits
                 <<" norm="<<norms<<" copy="<<copies<<" mm="<<next_mm<<" token="<<token
                 <<" busy="<<trace.counters[0]<<" rd="<<trace.counters[8]<<" wr="<<trace.counters[9]
                 <<" w_full="<<split_full<<" w_slots_peak="<<peak
                 <<" wait_w="<<w_stalls<<" context_block="<<context_stalls;
        if (stall) check(delayed_coefficients.size()==2,"coefficient half arrival skew not covered");
        if (split_full) {
            std::cout<<" w_full_by_op";
            for (size_t op=0;op<full_by_op.size();++op)
                if (full_by_op[op]) std::cout<<' '<<op<<'='<<full_by_op[op];
        }
        report_gaps();
        std::cout<<std::endl;
        if (baseline) {
            const auto down=last_w.size()-2;
            check(expected[down].op==DOWN && expected[down].layer==29 &&
                  expected.back().op==HEAD && last_w[down] && first_w.back()>last_w[down],
                  "missing final down or LM head W endpoint");
            const auto gap=first_w.back()-last_w[down]-1;
            std::cout<<"5F-08 down29-HEAD="<<gap<<" wait_first_W="<<head_wait<<std::endl;
            check(!head_wait && gap<=1280,"final down to LM head budget");
            std::cout<<"5F-08 real DMA baseline w_full="<<split_full<<" expected=0"<<std::endl;
            baseline_met=split_full==0;
        }
        return token;
    }

    int measure(const char* label, const Fixture& f, unsigned profile, bool load,
                bool logits, int feedback=-1) {
        const auto timing=s2[profile];
        ddr.set_read_timing(timing);
        measuring=true;
        read_audit.emplace(timing.latency);
        std::cout<<"6D "<<label<<" rate="<<timing.percent<<" latency="<<timing.latency<<std::endl;
        const auto token=complete(f,load,logits,false,false,base,false,feedback);
        const auto count=f.tensors.at("ids").size();
        const uint64_t expected=136028800+640*(count-1)+(load ? 61440 : 0);
        check(trace.counters[8]==expected && trace.counters[14]==0,"6D byte or output wait target");
        read_audit->report();
        std::cout<<"6D counters";
        for (unsigned i=0;i<trace.counters.size();++i)
            if (i<=21 || trace.counters[i]) std::cout<<' '<<i<<'='<<trace.counters[i];
        std::cout<<std::endl;
        read_audit.reset();
        measuring=false;
        return token;
    }

    void copy_table(bool corrupt=false) {
        for (unsigned i=0;i<4096;i+=64) {
            auto word=ddr.readback(base+i);
            if (corrupt && i==4032) word.back()=1;
            ddr.initialize(relocated_table+i,word);
        }
    }

    static const char* stop_reason(int commands, int limit, int id, int eos, int length) {
        if (id==eos) return "EOS";
        if (length==512) return "context";
        if (commands==limit) return "limit";
        return nullptr;
    }

    int generate(int argc, char** paths, int eos, int limit, const char* expected_stop, bool logits=false) {
        int id=-1, previous=0;
        for (int i=0;i<argc;++i) {
            Fixture f(paths[i]);
            check(f("previous",0)==previous && (i==0 || f.tensors.at("ids").size()==1),
                  "decode geometry disagrees with completed command");
            id=complete(f,i==0,logits && i+1==argc,false,false,base,false,id);
            previous=d.st_cache_len;
            const char* stop=stop_reason(i+1,limit,id,eos,previous);
            check(bool(stop)==(i+1==argc),"generation continued after stop or ended early");
            if (stop) {
                check(std::string_view(stop)==expected_stop,"wrong generation stop reason");
                std::cout<<"generation commands="<<i+1<<" eos="<<eos<<" limit="<<limit
                         <<" stop="<<stop<<" cache="<<previous<<" last_id="<<id<<std::endl;
            }
        }
        return id;
    }

    void check_error(int code, int layer, int op, uint32_t addr, int cache, bool model) {
        check(d.st_err && !d.st_busy && !d.cmd_ready && !d.tok_in_ready &&
              d.st_err_code==code && d.st_err_layer==layer && d.st_err_op==op &&
              d.st_err_addr==addr && d.st_cache_len==cache && d.model_loaded==model &&
              !d.st_done && !d.tok_out_valid && ddr.idle(),
              "error state: code="+std::to_string(d.st_err_code)+" layer="+std::to_string(d.st_err_layer)+
              " op="+std::to_string(d.st_err_op)+" addr="+std::to_string(d.st_err_addr)+
              " cache="+std::to_string(d.st_cache_len)+" model="+std::to_string(d.model_loaded));
        bus.check_drained();
    }

    void clear_error() {
        d.err_clr=1;
        tick();
        d.err_clr=0;
        check(d.cmd_ready && !d.st_err && !d.st_busy && !d.st_err_code && !d.st_err_layer &&
              !d.st_err_op && !d.st_err_addr, "err_clr did not restore idle");
        fault=false;
        stage_fault=Fault::none;
        data=nullptr;
    }

    void reject(int count, int previous, bool load, bool logits, uint32_t desc, uint32_t log,
                int code, const Fixture* cache=nullptr) {
        const int length=d.st_cache_len;
        const bool model=d.model_loaded;
        const unsigned halves=d.half_ok, labels=d.half_layer;
        fault=true;
        data=nullptr;
        start(load,logits,count,previous,desc,log);
        const auto edge=clock.edge-1;
        for (int i=0;i<3;++i) {
            check_error(code,31,0,0,length,model);
            tick();
        }
        check(cmd_count==1 && in_count==0 && bus.reads.empty() && bus.write_addresses.empty() &&
              d.half_ok==halves && d.half_layer==labels,"rejected command changed live state");
        if (cache) inspect_cache(*cache,length);
        trace={};
        verify_perf();
        std::cout<<"reject edge="<<edge<<" code="<<code<<" layer=31 op=0 addr=0 cache="<<length
                 <<" model="<<model<<" rd=0 wr=0"<<std::endl;
        clear_error();
    }

    void finish_fault(int code, int layer, int op, int cache, bool model, bool clear_early=false) {
        until([&]{return detected_edge!=0;},6000000,"fault injection timeout");
        if (clear_early) {
            until([&]{return d.command_state==7;},3,"drain did not start");
            check(d.command_state==7 && !ddr.idle(),"early clear needs live DMA");
            d.err_clr=1;
            tick();
            d.err_clr=0;
            check(d.command_state==7 && !d.cmd_ready && !d.st_err,"early err_clr accepted");
        }
        until([&]{return d.st_err;},6000,"fault drain timed out");
        const auto error_edge=clock.edge;
        check(!d.half_ok,"coefficient halves valid after kill");
        check(bus.reads.size()==reads_at_fault+expect_late_read &&
              bus.write_addresses.size()==writes_at_fault+expect_late_write,"selected request lost at fault");
        check_error(code,layer,op,err_addr,cache,model);
        if (code!=4) tick();
        check_error(code,layer,op,err_addr,cache,model);
        std::cout<<"error edge="<<error_edge<<" code="<<code<<" layer="<<layer<<" op="<<op
                 <<" addr="<<err_addr<<" cache="<<cache<<" model="<<model
                 <<" reads_after_kill="<<expect_late_read<<" writes_after_kill="<<expect_late_write
                 <<" write_responses="<<bus.replies<<std::endl;
    }

    void reject_commands(const Fixture& prefill, const Fixture& retry) {
        complete(prefill,true,false,false);
        reject(0,0,false,false,base,logits_base,1,&prefill);
        reject(1,4,false,false,base,logits_base,1,&prefill);
        reject(510,3,false,false,base,logits_base,1,&prefill);
        reject(1,3,true,false,base,logits_base,1,&prefill);
        reject(1,0,true,false,base+1,logits_base,2,&prefill);
        reject(1,3,false,true,base,0x7fffffc0,2,&prefill);
        reject(0,0,true,false,base+1,logits_base,1,&prefill);
        check(d.half_ok&1,"rejected command lost layer-zero coefficients");
        complete(retry,false,false,false);
    }

    void reload_faults(const Fixture& one) {
        complete(one,true,false,false);
        copy_table(true);
        for (bool global : {false,true}) {
            fault=true;
            data=&one;
            stage_fault=global ? Fault::global : Fault::none;
            start(true,false,1,0,global ? base : relocated_table);
            finish_fault(global?5:3,31,global?2:1,0,false);
            std::vector<Burst> expected;
            split_bursts(expected,global ? base : relocated_table,4096);
            if (global) {
                const auto addr=block_address(11);
                check(err_addr==addr && bus.reads.size()>expected.size(),"global fault address");
                split_bursts(expected,addr,4096u*(bus.reads.size()-expected.size()));
            }
            check(bus.reads==expected && bus.write_addresses.empty() && !in_count,"setup fault traffic");
            clear_error();
            reject(1,0,false,false,base,logits_base,1);
            complete(one,true,false,false);
        }
    }

    void invalid_token(const Fixture& prefill, const Fixture& retry) {
        complete(prefill,true,false,false);
        fault=true;
        data=&prefill;
        start(false,false,3,2,base);
        input_token(5);
        until([&]{return emb_ids==1;},12000,"first valid ID did not reach DMA");
        input_token(49152);
        d.tok_in_id=6;
        d.tok_in_valid=1;
        until([&]{return d.st_err;},6000,"out-of-vocabulary fault timeout");
        d.tok_in_valid=0;
        finish_fault(4,31,3,2,true);
        check(in_count==2 && emb_ids==1,"invalid or unaccepted token reached the embedding DMA");
        std::vector<Burst> valid_record;
        split_bursts(valid_record,block_address(10)+640*5,640);
        for (const auto& burst:bus.reads) {
            const auto embed=block_address(10);
            if (burst.addr>=embed && burst.addr<=embed+640*49152)
                check(std::find(valid_record.begin(),valid_record.end(),burst)!=valid_record.end(),
                      "unexpected embedding read after invalid token");
        }
        inspect_cache(prefill,2);
        clear_error();
        complete(retry,false,false,false);
    }

    void live_fault(const Fixture& prefill, const Fixture& append, const Fixture& retry, Fault kind) {
        complete(prefill,true,false,false);
        stage_fault=kind;
        fault=true;
        const bool logits=kind!=Fault::read;
        prepare(append,false,logits,30,false);
        if (kind==Fault::reset) {
            until([&]{return d.command_state==5 && bus.write_addresses.size()==2 && d.mem_wr_valid;},
                  6000000,"reset setup timeout");
            check(!ddr.idle() && bus.replies==0,"reset needs outstanding write transactions");
            std::cout<<"reset edge="<<clock.edge<<" writes_pending="<<bus.write_addresses.size()
                     <<" complete_data="<<bus.write_lengths.size()<<std::endl;
            d.rst_n=0;
            tick();
            d.rst_n=1;
            data=nullptr;
            bus={};
            trace={};
            stage_fault=Fault::none;
            gates={};
            tick();
            check(d.cmd_ready && !d.st_busy && !d.st_err && !d.st_cache_len && !d.model_loaded &&
                  !d.st_done && !d.tok_out_valid && !d.half_ok && ddr.idle(),"reset state");
            verify_perf();
            reject(1,0,false,false,base,logits_base,1);
            fault=false;
            complete(retry,true,false,false);
            return;
        }
        if (kind==Fault::read) {
            until([&]{return detected_edge!=0;},6000000,"read injection timeout");
            finish_fault(5,1,err_op,3,true,true);
        } else {
            finish_fault(6,31,HEAD,3,true);
            std::vector<Burst> expected;
            split_bursts(expected,logits_base,192);
            check(bus.write_addresses==expected && bus.replies==2,"second committed write did not finish");
            for (unsigned i=0;i<192;i+=64) {
                const auto word=ddr.readback(logits_base+i);
                for (unsigned j=0;j<64;++j) equal("lm_head.output",i+j,int8_t(word[j]));
            }
        }
        inspect_cache(prefill,3);
        clear_error();
        complete(retry,false,logits,false);
    }

    Events layer_trace(const Fixture& f, bool corrupt) {
        Events events;
        damaged=corrupt;
        d.check_guards=corrupt;
        control=&events;
        layer_zero(f,true,"");
        check(!corrupt || d.guard_seen==127,"missing corrupted coefficient coverage");
        control=nullptr;
        return events;
    }

    void layer_zero(const Fixture& f, bool stall, const std::string& path) {
        stall_reads=stall;
        segment_readback=true;
        const bool seeded=f("previous",0)!=0;
        if (seeded) seed_prefix(f,path);
        prepare(f,true,false,1,seeded);
        if (seeded && n==4) {
            until([&]{return next_mm==5;},200000,"first PV accept");
            d.block_context=1;
            for (int i=0;i<310;++i) tick();
            d.block_context=0;
        }
        until([&]{return layers==1 || d.st_err;},350000,"layer zero timeout");
        check(!d.st_err && copies==1 && norms==2 && next_mm==expected.size() &&
              frees==1 && attns==1 && contexts==n,"one-layer schedule totals");
        check(!seeded || n!=4 || (overlap && context_stalls>0),"no PV/QK overlap under context backpressure");
        // The next layer already runs with its own, undamaged coefficients.
        control=nullptr;
        d.check_guards=0;
        while (!readbacks.empty()) tick();
        std::cout<<"PASS layer-0 T="<<n<<" L_prev="<<prev<<" mm="<<next_mm
                 <<" contexts="<<contexts<<" overlap="<<overlap<<" blocked="<<context_stalls;
        report_gaps();
        std::cout<<std::endl;
    }

    void blocked_decode(const Fixture& f) {
        stall_reads=false;
        prepare(f,false,false,1,false);
        block_after_pv=true;
        until([&]{return layers==1;},350000,"blocked decode did not resume");
        check(context_stalls>0 && peak==16 && split_full>0 && next_mm==expected.size(),
              "controlled context stall did not fill and backpressure W");
        while (!readbacks.empty()) tick();
        std::cout<<"PASS 5F-08 real DMA T=1 L_prev="<<prev<<" blocked="<<context_stalls
                 <<" w_full="<<split_full<<" w_slots_peak="<<peak
                 <<" V-O gap="<<first_w[5]-last_w[2]-1<<std::endl;
        check(baseline_met,"baseline real DMA has W-full cycles");
    }

    void measure(const Fixture& f,const std::string& path) {
        const bool seeded=f("previous",0)!=0;
        if (seeded) seed_prefix(f,path);
        timing=true;
        prepare(f,true,false,2,seeded);
        until([&]{return first_w[23]!=0;},100000,"W-ready timing segment timeout");
        check(qk_steps==unsigned(64*((prev+64)/64)) && pv_steps==unsigned(prev+1),
              "unexpected QK/PV operand counts");
        check(w_stalls==0,"source-ready segment stalled on W");
        uint64_t gaps=0;
        const auto gap=[&](unsigned left,unsigned right) {
            check(first_w[right] && last_w[left],"missing W gap endpoint");
            const auto cycles=first_w[right]-last_w[left]-1;
            gaps+=cycles;
            return cycles;
        };
        const auto attn=gap(2,5), norm_ffn=gap(5,6), prod=gap(21,22), norm_attn=gap(22,23);
        unsigned adjacent=0;
        for (unsigned i=1;i<22;++i) {
            if (i==3 || i==4 || i==5 || i==6) continue;
            check(gap(i-1,i)==1,"adjacent Linear has extra bubbles");
            ++adjacent;
        }
        for (unsigned i=0;i<23;++i) {
            if (!first_w[i]) continue;
            check(last_w[i]-first_w[i]+1==w_steps[i] &&
                  w_steps[i]==unsigned(expected[i].k*expected[i].span),"W-ready Linear has bubbles");
        }
        std::cout<<"5F-08 W-ready L="<<prev+1<<" V-O="<<attn<<" O-gate="<<norm_ffn
                 <<" up-down="<<prod<<" down-Q="<<norm_attn<<" adjacent="<<adjacent
                 <<" sum="<<gaps<<" QK-steps="<<qk_steps<<" PV-steps="<<pv_steps
                 <<" intervals="<<qk_start-last_w[2]-1<<','<<qk_last-qk_start+1
                 <<','<<pv_start-qk_last-1<<','<<pv_last-pv_start+1
                 <<','<<first_w[5]-pv_last-1<<std::endl;
        check(adjacent==17 && attn<=1728 && norm_ffn<=1280 && prod<=576 && norm_attn<=1280 &&
              gaps<=4881,"internal decode scheduling budget");
    }

    void error(const Fixture& f, bool reset, bool load=false) {
        fault=true;
        prepare(f,load,false,30,false);
        if (reset) {
            until([&]{return d.command_state==4 && d.layer==0 && d.op==Q;},55000,"reset setup timeout");
            d.rst_n=0;
            tick();
            data=nullptr;
            read_requests.clear();
            d.rst_n=1;
            tick();
            check(d.cmd_ready && !d.st_cache_len && !d.st_done && !d.tok_out_valid && ddr.idle(),
                  "reset did not clear active command");
        } else {
            inject=true;
            until([&]{return d.st_err;},55000,"DDR error did not drain");
            check(saw_kill && d.st_err_code==5 && d.st_err_addr==err_addr &&
                  d.st_err_layer==err_layer && d.st_err_op==err_op && d.st_cache_len==prev &&
                  !d.st_done && !d.tok_out_valid && ddr.idle(),"DDR error context or retirement");
            verify_perf();
            d.err_clr=1;
            tick();
            d.err_clr=0;
        }
        fault=false;
        std::cout<<"PASS 5F-06/07 "<<(reset?"reset":"DDR read fault")<<" err_layer="<<err_layer
                 <<" err_op="<<err_op<<" err_addr="<<err_addr<<std::endl;
    }
};
}

int main(int argc,char** argv) {
    try {
        check(argc>=3,"core_run image mode [fixtures]");
        if (std::string_view(argv[2])=="6D-01") {
            calibrate_ddr(argv[1]);
            std::cout<<"PASS scheduled core campaign"<<std::endl;
            return 0;
        }
        check(argc>=4,"core_run image mode fixture [append/recovery fixture]");
        const std::string_view mode=argv[2];
        if (mode.substr(0,2)=="6D") {
            Test test(argv[1],true);
            if (mode=="6D-03") {
                check(argc==5,"expected prefix and decode fixtures");
                const int feedback=test.complete(Fixture(argv[3]),true,false,false);
                const Fixture decode(argv[4]);
                for (unsigned profile=0;profile<4;++profile)
                    test.measure("decode",decode,profile,false,false,feedback);
            } else if (mode=="6D-04") {
                const Fixture one(argv[3]);
                const int warmup=test.complete(one,true,false,false);
                check(test.measure("reuse",one,1,false,false)==warmup &&
                      test.measure("logits",one,1,false,true)==warmup &&
                      test.measure("reload",one,1,true,false)==warmup,"6D option changed token ID");
            } else if (mode=="6D-05") {
                check(argc==5,"expected one-token warmup and prefill512 fixtures");
                test.complete(Fixture(argv[3]),true,false,false);
                test.measure("prefill512",Fixture(argv[4]),1,false,false);
            } else throw std::runtime_error("unknown 6D cohort");
            std::cout<<"PASS scheduled core campaign"<<std::endl;
            return 0;
        }
        if (mode.substr(0,2)=="6A" || mode.substr(0,2)=="6B" || mode.substr(0,2)=="6C") {
            Test test(argv[1],true);
            if (mode=="6A-01") {
                Fixture one(argv[3]);
                test.copy_table();
                const int first=test.complete(one,true,false,false);
                check(test.complete(one,false,true,false)==first &&
                      test.complete(one,true,true,false,false,relocated_table)==first,"reload changed token");
            } else if (mode=="6A-03") {
                check(argc==6,"expected three split-prefill fixtures");
                const int token=test.complete(Fixture(argv[3]),true,true,false);
                test.complete(Fixture(argv[4]),false,false,false);
                check(test.complete(Fixture(argv[5]),false,true,false,false,base,true)==token,
                      "split prefill changed token");
            } else if (mode=="6B-01") {
                check(argc==6,"expected prefill and two decode fixtures");
                test.generate(3,argv+3,0,3,"limit");
            } else if (mode=="6B-02") {
                check(argc==5,"expected prefill and EOS decode fixtures");
                test.generate(2,argv+3,824,4,"EOS");
            } else if (mode=="6B-03") {
                check(argc==6,"expected maximum-context fixtures");
                const int token=test.generate(2,argv+3,0,3,"context",true);
                Fixture full(argv[5]);
                check(full("ids",511)==Fixture(argv[4])("ids",0),"prefill input lacks feedback token");
                check(test.complete(full,false,true,false)==token,"split maximum context changed token");
            } else if (mode=="6C-01") {
                check(argc==5,"expected rejected-command prefill and retry fixtures");
                test.reject_commands(Fixture(argv[3]),Fixture(argv[4]));
            } else if (mode=="6C-02") {
                test.reload_faults(Fixture(argv[3]));
            } else if (mode=="6C-03") {
                check(argc==5,"expected invalid-token prefill and retry fixtures");
                test.invalid_token(Fixture(argv[3]),Fixture(argv[4]));
            } else if (mode=="6C-04" || mode=="6C-05" || mode=="6C-06") {
                check(argc==6,"expected live-fault prefill, decode and retry fixtures");
                test.live_fault(Fixture(argv[3]),Fixture(argv[4]),Fixture(argv[5]),
                                mode=="6C-04" ? Test::Fault::read :
                                mode=="6C-05" ? Test::Fault::write : Test::Fault::reset);
            } else throw std::runtime_error("unknown Stage 6 cohort");
            std::cout<<"PASS scheduled core campaign"<<std::endl;
            return 0;
        }
        Fixture fixture(argv[3]);
        if (mode=="guards") {
            check(argc==5,"missing damaged image");
            const auto clean=Test(argv[1]).layer_trace(fixture,false);
            const auto damaged=Test(argv[4]).layer_trace(fixture,true);
            check(clean==damaged,"damaged data changed schedule or DDR transactions");
            std::cout<<"PASS 5E-11 identical control and DDR trace, cycles="<<clean.size()<<std::endl;
            std::cout<<"PASS scheduled core campaign"<<std::endl;
            return 0;
        }
        if (mode=="wrong-q" || mode=="wrong-k") {
            auto key=std::string("model.layers.0.self_attn.")+(mode=="wrong-q" ? "q" : "k")+"_proj.output";
            fixture.tensors.at(key).at(0)=999;
            Test(argv[1]).layer_zero(fixture,true,argv[3]);
            throw std::runtime_error("wrong projection escaped checker");
        }
        if (mode=="missing" || mode=="duplicate" || mode=="overwrite") {
            Coverage coverage;
            coverage.begin(0,1,1);
            if (mode=="missing") coverage.finish();
            if (mode=="overwrite") coverage.mark("ram.k.0",0);
            coverage.mark("ram.k.0",192);
            coverage.mark("ram.k.0",192);
            throw std::runtime_error("invalid coverage escaped checker");
        }
        Test test(argv[1]);
        if (mode=="layer" || mode=="segment") test.layer_zero(fixture,mode=="layer",argv[3]);
        else if (mode=="timing") test.measure(fixture,argv[3]);
        else if (mode=="logits" || mode=="off") test.complete(fixture,true,mode=="logits",mode=="logits");
        else if (mode=="append") {
            check(argc==5,"missing append fixture");
            Fixture next(argv[4]);
            test.complete(fixture,true,true,true);
            test.complete(next,false,true,true);
            test.complete(next,false,false,false,true);
            test.blocked_decode(next);
        } else if (mode=="short") {
            check(argc==6,"missing fault/retry fixture");
            test.error(fixture,true,true);
            test.complete(fixture,true,true,true);
            test.complete(fixture,false,false,false);
            Fixture decode(argv[4]), retry(argv[5]);
            test.error(decode,false);
            test.complete(retry,false,false,false);
        } else throw std::runtime_error("unknown core run mode");
        std::cout<<"PASS scheduled core campaign"<<std::endl;
        return 0;
    } catch (const std::exception& error) {
        std::cerr<<"FAIL "<<error.what()<<std::endl;
        return 1;
    }
}

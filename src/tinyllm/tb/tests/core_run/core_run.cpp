#include "Vcore_run_tb.h"
#include "coverage.hpp"
#include "../../sim/ddr.hpp"
#include "../scheduler/schedule.hpp"

#include <iostream>
#include <set>
#include <string_view>

namespace {
constexpr uint32_t base = 65536, logits_base = 0x10000fc0;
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
    unsigned previous_kv_addr=0;
    bool previous_kv_read=false, saw_kill=false, seen_res=false, seen_sum=false;
    bool previous_split=true, saw_reload_zero=false;
    std::array<int64_t,512> totals{};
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
        for (int bank=0;bank<3;++bank) if ((d.kv_wr_valid>>bank)&1) {
            const int addr=get(d.kv_wr_addr,15*bank,15);
            const bool value=addr&512;
            const auto key=std::string(value ? "v." : "k.")+std::to_string(addr>>10);
            for (int byte=0;byte<64;++byte) if (get(d.kv_wr_mask,64*bank+byte,1)) {
                const int pos=value ? addr&511 : (addr&448)+byte;
                const int dim=value ? byte : addr&63;
                check(pos>=prev && pos<prev+n,"physical KV write outside append");
                observe(key,pos*192+bank*64+dim,int8_t(get(d.kv_wr_data,512*bank+8*byte,8)),"ram.");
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
        check(previous_kv_read,"KV read response without request");
        const int a=previous_kv_addr, layer=a>>10;
        const bool value=a&512;
        const auto name=std::string(value?"v.":"k.")+std::to_string(layer);
        for (int group=0; group<3; ++group) for (int byte=0; byte<64; ++byte) {
            const int token=value ? a&511 : (a&448)+byte;
            if (token>=n+prev) continue;
            const int dim=value ? byte : a&63;
            equal(name,token*192+group*64+dim,int8_t(get(d.kv_data,512*group+8*byte,8)));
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

    void check_halves(unsigned layer) const {
        check((d.half_ok&(1u<<(layer%2))) && get(d.half_layer,5*(layer%2),5)==layer,
              "wrong coefficient half on acceptance");
    }

    void schedule_events() {
        if (d.emb_fire) ++emb_pulses;
        if (d.emb_done) {
            for (int t=0;t<n;++t) equal("sum.model.embed_tokens.output",t,totals[t]);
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
        if (d.res_done) { check(!seen_res,"duplicate residual completion"); seen_res=true; }
        if (d.sum_done) { check(!seen_sum,"duplicate square completion"); seen_sum=true; }
        if (d.attn_end || d.layer_end) {
            check(seen_res && seen_sum && d.layer==layers,"completion edge before both events");
            seen_res=seen_sum=false;
            if (d.attn_end) ++attns;
            if (d.layer_end) {
                ++layers;
                last_context=-1;
            }
        }
        if (seen_res && seen_sum) throw std::runtime_error("missing same-edge O/down completion");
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
        ddr.drive(d,gates);
        if (inject && d.mem_rd_valid && d.layer<30 && d.command_state==4 &&
            (d.mm_offer || d.norm_offer || d.norm_done)) d.mem_rd_err=2;
        clock.settle();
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
            if (d.kill) {
                check(fault && !saw_kill && !read_requests.empty(),"unexpected kill");
                saw_kill=true;
                inject=false;
                // The fault is scheduled during the first attention norm, before Q.
                check(d.command_state==4 && !next_mm && !layers,"unexpected injection phase");
                err_layer=0;
                err_op=N_ATTN;
                err_addr=read_requests.front();
                check(!d.layer_end && !d.attn_end && !d.arg_done && !d.tok_out_valid,
                      "commit on kill");
            }
            record_bus();
            if (!fault) {
                if (d.square_valid) for (int lane=0;lane<9;++lane) if ((d.square_mask>>lane)&1) {
                    const auto t=get(d.square_t,9*lane,9);
                    if (d.square_replace) totals[t]=0;
                    totals[t]+=get(d.square_data,32*lane,32);
                }
                if (d.sum_done) {
                    const auto key=prefix(d.layer)+(out_phase==O ? "residual_after_attention" : "residual_after_ffn");
                    for (int t=(d.layer==29?n-1:0);t<n;++t) equal("sum."+key,t,totals[t]);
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
                previous_kv_addr=d.kv_addr;
                previous_kv_read=d.kv_read;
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
            read_activation(layers-1,false);
        }
        if (segment_readback && context_written) read_activation(0,true);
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
            if (!context) equal("sum."+name,t,d.read_total);
        }
        d.read_activation=0;
        clock.settle();
    }

    void verify_perf() {
        uint64_t sum=0;
        for (int idx=0;idx<512;++idx) {
            d.perf_req=1;
            d.perf_index=idx;
            tick();
            check(d.perf_valid && !d.perf_overflow,"counter response timing or overflow");
            check(d.perf_data==trace.counters[idx],"perf mismatch at index "+std::to_string(idx));
            if (idx>=15) sum+=d.perf_data;
        }
        d.perf_req=0;
        check(sum==trace.counters[0],"phase partition");
    }

    void seed_prefix(const Fixture& fixture,const std::string& path) {
        d.seed_previous=fixture("previous",0);
        d.seed_directory=path+"-kv";
        d.seed_valid=1;
        tick();
        d.seed_valid=0;
    }

    void prepare(const Fixture& f, bool load, bool logits, int layer_limit, bool seeded) {
        data=&f;
        n=f.tensors.at("ids").size();
        prev=f("previous",0);
        coverage.begin(0,n,prev);
        head_wait=false;
        norms=copies=layers=attns=frees=contexts=out_phase=norm_kind=emb_pulses=dmas=args=peak=0;
        last_context=-1;
        trace={};
        saw_kill=saw_reload_zero=saw_split_change=overlap=previous_kv_read=seen_res=seen_sum=false;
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
        d.cmd_load_desc=load;
        d.cmd_logits_en=logits;
        d.cmd_logits_addr=logits_base;
        d.cmd_model_addr=base;
        d.cmd_l_prev=seeded?0:prev;
        d.cmd_t=n;
        d.tok_out_ready=0;
        d.preload_w=timing;
        check(d.cmd_ready,"command port not idle");
        d.cmd_valid=1;
        tick();
        d.cmd_valid=0;
        for (auto id : f.tensors.at("ids")) {
            until([&]{return d.tok_in_ready;},12000,"token input timeout");
            d.tok_in_id=id;
            d.tok_in_valid=1;
            tick();
            d.tok_in_valid=0;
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
    explicit Test(const char* image) : ddr(image,base) {
        d.rst_n=0;
        tick();
        d.rst_n=1;
        tick();
    }

    void complete(const Fixture& f, bool load, bool logits, bool stall, bool baseline=false) {
        stall_reads=stall;
        prepare(f,load,logits,30,false);
        if (logits) {
            until([&]{return trace.counters[9]==49152;},6000000,"last logit beat timeout");
            final_reply_wait=47;
            for (int i=0;i<46;++i) {
                check(!d.tok_out_valid && !d.dma_done,"completion before final write response");
                tick();
            }
            check(last_response_held,"last write response gate not exercised");
        }
        until([&]{return d.tok_out_valid || d.st_err;},6000000,"token output timeout");
        check(!d.st_err && d.tok_out_valid && d.st_busy && d.st_cache_len==prev,
              "token output state incorrect, error "+std::to_string(d.st_err_code));
        coverage.finish();
        check(d.tok_out_id==f("best",0),"argmax ID");
        const auto token=d.tok_out_id;
        for (int i=0;i<13;++i) {
            tick();
            check(d.tok_out_valid && d.tok_out_id==token && d.st_cache_len==prev && !d.st_done,
                  "token changed under backpressure");
        }
        check(dmas==1 && args==1 && (!logits || dma_edge==final_reply) && ddr.idle(),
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
        check(ddr.readback(logits_base-64)==Ddr::Word{} &&
              ddr.readback(logits_base+49152)==Ddr::Word{},"logits guard");
        d.tok_out_ready=1;
        tick();
        check(d.st_done && d.cmd_ready && !d.st_busy && d.st_cache_len==prev+n,"done/cache on token edge");
        tick();
        check(!d.st_done,"repeated st_done pulse");
        verify_perf();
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
        check(argc>=4,"core_run image mode fixture [append/recovery fixture]");
        const std::string_view mode=argv[2];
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

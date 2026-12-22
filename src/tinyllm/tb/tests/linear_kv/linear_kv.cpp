#include "Vlinear_kv_tb.h"
#include "../../sim/ddr.hpp"

#include <array>
#include <iostream>
#include <map>
#include <string_view>
#include <type_traits>

namespace {
constexpr unsigned base = 65536;
constexpr int q = 5, k = 6, v = 7, qk = 8, pv = 9;

struct Fixture {
    std::array<int32_t,5760> a{};
    std::array<std::vector<int32_t>,3> acc, code;
    std::vector<int32_t> qk_mul, qk_shift, pv_mul, pv_shift;
    explicit Fixture(const char* path) {
        std::ifstream stream(path,std::ios::binary);
        check(bool(stream),"open golden vectors");
        auto load = [&](int n) {
            std::vector<int32_t> data(n);
            check(bool(stream.read(reinterpret_cast<char*>(data.data()),n*4)),"short golden vectors");
            return data;
        };
        const auto activation = load(5760);
        std::copy(activation.begin(),activation.end(),a.begin());
        for (int i = 0; i < 3; ++i) {
            acc[i] = load(i == 0 ? 5760 : 1920);
            code[i] = load(i == 0 ? 5760 : 1920);
        }
        qk_mul = load(9);
        qk_shift = load(9);
        pv_mul = load(576);
        pv_shift = load(576);
    }
    int sum(int op,int t,int ch) const { return acc[op-q].at(t*(op == q ? 576 : 192)+ch); }
    int value(int op,int t,int ch) const { return code[op-q].at(t*(op == q ? 576 : 192)+ch); }
};

template<class Bus> void put(Bus& bus, unsigned offset, unsigned width, uint32_t value) {
    for (unsigned i=0; i<width; ++i) {
        const auto bit = uint32_t{1}<<((offset+i)%32);
        auto& limb = bus[(offset+i)/32];
        if ((value >> i) & 1) limb |= bit;
        else limb &= ~bit;
    }
}
template<class Bus> uint32_t get(const Bus& bus, unsigned offset, unsigned width) {
    uint32_t value = 0;
    for (unsigned i=0; i<width; ++i) {
        const unsigned bit = offset+i;
        if constexpr (std::is_integral_v<Bus>) value |= uint32_t((bus>>bit)&1) << i;
        else value |= ((bus[bit/32]>>(bit%32)) & 1u) << i;
    }
    return value;
}

int token(unsigned tag) { return (tag>>8)&511; }
int opcode(unsigned tag) { return (tag>>18)&15; }
int lane_token(unsigned tag, int lane) { return token(tag) + ((tag>>17)&1 ? lane%3 : lane); }
int channel(unsigned tag, int col, int lane) {
    const int index = tag & 255;
    return (int((tag>>17)&1) ? index*3 + lane/3 : index)*64 + col;
}
int key_data(int t, int h, int d) { return (t*31 + h*37 + d*13) % 256 - 128; }
int value_data(int t, int h, int d) { return (t*17 + h*41 + d*29) % 256 - 128; }
int query_data(int h, int d) { return (h*19+d*23) % 256 - 128; }
int exponential(int t, int h) { return t == 0 ? 255 : 192 - (t*13+h*7)%193; }

uint64_t nearest(uint64_t n, uint64_t d) {
    auto result = n/d, rem = n%d;
    return result + (rem*2 > d || (rem*2 == d && result%2));
}

int64_t rshift(int64_t n, int k) {
    const auto r = nearest(uint64_t(std::abs(n)),uint64_t{1} << k);
    return n < 0 ? -int64_t(r) : int64_t(r);
}

class Test {
public:
    Clock<Vlinear_kv_tb,2000> clock;
    Vlinear_kv_tb& dut = clock.dut;
    Ddr ddr;
    const Fixture& golden;
    std::array<unsigned,16> drains{}, sats{}, outputs{}, events{};
    std::map<uint32_t,int> requests;
    unsigned blocked = 0, v_bytes = 0, repeated = 0, write_kv_done = 0;
    unsigned pv_key = 0, pv_u_columns = 0, l = 1;
    unsigned kills = 0;
    unsigned total_tokens = 0;
    bool linear_check = false, attention_check = false, inject = false, stress = true, reply = true;
    std::array<int,9> reciprocal{}, power{};

    Test(const char* image, const Fixture& golden) : ddr(image,base), golden(golden) {
        dut.rst_n = 0;
        tick();
        dut.rst_n = 1;
        tick();
    }

    int pv_sum(int m, int col) const {
        int sum = 0;
        for (unsigned key = 0; key < l; ++key)
            sum += exponential(key,m)*value_data(key,m/3,col);
        return sum;
    }

    template<class Bus>
    void inspect_values(unsigned tag, int col, int mask, bool sum, const Bus& codes) {
        const int op = opcode(tag);
        check(!linear_check || (op >= q && op <= v), "unexpected projection tag");
        for (int m=0; m<9; ++m) {
            const int t = lane_token(tag,m), ch = channel(tag,col,m);
            if (linear_check)
                check(bool(mask & (1<<m)) == (t < int(total_tokens)), "tail mask mismatch");
            if (!(mask & (1<<m))) continue;
            int expected = 0;
            if (linear_check) expected = sum ? golden.sum(op,t,ch) : golden.value(op,t,ch);
            if (attention_check) {
                if (op == qk) {
                    const int key = 64*(tag&255)+col;
                    if (key < int(l))
                        for (int d=0; d<64; ++d) expected += query_data(m,d)*key_data(key,m/3,d);
                    if (!sum)
                        expected = int(std::clamp<int64_t>(rshift(int64_t(expected)*golden.qk_mul[m],
                                                                  golden.qk_shift[m]),-128,127));
                } else {
                    check(op == pv,"unexpected attention tag");
                    expected = pv_sum(m,col);
                    if (!sum) {
                        const int idx = 64*m+col;
                        const auto u = rshift(int64_t(expected)*reciprocal[m],power[m]);
                        expected = int(std::clamp<int64_t>(rshift(u*golden.pv_mul[idx],golden.pv_shift[idx]),-2048,2047));
                    }
                }
            }
            const int actual = sum ? int32_t(get(codes,32*m,32)) : int16_t(get(codes,16*m,16));
            check(actual == expected,"op " + std::to_string(op) + " col " + std::to_string(col) +
                  " lane " + std::to_string(m) + " sum " + std::to_string(sum) +
                  " actual " + std::to_string(actual) + " expected " + std::to_string(expected));
        }
    }

    void tick() {
        Ddr::Gates gates;
        gates.read_address = !stress || clock.edge%11 != 5;
        gates.read_reply = reply && (!stress || clock.edge%17 != 11);
        ddr.drive(dut,gates);
        if (inject && dut.mem_rd_valid) dut.mem_rd_err = 3;
        clock.settle();
        if (dut.rst_n) {
            if (dut.mem_rd_req_valid && dut.mem_rd_req_ready) ++requests[dut.mem_rd_req_addr];
            if (dut.kill) {
                ++kills;
                check(!dut.sat_valid && !dut.result_valid && !dut.out_valid && !dut.ram_wr_valid &&
                      !dut.collect_valid && !dut.array_event, "late activity at DDR kill");
                inject = false;
            }
            if (dut.drn_valid && !dut.drn_ready) ++blocked;
            ++events[dut.array_event];
            if (dut.w_take && dut.w_repeat) ++repeated;
            if ((linear_check || attention_check) && dut.drn_valid && dut.drn_ready) {
                inspect_values(dut.drn_tag,dut.drn_col,dut.drn_mask,true,dut.sums);
                ++drains[opcode(dut.drn_tag)];
            }
            if ((linear_check || attention_check) && dut.sat_valid) {
                inspect_values(dut.sat_tag,dut.sat_col,dut.sat_mask,false,dut.sat_data);
                ++sats[opcode(dut.sat_tag)];
            }
            if (attention_check && dut.pv_u_valid) {
                for (int m=0; m<9; ++m) {
                    const auto u = rshift(int64_t(pv_sum(m,dut.pv_u_col))*reciprocal[m],power[m]);
                    check(int32_t(dut.pv_u_data[m]) == u, "first PV rounding with real V");
                }
                ++pv_u_columns;
            }
            if (dut.result_valid) {
                ++outputs[opcode(dut.result_tag)];
                if (opcode(dut.result_tag) == v)
                    inspect_values(dut.result_tag,dut.result_col,dut.result_mask,false,dut.result_data);
            }
            if (linear_check && dut.collect_valid && dut.collect_ready && opcode(dut.collect_tag) == v) {
                for (int m=0; m<9; ++m) if (dut.collect_mask & (1<<m))
                    check(int8_t(get(dut.collect_data,8*m,8)) == golden.value(
                          v,lane_token(dut.collect_tag,m),channel(dut.collect_tag,dut.collect_dim,m)), "collect code");
            }
            if (linear_check && !dut.seed_kv) {
                for (int g=0; g<3; ++g) if (dut.ram_wr_valid & (1<<g)) {
                    const int addr = get(dut.ram_wr_addr,15*g,15);
                    if (addr < 512) continue;
                    check(addr < 512+int(total_tokens), "V address in layer zero");
                    int chunk = 0;
                    while (chunk < 64 && !get(dut.ram_wr_mask,64*g+chunk,1)) ++chunk;
                    check(chunk%16 == 0 && chunk < 64, "V write chunk alignment");
                    for (int c=0; c<64; ++c) {
                        check(get(dut.ram_wr_mask,64*g+c,1) == (c>=chunk && c<chunk+16), "V write byte mask");
                        if (c<chunk || c>=chunk+16) continue;
                        check(int8_t(get(dut.ram_wr_data,512*g+8*c,8)) == golden.value(v,addr-512,64*g+c),
                              "V write code");
                        ++v_bytes;
                    }
                }
            }
            write_kv_done += dut.kv_done;
            if (dut.exp_valid && dut.exp_ready) ++pv_key;
        }
        ddr.commit(dut);
        clock.rising();
    }

    template<class Predicate>
    void wait(Predicate pred, unsigned limit, const char* where) {
        for (unsigned i=0; !pred() && i<limit; ++i) tick();
        check(pred(),std::string(where)+" at edge "+std::to_string(clock.edge));
    }

    void init(unsigned t, bool load, bool ids) {
        check(dut.cmd_ready,"command ready");
        total_tokens = t;
        dut.cmd_model_addr = base;
        dut.cmd_load_desc = load;
        dut.cmd_t = t;
        dut.cmd_valid = 1;
        dut.branch_ready = 1;
        tick();
        dut.cmd_valid = 0;
        wait([&]{return dut.model_ok && dut.run_enable;},30000,"load model");
        if (ids) {
            for (unsigned n=0; n<t; ++n) {
                wait([&]{return dut.tok_in_ready;},30000,"input token ready");
                dut.tok_in_id = n;
                dut.tok_in_valid = 1;
                tick();
                dut.tok_in_valid = 0;
                wait([&]{return dut.record_ready;},30000,"embedding record");
                dut.record_slot = dut.record_ready & 1 ? 0 : 1;
                dut.record_read = 1;
                tick();
                dut.record_read = 0;
            }
        }
        dut.emb_done = 1;
        tick();
        dut.emb_done = 0;
        wait([&]{return dut.half0_ready;},35000,"layer coefficient half ready");
    }

    void copy() {
        wait([&]{return dut.copy_ready;},20000,"copy ready");
        dut.copy_valid = 1;
        tick();
        dut.copy_valid = 0;
    }

    void mm(int op, int count, int first, int width, int keys, bool split, int span) {
        dut.run_op = op;
        for (int w=0; w<3; ++w) dut.mm[w] = 0;
        int mask = op == qk || op == pv || !split ? 511 : ((1<<count)-1)*73;
        unsigned offset = 0;
        for (const auto [bits, value] : {std::pair{9,span},{5,0},{10,keys},{11,width},{10,count},
             {9,first},{9,mask},{1,int(split)},{5,0},{4,op}}) {
            put(dut.mm,offset,bits,value);
            offset += bits;
        }
        dut.mm_valid = 1;
        clock.settle();
        wait([&]{return dut.mm_ready;},40000,"mm descriptor ready");
        tick();
        dut.mm_valid = 0;
    }

    void activation(unsigned count, bool attention, int bias = 0) {
        dut.a_region = attention ? 2 : 1;
        for (unsigned t=0; t<count; t+=9)
            for (int channel=0; channel<(attention ? 64 : 576); ++channel) {
                dut.a_mask = attention ? 511 : (1<<std::min(9u,count-t))-1;
                for (int m=0; m<9; ++m) {
                    const unsigned token = attention ? 0 : t+m;
                    put(dut.a_t,9*m,9,token);
                    put(dut.a_k,11*m,11,attention ? 64*m+channel : channel);
                    put(dut.a_data,16*m,16,attention ? query_data(m,channel) :
                        token<count ? std::clamp(golden.a[token*576+channel]+bias,-2048,2047) : 0);
                }
                dut.a_write = 1;
                clock.settle();
                check(dut.a_ready, "activation write available");
                tick();
            }
        dut.a_write = 0;
    }

    unsigned perf(unsigned index) {
        dut.perf_index = index;
        dut.perf_req = 1;
        tick();
        dut.perf_req = 0;
        tick();
        check(dut.perf_valid,"perf response");
        return dut.perf_data;
    }

    unsigned running_perf(unsigned index) {
        dut.perf_index = index;
        clock.settle();
        return dut.observed_count;
    }

    void read_v(unsigned t, bool sentinel = false) {
        for (unsigned n=0; n<t; ++n) {
            dut.kv_read = 1;
            dut.kv_addr = 512+n;
            tick();
            dut.kv_read = 0;
            // The testbench aligns the banks to the last one, two cycles after bank 0.
            for (int i=1; i<dut.kv_latency+2; ++i) {
                check(!dut.kv_q_valid,"early V read response");
                tick();
            }
            check(dut.kv_q_valid,"missing V read response");
            for (int h=0; h<3; ++h)
                for (int d=0; d<64; ++d)
                    check(int8_t(get(dut.kv_q_data,512*h+8*d,8)) ==
                          (sentinel ? value_data(n,h,d) : golden.value(v,n,h*64+d)),"read back V");
        }
    }

    void run_linear(unsigned t, bool load) {
        linear_check = true;
        drains.fill(0);
        sats.fill(0);
        outputs.fill(0);
        events.fill(0);
        blocked = 0;
        v_bytes = 0;
        write_kv_done = 0;
        requests.clear();
        repeated = 0;
        init(t,load,true);
        activation(t,false);
        const bool split = t<=3;
        mm(q,t,0,576,0,split,split ? 3 : 9);
        wait([&]{return dut.drn_valid;},35000,"first Q drain");
        for (int i=0; i<7; ++i) {
            check(dut.drn_valid && !dut.drn_ready && !dut.scale_ok,"real Q drain must wait for copy");
            tick();
        }
        copy();
        dut.branch_ready = 0;
        wait([&]{return dut.scale_ok;},1000,"copy while Q drain waits");
        for (int i=0; i<41; ++i) tick();
        dut.branch_ready = 1;
        mm(k,t,0,576,0,split,split ? 1 : 3);
        mm(v,t,0,576,0,split,split ? 1 : 3);
        const int n = 64*(split ? 1 : 3)*((t+8)/9);
        wait([&]{return write_kv_done!=0;},55000,"K and V RAM complete");
        read_v(t);
        check(v_bytes == t*192,"number of bytes written to V RAM");
        check(drains[q] == unsigned(3*n) && drains[k] == unsigned(n) && drains[v] == unsigned(n) &&
              sats[q] == drains[q] && sats[k] == drains[k] && sats[v] == drains[v] && outputs[v] == unsigned(n),
              "incomplete projection coverage");
        check(events[1] == n/64*5*576 && events[7] == 3,"real array issue and finish statistics");
        for (unsigned idx=1; idx<=7; ++idx)
            check(running_perf(idx) == events[idx],"array statistic "+std::to_string(idx));
        check(running_perf(13) == blocked && blocked>0,"drain block count");
        check(repeated == (split ? 0u : 15u*576u),"common W repeat count");
        for (const auto [addr, seen] : requests)
            check(seen == 1,"duplicate DDR page read at "+std::to_string(addr));
        std::cout << "PASS QKV T=" << t << " S30/sat columns=" << 5*n << " V bytes=" << v_bytes
                  << " real DDR replies with stalls, repeat steps=" << repeated << "\n";
        linear_check = false;
    }

    void seed_attention(int count) {
        for (int op : {k,v})
            for (int head=0; head<3; ++head)
                for (int t=0; t<count; t+=9) {
                    dut.seed_tag = (op<<18) | (t<<8) | head;
                    dut.seed_mask = (1<<std::min(9,count-t))-1;
                    for (int d=0; d<64; ++d) {
                        dut.seed_dim = d;
                        for (int m=0; m<9; ++m) put(dut.seed_data,8*m,8,
                            op == k ? key_data(t+m,head,d) : value_data(t+m,head,d));
                        dut.seed_kv = 1;
                        clock.settle();
                        wait([&]{return dut.collect_ready;},3000,"seed KV collector ready");
                        tick();
                        dut.seed_kv = 0;
                    }
                }
        wait([&]{return write_kv_done>0;},3000,"attention KV stored");
    }

    void attention() {
        init(512,true,false);
        copy();
        seed_attention(512);
        activation(1,true);
        attention_check = true;
        for (int keys : {1,63,64,65,512}) {
            l = keys;
            pv_u_columns = 0;
            const unsigned qk_cols = 64*((keys+63)/64);
            drains.fill(0);
            sats.fill(0);
            outputs.fill(0);
            mm(qk,1,0,64,keys,true,(keys+63)/64);
            wait([&]{return sats[qk]==qk_cols;},6000,"QK scores with real K");
            pv_key = 0;
            mm(pv,1,0,keys,keys,true,1);
            for (int m=0; m<9; ++m) {
                int s = 0;
                for (int t=0; t<keys; ++t) s += exponential(t,m);
                power[m] = 31-__builtin_clz(unsigned(s))+5;
                reciprocal[m] = nearest(4095u<<power[m],s);
            }
            for (int i=0; i<7; ++i) tick();
            while (pv_key < unsigned(keys)) {
                dut.exp_valid = clock.edge%9!=1;
                for (int m=0; m<9; ++m) put(dut.exp_data,8*m,8,exponential(pv_key,m));
                tick();
            }
            dut.exp_valid = 0;
            wait([&]{return dut.drn_valid;},800,"PV waiting for normalization");
            for (int i=0; i<15; ++i) tick();
            check(sats[pv]==0,"PV accepted missing normalization");
            for (int w=0; w<7; ++w) dut.pv_norm[w] = 0;
            put(dut.pv_norm,212,1,1);
            for (int m=0; m<9; ++m) {
                put(dut.pv_norm,45+17*m,17,reciprocal[m]);
                put(dut.pv_norm,5*m,5,power[m]);
            }
            wait([&]{return sats[pv]==64;},1200,"PV context with real V");
            for (int i=0; i<10; ++i) tick();
            check(outputs[pv]==64 && drains[qk]==qk_cols && drains[pv]==64 && pv_u_columns==64,
                  "attention item count");
            dut.a_region = 3;
            dut.a_mask = 511;
            for (int col=0; col<64; ++col) {
                for (int m=0; m<9; ++m) {
                    put(dut.a_t,9*m,9,0);
                    put(dut.a_k,11*m,11,64*m+col);
                }
                dut.a_read_b = 1;
                tick();
                dut.a_read_b = 0;
                for (int i=1; i<dut.act_b_latency; ++i) tick();
                check(dut.a_q_valid,"context readback");
                inspect_values((pv<<18)|(1<<17),col,511,false,dut.a_q_data);
            }
            put(dut.pv_norm,212,1,0);
            std::cout << "PASS QK/PV L=" << keys << " QK columns=" << qk_cols << ", 576 U codes and 576 context codes\n";
        }
    }

    void error_restart() {
        init(1,true,true);
        seed_attention(1);
        activation(1,false,113);
        copy();
        mm(q,1,0,576,0,true,3);
        dut.branch_ready = 0;
        dut.a_read_b = 1;
        dut.a_mask = 0;
        wait([&]{return dut.drn_valid;},35000,"live array work before DDR fault");
        dut.branch_ready = 1;
        wait([&]{return dut.out_valid && !ddr.idle();},3000,"DDR reply pending with live output FIFO");
        inject = true;
        wait([&]{return kills==1;},12000,"DDR error injection");
        wait([&]{return dut.st_err;},12000,"DDR drain");
        check(dut.st_err_code==5 && dut.st_err_op==q && dut.st_cache_len==0 && ddr.idle(),
              "DDR error status and drain");
        check(!dut.out_valid && !dut.drn_valid && !dut.sat_valid, "aborted items survived DDR drain");
        for (unsigned idx=1; idx<=7; ++idx)
            check(perf(idx) == events[idx], "external performance counter after DDR drain");
        check(perf(13) == blocked, "external drain block counter after DDR drain");
        dut.a_read_b = 0;
        read_v(1,true);
        dut.err_clr = 1;
        tick();
        dut.err_clr = 0;
        run_linear(1,false);
        std::cout << "PASS DDR abort and reuse of loaded model, 192 committed V bytes and external statistics verified\n";
    }
};
}

int main(int argc, char** argv) {
    try {
        std::cout << std::unitbuf;
        check(argc==4,"expected DDR image, vectors and scenario");
        const Fixture fixture(argv[2]);
        Test test(argv[1],fixture);
        const std::string_view mode = argv[3];
        if (mode=="split") test.run_linear(1,true);
        else if (mode=="common") test.run_linear(10,true);
        else if (mode=="attention") test.attention();
        else if (mode=="error") test.error_restart();
        else throw std::runtime_error("unknown scenario");
    } catch (const std::exception& error) {
        std::cerr << error.what() << "\n";
        return 1;
    }
}

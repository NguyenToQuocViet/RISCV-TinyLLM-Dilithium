#include "Vscheduler_tb.h"
#include "schedule.hpp"

#include <iostream>
#include <string_view>

namespace {
class Test {
    Clock<Vscheduler_tb> clock;
    Vscheduler_tb& d=clock.dut;

    void tick() {
        clock.settle();
        clock.rising();
        clock.settle();
        d.norm_done=d.q_done=d.kv_done=d.ctx_done=d.product_done=d.res_write_done=d.sum_done=0;
        clock.settle();
    }

    void norm(int layer,int kind,int first,int count) {
        const unsigned want=(kind<<24)|(layer<<19)|(first<<10)|count;
        check(d.norm_valid && d.norm==want,"norm descriptor");
        d.norm_ready=0;
        tick();
        tick();
        check(d.norm_valid && d.norm==want,"norm offer lost while stalled");
        d.norm_ready=1;
        tick();
        check(!d.norm_valid,"norm accepted twice");
        tick();
        d.norm_done=1;
        tick();
        d.norm_ready=0;
        check(!d.copy_valid && !d.mm_valid,"norm completion used on its own edge");
        tick();
    }

    void begin(int count,int prev) {
        d.start=1;
        d.count=count;
        d.previous=prev;
        tick();
        d.start=0;
        d.emb_done=1;
        tick();
        d.emb_done=0;
        clock.settle();
        check(d.run_layer==0 && d.run_op==N_ATTN,"new command did not begin with layer zero");
    }

    void accept(const Descriptor& expected) {
        clock.settle();
        check(d.mm_valid,"missing mm offer for op "+std::to_string(expected.op));
        expected.check_port(d.mm);
        d.mm_ready=1;
        tick();
        d.mm_ready=0;
        clock.settle();
    }

public:
    Test() {
        d.rst_n=0;
        tick();
        d.rst_n=1;
        tick();
    }

    void negative(std::string_view mode) {
        if (mode=="outside") d.ctx_done=1;
        else if (mode=="reopen") d.bad_reopen=1;
        else {
            begin(1,0);
            norm(0,0,0,1);
            d.mm_ready=1;
            d.q_done=1;
            tick();
            d.mm_ready=0;
            d.q_done=1;
            tick();
        }
        tick();
        throw std::runtime_error("checker accepted illegal completion");
    }

    void run(int n,int prev,int order,bool cancel) {
        begin(n,prev);
        const auto expected=schedule(n,prev,30);
        size_t i=0;
        for (int layer=0;layer<30;++layer) {
            const int first=layer==29?n-1:0;
            norm(layer,0,0,n);
            check(d.copy_valid && d.copy_layer==layer && d.mm_valid,"missing first parallel offers");
            expected[i].check_port(d.mm);
            d.copy_ready=order!=1;
            d.mm_ready=order!=0;
            tick();
            check(d.run_layer==layer,"layer advanced before down");
            if (order==0) {
                check(!d.copy_valid && d.mm_valid,"copy accepted before mm");
                d.copy_ready=0;
                accept(expected[i]);
            } else if (order==1) {
                check(d.copy_valid && !d.mm_valid,"mm accepted before copy");
                d.mm_ready=0;
                tick();
                d.copy_ready=1;
                tick();
            }
            d.copy_ready=d.mm_ready=0;
            ++i;
            accept(expected[i++]);
            check(d.mm_valid,"last trio not offered");
            d.q_done=order!=1;
            d.kv_done=order!=0;
            tick();
            if (cancel && layer==0) {
                // Kill has priority over the last descriptor and a completion
                // that would otherwise admit QK on this edge.
                d.mm_ready=1;
                d.kv_done=1;
                d.kill=1;
                tick();
                d.kill=d.mm_ready=0;
                clock.settle();
                check(!d.mm_valid && !d.copy_valid && !d.norm_valid && !d.layer_end && !d.attn_end,
                      "work survived kill");
                return;
            }
            d.q_done=order==1;
            d.kv_done=order==0;
            accept(expected[i++]);
            tick();
            for (int t=first;t<n;++t) {
                check(d.run_op==QK,"did not advance on Q/KV pair");
                if (t==first) d.ctx_done=1;
                accept(expected[i++]);
                tick();
                accept(expected[i++]);
            }
            accept(expected[i++]);
            d.sum_done=1;
            tick();
            d.res_write_done=1;
            tick();
            check(d.attn_end,"O does not use latest sum/residual pulse");
            tick();
            norm(layer,1,first,n-first);
            const int pairs=n-first<4?8:24;
            for (int p=0;p<pairs;++p) {
                if (p==0) d.product_done=1;
                accept(expected[i++]);
                if (p==pairs-1) tick();
                accept(expected[i++]);
            }
            accept(expected[i++]);
            d.res_write_done=1;
            d.sum_done=order==2;
            tick();
            check(bool(d.layer_end)==(order==2),"down completion edge");
            tick();
            if (order!=2) {
                d.sum_done=1;
                tick();
                check(d.layer_end,"down did not recognize late sum");
                tick();
            }
        }
        norm(31,2,n-1,1);
        accept(expected[i++]);
        check(i==expected.size() && !d.mm_valid && !d.norm_valid,"extra work after head");
        std::cout<<"PASS 5F-01 T="<<n<<" L_prev="<<prev<<" ordering="<<order<<" mm="<<i<<'\n';
    }

    int l_max() const { return d.l_max; }

    void reset_stalled() {
        begin(1,0);
        check(d.norm_valid && !d.norm_ready,"normalization ready before reset");
        d.rst_n=0;
        tick();
        d.rst_n=1;
        check(!d.norm_valid && !d.mm_valid && !d.copy_valid,"reset left a pending descriptor");
    }
};
}

int main(int argc,char** argv) {
    try {
        Test test;
        if (argc==2) test.negative(argv[1]);
        test.run(1,0,0,true);
        test.reset_stalled();
        test.run(1,test.l_max()-1,0,false);
        test.run(3,0,1,false);
        test.run(4,62,2,false);
        // 449 keys need eight key blocks, also when L_MAX is not a multiple of 64.
        test.run(1,448,0,false);
        std::cout<<"PASS scheduler campaign\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr<<"FAIL "<<error.what()<<'\n';
        return 1;
    }
}

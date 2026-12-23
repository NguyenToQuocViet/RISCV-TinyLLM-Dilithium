#include "Vperf_tb.h"
#include "../../sim/clock.hpp"

#include <array>
#include <iostream>

int main() {
    try {
        Clock<Vperf_tb> c;
        auto& p = c.dut;
        p.rst_n=0;
        c.rising();
        p.rst_n=1;
        p.cmd_fire=1;
        c.rising();
        p.cmd_fire=0;
        auto read = [&](unsigned index, unsigned value, bool overflow=false) {
            p.perf_index=index;
            p.perf_req=1;
            c.settle();
            c.rising();
            p.perf_req=0;
            c.rising();
            check(p.perf_valid && p.perf_data==value && p.perf_overflow==overflow,
                  "perf index "+std::to_string(index)+" got "+std::to_string(p.perf_data));
        };
        p.st_busy=1;
        p.cmd_state=1;
        p.rd_pending=1;
        p.perf_req=1;
        p.perf_index=8;
        c.rising();                        // DESC, waiting for read response
        check(!p.perf_valid, "query while busy");
        p.perf_req=0;
        p.rd_fire=1;
        c.rising();                        // DESC, read transfer
        check(!p.perf_valid, "query while busy");
        p.cmd_state=2;
        p.rd_fire=0;
        p.rd_pending=0;
        c.rising();                        // GLOBAL
        p.cmd_state=3;
        c.rising();                        // EMB
        p.cmd_state=4;
        c.rising();                        // norm-attn 0
        p.mm_ready=p.mm_valid=1;
        p.mm_layer=0;
        p.mm_op=5;
        p.array_event=1;
        c.rising();                        // Q, switch at this edge
        p.mm_valid=0;
        p.array_event=2;
        p.w_full=1;
        c.rising();                        // Q, wait W
        p.w_full=0;
        p.mm_valid=1;
        p.mm_op=10;
        p.array_event=3;
        c.rising();                        // O
        p.mm_valid=0;
        p.attn_end=1;
        p.array_event=0;
        c.rising();                        // last O edge
        p.attn_end=0;
        c.rising();                        // norm-ffn
        p.mm_valid=1;
        p.mm_op=14;
        p.array_event=6;
        c.rising();                        // down
        p.mm_valid=0;
        p.array_event=0;
        p.layer_end=1;
        c.rising();                        // last down edge
        p.layer_end=0;
        c.rising();                        // norm-attn, layer 1
        p.mm_valid=1;
        p.mm_layer=1;
        p.mm_op=5;
        p.kill=1;
        p.rd_fire=p.wr_fire=p.rd_pending=p.w_full=p.drn_valid=1;
        p.array_event=1;
        c.rising();                        // fault in norm-attn layer 1
        p.kill=0;
        p.mm_valid=0;
        p.rd_fire=0;
        p.wr_fire=0;
        p.cmd_state=7;
        c.rising();                        // DRAIN while read pending
        p.rd_fire=1;
        c.rising();                        // DRAIN, final read beat
        p.rd_fire=p.rd_pending=p.w_full=p.drn_valid=p.array_event=0;
        p.st_busy=0;
        p.cmd_state=8;

        const std::array<unsigned,22> expected{
            16, 1, 1, 1, 0, 0, 1, 0, 192, 64, 13, 2, 1, 0, 0, 2, 2, 1, 1, 0, 0, 0
        };
        for (unsigned i=0; i<expected.size(); ++i) read(i,expected[i]);
        read(32+4,1);
        read(32+5,2);
        read(32+10,2);
        read(32+11,1);
        read(32+14,2);
        read(48+4,2);
        read(48+5,0);
        read(511,0);
        read(8,192);
        p.cmd_fire=p.perf_req=1;
        p.perf_index=9;
        c.settle();
        check(p.perf_valid && p.perf_data==192,"old result at new command edge");
        c.rising();
        p.cmd_fire=p.perf_req=0;
        for (int cycle=0; cycle<2; ++cycle) {
            check(!p.perf_valid,"same-edge query suppressed");
            c.rising();
        }
        read(8,0);

        p.seed_counter=1;
        c.rising();
        p.seed_counter=0;
        p.st_busy=1;
        p.cmd_state=1;
        p.rd_fire=1;
        c.rising();
        c.rising();
        p.rd_fire=0;
        p.st_busy=0;
        read(8,0xffffffff,true);
        p.perf_req=1;
        c.rising();
        p.perf_req=0;
        p.rst_n=0;
        c.settle();
        check(!p.perf_valid,"reset suppresses pending perf response");
        c.rising();
        p.rst_n=1;
        read(8,0);

        p.cmd_fire=1;
        c.rising();
        p.cmd_fire=0;
        p.st_busy=1;
        p.cmd_state=1;
        c.rising();
        c.rising();
        p.rst_n=0;                         // one-cycle reset of a busy core
        c.rising();
        p.rst_n=1;
        p.st_busy=0;
        for (unsigned index : {0,10,16,32+4}) read(index,0);
        std::cout << "PASS performance phases, kill priority, queries and saturation\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL: " << e.what() << '\n';
        return 1;
    }
}

#include "Vargmax_tb.h"
#include "../../sim/clock.hpp"

#include <deque>
#include <iostream>

int main() {
    try {
        Clock<Vargmax_tb> clock;
        auto& dut = clock.dut;
        auto cycle = [&] { clock.settle(); clock.rising(); };
        dut.rst_n = 0;
        cycle();
        dut.rst_n = 1;
        dut.enabled = 1;

        unsigned pulses = 0;
        std::deque<std::pair<unsigned,uint64_t>> pending;
        auto tick = [&] {
            clock.settle();
            check(bool(dut.item_done) == (!pending.empty() && pending.front().second == clock.edge),
                  "argmax fixed latency");
            check(bool(dut.logits_valid) == bool(dut.item_done && dut.enabled),"logits write gating");
            if (dut.item_done) {
                const unsigned id = pending.front().first;
                pending.pop_front();
                check(bool(dut.arg_done) == (id==127),"last update edge");
                pulses += dut.arg_done;
                if (id==4) check(dut.best_id==67,"larger tied ID must arrive first");
                if (id==5) check(dut.best_id==4,"smaller tied ID must replace it");
                if (id==127) check(dut.best_id==4,"best_id must change after last update edge");
            }
            clock.rising();
        };
        for (unsigned index=0; index<128; ++index) {
            dut.round_index=index/64;
            dut.column=index%64;
            dut.valid=1;
            dut.reserve=dut.column==0;
            dut.codes=0x888888;
            if (index==3) dut.codes=0x88fe88;
            if (index==4) dut.codes=0x8888fe;
            if (index==127) dut.codes=0xff8888;
            clock.settle();
            if (dut.reserve) check(dut.slot_ready,"required logits slot");
            pending.emplace_back(index,clock.edge+3);
            tick();
        }
        dut.valid=dut.reserve=0;
        while (!pending.empty()) tick();
        check(dut.best_id==383 && pulses==1,"last candidate was not committed");
        dut.round_index=2;
        clock.settle();
        check(!dut.slot_ready,"occupied slot reused");
        dut.log_free=1;
        dut.log_free_slot=0;
        clock.settle();
        check(!dut.slot_ready,"same-edge slot release");
        tick();
        dut.log_free=0;
        check(dut.slot_ready,"released slot unavailable");
        dut.enabled=0;
        dut.round_index=1;
        clock.settle();
        check(dut.slot_ready,"disabled logits must bypass slot");
        dut.valid=1;
        dut.column=63;
        cycle();
        dut.clear=1;
        cycle();
        dut.valid=dut.clear=0;
        for (int delay=0; delay<7; ++delay) tick();
        check(dut.best_id==0,"stale best_id after clear");
        std::cout << "PASS 5E-08/09 all-negative tie, last candidate, ARG_LAT=3, logits slots\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        return 1;
    }
}

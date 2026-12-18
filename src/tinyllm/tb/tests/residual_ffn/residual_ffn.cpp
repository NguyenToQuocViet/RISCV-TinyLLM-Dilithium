#include "Vresidual_ffn_tb.h"
#include "../../sim/ddr.hpp"

#include <array>
#include <iostream>

namespace {
constexpr unsigned base=65536;
template<class Bus>
void put(Bus& bus,unsigned offset,unsigned width,uint32_t value) {
    for (unsigned i=0; i<width; ++i) {
        const auto mask=uint32_t{1}<<((offset+i)%32);
        auto& limb=bus[(offset+i)/32];
        limb=(limb&~mask) | (((value>>i)&1u) ? mask : 0);
    }
}
template<class Bus>
uint64_t field(const Bus& bus,unsigned offset,unsigned width) {
    uint64_t bits=0;
    for (unsigned n=0; n<width; ++n) bits|=uint64_t((bus[(offset+n)/32]>>((offset+n)%32))&1)<<n;
    return bits;
}
template<class Bus> int16_t code(const Bus& bus,int lane) {
    return int16_t(bus[lane/2]>>(16*(lane%2)));
}
int64_t rne(int64_t value,unsigned shift) {
    const auto scale=uint64_t{1}<<shift;
    const uint64_t magnitude=std::abs(value);
    const auto whole=magnitude/scale, remainder=magnitude%scale;
    const auto rounded=int64_t(whole+(2*remainder>scale || (2*remainder==scale && whole%2)));
    return value<0 ? -rounded : rounded;
}

struct Test {
    Clock<Vresidual_ffn_tb> clock;
    Vresidual_ffn_tb& dut=clock.dut;
    Ddr image;
    unsigned record=0, layer=1;
    explicit Test(const char* path):image(path,base) { select_layer(1); }

    void select_layer(unsigned next_layer) {
        layer=next_layer;
        dut.table_layer=layer;
        record=0;
        for (unsigned n=0; n<244; ++n) {
            const auto word=image.readback(base+64+(n/4)*64);
            const unsigned offset=(n%4)*16;
            if (word[offset]==7 && word[offset+1]==layer) {
                for (unsigned b=0; b<4; ++b) record|=uint32_t(word[offset+4+b])<<(8*b);
                break;
            }
        }
        check(record!=0,"decoder layer coefficient record");
    }
    uint32_t word(unsigned index) const {
        const auto data=image.readback(record+64*(index/16));
        uint32_t value=0;
        for (unsigned i=0; i<4; ++i) value|=uint32_t(data[4*(index%16)+i])<<(8*i);
        return value;
    }
    void tick() { clock.settle(); clock.rising(); }
    void set_sat(int op,int col,int index,const std::array<int,9>& values,int first=0,int mask=511) {
        dut.sat=VlWide<6>{};
        for (int m=0; m<9; ++m) put(dut.sat,16*m,16,values[m]);
        put(dut.sat,144,6,col);
        put(dut.sat,150,9,mask);
        put(dut.sat,159,27,(layer<<22)|(unsigned(op)<<18)|(1u<<17)|(unsigned(first)<<8)|unsigned(index));
    }
    void residual() {
        // True alignment words of the later layer, with independently chosen
        // operands for exact half-steps, cancellation and both saturations.
        const uint32_t ml=word(7298), mr=word(7299);
        dut.align_scale=uint64_t(ml)|(uint64_t(mr)<<32);
        auto left=[&](int x) {return rne(int64_t(x)*(ml&65535),ml>>25);};
        auto right=[&](int x) {return rne(int64_t(x)*(mr&65535),mr>>25);};
        int tie_l=0,tie_r=0;
        for (int a=-300; a<=300 && tie_l==0; ++a)
            for (int b=-300; b<=300; ++b)
                if (a && left(a)+right(b)>0 && (left(a)+right(b))%256==128) {
                    tie_l=a;
                    tie_r=b;
                    break;
                }
        check(tie_l!=0,"positive RNE half available");
        const std::array<int,9> a{tie_l,-tie_l,32767,32767,-32768,170,-91,701,0};
        const std::array<int,9> b{tie_r,-tie_r,32767,-32768,-32768,-12,202,-139,0};
        uint64_t squared=0;
        for (int iteration : {0,1}) {
            set_sat(10,iteration==0 ? 0 : 63,iteration==0 ? 0 : 2,b);
            dut.sat_valid=1;
            for (int m=0; m<9; ++m) put(dut.old_codes,16*m,16,a[m]);
            tick();
            dut.sat_valid=0;
            for (int delay=0; delay<3; ++delay) tick();
            check(dut.align_valid,"align latency");
            for (int m=0; m<9; ++m)
                check(int32_t(dut.align_left[m])==left(a[m]) && int32_t(dut.align_right[m])==right(b[m]),
                      "the two independently rounded guard-bit branches");
            tick();
            tick();
            check(dut.res_valid,"RES_LAT=6");
            for (int m=0; m<9; ++m) {
                const int16_t expected=std::clamp<int64_t>(rne(left(a[m])+right(b[m]),8),-32768,32767);
                check(code(dut.res_data,m)==expected,"later O residual, tie and saturation");
                if (m%3==0) squared+=int64_t(expected)*expected;
            }
            for (int delay=0; delay<4; ++delay) tick();
            check(bool(dut.sum_done)==bool(iteration),"SQUARE_LAT=8, SUM_LAT=2 and last flag");
            tick();
            check(dut.forwarded==squared,"U40 forwarding on same write edge");
        }
        std::cout << "PASS 5E-06 later-layer residual extreme/tie and U40 forwarding\n";
    }
    void ffn(unsigned selected_layer) {
        select_layer(selected_layer);
        const bool last_layer=layer==29;
        const int first=last_layer ? 9 : 0;
        const int mask=last_layer ? 0x49 : 511;
        dut.param_valid=1;
        for (unsigned i=0; i<2048; ++i) {
            dut.param_index=i;
            dut.param_data=word(9216+i);
            tick();
        }
        dut.param_valid=0;
        const std::array<int,9> gate{-2048,0,2047,-2048,0,2047,-2048,0,2047};
        const std::array<int,9> up{-2048,-191,2047,1,0,-17,-91,127,2047};
        set_sat(12,0,0,gate,first,mask);
        dut.sat_valid=1;
        std::array<int,9> sigma{};
        for (int beat=0; beat<5; ++beat) {
            clock.settle();
            const auto expected_en=(mask>>(2*beat))&3;
            check(dut.silu_half && dut.silu_req==expected_en,"true SiLU half and lane slots");
            for (int i=0; i<2 && 2*beat+i<9; ++i)
                check(((dut.silu_addr>>(i*12))&4095)==unsigned(gate[2*beat+i]+2048),"SiLU endpoint address");
            tick();
            dut.sat_valid=0;
        }
        for (int delay=0; delay<5; ++delay) tick();
        check(dut.ffn_valid,"FFN gate latency");
        for (int m=0; m<9; ++m) {
            if (!(mask&(1<<m))) continue;
            const unsigned address=gate[m]+2048;
            sigma[m]=int16_t(word(9216+address/2)>>(16*(address%2)));
            check(code(dut.ffn_data,m)==sigma[m],"SiLU raw code");
            put(dut.old_codes,16*m,16,sigma[m]);
        }
        dut.prod=0;
        for (int g=0; g<3; ++g) {
            const uint32_t word_k=word(7360+64*g);
            dut.prod|=uint64_t((word_k&65535)|(((word_k>>25)-20)<<16))<<(19*g);
        }
        set_sat(13,0,0,up,first,mask);
        dut.sat_valid=1;
        clock.settle();
        if (last_layer)
            for (int lane=0; lane<9; lane+=3)
                check(field(dut.ffn_read_token,9*lane,9)==9,
                      "up reads only token z");
        tick();
        dut.sat_valid=0;
        for (int delay=1; delay<10; ++delay) {
            if (delay>=3 && delay<8) {
                check(dut.product_valid,"wide FFN product latency");
                for (int i=0; i<2; ++i) {
                    const int m=2*(delay-3)+i;
                    if (m>=9 || !(mask&(1<<m))) continue;
                    const auto word_k=word(7360+64*(m/3));
                    const int64_t expected=int64_t(sigma[m])*up[m]*(word_k&65535);
                    check(field(dut.ffn_product,40*i,40)==(uint64_t(expected)&((uint64_t{1}<<40)-1)),
                          "signed wide up product");
                }
            }
            tick();
        }
        check(dut.ffn_valid && dut.ffn_mask==mask,"FFN up latency and output mask");
        for (int m=0; m<9; ++m) {
            if (!(mask&(1<<m))) continue;
            const auto word_k=word(7360+64*(m/3));
            const int64_t expected=std::clamp<int64_t>(rne(int64_t(sigma[m])*up[m]*(word_k&65535),word_k>>25),
                                                       -2048,2047);
            check(code(dut.ffn_data,m)==expected,"FFN signed product");
        }
        std::cout << "PASS 5E-07 SiLU endpoints and up multiply layer=" << layer
                  << " start_token=" << first << " mask=" << mask << " B_LAT=2 FFN_LAT=10\n";
    }
};
}

int main(int argc,char** argv) {
    try {
        check(argc==2,"DDR image path");
        Test test(argv[1]);
        test.dut.rst_n=0;
        test.tick();
        test.dut.rst_n=1;
        test.residual();
        test.ffn(1);
        test.ffn(29);
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        return 1;
    }
}

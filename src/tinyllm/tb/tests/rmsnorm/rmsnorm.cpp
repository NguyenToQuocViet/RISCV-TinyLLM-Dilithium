#include "Vrmsnorm_tb.h"
#include "../../sim/clock.hpp"

#include <algorithm>
#include <array>
#include <fstream>
#include <iostream>
#include <set>

namespace {
using Wide = unsigned __int128;

uint64_t bitfield(const uint32_t* data, unsigned offset, unsigned width) {
    const uint64_t low=data[offset/32] >> (offset%32);
    const uint64_t high=offset%32+width > 32 ? uint64_t(data[offset/32+1]) << (32-offset%32) : 0;
    return (low|high)&((uint64_t{1}<<width)-1);
}

Wide round_shift(Wide value,unsigned shift) {
    if (shift==0) return value;
    const Wide q=value>>shift, fraction=value- (q<<shift), half=Wide{1}<<(shift-1);
    return q+(fraction>half || (fraction==half && (q&1)));
}

int signed_bits(unsigned value,int n) {
    const int sign=1<<(n-1);
    return (value & (sign-1)) - (value & sign);
}

int sample(int token,int channel) {
    switch (token) {
        case 0: return 0;
        case 1: return -32768;
        case 9: return 32767;
        default: return signed_bits(uint16_t(327*channel+17321*token-32768),16);
    }
}

// The priority and arithmetic in the oracle use full-width host integers.
struct Reference {
    std::array<uint32_t,3072> global{};
    std::array<uint32_t,9216> layer{};
    std::array<uint64_t,10> sums{};
    std::array<std::array<int16_t,576>,10> outputs{};
    std::set<int> shifts, exponents;
    unsigned clipping=0, interpolation_ties=0, gamma_ties=0;

    explicit Reference(const char* fixture) {
        std::ifstream input(fixture,std::ios::binary);
        check(bool(input.read(reinterpret_cast<char*>(global.data()),sizeof(global))),"short global fixture");
        check(bool(input.read(reinterpret_cast<char*>(layer.data()),sizeof(layer))),"short layer fixture");
        for (int t=0; t<10; ++t)
            for (int k=0; k<576; ++k) {
                const int value=sample(t,k);
                sums[t]+=int64_t(value)*value;
            }
    }

    void seed_rounding_boundaries() {
        // The branch accepts prepared U40 totals. Choose two at the layer-29
        // attention scale that exercise w rounding to 262144 and an exact
        // tie between neighboring R192 nodes.
        const int shift=signed_bits(layer[7296]>>25,7);
        check(shift<0,"layer 29 negative mean shift");
        const uint64_t step=uint64_t(layer[7296]&0xffffff)<<(-shift);
        sums[2]=((uint64_t{1}<<50)-1-global[2241])/step;
        sums[3]=0;
        for (unsigned h=0; h<192 && !sums[3]; ++h) {
            for (unsigned f=1; f<1024; ++f) {
                const auto difference=global[1408+h]-global[1409+h];
                if ((difference*f)%1024==512) {
                    const uint64_t w=65536+1024*h+f;
                    sums[3]=((w<<32)-global[2241])/step;
                    break;
                }
            }
        }
    }

    void compute(int kind,int first,int count) {
        const auto scale = kind==2 ? global[2240] : layer[7296+kind];
        const int shift = signed_bits(scale>>25,7);
        shifts.insert(shift);
        for (int t=first; t<first+count; ++t) {
            const Wide product = Wide{sums[t]}*(scale&0xffffff);
            const Wide mean=(shift<0 ? product<<(-shift) : round_shift(product,shift))+global[2241];
            int bits=0;
            for (Wide v=mean; v!=0; v>>=1) ++bits;
            const int exponent = bits<41 ? -((42-bits)/2) : (bits-41)/2;
            exponents.insert(exponent);
            const unsigned rounded_w=round_shift(mean,24+2*exponent);
            clipping += rounded_w==262144;
            const unsigned w=std::clamp<unsigned>(rounded_w,65536,262143);
            const int segment=(w-65536)/1024, fraction=w%1024;
            const auto a=global[1408+segment], b=global[1409+segment];
            const auto interpolation=a*(1024-fraction)+b*fraction;
            interpolation_ties += interpolation%1024==512;
            const auto factor=round_shift(interpolation,10);
            for (int k=0; k<576; ++k) {
                const auto gamma=kind==2 ? global[1664+k] : layer[6144+576*kind+k];
                const auto p=int64_t(sample(t,k))*int64_t(factor)*signed_bits(gamma,25);
                const auto amount=signed_bits(gamma>>25,7)+14+exponent;
                gamma_ties += uint64_t(std::abs(p))% (uint64_t{1}<<amount) == (uint64_t{1}<<(amount-1));
                const auto result=int64_t(round_shift(std::abs(p),amount));
                outputs[t][k]=std::clamp<int64_t>(p<0 ? -result : result,-2048,2047);
            }
        }
    }
};

struct Test {
    Clock<Vrmsnorm_tb> clock;
    Vrmsnorm_tb& dut=clock.dut;
    Reference ref;

    explicit Test(const char* path):ref(path) {}
    void tick() { clock.settle(); clock.rising(); }

    void load() {
        ref.seed_rounding_boundaries();
        dut.rst_n=0;
        tick();
        dut.rst_n=1;
        dut.ports_available=1;
        dut.write_ready=1;
        dut.param_valid=1;
        dut.param_global=1;
        for (int i=1408; i<=2241; ++i) {
            dut.param_index=i;
            dut.param_data=ref.global[i];
            tick();
        }
        dut.param_global=0;
        for (int i=6144; i<=7297; ++i) {
            dut.param_index=i;
            dut.param_data=ref.layer[i];
            tick();
        }
        dut.param_valid=0;
        for (unsigned token=0; token<10; ++token) {
            dut.sum_index=token;
            dut.sum_write=1;
            uint64_t sum=ref.sums[token];
            dut.accumulation=0;
            do {
                dut.sum_value=std::min<uint64_t>(sum,1u<<30);
                tick();
                sum-=dut.sum_value;
                dut.accumulation=1;
            } while (sum!=0);
        }
        dut.sum_write=0;
        for (int i=0; i<4; ++i) tick();
        dut.sum_index=1;
        dut.sum_value=0;
        dut.accumulation=0;
        dut.sum_write=1;
        tick();
        dut.clear=1;
        dut.sum_write=0;
        tick();
        dut.clear=0;
        for (int i=0; i<4; ++i) tick();
    }

    void run(int kind,int first,int count) {
        ref.compute(kind,first,count);
        dut.norm=count | (first<<10) | (29<<19) | (kind<<24);
        dut.norm_valid=1;
        dut.ports_available=0;
        clock.settle();
        check(!dut.norm_ready,"norm starts before owning ports");
        tick();
        dut.ports_available=1;
        clock.settle();
        check(dut.norm_ready,"ready for layer 29 coefficients");
        tick();
        dut.norm_valid=0;
        unsigned edges=0, outputs=0, vectors=0, stalls=0;
        bool finished=false;
        for (; edges<10000 && !finished; ++edges) {
            dut.write_ready=edges%89 < 71;
            clock.settle();
            if (dut.read_issue) ++vectors;
            if (dut.write_valid && !dut.write_ready) ++stalls;
            if (dut.write_valid && dut.write_ready) {
                const int block=(first/9)+outputs/576;
                const int channel=outputs%576;
                for (int m=0; m<9; ++m) {
                    const int t=9*block+m;
                    const bool active=t>=first && t<first+count;
                    check(bool(dut.write_mask&(1<<m))==active,"last token mask");
                    if (active) {
                        check(bitfield(dut.write_token.data(),9*m,9)==unsigned(t) &&
                              bitfield(dut.write_channel.data(),11*m,11)==unsigned(channel),
                              "RMSNorm write coordinates");
                        check(int16_t(bitfield(dut.write_data.data(),16*m,16))==ref.outputs[t][channel],
                              "RMSNorm boundary value");
                    }
                }
                ++outputs;
                finished=dut.norm_done;
                if (finished) check(channel==575,"norm_done must coincide with final gamma write");
            } else check(!dut.norm_done,"norm_done without a write handshake");
            clock.rising();
        }
        check(finished && vectors==outputs && outputs==unsigned(((first+count-1)/9-first/9+1)*576) &&
              stalls!=0,"RMSNorm issue/write accounting");
        std::cout << "PASS 5E-02 kind=" << kind << " first=" << first << " count=" << count
                  << " A_LAT=2 COEF_RD_LAT=3 vectors=" << vectors << " stalls=" << stalls << "\n";
    }
};
}

int main(int argc,char** argv) {
    try {
        check(argc==2,"RMSNorm fixture argument");
        Test test(argv[1]);
        test.load();
        test.run(0,0,10);
        test.run(1,9,1);
        test.run(2,9,1);
        check(*test.ref.exponents.begin()==-9 && *test.ref.exponents.rbegin()>0,"extreme RMSNorm exponents");
        check(*test.ref.shifts.begin()<0,"negative mean scale shift");
        check(test.ref.clipping!=0 && test.ref.interpolation_ties!=0,"R192 rounding boundaries exercised");
        std::cout << "PASS 5E-02/09 w_262144=" << test.ref.clipping
                  << " interpolation_ties=" << test.ref.interpolation_ties
                  << " gamma_ties=" << test.ref.gamma_ties << " clear=sum update\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        return 1;
    }
}

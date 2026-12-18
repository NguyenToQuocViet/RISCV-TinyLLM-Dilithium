#pragma once

#include "../../sim/tensors.hpp"

#include <algorithm>

enum Op { N_ATTN=4, Q, K, V, QK, PV, O, N_FFN, GATE, UP, DOWN, HEAD };

struct Descriptor {
    int op, layer, split, rows, first, count, k, keys, base, span;

    void check_port(const VlWide<3>& bus) const {
        check(get(bus,69,4)==unsigned(op) && get(bus,64,5)==unsigned(layer) &&
              get(bus,63,1)==unsigned(split) && get(bus,54,9)==unsigned(rows) &&
              get(bus,45,9)==unsigned(first) && get(bus,35,10)==unsigned(count) &&
              get(bus,24,11)==unsigned(k) && get(bus,14,10)==unsigned(keys) &&
              get(bus,9,5)==unsigned(base) && get(bus,0,9)==unsigned(span),
              "mm descriptor mismatch: layer " + std::to_string(layer) + ", op " +
              std::to_string(op) + ", token " + std::to_string(first) + ", index " + std::to_string(base));
    }
};

std::vector<Descriptor> schedule(int count, int previous, int layers) {
    std::vector<Descriptor> result;
    auto linear = [&](int layer, int op, int first, int n, int inner, int outputs, int base=0) {
        const bool split = n<4;
        const int rows = split ? ((1<<n)-1)*0x49 : 0x1ff;
        result.push_back({op,layer,split,rows,first,n,inner,0,base,std::max(1,outputs/(split?192:64))});
    };
    for (int layer=0; layer<layers; ++layer) {
        const bool final = layer==29 && count>1;
        const int first = final ? count-1 : 0, n = count-first;
        if (!final) linear(layer,Q,0,count,576,576);
        linear(layer,K,0,count,576,192);
        linear(layer,V,0,count,576,192);
        if (final) linear(layer,Q,first,n,576,576);
        for (int t=first; t<count; ++t) {
            const int length = previous + t + 1;
            result.push_back({QK,layer,1,511,t,1,64,length,0,(length+63)/64});
            result.push_back({PV,layer,1,511,t,1,length,length,0,1});
        }
        linear(layer,O,first,n,576,576);
        for (int pair=0; pair<(n<4?8:24); ++pair) {
            linear(layer,GATE,first,n,576,64,pair);
            linear(layer,UP,first,n,576,64,pair);
        }
        linear(layer,DOWN,first,n,1536,576);
    }
    if (layers==30) linear(31,HEAD,count-1,1,576,49152);
    return result;
}


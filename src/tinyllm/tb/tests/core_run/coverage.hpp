#pragma once

#include "../../sim/clock.hpp"

#include <algorithm>
#include <map>
#include <vector>

// Expected coordinates come from the command and the model geometry, never from
// observed masks. Keep only one layer live, including its physical K and V writes.
class Coverage {
    struct Tensor {
        std::vector<bool> pending;
        size_t remaining=0;
    };
    std::map<std::string,Tensor> tensors;
    void expect(const std::string& name, int width, int first, int end) {
        auto& t=tensors[name];
        check(t.pending.empty(),"duplicate expectation "+name);
        t.pending.assign(width*end,false);
        std::fill(t.pending.begin()+first*width,t.pending.end(),true);
        t.remaining=(end-first)*width;
    }
public:
    void begin(int layer,int n,int prev) {
        tensors.clear();
        if (layer==30) {
            expect("model.norm.output",576,0,1);
            expect("lm_head.output",49152,0,1);
            return;
        }
        const auto p="model.layers."+std::to_string(layer)+".";
        const int first=layer==29 ? n-1 : 0;
        if (layer==0) expect("model.embed_tokens.output",576,0,n);
        expect(p+"input_layernorm.output",576,0,n);
        expect(p+"self_attn.k_proj.output",192,0,n);
        for (auto name : {"k.","v."}) {
            const auto key=name+std::to_string(layer);
            expect(key,192,prev,prev+n);
            expect("ram."+key,192,prev,prev+n);
            if (key[0]=='v') expect("sat."+key,192,prev,prev+n);
        }
        for (auto name : {"self_attn.q_proj.output","self_attn.query_post_rope",
                          "self_attn.context","self_attn.o_proj.output","residual_after_attention",
                          "post_attention_layernorm.output","mlp.down_proj.output","residual_after_ffn"})
            expect(p+name,576,first,n);
        expect("sat."+p+"self_attn.context",576,first,n);
        for (auto name : {"gate_proj.output","up_proj.output","silu_output","gate_product"})
            expect(p+"mlp."+name,1536,first,n);
        auto& scores=tensors[p+"self_attn.score"];
        scores.pending.resize(n*(prev+n)*9);
        for (int t=first; t<n; ++t) {
            const auto start=scores.pending.begin()+t*(prev+n)*9;
            std::fill_n(start,9*(prev+t+1),true);
            scores.remaining+=9*(prev+t+1);
        }
    }
    void mark(const std::string& name, size_t index) {
        auto it=tensors.find(name);
        if (it==tensors.end() || index>=it->second.pending.size() || !it->second.pending[index])
            throw std::runtime_error("duplicate or unexpected "+name+"["+std::to_string(index)+"]");
        it->second.pending[index]=false;
        --it->second.remaining;
    }
    void finish() const {
        for (const auto& [name,t] : tensors)
            if (t.remaining) {
                const auto index=std::find(t.pending.begin(),t.pending.end(),true)-t.pending.begin();
                throw std::runtime_error("missing "+name+"["+std::to_string(index)+"]");
            }
    }
};

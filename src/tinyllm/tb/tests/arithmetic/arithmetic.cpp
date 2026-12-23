// Differential check against host integers: corner vectors for ties, signs and the
// saturation bounds, then a modest number of random operands.
#include "Varithmetic_tb.h"
#include "../../sim/clock.hpp"
#include <algorithm>
#include <array>
#include <deque>
#include <iostream>
#include <random>
#include <vector>
using I=__int128; using std::array;
std::mt19937_64 rng(12345);
int64_t R(int64_t a,int64_t b){return a+int64_t(rng()%uint64_t(b-a+1));}
int64_t rne(I v,int s){ if(!s) return int64_t(v); I a=v<0?-v:v; I d=I(1)<<s,q=a/d,r=a%d; if(2*r>d||(2*r==d&&(q&1)))++q; return int64_t(v<0?-q:q);}
int64_t cl(int64_t v,int b){return std::clamp<int64_t>(v,-(int64_t(1)<<(b-1)),(int64_t(1)<<(b-1))-1);}
struct Lane{uint64_t when;int op;array<int64_t,9> want;array<int64_t,9> acc;array<int,9> m,s;};
Clock<Varithmetic_tb> c; Varithmetic_tb&d=c.dut;
// One lane operand. PV (op 9) first normalizes the sum with the reciprocal of its head.
struct Operand { int64_t a; int M,s,rec,pw; };
int out_bits(int op){ return op==10||op==14 ? 16 : op==9||op==12||op==13 ? 12 : 8; }
Operand pv_operand(int S,int64_t a,int M,int s){
    int pw=0; for(int b=0;b<17;++b) if(S>>b&1) pw=b;
    pw+=5;
    const int64_t num=4095ll<<pw, q=num/S, r=num%S;
    return {a,M,s,int(q+(2*r>S||(2*r==S&&(q&1)))),pw};
}
struct Seen { uint64_t ties[2]{}, first_ties[2]{}, high=0, low=0; } seen;
int64_t expected(int op,const Operand& x){
    int64_t v=x.a;
    if(op==9){
        const I p=I(x.a)*x.rec, mag=p<0?-p:p;
        if((mag&((I(1)<<x.pw)-1))==(I(1)<<(x.pw-1))) ++seen.first_ties[p<0];
        v=rne(p,x.pw);
    }
    const I p=I(v)*x.M, mag=p<0?-p:p;
    if((mag&((I(1)<<x.s)-1))==(I(1)<<(x.s-1))) ++seen.ties[p<0];
    const int64_t r=rne(p,x.s), y=cl(r,out_bits(op));
    seen.high+=r>y; seen.low+=r<y;
    return y;
}
struct Issue { int op; array<Operand,9> x; };
// Exact halves on both sides of each bound, both signs and both parities.
std::vector<Issue> corner_vectors(){
    std::vector<Issue> issues;
    for(int op : {5,6,7,8,10,12,13,14,15}){
        std::vector<Operand> list;
        const int64_t lim=int64_t(1)<<(out_bits(op)-1), top=(int64_t(1)<<29)-1;
        for(int s=18;s<=33;++s){
            // With M = 32768 the lane computes a / 2^(s-15).
            const int64_t half=int64_t(1)<<(s-16);
            for(int64_t q : {-lim-2,-lim-1,-lim,-lim+1,int64_t(-3),int64_t(-2),int64_t(-1),
                             int64_t(0),int64_t(1),int64_t(2),lim-2,lim-1,lim,lim+1}){
                const int64_t a=(2*q+1)*half;
                for(int64_t n : {a-1,a,a+1})
                    if(n>=-top-1 && n<=top) list.push_back({n,32768,s,0,12});
            }
            list.push_back({top,65535,s,0,12});
            list.push_back({-top-1,65535,s,0,12});
            list.push_back({0,65535,s,0,12});
        }
        for(size_t i=0;i<list.size();i+=9){
            Issue issue{op,{}};
            for(int m=0;m<9;++m) issue.x[m]=list[(i+m)%list.size()];
            issues.push_back(issue);
        }
    }
    // PV: an odd reciprocal and an odd multiple of 2^(pw-1) give a half at the first rounding.
    for(int S : {255,256,1000,4097,65535,65536,130560}){
        for(int q=-4;q<4;++q){
            Issue issue{9,{}};
            for(int m=0;m<9;++m){
                Operand x=pv_operand(S,0,m%2?32768:65535,18+m%4);
                x.a=int64_t(2*q+1)<<(x.pw-1);
                x.a=std::clamp<int64_t>(x.a+(m/3-1),-128ll*S,127ll*S);
                issue.x[m]=x;
            }
            issues.push_back(issue);
        }
        issues.push_back({9,{}});
        for(int m=0;m<9;++m) issues.back().x[m]=pv_operand(S,m%2?-128ll*S:127ll*S,65535,18+m);
    }
    return issues;
}
Issue random_issue(){
    const int ops[]={5,6,7,8,9,10,12,13,14,15};
    Issue issue{ops[rng()%10],{}};
    const int op=issue.op, out=out_bits(op);
    for(int m=0;m<9;++m){
        const int s=R(18,33), M=rng()%4==0 ? 32768 : int(R(32768,65535));
        if(op==9){
            const int S=rng()%4 ? R(255,130560) : (rng()%2 ? 255<<R(0,9) : R(255,600));
            int64_t a=R(-128ll*S,127ll*S);
            if(rng()%3==0) a=R(-4096,4096);
            if(rng()%16==0) a=-128ll*S;
            issue.x[m]=pv_operand(S,a,M,s);
            continue;
        }
        const int64_t lim=(1ll<<29)-1;
        const int k=rng()%4;
        int64_t a;
        if(k==0) a=R(-lim-1,lim);
        else if(k==1){ // near the saturation bound
            const int64_t t=((1ll<<(out-1))+R(-2,2))*(rng()%2?1:-1);
            a=int64_t(((I(2)*t+R(-1,1))<<(s-1))/M)+R(-1,1);
        } else if(k==2) a=(R(-lim,lim)>>12)<<12;
        else a=rng()%2?lim:-lim-1;
        issue.x[m]={std::clamp<int64_t>(a,-lim-1,lim),M,s,0,12};
    }
    return issue;
}
void lanes(const std::vector<Issue>& corners,unsigned random){
    struct Due { uint64_t when; int op; array<Operand,9> x; array<int64_t,9> want; };
    std::deque<Due> q;
    const size_t total=corners.size()+random;
    size_t sent=0; uint64_t done=0;
    while(sent<total||!q.empty()){
        d.l_valid=0;
        if(sent<total&&rng()%8){
            const Issue issue=sent<corners.size()?corners[sent]:random_issue();
            ++sent;
            Due due{c.edge+d.lane_lat,issue.op,issue.x,{}};
            d.l_valid=1; d.l_op=issue.op;
            for(int m=0;m<9;++m){
                const Operand& x=issue.x[m];
                due.want[m]=expected(issue.op,x);
                d.l_acc[m]=uint32_t(x.a); d.l_mul[m]=x.M; d.l_shift[m]=x.s-18;
                d.l_recip[m]=x.rec; d.l_power[m]=x.pw;
            }
            q.push_back(due);
        } else for(int m=0;m<9;++m){d.l_acc[m]=rng();d.l_mul[m]=rng();d.l_shift[m]=rng()&15;d.l_power[m]=12;}
        c.settle();
        check(bool(d.l_sat_valid)==(!q.empty()&&q.front().when==c.edge),"lane latency");
        if(d.l_sat_valid){
            const auto& due=q.front();
            for(int m=0;m<9;++m) if(int16_t(d.l_sat[m])!=due.want[m])
                throw std::runtime_error("lane op "+std::to_string(due.op)+" acc "+std::to_string(due.x[m].a)+
                    " M "+std::to_string(due.x[m].M)+" s "+std::to_string(due.x[m].s)+
                    " got "+std::to_string(int16_t(d.l_sat[m]))+" want "+std::to_string(due.want[m]));
            q.pop_front(); done+=9;
        }
        c.rising();
    }
    d.l_valid=0;
    check(seen.ties[0]&&seen.ties[1]&&seen.first_ties[0]&&seen.first_ties[1]&&seen.high&&seen.low,"lane corner coverage");
    std::cout<<"PASS lanes "<<done<<" ties "<<seen.ties[0]<<"+"<<seen.ties[1]<<" PV first ties "
             <<seen.first_ties[0]<<"+"<<seen.first_ties[1]<<" saturated "<<seen.high<<"+"<<seen.low<<std::endl;
}
int silu_f(int a){return ((a*2654435761u)>>13)&4095;}
int sx(int v,int b){return (v&((1<<(b-1))-1))-(v&(1<<(b-1)));}
void step_silu(){ // one-cycle table
    static int q0=0,q1=0; d.silu_q[0]=q0; d.silu_q[1]=q1; c.settle(); if(d.silu_en&1) q0=silu_f(d.silu_addr[0]); if(d.silu_en&2) q1=silu_f(d.silu_addr[1]); }
struct Res{uint64_t when; array<int64_t,9> want;};
int64_t code16(){int k=rng()%6; return k==0?32767:k==1?-32768:k==2?R(-300,300):R(-32768,32767);}
void residual(int rounds){
    uint64_t n=0,t8=0,sat=0;
    for(int r=0;r<rounds;++r){
        uint32_t w[4]; for(int i=0;i<4;++i){int s=i%2?R(4,20):R(-1,17); if(rng()%3) s=i%2?R(6,18):R(1,15); int M=rng()%3?R(32768,65535):32768|(rng()%2<<15);
            w[i]=uint32_t(s&127)<<25|M; }
        // copy order: 21 head scales first and then the four residual words
        for(int i=0;i<25;++i){d.sc_valid=1;d.sc_index=i;d.sc_data=i<21?rng():w[i-21];step_silu();c.rising();} d.sc_valid=0;
        auto sh=[&](int i,int lo,int hi){return std::clamp(sx(w[i]>>25,7),lo,hi);};
        bool split=rng()%2; int op=rng()%2?10:14; int blocks=split?1:R(1,57); int tiles=split?3:9; int cols=split?R(2,64):blocks>8?2:R(2,20);
        std::vector<int64_t> tot(513+9,0); std::deque<Res> q; int dn=0; uint64_t last=0;
        int b0=op==14?2:0;
        auto cyc=[&]{ step_silu(); check(bool(d.r_valid)==(!q.empty()&&q.front().when==c.edge),"res latency");
            if(d.r_valid){for(int m=0;m<9;++m) if(int16_t(d.r_data[m])!=q.front().want[m]) throw std::runtime_error("RES lane "+std::to_string(m)+" got "+std::to_string(int16_t(d.r_data[m]))+" want "+std::to_string(q.front().want[m])); q.pop_front(); n+=9;}
            if(d.sum_done){++dn; last=c.edge;} c.rising(); d.s_valid=0; };
        int use=std::min(tiles,3);
        for(int ti=0;ti<use;++ti) for(int b=0;b<blocks;++b) for(int k=0;k<cols;++k){
            int col=k==cols-1?63:k; Res e{c.edge+d.b_lat+11,{}};
            d.s_valid=1;d.s_op=op;d.s_split=split;d.s_token=9*b;d.s_index=ti;d.s_col=col;d.s_last=ti==use-1&&b==blocks-1&&k==cols-1;
            for(int m=0;m<9;++m){int64_t o=code16(),x=code16(); if(rng()%4==0){o=-x+R(-2,2);} o=cl(o,16);
                d.s_old[m]=o; d.s_data[m]=x; int64_t L=rne(I(o)*(w[b0]&65535),sh(b0,1,15)),Q=rne(I(x)*(w[b0+1]&65535),sh(b0+1,6,18));
                int64_t y=rne(L+Q,8); t8+=((L+Q)&255)==128; sat+=cl(y,16)!=y; e.want[m]=cl(y,16);
                int slot=split?m%3:9*b+m; if(slot<513) tot[slot]+=e.want[m]*e.want[m]; }
            q.push_back(e); cyc(); int gap=rng()%5?5:R(5,9); for(int g=0;g<gap;++g) cyc();
        }
        for(int g=0;g<40;++g) cyc(); check(q.empty()&&dn==1,"one sum_done");
        for(int s=0;s<std::min(513,split?3:9*blocks);++s){ d.rd_valid=1;d.rd_row=s/3;d.rd_bank=s%3;step_silu();c.rising();d.rd_valid=0;d.rd_bank=0;step_silu(); check(int64_t(d.rd_sum)==tot[s],"total slot "+std::to_string(s)); }
    }
    check(t8&&sat,"residual coverage"); std::cout<<"PASS residual "<<n<<" ties256 "<<t8<<" saturated "<<sat<<std::endl;
}
void ffn(int items){
    struct It{uint64_t at;bool gate;array<int,9> x,sg;array<int,3> M,s;}; std::deque<It> todo; std::deque<Res> q; uint64_t t=c.edge+20,n=0,tie=0,sat=0;
    std::deque<std::pair<uint64_t,array<int,3>>> prods;
    for(int i=0;i<items;++i){It it; it.at=t; it.gate=rng()%2; for(int m=0;m<9;++m){int k=rng()%5; it.x[m]=k==0?-2048:k==1?2047:R(-2048,2047); k=rng()%5; it.sg[m]=k==0?-2048:k==1?2047:k==2?R(-64,63)*32:R(-2048,2047);}
        for(int g=0;g<3;++g){it.M[g]=rng()%3?R(32768,65535):32768; it.s[g]=R(20,27);} if(!it.gate) prods.push_back({t-10,{(it.s[0]-20)<<16|it.M[0],(it.s[1]-20)<<16|it.M[1],(it.s[2]-20)<<16|it.M[2]}}); todo.push_back(it); t+=rng()%4?6:R(6,11);}
    while(!todo.empty()||!q.empty()){
        d.s_valid=0; d.p_valid=0;
        if(!prods.empty()&&prods.front().first==c.edge){d.p_valid=1; for(int g=0;g<3;++g) d.p_data[g]=prods.front().second[g]; prods.pop_front();}
        if(!todo.empty()&&todo.front().at==c.edge){auto it=todo.front(); todo.pop_front(); d.s_valid=1; d.s_op=it.gate?12:13; d.s_col=n; Res e{c.edge+d.b_lat+13,{}};
            for(int m=0;m<9;++m){d.s_data[m]=it.x[m]; d.s_old[m]=it.sg[m]; if(it.gate) e.want[m]=sx(silu_f((it.x[m]&4095)^2048),12); else {I p=I(it.x[m])*it.sg[m]*it.M[m/3]; int s=it.s[m/3]; I a=p<0?-p:p; tie+=(a&((I(1)<<s)-1))==(I(1)<<(s-1)); int64_t y=rne(p,s); sat+=cl(y,12)!=y; e.want[m]=cl(y,12);} } q.push_back(e);}
        step_silu(); check(bool(d.f_valid)==(!q.empty()&&q.front().when==c.edge),"ffn latency");
        if(d.f_valid){for(int m=0;m<9;++m) check(int16_t(d.f_data[m])==q.front().want[m],"FFN lane "+std::to_string(m)+" got "+std::to_string(int16_t(d.f_data[m]))+" want "+std::to_string(q.front().want[m])); q.pop_front(); n+=9;}
        c.rising();
    }
    check(tie&&sat,"ffn coverage"); std::cout<<"PASS ffn "<<n<<" ties "<<tie<<" saturated "<<sat<<std::endl;
}
void emb(int T){
    std::vector<uint32_t> sc(T); std::vector<int64_t> tot(T); for(auto&x:sc) x=uint32_t(R(15,18))<<25|(rng()%3?R(32768,65535):32768);
    auto val=[&](int t,int k){return sx((t*7919+k*k*31+k*5)&255,8);};
    std::deque<int64_t> want,sums; for(int t=0;t<T;++t){int64_t s=0; for(int k=0;k<576;++k){int64_t y=cl(rne(I(val(t,k))*(sc[t]&65535),sc[t]>>25),8); want.push_back(y); s+=y*y;} sums.push_back(s);}
    d.e_count=T; d.e_start=1; step_silu(); c.rising(); d.e_start=0; int rt=0; bool pend=false; int pk=0,pt=0; int wt=0,wk=0; bool fin=false;
    for(int i=0;i<T*900+100&&!fin;++i){ d.e_write_ready=rng()%7!=0; d.e_q_valid=pend; if(pend){d.e_q=val(pt,pk);d.e_scale=sc[pt];} step_silu(); pend=d.e_rd; if(pend){pk=d.e_rd_index;pt=rt; check(d.e_rd_slot==(rt&1),"slot"); if(pk==575)++rt;}
        if(d.e_wr&&d.e_write_ready){check(int16_t(d.e_wr_data)==want.front()&&d.e_wr_t==wt&&d.e_wr_k==wk,"emb value"); want.pop_front(); if(++wk==576){wk=0;++wt;}}
        if(d.e_total_valid){check(int64_t(d.e_total)==sums.front(),"emb total"); sums.pop_front();}
        fin=d.e_done; c.rising(); }
    check(fin&&want.empty()&&sums.empty(),"emb finish"); d.e_q_valid=0;
    std::cout<<"PASS emb T="<<T<<std::endl;
}
int main(){
    try{
        d.rst_n=0; for(int i=0;i<3;++i){c.settle();c.rising();} d.rst_n=1;
        lanes(corner_vectors(),4000);
        residual(30);
        ffn(20000);
        for(int T:{1,3,4,10}) emb(T);
        std::cout<<"PASS arithmetic"<<std::endl;
    }catch(const std::exception&e){std::cerr<<"FAIL "<<e.what()<<" edge "<<c.edge<<std::endl;return 1;}
}

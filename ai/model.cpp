// One learner. Dueling Double DQN. The fixed leaky recurrent encoder lives
// in the collector; replay stores the actual encoded state, never future data.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <random>
#include <cstring>
using namespace std;
namespace {
constexpr int N=128,H=128,A=40,O=A+1;
constexpr int B=(N+1)*H,C=B+(H+1)*H,P=C+(H+1)*O;
using Weights=array<float,P>;
struct State {Weights w,target,m,v,published; uint64_t step;};
State net,backup;
Weights grad,initial;
struct Cache { float h[H],z[H],q[O]; };
template<int I,int J>
void dense(const float *w,const float*x,float*y,bool relu){
    for(int j=0;j<J;j++,w+=I+1){
        float s=w[I];
        for(int i=0;i<I;i++)s+=w[i]*x[i];
        y[j]=relu?max(0.f,s):s;
    }
}
void forward(const Weights&w,const float*x,Cache&t){
    dense<N,H>(w.data(),x,t.h,true);
    dense<H,H>(&w[B],t.h,t.z,true);
    dense<H,O>(&w[C],t.z,t.q,false);
    float mu=0;
    for(int j=0;j<A;j++)mu+=t.q[j];
    for(int j=0;j<A;j++)t.q[j]+=t.q[A]-mu/A;
}
template<int I,int J>
void backward(int offset,const float*x,const float*dy,float*dx){
    for(int j=0;j<J;j++,offset+=I+1){
        if(!dy[j])continue;
        grad[offset+I]+=dy[j];
        for(int i=0;i<I;i++){
            grad[offset+i]+=dy[j]*x[i];
            if(dx && x[i]>0)dx[i]+=net.w[offset+i]*dy[j];
        }
    }
}
bool valid(const State&s){
    for(auto w:{&s.w,&s.target,&s.m,&s.v,&s.published})
        for(float f:*w)if(!isfinite(f)||abs(f)>1e6f)return false;
    for(float f:s.v)if(f<0)return false;
    return s.step<(1ull<<48);
}
}
extern "C" {
void init(unsigned seed){
    mt19937 gen(seed);
    net=State{};
    for(int i=0;i<P;i++)net.w[i]=uniform_real_distribution<float>(-.11f,.11f)(gen);
    initial=net.target=net.published=net.w;
}
int bytes(){return sizeof net;}
void snapshot(void*dst){memcpy(dst,&net,sizeof net);}
int restore(const void*src){
    memcpy(&backup,src,sizeof net);
    if(!valid(backup))return 0;
    net=backup;return 1;
}
void predict(const float*x,float*out,int fresh){
    Cache c;forward(fresh?initial:net.published,x,c);copy(c.q,c.q+O,out);
}
// Batch rows: state, action, scaled reward, bootstrap discount, next state.
float learn(const float*data,int count){
    if(count<1||count>128)return -1;
    grad.fill(0);float loss=0;
    for(int r=0;r<count;r++,data+=2*N+3){
        for(int i=0;i<2*N+3;i++)if(!isfinite(data[i])||abs(data[i])>1000)return -1;
        int a=int(data[N]);if(a<0||a>=A)return -1;
        Cache cur,on,tgt;
        forward(net.w,data,cur);
        forward(net.w,data+N+3,on);
        forward(net.target,data+N+3,tgt);
        int greedy=max_element(on.q,on.q+A)-on.q;
        float e=cur.q[a]-data[N+1]-data[N+2]*tgt.q[greedy];
        if(!isfinite(e))return -1;
        loss+=abs(e)<1?e*e*.5f:abs(e)-.5f;
        float d=clamp(e,-1.f,1.f)/count,dy[O],dz[H]={},dh[H]={};
        fill(dy,dy+A,-d/A);dy[a]+=d;dy[A]=d;
        backward<H,O>(C,cur.z,dy,dz);
        backward<H,H>(B,cur.h,dz,dh);
        backward<N,H>(0,data,dh,nullptr);
    }
    double norm=0;for(float g:grad)norm+=double(g)*g;
    if(!isfinite(norm))return -1;
    float scale=1/max(1.,sqrt(norm)/5);
    backup=net;
    auto t=++net.step;
    float lr=.00035*sqrt(1-pow(.999,t))/(1-pow(.9,t));
    for(int i=0;i<P;i++){
        float g=grad[i]*scale;
        net.m[i]=.9f*net.m[i]+.1f*g;
        net.v[i]=.999f*net.v[i]+.001f*g*g;
        net.w[i]-=lr*net.m[i]/(sqrt(net.v[i])+1e-8f);
    }
    if(!valid(net)){net=backup;return -1;}
    if(t%8==0)net.published=net.w;
    if(t%128==0)net.target=net.w;
    return loss/count;
}
}

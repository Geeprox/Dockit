// Precompute one transparent cumulus sprite. Runtime animation moves independent
// layers and lights the same volume at different times of day. No source images.
// c++ -O3 -std=c++17 script/cloud.cpp -o /tmp/dockit-cloud
// /tmp/dockit-cloud | ffmpeg -f rawvideo -pix_fmt rgba -s 1100x550 -i - -frames:v 1 Web/assets/cumulus.png
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <vector>
using namespace std;
constexpr int W=1100,H=550,N=64;
static float noiseField[N*N*N];
float rnd(){
    static uint32_t seed=315;
    seed=seed*1664525U+1013904223U;
    return (seed>>8)*(1.f/16777216);
}
inline float mix(float x,float y,float a){return x+a*(y-x);}
inline float curve(float t){return t*t*(3-2*t);}
inline float sample(int x,int y,int z){return noiseField[(x&63)+((y&63)<<6)+((z&63)<<12)];}
inline float noise(float x,float y,float z){
    int i=floor(x),j=floor(y),k=floor(z);
    float dx=curve(x-i),dy=curve(y-j),dz=curve(z-k);
    auto xy=[&](int q){
       return mix(mix(sample(i,j,q),sample(i+1,j,q),dx),
                  mix(sample(i,j+1,q),sample(i+1,j+1,q),dx),dy);
    };
    return mix(xy(k),xy(k+1),dz);
}
struct Puff {float x,y,z,r;};
vector<Puff> group={{0,.1f,0,.50f},{-.24f,.06f,.08f,.4f},{-.5f,-.09f,.05f,.34f},
 {-.79f,-.19f,.02f,.21f},{.36f,.03f,0,.38f},{.66f,-.13f,.02f,.26f},{.88f,-.19f,.10f,.17f}};
float density(float x,float y,float z,int levels){
    if(y<-.47f||y>.8f||fabs(x)>1.29f||fabs(z)>.78f)return 0;
    float distance=1;
    for(const Puff p:group){
        const float a=x-p.x,b=y-p.y,c=z-p.z;
        distance=min(distance,(a*a+b*b+c*c-p.r*p.r)/(p.r*2));
    }
    if(distance>.22f)return 0;
    float f=4.6f,m=.24f;
    for(int i=0;i<levels;++i){
        distance+=(noise(x*f+7,y*f+19,z*f+31)-.5f)*m;
        if(distance>m*.67f)return 0;
        f*=2.07f;m*=.55f;
    }
    return clamp(-distance*12.f,0.f,1.f)*curve(clamp((y+.46f)*7,0.f,1.f));
}
int main(){
    for(float &s:noiseField)s=rnd();
    for(int i=0;i<46;++i){
       Puff p=group[i%7];
       float angle=rnd()*6.283f,r=(.19f+.42f*rnd())*p.r;
       group.push_back({p.x+cos(angle)*(p.r-r*.47f),p.y+sin(angle)*(p.r-r*.42f),p.z+p.r*(rnd()-.86f),r});
    }
    vector<uint8_t> pixels(W*H*4);
    #pragma omp parallel for schedule(dynamic,4)
    for(int j=0;j<H;j++)for(int i=0;i<W;i++){
        float x=(i-W*.5f)*2.72f/W,y=.855f-j*2.72f/W;
        float accum=0,lit=0;
        uint32_t seed=uint32_t(j*W+i)*1664525U+1013904223U;
        float offset=((seed^(seed>>11))%100)*.00008f;
        for(float z=-.78f+offset;z<.78f&&accum<.997f;){
            float d=density(x,y,z,7);
            if(d<=.001f){z+=.016f;continue;}
            float od=0;
            for(float t=.01f,step=.015f;t<1.3f&&od<.53f;t+=step,step*=1.39f){
                od+=density(x+t*.63f,y+t*.66f,z+t*.48f,4)*step;
            }
            float a=(1-accum)*(1-exp(-d*.55f));
            float scatter=.78f*exp(-od*7)+.22f*exp(-od*1.7f);
            lit+=a*clamp(scatter+.16f*(y+.08f),0.f,1.f);accum+=a;
            z+=.009f;
        }
        if(accum<=.001f)continue;
        float L=clamp(lit/accum,0.f,1.f);
        int k=(j*W+i)*4;
        pixels[k]=min(255.f,89+212*L); pixels[k+1]=min(255.f,114+161*L);
        pixels[k+2]=min(255.f,164+91*L);
        pixels[k+3]=255*accum;
    }
    fwrite(pixels.data(),1,pixels.size(),stdout);
}

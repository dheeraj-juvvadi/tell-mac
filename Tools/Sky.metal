// An orthographic slice through three cloud banks, lit from the upper right.
#include <metal_stdlib>
using namespace metal;

float hash3(int3 v) {
    uint n = as_type<uint>(v.x) * 1664525u + as_type<uint>(v.y)*1013904223u + as_type<uint>(v.z)*374761393u;
    n ^= n >> 16; n *= 0x7feb352du; n ^= n >> 15; n *= 0x846ca68bu; n ^= n >> 16;
    return float(n) * (1.f/4294967296.f);
}
float noise3(float3 p) {
    int3 cell=int3(floor(p));
    float3 f=fract(p);
    f=f*f*(3.-2.*f);
    float base=mix(mix(hash3(cell),hash3(cell+int3(1,0,0)),f.x),
                   mix(hash3(cell+int3(0,1,0)),hash3(cell+int3(1,1,0)),f.x),f.y);
    cell.z++;
    return mix(base,mix(mix(hash3(cell),hash3(cell+int3(1,0,0)),f.x),
                        mix(hash3(cell+int3(0,1,0)),hash3(cell+int3(1,1,0)),f.x),f.y),f.z);
}
float roll(float3 p, int count) {
    float result=0, s=0.56;
    for(int i=0; i<count; i++) {
        result += s * (noise3(p)-0.5);
        p = float3(p.y*.8+p.z*.6,p.z*.8-p.y*.6,p.x)*2.09+float3(13.41,1.31,7.18);
        s *= 0.56;
    }
    return result;
}
float ball(float3 p, float3 center, float r, float height=1.f) {
    float3 a=p-center;
    a.y/=height;
    return r-length(a);
}
float cloud(float3 p, int levels) {
    float field=ball(p,float3(-.86,.73,.06),.40);
    field=max(field,ball(p,float3(-.68,.575,.025),.225));
    field=max(field,ball(p,float3(-.555,.59,.05),.155));
    field=max(field,ball(p,float3(-.49,.74,.175),.20));
    field=max(field,ball(p,float3(-.38,.775,-.04),.18));
    field=max(field,ball(p,float3(-.27,.86,.135),.147));
    field=max(field,ball(p,float3(-.12,1.055,.26),.264));
    field=max(field,ball(p,float3(-.585,1.1,-.09),.35));
    field=max(field,ball(p,float3(-.38,1.08,-.045),.25));
    field=max(field,ball(p,float3(.138,1.015,.05),.19));
    field=max(field,ball(p,float3(.3,.96,.265),.274));
    field=max(field,ball(p,float3(.48,.84,.08),.213));
    field=max(field,ball(p,float3(.68,.855,.23),.328));
    field=max(field,ball(p,float3(.814,.562,.022),.215));
    field=max(field,ball(p,float3(.66,.586,.07),.16));
    field=max(field,ball(p,float3(.435,.683,.25),.074));
    field=max(field,ball(p,float3(-.153,.813,.32),.095));
    field=max(field,ball(p,float3(.084,.875,.44),.07));
    if(field<-.145) return field;
    float3 q=p*7.16+float3(3.3,14.2,1.3);
    float n = roll(q,levels);
    return field+.285*n-.022;
}
float density(float3 p,int octaves) {
    return smoothstep(-.003,.033,cloud(p,octaves));
}
kernel void sky(texture2d<float,access::write> out [[texture(0)]],constant uint& offset [[buffer(0)]],uint2 id [[thread_position_in_grid]]) {
    id.y+=offset;
    float2 q=(float2(id)+.5)/float(out.get_height());
    q.x -= 0.8;
    float3 color=mix(float3(.105,.374,.788),float3(.67,.871,1.),pow(max(.001,q.y),1.08));
    color=mix(color,float3(.96,.92,.805),smoothstep(.63,.98,q.y)*.72);
    float streak=roll(float3(q.x*2.3,q.y*21.+q.x*2.,12.),6);
    color+=.11*max(.0,streak+.02);
    color+=float3(.074,.047,.012)*pow(saturate(q.x*.6+.47),2.);
    float3 veil=float3(0);
    float transmit=1;
    const float3 dir=normalize(float3(.74,-1.,-.32));
    float z=-.58+hash3(int3(int2(id),213))*.008;
    for(int j=0;j<170 && z<.72 && transmit>.003;j++){
        float3 p=float3(q,z);
        float d=cloud(p,8);
        if(d<-.008){z+=clamp(-d*.38,.007,.10);continue;}
        float dens=smoothstep(-.001,.035,d);
        float sun=0;
        float step=.009;
        float dist=.006;
        for(int k=0;k<8;k++){
            sun+=step*density(p+dir*dist,k<4?6:4);
            dist+=step;
            step*=1.57;
        }
        float exposure=exp(-sun*9.5);
        float rim=exp(-sun*50.);
        float3 low=mix(float3(.32,.47,.70),float3(.715,.813,.956),saturate(1.-q.y*.67+z*.5));
        float3 lit=mix(low,float3(.98,.97,.944),exposure)+rim*float3(.024,.021,.028);
        lit+=.042*(1.-dens)*exposure;
        lit+=.04*(noise3(p*23.)-.5);
        lit=mix(lit,float3(.86,.91,.98),saturate(z+.24)*.32);
        float alpha=1.-exp(-dens*.38);
        veil+=transmit*alpha*lit;
        transmit*=1.-alpha;
        z+=.008;
    }
    color=veil+transmit*color;
    color+=(hash3(int3(int2(id),504))-.5)*.015;
    out.write(float4(color,1),id);
}

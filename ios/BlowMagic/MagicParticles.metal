#include <metal_stdlib>
using namespace metal;
// Experimental per-fragment particle material, CPU positions retained.
inline half4 magicColor(float2 pos, float2 center, float radius, float kind, float phase, float opacity) {
float2 p=(pos-center)/max(radius,1.0);
float r=length(p); float angle=atan2(p.y,p.x);
float alpha=0.0; float3 rgb=float3(1.0);
if(kind<0.5){
 float wave=0.24*sin(p.x*4.0+phase)+0.12*p.x;
 float stripe=exp(-38.0*abs(p.y-wave))*exp(-1.8*p.x*p.x);
 float stripe2=exp(-55.0*abs(p.y-wave-0.27))*exp(-2.5*p.x*p.x);
 alpha=0.85*stripe+0.45*stripe2; rgb=float3(0.72,0.95,1.0);
}else if(kind<1.5){
 float rim=exp(-260.0*pow(abs(r-0.83),2.0));
 float fresnel=pow(clamp(r/0.85,0.0,1.0),6.0)*(1.0-smoothstep(0.81,0.88,r));
 float hi=exp(-20.0*length((p-float2(-0.33,-0.39))*float2(0.75,2.4)));
 float hi2=exp(-38.0*length(p-float2(0.43,0.37)));
 float arc=exp(-190.0*pow(abs(r-0.73),2.0))*pow(max(0.0,cos(angle+1.8)),12.0);
 rgb=0.56+0.44*cos(float3(0.0,2.1,4.2)+angle*2.0+5.0*r+phase);
 rgb=mix(rgb,float3(1.0),clamp(hi*4.0+hi2*2.0+arc*0.7,0.0,1.0));
 alpha=rim*0.69+fresnel*0.24+hi+hi2*0.5+arc*0.38+0.018*(1.0-smoothstep(0.65,0.83,r));
}else if(kind<2.5){
 float y=clamp((p.y+1.0)*0.5,0.0,1.0);
 float warp=0.17*sin(p.y*8.0+phase)+0.075*sin(p.y*17.0-phase)+0.035*sin(p.y*31.0+phase*2.0);
 float q=p.x+warp*(1.0-y*0.55);
 float taper=0.10+0.50*pow(y,0.7);
 float shell=1.0-smoothstep(0.36,1.0,length(float2(q/taper,(p.y+0.09)*1.12)));
 float eddy=0.50+0.25*sin(q*18.0+p.y*13.0-phase*2.0)+0.25*sin(q*31.0-p.y*22.0+phase);
 float tongue=shell*clamp(0.38+eddy*0.88,0.0,1.0);
 float core=exp(-8.0*pow(abs(q)/(taper+0.07),2.0)-6.0*pow(abs(p.y-0.20),2.0));
 float smoke=(1.0-smoothstep(0.35,0.96,length(float2((q+0.10*sin(phase))*1.5,p.y+0.28))))*(1.0-y)*0.24;
 float ember=exp(-95.0*length(p-float2(0.56*sin(phase*1.3),-0.62+0.12*cos(phase))))*0.9;
 rgb=mix(float3(0.20,0.14,0.12),float3(1.0,0.24,0.025),clamp(tongue*2.4+core,0.0,1.0));
 rgb=mix(rgb,float3(1.0,0.93,0.62),clamp(core*0.96+pow(tongue,3.0)*0.58+ember,0.0,1.0));
 alpha=clamp(tongue*0.92+core*0.64+smoke+ember,0.0,1.0);
}else if(kind<3.5){
 float theta=angle+phase*0.12;
 float ray=pow(abs(cos(theta*3.0)),75.0);
 float sector=theta+0.5235988-1.0471976*floor((theta+0.5235988)/1.0471976)-0.5235988;
 float2 iceP=float2(r*cos(sector),r*sin(sector));
 float branch=exp(-90.0*abs(abs(iceP.y)-(0.60-iceP.x)*0.68))*smoothstep(0.30,0.39,iceP.x)*(1.0-smoothstep(0.60,0.66,iceP.x));
 float branch2=exp(-100.0*abs(abs(iceP.y)-(0.83-iceP.x)*0.70))*smoothstep(0.56,0.64,iceP.x)*(1.0-smoothstep(0.83,0.88,iceP.x));
 float facet=exp(-80.0*abs(r-0.23))*pow(abs(cos(theta*6.0)),5.0);
 float frost=exp(-10.0*r*r)*0.12;
 float spark=exp(-85.0*abs(r-0.82))*pow(abs(cos(theta*3.0)),100.0)*(0.6+0.4*sin(phase*2.0));
 alpha=(ray*0.80+branch*0.66+branch2*0.60+facet*0.6+frost+spark)*(1.0-smoothstep(0.85,0.97,r));
 rgb=mix(float3(0.08,0.46,0.90),float3(0.96,1.0,1.0),clamp(ray+branch*0.8+branch2*0.65+spark+facet,0.0,1.0));
}else if(kind<4.5){
 float w=max(0.12,0.58*(p.y+0.95));
 float d=length(float2(p.x/w,(p.y-0.06)*1.12));
 float edge=exp(-40.0*pow(abs(d-0.84),2.0));
 float hi=exp(-22.0*length(p-float2(-0.18,0.13)));
 rgb=mix(float3(0.02,0.49,0.93),float3(0.86,1.0,1.0),clamp(edge+hi*3.0,0.0,1.0));
 alpha=(0.26+0.55*edge+hi)*(1.0-smoothstep(0.85,1.0,d));
}else{
 float x=p.x*cos(phase)-p.y*sin(phase); float y=p.x*sin(phase)+p.y*cos(phase);
 float w=0.32+0.15*abs(cos(phase*0.6));
 float d=length(float2(x/w,y/0.84)); float vein=exp(-45.0*abs(x+0.05*y*y));
 rgb=mix(float3(1.0,0.26,0.52),float3(1.0,0.93,0.96),clamp(0.45-0.35*y+vein*0.35,0.0,1.0));
 alpha=0.95*(1.0-smoothstep(0.83,1.0,d));
}
alpha=clamp(alpha*opacity*(1.0-smoothstep(0.92,1.0,max(abs(p.x),abs(p.y)))),0.0,1.0);
return half4(half3(clamp(rgb,0.0,1.0))*half(alpha),half(alpha));
}

[[ stitchable ]] half4 magicParticle(float2 pos,float2 center,float radius,float kind,float phase,float opacity) {
 return magicColor(pos,center,radius,kind,phase,opacity);
}
// No.023-E: one instanced quad per particle in a single offscreen render pass.
struct MagicInstance { float4 rect; float4 params; };
struct MagicVertexOut {
 float4 position [[position]];
 float2 local;
 float3 params [[flat]];
};
vertex MagicVertexOut magicBatchVertex(uint vid [[vertex_id]],uint iid [[instance_id]],constant MagicInstance* items [[buffer(0)]]) {
 const float2 corners[4]={float2(-1,-1),float2(1,-1),float2(-1,1),float2(1,1)};
 MagicInstance item=items[iid];float2 p=corners[vid];
 MagicVertexOut out;
 out.position=float4(item.rect.xy+p*item.rect.zw,0,1);
 out.local=float2(p.x,-p.y);
 out.params=item.params.xyz;
 return out;
}
fragment half4 magicBatchFragment(MagicVertexOut in [[stage_in]]) {
 // Radius 1: input local is already normalized, screen y points down.
 return magicColor(in.local,float2(0),1.0,in.params.x,in.params.y,in.params.z);
}

#include <metal_stdlib>
using namespace metal;
// Experimental per-fragment particle material, CPU positions retained.
[[ stitchable ]] half4 magicParticle(float2 pos, float2 center, float radius, float kind, float phase, float opacity) {
float2 p=(pos-center)/max(radius,1.0);
float r=length(p); float angle=atan2(p.y,p.x);
float alpha=0.0; float3 rgb=float3(1.0);
if(kind<0.5){
 float wave=0.24*sin(p.x*4.0+phase)+0.12*p.x;
 float stripe=exp(-38.0*abs(p.y-wave))*exp(-1.8*p.x*p.x);
 float stripe2=exp(-55.0*abs(p.y-wave-0.27))*exp(-2.5*p.x*p.x);
 alpha=0.85*stripe+0.45*stripe2; rgb=float3(0.72,0.95,1.0);
}else if(kind<1.5){
 float rim=exp(-90.0*pow(abs(r-0.81),2.0));
 float hi=exp(-35.0*length(p-float2(-0.35,-0.4)));
 rgb=0.55+0.45*cos(float3(0.0,2.1,4.2)+angle*2.0+phase);
 rgb=mix(rgb,float3(1.0),clamp(hi*3.0,0.0,1.0));
 alpha=rim*0.7+hi+0.08*(1.0-smoothstep(0.65,0.82,r));
}else if(kind<2.5){
 float q=p.x+0.19*sin(p.y*8.0+phase)+0.08*sin(p.y*17.0-phase);
 float taper=0.40+0.23*(p.y+0.6);
 float v=length(float2(q/max(taper,0.15), (p.y+0.05)*0.92));
 float heat=1.0-smoothstep(0.1,1.0,v);
 rgb=mix(float3(1.0,0.12,0.015),float3(1.0,0.95,0.65),heat);
 alpha=heat*0.93;
}else if(kind<3.5){
 float ray=pow(abs(cos(angle*3.0+phase*0.12)),35.0);
 float branches=exp(-90.0*pow(abs(r-0.49),2.0))*pow(abs(cos(angle*6.0)),12.0);
 alpha=(ray*0.85+branches*0.55)*(1.0-smoothstep(0.75,0.97,r));
 rgb=mix(float3(0.17,0.68,1.0),float3(0.94,1.0,1.0),ray);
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

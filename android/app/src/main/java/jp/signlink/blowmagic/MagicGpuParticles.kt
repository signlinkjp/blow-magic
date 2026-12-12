package jp.signlink.blowmagic

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RuntimeShader
import android.os.Build
import androidx.annotation.RequiresApi

// No.023-C: debug preview only; retain Canvas snapshot path until parity is verified.
@RequiresApi(33)
internal class MagicGpuParticles {
    private val shader=RuntimeShader(SOURCE)
    private val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply { shader=this@MagicGpuParticles.shader }
    fun draw(canvas:Canvas,x:Float,y:Float,r:Float,kind:Int,phase:Float,opacity:Float) {
        shader.setFloatUniform("center",x,y)
        shader.setFloatUniform("radius",r)
        shader.setFloatUniform("kind",kind.toFloat())
        shader.setFloatUniform("phase",phase)
        shader.setFloatUniform("opacity",opacity)
        canvas.drawRect(x-r,y-r,x+r,y+r,paint)
    }
    companion object {
        fun create():MagicGpuParticles? = if(Build.VERSION.SDK_INT>=33) runCatching { MagicGpuParticles() }.getOrNull() else null
        private const val SOURCE="""
uniform float2 center;
uniform float radius;
uniform float kind;
uniform float phase;
uniform float opacity;
half4 main(float2 pos) {
float2 p=(pos-center)/max(radius,1.0);
float r=length(p); float angle=atan(p.y,p.x);
float alpha=0.0; float3 rgb=float3(1.0);
if(kind<0.5){
 float wave=0.24*sin(p.x*4.0+phase)+0.12*p.x;
 float stripe=exp(-38.0*abs(p.y-wave))*exp(-1.8*p.x*p.x);
 float stripe2=exp(-55.0*abs(p.y-wave-0.27))*exp(-2.5*p.x*p.x);
 alpha=0.85*stripe+0.45*stripe2; rgb=float3(0.72,0.95,1.0);
}else if(kind<1.5){
 float rim=exp(-180.0*pow(abs(r-0.83),2.0));
 float fresnel=pow(clamp(r/0.85,0.0,1.0),5.0)*(1.0-smoothstep(0.81,0.88,r));
 float hi=exp(-30.0*length((p-float2(-0.33,-0.39))*float2(1.0,1.8)));
 float hi2=exp(-38.0*length(p-float2(0.43,0.37)));
 rgb=0.56+0.44*cos(float3(0.0,2.1,4.2)+angle*2.0+3.0*r+phase);
 rgb=mix(rgb,float3(1.0),clamp(hi*4.0+hi2*2.0,0.0,1.0));
 alpha=rim*0.76+fresnel*0.32+hi+hi2*0.5+0.025*(1.0-smoothstep(0.65,0.83,r));
}else if(kind<2.5){
 float q=p.x+0.17*sin(p.y*8.0+phase)+0.09*sin(p.y*17.0-phase)+0.035*sin(p.y*33.0+phase*2.0);
 float taper=max(0.12,0.36+0.29*(p.y+0.45));
 float v=length(float2(q/taper,(p.y+0.06)*0.95));
 float heat=1.0-smoothstep(0.06,0.90,v);
 float plume=(1.0-smoothstep(0.42,1.04,length(float2(q*1.5,p.y))))*0.25;
 float streak=pow(max(0.0,cos(q*23.0+p.y*9.0+phase)),7.0)*heat;
 rgb=mix(float3(0.85,0.075,0.008),float3(1.0,0.67,0.10),smoothstep(0.0,0.65,heat));
 rgb=mix(rgb,float3(1.0,0.98,0.78),clamp(pow(heat,3.0)+streak*0.32,0.0,1.0));
 alpha=clamp(heat*0.94+plume,0.0,1.0);
}else if(kind<3.5){
 float theta=angle+phase*0.12;
 float ray=pow(abs(cos(theta*3.0)),55.0);
 float sector=theta+0.5235988-1.0471976*floor((theta+0.5235988)/1.0471976)-0.5235988;
 float2 iceP=float2(r*cos(sector),r*sin(sector));
 float branch=exp(-70.0*abs(abs(iceP.y)-(0.60-iceP.x)*0.68))*smoothstep(0.31,0.39,iceP.x)*(1.0-smoothstep(0.60,0.66,iceP.x));
 float branch2=exp(-85.0*abs(abs(iceP.y)-(0.83-iceP.x)*0.70))*smoothstep(0.56,0.64,iceP.x)*(1.0-smoothstep(0.83,0.88,iceP.x));
 float glow=exp(-9.0*r*r)*0.16;
 alpha=(ray*0.88+branch*0.72+branch2*0.62+glow)*(1.0-smoothstep(0.82,0.96,r));
 rgb=mix(float3(0.13,0.55,0.98),float3(0.94,1.0,1.0),clamp(ray+branch*0.8+branch2*0.65,0.0,1.0));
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
"""
    }
}

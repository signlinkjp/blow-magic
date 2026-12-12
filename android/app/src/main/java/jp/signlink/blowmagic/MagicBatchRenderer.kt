package jp.signlink.blowmagic

import android.graphics.Bitmap
import android.opengl.EGL14.*
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES30.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// Debug-only ES3 offscreen batch. Owns a private context and pbuffer, never terminates
// the shared EGL display. All calls must remain on the same UI thread.
internal class MagicBatchRenderer private constructor():AutoCloseable {
    data class Particle(val x:Float,val y:Float,val extent:Float,val kind:Float,val phase:Float,val opacity:Float)
    private var display:EGLDisplay=EGL_NO_DISPLAY
    private var context:EGLContext=EGL_NO_CONTEXT
    private var surface:EGLSurface=EGL_NO_SURFACE
    private var config:EGLConfig?=null
    private var program=0
    private var vao=0
    private var vbo=0
    private var w=0
    private var h=0
    private var closed=false
    private var frameCount=0
    private var pixels:ByteBuffer?=null
    private var rows:ByteBuffer?=null
    private var row=ByteArray(0)
    private val instanceBytes=ByteBuffer.allocateDirect(160*32).order(ByteOrder.nativeOrder())
    private data class Current(val d:EGLDisplay,val c:EGLContext,val draw:EGLSurface,val read:EGLSurface)
    private fun save()=Current(eglGetCurrentDisplay(),eglGetCurrentContext(),eglGetCurrentSurface(EGL_DRAW),eglGetCurrentSurface(EGL_READ))
    private fun restore(old:Current) {
        if(old.d==EGL_NO_DISPLAY || old.c==EGL_NO_CONTEXT) eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT)
        else eglMakeCurrent(old.d,old.draw,old.read,old.c)
    }
    private fun initDisplay() {
        if(display!=EGL_NO_DISPLAY)return
        display=eglGetDisplay(EGL_DEFAULT_DISPLAY);require(display!=EGL_NO_DISPLAY)
        val vers=IntArray(2);require(eglInitialize(display,vers,0,vers,1))
        val configs=arrayOfNulls<EGLConfig>(1);val n=IntArray(1)
        val attrs=intArrayOf(EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_RENDERABLE_TYPE,0x40,EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE)
        require(eglChooseConfig(display,attrs,0,configs,0,1,n,0)&&n[0]>0)
        config=configs[0] ?: error("EGL config")
        context=eglCreateContext(display,config,EGL_NO_CONTEXT,intArrayOf(EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE),0)
        require(context!=EGL_NO_CONTEXT)
    }
    private fun setup(width:Int,height:Int) {
        initDisplay()
        if(surface==EGL_NO_SURFACE || width!=w || height!=h){
            if(surface!=EGL_NO_SURFACE)eglDestroySurface(display,surface)
            surface=eglCreatePbufferSurface(display,config,intArrayOf(EGL_WIDTH,width,EGL_HEIGHT,height,EGL_NONE),0)
            require(surface!=EGL_NO_SURFACE)
            w=width;h=height;pixels=ByteBuffer.allocateDirect(w*h*4);rows=ByteBuffer.allocateDirect(w*h*4);row=ByteArray(w*4)
        }
        require(eglMakeCurrent(display,surface,surface,context))
        if(program!=0)return
        fun compile(type:Int,source:String):Int {
            val id=glCreateShader(type);glShaderSource(id,source);glCompileShader(id)
            val ok=IntArray(1);glGetShaderiv(id,GL_COMPILE_STATUS,ok,0)
            if(ok[0]==0){val log=glGetShaderInfoLog(id);glDeleteShader(id);error(log)}
            return id
        }
        val vs=compile(GL_VERTEX_SHADER,VERTEX)
        val fs=try{compile(GL_FRAGMENT_SHADER,FRAGMENT)}catch(e:Exception){glDeleteShader(vs);throw e}
        val p=glCreateProgram();glAttachShader(p,vs);glAttachShader(p,fs);glLinkProgram(p);glDeleteShader(vs);glDeleteShader(fs)
        val ok=IntArray(1);glGetProgramiv(p,GL_LINK_STATUS,ok,0)
        if(ok[0]==0){val log=glGetProgramInfoLog(p);glDeleteProgram(p);error(log)}
        program=p
        val ids=IntArray(1);glGenVertexArrays(1,ids,0);vao=ids[0];glBindVertexArray(vao)
        glGenBuffers(1,ids,0);vbo=ids[0];glBindBuffer(GL_ARRAY_BUFFER,vbo)
        glBufferData(GL_ARRAY_BUFFER,160*32,null,GL_STREAM_DRAW)
        glEnableVertexAttribArray(0);glVertexAttribPointer(0,4,GL_FLOAT,false,32,0);glVertexAttribDivisor(0,1)
        glEnableVertexAttribArray(1);glVertexAttribPointer(1,4,GL_FLOAT,false,32,16);glVertexAttribDivisor(1,1)
    }
    fun render(items:List<Particle>,viewWidth:Int,viewHeight:Int):Bitmap? {
        if(closed || viewWidth<=1 || viewHeight<=1 || items.size>160 || items.any{!it.x.isFinite()||!it.y.isFinite()||!it.extent.isFinite()||it.extent<=0||it.extent>4096||!it.kind.isFinite()||it.kind !in 0f..5f||!it.phase.isFinite()||!it.opacity.isFinite()})return null
        val s=min(1f,960f/max(viewWidth,viewHeight))
        val old=save()
        return try{
            setup(max(1,(viewWidth*s).roundToInt()),max(1,(viewHeight*s).roundToInt()))
            glViewport(0,0,w,h);glDisable(GL_DEPTH_TEST);glEnable(GL_BLEND);glBlendFunc(GL_ONE,GL_ONE_MINUS_SRC_ALPHA)
            glClearColor(0f,0f,0f,0f);glClear(GL_COLOR_BUFFER_BIT);glUseProgram(program);glBindVertexArray(vao);glBindBuffer(GL_ARRAY_BUFFER,vbo)
            instanceBytes.clear()
            for(p in items){
                instanceBytes.putFloat(2*p.x/viewWidth-1).putFloat(1-2*p.y/viewHeight).putFloat(2*p.extent/viewWidth).putFloat(2*p.extent/viewHeight)
                instanceBytes.putFloat(p.kind).putFloat(p.phase).putFloat(p.opacity.coerceIn(0f,1f)).putFloat(0f)
            }
            instanceBytes.flip()
            if(items.isNotEmpty()){glBufferSubData(GL_ARRAY_BUFFER,items.size*32,instanceBytes);glDrawArraysInstanced(GL_TRIANGLE_STRIP,0,4,items.size)}
            val raw=pixels!!;raw.clear();glReadPixels(0,0,w,h,GL_RGBA,GL_UNSIGNED_BYTE,raw)
            require(glGetError()==GL_NO_ERROR)
            val flipped=rows!!;flipped.clear()
            for(y in h-1 downTo 0){raw.position(y*w*4);raw.get(row);flipped.put(row)}
            flipped.flip()
            val bitmap=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888).apply{copyPixelsFromBuffer(flipped)}
            frameCount++
            if(frameCount==1 || frameCount%120==0)android.util.Log.i("MagicBatch","MAGIC_BATCH_FRAME backend=es3 n=$frameCount particles=${items.size} size=${w}x$h")
            bitmap
        }catch(e:Exception){android.util.Log.e("MagicBatch","ES3 batch failed",e);null}
        finally{if(display!=EGL_NO_DISPLAY)restore(old)}
    }
    override fun close(){
        if(closed)return;closed=true
        if(display==EGL_NO_DISPLAY)return
        val old=save()
        try{
            if(context!=EGL_NO_CONTEXT && surface!=EGL_NO_SURFACE && eglMakeCurrent(display,surface,surface,context)){
                if(vbo!=0)glDeleteBuffers(1,intArrayOf(vbo),0)
                if(vao!=0)glDeleteVertexArrays(1,intArrayOf(vao),0)
                if(program!=0)glDeleteProgram(program)
            }
        }finally{
            restore(old)
            if(surface!=EGL_NO_SURFACE)eglDestroySurface(display,surface)
            if(context!=EGL_NO_CONTEXT)eglDestroyContext(display,context)
            pixels=null;rows=null
        }
    }
    companion object {
        fun create()=MagicBatchRenderer()
        private const val VERTEX="""#version 300 es
precision highp float;
layout(location=0) in vec4 rect;
layout(location=1) in vec4 params;
out vec2 p;
flat out float kind;flat out float phase;flat out float opacity;
void main(){
 vec2 corner=vec2((gl_VertexID & 1)==0?-1.0:1.0,(gl_VertexID & 2)==0?-1.0:1.0);
 p=vec2(corner.x,-corner.y);kind=params.x;phase=params.y;opacity=params.z;
 gl_Position=vec4(rect.xy+corner*rect.zw,0,1);
}
"""
        private const val FRAGMENT="""#version 300 es
precision highp float;
in vec2 p;flat in float kind;flat in float phase;flat in float opacity;out vec4 color;
void main(){
float r=length(p); float angle=atan(p.y,p.x);
float alpha=0.0; vec3 rgb=vec3(1.0);
if(kind<0.5){
 float wave=0.24*sin(p.x*4.0+phase)+0.12*p.x;
 float stripe=exp(-38.0*abs(p.y-wave))*exp(-1.8*p.x*p.x);
 float stripe2=exp(-55.0*abs(p.y-wave-0.27))*exp(-2.5*p.x*p.x);
 alpha=0.85*stripe+0.45*stripe2; rgb=vec3(0.72,0.95,1.0);
}else if(kind<1.5){
 float rim=exp(-260.0*pow(abs(r-0.83),2.0));
 float fresnel=pow(clamp(r/0.85,0.0,1.0),6.0)*(1.0-smoothstep(0.81,0.88,r));
 float hi=exp(-20.0*length((p-vec2(-0.33,-0.39))*vec2(0.75,2.4)));
 float hi2=exp(-38.0*length(p-vec2(0.43,0.37)));
 float arc=exp(-190.0*pow(abs(r-0.73),2.0))*pow(max(0.0,cos(angle+1.8)),12.0);
 rgb=0.56+0.44*cos(vec3(0.0,2.1,4.2)+angle*2.0+5.0*r+phase);
 rgb=mix(rgb,vec3(1.0),clamp(hi*4.0+hi2*2.0+arc*0.7,0.0,1.0));
 alpha=rim*0.69+fresnel*0.24+hi+hi2*0.5+arc*0.38+0.018*(1.0-smoothstep(0.65,0.83,r));
}else if(kind<2.5){
 float y=clamp((p.y+1.0)*0.5,0.0,1.0);
 float warp=0.17*sin(p.y*8.0+phase)+0.075*sin(p.y*17.0-phase)+0.035*sin(p.y*31.0+phase*2.0);
 float q=p.x+warp*(1.0-y*0.55);
 float taper=0.10+0.50*pow(y,0.7);
 float shell=1.0-smoothstep(0.36,1.0,length(vec2(q/taper,(p.y+0.09)*1.12)));
 float eddy=0.50+0.25*sin(q*18.0+p.y*13.0-phase*2.0)+0.25*sin(q*31.0-p.y*22.0+phase);
 float tongue=shell*clamp(0.38+eddy*0.88,0.0,1.0);
 float core=exp(-8.0*pow(abs(q)/(taper+0.07),2.0)-6.0*pow(abs(p.y-0.20),2.0));
 float smoke=(1.0-smoothstep(0.35,0.96,length(vec2((q+0.10*sin(phase))*1.5,p.y+0.28))))*(1.0-y)*0.24;
 float ember=exp(-95.0*length(p-vec2(0.56*sin(phase*1.3),-0.62+0.12*cos(phase))))*0.9;
 rgb=mix(vec3(0.20,0.14,0.12),vec3(1.0,0.24,0.025),clamp(tongue*2.4+core,0.0,1.0));
 rgb=mix(rgb,vec3(1.0,0.93,0.62),clamp(core*0.96+pow(tongue,3.0)*0.58+ember,0.0,1.0));
 alpha=clamp(tongue*0.92+core*0.64+smoke+ember,0.0,1.0);
}else if(kind<3.5){
 float theta=angle+phase*0.12;
 float ray=pow(abs(cos(theta*3.0)),75.0);
 float sector=theta+0.5235988-1.0471976*floor((theta+0.5235988)/1.0471976)-0.5235988;
 vec2 iceP=vec2(r*cos(sector),r*sin(sector));
 float branch=exp(-90.0*abs(abs(iceP.y)-(0.60-iceP.x)*0.68))*smoothstep(0.30,0.39,iceP.x)*(1.0-smoothstep(0.60,0.66,iceP.x));
 float branch2=exp(-100.0*abs(abs(iceP.y)-(0.83-iceP.x)*0.70))*smoothstep(0.56,0.64,iceP.x)*(1.0-smoothstep(0.83,0.88,iceP.x));
 float facet=exp(-80.0*abs(r-0.23))*pow(abs(cos(theta*6.0)),5.0);
 float frost=exp(-10.0*r*r)*0.12;
 float spark=exp(-85.0*abs(r-0.82))*pow(abs(cos(theta*3.0)),100.0)*(0.6+0.4*sin(phase*2.0));
 alpha=(ray*0.80+branch*0.66+branch2*0.60+facet*0.6+frost+spark)*(1.0-smoothstep(0.85,0.97,r));
 rgb=mix(vec3(0.08,0.46,0.90),vec3(0.96,1.0,1.0),clamp(ray+branch*0.8+branch2*0.65+spark+facet,0.0,1.0));
}else if(kind<4.5){
 float w=max(0.12,0.58*(p.y+0.95));
 float d=length(vec2(p.x/w,(p.y-0.06)*1.12));
 float edge=exp(-40.0*pow(abs(d-0.84),2.0));
 float hi=exp(-22.0*length(p-vec2(-0.18,0.13)));
 rgb=mix(vec3(0.02,0.49,0.93),vec3(0.86,1.0,1.0),clamp(edge+hi*3.0,0.0,1.0));
 alpha=(0.26+0.55*edge+hi)*(1.0-smoothstep(0.85,1.0,d));
}else{
 float x=p.x*cos(phase)-p.y*sin(phase); float y=p.x*sin(phase)+p.y*cos(phase);
 float w=0.32+0.15*abs(cos(phase*0.6));
 float d=length(vec2(x/w,y/0.84)); float vein=exp(-45.0*abs(x+0.05*y*y));
 rgb=mix(vec3(1.0,0.26,0.52),vec3(1.0,0.93,0.96),clamp(0.45-0.35*y+vein*0.35,0.0,1.0));
 alpha=0.95*(1.0-smoothstep(0.83,1.0,d));
}
alpha=clamp(alpha*opacity*(1.0-smoothstep(0.92,1.0,max(abs(p.x),abs(p.y)))),0.0,1.0);
color=vec4(clamp(rgb,0.0,1.0)*alpha,alpha);
}
"""
    }
}

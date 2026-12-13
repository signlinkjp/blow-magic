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
    private var slowFrames=0
    private var edgeLimit=960f
    private var budgetExhausted=false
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
    /** Last frame's CPU time for the whole batch call (sim upload + draw + readback + flip), in microseconds. */
    var lastMicros:Long=0
        private set
    /** Draw calls issued by the last frame: one instanced draw for every particle. */
    var lastDrawCalls:Int=0
        private set
    fun render(items:List<Particle>,viewWidth:Int,viewHeight:Int):Bitmap? {
        if(closed || viewWidth<=1 || viewHeight<=1 || items.size>160 || items.any{!it.x.isFinite()||!it.y.isFinite()||!it.extent.isFinite()||it.extent<=0||it.extent>4096||!it.kind.isFinite()||it.kind !in 0f..5f||!it.phase.isFinite()||!it.opacity.isFinite()})return null
        val started=System.nanoTime()
        lastDrawCalls=if(items.isEmpty())0 else 1
        if(budgetExhausted)return null
        val s=min(1f,edgeLimit/max(viewWidth,viewHeight))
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
            // No.023-F: the offset argument was items.size*32, which wrote past the live range
            // and raised GL_INVALID_VALUE for a full particle set. Upload from the buffer start.
            if(items.isNotEmpty()){glBufferSubData(GL_ARRAY_BUFFER,0,instanceBytes.limit(),instanceBytes);glDrawArraysInstanced(GL_TRIANGLE_STRIP,0,4,items.size)}
            val raw=pixels!!;raw.clear();glReadPixels(0,0,w,h,GL_RGBA,GL_UNSIGNED_BYTE,raw)
            require(glGetError()==GL_NO_ERROR)
            val flipped=rows!!;flipped.clear()
            for(y in h-1 downTo 0){raw.position(y*w*4);raw.get(row);flipped.put(row)}
            flipped.flip()
            val bitmap=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888).apply{copyPixelsFromBuffer(flipped)}
            frameCount++
            lastMicros=(System.nanoTime()-started)/1000
            slowFrames=if(lastMicros>25000)slowFrames+1 else 0
            if(slowFrames>=6){slowFrames=0;if(edgeLimit>640f){edgeLimit=640f;android.util.Log.i("MagicBatch","MAGIC_BATCH_BUDGET backend=es3 edge=640")}else{budgetExhausted=true;android.util.Log.w("MagicBatch","MAGIC_BATCH_BUDGET backend=es3 fallback")}}
            if(frameCount==1 || frameCount%120==0)android.util.Log.i("MagicBatch","MAGIC_BATCH_FRAME backend=es3 n=$frameCount particles=${items.size} size=${w}x$h drawcalls=1 cpu_us=$lastMicros")
            bitmap
        }catch(e:Exception){lastDrawCalls=0;android.util.Log.e("MagicBatch","ES3 batch failed",e);null}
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
// >>> MAGIC-HELPERS
// No.023-F shared helpers. Value noise + fBm give every effect a broken,
// volumetric silhouette instead of a flat sprite.
float mhash(vec2 q){ return fract(sin(dot(q,vec2(127.1,311.7)))*43758.5453123); }
float mnoise(vec2 q){
 vec2 i=floor(q); vec2 f=fract(q); vec2 u=f*f*(3.0-2.0*f);
 float a=mhash(i), b=mhash(i+vec2(1.0,0.0)), c=mhash(i+vec2(0.0,1.0)), d=mhash(i+vec2(1.0,1.0));
 return mix(mix(a,b,u.x),mix(c,d,u.x),u.y);
}
float mfbm(vec2 q){
 return 0.56*mnoise(q)+0.28*mnoise(q*2.03+vec2(5.1,1.7))+0.16*mnoise(q*4.11+vec2(2.3,9.2));
}
// <<< MAGIC-HELPERS
void main(){
// >>> MAGIC-BODY
// kind: 0 wind, 1 bubble, 2 fire, 3 ice, 4 water, 5 petals.
float r=length(p);
float angle=atan(p.y,p.x);
float age=clamp(1.0-opacity,0.0,1.0);
float alpha=0.0; vec3 rgb=vec3(1.0);
if(kind<0.5){
 // WIND: three tapered strands plus a thin haze so the ribbon reads as moving air.
 float wav=0.26*sin(p.x*4.6-phase*1.7)+0.10*sin(p.x*10.0+phase*2.4);
 float s1=exp(-70.0*pow(abs(p.y-wav),2.0));
 float s2=exp(-95.0*pow(abs(p.y-wav-0.30),2.0))*0.62;
 float s3=exp(-130.0*pow(abs(p.y-wav+0.27),2.0))*0.40;
 float taper=1.0-smoothstep(0.55,1.0,abs(p.x));
 float haze=exp(-1.5*p.x*p.x)*exp(-3.2*p.y*p.y)*0.10;
 float fil=pow(max(0.0,sin(p.x*24.0+p.y*11.0+phase*3.0)),10.0)*exp(-2.4*p.y*p.y)*0.30;
 float flutter=0.78+0.22*sin(p.x*9.0-phase*2.0);
 float fine=exp(-160.0*pow(abs(p.y-wav-0.10),2.0))*taper;
 // No.026-D: a faint leading edge marks where the gust is going; the strand cores carry less
 // alpha so the air stays see-through instead of turning into a white band.
 float lead=exp(-5.0*pow(p.x-0.68,2.0))*taper*0.16;
 alpha=(s1*0.60+s2*0.38+s3*0.26+haze+fil*0.46+lead)*taper*flutter+fine*0.10;
 rgb=mix(vec3(0.45,0.85,1.0),vec3(0.92,0.99,1.0),clamp(s1*0.95+s3*0.5,0.0,1.0));
}else if(kind<1.5){
 // BUBBLE: thin film, iridescent rim, twin highlights, faint transmission of the camera.
 float rim=exp(-150.0*pow(abs(r-0.86),2.0));
 float fres=pow(clamp(r/0.90,0.0,1.0),5.0)*(1.0-smoothstep(0.84,0.92,r));
 float hi=exp(-26.0*length((p-vec2(-0.32,-0.38))*vec2(0.85,2.2)));
 float hi2=exp(-42.0*length(p-vec2(0.44,0.36)));
 float arc=exp(-160.0*pow(abs(r-0.74),2.0))*pow(max(0.0,cos(angle+1.9)),10.0);
 float body=1.0-smoothstep(0.72,0.90,r);
 vec3 film=0.5+0.5*cos(vec3(0.0,2.1,4.2)+angle*2.0+phase*0.6+r*5.0);
 rgb=mix(film,vec3(1.0),clamp(hi*3.0+hi2*1.6+arc*0.9,0.0,1.0));
 // No.026-D: less fill and a lower secondary arc keep the film transparent, with a caustic
 // where the lens of the bubble would collect light.
 rgb=mix(rgb,vec3(0.78,0.94,1.0),body*0.15);
 float inner=exp(-110.0*pow(abs(r-0.66),2.0))*pow(max(0.0,cos(angle-2.6)),6.0);
 float caustic=exp(-46.0*length(p-vec2(0.16,0.44)))*0.30;
 float burst=smoothstep(0.82,0.96,age);
 float pop=exp(-230.0*pow(abs(r-(0.82+0.14*burst)),2.0))*burst;
 pop*=0.48+0.52*pow(max(0.0,cos(angle*5.0+phase)),4.0);
 alpha=(rim*0.82+fres*0.48+body*0.04+hi+hi2*0.62+arc*0.32+inner*0.20+caustic)*(1.0-burst*0.8)+pop*0.65;
}else if(kind<2.5){
 // FIRE: a tapered turbulent flame body with a hot base and a torn tip.
 // NOTE: p.y points DOWN (screen space in all three dialects), so up=1 is the tip.
 float up=clamp((0.95-p.y)/1.90,0.0,1.0);
 float lean=0.22*sin(phase*1.1+up*3.0);
 float wprof=(0.58*pow(1.0-up,0.50)+0.14)*(0.82+0.18*smoothstep(0.0,0.28,up));
 float dx=(p.x-lean*(0.22+0.78*up))/wprof;
 float n1=mfbm(vec2(dx*1.25+phase*0.5,up*2.5-phase*1.9));
 float n2=mnoise(vec2(dx*3.2-phase*0.8,up*6.0-phase*3.3));
 float body=1.0-smoothstep(0.30,1.02,abs(dx));
 float tear=smoothstep(0.08,0.60,0.86*n1+0.30*(1.0-abs(dx))+0.10*n2);
 float tipTop=0.58+0.36*(n1-0.5);
 float tip=1.0-smoothstep(tipTop-0.10,tipTop+0.16,up);
 // Two offset noise samples approximate layered optical depth, not true volume raymarching.
 float back=mnoise(vec2(dx*2.1+0.62,up*4.2-phase*2.1));
 float frontLayer=body*tear*tip*smoothstep(-0.03,0.09,up);
 float backLayer=body*tip*smoothstep(0.15,0.72,back)*smoothstep(0.02,0.14,up)*0.50;
 float density=1.0-(1.0-frontLayer)*(1.0-backLayer);
 // Thin hot filaments across the thicker core; use existing noise to avoid another fBm.
 float filament=pow(max(0.0,cos(dx*10.0+up*13.0-phase*4.0+n2*5.0)),8.0)*frontLayer*(1.0-up);
 float heat=clamp(density*(1.15-0.80*up)*(0.50+0.80*n2)+filament*0.20,0.0,1.0);
 float soot=density*smoothstep(0.40,0.86,up)*0.60;
 float smoke=exp(-3.5*pow(abs(dx),2.0))*smoothstep(0.48,0.72,up)*(1.0-smoothstep(0.83,0.99,up))*back*age*0.22;
 vec3 cSmoke=vec3(0.20,0.18,0.18);
 vec3 cSoot=vec3(0.46,0.08,0.02);
 vec3 cOrange=vec3(1.0,0.36,0.05);
 vec3 cAmber=vec3(1.0,0.78,0.26);
 vec3 cCore=vec3(1.0,0.97,0.88);
 rgb=mix(cSmoke,cSoot,smoothstep(0.02,0.14,heat));
 rgb=mix(rgb,cOrange,smoothstep(0.12,0.36,heat));
 rgb=mix(rgb,cAmber,smoothstep(0.34,0.60,heat));
 rgb=mix(rgb,cCore,smoothstep(0.74,1.06,heat));
 rgb=mix(rgb,vec3(0.30,0.20,0.14),soot*0.32);
 float ember=pow(max(0.0,mnoise(vec2(p.x*7.0,p.y*7.0-phase*9.0))),16.0)*(1.0-smoothstep(0.0,0.72,up))*1.7;
 rgb=mix(rgb,vec3(1.0,0.88,0.52),clamp(ember,0.0,1.0));
 rgb=mix(rgb,cSmoke,clamp(smoke*1.8,0.0,0.5));
 // No.026-D: a hot ring at the base roots the plume at the mouth instead of letting it float.
 float baseFlare=exp(-16.0*pow(up-0.05,2.0))*body*0.30;
 rgb=mix(rgb,vec3(1.0,0.93,0.80),clamp(baseFlare*1.6,0.0,1.0));
 alpha=clamp(density*0.72+ember*0.34+soot*0.10+smoke+baseFlare*0.35,0.0,1.0);
}else if(kind<3.5){
 // ICE: faceted hex crystal, bright six-ray core, branch sparkle, deep blue body.
 float sector=angle-1.0471976*floor(angle/1.0471976+0.5);
 float ray=pow(abs(cos(angle*3.0)),55.0);
 float facet=exp(-60.0*abs(r-0.26))*pow(abs(cos(angle*6.0)),4.0);
 vec2 hp=vec2(r*cos(sector),r*sin(sector));
 float hex=1.0-smoothstep(0.34,0.50,length(vec2(hp.x*1.0,hp.y*1.15)));
 float branch=exp(-80.0*abs(abs(hp.y)-(0.58-hp.x)*0.66))*smoothstep(0.26,0.36,hp.x)*(1.0-smoothstep(0.56,0.64,hp.x));
 float branch2=exp(-90.0*abs(abs(hp.y)-(0.80-hp.x)*0.68))*smoothstep(0.54,0.62,hp.x)*(1.0-smoothstep(0.80,0.86,hp.x));
 float frost=exp(-9.0*r*r)*0.10;
 float spark=exp(-70.0*abs(r-0.80))*pow(abs(cos(angle*3.0)),90.0)*(0.55+0.45*sin(phase*2.0));
 float facetBody=1.0-smoothstep(0.34,0.56,length(vec2(hp.x*1.0,hp.y*1.12)));
 float glint=exp(-100.0*abs(r-0.45))*pow(max(0.0,cos(angle*6.0-phase)),20.0);
 float bevel=exp(-80.0*abs(r-0.32))*pow(abs(cos(angle*3.0+0.4)),10.0);
 float shade=clamp(ray*0.95+facet*0.45+hex*((1.0-r)*1.1)+spark+glint*0.45+bevel*0.30,0.0,1.0);
 rgb=mix(vec3(0.05,0.38,0.88),vec3(0.92,1.0,1.0),shade);
 rgb=mix(rgb,vec3(0.72,0.95,1.0),hex*0.25*(1.0-r));
 // No.026-D: a translucent facet body plus one hard gloss streak give the crystal depth and
 // a wet, polished surface instead of six flat lines.
 float facetFill=hex*(1.0-smoothstep(0.30,0.52,length(hp)))*0.24;
 rgb=mix(rgb,vec3(0.30,0.72,1.0),facetFill);
 float gloss=exp(-130.0*abs(dot(hp,vec2(0.52,0.85))-0.10))*hex;
 rgb=mix(rgb,vec3(1.0),clamp(gloss,0.0,1.0));
 float edge=1.0-smoothstep(0.86,0.97,r);
 alpha=(ray*0.60+hex*0.46+facet*0.45+branch*0.50+branch2*0.40+facetBody*0.24+frost+spark*0.65+gloss*0.40)*edge;
}else if(kind<4.5){
 // WATER: teardrop with refracted body, hard specular, rim light and a thin tail.
 float w=max(0.16,0.40*(0.95+0.10*p.y));
 float d=length(vec2(p.x/w,(p.y+0.05)*1.02));
 float body=1.0-smoothstep(0.58,0.96,d);
 float rim=exp(-30.0*pow(abs(d-0.88),2.0));
 float hi=exp(-28.0*length(p-vec2(-0.14,0.18)));
 float refr=exp(-3.4*length(vec2(p.x+0.09,p.y-0.04)));
 rgb=mix(vec3(0.02,0.42,0.95),vec3(0.70,0.97,1.0),clamp(0.30+hi*2.2+rim*0.9+refr*0.55,0.0,1.0));
 alpha=body*0.55+rim*0.65+hi*1.05;
 float tail=exp(-80.0*pow(abs(p.x),2.0))*smoothstep(0.45,1.0,p.y)*0.34;
 rgb=mix(rgb,vec3(0.88,1.0,1.0),clamp(tail*2.0,0.0,1.0));
 float glint=exp(-60.0*length(p-vec2(0.12,-0.24)));
 rgb=mix(rgb,vec3(0.96,1.0,1.0),clamp(glint*2.0,0.0,1.0));
 // No.026-D: a thin bottom caustic and a lower body alpha keep a drop of water transparent.
 float caustic=exp(-42.0*length(p-vec2(0.20,0.46)))*0.26;
 rgb=mix(rgb,vec3(0.86,0.99,1.0),caustic);
 alpha=body*0.48+rim*0.65+hi*1.02+caustic*0.6;
 alpha+=tail+glint*0.40;
 alpha*=1.0-0.12*age;
}else{
 // PETALS: veined, curled petal; brighter face, darker curled edge, soft silhouette.
 float ca=cos(phase), sa=sin(phase);
 vec2 q=vec2(p.x*ca-p.y*sa,p.x*sa+p.y*ca);
 float w=0.34+0.12*abs(cos(phase*0.6));
 float d=length(vec2(q.x/w,q.y*0.88));
 float body=1.0-smoothstep(0.72,1.00,d);
 float vein=exp(-55.0*abs(q.x+0.06*q.y*q.y*2.0));
 float shade=0.50-0.34*q.y;
 float curl=smoothstep(0.62,1.0,abs(q.x)/max(w,0.05));
 rgb=mix(vec3(1.0,0.30,0.55),vec3(1.0,0.94,0.97),clamp(shade+vein*0.36,0.0,1.0));
 rgb=mix(rgb,vec3(0.66,0.08,0.28),curl*0.55);
 float sideVein=exp(-45.0*abs(abs(q.x)-0.17*(1.0-abs(q.y))))*body;
 rgb=mix(rgb,vec3(1.0,0.72,0.82),clamp(vein*0.18+sideVein*0.16,0.0,0.5));
 // No.026-D: a folded crease and a darkened rim shade the petal as it turns.
 float crease=exp(-70.0*abs(q.x+0.10*q.y))*body;
 float rimShade=smoothstep(0.80,1.0,d);
 rgb=mix(rgb,vec3(1.0,0.86,0.91),crease*0.10);
 rgb=mix(rgb,vec3(0.55,0.04,0.22),rimShade*0.35);
 alpha=body*(0.86+0.06*cos(phase*1.2));
}
alpha=clamp(alpha*opacity*(1.0-smoothstep(0.92,1.0,max(abs(p.x),abs(p.y)))),0.0,1.0);
// <<< MAGIC-BODY
color=vec4(clamp(rgb,0.0,1.0)*alpha,alpha);
}
"""
    }
}

package jp.signlink.blowmagic

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.graphics.Color
import android.opengl.GLES11Ext
import android.opengl.GLES20 as GL
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Bundle
import android.view.Gravity
import android.view.MotionEvent
import android.widget.*
import com.google.ar.core.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.atomic.AtomicReference
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.*

/** Optional experimental world-placement mode, independent from CameraX and normal capture. */
class ARPlacementActivity : Activity() {
    private lateinit var surface: GLSurfaceView
    private lateinit var renderer: WorldRenderer
    private lateinit var status: TextView
    private var session: Session? = null
    private var installRequested=false
    private var resumed=false
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        val root=FrameLayout(this)
        surface=GLSurfaceView(this)
        surface.setEGLContextClientVersion(2)
        surface.setEGLConfigChooser(8,8,8,8,24,0)
        surface.preserveEGLContextOnPause=true
        status=TextView(this).apply { text="床にカメラを向け、ゆっくり動かしてタップ";setTextColor(Color.WHITE) }
        renderer=WorldRenderer({msg->runOnUiThread{status.text=msg}},{windowManager.defaultDisplay.rotation})
        surface.setRenderer(renderer)
        surface.setOnTouchListener { _,e-> if(e.actionMasked==MotionEvent.ACTION_UP){renderer.tap.set(Pair(e.x,e.y));surface.performClick()};true }
        root.addView(surface,FrameLayout.LayoutParams(-1,-1))
        fun button(label:String,action:()->Unit)=Button(this).apply{text=label;setOnClickListener{action()}}
        fun panel()=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;setPadding(12,12,12,12);setBackgroundColor(0xcc101823.toInt())}
        val top=panel();top.addView(button("〈 通常カメラ"){finish()});top.addView(status)
        root.addView(top,FrameLayout.LayoutParams(-1,-2,Gravity.TOP))
        val bottom=panel()
        val row=LinearLayout(this)
        row.addView(button("🐉 ドラゴン"){renderer.kind=1},LinearLayout.LayoutParams(0,-2,1f))
        row.addView(button("🦖 恐竜"){renderer.kind=2},LinearLayout.LayoutParams(0,-2,1f))
        bottom.addView(row)
        fun slider(label:String,maxValue:Int,start:Int,change:(Int)->Unit){
            bottom.addView(TextView(this).apply{text=label;setTextColor(Color.WHITE)})
            bottom.addView(SeekBar(this).apply{max=maxValue;progress=start;setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
                override fun onProgressChanged(s:SeekBar?,p:Int,fromUser:Boolean){change(p)}
                override fun onStartTrackingTouch(s:SeekBar?){}
                override fun onStopTrackingTouch(s:SeekBar?){}
            })})
        }
        slider("サイズ",150,50){renderer.scale=.5f+it/100f}
        slider("向き",360,180){renderer.yaw=it-180f}
        bottom.addView(button("配置を解除"){renderer.clearRequested=true})
        bottom.addView(TextView(this).apply{text="配置・サイズ・回転の検証用。魔法と撮影は通常カメラで利用できます。";setTextColor(Color.WHITE)})
        root.addView(bottom,FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM))
        setContentView(root)
        surface.onPause()
    }
    override fun onResume(){
        super.onResume()
        if(checkSelfPermission(Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){
            status.text="カメラ許可が必要です。通常カメラへ戻ってください";return
        }
        try{
            if(session==null){
                val availability=ArCoreApk.getInstance().checkAvailability(this)
                if(availability.isUnsupported){status.text="AR非対応端末です。通常カメラへ戻ってください";return}
                if(ArCoreApk.getInstance().requestInstall(this,!installRequested)==ArCoreApk.InstallStatus.INSTALL_REQUESTED){installRequested=true;return}
                val s=Session(this)
                try{
                    val config=Config(s).apply{planeFindingMode=Config.PlaneFindingMode.HORIZONTAL;lightEstimationMode=Config.LightEstimationMode.AMBIENT_INTENSITY}
                    s.configure(config);session=s
                }catch(e:Exception){s.close();throw e}
            }
            val s=session ?: return
            s.resume();renderer.session=s;renderer.running=true;surface.onResume();resumed=true
        }catch(e:Exception){status.text="ARを開始できません（"+e.javaClass.simpleName+"）。通常カメラへ戻ってください"}
    }
    override fun onPause(){
        renderer.running=false
        if(resumed){surface.onPause();session?.pause();resumed=false}
        super.onPause()
    }
    override fun onDestroy(){renderer.running=false;renderer.session=null;session?.close();session=null;super.onDestroy()}
}
private class WorldRenderer(val message:(String)->Unit,val rotation:()->Int):GLSurfaceView.Renderer{
    @Volatile var session:Session?=null
    @Volatile var running=false
    @Volatile var kind=1
    @Volatile var scale=1f
    @Volatile var yaw=0f
    @Volatile var clearRequested=false
    val tap=AtomicReference<Pair<Float,Float>?>(null)
    private var anchor:Anchor?=null
    private var width=1;private var height=1
    private var texture=0;private var cameraProgram=0;private var meshProgram=0
    private var modelKind=0;private var vertices:FloatBuffer?=null;private var count=0
    private var lastMessage=""
    private fun tell(s:String){if(s!=lastMessage){lastMessage=s;message(s)}}
    private fun buffer(a:FloatArray):FloatBuffer=ByteBuffer.allocateDirect(a.size*4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply{put(a);position(0)}
    private val quad=buffer(floatArrayOf(-1f,-1f,1f,-1f,-1f,1f,1f,1f))
    private val uv=buffer(FloatArray(8))
    private fun program(vertex:String,fragment:String):Int{
        fun shader(type:Int,source:String):Int{
            val s=GL.glCreateShader(type);GL.glShaderSource(s,source);GL.glCompileShader(s)
            val ok=IntArray(1);GL.glGetShaderiv(s,GL.GL_COMPILE_STATUS,ok,0)
            check(ok[0]!=0){GL.glGetShaderInfoLog(s)};return s
        }
        val v=shader(GL.GL_VERTEX_SHADER,vertex);val f=shader(GL.GL_FRAGMENT_SHADER,fragment)
        val p=GL.glCreateProgram();GL.glAttachShader(p,v);GL.glAttachShader(p,f);GL.glLinkProgram(p)
        val ok=IntArray(1);GL.glGetProgramiv(p,GL.GL_LINK_STATUS,ok,0)
        GL.glDeleteShader(v);GL.glDeleteShader(f);check(ok[0]!=0){GL.glGetProgramInfoLog(p)};return p
    }
    override fun onSurfaceCreated(gl:GL10?,config:EGLConfig?){
        GL.glClearColor(0f,0f,0f,1f)
        try{
            val names=IntArray(1);GL.glGenTextures(1,names,0);texture=names[0]
            GL.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,texture)
            GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_MIN_FILTER,GL.GL_LINEAR)
            GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_MAG_FILTER,GL.GL_LINEAR)
            GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_WRAP_S,GL.GL_CLAMP_TO_EDGE)
            GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_WRAP_T,GL.GL_CLAMP_TO_EDGE)
            cameraProgram=program("attribute vec2 p; attribute vec2 t; varying vec2 uv; void main(){gl_Position=vec4(p,0.,1.);uv=t;}",
                "#extension GL_OES_EGL_image_external : require\nprecision mediump float; uniform samplerExternalOES image; varying vec2 uv; void main(){gl_FragColor=texture2D(image,uv);}")
            meshProgram=program("attribute vec3 p; attribute vec3 c; uniform mat4 mvp; varying vec3 color; void main(){gl_Position=mvp*vec4(p,1.);color=c;}",
                "precision mediump float; varying vec3 color; uniform float light; void main(){gl_FragColor=vec4(clamp(color*light,0.,1.),1.);}")
        }catch(e:Exception){cameraProgram=0;meshProgram=0;tell("AR描画を開始できません。通常カメラへ戻ってください")}
    }
    override fun onSurfaceChanged(gl:GL10?,w:Int,h:Int){width=max(1,w);height=max(1,h);GL.glViewport(0,0,width,height)}
    private fun camera(frame:Frame){
        if(frame.timestamp==0L)return
        quad.position(0);uv.position(0)
        frame.transformCoordinates2d(Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,quad,Coordinates2d.TEXTURE_NORMALIZED,uv)
        quad.position(0);uv.position(0)
        GL.glDisable(GL.GL_DEPTH_TEST);GL.glDepthMask(false);GL.glUseProgram(cameraProgram)
        GL.glActiveTexture(GL.GL_TEXTURE0);GL.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,texture)
        GL.glUniform1i(GL.glGetUniformLocation(cameraProgram,"image"),0)
        val p=GL.glGetAttribLocation(cameraProgram,"p");val t=GL.glGetAttribLocation(cameraProgram,"t")
        GL.glEnableVertexAttribArray(p);GL.glVertexAttribPointer(p,2,GL.GL_FLOAT,false,0,quad)
        GL.glEnableVertexAttribArray(t);GL.glVertexAttribPointer(t,2,GL.GL_FLOAT,false,0,uv)
        GL.glDrawArrays(GL.GL_TRIANGLE_STRIP,0,4);GL.glDisableVertexAttribArray(p);GL.glDisableVertexAttribArray(t);GL.glDepthMask(true)
    }
    private fun mesh(model:Int){
        val faces=CreatureMesh.pose(model,0.0)
        val points=faces.flatMap{f->listOf(f.a,f.b,f.c).map{CreatureMesh.transform(model,it,f.part,f.jaw,0.0,0.0,0.0)}}
        if(points.isEmpty()){count=0;return}
        val y0=points.minOf{it.y};val x0=(points.minOf{it.x}+points.maxOf{it.x})/2;val z0=(points.minOf{it.z}+points.maxOf{it.z})/2
        val a=FloatArray(points.size*6);var j=0
        faces.forEachIndexed{i,f->
            val p=points[i*3];val q=points[i*3+1];val r=points[i*3+2]
            val ux=q.x-p.x;val uy=q.y-p.y;val uz=q.z-p.z;val vx=r.x-p.x;val vy=r.y-p.y;val vz=r.z-p.z
            val nx=uy*vz-uz*vy;val ny=uz*vx-ux*vz;val nz=ux*vy-uy*vx
            val len=max(.00001,sqrt(nx*nx+ny*ny+nz*nz));val shade=(.58+.42*abs((nx*.3+ny*.6+nz*.74)/len)).toFloat()
            for(v in listOf(p,q,r)){a[j++]=(v.x-x0).toFloat();a[j++]=(v.y-y0).toFloat();a[j++]=(v.z-z0).toFloat();a[j++]=((f.color shr 16) and 255)/255f*shade;a[j++]=((f.color shr 8) and 255)/255f*shade;a[j++]=(f.color and 255)/255f*shade}
        }
        vertices=buffer(a);count=points.size;modelKind=model
    }
    override fun onDrawFrame(gl:GL10?){
        GL.glClear(GL.GL_COLOR_BUFFER_BIT or GL.GL_DEPTH_BUFFER_BIT)
        val s=session ?: return
        if(!running || cameraProgram==0 || meshProgram==0)return
        try{
            s.setCameraTextureName(texture);s.setDisplayGeometry(rotation(),width,height)
            val frame=s.update();camera(frame)
            if(clearRequested){anchor?.detach();anchor=null;clearRequested=false;tell("床をタップして配置")}
            val point=tap.getAndSet(null)
            if(frame.camera.trackingState!=TrackingState.TRACKING){tell("空間を認識中です");return}
            if(point!=null){
                val hit=frame.hitTest(point.first,point.second).firstOrNull{val p=it.trackable;p is Plane && p.type==Plane.Type.HORIZONTAL_UPWARD_FACING && p.isPoseInPolygon(it.hitPose)}
                if(hit!=null){anchor?.detach();anchor=hit.createAnchor();tell("配置しました。サイズ・向きを調整できます")}else tell("床を認識できません。ゆっくりカメラを動かしてください")
            }
            val a=anchor ?: return
            if(a.trackingState!=TrackingState.TRACKING)return
            val model=kind;if(modelKind!=model)mesh(model)
            val b=vertices ?: return;if(count==0)return
            val m=FloatArray(16);val v=FloatArray(16);val p=FloatArray(16);val vm=FloatArray(16);val mvp=FloatArray(16)
            a.pose.toMatrix(m,0);Matrix.rotateM(m,0,yaw,0f,1f,0f)
            val size=.45f*scale;Matrix.scaleM(m,0,size,size,size)
            frame.camera.getViewMatrix(v,0);frame.camera.getProjectionMatrix(p,0,.05f,100f)
            Matrix.multiplyMM(vm,0,v,0,m,0);Matrix.multiplyMM(mvp,0,p,0,vm,0)
            GL.glEnable(GL.GL_DEPTH_TEST);GL.glDisable(GL.GL_CULL_FACE);GL.glUseProgram(meshProgram)
            GL.glUniformMatrix4fv(GL.glGetUniformLocation(meshProgram,"mvp"),1,false,mvp,0)
            val light=if(frame.lightEstimate.state==LightEstimate.State.VALID)frame.lightEstimate.pixelIntensity.coerceIn(.45f,1.4f) else 1f
            GL.glUniform1f(GL.glGetUniformLocation(meshProgram,"light"),light)
            val pos=GL.glGetAttribLocation(meshProgram,"p");val col=GL.glGetAttribLocation(meshProgram,"c")
            b.position(0);GL.glEnableVertexAttribArray(pos);GL.glVertexAttribPointer(pos,3,GL.GL_FLOAT,false,24,b)
            b.position(3);GL.glEnableVertexAttribArray(col);GL.glVertexAttribPointer(col,3,GL.GL_FLOAT,false,24,b)
            GL.glDrawArrays(GL.GL_TRIANGLES,0,count);GL.glDisableVertexAttribArray(pos);GL.glDisableVertexAttribArray(col)
        }catch(e:Exception){tell("ARトラッキングエラー。通常カメラに戻ってください")}
    }
}

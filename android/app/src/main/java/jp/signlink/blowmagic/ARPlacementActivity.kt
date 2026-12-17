package jp.signlink.blowmagic

import android.Manifest
import android.app.AlertDialog
import androidx.activity.ComponentActivity
import android.graphics.Bitmap
import android.view.PixelCopy
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.view.View
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import android.opengl.GLES11Ext
import android.opengl.GLES20 as GL
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.media.AudioRecord
import android.media.AudioFormat
import android.media.MediaRecorder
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
class ARPlacementActivity : ComponentActivity() {
    private lateinit var surface: GLSurfaceView
    private lateinit var renderer: WorldRenderer
    private lateinit var status: TextView
    private var session: Session? = null
    private var installRequested=false
    private var resumed=false
    private lateinit var micStatus:TextView
    private lateinit var meter:ProgressBar
    private lateinit var cast:Button
    private lateinit var media:MagicMedia
    private lateinit var photoButton:Button
    private lateinit var videoButton:Button
    private lateinit var quickPhotoButton:Button
    private lateinit var quickVideoButton:Button
    private lateinit var quickMediaStatus:TextView
    private lateinit var mediaStatus:TextView
    private lateinit var backButton:Button
    private lateinit var clearButton:Button
    private lateinit var faceOverlay:FaceOverlay
    private lateinit var targetSwitch:Switch
    private var micEnabled=true
    private lateinit var sfx:MagicAudio
    private val audio=WorldBreath{::sfx.isInitialized && sfx.blocksMic()}
    private val handler=Handler(Looper.getMainLooper())
    private var lastThermalPoll=0L
    private val renderTick=object:Runnable{override fun run(){
        if(!resumed)return
        val now=android.os.SystemClock.elapsedRealtime()
        if(now-lastThermalPoll>=1000){
            lastThermalPoll=now
            renderer.thermalLimited=android.os.Build.VERSION.SDK_INT>=29 &&
                (getSystemService(android.os.PowerManager::class.java)?.currentThermalStatus ?: 0)>=android.os.PowerManager.THERMAL_STATUS_SEVERE
        }
        surface.requestRender();handler.postDelayed(this,renderer.frameIntervalMs)
    }}
    private fun showProLocked(){
        AlertDialog.Builder(this)
            .setTitle("BLOW MAGIC!! PRO")
            .setMessage(tr("この機能はPROで解放されます")+"\n"+tr("Android版のアプリ内課金は準備中です。"))
            .setPositiveButton(tr("閉じる"),null)
            .show()
    }
    private val refresh=object:Runnable{override fun run(){if(!resumed)return;renderer.micPower=if(sfx.blocksMic())0f else audio.power;sfx.update(renderer.effect,renderer.kind,renderer.soundPower,renderer.touch,renderer.captureReady&&(!renderer.faceMode||renderer.targetReady));meter.progress=(max(renderer.micPower,if(renderer.touch) .75f else 0f)*100).toInt();val micLabel=if(micEnabled)audio.status else tr("息検知 OFF");if(micStatus.text.toString()!=micLabel)micStatus.text=micLabel;targetSwitch.isEnabled=renderer.placed;cast.isEnabled=renderer.placed&&(!renderer.faceMode||renderer.targetReady);if(!cast.isEnabled)renderer.touch=false;val castLabel=if(!renderer.placed)tr("床をタップして配置") else if(renderer.faceMode&&!renderer.targetReady)tr("顔をタップして選択") else tr("魔法を放つ（長押し）");if(cast.text.toString()!=castLabel)cast.text=castLabel;faceOverlay.faces=renderer.displayFaces;faceOverlay.selected=renderer.displaySelected;faceOverlay.invalidate();updateMediaControls();if(!renderer.placed&&media.recording)media.stop();handler.postDelayed(this,100)}}
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        MagicLanguage.load(this)
        sfx=MagicAudio(this)
        micEnabled=MagicPreferences.mic(this);audio.sensitivity=MagicPreferences.sensitivity(this)
        onBackPressedDispatcher.addCallback(this,object:androidx.activity.OnBackPressedCallback(true){override fun handleOnBackPressed(){if(!media.busy)finish() else if(media.recording)media.stop()}})
        val root=FrameLayout(this)
        surface=GLSurfaceView(this)
        surface.setEGLContextClientVersion(2)
        surface.setEGLConfigChooser(8,8,8,8,24,0)
        surface.preserveEGLContextOnPause=true
        status=TextView(this).apply { text=tr("床にカメラを向け、ゆっくり動かしてタップ");setTextColor(Color.WHITE) }
        renderer=WorldRenderer({msg->runOnUiThread{status.text=msg}},{windowManager.defaultDisplay.rotation},this,
            (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE)!=0)
        surface.setRenderer(renderer)
        surface.renderMode=GLSurfaceView.RENDERMODE_WHEN_DIRTY
        var multiTouch=false;var previousSpan=0.0;var previousAngle=0.0
        var syncTransform:()->Unit={}
        surface.setOnTouchListener { _,e->
            fun span()=hypot((e.getX(1)-e.getX(0)).toDouble(),(e.getY(1)-e.getY(0)).toDouble())
            fun angle()=atan2((e.getY(1)-e.getY(0)).toDouble(),(e.getX(1)-e.getX(0)).toDouble())
            when(e.actionMasked){
                MotionEvent.ACTION_DOWN->{multiTouch=false;previousSpan=0.0}
                MotionEvent.ACTION_POINTER_DOWN->{multiTouch=true;if(e.pointerCount==2){previousSpan=span();previousAngle=angle()}else previousSpan=0.0}
                MotionEvent.ACTION_MOVE->if(multiTouch && e.pointerCount==2){
                    val nextSpan=span();val nextAngle=angle()
                    if(previousSpan>1.0 && nextSpan>1.0 && renderer.placed && !media.busy){
                        renderer.scale=ARPlacementPolicy.userScale(renderer.scale*nextSpan/previousSpan).toFloat()
                        if(!renderer.faceMode)renderer.yaw=ARPlacementPolicy.wrapYaw(renderer.yaw+(nextAngle-previousAngle)*180/PI).toFloat()
                        syncTransform()
                    }
                    previousSpan=nextSpan;previousAngle=nextAngle
                }
                MotionEvent.ACTION_POINTER_UP->{previousSpan=0.0}
                MotionEvent.ACTION_UP->{if(!multiTouch && (!media.busy||renderer.faceMode)){renderer.tap.set(Pair(e.x,e.y));surface.performClick()};multiTouch=false;previousSpan=0.0}
                MotionEvent.ACTION_CANCEL->{multiTouch=false;previousSpan=0.0}
            };true
        }
        root.addView(surface,FrameLayout.LayoutParams(-1,-1))
        faceOverlay=FaceOverlay(this);root.addView(faceOverlay,FrameLayout.LayoutParams(-1,-1))
        fun button(label:String,action:()->Unit)=Button(this).apply{text=label;isAllCaps=false;minHeight=(48*resources.displayMetrics.density).toInt();setSingleLine(false);setOnClickListener{action()}}
        fun panel()=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;setPadding(12,12,12,12);setBackgroundColor(0xcc101823.toInt())}
        val top=panel();val header=LinearLayout(this);backButton=button(if(intent.getBooleanExtra("fromHome",false))tr("〈 ホーム") else tr("〈 通常カメラ")){if(!media.busy)finish()};header.addView(backButton,LinearLayout.LayoutParams(0,-2,1f));val settingsButton=button(tr("調整")){};header.addView(settingsButton);top.addView(header);top.addView(status)
        root.addView(top,FrameLayout.LayoutParams(-1,-2,Gravity.TOP))
        val bottom=panel()
        val row=LinearLayout(this)
        val dragon=button(tr("🐉 ドラゴン")+(if(MagicEditionAccess.pro(this))"" else " PRO")){};val rex=button(tr("🦖 恐竜")){};dragon.alpha=.65f
        // No.030: free is the T-Rex; the dragon is the PRO creature.
        dragon.setOnClickListener{if(!MagicEditionAccess.pro(this)){showProLocked();return@setOnClickListener};renderer.kind=MagicEditionAccess.creature(this,1);dragon.alpha=1f;rex.alpha=.65f};rex.setOnClickListener{renderer.kind=MagicEditionAccess.creature(this,2);rex.alpha=1f;dragon.alpha=.65f}
        row.addView(dragon,LinearLayout.LayoutParams(0,-2,1f));row.addView(rex,LinearLayout.LayoutParams(0,-2,1f))
        bottom.addView(row)
        targetSwitch=Switch(this).apply{text=tr("人物を狙う（顔をタップ）");setTextColor(Color.WHITE);isEnabled=false;setOnCheckedChangeListener{_,on->renderer.faceMode=on;renderer.touch=false;renderer.targetReady=false;renderer.resetTargetRequested=true}};bottom.addView(targetSwitch)
        val settings=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;visibility=android.view.View.GONE};bottom.addView(settings)
        settingsButton.setOnClickListener{settings.visibility=if(settings.visibility==android.view.View.VISIBLE)android.view.View.GONE else android.view.View.VISIBLE}
        val transform=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL}
        bottom.addView(transform,bottom.indexOfChild(settings))
        fun slider(container:LinearLayout,label:String,maxValue:Int,start:Int,change:(Int)->Unit):SeekBar{
            val title=TextView(this).apply{text=label;setTextColor(Color.WHITE)}
            container.addView(title)
            return SeekBar(this).apply{max=maxValue;progress=start;setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
                override fun onProgressChanged(s:SeekBar?,p:Int,fromUser:Boolean){if(fromUser)change(p)}
                override fun onStartTrackingTouch(s:SeekBar?){}
                override fun onStopTrackingTouch(s:SeekBar?){}
            });container.addView(this)}
        }
        val sizeBar=slider(transform,tr("サイズ"),490,90){if(!media.busy)renderer.scale=.1f+it/100f}
        val yawBar=slider(transform,tr("向き"),360,180){if(!media.busy&&!renderer.faceMode)renderer.yaw=it-180f}
        syncTransform={sizeBar.progress=((renderer.scale-.1f)*100).roundToInt().coerceIn(0,490);yawBar.progress=(renderer.yaw+180).roundToInt().coerceIn(0,360)}
        transform.addView(button(tr("リセット")){if(!media.busy){renderer.scale=1f;renderer.yaw=0f;syncTransform()}})
        slider(settings,tr("感度"),150,((audio.sensitivity-.5f)*100).toInt()){audio.sensitivity=.5f+it/100f;MagicPreferences.saveSensitivity(this,audio.sensitivity)}
        val micRow=LinearLayout(this);micStatus=TextView(this).apply{text=tr("息検知 準備中");setTextColor(Color.WHITE)}
        micRow.addView(micStatus,LinearLayout.LayoutParams(0,-2,1f))
        micRow.addView(Switch(this).apply{text=tr("息検知");setTextColor(Color.WHITE);isChecked=micEnabled;setOnCheckedChangeListener{_,on->micEnabled=on;sfx.setMic(on);MagicPreferences.saveMic(this@ARPlacementActivity,on);if(on&&resumed){if(checkSelfPermission(Manifest.permission.RECORD_AUDIO)==PackageManager.PERMISSION_GRANTED)audio.start() else requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO),41)}else audio.stop()}})
        bottom.addView(micRow);meter=ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal).apply{max=100};bottom.addView(meter)
        val names=listOf(tr("🌪️ 風"),tr("🫧 泡"),tr("🔥 炎"),tr("🧊 氷"),tr("💧 水"),tr("🌸 花"));val choices=mutableListOf<Button>()
        for(group in 0..1){val line=LinearLayout(this);for(i in group*3 until group*3+3){val b=button(names[i]+if(MagicEditionAccess.magic(this,i))"" else " PRO"){if(MagicEditionAccess.magic(this,i)){sfx.ui("ui_tap");renderer.effect=i;choices.forEachIndexed{j,v->v.alpha=if(i==j)1f else .65f}} else showProLocked()};b.alpha=if(i==2)1f else .65f;choices.add(b);line.addView(b,LinearLayout.LayoutParams(0,-2,1f))};bottom.addView(line)}
        cast=button(tr("床をタップして配置")){};cast.isEnabled=false;cast.setOnTouchListener{v,e->when(e.actionMasked){MotionEvent.ACTION_DOWN->{v.parent.requestDisallowInterceptTouchEvent(true);renderer.touch=renderer.placed&&(!renderer.faceMode||renderer.targetReady);true};MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL->{v.parent.requestDisallowInterceptTouchEvent(false);renderer.touch=false;if(e.actionMasked==MotionEvent.ACTION_UP)v.performClick();true};else->true}};bottom.addView(cast)
                val captureRow=LinearLayout(this)
        photoButton=button(tr("📷 写真")){if(renderer.captureReady)media.photo(surface.width,surface.height)}
        videoButton=button(tr("● 動画")){if(media.recording)media.stop() else if(renderer.captureReady)media.start(surface.width,surface.height)}
        captureRow.addView(photoButton,LinearLayout.LayoutParams(0,-2,1f));captureRow.addView(videoButton,LinearLayout.LayoutParams(0,-2,1f));bottom.addView(captureRow)
        mediaStatus=TextView(this).apply{text=tr("最大15秒・無音");setTextColor(Color.WHITE)};bottom.addView(mediaStatus)
        val footer=LinearLayout(this);clearButton=button(tr("配置を解除")){if(!media.busy){targetSwitch.isChecked=false;renderer.touch=false;renderer.clearRequested=true}};footer.addView(clearButton);bottom.addView(footer)
        val shareButton=button(tr("共有")){media.shareLast()}.apply{isEnabled=false};bottom.addView(shareButton)
        media=MagicMedia(this,{_,_->null},asyncCapture={w,h,done->copyARFrame(w,h,done)},onSound={sfx.ui(it)}){_,_,message->mediaStatus.text=message;shareButton.isEnabled=media.canShare();updateMediaControls()}
        updateMediaControls()

        val controls=ScrollView(this).apply{isFillViewport=false;addView(bottom,FrameLayout.LayoutParams(-1,-2))};root.addView(controls,FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM));root.addOnLayoutChangeListener{_,_,topY,_,bottomY,_,_,_,_->val cap=((bottomY-topY)*.64).toInt();val h=if(bottom.measuredHeight>cap&&cap>0)cap else -2;if(controls.layoutParams.height!=h){controls.layoutParams=controls.layoutParams.apply{height=h}}}
        // Three display modes; restore stays reachable when the top and bottom panels are hidden.
        val quick=panel().apply { visibility=View.GONE }
        val quickCast=button(tr("魔法を放つ（長押し）")){}
        quickCast.setOnTouchListener { v,e -> when(e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {v.parent.requestDisallowInterceptTouchEvent(true);renderer.touch=renderer.placed&&(!renderer.faceMode||renderer.targetReady);true}
            MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL -> {v.parent.requestDisallowInterceptTouchEvent(false);renderer.touch=false;true}
            else -> true
        } }
        quick.addView(quickCast)
        val quickRow=LinearLayout(this)
        quickPhotoButton=button(tr("📷 写真")){if(quickPhotoButton.isEnabled)photoButton.performClick()}
        quickVideoButton=button(videoButton.text.toString()){if(quickVideoButton.isEnabled)videoButton.performClick()}
        quickRow.addView(quickPhotoButton,LinearLayout.LayoutParams(0,-2,1f))
        quickRow.addView(quickVideoButton,LinearLayout.LayoutParams(0,-2,1f))
        quick.addView(quickRow)
        quickMediaStatus=TextView(this).apply{text=mediaStatus.text;setTextColor(Color.WHITE)};quick.addView(quickMediaStatus)
        root.addView(quick,FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM))
        var displayMode=0
        val modeButton=button("−"){}.apply {
            contentDescription=tr("操作パネルを隠す")
            setOnClickListener {
                if(media.busy)return@setOnClickListener
                renderer.touch=false
                displayMode=(displayMode+1)%3
                top.visibility=if(displayMode==2)View.GONE else View.VISIBLE
                controls.visibility=if(displayMode==0)View.VISIBLE else View.GONE
                quick.visibility=if(displayMode==1)View.VISIBLE else View.GONE
                faceOverlay.visibility=if(displayMode==2)View.GONE else View.VISIBLE
                text=if(displayMode==2)"+" else "−"
                contentDescription=tr(if(displayMode==2)"操作パネルを表示" else "操作パネルを隠す")
            }
        }
        root.addView(modeButton,FrameLayout.LayoutParams((52*resources.displayMetrics.density).toInt(),(52*resources.displayMetrics.density).toInt(),Gravity.TOP or Gravity.RIGHT).apply {topMargin=(72*resources.displayMetrics.density).toInt()})
        root.setOnApplyWindowInsetsListener{_,insets->
            val density=resources.displayMetrics.density
            val pad=(12*density).toInt()
            top.setPadding(pad+insets.systemWindowInsetLeft,insets.systemWindowInsetTop+pad,pad+insets.systemWindowInsetRight,pad)
            bottom.setPadding(pad+insets.systemWindowInsetLeft,pad,pad+insets.systemWindowInsetRight,insets.systemWindowInsetBottom+pad)
            quick.setPadding(pad+insets.systemWindowInsetLeft,pad,pad+insets.systemWindowInsetRight,insets.systemWindowInsetBottom+pad)
            (modeButton.layoutParams as FrameLayout.LayoutParams).apply {topMargin=insets.systemWindowInsetTop+(64*density).toInt();rightMargin=insets.systemWindowInsetRight+pad}.also{modeButton.layoutParams=it}
            insets
        }
        setContentView(root)
        updateMediaControls()
        surface.onPause()
    }
    private fun updateMediaControls(){
        if(!::media.isInitialized)return
        val ready=resumed&&renderer.captureReady
        photoButton.isEnabled=ready&&!media.busy
        videoButton.isEnabled=media.recording||(ready&&!media.busy&&MagicEditionAccess.video(this))
        videoButton.text=if(media.recording)tr("■ 録画停止") else tr("● 動画")
        if(::quickPhotoButton.isInitialized){
            quickPhotoButton.isEnabled=photoButton.isEnabled
            quickVideoButton.isEnabled=videoButton.isEnabled
            quickVideoButton.text=videoButton.text
            quickMediaStatus.text=mediaStatus.text
        }
        backButton.isEnabled=!media.busy;clearButton.isEnabled=!media.busy
    }
    private fun copyARFrame(w:Int,h:Int,done:(Bitmap?)->Unit){
        if(!resumed||!renderer.captureReady||!surface.holder.surface.isValid){done(null);return}
        val image=try{Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)}catch(_:Exception){done(null);return}
        // Copy only the GL surface: the separate face overlay, buttons and labels are not captured.
        try{PixelCopy.request(surface,image,{result->
            if(result==PixelCopy.SUCCESS&&resumed&&renderer.captureReady)done(image)
            else {image.recycle();done(null)}
        },handler)}catch(_:Exception){image.recycle();done(null)}
    }
    override fun onResume(){
        super.onResume()
        if(checkSelfPermission(Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){
            status.text=tr("カメラ許可が必要です。通常カメラへ戻ってください");return
        }
        try{
            if(session==null){
                val availability=ArCoreApk.getInstance().checkAvailability(this)
                if(availability.isUnsupported){status.text=tr("AR非対応端末です。通常カメラへ戻ってください");return}
                if(ArCoreApk.getInstance().requestInstall(this,!installRequested)==ArCoreApk.InstallStatus.INSTALL_REQUESTED){installRequested=true;return}
                val s=Session(this)
                try{
                    val config=Config(s).apply{planeFindingMode=Config.PlaneFindingMode.HORIZONTAL;lightEstimationMode=Config.LightEstimationMode.AMBIENT_INTENSITY}
                    s.configure(config);session=s
                }catch(e:Exception){s.close();throw e}
            }
            val s=session ?: return
            s.resume();renderer.session=s;renderer.running=true;surface.onResume();resumed=true;sfx.start(micEnabled);media.resume()
            if(micEnabled && checkSelfPermission(Manifest.permission.RECORD_AUDIO)==PackageManager.PERMISSION_GRANTED)audio.start() else if(micEnabled)audio.status=tr("マイク許可なし・タッチ操作")
            handler.removeCallbacks(refresh);handler.post(refresh);handler.removeCallbacks(renderTick);handler.post(renderTick)
        }catch(e:Exception){status.text=tr("ARを開始できません。通常カメラに戻ってください")+" ("+e.javaClass.simpleName+")"}
    }
    override fun onWindowFocusChanged(hasFocus:Boolean){super.onWindowFocusChanged(hasFocus);if(!hasFocus&&::renderer.isInitialized){renderer.touch=false;renderer.micPower=0f;sfx.cancelCast()}}
    override fun onPause(){
        sfx.pause();media.pause();renderer.captureReady=false;renderer.running=false;renderer.devMetrics?.reset();renderer.resetTargetRequested=true;renderer.touch=false;renderer.micPower=0f;handler.removeCallbacks(refresh);handler.removeCallbacks(renderTick);audio.stop()
        if(resumed){surface.onPause();session?.pause();resumed=false}
        super.onPause()
    }
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<String>,grantResults:IntArray){super.onRequestPermissionsResult(requestCode,permissions,grantResults);if(requestCode==41&&resumed&&micEnabled&&grantResults.firstOrNull()==PackageManager.PERMISSION_GRANTED)audio.start()}
    override fun onDestroy(){handler.removeCallbacks(refresh);handler.removeCallbacks(renderTick);sfx.release();media.close();audio.stop();renderer.running=false;renderer.session=null;renderer.closeFaces();session?.close();session=null;super.onDestroy()}
}
private class WorldRenderer(val message:(String)->Unit,val rotation:()->Int,context:android.content.Context,debug:Boolean):GLSurfaceView.Renderer{
    val devMetrics=if(debug) ARDevMetrics(context.applicationContext) else null
    @Volatile var session:Session?=null
    @Volatile var running=false
    @Volatile var kind=2
    @Volatile var scale=1f
    @Volatile var yaw=0f
    @Volatile var clearRequested=false
    @Volatile var effect=2
    @Volatile var micPower=0f
    @Volatile var soundPower=0f
    @Volatile var touch=false
    @Volatile var placed=false
    @Volatile var captureReady=false
    @Volatile var faceMode=false
    @Volatile var targetReady=false
    @Volatile var resetTargetRequested=false
    // Adapt update cadence without reducing geometry, particle count or capture resolution.
    @Volatile var frameIntervalMs=40L
    @Volatile var thermalLimited=false
    private var frameCostMs=0.0
    private var cameraWaitNanos=0L
    private var lastCameraTimestamp=0L
    private var cameraPeriodMs=0.0
    private var fastCameraFrames=0
    @Volatile var displayFaces:List<ARFaceTarget> = emptyList()
    @Volatile var displaySelected:ARFaceTarget?=null
    private val target=ARTargetLock()
    private var aimYaw=0.0
    private var faces:List<ARFaceTarget> = emptyList()
    private var lastFaces=Double.NEGATIVE_INFINITY
    private var lastScan=Double.NEGATIVE_INFINITY
    @Volatile private var faceBusy=false
    @Volatile private var faceGeneration=0
    private data class FaceBatch(val generation:Int,val at:Double,val faces:List<ARFaceTarget>)
    private val faceBatch=AtomicReference<FaceBatch?>(null)
    private val detector=FaceDetection.getClient(FaceDetectorOptions.Builder().setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST).build())
    fun closeFaces(){faceGeneration++;detector.close()}
    private fun resetTarget(){faceGeneration++;faceBatch.set(null);target.clear();faces=emptyList();displayFaces=emptyList();displaySelected=null;lastFaces=Double.NEGATIVE_INFINITY;targetReady=false;simulation.cancelEmission()}
    private val simulation=WorldMagicCore()
    private var bounds=WorldMagicCore.Bounds(1)
    private var lastTick=0L
    private var filteredARLight=1f
    private var lastLightTick=0L
    private var lastScale=1f;private var lastYaw=0f
    val tap=AtomicReference<Pair<Float,Float>?>(null)
    private var anchor:Anchor?=null
    private var pendingFloor:Pair<Float,Float>?=null
    private var pendingFloorUntil=0L
    private var nextFloorProbe=0L
    private var width=1;private var height=1
    private var texture=0;private var cameraProgram=0;private var meshProgram=0;private var particleProgram=0
    private var modelKind=0;private var vertices:FloatBuffer?=null;private var count=0
    private var lastMessage=""
    private fun tell(s:String){if(s!=lastMessage){lastMessage=s;message(s)}}
    private fun buffer(a:FloatArray):FloatBuffer=ByteBuffer.allocateDirect(a.size*4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply{put(a);position(0)}
    private val quad=buffer(floatArrayOf(-1f,-1f,1f,-1f,-1f,1f,1f,1f))
    private val uv=buffer(FloatArray(8))
    private val particleBuffer=buffer(FloatArray(96*15))
    private var meshScratch=FloatArray(0)
    private val modelMatrix=FloatArray(16);private val viewMatrix=FloatArray(16);private val projectionMatrix=FloatArray(16);private val viewModelMatrix=FloatArray(16);private val mvpMatrix=FloatArray(16)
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
    private val PARTICLE_VERTEX="""
                attribute vec3 origin; attribute vec3 motion; attribute vec4 dynamics;
                attribute vec4 c; attribute float radius;
                uniform mat4 mvp; uniform float pixels;
                varying vec4 color;
                varying vec3 fx;
                void main(){
                    float age=dynamics.x, phase=dynamics.y, effect=dynamics.z;
                    float yaw=dynamics.w;
                    vec3 point=origin+motion*age;
                    if(effect<0.5){
                        float swirl=0.06+0.19*age;
                        point.y+=sin(phase+age*18.0)*swirl;
                        point.z+=cos(phase+age*18.0)*swirl;
                    }else if(effect<1.5){point.z+=sin(phase+age*5.0)*0.08*age;
                    }else if(effect<2.5){
                        point.y+=0.38*age*age;
                        point.z+=sin(phase+age*23.0)*0.045*age;
                    }else if(effect>3.5 && effect<4.5){point.y-=0.55*age*age;
                    }else if(effect>4.5){
                        point.y+=-0.12*age*age+sin(phase+age*7.0)*0.05*age;
                        point.z+=sin(phase+age*9.0)*0.16*age;
                    }
                    float x=point.x*cos(yaw)+point.z*sin(yaw);
                    point.z=-point.x*sin(yaw)+point.z*cos(yaw);point.x=x;
                    gl_Position=mvp*vec4(point,1.0);
                    gl_PointSize=clamp(radius*pixels/max(0.05,gl_Position.w),2.0,64.0);
                    color=c;fx=vec3(effect,phase,age*5.0);
                }
            """.trimIndent()
    // No.023-K: each program is compiled on its own. A driver that rejects the detailed
    // particle shader degrades to the pre-No.023-J sprite instead of losing the whole AR view.
    private fun particleShaderFallback():Int{
        val legacy="precision mediump float;varying vec4 color;void main(){float r=length(gl_PointCoord-vec2(.5))*2.;if(r>1.)discard;gl_FragColor=vec4(color.rgb,color.a*(1.-smoothstep(.65,1.,r)));}"
        return runCatching{program(PARTICLE_VERTEX,legacy)}.getOrElse{android.util.Log.e("BlowMagicAR","legacy AR particle shader failed",it);0}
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
        }catch(e:Exception){tell(tr("AR描画を開始できません。通常カメラへ戻ってください"));return}
        cameraProgram=runCatching{program("attribute vec2 p; attribute vec2 t; varying vec2 uv; void main(){gl_Position=vec4(p,0.,1.);uv=t;}",
            "#extension GL_OES_EGL_image_external : require\nprecision mediump float; uniform samplerExternalOES image; varying vec2 uv; void main(){gl_FragColor=texture2D(image,uv);}")}.getOrElse{android.util.Log.e("BlowMagicAR","camera shader failed",it);0}
        if(cameraProgram==0){tell(tr("AR描画を開始できません。通常カメラへ戻ってください"));return}
        meshProgram=runCatching{program("attribute vec3 p; attribute vec3 c; uniform mat4 mvp; varying vec3 color; void main(){gl_Position=mvp*vec4(p,1.);color=c;}",
            "precision mediump float; varying vec3 color; uniform float light; void main(){gl_FragColor=vec4(clamp(color*light,0.,1.),1.);}")}.getOrElse{android.util.Log.w("BlowMagicAR","mesh shader failed; creature hidden",it);0}
        particleProgram=runCatching{program(PARTICLE_VERTEX,"""
precision mediump float;
varying vec4 color;
varying vec3 fx;
void main(){
 vec2 p=gl_PointCoord*2.0-1.0;
 float r=length(p), a=atan(p.y,p.x), e=fx.x, t=fx.y+fx.z;
 float alpha=0.0;
 vec3 rgb=color.rgb;
 if(e<0.5){
   float w=p.y-0.21*sin(p.x*5.0+t);
   alpha=(exp(-24.0*abs(w))+0.4*exp(-30.0*abs(w-0.23)))*exp(-2.8*p.x*p.x);
 }else if(e<1.5){
   float rim=exp(-130.0*abs(r-0.82)*abs(r-0.82));
   float glint=exp(-22.0*length(p-vec2(-0.30,-0.45)));
   rgb=mix(0.5+0.5*cos(vec3(0.0,2.1,4.2)+a*2.0+t),vec3(1.0),clamp(glint*3.0,0.0,1.0));
   alpha=rim*0.72+glint+0.05*(1.0-smoothstep(0.6,0.83,r));
 }else if(e<2.5){
   float y=clamp((p.y+1.0)*0.5,0.0,1.0);
   float x=p.x+0.14*sin(p.y*10.0+t)+0.06*sin(p.y*23.0-t);
   float q=length(vec2(x/(0.16+0.52*y),(p.y+0.06)*1.05));
   float core=1.0-smoothstep(0.05,0.95,q);
   float streak=pow(max(0.0,cos(x*18.0+p.y*9.0+t)),7.0)*core;
   rgb=mix(vec3(1.0,0.12,0.015),vec3(1.0,0.96,0.68),clamp(core*core+streak*0.3,0.0,1.0));
   alpha=core*0.95;
 }else if(e<3.5){
   float ray=pow(abs(cos(a*3.0+t*0.08)),40.0);
   float branch=exp(-90.0*abs(r-0.54)*abs(r-0.54))*pow(abs(cos(a*6.0)),10.0);
   rgb=mix(vec3(0.12,0.55,0.95),vec3(0.96,1.0,1.0),ray);
   alpha=(ray+branch*0.60)*(1.0-smoothstep(0.75,0.97,r));
 }else if(e<4.5){
   float d=length(vec2(p.x/max(0.15,0.58*(p.y+0.95)),p.y));
   float edge=exp(-45.0*abs(d-0.83)*abs(d-0.83));
   float hi=exp(-25.0*length(p-vec2(-0.18,0.1)));
   rgb=mix(vec3(0.03,0.40,0.90),vec3(0.93,1.0,1.0),clamp(edge+hi*3.0,0.0,1.0));
   alpha=(0.28+edge*0.5+hi)*(1.0-smoothstep(0.82,1.0,d));
 }else{
   float x=p.x*cos(t)-p.y*sin(t), y=p.x*sin(t)+p.y*cos(t);
   float d=length(vec2(x/(0.35+0.12*abs(cos(t))),y/0.86));
   float vein=exp(-40.0*abs(x+0.06*y*y));
   rgb=mix(vec3(1.0,0.22,0.48),vec3(1.0,0.93,0.96),clamp(0.4-0.35*y+vein*0.25,0.0,1.0));
   alpha=1.0-smoothstep(0.80,1.0,d);
 }
 alpha=clamp(alpha*color.a*(1.0-smoothstep(0.90,1.0,max(abs(p.x),abs(p.y)))),0.0,1.0);
 gl_FragColor=vec4(clamp(rgb,0.0,1.0),alpha);
}
""".trimIndent())}.getOrElse{android.util.Log.w("BlowMagicAR","detailed AR particle shader failed; legacy sprite",it);particleShaderFallback()}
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
    // Transform raw camera-image coordinates into the displayed portrait view.
    private fun scanFaces(frame:Frame,now:Double){
        if(faceBusy||now-lastScan<.14)return
        lastScan=now
        val image=try{frame.acquireCameraImage()}catch(_:Exception){return}
        val iw=image.width.toDouble();val ih=image.height.toDouble()
        try{
            val raw=buffer(floatArrayOf(0f,0f,iw.toFloat(),0f,0f,ih.toFloat()))
            val out=buffer(FloatArray(6))
            frame.transformCoordinates2d(Coordinates2d.IMAGE_PIXELS,raw,Coordinates2d.VIEW_NORMALIZED,out)
            val x0=out.get(0).toDouble();val y0=out.get(1).toDouble();val dx=out.get(2)-x0;val dy=out.get(3)-y0;val ex=out.get(4)-x0;val ey=out.get(5)-y0
            val rotation=if(abs(dx)>abs(dy)){if(dx>0)0 else 180}else{if(dy>0)90 else 270}
            val intr=frame.camera.imageIntrinsics;val focal=intr.focalLength;val center=intr.principalPoint;val pose=frame.camera.pose
            val token=faceGeneration;faceBusy=true
            fun rawPoint(x:Double,y:Double):Pair<Double,Double> = when(rotation){90->Pair(y,ih-x);180->Pair(iw-x,ih-y);270->Pair(iw-y,x);else->Pair(x,y)}
            fun screenPoint(x:Double,y:Double):Pair<Double,Double>{val p=rawPoint(x,y);return Pair(x0+dx*p.first/iw+ex*p.second/ih,y0+dy*p.first/iw+ey*p.second/ih)}
            detector.process(InputImage.fromMediaImage(image,rotation)).addOnSuccessListener{found->
                val result=found.mapNotNull{face->
                    val b=face.boundingBox
                    val corners=listOf(screenPoint(b.left.toDouble(),b.top.toDouble()),screenPoint(b.right.toDouble(),b.top.toDouble()),screenPoint(b.left.toDouble(),b.bottom.toDouble()),screenPoint(b.right.toDouble(),b.bottom.toDouble()))
                    val minX=corners.minOf{it.first};val maxX=corners.maxOf{it.first};val minY=corners.minOf{it.second};val maxY=corners.maxOf{it.second}
                    val x=(minX+maxX)/2;val y=(minY+maxY)/2;val w=maxX-minX;val h=maxY-minY
                    if(x !in 0.0..1.0||y !in 0.0..1.0||w<=.015||h<=.015||focal[0]<=0||focal[1]<=0)return@mapNotNull null
                    val point=rawPoint(b.exactCenterX().toDouble(),b.exactCenterY().toDouble())
                    val depth=(.20*max(focal[0],focal[1])/max(1,max(b.width(),b.height()))).coerceIn(.45,8.0)
                    val p=pose.transformPoint(floatArrayOf(((point.first-center[0])/focal[0]*depth).toFloat(),(-(point.second-center[1])/focal[1]*depth).toFloat(),-depth.toFloat()))
                    ARFaceTarget(x,y,w,h,p[0].toDouble(),p[1].toDouble(),p[2].toDouble())
                }
                if(token==faceGeneration)faceBatch.set(FaceBatch(token,now,result))
            }.addOnFailureListener{if(token==faceGeneration)faceBatch.set(FaceBatch(token,now,emptyList()))}
                .addOnCompleteListener{image.close();faceBusy=false}
        }catch(_:Exception){image.close();faceBusy=false}
    }
    private fun mesh(model:Int){
        val t=simulation.time;val power=simulation.power;val glow=simulation.afterglow
        val faces=CreatureMesh.pose(model,t)+CreatureMesh.mouth(model,t,power,glow)+CreatureMesh.eyelids(model,t)
        if(faces.isEmpty()){count=0;return}
        val needed=faces.size*18
        if(meshScratch.size<needed)meshScratch=FloatArray(needed)
        val a=meshScratch;var j=0
        for(f in faces){
            val p=bounds.local(CreatureMesh.transform(model,f.a,f.part,f.jaw,t,power,glow))
            val q=bounds.local(CreatureMesh.transform(model,f.b,f.part,f.jaw,t,power,glow))
            val r=bounds.local(CreatureMesh.transform(model,f.c,f.part,f.jaw,t,power,glow))
            val ux=q.x-p.x;val uy=q.y-p.y;val uz=q.z-p.z;val vx=r.x-p.x;val vy=r.y-p.y;val vz=r.z-p.z
            val nx=uy*vz-uz*vy;val ny=uz*vx-ux*vz;val nz=ux*vy-uy*vx
            val len=max(.00001,sqrt(nx*nx+ny*ny+nz*nz));val shade=(.58+.42*abs((nx*.3+ny*.6+nz*.74)/len)).toFloat()
            val red=((f.color shr 16) and 255)/255f*shade
            val green=((f.color shr 8) and 255)/255f*shade
            val blue=(f.color and 255)/255f*shade
            a[j++]=p.x.toFloat();a[j++]=p.y.toFloat();a[j++]=p.z.toFloat();a[j++]=red;a[j++]=green;a[j++]=blue
            a[j++]=q.x.toFloat();a[j++]=q.y.toFloat();a[j++]=q.z.toFloat();a[j++]=red;a[j++]=green;a[j++]=blue
            a[j++]=r.x.toFloat();a[j++]=r.y.toFloat();a[j++]=r.z.toFloat();a[j++]=red;a[j++]=green;a[j++]=blue
        }
        val existing=vertices
        vertices=if(existing!=null&&existing.capacity()>=needed){existing.clear();existing.put(a,0,needed);existing.position(0);existing}else buffer(a)
        count=faces.size*3;modelKind=model
    }
    private fun clearSimulation(){captureReady=false;soundPower=0f;simulation.clear();lastTick=0;filteredARLight=1f;lastLightTick=0L;placed=false;touch=false;fastCameraFrames=0}
    private fun drawParticles(mvp:FloatArray,projection:FloatArray,size:Float){
        if(simulation.particles.isEmpty()||particleProgram==0)return
        val b=particleBuffer;b.clear()
        for(p in simulation.particles){val c=WorldMagicCore.color(p.effect)
            b.put(p.origin.x.toFloat());b.put(p.origin.y.toFloat());b.put(p.origin.z.toFloat())
            b.put(p.speed.toFloat());b.put(p.rise.toFloat());b.put(p.drift.toFloat())
            b.put(p.age.toFloat());b.put((p.id*2.39996).toFloat());b.put(p.effect.toFloat());b.put((p.yaw-aimYaw).toFloat())
            b.put(c[0]);b.put(c[1]);b.put(c[2]);b.put((p.opacity*(if(p.effect==1).58 else .9)).toFloat())
            b.put((p.radius*(if(p.effect==2)1+p.age else 1.0)).toFloat())}
        b.position(0);GL.glUseProgram(particleProgram);GL.glEnable(GL.GL_BLEND);GL.glBlendFunc(GL.GL_SRC_ALPHA,GL.GL_ONE_MINUS_SRC_ALPHA);GL.glDepthMask(false)
        GL.glUniformMatrix4fv(GL.glGetUniformLocation(particleProgram,"mvp"),1,false,mvp,0)
        GL.glUniform1f(GL.glGetUniformLocation(particleProgram,"pixels"),height*abs(projection[5])*size)
        val origin=GL.glGetAttribLocation(particleProgram,"origin");val motion=GL.glGetAttribLocation(particleProgram,"motion")
        val dynamics=GL.glGetAttribLocation(particleProgram,"dynamics");val col=GL.glGetAttribLocation(particleProgram,"c");val rad=GL.glGetAttribLocation(particleProgram,"radius")
        b.position(0);GL.glEnableVertexAttribArray(origin);GL.glVertexAttribPointer(origin,3,GL.GL_FLOAT,false,60,b)
        b.position(3);GL.glEnableVertexAttribArray(motion);GL.glVertexAttribPointer(motion,3,GL.GL_FLOAT,false,60,b)
        b.position(6);GL.glEnableVertexAttribArray(dynamics);GL.glVertexAttribPointer(dynamics,4,GL.GL_FLOAT,false,60,b)
        b.position(10);GL.glEnableVertexAttribArray(col);GL.glVertexAttribPointer(col,4,GL.GL_FLOAT,false,60,b)
        b.position(14);GL.glEnableVertexAttribArray(rad);GL.glVertexAttribPointer(rad,1,GL.GL_FLOAT,false,60,b)
        GL.glDrawArrays(GL.GL_POINTS,0,simulation.particles.size)
        GL.glDisableVertexAttribArray(origin);GL.glDisableVertexAttribArray(motion);GL.glDisableVertexAttribArray(dynamics);GL.glDisableVertexAttribArray(col);GL.glDisableVertexAttribArray(rad);GL.glDepthMask(true);GL.glDisable(GL.GL_BLEND)
    }
    override fun onDrawFrame(gl:GL10?){
        val drawStarted=android.os.SystemClock.elapsedRealtimeNanos()
        try{drawFrame()}finally{
            val cost=max(0.0,(android.os.SystemClock.elapsedRealtimeNanos()-drawStarted-cameraWaitNanos)/1_000_000.0)
            frameCostMs=if(frameCostMs==0.0)cost else frameCostMs*.9+cost*.1
            frameIntervalMs=ARRenderCadence.intervalMs(frameCostMs,if(fastCameraFrames>=8)cameraPeriodMs else 0.0,thermalLimited,
                simulation.power<.025 && simulation.particles.isEmpty() && !touch && !faceMode)
            if(running)devMetrics?.frame(frameIntervalMs,thermalLimited)
        }
    }
    private fun drawFrame(){
        cameraWaitNanos=0L
        GL.glClear(GL.GL_COLOR_BUFFER_BIT or GL.GL_DEPTH_BUFFER_BIT)
        val s=session ?: return
        // No.023-K: the camera feed must survive a rejected creature shader; only the
        // creature is hidden (the particle path has its own guard).
        if(!running || cameraProgram==0){captureReady=false;return}
        try{
            s.setCameraTextureName(texture);s.setDisplayGeometry(rotation(),width,height)
            val cameraWaitStarted=android.os.SystemClock.elapsedRealtimeNanos()
            val frame=s.update()
            cameraWaitNanos=android.os.SystemClock.elapsedRealtimeNanos()-cameraWaitStarted
            camera(frame)
            if(frame.timestamp>0L && frame.timestamp!=lastCameraTimestamp){
                if(lastCameraTimestamp>0L){
                    cameraPeriodMs=(frame.timestamp-lastCameraTimestamp)/1_000_000.0
                    fastCameraFrames=if(cameraPeriodMs in 10.0..22.0)min(12,fastCameraFrames+1) else 0
                }
                lastCameraTimestamp=frame.timestamp
            }
            if(resetTargetRequested){resetTargetRequested=false;pendingFloor=null;tap.set(null);resetTarget()}
            if(clearRequested){anchor?.detach();anchor=null;clearRequested=false;pendingFloor=null;tap.set(null);resetTarget();clearSimulation();tell(tr("床をタップして配置"))}
            val point=tap.getAndSet(null)
            val placementNow=android.os.SystemClock.elapsedRealtime()
            if(point!=null && (!faceMode||anchor==null)){pendingFloor=point;pendingFloorUntil=placementNow+ARPlacementPolicy.retryMillis;nextFloorProbe=0}
            if(pendingFloor!=null && placementNow>pendingFloorUntil){pendingFloor=null;tell(tr("床を認識できません。ゆっくりカメラを動かしてください"))}
            if(frame.camera.trackingState!=TrackingState.TRACKING){if(target.selected!=null||faces.isNotEmpty())resetTarget();clearSimulation();tell(tr("空間を認識中です"));return}
            val faceNow=android.os.SystemClock.elapsedRealtime()/1000.0
            if(faceMode&&anchor!=null){
                scanFaces(frame,faceNow)
                faceBatch.getAndSet(null)?.let{if(it.generation==faceGeneration){faces=it.faces;lastFaces=it.at;target.update(faces,it.at)}}
                if(faceNow-lastFaces>.5){faces=emptyList();target.clear()}
                if(point!=null){simulation.cancelEmission();target.select(faces,point.first.toDouble()/width,point.second.toDouble()/height,faceNow)}
                displayFaces=faces;displaySelected=target.selected
            }else if(pendingFloor!=null && placementNow>=nextFloorProbe){
                val p=pendingFloor!!;nextFloorProbe=placementNow+ARPlacementPolicy.retryIntervalMillis
                fun hits(x:Float,y:Float)=if(x in 0f..width.toFloat() && y in 0f..height.toFloat())frame.hitTest(x,y) else emptyList()
                fun valid(hit:com.google.ar.core.HitResult,polygon:Boolean):Boolean{
                    val plane=hit.trackable as? Plane ?: return false
                    return plane.trackingState==TrackingState.TRACKING && plane.type==Plane.Type.HORIZONTAL_UPWARD_FACING &&
                        ARPlacementPolicy.accepts(hit.distance.toDouble(),(frame.camera.pose.ty()-hit.hitPose.ty()).toDouble()) &&
                        (if(polygon)plane.isPoseInPolygon(hit.hitPose) else plane.isPoseInExtents(hit.hitPose))
                }
                val candidates=hits(p.first,p.second)
                val radius=min(width,height)*ARPlacementPolicy.neighborFraction
                val nearby=ARPlacementPolicy.neighbors(p.first.toDouble(),p.second.toDouble(),radius.toDouble()).map{Pair(it.first.toFloat(),it.second.toFloat())}
                val hit=candidates.firstOrNull{valid(it,true)} ?: candidates.firstOrNull{valid(it,false)}
                    ?:nearby.asSequence().flatMap{hits(it.first,it.second).asSequence()}.firstOrNull{valid(it,true)}
                if(hit!=null){
                    val next=hit.createAnchor()
                    anchor?.detach();anchor=next;pendingFloor=null;resetTarget();clearSimulation()
                    tell(tr("配置しました。息を吹くか長押しで魔法を放てます"))
                }else tell(tr("空間を認識中です"))
            }
            val a=anchor ?: run{clearSimulation();return}
            if(a.trackingState!=TrackingState.TRACKING){resetTarget();clearSimulation();return}
            placed=true;tell(if(faceMode){if(target.selected!=null)tr("人物を追跡中") else tr("顔の枠をタップして対象を選択")}else tr("配置しました。息を吹くか長押しで魔法を放てます"))
            val model=kind;val now=android.os.SystemClock.elapsedRealtime()
            if(modelKind!=model){bounds=WorldMagicCore.Bounds(model);simulation.clear();lastTick=0}
            if(lastScale!=scale||lastYaw!=yaw){simulation.clear();lastTick=0;lastScale=scale;lastYaw=yaw}
            if(lastTick==0L||now-lastTick>=frameIntervalMs-2){val dt=if(lastTick==0L)1.0/25 else (now-lastTick)/1000.0;lastTick=now
                var ready=true
                if(faceMode){val f=target.fresh(faceNow);if(f!=null){val p=a.pose.inverse().transformPoint(floatArrayOf(f.wx.toFloat(),f.wy.toFloat(),f.wz.toFloat()));val desired=atan2(-p[2].toDouble(),p[0].toDouble());aimYaw=ARTargetLock.turn(aimYaw,desired,dt);ready=hypot(p[0].toDouble(),p[2].toDouble())>.15&&abs(ARTargetLock.delta(aimYaw,desired))<.30}else ready=false
                    if(!ready){simulation.cancelEmission();touch=false}
                }else aimYaw=yaw.toDouble()*PI/180
                targetReady=ready;simulation.step(dt,if(ready)max(micPower,if(touch).75f else 0f).toDouble() else 0.0,model,effect,bounds,true,aimYaw);soundPower=if(ready)simulation.power.toFloat() else 0f;mesh(model)}
            val b=vertices ?: run{captureReady=false;return};if(count==0){captureReady=false;return}
            val m=modelMatrix;val v=viewMatrix;val p=projectionMatrix;val vm=viewModelMatrix;val mvp=mvpMatrix
            a.pose.toMatrix(m,0);Matrix.rotateM(m,0,(aimYaw*180/PI).toFloat(),0f,1f,0f)
            val size=ARPlacementPolicy.scale(model,scale.toDouble()).toFloat();Matrix.scaleM(m,0,size,size,size)
            frame.camera.getViewMatrix(v,0);frame.camera.getProjectionMatrix(p,0,.05f,100f)
            Matrix.multiplyMM(vm,0,v,0,m,0);Matrix.multiplyMM(mvp,0,p,0,vm,0)
            if(meshProgram==0){drawParticles(mvp,p,size);captureReady=frame.timestamp>0;return}
            GL.glEnable(GL.GL_DEPTH_TEST);GL.glDisable(GL.GL_CULL_FACE);GL.glUseProgram(meshProgram)
            GL.glUniformMatrix4fv(GL.glGetUniformLocation(meshProgram,"mvp"),1,false,mvp,0)
            // No.026-C: prevent noisy ambient estimates from flickering the creature.
            val measured=if(frame.lightEstimate.state==LightEstimate.State.VALID)frame.lightEstimate.pixelIntensity else 1f
            val lightTarget=if(measured.isFinite())measured.coerceIn(.45f,1.4f) else 1f
            val lightDt=if(lastLightTick==0L)1f/30f else ((now-lastLightTick)/1000f).coerceIn(0f,.1f)
            lastLightTick=now
            filteredARLight+=(lightTarget-filteredARLight)*(1f-kotlin.math.exp(-lightDt*5f))
            GL.glUniform1f(GL.glGetUniformLocation(meshProgram,"light"),filteredARLight)
            val pos=GL.glGetAttribLocation(meshProgram,"p");val col=GL.glGetAttribLocation(meshProgram,"c")
            b.position(0);GL.glEnableVertexAttribArray(pos);GL.glVertexAttribPointer(pos,3,GL.GL_FLOAT,false,24,b)
            b.position(3);GL.glEnableVertexAttribArray(col);GL.glVertexAttribPointer(col,3,GL.GL_FLOAT,false,24,b)
            GL.glDrawArrays(GL.GL_TRIANGLES,0,count);GL.glDisableVertexAttribArray(pos);GL.glDisableVertexAttribArray(col);drawParticles(mvp,p,size);captureReady=frame.timestamp>0
        }catch(e:Exception){resetTarget();clearSimulation();tell(tr("ARトラッキングエラー。通常カメラに戻ってください"))}
    }
}


// Debug builds only. Sampling every five seconds avoids frame-by-frame profiler overhead.
private class ARDevMetrics(private val context:android.content.Context){
    private var startNs=0L
    private var lastNs=0L
    private var frames=0
    private var worstGapNs=0L
    private var cpuStartMs=0L
    private var batteryStart=-1
    private val battery=context.getSystemService(android.os.BatteryManager::class.java)
    @Synchronized fun reset(){startNs=0;lastNs=0;frames=0;worstGapNs=0;cpuStartMs=0;batteryStart=-1}
    @Synchronized fun frame(targetIntervalMs:Long,thermalLimited:Boolean){
        val now=android.os.SystemClock.elapsedRealtimeNanos()
        if(startNs==0L){startNs=now;lastNs=now;cpuStartMs=android.os.Process.getElapsedCpuTime();batteryStart=battery?.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1;return}
        worstGapNs=max(worstGapNs,now-lastNs);lastNs=now;frames++
        val elapsed=(now-startNs)/1e9
        if(elapsed<5.0)return
        val cpuMs=android.os.Process.getElapsedCpuTime()-cpuStartMs
        val memory=android.os.Debug.MemoryInfo()
        android.os.Debug.getMemoryInfo(memory)
        val capacity=battery?.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
        android.util.Log.d("BlowMagicDev", "AR fps=${"%.1f".format(java.util.Locale.US,frames/elapsed)} minInstantFps=${"%.1f".format(java.util.Locale.US,1e9/max(1L,worstGapNs))} processCpuMs=$cpuMs pssKiB=${memory.totalPss} thermalLimited=$thermalLimited batteryPercent=$capacity batteryDeltaPercent=${if(capacity>=0&&batteryStart>=0)capacity-batteryStart else "unknown"} targetIntervalMs=$targetIntervalMs windowSec=${"%.1f".format(java.util.Locale.US,elapsed)}")
        startNs=now;frames=0;worstGapNs=0;cpuStartMs=android.os.Process.getElapsedCpuTime();batteryStart=capacity
    }
}

// Audio is local, no file output. A generation token prevents stale reads after pause.
private class WorldBreath(private val suppressed:()->Boolean) {
    @Volatile var power=0f
    @Volatile var sensitivity=1f
    @Volatile var status=tr("息検知 OFF")
    @Volatile private var generation=0
    @Volatile private var recorder:AudioRecord?=null
    @Volatile private var worker:Thread?=null
    @Synchronized fun start(){
        if(worker?.isAlive==true)return
        val token=++generation;status=tr("マイク準備中")
        worker=Thread{
            var local:AudioRecord?=null
            try{
                val rate=16000;val min=AudioRecord.getMinBufferSize(rate,AudioFormat.CHANNEL_IN_MONO,AudioFormat.ENCODING_PCM_16BIT);require(min>0)
                val r=AudioRecord(MediaRecorder.AudioSource.MIC,rate,AudioFormat.CHANNEL_IN_MONO,AudioFormat.ENCODING_PCM_16BIT,max(min,2048));local=r
                synchronized(this){if(token!=generation)return@Thread;check(r.state==AudioRecord.STATE_INITIALIZED);r.startRecording();check(r.recordingState==AudioRecord.RECORDSTATE_RECORDING);recorder=r;status=tr("息検知 ON")}
                val pcm=ShortArray(320);val detector=EnhancedBreathDetector()
                while(token==generation&&!Thread.currentThread().isInterrupted){val n=r.read(pcm,0,pcm.size);if(n<0)break;if(n>1){val value=detector.process(FloatArray(n){pcm[it]/32768f},sensitivity,suppressed=suppressed());if(token==generation)power=if(suppressed())0f else value}}
            }catch(e:Exception){if(token==generation){power=0f;status=tr("マイク利用不可・タッチ操作")}}
            finally{try{local?.stop()}catch(_:Exception){};local?.release();synchronized(this){if(recorder===local)recorder=null;if(worker===Thread.currentThread())worker=null;if(token==generation){power=0f;if(status==tr("息検知 ON"))status=tr("息検知停止・タッチ操作")}}}
        }.apply{name="ar-breath-input";start()}
    }
    @Synchronized fun stop(){generation++;power=0f;status=tr("息検知 OFF");try{recorder?.stop()}catch(_:Exception){};worker?.interrupt();worker=null}
}


private class FaceOverlay(context:android.content.Context):View(context){
    var faces:List<ARFaceTarget> = emptyList()
    var selected:ARFaceTarget?=null
    private val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{style=Paint.Style.STROKE}
    override fun onDraw(canvas:Canvas){super.onDraw(canvas)
        for(f in faces){val chosen=f==selected;paint.color=if(chosen)Color.GREEN else Color.WHITE;paint.strokeWidth=if(chosen)6f else 3f
            canvas.drawRoundRect(RectF(((f.x-f.w/2)*width).toFloat(),((f.y-f.h/2)*height).toFloat(),((f.x+f.w/2)*width).toFloat(),((f.y+f.h/2)*height).toFloat()),12f,12f,paint)}
    }
}

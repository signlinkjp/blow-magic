package jp.signlink.blowmagic

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.*
import android.media.*
import android.os.Bundle
import android.view.*
import android.widget.*
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.view.LifecycleCameraController
import androidx.camera.view.CameraController
import androidx.camera.core.ImageAnalysis
import androidx.camera.mlkit.vision.MlKitAnalyzer
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlin.math.*

class MainActivity : ComponentActivity() {
    private lateinit var preview: PreviewView
    private lateinit var particles: MagicView
    private lateinit var status: TextView
    private lateinit var cameraStatus: TextView
    private lateinit var meter: ProgressBar
    private lateinit var media: MagicMedia
    private var front=false
    private var micEnabled=true
    private var visible=false
    private var micThread: Thread?=null
    private var controller: LifecycleCameraController?=null
    private val faceDetector by lazy { FaceDetection.getClient(FaceDetectorOptions.Builder().setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST).setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL).enableTracking().build()) }
    private var cameraToken=0
    private lateinit var track: Switch
    private lateinit var micSwitch:Switch
    private lateinit var sensitivitySlider:SeekBar
    @Volatile private var generation=0
    @Volatile private var sensitivity=1f
    private var touch=false
    private var micPower=0f
    private val permissions=registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { if(visible){ startCamera(); startMic() } }
    private fun allowed(p:String)=ContextCompat.checkSelfPermission(this,p)==PackageManager.PERMISSION_GRANTED
    private fun dp(n:Int)=(n*resources.displayMetrics.density).toInt()
    private fun text(s:String, size:Float=14f)=TextView(this).apply { text=s; textSize=size; setTextColor(Color.WHITE) }
    private fun button(s:String)=Button(this).apply { text=s; isAllCaps=false; minHeight=dp(48) }
    private fun panel()=LinearLayout(this).apply { orientation=LinearLayout.VERTICAL; setPadding(dp(12),dp(8),dp(12),dp(8)); setBackgroundColor(0xDD101823.toInt()) }
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        micEnabled=MagicPreferences.mic(this);sensitivity=MagicPreferences.sensitivity(this)
        onBackPressedDispatcher.addCallback(this,object:androidx.activity.OnBackPressedCallback(true){override fun handleOnBackPressed(){if(!media.busy)finish() else if(media.recording)media.stop()}})
        val root=FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        preview=PreviewView(this).apply { implementationMode=PreviewView.ImplementationMode.COMPATIBLE; scaleType=PreviewView.ScaleType.FILL_CENTER }
        root.addView(preview,FrameLayout.LayoutParams(-1,-1))
        particles=MagicView(this)
        root.addView(particles,FrameLayout.LayoutParams(-1,-1))
        val top=panel()
        val header=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }
        header.addView(button("⌂").apply{contentDescription="ホームへ戻る";setOnClickListener{if(!media.busy)finish()}})
        header.addView(text("LIVE MAGIC",16f),LinearLayout.LayoutParams(0,-2,1f))
        header.addView(button("AR").apply { contentDescription="AR空間配置（試作）";setOnClickListener { if(!media.busy){ stopMic();cameraToken++; controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); startActivity(android.content.Intent(this@MainActivity,ARPlacementActivity::class.java)) } } })
        header.addView(button("🔄").apply { contentDescription="カメラ切替"; setOnClickListener { if(media.busy) return@setOnClickListener; front=!front; particles.setFront(front); track.isChecked=true; track.text=if(front) "口元自動追跡" else "相手の顔を自動追跡"; startCamera() } })
        top.addView(header); cameraStatus=text("カメラ準備中",12f); top.addView(cameraStatus)
        root.addView(top,FrameLayout.LayoutParams(-1,-2,Gravity.TOP))
        val bottom=panel(); val micRow=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }
        status=text("マイク準備中",13f); micRow.addView(status,LinearLayout.LayoutParams(0,-2,1f))
        micSwitch=Switch(this).apply { text="息検知"; setTextColor(Color.WHITE); isChecked=micEnabled; setOnCheckedChangeListener { _,checked -> micEnabled=checked;MagicPreferences.saveMic(this@MainActivity,checked); if(checked && visible){ if(allowed(Manifest.permission.RECORD_AUDIO)) startMic() else permissions.launch(arrayOf(Manifest.permission.RECORD_AUDIO)) }else stopMic() } };micRow.addView(micSwitch)
        bottom.addView(micRow); meter=ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal).apply { max=100 }; bottom.addView(meter,LinearLayout.LayoutParams(-1,dp(10)))
        val sensitivityRow=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }; sensitivityRow.addView(text("感度")); sensitivitySlider=SeekBar(this).apply { max=150; progress=((sensitivity-.5f)*100).toInt(); setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener { override fun onProgressChanged(s:SeekBar?,p:Int,u:Boolean){sensitivity=0.5f+p/100f;MagicPreferences.saveSensitivity(this@MainActivity,sensitivity)}; override fun onStartTrackingTouch(s:SeekBar?){}; override fun onStopTrackingTouch(s:SeekBar?){} }) };sensitivityRow.addView(sensitivitySlider,LinearLayout.LayoutParams(0,dp(40),1f)); bottom.addView(sensitivityRow);sensitivityRow.visibility=View.GONE
        track=Switch(this).apply { text="相手の顔を自動追跡"; setTextColor(Color.WHITE); isChecked=true; setOnCheckedChangeListener { _,on-> particles.autoTrack=on } }; bottom.addView(track);track.visibility=View.GONE
        val advanced=button("感度・追跡設定 ▾");bottom.addView(advanced);advanced.setOnClickListener{val show=track.visibility!=View.VISIBLE;track.visibility=if(show)View.VISIBLE else View.GONE;sensitivityRow.visibility=if(show)View.VISIBLE else View.GONE;advanced.text=if(show)"感度・追跡設定 ▴" else "感度・追跡設定 ▾"}
        particles.onManualOrigin={track.isChecked=false}
        particles.onFaceSelected={track.isChecked=true}
        val modelRow=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }
        val modelChoice=Spinner(this).apply { adapter=ArrayAdapter(this@MainActivity,android.R.layout.simple_spinner_dropdown_item,listOf("🐉 ドラゴン","🦖 恐竜")); visibility=View.GONE }
        val modelToggle=Switch(this).apply { text="3D合成";setTextColor(Color.WHITE);isChecked=false;setOnCheckedChangeListener { _,on->modelChoice.visibility=if(on) View.VISIBLE else View.GONE;particles.setCreature(if(on)modelChoice.selectedItemPosition.coerceAtLeast(0)+1 else 0) } }
        modelChoice.onItemSelectedListener=object:AdapterView.OnItemSelectedListener{override fun onNothingSelected(parent:AdapterView<*>?){};override fun onItemSelected(parent:AdapterView<*>?,view:View?,position:Int,id:Long){if(modelToggle.isChecked)particles.setCreature(position+1)}}
        modelRow.addView(modelToggle);modelRow.addView(modelChoice,LinearLayout.LayoutParams(0,dp(44),1f));bottom.addView(modelRow)
        val buttons=mutableListOf<Button>()
        val names=listOf("🌪️ 風","🫧 泡","🔥 炎","🧊 氷","💧 水","🌸 花")
        for(group in 0..1){ val row=LinearLayout(this); for(i in group*3 until group*3+3){ val b=button(names[i]); buttons.add(b); b.setOnClickListener { particles.effect=i; buttons.forEachIndexed { j,v->v.alpha=if(i==j)1f else 0.65f } }; b.alpha=if(i==1)1f else 0.65f; row.addView(b,LinearLayout.LayoutParams(0,dp(48),1f)) }; bottom.addView(row) }
        bottom.addView(button("魔法を放つ（長押し）").apply { setOnTouchListener { v,e -> when(e.actionMasked){ MotionEvent.ACTION_DOWN->{touch=true; refreshPower(); true}; MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL->{touch=false; refreshPower(); if(e.actionMasked==MotionEvent.ACTION_UP)v.performClick(); true}; else->true } } })
        val captureRow=LinearLayout(this)
        val photoButton=button("📷 写真"); val videoButton=button("● 動画"); val mediaStatus=text("",12f)
        captureRow.addView(photoButton,LinearLayout.LayoutParams(0,dp(48),1f));captureRow.addView(videoButton,LinearLayout.LayoutParams(0,dp(48),1f));bottom.addView(captureRow);bottom.addView(mediaStatus)
        media=MagicMedia(this,{w,h-> composite(w,h)}) { busy,recording,message ->
            photoButton.isEnabled=!busy;videoButton.isEnabled=!busy || recording;videoButton.text=if(recording) "■ 録画停止" else "● 動画";mediaStatus.text=message
        }
        photoButton.setOnClickListener {media.photo(preview.width,preview.height)};videoButton.setOnClickListener {if(media.recording)media.stop() else if(preview.previewStreamState.value==PreviewView.StreamState.STREAMING)media.start(preview.width,preview.height) else mediaStatus.text="カメラ映像を取得できません"}
        bottom.addView(text("画面タッチで手動指定・顔追跡は再ON可能",12f)); val controls=ScrollView(this).apply{isFillViewport=false;addView(bottom,FrameLayout.LayoutParams(-1,-2))};root.addView(controls,FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM));root.addOnLayoutChangeListener{_,_,topY,_,bottomY,_,_,_,_->val cap=((bottomY-topY)*.60).toInt();val h=if(bottom.measuredHeight>cap&&cap>0)cap else -2;if(controls.layoutParams.height!=h){controls.layoutParams=controls.layoutParams.apply{height=h}}}
        ViewCompat.setOnApplyWindowInsetsListener(root) { _,i -> val bars=i.getInsets(WindowInsetsCompat.Type.systemBars()); top.setPadding(dp(12),bars.top+dp(8),dp(12),dp(8)); bottom.setPadding(dp(12),dp(8),dp(12),bars.bottom+dp(8)); i }
        setContentView(root)
        val missing=(if(micEnabled&&!intent.getBooleanExtra("fromHome",false))listOf(Manifest.permission.CAMERA,Manifest.permission.RECORD_AUDIO)else listOf(Manifest.permission.CAMERA)).filterNot(::allowed)
        if(missing.isNotEmpty()) permissions.launch(missing.toTypedArray())
    }
    override fun onStart(){ super.onStart(); micEnabled=MagicPreferences.mic(this);sensitivity=MagicPreferences.sensitivity(this);micSwitch.isChecked=micEnabled;sensitivitySlider.progress=((sensitivity-.5f)*100).roundToInt();visible=true; media.resume(); particles.resume(); startCamera(); startMic() }
    override fun onStop(){ media.pause(); visible=false; touch=false; stopMic(); particles.pause(); cameraToken++; controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); particles.clearMouth(); super.onStop() }
    override fun onDestroy(){ media.close(); controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); if(faceDetectorInitialized) faceDetector.close(); super.onDestroy() }
    private fun composite(w:Int,h:Int):Bitmap? {
        if(!visible || preview.previewStreamState.value != PreviewView.StreamState.STREAMING || preview.width<=0 || preview.height<=0 || particles.width<=0 || particles.height<=0)return null
        val camera=preview.bitmap ?: return null
        try {
            val result=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);val canvas=Canvas(result)
            canvas.drawColor(Color.BLACK);canvas.drawBitmap(camera,null,Rect(0,0,w,h),Paint(Paint.FILTER_BITMAP_FLAG))
            canvas.save();canvas.scale(w.toFloat()/particles.width,h.toFloat()/particles.height);particles.snapshot(canvas);canvas.restore();return result
        } finally {camera.recycle()}
    }
    private var faceDetectorInitialized=false
    private fun startCamera(){
        if(!allowed(Manifest.permission.CAMERA)){ cameraStatus.text="カメラ許可なし（設定で変更）"; return }
        val token=++cameraToken
        try {
            controller?.clearImageAnalysisAnalyzer(); controller?.unbind()
            val ctrl=LifecycleCameraController(this); controller=ctrl
            ctrl.cameraSelector=if(front) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
            ctrl.setEnabledUseCases(CameraController.IMAGE_ANALYSIS)
            run {
                val detector=faceDetector; faceDetectorInitialized=true
                ctrl.setImageAnalysisAnalyzer(ContextCompat.getMainExecutor(this), MlKitAnalyzer(listOf(detector),ImageAnalysis.COORDINATE_SYSTEM_VIEW_REFERENCED,ContextCompat.getMainExecutor(this)){ result ->
                    if(visible && token==cameraToken){
                        val faces=runCatching { result.getValue(detector) }.getOrNull().orEmpty()
                        if(!front) particles.updateFaces(faces.map { it.boundingBox })
                        val face=if(front) faces.maxByOrNull { it.boundingBox.width().toLong()*it.boundingBox.height() } else faces.firstOrNull { it.trackingId == particles.selectedFaceId } ?: faces.minByOrNull { val b=it.boundingBox; val x=b.exactCenterX()-particles.selectedX; val y=b.exactCenterY()-particles.selectedY; x*x+y*y }
                        if(!front && face!=null){particles.selectedFaceId=face.trackingId;particles.selectedX=face.boundingBox.exactCenterX();particles.selectedY=face.boundingBox.exactCenterY()}
                        val left=face?.getLandmark(FaceLandmark.MOUTH_LEFT)?.position
                        val right=face?.getLandmark(FaceLandmark.MOUTH_RIGHT)?.position
                        val lower=face?.getLandmark(FaceLandmark.MOUTH_BOTTOM)?.position
                        if(!front && face!=null){particles.setMouth(face.boundingBox.exactCenterX(),face.boundingBox.exactCenterY())} else if(front && left!=null && right!=null){ val x=(left.x+right.x)/2f; val y=(left.y+right.y)/2f; particles.setMouth(x,if(lower!=null) (y+lower.y)/2f else y) } else particles.clearMouth()
                    }
                })
            }
            preview.controller=ctrl; ctrl.bindToLifecycle(this); cameraStatus.text=""
        } catch(e:Exception){ cameraStatus.text="カメラ利用不可"; controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); particles.clearMouth() }
    }
    private fun refreshPower(){ val p=max(if(touch)0.75f else 0f,micPower); particles.power=p; meter.progress=(p*100).toInt() }
    private fun stopMic(){ generation++; micThread?.interrupt(); micThread=null; micPower=0f; refreshPower(); status.text="息検知 OFF" }
    private fun startMic(){
        if(!visible || !micEnabled) return
        if(!allowed(Manifest.permission.RECORD_AUDIO)){status.text="マイク許可なし・タッチ操作"; return}
        if(micThread?.isAlive==true) return
        val token=++generation; status.text="マイク準備中"
        micThread=Thread {
            var recorder:AudioRecord?=null
            try {
                val rate=16000; val minBuffer=AudioRecord.getMinBufferSize(rate,AudioFormat.CHANNEL_IN_MONO,AudioFormat.ENCODING_PCM_16BIT); require(minBuffer>0)
                val r=AudioRecord(MediaRecorder.AudioSource.MIC,rate,AudioFormat.CHANNEL_IN_MONO,AudioFormat.ENCODING_PCM_16BIT,max(minBuffer,2048)); recorder=r; check(r.state==AudioRecord.STATE_INITIALIZED); r.startRecording(); check(r.recordingState==AudioRecord.RECORDSTATE_RECORDING)
                runOnUiThread { if(token==generation)status.text="息検知 ON" }
                val pcm=ShortArray(320); val detector=BreathDetector()
                while(token==generation && !Thread.currentThread().isInterrupted){ val n=r.read(pcm,0,pcm.size); if(n<0)error("audio read"); if(n>1){val p=detector.process(FloatArray(n){pcm[it]/32768f},sensitivity); runOnUiThread { if(token==generation && visible){micPower=p; refreshPower()} } } }
            }catch(e:Exception){runOnUiThread { if(token==generation){micPower=0f; refreshPower(); status.text="マイク利用不可・タッチ操作"} }} finally { try{recorder?.stop()}catch(_:Exception){}; recorder?.release() }
        }.apply { name="breath-input"; start() }
    }
}

private class MagicView(context:android.content.Context):View(context){
    var effect=1; var power=0f; var autoTrack=true; var onManualOrigin:(()->Unit)?=null; var onFaceSelected:(()->Unit)?=null
    var selectedFaceId:Int?=null; var selectedX=0f; var selectedY=0f
    private var faceBoxes:List<Rect> = emptyList()
    private var selectingFace=false
    fun updateFaces(boxes:List<Rect>){faceBoxes=boxes}
    private var running=false; private var ox=0.5f; private var oy=0.32f; private var front=false; private var creature=0; private val paint=Paint(Paint.ANTI_ALIAS_FLAG)
    private var mouth:PointF?=null; private var mouthTime=0L; private var last=0L
    private var afterglow=0f; private var lastShot=-10.0
    private data class Particle(val kind:Int,var x:Float,var y:Float,val vx:Float,val vy:Float,val radius:Float,var age:Float,val ttl:Float,val spin:Float,val flight:Float?=null,val seed:Float=0f)
    private val items=mutableListOf<Particle>()
    private val rng=kotlin.random.Random.Default
    fun setCreature(kind:Int){creature=kind;items.clear();lastShot=-10.0;afterglow=0f;invalidate()}
    fun setFront(value:Boolean){selectedFaceId=null;faceBoxes=emptyList();front=value;ox=.5f;oy=if(value).42f else .32f;autoTrack=true;items.clear();clearMouth()}
    fun setMouth(x:Float,y:Float){mouth=PointF(x,y); mouthTime=android.os.SystemClock.elapsedRealtime()}
    fun clearMouth(){mouth=null; mouthTime=0L}
    fun resume(){running=true; last=0; lastShot=-10.0; afterglow=0f; invalidate()}; fun pause(){running=false; power=0f; items.clear(); lastShot=-10.0; afterglow=0f; clearMouth(); invalidate()}
    override fun onTouchEvent(e:MotionEvent):Boolean { if(selectingFace && e.actionMasked==MotionEvent.ACTION_MOVE)return true; if(e.actionMasked==MotionEvent.ACTION_UP || e.actionMasked==MotionEvent.ACTION_CANCEL)selectingFace=false; if(e.actionMasked==MotionEvent.ACTION_DOWN && !front){val hit=faceBoxes.firstOrNull { it.contains(e.x.toInt(),e.y.toInt()) }; if(hit!=null){selectedX=hit.exactCenterX();selectedY=hit.exactCenterY();selectedFaceId=null;autoTrack=true;onFaceSelected?.invoke();selectingFace=true;return true}}; if(e.actionMasked==MotionEvent.ACTION_DOWN || e.actionMasked==MotionEvent.ACTION_MOVE){autoTrack=false; onManualOrigin?.invoke(); ox=(e.x/max(1,width)).coerceIn(0f,1f); oy=(e.y/max(1,height)).coerceIn(0f,1f)}; if(e.actionMasked==MotionEvent.ACTION_UP)performClick(); return true }
    override fun performClick():Boolean{super.performClick(); return true}
    private fun rand(a:Float,b:Float)=a+rng.nextFloat()*(b-a)
    fun snapshot(c:Canvas){if(running)drawScene(c,false)}
    override fun onDraw(c:Canvas){super.onDraw(c);if(running){drawScene(c,true);postInvalidateDelayed(33)}}
    private fun drawScene(c:Canvas,advance:Boolean){
        val now=if(advance || last==0L)android.os.SystemClock.elapsedRealtime() else last; val dt=if(!advance || last==0L)0f else ((now-last)/1000f).coerceIn(0f,.05f); if(advance)last=now
        val d=resources.displayMetrics.density; val it=items.iterator()
        while(advance && it.hasNext()){ val p=it.next(); val move=p.flight?.let{MagicMath.flightStep(p.age,dt,it)} ?: dt; p.age+=dt; p.x+=p.vx*move; p.y+=p.vy*move; if(p.age>=p.ttl)it.remove() }
        val m=mouth?.takeIf { autoTrack && now-mouthTime<450 && it.x in 0f..width.toFloat() && it.y in 0f..height.toFloat() }
        val tx=m?.x ?: ox*width; val ty=m?.y ?: oy*height; val flip=tx<width*.5f
        val cx=width*(if(flip).78f else .22f);val cy=height*.49f;val scale=min(width,height)*.155f;val time=(now%1000000)/1000.0
        val shotTime=now/1000.0
        if(advance && power>.025f)lastShot=shotTime
        afterglow=(1.0-(shotTime-lastShot)/1.1).coerceIn(0.0,1.0).toFloat()
        var sx=if(front)tx else width*.5f;var sy=if(front)ty else height*.60f
        if(creature!=0){paint.shader=RadialGradient(cx,cy+scale*.99f,scale*.9f,intArrayOf(0x55000000,Color.TRANSPARENT),null,Shader.TileMode.CLAMP);paint.style=Paint.Style.FILL;c.drawOval(cx-scale*.9f,cy+scale*.85f,cx+scale*.9f,cy+scale*1.13f,paint);paint.shader=null;val muzzle=CreatureMesh.muzzle(kind=creature,flip=flip,time=time,power=power.toDouble(),afterglow=afterglow.toDouble());sx=cx+muzzle.x.toFloat()*scale;sy=cy+muzzle.y.toFloat()*scale
            for(face in CreatureMesh.frame(creature,flip,time,power.toDouble(),afterglow.toDouble(),true)){paint.shader=null;paint.style=Paint.Style.FILL;paint.color=0xff000000.toInt() or MediaMath.litColor(face.color,face.shade,power.toDouble(),effect==2);val path=Path().apply{moveTo(cx+face.a.x.toFloat()*scale,cy+face.a.y.toFloat()*scale);lineTo(cx+face.b.x.toFloat()*scale,cy+face.b.y.toFloat()*scale);lineTo(cx+face.c.x.toFloat()*scale,cy+face.c.y.toFloat()*scale);close()};c.drawPath(path,paint)} }
        if(advance && power>.025f){val spread=if(effect==2)75f else 125f; val speed=if(effect==2)260f else 150f
            repeat(MagicMath.spawnCount(power,items.size)){val flight=if(front)null else .34f; val vx=flight?.let{MagicMath.flightVelocity(sx,tx+rand(-12f,12f)*d,it)} ?: rand(-spread,spread)*power*d;val vy=flight?.let{MagicMath.flightVelocity(sy,ty+rand(-12f,12f)*d,it)} ?: -(speed+rand(0f,100f))*max(.35f,power)*d;val rr=if(effect==2)rand(7f,15f)*(.6f+power) else if(effect==1)rand(7f,19f)*(.7f+power) else rand(6f,17f)*(.65f+power)
                val ttl=if(effect==2)rand(.48f,.78f) else if(effect==1)rand(1.1f,2.1f) else rand(.55f,1.15f)
                items.add(Particle(effect,sx,sy,vx,vy,rr*d,0f,ttl,rand(0f,360f),flight,rand(0f,100f)))} }
        for(p in items){val f=p.age/p.ttl; val a=((1-f)*255).toInt().coerceIn(0,255); val x=p.x; val y=p.y; paint.shader=null; paint.style=Paint.Style.FILL; paint.alpha=255
            when(p.kind){
                1->{ // 泡: 縁・ハイライト・揺れ・はじけ
                    val wob=sin(p.age*7+p.seed)*p.radius*.12f; val bob=sin(p.age*4.3f+p.seed*2)*p.radius*.08f; val bx=x+wob; val by=y+bob; val r=p.radius*(.75f+f*.65f)
                    paint.shader=RadialGradient(bx,by,r,intArrayOf(Color.TRANSPARENT,Color.argb((a*.10f).toInt(),80,220,255),Color.argb((a*.30f).toInt(),255,140,220),Color.TRANSPARENT),floatArrayOf(.2f,.62f,.9f,1f),Shader.TileMode.CLAMP); c.drawCircle(bx,by,r,paint); paint.shader=null
                    paint.style=Paint.Style.STROKE; paint.strokeWidth=max(1.1f,r*.10f); paint.shader=SweepGradient(bx,by,intArrayOf(Color.argb(a,255,255,255),Color.argb((a*.55f).toInt(),255,125,220),Color.argb((a*.75f).toInt(),230,255,255),Color.argb(a,255,255,255)),null); c.drawCircle(bx,by,r,paint); paint.shader=null
                    paint.style=Paint.Style.FILL; paint.color=Color.argb((a*.9f).toInt(),255,255,255); c.drawOval(bx-r*.55f,by-r*.62f,bx+r*.0f,by-r*.36f,paint)
                    paint.color=Color.argb((a*.35f).toInt(),255,255,255); c.drawOval(bx+r*.28f,by+r*.30f,bx+r*.56f,by+r*.46f,paint)
                    if(f>.86f){val pr=r*(1+(f-.86f)*6);paint.style=Paint.Style.STROKE;paint.color=Color.argb(((1-f)/.14f*.7f*255).toInt().coerceIn(0,255),120,235,255);paint.strokeWidth=1.2f*d;c.drawCircle(bx,by,pr,paint);paint.style=Paint.Style.FILL}
                }
                2->{ // 炎: 白い芯・黄・橙・残り火・煙
                    val r=p.radius*(1+f*1.5f); val sway=sin(p.age*11+p.seed)*r*.22f
                    paint.shader=RadialGradient(x+sway,y,r*1.45f,intArrayOf(Color.argb(a,255,255,255),Color.argb((a*.9f).toInt(),255,240,90),Color.argb((a*.62f).toInt(),255,130,20),Color.argb(0,255,40,0)),floatArrayOf(0f,.35f,.7f,1f),Shader.TileMode.CLAMP); c.drawOval(x-r+sway,y-r*1.35f,x+r+sway,y+r*1.35f,paint); paint.shader=null
                    paint.shader=RadialGradient(x,y,r*.8f,intArrayOf(Color.argb((a*.95f).toInt(),255,255,255),Color.argb((a*.45f).toInt(),255,245,120),Color.TRANSPARENT),null,Shader.TileMode.CLAMP); c.drawOval(x-r*.42f+sway*.5f,y-r*.55f,x+r*.42f+sway*.5f,y+r*.7f,paint); paint.shader=null
                    if((p.seed%1f)>.55f){val er=p.radius*.16f+0.8f*d;paint.color=Color.argb((a*(.55f+.45f*sin(p.age*40+p.seed))).toInt().coerceIn(0,255),255,240,180);c.drawCircle(x-r*.6f+sway,y-r*1.1f,er,paint)}
                    if(f>.45f){val sr=p.radius*(1.6f+f*1.2f);paint.color=Color.argb(((f-.45f)/.55f*(1-f)*.5f*255).toInt().coerceIn(0,255),140,140,145);c.drawCircle(x+sway*2,y-sr*1.2f,sr,paint)}
                }
                0->{val r=p.radius*(.9f+f*.9f);val ph=p.age*9+p.seed;for(k in 0..2){val off=k*r*.42f;val path=Path();path.moveTo(x-r*2.2f+off,y+r-off*.8f);path.quadTo(x+sin(ph+k)*r*.6f,y-r*1.5f+off,x+r*2.2f+off,y-r+off*.8f);paint.style=Paint.Style.STROKE;paint.strokeCap=Paint.Cap.ROUND;paint.color=Color.argb((a*.18f).toInt(),120,225,255);paint.strokeWidth=r*.42f;c.drawPath(path,paint);paint.color=Color.argb((a*.85f).toInt(),255,255,255);paint.strokeWidth=max(1f,r*.10f);c.drawPath(path,paint)};paint.style=Paint.Style.FILL}
                4->{val r=p.radius*(.7f+f*.7f);paint.shader=RadialGradient(x-r*.2f,y-r*.35f,r*1.4f,intArrayOf(Color.argb(a,255,255,255),Color.argb((a*.8f).toInt(),30,210,255),Color.argb((a*.25f).toInt(),0,80,255)),null,Shader.TileMode.CLAMP);c.drawOval(x-r*.55f,y-r,x+r*.55f,y+r,paint);paint.shader=null}
                5->{val r=p.radius*(.7f+f*.7f);c.save();c.translate(x,y);c.rotate(p.spin+f*286);paint.shader=LinearGradient(0f,-r,0f,r,Color.argb(a,255,255,255),Color.argb(a,255,110,180),Shader.TileMode.CLAMP);c.drawOval(-r*.45f,-r,r*.45f,r,paint);paint.shader=null;c.restore()}
                3->{ // Ice: six crystal rays, not wind
                    val r=p.radius*(.7f+f*.7f)
                    val path=Path()
                    for(i in 0 until 6){val angle=i*Math.PI/3.0+p.spin*Math.PI/180.0;path.moveTo(x,y);path.lineTo(x+(cos(angle)*r).toFloat(),y+(sin(angle)*r).toFloat())}
                    paint.style=Paint.Style.STROKE;paint.strokeCap=Paint.Cap.ROUND
                    paint.color=Color.argb(a,80,220,255);paint.strokeWidth=3*d;c.drawPath(path,paint)
                    paint.color=Color.argb(a,255,255,255);paint.strokeWidth=d;c.drawPath(path,paint);paint.style=Paint.Style.FILL
                }
                else->Unit
            }
        }
    }
}


internal object MagicPreferences{
    fun store(c:android.content.Context)=c.getSharedPreferences("blow_magic_settings",android.content.Context.MODE_PRIVATE)
    fun mic(c:android.content.Context)=store(c).getBoolean("mic",true)
    fun sensitivity(c:android.content.Context)=store(c).getFloat("sensitivity",1f).coerceIn(.5f,2f)
    fun saveMic(c:android.content.Context,v:Boolean){store(c).edit().putBoolean("mic",v).apply()}
    fun saveSensitivity(c:android.content.Context,v:Float){store(c).edit().putFloat("sensitivity",v.coerceIn(.5f,2f)).apply()}
}
class HomeActivity:ComponentActivity(){
    private var pendingAR=false
    private var showingSettings=false
    private val permissions=registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()){result->
        if(ContextCompat.checkSelfPermission(this,Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED)launchCamera(pendingAR)
        else Toast.makeText(this,"カメラ許可が必要です。設定から変更できます。",Toast.LENGTH_LONG).show()
    }
    private fun dp(n:Int)=(n*resources.displayMetrics.density).toInt()
    private fun label(s:String,size:Float)=TextView(this).apply{text=s;textSize=size;setTextColor(Color.WHITE)}
    private fun action(s:String,fn:()->Unit)=Button(this).apply{text=s;isAllCaps=false;minHeight=dp(56);setOnClickListener{fn()}}
    private fun screen():LinearLayout{
        val scroll=ScrollView(this).apply{isFillViewport=true;setBackgroundColor(0xff10192e.toInt())}
        val panel=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;setPadding(dp(24),dp(24),dp(24),dp(24))}
        scroll.addView(panel,FrameLayout.LayoutParams(-1,-2))
        ViewCompat.setOnApplyWindowInsetsListener(scroll){_,i->val b=i.getInsets(WindowInsetsCompat.Type.systemBars());panel.setPadding(dp(24)+b.left,dp(24)+b.top,dp(24)+b.right,dp(24)+b.bottom);i}
        setContentView(scroll);return panel
    }
    override fun onCreate(savedInstanceState:Bundle?){super.onCreate(savedInstanceState);pendingAR=savedInstanceState?.getBoolean("pendingAR")?:false;onBackPressedDispatcher.addCallback(this,object:androidx.activity.OnBackPressedCallback(true){override fun handleOnBackPressed(){if(showingSettings)showHome() else finish()}});if(savedInstanceState?.getBoolean("settings")==true)showSettings() else showHome()}
    override fun onSaveInstanceState(outState:Bundle){outState.putBoolean("pendingAR",pendingAR);outState.putBoolean("settings",showingSettings);super.onSaveInstanceState(outState)}
    private fun openCamera(ar:Boolean){
        pendingAR=ar
        val required=mutableListOf(Manifest.permission.CAMERA)
        if(MagicPreferences.mic(this))required.add(Manifest.permission.RECORD_AUDIO)
        val missing=required.filter{ContextCompat.checkSelfPermission(this,it)!=PackageManager.PERMISSION_GRANTED}
        if(missing.isEmpty())launchCamera(ar) else permissions.launch(missing.toTypedArray())
    }
    private fun launchCamera(ar:Boolean){
        val dest=if(ar)ARPlacementActivity::class.java else MainActivity::class.java
        startActivity(android.content.Intent(this,dest).putExtra("fromHome",true))
    }
    private fun showHome(){
        showingSettings=false
        val p=screen();p.addView(action("⚙ 設定"){showSettings()})
        p.addView(label("✦ 息で、世界に魔法を。",16f).apply{setTextColor(0xff79e9c5.toInt());setPadding(0,dp(24),0,dp(8))})
        p.addView(label("BLOW\nMAGIC!!",44f).apply{setTypeface(null,Typeface.BOLD)})
        p.addView(label("いつもの景色が、魔法の世界に。",18f).apply{setPadding(0,dp(8),0,dp(20))})
        p.addView(action("📷 LIVE MAGIC\n通常カメラ・自撮り・魔法"){openCamera(false)})
        p.addView(action("🐉 AR MAGIC\n現実空間にドラゴン・恐竜を配置"){openCamera(true)})
        p.addView(label("🌪️  🫧  🔥  🧊  💧  🌸",22f).apply{setPadding(0,dp(24),0,dp(8))})
        p.addView(label("写真・動画を保存して楽しもう。",15f))
        p.addView(label("AR非対応端末は通常カメラで遊べます。\nv0.5.0 • 開発版",13f))
    }
    private fun showSettings(){
        showingSettings=true
        val p=screen();p.addView(action("〈 ホーム"){showHome()});p.addView(label("設定",28f))
        p.addView(Switch(this).apply{text="息検知";setTextColor(Color.WHITE);isChecked=MagicPreferences.mic(this@HomeActivity);setOnCheckedChangeListener{_,on->MagicPreferences.saveMic(this@HomeActivity,on)}})
        val value=label("感度 "+String.format(java.util.Locale.US,"%.2f",MagicPreferences.sensitivity(this)),16f);p.addView(value)
        p.addView(SeekBar(this).apply{max=150;progress=((MagicPreferences.sensitivity(this@HomeActivity)-.5f)*100).toInt();setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{override fun onProgressChanged(s:SeekBar?,n:Int,u:Boolean){val v=.5f+n/100f;MagicPreferences.saveSensitivity(this@HomeActivity,v);value.text="感度 "+String.format(java.util.Locale.US,"%.2f",v)};override fun onStartTrackingTouch(s:SeekBar?){};override fun onStopTrackingTouch(s:SeekBar?){}})})
        p.addView(action("操作設定を初期値へ戻す"){MagicPreferences.saveMic(this,true);MagicPreferences.saveSensitivity(this,1f);showSettings()})
        p.addView(label("遊び方\n通常カメラ：魔法を選び、息を吹くか長押しで発射。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。",16f))
        p.addView(label("プライバシー・権限\n顔の位置と息は端末内で処理します。顔による個人識別は行いません。音声は保存しません。作品は撮影操作で保存します。",16f).apply{setPadding(0,dp(20),0,0)})
        p.addView(action("端末のアプリ設定を開く"){startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,android.net.Uri.parse("package:$packageName")))})
        p.addView(label("BLOW MAGIC!! v0.5.0（開発版）\n現在は日本語UIです。",14f))
    }
}

package jp.signlink.blowmagic

import android.Manifest
import android.app.AlertDialog
import android.content.pm.PackageManager
import android.graphics.*
import android.media.*
import android.os.Bundle
import android.util.Log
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
import java.io.File
import kotlin.math.*

class MainActivity : ComponentActivity() {
    private lateinit var preview: PreviewView
    private var stage: CreatureStageView? = null
    private var stageKind = 0
    private var totalStage = 0
    /** Creature chosen by the launch intent (`-es stage trex|dragon`); 0 = let the UI decide. */
    private var stageIntent = 0
    private var labEffect:Int?=null
    private var customSelection:((android.net.Uri)->Unit)?=null
    private val customPicker=registerForActivityResult(ActivityResultContracts.OpenDocument()){uri->if(uri!=null)customSelection?.invoke(uri)}
    private lateinit var particles: MagicView
    private lateinit var status: TextView
    private lateinit var cameraStatus: TextView
    private lateinit var quickPhotoButton: Button
    private lateinit var quickVideoButton: Button
    private lateinit var quickMediaStatus: TextView
    private lateinit var quickShareButton: Button
    private lateinit var meter: ProgressBar
    private lateinit var media: MagicMedia
    private lateinit var sfx:MagicAudio
    /** No.028-C: T-set「バイブ」. Shares the activity's lifetime with the audio engine. */
    private lateinit var haptics:MagicHaptics
    private var front=false
    private var micEnabled=true
    private var visible=false
    private var micThread: Thread?=null
    private val micLock=Any()
    private val micDelivery=java.util.concurrent.atomic.AtomicBoolean(false)
    @Volatile private var pendingMicPower=0f
    @Volatile private var pendingMicToken=0
    private var liveRecorder:AudioRecord?=null
    private var controller: LifecycleCameraController?=null
    private val faceDetector by lazy { FaceDetection.getClient(FaceDetectorOptions.Builder().setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST).setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL).enableTracking().build()) }
    private var cameraToken=0
    /** No.025: true while the controller is bound to this activity's lifecycle. */
    private var cameraBound=false
    private lateinit var track: Switch
    private lateinit var micSwitch:Switch
    private lateinit var sensitivitySlider:SeekBar
    @Volatile private var generation=0
    @Volatile private var sensitivity=1f
    /** No.025: repaints the 小/標準/大 row when the creature in play changes the automatic level. */
    private var paintFlameLevel:((Int)->Unit)?=null
    private var touch=false
    private var micPower=0f
    private val permissions=registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { if(visible){ startCamera(); startMic() } }
    private fun allowed(p:String)=ContextCompat.checkSelfPermission(this,p)==PackageManager.PERMISSION_GRANTED
    private fun dp(n:Int)=(n*resources.displayMetrics.density).toInt()
    private fun text(s:String, size:Float=14f)=TextView(this).apply { text=s; textSize=size; setTextColor(Color.WHITE) }
    private fun button(s:String)=Button(this).apply { text=s; isAllCaps=false; minHeight=dp(48);setSingleLine(false) }
    private fun panel()=LinearLayout(this).apply { orientation=LinearLayout.VERTICAL; setPadding(dp(12),dp(8),dp(12),dp(8)); setBackgroundColor(0xDD101823.toInt()) }
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        MagicLanguage.load(this)
        sfx=MagicAudio(this)
        haptics=MagicHaptics(this)
        micEnabled=MagicPreferences.mic(this);sensitivity=MagicPreferences.sensitivity(this)
        onBackPressedDispatcher.addCallback(this,object:androidx.activity.OnBackPressedCallback(true){override fun handleOnBackPressed(){if(!media.busy)finish() else if(media.recording)media.stop()}})
        val root=FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        preview=PreviewView(this).apply { implementationMode=PreviewView.ImplementationMode.COMPATIBLE; scaleType=PreviewView.ScaleType.FILL_CENTER }
        root.addView(preview,FrameLayout.LayoutParams(-1,-1))
        stage=CreatureStageView(this).apply { visibility=View.GONE }
        root.addView(stage,FrameLayout.LayoutParams(-1,-1))
        particles=MagicView(this)
        val debugBuild=(applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE)!=0
        particles.gpuPreviewRequested = debugBuild && intent.getBooleanExtra("gpu_magic",false)
        particles.batchRequested = debugBuild && intent.getBooleanExtra("gpu_batch",false)
        labEffect=if(debugBuild)intent.getIntExtra("magic_lab_effect",-1).takeIf{it in 0..5}else null
        labEffect?.let{particles.effect=it;particles.setFront(true)}
        stage?.onRenderStall={ if(stageKind==99){particles.custom3D=false;stage?.visibility=View.GONE;stageKind=0}else if(stageKind!=0){ particles.setCreature(stageKind); Log.w("CreatureStage","STAGE_FALLBACK render-stall kind=$stageKind") } }
        particles.stageMouth={ stage?.mouthPoint() }
        particles.stageShadow={ stage?.takeIf { it.visibility==View.VISIBLE && it.ready }?.feetPoint() }
        particles.onCastFrame={effect,kind,power->stage?.setEffect(effect);val ready=!particles.custom3D || stage?.mouthPoint()!=null;val live=ready && visible && preview.previewStreamState.value==PreviewView.StreamState.STREAMING;sfx.update(effect,kind,if(ready)power else 0f,touch && ready,live);haptics.update(if(ready)power else 0f,touch && ready,live)}
        particles.allowHighRate={ ::media.isInitialized && !media.busy }
        root.addView(particles,FrameLayout.LayoutParams(-1,-1))
        haptics.feedbackView=particles
        val top=panel()
        val header=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }
        header.addView(button("⌂").apply{contentDescription=tr("ホームへ戻る");setOnClickListener{if(!media.busy)finish()}})
        header.addView(text("LIVE MAGIC",16f),LinearLayout.LayoutParams(0,-2,1f))
        header.addView(button("AR").apply { contentDescription=tr("AR空間配置（試作）");setOnClickListener { if(!media.busy){ touch=false;sfx.pause();stopMic();cameraToken++; controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); startActivity(android.content.Intent(this@MainActivity,ARPlacementActivity::class.java)) } } })
        header.addView(button("🔄").apply { contentDescription=tr("カメラ切替"); setOnClickListener { if(media.busy) return@setOnClickListener; touch=false;micPower=0f;refreshPower();sfx.ui("ui_switch_camera");haptics.play(HapticCore.Event.CAMERA_SWITCH);front=!front; particles.setFront(front); track.isChecked=true; track.text=if(front) tr("口元自動追跡") else tr("相手の顔を自動追跡"); startCamera() } })
        top.addView(header); cameraStatus=text(tr("カメラ準備中"),12f); top.addView(cameraStatus)
        root.addView(top,FrameLayout.LayoutParams(-1,-2,Gravity.TOP))
        val bottom=panel(); val micRow=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }
        status=text(tr("マイク準備中"),13f); micRow.addView(status,LinearLayout.LayoutParams(0,-2,1f))
        micSwitch=Switch(this).apply { text=tr("息検知"); setTextColor(Color.WHITE); isChecked=micEnabled; setOnCheckedChangeListener { _,checked -> micEnabled=checked;sfx.setMic(checked);MagicPreferences.saveMic(this@MainActivity,checked); if(checked && visible){ if(allowed(Manifest.permission.RECORD_AUDIO)) startMic() else permissions.launch(arrayOf(Manifest.permission.RECORD_AUDIO)) }else stopMic() } };micRow.addView(micSwitch)
        bottom.addView(micRow); meter=ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal).apply { max=100 }; bottom.addView(meter,LinearLayout.LayoutParams(-1,dp(10)))
        val sensitivityRow=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }; sensitivityRow.addView(text(tr("感度"))); sensitivitySlider=SeekBar(this).apply { max=150; progress=((sensitivity-.5f)*100).toInt(); setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener { override fun onProgressChanged(s:SeekBar?,p:Int,u:Boolean){sensitivity=0.5f+p/100f;MagicPreferences.saveSensitivity(this@MainActivity,sensitivity)}; override fun onStartTrackingTouch(s:SeekBar?){}; override fun onStopTrackingTouch(s:SeekBar?){} }) };sensitivityRow.addView(sensitivitySlider,LinearLayout.LayoutParams(0,dp(40),1f)); bottom.addView(sensitivityRow);sensitivityRow.visibility=View.GONE
        track=Switch(this).apply { text=tr("相手の顔を自動追跡"); setTextColor(Color.WHITE); isChecked=true; setOnCheckedChangeListener { _,on-> particles.autoTrack=on } }; bottom.addView(track);track.visibility=View.GONE
        val advanced=button(tr("感度・追跡設定 ▾"));bottom.addView(advanced);advanced.setOnClickListener{val show=track.visibility!=View.VISIBLE;track.visibility=if(show)View.VISIBLE else View.GONE;sensitivityRow.visibility=if(show)View.VISIBLE else View.GONE;advanced.text=if(show)tr("感度・追跡設定 ▴") else tr("感度・追跡設定 ▾")}
        particles.onManualOrigin={track.isChecked=false}
        particles.onFaceSelected={track.isChecked=true}
        val modelRow=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }
        val modelChoice=Spinner(this).apply { adapter=ArrayAdapter(this@MainActivity,android.R.layout.simple_spinner_dropdown_item,listOf(tr("🦖 恐竜"),tr("🐉 ドラゴン"))); visibility=View.GONE }
        // No.026-A: selecting a built-in model also invalidates pending custom imports.
        var onBuiltinSelected:()->Unit={}
        val modelToggle=Switch(this).apply { text=tr("3D合成");setTextColor(Color.WHITE);isChecked=false;setOnCheckedChangeListener { _,on->haptics.play(HapticCore.Event.CREATURE_TOGGLE);modelChoice.visibility=if(on) View.VISIBLE else View.GONE;if(on){onBuiltinSelected();particles.setCustomImage(null)};if(stageIntent==0)setStageCreature(MagicEditionAccess.creature(this@MainActivity,if(on)(if(modelChoice.selectedItemPosition==1)1 else 2) else 0)) } }
        modelChoice.onItemSelectedListener=object:AdapterView.OnItemSelectedListener{override fun onNothingSelected(parent:AdapterView<*>?){};override fun onItemSelected(parent:AdapterView<*>?,view:View?,position:Int,id:Long){
            // 1.0.1: both the dragon and the T-Rex are free.
            if(modelToggle.isChecked && stageIntent==0){setStageCreature(MagicEditionAccess.creature(this@MainActivity,if(position==1)1 else 2));haptics.play(HapticCore.Event.CREATURE_TOGGLE)}}}
        modelRow.addView(modelToggle);modelRow.addView(modelChoice,LinearLayout.LayoutParams(0,dp(44),1f));bottom.addView(modelRow)
        run {
            // No.025-B: 「MY MAGIC CREATURE」は配布版の機能。端末内のファイルだけを読み、
            // 失敗したときは CustomCreatureIssue の理由をそのまま見せる。
            val customInfo=text(tr("MY MAGIC CREATURE（持ち込み3D）"),12f)
            val scale=SeekBar(this).apply{max=65;progress=45}
            val remove=button(tr("このキャラクターを取り除く"))
            val axes=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;visibility=View.GONE}
            val xyz=doubleArrayOf(.5,.65,.5)
            var source:ByteArray?=null
            var isGLB=false
            var importGeneration=0
            scale.visibility=View.GONE;remove.visibility=View.GONE
            particles.canEditCustom={::media.isInitialized && !media.busy}
            particles.onCustomAnchor={u,v->customInfo.text="Anchor: ${(u*100).toInt()}%, ${(v*100).toInt()}%"}
            val sliders=(0..2).map{i->
                val row=LinearLayout(this).apply{gravity=Gravity.CENTER_VERTICAL}
                row.addView(text(listOf("X","Y","Z")[i]))
                val bar=SeekBar(this).apply{max=100;progress=(xyz[i]*100).roundToInt()}
                row.addView(bar,LinearLayout.LayoutParams(0,dp(40),1f));axes.addView(row)
                bar.setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
                    override fun onProgressChanged(s:SeekBar?,p:Int,fromUser:Boolean){if(!media.busy){xyz[i]=p/100.0;stage?.setCustomAnchor(xyz[0].toFloat(),xyz[1].toFloat(),xyz[2].toFloat())}}
                    override fun onStartTrackingTouch(s:SeekBar?){};override fun onStopTrackingTouch(s:SeekBar?){}
                })
                bar
            }
            // No.026-E: turn the imported 3D character to face the camera (saved with the model).
            val yawBar=SeekBar(this).apply{max=360;progress=180}
            val yawRow=LinearLayout(this).apply{gravity=Gravity.CENTER_VERTICAL}
            yawRow.addView(text(tr("向き")));yawRow.addView(yawBar,LinearLayout.LayoutParams(0,dp(40),1f));axes.addView(yawRow)
            yawBar.setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
                override fun onProgressChanged(s:SeekBar?,p:Int,fromUser:Boolean){if(fromUser && !media.busy && isGLB)stage?.setCustomYaw(p-180f)}
                override fun onStartTrackingTouch(s:SeekBar?){};override fun onStopTrackingTouch(s:SeekBar?){}
            })
            fun removeCurrent(){
                importGeneration++;source=null;particles.setCustomImage(null);particles.custom3D=false
                if(stageKind==99)setStageCreature(0)
                axes.visibility=View.GONE;scale.visibility=View.GONE;remove.visibility=View.GONE
            }
            onBuiltinSelected={removeCurrent();customInfo.text=tr("MY MAGIC CREATURE（持ち込み3D）")}
            fun applyItem(item:CustomSavedAsset,image:Bitmap?){
                if(!item.valid() || media.busy)return
                modelToggle.isChecked=false;setStageCreature(0);particles.setCustomImage(null)
                source=item.bytes;isGLB=item.glb
                if(item.glb){
                    val model=stage ?: return
                    stageKind=99;particles.custom3D=true;model.visibility=View.VISIBLE
                    item.anchor.copyInto(xyz);sliders.forEachIndexed{i,bar->bar.progress=(xyz[i]*100).roundToInt()}
                    model.setCustomAnchor(xyz[0].toFloat(),xyz[1].toFloat(),xyz[2].toFloat())
                    yawBar.progress=((item.yaw+180).roundToInt()).coerceIn(0,360)
                    model.setCustomStatic(item.bytes);model.setCustomYaw(item.yaw.toFloat());model.setPower(particles.power)
                    axes.visibility=View.VISIBLE;scale.visibility=View.GONE;customInfo.text=tr("3Dを読み込みました。口の位置を表面タップで指定できます")
                    val appliedGeneration=importGeneration
                    model.postDelayed({if(appliedGeneration==importGeneration && stageKind==99 && model.failed){removeCurrent();customInfo.text=tr("3Dを表示できませんでした")}},1500)
                }else if(image!=null){
                    particles.custom3D=false;particles.setCustomImage(image);particles.restoreImageAnchor(item.anchor[0],item.anchor[1],item.scale)
                    scale.progress=((item.scale-.2)*100).roundToInt();axes.visibility=View.GONE;scale.visibility=View.VISIBLE;customInfo.text=tr("画像を読み込みました。口の位置をタップしてください")
                }
                remove.visibility=View.VISIBLE
            }
            fun prepare(load:()->CustomSavedAsset){
                if(!::media.isInitialized || media.busy)return
                val token=++importGeneration;customInfo.text=tr("読み込み中…")
                Thread {
                    val result=runCatching {
                        val item=load();require(item.valid())
                        // Decode an image once; reuse the verified bitmap instead of allocating twice.
                        val image=if(item.glb){
                            // No.026-E: one decode answers both "is it supported?" and "what geometry?"
                            runCatching{CustomStaticMesh.decodeOrThrow(item.bytes)}.getOrElse{throw it}
                            null
                        }else CustomImportFile.image(item.bytes) ?: throw CustomImportException(CustomCreatureIssue.imageUnsupported)
                        Pair(item,image)
                    }
                    runOnUiThread {
                        if(isFinishing||isDestroyed||token!=importGeneration)return@runOnUiThread
                        if(media.busy){customInfo.text=tr("MY MAGIC CREATURE（持ち込み3D）");return@runOnUiThread}
                        result.fold(
                            onSuccess={applyItem(it.first,it.second)},
                            onFailure={error->
                                val issue=(error as? CustomImportException)?.issue
                                customInfo.text=tr(issue?.message ?: CustomCreatureIssue.malformed.message)
                            }
                        )
                    }
                }.start()
            }
            if(labEffect==null){
                if(!MagicEditionAccess.custom(this@MainActivity)){
                    bottom.addView(text(tr("MY MAGIC CREATUREはPROで使えます。手持ちのGLBや画像を読み込み、口から魔法を放たせられます。"),11f))
                    bottom.addView(button(tr("PROで解放する")).apply{setOnClickListener{showProLocked()}})
                } else {
                bottom.addView(text(tr("端末内のGLB・PNG・JPEGを読み込みます。外部に送信しません。"),11f))
                bottom.addView(text(tr("対応：GLB（30MBまで）。静的・骨格付き・アニメーション付き・複数パーツに対応。アニメーションは先頭フレームのポーズで表示します。テクスチャは埋め込みPNG（各2048pxまで）。"),11f))
                bottom.addView(button(tr("ファイルを選ぶ（GLB / PNG / JPEG）")).apply{setOnClickListener{if(!media.busy){touch=false;refreshPower();customPicker.launch(arrayOf("image/png","image/jpeg","model/gltf-binary","application/octet-stream"))}}})
                bottom.addView(customInfo);bottom.addView(scale);bottom.addView(axes);bottom.addView(remove)
                scale.setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
                    override fun onProgressChanged(s:SeekBar?,p:Int,u:Boolean){if(!media.busy)particles.setCustomScale(.2+p/100.0)}
                    override fun onStartTrackingTouch(s:SeekBar?){};override fun onStopTrackingTouch(s:SeekBar?){}
                })
                remove.setOnClickListener{if(!media.busy){removeCurrent();customInfo.text=tr("取り除きました")}}
                val storeRow=LinearLayout(this)
                storeRow.addView(button(tr("端末に保存")).apply{setOnClickListener{
                    if(media.busy)return@setOnClickListener
                    val b=source ?: return@setOnClickListener
                    if((isGLB && stageKind!=99)||(!isGLB && !particles.hasCustomImage()))return@setOnClickListener
                    val a=if(isGLB)xyz.copyOf() else particles.savedImageAnchor()
                    val item=CustomSavedAsset(b,isGLB,a,if(isGLB).65 else particles.savedImageScale(),if(isGLB)(yawBar.progress-180).toDouble() else 0.0)
                    customInfo.text=if(runCatching{CustomSavedAsset.save(this@MainActivity,item)}.isSuccess)tr("保存しました") else tr("保存に失敗しました")
                }},LinearLayout.LayoutParams(0,-2,1f))
                storeRow.addView(button(tr("呼び出す")).apply{setOnClickListener{prepare{CustomSavedAsset.load(this@MainActivity)}}},LinearLayout.LayoutParams(0,-2,1f))
                storeRow.addView(button(tr("保存を削除")).apply{setOnClickListener{if(!media.busy){importGeneration++;CustomSavedAsset.delete(this@MainActivity);customInfo.text=tr("保存を削除しました")}}},LinearLayout.LayoutParams(0,-2,1f))
                bottom.addView(storeRow)
                }
            }
            customSelection={uri->prepare{
                val bytes=CustomImportFile.read(contentResolver,uri);val glb=CustomImportFile.isGLB(bytes)
                if(glb)CustomStaticMesh.decodeOrThrow(bytes)
                CustomSavedAsset(bytes,glb,if(glb)doubleArrayOf(.5,.65,.5)else doubleArrayOf(.5,.35,0.0),.65)
            }}
            // CI capture: the bundled fixture (assets/custom-lab.glb) read through the shipped
            // import path. It is loaded onto the stage the launch already opened (`stage trex`),
            // so the capture measures the import and not a second surface creation; the import
            // runs after the first layout, when `media` and the stage exist.
            fun labGlb(bytes:ByteArray){
                val decoded=runCatching{CustomStaticMesh.decodeOrThrow(bytes)}
                val error=decoded.exceptionOrNull()
                if(error!=null){customInfo.text=tr((error as? CustomImportException)?.issue?.message ?: CustomCreatureIssue.malformed.message);return}
                val model=stage ?: return
                model.visibility=View.VISIBLE;stageKind=99;particles.custom3D=true
                model.setCustomAnchor(.5f,.65f,.5f);model.setCustomStatic(bytes);model.setPower(particles.power)
                customInfo.text=tr("3Dを読み込みました。口の位置を表面タップで指定できます")
            }
            if(intent.getBooleanExtra("customlab",false)) root.postDelayed({
                runCatching{assets.open("custom-lab.glb").use{it.readBytes()}}.onSuccess{labGlb(it)}
                    .onFailure{customInfo.text=tr(CustomCreatureIssue.malformed.message)}
            },4000)
            // CI capture: a file the workflow pushed into this app's own external files dir.
            intent.getStringExtra("customglb")?.let{path->root.postDelayed({
                runCatching{
                    val file=File(path)
                    val allowed=file.canonicalPath.startsWith((getExternalFilesDir(null) ?: filesDir).canonicalPath) || file.canonicalPath.startsWith(filesDir.canonicalPath)
                    require(allowed)
                    CustomImportFile.read(file)
                }.onSuccess{labGlb(it)}.onFailure{customInfo.text=tr(CustomCreatureIssue.malformed.message)}
            },4000)}
        }
        val buttons=mutableListOf<Button>()
        val names=listOf(tr("🌪️ 風"),tr("🫧 泡"),tr("🔥 炎"),tr("🧊 氷"),tr("💧 水"),tr("🌸 花"))
        // No.024: the selected magic keeps its own colour, so the control matches the cast
        // (and the iOS tiles use the same six accents).
        val accents=intArrayOf(0xFF3BC8E7.toInt(),0xFF4FE0C0.toInt(),0xFFFF8A2B.toInt(),0xFF3F8BFF.toInt(),0xFF2FB6C9.toInt(),0xFFFF6FA8.toInt())
        // No.025: the flame's size is the user's choice inside a fixed range, saved with the rest
        // of the settings. It appears only while 炎 is the selected magic.
        val flameRow=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL; visibility=View.GONE }
        flameRow.addView(text(tr("炎の大きさ"),12f),LinearLayout.LayoutParams(0,-2,1f))
        val flameButtons=mutableListOf<Button>()
        fun paintFlame(level:Int){ flameButtons.forEachIndexed { k,v -> v.alpha=if(k==level)1f else 0.6f } }
        paintFlameLevel={ level -> paintFlame(level) }
        for(level in 0..2){ val b=button(listOf(tr("小"),tr("標準"),tr("大"))[level]); flameButtons.add(b)
            b.setOnClickListener { particles.flameLevel=level;MagicPreferences.saveFlame(this@MainActivity,level);paintFlame(level) }
            flameRow.addView(b,LinearLayout.LayoutParams(0,-2,1f)) }
        fun paintSelection(selected:Int){ buttons.forEachIndexed { k,v -> v.alpha=if(k==selected)1f else 0.68f; v.backgroundTintList=android.content.res.ColorStateList.valueOf(if(k==selected) accents[k] else 0xFF2A3442.toInt()) }; flameRow.visibility=if(selected==2)View.VISIBLE else View.GONE }
        for(group in 0..1){ val row=LinearLayout(this); for(i in group*3 until group*3+3){ val b=button(names[i]+if(MagicEditionAccess.magic(this@MainActivity,i))"" else "\nPRO"); buttons.add(b); b.setOnClickListener { if(MagicEditionAccess.magic(this@MainActivity,i)){ sfx.ui("ui_tap");haptics.play(HapticCore.Event.MAGIC_SELECT);particles.effect=i;stage?.setEffect(i); paintSelection(i) } else { showProLocked() } }; b.alpha=if(i==1)1f else 0.68f; row.addView(b,LinearLayout.LayoutParams(0,-2,1f)) }; bottom.addView(row) }
        paintSelection(1)
        bottom.addView(flameRow)
        particles.flameLevel=MagicPreferences.flame(this)
        paintFlame(FlameStyle.shown(particles.flameLevel))
        bottom.addView(button(tr("魔法を放つ（長押し）")).apply { setOnTouchListener { v,e -> when(e.actionMasked){ MotionEvent.ACTION_DOWN->{if(!visible||preview.previewStreamState.value!=PreviewView.StreamState.STREAMING)return@setOnTouchListener true;v.parent.requestDisallowInterceptTouchEvent(true);touch=true; refreshPower(); true}; MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL->{v.parent.requestDisallowInterceptTouchEvent(false);touch=false; refreshPower(); if(e.actionMasked==MotionEvent.ACTION_UP)v.performClick(); true}; else->true } } })
        val captureRow=LinearLayout(this)
        val photoButton=button(tr("📷 写真")); val videoButton=button(tr("● 動画")).apply{isEnabled=MagicEditionAccess.video(this@MainActivity)}; val mediaStatus=text("",12f)
        captureRow.addView(photoButton,LinearLayout.LayoutParams(0,-2,1f));captureRow.addView(videoButton,LinearLayout.LayoutParams(0,-2,1f));bottom.addView(captureRow);bottom.addView(mediaStatus)
        val shareButton=button(tr("共有")).apply{isEnabled=false;setOnClickListener{media.shareLast()}};bottom.addView(shareButton)
        media=MagicMedia(this,{w,h-> composite(w,h)},onSound={sfx.ui(it);haptics.playSound(it)},onHaptic={haptics.play(it)}) { busy,recording,message ->
            photoButton.isEnabled=!busy;videoButton.isEnabled=recording || (!busy && MagicEditionAccess.video(this));videoButton.text=if(recording) tr("■ 録画停止") else tr("● 動画");mediaStatus.text=message;shareButton.isEnabled=media.canShare()
            if(::quickPhotoButton.isInitialized){
                quickPhotoButton.isEnabled=photoButton.isEnabled
                quickVideoButton.isEnabled=videoButton.isEnabled
                quickVideoButton.text=videoButton.text
                quickMediaStatus.text=message
                if(::quickShareButton.isInitialized)quickShareButton.isEnabled=shareButton.isEnabled
            }
        }
        fun captureUnavailable() {
            val message=tr("カメラ映像を取得できません")
            mediaStatus.text=message
            if(::quickMediaStatus.isInitialized)quickMediaStatus.text=message
        }
        fun cameraReadyForCapture()=preview.previewStreamState.value==PreviewView.StreamState.STREAMING && preview.width>0 && preview.height>0
        photoButton.setOnClickListener {if(cameraReadyForCapture())media.photo(preview.width,preview.height) else captureUnavailable()}
        videoButton.setOnClickListener {if(media.recording)media.stop() else if(cameraReadyForCapture())media.start(preview.width,preview.height) else captureUnavailable()}
        bottom.addView(text(tr("画面タッチで手動指定・顔追跡は再ON可能"),12f)); val controls=ScrollView(this).apply{isFillViewport=false;addView(bottom,FrameLayout.LayoutParams(-1,-2))};root.addView(controls,FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM));root.addOnLayoutChangeListener{_,_,topY,_,bottomY,_,_,_,_->val cap=((bottomY-topY)*.60).toInt();val h=if(bottom.measuredHeight>cap&&cap>0)cap else -2;if(controls.layoutParams.height!=h){controls.layoutParams=controls.layoutParams.apply{height=h}}}
        // Three display modes. Keep the restore button outside the panels.
        val quick=panel().apply { visibility=View.GONE }
        val quickCast=button(tr("魔法を放つ（長押し）"))
        quickCast.setOnTouchListener { v,e -> when(e.actionMasked) {
            MotionEvent.ACTION_DOWN -> { if(!visible || preview.previewStreamState.value!=PreviewView.StreamState.STREAMING)return@setOnTouchListener true; v.parent.requestDisallowInterceptTouchEvent(true);touch=true;refreshPower();true }
            MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL -> { v.parent.requestDisallowInterceptTouchEvent(false);touch=false;refreshPower();true }
            else -> true
        } }
        quick.addView(quickCast)
        val quickRow=LinearLayout(this)
        quickPhotoButton=button(tr("📷 写真")).apply {setOnClickListener {if(isEnabled)photoButton.performClick()}}
        quickVideoButton=button(videoButton.text.toString()).apply {isEnabled=videoButton.isEnabled;setOnClickListener {if(isEnabled)videoButton.performClick()}}
        quickRow.addView(quickPhotoButton,LinearLayout.LayoutParams(0,-2,1f))
        quickRow.addView(quickVideoButton,LinearLayout.LayoutParams(0,-2,1f))
        quick.addView(quickRow)
        quickMediaStatus=text(mediaStatus.text.toString(),12f);quick.addView(quickMediaStatus)
        quickShareButton=button(tr("共有")).apply {isEnabled=shareButton.isEnabled;setOnClickListener {if(isEnabled)media.shareLast()}}
        quick.addView(quickShareButton)
        root.addView(quick,FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM))
        var displayMode=0
        val modeButton=button("−").apply {
            contentDescription=tr("操作パネルを隠す")
            setOnClickListener {
                if(media.busy)return@setOnClickListener
                touch=false;refreshPower()
                displayMode=(displayMode+1)%3
                top.visibility=if(displayMode==2)View.GONE else View.VISIBLE
                controls.visibility=if(displayMode==0)View.VISIBLE else View.GONE
                quick.visibility=if(displayMode==1)View.VISIBLE else View.GONE
                text=if(displayMode==2)"+" else "−"
                contentDescription=tr(if(displayMode==2)"操作パネルを表示" else "操作パネルを隠す")
            }
        }
        root.addView(modeButton,FrameLayout.LayoutParams(dp(52),dp(52),Gravity.TOP or Gravity.RIGHT).apply {topMargin=dp(64);rightMargin=dp(12)})
        ViewCompat.setOnApplyWindowInsetsListener(root) { _,i ->
            val bars=i.getInsets(WindowInsetsCompat.Type.systemBars())
            top.setPadding(dp(12)+bars.left,bars.top+dp(8),dp(12)+bars.right,dp(8))
            bottom.setPadding(dp(12)+bars.left,dp(8),dp(12)+bars.right,bars.bottom+dp(8))
            quick.setPadding(dp(12)+bars.left,dp(8),dp(12)+bars.right,bars.bottom+dp(8))
            (modeButton.layoutParams as FrameLayout.LayoutParams).apply {topMargin=bars.top+dp(64);rightMargin=bars.right+dp(12)}.also{modeButton.layoutParams=it}
            i
        }
        setContentView(root)
        if(labEffect!=null){top.visibility=View.GONE;controls.visibility=View.GONE;quick.visibility=View.GONE;modeButton.visibility=View.GONE}
        intent.getStringExtra("stage")?.let { want-> if(stageAssetsAvailable()){ totalStage=if(want=="trex")2 else 1; stageIntent=totalStage; modelToggle.isChecked=true; modelChoice.visibility=View.VISIBLE; if(modelChoice.adapter.count>totalStage-1)modelChoice.setSelection(totalStage-1,false); setStageCreature(totalStage); if(intent.getBooleanExtra("stagecast",false)){ touch=true; refreshPower() } ; if(intent.getStringExtra("stageprobe")!=null) scheduleProbes() } }
        val missing=(if(micEnabled&&!intent.getBooleanExtra("fromHome",false))listOf(Manifest.permission.CAMERA,Manifest.permission.RECORD_AUDIO)else listOf(Manifest.permission.CAMERA)).filterNot(::allowed)
        if(missing.isNotEmpty()) permissions.launch(missing.toTypedArray())
        // Debug verification only: exercise the actual shipping button handlers and camera
        // compositor on the emulator. No alternate encoder or publication path.
        if(MagicEditionAccess.debug(this) && intent.getBooleanExtra("mediaSmoke",false)){
            val h=android.os.Handler(android.os.Looper.getMainLooper())
            var phase=0;var ticks=0
            val probe=object:Runnable{
                override fun run(){
                    if(isFinishing || isDestroyed)return
                    if(++ticks>160){android.util.Log.e("MediaSmoke","FAIL timeout phase=$phase");return}
                    when(phase){
                        0 -> if(cameraReadyForCapture() && photoButton.isEnabled){
                            photoButton.performClick()
                            if(!media.busy && !media.canShare()){android.util.Log.e("MediaSmoke","FAIL photo request");return}
                            phase=1
                        }
                        1 -> if(!media.busy){
                            if(!media.canShare() || mediaStatus.text.toString()!=tr("端末に保存しました")){android.util.Log.e("MediaSmoke","FAIL photo save");return}
                            if(!videoButton.isEnabled){android.util.Log.e("MediaSmoke","FAIL video disabled");return}
                            videoButton.performClick()
                            if(!media.recording){android.util.Log.e("MediaSmoke","FAIL video start");return}
                            phase=2;ticks=0
                        }
                        2 -> if(ticks>=16){
                            if(!media.recording){android.util.Log.e("MediaSmoke","FAIL recording stopped early");return}
                            videoButton.performClick();phase=3;ticks=0
                        }
                        3 -> if(!media.busy){
                            if(media.canShare() && mediaStatus.text.toString()==tr("端末に保存しました"))
                                android.util.Log.i("MediaSmoke","PASS camera photo and video published; share available")
                            else android.util.Log.e("MediaSmoke","FAIL video save")
                            return
                        }
                    }
                    h.postDelayed(this,250)
                }
            }
            h.postDelayed(probe,250)
        }
    }
    override fun onStart(){ super.onStart(); micEnabled=MagicPreferences.mic(this);sensitivity=MagicPreferences.sensitivity(this);micSwitch.isChecked=micEnabled;sensitivitySlider.progress=((sensitivity-.5f)*100).roundToInt();visible=true;sfx.start(micEnabled); media.resume(); particles.resume(); stage?.resume(); startCamera(); startMic(); refreshPower(); startCameraWatchdog() }
    override fun onWindowFocusChanged(hasFocus:Boolean){super.onWindowFocusChanged(hasFocus);if(!hasFocus&&::particles.isInitialized){touch=false;micPower=0f;refreshPower();sfx.cancelCast();haptics.reset()}}
    override fun onStop(){ ui.removeCallbacks(cameraWatchdog); media.pause();sfx.pause(); visible=false; touch=false; stopMic(); particles.pause(); cameraToken++; controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); cameraBound=false; clearAim(); stage?.pause(); super.onStop() }
    override fun onDestroy(){ media.close();sfx.release();stage?.release();stage=null; controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); if(faceDetectorInitialized) faceDetector.close(); super.onDestroy() }
    private fun composite(w:Int,h:Int):Bitmap? {
        if(!visible || preview.previewStreamState.value != PreviewView.StreamState.STREAMING || preview.width<=0 || preview.height<=0 || particles.width<=0 || particles.height<=0)return null
        val camera=preview.bitmap ?: return null
        try {
            val result=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);val canvas=Canvas(result)
            canvas.drawColor(Color.BLACK);canvas.drawBitmap(camera,null,Rect(0,0,w,h),Paint(Paint.FILTER_BITMAP_FLAG))
            stage?.takeIf { it.visibility==View.VISIBLE && it.ready }?.let { view ->
                val r=CreatureStageCore.fillRect(view.width.toFloat(),view.height.toFloat(),w.toFloat(),h.toFloat())
                val pw=max(1,r.width.roundToInt());val ph=max(1,r.height.roundToInt())
                view.snapshotBitmap(pw,ph)?.let { layer -> canvas.drawBitmap(layer,null,Rect(r.x.roundToInt(),r.y.roundToInt(),(r.x+r.width).roundToInt(),(r.y+r.height).roundToInt()),Paint(Paint.FILTER_BITMAP_FLAG));layer.recycle() }
            }
            canvas.save();canvas.scale(w.toFloat()/particles.width,h.toFloat()/particles.height);particles.snapshot(canvas);canvas.restore();return result
        } finally {camera.recycle()}
    }
    private var faceDetectorInitialized=false
    private val ui=android.os.Handler(android.os.Looper.getMainLooper())
    /** No.028: iOS gets a heartbeat in Capture; Android gets the same net here. A camera that is
     *  bound but no longer streaming (surface loss, camera service restart, MediaTek quirks) used
     *  to stay dead until the screen was left and entered again. */
    private var cameraStalls=0
    private val cameraWatchdog=object:Runnable{
        override fun run(){
            if(!visible)return
            val streaming=preview.previewStreamState.value==PreviewView.StreamState.STREAMING
            if(streaming){cameraStalls=0}else if(allowed(Manifest.permission.CAMERA) && cameraStatus.text.length==0 && !media.busy){
                // Three silent checks in a row (about 7.5 s) before touching a camera that may just
                // be busy: a capture or an AR handover must never be interrupted by the watchdog.
                cameraStalls++
                if(cameraStalls>=3){
                    cameraStalls=0
                    Log.w("BlowMagic","CAMERA_WATCHDOG rebinding after a stalled preview")
                    cameraBound=false
                    startCamera()
                }
            }
            ui.postDelayed(this,2500)
        }
    }
    private fun startCameraWatchdog(){ ui.removeCallbacks(cameraWatchdog); ui.postDelayed(cameraWatchdog,2500) }
    private fun startCamera(){
        if(!allowed(Manifest.permission.CAMERA)){ cameraStatus.text=tr("カメラ許可なし（設定で変更）"); return }
        val token=++cameraToken
        val selector=if(front) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
        // No.025: a bound LifecycleCameraController switches camera by selector alone. Unbinding and
        // rebinding on every switch (and on every onStart) can leave the preview without a surface,
        // which looks exactly like a frozen camera.
        val existing=controller
        if(existing!=null && cameraBound){
            try {
                existing.cameraSelector=selector
                attachAnalyzer(existing,token)
                cameraStatus.text=""
                return
            } catch(e:Exception){ Log.w("BlowMagic","CAMERA_SWITCH ${e.message}"); cameraBound=false }
        }
        try {
            controller?.clearImageAnalysisAnalyzer(); controller?.unbind()
            val ctrl=LifecycleCameraController(this); controller=ctrl
            ctrl.cameraSelector=selector
            ctrl.setEnabledUseCases(CameraController.IMAGE_ANALYSIS)
            attachAnalyzer(ctrl,token)
            preview.controller=ctrl; ctrl.bindToLifecycle(this); cameraBound=true; cameraStatus.text=""
        } catch(e:Exception){ cameraStatus.text=tr("カメラ利用不可"); controller?.clearImageAnalysisAnalyzer(); controller?.unbind(); cameraBound=false; clearAim() }
    }
    /** No.025: the face analyzer is attached without unbinding the camera. */
    private fun attachAnalyzer(ctrl:LifecycleCameraController,token:Int){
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
                    if(!front && face!=null){setAim(face.boundingBox.exactCenterX(),face.boundingBox.exactCenterY())} else if(front && left!=null && right!=null){ val x=(left.x+right.x)/2f; val y=(left.y+right.y)/2f; setAim(x,if(lower!=null) (y+lower.y)/2f else y) } else clearAim()
                }
            })
        }
    }

    /// No.030: a locked PRO feature explains itself instead of doing nothing. The Android store
    /// screen is not built yet, so this is a notice, not a purchase.
    private fun showProLocked(){
        AlertDialog.Builder(this)
            .setTitle("AR MAGIC!! PRO")
            .setMessage(tr("この機能はPROで解放されます")+"\n"+tr("Android版のアプリ内課金は準備中です。"))
            .setPositiveButton(tr("閉じる"),null)
            .show()
    }
    private fun refreshPower(){ val p=if(labEffect!=null && visible) .8f else max(if(touch)0.75f else 0f,if(sfx.blocksMic())0f else micPower); particles.power=p; stage?.setPower(p); meter.progress=(p*100).toInt() }
    /** The real 3D stage replaces the software creature; the software one stays as a fallback. */
    private fun setStageCreature(kind:Int){
        val view=stage
        particles.custom3D=false
        if(kind==0||view==null||!stageAssetsAvailable()){ view?.setCreature(0); view?.visibility=View.GONE; stageKind=0; particles.setCreature(kind); return }
        stageKind=kind; view.visibility=View.VISIBLE; view.setCreature(kind); view.setPower(particles.power)
        particles.setCreature(0)
        paintFlameLevel?.invoke(FlameStyle.shown(particles.flameLevel))
        watchStageLoad(kind,0)
    }
    /**
     * The 3D view stays up while the GLB loads. It used to be hidden 1.5 s after the switch was
     * flipped, which on a slow device (and always on the software-rendered emulator) took the
     * stage away before the model was ready and left no way back: the intent path ignores the
     * toggle, so nothing could bring it back. The stage is now hidden only when the load has
     * actually failed; a slow load just keeps the (transparent) view up.
     */
    private fun watchStageLoad(kind:Int,tries:Int){
        val view=stage?:return
        if(stageKind!=kind) return
        if(view.failed){ Log.w("CreatureStage","STAGE_FALLBACK kind=$kind reason=load-failed"); view.visibility=View.GONE; particles.setCreature(kind); return }
        if(view.ready){ if(tries>0) Log.i("CreatureStage","STAGE_READY kind=$kind after=${tries*500}ms"); return }
        if(tries>=60){ Log.w("CreatureStage","STAGE_FALLBACK kind=$kind reason=timeout after=${tries*500}ms"); view.visibility=View.GONE; particles.setCreature(kind); return }
        view.postDelayed({ watchStageLoad(kind,tries+1) },500)
    }
    private fun stageAssetsAvailable()=runCatching { assets.open("models/trex.glb").close(); true }.getOrDefault(false)
    /**
     * Debug/CI only (`-es stageprobe 1`): write what the 3D view actually drew, three times, into
     * the app's own files directory. `adb exec-out run-as <pkg> cat files/stage-probe-N.png`
     * retrieves it, so the render can be judged even when the compositor shows nothing.
     */
    private fun scheduleProbes(){
        val dir=File(filesDir,"probe").apply{ mkdirs() }
        Log.i("CreatureStage","STAGE_PROBE_SCHEDULED ${dir.absolutePath}")
        for((index,delay) in listOf(5_000L,10_000L,16_000L).withIndex()){
            android.os.Handler(mainLooper).postDelayed({ stage?.probeTo(File(dir,"stage-probe-${index+1}.png"),20L) },delay)
        }
    }
    private fun setAim(x:Float,y:Float){ particles.setMouth(x,y); stage?.setAim(x,y,true) }
    private fun clearAim(){ particles.clearMouth(); stage?.setAim(0f,0f,false) }
    private fun stopMic(){ synchronized(micLock){generation++;try{liveRecorder?.stop()}catch(_:Exception){};micThread?.interrupt();micThread=null}; micPower=0f; refreshPower(); status.text=tr("息検知 OFF") }
    private fun startMic(){
        if(!visible || !micEnabled) return
        if(!allowed(Manifest.permission.RECORD_AUDIO)){status.text=tr("マイク許可なし・タッチ操作"); return}
        if(micThread?.isAlive==true) return
        val token=++generation; status.text=tr("マイク準備中")
        micThread=Thread {
            var recorder:AudioRecord?=null
            try {
                val rate=16000; val minBuffer=AudioRecord.getMinBufferSize(rate,AudioFormat.CHANNEL_IN_MONO,AudioFormat.ENCODING_PCM_16BIT); require(minBuffer>0)
                val r=AudioRecord(MediaRecorder.AudioSource.MIC,rate,AudioFormat.CHANNEL_IN_MONO,AudioFormat.ENCODING_PCM_16BIT,max(minBuffer,2048)); recorder=r; synchronized(micLock){if(token!=generation)return@Thread;check(r.state==AudioRecord.STATE_INITIALIZED); r.startRecording(); check(r.recordingState==AudioRecord.RECORDSTATE_RECORDING);liveRecorder=r}
                runOnUiThread { if(token==generation)status.text=tr("息検知 ON") }
                val pcm=ShortArray(320); val detector=EnhancedBreathDetector()
                while(token==generation && !Thread.currentThread().isInterrupted){ val n=r.read(pcm,0,pcm.size); if(n<0)error("audio read"); if(n>1){val p=detector.process(FloatArray(n){pcm[it]/32768f},sensitivity,suppressed=sfx.blocksMic()); pendingMicPower=p;pendingMicToken=token;if(micDelivery.compareAndSet(false,true)){runOnUiThread {micDelivery.set(false);if(pendingMicToken==generation && visible){micPower=if(sfx.blocksMic())0f else pendingMicPower; refreshPower()} }} } }
            }catch(e:Exception){runOnUiThread { if(token==generation){micPower=0f; refreshPower(); status.text=tr("マイク利用不可・タッチ操作")} }} finally { synchronized(micLock){try{recorder?.stop()}catch(_:Exception){};recorder?.release();if(liveRecorder===recorder)liveRecorder=null;if(micThread===Thread.currentThread())micThread=null} }
        }.apply { name="breath-input"; start() }
    }
}

private class MagicView(context:android.content.Context):View(context){
    var onCastFrame:((Int,Int,Float)->Unit)?=null
    var allowHighRate:(()->Boolean)?=null
    private val powerManager=context.getSystemService(android.content.Context.POWER_SERVICE) as android.os.PowerManager
    private var emissionCarry=0.0
    private val effectPath=Path()
    var gpuPreviewRequested=false
    var batchRequested=false
    private var batchRenderer:MagicBatchRenderer?=null
    private var batchFailed=false
    private var batchFrame:Bitmap?=null
    private val batchPaint=Paint(Paint.FILTER_BITMAP_FLAG)
    private val anchorPaint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=Color.WHITE;style=Paint.Style.STROKE}
    private var customImage:Bitmap?=null
    var custom3D=false
    fun hasCustomImage()=customImage!=null
    fun savedImageAnchor()=doubleArrayOf(customU,customV,0.0)
    fun savedImageScale()=customScale
    fun restoreImageAnchor(u:Double,v:Double,scale:Double){customU=u;customV=v;setCustomScale(scale)}
    private var customU=.5;private var customV=.35;private var customScale=.65
    var canEditCustom:(()->Boolean)?=null
    var onCustomAnchor:((Double,Double)->Unit)?=null
    fun setCustomImage(image:Bitmap?){customImage=image;customU=.5;customV=.35;customScale=.65;items.clear();batchFrame=null;invalidate()}
    fun setCustomScale(scale:Double){if(scale in 0.2..0.85){customScale=scale;invalidate()}}
    private fun customRect():DoubleArray?=customImage?.let{CustomImageLayout.rect(width.toDouble(),height.toDouble(),it.width.toDouble(),it.height.toDouble(),customScale)}
    private var gpuParticles:MagicGpuParticles?=null
    private var gpuAttempted=false
    var effect=1; var power=0f
    /** No.025: FlameStyle.AUTO (the T-Rex is born larger) or 0/1/2 = 小/標準/大. */
    var flameLevel=FlameStyle.AUTO
        set(value){val wake=field<=.025f && value>.025f;field=value;if(wake&&running)invalidate()}
    var autoTrack=true; var onManualOrigin:(()->Unit)?=null; var onFaceSelected:(()->Unit)?=null
    var stageMouth:(()->PointF?)?=null; var stageShadow:(()->PointF?)?=null
    var selectedFaceId:Int?=null; var selectedX=0f; var selectedY=0f
    private var faceBoxes:List<Rect> = emptyList()
    private var selectingFace=false
    fun updateFaces(boxes:List<Rect>){faceBoxes=boxes}
    private var running=false; private var ox=0.5f; private var oy=0.32f; private var front=false; private var creature=0; private val paint=Paint(Paint.ANTI_ALIAS_FLAG)
    private val trianglePath=Path()
    private var mouth:PointF?=null; private var mouthTime=0L; private var last=0L
    private var afterglow=0f; private var lastShot=-10.0
    private var castX=0f; private var castY=0f; private var castActive=false
    private data class Particle(val kind:Int,var x:Float,var y:Float,var vx:Float,var vy:Float,val radius:Float,var age:Float,val ttl:Float,val spin:Float,val flight:Float?=null,val seed:Float=0f)
    private val items=mutableListOf<Particle>()
    private val rng=kotlin.random.Random.Default
    fun setCreature(kind:Int){creature=kind;items.clear();batchFrame=null;emissionCarry=0.0;lastShot=-10.0;afterglow=0f;castActive=false;invalidate()}
    fun setFront(value:Boolean){selectedFaceId=null;faceBoxes=emptyList();front=value;ox=.5f;oy=if(value).42f else .32f;autoTrack=true;items.clear();batchFrame=null;castActive=false;emissionCarry=0.0;clearMouth()}
    fun setMouth(x:Float,y:Float){mouth=PointF(x,y); mouthTime=android.os.SystemClock.elapsedRealtime()}
    fun clearMouth(){mouth=null; mouthTime=0L}
    fun resume(){running=true; last=0; emissionCarry=0.0; lastShot=-10.0; afterglow=0f; invalidate()}; fun pause(){running=false; power=0f; items.clear(); batchFrame=null; batchRenderer?.close();batchRenderer=null;batchFailed=false; emissionCarry=0.0; lastShot=-10.0; afterglow=0f; castActive=false; clearMouth(); invalidate()}
    override fun onTouchEvent(e:MotionEvent):Boolean { if(customImage!=null){if(canEditCustom?.invoke()==true && (e.actionMasked==MotionEvent.ACTION_DOWN||e.actionMasked==MotionEvent.ACTION_MOVE)){customRect()?.let{r->CustomImageLayout.uv(r,e.x.toDouble(),e.y.toDouble())?.let{uv->customU=uv[0];customV=uv[1];onCustomAnchor?.invoke(customU,customV);invalidate()}}};if(e.actionMasked==MotionEvent.ACTION_UP)performClick();return true}; if(selectingFace && e.actionMasked==MotionEvent.ACTION_MOVE)return true; if(e.actionMasked==MotionEvent.ACTION_UP || e.actionMasked==MotionEvent.ACTION_CANCEL)selectingFace=false; if(e.actionMasked==MotionEvent.ACTION_DOWN && !front){val hit=faceBoxes.firstOrNull { it.contains(e.x.toInt(),e.y.toInt()) }; if(hit!=null){selectedX=hit.exactCenterX();selectedY=hit.exactCenterY();selectedFaceId=null;autoTrack=true;onFaceSelected?.invoke();selectingFace=true;return true}}; if(e.actionMasked==MotionEvent.ACTION_DOWN || e.actionMasked==MotionEvent.ACTION_MOVE){autoTrack=false; onManualOrigin?.invoke(); ox=(e.x/max(1,width)).coerceIn(0f,1f); oy=(e.y/max(1,height)).coerceIn(0f,1f)}; if(e.actionMasked==MotionEvent.ACTION_UP)performClick(); return true }
    override fun performClick():Boolean{super.performClick(); return true}
    private fun rand(a:Float,b:Float)=a+rng.nextFloat()*(b-a)
    fun snapshot(c:Canvas){if(running)drawScene(c,false)}
    override fun onDraw(c:Canvas){super.onDraw(c);if(running){drawScene(c,true);onCastFrame?.invoke(effect,creature,power);val moving=power>.025f||items.isNotEmpty(); val active=moving||creature!=0||custom3D; val high=moving && !batchRequested && c.isHardwareAccelerated && allowHighRate?.invoke()==true && !powerManager.isPowerSaveMode && (android.os.Build.VERSION.SDK_INT<29 || powerManager.currentThermalStatus<android.os.PowerManager.THERMAL_STATUS_MODERATE); if(high)postInvalidateDelayed(16L) else postInvalidateDelayed(if(active)33L else 100L)}}
    private fun drawScene(c:Canvas,advance:Boolean){
        val now=if(advance || last==0L)android.os.SystemClock.elapsedRealtime() else last; val dt=if(!advance || last==0L)0f else ((now-last)/1000f).coerceIn(0f,.05f); if(advance)last=now
        val d=resources.displayMetrics.density; val it=items.iterator()
        // No.025: one multiplier for the flame, from the shared FlameStyle table.
        val flame=FlameStyle.scale(flameLevel,creature)
        while(advance && it.hasNext()){ val p=it.next(); val move=p.flight?.let{MagicMath.flightStep(p.age,dt,it)} ?: dt; if(p.flight==null){val gravity=when(p.kind){0->-15f;1->-22f;2->-95f;3->120f;4->310f;else->65f};p.vy+=gravity*d*move;if(p.kind==0||p.kind==5)p.vx+=sin(p.age*8+p.seed)*36f*d*move}; p.age+=dt; p.x+=p.vx*move; p.y+=p.vy*move; if(p.age>=p.ttl)it.remove() }
        val m=mouth?.takeIf { autoTrack && now-mouthTime<450 && it.x in 0f..width.toFloat() && it.y in 0f..height.toFloat() }
        val tx=m?.x ?: ox*width; val ty=m?.y ?: oy*height; val flip=tx<width*.5f
        val cx=width*(if(flip).78f else .22f);val cy=height*.49f;val scale=min(width,height)*.155f;val time=(now%1000000)/1000.0
        val shotTime=now/1000.0
        if(advance && power>.025f)lastShot=shotTime
        afterglow=(1.0-(shotTime-lastShot)/1.1).coerceIn(0.0,1.0).toFloat()
        var sx=if(front)tx else width*.5f;var sy=if(front)ty else height*.60f
        stageShadow?.invoke()?.let { f -> val r=min(width,height)*.16f
            // No.026-D: 広い靄と濃い芯の二層で、足元に接地させる。
            paint.shader=RadialGradient(f.x,f.y,r*1.25f,intArrayOf(0x33000000,Color.TRANSPARENT),null,Shader.TileMode.CLAMP); paint.style=Paint.Style.FILL; c.drawOval(f.x-r*1.25f,f.y-r*.30f,f.x+r*1.25f,f.y+r*.30f,paint)
            paint.shader=RadialGradient(f.x,f.y,r*.62f,intArrayOf(0x4D000000,Color.TRANSPARENT),null,Shader.TileMode.CLAMP); c.drawOval(f.x-r*.62f,f.y-r*.15f,f.x+r*.62f,f.y+r*.15f,paint); paint.shader=null }
        if(creature!=0){paint.shader=RadialGradient(cx,cy+scale*.99f,scale*1.05f,intArrayOf(0x33000000,Color.TRANSPARENT),null,Shader.TileMode.CLAMP);paint.style=Paint.Style.FILL;c.drawOval(cx-scale*1.05f,cy+scale*.82f,cx+scale*1.05f,cy+scale*1.16f,paint);paint.shader=RadialGradient(cx,cy+scale*1.00f,scale*.52f,intArrayOf(0x4D000000,Color.TRANSPARENT),null,Shader.TileMode.CLAMP);c.drawOval(cx-scale*.52f,cy+scale*.90f,cx+scale*.52f,cy+scale*1.10f,paint);paint.shader=null;val muzzle=CreatureMesh.muzzle(kind=creature,flip=flip,time=time,power=power.toDouble(),afterglow=afterglow.toDouble());sx=cx+muzzle.x.toFloat()*scale;sy=cy+muzzle.y.toFloat()*scale
            for(face in CreatureMesh.frame(creature,flip,time,power.toDouble(),afterglow.toDouble(),true)){paint.shader=null;paint.style=Paint.Style.FILL;paint.color=0xff000000.toInt() or MediaMath.litColor(face.color,face.shade,power.toDouble(),effect==2);trianglePath.rewind();trianglePath.moveTo(cx+face.a.x.toFloat()*scale,cy+face.a.y.toFloat()*scale);trianglePath.lineTo(cx+face.b.x.toFloat()*scale,cy+face.b.y.toFloat()*scale);trianglePath.lineTo(cx+face.c.x.toFloat()*scale,cy+face.c.y.toFloat()*scale);trianglePath.close();c.drawPath(trianglePath,paint)} }
        val projectedMouth=if(creature==0)stageMouth?.invoke() else null
        projectedMouth?.let { sx=it.x; sy=it.y }
        if(advance && custom3D && projectedMouth!=null && power<=.025f && canEditCustom?.invoke()==true){anchorPaint.strokeWidth=2*d;c.drawCircle(sx,sy,8*d,anchorPaint)}
        customRect()?.let{r->customImage?.let{img->c.drawBitmap(img,null,RectF(r[0].toFloat(),r[1].toFloat(),(r[0]+r[2]).toFloat(),(r[1]+r[3]).toFloat()),batchPaint)};CustomImageLayout.anchor(r,customU,customV)?.let{p->sx=p[0].toFloat();sy=p[1].toFloat()}}
        if(advance && power<=.025f)emissionCarry=0.0
        // No.026-B: capture redraws must not mutate the live cast state or drop its root glow.
        if(advance){
            castActive = power>.025f && (!custom3D || projectedMouth!=null)
            if(castActive){ castX=sx; castY=sy } else emissionCarry=0.0
        }
        if(advance && power>.025f && (!custom3D || projectedMouth!=null)){val spread=when(effect){0->145f;1->110f;2->75f;3->95f;4->70f;else->145f}; val speed=when(effect){0->245f;1->100f;2->260f;3->205f;4->235f;else->125f}
            val budget=MagicMath.timedSpawn(power,items.size,dt.toDouble(),emissionCarry);emissionCarry=budget.carry
            repeat(budget.count){val flight=if(front||customImage!=null||custom3D)null else .34f; val vx=flight?.let{MagicMath.flightVelocity(sx,tx+rand(-12f,12f)*d,it)} ?: rand(-spread,spread)*power*d;val vy=flight?.let{MagicMath.flightVelocity(sy,ty+rand(-12f,12f)*d,it)} ?: -(speed+rand(0f,100f))*max(.35f,power)*d;val rr=if(effect==2)rand(7f,15f)*(.6f+power) else if(effect==1)rand(7f,19f)*(.7f+power) else rand(6f,17f)*(.65f+power)
                val ttl=if(effect==2)rand(.48f,.78f) else if(effect==1)rand(1.1f,2.1f) else rand(.55f,1.15f)
                items.add(Particle(effect,sx,sy,vx,vy,rr*d,0f,ttl,rand(0f,360f),flight,rand(0f,100f)))} }
        if(batchRequested){
            if(advance){
                batchFrame=null
                val eligible=!powerManager.isPowerSaveMode && (android.os.Build.VERSION.SDK_INT<29 || powerManager.currentThermalStatus<android.os.PowerManager.THERMAL_STATUS_MODERATE)
                if(eligible && !batchFailed && items.isNotEmpty()){
                    val renderer=batchRenderer ?: MagicBatchRenderer.create().also{batchRenderer=it}
                    val batch=items.map{p->
                        val f=p.age/p.ttl
                        val extent=max(2f,p.radius*(if(p.kind==2)1+f*1.6f else .7f+f*.7f)*1.55f)
                        MagicBatchRenderer.Particle(p.x,p.y,extent,p.kind.toFloat(),p.spin*(Math.PI/180).toFloat()+p.age*5,(1-f).coerceIn(0f,1f))
                    }
                    batchFrame=renderer.render(batch,width,height)
                    if(batchFrame==null){batchFailed=true;renderer.close();batchRenderer=null}
                }
            }
            batchFrame?.let{c.drawBitmap(it,null,Rect(0,0,width,height),batchPaint);return}
        }
        if(advance && !batchRequested && gpuPreviewRequested && c.isHardwareAccelerated && android.os.Build.VERSION.SDK_INT>=33 && !gpuAttempted){gpuAttempted=true;gpuParticles=MagicGpuParticles.create()}
        // No.024: light spill. An additive glow under every particle, so the cast lights the
        // camera image instead of sitting on it. One cached bitmap per particle.
        if(!batchRequested && items.isNotEmpty()){
            val prevXfer=paint.xfermode
            paint.xfermode=PorterDuffXfermode(PorterDuff.Mode.ADD)
            paint.style=Paint.Style.FILL; paint.shader=null
            for(p in items){
                val f=p.age/p.ttl; val a=(1f-f).coerceIn(0f,1f)
                val grow=if(p.kind==2) (2.15f+f*2.3f)*flame else 1.5f+f*1.5f
                val gr=p.radius*grow
                if(p.x<-gr||p.x>width+gr||p.y<-gr||p.y>height+gr)continue
                // No.026-D: fire keeps the strongest spill, ice a bright crystal halo, and the
                // see-through materials only a trace (same numbers as the iOS canvas).
                val glowStrength=when(p.kind){0->.14f;1->.09f;2->.54f;3->.34f;4->.09f;else->.08f}
                val glowAlpha=a*a*glowStrength
                if(glowAlpha<.012f)continue
                paint.alpha=(glowAlpha*255).toInt().coerceIn(0,255)
                c.drawBitmap(MagicSprites.glow(p.kind),null,RectF(p.x-gr,p.y-gr,p.x+gr,p.y+gr),paint)
            }
            paint.alpha=255
            paint.xfermode=prevXfer
        }
        for(p in items){val f=p.age/p.ttl; val a=((1-f)*255).toInt().coerceIn(0,255); val x=p.x; val y=p.y; if(a<2)continue; paint.shader=null; paint.style=Paint.Style.FILL; paint.alpha=255
            val cr=if(p.kind==2)p.radius*(1+f*1.6f)*3f*max(1f,flame) else p.radius*5.4f
            if(p.x<-cr||p.x>width+cr||p.y<-cr||p.y>height+cr)continue
            if(advance && !batchRequested && gpuPreviewRequested && c.isHardwareAccelerated && allowHighRate?.invoke()==true && android.os.Build.VERSION.SDK_INT>=33 && !powerManager.isPowerSaveMode && powerManager.currentThermalStatus<android.os.PowerManager.THERMAL_STATUS_MODERATE){
                val gpu=gpuParticles
                if(gpu!=null){
                    val extent=max(2f,p.radius*(if(p.kind==2)1+f*1.6f else .7f+f*.7f)*1.55f)
                    val ok=runCatching{gpu.draw(c,x,y,extent,p.kind,p.spin*(Math.PI/180).toFloat()+p.age*5,a/255f)}.isSuccess
                    if(ok)continue else gpuParticles=null
                }
            }
            when(p.kind){
                1->{ // 泡: 縁・ハイライト・揺れ・はじけ
                    val wob=sin(p.age*7+p.seed)*p.radius*.12f; val bob=sin(p.age*4.3f+p.seed*2)*p.radius*.08f; val bx=x+wob; val by=y+bob; val r=p.radius*(.75f+f*.65f)
                    // No.026-D: 膜を薄く（本体の塗りを減らし）カメラが透ける泡にする。縁とハイライトで形を出す。
                    paint.shader=RadialGradient(bx,by,r,intArrayOf(Color.TRANSPARENT,Color.argb((a*.06f).toInt(),80,220,255),Color.argb((a*.15f).toInt(),255,140,220),Color.TRANSPARENT),floatArrayOf(.25f,.62f,.9f,1f),Shader.TileMode.CLAMP); c.drawCircle(bx,by,r,paint); paint.shader=null
                    paint.style=Paint.Style.STROKE; paint.strokeWidth=max(.9f,r*.085f); paint.shader=SweepGradient(bx,by,intArrayOf(Color.argb(a,255,255,255),Color.argb((a*.50f).toInt(),255,125,220),Color.argb((a*.70f).toInt(),230,255,255),Color.argb(a,255,255,255)),null); c.drawCircle(bx,by,r,paint); paint.shader=null
                    paint.style=Paint.Style.FILL; paint.color=Color.argb((a*.9f).toInt(),255,255,255); c.drawOval(bx-r*.55f,by-r*.62f,bx+r*.0f,by-r*.36f,paint)
                    paint.color=Color.argb((a*.32f).toInt(),255,255,255); c.drawOval(bx+r*.28f,by+r*.30f,bx+r*.56f,by+r*.46f,paint)
                    paint.style=Paint.Style.STROKE;paint.strokeWidth=max(.7f,r*.05f);paint.strokeCap=Paint.Cap.ROUND
                    paint.shader=SweepGradient(bx,by,intArrayOf(Color.argb(0,160,255,220),Color.argb((a*.58f).toInt(),160,255,220),Color.argb((a*.48f).toInt(),190,110,255),Color.TRANSPARENT),null)
                    c.drawArc(bx-r*.84f,by-r*.84f,bx+r*.84f,by+r*.84f,105f,100f,false,paint);paint.shader=null
                    // No.026-D: 内側のレンズ弧と底のコースティックで「石けん膜」らしく見せる。
                    paint.strokeWidth=max(.5f,r*.035f); paint.color=Color.argb((a*.16f).toInt(),255,255,255)
                    c.drawArc(bx-r*.62f,by-r*.62f,bx+r*.62f,by+r*.62f,25f,125f,false,paint)
                    paint.style=Paint.Style.FILL
                    paint.shader=RadialGradient(bx+r*.25f,by+r*.52f,r*.20f,intArrayOf(Color.argb((a*.26f).toInt(),255,255,255),Color.TRANSPARENT),null,Shader.TileMode.CLAMP)
                    c.drawOval(bx+r*.10f,by+r*.44f,bx+r*.40f,by+r*.60f,paint); paint.shader=null
                    if(f>.86f){val pr=r*(1+(f-.86f)*6);paint.style=Paint.Style.STROKE;paint.color=Color.argb(((1-f)/.14f*.7f*255).toInt().coerceIn(0,255),120,235,255);paint.strokeWidth=1.2f*d;c.drawCircle(bx,by,pr,paint);paint.style=Paint.Style.FILL}
                }
                2->{ // No.024 炎: 事前生成した火炎スプライトを加算合成し、重なりを1本の火柱にする
                    val r=p.radius*(1+f*1.0f)*flame; val rise=r*max(0f,f-.30f)*.85f; val sway=sin(p.age*9+p.seed)*r*.30f
                    val av=(1f-f).coerceIn(0f,1f)
                    val prev=paint.xfermode
                    paint.xfermode=PorterDuffXfermode(PorterDuff.Mode.ADD)
                    paint.style=Paint.Style.FILL; paint.shader=null
                    paint.alpha=((av.pow(2.6f)*.86f+.06f*av)*255).toInt().coerceIn(0,255)
                    val w=r*2.45f; val h=r*3.10f; val px=x+sway*.7f; val py=y-rise
                    c.save(); c.rotate(p.spin+p.age*(if(p.vx>=0) 120.32f else -120.32f),px,py)
                    c.drawBitmap(MagicSprites.puff(p.seed),null,RectF(px-w/2f,py-h*.60f,px+w/2f,py+h*.40f),paint)
                    c.restore()
                    if((p.seed%1f)>.55f){
                        val er=p.radius*(.09f+.06f*abs(sin(p.age*7+p.seed)))+.5f*d
                        paint.color=Color.argb((av*.92f*255).toInt().coerceIn(0,255),255,230,148)
                        c.drawCircle(x+sin(p.age*11+p.seed)*r*.8f,y-r*(1f+.9f*f)-rise,er,paint)
                    }
                    // No.026-D: 根元の熱いフレアで火柱を口元につなぐ（キャッシュ済みグローを再利用）。
                    if(f<.42f){
                        val fr=r*(.62f-1.1f*f)
                        paint.alpha=(((1f-f/.42f)*.34f)*255).toInt().coerceIn(0,255)
                        c.drawBitmap(MagicSprites.glow(2),null,RectF(x-fr,y+rise*.35f-fr,x+fr,y+rise*.35f+fr),paint)
                    }
                    paint.alpha=255; paint.xfermode=prev
                    if(f>.42f){
                        val sr=p.radius*(1.5f+f*1.8f)
                        paint.xfermode=null; paint.shader=null
                        paint.alpha=(((f-.42f)/.58f*(1f-f)*.5f)*255).toInt().coerceIn(0,255)
                        c.drawBitmap(MagicSprites.smoke,null,RectF(x+sway*1.6f-sr,y-rise-sr*1.2f,x+sway*1.6f+sr,y-rise+sr*.8f),paint)
                        paint.alpha=255
                    }
                }
                0->{ // No.026-D 風: 速度に応じて伸びる、両端が消える透明なガスト
                    val r=p.radius*(.9f+f*.9f);val ph=p.age*9+p.seed;val dir=if(p.vx>=0)1f else -1f
                    val speed=min(1.5f,max(.45f,abs(p.vx)/240f));val len=r*(2.05f+.85f*speed)
                    for(k in 0..2){val off=k*r*.40f;val path=effectPath;path.rewind();val sx=x-len*dir+off*dir;val sy=y+r-off*.7f;val ex=x+len*dir+off*dir;val ey=y-r+off*.7f
                        path.moveTo(sx,sy);path.quadTo(x+sin(ph+k)*r*.55f,y-r*(1.35f+.22f*k)+off,ex,ey)
                        paint.style=Paint.Style.STROKE;paint.strokeCap=Paint.Cap.ROUND;paint.color=Color.argb((a*.09f).toInt(),120,225,255);paint.strokeWidth=r*.38f;c.drawPath(path,paint);paint.alpha=255
                        paint.shader=LinearGradient(sx,sy,ex,ey,intArrayOf(Color.TRANSPARENT,Color.argb((a*.62f).toInt(),255,255,255),Color.argb((a*.30f).toInt(),80,220,255),Color.TRANSPARENT),null,Shader.TileMode.CLAMP);paint.strokeWidth=max(.7f,r*.085f);c.drawPath(path,paint);paint.shader=null
                        if(k==1){paint.color=Color.argb((a*.24f).toInt(),255,255,255);paint.strokeWidth=max(.7f,r*.045f);paint.pathEffect=DashPathEffect(floatArrayOf(r*.30f,r*.22f),0f);c.drawPath(path,paint);paint.pathEffect=null}}
                    val gust=effectPath;gust.rewind();val gsx=x-len*1.55f*dir;val gsy=y+r*.55f;val gex=x+len*.9f*dir;val gey=y-r*.5f
                    gust.moveTo(gsx,gsy);gust.quadTo(x-len*.30f*dir,y-r*.85f,gex,gey)
                    paint.shader=LinearGradient(gsx,gsy,gex,gey,intArrayOf(Color.TRANSPARENT,Color.argb((a*.16f).toInt(),255,255,255),Color.TRANSPARENT),null,Shader.TileMode.CLAMP);paint.strokeWidth=max(.5f,r*.05f);c.drawPath(gust,paint);paint.shader=null;paint.style=Paint.Style.FILL
                }
                4->{ // No.026-D 水: 落下速度で伸びる透明な雫、先端のリム光と底のコースティック
                    val r=p.radius*(.7f+f*.7f);val stretch=min(.38f,max(0f,abs(p.vy)/1100f));val dw=r*(.95f-.16f*stretch);val dh=r*(1f+.40f*stretch)
                    paint.shader=RadialGradient(x-dw*.2f,y-dh*.35f,dh*1.3f,intArrayOf(Color.argb((a*.78f).toInt(),255,255,255),Color.argb((a*.62f).toInt(),30,210,255),Color.argb((a*.18f).toInt(),0,80,255)),null,Shader.TileMode.CLAMP)
                    trianglePath.rewind();trianglePath.moveTo(x,y-dh);trianglePath.quadTo(x-dw*1.15f,y+dh*.7f,x,y+dh);trianglePath.quadTo(x+dw*1.15f,y+dh*.7f,x,y-dh);trianglePath.close();c.drawPath(trianglePath,paint);paint.shader=null
                    paint.style=Paint.Style.STROKE;paint.strokeCap=Paint.Cap.ROUND;paint.color=Color.argb((a*.42f).toInt(),214,255,255);paint.strokeWidth=max(.5f,dw*.10f)
                    c.drawArc(x-dh*.62f,y+dh*.12f-dh*.62f,x+dh*.62f,y+dh*.12f+dh*.62f,200f,140f,false,paint)
                    paint.strokeWidth=max(.6f,dw*.075f);paint.color=Color.argb((a*.78f).toInt(),255,255,255);trianglePath.rewind();trianglePath.moveTo(x-dw*.16f,y-dh*.54f);trianglePath.quadTo(x-dw*.49f,y-dh*.1f,x-dw*.36f,y+dh*.15f);c.drawPath(trianglePath,paint)
                    paint.style=Paint.Style.FILL;paint.color=Color.argb((a*.28f).toInt(),255,255,255);c.drawOval(x+dw*.10f,y+dh*.40f,x+dw*.36f,y+dh*.60f,paint)
                }
                5->{ // No.026-D 花: 折り返した片面の陰影・縁の暗さ・脈の広がり
                    val r=p.radius*(.7f+f*.7f);c.save();c.translate(x,y);c.rotate(p.spin+f*286)
                    val w=r*(.20f+.34f*abs(cos(p.age*5+p.seed)))
                    trianglePath.rewind();trianglePath.moveTo(0f,r);trianglePath.quadTo(-w*1.8f,-r*.8f,0f,-r*.78f);trianglePath.quadTo(w*1.8f,-r*.8f,0f,r);trianglePath.close()
                    paint.shader=LinearGradient(-w,-r,w,r,intArrayOf(Color.argb(a,255,235,242),Color.argb((a*.90f).toInt(),255,110,180),Color.argb((a*.62f).toInt(),255,0,60)),null,Shader.TileMode.CLAMP);c.drawPath(trianglePath,paint);paint.shader=null
                    val fold=effectPath;fold.rewind();fold.moveTo(0f,r*.94f);fold.quadTo(w*.95f,0f,0f,-r*.64f);fold.quadTo(w*.32f,r*.12f,0f,r*.94f);fold.close()
                    paint.shader=LinearGradient(0f,r,w,-r*.6f,intArrayOf(Color.argb((a*.42f).toInt(),189,26,82),Color.argb((a*.20f).toInt(),133,5,51)),null,Shader.TileMode.CLAMP);c.drawPath(fold,paint);paint.shader=null
                    paint.style=Paint.Style.STROKE;paint.strokeWidth=max(.5f,r*.035f);paint.color=Color.argb((a*.32f).toInt(),153,10,56);c.drawPath(trianglePath,paint)
                    paint.strokeWidth=max(.5f,r*.045f);paint.color=Color.argb((a*.35f).toInt(),255,255,255);fold.rewind();fold.moveTo(0f,r*.78f);fold.quadTo(w*.18f,0f,0f,-r*.55f);c.drawPath(fold,paint)
                    paint.strokeWidth=max(.4f,r*.030f);paint.color=Color.argb((a*.22f).toInt(),255,204,224);fold.rewind();fold.moveTo(0f,r*.30f);fold.quadTo(w*.30f,-r*.02f,w*.62f,-r*.34f);c.drawPath(fold,paint)
                    paint.style=Paint.Style.FILL;c.restore()
                }
                3->{ // No.026-D 氷: 半透明の六角ファセット・磨かれた光沢線・瞬く星
                    val r=p.radius*(.7f+f*.7f)
                    val path=effectPath;path.rewind()
                    for(i in 0 until 6){val ang=i*Math.PI/3.0+p.spin*Math.PI/180.0;val vx=x+cos(ang).toFloat()*r*.46f;val vy=y+sin(ang).toFloat()*r*.46f;if(i==0)path.moveTo(vx,vy) else path.lineTo(vx,vy)}
                    path.close()
                    paint.style=Paint.Style.FILL;paint.shader=RadialGradient(x,y,r*.55f,intArrayOf(Color.argb((a*.30f).toInt(),148,224,255),Color.argb((a*.12f).toInt(),15,87,219),Color.TRANSPARENT),null,Shader.TileMode.CLAMP)
                    c.drawPath(path,paint);paint.shader=null
                    path.rewind()
                    for(i in 0 until 6){val angle=i*Math.PI/3.0+p.spin*Math.PI/180.0;val dx=cos(angle).toFloat();val dy=sin(angle).toFloat();path.moveTo(x,y);path.lineTo(x+dx*r,y+dy*r);for(side in -1..1 step 2){val b=angle+Math.PI+side*Math.PI/4;val jx=x+dx*r*.67f;val jy=y+dy*r*.67f;path.moveTo(jx,jy);path.lineTo(jx+cos(b).toFloat()*r*.32f,jy+sin(b).toFloat()*r*.32f)}}
                    paint.style=Paint.Style.STROKE;paint.strokeCap=Paint.Cap.ROUND
                    paint.color=Color.argb((a*.22f).toInt(),80,220,255);paint.strokeWidth=5*d;c.drawPath(path,paint)
                    paint.color=Color.argb(a,80,220,255);paint.strokeWidth=max(d,r*.14f);c.drawPath(path,paint)
                    paint.color=Color.argb(a,255,255,255);paint.strokeWidth=max(.5f*d,r*.045f);c.drawPath(path,paint)
                    val gloss=max(0f,sin(p.age*3.1f+p.seed))
                    if(gloss>.05f){val ga=p.spin*Math.PI/180.0+2.1;paint.color=Color.argb((a*.58f*gloss).toInt().coerceIn(0,255),255,255,255);paint.strokeWidth=max(.5f,r*.06f);path.rewind();path.moveTo(x+cos(ga).toFloat()*r*.10f,y+sin(ga).toFloat()*r*.10f);path.lineTo(x+cos(ga).toFloat()*r*.44f,y+sin(ga).toFloat()*r*.44f);c.drawPath(path,paint)}
                    paint.style=Paint.Style.FILL
                    val glint=.45f+.55f*abs(sin(p.age*6+p.seed));paint.color=Color.argb((a*glint).toInt(),255,255,255);c.drawCircle(x,y,r*.12f,paint)
                    val twinkle=max(0f,sin(p.age*3.4f+p.seed*1.7f))
                    if(twinkle>.72f){val sp=r*(twinkle-.72f)/.28f*.44f;trianglePath.rewind();trianglePath.moveTo(x-sp,y);trianglePath.lineTo(x,y-sp*.28f);trianglePath.lineTo(x+sp,y);trianglePath.lineTo(x,y+sp*.28f);trianglePath.close();paint.color=Color.argb((a*.9f).toInt(),255,255,255);c.drawPath(trianglePath,paint)}
                }
                else->Unit
            }
        }
        // No.024: the cast is anchored where it leaves the creature: a three-puff ignition cone
        // for fire, a bright orb for the other five, so the plume never floats free of the mouth.
        if(castActive && power>.05f){
            val prevXfer=paint.xfermode
            paint.xfermode=PorterDuffXfermode(PorterDuff.Mode.ADD)
            paint.shader=null; paint.style=Paint.Style.FILL
            val s=min(width,height)*.042f*(.55f+.85f*power)*(if(effect==2)flame else 1f)
            if(effect==2){
                for(k in 0..2){
                    val kd=k.toFloat()
                    paint.alpha=((.92f-.24f*kd)*255).toInt().coerceIn(0,255)
                    val w=s*(1f+.5f*kd); val h=s*(1.55f+.75f*kd)
                    c.drawBitmap(MagicSprites.puff(3.1f),null,
                        RectF(castX-w/2f,castY-h*.52f-kd*s*.42f,castX+w/2f,castY+h*.48f-kd*s*.42f),paint)
                }
            }
            paint.alpha=((when(effect){2->.55f;3->.40f;1,4->.24f;else->.30f})*255).toInt().coerceIn(0,255)
            c.drawBitmap(MagicSprites.glow(effect),null,RectF(castX-s*1.7f,castY-s*1.7f,castX+s*1.7f,castY+s*1.7f),paint)
            paint.alpha=255; paint.xfermode=prevXfer
        }
    }
}


internal object MagicPreferences{
    fun store(c:android.content.Context)=c.getSharedPreferences("blow_magic_settings",android.content.Context.MODE_PRIVATE)
    fun mic(c:android.content.Context)=store(c).getBoolean("mic",true)
    fun sensitivity(c:android.content.Context)=store(c).getFloat("sensitivity",1f).coerceIn(.5f,2f)
    fun saveMic(c:android.content.Context,v:Boolean){store(c).edit().putBoolean("mic",v).apply()}
    fun saveSensitivity(c:android.content.Context,v:Float){store(c).edit().putFloat("sensitivity",v.coerceIn(.5f,2f)).apply()}
    // No.025: -1 = automatic (the T-Rex is born larger), 0/1/2 = 小/標準/大 chosen by the user.
    fun flame(c:android.content.Context)=store(c).getInt("flame",FlameStyle.AUTO).coerceIn(-1,2)
    fun saveFlame(c:android.content.Context,v:Int){store(c).edit().putInt("flame",v.coerceIn(-1,2)).apply()}
}
class HomeActivity:ComponentActivity(){
    private var pendingAR=false
    private var showingSettings=false
    /** No.028-C: the settings switch answers with the same tick the rest of the UI uses. */
    private val haptics by lazy { MagicHaptics(this) }
    private val permissions=registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()){result->
        if(ContextCompat.checkSelfPermission(this,Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED)launchCamera(pendingAR)
        else Toast.makeText(this,tr("カメラ許可が必要です。設定から変更できます。"),Toast.LENGTH_LONG).show()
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
    override fun onCreate(savedInstanceState:Bundle?){super.onCreate(savedInstanceState);MagicLanguage.load(this);pendingAR=savedInstanceState?.getBoolean("pendingAR")?:false;onBackPressedDispatcher.addCallback(this,object:androidx.activity.OnBackPressedCallback(true){override fun handleOnBackPressed(){if(showingSettings)showHome() else finish()}});if(savedInstanceState?.getBoolean("settings")==true)showSettings() else showHome()}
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
        val p=screen();p.addView(action(tr("⚙ 設定")){showSettings()})
        p.addView(label(tr("✦ 息で、世界に魔法を。"),16f).apply{setTextColor(0xff79e9c5.toInt());setPadding(0,dp(24),0,dp(8))})
        p.addView(label("BLOW\nMAGIC!!",44f).apply{setTypeface(null,Typeface.BOLD)})
        p.addView(label(tr("いつもの景色が、魔法の世界に。"),18f).apply{setPadding(0,dp(8),0,dp(20))})
        p.addView(label(if(MagicEditionAccess.pro(this))tr("開発用PROプレビュー")else tr("無料版"),14f))
        p.addView(action(tr("📷 LIVE MAGIC\n通常カメラ・自撮り・魔法")){openCamera(false)})
        p.addView(action(tr("🐉 AR MAGIC\n現実空間にドラゴン・恐竜を配置")){openCamera(true)})
        p.addView(label("🌪️  🫧  🔥  🧊  💧  🌸",22f).apply{setPadding(0,dp(24),0,dp(8))})
        p.addView(label(tr("写真・動画を保存して楽しもう。"),15f))
        p.addView(label(tr("AR非対応端末は通常カメラで遊べます。\nv0.5.0 • 開発版"),13f))
    }
    private fun showSettings(){
        showingSettings=true
        val p=screen();p.addView(action(tr("〈 ホーム")){showHome()});p.addView(label(tr("設定"),28f))
        // T-set (2026-12-25): `🌐 言語 (Language)` (English UI already reads "Language" → `🌐 Language`)
        val langLabel=tr("言語").let{b->if(b.equals("Language",true))"🌐 $b" else "🌐 $b (Language)"}
        p.addView(label(langLabel,16f))
        val languages=Spinner(this).apply{adapter=ArrayAdapter(this@HomeActivity,android.R.layout.simple_spinner_dropdown_item,MagicLanguage.names);setSelection(MagicLanguage.index)}
        languages.onItemSelectedListener=object:AdapterView.OnItemSelectedListener{override fun onNothingSelected(parent:AdapterView<*>?){};override fun onItemSelected(parent:AdapterView<*>?,view:View?,position:Int,id:Long){if(position!=MagicLanguage.index){MagicLanguage.save(this@HomeActivity,position);showSettings()}}};p.addView(languages)
        p.addView(Switch(this).apply{text=tr("息検知");setTextColor(Color.WHITE);isChecked=MagicPreferences.mic(this@HomeActivity);setOnCheckedChangeListener{_,on->MagicPreferences.saveMic(this@HomeActivity,on)}})
        val value=label(tr("感度 ")+String.format(java.util.Locale.US,"%.2f",MagicPreferences.sensitivity(this)),16f);p.addView(value)
        p.addView(SeekBar(this).apply{max=150;progress=((MagicPreferences.sensitivity(this@HomeActivity)-.5f)*100).toInt();setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{override fun onProgressChanged(s:SeekBar?,n:Int,u:Boolean){val v=.5f+n/100f;MagicPreferences.saveSensitivity(this@HomeActivity,v);value.text=tr("感度 ")+String.format(java.util.Locale.US,"%.2f",v)};override fun onStartTrackingTouch(s:SeekBar?){};override fun onStopTrackingTouch(s:SeekBar?){}})})
        val prefs=MagicPreferences.store(this)
        p.addView(label("FREE / PRO",22f));p.addView(label(tr("無料版：恐竜・ドラゴン・全6魔法・通常/ARカメラ・写真と動画（音声付き）"),15f));p.addView(label(tr("PRO：外部データ読み込み（MY MAGIC CREATURE）"),15f))
        if(MagicEditionAccess.debug(this)){p.addView(Switch(this).apply{text=tr("開発用PROプレビュー");setTextColor(Color.WHITE);isChecked=MagicEditionAccess.pro(this@HomeActivity);setOnCheckedChangeListener{_,on->prefs.edit().putBoolean("previewPro",on).apply()}});p.addView(label(tr("開発用切替です。購入・請求は発生しません。"),14f))}
        p.addView(Switch(this).apply{text=tr("効果音");setTextColor(Color.WHITE);isChecked=prefs.getBoolean("sfx",true);setOnCheckedChangeListener{_,on->prefs.edit().putBoolean("sfx",on).apply()}})
        p.addView(label(tr("音量"),16f));p.addView(SeekBar(this).apply{max=100;progress=(prefs.getFloat("volume",.6f)*100).toInt();setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{override fun onProgressChanged(s:SeekBar?,n:Int,u:Boolean){prefs.edit().putFloat("volume",n/100f).apply()};override fun onStartTrackingTouch(s:SeekBar?){};override fun onStopTrackingTouch(s:SeekBar?){}})})
        p.addView(label(tr("息操作では誤反応防止のため息を止めた後に短く鳴ります。長押しでは発射中に鳴ります。"),14f))
        p.addView(Switch(this).apply{text=tr("バイブ");setTextColor(Color.WHITE);isChecked=prefs.getBoolean("haptic",true);setOnCheckedChangeListener{_,on->prefs.edit().putBoolean("haptic",on).apply();if(on){haptics.play(HapticCore.Event.MAGIC_SELECT)}}})
        p.addView(label(tr("端末が振動しない設定のときは振動しません。"),14f))
        p.addView(action(tr("操作設定を初期値へ戻す")){MagicPreferences.saveMic(this,true);MagicPreferences.saveSensitivity(this,1f);prefs.edit().putBoolean("sfx",true).putFloat("volume",.6f).putBoolean("haptic",true).apply();showSettings()})
        p.addView(label(tr("遊び方\n通常カメラ：魔法を選び、息を吹くか長押しで発射。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。"),16f))
        p.addView(label(tr("プライバシー・権限\n顔の位置と息は端末内で処理します。顔による個人識別は行いません。音声は保存しません。作品は撮影操作で保存します。"),16f).apply{setPadding(0,dp(20),0,0)})
        p.addView(action(tr("端末のアプリ設定を開く")){startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,android.net.Uri.parse("package:$packageName")))})
        p.addView(label(tr("BLOW MAGIC!! v0.5.0（開発版）"),14f))
    }
}

// Generated from the same 12-language catalog as Swift.
internal object MagicLanguage {
    val codes=listOf("ja","en","zh-Hans","zh-Hant","ko","es","fr","de","pt","it","th","vi")
    val names=listOf("日本語","English","简体中文","繁體中文","한국어","Español","Français","Deutsch","Português","Italiano","ไทย","Tiếng Việt")
    @Volatile var index=0;private set
    fun load(c:android.content.Context){index=codes.indexOf(MagicPreferences.store(c).getString("language","ja")).coerceAtLeast(0)}
    fun save(c:android.content.Context,i:Int){index=i.coerceIn(0,codes.lastIndex);MagicPreferences.store(c).edit().putString("language",codes[index]).apply()}
    val catalog=mapOf(
        "ファイルを読み込み中…" to listOf("ファイルを読み込み中…","Reading file…","正在读取文件…","正在讀取檔案…","파일을 불러오는 중…","Leyendo archivo…","Lecture du fichier…","Datei wird gelesen…","Lendo arquivo…","Lettura del file…","กำลังอ่านไฟล์…","Đang đọc tệp…"),
        "3Dモデルを解析中…" to listOf("3Dモデルを解析中…","Analysing 3D model…","正在解析3D模型…","正在解析3D模型…","3D 모델 분석 중…","Analizando modelo 3D…","Analyse du modèle 3D…","3D-Modell wird analysiert…","Analisando modelo 3D…","Analisi del modello 3D…","กำลังวิเคราะห์โมเดล 3D…","Đang phân tích mô hình 3D…"),
        "シーンを準備中…" to listOf("シーンを準備中…","Preparing the scene…","正在准备场景…","正在準備場景…","장면 준비 중…","Preparando la escena…","Préparation de la scène…","Szene wird vorbereitet…","Preparando a cena…","Preparazione della scena…","กำลังเตรียมฉาก…","Đang chuẩn bị cảnh…"),
        "3Dモデルを準備中…" to listOf("3Dモデルを準備中…","Preparing 3D model…","正在准备3D模型…","正在準備3D模型…","3D 모델 준비 중…","Preparando modelo 3D…","Préparation du modèle 3D…","3D-Modell wird vorbereitet…","Preparando modelo 3D…","Preparazione del modello 3D…","กำลังเตรียมโมเดล 3D…","Đang chuẩn bị mô hình 3D…"),
        "端末内で処理中・外部には送信しません" to listOf("端末内で処理中・外部には送信しません","Processed on this device — nothing is sent out","在本机处理，不会向外部发送","在本機處理，不會傳送到外部","기기 안에서 처리 · 외부로 전송하지 않습니다","Se procesa en el dispositivo: no se envía nada","Traitement sur l’appareil — rien n’est envoyé","Wird auf dem Gerät verarbeitet – nichts wird gesendet","Processado no aparelho — nada é enviado","Elaborato sul dispositivo: niente viene inviato","ประมวลผลในเครื่อง ไม่มีการส่งออกไปภายนอก","Xử lý trên thiết bị — không gửi ra ngoài"),
        "魔法の大きさ" to listOf("魔法の大きさ","Spell size","魔法大小","魔法大小","마법 크기","Tamaño de la magia","Taille du sort","Zaubergröße","Tamanho da magia","Dimensione magia","ขนาดเวทมนตร์","Cỡ phép"),
        "自動モード" to listOf("自動モード","Auto mode","自动模式","自動模式","자동 모드","Modo automático","Mode auto","Auto-Modus","Modo automático","Modalità automatica","โหมดอัตโนมัติ","Chế độ tự động"),
        "手動モード" to listOf("手動モード","Manual mode","手动模式","手動模式","수동 모드","Modo manual","Mode manuel","Manueller Modus","Modo manual","Modalità manuale","โหมดแมนนวล","Chế độ thủ công"),
        "手動" to listOf("手動","Manual","手动","手動","수동","Manual","Manuel","Manuell","Manual","Manuale","แมนนวล","Thủ công"),
        "3秒ごと" to listOf("3秒ごと","Every 3 s","每3秒","每3秒","3초마다","Cada 3 s","Toutes les 3 s","Alle 3 s","A cada 3 s","Ogni 3 s","ทุก 3 วิ","Mỗi 3 giây"),
        "5秒ごと" to listOf("5秒ごと","Every 5 s","每5秒","每5秒","5초마다","Cada 5 s","Toutes les 5 s","Alle 5 s","A cada 5 s","Ogni 5 s","ทุก 5 วิ","Mỗi 5 giây"),
        "魔法のタイミング" to listOf("魔法のタイミング","Cast timing","施法时机","施法時機","마법 타이밍","Momento del lanzamiento","Moment du lancer","Zauber-Timing","Momento do lançamento","Momento del lancio","จังหวะปล่อยเวท","Thời điểm tung phép"),
        "自動で首を動かし、選んだ間隔で魔法を放ちます" to listOf("自動で首を動かし、選んだ間隔で魔法を放ちます","The creature moves on its own and casts at the interval you choose.","自动摆动头部，按所选间隔施放魔法。","自動擺動頭部，按所選間隔施放魔法。","자동으로 고개를 움직이며 선택한 간격마다 마법을 발사합니다.","La criatura mueve la cabeza sola y lanza magia al intervalo elegido.","La créature bouge la tête toute seule et lance un sort à l’intervalle choisi.","Die Kreatur bewegt den Kopf von selbst und zaubert im gewählten Intervall.","A criatura move a cabeça sozinha e lança magia no intervalo escolhido.","La creatura muove la testa da sola e lancia magie all’intervallo scelto.","ตัวละครขยับหัวเองและปล่อยเวทตามช่วงเวลาที่เลือก","Nhân vật tự động lắc đầu và tung phép theo khoảng thời gian đã chọn."),
        "タップで開く" to listOf("タップで開く","Tap to open","点击打开","點擊開啟","탭하여 펼치기","Toca para abrir","Touchez pour ouvrir","Tippen zum Öffnen","Toque para abrir","Tocca per aprire","แตะเพื่อเปิด","Chạm để mở"),
        "体" to listOf("体","Body","身体","身體","몸","Cuerpo","Corps","Körper","Corpo","Corpo","ลำตัว","Thân"),
        "顔" to listOf("顔","Face","脸","臉","얼굴","Cara","Visage","Gesicht","Rosto","Viso","ใบหน้า","Mặt"),
        "体の向き" to listOf("体の向き","Body direction","身体朝向","身體朝向","몸 방향","Dirección del cuerpo","Orientation du corps","Körperrichtung","Direção do corpo","Direzione del corpo","ทิศทางลำตัว","Hướng thân"),
        "顔の向き" to listOf("顔の向き","Face direction","脸部朝向","臉部朝向","얼굴 방향","Dirección de la cara","Orientation du visage","Gesichtsrichtung","Direção do rosto","Direzione del viso","ทิศทางใบหน้า","Hướng mặt"),
        "顔の左右" to listOf("顔の左右","Face left/right","脸部左右","臉部左右","얼굴 좌우","Cara izquierda/derecha","Visage gauche/droite","Gesicht links/rechts","Rosto esquerda/direita","Viso destra/sinistra","ใบหน้าซ้าย/ขวา","Mặt trái/phải"),
        "顔の上下" to listOf("顔の上下","Face up/down","脸部上下","臉部上下","얼굴 위아래","Cara arriba/abajo","Visage haut/bas","Gesicht oben/unten","Rosto cima/baixo","Viso su/giù","ใบหน้าขึ้น/ลง","Mặt lên/xuống"),
        "ドラッグで向き・ピンチで大きさ" to listOf("ドラッグで向き・ピンチで大きさ","Drag to turn, pinch to resize","拖动调整朝向・双指调整大小","拖曳調整朝向・雙指調整大小","드래그로 방향 조절·핀치로 크기 조절","Arrastra para girar y pellizca para el tamaño","Glissez pour tourner, pincez pour la taille","Ziehen dreht, Kneifen ändert die Größe","Arraste para girar e pince para o tamanho","Trascina per girare, pizzica per la dimensione","ลากเพื่อหมุน หนีบเพื่อปรับขนาด","Kéo để xoay, chụm để chỉnh cỡ"),
        "魔法の迫力" to listOf("魔法の迫力","Magic power","魔法威力","魔法威力","마법의 위력","Potencia mágica","Puissance magique","Magiekraft","Força mágica","Potenza magica","พลังเวทมนตร์","Sức mạnh phép thuật"),
        "控えめ" to listOf("控えめ","Light","柔和","柔和","은은하게","Suave","Discret","Dezent","Suave","Discreto","เบาๆ","Nhẹ nhàng"),
        "MAX" to listOf("MAX","MAX","MAX","MAX","MAX","MAX","MAX","MAX","MAX","MAX","MAX","MAX"),
        "モデル調整" to listOf("モデル調整","Model adjust","模型调整","模型調整","모델 조정","Ajustar modelo","Régler le modèle","Modell anpassen","Ajustar modelo","Regola modello","ปรับโมเดล","Điều chỉnh mô hình"),
        "上下の向き" to listOf("上下の向き","Tilt up/down","上下朝向","上下朝向","위아래 방향","Inclinación","Inclinaison","Neigung","Inclinação","Inclinazione","เงย/ก้ม","Hướng lên/xuống"),
        "左右の向き" to listOf("左右の向き","Turn left/right","左右朝向","左右朝向","좌우 방향","Giro izquierda/derecha","Rotation gauche/droite","Drehung links/rechts","Giro esquerda/direita","Rotazione destra/sinistra","หันซ้าย/ขวา","Hướng trái/phải"),
        "ここに置く" to listOf("ここに置く","Place here","放在这里","放在這裡","여기에 배치","Colocar aquí","Placer ici","Hier platzieren","Colocar aqui","Posiziona qui","วางตรงนี้","Đặt ở đây"),
        "配置を戻す" to listOf("配置を戻す","Reset placement","撤销放置","復原放置","배치 되돌리기","Restablecer posición","Annuler le placement","Platzierung zurücksetzen","Desfazer posição","Ripristina posizione","รีเซ็ตตำแหน่ง","Đặt lại vị trí"),
        "画面をタップして目の前に配置" to listOf("画面をタップして目の前に配置","Tap the screen to place in front of you","点击屏幕放在面前","點擊螢幕放在面前","화면을 탭해 눈앞에 배치","Toca la pantalla para colocar delante","Touchez l’écran pour placer devant vous","Tippe auf den Bildschirm, um vor dir zu platzieren","Toque na tela para colocar à sua frente","Tocca lo schermo per posizionare davanti","แตะหน้าจอเพื่อวางตรงหน้า","Chạm màn hình để đặt phía trước"),
        "配置しました。長押しで発射" to listOf("配置しました。長押しで発射","Placed. Hold to cast","已放置。长按发射","已放置。長按發射","배치 완료. 길게 눌러 발사","Colocado. Mantén para lanzar","Placé. Maintenez pour lancer","Platziert. Halten zum Zaubern","Posicionado. Segure para lançar","Posizionato. Tieni premuto per lanciare","วางแล้ว กดค้างเพื่อยิง","Đã đặt. Giữ để tung"),
        "タップで配置" to listOf("タップで配置","Tap to place","点击放置","點擊放置","탭으로 배치","Toca para colocar","Touchez pour placer","Tippen zum Platzieren","Toque para colocar","Tocca per posizionare","แตะเพื่อวาง","Chạm để đặt"),
        "AR：タップで目の前に配置。大きさ・向き・迫力を調整して魔法を放てます。" to listOf("AR：タップで目の前に配置。大きさ・向き・迫力を調整して魔法を放てます。","AR: tap to place it right in front of you. Adjust size, direction and power, then cast.","AR：点击即可放在面前。可调整大小、朝向和威力后施展魔法。","AR：點擊即可放在面前。可調整大小、朝向和威力後施展魔法。","AR: 탭하면 눈앞에 바로 배치됩니다. 크기·방향·위력을 조절한 뒤 마법을 발사하세요.","AR: toca para colocarlo delante de ti. Ajusta tamaño, dirección y potencia y lanza magia.","RA : touchez pour le placer juste devant vous. Réglez taille, direction et puissance, puis lancez.","AR: Tippen platziert die Kreatur direkt vor dir. Größe, Richtung und Kraft einstellen, dann zaubern.","AR: toque para colocá-lo logo à sua frente. Ajuste tamanho, direção e potência e lance magia.","AR: tocca per posizionarlo davanti a te. Regola dimensioni, direzione e potenza, poi lancia.","AR: แตะเพื่อวางตรงหน้า ปรับขนาด ทิศทาง และพลัง แล้วปล่อยเวทมนตร์","AR: chạm để đặt ngay phía trước. Chỉnh kích thước, hướng và sức mạnh rồi tung phép."),
        "タップで目の前に出現。6種類の魔法を放てる" to listOf("タップで目の前に出現。6種類の魔法を放てる","Tap to summon it in front of you. Cast all 6 spells.","点击即可出现在面前。可施展6种魔法。","點擊即可出現在面前。可施展6種魔法。","탭하면 눈앞에 등장. 6가지 마법을 발사할 수 있습니다.","Toca para que aparezca delante de ti. Lanza los 6 hechizos.","Touchez pour le faire apparaître devant vous. Lancez les 6 sorts.","Tippen lässt die Kreatur vor dir erscheinen. Alle 6 Zauber wirken.","Toque para fazê-lo aparecer à sua frente. Lance as 6 magias.","Tocca per farlo apparire davanti a te. Lancia le 6 magie.","แตะเพื่อให้ปรากฏตรงหน้า ปล่อยเวทมนตร์ได้ทั้ง 6 ชนิด","Chạm để xuất hiện phía trước. Tung được cả 6 loại phép."),
        "設定" to listOf("設定","Settings","设置","設定","설정","Ajustes","Réglages","Einstellungen","Configurações","Impostazioni","การตั้งค่า","Cài đặt"),
        "言語" to listOf("言語","Language","语言","語言","언어","Idioma","Langue","Sprache","Idioma","Lingua","ภาษา","Ngôn ngữ"),
        "操作" to listOf("操作","Controls","操作","操作","조작","Controles","Commandes","Bedienung","Controles","Comandi","การควบคุม","Điều khiển"),
        "遊び方" to listOf("遊び方","How to play","玩法","玩法","플레이 방법","Cómo jugar","Comment jouer","Spielanleitung","Como jogar","Come giocare","วิธีเล่น","Cách chơi"),
        "プライバシー・権限" to listOf("プライバシー・権限","Privacy & permissions","隐私与权限","隱私與權限","개인정보 및 권한","Privacidad y permisos","Confidentialité et autorisations","Datenschutz & Berechtigungen","Privacidade e permissões","Privacy e permessi","ความเป็นส่วนตัวและสิทธิ์","Quyền riêng tư và quyền truy cập"),
        "アプリ情報" to listOf("アプリ情報","About","关于应用","關於應用程式","앱 정보","Acerca de","À propos","Über die App","Sobre","Informazioni","เกี่ยวกับแอป","Giới thiệu"),
        "閉じる" to listOf("閉じる","Close","关闭","關閉","닫기","Cerrar","Fermer","Schließen","Fechar","Chiudi","ปิด","Đóng"),
        "〈 ホーム" to listOf("〈 ホーム","‹ Home","‹ 首页","‹ 首頁","‹ 홈","‹ Inicio","‹ Accueil","‹ Start","‹ Início","‹ Home","‹ หน้าหลัก","‹ Trang chủ"),
        "ホームへ戻る" to listOf("ホームへ戻る","Back to home","返回首页","返回首頁","홈으로","Volver al inicio","Retour à l’accueil","Zur Startseite","Voltar ao início","Torna alla home","กลับหน้าหลัก","Về trang chủ"),
        "通常カメラ" to listOf("通常カメラ","Live camera","普通相机","一般相機","일반 카메라","Cámara normal","Caméra classique","Normale Kamera","Câmera normal","Fotocamera normale","กล้องปกติ","Camera thường"),
        "〈 通常カメラ" to listOf("〈 通常カメラ","‹ Live camera","‹ 普通相机","‹ 一般相機","‹ 일반 카메라","‹ Cámara","‹ Caméra","‹ Kamera","‹ Câmera","‹ Fotocamera","‹ กล้องปกติ","‹ Camera"),
        "いつもの景色が、魔法の世界に。" to listOf("いつもの景色が、魔法の世界に。","Turn everyday scenes into a magical world.","让日常景色变成魔法世界。","讓日常景色變成魔法世界。","일상의 풍경이 마법의 세계로.","Convierte tu entorno en un mundo mágico.","Transformez le quotidien en monde magique.","Verwandle deine Umgebung in eine magische Welt.","Transforme seu dia a dia em um mundo mágico.","Trasforma il quotidiano in un mondo magico.","เปลี่ยนภาพรอบตัวให้เป็นโลกเวทมนตร์","Biến cảnh vật thường ngày thành thế giới phép thuật."),
        "通常カメラ • 自撮り・相手の顔・6種類の魔法" to listOf("通常カメラ • 自撮り・相手の顔・6種類の魔法","Live camera • selfies, faces and six spells","普通相机・自拍・人脸・六种魔法","一般相機・自拍・人臉・六種魔法","일반 카메라 · 셀카 · 얼굴 · 마법 6종","Cámara, selfis, rostros y seis hechizos","Caméra, selfies, visages et six sorts","Kamera, Selfies, Gesichter und sechs Zauber","Câmera, selfies, rostos e seis magias","Fotocamera, selfie, volti e sei magie","กล้อง เซลฟี ใบหน้า และเวทมนตร์ 6 แบบ","Camera, selfie, khuôn mặt và 6 phép thuật"),
        "床にドラゴンや恐竜を置いて魔法を放つ" to listOf("床にドラゴンや恐竜を置いて魔法を放つ","Place a dragon or dinosaur on the floor and cast spells.","在地面放置龙或恐龙并施展魔法。","在地面放置龍或恐龍並施展魔法。","바닥에 용이나 공룡을 놓고 마법을 발사하세요.","Coloca un dragón o dinosaurio y lanza hechizos.","Placez un dragon ou un dinosaure et lancez des sorts.","Platziere einen Drachen oder Dino und zaubere.","Posicione um dragão ou dinossauro e lance magias.","Posiziona un drago o dinosauro e lancia magie.","วางมังกรหรือไดโนเสาร์บนพื้นแล้วปล่อยเวทมนตร์","Đặt rồng hoặc khủng long trên sàn và tung phép."),
        "この端末はAR非対応です。通常カメラで遊べます。" to listOf("この端末はAR非対応です。通常カメラで遊べます。","AR is unavailable on this device. Use Live Magic.","此设备不支持AR，请使用普通相机。","此裝置不支援AR，請使用一般相機。","이 기기는 AR을 지원하지 않습니다. 일반 카메라를 이용하세요.","Este dispositivo no admite AR. Usa la cámara normal.","Cet appareil ne prend pas en charge la RA. Utilisez la caméra.","Dieses Gerät unterstützt kein AR. Nutze die Kamera.","Este dispositivo não suporta AR. Use a câmera normal.","Questo dispositivo non supporta AR. Usa la fotocamera.","อุปกรณ์นี้ไม่รองรับ AR ใช้กล้องปกติได้","Thiết bị không hỗ trợ AR. Hãy dùng camera thường."),
        "写真・動画を保存して楽しもう。" to listOf("写真・動画を保存して楽しもう。","Save your magical photos and videos.","保存魔法照片和视频。","儲存魔法照片和影片。","마법 사진과 동영상을 저장하세요.","Guarda tus fotos y vídeos mágicos.","Enregistrez vos photos et vidéos magiques.","Speichere magische Fotos und Videos.","Salve suas fotos e vídeos mágicos.","Salva foto e video magici.","บันทึกภาพและวิดีโอเวทมนตร์","Lưu ảnh và video phép thuật."),
        "開発版" to listOf("開発版","Development build","开发版","開發版","개발 버전","Versión de desarrollo","Version de développement","Entwicklerversion","Versão de desenvolvimento","Versione di sviluppo","รุ่นพัฒนา","Bản phát triển"),
        "息検知" to listOf("息検知","Breath detection","呼吸检测","呼吸偵測","숨결 감지","Detección de soplo","Détection du souffle","Atemerkennung","Detecção de sopro","Rilevamento del soffio","ตรวจจับลมหายใจ","Phát hiện hơi thổi"),
        "感度" to listOf("感度","Sensitivity","灵敏度","靈敏度","감도","Sensibilidad","Sensibilité","Empfindlichkeit","Sensibilidade","Sensibilità","ความไว","Độ nhạy"),
        "操作設定を初期値へ戻す" to listOf("操作設定を初期値へ戻す","Reset controls","重置操作设置","重設操作設定","조작 설정 초기화","Restablecer controles","Réinitialiser les commandes","Bedienung zurücksetzen","Redefinir controles","Ripristina comandi","รีเซ็ตการควบคุม","Đặt lại điều khiển"),
        "AR：床をタップして配置。人物を狙う場合は顔を選択。調整から大きさ・向きを変更。" to listOf("AR：床をタップして配置。人物を狙う場合は顔を選択。調整から大きさ・向きを変更。","AR: tap the floor to place a creature; tap a face to target it. Adjust size and direction.","AR：点击地面放置角色，点击人脸选择目标，调整大小和方向。","AR：點擊地面放置角色，點擊人臉選擇目標，調整大小和方向。","AR: 바닥을 탭해 배치하고 얼굴을 선택하세요. 크기와 방향을 조절할 수 있습니다.","AR: toca el suelo, selecciona un rostro y ajusta tamaño y dirección.","RA : touchez le sol, sélectionnez un visage et réglez taille et direction.","AR: Boden antippen, Gesicht auswählen, Größe und Richtung anpassen.","AR: toque no chão, selecione um rosto e ajuste tamanho e direção.","AR: tocca il pavimento, scegli un volto e regola dimensioni e direzione.","AR: แตะพื้นเพื่อวางตัวละคร เลือกใบหน้า ปรับขนาดและทิศทาง","AR: chạm sàn để đặt nhân vật, chọn khuôn mặt, chỉnh kích thước và hướng."),
        "撮影：写真または動画ボタン。動画は最大15秒・無音。" to listOf("撮影：写真または動画ボタン。動画は最大15秒・無音。","Capture: use the photo or video button. Videos are silent, up to 15 seconds.","拍摄：使用照片或视频按钮，视频最长15秒，无声。","拍攝：使用照片或影片按鈕，影片最長15秒，無聲。","촬영: 사진 또는 영상 버튼. 영상은 최대 15초, 무음입니다.","Captura: usa foto o vídeo. Vídeos sin audio de hasta 15 s.","Capture : bouton photo ou vidéo. Vidéos muettes de 15 s max.","Aufnahme: Foto- oder Videotaste. Videos bis 15 s ohne Ton.","Captura: use foto ou vídeo. Vídeos sem som de até 15 s.","Ripresa: pulsante foto o video. Video muti fino a 15 s.","ถ่ายภาพหรือวิดีโอด้วยปุ่ม วิดีโอไร้เสียงสูงสุด 15 วินาที","Chụp ảnh hoặc quay video bằng nút. Video tối đa 15 giây, không tiếng."),
        "端末のアプリ設定を開く" to listOf("端末のアプリ設定を開く","Open device app settings","打开设备应用设置","開啟裝置應用程式設定","기기 앱 설정 열기","Abrir ajustes de la app","Ouvrir les réglages système","App-Systemeinstellungen öffnen","Abrir ajustes do app","Apri impostazioni dell’app","เปิดการตั้งค่าแอปของเครื่อง","Mở cài đặt ứng dụng"),
        "カメラ切替" to listOf("カメラ切替","Switch camera","切换相机","切換相機","카메라 전환","Cambiar cámara","Changer de caméra","Kamera wechseln","Trocar câmera","Cambia fotocamera","สลับกล้อง","Đổi camera"),
        "口元自動追跡" to listOf("口元自動追跡","Track mouth","自动追踪嘴部","自動追蹤嘴部","입 추적","Seguir boca","Suivre la bouche","Mund verfolgen","Rastrear boca","Segui bocca","ติดตามปาก","Theo dõi miệng"),
        "相手の顔を自動追跡" to listOf("相手の顔を自動追跡","Track faces","自动追踪人脸","自動追蹤人臉","얼굴 추적","Seguir rostros","Suivre les visages","Gesichter verfolgen","Rastrear rostos","Segui volti","ติดตามใบหน้า","Theo dõi khuôn mặt"),
        "3D合成" to listOf("3D合成","3D overlay","3D合成","3D合成","3D 합성","Capa 3D","Superposition 3D","3D-Einblendung","Sobreposição 3D","Sovrapposizione 3D","ซ้อนภาพ 3D","Ghép 3D"),
        "キャラクター" to listOf("キャラクター","Character","角色","角色","캐릭터","Personaje","Personnage","Figur","Personagem","Personaggio","ตัวละคร","Nhân vật"),
        "🐉 ドラゴン" to listOf("🐉 ドラゴン","🐉 Dragon","🐉 龙","🐉 龍","🐉 용","🐉 Dragón","🐉 Dragon","🐉 Drache","🐉 Dragão","🐉 Drago","🐉 มังกร","🐉 Rồng"),
        "🦖 恐竜" to listOf("🦖 恐竜","🦖 Dinosaur","🦖 恐龙","🦖 恐龍","🦖 공룡","🦖 Dinosaurio","🦖 Dinosaure","🦖 Dino","🦖 Dinossauro","🦖 Dinosauro","🦖 ไดโนเสาร์","🦖 Khủng long"),
        "🌪️ 風" to listOf("🌪️ 風","🌪️ Wind","🌪️ 风","🌪️ 風","🌪️ 바람","🌪️ Viento","🌪️ Vent","🌪️ Wind","🌪️ Vento","🌪️ Vento","🌪️ ลม","🌪️ Gió"),
        "🫧 泡" to listOf("🫧 泡","🫧 Bubbles","🫧 泡泡","🫧 泡泡","🫧 거품","🫧 Burbujas","🫧 Bulles","🫧 Blasen","🫧 Bolhas","🫧 Bolle","🫧 ฟอง","🫧 Bong bóng"),
        "🔥 炎" to listOf("🔥 炎","🔥 Fire","🔥 火焰","🔥 火焰","🔥 불","🔥 Fuego","🔥 Feu","🔥 Feuer","🔥 Fogo","🔥 Fuoco","🔥 ไฟ","🔥 Lửa"),
        "🧊 氷" to listOf("🧊 氷","🧊 Ice","🧊 冰","🧊 冰","🧊 얼음","🧊 Hielo","🧊 Glace","🧊 Eis","🧊 Gelo","🧊 Ghiaccio","🧊 น้ำแข็ง","🧊 Băng"),
        "💧 水" to listOf("💧 水","💧 Water","💧 水","💧 水","💧 물","💧 Agua","💧 Eau","💧 Wasser","💧 Água","💧 Acqua","💧 น้ำ","💧 Nước"),
        "🌸 花" to listOf("🌸 花","🌸 Petals","🌸 花瓣","🌸 花瓣","🌸 꽃잎","🌸 Pétalos","🌸 Pétales","🌸 Blüten","🌸 Pétalas","🌸 Petali","🌸 กลีบดอก","🌸 Cánh hoa"),
        "魔法を放つ（長押し）" to listOf("魔法を放つ（長押し）","Cast (hold)","施法（长按）","施法（長按）","마법 발사 (길게)","Lanzar (mantener)","Lancer (maintenir)","Zaubern (halten)","Lançar (segure)","Lancia (tieni premuto)","ปล่อยเวท (กดค้าง)","Tung phép (giữ)"),
        "画面タッチで手動指定・顔追跡は再ON可能" to listOf("画面タッチで手動指定・顔追跡は再ON可能","Tap to aim manually; tracking can be re-enabled.","点击手动瞄准，可重新开启追踪。","點擊手動瞄準，可重新開啟追蹤。","탭하여 수동 조준, 추적은 다시 켤 수 있습니다.","Toca para apuntar; puedes reactivar el seguimiento.","Touchez pour viser ; le suivi peut être réactivé.","Tippen zum Zielen; Tracking erneut aktivierbar.","Toque para mirar; reative o rastreamento quando quiser.","Tocca per mirare; puoi riattivare il tracciamento.","แตะเพื่อเล็งเอง เปิดติดตามอีกครั้งได้","Chạm để ngắm thủ công; có thể bật lại theo dõi."),
        "写真" to listOf("写真","Photo","照片","照片","사진","Foto","Photo","Foto","Foto","Foto","ภาพถ่าย","Ảnh"),
        "動画" to listOf("動画","Video","视频","影片","영상","Vídeo","Vidéo","Video","Vídeo","Video","วิดีโอ","Video"),
        "録画停止" to listOf("録画停止","Stop","停止录像","停止錄影","녹화 중지","Detener","Arrêter","Stopp","Parar","Stop","หยุดบันทึก","Dừng quay"),
        "調整" to listOf("調整","Adjust","调整","調整","조절","Ajustar","Ajuster","Anpassen","Ajustar","Regola","ปรับ","Điều chỉnh"),
        "人物を狙う" to listOf("人物を狙う","Target a face","瞄准人脸","瞄準人臉","얼굴 조준","Apuntar a rostro","Viser un visage","Gesicht anvisieren","Mirar rosto","Mira al volto","เล็งใบหน้า","Ngắm khuôn mặt"),
        "追跡中" to listOf("追跡中","Tracking","追踪中","追蹤中","추적 중","Siguiendo","Suivi actif","Tracking aktiv","Rastreando","Tracciamento","กำลังติดตาม","Đang theo dõi"),
        "顔をタップして選択" to listOf("顔をタップして選択","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"),
        "自由方向" to listOf("自由方向","Free aim","自由瞄准","自由瞄準","자유 조준","Puntería libre","Visée libre","Freies Zielen","Mira livre","Mira libera","เล็งอิสระ","Ngắm tự do"),
        "サイズ" to listOf("サイズ","Size","大小","大小","크기","Tamaño","Taille","Größe","Tamanho","Dimensioni","ขนาด","Kích thước"),
        "向き" to listOf("向き","Direction","方向","方向","방향","Dirección","Direction","Richtung","Direção","Direzione","ทิศทาง","Hướng"),
        "床をタップして配置" to listOf("床をタップして配置","Tap floor to place","点击地面放置","點擊地面放置","바닥을 탭해 배치","Toca el suelo","Touchez le sol","Boden antippen","Toque no chão","Tocca il pavimento","แตะพื้นเพื่อวาง","Chạm sàn để đặt"),
        "配置を解除" to listOf("配置を解除","Remove creature","移除角色","移除角色","배치 해제","Quitar personaje","Retirer la créature","Figur entfernen","Remover criatura","Rimuovi creatura","นำตัวละครออก","Xóa nhân vật"),
        "最大15秒・無音" to listOf("最大15秒・無音","Up to 15 s · silent","最长15秒・无声","最長15秒・無聲","최대 15초 · 무음","Hasta 15 s · sin audio","15 s max · muet","Max. 15 s · stumm","Até 15 s · sem som","Max 15 s · muto","สูงสุด 15 วิ · ไร้เสียง","Tối đa 15 giây · không tiếng"),
        "床にカメラを向け、ゆっくり動かしてタップ" to listOf("床にカメラを向け、ゆっくり動かしてタップ","Point at the floor, move slowly, then tap.","相机对准地面，缓慢移动后点击。","相機對準地面，緩慢移動後點擊。","바닥을 향해 천천히 움직인 뒤 탭하세요.","Apunta al suelo, mueve despacio y toca.","Visez le sol, bougez lentement puis touchez.","Auf den Boden richten, langsam bewegen und tippen.","Aponte para o chão, mova devagar e toque.","Inquadra il pavimento, muovi lentamente e tocca.","เล็งกล้องที่พื้น เคลื่อนช้า ๆ แล้วแตะ","Hướng camera xuống sàn, di chuyển chậm rồi chạm."),
        "空間を認識中です" to listOf("空間を認識中です","Scanning space…","正在识别空间…","正在辨識空間…","공간 인식 중…","Detectando espacio…","Analyse de l’espace…","Raum wird erfasst…","Detectando espaço…","Rilevamento spazio…","กำลังตรวจจับพื้นที่…","Đang nhận diện không gian…"),
        "顔を認識中です" to listOf("顔を認識中です","Detecting faces…","正在检测人脸…","正在偵測人臉…","얼굴 감지 중…","Detectando rostros…","Détection des visages…","Gesichter werden erkannt…","Detectando rostos…","Rilevamento volti…","กำลังตรวจจับใบหน้า…","Đang phát hiện khuôn mặt…"),
        "人物を選択しました" to listOf("人物を選択しました","Target selected","已选择目标","已選擇目標","대상 선택 완료","Objetivo seleccionado","Cible sélectionnée","Ziel ausgewählt","Alvo selecionado","Bersaglio selezionato","เลือกเป้าหมายแล้ว","Đã chọn mục tiêu"),
        "床を認識できません。ゆっくりカメラを動かしてください" to listOf("床を認識できません。ゆっくりカメラを動かしてください","Floor not found. Move the camera slowly.","未识别地面，请缓慢移动相机。","未辨識地面，請緩慢移動相機。","바닥을 찾지 못했습니다. 카메라를 천천히 움직이세요.","No se detecta el suelo. Mueve la cámara despacio.","Sol non détecté. Déplacez lentement la caméra.","Boden nicht erkannt. Kamera langsam bewegen.","Chão não detectado. Mova a câmera devagar.","Pavimento non rilevato. Muovi lentamente la camera.","ไม่พบพื้น เคลื่อนกล้องช้า ๆ","Không thấy sàn. Di chuyển camera chậm."),
        "配置しました。息を吹くか長押しで魔法を放てます" to listOf("配置しました。息を吹くか長押しで魔法を放てます","Placed! Blow or hold to cast.","放置成功！吹气或长按施法。","放置成功！吹氣或長按施法。","배치 완료! 불거나 길게 눌러 마법을 발사하세요.","¡Colocado! Sopla o mantén pulsado.","Placée ! Soufflez ou maintenez pour lancer.","Platziert! Pusten oder halten.","Posicionado! Sopre ou segure para lançar.","Posizionato! Soffia o tieni premuto.","วางแล้ว เป่าหรือกดค้างเพื่อปล่อยเวท","Đã đặt! Thổi hoặc giữ để tung phép."),
        "ARを開始できません。通常カメラに戻ってください" to listOf("ARを開始できません。通常カメラに戻ってください","AR unavailable. Return and use Live Magic.","无法启动AR，请返回使用普通相机。","無法啟動AR，請返回使用一般相機。","AR을 시작할 수 없습니다. 돌아가서 일반 카메라를 이용하세요.","AR no disponible. Vuelve a la cámara normal.","RA indisponible. Revenez à la caméra.","AR nicht verfügbar. Zur Kamera zurückkehren.","AR indisponível. Volte à câmera normal.","AR non disponibile. Torna alla fotocamera.","เริ่ม AR ไม่ได้ กลับไปใช้กล้องปกติ","Không thể mở AR. Hãy quay lại camera thường."),
        "ARが中断されました" to listOf("ARが中断されました","AR interrupted","AR已中断","AR已中斷","AR 중단됨","AR interrumpida","RA interrompue","AR unterbrochen","AR interrompida","AR interrotta","AR ถูกขัดจังหวะ","AR bị gián đoạn"),
        "床を再認識して配置してください" to listOf("床を再認識して配置してください","Scan the floor and place again.","请重新识别地面并放置。","請重新辨識地面並放置。","바닥을 다시 인식해 배치하세요.","Detecta el suelo y coloca de nuevo.","Analysez le sol et replacez la créature.","Boden erneut erfassen und platzieren.","Detecte o chão e posicione novamente.","Rileva di nuovo il pavimento e posiziona.","สแกนพื้นแล้ววางใหม่","Quét lại sàn và đặt lại."),
        "カメラ準備中" to listOf("カメラ準備中","Preparing camera…","正在准备相机…","正在準備相機…","카메라 준비 중…","Preparando cámara…","Préparation caméra…","Kamera wird vorbereitet…","Preparando câmera…","Preparazione fotocamera…","กำลังเตรียมกล้อง…","Đang chuẩn bị camera…"),
        "マイク準備中" to listOf("マイク準備中","Preparing mic…","正在准备麦克风…","正在準備麥克風…","마이크 준비 중…","Preparando micrófono…","Préparation micro…","Mikrofon wird vorbereitet…","Preparando microfone…","Preparazione microfono…","กำลังเตรียมไมค์…","Đang chuẩn bị mic…"),
        "カメラ切替中" to listOf("カメラ切替中","Switching camera…","正在切换相机…","正在切換相機…","카메라 전환 중…","Cambiando cámara…","Changement de caméra…","Kamerawechsel…","Trocando câmera…","Cambio fotocamera…","กำลังสลับกล้อง…","Đang đổi camera…"),
        "息検知 OFF" to listOf("息検知 OFF","Breath OFF","呼吸检测关闭","呼吸偵測關閉","숨결 감지 꺼짐","Soplo OFF","Souffle OFF","Atem AUS","Sopro OFF","Soffio OFF","ตรวจจับลม ปิด","Hơi thổi TẮT"),
        "息検知 ON" to listOf("息検知 ON","Breath ON","呼吸检测开启","呼吸偵測開啟","숨결 감지 켜짐","Soplo ON","Souffle ON","Atem AN","Sopro ON","Soffio ON","ตรวจจับลม เปิด","Hơi thổi BẬT"),
        "カメラ許可が必要（設定で変更）" to listOf("カメラ許可が必要（設定で変更）","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."),
        "カメラ利用不可" to listOf("カメラ利用不可","Camera unavailable","相机不可用","相機無法使用","카메라 사용 불가","Cámara no disponible","Caméra indisponible","Kamera nicht verfügbar","Câmera indisponível","Fotocamera non disponibile","ใช้กล้องไม่ได้","Camera không khả dụng"),
        "カメラ切替失敗" to listOf("カメラ切替失敗","Camera switch failed","相机切换失败","相機切換失敗","카메라 전환 실패","Error al cambiar cámara","Échec du changement de caméra","Kamerawechsel fehlgeschlagen","Falha ao trocar câmera","Cambio fotocamera fallito","สลับกล้องไม่สำเร็จ","Không thể đổi camera"),
        "マイク許可なし・タッチ操作" to listOf("マイク許可なし・タッチ操作","Mic permission denied · use touch","无麦克风权限・触控操作","無麥克風權限・觸控操作","마이크 권한 없음 · 터치 사용","Sin permiso de micrófono · usa el tacto","Micro non autorisé · utilisez le tactile","Kein Mikrofonzugriff · Touch nutzen","Sem permissão de microfone · use toque","Microfono non autorizzato · usa il tocco","ไม่มีสิทธิ์ไมค์ · ใช้การแตะ","Không có quyền mic · dùng chạm"),
        "マイク利用不可・タッチ操作" to listOf("マイク利用不可・タッチ操作","Mic unavailable · use touch","麦克风不可用・触控操作","麥克風無法使用・觸控操作","마이크 사용 불가 · 터치 사용","Micrófono no disponible · usa el tacto","Micro indisponible · utilisez le tactile","Mikrofon nicht verfügbar · Touch nutzen","Microfone indisponível · use toque","Microfono non disponibile · usa il tocco","ใช้ไมค์ไม่ได้ · ใช้การแตะ","Mic không khả dụng · dùng chạm"),
        "写真を準備中" to listOf("写真を準備中","Preparing photo…","正在准备照片…","正在準備照片…","사진 준비 중…","Preparando foto…","Préparation photo…","Foto wird vorbereitet…","Preparando foto…","Preparazione foto…","กำลังเตรียมภาพ…","Đang chuẩn bị ảnh…"),
        "カメラ映像を取得できません" to listOf("カメラ映像を取得できません","No camera frame available","无法获取相机画面","無法取得相機畫面","카메라 영상 없음","No hay imagen de cámara","Image caméra indisponible","Kein Kamerabild verfügbar","Imagem da câmera indisponível","Immagine fotocamera non disponibile","ไม่พบภาพจากกล้อง","Không có hình ảnh camera"),
        "● 録画中（最大15秒・無音）" to listOf("● 録画中（最大15秒・無音）","● Recording (15 s max, silent)","● 录像中（最长15秒，无声）","● 錄影中（最長15秒，無聲）","● 녹화 중 (최대 15초, 무음)","● Grabando (15 s máx., sin audio)","● Enregistrement (15 s max, muet)","● Aufnahme (max. 15 s, stumm)","● Gravando (15 s máx., sem som)","● Registrazione (max 15 s, muto)","● กำลังบันทึก (สูงสุด 15 วิ ไร้เสียง)","● Đang quay (tối đa 15 giây, không tiếng)"),
        "録画に失敗しました" to listOf("録画に失敗しました","Recording failed","录像失败","錄影失敗","녹화 실패","Error de grabación","Échec de l’enregistrement","Aufnahme fehlgeschlagen","Falha na gravação","Registrazione fallita","บันทึกไม่สำเร็จ","Quay video thất bại"),
        "撮影を中止しました" to listOf("撮影を中止しました","Capture canceled","已取消拍摄","已取消拍攝","촬영 취소됨","Captura cancelada","Capture annulée","Aufnahme abgebrochen","Captura cancelada","Ripresa annullata","ยกเลิกการถ่าย","Đã hủy chụp/quay"),
        "録画できる映像がありません" to listOf("録画できる映像がありません","No video frames captured","没有可录像的画面","沒有可錄影的畫面","녹화된 프레임 없음","No hay fotogramas grabados","Aucune image enregistrée","Keine Videobilder aufgenommen","Nenhum quadro capturado","Nessun fotogramma acquisito","ไม่มีเฟรมวิดีโอ","Không có khung hình video"),
        "動画を保存中" to listOf("動画を保存中","Saving video…","正在保存视频…","正在儲存影片…","영상 저장 중…","Guardando vídeo…","Enregistrement vidéo…","Video wird gespeichert…","Salvando vídeo…","Salvataggio video…","กำลังบันทึกวิดีโอ…","Đang lưu video…"),
        "動画生成に失敗しました" to listOf("動画生成に失敗しました","Video creation failed","视频生成失败","影片產生失敗","영상 생성 실패","Error al crear vídeo","Échec de création vidéo","Videoerstellung fehlgeschlagen","Falha ao criar vídeo","Creazione video fallita","สร้างวิดีโอไม่สำเร็จ","Tạo video thất bại"),
        "写真ライブラリへの追加許可が必要です" to listOf("写真ライブラリへの追加許可が必要です","Allow adding to Photos in settings.","需要允许添加到照片图库。","需要允許加入照片圖庫。","사진 보관함 추가 권한이 필요합니다.","Permite añadir a Fotos en ajustes.","Autorisez l’ajout à Photos.","Hinzufügen zu Fotos erlauben.","Permita adicionar às Fotos.","Consenti aggiunta a Foto.","อนุญาตให้เพิ่มลงในรูปภาพ","Cho phép thêm vào thư viện ảnh."),
        "写真アプリに保存しました" to listOf("写真アプリに保存しました","Saved to Photos","已保存到照片","已儲存至照片","사진 앱에 저장됨","Guardado en Fotos","Enregistré dans Photos","In Fotos gespeichert","Salvo em Fotos","Salvato in Foto","บันทึกลงรูปภาพแล้ว","Đã lưu vào Ảnh"),
        "保存に失敗しました" to listOf("保存に失敗しました","Save failed","保存失败","儲存失敗","저장 실패","Error al guardar","Échec de l’enregistrement","Speichern fehlgeschlagen","Falha ao salvar","Salvataggio fallito","บันทึกไม่สำเร็จ","Lưu thất bại"),
        "写真を保存中" to listOf("写真を保存中","Saving photo…","正在保存照片…","正在儲存照片…","사진 저장 중…","Guardando foto…","Enregistrement photo…","Foto wird gespeichert…","Salvando foto…","Salvataggio foto…","กำลังบันทึกภาพ…","Đang lưu ảnh…"),
        "動画エンコーダー利用不可" to listOf("動画エンコーダー利用不可","Video encoder unavailable","视频编码器不可用","影片編碼器無法使用","영상 인코더 사용 불가","Codificador no disponible","Encodeur vidéo indisponible","Videoencoder nicht verfügbar","Codificador indisponível","Encoder video non disponibile","ตัวเข้ารหัสวิดีโอใช้ไม่ได้","Bộ mã hóa video không khả dụng"),
        "端末に保存しました" to listOf("端末に保存しました","Saved to device","已保存到设备","已儲存至裝置","기기에 저장됨","Guardado en el dispositivo","Enregistré sur l’appareil","Auf Gerät gespeichert","Salvo no dispositivo","Salvato sul dispositivo","บันทึกลงเครื่องแล้ว","Đã lưu vào thiết bị"),
        "保存先を開けません" to listOf("保存先を開けません","Cannot open save location","无法打开保存位置","無法開啟儲存位置","저장 위치를 열 수 없음","No se puede abrir el destino","Destination inaccessible","Speicherort nicht verfügbar","Não foi possível abrir destino","Destinazione non accessibile","เปิดตำแหน่งบันทึกไม่ได้","Không mở được nơi lưu"),
        "保存をキャンセルしました" to listOf("保存をキャンセルしました","Save canceled","已取消保存","已取消儲存","저장 취소됨","Guardado cancelado","Enregistrement annulé","Speichern abgebrochen","Salvamento cancelado","Salvataggio annullato","ยกเลิกการบันทึก","Đã hủy lưu"),
        "選択した場所に保存しました" to listOf("選択した場所に保存しました","Saved to selected location","已保存到所选位置","已儲存至所選位置","선택한 위치에 저장됨","Guardado en el destino elegido","Enregistré à l’emplacement choisi","Am gewählten Ort gespeichert","Salvo no local escolhido","Salvato nella destinazione scelta","บันทึกในตำแหน่งที่เลือกแล้ว","Đã lưu vào vị trí đã chọn"),
        "キャラ" to listOf("キャラ","Character","角色","角色","캐릭터","Personaje","Personnage","Figur","Personagem","Personaggio","ตัวละคร","Nhân vật"),
        "魔法を放つ" to listOf("魔法を放つ","Cast (hold)","施法（长按）","施法（長按）","마법 발사 (길게)","Lanzar (mantener)","Lancer (maintenir)","Zaubern (halten)","Lançar (segure)","Lancia (tieni premuto)","ปล่อยเวท (กดค้าง)","Tung phép (giữ)"),
        "AR空間配置（試作）" to listOf("AR空間配置（試作）","Tap floor to place","点击地面放置","點擊地面放置","바닥을 탭해 배치","Toca el suelo","Touchez le sol","Boden antippen","Toque no chão","Tocca il pavimento","แตะพื้นเพื่อวาง","Chạm sàn để đặt"),
        "顔をタップ" to listOf("顔をタップ","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"),
        "顔の枠を1つタップしてください" to listOf("顔の枠を1つタップしてください","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"),
        "顔の枠をタップして対象を選択" to listOf("顔の枠をタップして対象を選択","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"),
        "人物を追跡中" to listOf("人物を追跡中","Tracking","追踪中","追蹤中","추적 중","Siguiendo","Suivi actif","Tracking aktiv","Rastreando","Tracciamento","กำลังติดตาม","Đang theo dõi"),
        "人物を狙う（顔をタップ）" to listOf("人物を狙う（顔をタップ）","Target a face","瞄准人脸","瞄準人臉","얼굴 조준","Apuntar a rostro","Viser un visage","Gesicht anvisieren","Mirar rosto","Mira al volto","เล็งใบหน้า","Ngắm khuôn mặt"),
        "カメラを準備中" to listOf("カメラを準備中","Preparing camera…","正在准备相机…","正在準備相機…","카메라 준비 중…","Preparando cámara…","Préparation caméra…","Kamera wird vorbereitet…","Preparando câmera…","Preparazione fotocamera…","กำลังเตรียมกล้อง…","Đang chuẩn bị camera…"),
        "息検知 準備中" to listOf("息検知 準備中","Preparing mic…","正在准备麦克风…","正在準備麥克風…","마이크 준비 중…","Preparando micrófono…","Préparation micro…","Mikrofon wird vorbereitet…","Preparando microfone…","Preparazione microfono…","กำลังเตรียมไมค์…","Đang chuẩn bị mic…"),
        "カメラ許可なし（設定で変更）" to listOf("カメラ許可なし（設定で変更）","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."),
        "カメラ許可が必要です。設定から変更できます。" to listOf("カメラ許可が必要です。設定から変更できます。","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."),
        "カメラ許可が必要です。通常カメラへ戻ってください" to listOf("カメラ許可が必要です。通常カメラへ戻ってください","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."),
        "息検知停止・タッチ操作" to listOf("息検知停止・タッチ操作","Mic unavailable · use touch","麦克风不可用・触控操作","麥克風無法使用・觸控操作","마이크 사용 불가 · 터치 사용","Micrófono no disponible · usa el tacto","Micro indisponible · utilisez le tactile","Mikrofon nicht verfügbar · Touch nutzen","Microfone indisponível · use toque","Microfono non disponibile · usa il tocco","ใช้ไมค์ไม่ได้ · ใช้การแตะ","Mic không khả dụng · dùng chạm"),
        "写真保存に失敗しました" to listOf("写真保存に失敗しました","Save failed","保存失败","儲存失敗","저장 실패","Error al guardar","Échec de l’enregistrement","Speichern fehlgeschlagen","Falha ao salvar","Salvataggio fallito","บันทึกไม่สำเร็จ","Lưu thất bại"),
        "AR非対応端末です。通常カメラへ戻ってください" to listOf("AR非対応端末です。通常カメラへ戻ってください","AR is unavailable on this device. Use Live Magic.","此设备不支持AR，请使用普通相机。","此裝置不支援AR，請使用一般相機。","이 기기는 AR을 지원하지 않습니다. 일반 카메라를 이용하세요.","Este dispositivo no admite AR. Usa la cámara normal.","Cet appareil ne prend pas en charge la RA. Utilisez la caméra.","Dieses Gerät unterstützt kein AR. Nutze die Kamera.","Este dispositivo não suporta AR. Use a câmera normal.","Questo dispositivo non supporta AR. Usa la fotocamera.","อุปกรณ์นี้ไม่รองรับ AR ใช้กล้องปกติได้","Thiết bị không hỗ trợ AR. Hãy dùng camera thường."),
        "AR非対応またはカメラ許可がありません。\n戻るボタンで前の画面へ戻ってください。" to listOf("AR非対応またはカメラ許可がありません。\n戻るボタンで前の画面へ戻ってください。","AR unavailable. Return and use Live Magic.","无法启动AR，请返回使用普通相机。","無法啟動AR，請返回使用一般相機。","AR을 시작할 수 없습니다. 돌아가서 일반 카메라를 이용하세요.","AR no disponible. Vuelve a la cámara normal.","RA indisponible. Revenez à la caméra.","AR nicht verfügbar. Zur Kamera zurückkehren.","AR indisponível. Volte à câmera normal.","AR non disponibile. Torna alla fotocamera.","เริ่ม AR ไม่ได้ กลับไปใช้กล้องปกติ","Không thể mở AR. Hãy quay lại camera thường."),
        "AR描画を開始できません。通常カメラへ戻ってください" to listOf("AR描画を開始できません。通常カメラへ戻ってください","AR unavailable. Return and use Live Magic.","无法启动AR，请返回使用普通相机。","無法啟動AR，請返回使用一般相機。","AR을 시작할 수 없습니다. 돌아가서 일반 카메라를 이용하세요.","AR no disponible. Vuelve a la cámara normal.","RA indisponible. Revenez à la caméra.","AR nicht verfügbar. Zur Kamera zurückkehren.","AR indisponível. Volte à câmera normal.","AR non disponibile. Torna alla fotocamera.","เริ่ม AR ไม่ได้ กลับไปใช้กล้องปกติ","Không thể mở AR. Hãy quay lại camera thường."),
        "ARトラッキングエラー。通常カメラに戻ってください" to listOf("ARトラッキングエラー。通常カメラに戻ってください","AR interrupted","AR已中断","AR已中斷","AR 중단됨","AR interrumpida","RA interrompue","AR unterbrochen","AR interrompida","AR interrotta","AR ถูกขัดจังหวะ","AR bị gián đoạn"),
        "⚙ 設定" to listOf("⚙ 設定","⚙ Settings","⚙ 设置","⚙ 設定","⚙ 설정","⚙ Ajustes","⚙ Réglages","⚙ Einstellungen","⚙ Configurações","⚙ Impostazioni","⚙ การตั้งค่า","⚙ Cài đặt"),
        "📷 写真" to listOf("📷 写真","📷 Photo","📷 照片","📷 照片","📷 사진","📷 Foto","📷 Photo","📷 Foto","📷 Foto","📷 Foto","📷 ภาพถ่าย","📷 Ảnh"),
        "● 動画" to listOf("● 動画","● Video","● 视频","● 影片","● 영상","● Vídeo","● Vidéo","● Video","● Vídeo","● Video","● วิดีโอ","● Video"),
        "■ 録画停止" to listOf("■ 録画停止","■ Stop","■ 停止录像","■ 停止錄影","■ 녹화 중지","■ Detener","■ Arrêter","■ Stopp","■ Parar","■ Stop","■ หยุดบันทึก","■ Dừng quay"),
        "📷 LIVE MAGIC\n通常カメラ・自撮り・魔法" to listOf("📷 LIVE MAGIC\n通常カメラ・自撮り・魔法","📷 LIVE MAGIC\nLive camera • selfies, faces and six spells","📷 LIVE MAGIC\n普通相机・自拍・人脸・六种魔法","📷 LIVE MAGIC\n一般相機・自拍・人臉・六種魔法","📷 LIVE MAGIC\n일반 카메라 · 셀카 · 얼굴 · 마법 6종","📷 LIVE MAGIC\nCámara, selfis, rostros y seis hechizos","📷 LIVE MAGIC\nCaméra, selfies, visages et six sorts","📷 LIVE MAGIC\nKamera, Selfies, Gesichter und sechs Zauber","📷 LIVE MAGIC\nCâmera, selfies, rostos e seis magias","📷 LIVE MAGIC\nFotocamera, selfie, volti e sei magie","📷 LIVE MAGIC\nกล้อง เซลฟี ใบหน้า และเวทมนตร์ 6 แบบ","📷 LIVE MAGIC\nCamera, selfie, khuôn mặt và 6 phép thuật"),
        "🐉 AR MAGIC\n現実空間にドラゴン・恐竜を配置" to listOf("🐉 AR MAGIC\n現実空間にドラゴン・恐竜を配置","🐉 AR MAGIC\nPlace a dragon or dinosaur on the floor and cast spells.","🐉 AR MAGIC\n在地面放置龙或恐龙并施展魔法。","🐉 AR MAGIC\n在地面放置龍或恐龍並施展魔法。","🐉 AR MAGIC\n바닥에 용이나 공룡을 놓고 마법을 발사하세요.","🐉 AR MAGIC\nColoca un dragón o dinosaurio y lanza hechizos.","🐉 AR MAGIC\nPlacez un dragon ou un dinosaure et lancez des sorts.","🐉 AR MAGIC\nPlatziere einen Drachen oder Dino und zaubere.","🐉 AR MAGIC\nPosicione um dragão ou dinossauro e lance magias.","🐉 AR MAGIC\nPosiziona un drago o dinosauro e lancia magie.","🐉 AR MAGIC\nวางมังกรหรือไดโนเสาร์บนพื้นแล้วปล่อยเวทมนตร์","🐉 AR MAGIC\nĐặt rồng hoặc khủng long trên sàn và tung phép."),
        "効果音" to listOf("効果音","Sound effects","音效","音效","효과음","Efectos de sonido","Effets sonores","Soundeffekte","Efeitos sonoros","Effetti sonori","เอฟเฟกต์เสียง","Hiệu ứng âm thanh"),
        "音量" to listOf("音量","Volume","音量","音量","음량","Volumen","Volume","Lautstärke","Volume","Volume","ระดับเสียง","Âm lượng"),
        "無料版" to listOf("無料版","Free","免费版","免費版","무료 버전","Gratis","Gratuit","Kostenlos","Grátis","Gratis","ฟรี","Miễn phí"),
        "開発用PROプレビュー" to listOf("開発用PROプレビュー","Developer PRO preview","开发用PRO预览","開發用PRO預覽","개발용 PRO 미리보기","Vista PRO de desarrollo","Aperçu PRO de développement","PRO-Entwicklungsvorschau","Prévia PRO de desenvolvimento","Anteprima PRO di sviluppo","ตัวอย่าง PRO สำหรับพัฒนา","Xem thử PRO cho phát triển"),
        "開発用切替です。購入・請求は発生しません。" to listOf("開発用切替です。購入・請求は発生しません。","Development preview only. No purchase or charge.","仅供开发预览，不会购买或收费。","僅供開發預覽，不會購買或收費。","개발용 전환입니다. 구매나 결제가 발생하지 않습니다.","Solo para desarrollo. Sin compras ni cargos.","Aperçu de développement. Aucun achat ni débit.","Nur Entwicklungsvorschau. Kein Kauf und keine Kosten.","Apenas prévia de desenvolvimento. Sem compra ou cobrança.","Solo anteprima di sviluppo. Nessun acquisto o addebito.","ตัวอย่างสำหรับพัฒนาเท่านั้น ไม่มีการซื้อหรือเรียกเก็บเงิน","Chỉ dùng để thử nghiệm. Không mua hàng hay tính phí."),
        "操作パネルを隠す" to listOf("操作パネルを隠す","Hide controls","隐藏操作面板","隱藏操作面板","조작 패널 숨기기","Ocultar controles","Masquer les commandes","Bedienfeld ausblenden","Ocultar controles","Nascondi comandi","ซ่อนแผงควบคุม","Ẩn bảng điều khiển"),
        "操作パネルを表示" to listOf("操作パネルを表示","Show controls","显示操作面板","顯示操作面板","조작 패널 표시","Mostrar controles","Afficher les commandes","Bedienfeld anzeigen","Mostrar controles","Mostra comandi","แสดงแผงควบคุม","Hiện bảng điều khiển"),
        "炎の大きさ" to listOf("炎の大きさ","Flame size","火焰大小","火焰大小","불꽃 크기","Tamaño de llama","Taille de la flamme","Flammengröße","Tamanho da chama","Dimensione fiamma","ขนาดเปลวไฟ","Cỡ lửa"),
        "小" to listOf("小","Small","小","小","작게","Pequeña","Petite","Klein","Pequena","Piccola","เล็ก","Nhỏ"),
        "標準" to listOf("標準","Standard","标准","標準","표준","Estándar","Standard","Standard","Padrão","Standard","มาตรฐาน","Tiêu chuẩn"),
        "大" to listOf("大","Large","大","大","크게","Grande","Grande","Groß","Grande","Grande","ใหญ่","Lớn"),
        "MY MAGIC CREATURE（持ち込み3D）" to listOf("MY MAGIC CREATURE（持ち込み3D）","MY MAGIC CREATURE (import 3D)","MY MAGIC CREATURE（导入3D）","MY MAGIC CREATURE（匯入3D）","MY MAGIC CREATURE (3D 가져오기)","MY MAGIC CREATURE (importar 3D)","MY MAGIC CREATURE (importer 3D)","MY MAGIC CREATURE (3D importieren)","MY MAGIC CREATURE (importar 3D)","MY MAGIC CREATURE (importa 3D)","MY MAGIC CREATURE (นำเข้า 3D)","MY MAGIC CREATURE (nhập 3D)"),
        "端末内のGLB・PNG・JPEGを読み込みます。外部に送信しません。" to listOf("端末内のGLB・PNG・JPEGを読み込みます。外部に送信しません。","Load a GLB, PNG or JPEG from this device. Nothing is sent anywhere.","从本机读取GLB、PNG或JPEG，不会发送到外部。","從本機讀取GLB、PNG或JPEG，不會傳送到外部。","기기 안의 GLB·PNG·JPEG를 불러옵니다. 외부로 전송하지 않습니다.","Carga un GLB, PNG o JPEG del dispositivo. No se envía nada.","Chargez un GLB, PNG ou JPEG de l’appareil. Rien n’est envoyé.","Lade GLB, PNG oder JPEG vom Gerät. Nichts wird gesendet.","Carregue um GLB, PNG ou JPEG do aparelho. Nada é enviado.","Carica un GLB, PNG o JPEG dal dispositivo. Niente viene inviato.","โหลด GLB, PNG หรือ JPEG จากเครื่อง ไม่มีการส่งออกภายนอก","Tải GLB, PNG hoặc JPEG từ máy. Không gửi đi đâu cả."),
        "ファイルを選ぶ（GLB / PNG / JPEG）" to listOf("ファイルを選ぶ（GLB / PNG / JPEG）","Choose a file (GLB / PNG / JPEG)","选择文件（GLB / PNG / JPEG）","選擇檔案（GLB / PNG / JPEG）","파일 선택 (GLB / PNG / JPEG)","Elegir archivo (GLB / PNG / JPEG)","Choisir un fichier (GLB / PNG / JPEG)","Datei wählen (GLB / PNG / JPEG)","Escolher arquivo (GLB / PNG / JPEG)","Scegli un file (GLB / PNG / JPEG)","เลือกไฟล์ (GLB / PNG / JPEG)","Chọn tệp (GLB / PNG / JPEG)"),
        "画像の口の位置をタップしてください" to listOf("画像の口の位置をタップしてください","Tap the mouth on your image.","请点击图片中嘴巴的位置。","請點擊圖片中嘴巴的位置。","이미지에서 입 위치를 탭하세요.","Toca la boca en tu imagen.","Touchez la bouche sur votre image.","Tippe den Mund auf deinem Bild an.","Toque na boca da sua imagem.","Tocca la bocca nella tua immagine.","แตะตำแหน่งปากบนภาพ","Chạm vào miệng trên ảnh của bạn."),
        "大きさ" to listOf("大きさ","Size","大小","大小","크기","Tamaño","Taille","Größe","Tamanho","Dimensioni","ขนาด","Kích thước"),
        "このキャラクターを取り除く" to listOf("このキャラクターを取り除く","Remove this character","移除这个角色","移除這個角色","이 캐릭터 제거","Quitar este personaje","Retirer ce personnage","Diese Figur entfernen","Remover este personagem","Rimuovi questo personaggio","นำตัวละครนี้ออก","Xóa nhân vật này"),
        "表面をタップするか X / Y / Z で口の位置を調整" to listOf("表面をタップするか X / Y / Z で口の位置を調整","Tap the surface, or adjust X / Y / Z, to set the mouth.","点击模型表面，或用X / Y / Z调整嘴巴位置。","點擊模型表面，或用X / Y / Z調整嘴巴位置。","표면을 탭하거나 X / Y / Z로 입 위치를 조정하세요.","Toca la superficie o ajusta X / Y / Z para fijar la boca.","Touchez la surface ou réglez X / Y / Z pour placer la bouche.","Oberfläche antippen oder X / Y / Z für den Mund einstellen.","Toque na superfície ou ajuste X / Y / Z para a boca.","Tocca la superficie o regola X / Y / Z per la bocca.","แตะพื้นผิว หรือปรับ X / Y / Z เพื่อกำหนดตำแหน่งปาก","Chạm bề mặt hoặc chỉnh X / Y / Z để đặt miệng."),
        "端末に保存" to listOf("端末に保存","Save on device","保存到本机","儲存到本機","기기에 저장","Guardar en el dispositivo","Enregistrer sur l’appareil","Auf Gerät speichern","Salvar no aparelho","Salva sul dispositivo","บันทึกในเครื่อง","Lưu vào máy"),
        "呼び出す" to listOf("呼び出す","Load saved","调用已保存","載入已儲存","불러오기","Cargar","Charger","Laden","Carregar","Carica","เรียกใช้","Tải lại"),
        "保存を削除" to listOf("保存を削除","Delete saved","删除保存","刪除儲存","저장 삭제","Borrar guardado","Supprimer la sauvegarde","Gespeichertes löschen","Apagar salvo","Elimina salvato","ลบที่บันทึก","Xóa bản lưu"),
        "3Dを読み込みました。口の位置を表面タップで指定できます" to listOf("3Dを読み込みました。口の位置を表面タップで指定できます","3D loaded. Tap its surface to place the mouth.","已载入3D。点击表面即可指定嘴巴位置。","已載入3D。點擊表面即可指定嘴巴位置。","3D를 불러왔습니다. 표면을 탭해 입 위치를 지정하세요.","3D cargado. Toca la superficie para colocar la boca.","3D chargé. Touchez sa surface pour placer la bouche.","3D geladen. Oberfläche antippen, um den Mund zu setzen.","3D carregado. Toque na superfície para definir a boca.","3D caricato. Tocca la superficie per la bocca.","โหลด 3D แล้ว แตะพื้นผิวเพื่อกำหนดตำแหน่งปาก","Đã tải 3D. Chạm bề mặt để đặt miệng."),
        "画像を読み込みました。口の位置をタップしてください" to listOf("画像を読み込みました。口の位置をタップしてください","Image loaded. Tap the mouth.","已载入图片。请点击嘴巴位置。","已載入圖片。請點擊嘴巴位置。","이미지를 불러왔습니다. 입 위치를 탭하세요.","Imagen cargada. Toca la boca.","Image chargée. Touchez la bouche.","Bild geladen. Mund antippen.","Imagem carregada. Toque na boca.","Immagine caricata. Tocca la bocca.","โหลดภาพแล้ว แตะตำแหน่งปาก","Đã tải ảnh. Chạm vào miệng."),
        "取り除きました" to listOf("取り除きました","Removed","已移除","已移除","제거했습니다","Eliminado","Retiré","Entfernt","Removido","Rimosso","นำออกแล้ว","Đã xóa"),
        "保存しました" to listOf("保存しました","Saved","已保存","已儲存","저장했습니다","Guardado","Enregistré","Gespeichert","Salvo","Salvato","บันทึกแล้ว","Đã lưu"),
        "保存されたキャラクターはありません" to listOf("保存されたキャラクターはありません","No saved character","没有已保存的角色","沒有已儲存的角色","저장된 캐릭터가 없습니다","No hay personaje guardado","Aucun personnage enregistré","Keine gespeicherte Figur","Nenhum personagem salvo","Nessun personaggio salvato","ไม่มีตัวละครที่บันทึกไว้","Không có nhân vật đã lưu"),
        "削除に失敗しました" to listOf("削除に失敗しました","Delete failed","删除失败","刪除失敗","삭제 실패","Error al borrar","Échec de la suppression","Löschen fehlgeschlagen","Falha ao apagar","Eliminazione fallita","ลบไม่สำเร็จ","Xóa thất bại"),
        "3Dを表示できませんでした" to listOf("3Dを表示できませんでした","Could not show the 3D model","无法显示3D模型","無法顯示3D模型","3D를 표시할 수 없습니다","No se pudo mostrar el 3D","Impossible d’afficher la 3D","3D konnte nicht angezeigt werden","Não foi possível mostrar o 3D","Impossibile mostrare il 3D","แสดง 3D ไม่ได้","Không hiển thị được 3D"),
        "読み込み中…" to listOf("読み込み中…","Loading…","正在读取…","正在讀取…","불러오는 중…","Cargando…","Chargement…","Wird geladen…","Carregando…","Caricamento…","กำลังโหลด…","Đang tải…"),
        "ファイルが空です" to listOf("ファイルが空です","The file is empty.","文件是空的。","檔案是空的。","파일이 비어 있습니다.","El archivo está vacío.","Le fichier est vide.","Die Datei ist leer.","O arquivo está vazio.","Il file è vuoto.","ไฟล์ว่างเปล่า","Tệp trống."),
        "30MBを超えています。30MB以下のGLBを選んでください" to listOf("30MBを超えています。30MB以下のGLBを選んでください","Over 30 MB. Choose a GLB of 30 MB or less.","超过30MB。请选择30MB以下的GLB。","超過30MB。請選擇30MB以下的GLB。","30MB를 넘었습니다. 30MB 이하의 GLB를 선택하세요.","Supera 30 MB. Elige un GLB de 30 MB o menos.","Plus de 30 Mo. Choisissez un GLB de 30 Mo maximum.","Über 30 MB. Wähle ein GLB bis 30 MB.","Acima de 30 MB. Escolha um GLB de até 30 MB.","Oltre 30 MB. Scegli un GLB fino a 30 MB.","เกิน 30MB เลือก GLB ที่ไม่เกิน 30MB","Quá 30MB. Chọn GLB từ 30MB trở xuống."),
        "GLBファイルではありません。拡張子.glbのファイルを選んでください" to listOf("GLBファイルではありません。拡張子.glbのファイルを選んでください","Not a GLB file. Choose a file ending in .glb.","不是GLB文件。请选择扩展名为.glb的文件。","不是GLB檔案。請選擇副檔名為.glb的檔案。","GLB 파일이 아닙니다. 확장자가 .glb인 파일을 선택하세요.","No es un archivo GLB. Elige un archivo con extensión .glb.","Ce n’est pas un fichier GLB. Choisissez un fichier .glb.","Keine GLB-Datei. Wähle eine Datei mit der Endung .glb.","Não é um arquivo GLB. Escolha um arquivo com extensão .glb.","Non è un file GLB. Scegli un file con estensione .glb.","ไม่ใช่ไฟล์ GLB เลือกไฟล์นามสกุล .glb","Không phải tệp GLB. Chọn tệp có đuôi .glb."),
        "ファイルが壊れています。書き出し直してください" to listOf("ファイルが壊れています。書き出し直してください","The file is damaged. Please export it again.","文件已损坏。请重新导出。","檔案已損壞。請重新匯出。","파일이 손상되었습니다. 다시 내보내세요.","El archivo está dañado. Vuelve a exportarlo.","Le fichier est endommagé. Exportez-le à nouveau.","Die Datei ist beschädigt. Bitte neu exportieren.","O arquivo está danificado. Exporte novamente.","Il file è danneggiato. Esportalo di nuovo.","ไฟล์เสียหาย กรุณาส่งออกใหม่","Tệp bị hỏng. Hãy xuất lại."),
        "GLBの中身を読み取れません。壊れているか、別の形式です" to listOf("GLBの中身を読み取れません。壊れているか、別の形式です","The GLB content cannot be read. It is damaged or another format.","无法读取GLB内容。文件已损坏或格式不同。","無法讀取GLB內容。檔案已損壞或格式不同。","GLB 내용을 읽을 수 없습니다. 손상되었거나 다른 형식입니다.","No se puede leer el contenido del GLB. Está dañado o es otro formato.","Le contenu du GLB est illisible. Fichier endommagé ou autre format.","Der GLB-Inhalt ist nicht lesbar. Beschädigt oder ein anderes Format.","Não é possível ler o conteúdo do GLB. Está danificado ou é outro formato.","Il contenuto del GLB non è leggibile. Danneggiato o di altro formato.","อ่านเนื้อหา GLB ไม่ได้ ไฟล์เสียหายหรือเป็นรูปแบบอื่น","Không đọc được nội dung GLB. Tệp hỏng hoặc khác định dạng."),
        "glTF 2.0のGLBだけに対応しています" to listOf("glTF 2.0のGLBだけに対応しています","Only glTF 2.0 GLB files are supported.","仅支持glTF 2.0的GLB。","僅支援glTF 2.0的GLB。","glTF 2.0 GLB만 지원합니다.","Solo se admiten GLB de glTF 2.0.","Seuls les GLB glTF 2.0 sont pris en charge.","Nur GLB nach glTF 2.0 werden unterstützt.","Só GLB de glTF 2.0 é suportado.","Sono supportati solo GLB glTF 2.0.","รองรับเฉพาะ GLB ของ glTF 2.0","Chỉ hỗ trợ GLB glTF 2.0."),
        "圧縮（Dracoなど）されたGLBは未対応です。非圧縮で書き出してください" to listOf("圧縮（Dracoなど）されたGLBは未対応です。非圧縮で書き出してください","Compressed GLB (Draco etc.) is not supported. Export uncompressed.","不支持压缩的GLB（如Draco）。请以非压缩格式导出。","不支援壓縮的GLB（如Draco）。請以非壓縮格式匯出。","압축(Draco 등)된 GLB는 지원하지 않습니다. 비압축으로 내보내세요.","No se admite GLB comprimido (Draco, etc.). Exporta sin compresión.","Les GLB compressés (Draco, etc.) ne sont pas pris en charge. Exportez sans compression.","Komprimiertes GLB (Draco usw.) wird nicht unterstützt. Unkomprimiert exportieren.","GLB comprimido (Draco etc.) não é suportado. Exporte sem compressão.","I GLB compressi (Draco ecc.) non sono supportati. Esporta senza compressione.","ไม่รองรับ GLB ที่บีบอัด (Draco ฯลฯ) ส่งออกแบบไม่บีบอัด","Không hỗ trợ GLB nén (Draco…). Hãy xuất không nén."),
        "外部ファイルを参照するGLBは未対応です。テクスチャを埋め込んで書き出してください" to listOf("外部ファイルを参照するGLBは未対応です。テクスチャを埋め込んで書き出してください","GLB that references external files is not supported. Embed the texture.","不支持引用外部文件的GLB。请将贴图嵌入后导出。","不支援引用外部檔案的GLB。請將貼圖嵌入後匯出。","외부 파일을 참조하는 GLB는 지원하지 않습니다. 텍스처를 포함해 내보내세요.","No se admite GLB que referencia archivos externos. Incorpora la textura.","Les GLB référençant des fichiers externes ne sont pas pris en charge. Intégrez la texture.","GLB mit externen Dateien wird nicht unterstützt. Textur einbetten.","GLB que referencia arquivos externos não é suportado. Incorpore a textura.","I GLB che referenziano file esterni non sono supportati. Incorpora la texture.","ไม่รองรับ GLB ที่อ้างอิงไฟล์ภายนอก ฝังเท็กซ์เจอร์แล้วส่งออก","Không hỗ trợ GLB tham chiếu tệp ngoài. Hãy nhúng ảnh vào tệp."),
        "テクスチャが大きすぎます。2048px以下のPNGにしてください" to listOf("テクスチャが大きすぎます。2048px以下のPNGにしてください","The texture is too large. Use a PNG of 2048 px or less.","贴图过大。请使用2048px以下的PNG。","貼圖過大。請使用2048px以下的PNG。","텍스처가 너무 큽니다. 2048px 이하의 PNG로 하세요.","La textura es demasiado grande. Usa un PNG de 2048 px o menos.","La texture est trop grande. Utilisez un PNG de 2048 px maximum.","Die Textur ist zu groß. PNG mit höchstens 2048 px verwenden.","A textura é grande demais. Use um PNG de até 2048 px.","La texture è troppo grande. Usa un PNG fino a 2048 px.","เท็กซ์เจอร์ใหญ่เกินไป ใช้ PNG ไม่เกิน 2048px","Ảnh quá lớn. Dùng PNG từ 2048px trở xuống."),
        "画像を読み込めません。PNGかJPEGを選んでください" to listOf("画像を読み込めません。PNGかJPEGを選んでください","The image cannot be read. Choose a PNG or JPEG.","无法读取图片。请选择PNG或JPEG。","無法讀取圖片。請選擇PNG或JPEG。","이미지를 읽을 수 없습니다. PNG나 JPEG를 선택하세요.","No se puede leer la imagen. Elige PNG o JPEG.","L’image est illisible. Choisissez un PNG ou JPEG.","Das Bild ist nicht lesbar. PNG oder JPEG wählen.","Não é possível ler a imagem. Escolha PNG ou JPEG.","Impossibile leggere l’immagine. Scegli PNG o JPEG.","อ่านภาพไม่ได้ เลือก PNG หรือ JPEG","Không đọc được ảnh. Chọn PNG hoặc JPEG."),
        "保存を削除しました" to listOf("保存を削除しました","Saved character deleted","已删除保存","已刪除儲存","저장을 삭제했습니다","Guardado borrado","Sauvegarde supprimée","Gespeichertes gelöscht","Salvo apagado","Salvato eliminato","ลบที่บันทึกแล้ว","Đã xóa bản lưu"),
        "3Dデータの構成が対応していません。書き出し直してください" to listOf("3Dデータの構成が対応していません。書き出し直してください","This 3D file's structure is not supported. Please export it again.","不支持该3D数据的结构。请重新导出。","不支援此3D資料的結構。請重新匯出。","이 3D 데이터의 구성은 지원하지 않습니다. 다시 내보내세요.","La estructura de este archivo 3D no es compatible. Vuelve a exportarlo.","La structure de ce fichier 3D n'est pas prise en charge. Exportez-le à nouveau.","Die Struktur dieser 3D-Datei wird nicht unterstützt. Bitte erneut exportieren.","A estrutura deste arquivo 3D não é suportada. Exporte novamente.","La struttura di questo file 3D non è supportata. Esportalo di nuovo.","ไม่รองรับโครงสร้างของไฟล์ 3D นี้ กรุณาส่งออกใหม่","Cấu trúc của tệp 3D này không được hỗ trợ. Hãy xuất lại."),
        "テクスチャはPNGに対応しています。JPEGなどはPNGに変換してください" to listOf("テクスチャはPNGに対応しています。JPEGなどはPNGに変換してください","Textures must be PNG. Convert JPEG and other formats to PNG.","贴图仅支持PNG。请将JPEG等转换为PNG。","貼圖僅支援PNG。請將JPEG等轉換為PNG。","텍스처는 PNG만 지원합니다. JPEG 등은 PNG로 변환하세요.","Las texturas deben ser PNG. Convierte JPEG y otros formatos a PNG.","Les textures doivent être en PNG. Convertissez les JPEG et autres formats en PNG.","Texturen müssen PNG sein. JPEG und andere Formate in PNG umwandeln.","As texturas devem ser PNG. Converta JPEG e outros formatos em PNG.","Le texture devono essere PNG. Converti JPEG e altri formati in PNG.","เท็กซ์เจอร์ต้องเป็น PNG กรุณาแปลง JPEG และรูปแบบอื่นเป็น PNG","Họa tiết phải là PNG. Hãy chuyển JPEG và định dạng khác sang PNG."),
        "データが大きすぎます。頂点30万・三角形40万・ボーン128本以下にしてください" to listOf("データが大きすぎます。頂点30万・三角形40万・ボーン128本以下にしてください","The model is too large. Keep it to 300,000 vertices, 400,000 triangles and 128 bones or fewer.","数据过大。请控制在30万顶点、40万三角形、128根骨骼以内。","資料過大。請控制在30萬頂點、40萬三角形、128根骨骼以內。","데이터가 너무 큽니다. 정점 30만·삼각형 40만·본 128개 이하로 해주세요.","El modelo es demasiado grande. Usa 300.000 vértices, 400.000 triángulos y 128 huesos como máximo.","Le modèle est trop lourd. Limitez à 300 000 sommets, 400 000 triangles et 128 os.","Das Modell ist zu groß. Höchstens 300.000 Vertices, 400.000 Dreiecke und 128 Knochen.","O modelo é grande demais. Use até 300.000 vértices, 400.000 triângulos e 128 ossos.","Il modello è troppo grande. Usa al massimo 300.000 vertici, 400.000 triangoli e 128 ossa.","โมเดลใหญ่เกินไป ใช้ไม่เกิน 300,000 จุดยอด 400,000 สามเหลี่ยม และ 128 กระดูก","Mô hình quá lớn. Giới hạn 300.000 đỉnh, 400.000 tam giác và 128 xương."),
        "対応：GLB（30MBまで）。静的・骨格付き・アニメーション付き・複数パーツに対応。アニメーションは先頭フレームのポーズで表示します。テクスチャは埋め込みPNG（各2048pxまで）。" to listOf("対応：GLB（30MBまで）。静的・骨格付き・アニメーション付き・複数パーツに対応。アニメーションは先頭フレームのポーズで表示します。テクスチャは埋め込みPNG（各2048pxまで）。","Supported: GLB up to 30 MB — static, rigged, animated and multi-part models. Animations are shown at their first frame. Textures must be embedded PNGs up to 2048 px each.","支持：GLB（最大30MB）。支持静态、骨骼、动画及多部件模型。动画以第一帧姿势显示。贴图须为内嵌PNG（每张最大2048px）。","支援：GLB（最大30MB）。支援靜態、骨骼、動畫及多部件模型。動畫以第一幀姿勢顯示。貼圖須為內嵌PNG（每張最大2048px）。","지원: GLB(최대 30MB). 정적·리그·애니메이션·다중 파트 모델을 지원합니다. 애니메이션은 첫 프레임 포즈로 표시합니다. 텍스처는 내장 PNG(각 2048px까지)만 가능합니다.","Compatible: GLB de hasta 30 MB (estático, con esqueleto, animado y de varias piezas). Las animaciones se muestran en su primer fotograma. Texturas PNG incrustadas de hasta 2048 px.","Pris en charge : GLB jusqu'à 30 Mo (statique, avec squelette, animé et multi-parties). Les animations s'affichent sur leur première image. Textures PNG intégrées jusqu'à 2048 px.","Unterstützt: GLB bis 30 MB (statisch, mit Skelett, animiert und mehrteilig). Animationen werden im ersten Frame gezeigt. Eingebettete PNG-Texturen bis 2048 px.","Compatível: GLB até 30 MB (estático, com esqueleto, animado e com várias partes). Animações aparecem no primeiro quadro. Texturas PNG embutidas de até 2048 px.","Supporta: GLB fino a 30 MB (statico, con scheletro, animato e multi-parte). Le animazioni sono mostrate al primo fotogramma. Texture PNG incorporate fino a 2048 px.","รองรับ: GLB ไม่เกิน 30MB (คงที่ มีโครงกระดูก มีแอนิเมชัน และหลายชิ้นส่วน) แอนิเมชันแสดงที่เฟรมแรก เท็กซ์เจอร์เป็น PNG ฝังในไฟล์ ขนาดไม่เกิน 2048px ต่อรูป","Hỗ trợ: GLB tối đa 30MB (tĩnh, có xương, có hoạt ảnh và nhiều phần). Hoạt ảnh hiển thị ở khung hình đầu. Họa tiết là PNG nhúng, tối đa 2048px mỗi ảnh."),
        "リセット" to listOf("リセット","Reset","重置","重設","초기화","Restablecer","Réinitialiser","Zurücksetzen","Redefinir","Reimposta","รีเซ็ต","Đặt lại"),
        "共有" to listOf("共有","Share","分享","分享","공유","Compartir","Partager","Teilen","Compartilhar","Condividi","แชร์","Chia sẻ"),
        "共有できませんでした" to listOf("共有できませんでした","Couldn't share","无法分享","無法分享","공유하지 못했습니다","No se pudo compartir","Partage impossible","Teilen nicht möglich","Não foi possível compartilhar","Impossibile condividere","แชร์ไม่สำเร็จ","Không thể chia sẻ"),
        "バイブ" to listOf("バイブ","Vibration","振动","震動","진동","Vibración","Vibration","Vibration","Vibração","Vibrazione","การสั่น","Rung"),
        "端末が振動しない設定のときは振動しません。" to listOf("端末が振動しない設定のときは振動しません。","Stays silent when vibration is turned off on the device.","设备关闭振动时不会振动。","裝置關閉震動時不會震動。","기기에서 진동을 끈 경우에는 울리지 않습니다.","No vibra si la vibración está desactivada en el dispositivo.","Ne vibre pas si la vibration est désactivée sur l’appareil.","Vibriert nicht, wenn die Vibration am Gerät ausgeschaltet ist.","Não vibra se a vibração estiver desligada no aparelho.","Non vibra se la vibrazione è disattivata sul dispositivo.","จะไม่สั่นหากปิดการสั่นบนอุปกรณ์","Không rung nếu thiết bị đã tắt rung."),
        "写真の保存が許可されていません。設定アプリで許可してください。" to listOf("写真の保存が許可されていません。設定アプリで許可してください。","Saving to Photos is turned off. Allow it in the Settings app.","照片保存权限已关闭。请在“设置”中允许。","照片儲存權限已關閉。請在「設定」中允許。","사진 저장이 허용되지 않았습니다. 설정 앱에서 허용하세요.","Guardar en Fotos está desactivado. Permítelo en Ajustes.","L’enregistrement dans Photos est désactivé. Autorisez-le dans Réglages.","Speichern in Fotos ist aus. Erlaube es in den Einstellungen.","Salvar em Fotos está desativado. Permita nos Ajustes.","Il salvataggio in Foto è disattivato. Consentilo in Impostazioni.","การบันทึกในรูปภาพถูกปิดอยู่ โปรดอนุญาตในการตั้งค่า","Lưu vào Ảnh đang bị tắt. Hãy cho phép trong Cài đặt."),
        "v1.0" to listOf("v1.0","v1.0","v1.0","v1.0","v1.0","v1.0","v1.0","v1.0","v1.0","v1.0","v1.0","v1.0"),
        "AR非対応端末は通常カメラで遊べます。\nv1.0" to listOf("AR非対応端末は通常カメラで遊べます。\nv1.0","AR is unavailable on this device. Use Live Magic.\nv1.0","此设备不支持AR，请使用普通相机。\nv1.0","此裝置不支援AR，請使用一般相機。\nv1.0","이 기기는 AR을 지원하지 않습니다. 일반 카메라를 이용하세요.\nv1.0","Este dispositivo no admite AR. Usa la cámara normal.\nv1.0","Cet appareil ne prend pas en charge la RA. Utilisez la caméra.\nv1.0","Dieses Gerät unterstützt kein AR. Nutze die Kamera.\nv1.0","Este dispositivo não suporta AR. Use a câmera normal.\nv1.0","Questo dispositivo non supporta AR. Usa la fotocamera.\nv1.0","อุปกรณ์นี้ไม่รองรับ AR ใช้กล้องปกติได้\nv1.0","Thiết bị không hỗ trợ AR. Hãy dùng camera thường.\nv1.0"),
        "PRO" to listOf("PRO","PRO","PRO","PRO","PRO","PRO","PRO","PRO","PRO","PRO","PRO","PRO"),
        "PROで解放されるもの" to listOf("PROで解放されるもの","What PRO unlocks","PRO 解锁的内容","PRO 解鎖的內容","PRO에서 열리는 것","Lo que desbloquea PRO","Ce que PRO débloque","Das schaltet PRO frei","O que o PRO libera","Cosa sblocca PRO","สิ่งที่ PRO ปลดล็อก","Những gì PRO mở khóa"),
        "手持ちのGLBや画像を読み込み、口から魔法を放たせられます。" to listOf("手持ちのGLBや画像を読み込み、口から魔法を放たせられます。","Load your own GLB or image and let it cast magic from its mouth.","导入自己的GLB或图片，让它从嘴里放出魔法。","匯入自己的GLB或圖片，讓它從嘴裡放出魔法。","가지고 있는 GLB나 이미지를 불러와 입에서 마법을 쏘게 할 수 있습니다.","Carga tu GLB o imagen y haz que lance magia por la boca.","Chargez votre GLB ou image et faites-lui lancer un sort par la bouche.","Lade dein GLB oder Bild und lass es Magie aus dem Mund schießen.","Carregue seu GLB ou imagem e faça-a lançar magia pela boca.","Carica il tuo GLB o immagine e fallo lanciare magie dalla bocca.","โหลด GLB หรือภาพของคุณ แล้วให้มันพ่นเวทจากปาก","Tải GLB hoặc ảnh của bạn và để nó phun phép từ miệng."),
        "PROを購入" to listOf("PROを購入","Buy PRO","购买 PRO","購買 PRO","PRO 구매","Comprar PRO","Acheter PRO","PRO kaufen","Comprar PRO","Acquista PRO","ซื้อ PRO","Mua PRO"),
        "購入を復元" to listOf("購入を復元","Restore purchase","恢复购买","恢復購買","구매 복원","Restaurar compra","Restaurer l’achat","Kauf wiederherstellen","Restaurar compra","Ripristina acquisto","กู้คืนการซื้อ","Khôi phục giao dịch"),
        "PROは有効です" to listOf("PROは有効です","PRO is active","PRO 已启用","PRO 已啟用","PRO가 활성화되어 있습니다","PRO está activo","PRO est actif","PRO ist aktiv","PRO está ativo","PRO è attivo","PRO เปิดใช้งานแล้ว","PRO đã kích hoạt"),
        "買い切りです。サブスクリプションではありません。" to listOf("買い切りです。サブスクリプションではありません。","One-time purchase. Not a subscription.","一次买断，不是订阅。","一次買斷，不是訂閱。","한 번 구매하는 상품입니다. 구독이 아닙니다.","Compra única. No es una suscripción.","Achat unique. Ce n’est pas un abonnement.","Einmaliger Kauf. Kein Abo.","Compra única. Não é assinatura.","Acquisto una tantum. Non è un abbonamento.","ซื้อครั้งเดียว ไม่ใช่การสมัครสมาชิก","Mua một lần. Không phải gói đăng ký."),
        "購入はこの端末のApple IDに紐づきます。機種変更のときは「購入を復元」を押してください。" to listOf("購入はこの端末のApple IDに紐づきます。機種変更のときは「購入を復元」を押してください。","The purchase is tied to the Apple ID on this device. On a new device, tap Restore purchase.","购买与本机的 Apple ID 绑定。换机时请点「恢复购买」。","購買與本機的 Apple ID 綁定。換機時請點「恢復購買」。","구매는 이 기기의 Apple ID에 연결됩니다. 기기를 바꾸면 ‘구매 복원’을 눌러 주세요.","La compra se vincula al Apple ID de este dispositivo. Al cambiar de equipo, pulsa «Restaurar compra».","L’achat est lié à l’Apple ID de cet appareil. Sur un nouvel appareil, touchez « Restaurer l’achat ».","Der Kauf hängt an der Apple ID dieses Geräts. Auf einem neuen Gerät „Kauf wiederherstellen“ tippen.","A compra fica ligada ao Apple ID deste aparelho. Em outro aparelho, toque em «Restaurar compra».","L’acquisto è legato all’Apple ID di questo dispositivo. Su un nuovo dispositivo tocca «Ripristina acquisto».","การซื้อผูกกับ Apple ID ของเครื่องนี้ เมื่อเปลี่ยนเครื่องให้กด «กู้คืนการซื้อ»","Giao dịch gắn với Apple ID của máy này. Khi đổi máy, hãy nhấn «Khôi phục giao dịch»."),
        "購入を復元しました" to listOf("購入を復元しました","Purchase restored","已恢复购买","已恢復購買","구매를 복원했습니다","Compra restaurada","Achat restauré","Kauf wiederhergestellt","Compra restaurada","Acquisto ripristinato","กู้คืนการซื้อแล้ว","Đã khôi phục giao dịch"),
        "購入が見つかりませんでした" to listOf("購入が見つかりませんでした","No purchase found","未找到购买记录","找不到購買紀錄","구매 내역을 찾지 못했습니다","No se encontró la compra","Aucun achat trouvé","Kein Kauf gefunden","Nenhuma compra encontrada","Nessun acquisto trovato","ไม่พบการซื้อ","Không tìm thấy giao dịch"),
        "購入は承認待ちです。承認されるとPROが有効になります。" to listOf("購入は承認待ちです。承認されるとPROが有効になります。","The purchase is awaiting approval. PRO turns on once it is approved.","购买正在等待批准。批准后 PRO 生效。","購買正在等待核准。核准後 PRO 生效。","구매 승인을 기다리는 중입니다. 승인되면 PRO가 활성화됩니다.","La compra espera aprobación. PRO se activará al aprobarse.","L’achat attend une approbation. PRO s’activera dès qu’elle sera donnée.","Der Kauf wartet auf Freigabe. Danach wird PRO aktiv.","A compra aguarda aprovação. O PRO ativa quando for aprovada.","L’acquisto attende approvazione. PRO si attiva dopo l’approvazione.","การซื้อรอการอนุมัติ เมื่ออนุมัติแล้ว PRO จะเปิดใช้งาน","Giao dịch đang chờ phê duyệt. PRO sẽ bật khi được duyệt."),
        "購入が完了しました。PROが有効になりました。" to listOf("購入が完了しました。PROが有効になりました。","Purchase complete. PRO is now active.","购买完成，PRO 已生效。","購買完成，PRO 已生效。","구매가 완료되었습니다. PRO가 활성화되었습니다.","Compra completada. PRO ya está activo.","Achat terminé. PRO est actif.","Kauf abgeschlossen. PRO ist aktiv.","Compra concluída. O PRO está ativo.","Acquisto completato. PRO è attivo.","ซื้อสำเร็จ PRO เปิดใช้งานแล้ว","Đã mua xong. PRO đã kích hoạt."),
        "購入を処理しています…" to listOf("購入を処理しています…","Processing purchase…","正在处理购买…","正在處理購買…","구매를 처리하는 중…","Procesando la compra…","Traitement de l’achat…","Kauf wird verarbeitet…","Processando a compra…","Elaborazione dell’acquisto…","กำลังดำเนินการซื้อ…","Đang xử lý giao dịch…"),
        "問い合わせ先" to listOf("問い合わせ先","Contact","联系方式","聯絡方式","문의처","Contacto","Contact","Kontakt","Contato","Contatti","ติดต่อ","Liên hệ"),
        "プライバシーポリシー" to listOf("プライバシーポリシー","Privacy policy","隐私政策","隱私權政策","개인정보 처리방침","Política de privacidad","Politique de confidentialité","Datenschutz","Política de privacidade","Informativa sulla privacy","นโยบายความเป็นส่วนตัว","Chính sách quyền riêng tư"),
        "¥300（税込・買い切り）" to listOf("¥300（税込・買い切り）","¥300 (tax included, one-time)","¥300（含税・买断）","¥300（含稅・買斷）","¥300(세금 포함·1회 구매)","¥300 (impuestos incluidos, pago único)","¥300 (taxes incluses, achat unique)","¥300 (inkl. Steuern, einmalig)","¥300 (impostos incluídos, compra única)","¥300 (tasse incluse, una tantum)","¥300 (รวมภาษี ซื้อครั้งเดียว)","¥300 (đã gồm thuế, mua một lần)"),
        "PROについて" to listOf("PROについて","About PRO","关于 PRO","關於 PRO","PRO 안내","Sobre PRO","À propos de PRO","Über PRO","Sobre o PRO","Informazioni su PRO","เกี่ยวกับ PRO","Về PRO"),
        "PROで解放する" to listOf("PROで解放する","Unlock with PRO","用 PRO 解锁","用 PRO 解鎖","PRO로 열기","Desbloquear con PRO","Débloquer avec PRO","Mit PRO freischalten","Liberar com PRO","Sblocca con PRO","ปลดล็อกด้วย PRO","Mở khóa với PRO"),
        "MY MAGIC CREATUREはPROで使えます。手持ちのGLBや画像を読み込み、口から魔法を放たせられます。" to listOf("MY MAGIC CREATUREはPROで使えます。手持ちのGLBや画像を読み込み、口から魔法を放たせられます。","MY MAGIC CREATURE is a PRO feature. Load your own GLB or image and let it cast magic from its mouth.","MY MAGIC CREATURE 是 PRO 功能。可导入自己的GLB或图片，让它从嘴里放出魔法。","MY MAGIC CREATURE 是 PRO 功能。可匯入自己的GLB或圖片，讓它從嘴裡放出魔法。","MY MAGIC CREATURE는 PRO 기능입니다. 가지고 있는 GLB나 이미지를 불러와 입에서 마법을 쏘게 할 수 있습니다.","MY MAGIC CREATURE es una función PRO. Carga tu GLB o imagen y haz que lance magia por la boca.","MY MAGIC CREATURE est une fonction PRO. Chargez votre GLB ou image et faites-lui lancer un sort par la bouche.","MY MAGIC CREATURE ist eine PRO-Funktion. Lade dein GLB oder Bild und lass es Magie aus dem Mund schießen.","MY MAGIC CREATURE é um recurso PRO. Carregue seu GLB ou imagem e faça-a lançar magia pela boca.","MY MAGIC CREATURE è una funzione PRO. Carica il tuo GLB o immagine e fallo lanciare magie dalla bocca.","MY MAGIC CREATURE เป็นฟีเจอร์ PRO โหลด GLB หรือภาพของคุณ แล้วให้มันพ่นเวทจากปาก","MY MAGIC CREATURE là tính năng PRO. Tải GLB hoặc ảnh của bạn và để nó phun phép từ miệng."),
        "商品情報を取得できませんでした。通信環境を確認してください。" to listOf("商品情報を取得できませんでした。通信環境を確認してください。","Could not load the product. Check your connection.","无法获取商品信息。请检查网络连接。","無法取得商品資訊。請檢查網路連線。","상품 정보를 가져오지 못했습니다. 통신 환경을 확인하세요.","No se pudo cargar el producto. Comprueba la conexión.","Impossible de charger le produit. Vérifiez la connexion.","Produkt konnte nicht geladen werden. Prüfe die Verbindung.","Não foi possível carregar o produto. Verifique a conexão.","Impossibile caricare il prodotto. Controlla la connessione.","โหลดข้อมูลสินค้าไม่ได้ กรุณาตรวจสอบการเชื่อมต่อ","Không tải được thông tin sản phẩm. Hãy kiểm tra kết nối."),
        "購入を確認できませんでした。もう一度お試しください。" to listOf("購入を確認できませんでした。もう一度お試しください。","The purchase could not be verified. Please try again.","无法确认购买。请再试一次。","無法確認購買。請再試一次。","구매를 확인하지 못했습니다. 다시 시도해 주세요.","No se pudo verificar la compra. Inténtalo de nuevo.","L’achat n’a pas pu être vérifié. Réessayez.","Der Kauf konnte nicht bestätigt werden. Bitte erneut versuchen.","Não foi possível verificar a compra. Tente novamente.","Impossibile verificare l’acquisto. Riprova.","ตรวจสอบการซื้อไม่สำเร็จ กรุณาลองอีกครั้ง","Không xác minh được giao dịch. Hãy thử lại."),
        "購入を完了できませんでした。通信環境を確認して、もう一度お試しください。" to listOf("購入を完了できませんでした。通信環境を確認して、もう一度お試しください。","The purchase did not complete. Check your connection and try again.","购买未能完成。请检查网络后重试。","購買未能完成。請檢查網路後重試。","구매를 완료하지 못했습니다. 통신 환경을 확인하고 다시 시도해 주세요.","La compra no se completó. Comprueba la conexión e inténtalo de nuevo.","L’achat n’a pas abouti. Vérifiez la connexion et réessayez.","Der Kauf wurde nicht abgeschlossen. Verbindung prüfen und erneut versuchen.","A compra não foi concluída. Verifique a conexão e tente novamente.","L’acquisto non è stato completato. Controlla la connessione e riprova.","การซื้อไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง","Giao dịch chưa hoàn tất. Kiểm tra kết nối và thử lại."),
        "購入を確認できませんでした。通信環境を確認して、もう一度お試しください。" to listOf("購入を確認できませんでした。通信環境を確認して、もう一度お試しください。","The purchase could not be checked. Check your connection and try again.","无法确认购买。请检查网络后重试。","無法確認購買。請檢查網路後重試。","구매를 확인하지 못했습니다. 통신 환경을 확인하고 다시 시도해 주세요.","No se pudo comprobar la compra. Comprueba la conexión e inténtalo de nuevo.","L’achat n’a pas pu être vérifié. Vérifiez la connexion et réessayez.","Der Kauf konnte nicht geprüft werden. Verbindung prüfen und erneut versuchen.","Não foi possível verificar a compra. Verifique a conexão e tente novamente.","Impossibile verificare l’acquisto. Controlla la connessione e riprova.","ตรวจสอบการซื้อไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง","Không kiểm tra được giao dịch. Kiểm tra kết nối và thử lại."),
        "買い切り" to listOf("買い切り","one-time","买断","買斷","1회 구매","pago único","achat unique","einmalig","compra única","una tantum","ซื้อครั้งเดียว","mua một lần"),
        "この機能はPROで解放されます" to listOf("この機能はPROで解放されます","This feature unlocks with PRO","此功能用 PRO 解锁","此功能用 PRO 解鎖","이 기능은 PRO에서 열립니다","Esta función se desbloquea con PRO","Cette fonction se débloque avec PRO","Diese Funktion schaltet PRO frei","Este recurso é liberado com PRO","Questa funzione si sblocca con PRO","ฟีเจอร์นี้ปลดล็อกด้วย PRO","Tính năng này mở khóa với PRO"),
        "Android版のアプリ内課金は準備中です。" to listOf("Android版のアプリ内課金は準備中です。","In-app purchase is not available in the Android build yet.","Android 版的应用内购买正在准备中。","Android 版的應用程式內購買正在準備中。","Android 버전의 앱 내 구입은 준비 중입니다.","La compra dentro de la app aún no está disponible en Android.","L’achat intégré n’est pas encore disponible sur Android.","In-App-Kauf ist in der Android-Version noch nicht verfügbar.","A compra no app ainda não está disponível no Android.","L’acquisto in-app non è ancora disponibile su Android.","การซื้อในแอปยังไม่พร้อมใช้งานในเวอร์ชัน Android","Tính năng mua trong ứng dụng chưa có trên bản Android."),
        "購入を確認しています…" to listOf("購入を確認しています…","Checking your purchases…","正在确认购买记录…","正在確認購買紀錄…","구매 내역을 확인하는 중…","Comprobando tus compras…","Vérification de vos achats…","Käufe werden geprüft…","Verificando suas compras…","Verifica degli acquisti…","กำลังตรวจสอบการซื้อ…","Đang kiểm tra giao dịch…"),
        "クレジット" to listOf("クレジット","Credits","致谢","致謝","크레딧","Créditos","Crédits","Danksagung","Créditos","Crediti","เครดิต","Ghi công"),
        "3DモデルはCC BY 4.0です。テクスチャは1024pxに縮小しています。" to listOf("3DモデルはCC BY 4.0です。テクスチャは1024pxに縮小しています。","The 3D models are CC BY 4.0. Textures are resized to 1024px.","3D模型采用 CC BY 4.0 许可，贴图已缩小至1024px。","3D模型採用 CC BY 4.0 授權，貼圖已縮小至1024px。","3D 모델은 CC BY 4.0이며 텍스처는 1024px로 축소했습니다.","Los modelos 3D son CC BY 4.0. Las texturas están reducidas a 1024px.","Les modèles 3D sont sous CC BY 4.0. Les textures sont réduites à 1024 px.","Die 3D-Modelle stehen unter CC BY 4.0. Texturen sind auf 1024 px verkleinert.","Os modelos 3D são CC BY 4.0. As texturas foram reduzidas para 1024px.","I modelli 3D sono CC BY 4.0. Le texture sono ridotte a 1024px.","โมเดล 3D เป็นสัญญาอนุญาต CC BY 4.0 และย่อเท็กซ์เจอร์เหลือ 1024px","Mô hình 3D theo giấy phép CC BY 4.0, họa tiết thu nhỏ còn 1024px."),
        "効果音は本アプリ用に生成したオリジナル音源です。" to listOf("効果音は本アプリ用に生成したオリジナル音源です。","The sound effects are original audio generated for this app.","音效是为本应用生成的原创音源。","音效是為本應用程式生成的原創音源。","효과음은 이 앱을 위해 생성한 오리지널 음원입니다.","Los efectos de sonido son audio original generado para esta app.","Les effets sonores sont des sons originaux générés pour cette app.","Die Soundeffekte sind eigens für diese App erzeugte Originaltöne.","Os efeitos sonoros são áudio original gerado para este app.","Gli effetti sonori sono audio originale generato per questa app.","เอฟเฟกต์เสียงเป็นเสียงต้นฉบับที่สร้างขึ้นสำหรับแอปนี้","Hiệu ứng âm thanh là âm thanh gốc được tạo cho ứng dụng này."),
        "AR MAGIC!! v1.0" to listOf("AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0","AR MAGIC!! v1.0"),
        "BLOW MAGIC!! v1.0" to listOf("BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0","BLOW MAGIC!! v1.0"),
        "✦  カメラに、魔法を。" to listOf("✦  カメラに、魔法を。","✦ Magic in your camera.","✦ 用相机施展魔法。","✦ 用相機施展魔法。","✦ 카메라로 마법을.","✦ Magia en tu cámara.","✦ La magie dans votre caméra.","✦ Magie in deiner Kamera.","✦ Magia na sua câmera.","✦ Magia nella tua fotocamera.","✦ เวทมนตร์ในกล้องของคุณ","✦ Phép màu trong camera của bạn."),
        "追跡設定" to listOf("追跡設定","Tracking","追踪设置","追蹤設定","추적 설정","Seguimiento","Suivi","Tracking","Rastreamento","Tracciamento","การติดตาม","Theo dõi"),
        "口を開けて発射（インカメラ）" to listOf("口を開けて発射（インカメラ）","Cast by opening your mouth (front camera)","张嘴施法（前置相机）","張嘴施法（前置相機）","입을 벌려 발사 (전면 카메라)","Lanzar abriendo la boca (cámara frontal)","Lancer en ouvrant la bouche (caméra avant)","Mit offenem Mund zaubern (Frontkamera)","Lançar abrindo a boca (câmera frontal)","Lancia aprendo la bocca (fotocamera frontale)","ปล่อยเวทด้วยการอ้าปาก (กล้องหน้า)","Tung phép bằng cách mở miệng (camera trước)"),
        "インカメラで口を大きく開けると魔法が発射されます。" to listOf("インカメラで口を大きく開けると魔法が発射されます。","On the front camera, open your mouth wide to cast.","使用前置相机时，张大嘴巴即可施法。","使用前置相機時，張大嘴巴即可施法。","전면 카메라에서 입을 크게 벌리면 마법이 발사됩니다.","En la cámara frontal, abre bien la boca para lanzar magia.","Avec la caméra avant, ouvrez grand la bouche pour lancer un sort.","Öffne vor der Frontkamera den Mund weit, um zu zaubern.","Na câmera frontal, abra bem a boca para lançar magia.","Con la fotocamera frontale, apri bene la bocca per lanciare la magia.","เมื่อใช้กล้องหน้า อ้าปากกว้างเพื่อปล่อยเวทมนตร์","Với camera trước, há miệng rộng để tung phép."),
        "通常カメラ：カメラを切り替え、魔法を選んで「魔法を放つ」を押すと発射。インカメラでは口を大きく開けても発射できます。" to listOf("通常カメラ：カメラを切り替え、魔法を選んで「魔法を放つ」を押すと発射。インカメラでは口を大きく開けても発射できます。","Live: switch cameras, pick a spell, then tap Cast. On the front camera you can also open your mouth wide to cast.","普通相机：切换相机、选择魔法后点击「施法」即可发射。前置相机时张大嘴巴也能施法。","一般相機：切換相機、選擇魔法後點擊「施法」即可發射。前置相機時張大嘴巴也能施法。","일반 카메라: 카메라를 바꾸고 마법을 고른 뒤 「마법 발사」를 누르면 발사됩니다. 전면 카메라에서는 입을 크게 벌려도 발사할 수 있습니다.","Cámara: cambia de cámara, elige un hechizo y pulsa «Lanzar». En la cámara frontal también puedes abrir la boca.","Caméra : changez de caméra, choisissez un sort puis touchez « Lancer ». Avec la caméra avant, ouvrez aussi la bouche.","Kamera: Kamera wechseln, Zauber wählen und „Zaubern“ tippen. Vor der Frontkamera kannst du auch den Mund öffnen.","Câmera: troque de câmera, escolha a magia e toque em «Lançar». Na câmera frontal você também pode abrir a boca.","Fotocamera: cambia camera, scegli la magia e tocca «Lancia». Con la fotocamera frontale puoi anche aprire la bocca.","กล้องปกติ: สลับกล้อง เลือกเวทมนตร์ แล้วกด «ปล่อยเวท» กล้องหน้าอ้าปากกว้างก็ปล่อยเวทได้","Camera: đổi camera, chọn phép rồi nhấn «Tung phép». Với camera trước, há miệng rộng cũng tung được phép."),
        "カメラは魔法の表示と顔の位置の検出に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。撮影した作品は操作したときだけ保存します。" to listOf("カメラは魔法の表示と顔の位置の検出に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。撮影した作品は操作したときだけ保存します。","The camera shows the magic and finds the face position. Face positions are processed on the device and never used to identify anyone. Captures are saved only when you ask.","相机用于显示魔法和检测人脸位置。人脸位置在设备内处理，不用于身份识别。仅在操作时保存作品。","相機用於顯示魔法和偵測人臉位置。人臉位置在裝置內處理，不用於身分識別。僅在操作時儲存作品。","카메라는 마법 표시와 얼굴 위치 감지에 사용합니다. 얼굴 위치는 기기에서 처리하며 개인 식별에 쓰지 않습니다. 촬영물은 조작했을 때만 저장합니다.","La cámara muestra la magia y detecta la posición del rostro. Se procesa en el dispositivo y nunca se usa para identificar a nadie. Solo se guardan capturas cuando lo pides.","La caméra affiche la magie et détecte la position du visage. Elle est traitée sur l’appareil et ne sert jamais à identifier qui que ce soit. Les captures ne sont enregistrées que sur demande.","Die Kamera zeigt die Magie und erkennt die Gesichtsposition. Sie wird lokal verarbeitet und nie zur Identifizierung genutzt. Aufnahmen werden nur auf Wunsch gespeichert.","A câmera mostra a magia e detecta a posição do rosto. Ela é processada no aparelho e nunca usada para identificar pessoas. Capturas são salvas apenas quando você pede.","La fotocamera mostra la magia e rileva la posizione del volto. Viene elaborata sul dispositivo e non serve mai a identificare qualcuno. Le riprese si salvano solo su richiesta.","กล้องใช้แสดงเวทมนตร์และตรวจจับตำแหน่งใบหน้า ประมวลผลในเครื่อง ไม่ใช้ระบุตัวบุคคล บันทึกผลงานเมื่อสั่งเท่านั้น","Camera hiển thị phép thuật và nhận vị trí khuôn mặt. Vị trí được xử lý trên thiết bị, không dùng để nhận dạng ai. Chỉ lưu ảnh/video khi bạn yêu cầu."),
        "遊び方\n通常カメラ：魔法を選び「魔法を放つ」で発射。インカメラでは口を大きく開けても発射できます。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。" to listOf("遊び方\n通常カメラ：魔法を選び「魔法を放つ」で発射。インカメラでは口を大きく開けても発射できます。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。","How to play\nLive: pick a spell and tap Cast. On the front camera you can also open your mouth wide to cast.\nAR: tap the floor to place a creature; tap a face to target it. Change size and direction in Adjust.\nCapture: photo or video, videos are silent, up to 15 seconds.","玩法\n普通相机：选择魔法后点击「施法」发射。前置相机时张大嘴巴也能施法。\nAR：点击地面放置角色，点击人脸选择目标，在调整中修改大小和方向。\n拍摄：照片或视频，视频最长15秒、无声。","玩法\n一般相機：選擇魔法後點擊「施法」發射。前置相機時張大嘴巴也能施法。\nAR：點擊地面放置角色，點擊人臉選擇目標，在調整中修改大小和方向。\n拍攝：照片或影片，影片最長15秒、無聲。","플레이 방법\n일반 카메라: 마법을 고르고 「마법 발사」를 누르세요. 전면 카메라에서는 입을 크게 벌려도 발사됩니다.\nAR: 바닥을 탭해 배치하고 얼굴을 선택하세요. 조정에서 크기와 방향을 바꿀 수 있습니다.\n촬영: 사진 또는 영상. 영상은 최대 15초, 무음입니다.","Cómo jugar\nCámara: elige un hechizo y pulsa «Lanzar». En la cámara frontal también puedes abrir la boca.\nAR: toca el suelo para colocarlo y un rostro para apuntar. Cambia tamaño y dirección en Ajustes.\nCaptura: foto o vídeo. Vídeos sin audio de hasta 15 s.","Comment jouer\nCaméra : choisissez un sort et touchez « Lancer ». Avec la caméra avant, ouvrez aussi la bouche.\nRA : touchez le sol pour placer, un visage pour viser. Taille et direction dans Réglages.\nCapture : photo ou vidéo. Vidéos muettes de 15 s max.","Spielanleitung\nKamera: Zauber wählen und „Zaubern“ tippen. Vor der Frontkamera kannst du auch den Mund öffnen.\nAR: Boden antippen zum Platzieren, Gesicht antippen zum Zielen. Größe und Richtung unter Einstellen.\nAufnahme: Foto oder Video. Videos bis 15 s ohne Ton.","Como jogar\nCâmera: escolha a magia e toque em «Lançar». Na câmera frontal você também pode abrir a boca.\nAR: toque no chão para posicionar e num rosto para mirar. Tamanho e direção em Ajustar.\nCaptura: foto ou vídeo. Vídeos sem som de até 15 s.","Come giocare\nFotocamera: scegli la magia e tocca «Lancia». Con la fotocamera frontale puoi anche aprire la bocca.\nAR: tocca il pavimento per posizionare, un volto per mirare. Dimensioni e direzione in Regola.\nRipresa: foto o video. Video muti fino a 15 s.","วิธีเล่น\nกล้องปกติ: เลือกเวทมนตร์แล้วกด «ปล่อยเวท» กล้องหน้าอ้าปากกว้างก็ปล่อยเวทได้\nAR: แตะพื้นเพื่อวาง แตะใบหน้าเพื่อเล็ง ปรับขนาดและทิศทางได้ในปรับ\nถ่ายภาพหรือวิดีโอ วิดีโอไร้เสียงสูงสุด 15 วินาที","Cách chơi\nCamera: chọn phép rồi nhấn «Tung phép». Với camera trước, há miệng rộng cũng tung được phép.\nAR: chạm sàn để đặt, chạm khuôn mặt để nhắm. Chỉnh kích thước và hướng trong Điều chỉnh.\nChụp: ảnh hoặc video. Video không tiếng, tối đa 15 giây."),
        "プライバシー・権限\n顔の位置は端末内で処理します。顔による個人識別は行いません。作品は撮影操作で保存します。" to listOf("プライバシー・権限\n顔の位置は端末内で処理します。顔による個人識別は行いません。作品は撮影操作で保存します。","Privacy & permissions\nFace positions are processed on the device and are never used to identify anyone. Captures are saved only when you ask.","隐私与权限\n人脸位置在设备内处理，不用于身份识别。仅在操作时保存作品。","隱私與權限\n人臉位置在裝置內處理，不用於身分識別。僅在操作時儲存作品。","개인정보 및 권한\n얼굴 위치는 기기에서 처리하며 개인 식별에 쓰지 않습니다. 촬영물은 조작했을 때만 저장합니다.","Privacidad y permisos\nLa posición del rostro se procesa en el dispositivo y nunca se usa para identificar a nadie. Solo se guardan capturas cuando lo pides.","Confidentialité et autorisations\nLa position du visage est traitée sur l’appareil et ne sert jamais à identifier qui que ce soit. Les captures ne sont enregistrées que sur demande.","Datenschutz & Berechtigungen\nDie Gesichtsposition wird lokal verarbeitet und nie zur Identifizierung genutzt. Aufnahmen werden nur auf Wunsch gespeichert.","Privacidade e permissões\nA posição do rosto é processada no aparelho e nunca usada para identificar pessoas. Capturas são salvas apenas quando você pede.","Privacy e permessi\nLa posizione del volto è elaborata sul dispositivo e non serve mai a identificare qualcuno. Le riprese si salvano solo su richiesta.","ความเป็นส่วนตัวและสิทธิ์\nตำแหน่งใบหน้าประมวลผลในเครื่อง ไม่ระบุตัวบุคคล บันทึกผลงานเมื่อสั่งเท่านั้น","Quyền riêng tư và quyền truy cập\nVị trí khuôn mặt được xử lý trên thiết bị, không dùng để nhận dạng ai. Chỉ lưu ảnh/video khi bạn yêu cầu."),
        "配置しました。魔法を放つボタンで発射できます" to listOf("配置しました。魔法を放つボタンで発射できます","Placed. Tap the cast button to fire.","放置完成。点击「施法」即可发射。","放置完成。點擊「施法」即可發射。","배치 완료. 「마법 발사」 버튼으로 발사할 수 있습니다.","Colocado. Pulsa el botón de lanzar.","Placé. Touchez le bouton pour lancer.","Platziert. Tippe zum Zaubern auf die Taste.","Posicionado. Toque no botão para lançar.","Posizionato. Tocca il pulsante per lanciare.","วางแล้ว กดปุ่มเพื่อปล่อยเวท","Đã đặt. Nhấn nút để tung phép."),
        "● 録画中（最大15秒）" to listOf("● 録画中（最大15秒）","● Recording (15 s max)","● 录像中（最长15秒）","● 錄影中（最長15秒）","● 녹화 중 (최대 15초)","● Grabando (15 s máx.)","● Enregistrement (15 s max)","● Aufnahme (max. 15 s)","● Gravando (15 s máx.)","● Registrazione (max 15 s)","● กำลังบันทึก (สูงสุด 15 วิ)","● Đang quay (tối đa 15 giây)"),
        "最大15秒・音声つき" to listOf("最大15秒・音声つき","Up to 15 s · with sound","最长15秒・带声音","最長15秒・有聲音","최대 15초 · 소리 포함","Hasta 15 s · con sonido","15 s max · avec son","Max. 15 s · mit Ton","Até 15 s · com som","Max 15 s · con audio","สูงสุด 15 วิ · มีเสียง","Tối đa 15 giây · có tiếng"),
        "撮影：写真または動画ボタン。動画は最大15秒で、効果音とマイクの音声を収録します。" to listOf("撮影：写真または動画ボタン。動画は最大15秒で、効果音とマイクの音声を収録します。","Capture: use the photo or video button. Videos are up to 15 seconds and record the sound effects and microphone audio.","拍摄：使用照片或视频按钮。视频最长15秒，并收录音效和麦克风声音。","拍攝：使用照片或影片按鈕。影片最長15秒，並收錄音效與麥克風聲音。","촬영: 사진 또는 영상 버튼. 영상은 최대 15초이며 효과음과 마이크 소리가 함께 녹음됩니다.","Captura: usa foto o vídeo. Los vídeos duran hasta 15 s y graban los efectos de sonido y el audio del micrófono.","Capture : bouton photo ou vidéo. Les vidéos durent jusqu’à 15 s et enregistrent les effets sonores et le son du micro.","Aufnahme: Foto- oder Videotaste. Videos bis 15 s mit Soundeffekten und Mikrofonton.","Captura: use foto ou vídeo. Os vídeos têm até 15 s e gravam os efeitos sonoros e o áudio do microfone.","Ripresa: pulsante foto o video. I video durano fino a 15 s e registrano gli effetti sonori e l’audio del microfono.","ถ่ายภาพหรือวิดีโอด้วยปุ่ม วิดีโอสูงสุด 15 วินาที พร้อมเสียงเอฟเฟกต์และเสียงไมค์","Chụp ảnh hoặc quay video bằng nút. Video tối đa 15 giây, ghi lại hiệu ứng âm thanh và tiếng mic."),
        "カメラは魔法の表示と顔の位置の検出に、マイクは魔法動画の撮影時に周囲の音や声を録音するために使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。録画中は効果音とマイクの音声を動画に収録します。録画していないときのマイク音声は保存しません。撮影した作品は操作したときだけ保存します。" to listOf("カメラは魔法の表示と顔の位置の検出に、マイクは魔法動画の撮影時に周囲の音や声を録音するために使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。録画中は効果音とマイクの音声を動画に収録します。録画していないときのマイク音声は保存しません。撮影した作品は操作したときだけ保存します。","The camera shows the magic and finds the face position, and the microphone records surrounding sound and voice while you record a magic video. Face positions are processed on device, not used to identify people. While recording, the sound effects and microphone audio are stored in the video. Microphone audio is not saved at other times. Captures are saved only when requested.","相机用于显示魔法和检测人脸位置，麦克风用于在拍摄魔法视频时录制周围的声音和语音。人脸位置在设备内处理，不用于身份识别。录像时会将音效和麦克风声音收录到视频中。非录像时不保存麦克风声音。仅按操作保存作品。","相機用於顯示魔法與偵測人臉位置，麥克風用於在拍攝魔法影片時錄製周圍的聲音與語音。人臉位置在裝置內處理，不用於身分識別。錄影時會將音效與麥克風聲音收錄到影片中。非錄影時不儲存麥克風聲音。僅依操作儲存作品。","카메라는 마법 표시와 얼굴 위치 감지에, 마이크는 마법 영상 촬영 시 주변 소리와 목소리를 녹음하는 데 사용됩니다. 얼굴 위치는 기기 안에서 처리하며 개인 식별에 사용하지 않습니다. 녹화 중에는 효과음과 마이크 소리가 영상에 함께 저장됩니다. 녹화 중이 아닐 때는 마이크 음성을 저장하지 않습니다. 촬영물은 사용자가 요청할 때만 저장됩니다.","La cámara muestra la magia y detecta la posición del rostro, y el micrófono graba el sonido y la voz del entorno al grabar un vídeo mágico. La posición del rostro se procesa en el dispositivo, sin identificar personas. Durante la grabación se guardan en el vídeo los efectos de sonido y el audio del micrófono. Fuera de la grabación no se guarda el audio del micrófono. Las capturas solo se guardan cuando se solicitan.","La caméra affiche la magie et repère la position du visage, et le micro enregistre les sons et les voix autour de vous pendant l’enregistrement d’une vidéo magique. Les positions des visages sont traitées sur l’appareil, sans identifier les personnes. Pendant l’enregistrement, les effets sonores et le son du micro sont enregistrés dans la vidéo. Hors enregistrement, le son du micro n’est pas conservé. Les captures ne sont enregistrées que sur demande.","Die Kamera zeigt die Magie und findet die Gesichtsposition, und das Mikrofon nimmt beim Aufnehmen eines Magie-Videos Geräusche und Stimmen aus der Umgebung auf. Gesichtspositionen werden lokal verarbeitet, nicht zur Identifizierung. Bei der Aufnahme werden Soundeffekte und Mikrofonton im Video gespeichert. Außerhalb der Aufnahme wird kein Mikrofonton gespeichert. Aufnahmen nur auf Wunsch.","A câmera mostra a magia e detecta a posição do rosto, e o microfone grava sons e vozes ao redor ao gravar um vídeo de magia. As posições dos rostos são processadas no aparelho, sem identificar pessoas. Durante a gravação, os efeitos sonoros e o áudio do microfone são salvos no vídeo. Fora da gravação, o áudio do microfone não é salvo. Capturas só são salvas quando solicitadas.","La fotocamera mostra la magia e rileva la posizione del volto, e il microfono registra suoni e voci dell’ambiente mentre registri un video magico. Le posizioni dei volti sono elaborate sul dispositivo, senza identificare persone. Durante la registrazione, effetti sonori e audio del microfono vengono salvati nel video. Fuori dalla registrazione l’audio del microfono non viene salvato. Le riprese si salvano solo su richiesta.","กล้องใช้แสดงเวทมนตร์และตรวจจับตำแหน่งใบหน้า และไมค์ใช้บันทึกเสียงรอบข้างและเสียงพูดขณะถ่ายวิดีโอเวทมนตร์ ตำแหน่งใบหน้าประมวลผลในเครื่อง ไม่ระบุตัวบุคคล ระหว่างอัดจะบันทึกเสียงเอฟเฟกต์และเสียงไมค์ลงในวิดีโอ นอกเหนือจากการอัดจะไม่บันทึกเสียงไมค์ บันทึกผลงานเมื่อสั่งเท่านั้น","Camera dùng để hiển thị phép thuật và xác định vị trí khuôn mặt, mic dùng để ghi âm thanh xung quanh và giọng nói khi quay video phép thuật. Vị trí khuôn mặt xử lý trên thiết bị, không nhận dạng cá nhân. Khi quay, hiệu ứng âm thanh và tiếng mic được ghi vào video. Ngoài lúc quay, âm thanh mic không được lưu. Chỉ lưu ảnh/video khi được yêu cầu."),
        "無料版：恐竜・ドラゴン・全6魔法・通常/ARカメラ・写真と動画（音声付き）" to listOf("無料版：恐竜・ドラゴン・全6魔法・通常/ARカメラ・写真と動画（音声付き）","Free: T-Rex, dragon, all six spells, live & AR camera, photos and videos (with sound)","免费版：恐龙、龙、全部6种魔法、普通/AR相机、照片和视频（带声音）","免費版：恐龍、龍、全部6種魔法、一般/AR相機、照片和影片（有聲音）","무료: 공룡, 드래곤, 마법 6종, 일반/AR 카메라, 사진·영상(소리 포함)","Gratis: T-Rex, dragón, las seis magias, cámara y RA, fotos y vídeos (con sonido)","Gratuit : T-Rex, dragon, les six sorts, caméra et RA, photos et vidéos (avec son)","Kostenlos: T-Rex, Drache, alle sechs Zauber, Kamera und AR, Fotos und Videos (mit Ton)","Grátis: T-Rex, dragão, as seis magias, câmera e AR, fotos e vídeos (com som)","Gratis: T-Rex, drago, tutte e sei le magie, fotocamera e AR, foto e video (con audio)","ฟรี: ไดโนเสาร์ มังกร เวททั้ง 6 กล้องปกติ/AR ภาพและวิดีโอ (มีเสียง)","Miễn phí: khủng long, rồng, 6 phép, camera thường/AR, ảnh và video (có tiếng)"),
        "PRO：外部データ読み込み（MY MAGIC CREATURE）" to listOf("PRO：外部データ読み込み（MY MAGIC CREATURE）","PRO: external data import (MY MAGIC CREATURE)","PRO：导入外部数据（MY MAGIC CREATURE）","PRO：匯入外部資料（MY MAGIC CREATURE）","PRO: 외부 데이터 불러오기(MY MAGIC CREATURE)","PRO: importar datos externos (MY MAGIC CREATURE)","PRO : importer des données externes (MY MAGIC CREATURE)","PRO: externe Daten importieren (MY MAGIC CREATURE)","PRO: importar dados externos (MY MAGIC CREATURE)","PRO: importa dati esterni (MY MAGIC CREATURE)","PRO: นำเข้าข้อมูลภายนอก (MY MAGIC CREATURE)","PRO: nhập dữ liệu bên ngoài (MY MAGIC CREATURE)"),
        "無料版では、恐竜とドラゴン、全6種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。PROでは、手持ちのGLBや画像を読み込んで魔法を放たせられます。" to listOf("無料版では、恐竜とドラゴン、全6種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。PROでは、手持ちのGLBや画像を読み込んで魔法を放たせられます。","The free app includes the T-Rex, the dragon, all six spells, the live and AR cameras, and saving photos and videos. With PRO, load your own GLB or image and let it cast magic.","免费版包含恐龙、龙、全部6种魔法、普通/AR相机以及照片和视频保存。PRO 可导入自己的GLB或图片，让它放出魔法。","免費版包含恐龍、龍、全部6種魔法、一般/AR相機以及照片和影片儲存。PRO 可匯入自己的GLB或圖片，讓它放出魔法。","무료 버전에는 공룡, 드래곤, 마법 6종, 일반/AR 카메라, 사진·영상 저장이 포함됩니다. PRO에서는 가지고 있는 GLB나 이미지를 불러와 마법을 쏘게 할 수 있습니다.","La versión gratis incluye el T-Rex, el dragón, las seis magias, cámara normal y RA, y guardar fotos y vídeos. Con PRO, carga tu GLB o imagen y haz que lance magia.","La version gratuite comprend le T-Rex, le dragon, les six sorts, la caméra et la RA, et l’enregistrement des photos et vidéos. Avec PRO, chargez votre GLB ou image et faites-lui lancer un sort.","Die kostenlose App enthält den T-Rex, den Drachen, alle sechs Zauber, Kamera und AR sowie Speichern von Fotos und Videos. Mit PRO lädst du dein GLB oder Bild und lässt es Magie schießen.","A versão grátis inclui o T-Rex, o dragão, as seis magias, câmera normal e AR, e salvar fotos e vídeos. Com o PRO, carregue seu GLB ou imagem e faça-a lançar magia.","La versione gratuita include il T-Rex, il drago, tutte e sei le magie, fotocamera e AR, e il salvataggio di foto e video. Con PRO, carica il tuo GLB o immagine e fallo lanciare magie.","เวอร์ชันฟรีมีไดโนเสาร์ มังกร เวททั้ง 6 กล้องปกติ/AR และการบันทึกภาพและวิดีโอ PRO โหลด GLB หรือภาพของคุณแล้วให้พ่นเวทได้","Bản miễn phí có khủng long, rồng, 6 phép, camera thường/AR và lưu ảnh, video. Với PRO, tải GLB hoặc ảnh của bạn và để nó phun phép."),
        "指で直接可能・首のみ推奨" to listOf("指で直接可能・首のみ推奨","Direct by finger · neck only recommended","可直接用手指操作・建议仅调颈部","可直接用手指操作・建議僅調頸部","손가락으로 직접 조작·목만 권장","Directo con el dedo · solo cuello recomendado","Direct au doigt · cou seulement recommandé","Direkt per Finger · nur Hals empfohlen","Direto com o dedo · só pescoço recomendado","Diretto col dito · solo collo consigliato","ใช้นิ้วแตะโดยตรง · แนะนำปรับเฉพาะคอ","Trực tiếp bằng ngón tay · chỉ nên chỉnh cổ"),
        "長押しドラッグで位置を移動" to listOf("長押しドラッグで位置を移動","Hold and drag to move","长按拖动可移动位置","長按拖曳可移動位置","길게 누른 채 드래그해 위치 이동","Mantén pulsado y arrastra para mover","Appui long et glisser pour déplacer","Halten und ziehen zum Verschieben","Toque e segure, arraste para mover","Tieni premuto e trascina per spostare","กดค้างแล้วลากเพื่อย้ายตำแหน่ง","Giữ và kéo để di chuyển vị trí"),
        "位置を戻す" to listOf("位置を戻す","Reset position","恢复位置","還原位置","위치 되돌리기","Restablecer posición","Réinitialiser la position","Position zurücksetzen","Redefinir posição","Ripristina posizione","คืนตำแหน่ง","Đặt lại vị trí"),
    )
}
internal fun tr(source:String):String=MagicLanguage.catalog[source]?.getOrNull(MagicLanguage.index)?:source

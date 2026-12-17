package jp.signlink.blowmagic

import android.content.*
import android.graphics.Bitmap
import android.media.*
import android.os.*
import android.provider.MediaStore
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.*

// Main thread owns capture/UI; one worker owns encoder/files. Silent video by design.
internal class MagicMedia(private val activity:ComponentActivity, private val capture:(Int,Int)->Bitmap?,private val asyncCapture:((Int,Int,(Bitmap?)->Unit)->Unit)?=null,private val onSound:((String)->Unit)?=null,private val onHaptic:((HapticCore.Event)->Unit)?=null,private val update:(Boolean,Boolean,String)->Unit){
    private val handler=Handler(Looper.getMainLooper());private val worker=Executors.newSingleThreadExecutor();private val inFlight=AtomicBoolean(false)
    var busy=false;private set
    var recording=false;private set
    private var closing=false;private var active=false;private var pickerOpen=false;private var started=0L;private var width=0;private var height=0
    private var generation=0L;private var pendingPhoto=false
    private var encoder:SilentEncoder?=null // worker only
    private var pending:File?=null;private var pendingMime=""
    private var lastShareUri:android.net.Uri?=null;private var lastShareMime=""
    fun canShare()=lastShareUri!=null&&!busy&&!closing
    fun shareLast(){
        if(!canShare())return
        val uri=lastShareUri ?:return
        val intent=Intent(Intent.ACTION_SEND).apply{type=lastShareMime;putExtra(Intent.EXTRA_STREAM,uri);clipData=ClipData.newRawUri("BLOW MAGIC",uri);addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)}
        try{activity.startActivity(Intent.createChooser(intent,tr("共有")))}catch(_:Exception){status(tr("共有できませんでした"))}
    }
    private val create=activity.registerForActivityResult(ActivityResultContracts.CreateDocument("image/jpeg")){uri->completeLegacy(uri)}
    private val createVideo=activity.registerForActivityResult(ActivityResultContracts.CreateDocument("video/mp4")){uri->completeLegacy(uri)}
    private fun status(message:String){if(!closing)update(busy,recording,message)}
    private fun finish(message:String){busy=false;recording=false;status(message)}
    // Main-thread callbacks; stale results are disposed, never handed to a new recording.
    private fun obtain(w:Int,h:Int,done:(Bitmap?)->Unit){
        val async=asyncCapture
        if(async==null){done(runCatching{capture(w,h)}.getOrNull());return}
        try{async(w,h,done)}catch(_:Exception){done(null)}
    }
    fun photo(w:Int,h:Int){
        if(busy||closing)return
        val (x,y)=MediaMath.dimensions(w,h,false)?:return
        val token=++generation;busy=true;pendingPhoto=true;onSound?.invoke("ui_shutter");status(tr("写真を準備中"))
        handler.postDelayed({if(pendingPhoto&&generation==token){pendingPhoto=false;generation++;finish(tr("カメラ映像を取得できません"))}},2000)
        obtain(x,y){image->
            if(closing||generation!=token||!pendingPhoto){image?.recycle();return@obtain}
            pendingPhoto=false
            if(image==null){onHaptic?.invoke(HapticCore.Event.FAILED);finish(tr("カメラ映像を取得できません"));return@obtain}
            status(tr("写真を保存中"))
            worker.execute{var f:File?=null;try{f=temp("jpg");f.outputStream().use{check(image.compress(Bitmap.CompressFormat.JPEG,92,it))};publish(f,"image/jpeg")}catch(e:Exception){f?.delete();handler.post{onHaptic?.invoke(HapticCore.Event.FAILED);finish(tr("写真保存に失敗しました"))}}finally{image.recycle()}}
        }
    }
    fun start(w:Int,h:Int){
        if(busy||closing||!MagicEditionAccess.video(activity))return
        val (x,y)=MediaMath.dimensions(w,h,true)?:return
        val token=++generation;width=x;height=y;busy=true;recording=true;onSound?.invoke("rec_start");started=SystemClock.elapsedRealtime();inFlight.set(false);status(tr("● 録画中（最大15秒・無音）"))
        worker.execute{try{encoder=SilentEncoder(temp("mp4"),x,y)}catch(e:Exception){handler.post{if(recording&&generation==token){generation++;handler.removeCallbacks(tick);finish(tr("動画エンコーダー利用不可"))}}}}
        handler.post(tick)
    }
    private val tick:Runnable=object:Runnable{override fun run(){
        if(!recording)return
        val elapsed=SystemClock.elapsedRealtime()-started
        if(elapsed>=15000){stop();return}
        val token=generation
        if(inFlight.compareAndSet(false,true)){
            obtain(width,height){image->
                if(closing||!recording||generation!=token){image?.recycle();return@obtain}
                if(image==null){inFlight.set(false);return@obtain}
                worker.execute{try{encoder?.frame(image,elapsed*1000)}catch(e:Exception){encoder?.abort();encoder=null;handler.post{if(recording&&generation==token){generation++;handler.removeCallbacks(tick);finish(tr("録画に失敗しました"))}}}finally{image.recycle();inFlight.set(false)}}
            }
        }
        handler.postDelayed(this,67)
    }}
    fun stop(){
        if(pendingPhoto){pendingPhoto=false;generation++;finish(tr("撮影を中止しました"))}
        if(!recording)return
        recording=false;generation++;handler.removeCallbacks(tick);onSound?.invoke("rec_stop");status(tr("動画を保存中"))
        worker.execute{val e=encoder;encoder=null;try{checkNotNull(e);val f=e.finish();publish(f,"video/mp4")}catch(ex:Exception){e?.abort();handler.post{onHaptic?.invoke(HapticCore.Event.FAILED);finish(tr("動画生成に失敗しました"))}}}
    }
    fun resume(){active=true;launchLegacy()}
    fun pause(){active=false;stop()}
    fun close(){closing=true;stop();pending?.delete();pending=null;worker.shutdown()}
    private fun temp(ext:String)=File(activity.cacheDir,"magic-${UUID.randomUUID()}.$ext")
    private fun publish(file:File,mime:String){
        if(Build.VERSION.SDK_INT>=29){val video=mime.startsWith("video");val collection=if(video)MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            val values=ContentValues().apply{put(MediaStore.MediaColumns.DISPLAY_NAME,"BLOW-MAGIC-${System.currentTimeMillis()}.${if(video)"mp4" else "jpg"}");put(MediaStore.MediaColumns.MIME_TYPE,mime);put(MediaStore.MediaColumns.RELATIVE_PATH,if(video)"Movies/BlowMagic" else "Pictures/BlowMagic");put(MediaStore.MediaColumns.IS_PENDING,1)}
            val resolver=activity.contentResolver;var uri:android.net.Uri?=null
            try{uri=checkNotNull(resolver.insert(collection,values));resolver.openOutputStream(uri)?.use{out->file.inputStream().use{it.copyTo(out)}}?:error("output");check(resolver.update(uri,ContentValues().apply{put(MediaStore.MediaColumns.IS_PENDING,0)},null,null)>0);val saved=uri;handler.post{lastShareUri=saved;lastShareMime=mime;onHaptic?.invoke(HapticCore.Event.SAVED);finish(tr("端末に保存しました"))}}catch(e:Exception){uri?.let{runCatching{resolver.delete(it,null,null)}};handler.post{onHaptic?.invoke(HapticCore.Event.FAILED);finish(tr("保存に失敗しました"))}}finally{file.delete()}
        }else handler.post{if(closing){file.delete();return@post};pending=file;pendingMime=mime;launchLegacy()}
    }
    private fun launchLegacy(){val file=pending?:return;if(!active||pickerOpen||closing)return;pickerOpen=true;try{if(pendingMime.startsWith("video"))createVideo.launch("BLOW-MAGIC.mp4")else create.launch("BLOW-MAGIC.jpg")}catch(e:Exception){pickerOpen=false;pending=null;file.delete();finish(tr("保存先を開けません"))}}
    private fun completeLegacy(uri:android.net.Uri?){pickerOpen=false;val file=pending?:return;pending=null;if(uri==null){file.delete();finish(tr("保存をキャンセルしました"));return};worker.execute{try{activity.contentResolver.openOutputStream(uri)?.use{out->file.inputStream().use{it.copyTo(out)}}?:error("output");val mime=pendingMime;handler.post{lastShareUri=uri;lastShareMime=mime;onHaptic?.invoke(HapticCore.Event.SAVED);finish(tr("選択した場所に保存しました"))}}catch(e:Exception){handler.post{onHaptic?.invoke(HapticCore.Event.FAILED);finish(tr("保存に失敗しました"))}}finally{file.delete()}}}
}

private class SilentEncoder(val file:File,private val w:Int,private val h:Int){
    private val codec=MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);private var muxer:MediaMuxer?=null;private var track=-1;private var frames=0;private var samples=0;private var lastPts=-1L;private var released=false;private val info=MediaCodec.BufferInfo();private val pixels=IntArray(w*h)
    init{try{val format=MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC,w,h).apply{setInteger(MediaFormat.KEY_COLOR_FORMAT,MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);setInteger(MediaFormat.KEY_BIT_RATE,1600000);setInteger(MediaFormat.KEY_FRAME_RATE,15);setInteger(MediaFormat.KEY_I_FRAME_INTERVAL,1)};codec.configure(format,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE);codec.start();muxer=MediaMuxer(file.absolutePath,MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)}catch(e:Exception){abort();throw e}}
    fun frame(b:Bitmap,pts:Long){drain(false);val index=codec.dequeueInputBuffer(5000);if(index<0)return;val image=checkNotNull(codec.getInputImage(index));b.getPixels(pixels,0,w,0,0,w,h)
        val yuv=MediaMath.i420(pixels,w,h);for(i in 0..2){val p=image.planes[i];val pw=if(i==0)w else w/2;val ph=if(i==0)h else h/2;val offset=if(i==0)0 else w*h+(i-1)*w*h/4;val buf=p.buffer;val start=buf.position();for(y in 0 until ph)for(x in 0 until pw)buf.put(start+y*p.rowStride+x*p.pixelStride,yuv[offset+y*pw+x])}
        val time=max(lastPts+1,pts);codec.queueInputBuffer(index,0,w*h*3/2,time,0);lastPts=time;frames++;drain(false)
    }
    private fun drain(end:Boolean):Boolean {while(true){val index=codec.dequeueOutputBuffer(info,if(end)10000 else 0);when{index==MediaCodec.INFO_TRY_AGAIN_LATER->return false;index==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED->{check(track<0);track=checkNotNull(muxer).addTrack(codec.outputFormat);muxer!!.start()};index>=0->{val buffer=checkNotNull(codec.getOutputBuffer(index));if(info.size>0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG==0){check(track>=0);buffer.position(info.offset);buffer.limit(info.offset+info.size);muxer!!.writeSampleData(track,buffer,info);samples++};val eos=info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM!=0;codec.releaseOutputBuffer(index,false);if(eos)return true}}}}
    fun finish():File {check(frames>0);val deadline=SystemClock.elapsedRealtime()+4000;var queued=false;while(SystemClock.elapsedRealtime()<deadline&&!queued){drain(false);val index=codec.dequeueInputBuffer(10000);if(index>=0){codec.queueInputBuffer(index,0,0,lastPts+66667,MediaCodec.BUFFER_FLAG_END_OF_STREAM);queued=true}};check(queued);var eos=false;while(SystemClock.elapsedRealtime()<deadline&&!eos)eos=drain(true);check(eos&&samples>0&&track>=0);muxer!!.stop();release();return file}
    private fun release(){if(released)return;released=true;runCatching{codec.stop()};runCatching{codec.release()};runCatching{muxer?.release()};muxer=null}
    fun abort(){release();file.delete()}
}

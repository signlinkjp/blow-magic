package jp.signlink.blowmagic
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.AudioFocusRequest
import android.media.SoundPool
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import kotlin.math.*

// SoundPool approach adapted from supplied kit. Main-thread playback, volatile input gate.
internal class MagicAudio(private val context:Context){
    companion object{
        val casts=listOf("magic_wind_cast","magic_bubble_cast","magic_fire_cast","magic_ice_cast","magic_water_cast","magic_petals_cast")
        val names=casts+listOf("magic_fire_loop","magic_wind_loop","creature_dragon_roar","creature_trex_roar","ui_shutter","rec_start","rec_stop","ui_switch_camera","ui_tap")
    }
    private val attrs=AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
    private val pool=SoundPool.Builder().setMaxStreams(6).setAudioAttributes(attrs).build()
    private val manager=context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val handler=Handler(Looper.getMainLooper())
    private val ids=mutableMapOf<String,Int>()
    private val loaded=mutableSetOf<Int>()
    private val streams=mutableMapOf<String,Int>()
    private val castStreams=mutableSetOf<String>()
    private val jobs=mutableMapOf<String,Runnable>()
    private var active=false;private var released=false;private var mic=true;private var focused=false;private var focusLost=false
    private var firing=false;private var wasTouch=false;private var lastEffect=0;private var lastKind=0;private var strongest=0f
    private var lastCue=-10000L;private var lastRoar=-10000L
    @Volatile private var until=0L
    @Volatile private var held=false
    private val focus=AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK).setAudioAttributes(attrs).setOnAudioFocusChangeListener({change->
        focused=change==AudioManager.AUDIOFOCUS_GAIN;focusLost=!focused
        if(!focused){cancelCast();stopAll()}
    },handler).build()
    private val durations=mapOf("magic_wind_cast" to 1800L,"magic_bubble_cast" to 1350L,"magic_fire_cast" to 1700L,"magic_ice_cast" to 1200L,"magic_water_cast" to 1250L,"magic_petals_cast" to 1500L,"magic_fire_loop" to 1720L,"magic_wind_loop" to 2100L,"creature_dragon_roar" to 2100L,"creature_trex_roar" to 1850L,"ui_shutter" to 260L,"rec_start" to 220L,"rec_stop" to 220L,"ui_switch_camera" to 280L,"ui_tap" to 90L)
    private fun enabled()=MagicPreferences.store(context).getBoolean("sfx",true)
    private fun volume()=MagicPreferences.store(context).getFloat("volume",.6f).coerceIn(0f,1f)
    init{
        pool.setOnLoadCompleteListener{_,id,status->if(status==0)handler.post{if(!released)loaded.add(id)}}
        for(name in names){val res=context.resources.getIdentifier(name,"raw",context.packageName);if(res!=0)ids[name]=pool.load(context,res,1)}
    }
    fun start(micEnabled:Boolean){if(released)return;active=true;mic=micEnabled;focusLost=false}
    fun setMic(value:Boolean){if(mic!=value){cancelCast();stopAll();mic=value}}
    fun blocksMic()=held||SystemClock.elapsedRealtime()<until
    private fun gate(ms:Long){until=max(until,SystemClock.elapsedRealtime()+ms)}
    private fun play(name:String,strength:Float,loop:Boolean=false,limit:Long?=null,cast:Boolean=false){
        if(!active||released||focusLost||!enabled()||volume()<=0)return
        val id=ids[name]?:return;if(id !in loaded)return
        if(!focused){focused=manager.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;if(!focused)return}
        stop(name);val v=(volume()*strength).coerceIn(0f,1f)
        if(mic&&!held)gate((limit?:durations.getOrDefault(name,2200L))+200)
        val stream=pool.play(id,v,v,1,if(loop)-1 else 0,1f);if(stream==0)return
        streams[name]=stream;if(cast)castStreams.add(name)
        if(limit!=null){val job=Runnable{stop(name)};jobs[name]=job;handler.postDelayed(job,limit)}
    }
    private fun stop(name:String){jobs.remove(name)?.let{handler.removeCallbacks(it)};streams.remove(name)?.let{pool.stop(it)};castStreams.remove(name)}
    private fun stopAll(){for(name in streams.keys.toList())stop(name)}
    fun cancelCast(){val had=firing||wasTouch||castStreams.isNotEmpty();for(name in castStreams.toList())stop(name);firing=false;wasTouch=false;strongest=0f;held=false;if(had)gate(200)}
    fun pause(){cancelCast();stopAll();active=false;manager.abandonAudioFocusRequest(focus);focused=false}
    fun release(){if(released)return;pause();released=true;pool.release()}
    fun ui(name:String){if(!active||!enabled()||volume()<=0)return;cancelCast();play(name,.55f)}
    fun update(effect:Int,kind:Int,power:Float,touch:Boolean,ready:Boolean){
        if(!active||released)return
        if(!ready||!enabled()||volume()<=0||focusLost||effect !in casts.indices){cancelCast();return}
        if(firing&&(lastEffect!=effect||lastKind!=kind||wasTouch!=touch))cancelCast()
        val activePower=power>(if(firing).05f else .10f);val now=SystemClock.elapsedRealtime()
        if(activePower){
            if(!firing){
                firing=true;wasTouch=touch;lastEffect=effect;lastKind=kind;strongest=power
                if(touch||!mic){
                    if(mic)held=true
                    // No.026-C: reserve peak headroom when cast, loop and roar overlap.
                    val layered=effect==0||effect==2||kind>0
                    play(casts[effect],(.4f+.6f*power)*(if(layered).50f else 1f),cast=true)
                    if(effect==0||effect==2)play(if(effect==0)"magic_wind_loop" else "magic_fire_loop",power*.25f,loop=true,cast=true)
                    if(kind>0&&now-lastRoar>4000){lastRoar=now;play(if(kind==1)"creature_dragon_roar" else "creature_trex_roar",.25f,cast=true)}
                }
            }
            strongest=max(strongest,power)
            if(touch||!mic){val v=volume()*(if(power.isFinite())power.coerceIn(0f,1f) else 0f)*.25f;streams["magic_wind_loop"]?.let{pool.setVolume(it,v,v)};streams["magic_fire_loop"]?.let{pool.setVolume(it,v,v)}}
        }else if(firing){
            val cue=mic&&!wasTouch&&now-lastCue>500;val selected=lastEffect;val strength=strongest
            cancelCast();if(cue){lastCue=now;play(casts[selected],.4f+.6f*strength,limit=300,cast=true)}
        }
    }
}

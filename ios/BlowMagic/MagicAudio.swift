import AVFoundation
import Foundation

// AVAudioPlayer approach adapted from the supplied kit. Main-thread owner.
//
// No.031: playback only. The app no longer opens the microphone, so the sound here is always the
// speaker's (the cast, the roar, the loop under a held spell). It is mixed with whatever is
// already playing and keeps playing when the ring switch is silent, the way a camera app's own
// sound does.
final class MagicAudio {
    static let casts=["magic_wind_cast","magic_bubble_cast","magic_fire_cast","magic_ice_cast","magic_water_cast","magic_petals_cast"]
    private var mode:String?=nil
    private var players:[String:AVAudioPlayer]=[:]
    private var castPlayers=Set<String>()
    private var jobs:[String:DispatchWorkItem]=[:]
    private var firing=false
    private var lastEffect=0,lastKind=0
    private var strongest:Float=0
    private var lastRoar = -10.0
    private var observer:NSObjectProtocol?
    private var interrupted=false
    private var enabled:Bool{UserDefaults.standard.object(forKey:"magic.sfx") as? Bool ?? true}
    private var volume:Float{Float(UserDefaults.standard.object(forKey:"magic.volume") as? Double ?? 0.6).audioUnit}
    init(){
        observer=NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main){[weak self] note in
            guard let self=self,let raw=note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,let type=AVAudioSession.InterruptionType(rawValue:raw)else{return}
            self.interrupted=(type == .began);self.cancelCast();self.stopPlayers()
            // No.025: a finished interruption has to release the mute. Only `stop()` cleared this
            // flag before, so after one phone call every later cast stayed silent until the
            // player left LIVE MAGIC and came back.
            if type == .ended { self.interrupted=false }
        }
    }
    deinit{if let observer {NotificationCenter.default.removeObserver(observer)}}
    func start(_ value:String){
        stop();mode=value
        try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.default,options:[.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    private func player(_ name:String)->AVAudioPlayer?{
        if let p=players[name]{return p}
        guard let url=Bundle.main.url(forResource:name,withExtension:"wav",subdirectory:"audio"),let p=try? AVAudioPlayer(contentsOf:url)else{return nil}
        p.prepareToPlay();players[name]=p;return p
    }
    private func play(_ name:String,strength:Float,loop:Bool=false,limit:Double?=nil,cast:Bool=false){
        guard mode != nil,enabled,!interrupted,volume>0,let p=player(name)else{return}
        jobs.removeValue(forKey:name)?.cancel();p.stop();p.currentTime=0;p.numberOfLoops=loop ? -1:0;p.volume=volume*strength.audioUnit
        if p.play(){
            if cast{castPlayers.insert(name)}
            if let limit{
                let job=DispatchWorkItem{[weak p] in p?.stop()}
                jobs[name]=job;DispatchQueue.main.asyncAfter(deadline:.now()+limit,execute:job)
            }
        }
    }
    private func stopPlayers(){jobs.values.forEach{$0.cancel()};jobs.removeAll();players.values.forEach{$0.stop()};castPlayers.removeAll()}
    func cancel(mode requested:String){if mode==requested{cancelCast()}}
    func cancelCast(){
        for name in castPlayers{jobs.removeValue(forKey:name)?.cancel();players[name]?.stop()}
        castPlayers.removeAll();firing=false;strongest=0
    }
    func stop(){
        cancelCast();stopPlayers();mode=nil;interrupted=false
        // Nothing plays outside a screen, so the session is released for other apps.
        try? AVAudioSession.sharedInstance().setActive(false,options:[.notifyOthersOnDeactivation])
    }
    func ui(_ name:String){guard mode != nil,enabled,volume>0 else{return};cancelCast();play(name,strength:0.55)}
    /// No.031: a cast is a held button or an open mouth; both arrive here as `power` going above
    /// the start level, so the sound follows the spell instead of the input that started it.
    func update(mode requested:String,effect:Int,kind:Int,power:Float,ready:Bool){
        guard mode==requested else{return}
        guard ready,enabled,!interrupted,volume>0,Self.casts.indices.contains(effect)else{cancelCast();return}
        if firing && (lastEffect != effect || lastKind != kind){cancelCast()}
        let active=power>(firing ? 0.05:0.10),now=ProcessInfo.processInfo.systemUptime
        if active{
            if !firing{
                firing=true;lastEffect=effect;lastKind=kind;strongest=power
                // No.026-C: reserve peak headroom when cast, loop and roar overlap.
                let layered = effect==0 || effect==2 || kind>0
                play(Self.casts[effect],strength:(0.4+0.6*power)*(layered ? 0.50 : 1),cast:true)
                if effect==0 || effect==2{play(effect==0 ? "magic_wind_loop":"magic_fire_loop",strength:power*0.25,loop:true,cast:true)}
                if kind>0 && now-lastRoar>4{lastRoar=now;play(kind==1 ? "creature_dragon_roar":"creature_trex_roar",strength:0.25,cast:true)}
            }
            strongest=max(strongest,power)
            players["magic_wind_loop"]?.volume=volume*power.audioUnit*0.25
            players["magic_fire_loop"]?.volume=volume*power.audioUnit*0.25
        }else if firing{
            cancelCast()
        }
    }
}
private extension Float{var audioUnit:Float{isFinite ? min(1,max(0,self)):0}}

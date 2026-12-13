import AVFoundation
import Foundation

// AVAudioPlayer approach adapted from the supplied kit. Main-thread owner.
final class MagicAudio {
    static let casts=["magic_wind_cast","magic_bubble_cast","magic_fire_cast","magic_ice_cast","magic_water_cast","magic_petals_cast"]
    private var mode:String?=nil
    private var mic=true
    private var players:[String:AVAudioPlayer]=[:]
    private var castPlayers=Set<String>()
    private var jobs:[String:DispatchWorkItem]=[:]
    private var firing=false,wasTouch=false
    private var lastEffect=0,lastKind=0
    private var strongest:Float=0
    private var lastCue = -10.0,lastRoar = -10.0
    private let lock=NSLock()
    private var until=0.0,held=false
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
    func start(_ value:String,mic:Bool){stop();mode=value;self.mic=mic;if !mic{try? AVAudioSession.sharedInstance().setCategory(.ambient,mode:.default);try? AVAudioSession.sharedInstance().setActive(true)}}
    func setMic(_ value:Bool){if mic != value {cancelCast();stopPlayers();mic=value}}
    func blocksMic()->Bool{lock.lock();defer{lock.unlock()};return held || ProcessInfo.processInfo.systemUptime<until}
    private func gate(_ seconds:Double){lock.lock();until=max(until,ProcessInfo.processInfo.systemUptime+seconds);lock.unlock()}
    private func hold(_ value:Bool){lock.lock();held=value;if !value{until=max(until,ProcessInfo.processInfo.systemUptime+0.2)};lock.unlock()}
    private func player(_ name:String)->AVAudioPlayer?{
        if let p=players[name]{return p}
        guard let url=Bundle.main.url(forResource:name,withExtension:"wav",subdirectory:"audio"),let p=try? AVAudioPlayer(contentsOf:url)else{return nil}
        p.prepareToPlay();players[name]=p;return p
    }
    private func play(_ name:String,strength:Float,loop:Bool=false,limit:Double?=nil,cast:Bool=false){
        guard mode != nil,enabled,!interrupted,volume>0,let p=player(name)else{return}
        jobs.removeValue(forKey:name)?.cancel();p.stop();p.currentTime=0;p.numberOfLoops=loop ? -1:0;p.volume=volume*strength.audioUnit
        if mic && !held{gate((limit ?? p.duration)+0.2)}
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
        let had=firing || wasTouch || !castPlayers.isEmpty
        for name in castPlayers{jobs.removeValue(forKey:name)?.cancel();players[name]?.stop()}
        castPlayers.removeAll();firing=false;wasTouch=false;strongest=0
        if had{hold(false)}
    }
    func stop(){cancelCast();stopPlayers();mode=nil;interrupted=false}
    func ui(_ name:String){guard mode != nil,enabled,volume>0 else{return};cancelCast();play(name,strength:0.55)}
    func update(mode requested:String,effect:Int,kind:Int,power:Float,touch:Bool,ready:Bool){
        guard mode==requested else{return}
        guard ready,enabled,!interrupted,volume>0,Self.casts.indices.contains(effect)else{cancelCast();return}
        if firing && (lastEffect != effect || lastKind != kind || wasTouch != touch){cancelCast()}
        let active=power>(firing ? 0.05:0.10),now=ProcessInfo.processInfo.systemUptime
        if active{
            if !firing{
                firing=true;wasTouch=touch;lastEffect=effect;lastKind=kind;strongest=power
                if touch || !mic{
                    if mic{hold(true)}
                    // No.026-C: reserve peak headroom when cast, loop and roar overlap.
                    let layered = effect==0 || effect==2 || kind>0
                    play(Self.casts[effect],strength:(0.4+0.6*power)*(layered ? 0.50 : 1),cast:true)
                    if effect==0 || effect==2{play(effect==0 ? "magic_wind_loop":"magic_fire_loop",strength:power*0.25,loop:true,cast:true)}
                    if kind>0 && now-lastRoar>4{lastRoar=now;play(kind==1 ? "creature_dragon_roar":"creature_trex_roar",strength:0.25,cast:true)}
                }
            }
            strongest=max(strongest,power)
            if touch || !mic{players["magic_wind_loop"]?.volume=volume*power.audioUnit*0.25;players["magic_fire_loop"]?.volume=volume*power.audioUnit*0.25}
        }else if firing{
            let cue=mic && !wasTouch && now-lastCue>0.5,selected=lastEffect,strength=strongest
            cancelCast()
            // Listen during breath; short release cue avoids speaker-induced continuous casting.
            if cue{lastCue=now;play(Self.casts[selected],strength:0.4+0.6*strength,limit:0.30,cast:true)}
        }
    }
}
private extension Float{var audioUnit:Float{isFinite ? min(1,max(0,self)):0}}

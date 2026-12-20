import AVFoundation
import Foundation

// AVAudioPlayer approach adapted from the supplied kit. Main-thread owner.
//
// No.031: playback only. The app no longer opens the microphone for breath detection, so the
// sound here is always the speaker's (the cast, the roar, the loop under a held spell). It is
// mixed with whatever is already playing and keeps playing when the ring switch is silent, the
// way a camera app's own sound does.
//
// No.032 (ported from No.027): while a video is recording, one AVAudioEngine backs both the
// effect playback and the microphone recording. The same cues are scheduled on AVAudioPlayerNodes
// connected to the engine's main mixer, so the very signal that reaches the speaker can be tapped
// from that mixer and mixed with the microphone input into the video's AAC track (RecordingAudio).
// Outside a recording the effects still play through AVAudioPlayer with the same timing and
// gating rules as before. The microphone is opened only while a recording is in progress.
final class MagicAudio {
    static let casts=["magic_wind_cast","magic_bubble_cast","magic_fire_cast","magic_ice_cast","magic_water_cast","magic_petals_cast"]
    let engine=AVAudioEngine()
    private var mode:String?=nil
    private var players:[String:AVAudioPlayer]=[:]
    private var nodes:[String:AVAudioPlayerNode]=[:]
    private var buffers:[String:AVAudioPCMBuffer]=[:]
    private var lengths:[String:Double]=[:]
    private var castPlayers=Set<String>()
    private var jobs:[String:DispatchWorkItem]=[:]
    private var firing=false
    private var lastEffect=0,lastKind=0
    private var strongest:Float=0
    private var lastRoar = -10.0
    private var observer:NSObjectProtocol?
    private var interrupted=false
    private var recorder:RecordingAudio?
    private var recordingMicHandler:((AVAudioPCMBuffer,AVAudioTime)->Void)?
    private var inputTapInstalled=false
    private let tapLock=NSLock()
    private let tapQueue=DispatchQueue(label:"magic.audio.taps")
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
            if type == .ended, self.recorder != nil, !self.engine.isRunning { try? self.engine.start() }
        }
    }
    deinit{if let observer {NotificationCenter.default.removeObserver(observer)}}
    func start(_ value:String){
        stop();mode=value
        try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.default,options:[.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    // MARK: Voices (AVAudioPlayer outside recording, AVAudioPlayerNode while recording)

    private func player(_ name:String)->AVAudioPlayer?{
        if let p=players[name]{return p}
        guard let url=Bundle.main.url(forResource:name,withExtension:"wav",subdirectory:"audio"),let p=try? AVAudioPlayer(contentsOf:url)else{return nil}
        p.prepareToPlay();players[name]=p;lengths[name]=p.duration;return p
    }
    /// The engine copy of a sound effect, decoded on first use while recording.
    private func soundBuffer(_ name:String)->AVAudioPCMBuffer?{
        if let b=buffers[name]{return b}
        guard let url=Bundle.main.url(forResource:name,withExtension:"wav",subdirectory:"audio"),let file=try? AVAudioFile(forReading:url),
              let b=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length))else{return nil}
        do{try file.read(into:b)}catch{return nil}
        buffers[name]=b;lengths[name]=Double(b.frameLength)/b.format.sampleRate
        return b
    }
    private func duration(_ name:String)->Double?{
        if let d=lengths[name]{return d}
        if recorder != nil{_=soundBuffer(name)}else{_=player(name)}
        return lengths[name]
    }
    private func node(_ name:String)->AVAudioPlayerNode?{
        if let n=nodes[name]{return n}
        guard let b=soundBuffer(name)else{return nil}
        let n=AVAudioPlayerNode()
        engine.attach(n);engine.connect(n,to:engine.mainMixerNode,format:b.format)
        nodes[name]=n;return n
    }
    private func play(_ name:String,strength:Float,loop:Bool=false,limit:Double?=nil,cast:Bool=false){
        guard mode != nil,enabled,!interrupted,volume>0,duration(name) != nil else{return}
        jobs.removeValue(forKey:name)?.cancel()
        let gain=volume*strength.audioUnit
        if recorder != nil {
            players[name]?.stop()
            guard let b=soundBuffer(name),let n=node(name)else{return}
            n.stop();n.volume=gain
            n.scheduleBuffer(b,at:nil,options:loop ? AVAudioPlayerNodeBufferOptions.loops : [],completionHandler:nil)
            if !engine.isRunning{try? engine.start()}
            n.play()
            if cast{castPlayers.insert(name)}
            if let limit{scheduleStop(name,after:limit)}
            return
        }
        guard let p=player(name)else{return}
        p.stop();p.currentTime=0;p.numberOfLoops=loop ? -1:0;p.volume=gain
        if p.play(){
            if cast{castPlayers.insert(name)}
            if let limit{scheduleStop(name,after:limit)}
        }
    }
    private func scheduleStop(_ name:String,after seconds:Double){
        let job=DispatchWorkItem{[weak self] in self?.stopVoice(name)}
        jobs[name]=job;DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:job)
    }
    private func stopVoice(_ name:String){
        players[name]?.stop();nodes[name]?.stop()
    }
    private func stopPlayers(){
        jobs.values.forEach{$0.cancel()};jobs.removeAll()
        players.values.forEach{$0.stop()};nodes.values.forEach{$0.stop()}
        castPlayers.removeAll()
    }
    func cancel(mode requested:String){if mode==requested{cancelCast()}}
    func cancelCast(){
        for name in castPlayers{jobs.removeValue(forKey:name)?.cancel();stopVoice(name)}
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
            let loopGain=volume*power.audioUnit*0.25
            players["magic_wind_loop"]?.volume=loopGain;players["magic_fire_loop"]?.volume=loopGain
            nodes["magic_wind_loop"]?.volume=loopGain;nodes["magic_fire_loop"]?.volume=loopGain
        }else if firing{
            cancelCast()
        }
    }

    // MARK: Microphone capture and recording (No.032, ported from No.027)

    var isRecordingAudio:Bool{recorder != nil}

    private func configureRecordingSession() throws {
        let session=AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord,mode:.videoRecording,options:[.defaultToSpeaker,.allowBluetoothHFP])
        try session.setActive(true)
    }

    /// Puts the audio session back the way the screen expects after a recording: an open screen
    /// returns to `.playback` for the effect player, a closed screen deactivates the session.
    private func restoreSession(){
        let session=AVAudioSession.sharedInstance()
        engine.stop()
        if mode != nil{
            try? session.setCategory(.playback,mode:.default,options:[.mixWithOthers])
            try? session.setActive(true)
        }else{
            try? session.setActive(false,options:[.notifyOthersOnDeactivation])
        }
    }

    /// Main thread (MagicMedia.start). Routes the effects through the engine and starts the
    /// capture pipeline. Returns false when the engine cannot run, so the caller records video
    /// only exactly as before.
    func beginRecording(started:TimeInterval,emit:@escaping (RecordingAudioChunk)->Void)->Bool{
        guard recorder == nil else{return false}
        stopPlayers()
        let rec=RecordingAudio(engine:engine,started:started,emit:emit)
        recorder=rec
        do{
            try configureRecordingSession()
            engine.prepare()
            if !engine.isRunning{try engine.start()}
        }catch{
            recorder=nil;rec.abort();restoreSession()
            return false
        }
        if !rec.installSfxTap(){
            DispatchQueue.main.asyncAfter(deadline:.now()+0.15){[weak self,weak rec] in
                guard let self,let rec,self.recorder === rec else{return}
                _=rec.installSfxTap()
            }
        }
        switch MagicAudio.microphonePermission(){
        case .granted: attachRecordingMic(rec)
        case .undetermined:
            MagicAudio.requestMicrophonePermission{[weak self,weak rec] granted in
                guard let self,let rec,self.recorder === rec else{return}
                if granted{self.attachRecordingMic(rec)}
            }
        case .denied: break
        }
        return true
    }

    /// The microphone is recorded whenever the permission is granted; with permission denied the
    /// recording simply keeps capturing the effects only.
    private func attachRecordingMic(_ rec:RecordingAudio){
        rec.setMicEnabled(true)
        tapLock.lock()
        recordingMicHandler={[weak rec] buffer,time in rec?.pushMic(buffer,time:time)}
        tapLock.unlock()
        updateInputTap()
        if !engine.isRunning{engine.prepare();try? engine.start()}
    }

    /// Main thread. Flushes the mixed audio after the video has stopped; `completion` runs after
    /// every chunk has been handed to the emitter.
    func endRecording(completion:@escaping ()->Void){
        guard let rec=recorder else{completion();return}
        recorder=nil
        tapLock.lock();recordingMicHandler=nil;tapLock.unlock()
        rec.stop{[weak self] in
            DispatchQueue.main.async{
                guard let self else{completion();return}
                self.updateInputTap()
                self.nodes.values.forEach{$0.stop()}
                self.restoreSession()
                completion()
            }
        }
    }

    /// Any queue. Drops an in-flight recording after an error without emitting more audio.
    func cancelRecording(){
        guard let rec=recorder else{return}
        recorder=nil
        tapLock.lock();recordingMicHandler=nil;tapLock.unlock()
        rec.abort()
        DispatchQueue.main.async{[weak self] in self?.updateInputTap();self?.restoreSession()}
    }

    /// Installs or removes the single microphone tap on the shared engine. The tap forwards only
    /// to an active recording; the input node is never connected to the mixer or the output.
    private func updateInputTap(){
        tapQueue.sync{
            tapLock.lock()
            let wants=recordingMicHandler != nil
            let installed=inputTapInstalled
            tapLock.unlock()
            if wants && !installed{
                let node=engine.inputNode
                let format=node.outputFormat(forBus:0)
                guard format.sampleRate>0,format.channelCount>0 else{return}
                node.installTap(onBus:0,bufferSize:1024,format:format){[weak self] buffer,time in
                    guard let self else{return}
                    self.tapLock.lock();let rec=self.recordingMicHandler;self.tapLock.unlock()
                    rec?(buffer,time)
                }
                tapLock.lock();inputTapInstalled=true;tapLock.unlock()
            }else if !wants && installed{
                engine.inputNode.removeTap(onBus:0)
                tapLock.lock();inputTapInstalled=false;tapLock.unlock()
            }
        }
    }

    private enum MicrophonePermission{case granted,denied,undetermined}

    private static func microphonePermission()->MicrophonePermission{
        if #available(iOS 17.0,*){
            switch AVAudioApplication.shared.recordPermission{
            case .granted: return .granted
            case .denied: return .denied
            default: return .undetermined
            }
        }else{
            switch AVAudioSession.sharedInstance().recordPermission{
            case .granted: return .granted
            case .denied: return .denied
            default: return .undetermined
            }
        }
    }

    private static func requestMicrophonePermission(_ completion:@escaping (Bool)->Void){
        if #available(iOS 17.0,*){
            AVAudioApplication.requestRecordPermission{ granted in DispatchQueue.main.async{completion(granted)} }
        }else{
            AVAudioSession.sharedInstance().requestRecordPermission{ granted in DispatchQueue.main.async{completion(granted)} }
        }
    }
}
private extension Float{var audioUnit:Float{isFinite ? min(1,max(0,self)):0}}

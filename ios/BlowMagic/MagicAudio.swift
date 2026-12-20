import AVFoundation
import Foundation

// No.027: one AVAudioEngine now backs both the microphone (breath detection and the recorded
// voice) and, while a video is recording, the effect playback itself. Outside a recording the
// effects still play through AVAudioPlayer with the same timing and gating rules as before.
// During a recording the same cues are scheduled on AVAudioPlayerNodes connected to the engine's
// main mixer, so the very signal that reaches the speaker can be tapped from that mixer and mixed
// with the microphone input into the video's AAC track (RecordingAudio). Main-thread owner.
final class MagicAudio {
    static let casts=["magic_wind_cast","magic_bubble_cast","magic_fire_cast","magic_ice_cast","magic_water_cast","magic_petals_cast"]
    let engine=AVAudioEngine()
    private var mode:String?=nil
    private var mic=true
    private var players:[String:AVAudioPlayer]=[:]
    private var nodes:[String:AVAudioPlayerNode]=[:]
    private var buffers:[String:AVAudioPCMBuffer]=[:]
    private var lengths:[String:Double]=[:]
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
    private var recorder:RecordingAudio?
    private var breathHandler:((AVAudioPCMBuffer,AVAudioTime)->Void)?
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
    func start(_ value:String,mic:Bool){stop();mode=value;self.mic=mic;if !mic{try? AVAudioSession.sharedInstance().setCategory(.ambient,mode:.default);try? AVAudioSession.sharedInstance().setActive(true)}}
    func setMic(_ value:Bool){if mic != value {cancelCast();stopPlayers();mic=value}}
    func blocksMic()->Bool{lock.lock();defer{lock.unlock()};return held || ProcessInfo.processInfo.systemUptime<until}
    private func gate(_ seconds:Double){lock.lock();until=max(until,ProcessInfo.processInfo.systemUptime+seconds);lock.unlock()}
    private func hold(_ value:Bool){lock.lock();held=value;if !value{until=max(until,ProcessInfo.processInfo.systemUptime+0.2)};lock.unlock()}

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
        guard mode != nil,enabled,!interrupted,volume>0,let length=duration(name)else{return}
        jobs.removeValue(forKey:name)?.cancel()
        let gain=volume*strength.audioUnit
        if recorder != nil {
            players[name]?.stop()
            guard let b=soundBuffer(name),let n=node(name)else{return}
            n.stop();n.volume=gain
            n.scheduleBuffer(b,at:nil,options:loop ? AVAudioPlayerNodeBufferOptions.loops : [],completionHandler:nil)
            if !engine.isRunning{try? engine.start()}
            n.play()
            if mic && !held{gate((limit ?? length)+0.2)}
            if cast{castPlayers.insert(name)}
            if let limit{scheduleStop(name,after:limit)}
            return
        }
        guard let p=player(name)else{return}
        p.stop();p.currentTime=0;p.numberOfLoops=loop ? -1:0;p.volume=gain
        if mic && !held{gate((limit ?? length)+0.2)}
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
        let had=firing || wasTouch || !castPlayers.isEmpty
        for name in castPlayers{jobs.removeValue(forKey:name)?.cancel();stopVoice(name)}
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
            if touch || !mic{
                let loopGain=volume*power.audioUnit*0.25
                players["magic_wind_loop"]?.volume=loopGain;players["magic_fire_loop"]?.volume=loopGain
                nodes["magic_wind_loop"]?.volume=loopGain;nodes["magic_fire_loop"]?.volume=loopGain
            }
        }else if firing{
            let cue=mic && !wasTouch && now-lastCue>0.5,selected=lastEffect,strength=strongest
            cancelCast()
            // Listen during breath; short release cue avoids speaker-induced continuous casting.
            if cue{lastCue=now;play(Self.casts[selected],strength:0.4+0.6*strength,limit:0.30,cast:true)}
        }
    }

    // MARK: Microphone tap and recording capture (No.027)

    var isRecordingAudio:Bool{recorder != nil}
    var breathTapActive:Bool{tapLock.lock();defer{tapLock.unlock()};return breathHandler != nil}

    /// audioQueue (Capture). Starts the microphone tap and the engine; while a recording is
    /// active the session settings it owns (playAndRecord / videoRecording) are kept.
    func beginBreathCapture(_ handler:@escaping (AVAudioPCMBuffer,AVAudioTime)->Void) throws {
        tapLock.lock();breathHandler=handler;tapLock.unlock()
        if recorder == nil{try configureSession(.measurement)}
        updateInputTap()
        engine.prepare()
        if !engine.isRunning{try engine.start()}
    }

    /// audioQueue (Capture). `keepPlayback` keeps the session alive for the effect player when
    /// the screen is still open with breath detection switched off.
    func endBreathCapture(keepPlayback:Bool){
        tapLock.lock();breathHandler=nil;let micStillWanted=recordingMicHandler != nil;tapLock.unlock()
        if recorder != nil || micStillWanted{return}
        updateInputTap()
        engine.stop()
        let session=AVAudioSession.sharedInstance()
        if keepPlayback{try? session.setCategory(.ambient,mode:.default);try? session.setActive(true)}
        else{try? session.setActive(false,options:.notifyOthersOnDeactivation)}
    }

    private func configureSession(_ mode:AVAudioSession.Mode) throws {
        let session=AVAudioSession.sharedInstance()
        if mode == .videoRecording{
            try session.setCategory(.playAndRecord,mode:.videoRecording,options:[.defaultToSpeaker,.allowBluetoothHFP])
        }else{
            try session.setCategory(.playAndRecord,mode:.measurement,options:[.defaultToSpeaker,.mixWithOthers])
        }
        try session.setActive(true)
    }

    /// Puts the audio session back the way the screen expects after a recording: breath detection
    /// keeps its measurement session, an open screen with the mic off goes back to `.ambient`
    /// playback, and a closed screen deactivates the session.
    private func restoreSession(){
        let session=AVAudioSession.sharedInstance()
        tapLock.lock();let breathing=breathHandler != nil;tapLock.unlock()
        if breathing{
            try? session.setCategory(.playAndRecord,mode:.measurement,options:[.defaultToSpeaker,.mixWithOthers])
            try? session.setActive(true)
            engine.prepare()
            if !engine.isRunning{try? engine.start()}
        }else if mode != nil{
            engine.stop()
            try? session.setCategory(.ambient,mode:.default)
            try? session.setActive(true)
        }else{
            engine.stop()
            try? session.setActive(false,options:.notifyOthersOnDeactivation)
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
            try configureSession(.videoRecording)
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

    /// The microphone is recorded even when breath detection is off; with permission denied the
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

    /// Installs or removes the single microphone tap on the shared engine. The tap forwards to
    /// the breath detector (when enabled) and to the active recording independently.
    private func updateInputTap(){
        tapQueue.sync{
            tapLock.lock()
            let wants=(breathHandler != nil)||(recordingMicHandler != nil)
            let installed=inputTapInstalled
            tapLock.unlock()
            if wants && !installed{
                let node=engine.inputNode
                let format=node.outputFormat(forBus:0)
                guard format.sampleRate>0,format.channelCount>0 else{return}
                node.installTap(onBus:0,bufferSize:1024,format:format){[weak self] buffer,time in
                    guard let self else{return}
                    self.tapLock.lock();let breath=self.breathHandler;let rec=self.recordingMicHandler;self.tapLock.unlock()
                    breath?(buffer,time)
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

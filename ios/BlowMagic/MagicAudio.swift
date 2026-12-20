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
//
// No.033: the recording engine is built for one recording and is never edited while it runs.
// Build 16 armed the engine first (start()), then attached and connected the player nodes,
// installed the mixer and microphone taps and reached the input node while the engine was already
// running (and while the permission prompt could appear). AVAudioEngine reports graph and format
// violations with ObjC NSExceptions, which Swift's try/catch cannot catch, so tapping 動画
// terminated the app on device. Now a brand-new engine is created per recording: the audio
// session is configured first, every effect node is attached and connected while the engine is
// stopped, each tap is installed only after its node reports a valid format, and start() is
// called once at the end. After that the graph is read-only: play() only schedules buffers on
// already connected nodes and never calls attach/connect/installTap/removeTap. Any failure
// returns false (video-only recording) instead of risking an exception, and the microphone is
// only opened after the permission prompt has been answered, never while it is on screen.
final class MagicAudio {
    static let casts=["magic_wind_cast","magic_bubble_cast","magic_fire_cast","magic_ice_cast","magic_water_cast","magic_petals_cast"]
    /// No.033: every bundled effect, connected to the recording engine before it starts.
    static let sounds=["creature_dragon_roar","creature_trex_roar","magic_bubble_cast","magic_fire_cast","magic_fire_loop","magic_ice_cast","magic_petals_cast","magic_water_cast","magic_wind_cast","magic_wind_loop","rec_start","rec_stop","ui_shutter","ui_switch_camera","ui_tap"]
    /// No.033: exists only between beginRecording and the end of that recording (nil otherwise).
    private var engine:AVAudioEngine?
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
    /// No.033: waiting for the microphone permission answer before the engine is created.
    private var pendingRecorder:RecordingAudio?
    private var mixerTapped=false
    private var inputTapped=false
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
            // No.033: restart only the same, already wired graph; play() checks isRunning before
            // touching a player node, so a failed restart stays silent instead of raising.
            if type == .ended, let engine=self.engine, !engine.isRunning { engine.prepare();try? engine.start() }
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
    /// The engine copy of a sound effect, decoded once and reused for every recording.
    private func soundBuffer(_ name:String)->AVAudioPCMBuffer?{
        if let b=buffers[name]{return b}
        guard let url=Bundle.main.url(forResource:name,withExtension:"wav",subdirectory:"audio"),let file=try? AVAudioFile(forReading:url),
              file.length>0,file.length<=AVAudioFramePosition(UInt32.max),file.processingFormat.sampleRate>0,file.processingFormat.channelCount>0,
              let b=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length))else{return nil}
        do{try file.read(into:b)}catch{return nil}
        buffers[name]=b;lengths[name]=Double(b.frameLength)/b.format.sampleRate
        return b
    }
    private func duration(_ name:String)->Double?{
        if let d=lengths[name]{return d}
        if recorder != nil || pendingRecorder != nil{_=soundBuffer(name)}else{_=player(name)}
        return lengths[name]
    }
    private func play(_ name:String,strength:Float,loop:Bool=false,limit:Double?=nil,cast:Bool=false){
        guard mode != nil,enabled,!interrupted,volume>0,duration(name) != nil else{return}
        jobs.removeValue(forKey:name)?.cancel()
        let gain=volume*strength.audioUnit
        // No.033: while a recording runs, schedule on the node that was connected before the
        // engine started. The graph itself is never edited here: if the engine is not running
        // (interruption, failed restart) the sound falls back to AVAudioPlayer instead.
        if recorder != nil,let engine=engine,let b=soundBuffer(name),let n=nodes[name]{
            if !engine.isRunning{engine.prepare();try? engine.start()}
            if engine.isRunning{
                players[name]?.stop()
                n.stop();n.volume=gain
                n.scheduleBuffer(b,at:nil,options:loop ? AVAudioPlayerNodeBufferOptions.loops : [],completionHandler:nil)
                n.play()
                if cast{castPlayers.insert(name)}
                if let limit{scheduleStop(name,after:limit)}
                return
            }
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
        // No.033: a screen that closes mid-recording (or while the permission prompt is up)
        // releases the recording engine and its taps here as well.
        if let rec=recorder ?? pendingRecorder{
            recorder=nil;pendingRecorder=nil;rec.abort()
            if let engine{ stopNodes(); teardown(engine); self.engine=nil }
            nodes.removeAll()
        }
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

    // MARK: Microphone capture and recording (No.032, ported from No.027; hardened in No.033)

    var isRecordingAudio:Bool{recorder != nil || pendingRecorder != nil}

    private func configureRecordingSession() throws {
        let session=AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord,mode:.videoRecording,options:[.defaultToSpeaker,.allowBluetoothHFP])
        try session.setActive(true)
    }

    /// Puts the audio session back the way the screen expects after a recording: an open screen
    /// returns to `.playback` for the effect player, a closed screen deactivates the session.
    private func restoreSession(){
        let session=AVAudioSession.sharedInstance()
        if let engine{ stopNodes(); teardown(engine); self.engine=nil }
        if mode != nil{
            try? session.setCategory(.playback,mode:.default,options:[.mixWithOthers])
            try? session.setActive(true)
        }else{
            try? session.setActive(false,options:[.notifyOthersOnDeactivation])
        }
    }

    private func stopNodes(){ nodes.values.forEach{$0.stop()} }

    /// Main thread. Stops an engine and removes the taps this class installed on it before it was
    /// started. Only called on a stopped engine that was built by `activateRecording`.
    private func teardown(_ engine:AVAudioEngine){
        engine.stop()
        if mixerTapped{ mixerTapped=false; engine.mainMixerNode.removeTap(onBus:0) }
        if inputTapped{ inputTapped=false; engine.inputNode.removeTap(onBus:0) }
    }

    /// Main thread (MagicMedia.start). Routes the effects through a fresh engine wired while
    /// stopped and starts the capture pipeline. Returns false when the engine cannot run, so the
    /// caller records video only exactly as before.
    func beginRecording(started:TimeInterval,emit:@escaping (RecordingAudioChunk)->Void)->Bool{
        guard recorder == nil,pendingRecorder == nil else{return false}
        stopPlayers()
        let rec=RecordingAudio(started:started,emit:emit)
        switch MagicAudio.microphonePermission(){
        case .granted:
            if activateRecording(rec,mic:true){return true}
            rec.abort();restoreSession();return false
        case .denied:
            if activateRecording(rec,mic:false){return true}
            rec.abort();restoreSession();return false
        case .undetermined:
            // No.033: nothing is started while the system permission prompt is up. The answer
            // arrives on the main queue; only then is the graph built and started.
            pendingRecorder=rec
            MagicAudio.requestMicrophonePermission{[weak self,weak rec] granted in
                guard let self,let rec,self.pendingRecorder === rec else{return}
                self.pendingRecorder=nil
                guard !self.activateRecording(rec,mic:granted) else{return}
                // The engine could not start after the microphone was allowed or refused: keep
                // this RecordingAudio as a silent sink so endRecording still flushes one valid
                // chunk and the video is saved (without recorded audio).
                self.recorder=rec
                rec.setMicEnabled(false)
                self.restoreSession()
            }
        }
        return true
    }

    /// Main thread. Wires a brand-new engine completely while it is stopped: session first, then
    /// every effect node attached and connected, then the taps (each only after its node reports
    /// a valid format), then one `start()`. No graph call is ever made on a running engine, so
    /// the AVAudioEngine NSExceptions that ended Build 16 cannot be raised here. Returns false
    /// (and tears the engine down) on any failure.
    private func activateRecording(_ rec:RecordingAudio,mic:Bool)->Bool{
        guard recorder == nil else{return true}
        do{try configureRecordingSession()}catch{return false}
        let engine=AVAudioEngine()
        _=engine.mainMixerNode
        // No.033: create the input node before anything else is wired, so the engine configures
        // itself for input while it is still stopped.
        var input:AVAudioInputNode?=nil
        if mic{ input=engine.inputNode }
        var built:[String:AVAudioPlayerNode]=[:]
        for name in MagicAudio.sounds{
            guard let b=soundBuffer(name) else{continue}
            let n=AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n,to:engine.mainMixerNode,format:b.format)
            built[name]=n
        }
        let mixer=engine.mainMixerNode
        let mixerFormat=mixer.outputFormat(forBus:0)
        guard mixerFormat.sampleRate>0,mixerFormat.channelCount>0 else{return false}
        rec.setMicEnabled(mic)
        if let input{
            let available=input.inputFormat(forBus:0)
            let tapFormat=input.outputFormat(forBus:0)
            if available.sampleRate>0,available.channelCount>0,tapFormat.sampleRate>0,tapFormat.channelCount>0{
                input.installTap(onBus:0,bufferSize:1024,format:tapFormat){[weak rec] buffer,time in rec?.pushMic(buffer,time:time)}
                inputTapped=true
            }else{
                // No usable input (another app or a call holds the microphone): effects only.
                rec.setMicEnabled(false)
            }
        }
        mixer.installTap(onBus:0,bufferSize:1024,format:mixerFormat){[weak rec] buffer,time in rec?.pushSfx(buffer,time:time)}
        mixerTapped=true
        engine.prepare()
        do{try engine.start()}catch{
            teardown(engine)
            rec.setMicEnabled(false)
            return false
        }
        guard engine.isRunning else{ teardown(engine); rec.setMicEnabled(false); return false }
        self.engine=engine
        nodes=built
        recorder=rec
        return true
    }

    /// Main thread. Flushes the mixed audio after the video has stopped; `completion` runs after
    /// every chunk has been handed to the emitter and the recording engine has been torn down.
    func endRecording(completion:@escaping ()->Void){
        guard let rec=recorder ?? pendingRecorder else{completion();return}
        recorder=nil;pendingRecorder=nil
        rec.stop{[weak self] in
            DispatchQueue.main.async{
                guard let self else{completion();return}
                if let engine=self.engine{ self.stopNodes(); self.teardown(engine); self.engine=nil }
                self.nodes.removeAll()
                self.restoreSession()
                completion()
            }
        }
    }

    /// Any queue. Drops an in-flight recording after an error without emitting more audio.
    func cancelRecording(){
        guard let rec=recorder ?? pendingRecorder else{return}
        recorder=nil;pendingRecorder=nil
        rec.abort()
        DispatchQueue.main.async{[weak self] in
            guard let self else{return}
            if let engine=self.engine{ self.stopNodes(); self.teardown(engine); self.engine=nil }
            self.nodes.removeAll()
            self.restoreSession()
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

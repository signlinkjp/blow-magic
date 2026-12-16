import AVFoundation
import SwiftUI
import UIKit
import Vision
import ImageIO
import CoreImage
import Photos
import Combine

struct MouthSample { let point: CGPoint; let imageSize: CGSize; let time: TimeInterval }

final class Capture: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let media = MagicMedia()
    private var mediaObservation: AnyCancellable?
    let sfx=MagicAudio()
    /// No.028-C: the T-set「バイブ」 player shares this object's lifetime with the audio engine.
    let haptics=MagicHaptics()
    private let frameLock = NSLock()
    private var latestFrame: CVPixelBuffer?
    private var latestTime: TimeInterval = 0
    private let ci = CIContext()
    private func clearFrame() { frameLock.lock(); latestFrame=nil; frameLock.unlock() }
    /// No.028: the capture pipeline takes the pixel buffer and converts it on its own queue.
    /// Building a CGImage from a 1080p buffer on the main thread cost 10-20 ms per recorded
    /// frame, on top of the overlay render, and that stack is what stuttered the preview while
    /// recording.
    func cameraBuffer(maxAge: TimeInterval = 0.5) -> CVPixelBuffer? {
        frameLock.lock(); let frame=latestFrame; let time=latestTime; frameLock.unlock()
        guard ProcessInfo.processInfo.systemUptime-time < maxAge else { return nil }
        return frame
    }
    func cameraImage() -> UIImage? {
        frameLock.lock(); let frame=latestFrame; let time=latestTime; frameLock.unlock()
        guard ProcessInfo.processInfo.systemUptime-time < 0.5, let frame=frame else { return nil }
        let image=CIImage(cvPixelBuffer:frame)
        guard let cg=ci.createCGImage(image,from:image.extent) else {return nil}
        return UIImage(cgImage:cg)
    }
    // No.025: one serial queue per job. The session is configured, started and stopped on
    // `sessionQueue`, and sample buffers are delivered on `frameQueue`. They used to be the same
    // queue, and `startRunning()`/`stopRunning()` are blocking calls: a start or stop could wait
    // on a frame callback that was waiting for that same queue. The preview then stayed on its
    // last frame with no error and no way back — the freeze reported on the Build 5 device. Face
    // detection also moved off the frame queue onto `visionQueue` (a 60 ms Vision pass there
    // starves frame delivery and, through it, the heartbeat that notices a dead camera).
    private let sessionQueue = DispatchQueue(label:"magic.session",qos:.userInitiated)
    private let frameQueue = DispatchQueue(label:"magic.camera",qos:.userInteractive)
    private let visionQueue = DispatchQueue(label:"magic.vision",qos:.utility)
    private let audioQueue = DispatchQueue(label:"magic.audio")
    private let audioSlot=DispatchSemaphore(value:1)
    private let engine = AVAudioEngine()
    private var tapInstalled = false
    private var detector = EnhancedBreathDetector()
    // State shared by the main queue, the session queue, the frame queue and Vision.
    private let stateLock = NSLock()
    private var active = false
    private var cameraToken = 0
    private var analysisEnabled = false
    private var analysisIsFront = false
    private var lastFrameAt: TimeInterval = 0
    private var lastAnalysis: TimeInterval = 0
    /// No.028: face passes per second. 10 Hz keeps mouth tracking responsive; 5 Hz is enough
    /// while a 3D creature is composited, and the extra headroom is what keeps the preview smooth
    /// on older phones (Vision on a 1080p frame is ~40-60 ms).
    private var analysisRate: Double = 10
    private var visionBusy = false
    private var interrupted = false
    private var lastRecovery: TimeInterval = 0
    private var sinceRestart = 0
    private var watchdog: DispatchSourceTimer?
    private var observers: [NSObjectProtocol] = []
    private var generation = 0 // main queue only
    @Published private(set) var front = false
    @Published private(set) var mouth: MouthSample?
    private var faces: [(id: UUID, center: CGPoint, size: CGSize)] = [] // main queue only
    private var selectedFacePoint: CGPoint?
    private var micEnabled = true
    @Published private(set) var power: Float = 0
    @Published private(set) var cameraStatus = tr("カメラを準備中")
    @Published private(set) var micStatus = tr("マイクを準備中")
    private var sensitivity: Float = 1 // audio queue only

    private var isActive: Bool { stateLock.lock(); defer{stateLock.unlock()}; return active }
    private var tokenNow: Int { stateLock.lock(); defer{stateLock.unlock()}; return cameraToken }
    private var isInterrupted: Bool { stateLock.lock(); defer{stateLock.unlock()}; return interrupted }
    private var lastFrameAge: TimeInterval { stateLock.lock(); defer{stateLock.unlock()}; return ProcessInfo.processInfo.systemUptime-lastFrameAt }

    override init() {
        super.init()
        // SwiftUI observes Capture, not its nested MagicMedia. Forward media state so idle
        // capture schedules, recording controls and navigation guards refresh immediately.
        mediaObservation = media.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        let center = NotificationCenter.default
        // No.025: a capture session that is interrupted (a call, Siri, Control Centre, an audio
        // route change), that fails with a runtime error, or whose media services are reset keeps
        // `isRunning == true` and simply stops delivering frames. Without these observers the
        // preview froze until the screen was left and entered again; each of them now recovers.
        observers.append(center.addObserver(forName:.AVCaptureSessionWasInterrupted,object:session,queue:.main){[weak self] _ in
            guard let self=self else{return}
            self.stateLock.lock(); self.interrupted=true; self.stateLock.unlock()
            self.clearFrame(); self.cameraStatus = tr("カメラ切替中")
        })
        observers.append(center.addObserver(forName:.AVCaptureSessionInterruptionEnded,object:session,queue:.main){[weak self] _ in
            guard let self=self else{return}
            self.stateLock.lock(); self.interrupted=false; self.stateLock.unlock()
            self.cameraStatus = tr("カメラ準備中")
            self.requestCamera()
        })
        observers.append(center.addObserver(forName:.AVCaptureSessionRuntimeError,object:session,queue:.main){[weak self] _ in
            self?.recover("runtime error")
        })
        observers.append(center.addObserver(forName:.AVCaptureSessionDidStartRunning,object:session,queue:.main){[weak self] _ in
            guard let self=self else{return}
            self.stateLock.lock(); self.lastFrameAt=ProcessInfo.processInfo.systemUptime; self.sinceRestart=0; self.stateLock.unlock()
            self.cameraStatus = ""
        })
        observers.append(center.addObserver(forName:UIApplication.willEnterForegroundNotification,object:nil,queue:.main){[weak self] _ in
            guard let self=self, self.isActive else{return}
            // The session can come back from the background running but silent. Only a session
            // that really stopped (or has gone quiet) is reconfigured, so returning to the app
            // does not restart a camera that is already fine.
            self.sessionQueue.async {
                let quiet = self.lastFrameAge > 1.0
                if !self.session.isRunning || quiet { DispatchQueue.main.async { self.requestCamera() } }
            }
        })
        observers.append(center.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main){[weak self] note in
            guard let self=self,
                  let raw=note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type=AVAudioSession.InterruptionType(rawValue:raw), type == .ended else{return}
            // The breath detector's engine is stopped by the interruption and never restarted it.
            if self.isActive, self.micEnabled, !self.engine.isRunning { self.requestMic() }
        })
        let timer = DispatchSource.makeTimerSource(queue:sessionQueue)
        timer.schedule(deadline:.now()+3,repeating:1)
        timer.setEventHandler{[weak self] in self?.heartbeat()}
        timer.resume(); watchdog = timer
    }
    deinit {
        observers.forEach{NotificationCenter.default.removeObserver($0)}
        watchdog?.cancel()
    }

    private func setActive(_ value: Bool) {
        stateLock.lock()
        active = value
        if !value { analysisEnabled = false; visionBusy = false; interrupted = false }
        cameraToken += 1
        stateLock.unlock()
    }

    func selectFace(at point: CGPoint, in view: CGSize) -> Bool {
        guard !front else { return false }
        let candidates = faces.compactMap { face -> (UUID, CGFloat)? in
            guard let (x,y) = MagicMath.aspectFill(x:face.center.x,y:face.center.y,iw:face.size.width,ih:face.size.height,w:view.width,h:view.height) else { return nil }
            let distance = hypot(CGFloat(x)-point.x,CGFloat(y)-point.y)
            return distance < min(view.width,view.height)*0.20 ? (face.id,distance) : nil
        }
        guard let id = candidates.min(by: {$0.1 < $1.1})?.0 else { return false }
        stateLock.lock(); selectedFacePoint = faces.first(where: {$0.id == id})?.center; stateLock.unlock()
        return true
    }
    private let videoOutput = AVCaptureVideoDataOutput()

    func setSensitivity(_ value: Float) { audioQueue.async { self.sensitivity = value } }
    /// No.028: the screen lowers the face-pass rate when a 3D creature is on stage.
    func setAnalysisRate(_ hz: Double) {
        stateLock.lock(); analysisRate = min(10, max(3, hz)); stateLock.unlock()
    }
    func start() {
        guard !isActive else { return }
        setActive(true); generation += 1
        sfx.start("live",mic:micEnabled);media.onSound={[weak self] name in self?.sfx.ui(name);self?.haptics.play(sound:name)};media.onHaptic={[weak self] event in self?.haptics.play(event)};requestCamera(); requestMic()
    }
    func startAudioOnly() {
        guard !isActive else { return }
        setActive(true); generation += 1; sfx.start("ar",mic:micEnabled);requestMic()
    }
    func stop(completion: (() -> Void)? = nil) {
        media.stop(); sfx.stop();haptics.reset();clearFrame(); setActive(false); power = 0; mouth = nil
        sessionQueue.async { [weak self] in
            guard let self=self else{return}
            if self.session.isRunning { self.session.stopRunning() }
            if let completion = completion { DispatchQueue.main.async(execute:completion) }
        }
        stopMic()
    }
    func switchCamera() {
        guard !media.busy else {return}
        power=0;sfx.cancelCast();cameraStatus=tr("カメラ切替中"); clearFrame(); front.toggle(); mouth = nil; faces=[]
        stateLock.lock(); selectedFacePoint=nil; stateLock.unlock()
        if isActive { requestCamera() }
    }
    func setMic(_ enabled: Bool) {
        guard micEnabled != enabled else {return}
        micEnabled = enabled;sfx.setMic(enabled);generation += 1; power = 0
        if enabled && isActive { requestMic() } else { stopMic(); micStatus = tr("息検知 OFF") }
    }

    /// Main queue: ask for permission, then hand the whole session change to `sessionQueue`.
    private func requestCamera() {
        cameraStatus=tr("カメラ準備中")
        stateLock.lock(); cameraToken += 1; let token=cameraToken; stateLock.unlock()
        let position: AVCaptureDevice.Position = front ? .front : .back
        AVCaptureDevice.requestAccess(for:.video) { granted in
            DispatchQueue.main.async {
                guard self.isActive, self.tokenNow == token, (self.front ? AVCaptureDevice.Position.front : .back) == position else { return }
                guard granted else { self.cameraStatus = tr("カメラ許可が必要（設定で変更）"); return }
                self.sessionQueue.async { self.configure(position:position,token:token) }
            }
        }
    }

    /// session queue only. Everything that touches the session happens here.
    private func configure(position: AVCaptureDevice.Position, token: Int) {
        guard isActive, tokenNow == token else { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for:.video, position:position),
              let input = try? AVCaptureDeviceInput(device:device) else {
            DispatchQueue.main.async { if self.isActive, self.tokenNow == token { self.cameraStatus = tr("カメラ利用不可") } }
            return
        }
        // A running session whose input is swapped can keep the preview on its last frame, so the
        // swap happens on a stopped session and the session is started again afterwards.
        if session.isRunning { session.stopRunning() }
        let previous = session.inputs
        session.beginConfiguration()
        session.sessionPreset = .high
        previous.forEach { session.removeInput($0) }
        let ok = session.canAddInput(input)
        if ok { session.addInput(input) } else { previous.forEach { if session.canAddInput($0) { session.addInput($0) } } }
        if !session.outputs.contains(where: { $0 === videoOutput }) && session.canAddOutput(videoOutput) {
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue:frameQueue)
            session.addOutput(videoOutput)
        }
        let wired = session.outputs.contains(where: { $0 === videoOutput })
        if let connection = videoOutput.connection(with:.video) {
            if connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
            if connection.isVideoMirroringSupported { connection.automaticallyAdjustsVideoMirroring = false; connection.isVideoMirrored = position == .front }
        }
        session.commitConfiguration()
        clearFrame()
        stateLock.lock()
        analysisEnabled = ok && wired
        analysisIsFront = position == .front
        lastAnalysis = 0
        lastFrameAt = ProcessInfo.processInfo.systemUptime
        sinceRestart = 0
        stateLock.unlock()
        if ok && !session.isRunning { session.startRunning() }
        stateLock.lock(); let ready = analysisEnabled; stateLock.unlock()
        DispatchQueue.main.async { if self.isActive, self.tokenNow == token { self.cameraStatus = ready ? "" : tr("カメラ切替失敗") } }
    }

    private func recover(_ reason: String) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now-lastRecovery > 2 else { return }
        lastRecovery = now
        NSLog("Capture: recovering the camera after %@", reason)
        clearFrame(); cameraStatus = tr("カメラ準備中")
        guard isActive else { return }
        requestCamera()
    }

    /// session queue only. A camera that reports `isRunning` while no frame arrives for two
    /// seconds is restarted: that is what an interruption, a media-services reset or a thermal
    /// trip looks like from this side, and nothing else in the app would notice.
    private func heartbeat() {
        stateLock.lock()
        let live=active, enabled=analysisEnabled, blocked=interrupted
        let since=ProcessInfo.processInfo.systemUptime-lastFrameAt
        stateLock.unlock()
        guard live, enabled, !blocked else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now-lastRecovery > 2 else { return }
        if !session.isRunning {
            // No.028: the session can stop without an interruption (a media-services reset, a
            // thermal trip, an input that failed mid-swap). The old heartbeat only looked at a
            // session that still claimed to be running, so this state was terminal: the preview
            // stayed black until the screen was left and entered again.
            lastRecovery = now
            NSLog("Capture: session stopped while active (%.1f s since last frame), restarting", since)
            // `requestCamera` publishes state, so it must run on the main queue.
            DispatchQueue.main.async {
                guard self.isActive else { return }
                self.cameraStatus = tr("カメラ準備中")
                self.requestCamera()
            }
            return
        }
        guard since > 2.0 else { return }
        lastRecovery = now
        stateLock.lock(); sinceRestart += 1; let attempts = sinceRestart; stateLock.unlock()
        NSLog("Capture: no frame for %.1f s (restart %d), restarting the session", since, attempts)
        session.stopRunning()
        if isActive, !isInterrupted { session.startRunning() }
        stateLock.lock(); lastFrameAt = ProcessInfo.processInfo.systemUptime; stateLock.unlock()
        if attempts >= 3 {
            // Three silent restarts in a row: stop trusting the session and rebuild it from the
            // device up. Still no frame after that reports 「カメラ利用不可」 instead of pretending.
            DispatchQueue.main.async { if self.isActive { self.cameraStatus = tr("カメラ準備中") } }
            rebuildSession()
        }
    }

    /// session queue only. No.028: last-resort recovery. Removes every input and output, builds
    /// the session again and starts it, so a session left in a bad state by the system can
    /// recover without the user leaving the screen.
    private func rebuildSession() {
        NSLog("Capture: rebuilding the capture session after repeated silence")
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.commitConfiguration()
        stateLock.lock(); let frontSide = analysisIsFront; stateLock.unlock()
        let position: AVCaptureDevice.Position = frontSide ? .front : .back
        stateLock.lock(); let token = cameraToken; stateLock.unlock()
        configure(position: position, token: token)
        if !session.isRunning {
            DispatchQueue.main.async { if self.isActive { self.cameraStatus = tr("カメラ利用不可") } }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameLock.lock(); latestFrame=buffer; latestTime=now; frameLock.unlock()
        stateLock.lock()
        lastFrameAt = now; sinceRestart = 0
        let enabled=analysisEnabled, token=cameraToken, frontSide=analysisIsFront
        let perSecond = analysisRate
        let due = enabled && !visionBusy && now-lastAnalysis >= 1.0/perSecond
        if due { lastAnalysis = now; visionBusy = true }
        stateLock.unlock()
        guard due else {return}
        // No.025: Vision runs on its own serial queue and drops a frame when the previous pass is
        // still working, so a slow pass can no longer hold up the frame queue (or the heartbeat).
        visionQueue.async { [weak self] in
            guard let self=self else{return}
            var sample: MouthSample?
            var detected: [(id: UUID, center: CGPoint, size: CGSize)] = []
            let request = VNDetectFaceLandmarksRequest()
            do {
                try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:]).perform([request])
                let observations = request.results ?? []
                let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
                detected = observations.map { face in let b=face.boundingBox; return (face.uuid,CGPoint(x:b.midX*size.width,y:(1-b.midY)*size.height),size) }
                self.stateLock.lock(); let target = self.selectedFacePoint; self.stateLock.unlock()
                let chosen = (target.flatMap { target in observations.min(by: { a,b in
                    func distance(_ face: VNFaceObservation) -> CGFloat { let box=face.boundingBox; return hypot(box.midX*size.width-target.x,(1-box.midY)*size.height-target.y) }
                    return distance(a)<distance(b)
                }) }) ?? observations.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height })
                if let chosen=chosen, target != nil {
                    let b=chosen.boundingBox
                    let point=CGPoint(x:b.midX*size.width,y:(1-b.midY)*size.height)
                    self.stateLock.lock(); self.selectedFacePoint=point; self.stateLock.unlock()
                }
                if let face = chosen {
                    let points = face.landmarks?.outerLips?.normalizedPoints ?? []
                    if frontSide && points.isEmpty { sample = nil } else {
                        let x = frontSide ? points.reduce(CGFloat(0)) { $0 + $1.x } / CGFloat(max(1,points.count)) : 0.5
                        let y = frontSide ? points.reduce(CGFloat(0)) { $0 + $1.y } / CGFloat(max(1,points.count)) : 0.5
                        let b = face.boundingBox
                        sample = MouthSample(point: CGPoint(x:b.minX + x*b.width, y:1-b.minY-y*b.height), imageSize: size, time: now)
                    }
                }
            } catch { sample = nil }
            let result = sample
            DispatchQueue.main.async {
                self.stateLock.lock(); self.visionBusy=false; let live=self.active, current=self.cameraToken; self.stateLock.unlock()
                guard live, current == token else {return}
                self.mouth = result; self.faces = detected
            }
        }
    }

    private func requestMic() {
        guard micEnabled else { return }
        let token = generation
        AVCaptureDevice.requestAccess(for:.audio) { granted in
            DispatchQueue.main.async {
                guard self.isActive, self.micEnabled, self.generation == token else { return }
                guard granted else { self.micStatus = tr("マイク許可なし・タッチで操作"); return }
                self.audioQueue.async {
                    guard !self.engine.isRunning else {
                        DispatchQueue.main.async { if self.isActive && self.generation == token { self.micStatus = tr("息検知 ON") } }; return
                    }
                    do {
                        let audio = AVAudioSession.sharedInstance()
                        try audio.setCategory(.playAndRecord, mode:.measurement, options:[.defaultToSpeaker,.mixWithOthers])
                        try audio.setActive(true)
                        let node = self.engine.inputNode; let format = node.outputFormat(forBus:0)
                        guard format.sampleRate > 0, format.channelCount > 0 else { throw NSError(domain:"Breath", code:1) }
                        self.detector.reset()
                        node.installTap(onBus:0, bufferSize:1024, format:format) { [weak self] buffer,_ in
                            guard let self, let data = buffer.floatChannelData?[0] else { return }
                            guard self.audioSlot.wait(timeout:.now()) == .success else{return}
                            let pcm = Array(UnsafeBufferPointer(start:data,count:Int(buffer.frameLength)))
                            self.audioQueue.async {
                                guard self.engine.isRunning else {self.audioSlot.signal();return}
                                let p = self.detector.process(pcm, sensitivity:self.sensitivity,sampleRate:format.sampleRate,suppressed:self.sfx.blocksMic())
                                DispatchQueue.main.async { defer{self.audioSlot.signal()};if self.isActive && self.micEnabled && self.generation == token { let next:Float=self.sfx.blocksMic() ? 0:p;if (next==0 ? self.power != 0:abs(next-self.power)>=0.005) {self.power=next} } }
                            }
                        }
                        self.tapInstalled = true; self.engine.prepare(); try self.engine.start()
                        DispatchQueue.main.async { if self.isActive && self.generation == token { self.micStatus = tr("息検知 ON") } }
                    } catch {
                        self.engine.stop(); if self.tapInstalled { self.engine.inputNode.removeTap(onBus:0); self.tapInstalled = false }
                        try? AVAudioSession.sharedInstance().setActive(false)
                        DispatchQueue.main.async { if self.isActive && self.generation == token { self.power = 0; self.micStatus = tr("マイク利用不可・タッチで操作") } }
                    }
                }
            }
        }
    }
    private func stopMic() {
        let keepPlayback=isActive && !micEnabled
        audioQueue.async {
            self.engine.stop()
            if self.tapInstalled { self.engine.inputNode.removeTap(onBus:0); self.tapInstalled = false }
            self.detector.reset(); if keepPlayback {try? AVAudioSession.sharedInstance().setCategory(.ambient,mode:.default);try? AVAudioSession.sharedInstance().setActive(true)}else{try? AVAudioSession.sharedInstance().setActive(false, options:.notifyOthersOnDeactivation)}
        }
    }
}
final class CameraLayerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var front = false
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    override func layoutSubviews() { super.layoutSubviews(); if let c=preview.connection { if c.isVideoOrientationSupported { c.videoOrientation = .portrait }; if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = front } } }
}
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let front: Bool
    func makeUIView(context: Context) -> CameraLayerView {
        let view=CameraLayerView(); view.backgroundColor = .black; view.front=front; view.preview.session=session; view.preview.videoGravity = .resizeAspectFill; return view
    }
    func updateUIView(_ view: CameraLayerView, context: Context) { view.front=front; view.setNeedsLayout() }
}


// Only camera + effect layers are exported; no UI and no audio track.
final class MagicMedia: ObservableObject {
    var onSound:((String)->Void)?
    /// No.028-C: the outcome of a capture, so 設定「バイブ」 can confirm or warn.
    var onHaptic:((HapticCore.Event)->Void)?
    @Published private(set) var recording=false
    @Published private(set) var busy=false
    @Published private(set) var status=""
    @Published private(set) var lastShareURL:URL?
    private var photo=false
    private var photoToken=0
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adapter: AVAssetWriterInputPixelBufferAdaptor?
    private var url: URL?
    private var started: TimeInterval=0
    private var last: TimeInterval=0
    private var count=0
    private var dimensions=CGSize.zero // main queue: fixed for the current recording
    private var encodeFailed=false // encode queue only
    private let frameSlot=DispatchSemaphore(value:1)
    private let ci=CIContext()
    // No.025: composing a full-size frame, rendering it through Core Image and appending it to
    // the asset writer costs 40-90 ms. On the main thread at 15 fps that backlog is what made the
    // screen look frozen while a capture was running, so the work moved to one serial queue: the
    // order of the frames is kept, and `stop()` queues the finish behind every frame already
    // pending instead of racing them.
    private let encodeQueue=DispatchQueue(label:"magic.encode",qos:.userInitiated)
    func requestPhoto() { guard !busy else{return}; photo=true;onSound?("ui_shutter"); photoToken+=1; let token=photoToken; busy=true; status=tr("写真を準備中"); DispatchQueue.main.asyncAfter(deadline:.now()+2) { if self.photo && self.photoToken==token {self.photo=false; self.busy=false; self.status=tr("カメラ映像を取得できません")} } }
    func start() { guard !busy,MagicEditionAccess.video else{return}; recording=true; onSound?("rec_start");busy=true; started=ProcessInfo.processInfo.systemUptime; last=0; dimensions = .zero; status=tr("● 録画中（最大15秒・無音）"); encodeQueue.async { self.count=0; self.encodeFailed=false }; DispatchQueue.main.asyncAfter(deadline:.now()+15) { [weak self] in if let self, self.recording, ProcessInfo.processInfo.systemUptime-self.started>=14.9 {self.stop()} } }
    func wantsFrame(_ now:TimeInterval)->Bool { photo || (recording && now-last>=1.0/15.0) }
    /// Main thread: one frame of admission, shared by both ingest paths.
    private func admit(_ viewSize:CGSize, now:TimeInterval)->(CGSize,Bool,TimeInterval)? {
        guard wantsFrame(now),viewSize.width>0,viewSize.height>0 else{return nil}
        let size:CGSize
        if recording && dimensions != .zero {size=dimensions} else {
            guard let (w,h)=MediaMath.dimensions(width:Double(viewSize.width),height:Double(viewSize.height),video:!photo) else{return nil}
            size=CGSize(width:w,height:h)
        }
        // Admit one frame at a time; never accumulate large images on the encode queue.
        guard frameSlot.wait(timeout:.now()) == .success else{return nil}
        let shot=photo
        if shot {photo=false} else {last=now; dimensions=size}
        return (size,shot,started)
    }
    func ingest(camera:UIImage, overlay:UIImage, viewSize:CGSize, now:TimeInterval) {
        guard let (size,shot,recordingStart)=admit(viewSize,now:now) else{return}
        let slot=frameSlot
        encodeQueue.async { [weak self] in
            defer {slot.signal()}
            guard let self=self else{return}
            let format=UIGraphicsImageRendererFormat(); format.scale=1; format.opaque=true
            let image=UIGraphicsImageRenderer(size:size,format:format).image { _ in
                UIColor.black.setFill(); UIRectFill(CGRect(origin:.zero,size:size))
                let scale=max(viewSize.width/camera.size.width,viewSize.height/camera.size.height)
                let w=camera.size.width*scale,h=camera.size.height*scale
                let sx=size.width/viewSize.width,sy=size.height/viewSize.height
                camera.draw(in:CGRect(x:(viewSize.width-w)/2*sx,y:(viewSize.height-h)/2*sy,width:w*sx,height:h*sy))
                overlay.draw(in:CGRect(origin:.zero,size:size))
            }
            self.accept(image,size:size,now:now,recordingStart:recordingStart,photo:shot)
        }
    }
    /// No.028: the camera pixel buffer is handed over as-is and turned into an image on the encode
    /// queue, so the main thread never pays for a 1080p Core Image render per recorded frame.
    func ingest(buffer:CVPixelBuffer, overlay:UIImage, viewSize:CGSize, now:TimeInterval) {
        guard let (size,shot,recordingStart)=admit(viewSize,now:now) else{return}
        let slot=frameSlot
        encodeQueue.async { [weak self] in
            defer {slot.signal()}
            guard let self=self else{return}
            let source=CIImage(cvPixelBuffer:buffer)
            guard let cg=self.ci.createCGImage(source,from:source.extent) else{return}
            let camera=UIImage(cgImage:cg)
            let format=UIGraphicsImageRendererFormat(); format.scale=1; format.opaque=true
            let image=UIGraphicsImageRenderer(size:size,format:format).image { _ in
                UIColor.black.setFill(); UIRectFill(CGRect(origin:.zero,size:size))
                let scale=max(viewSize.width/camera.size.width,viewSize.height/camera.size.height)
                let w=camera.size.width*scale,h=camera.size.height*scale
                let sx=size.width/viewSize.width,sy=size.height/viewSize.height
                camera.draw(in:CGRect(x:(viewSize.width-w)/2*sx,y:(viewSize.height-h)/2*sy,width:w*sx,height:h*sy))
                overlay.draw(in:CGRect(origin:.zero,size:size))
            }
            self.accept(image,size:size,now:now,recordingStart:recordingStart,photo:shot)
        }
    }
    // AR renders camera + virtual objects in one view. No interface or microphone track.
    func ingestComposite(_ image:UIImage,viewSize:CGSize,now:TimeInterval) {
        guard wantsFrame(now),viewSize.width>0,viewSize.height>0,image.size.width>0,image.size.height>0 else{return}
        let size:CGSize
        if recording && dimensions != .zero {size=dimensions} else {
            guard let (w,h)=MediaMath.dimensions(width:Double(viewSize.width),height:Double(viewSize.height),video:!photo) else{return}
            size=CGSize(width:w,height:h)
        }
        // Admit one frame at a time; never accumulate large images on the encode queue.
        guard frameSlot.wait(timeout:.now()) == .success else{return}
        let shot=photo
        let recordingStart=started
        if shot {photo=false} else {last=now; dimensions=size}
        let slot=frameSlot
        encodeQueue.async { [weak self] in
            defer {slot.signal()}
            guard let self=self else{return}
            let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
            let scaled=UIGraphicsImageRenderer(size:size,format:format).image{_ in
                UIColor.black.setFill();UIRectFill(CGRect(origin:.zero,size:size));image.draw(in:CGRect(origin:.zero,size:size))
            }
            self.accept(scaled,size:size,now:now,recordingStart:recordingStart,photo:shot)
        }
    }
    /// encode queue only.
    private func accept(_ image:UIImage,size:CGSize,now:TimeInterval,recordingStart:TimeInterval,photo shot:Bool) {
        if shot {savePhoto(image); return}
        // Frames admitted before stop must finish before the queued writer finalization.
        guard !encodeFailed else{return}
        do {
            if writer == nil {try setup(size)}
            guard let writer,let input,let adapter,writer.status == .writing else {throw NSError(domain:"MagicMedia",code:1)}
            guard input.isReadyForMoreMediaData, let pool=adapter.pixelBufferPool else{return}
            var buffer:CVPixelBuffer?; guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer)==kCVReturnSuccess,let buffer,let cg=image.cgImage else{return}
            ci.render(CIImage(cgImage:cg),to:buffer)
            let pts=CMTime(seconds:max(0,now-recordingStart),preferredTimescale:60000)
            guard adapter.append(buffer,withPresentationTime:pts) else {throw NSError(domain:"MagicMedia",code:2)}
            count+=1
        } catch {onHaptic?(.failed);fail(tr("録画に失敗しました"))}
    }
    private func setup(_ size:CGSize) throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mp4"); url=file
        let w=try AVAssetWriter(outputURL:file,fileType:.mp4)
        let i=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:Int(size.width),AVVideoHeightKey:Int(size.height)])
        i.expectsMediaDataInRealTime=true
        let a=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:i,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:Int(size.width),kCVPixelBufferHeightKey as String:Int(size.height),kCVPixelBufferIOSurfacePropertiesKey as String:[:]])
        guard w.canAdd(i) else{throw NSError(domain:"MagicMedia",code:3)}; w.add(i)
        guard w.startWriting() else{throw w.error ?? NSError(domain:"MagicMedia",code:4)}
        w.startSession(atSourceTime:.zero); writer=w; input=i; adapter=a
    }
    func stop() {
        if photo {photo=false; busy=false; status=tr("撮影を中止しました")}
        guard recording else{return}; recording=false;onSound?("rec_stop")
        status=tr("動画を保存中")
        encodeQueue.async { [weak self] in
            guard let self=self else{return}
            guard !self.encodeFailed else{return}
            guard self.count>0,let writer=self.writer,let input=self.input,let url=self.url else {
                self.fail(tr("録画できる映像がありません")); return
            }
            input.markAsFinished(); self.writer=nil; self.input=nil; self.adapter=nil; self.url=nil
            writer.finishWriting { DispatchQueue.main.async { if writer.status == .completed {self.saveVideo(url)} else {try? FileManager.default.removeItem(at:url); self.busy=false;self.status=tr("動画生成に失敗しました");self.onHaptic?(.failed)} } }
        }
    }
    /// Encode queue only: finish cleanup before unlocking UI for a new recording.
    private func fail(_ message:String){
        guard !encodeFailed else{return}
        encodeFailed=true
        writer?.cancelWriting(); writer=nil; input=nil; adapter=nil
        if let url {try? FileManager.default.removeItem(at:url)}; url=nil
        DispatchQueue.main.async { [weak self] in
            guard let self=self else{return}
            self.recording=false; self.busy=false; self.photo=false; self.status=message
        }
    }
    private func savePhoto(_ image:UIImage){
        let share=FileManager.default.temporaryDirectory.appendingPathComponent("BLOW-MAGIC-"+UUID().uuidString+".jpg")
        var shareFile:URL?=nil
        if let jpeg=image.jpegData(compressionQuality:0.95) {
            do {try jpeg.write(to:share,options:.atomic);shareFile=share}catch{}
        }
        save(cleanup:shareFile) { PHAssetChangeRequest.creationRequestForAsset(from:image) }
    }
    private func saveVideo(_ url:URL){ save(cleanup:url) { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL:url) } }
    deinit {if let lastShareURL {try? FileManager.default.removeItem(at:lastShareURL)}}
    private func save(cleanup:URL?=nil, changes:@escaping ()->Void){
        PHPhotoLibrary.requestAuthorization(for:.addOnly){ auth in
            guard auth == .authorized || auth == .limited else { DispatchQueue.main.async {self.status=tr("写真ライブラリへの追加許可が必要です");self.busy=false;if let cleanup {try? FileManager.default.removeItem(at:cleanup)}};return }
            PHPhotoLibrary.shared().performChanges(changes){ok,_ in DispatchQueue.main.async {self.status=ok ? tr("写真アプリに保存しました") : tr("保存に失敗しました");self.onHaptic?(ok ? .saved : .failed);if ok {if let old=self.lastShareURL,old != cleanup {try? FileManager.default.removeItem(at:old)};self.lastShareURL=cleanup}else if let cleanup {try? FileManager.default.removeItem(at:cleanup)};self.busy=false}}
        }
    }
}


// No.027-A4: debug-only backend smoke test with generated camera/overlay images.
// This verifies native encoding, Photos publication, and the share-file URL; it is not
// a substitute for physical camera/AR/SceneKit capture or a share-sheet interaction.
extension Capture {
    func runMediaSmokeIfRequested() {
        #if DEBUG
        guard CommandLine.arguments.contains("-mediaSmoke") else{return}
        Task { @MainActor in
            let media=MagicMedia()
            let size=CGSize(width:320,height:480)
            let format=UIGraphicsImageRendererFormat()
            format.scale=1;format.opaque=true
            let camera=UIGraphicsImageRenderer(size:size,format:format).image { _ in
                UIColor.red.setFill();UIRectFill(CGRect(origin:.zero,size:size))
            }
            let overlayFormat=UIGraphicsImageRendererFormat()
            overlayFormat.scale=1;overlayFormat.opaque=false
            let overlay=UIGraphicsImageRenderer(size:size,format:overlayFormat).image { _ in
                UIColor.cyan.setFill();UIRectFill(CGRect(x:80,y:120,width:160,height:240))
            }
            let folder=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
            func waitForSave() async -> Bool {
                for _ in 0..<200 {
                    if !media.busy {return true}
                    try? await Task.sleep(nanoseconds:100_000_000)
                }
                return false
            }
            func copy(_ source:URL,to name:String) throws {
                let dest=folder.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath:dest.path) {try FileManager.default.removeItem(at:dest)}
                try FileManager.default.copyItem(at:source,to:dest)
            }
            do {
                media.requestPhoto()
                media.ingest(camera:camera,overlay:overlay,viewSize:size,now:ProcessInfo.processInfo.systemUptime)
                guard await waitForSave(),let photo=media.lastShareURL,photo.pathExtension=="jpg" else {
                    NSLog("MEDIA_SMOKE FAIL photo %@",media.status);return
                }
                try copy(photo,to:"media-smoke.jpg")
                media.start()
                guard media.recording else{NSLog("MEDIA_SMOKE FAIL recording unavailable");return}
                for _ in 0..<24 {
                    media.ingest(camera:camera,overlay:overlay,viewSize:size,now:ProcessInfo.processInfo.systemUptime)
                    try? await Task.sleep(nanoseconds:100_000_000)
                }
                media.stop()
                guard await waitForSave(),let video=media.lastShareURL,video.pathExtension=="mp4",video != photo else {
                    NSLog("MEDIA_SMOKE FAIL video %@",media.status);return
                }
                let asset=AVURLAsset(url:video)
                let duration=try await asset.load(.duration)
                let tracks=try await asset.loadTracks(withMediaType:.video)
                guard duration.seconds.isFinite,duration.seconds>0,!tracks.isEmpty else {
                    NSLog("MEDIA_SMOKE FAIL invalid video");return
                }
                try copy(video,to:"media-smoke.mp4")
                try Data("PASS synthetic media backend".utf8).write(to:folder.appendingPathComponent("media-smoke-pass.txt"),options:.atomic)
                NSLog("MEDIA_SMOKE PASS photo and video published; duration=%f",duration.seconds)
            } catch {NSLog("MEDIA_SMOKE FAIL %@",String(describing:error))}
        }
        #endif
    }
}

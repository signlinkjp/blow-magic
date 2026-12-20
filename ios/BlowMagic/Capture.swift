import AVFoundation
import SwiftUI
import UIKit
import Vision
import ImageIO
import CoreImage
import Photos

struct MouthSample { let point: CGPoint; let imageSize: CGSize; let time: TimeInterval }

final class Capture: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let media = MagicMedia()
    let sfx=MagicAudio()
    private let frameLock = NSLock()
    private var latestFrame: CVPixelBuffer?
    private var latestTime: TimeInterval = 0
    private let ci = CIContext()
    private func clearFrame() { frameLock.lock(); latestFrame=nil; frameLock.unlock() }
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
    // No.027: the microphone and the recording engine are one graph, owned by MagicAudio.
    private var engine: AVAudioEngine { sfx.engine }
    private var detector = EnhancedBreathDetector()
    // State shared by the main queue, the session queue, the frame queue and Vision.
    private let stateLock = NSLock()
    private var active = false
    private var cameraToken = 0
    private var analysisEnabled = false
    private var analysisIsFront = false
    private var lastFrameAt: TimeInterval = 0
    private var lastAnalysis: TimeInterval = 0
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
        media.sfx = sfx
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
    func start() {
        guard !isActive else { return }
        setActive(true); generation += 1
        sfx.start("live",mic:micEnabled);media.onSound={[weak self] name in self?.sfx.ui(name)};requestCamera(); requestMic()
    }
    func startAudioOnly() {
        guard !isActive else { return }
        setActive(true); generation += 1; sfx.start("ar",mic:micEnabled);requestMic()
    }
    func stop(completion: (() -> Void)? = nil) {
        media.stop(); sfx.stop();clearFrame(); setActive(false); power = 0; mouth = nil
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
        guard live, enabled, !blocked, session.isRunning, since > 2.0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now-lastRecovery > 2 else { return }
        lastRecovery = now
        NSLog("Capture: no frame for %.1f s, restarting the session", since)
        session.stopRunning()
        if isActive, !isInterrupted { session.startRunning() }
        stateLock.lock(); lastFrameAt = ProcessInfo.processInfo.systemUptime; sinceRestart += 1; let attempts = sinceRestart; stateLock.unlock()
        if attempts >= 3 { DispatchQueue.main.async { if self.isActive { self.cameraStatus = tr("カメラ利用不可") } } }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameLock.lock(); latestFrame=buffer; latestTime=now; frameLock.unlock()
        stateLock.lock()
        lastFrameAt = now; sinceRestart = 0
        let enabled=analysisEnabled, token=cameraToken, frontSide=analysisIsFront
        let due = enabled && !visionBusy && now-lastAnalysis >= 0.10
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
                    guard !(self.sfx.breathTapActive && self.engine.isRunning) else {
                        DispatchQueue.main.async { if self.isActive && self.generation == token { self.micStatus = tr("息検知 ON") } }; return
                    }
                    do {
                        self.detector.reset()
                        // No.027: the microphone tap belongs to MagicAudio's shared engine, so the
                        // same input buffers also feed a recording that is in progress. The call
                        // is idempotent and also restarts the graph after an interruption.
                        try self.sfx.beginBreathCapture { [weak self] buffer,_ in
                            guard let self, let data = buffer.floatChannelData?[0] else { return }
                            guard self.audioSlot.wait(timeout:.now()) == .success else{return}
                            let pcm = Array(UnsafeBufferPointer(start:data,count:Int(buffer.frameLength)))
                            let rate = buffer.format.sampleRate
                            self.audioQueue.async {
                                guard self.engine.isRunning else {self.audioSlot.signal();return}
                                let p = self.detector.process(pcm, sensitivity:self.sensitivity,sampleRate:rate,suppressed:self.sfx.blocksMic())
                                DispatchQueue.main.async { defer{self.audioSlot.signal()};if self.isActive && self.micEnabled && self.generation == token { let next:Float=self.sfx.blocksMic() ? 0:p;if (next==0 ? self.power != 0:abs(next-self.power)>=0.005) {self.power=next} } }
                            }
                        }
                        DispatchQueue.main.async { if self.isActive && self.generation == token { self.micStatus = tr("息検知 ON") } }
                    } catch {
                        self.detector.reset()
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
            self.sfx.endBreathCapture(keepPlayback: keepPlayback)
            self.detector.reset()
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


// Only camera + effect layers are exported; no UI. No.027 writes the effects + microphone mix as
// an AAC audio track next to the H.264 video (RecordingAudio).
final class MagicMedia: ObservableObject {
    var onSound:((String)->Void)?
    weak var sfx:MagicAudio?
    @Published private(set) var recording=false
    @Published private(set) var busy=false
    @Published private(set) var status=""
    @Published private(set) var lastShareURL:URL?
    private var photo=false
    private var photoToken=0
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var adapter: AVAssetWriterInputPixelBufferAdaptor?
    private var pendingAudio:[RecordingAudioChunk]=[]
    private var audioRequested=false
    private var url: URL?
    private var started: TimeInterval=0
    private var last: TimeInterval=0
    private var count=0
    private var dimensions=CGSize.zero
    private let ci=CIContext()
    // No.025: composing a full-size frame, rendering it through Core Image and appending it to
    // the asset writer costs 40-90 ms. On the main thread at 15 fps that backlog is what made the
    // screen look frozen while a capture was running, so the work moved to one serial queue: the
    // order of the frames is kept, and `stop()` queues the finish behind every frame already
    // pending instead of racing them.
    private let encodeQueue=DispatchQueue(label:"magic.encode",qos:.userInitiated)
    func requestPhoto() { guard !busy else{return}; photo=true;onSound?("ui_shutter"); photoToken+=1; let token=photoToken; busy=true; status=tr("写真を準備中"); DispatchQueue.main.asyncAfter(deadline:.now()+2) { if self.photo && self.photoToken==token {self.photo=false; self.busy=false; self.status=tr("カメラ映像を取得できません")} } }
    func start() {
        guard !busy,MagicEditionAccess.video else{return}
        recording=true; busy=true
        let uptime=ProcessInfo.processInfo.systemUptime
        started=uptime; last=0; status=tr("● 録画中（最大15秒）")
        encodeQueue.async { self.count=0; self.pendingAudio.removeAll() }
        // No.027: the effect engine has to be in place before rec_start so the cue itself is recorded.
        audioRequested=sfx?.beginRecording(started:uptime,emit:{[weak self] chunk in self?.audioArrived(chunk)}) ?? false
        onSound?("rec_start")
        DispatchQueue.main.asyncAfter(deadline:.now()+15) { [weak self] in if let self, self.recording, ProcessInfo.processInfo.systemUptime-self.started>=14.9 {self.stop()} }
    }
    func wantsFrame(_ now:TimeInterval)->Bool { photo || (recording && now-last>=1.0/15.0 && (input?.isReadyForMoreMediaData ?? true)) }
    func ingest(camera:UIImage, overlay:UIImage, viewSize:CGSize, now:TimeInterval) {
        guard wantsFrame(now),viewSize.width>0,viewSize.height>0 else{return}
        let size:CGSize
        if recording && writer != nil {size=dimensions} else {
            guard let (w,h)=MediaMath.dimensions(width:Double(viewSize.width),height:Double(viewSize.height),video:!photo) else{return}
            size=CGSize(width:w,height:h)
        }
        let shot=photo
        if shot {photo=false} else {last=now}
        encodeQueue.async { [weak self] in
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
            self.accept(image,size:size,now:now,photo:shot)
        }
    }
    // AR renders camera + virtual objects in one view; the interface is not exported.
    func ingestComposite(_ image:UIImage,viewSize:CGSize,now:TimeInterval) {
        guard wantsFrame(now),viewSize.width>0,viewSize.height>0,image.size.width>0,image.size.height>0 else{return}
        let size:CGSize
        if recording && writer != nil {size=dimensions} else {
            guard let (w,h)=MediaMath.dimensions(width:Double(viewSize.width),height:Double(viewSize.height),video:!photo) else{return}
            size=CGSize(width:w,height:h)
        }
        let shot=photo
        if shot {photo=false} else {last=now}
        encodeQueue.async { [weak self] in
            guard let self=self else{return}
            let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
            let scaled=UIGraphicsImageRenderer(size:size,format:format).image{_ in
                UIColor.black.setFill();UIRectFill(CGRect(origin:.zero,size:size));image.draw(in:CGRect(origin:.zero,size:size))
            }
            self.accept(scaled,size:size,now:now,photo:shot)
        }
    }
    /// encode queue only.
    private func accept(_ image:UIImage,size:CGSize,now:TimeInterval,photo shot:Bool) {
        if shot {savePhoto(image); return}
        guard recording else{return}
        do {
            if writer == nil {try setup(size)}
            guard let writer,let input,let adapter,writer.status == .writing else {throw NSError(domain:"MagicMedia",code:1)}
            guard input.isReadyForMoreMediaData, let pool=adapter.pixelBufferPool else{return}
            var buffer:CVPixelBuffer?; guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer)==kCVReturnSuccess,let buffer,let cg=image.cgImage else{return}
            ci.render(CIImage(cgImage:cg),to:buffer)
            let pts=CMTime(seconds:max(0,now-started),preferredTimescale:60000)
            guard adapter.append(buffer,withPresentationTime:pts) else {throw NSError(domain:"MagicMedia",code:2)}
            count+=1
        } catch {fail(tr("録画に失敗しました"))}
    }
    private func setup(_ size:CGSize) throws {
        dimensions=size
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mp4"); url=file
        let w=try AVAssetWriter(outputURL:file,fileType:.mp4)
        let i=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:Int(size.width),AVVideoHeightKey:Int(size.height)])
        i.expectsMediaDataInRealTime=true
        let a=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:i,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:Int(size.width),kCVPixelBufferHeightKey as String:Int(size.height),kCVPixelBufferIOSurfacePropertiesKey as String:[:]])
        guard w.canAdd(i) else{throw NSError(domain:"MagicMedia",code:3)}; w.add(i)
        // No.027: AAC track fed with the 44.1 kHz mono mixed PCM (effects + microphone).
        var sound:AVAssetWriterInput?=nil
        if audioRequested {
            let track=AVAssetWriterInput(mediaType:.audio,outputSettings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:RecordingAudio.sampleRate,AVNumberOfChannelsKey:1,AVEncoderBitRateKey:96000],sourceFormatHint:RecordingAudio.formatDescription)
            track.expectsMediaDataInRealTime=true
            if w.canAdd(track) { w.add(track); sound=track }
        }
        guard w.startWriting() else{throw w.error ?? NSError(domain:"MagicMedia",code:4)}
        w.startSession(atSourceTime:.zero); writer=w; input=i; adapter=a; audioInput=sound
        // Audio that arrived before the first video frame set the writer up.
        if let sound, !pendingAudio.isEmpty {
            for chunk in pendingAudio { appendAudioChunk(chunk,to:sound,writer:w) }
            pendingAudio.removeAll()
        }
    }
    func stop() {
        if photo {photo=false; busy=false; status=tr("撮影を中止しました")}
        guard recording else{return}
        recording=false;onSound?("rec_stop")
        status=tr("動画を保存中")
        // No.027: flush the audio pipeline first so its last chunks reach encodeQueue before the
        // finish block marks both inputs finished.
        if let sfx, sfx.isRecordingAudio {
            sfx.endRecording { [weak self] in self?.finishVideo() }
        } else {
            finishVideo()
        }
    }
    private func finishVideo() {
        encodeQueue.async { [weak self] in
            guard let self=self else{return}
            guard self.count>0,let writer=self.writer,let input=self.input,let url=self.url else {
                self.fail(tr("録画できる映像がありません")); return
            }
            input.markAsFinished(); self.audioInput?.markAsFinished()
            self.writer=nil; self.input=nil; self.audioInput=nil; self.adapter=nil; self.url=nil
            writer.finishWriting { DispatchQueue.main.async { if writer.status == .completed {self.saveVideo(url)} else {try? FileManager.default.removeItem(at:url); self.busy=false;self.status=tr("動画生成に失敗しました")} } }
        }
    }
    /// Any queue (RecordingAudio's mix queue). Chunks are appended in order on the encode queue.
    private func audioArrived(_ chunk:RecordingAudioChunk) {
        encodeQueue.async { [weak self] in
            guard let self else{return}
            if self.writer == nil {
                if self.pendingAudio.count<600 { self.pendingAudio.append(chunk) }
                return
            }
            if let input=self.audioInput,let writer=self.writer { self.appendAudioChunk(chunk,to:input,writer:writer) }
        }
    }
    /// encode queue only.
    private func appendAudioChunk(_ chunk:RecordingAudioChunk,to input:AVAssetWriterInput,writer:AVAssetWriter) {
        guard writer.status == .writing,input.isReadyForMoreMediaData,
              let sample=RecordingAudio.makeSampleBuffer(samples:chunk.samples,presentationTime:chunk.presentationTime) else{return}
        _ = input.append(sample)
    }
    /// Callable from any queue: the writer belongs to the encode queue.
    private func fail(_ message:String){
        encodeQueue.async { [weak self] in
            guard let self=self else{return}
            self.writer?.cancelWriting(); self.writer=nil; self.input=nil; self.audioInput=nil; self.adapter=nil; self.pendingAudio.removeAll()
            if let url=self.url {try? FileManager.default.removeItem(at:url)}; self.url=nil
            DispatchQueue.main.async { self.recording=false; self.busy=false; self.photo=false; self.status=message }
            DispatchQueue.main.async { self.sfx?.cancelRecording() }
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
            PHPhotoLibrary.shared().performChanges(changes){ok,_ in DispatchQueue.main.async {self.status=ok ? tr("写真アプリに保存しました") : tr("保存に失敗しました");if ok {if let old=self.lastShareURL,old != cleanup {try? FileManager.default.removeItem(at:old)};self.lastShareURL=cleanup}else if let cleanup {try? FileManager.default.removeItem(at:cleanup)};self.busy=false}}
        }
    }
}

import AVFoundation
import SwiftUI
import UIKit
import Vision
import ImageIO
import CoreImage
import Photos
import Combine

struct MouthSample {
    let point: CGPoint
    let imageSize: CGSize
    let time: TimeInterval
    /// No.029: where the mouth points, as a unit vector in image space (x right, y down).
    /// nil until a face with a nose is seen.
    var direction: CGPoint? = nil
    var aimConfidence: Double = 0
    /// No.031: how far the lips are apart, 0…1 (see `MouthOpenCore`). The front camera casts
    /// the spell while the mouth is open; nil when the lips or the face were not found.
    var openness: Double? = nil
}

final class Capture: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    // No.029: the session object lives on the capture queue and is published as `previewSession`
    // for the preview layer. A session the system left in a bad state is replaced by a fresh
    // object instead of being patched, because restarting it was the part that never worked.
    private var session = AVCaptureSession()
    @Published private(set) var previewSession = AVCaptureSession()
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
    // State shared by the main queue, the session queue, the frame queue and Vision.
    private let stateLock = NSLock()
    private var active = false
    private var desiredMode = CameraRecovery.Mode.off
    private var cameraToken = 0
    private var analysisEnabled = false
    private var analysisIsFront = false
    private var lastFrameAt: TimeInterval = 0
    private var lastAnalysis: TimeInterval = 0
    /// True once a frame has been published since the last start, so the「準備中」note is cleared
    /// exactly when the camera is really delivering. A session that claims to run but never
    /// delivers a frame must not look ready — that is what the frozen Build 10 screen showed.
    private var statusReady = false
    private var cameraDenied = false
    /// No.028: face passes per second. 10 Hz keeps mouth tracking responsive; 5 Hz is enough
    /// while a 3D creature is composited, and the extra headroom is what keeps the preview smooth
    /// on older phones (Vision on a 1080p frame is ~40-60 ms).
    private var analysisRate: Double = 10
    private var visionBusy = false
    private var watchdog: DispatchSourceTimer?
    private var observers: [NSObjectProtocol] = []
    private var sessionObservers: [NSObjectProtocol] = []
    private var generation = 0 // main queue only
    private var pendingStart: DispatchWorkItem? // main queue only
    @Published private(set) var front = false
    /// No.028-C: the camera the preview is really showing. `front` flips at the tap because the
    /// screen's labels and the cast origin follow it at once, but the preview's mirror only follows
    /// once the session holds that camera: flipping the mirror first is what showed the leaving
    /// camera reversed — 「画面反転しただけ」.
    @Published private(set) var previewFront = false
    @Published private(set) var mouth: MouthSample?
    private var faces: [(id: UUID, center: CGPoint, size: CGSize)] = [] // main queue only
    private var selectedFacePoint: CGPoint?
    @Published private(set) var power: Float = 0
    @Published private(set) var cameraStatus = tr("カメラを準備中")
    /// No.031: the front camera casts while the mouth is open. On by default; a player who would
    /// rather cast only with the button can turn it off (the switch lives on the LIVE panel).
    private var mouthCast = true
    private var mouthFiring = false // main queue only
    private var lastPowerAt: TimeInterval = 0 // main queue only
    // Session queue only.
    private var recovery = CameraRecovery.State()
    private var configured = false
    private var configuredPosition = AVCaptureDevice.Position.back
    private var rebuildsWithoutFrame = 0
    private var lastRebuildAt: TimeInterval = 0
    // Vision queue only: the last aim, so the direction is smoothed between face passes.
    private var lastAim: (x: Double, y: Double)?
    private var lastAimAt: TimeInterval = 0

    private var isActive: Bool { stateLock.lock(); defer{stateLock.unlock()}; return active }
    private var desired: CameraRecovery.Mode { stateLock.lock(); defer{stateLock.unlock()}; return desiredMode }
    private var tokenNow: Int { stateLock.lock(); defer{stateLock.unlock()}; return cameraToken }
    private var lastFrameAge: TimeInterval { stateLock.lock(); defer{stateLock.unlock()}; return ProcessInfo.processInfo.systemUptime-lastFrameAt }

    override init() {
        super.init()
        // No.033: the app manages its own AVAudioSession (playback for the effects, playAndRecord
        // only while a video is recording). The capture session is video-only, so it must not
        // reconfigure or interrupt that session when it starts, stops or is rebuilt.
        session.automaticallyConfiguresApplicationAudioSession = false
        // No.032: recordings take their effects and microphone audio through the shared audio engine.
        media.sfx = sfx
        previewSession = session
        // SwiftUI observes Capture, not its nested MagicMedia. Forward media state so idle
        // capture schedules, recording controls and navigation guards refresh immediately.
        mediaObservation = media.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        installSessionObservers()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName:UIApplication.willEnterForegroundNotification,object:nil,queue:.main){[weak self] _ in
            guard let self=self, self.isActive else{return}
            self.reconcileNow()
        })
        // No.029: one watchdog for the whole lifecycle. It runs on the capture queue and asks the
        // shared policy what to do, so there is exactly one place that starts a camera and no
        // path can leave it stopped.
        let timer = DispatchSource.makeTimerSource(queue:sessionQueue)
        timer.schedule(deadline:.now()+1,repeating:1)
        timer.setEventHandler{[weak self] in self?.heartbeat()}
        timer.resume(); watchdog = timer
    }
    deinit {
        observers.forEach{NotificationCenter.default.removeObserver($0)}
        sessionObservers.forEach{NotificationCenter.default.removeObserver($0)}
        watchdog?.cancel()
    }

    /// No.029: the session observers belong to whichever session object is current, so they are
    /// reinstalled when the session is rebuilt (a stale observer on a retired session would keep
    /// reporting an interruption the app can no longer act on).
    private func installSessionObservers() {
        let center = NotificationCenter.default
        for observer in sessionObservers { center.removeObserver(observer) }
        sessionObservers.removeAll()
        let target = session
        let queue = sessionQueue
        sessionObservers.append(center.addObserver(forName:.AVCaptureSessionWasInterrupted,object:target,queue:nil){[weak self] note in
            let raw = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int) ?? CameraRecovery.otherReason
            queue.async {
                guard let self=self else{return}
                CameraRecovery.noteInterruption(state:&self.recovery, reason:raw, now:ProcessInfo.processInfo.systemUptime)
                // An interruption is a wait the watchdog ends, not a state the user can act on.
                self.publishStatus(tr("カメラ切替中"))
            }
        })
        sessionObservers.append(center.addObserver(forName:.AVCaptureSessionInterruptionEnded,object:target,queue:nil){[weak self] _ in
            queue.async {
                guard let self=self else{return}
                CameraRecovery.noteInterruptionEnded(state:&self.recovery, now:ProcessInfo.processInfo.systemUptime)
                self.reconcile()
            }
        })
        sessionObservers.append(center.addObserver(forName:.AVCaptureSessionRuntimeError,object:target,queue:nil){[weak self] note in
            let code = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.code ?? 0
            queue.async {
                guard let self=self else{return}
                // A runtime error means the graph is gone (media services reset, a device that
                // cannot start). The session is rebuilt, but on a pause: a camera that is
                // permanently unavailable — a simulator has one — otherwise rebuilds in a tight
                // loop and burns the phone while the screen sits there.
                let now = ProcessInfo.processInfo.systemUptime
                NSLog("Capture: runtime error %ld; retrying after a pause", code)
                self.configured = false
                self.recovery.waitUntil = max(self.recovery.waitUntil, now + 6)
                self.recovery.attempts = max(self.recovery.attempts, CameraRecovery.maxAttempts - 1)
                self.publishStatus(tr("カメラ利用不可"))
            }
        })
        sessionObservers.append(center.addObserver(forName:.AVCaptureSessionDidStartRunning,object:target,queue:nil){[weak self] _ in
            queue.async {
                guard let self=self else{return}
                self.recovery.running = true
                self.recovery.requestedAt = ProcessInfo.processInfo.systemUptime
            }
        })
    }

    private func setActive(_ value: Bool) {
        stateLock.lock()
        active = value
        if !value { analysisEnabled = false; visionBusy = false; statusReady = false }
        cameraToken += 1
        stateLock.unlock()
    }

    private func publishStatus(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self=self, self.isActive else{return}
            if self.cameraStatus != text { self.cameraStatus = text }
        }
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

    /// No.028: the screen lowers the face-pass rate when a 3D creature is on stage.
    func setAnalysisRate(_ hz: Double) {
        stateLock.lock(); analysisRate = min(10, max(3, hz)); stateLock.unlock()
    }

    /// No.029: the LIVE screen owns the camera. Entering it asks for a live camera; leaving (or
    /// opening AR) asks for it off. No other screen starts or stops the session, so a late call
    /// cannot leave a screen frozen on its last frame.
    func start() {
        if isActive && desired == .live { return }
        setActive(true)
        stateLock.lock(); cameraDenied = false; stateLock.unlock()
        generation += 1
        sfx.start("live")
        media.onSound={[weak self] name in self?.sfx.ui(name);self?.haptics.play(sound:name)}
        media.onHaptic={[weak self] event in self?.haptics.play(event)}
        requestCamera()
    }
    /// No.031: AR renders through ARKit, so this screen leaves the camera to it and only keeps the
    /// sound-effect mode alive. No.032: the microphone is opened only while a video is recording,
    /// and only for the video's audio track.
    func startAudioOnly() {
        if isActive && desired == .audioOnly { return }
        setActive(true)
        stateLock.lock(); cameraDenied = false; stateLock.unlock()
        generation += 1
        sfx.start("ar")
        setMode(.audioOnly)
    }
    func stop(completion: (() -> Void)? = nil) {
        media.stop(); sfx.stop();haptics.reset();clearFrame()
        setMode(.off); setActive(false)
        power = 0; mouth = nil; mouthFiring = false; lastPowerAt = 0
        sessionQueue.async { [weak self] in
            guard let self=self else{return}
            if self.session.isRunning { self.session.stopRunning() }
            if let completion = completion { DispatchQueue.main.async(execute:completion) }
        }
    }
    func switchCamera() {
        guard !media.busy else {return}
        power=0;mouthFiring=false;lastPowerAt=0;sfx.cancelCast();clearFrame(); front.toggle(); mouth = nil; faces=[]
        stateLock.lock(); selectedFacePoint=nil; cameraToken += 1; statusReady=false; stateLock.unlock()
        // No.028-C: the requested camera goes to the capture queue in the same step as the switch,
        // so the policy is never told 「切り替えた」 while the session still holds the old input. The
        // old camera keeps delivering frames for a moment; only `configure()` can end the switch.
        let position: AVCaptureDevice.Position = front ? .front : .back
        sessionQueue.async { [weak self] in
            guard let self=self else{return}
            CameraRecovery.noteSwitch(state:&self.recovery, now:ProcessInfo.processInfo.systemUptime)
            self.configuredPosition = position
            self.configured = false
            self.reconcile()
        }
        cameraStatus=tr("カメラ切替中")
        if isActive { requestCamera() }
    }
    /// No.031: the front camera casts while the mouth is open. Turning it off drops the power to
    /// zero at once so a spell already flying is the only thing left on screen.
    func setMouthCast(_ enabled: Bool) {
        guard mouthCast != enabled else {return}
        mouthCast = enabled
        if !enabled { power = 0; mouthFiring = false }
    }

    /// Main queue: the owner asked for a mode. Everything else is left to the capture queue.
    private func setMode(_ mode: CameraRecovery.Mode) {
        stateLock.lock(); desiredMode = mode; cameraToken += 1; stateLock.unlock()
        reconcileNow()
    }

    /// Main queue: hand the current position to the capture queue and reconcile there.
    private func reconcileNow() {
        let position: AVCaptureDevice.Position = front ? .front : .back
        sessionQueue.async { [weak self] in
            guard let self=self else{return}
            self.configuredPosition = position
            self.reconcile()
        }
    }

    /// Main queue: ask for permission, then let the watchdog drive the session.
    private func requestCamera(handoff: TimeInterval = 0) {
        let position: AVCaptureDevice.Position = front ? .front : .back
        AVCaptureDevice.requestAccess(for:.video) { granted in
            DispatchQueue.main.async {
                guard self.isActive else { return }
                // A newer tap already asked for something else: it owns the next request.
                guard (self.front ? AVCaptureDevice.Position.front : .back) == position else { return }
                guard granted else {
                    self.stateLock.lock(); self.cameraDenied = true; self.statusReady = false; self.stateLock.unlock()
                    self.cameraStatus = tr("カメラ許可が必要（設定で変更）")
                    return
                }
                self.stateLock.lock(); self.cameraDenied = false; self.desiredMode = .live; self.statusReady = false; self.stateLock.unlock()
                if self.cameraStatus.isEmpty { self.cameraStatus = tr("カメラを準備中") }
                // No.028-C: only the camera that was asked for is handed on. Whether the session
                // has to be rebuilt is decided against the input it really holds, so a request for
                // the camera it already has does not restart a working preview.
                let apply = { [weak self] in
                    guard let self=self else{return}
                    self.sessionQueue.async {
                        self.configuredPosition = position
                        self.reconcile()
                    }
                }
                if handoff > 0 {
                    let item = DispatchWorkItem(block: apply)
                    self.pendingStart?.cancel()
                    self.pendingStart = item
                    DispatchQueue.main.asyncAfter(deadline:.now()+handoff, execute:item)
                } else {
                    apply()
                }
            }
        }
    }

    /// Called by the AR screen when it closes: the camera comes back only after ARKit has really
    /// let the device go, so the first start is not answered with「他のアプリが使用中」.
    func resumeAfterAR() {
        guard isActive else { return }
        requestCamera(handoff: CameraRecovery.arHandoff)
    }

    /// session queue only. One decision, one action.
    private func reconcile() {
        let now = ProcessInfo.processInfo.systemUptime
        stateLock.lock(); let frameAt = lastFrameAt; stateLock.unlock()
        if session.isRunning, frameAt > 0, now - frameAt <= CameraRecovery.silentTimeout {
            // A frame arrived since the last tick: the pipeline is healthy whatever it was doing.
            CameraRecovery.noteFrame(state:&recovery, now:frameAt)
            rebuildsWithoutFrame = 0
        }
        // No.028-C: whether the session really holds the camera that was asked for. A switch is
        // settled by this, not by frames — the camera being left keeps delivering them.
        let wired = inputPosition == wantedPosition
        let action = CameraRecovery.decide(mode:desired, wired:wired, running:session.isRunning, state:&recovery, now:now)
        switch action {
        case .none, .wait:
            break
        case .stop:
            if session.isRunning { session.stopRunning() }
            stateLock.lock(); analysisEnabled = false; analysisIsFront = false; stateLock.unlock()
            recovery.running = false
        case .start:
            if configured && wired && !session.isRunning {
                // Reusing a configured session: a stop cleared the analysis flags, so they come
                // back with the session (otherwise the preview runs but no frame is ever
                // analysed and the “準備中” note would never clear).
                stateLock.lock()
                analysisEnabled = true
                analysisIsFront = configuredPosition == .front
                lastFrameAt = 0
                statusReady = false
                stateLock.unlock()
                session.startRunning()
                recovery.requestedAt = ProcessInfo.processInfo.systemUptime
            } else {
                configure()
            }
        case .restart:
            if session.isRunning { session.stopRunning() }
            configured = false
            configure()
        case .rebuild:
            rebuildSession()
        }
    }
    /// Session queue only: the position the main queue last asked for.
    private var wantedPosition: AVCaptureDevice.Position { configuredPosition }

    /// Session queue only: the camera the session really holds, or nil while it has no input. The
    /// pair with `configuredPosition` is what tells a finished switch from a requested one.
    private var inputPosition: AVCaptureDevice.Position? {
        session.inputs.compactMap { ($0 as? AVCaptureDeviceInput)?.device.position }.first
    }

    /// session queue only. Builds (or rebuilds) the input and output of the current session.
    private func configure() {
        guard desired == .live else { return }
        let position = configuredPosition
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for:.video, position:position),
              let input = try? AVCaptureDeviceInput(device:device) else {
            publishStatus(tr("カメラ利用不可"))
            recovery.running = false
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
        lastFrameAt = 0
        statusReady = false
        stateLock.unlock()
        configured = ok && wired
        if ok && !session.isRunning { session.startRunning() }
        recovery.running = session.isRunning
        recovery.requestedAt = ProcessInfo.processInfo.systemUptime
        if ok && wired {
            // No.028-C: the preview mirrors the camera it is showing, and only that one. Until this
            // point the preview was still the other camera, so its mirror must not have moved yet.
            DispatchQueue.main.async { [weak self] in
                guard let self=self else{return}
                let showing = position == .front
                if self.previewFront != showing { self.previewFront = showing }
            }
        }
        publishStatus(ok && wired ? tr("カメラを準備中") : tr("カメラ利用不可"))
    }

    /// session queue only. No.028/029: last-resort recovery. The old session is emptied and then
    /// replaced by a fresh object, because a session the system left in a bad state keeps failing
    /// however often it is restarted.
    private func rebuildSession() {
        let started = ProcessInfo.processInfo.systemUptime
        if started - lastRebuildAt < 3 {
            // Two rebuilds within three seconds is a camera that cannot start, not a stalled one.
            recovery.waitUntil = started + 2
            return
        }
        lastRebuildAt = started
        NSLog("Capture: rebuilding the capture session after repeated silence")
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.commitConfiguration()
        stateLock.lock(); analysisEnabled = false; statusReady = false; lastFrameAt = 0; stateLock.unlock()
        let fresh = AVCaptureSession()
        fresh.automaticallyConfiguresApplicationAudioSession = false
        session = fresh
        installSessionObservers()
        DispatchQueue.main.async { [weak self] in
            guard let self=self else{return}
            if self.previewSession !== fresh { self.previewSession = fresh }
        }
        configured = false
        rebuildsWithoutFrame += 1
        if rebuildsWithoutFrame >= 2 { publishStatus(tr("カメラ利用不可")) }
        recovery = CameraRecovery.State()
        recovery.requestedAt = ProcessInfo.processInfo.systemUptime
        configure()
    }

    /// session queue only. Runs once a second; a live camera with no frames is recovered instead
    /// of sitting on its last picture forever.
    private func heartbeat() {
        if isActive, desired == .live, lastFrameAge > 2.0 {
            NSLog("Capture: no frame for %.1f s while the camera is wanted", lastFrameAge)
        }
        reconcile()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameLock.lock(); latestFrame=buffer; latestTime=now; frameLock.unlock()
        stateLock.lock()
        lastFrameAt = now
        let clearNote = analysisEnabled && !statusReady
        if clearNote { statusReady = true }
        let enabled=analysisEnabled, token=cameraToken, frontSide=analysisIsFront
        let perSecond = analysisRate
        let due = enabled && !visionBusy && now-lastAnalysis >= 1.0/perSecond
        if due { lastAnalysis = now; visionBusy = true }
        stateLock.unlock()
        if clearNote { publishStatus("") }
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
                    if frontSide && points.isEmpty {
                        sample = nil
                    } else {
                        let x = frontSide ? points.reduce(CGFloat(0)) { $0 + $1.x } / CGFloat(max(1,points.count)) : 0.5
                        let y = frontSide ? points.reduce(CGFloat(0)) { $0 + $1.y } / CGFloat(max(1,points.count)) : 0.5
                        let b = face.boundingBox
                        var aim: CGPoint? = nil
                        var confidence = 0.0
                        if frontSide {
                            // No.029: the nose tip is the most forward point of the face, so its
                            // offset inside the face box is the head's yaw and pitch without
                            // depending on a pose sign convention, and the lip corners give the
                            // roll. Both are read in the same image space as the mouth point.
                            let nose = face.landmarks?.nose?.normalizedPoints ?? []
                            var noseX = 0.5, noseY = 0.5
                            if !nose.isEmpty {
                                noseX = nose.reduce(CGFloat(0)) { $0 + $1.x } / CGFloat(nose.count)
                                noseY = nose.reduce(CGFloat(0)) { $0 + $1.y } / CGFloat(nose.count)
                            }
                            var cornerAngle: Double? = nil
                            if points.count >= 4,
                               let left = points.min(by: { $0.x < $1.x }),
                               let right = points.max(by: { $0.x < $1.x }),
                               Double(right.x - left.x) > 0.01 {
                                cornerAngle = atan2(-Double(right.y - left.y), Double(right.x - left.x))
                            }
                            let solved = MouthAimCore.solve(.init(hasNose: !nose.isEmpty,
                                                                  noseX: Double(noseX), noseY: Double(noseY),
                                                                  cornerAngle: cornerAngle,
                                                                  hasMouth: !points.isEmpty))
                            let dt = self.lastAimAt == 0 ? 1.0/10.0 : max(0.01, now - self.lastAimAt)
                            let smoothed = MouthAimCore.smooth(previous: self.lastAim, target: solved, dt: dt)
                            self.lastAim = (smoothed.x, smoothed.y)
                            self.lastAimAt = now
                            aim = CGPoint(x: smoothed.x, y: smoothed.y)
                            confidence = smoothed.confidence
                        } else {
                            self.lastAim = nil
                            self.lastAimAt = 0
                        }
                        // No.031: the lips are the only cast control left on the front camera;
                        // how far apart they are becomes the spell's strength.
                        var openness: Double? = nil
                        if frontSide, let inner = face.landmarks?.innerLips?.normalizedPoints, inner.count >= 2 {
                            openness = MouthOpenCore.measure(
                                innerLips: inner.map { (x: Double($0.x), y: Double($0.y)) },
                                outerLips: points.map { (x: Double($0.x), y: Double($0.y)) })
                        }
                        sample = MouthSample(point: CGPoint(x:b.minX + x*b.width, y:1-b.minY-y*b.height),
                                             imageSize: size, time: now,
                                             direction: aim, aimConfidence: confidence,
                                             openness: openness)
                    }
                } else {
                    self.lastAim = nil
                    self.lastAimAt = 0
                }
            } catch { sample = nil }
            let result = sample
            DispatchQueue.main.async {
                self.stateLock.lock(); self.visionBusy=false; let live=self.active, current=self.cameraToken; self.stateLock.unlock()
                guard live, current == token else {return}
                self.mouth = result; self.faces = detected
                self.applyMouthPower(result, now: now)
            }
        }
    }

    /// Main queue. Turns the lip opening of this face pass into the spell's strength. Only the front
    /// camera does this — on the back camera the faces in the picture belong to other people.
    private func applyMouthPower(_ sample: MouthSample?, now: TimeInterval) {
        guard mouthCast, front else { power = 0; mouthFiring = false; lastPowerAt = 0; return }
        let dt = lastPowerAt == 0 ? 0.1 : now - lastPowerAt
        lastPowerAt = now
        let target = MouthOpenCore.target(openness: sample?.openness, firing: mouthFiring)
        mouthFiring = target > 0
        let next = Float(MouthOpenCore.smooth(previous: Double(power), target: target, dt: dt))
        let changed = next == 0 ? power != 0 : abs(next - power) >= 0.005
        if changed { power = next }
    }

}
final class CameraLayerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var front = false
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    override func layoutSubviews() { super.layoutSubviews(); apply() }
    /// No.028-C: the connection exists only once a session is attached and is replaced with the
    /// session, so the mirror is applied wherever the view or its session changes.
    /// No.034: only write a value that really differs. SwiftUI re-runs updateUIView for every face
    /// pass (6-10 Hz) and this used to set videoOrientation / isVideoMirrored on every update;
    /// AVFoundation answers a write on a live preview connection by re-laying out the layer, and
    /// with videoGravity .resizeAspectFill that is what made the preview visibly zoom in and out
    /// while the user was watching it record.
    func apply() {
        guard let c=preview.connection else { return }
        if c.isVideoOrientationSupported, c.videoOrientation != .portrait { c.videoOrientation = .portrait }
        if c.isVideoMirroringSupported {
            if c.automaticallyAdjustsVideoMirroring { c.automaticallyAdjustsVideoMirroring = false }
            if c.isVideoMirrored != front { c.isVideoMirrored = front }
        }
    }
}
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let front: Bool
    func makeUIView(context: Context) -> CameraLayerView {
        let view=CameraLayerView(); view.backgroundColor = .black; view.front=front; view.preview.session=session; view.preview.videoGravity = .resizeAspectFill; view.apply(); return view
    }
    func updateUIView(_ view: CameraLayerView, context: Context) {
        // No.029: the session object is replaced when it has to be rebuilt.
        if view.preview.session !== session { view.preview.session = session }
        // No.034: apply() is idempotent now, and the unconditional setNeedsLayout() is gone: a
        // layout pass on every face pass re-applied the connection and re-laid out the preview.
        view.front=front; view.apply()
    }
}


// Only camera + effect layers are exported; no UI. No.032 (ported from No.027) writes the
// effects + microphone mix as an AAC audio track next to the H.264 video (RecordingAudio).
final class MagicMedia: ObservableObject {
    var onSound:((String)->Void)?
    /// No.032: the shared effect engine that also carries the recorded microphone audio.
    weak var sfx:MagicAudio?
    /// No.028-C: the outcome of a capture, so 設定「バイブ」 can confirm or warn.
    var onHaptic:((HapticCore.Event)->Void)?
    @Published private(set) var recording=false
    @Published private(set) var busy=false
    @Published private(set) var status=""
    @Published private(set) var lastShareURL:URL?
    /// No.029: a save that worked is announced over the camera, not only in a caption.
    @Published private(set) var toast:String?
    /// No.029: set when only the Settings app can allow saving; the UI opens it.
    @Published private(set) var settingsHint:String?
    private var toastWork:DispatchWorkItem?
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
    func start() {
        guard !busy,MagicEditionAccess.video else{return}
        recording=true; busy=true
        let uptime=ProcessInfo.processInfo.systemUptime
        started=uptime; last=0; dimensions = .zero; status=tr("● 録画中（最大15秒）")
        encodeQueue.async { self.count=0; self.encodeFailed=false; self.pendingAudio.removeAll() }
        // No.032: the effect engine has to be in place before rec_start so the cue itself is recorded.
        audioRequested=sfx?.beginRecording(started:uptime,emit:{[weak self] chunk in self?.audioArrived(chunk)}) ?? false
        onSound?("rec_start")
        DispatchQueue.main.asyncAfter(deadline:.now()+15) { [weak self] in if let self, self.recording, ProcessInfo.processInfo.systemUptime-self.started>=14.9 {self.stop()} }
    }
    /// No.034: 30 fps target for video (was 15). Build 17 landed at ~5 fps (68 frames in 13.7 s):
    /// a 15 fps admission cap, a 1080p camera→CGImage→UIImage→CGImage→CIImage round trip per
    /// frame, and a main-thread SceneKit snapshot that also resized the on-screen 3D view.
    static let videoFrameInterval:TimeInterval=1.0/30.0
    func wantsFrame(_ now:TimeInterval)->Bool { photo || (recording && now-last>=MagicMedia.videoFrameInterval-0.002) }
    /// Main thread: one frame of admission, shared by every ingest path.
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
    /// Main thread. The LIVE camera path (No.034). Admission is cheap and happens first; `layers`
    /// renders the overlay only for a frame the encoder really takes — the old code drew the
    /// SwiftUI canvas and a SceneKit snapshot on every tick and admit() then threw the frame away
    /// while the encoder was busy. `layers` receives the output pixel size and returns the overlay
    /// layers bottom to top, each one stretched over the camera image in output pixels (the same
    /// layout the single UIGraphics bitmap used to draw).
    func ingest(buffer:CVPixelBuffer,viewSize:CGSize,now:TimeInterval,layers:(CGSize)->[CGImage]) {
        guard let (size,shot,recordingStart)=admit(viewSize,now:now) else{return}
        let slot=frameSlot
        let parts=layers(size)
        encodeQueue.async { [weak self] in
            defer {slot.signal()}
            guard let self=self else{return}
            guard let composite=self.composite(buffer:buffer,layers:parts,viewSize:viewSize,size:size) else{return}
            self.accept(composite,size:size,now:now,recordingStart:recordingStart,photo:shot)
        }
    }
    /// Main thread: a full-frame UIImage pair (debug media smoke). Stills and video both work.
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
            guard let cg=image.cgImage else{return}
            self.accept(CIImage(cgImage:cg),size:size,now:now,recordingStart:recordingStart,photo:shot)
        }
    }
    // AR renders camera + virtual objects in one view; the interface is not exported.
    func ingestComposite(_ image:UIImage,viewSize:CGSize,now:TimeInterval) {
        guard let cg=image.cgImage else{return}
        guard let (size,shot,recordingStart)=admit(viewSize,now:now) else{return}
        let slot=frameSlot
        encodeQueue.async { [weak self] in
            defer {slot.signal()}
            guard let self=self else{return}
            let w=CGFloat(cg.width),h=CGFloat(cg.height)
            guard w>0,h>0 else{return}
            let target=CGRect(origin:.zero,size:size)
            let placed=CIImage(cgImage:cg).transformed(by:CGAffineTransform(scaleX:size.width/w,y:size.height/h)).cropped(to:target)
            self.accept(placed,size:size,now:now,recordingStart:recordingStart,photo:shot)
        }
    }
    /// Encode queue only. No.034: the camera pixel buffer and the overlay layers become one Core
    /// Image graph at the output size. Nothing is turned into a CGImage on the way: the old route
    /// read the 1080p camera frame back to the CPU (`ci.createCGImage`), drew it and the overlay
    /// into a UIGraphics bitmap (a second CGImage), then uploaded that to Core Image again for
    /// `ci.render` — three full-size copies per frame, which is what held recording at ~5 fps.
    private func composite(buffer:CVPixelBuffer,layers:[CGImage],viewSize:CGSize,size:CGSize)->CIImage? {
        let source=CIImage(cvPixelBuffer:buffer)
        let extent=source.extent
        guard extent.width>0,extent.height>0,viewSize.width>0,viewSize.height>0 else{return nil}
        let target=CGRect(origin:.zero,size:size)
        // Aspect fill of the camera into the view size, then the same view-size→output-size mapping
        // the UIGraphics path used (MediaMath rounds the output width to 16 px).
        let scale=max(viewSize.width/extent.width,viewSize.height/extent.height)
        let w=extent.width*scale,h=extent.height*scale
        let sx=size.width/viewSize.width,sy=size.height/viewSize.height
        let frame=CGRect(x:(viewSize.width-w)/2*sx,y:(viewSize.height-h)/2*sy,width:w*sx,height:h*sy)
        var result=source
            .transformed(by:CGAffineTransform(scaleX:frame.width/extent.width,y:frame.height/extent.height))
            .transformed(by:CGAffineTransform(translationX:frame.minX,y:frame.minY))
            .cropped(to:target)
        for layer in layers {
            let lw=CGFloat(layer.width),lh=CGFloat(layer.height)
            guard lw>0,lh>0 else{continue}
            let placed=CIImage(cgImage:layer).transformed(by:CGAffineTransform(scaleX:size.width/lw,y:size.height/lh))
            result=placed.composited(over:result)
        }
        return result.cropped(to:target)
    }
    /// encode queue only.
    private func accept(_ image:CIImage,size:CGSize,now:TimeInterval,recordingStart:TimeInterval,photo shot:Bool) {
        if shot {savePhoto(image,size:size); return}
        // Frames admitted before stop must finish before the queued writer finalization.
        guard !encodeFailed else{return}
        do {
            if writer == nil {try setup(size)}
            guard let writer,let input,let adapter,writer.status == .writing else{throw NSError(domain:"MagicMedia",code:1)}
            guard input.isReadyForMoreMediaData, let pool=adapter.pixelBufferPool else{return}
            var buffer:CVPixelBuffer?; guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer)==kCVReturnSuccess,let buffer else{return}
            ci.render(image,to:buffer)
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
        // No.032: AAC track fed with the 44.1 kHz mono mixed PCM (effects + microphone).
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
        // No.032: flush the audio pipeline first so its last chunks reach encodeQueue before the
        // finish block marks both inputs finished.
        if let sfx, sfx.isRecordingAudio {
            sfx.endRecording { [weak self] in self?.finishVideo() }
        } else {
            finishVideo()
        }
    }
    /// Encode queue: finish both tracks after the audio has been flushed.
    private func finishVideo() {
        encodeQueue.async { [weak self] in
            guard let self=self else{return}
            guard !self.encodeFailed else{return}
            guard self.count>0,let writer=self.writer,let input=self.input,let url=self.url else {
                self.fail(tr("録画できる映像がありません")); return
            }
            input.markAsFinished(); self.audioInput?.markAsFinished()
            self.writer=nil; self.input=nil; self.audioInput=nil; self.adapter=nil; self.url=nil
            writer.finishWriting { DispatchQueue.main.async { if writer.status == .completed {self.saveVideo(url)} else {try? FileManager.default.removeItem(at:url); self.busy=false;self.status=tr("動画生成に失敗しました");self.onHaptic?(.failed)} } }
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
    /// Encode queue only: finish cleanup before unlocking UI for a new recording.
    private func fail(_ message:String){
        guard !encodeFailed else{return}
        encodeFailed=true
        writer?.cancelWriting(); writer=nil; input=nil; audioInput=nil; adapter=nil; pendingAudio.removeAll()
        if let url {try? FileManager.default.removeItem(at:url)}; url=nil
        DispatchQueue.main.async { [weak self] in
            guard let self=self else{return}
            self.recording=false; self.busy=false; self.photo=false; self.status=message
        }
        DispatchQueue.main.async { [weak self] in self?.sfx?.cancelRecording() }
    }
    /// encode queue only: the still composite (a CIImage) becomes one UIImage for Photos.
    private func savePhoto(_ image:CIImage,size:CGSize){
        guard let cg=ci.createCGImage(image,from:CGRect(origin:.zero,size:size)) else{return}
        savePhoto(UIImage(cgImage:cg))
    }
    private func savePhoto(_ image:UIImage){
        let share=FileManager.default.temporaryDirectory.appendingPathComponent("BLOW-MAGIC-"+UUID().uuidString+".jpg")
        var shareFile:URL?=nil
        if let jpeg=image.jpegData(compressionQuality:0.95) {
            do {try jpeg.write(to:share,options:.atomic);shareFile=share}catch{}
        }
        save(cleanup:shareFile) { PHAssetChangeRequest.creationRequestForAsset(from:image) }
    }
    private func saveVideo(_ url:URL){
        guard FileManager.default.fileExists(atPath:url.path) else {
            DispatchQueue.main.async { [weak self] in
                guard let self=self else{return}
                self.busy=false; self.status=tr("動画生成に失敗しました"); self.onHaptic?(.failed)
            }
            return
        }
        save(cleanup:url) { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL:url) }
    }
    deinit {if let lastShareURL {try? FileManager.default.removeItem(at:lastShareURL)}}

    // No.029: the save path is a decision (PhotoSave) followed by one prompt and one write.
    // Whatever the user's stored answer is, the screen ends in one of three honest outcomes:
    // saved (toast), failed (message) or refused with a button that opens Settings. The old code
    // printed the refused note and stopped — which is exactly what the device showed after both
    // a photo and a video — and it never looked at the full-access switch or offered Settings.
    private func save(cleanup:URL?=nil, changes:@escaping ()->Void){
        let addOnly=PhotoAccess(PHPhotoLibrary.authorizationStatus(for:.addOnly))
        let readWrite=PhotoAccess(PHPhotoLibrary.authorizationStatus(for:.readWrite))
        switch PhotoSave.step(addOnly:addOnly, readWrite:readWrite) {
        case .write:
            performSave(cleanup:cleanup, changes:changes)
        case .requestAddOnly:
            PHPhotoLibrary.requestAuthorization(for:.addOnly) { [weak self] _ in
                self?.afterPrompt(cleanup:cleanup, changes:changes)
            }
        case .requestReadWrite:
            PHPhotoLibrary.requestAuthorization(for:.readWrite) { [weak self] _ in
                self?.afterPrompt(cleanup:cleanup, changes:changes)
            }
        case .blocked:
            blockSave(cleanup:cleanup)
        }
    }
    /// The answer is whatever the user just chose — read it back rather than trusting the value
    /// the prompt was called with, which for a pre-answered level never changes.
    private func afterPrompt(cleanup:URL?, changes:@escaping ()->Void) {
        let addOnly=PhotoAccess(PHPhotoLibrary.authorizationStatus(for:.addOnly))
        let readWrite=PhotoAccess(PHPhotoLibrary.authorizationStatus(for:.readWrite))
        guard PhotoSave.writeLevel(addOnly:addOnly, readWrite:readWrite) != nil else {
            blockSave(cleanup:cleanup); return
        }
        performSave(cleanup:cleanup, changes:changes)
    }
    private func performSave(cleanup:URL?, changes:@escaping ()->Void) {
        PHPhotoLibrary.shared().performChanges(changes){ [weak self] ok,error in
            DispatchQueue.main.async {
                guard let self=self else{return}
                if ok {
                    self.status=tr("写真アプリに保存しました")
                    self.flash(tr("写真アプリに保存しました"))
                    self.onHaptic?(.saved)
                    if let old=self.lastShareURL,old != cleanup {try? FileManager.default.removeItem(at:old)}
                    self.lastShareURL=cleanup
                } else {
                    NSLog("MagicMedia: photo library write failed: %@", String(describing:error))
                    self.status=tr("保存に失敗しました")
                    self.onHaptic?(.failed)
                    if let cleanup {try? FileManager.default.removeItem(at:cleanup)}
                }
                self.busy=false
            }
        }
    }
    private func blockSave(cleanup:URL?) {
        DispatchQueue.main.async { [weak self] in
            guard let self=self else{return}
            self.status=tr("写真ライブラリへの追加許可が必要です")
            self.settingsHint=PhotoSave.message(for:.blocked)
            self.onHaptic?(.failed)
            if let cleanup {try? FileManager.default.removeItem(at:cleanup)}
            self.busy=false
        }
    }
    func dismissSettingsHint(){settingsHint=nil}
    func openSettings(){
        settingsHint=nil
        guard let url=URL(string:UIApplication.openSettingsURLString) else{return}
        UIApplication.shared.open(url)
    }
    private func flash(_ text:String){
        toast=text
        toastWork?.cancel()
        let work=DispatchWorkItem { [weak self] in self?.toast=nil }
        toastWork=work
        DispatchQueue.main.asyncAfter(deadline:.now()+2.6,execute:work)
    }
}

extension PhotoAccess {
    init(_ status: PHAuthorizationStatus) {
        switch status {
        case .authorized: self = .authorized
        case .limited: self = .limited
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .notDetermined: self = .notDetermined
        @unknown default: self = .denied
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
                if FileManager.default.fileExists(atPath:dest.path) {try? FileManager.default.removeItem(at:dest)}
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

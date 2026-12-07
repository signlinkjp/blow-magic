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
    private let cameraQueue = DispatchQueue(label:"magic.camera")
    private let audioQueue = DispatchQueue(label:"magic.audio")
    private let audioSlot=DispatchSemaphore(value:1)
    private let engine = AVAudioEngine()
    private var tapInstalled = false
    private var detector = EnhancedBreathDetector()
    private var active = false // main queue only
    private var generation = 0
    @Published private(set) var front = false
    @Published private(set) var mouth: MouthSample?
    private var faces: [(id: UUID, center: CGPoint, size: CGSize)] = []
    private var selectedFacePoint: CGPoint?
    func selectFace(at point: CGPoint, in view: CGSize) -> Bool {
        guard !front else { return false }
        let candidates = faces.compactMap { face -> (UUID, CGFloat)? in
            guard let (x,y) = MagicMath.aspectFill(x:face.center.x,y:face.center.y,iw:face.size.width,ih:face.size.height,w:view.width,h:view.height) else { return nil }
            let distance = hypot(CGFloat(x)-point.x,CGFloat(y)-point.y)
            return distance < min(view.width,view.height)*0.20 ? (face.id,distance) : nil
        }
        guard let id = candidates.min(by: {$0.1 < $1.1})?.0 else { return false }
        selectedFacePoint=faces.first(where: {$0.id == id})?.center; return true
    }
    private let videoOutput = AVCaptureVideoDataOutput()
    private var cameraToken = 0 // main only
    private var analysisToken = 0 // camera queue only
    private var analysisEnabled = false
    private var analysisIsFront = false
    private var lastAnalysis: TimeInterval = 0
    private let faceRequest = VNDetectFaceLandmarksRequest()
    private var micEnabled = true
    @Published private(set) var power: Float = 0
    @Published private(set) var cameraStatus = tr("カメラを準備中")
    @Published private(set) var micStatus = tr("マイクを準備中")
    private var sensitivity: Float = 1 // audio queue only

    func setSensitivity(_ value: Float) { audioQueue.async { self.sensitivity = value } }
    func start() {
        guard !active else { return }; active = true; generation += 1
        sfx.start("live",mic:micEnabled);media.onSound={[weak self] name in self?.sfx.ui(name)};requestCamera(); requestMic()
    }
    func startAudioOnly() {
        guard !active else { return }; active = true; generation += 1; sfx.start("ar",mic:micEnabled);requestMic()
    }
    func stop(completion: (() -> Void)? = nil) {
        media.stop(); sfx.stop();clearFrame(); active = false; generation += 1; cameraToken += 1; power = 0; mouth = nil
        cameraQueue.async { if self.session.isRunning { self.session.stopRunning() }; self.analysisEnabled = false; if let completion = completion { DispatchQueue.main.async(execute:completion) } }
        stopMic()
    }
    func switchCamera() { guard !media.busy else {return}; power=0;sfx.cancelCast();cameraStatus=tr("カメラ切替中"); clearFrame(); front.toggle(); mouth = nil; faces=[]; selectedFacePoint=nil; if active { requestCamera() } }
    func setMic(_ enabled: Bool) {
        guard micEnabled != enabled else {return}
        micEnabled = enabled;sfx.setMic(enabled);generation += 1; power = 0
        if enabled && active { requestMic() } else { stopMic(); micStatus = tr("息検知 OFF") }
    }
    private func requestCamera() {
        cameraStatus=tr("カメラ準備中"); cameraToken += 1; let token = cameraToken; let position: AVCaptureDevice.Position = front ? .front : .back
        AVCaptureDevice.requestAccess(for:.video) { granted in
            DispatchQueue.main.async {
                guard self.active, self.cameraToken == token, (self.front ? AVCaptureDevice.Position.front : .back) == position else { return }
                guard granted else { self.cameraStatus = tr("カメラ許可が必要（設定で変更）"); return }
                self.cameraQueue.async {
                    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for:.video, position:position), let input = try? AVCaptureDeviceInput(device:device) else {
                        DispatchQueue.main.async { self.cameraStatus = tr("カメラ利用不可") }; return
                    }
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .high
                    let old = self.session.inputs
                    old.forEach { self.session.removeInput($0) }
                    let ok = self.session.canAddInput(input)
                    if ok { self.session.addInput(input) } else { old.forEach { if self.session.canAddInput($0) { self.session.addInput($0) } } }
                    if ok && !self.session.outputs.contains(where: { $0 === self.videoOutput }) && self.session.canAddOutput(self.videoOutput) {
                        self.videoOutput.alwaysDiscardsLateVideoFrames = true
                        self.videoOutput.setSampleBufferDelegate(self, queue:self.cameraQueue)
                        self.session.addOutput(self.videoOutput)
                    }
                    if let c = self.videoOutput.connection(with:.video) {
                        if c.isVideoOrientationSupported { c.videoOrientation = .portrait }
                        if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = position == .front }
                    }
                    self.clearFrame(); self.analysisToken = token; self.analysisEnabled = ok && self.session.outputs.contains(where: { $0 === self.videoOutput }); self.analysisIsFront = position == .front; self.lastAnalysis = 0
                    self.session.commitConfiguration()
                    if ok && !self.session.isRunning { self.session.startRunning() }
                    let ready=self.analysisEnabled
                    DispatchQueue.main.async { if self.active && self.cameraToken == token { self.cameraStatus = ready ? "" : tr("カメラ切替失敗") } }
                }
            }
        }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard analysisEnabled, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameLock.lock(); latestFrame=buffer; latestTime=now; frameLock.unlock()
        guard now - lastAnalysis >= 0.10 else {return}
        lastAnalysis = now; let token = analysisToken
        var sample: MouthSample?
        var detectedFaces: [(id: UUID, center: CGPoint, size: CGSize)] = []
        do {
            try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:]).perform([faceRequest])
            let observations = faceRequest.results ?? []
            detectedFaces = observations.map { face in let b=face.boundingBox; return (face.uuid,CGPoint(x:b.midX*CGFloat(CVPixelBufferGetWidth(buffer)),y:(1-b.midY)*CGFloat(CVPixelBufferGetHeight(buffer))),CGSize(width:CVPixelBufferGetWidth(buffer),height:CVPixelBufferGetHeight(buffer))) }
            let chosen = (selectedFacePoint.flatMap { target in observations.min(by: { a,b in
                let size=CGSize(width:CVPixelBufferGetWidth(buffer),height:CVPixelBufferGetHeight(buffer))
                func distance(_ face: VNFaceObservation) -> CGFloat { let box=face.boundingBox; return hypot(box.midX*size.width-target.x,(1-box.midY)*size.height-target.y) }
                return distance(a)<distance(b)
            }) }) ?? observations.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height })
            if let chosen=chosen, selectedFacePoint != nil { let b=chosen.boundingBox; selectedFacePoint=CGPoint(x:b.midX*CGFloat(CVPixelBufferGetWidth(buffer)),y:(1-b.midY)*CGFloat(CVPixelBufferGetHeight(buffer))) }
            if let face = chosen {
                let points = face.landmarks?.outerLips?.normalizedPoints ?? []
                let isFront = analysisIsFront
                if isFront && points.isEmpty { DispatchQueue.main.async { if self.cameraToken == token { self.mouth = nil } }; return }
                let x = isFront ? points.reduce(CGFloat(0)) { $0 + $1.x } / CGFloat(points.count) : 0.5
                let y = isFront ? points.reduce(CGFloat(0)) { $0 + $1.y } / CGFloat(points.count) : 0.5
                let b = face.boundingBox
                sample = MouthSample(point: CGPoint(x:b.minX + x*b.width, y:1-b.minY-y*b.height), imageSize: CGSize(width:CVPixelBufferGetWidth(buffer), height:CVPixelBufferGetHeight(buffer)), time: now)
            }
        } catch { sample = nil }
        let result = sample
        let faceSnapshot = detectedFaces
        DispatchQueue.main.async { if self.active && self.cameraToken == token { self.mouth = result; self.faces = faceSnapshot } }
    }
    private func requestMic() {
        guard micEnabled else { return }
        let token = generation
        AVCaptureDevice.requestAccess(for:.audio) { granted in
            DispatchQueue.main.async {
                guard self.active, self.micEnabled, self.generation == token else { return }
                guard granted else { self.micStatus = tr("マイク許可なし・タッチで操作"); return }
                self.audioQueue.async {
                    guard !self.engine.isRunning else {
                        DispatchQueue.main.async { if self.active && self.generation == token { self.micStatus = tr("息検知 ON") } }; return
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
                                defer{self.audioSlot.signal()}
                                guard self.engine.isRunning else { return }
                                let p = self.detector.process(pcm, sensitivity:self.sensitivity,sampleRate:format.sampleRate,suppressed:self.sfx.blocksMic())
                                DispatchQueue.main.async { if self.active && self.micEnabled && self.generation == token { let next:Float=self.sfx.blocksMic() ? 0:p;if next==0 ? self.power != 0:abs(next-self.power)>=0.005 {self.power=next} } }
                            }
                        }
                        self.tapInstalled = true; self.engine.prepare(); try self.engine.start()
                        DispatchQueue.main.async { if self.active && self.generation == token { self.micStatus = tr("息検知 ON") } }
                    } catch {
                        self.engine.stop(); if self.tapInstalled { self.engine.inputNode.removeTap(onBus:0); self.tapInstalled = false }
                        try? AVAudioSession.sharedInstance().setActive(false)
                        DispatchQueue.main.async { if self.active && self.generation == token { self.power = 0; self.micStatus = tr("マイク利用不可・タッチで操作") } }
                    }
                }
            }
        }
    }
    private func stopMic() {
        let keepPlayback=active && !micEnabled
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
    @Published private(set) var recording=false
    @Published private(set) var busy=false
    @Published private(set) var status=""
    private var photo=false
    private var photoToken=0
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adapter: AVAssetWriterInputPixelBufferAdaptor?
    private var url: URL?
    private var started: TimeInterval=0
    private var last: TimeInterval=0
    private var count=0
    private var dimensions=CGSize.zero
    private let ci=CIContext()
    func requestPhoto() { guard !busy else{return}; photo=true;onSound?("ui_shutter"); photoToken+=1; let token=photoToken; busy=true; status=tr("写真を準備中"); DispatchQueue.main.asyncAfter(deadline:.now()+2) { if self.photo && self.photoToken==token {self.photo=false; self.busy=false; self.status=tr("カメラ映像を取得できません")} } }
    func start() { guard !busy,MagicEditionAccess.video else{return}; recording=true; onSound?("rec_start");busy=true; started=ProcessInfo.processInfo.systemUptime; last=0; count=0; status=tr("● 録画中（最大15秒・無音）"); DispatchQueue.main.asyncAfter(deadline:.now()+15) { [weak self] in if let self, self.recording, ProcessInfo.processInfo.systemUptime-self.started>=14.9 {self.stop()} } }
    func wantsFrame(_ now:TimeInterval)->Bool { photo || (recording && now-last>=1.0/15.0 && (input?.isReadyForMoreMediaData ?? true)) }
    func ingest(camera:UIImage, overlay:UIImage, viewSize:CGSize, now:TimeInterval) {
        guard wantsFrame(now),viewSize.width>0,viewSize.height>0 else{return}
        let size:CGSize
        if recording && writer != nil {size=dimensions} else {
            guard let (w,h)=MediaMath.dimensions(width:Double(viewSize.width),height:Double(viewSize.height),video:!photo) else{return}
            size=CGSize(width:w,height:h)
        }
        let format=UIGraphicsImageRendererFormat(); format.scale=1; format.opaque=true
        let image=UIGraphicsImageRenderer(size:size,format:format).image { _ in
            UIColor.black.setFill(); UIRectFill(CGRect(origin:.zero,size:size))
            let scale=max(viewSize.width/camera.size.width,viewSize.height/camera.size.height)
            let w=camera.size.width*scale,h=camera.size.height*scale
            let sx=size.width/viewSize.width,sy=size.height/viewSize.height
            camera.draw(in:CGRect(x:(viewSize.width-w)/2*sx,y:(viewSize.height-h)/2*sy,width:w*sx,height:h*sy))
            overlay.draw(in:CGRect(origin:.zero,size:size))
        }
        acceptImage(image,size:size,now:now)
    }
    // AR renders camera + virtual objects in one view. No interface or microphone track.
    func ingestComposite(_ image:UIImage,viewSize:CGSize,now:TimeInterval) {
        guard wantsFrame(now),viewSize.width>0,viewSize.height>0,image.size.width>0,image.size.height>0 else{return}
        let size:CGSize
        if recording && writer != nil {size=dimensions} else {
            guard let (w,h)=MediaMath.dimensions(width:Double(viewSize.width),height:Double(viewSize.height),video:!photo) else{return}
            size=CGSize(width:w,height:h)
        }
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        let scaled=UIGraphicsImageRenderer(size:size,format:format).image{_ in
            UIColor.black.setFill();UIRectFill(CGRect(origin:.zero,size:size));image.draw(in:CGRect(origin:.zero,size:size))
        }
        acceptImage(scaled,size:size,now:now)
    }
    private func acceptImage(_ image:UIImage,size:CGSize,now:TimeInterval) {
        if photo {photo=false; savePhoto(image); return}
        guard recording else{return}; last=now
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
        guard w.startWriting() else{throw w.error ?? NSError(domain:"MagicMedia",code:4)}
        w.startSession(atSourceTime:.zero); writer=w; input=i; adapter=a
    }
    func stop() {
        if photo {photo=false; busy=false; status=tr("撮影を中止しました")}
        guard recording else{return}; recording=false;onSound?("rec_stop")
        guard count>0,let writer,let input,let url else{fail(tr("録画できる映像がありません"));return}
        status=tr("動画を保存中"); input.markAsFinished(); self.writer=nil; self.input=nil; self.adapter=nil; self.url=nil
        writer.finishWriting { DispatchQueue.main.async { if writer.status == .completed {self.saveVideo(url)} else {try? FileManager.default.removeItem(at:url); self.busy=false;self.status=tr("動画生成に失敗しました")} } }
    }
    private func fail(_ message:String){recording=false;busy=false;photo=false;writer?.cancelWriting();writer=nil;input=nil;adapter=nil;if let url {try? FileManager.default.removeItem(at:url)};url=nil;status=message}
    private func savePhoto(_ image:UIImage){ save { PHAssetChangeRequest.creationRequestForAsset(from:image) } }
    private func saveVideo(_ url:URL){ save(cleanup:url) { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL:url) } }
    private func save(cleanup:URL?=nil, changes:@escaping ()->Void){
        PHPhotoLibrary.requestAuthorization(for:.addOnly){ auth in
            guard auth == .authorized || auth == .limited else { DispatchQueue.main.async {self.status=tr("写真ライブラリへの追加許可が必要です");self.busy=false;if let cleanup {try? FileManager.default.removeItem(at:cleanup)}};return }
            PHPhotoLibrary.shared().performChanges(changes){ok,_ in DispatchQueue.main.async {self.status=ok ? tr("写真アプリに保存しました") : tr("保存に失敗しました");self.busy=false;if let cleanup {try? FileManager.default.removeItem(at:cleanup)}}}
        }
    }
}

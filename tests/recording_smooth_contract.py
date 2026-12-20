#!/usr/bin/env python3
"""No.034 source contract: smooth 24-30 fps video and a steady preview while recording.

Build 17 (a 13.7 s front-camera recording of 68 frames ≈ 5 fps) came back from the device with
two reports:

  * the video was choppy (~5 fps), and
  * while it was being recorded the preview kept growing and shrinking.

What this pins (source level; the device rate itself still needs a physical iPhone):

1. **30 fps admission.** `MagicMedia.wantsFrame` is raised from 1/15 s to 1/30 s
   (`MagicMedia.videoFrameInterval`), matching the 30 Hz TimelineView the recording screen runs.
2. **Admission before rendering.** The Camerax/LIVE path admits first (a non-blocking semaphore)
   and only then renders the overlay layers (`ingest(buffer:viewSize:now:layers:)`), so the
   SwiftUI canvas render and the SceneKit snapshot are no longer paid for a frame that `admit`
   would throw away because the encoder is busy.
3. **One Core Image composite straight into the writer's pixel buffer.** The camera
   CVPixelBuffer (CIImage) is aspect-filled, cropped and composited with the overlay layers in a
   single graph and rendered once with `ci.render(image,to:buffer)`. The old
   1080p `ci.createCGImage` → UIImage → UIGraphicsImageRenderer → CGImage → CIImage route (three
   full-size copies per frame) is gone from the camera path.
4. **The overlay is rendered at the output's own pixel size.** The LIVE screen hands the overlay
   renderer `outSize` (432x960 video / 886x1920 photo) instead of a screen-scale bitmap; at rest
   (nothing on the magic canvas) the SwiftUI ImageRenderer is skipped entirely.
5. **The on-screen 3D view is never touched for a snapshot.** `CreatureStageController.snapshot`
   and `CreatureStageUIView.customSnapshot` render with a dedicated offscreen `SCNRenderer`
   (`SCNRenderer(device:options:)` + `snapshot(atTime:with:antialiasingMode:)`); the old
   `sceneView.contentScaleFactor` 3→1→3 toggle on the live SCNView survives only as the no-Metal
   fallback, and neither primary path reads or writes the view's content scale or calls its
   `snapshot()`.
6. **The preview connection is written only when it changes.** `CameraLayerView.apply()` guards
   `videoOrientation` / `isVideoMirrored` with inequality checks and `CameraPreview.updateUIView`
   no longer calls `setNeedsLayout()` on every SwiftUI update (the face pass re-renders the
   screen at 6-10 Hz; re-writing a live AVCaptureVideoPreviewLayer connection re-lays it out and
   reads as the preview zooming in and out).
7. **The 3D framing has one owner.** `CreatureStageController.setAim` no longer overwrites
   `stageSize` from the overlay geometry; the view's own layout sets it, so the framing cannot be
   re-solved back and forth between two sizes mid-cast.
8. **Audio stays exactly as No.033 left it.** The AAC track, the recording clock and the flush
   before `finishVideo()` are unchanged.

    python3 tests/recording_smooth_contract.py
"""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
capture = (ios / 'Capture.swift').read_text()
screen = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()


def slice_between(text, start, end):
    i = text.index(start)
    j = text.index(end, i + len(start))
    return text[i:j]


ingest_buffer = slice_between(capture, 'func ingest(buffer:CVPixelBuffer', '/// Main thread: a full-frame UIImage pair')
ingest_composite = slice_between(capture, 'func ingestComposite(', '/// Encode queue only. No.034')
composite = slice_between(capture, 'private func composite(buffer:CVPixelBuffer', '/// encode queue only.')
accept = slice_between(capture, 'private func accept(_ image:CIImage', 'private func setup(')
apply_body = slice_between(capture, 'func apply() {', 'struct CameraPreview')
update_body = slice_between(capture, 'func updateUIView(_ view: CameraLayerView', '\n}\n\n\n// Only camera + effect layers')
controller_snapshot = slice_between(stage, 'func snapshot(size: CGSize) -> UIImage? {\n        guard size.width > 1', '/// Fallback only when no Metal device exists (an older simulator): the live view')
custom_snapshot = slice_between(stage, 'func customSnapshot(size:CGSize)->UIImage?', '/// Fallback only when no Metal device exists (an older simulator).\n    private func drawableCustomSnapshot')
set_aim = slice_between(stage, 'func setAim(_ point: CGPoint?, in size: CGSize) {', '// ------------------------------------------------------------------ scene')

checks = {}

# 1. 30 fps pacing
checks['recording admits up to 30 fps (was 15)'] = (
    'static let videoFrameInterval:TimeInterval=1.0/30.0' in capture
    and 'func wantsFrame(_ now:TimeInterval)->Bool { photo || (recording && now-last>=MagicMedia.videoFrameInterval-0.002) }' in capture
    and '1.0/15.0' not in capture)
checks['the high-rate timeline still yields to recording'] = (
    'let highRate = moving && !batchRequested && !capture.media.busy' in screen
    and 'TimelineView(.animation(minimumInterval:active ? (highRate ? 1.0/60 : 1.0/30) : 0.10,paused:phase != .active))' in screen)

# 2. admission before the expensive overlay render
checks['LIVE frames are admitted before the overlay is rendered'] = (
    'func ingest(buffer:CVPixelBuffer,viewSize:CGSize,now:TimeInterval,layers:(CGSize)->[CGImage])' in capture
    and ingest_buffer.index('admit(viewSize,now:now)') < ingest_buffer.index('let parts=layers(size)')
    and ingest_buffer.index('let parts=layers(size)') < ingest_buffer.index('encodeQueue.async')
    and 'guard let (size,shot,recordingStart)=admit(viewSize,now:now) else{return}' in ingest_buffer)
checks['every ingest path shares the one admission helper'] = (
    capture.count('guard frameSlot.wait(timeout:.now())') == 1
    and 'guard frameSlot.wait(timeout:.now()) == .success else{return nil}' in capture
    and capture.count('admit(viewSize,now:now)') == 3
    and capture.count('defer {slot.signal()}') == 3)

# 3. one Core Image pass straight into the pixel buffer
checks['camera + overlay are one Core Image graph at the output size'] = (
    'let source=CIImage(cvPixelBuffer:buffer)' in composite
    and 'let scale=max(viewSize.width/extent.width,viewSize.height/extent.height)' in composite
    and '.cropped(to:target)' in composite
    and 'result=placed.composited(over:result)' in composite
    and 'return result.cropped(to:target)' in composite)
checks['the composite is rendered once into the writer pixel buffer'] = (
    'guard input.isReadyForMoreMediaData, let pool=adapter.pixelBufferPool else{return}' in accept
    and 'ci.render(image,to:buffer)' in accept
    and 'let pts=CMTime(seconds:max(0,now-recordingStart),preferredTimescale:60000)' in accept
    and 'adapter.append(buffer,withPresentationTime:pts)' in accept
    and accept.count('createCGImage') == 0)
checks['the 1080p camera frame is no longer read back through CGImage and UIGraphics'] = (
    'ci.createCGImage(source' not in capture
    and 'UIGraphicsImageRenderer' not in ingest_buffer
    and 'UIImage(cgImage:cg)' not in ingest_buffer
    and 'ingest(buffer:overlay:' not in screen)
checks['AR frames are composited in the same single pass'] = (
    'CIImage(cgImage:cg).transformed(by:CGAffineTransform(scaleX:size.width/w,y:size.height/h)).cropped(to:target)' in ingest_composite
    and 'UIGraphicsImageRenderer' not in ingest_composite)

# 4. overlay at the output pixel size, skipped at rest
checks['the LIVE overlay is rendered only when admitted, at the output pixel size'] = (
    'capture.media.ingest(buffer:buffer,viewSize:geo.size,now:now){ outSize in' in screen
    and 'renderer.scale=max(1,outSize.width/geo.size.width)' in screen
    and 'if let canvas=renderer.cgImage { layers.append(canvas) }' in screen
    and 'if (creature != 0 || custom3D), let scene=stage.snapshot(size:outSize), let layer=scene.cgImage { layers.append(layer) }' in screen)
checks['an empty magic canvas skips the SwiftUI renderer'] = (
    'let empty=power <= 0.025 && particles.isEmpty && customImage == nil && (creature == 0 || stage.ready)' in screen
    and 'if !empty {' in screen)
checks['the LIVE screen no longer builds a screen-scale UIGraphics overlay'] = (
    'UIGraphicsImageRenderer' not in screen)

# 5. offscreen SceneKit snapshot, the on-screen view untouched
checks['the bundled creature is snapshotted by an offscreen SCNRenderer'] = (
    'private var offscreen:SCNRenderer?' in stage
    and 'if let device=MTLCreateSystemDefaultDevice(){' in stage
    and 'let renderer=SCNRenderer(device:device,options:nil)' in stage
    and 'renderer.scene=scene; renderer.pointOfView=cameraNode; offscreen=renderer' in stage
    and 'if let renderer=offscreenRenderer() { return renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling2X) }' in controller_snapshot
    and 'contentScaleFactor' not in controller_snapshot
    and 'sceneView.snapshot()' not in controller_snapshot)
checks['the imported creature is snapshotted by its own offscreen SCNRenderer'] = (
    'private var customRenderer:SCNRenderer?' in stage
    and 'renderer.scene=scene; renderer.pointOfView=camera; customRenderer=renderer' in stage
    and 'if let renderer=customRenderer { return renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling2X) }' in custom_snapshot
    and 'contentScaleFactor' not in custom_snapshot
    and 'sceneView.snapshot()' not in custom_snapshot)
checks['the on-screen content scale is only a no-Metal fallback'] = (
    'private func drawableSnapshot(size: CGSize) -> UIImage? {' in stage
    and 'private func drawableCustomSnapshot(size:CGSize)->UIImage? {' in stage
    and 'if let renderer=customRenderer { return renderer.snapshot' in stage
    # The live view's snapshot() is only called from the two fallback functions.
    and stage.count('sceneView.snapshot()') == 2
    and slice_between(stage, 'private func drawableSnapshot(size: CGSize) -> UIImage? {', 'enum CreatureStageLighting').count('sceneView.snapshot()') == 1
    and slice_between(stage, 'private func drawableCustomSnapshot(size:CGSize)->UIImage? {', 'func setKind(').count('sceneView.snapshot()') == 1)

# 6. preview connection written only when it changes
checks['the preview connection is written only when its value differs'] = (
    'if c.isVideoOrientationSupported, c.videoOrientation != .portrait { c.videoOrientation = .portrait }' in apply_body
    and 'if c.automaticallyAdjustsVideoMirroring { c.automaticallyAdjustsVideoMirroring = false }' in apply_body
    and 'if c.isVideoMirrored != front { c.isVideoMirrored = front }' in apply_body)
checks['the preview is not re-laid out on every SwiftUI update'] = (
    'view.front=front; view.apply()' in update_body
    and 'view.setNeedsLayout()' not in update_body)

# 7. the 3D framing has one owner
checks['a cast step no longer overwrites the stage size'] = (
    'if stageSize.width <= 1 || stageSize.height <= 1 { stageSize = size }' in set_aim
    and 'stageSize = size' in set_aim and set_aim.count('stageSize = size') == 1
    and stage.count('stageSize = size') == 1
    and 'controller?.stageSize = bounds.size' in stage)

# 8. audio untouched (No.033)
checks['the No.033 audio track and flush are unchanged'] = (
    'audioRequested=sfx?.beginRecording(started:uptime' in capture
    and 'AVAssetWriterInput(mediaType:.audio,outputSettings:[AVFormatIDKey:kAudioFormatMPEG4AAC' in capture
    and 'sfx.endRecording { [weak self] in self?.finishVideo() }' in capture
    and 'RecordingAudio.makeSampleBuffer(samples:chunk.samples,presentationTime:chunk.presentationTime)' in capture
    and 'func audioArrived(_ chunk:RecordingAudioChunk)' in capture
    and 'parent.media.ingestComposite(image,viewSize:view.bounds.size,now:now)' in ar)

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print('No.034 smooth recording contract: %d/%d PASS (source level)' % (len(checks) - len(failed), len(checks)))
sys.exit(1 if failed else 0)

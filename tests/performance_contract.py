from pathlib import Path
r=Path(__file__).resolve().parents[1]
def read(p):return (r/p).read_text()
s=read('ios/BlowMagic/MagicScreen.swift')
a=read('ios/BlowMagic/ARPlacement.swift')
c=read('ios/BlowMagic/Capture.swift')
k=read('android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt')
ar=read('android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt')
w=read('android/app/src/main/java/jp/signlink/blowmagic/WorldMagicCore.kt')
m=read('android/app/src/main/java/jp/signlink/blowmagic/MagicMedia.kt')
checks={
'iOS idle timeline': 'highRate ? 1.0/60 : 1.0/30) : 0.10,paused:phase != .active' in s,
'iOS no cast while camera unavailable': 'guard capture.cameraStatus.isEmpty || labFixture,power > 0.025' in s,
'iOS timer only after placement': 'guard running,content != nil,timer==nil' in a and 'self.startTimer();self.refresh()' in a,
# No.023-J bumps a placement generation before stopping, so a queued floor tap cannot
    # restart the timer after pause or clear. The timer stop itself must stay.
    'iOS timer stopped on pause and clear': 'c.stopTimer();c.suspend()' in a and 'func clear(){\n            placementGeneration+=1\n            stopTimer()' in a,
'iOS particle shared geometry': 'particleShapes[p.effect]=sphere' in a,
# No.031: the microphone pipeline is gone. What must stay bounded is the face pass: one Vision
# request at a time, and a frame is dropped rather than queued when the previous pass is busy.
'iOS microphone pipeline removed': all(x not in c for x in ['AVAudioEngine()','installTap(onBus','requestMic()','audioSlot']),
'iOS face pass bounded': 'enabled && !visionBusy && now-lastAnalysis >= 1.0/perSecond' in c and 'visionBusy = true' in c,
# No.027-A4 turned the optional check into a required readiness guard that also takes the
    # pixel-buffer pool, and admits one frame at a time on the encode queue: a slow writer drops
    # the frame instead of queueing another image (see tests/no025_contract.py).
    'iOS writer backpressure before rendering': 'guard input.isReadyForMoreMediaData, let pool=adapter.pixelBufferPool else{return}' in c
        and 'guard frameSlot.wait(timeout:.now()) == .success else{return nil}' in c,
'Android explicit AR frame pacing': 'RENDERMODE_WHEN_DIRTY' in ar and 'surface.requestRender();handler.postDelayed(this,renderer.frameIntervalMs)' in ar,
'Android render callback canceled': ar.count('handler.removeCallbacks(renderTick)')>=3,
'Android particle buffer reusable': 'particleBuffer=buffer(FloatArray(96*15))' in ar and 'val b=particleBuffer;b.clear()' in ar,
'Android particle trajectories on GPU': 'attribute vec3 origin; attribute vec3 motion;' in ar and 'point.y+=0.38*age*age' in ar and 'p.relativeTo(aimYaw)' not in ar,
'Android adaptive frame budget': 'frameCostMs*.9+cost*.1' in ar and 'frameIntervalMs=ARRenderCadence.intervalMs(' in ar,
'iOS particle node pooling': 'particlePool.popLast() ?? SCNNode()' in a and 'particlePool.count<96' in a,
'iOS adaptive frame budget': 'ProcessInfo.processInfo.thermalState' in a and 'frameCost*0.9+cost*0.1' in a and 'ARRenderCadence.interval(' in a,
'60fps only with camera and thermal headroom': 'cameraPeriod < 0.022' in read('ios/BlowMagic/WorldMagicCore.swift') and 'cameraPeriod<22.0' in w and 'THERMAL_STATUS_SEVERE' in ar,
'Android mesh avoids per-frame vertex lists': 'val points=faces.flatMap' not in ar and 'val needed=faces.size*18' in ar,
'60fps requires sustained camera frames': 'fastCameraFrames>=8' in ar and 'fastCameraFrames>=8' in a,
'Android matrices and mesh storage reused': 'val m=modelMatrix;val v=viewMatrix;val p=projectionMatrix' in ar and 'meshScratch.size<needed' in ar,
'Android palette reused': 'fun color(effect:Int):FloatArray=palette[' in w,
'Android idle overlay': 'val active=moving||creature!=0||custom3D' in k and 'postInvalidateDelayed(if(active)33L else 100L)' in k,
'Android triangle path reuse': 'trianglePath.rewind()' in k,
'Android microphone UI backlog bounded': 'micDelivery.compareAndSet(false,true)' in k,
'Android encoder backpressure retained': 'inFlight.compareAndSet(false,true)' in m,
}
for name,ok in checks.items():print(('PASS' if ok else 'FAIL')+' '+name)
assert all(checks.values())
print(f'Performance source contracts: {len(checks)} PASS (not device benchmarks)')

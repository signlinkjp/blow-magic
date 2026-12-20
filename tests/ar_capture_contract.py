from pathlib import Path
root=Path(__file__).resolve().parents[1]
s=(root/'ios/BlowMagic/ARPlacement.swift').read_text()
c=(root/'ios/BlowMagic/Capture.swift').read_text()
k=(root/'android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt').read_text()
m=(root/'android/app/src/main/java/jp/signlink/blowmagic/MagicMedia.kt').read_text()
checks={
'iOS AR snapshot only': 'let image=view.snapshot()' in s and 'parent.media.ingestComposite(image' in s,
'iOS separate media owner': '@StateObject private var arMedia=MagicMedia()' in s,
'iOS view lifecycle stops recording': 'arMedia.stop();capture.stop()' in s and 'coordinator.parent.media.stop()' in s,
'iOS video and AAC audio tracks': 'AVAssetWriterInput(mediaType:.video' in c and 'AVAssetWriterInput(mediaType:.audio' in c and 'AVFormatIDKey:kAudioFormatMPEG4AAC' in c,
'iOS Photos add-only': 'requestAuthorization(for:.addOnly)' in c,
'Android surface-only copy': 'PixelCopy.request(surface,image' in k and 'root.addView(faceOverlay' in k,
'Android async result invalidation': 'generation!=token' in m and 'image?.recycle();return@obtain' in m,
'Android bounded recording': 'elapsed>=15000' in m and 'handler.postDelayed(this,67)' in m,
'Android pause and close': 'media.pause();renderer.captureReady=false' in k and 'media.close();audio.stop()' in k,
'Android MediaStore publication': 'MediaColumns.IS_PENDING' in m and 'MediaStore.Video.Media.EXTERNAL_CONTENT_URI' in m,
'Android silent encoder': 'MediaFormat.MIMETYPE_VIDEO_AVC' in m and 'MediaFormat.MIMETYPE_AUDIO_AAC' not in m,
'AR placement gating': 'cameraReady:placed && phase == .active' in s and 'renderer.captureReady' in k,
}
for name,ok in checks.items():
    print(('PASS' if ok else 'FAIL')+' '+name)
assert all(checks.values())
print(f'AR capture source contracts: {len(checks)} PASS')

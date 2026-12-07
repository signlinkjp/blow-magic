from pathlib import Path
root=Path(__file__).resolve().parents[1]
ios=(root/'ios/BlowMagic/ARPlacement.swift').read_text()
android=(root/'android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt').read_text()
checks={
 'iOS telemetry compiled only for debug': '#if DEBUG\n// Developer console only.' in ios and 'private final class ARDevMetrics' in ios and '#if DEBUG\n            devMetrics.frame(' in ios,
 'Android telemetry only in debuggable builds': 'ApplicationInfo.FLAG_DEBUGGABLE' in android and 'val devMetrics=if(debug) ARDevMetrics' in android,
 'Sampling bounded to five seconds': 'guard elapsed>=5 else{return}' in ios and 'if(elapsed<5.0)return' in android,
 'Android process CPU and PSS': 'Process.getElapsedCpuTime()' in android and 'memory.totalPss' in android,
 'No telemetry storage or upload': 'BlowMagicDev' in ios and 'BlowMagicDev' in android and 'http' not in android[android.index('private class ARDevMetrics'):android.index('// Audio is local')],
}
for label,passed in checks.items(): print(('PASS' if passed else 'FAIL')+' '+label)
assert all(checks.values())

from pathlib import Path
root=Path(__file__).resolve().parents[1]
ios=(root/'ios/BlowMagic/ARPlacement.swift').read_text()
android=(root/'android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt').read_text()
checks={
 'iOS telemetry compiled only for debug or internal verification builds': '#if DEBUG || BLOWMAGIC_INTERNAL_METRICS\n// Developer console and' in ios and 'private final class ARDevMetrics' in ios and '#if DEBUG || BLOWMAGIC_INTERNAL_METRICS\n            devMetrics.frame(' in ios,
 'Android telemetry only in debuggable builds': 'ApplicationInfo.FLAG_DEBUGGABLE' in android and 'val devMetrics=if(debug) ARDevMetrics' in android,
 'Sampling bounded to five seconds': 'guard elapsed>=5 else{return}' in ios and 'if(elapsed<5.0)return' in android,
 'Android process CPU and PSS': 'Process.getElapsedCpuTime()' in android and 'memory.totalPss' in android,
 'No telemetry storage or upload': 'BlowMagicDev' in ios and 'BlowMagicDev' in android and 'http' not in android[android.index('private class ARDevMetrics'):android.index('// Audio is local')],
 'Internal TestFlight logging is opt-in': '#if BLOWMAGIC_INTERNAL_BETA' in (root/'ios/BlowMagic/EditionPolicy.swift').read_text() and 'BLOWMAGIC_INTERNAL_METRICS' not in (root/'ios/BlowMagic.xcodeproj/project.pbxproj').read_text(),
 'Internal metrics stay on the device': 'BlowMagicDevMetrics.txt' in ios and 'store(line)' in ios and '#if BLOWMAGIC_INTERNAL_METRICS\n        true' in ios,
}
for label,passed in checks.items(): print(('PASS' if passed else 'FAIL')+' '+label)
assert all(checks.values())

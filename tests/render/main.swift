import Foundation
// Dumps the exact frames the app draws, as JSON, for offline quality verification.
var out = ""
func dump(_ label:String,_ kind:Int,_ t:Double,_ p:Double,_ ag:Double,_ flip:Bool=false) {
    let faces = CreatureMesh.frame(kind:kind,flip:flip,time:t,power:p,afterglow:ag,overlay:true)
    let m = CreatureMesh.muzzle(kind:kind,flip:flip,time:t,power:p,afterglow:ag)
    out += "{\"label\":\"\(label)\",\"kind\":\(kind),\"faces\":["
    var first = true
    for f in faces {
        if !first { out += "," }
        first = false
        out += String(format:"[%d,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f]", f.color, f.shade,
                      f.a.x, f.a.y, f.b.x, f.b.y, f.c.x, f.c.y)
    }
    out += String(format:"],\"muzzle\":[%.5f,%.5f]}\n", m.x, m.y)
}
let states: [(String, Double, Double, Double)] = [
    ("01-idle", 0.40, 0.0, 0.0),
    ("02-mouth-closed", 1.75, 0.0, 0.0),
    ("03-weak-breath", 0.40, 0.28, 0.0),
    ("04-strong-breath", 0.40, 0.68, 0.0),
    ("05-max-open", 0.40, 1.0, 0.0),
    ("06-magic-shot", 0.40, 0.88, 0.0),
    ("07-blink", 3.09, 0.0, 0.0),
    ("08-after-shot", 0.40, 0.0, 0.55),
]
for kind in 1...2 {
    for s in states { dump("\(kind == 1 ? "dragon" : "trex")-\(s.0)", kind, s.1, s.2, s.3) }
}
// continuous sequence: idle -> inhale -> strong breath -> release -> idle, 3 s at 30 fps
for kind in 1...2 {
    for i in 0..<90 {
        let t = 0.4 + Double(i) * 0.0333
        let u = Double(i) / 89.0
        let p: Double = u < 0.25 ? 0 : (u < 0.55 ? (u - 0.25) / 0.30 : (u < 0.72 ? 1 - (u - 0.55) / 0.17 * 0.35 : max(0, 0.65 - (u - 0.72) / 0.28 * 0.65)))
        dump("seq-\(kind == 1 ? "dragon" : "trex")-\(String(format:"%03d", i))", kind, t, p, u > 0.75 ? (1 - (u - 0.75) / 0.25) * 0.5 : 0)
    }
}
print(out, terminator: "")

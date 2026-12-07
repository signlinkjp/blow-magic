// Measured RealityKit capability probe, run on the macOS CI runner (not part of the app).
//
// The No.022 brief lists RealityKit as the first candidate for iOS. This probe records
// what RealityKit actually accepts for our asset, so the choice of SceneKit in the lab is
// based on a measurement rather than an assumption.
//
//   swiftc -O tools/lab/realitykit_probe.swift -o /tmp/rkprobe && /tmp/rkprobe
import Foundation
import RealityKit

@main
struct Probe {
    static func main() async {
        let candidates = [
            "assets/creaturelab/models/trex.glb",
            "assets/creaturelab/models/lab-set.glb",
        ]
        for path in candidates {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else {
                print("REALITYKIT_SKIP missing", path)
                continue
            }
            do {
                let entity = try await Entity(contentsOf: url)
                print("REALITYKIT_LOADED", path, entity.name)
            } catch {
                print("REALITYKIT_FAILED", path, "|", error.localizedDescription)
            }
        }
        print("REALITYKIT_DONE")
    }
}

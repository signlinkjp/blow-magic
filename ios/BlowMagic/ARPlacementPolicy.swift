import Foundation

// No.023-I: shared numeric floor placement rules. Does not infer a surface.
enum ARPlacementPolicy {
    static let retrySeconds=2.0
    static let retryInterval=0.2
    static let neighborFraction=0.018
    static func accepts(distance:Double,belowCamera:Double)->Bool {
        distance.isFinite && belowCamera.isFinite && (0.35...6.0).contains(distance) && belowCamera>=0.18
    }
    static func scale(kind:Int,userScale:Double)->Double {
        let factor=Self.userScale(userScale)
        return (kind==1 ? 0.75:0.45)*factor
    }
    static func userScale(_ value:Double)->Double { value.isFinite ? min(5,max(0.1,value)):1 }
    static func wrapYaw(_ value:Double)->Double {
        guard value.isFinite else{return 0}
        let x=value.truncatingRemainder(dividingBy:360)
        return x > 180 ? x-360 : (x < -180 ? x+360 : x)
    }
    static func expired(elapsed:Double)->Bool { !elapsed.isFinite || elapsed>retrySeconds }
    // No.038 / No.039: AR MAGIC no longer waits for floor detection. A tap (or the ここに置く
    // button) places the creature straight in front of the camera: 1.2–1.5 m ahead, dropped 1.25 m
    // to a virtual floor, facing back toward the user. The old raycast helpers below stay so
    // existing tests and the Android prototype keep compiling; the iOS AR screen no longer calls
    // them.
    //
    // No.039: 1.0.2 (Build 21) placed the creature with a floor raycast wherever the user tapped
    // (typically ~1.25 m from the lens) and the user said Build 22's instant placement looked
    // smaller. The instant placement now sits closer (1.05 m ahead, 1.10 m below the lens →
    // 1.52 m from the camera instead of 1.84 m) and carries a presence gain so that the AR model
    // at the 大きさ slider 1.00× is at least as large as the 1.0.2 floor tap.
    static let frontDistance: Double = 1.05
    static let frontDistanceMin: Double = 0.95
    static let frontDistanceMax: Double = 1.25
    static let frontDrop: Double = 1.10
    /// Multiplier on top of `scale(kind:userScale:)` so the placed creature keeps its 1.0.2
    /// presence at the slider's 1.00× (see `frontApparentSize` / `legacyApparentSize`).
    static let frontPresence: Double = 1.35
    /// 3D distance from the camera to the instant-placement anchor.
    static var frontDistance3D: Double { hypot(frontDistance, frontDrop) }
    /// The distance a 1.0.2 floor tap typically landed at (the old raycast accepted 0.35–6.0 m).
    static let legacyTapDistance: Double = 1.25
    /// Apparent size = creature height ÷ distance. The normalised AR model is 1 unit tall, so its
    /// height is `scale(kind:userScale:)`; the same formula compares the 1.0.2 floor tap and the
    /// No.039 instant placement.
    static func apparentSize(kind: Int, userScale: Double, distance: Double) -> Double {
        let d = distance.isFinite && distance > 0.05 ? distance : legacyTapDistance
        return scale(kind: kind, userScale: userScale) / d
    }
    static func legacyApparentSize(kind: Int, userScale: Double = 1) -> Double {
        apparentSize(kind: kind, userScale: userScale, distance: legacyTapDistance)
    }
    /// Includes the presence gain: the AR model is drawn `frontPresence`× larger in the same spot.
    static func frontApparentSize(kind: Int, userScale: Double = 1) -> Double {
        apparentSize(kind: kind, userScale: userScale, distance: frontDistance3D) * frontPresence
    }
    /// Front placement must never look smaller than the 1.0.2 floor tap.
    static func frontAtLeastLegacy(kind: Int, userScale: Double = 1) -> Bool {
        frontApparentSize(kind: kind, userScale: userScale) >= legacyApparentSize(kind: kind, userScale: userScale)
    }
    static func frontPoint(cameraX: Double, cameraY: Double, cameraZ: Double,
                           forwardX: Double, forwardZ: Double, distance: Double = frontDistance) -> (x: Double, y: Double, z: Double) {
        let len = hypot(forwardX, forwardZ)
        let fx = len.isFinite && len > 1e-4 ? forwardX / len : 0
        let fz = len.isFinite && len > 1e-4 ? forwardZ / len : -1
        let d = distance.isFinite ? min(frontDistanceMax, max(frontDistanceMin, distance)) : frontDistance
        let cx = cameraX.isFinite ? cameraX : 0
        let cy = cameraY.isFinite ? cameraY : 0
        let cz = cameraZ.isFinite ? cameraZ : 0
        return (cx + fx * d, cy - frontDrop, cz + fz * d)
    }
    /// Y rotation (radians, around the vertical axis) that turns the placed creature's +X
    /// forward back toward the camera, so the user sees its face as soon as it appears.
    static func frontYaw(placeX: Double, placeZ: Double, cameraX: Double, cameraZ: Double) -> Double {
        let dx = cameraX - placeX, dz = cameraZ - placeZ
        guard dx.isFinite, dz.isFinite, abs(dx) + abs(dz) > 1e-4 else { return 0 }
        return atan2(-dz, dx)
    }
    // No.023-K: one definition of the four adjacent probes, in a fixed order, so both platforms
    // search the same places in the same sequence. Points outside the view are the caller's
    // problem to drop (a raycast outside the viewport is undefined).
    static func neighbors(x:Double,y:Double,radius:Double)->[(x:Double,y:Double)] {
        guard x.isFinite,y.isFinite,radius.isFinite,radius>0 else{return []}
        return [(x-radius,y),(x+radius,y),(x,y-radius),(x,y+radius)]
    }
}

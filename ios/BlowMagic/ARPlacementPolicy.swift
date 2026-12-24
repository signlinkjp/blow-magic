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
    // No.038: AR MAGIC no longer waits for floor detection. A tap (or the ここに置く button)
    // places the creature straight in front of the camera: 1.2–1.5 m ahead, dropped 1.25 m to a
    // virtual floor, facing back toward the user. The old raycast helpers below stay so existing
    // tests and the Android prototype keep compiling; the iOS AR screen no longer calls them.
    static let frontDistance: Double = 1.35
    static let frontDistanceMin: Double = 1.2
    static let frontDistanceMax: Double = 1.5
    static let frontDrop: Double = 1.25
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

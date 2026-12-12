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
        let factor=userScale.isFinite ? min(3,max(0.5,userScale)):1
        return (kind==1 ? 0.75:0.45)*factor
    }
    static func expired(elapsed:Double)->Bool { !elapsed.isFinite || elapsed>retrySeconds }
}

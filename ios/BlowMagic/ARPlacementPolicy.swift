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
    // No.023-K: one definition of the four adjacent probes, in a fixed order, so both platforms
    // search the same places in the same sequence. Points outside the view are the caller's
    // problem to drop (a raycast outside the viewport is undefined).
    static func neighbors(x:Double,y:Double,radius:Double)->[(x:Double,y:Double)] {
        guard x.isFinite,y.isFinite,radius.isFinite,radius>0 else{return []}
        return [(x-radius,y),(x+radius,y),(x,y-radius),(x,y+radius)]
    }
}

import Foundation
var n=0
func check(_ ok:Bool,_ name:String){precondition(ok,name);n+=1;print("PASS \(name)")}
check(ARPlacementPolicy.accepts(distance:0.35,belowCamera:0.18),"near boundary")
check(ARPlacementPolicy.accepts(distance:6,belowCamera:1),"far boundary")
check(!ARPlacementPolicy.accepts(distance:0.34,belowCamera:1),"too close")
check(!ARPlacementPolicy.accepts(distance:6.01,belowCamera:1),"too far")
check(!ARPlacementPolicy.accepts(distance:1,belowCamera:0.17),"above floor threshold")
check(!ARPlacementPolicy.accepts(distance:1,belowCamera:-1),"above camera")
check(!ARPlacementPolicy.accepts(distance:.nan,belowCamera:1),"NaN distance")
check(!ARPlacementPolicy.accepts(distance:1,belowCamera:.infinity),"infinite height")
check(ARPlacementPolicy.scale(kind:1,userScale:1)==0.75,"dragon default")
check(ARPlacementPolicy.scale(kind:2,userScale:1)==0.45,"trex unchanged")
check(ARPlacementPolicy.scale(kind:1,userScale:8)==2.25,"scale upper cap")
check(ARPlacementPolicy.scale(kind:1,userScale:0)==0.375,"scale lower cap")
check(ARPlacementPolicy.scale(kind:1,userScale:.nan)==0.75,"invalid scale fallback")
check(!ARPlacementPolicy.expired(elapsed:2),"retry boundary")
check(ARPlacementPolicy.expired(elapsed:2.01),"retry expiry")
print("Swift AR policy \(n)/\(n) PASS")

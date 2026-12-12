import Foundation
var n=0
func check(_ ok:Bool,_ name:String){precondition(ok,name);n+=1;print("PASS \(name)")}
let probes=ARPlacementPolicy.neighbors(x:0.5,y:0.4,radius:0.25)
check(probes.count==4,"four adjacent probes")
func near(_ a:Double,_ b:Double)->Bool{abs(a-b)<1e-9}
check(near(probes[0].x,0.25) && near(probes[0].y,0.4),"first probe is left")
check(near(probes[1].x,0.75) && near(probes[1].y,0.4),"second probe is right")
check(near(probes[2].x,0.5) && near(probes[2].y,0.15),"third probe is up")
check(near(probes[3].x,0.5) && near(probes[3].y,0.65),"fourth probe is down")
check(probes.allSatisfy{abs(hypot($0.x-0.5,$0.y-0.4)-0.25)<1e-9},"every probe is exactly one radius away")
check(near(probes.reduce(0.0){$0+$1.x},2.0) && near(probes.reduce(0.0){$0+$1.y},1.6),"probes are symmetric about the tap")
check(ARPlacementPolicy.neighbors(x:0.5,y:0.5,radius:0).isEmpty,"zero radius is rejected")
check(ARPlacementPolicy.neighbors(x:0.5,y:0.5,radius:-1).isEmpty,"negative radius is rejected")
check(ARPlacementPolicy.neighbors(x:.nan,y:0.5,radius:0.1).isEmpty,"NaN tap is rejected")
check(ARPlacementPolicy.neighbors(x:0.5,y:.infinity,radius:0.1).isEmpty,"infinite tap is rejected")
check(ARPlacementPolicy.neighbors(x:0.5,y:0.5,radius:.nan).isEmpty,"NaN radius is rejected")
print("Swift No.023-K probe policy \(n)/\(n) PASS")

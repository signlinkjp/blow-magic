package jp.signlink.blowmagic
fun main(){var n=0;fun checkIt(ok:Boolean,name:String){check(ok){name};n++;println("PASS $name")}
checkIt(ARPlacementPolicy.accepts(.35,.18),"near boundary")
checkIt(ARPlacementPolicy.accepts(6.0,1.0),"far boundary")
checkIt(!ARPlacementPolicy.accepts(.34,1.0),"too close")
checkIt(!ARPlacementPolicy.accepts(6.01,1.0),"too far")
checkIt(!ARPlacementPolicy.accepts(1.0,.17),"above floor threshold")
checkIt(!ARPlacementPolicy.accepts(1.0,-1.0),"above camera")
checkIt(!ARPlacementPolicy.accepts(Double.NaN,1.0),"NaN distance")
checkIt(!ARPlacementPolicy.accepts(1.0,Double.POSITIVE_INFINITY),"infinite height")
checkIt(ARPlacementPolicy.scale(1,1.0)==.75,"dragon default")
checkIt(ARPlacementPolicy.scale(2,1.0)==.45,"trex unchanged")
checkIt(ARPlacementPolicy.scale(1,8.0)==2.25,"scale upper cap")
checkIt(ARPlacementPolicy.scale(1,0.0)==.375,"scale lower cap")
checkIt(ARPlacementPolicy.scale(1,Double.NaN)==.75,"invalid scale fallback")
checkIt(!ARPlacementPolicy.expired(2000),"retry boundary")
checkIt(ARPlacementPolicy.expired(2001),"retry expiry")
println("Kotlin AR policy $n/$n PASS")}

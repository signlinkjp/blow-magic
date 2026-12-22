import Foundation
var n=0
func check(_ ok:Bool,_ msg:String){if !ok{fatalError(msg)};n+=1}
for internalBuild in [false,true]{for debug in [false,true]{for preview in [false,true]{for verified in [false,true]{
    check(EditionPolicy.pro(debug:debug,preview:preview,verifiedPurchase:verified,internalBuild:internalBuild)==(verified || internalBuild || (debug && preview)),"entitlement truth table")
}}}}
// 1.0.1: both the dragon and the T-Rex are free.
for pro in [false,true]{
    check(EditionPolicy.creature(0,pro:pro)==0,"off")
    check(EditionPolicy.creature(1,pro:pro)==1,"dragon is free")
    check(EditionPolicy.creature(2,pro:pro)==2,"T-Rex is free")
    check(EditionPolicy.creature(-1,pro:pro)==0,"invalid")
}
// 1.0.1: all six spells are free; PRO no longer gates any spell.
check(EditionPolicy.freeMagics==[0,1,2,3,4,5],"free spell indices")
for index in 0..<6{for pro in [false,true]{
    check(EditionPolicy.magic(index,pro:pro),"spell \(index) pro=\(pro)")
}}
check(EditionPolicy.magic(6,pro:false)==false && EditionPolicy.magic(-1,pro:false)==false,"spell out of range")
for pro in [false,true]{
    check(EditionPolicy.customCreature(pro:pro)==pro,"MY MAGIC CREATURE is PRO")
    check(EditionPolicy.video(pro:pro),"photo and video are free")
}
// An entitlement written by a verified transaction is the only thing that turns PRO on in a
// Release build; the UI label follows the same key.
let suite=UserDefaults.standard
suite.removeObject(forKey:"magic.proEntitlement")
check(MagicEditionAccess.verifiedPurchase==false,"no entitlement by default")
suite.set(true,forKey:"magic.proEntitlement")
check(MagicEditionAccess.verifiedPurchase,"stored entitlement is read")
check(MagicEditionAccess.pro || !MagicEditionAccess.debug,"release build ignores the debug preview")
suite.removeObject(forKey:"magic.proEntitlement")
print("Edition Swift \(n) PASS")

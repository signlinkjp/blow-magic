import Foundation
var n=0
func check(_ ok:Bool,_ msg:String){if !ok{fatalError(msg)};n+=1}
for internalBuild in [false,true]{for debug in [false,true]{for preview in [false,true]{for verified in [false,true]{
    check(EditionPolicy.pro(debug:debug,preview:preview,verifiedPurchase:verified,internalBuild:internalBuild)==(verified || internalBuild || (debug && preview)),"entitlement truth table")
}}}}
for pro in [false,true]{
    check(EditionPolicy.creature(0,pro:pro)==0,"off")
    check(EditionPolicy.creature(1,pro:pro)==1,"dragon")
    check(EditionPolicy.creature(2,pro:pro)==(pro ? 2:1),"rex")
    check(EditionPolicy.creature(-1,pro:pro)==0,"invalid")
    check(EditionPolicy.video(pro:pro)==pro,"video")
}
print("Edition Swift \(n) PASS")

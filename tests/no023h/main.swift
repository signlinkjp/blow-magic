import Foundation
var n=0
func check(_ ok:Bool,_ name:String){precondition(ok,name);n+=1;print("PASS \(name)")}
let r=CustomImageLayout.rect(viewW:400,viewH:800,imageW:200,imageH:100,scale:0.5)!
check(r == [100,350,200,100],"landscape aspect fit")
let q=CustomImageLayout.rect(viewW:800,viewH:400,imageW:100,imageH:200,scale:0.5)!
check(q == [350,100,100,200],"portrait aspect fit")
check(CustomImageLayout.anchor(r,u:0,v:0)==[100,350],"top left")
check(CustomImageLayout.anchor(r,u:1,v:1)==[300,450],"bottom right")
let p=CustomImageLayout.anchor(r,u:0.25,v:0.75)!
check(CustomImageLayout.uv(r,x:p[0],y:p[1])==[0.25,0.75],"round trip")
let p2=CustomImageLayout.anchor(q,u:0.25,v:0.75)!
check(CustomImageLayout.uv(q,x:p2[0],y:p2[1])==[0.25,0.75],"resize round trip")
check(CustomImageLayout.uv(r,x:99,y:400)==nil,"outside image")
check(CustomImageLayout.anchor(r,u:1.01,v:0.2)==nil,"outside UV")
check(CustomImageLayout.anchor(r,u:.nan,v:0.2)==nil,"NaN anchor")
check(CustomImageLayout.rect(viewW:0,viewH:800,imageW:200,imageH:100,scale:0.5)==nil,"zero view")
check(CustomImageLayout.rect(viewW:400,viewH:800,imageW:.infinity,imageH:100,scale:0.5)==nil,"infinite image")
check(CustomImageLayout.rect(viewW:400,viewH:800,imageW:200,imageH:100,scale:0.9)==nil,"scale limit")
check(CustomImageLayout.anchor([1,2],u:0,v:0)==nil,"malformed rectangle")
check(CustomImageLayout.uv([1,2,0,4],x:1,y:2)==nil,"degenerate rectangle")
print("Swift \(n)/\(n) PASS")

package jp.signlink.blowmagic
fun main(){var n=0;fun checkIt(ok:Boolean,name:String){check(ok){name};n++;println("PASS $name")}
val r=CustomImageLayout.rect(400.0,800.0,200.0,100.0,.5)!!
checkIt(r.contentEquals(doubleArrayOf(100.0,350.0,200.0,100.0)),"landscape aspect fit")
val q=CustomImageLayout.rect(800.0,400.0,100.0,200.0,.5)!!
checkIt(q.contentEquals(doubleArrayOf(350.0,100.0,100.0,200.0)),"portrait aspect fit")
checkIt(CustomImageLayout.anchor(r,0.0,0.0)!!.contentEquals(doubleArrayOf(100.0,350.0)),"top left")
checkIt(CustomImageLayout.anchor(r,1.0,1.0)!!.contentEquals(doubleArrayOf(300.0,450.0)),"bottom right")
val p=CustomImageLayout.anchor(r,.25,.75)!!
checkIt(CustomImageLayout.uv(r,p[0],p[1])!!.contentEquals(doubleArrayOf(.25,.75)),"round trip")
val p2=CustomImageLayout.anchor(q,.25,.75)!!
checkIt(CustomImageLayout.uv(q,p2[0],p2[1])!!.contentEquals(doubleArrayOf(.25,.75)),"resize round trip")
checkIt(CustomImageLayout.uv(r,99.0,400.0)==null,"outside image")
checkIt(CustomImageLayout.anchor(r,1.01,.2)==null,"outside UV")
checkIt(CustomImageLayout.anchor(r,Double.NaN,.2)==null,"NaN anchor")
checkIt(CustomImageLayout.rect(0.0,800.0,200.0,100.0,.5)==null,"zero view")
checkIt(CustomImageLayout.rect(400.0,800.0,Double.POSITIVE_INFINITY,100.0,.5)==null,"infinite image")
checkIt(CustomImageLayout.rect(400.0,800.0,200.0,100.0,.9)==null,"scale limit")
checkIt(CustomImageLayout.anchor(doubleArrayOf(1.0,2.0),0.0,0.0)==null,"malformed rectangle")
checkIt(CustomImageLayout.uv(doubleArrayOf(1.0,2.0,0.0,4.0),1.0,2.0)==null,"degenerate rectangle")
println("Kotlin $n/$n PASS")}

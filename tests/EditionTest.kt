package jp.signlink.blowmagic
fun main(){
 var n=0
 fun verify(ok:Boolean,msg:String){check(ok){msg};n++}
 for(debug in listOf(false,true))for(preview in listOf(false,true))for(verified in listOf(false,true)){
  verify(EditionPolicy.pro(debug,preview,verified)==(verified||(debug&&preview)),"entitlement")
 }
 for(pro in listOf(false,true)){
  verify(EditionPolicy.creature(0,pro)==0,"off")
  verify(EditionPolicy.creature(1,pro)==1,"dragon")
  verify(EditionPolicy.creature(2,pro)==(if(pro)2 else 1),"rex")
  verify(EditionPolicy.creature(-1,pro)==0,"invalid")
  verify(EditionPolicy.video(pro)==pro,"video")
 }
 println("Edition Kotlin $n PASS")
}

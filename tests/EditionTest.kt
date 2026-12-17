package jp.signlink.blowmagic
fun main(){
 var n=0
 fun verify(ok:Boolean,msg:String){check(ok){msg};n++}
 for(debug in listOf(false,true))for(preview in listOf(false,true))for(verified in listOf(false,true)){
  verify(EditionPolicy.pro(debug,preview,verified)==(verified||(debug&&preview)),"entitlement")
 }
 // No.030: free is the T-Rex, PRO is the dragon.
 for(pro in listOf(false,true)){
  verify(EditionPolicy.creature(0,pro)==0,"off")
  verify(EditionPolicy.creature(1,pro)==(if(pro)1 else 0),"dragon is PRO")
  verify(EditionPolicy.creature(2,pro)==2,"T-Rex is free")
  verify(EditionPolicy.creature(-1,pro)==0,"invalid")
 }
 verify(EditionPolicy.freeMagics==listOf(1,2,5),"free spell indices")
 for(index in 0..5)for(pro in listOf(false,true)){
  verify(EditionPolicy.magic(index,pro)==(pro||listOf(1,2,5).contains(index)),"spell $index pro=$pro")
 }
 verify(!EditionPolicy.magic(6,false) && !EditionPolicy.magic(-1,false),"spell out of range")
 for(pro in listOf(false,true)){
  verify(EditionPolicy.customCreature(pro)==pro,"MY MAGIC CREATURE is PRO")
  verify(EditionPolicy.video(pro),"photo and video are free")
 }
 println("Edition Kotlin $n PASS")
}

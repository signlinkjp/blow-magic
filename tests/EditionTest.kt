package jp.signlink.blowmagic
fun main(){
 var n=0
 fun verify(ok:Boolean,msg:String){check(ok){msg};n++}
 for(debug in listOf(false,true))for(preview in listOf(false,true))for(verified in listOf(false,true)){
  verify(EditionPolicy.pro(debug,preview,verified)==(verified||(debug&&preview)),"entitlement")
 }
 // 1.0.1: both the dragon and the T-Rex are free.
 for(pro in listOf(false,true)){
  verify(EditionPolicy.creature(0,pro)==0,"off")
  verify(EditionPolicy.creature(1,pro)==1,"dragon is free")
  verify(EditionPolicy.creature(2,pro)==2,"T-Rex is free")
  verify(EditionPolicy.creature(-1,pro)==0,"invalid")
 }
 // 1.0.1: all six spells are free; PRO no longer gates any spell.
 verify(EditionPolicy.freeMagics==listOf(0,1,2,3,4,5),"free spell indices")
 for(index in 0..5)for(pro in listOf(false,true)){
  verify(EditionPolicy.magic(index,pro),"spell $index pro=$pro")
 }
 verify(!EditionPolicy.magic(6,false) && !EditionPolicy.magic(-1,false),"spell out of range")
 for(pro in listOf(false,true)){
  verify(EditionPolicy.customCreature(pro)==pro,"MY MAGIC CREATURE is PRO")
  verify(EditionPolicy.video(pro),"photo and video are free")
 }
 println("Edition Kotlin $n PASS")
}

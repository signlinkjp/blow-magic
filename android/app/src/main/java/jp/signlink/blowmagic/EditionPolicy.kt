package jp.signlink.blowmagic
// The same product matrix the iOS build compiles: the app is free, and PRO is one non-consumable
// purchase. Android has no billing wired yet, so the verified purchase is the "storePro"
// preference the (not yet built) store screen will write.
internal object EditionPolicy {
    // Indices into Magic.allCases: 🌪️ 風, 🫧 泡, 🔥 炎, 🧊 氷, 💧 水, 🌸 花
    // 1.0.1: all six magics are free; PRO is only the external data import (MY MAGIC CREATURE).
    val freeMagics=listOf(0,1,2,3,4,5)
    fun pro(debug:Boolean,preview:Boolean,verifiedPurchase:Boolean=false)=verifiedPurchase||(debug&&preview)
    // Both creatures (dragon 1, T-Rex 2) are free (1.0.1).
    fun creature(requested:Int,pro:Boolean)=when(requested){0->0;1->1;2->2;else->0}
    fun magic(index:Int,pro:Boolean)=freeMagics.contains(index)
    fun customCreature(pro:Boolean)=pro
    fun video(pro:Boolean)=true
}

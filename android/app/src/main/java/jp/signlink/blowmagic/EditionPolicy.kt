package jp.signlink.blowmagic
// The same product matrix the iOS build compiles: the app is free, and PRO is one non-consumable
// purchase. Android has no billing wired yet, so the verified purchase is the "storePro"
// preference the (not yet built) store screen will write.
internal object EditionPolicy {
    // Indices into Magic.allCases: 🌪️ 風, 🫧 泡, 🔥 炎, 🧊 氷, 💧 水, 🌸 花
    val freeMagics=listOf(1,2,5)
    fun pro(debug:Boolean,preview:Boolean,verifiedPurchase:Boolean=false)=verifiedPurchase||(debug&&preview)
    fun creature(requested:Int,pro:Boolean)=when(requested){0->0;1->if(pro)1 else 0;2->2;else->0}
    fun magic(index:Int,pro:Boolean)=pro||freeMagics.contains(index)
    fun customCreature(pro:Boolean)=pro
    fun video(pro:Boolean)=true
}

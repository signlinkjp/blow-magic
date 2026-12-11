package jp.signlink.blowmagic
internal object EditionPolicy {
    fun pro(debug:Boolean,preview:Boolean,verifiedPurchase:Boolean=false)=verifiedPurchase||(debug&&preview)
    fun creature(requested:Int,pro:Boolean)=when(requested){0,1->requested;2->if(pro)2 else 1;else->0}
    fun video(pro:Boolean)=pro
}

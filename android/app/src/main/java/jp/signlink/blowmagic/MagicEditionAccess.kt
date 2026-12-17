package jp.signlink.blowmagic
import android.content.Context
import android.content.pm.ApplicationInfo
// Local preview applies only to debuggable builds. The store entitlement is the "storePro"
// preference, written only by a verified Google Play purchase; the Android store screen is not
// built yet, so a release build has PRO off.
internal object MagicEditionAccess {
    fun debug(c:Context)=(c.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE)!=0
    fun verifiedPurchase(c:Context)=MagicPreferences.store(c).getBoolean("storePro",false)
    fun pro(c:Context)=EditionPolicy.pro(debug(c),MagicPreferences.store(c).getBoolean("previewPro",true),verifiedPurchase(c))
    fun creature(c:Context,requested:Int)=EditionPolicy.creature(requested,pro(c))
    fun magic(c:Context,index:Int)=EditionPolicy.magic(index,pro(c))
    fun custom(c:Context)=EditionPolicy.customCreature(pro(c))
    fun video(c:Context)=EditionPolicy.video(pro(c))
}

package jp.signlink.blowmagic
import android.content.Context
import android.content.pm.ApplicationInfo
// Local preview applies only to debuggable builds; store entitlement not connected.
internal object MagicEditionAccess {
    fun debug(c:Context)=(c.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE)!=0
    fun pro(c:Context)=EditionPolicy.pro(debug(c),MagicPreferences.store(c).getBoolean("previewPro",true))
    fun creature(c:Context,requested:Int)=EditionPolicy.creature(requested,pro(c))
    fun video(c:Context)=EditionPolicy.video(pro(c))
}

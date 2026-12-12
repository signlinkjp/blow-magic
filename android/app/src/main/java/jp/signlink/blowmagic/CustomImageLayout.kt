package jp.signlink.blowmagic

internal object CustomImageLayout {
    fun rect(viewW:Double,viewH:Double,imageW:Double,imageH:Double,scale:Double):DoubleArray? {
        if(listOf(viewW,viewH,imageW,imageH,scale).any{!it.isFinite()||it<=0} || scale !in 0.2..0.85)return null
        val fit=minOf(viewW*scale/imageW,viewH*scale/imageH)
        val w=imageW*fit;val h=imageH*fit
        return doubleArrayOf((viewW-w)/2,(viewH-h)/2,w,h)
    }
    fun anchor(r:DoubleArray,u:Double,v:Double):DoubleArray? {
        if(r.size!=4||r.any{!it.isFinite()}||r[2]<=0||r[3]<=0||!u.isFinite()||!v.isFinite()||u !in 0.0..1.0||v !in 0.0..1.0)return null
        return doubleArrayOf(r[0]+r[2]*u,r[1]+r[3]*v)
    }
    fun uv(r:DoubleArray,x:Double,y:Double):DoubleArray? {
        if(r.size!=4||r.any{!it.isFinite()}||r[2]<=0||r[3]<=0||!x.isFinite()||!y.isFinite())return null
        val u=(x-r[0])/r[2];val v=(y-r[1])/r[3]
        if(u !in 0.0..1.0 || v !in 0.0..1.0)return null
        return doubleArrayOf(u,v)
    }
}

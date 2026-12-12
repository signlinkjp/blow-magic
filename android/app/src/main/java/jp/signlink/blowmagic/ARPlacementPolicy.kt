package jp.signlink.blowmagic

// No.023-I: shared numeric floor placement rules. Does not infer a surface.
internal object ARPlacementPolicy {
    const val retryMillis=2000L
    const val retryIntervalMillis=200L
    const val neighborFraction=.018f
    fun accepts(distance:Double,belowCamera:Double)=distance.isFinite() && belowCamera.isFinite() && distance in 0.35..6.0 && belowCamera>=.18
    fun scale(kind:Int,userScale:Double):Double {
        val factor=if(userScale.isFinite())userScale.coerceIn(.5,3.0) else 1.0
        return (if(kind==1).75 else .45)*factor
    }
    fun expired(elapsed:Long)=elapsed>retryMillis
}

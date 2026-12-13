package jp.signlink.blowmagic

// No.023-I: shared numeric floor placement rules. Does not infer a surface.
internal object ARPlacementPolicy {
    const val retryMillis=2000L
    const val retryIntervalMillis=200L
    const val neighborFraction=.018f
    fun accepts(distance:Double,belowCamera:Double)=distance.isFinite() && belowCamera.isFinite() && distance in 0.35..6.0 && belowCamera>=.18
    fun scale(kind:Int,userScale:Double):Double {
        val factor=ARPlacementPolicy.userScale(userScale)
        return (if(kind==1).75 else .45)*factor
    }
    fun userScale(value:Double)=if(value.isFinite())value.coerceIn(.1,5.0) else 1.0
    fun wrapYaw(value:Double):Double {
        if(!value.isFinite())return 0.0
        val x=value%360.0
        return if(x>180)x-360 else if(x< -180)x+360 else x
    }
    fun expired(elapsed:Long)=elapsed>retryMillis
    // No.023-K: one definition of the four adjacent probes, in a fixed order, so both platforms
    // search the same places in the same sequence. Points outside the view are the caller's
    // problem to drop (a hit test outside the viewport is undefined).
    fun neighbors(x:Double,y:Double,radius:Double):List<Pair<Double,Double>> {
        if(!x.isFinite() || !y.isFinite() || !radius.isFinite() || radius<=0) return emptyList()
        return listOf(Pair(x-radius,y),Pair(x+radius,y),Pair(x,y-radius),Pair(x,y+radius))
    }
}

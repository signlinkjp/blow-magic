package jp.signlink.blowmagic

import java.util.UUID

// No.023-B: container preflight only; not permission to decode/render the asset.
internal object CustomCreaturePreflight {
    const val MAX_BYTES=30*1024*1024
    const val MAX_JSON=4*1024*1024
    fun checkGLB(b:ByteArray):Boolean {
        if(b.size !in 24..MAX_BYTES)return false
        fun u32(i:Int):Long = (b[i].toLong() and 255) or ((b[i+1].toLong() and 255) shl 8) or ((b[i+2].toLong() and 255) shl 16) or ((b[i+3].toLong() and 255) shl 24)
        if(u32(0)!=0x46546c67L || u32(4)!=2L || u32(8)!=b.size.toLong())return false
        var offset=12;var chunks=0
        while(offset<b.size){
            if(b.size-offset<8)return false
            val length=u32(offset);val kind=u32(offset+4);offset+=8
            if(length<=0 || length%4!=0L || length>b.size-offset)return false
            if(chunks==0){
                if(kind!=0x4e4f534aL || length>MAX_JSON)return false
                // Structural UTF-8/JSON parsing is an additional Android platform gate.
                var first=offset
                while(first<offset+length && b[first].toInt() in listOf(9,10,13,32))first++
                if(first>=offset+length || b[first].toInt()!=123)return false
            }else if(chunks!=1 || kind!=0x004e4942L)return false
            chunks++;offset+=length.toInt()
        }
        return chunks>0 && offset==b.size
    }
}

internal data class CustomCreatureDescriptor(
    val id:UUID,val kind:Kind,val scale:Double,val anchor:List<Double>,
    val direction:List<Double>,val jawNode:String?=null
){
    enum class Kind { static3D, rigged3D, image2D }
    fun isValid():Boolean {
        if(!scale.isFinite() || scale !in .05..10.0 || anchor.size!=3 || direction.size!=3 ||
            anchor.any{!it.isFinite() || kotlin.math.abs(it)>10000} ||
            direction.any{!it.isFinite() || kotlin.math.abs(it)>1} ||
            direction.sumOf{it*it}<=.000001)return false
        return when(kind){
            Kind.image2D -> anchor[0] in 0.0..1.0 && anchor[1] in 0.0..1.0 && anchor[2]==0.0 && jawNode==null
            Kind.static3D -> jawNode==null
            Kind.rigged3D -> jawNode==null || (jawNode.isNotEmpty() && jawNode.toByteArray(Charsets.UTF_8).size<=256)
        }
    }
}

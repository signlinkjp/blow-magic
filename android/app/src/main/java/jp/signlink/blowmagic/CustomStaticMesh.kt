package jp.signlink.blowmagic

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

/**
 * No.023-C/D, widened in No.025-B for real exports.
 *
 * One static triangle mesh, optionally with one embedded PNG base-colour texture. What a
 * Blender / Tripo / Sketchfab "download as GLB" actually contains is accepted — a NORMAL
 * attribute, accessors in any order, 8/16/32-bit indices, one node transform and a sampler —
 * and everything else is refused with a [CustomCreatureIssue].
 *
 * The reader copies positions, UVs and the PNG into this small value; the foreign JSON is never
 * handed to Filament (see [canonicalGLB], which rebuilds a GLB from the numbers only).
 */
internal data class CustomStaticMesh(val positions:FloatArray,val indices:IntArray,val baseColor:DoubleArray,val metallic:Double,val roughness:Double,val uv:FloatArray?,val png:ByteArray?) {
    companion object {
        fun decode(bytes:ByteArray):CustomStaticMesh?=runCatching{decodeOrThrow(bytes)}.getOrNull()

        fun decodeOrThrow(bytes:ByteArray):CustomStaticMesh {
            require(CustomCreaturePreflight.checkGLB(bytes)){CustomCreatureIssue.corruptContainer.code}
            fun fail(issue:CustomCreatureIssue):Nothing=throw CustomImportException(issue)
            fun u32(i:Int):Int=(bytes[i].toInt() and 255) or ((bytes[i+1].toInt() and 255) shl 8) or ((bytes[i+2].toInt() and 255) shl 16) or ((bytes[i+3].toInt() and 255) shl 24)
            val jsonLength=u32(12)
            if(jsonLength<=0 || 20+jsonLength>bytes.size) fail(CustomCreatureIssue.corruptContainer)
            val root=CustomJson.parseObject(String(bytes,20,jsonLength,Charsets.UTF_8)) ?: fail(CustomCreatureIssue.badJSON)
            if((root["asset"] as? Map<*,*>)?.get("version") as? String != "2.0") fail(CustomCreatureIssue.versionUnsupported)
            for(key in listOf("extensionsRequired","extensionsUsed")) if((root[key] as? List<*>)?.isNotEmpty()==true) fail(CustomCreatureIssue.compressed)

            val buffers=root["buffers"] as? List<*> ?: fail(CustomCreatureIssue.malformed)
            if(buffers.size!=1) fail(CustomCreatureIssue.malformed)
            val buffer=buffers[0] as? Map<*,*> ?: fail(CustomCreatureIssue.malformed)
            if(buffer["uri"]!=null) fail(CustomCreatureIssue.externalResource)
            val bufferLength=(buffer["byteLength"] as? Double)?.toInt() ?: fail(CustomCreatureIssue.malformed)
            val binStart=20+jsonLength+8
            if(binStart>bytes.size || bufferLength>bytes.size-binStart || bytes.size-binStart-bufferLength>3) fail(CustomCreatureIssue.corruptContainer)
            val binEnd=binStart+bufferLength
            val views=root["bufferViews"] as? List<*> ?: fail(CustomCreatureIssue.malformed)
            val accessors=root["accessors"] as? List<*> ?: fail(CustomCreatureIssue.malformed)

            class Span(val start:Int,val count:Int,val stride:Int,val component:Int)
            fun int(value:Any?):Int {
                val d=value as? Double ?: fail(CustomCreatureIssue.malformed)
                if(!d.isFinite() || d<0 || d>30*1024*1024 || d!=kotlin.math.floor(d)) fail(CustomCreatureIssue.malformed)
                return d.toInt()
            }
            fun optInt(map:Map<*,*>,key:String,fallback:Int):Int = if(map[key]!=null) int(map[key]) else fallback
            fun span(index:Any?,type:String,components:Int,allowed:List<Int>):Span {
                val i=int(index)
                if(i>=accessors.size) fail(CustomCreatureIssue.malformed)
                val accessor=accessors[i] as? Map<*,*> ?: fail(CustomCreatureIssue.malformed)
                val component=int(accessor["componentType"])
                if(component !in allowed) fail(CustomCreatureIssue.malformed)
                if(accessor["type"] as? String != type) fail(CustomCreatureIssue.malformed)
                if(accessor["normalized"] as? Boolean == true) fail(CustomCreatureIssue.malformed)
                val count=int(accessor["count"])
                if(count<=0) fail(CustomCreatureIssue.malformed)
                val viewIndex=int(accessor["bufferView"])
                if(viewIndex>=views.size) fail(CustomCreatureIssue.malformed)
                val view=views[viewIndex] as? Map<*,*> ?: fail(CustomCreatureIssue.malformed)
                if(int(view["buffer"])!=0) fail(CustomCreatureIssue.malformed)
                val viewOffset=optInt(view,"byteOffset",0)
                val viewLength=int(view["byteLength"])
                if(viewOffset%4!=0 || viewLength<=0 || viewOffset+viewLength>bufferLength) fail(CustomCreatureIssue.malformed)
                val componentSize=when(component){5121->1;5123->2;else->4}
                val element=componentSize*components
                val stride=optInt(view,"byteStride",element)
                if(stride<element || stride%componentSize!=0) fail(CustomCreatureIssue.malformed)
                val offset=optInt(accessor,"byteOffset",0)
                if(offset%componentSize!=0 || offset+element>viewLength) fail(CustomCreatureIssue.malformed)
                val start=binStart+viewOffset+offset
                if(start+(count-1)*stride+element>binEnd) fail(CustomCreatureIssue.malformed)
                return Span(start,count,stride,component)
            }
            fun float(offset:Int)=Float.fromBits(u32(offset))

            if(root["scene"]!=null && int(root["scene"])!=0) fail(CustomCreatureIssue.malformed)
            val scenes=root["scenes"] as? List<*> ?: fail(CustomCreatureIssue.multipleNodes)
            if(scenes.size!=1) fail(CustomCreatureIssue.multipleNodes)
            val sceneNodes=(scenes[0] as? Map<*,*>)?.get("nodes") as? List<*> ?: fail(CustomCreatureIssue.multipleNodes)
            if(sceneNodes.size!=1 || int(sceneNodes[0])!=0) fail(CustomCreatureIssue.multipleNodes)
            val nodes=root["nodes"] as? List<*> ?: fail(CustomCreatureIssue.multipleNodes)
            if(nodes.size!=1) fail(CustomCreatureIssue.multipleNodes)
            val node=nodes[0] as? Map<*,*> ?: fail(CustomCreatureIssue.malformed)
            if(node["children"]!=null || node["matrix"]!=null || node["skin"]!=null) fail(CustomCreatureIssue.malformed)
            if(int(node["mesh"])!=0) fail(CustomCreatureIssue.malformed)

            val meshes=root["meshes"] as? List<*> ?: fail(CustomCreatureIssue.malformed)
            if(meshes.size!=1) fail(CustomCreatureIssue.multipleMeshes)
            val primitives=(meshes[0] as? Map<*,*>)?.get("primitives") as? List<*> ?: fail(CustomCreatureIssue.malformed)
            if(primitives.size!=1) fail(CustomCreatureIssue.multiplePrimitives)
            val prim=primitives[0] as? Map<*,*> ?: fail(CustomCreatureIssue.malformed)
            if(optInt(prim,"mode",4)!=4) fail(CustomCreatureIssue.malformed)
            val attrs=prim["attributes"] as? Map<*,*> ?: fail(CustomCreatureIssue.malformed)
            if(attrs["JOINTS_0"]!=null || attrs["WEIGHTS_0"]!=null) fail(CustomCreatureIssue.rigged)
            if(attrs["POSITION"]==null) fail(CustomCreatureIssue.malformed)

            val positionsSpan=span(attrs["POSITION"],"VEC3",3,listOf(5126))
            if(positionsSpan.count>CustomCreaturePreflight.MAX_VERTICES) fail(CustomCreatureIssue.modelTooComplex)
            val positions=FloatArray(positionsSpan.count*3)
            for(i in 0 until positionsSpan.count) for(k in 0..2) {
                val v=float(positionsSpan.start+i*positionsSpan.stride+k*4)
                if(!v.isFinite() || abs(v)>10000) fail(CustomCreatureIssue.malformed)
                positions[i*3+k]=v
            }
            // p' = T + R * (S * p), as glTF composes the node transform
            fun numbers(key:String,size:Int):DoubleArray? {
                val raw=node[key] as? List<*> ?: return null
                if(raw.size!=size) fail(CustomCreatureIssue.malformed)
                return DoubleArray(size){ j->(raw[j] as? Double)?.takeIf{it.isFinite() && abs(it)<=1000} ?: fail(CustomCreatureIssue.malformed) }
            }
            val translation=numbers("translation",3)
            val scale=numbers("scale",3)
            if(scale!=null && scale.any{abs(it)<=0.000001}) fail(CustomCreatureIssue.malformed)
            val q=numbers("rotation",4)
            var rotation=floatArrayOf(1f,0f,0f, 0f,1f,0f, 0f,0f,1f)
            if(q!=null){
                val length=kotlin.math.sqrt(q[0]*q[0]+q[1]*q[1]+q[2]*q[2]+q[3]*q[3])
                if(!length.isFinite() || length<=0.000001) fail(CustomCreatureIssue.malformed)
                val x=q[0]/length;val y=q[1]/length;val z=q[2]/length;val w=q[3]/length
                rotation=floatArrayOf((1-2*(y*y+z*z)).toFloat(),(2*(x*y-z*w)).toFloat(),(2*(x*z+y*w)).toFloat(),
                    (2*(x*y+z*w)).toFloat(),(1-2*(x*x+z*z)).toFloat(),(2*(y*z-x*w)).toFloat(),
                    (2*(x*z-y*w)).toFloat(),(2*(y*z+x*w)).toFloat(),(1-2*(x*x+y*y)).toFloat())
            }
            if(translation!=null || scale!=null || q!=null){
                for(i in 0 until positionsSpan.count){
                    val px=positions[i*3]*(scale?.get(0)?.toFloat() ?: 1f)
                    val py=positions[i*3+1]*(scale?.get(1)?.toFloat() ?: 1f)
                    val pz=positions[i*3+2]*(scale?.get(2)?.toFloat() ?: 1f)
                    positions[i*3]=rotation[0]*px+rotation[1]*py+rotation[2]*pz+(translation?.get(0)?.toFloat() ?: 0f)
                    positions[i*3+1]=rotation[3]*px+rotation[4]*py+rotation[5]*pz+(translation?.get(1)?.toFloat() ?: 0f)
                    positions[i*3+2]=rotation[6]*px+rotation[7]*py+rotation[8]*pz+(translation?.get(2)?.toFloat() ?: 0f)
                }
            }

            val indices:IntArray
            if(prim["indices"]!=null){
                val indexSpan=span(prim["indices"],"SCALAR",1,listOf(5121,5123,5125))
                if(indexSpan.count%3!=0 || indexSpan.count>CustomCreaturePreflight.MAX_INDICES) fail(CustomCreatureIssue.modelTooComplex)
                indices=IntArray(indexSpan.count)
                for(i in 0 until indexSpan.count){
                    val at=indexSpan.start+i*indexSpan.stride
                    val value=when(indexSpan.component){
                        5121->bytes[at].toInt() and 255
                        5123->(bytes[at].toInt() and 255) or ((bytes[at+1].toInt() and 255) shl 8)
                        else->u32(at)
                    }
                    if(value>=positionsSpan.count) fail(CustomCreatureIssue.malformed)
                    indices[i]=value
                }
            }else{
                if(positionsSpan.count%3!=0) fail(CustomCreatureIssue.malformed)
                indices=IntArray(positionsSpan.count){it}
            }

            var baseColor=doubleArrayOf(.04,.62,.58,1.0);var metallic=.08;var roughness=.58
            var uv:FloatArray?=null;var png:ByteArray?=null
            if(prim["material"]!=null){
                val index=int(prim["material"])
                val materials=root["materials"] as? List<*> ?: fail(CustomCreatureIssue.malformed)
                if(index>=materials.size) fail(CustomCreatureIssue.malformed)
                val material=materials[index] as? Map<*,*> ?: fail(CustomCreatureIssue.malformed)
                (material["alphaMode"] as? String)?.let{ if(it!="OPAQUE" && it!="MASK") fail(CustomCreatureIssue.textureUnsupported) }
                val pbr=material["pbrMetallicRoughness"] as? Map<*,*>
                if(pbr!=null){
                    fun unit(value:Any?):Double {
                        val d=value as? Double ?: fail(CustomCreatureIssue.malformed)
                        if(!d.isFinite() || d !in 0.0..1.0) fail(CustomCreatureIssue.malformed)
                        return d
                    }
                    (pbr["baseColorFactor"] as? List<*>)?.let{raw->
                        if(raw.size!=4) fail(CustomCreatureIssue.malformed)
                        baseColor=DoubleArray(4){unit(raw[it])};baseColor[3]=1.0
                    }
                    pbr["metallicFactor"]?.let{metallic=unit(it)}
                    pbr["roughnessFactor"]?.let{roughness=unit(it)}
                    val texture=pbr["baseColorTexture"] as? Map<*,*>
                    if(texture!=null){
                        texture["texCoord"]?.let{ if(int(it)!=0) fail(CustomCreatureIssue.textureUnsupported) }
                        val textureIndex=int(texture["index"])
                        val textures=root["textures"] as? List<*> ?: fail(CustomCreatureIssue.textureUnsupported)
                        if(textureIndex>=textures.size) fail(CustomCreatureIssue.textureUnsupported)
                        val textureItem=textures[textureIndex] as? Map<*,*> ?: fail(CustomCreatureIssue.textureUnsupported)
                        val source=int(textureItem["source"])
                        val images=root["images"] as? List<*> ?: fail(CustomCreatureIssue.textureUnsupported)
                        if(source>=images.size) fail(CustomCreatureIssue.textureUnsupported)
                        val image=images[source] as? Map<*,*> ?: fail(CustomCreatureIssue.textureUnsupported)
                        if(image["uri"]!=null) fail(CustomCreatureIssue.externalResource)
                        if(image["mimeType"] as? String!="image/png") fail(CustomCreatureIssue.textureUnsupported)
                        val viewIndex=int(image["bufferView"])
                        if(viewIndex>=views.size) fail(CustomCreatureIssue.textureUnsupported)
                        val view=views[viewIndex] as? Map<*,*> ?: fail(CustomCreatureIssue.textureUnsupported)
                        if(view["byteStride"]!=null || int(view["buffer"])!=0) fail(CustomCreatureIssue.textureUnsupported)
                        val viewOffset=optInt(view,"byteOffset",0)
                        val viewLength=int(view["byteLength"])
                        if(viewOffset%4!=0 || viewOffset+viewLength>bufferLength || viewLength<33 || viewLength>CustomCreaturePreflight.MAX_IMAGE_BYTES) {
                            fail(CustomCreatureIssue.textureTooLarge)
                        }
                        val imageBytes=bytes.copyOfRange(binStart+viewOffset,binStart+viewOffset+viewLength)
                        val size=CustomCreaturePreflight.pngSize(imageBytes) ?: fail(CustomCreatureIssue.textureUnsupported)
                        if(size.first !in 1..2048 || size.second !in 1..2048) fail(CustomCreatureIssue.textureTooLarge)
                        val colorType=imageBytes[25].toInt() and 255
                        if((imageBytes[24].toInt() and 255)!=8 || (colorType!=2 && colorType!=6) ||
                            imageBytes[26].toInt()!=0 || imageBytes[27].toInt()!=0 || imageBytes[28].toInt()!=0) {
                            fail(CustomCreatureIssue.textureUnsupported)
                        }
                        png=imageBytes
                    }
                }
            }
            if(png!=null){
                val uvAccessor=attrs["TEXCOORD_0"] ?: fail(CustomCreatureIssue.textureUnsupported)
                val uvSpan=span(uvAccessor,"VEC2",2,listOf(5126))
                if(uvSpan.count!=positionsSpan.count) fail(CustomCreatureIssue.malformed)
                val coords=FloatArray(uvSpan.count*2)
                for(i in 0 until uvSpan.count) for(k in 0..1){
                    val value=float(uvSpan.start+i*uvSpan.stride+k*4)
                    if(!value.isFinite() || value !in 0f..1f) fail(CustomCreatureIssue.malformed)
                    coords[i*2+k]=value
                }
                uv=coords
            }
            return CustomStaticMesh(positions,indices,baseColor,metallic,roughness,uv,png)
        }
    }

    fun canonicalGLB(sanitizedPNG:ByteArray?=null):ByteBuffer {
        require((uv==null)==(sanitizedPNG==null) && (png==null)==(sanitizedPNG==null))
        require(sanitizedPNG==null || sanitizedPNG.size in 33..20*1024*1024)
        val count=positions.size/3
        val normals=FloatArray(positions.size)
        for(i in indices.indices step 3){
            val a=indices[i]*3;val b=indices[i+1]*3;val c=indices[i+2]*3
            val ux=positions[b]-positions[a];val uy=positions[b+1]-positions[a+1];val uz=positions[b+2]-positions[a+2]
            val vx=positions[c]-positions[a];val vy=positions[c+1]-positions[a+1];val vz=positions[c+2]-positions[a+2]
            val x=uy*vz-uz*vy;val y=uz*vx-ux*vz;val z=ux*vy-uy*vx
            for(j in intArrayOf(a,b,c)){normals[j]+=x;normals[j+1]+=y;normals[j+2]+=z}
        }
        for(i in normals.indices step 3){val x=normals[i];val y=normals[i+1];val z=normals[i+2];val d=kotlin.math.sqrt(x*x+y*y+z*z);if(d>1e-6f && d.isFinite()){normals[i]=x/d;normals[i+1]=y/d;normals[i+2]=z/d}else{normals[i]=0f;normals[i+1]=1f;normals[i+2]=0f}}
        val lo=FloatArray(3){Float.POSITIVE_INFINITY};val hi=FloatArray(3){Float.NEGATIVE_INFINITY}
        for(i in positions.indices){lo[i%3]=minOf(lo[i%3],positions[i]);hi[i%3]=maxOf(hi[i%3],positions[i])}
        val pBytes=positions.size*4;val iBytes=indices.size*4;val nBytes=normals.size*4;val coreBytes=pBytes+iBytes+nBytes
        val uvBytes=(uv?.size ?: 0)*4
        val texBytes=sanitizedPNG?.size ?: 0
        val rawTotal=coreBytes+uvBytes+texBytes;val total=(rawTotal+3)/4*4
        var json="""{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0}],"meshes":[{"primitives":[{"attributes":{"POSITION":0,"NORMAL":2},"indices":1,"material":0}]}],"materials":[{"pbrMetallicRoughness":{"baseColorFactor":[${baseColor.joinToString(",")}],"metallicFactor":$metallic,"roughnessFactor":$roughness}}],"buffers":[{"byteLength":$total}],"bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":$pBytes,"target":34962},{"buffer":0,"byteOffset":$pBytes,"byteLength":$iBytes,"target":34963},{"buffer":0,"byteOffset":${pBytes+iBytes},"byteLength":$nBytes,"target":34962}],"accessors":[{"bufferView":0,"componentType":5126,"count":$count,"type":"VEC3","min":[${lo.joinToString(",")}],"max":[${hi.joinToString(",")}]},{"bufferView":1,"componentType":5125,"count":${indices.size},"type":"SCALAR"},{"bufferView":2,"componentType":5126,"count":$count,"type":"VEC3"}]}"""
        if(sanitizedPNG!=null){
            // Built from bounded numeric fields as a plain string, so no foreign JSON is trusted
            // and the class stays runnable on a plain JVM (tests/custom_import/main.kt).
            json="""{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0}],"meshes":[{"primitives":[{"attributes":{"POSITION":0,"NORMAL":2,"TEXCOORD_0":3},"indices":1,"material":0}]}],"materials":[{"pbrMetallicRoughness":{"baseColorFactor":[${baseColor.joinToString(",")}],"metallicFactor":$metallic,"roughnessFactor":$roughness,"baseColorTexture":{"index":0,"texCoord":0}}}],"buffers":[{"byteLength":$rawTotal}],"bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":$pBytes,"target":34962},{"buffer":0,"byteOffset":$pBytes,"byteLength":$iBytes,"target":34963},{"buffer":0,"byteOffset":${pBytes+iBytes},"byteLength":$nBytes,"target":34962},{"buffer":0,"byteOffset":$coreBytes,"byteLength":$uvBytes,"target":34962},{"buffer":0,"byteOffset":${coreBytes+uvBytes},"byteLength":$texBytes}],"accessors":[{"bufferView":0,"componentType":5126,"count":$count,"type":"VEC3","min":[${lo.joinToString(",")}],"max":[${hi.joinToString(",")}]},{"bufferView":1,"componentType":5125,"count":${indices.size},"type":"SCALAR"},{"bufferView":2,"componentType":5126,"count":$count,"type":"VEC3"},{"bufferView":3,"componentType":5126,"count":$count,"type":"VEC2"}],"images":[{"bufferView":4,"mimeType":"image/png"}],"samplers":[{"wrapS":33071,"wrapT":33071}],"textures":[{"source":0,"sampler":0}]}"""
        }
        val j=json.toByteArray(Charsets.UTF_8);val padded=(j.size+3)/4*4
        val out=ByteBuffer.allocateDirect(28+padded+total).order(ByteOrder.LITTLE_ENDIAN)
        out.putInt(0x46546c67).putInt(2).putInt(out.capacity()).putInt(padded).putInt(0x4e4f534a).put(j)
        repeat(padded-j.size){out.put(32.toByte())}
        out.putInt(total).putInt(0x004e4942)
        positions.forEach{out.putFloat(it)};indices.forEach{out.putInt(it)};normals.forEach{out.putFloat(it)};uv?.forEach{out.putFloat(it)};sanitizedPNG?.let{out.put(it)};repeat(total-rawTotal){out.put(0.toByte())}
        out.flip();return out
    }
}

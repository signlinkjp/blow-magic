package jp.signlink.blowmagic

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.charset.CodingErrorAction
import org.json.JSONObject
import org.json.JSONArray
import org.json.JSONTokener
import kotlin.math.abs

// Restricted single primitive, optional embedded PNG base color; no rigs/transforms/URIs/extensions.
internal data class CustomStaticMesh(val positions:FloatArray,val indices:IntArray,val baseColor:DoubleArray,val metallic:Double,val roughness:Double,val uv:FloatArray?,val png:ByteArray?) {
    companion object {
        fun decode(bytes:ByteArray):CustomStaticMesh?=runCatching {
            require(CustomCreaturePreflight.checkGLB(bytes))
            val b=ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            val jsonLength=b.getInt(12)
            val start=20+jsonLength+8
            require(start<=bytes.size && b.getInt(20+jsonLength+4)==0x004e4942)
            val text=Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes,20,jsonLength)).toString()
            val tok=JSONTokener(text);val root=tok.nextValue() as JSONObject;require(tok.nextClean()=='\u0000')
            fun keys(d:JSONObject,vararg allowed:String){val set=allowed.toSet();val it=d.keys();while(it.hasNext())require(it.next() in set)}
            fun int(x:Any?):Int {require(x is Number);val v=x.toDouble();require(v.isFinite() && v>=0 && v<=30*1024*1024 && v==kotlin.math.floor(v));return v.toInt()}
            fun opt(d:JSONObject,k:String,v:Int=0)=if(d.has(k))int(d.get(k)) else v
            fun one(d:JSONObject,k:String):JSONObject {val a=d.getJSONArray(k);require(a.length()==1);return a.getJSONObject(0)}
            keys(root,"asset","scene","scenes","nodes","meshes","buffers","bufferViews","accessors","materials","textures","images")
            val asset=root.getJSONObject("asset");keys(asset,"version","generator");require(asset.get("version")=="2.0")
            require(int(root.get("scene"))==0)
            val scene=one(root,"scenes");keys(scene,"nodes");val nodes=scene.getJSONArray("nodes");require(nodes.length()==1 && int(nodes.get(0))==0)
            val node=one(root,"nodes");keys(node,"mesh","name");require(int(node.get("mesh"))==0)
            val mesh=one(root,"meshes");keys(mesh,"primitives","name")
            val prim=one(mesh,"primitives");keys(prim,"attributes","indices","mode","material")
            val attrs=prim.getJSONObject("attributes");keys(attrs,"POSITION","TEXCOORD_0")
            require(int(attrs.get("POSITION"))==0 && int(prim.get("indices"))==1 && opt(prim,"mode",4)==4)
            var baseColor=doubleArrayOf(.04,.62,.58,1.0);var metallic=.08;var roughness=.58;var textured=false
            fun unit(x:Any?):Double {require(x is Number);val v=x.toDouble();require(v.isFinite() && v in 0.0..1.0);return v}
            if(prim.has("material")){
                require(int(prim.get("material"))==0)
                val mat=one(root,"materials");keys(mat,"name","pbrMetallicRoughness","alphaMode")
                require(!mat.has("alphaMode") || mat.get("alphaMode")=="OPAQUE")
                val pbr=if(mat.has("pbrMetallicRoughness"))mat.getJSONObject("pbrMetallicRoughness")else JSONObject()
                keys(pbr,"baseColorFactor","metallicFactor","roughnessFactor","baseColorTexture")
                if(pbr.has("baseColorFactor")){val a=pbr.getJSONArray("baseColorFactor");require(a.length()==4);baseColor=DoubleArray(4){unit(a.get(it))}}else baseColor=doubleArrayOf(1.0,1.0,1.0,1.0)
                baseColor[3]=1.0
                metallic=unit(if(pbr.has("metallicFactor"))pbr.get("metallicFactor")else 1.0)
                roughness=unit(if(pbr.has("roughnessFactor"))pbr.get("roughnessFactor")else 1.0)
                if(pbr.has("baseColorTexture")){
                    val t=pbr.getJSONObject("baseColorTexture");keys(t,"index","texCoord")
                    require(int(t.get("index"))==0 && opt(t,"texCoord")==0 && baseColor.all{it==1.0})
                    textured=true
                }
            }else require(!root.has("materials"))
            val buf=one(root,"buffers");keys(buf,"byteLength");val length=int(buf.get("byteLength"))
            require(length<=bytes.size-start && bytes.size-start-length<=3)
            if(textured){
                require(int(attrs.get("TEXCOORD_0"))==2)
                val tex=one(root,"textures");keys(tex,"source");require(int(tex.get("source"))==0)
                val image=one(root,"images");keys(image,"bufferView","mimeType");require(int(image.get("bufferView"))==3 && image.get("mimeType")=="image/png")
            }else require(!attrs.has("TEXCOORD_0") && !root.has("textures") && !root.has("images"))
            val views=root.getJSONArray("bufferViews");val acs=root.getJSONArray("accessors")
            require(views.length()==(if(textured)4 else 2) && acs.length()==(if(textured)3 else 2))
            fun range(i:Int,component:Int,type:String,stride:Int,maxCount:Int):Pair<Int,Int>{
                val a=acs.getJSONObject(i);keys(a,"bufferView","byteOffset","componentType","count","type","min","max")
                require(int(a.get("bufferView"))==i && int(a.get("componentType"))==component && a.get("type")==type && opt(a,"byteOffset")==0)
                val count=int(a.get("count"));require(count in 1..maxCount)
                val v=views.getJSONObject(i);keys(v,"buffer","byteOffset","byteLength","target")
                val off=opt(v,"byteOffset");val len=int(v.get("byteLength"))
                require(int(v.get("buffer"))==0 && off%4==0 && len==count*stride && off<=length && len<=length-off)
                return Pair(start+off,count)
            }
            val (po,pc)=range(0,5126,"VEC3",12,100000)
            val (io,ic)=range(1,5125,"SCALAR",4,300000)
            require(ic%3==0 && (po+pc*12<=io || io+ic*4<=po))
            val p=FloatArray(pc*3){i->b.getFloat(po+i*4).also{require(it.isFinite() && abs(it)<=10000)}}
            val indices=IntArray(ic){i->b.getInt(io+i*4).also{require(it in 0 until pc)}}
            var uv:FloatArray?=null;var png:ByteArray?=null
            if(textured){
                val (uo,uc)=range(2,5126,"VEC2",8,100000);require(uc==pc)
                val v=views.getJSONObject(3);keys(v,"buffer","byteOffset","byteLength")
                val off=int(v.get("byteOffset"));val len=int(v.get("byteLength"))
                require(int(v.get("buffer"))==0 && off%4==0 && off<=length && len<=length-off && len in 33..8*1024*1024)
                val spans=listOf(po to po+pc*12,io to io+ic*4,uo to uo+uc*8,start+off to start+off+len).sortedBy{it.first}
                require(spans.zipWithNext().all{(a,b)->a.second<=b.first})
                val image=bytes.copyOfRange(start+off,start+off+len)
                val header=ByteBuffer.wrap(image).order(ByteOrder.BIG_ENDIAN)
                require(image.take(8).map{it.toInt() and 255}==listOf(137,80,78,71,13,10,26,10) && header.getInt(8)==13 && header.getInt(12)==0x49484452)
                require(header.getInt(16) in 1..2048 && header.getInt(20) in 1..2048 && image[24].toInt()==8 && image[25].toInt() in listOf(2,6) && image[26].toInt()==0 && image[27].toInt()==0 && image[28].toInt()==0)
                uv=FloatArray(uc*2){i->b.getFloat(uo+i*4).also{require(it.isFinite() && it in 0f..1f)}}
                png=image
            }
            CustomStaticMesh(p,indices,baseColor,metallic,roughness,uv,png)
        }.getOrNull()
    }
    // Rebuild a canonical local GLB. The foreign JSON and buffer are never sent to Filament.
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
            // Build all additions from bounded numeric fields, never foreign JSON.
            val root=JSONObject(json)
            root.getJSONArray("meshes").getJSONObject(0).getJSONArray("primitives").getJSONObject(0).getJSONObject("attributes").put("TEXCOORD_0",3)
            root.getJSONArray("materials").getJSONObject(0).getJSONObject("pbrMetallicRoughness").put("baseColorTexture",JSONObject().put("index",0))
            root.getJSONArray("buffers").getJSONObject(0).put("byteLength",rawTotal)
            root.getJSONArray("bufferViews").put(JSONObject().put("buffer",0).put("byteOffset",coreBytes).put("byteLength",uvBytes).put("target",34962))
                .put(JSONObject().put("buffer",0).put("byteOffset",coreBytes+uvBytes).put("byteLength",texBytes))
            root.getJSONArray("accessors").put(JSONObject().put("bufferView",3).put("componentType",5126).put("count",count).put("type","VEC2"))
            root.put("images",JSONArray().put(JSONObject().put("bufferView",4).put("mimeType","image/png")))
            root.put("samplers",JSONArray().put(JSONObject().put("wrapS",33071).put("wrapT",33071)))
            root.put("textures",JSONArray().put(JSONObject().put("source",0).put("sampler",0)))
            json=root.toString()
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

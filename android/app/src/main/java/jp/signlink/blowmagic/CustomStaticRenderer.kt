package jp.signlink.blowmagic

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import com.google.android.filament.Scene
import com.google.android.filament.gltfio.AssetLoader
import com.google.android.filament.gltfio.FilamentAsset
import com.google.android.filament.gltfio.ResourceLoader

// Standalone preview adapter; caller owns the Filament engine, scene and render thread.
// No.026-E: every part keeps its own material and PNG, so a character whose face, armour and
// cloth use different images still looks like itself after the import.
internal object CustomStaticRenderer {
    fun load(bytes:ByteArray,loader:AssetLoader,resources:ResourceLoader,scene:Scene):FilamentAsset? {
        val mesh=CustomStaticMesh.decode(bytes) ?: return null
        // Decode and re-encode each PNG to discard foreign metadata before Filament sees it.
        val safePNGs=mesh.parts.map{part->if(part.png!=null) sanitize(part.png) ?: return null else null}
        val asset=runCatching { loader.createAsset(mesh.canonicalGLB(safePNGs)) }.getOrNull() ?: return null
        return try {
            resources.loadResources(asset)
            scene.addEntities(asset.entities)
            asset
        } catch(e:Exception) {
            runCatching { scene.removeEntities(asset.entities) }
            loader.destroyAsset(asset)
            null
        }
    }
    private fun sanitize(data:ByteArray):ByteArray?=runCatching {
        val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
        BitmapFactory.decodeByteArray(data,0,data.size,bounds)
        require(bounds.outWidth in 1..2048 && bounds.outHeight in 1..2048 && bounds.outMimeType=="image/png")
        val options=BitmapFactory.Options().apply{inPreferredConfig=Bitmap.Config.ARGB_8888;inScaled=false}
        val bitmap=BitmapFactory.decodeByteArray(data,0,data.size,options) ?: error("decode")
        try {
            require(bitmap.width==bounds.outWidth && bitmap.height==bounds.outHeight && bitmap.allocationByteCount<=20*1024*1024)
            val stream=ByteArrayOutputStream()
            require(bitmap.compress(Bitmap.CompressFormat.PNG,100,stream))
            require(stream.size()<=20*1024*1024)
            stream.toByteArray()
        } finally {bitmap.recycle()}
    }.getOrNull()
    fun unload(asset:FilamentAsset,loader:AssetLoader,scene:Scene){
        scene.removeEntities(asset.entities)
        loader.destroyAsset(asset)
    }
}

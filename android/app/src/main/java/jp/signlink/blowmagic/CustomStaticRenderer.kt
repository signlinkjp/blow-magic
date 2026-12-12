package jp.signlink.blowmagic

import com.google.android.filament.Scene
import com.google.android.filament.gltfio.AssetLoader
import com.google.android.filament.gltfio.FilamentAsset
import com.google.android.filament.gltfio.ResourceLoader

// Standalone preview adapter; caller owns the Filament engine, scene and render thread.
// Not connected to the shipping file picker or creature selection.
internal object CustomStaticRenderer {
    fun load(bytes:ByteArray,loader:AssetLoader,resources:ResourceLoader,scene:Scene):FilamentAsset? {
        val mesh=CustomStaticMesh.decode(bytes) ?: return null
        val asset=runCatching { loader.createAsset(mesh.canonicalGLB()) }.getOrNull() ?: return null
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
    fun unload(asset:FilamentAsset,loader:AssetLoader,scene:Scene){
        scene.removeEntities(asset.entities)
        loader.destroyAsset(asset)
    }
}

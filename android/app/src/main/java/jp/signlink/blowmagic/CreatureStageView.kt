package jp.signlink.blowmagic

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.PointF
import android.graphics.Rect
import android.util.Log
import android.view.Choreographer
import android.view.View
import android.view.TextureView
import com.google.android.filament.Camera
import com.google.android.filament.Engine
import com.google.android.filament.EntityManager
import com.google.android.filament.IndirectLight
import com.google.android.filament.LightManager
import com.google.android.filament.Renderer
import com.google.android.filament.Scene
import com.google.android.filament.SwapChain
import com.google.android.filament.View as FilamentView
import com.google.android.filament.android.UiHelper
import com.google.android.filament.gltfio.Animator
import com.google.android.filament.gltfio.AssetLoader
import com.google.android.filament.gltfio.FilamentAsset
import com.google.android.filament.gltfio.Gltfio
import com.google.android.filament.gltfio.MaterialProvider
import com.google.android.filament.gltfio.ResourceLoader
import com.google.android.filament.gltfio.UbershaderProvider
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max

/**
 * No.022-B: the real 3D creature in the shipping LIVE MAGIC screen.
 *
 * A transparent Filament surface that sits between the camera preview and the 2D magic layer.
 * It draws the rigged GLB (PBR materials, textures, GPU skinning, authored idle clip) and applies
 * the performance computed by [CreatureStageCore]: the jaw opens with the *real* microphone
 * breath, the head and neck turn toward the detected face, blinking has head/wing/tail
 * follow-through, and the mouth socket is projected to screen coordinates so the 2D magic starts
 * exactly between the teeth.
 *
 * The view never touches the camera or the microphone; MainActivity owns those and pushes power
 * and the aim target in. Photo and video capture read the drawn frame with [snapshotBitmap].
 */
class CreatureStageView(context: Context) : TextureView(context) {

    companion object {
        private const val TAG = "CreatureStage"
        init { Gltfio.init() }
        const val DRAGON = 1
        const val TREX = 2
    }

    // ------------------------------------------------------------------ filament
    private val engine: Engine = Engine.create()
    private val renderer: Renderer = engine.createRenderer()
    private val scene: Scene = engine.createScene()
    private val view: FilamentView = engine.createView()
    private val cameraEntity = engine.entityManager.create()
    private val camera: Camera = engine.createCamera(cameraEntity)
    private val materialProvider: MaterialProvider = UbershaderProvider(engine)
    private val assetLoader = AssetLoader(engine, materialProvider, EntityManager.get())
    private val resourceLoader = ResourceLoader(engine)
    private var indirectLight: IndirectLight? = null
    private val stageLightEntities = mutableListOf<Int>()
    private var magicLightEntity = 0
    private var magicIntensity = 0f
    private val magicColors = arrayOf(floatArrayOf(.72f,.92f,1f),floatArrayOf(.65f,.9f,1f),floatArrayOf(1f,.43f,.09f),floatArrayOf(.35f,.75f,1f),floatArrayOf(.24f,.65f,1f),floatArrayOf(1f,.48f,.7f))
    private val uiHelper = UiHelper(UiHelper.ContextErrorPolicy.DONT_CHECK)
    private var swapChain: SwapChain? = null
    private val transforms get() = engine.transformManager

    // ------------------------------------------------------------------ content
    private var spec: CreatureLabRig.CreatureSpec = CreatureLabRig.TREX
    private var creature: FilamentAsset? = null
    private var animator: Animator? = null
    private var animIndex = -1
    private var animDuration = 1f
    private var jawEntity = 0
    private var headEntity = 0
    private val bones = HashMap<String, Int>()
    private val nameOfEntity = HashMap<Int, String>()
    private val boneAxes = HashMap<String, Array<FloatArray>>()
    private val preModify = HashMap<String, FloatArray>()
    private val lastSet = HashMap<String, FloatArray>()
    private var modelMatrix = CreatureLabRig.identity()
    /** Model bounds and the normalisation used to place the creature (see [framingFor]). */
    private var stageBounds: CreatureStageCore.Bounds? = null
    private var normaliseMatrix: FloatArray? = null
    private var framing: CreatureStageCore.Framing? = null
    private var framingWidth = 0
    private var framingHeight = 0
    private var eyes: List<Int> = emptyList()

    // ------------------------------------------------------------------ state
    private var running = false
    private var startNanos = 0L
    private var lastFrameNanos = 0L
    private var state = CreatureStageCore.State()
    @Volatile private var rawPower = 0f
    @Volatile private var effect = 1
    @Volatile private var aimX = 0f
    @Volatile private var aimY = 0f
    @Volatile private var aiming = false
    private var kind = 0
    private var viewProjection = CreatureStageCore.viewProjection(
        CreatureStageCore.CAMERA, 1f, 1f
    )
    private val mouthScreen = PointF()
    private val feetScreen = PointF()
    private var mouthValid = false
    private var pendingModel: String? = null
    private var customBytes:ByteArray?=null
    private var customStatic=false
    private var customAnchor=floatArrayOf(.5f,.65f,.5f)
    private var customYaw=0f
    internal fun setCustomAnchor(x:Float,y:Float,z:Float){if(floatArrayOf(x,y,z).all{it.isFinite() && it in 0f..1f})customAnchor=floatArrayOf(x,y,z)}
    /** No.026-E: turn the imported character to face the camera; the mouth anchor follows it. */
    internal fun setCustomYaw(degrees:Float){
        if(!degrees.isFinite())return
        customYaw=degrees.coerceIn(-180f,180f)
        if(!customStatic)return
        refreshCustomMatrix()
    }
    private fun refreshCustomMatrix(){
        val normalise=normaliseMatrix ?: return
        modelMatrix=CreatureLabRig.multiply(
            CreatureLabRig.multiply(CreatureStageCore.rootMatrix(),normalise),
            CreatureLabRig.rotation(floatArrayOf(0f,1f,0f),customYaw)
        )
        applyRoot()
    }
    val ready: Boolean get() = creature != null

    /** True once a load has definitively failed (unreadable asset or unparsable GLB). */
    @Volatile private var loadFailed = false
    val failed: Boolean get() = loadFailed

    // ------------------------------------------------------------------ diagnostics
    private var framesDrawn = 0L
    private var beginFrameFailures = 0
    private var firstFailureNanos = 0L
    private var stallLoggedNanos = 0L
    private var recoveryAttempted = false
    private var stallFallbackDelivered = false
    var onRenderStall: (() -> Unit)? = null
    private var swapChainsCreated = 0
    private var noChainLogged = false
    private var probeFile: File? = null
    private var probeAtFrame = 0L

    init {
        isOpaque = false
        uiHelper.setOpaque(false)
        configureView()
        addLights()
        addAmbient()
        uiHelper.renderCallback = object : UiHelper.RendererCallback {
            override fun onNativeWindowChanged(surface: android.view.Surface) {
                swapChain?.let { engine.destroySwapChain(it) }
                swapChain = try {
                    engine.createSwapChain(surface, uiHelper.swapChainFlags)
                } catch (error: Exception) {
                    Log.e(TAG, "STAGE_SWAPCHAIN_FAIL ${error.message}")
                    null
                }
                swapChainsCreated++
                noChainLogged = false
                Log.i(TAG, "STAGE_SWAPCHAIN chain=$swapChainsCreated flags=${uiHelper.swapChainFlags}")
            }

            override fun onDetachedFromSurface() {
                swapChain?.let { engine.destroySwapChain(it); swapChain = null }
                Log.i(TAG, "STAGE_SWAPCHAIN detach")
            }

            override fun onResized(width: Int, height: Int) {
                // UiHelper passes its *desired* size here when the TextureView surface is first
                // attached, and that is 0x0 unless setDesiredSize() was called (see
                // UiHelper.TextureViewHandler). Applying 0x0 as the Filament viewport is what kept
                // the 3D layer invisible on Android: a zero-size viewport draws nothing at all, so
                // every frame reached the screen as a transparent clear.
                applyViewport(width, height, "uihelper")
            }
        }
        surfaceTextureListener = object : SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(st: android.graphics.SurfaceTexture, w: Int, h: Int) {
                Log.i(TAG, "STAGE_SURFACE available ${w}x$h viewport=${view.viewport.width}x${view.viewport.height}")
                // The desired size must be set before attach: UiHelper hands it to onResized().
                if (w > 0 && h > 0) uiHelper.setDesiredSize(w, h)
                uiHelper.attachTo(this@CreatureStageView)
                applyViewport(w, h, "surface")
                pendingModel?.let { load(it); pendingModel = null }
            }

            override fun onSurfaceTextureSizeChanged(st: android.graphics.SurfaceTexture, w: Int, h: Int) {
                Log.i(TAG, "STAGE_SURFACE size ${w}x$h")
                applyViewport(w, h, "surface-size")
            }

            override fun onSurfaceTextureDestroyed(st: android.graphics.SurfaceTexture): Boolean {
                Log.i(TAG, "STAGE_SURFACE destroyed")
                uiHelper.detach(); return true
            }

            override fun onSurfaceTextureUpdated(st: android.graphics.SurfaceTexture) {}
        }
    }

    /**
     * Sets the Filament viewport to a real pixel size. Zero sizes (UiHelper reports its unset
     * desired width/height as 0 before [UiHelper.setDesiredSize] has run) never reach the view.
     */
    private fun applyViewport(width: Int, height: Int, source: String) {
        val w = if (width > 0) width else this.width
        val h = if (height > 0) height else this.height
        if (w <= 0 || h <= 0) {
            Log.w(TAG, "STAGE_VIEWPORT skip ${width}x$height from $source")
            return
        }
        if (view.viewport.width == w && view.viewport.height == h) return
        view.viewport = com.google.android.filament.Viewport(0, 0, w, h)
        Log.i(TAG, "STAGE_VIEWPORT ${w}x$h from $source")
    }

    // ------------------------------------------------------------------ public API

    /** 0 = hidden, [DRAGON] / [TREX] = that creature. */
    internal fun setCustomStatic(bytes:ByteArray) {
        customBytes=bytes.copyOf();kind=99;mouthValid=false;magicIntensity=0f;loadFailed=false;firstFailureNanos=0L;stallLoggedNanos=0L;recoveryAttempted=false;stallFallbackDelivered=false
        if(isAvailable)load("texture-fixture") else pendingModel="texture-fixture"
    }
    fun setCreature(value: Int) {
        if (value == kind) return
        kind = value
        customBytes=null;customStatic=false;magicIntensity=0f;customYaw=0f
        pendingModel = null; mouthValid = false; firstFailureNanos = 0L; stallLoggedNanos = 0L; recoveryAttempted = false; loadFailed = false; stallFallbackDelivered = false
        if (value == 0) {
            creature?.let { scene.removeEntities(it.entities); assetLoader.destroyAsset(it) }
            creature = null
            animator = null
            invalidateFrame()
            return
        }
        val key = if (value == TREX) "trex" else "fire-dragon"
        if (isAvailable) load(key) else pendingModel = key
    }

    /** Raw 0..1 breath power from the real microphone (already sensitivity-scaled). */
    fun setPower(power: Float) { rawPower = if(power.isFinite()) power.coerceIn(0f, 1f) else 0f }

    fun setEffect(index: Int) { effect = index.coerceIn(0,5) }

    /** Screen-space target from face tracking; [has] false returns the idle gaze. */
    fun setAim(x: Float, y: Float, has: Boolean) {
        aimX = x; aimY = y; aiming = has
    }

    /** Mouth socket in view pixels, or null before the first frame. */
    fun mouthPoint(): PointF? = if (mouthValid) PointF(mouthScreen.x, mouthScreen.y) else null

    /** Where the creature's feet land on screen, for the soft contact shadow. */
    fun feetPoint(): PointF = PointF(feetScreen.x, feetScreen.y)

    fun mouthValid(): Boolean = mouthValid

    fun resume() {
        if (running) return
        running = true
        startNanos = System.nanoTime()
        lastFrameNanos = 0L
        firstFailureNanos = 0L
        Choreographer.getInstance().postFrameCallback(frameCallback)
    }

    fun pause() {
        running = false
        Choreographer.getInstance().removeFrameCallback(frameCallback)
        rawPower = 0f
        state = CreatureStageCore.State()
    }

    /**
     * The drawn frame at the requested size, or null when nothing has been drawn yet.
     * MainActivity composites it under the magic layer for photos and video frames.
     */
    fun snapshotBitmap(width: Int, height: Int): Bitmap? {
        if (creature == null || !isAvailable || width <= 0 || height <= 0) return null
        val bitmap = getBitmap(width, height) ?: return null
        if (bitmap.width == width && bitmap.height == height) return bitmap
        val scaled = Bitmap.createScaledBitmap(bitmap, width, height, true)
        if (scaled !== bitmap) bitmap.recycle()
        return scaled
    }

    fun release() {
        pause()
        creature?.let { assetLoader.destroyAsset(it) }
        creature = null
        swapChain?.let { engine.destroySwapChain(it) }
        swapChain = null
        engine.flushAndWait()
        engine.destroyRenderer(renderer)
        engine.destroyView(view)
        scene.removeEntities(stageLightEntities.toIntArray())
        stageLightEntities.forEach { entity ->
            engine.lightManager.destroy(entity)
            engine.entityManager.destroy(entity)
        }
        stageLightEntities.clear()
        engine.destroyScene(scene)
        engine.destroyCameraComponent(cameraEntity)
        engine.entityManager.destroy(cameraEntity)
        indirectLight?.let { engine.destroyIndirectLight(it) }
        materialProvider.destroy()
        assetLoader.destroy()
        resourceLoader.destroy()
        engine.destroy()
    }

    // ------------------------------------------------------------------ scene setup

    private fun configureView() {
        view.scene = scene
        view.camera = camera
        view.setShadowType(FilamentView.ShadowType.PCF)
        view.setAntiAliasing(FilamentView.AntiAliasing.FXAA)
        view.setPostProcessingEnabled(true)
        view.setBloomOptions(FilamentView.BloomOptions().apply {
            enabled = true
            strength = 0.10f
            threshold = true
            resolution = 256
            levels = 4
            quality = FilamentView.QualityLevel.LOW
        })
        // Transparent so the camera preview below shows through.
        renderer.setClearOptions(
            Renderer.ClearOptions().apply {
                clear = true
                clearColor = doubleArrayOf(0.0, 0.0, 0.0, 0.0)
            }
        )
    }

    private fun addLights() {
        // No.026-D: a brighter key and rim with the same environment (below) give the PBR scale and
        // membrane materials more contrast; a warm bounce from below fills the belly and jaw.
        val key = EntityManager.get().create()
        LightManager.Builder(LightManager.Type.DIRECTIONAL)
            .color(1.0f, 0.955f, 0.90f)
            .intensity(108_000f)
            .direction(-0.38f, -0.82f, -0.42f)
            .castShadows(false)
            .build(engine, key)
        scene.addEntities(intArrayOf(key))
        stageLightEntities.add(key)
        val rim = EntityManager.get().create()
        LightManager.Builder(LightManager.Type.DIRECTIONAL)
            .color(0.55f, 0.70f, 1.0f)
            .intensity(40_000f)
            .direction(0.55f, -0.25f, 0.75f)
            .castShadows(false)
            .build(engine, rim)
        scene.addEntities(intArrayOf(rim))
        stageLightEntities.add(rim)
        val bounce = EntityManager.get().create()
        LightManager.Builder(LightManager.Type.DIRECTIONAL)
            .color(0.92f, 0.74f, 0.58f)
            .intensity(14_000f)
            .direction(0.15f, 0.92f, 0.30f)
            .castShadows(false)
            .build(engine, bounce)
        scene.addEntities(intArrayOf(bounce))
        stageLightEntities.add(bounce)
        magicLightEntity = EntityManager.get().create()
        LightManager.Builder(LightManager.Type.POINT)
            .color(1f, .43f, .09f).intensity(0f).falloff(1.8f)
            .position(0f,0f,0f).castShadows(false).build(engine, magicLightEntity)
        scene.addEntities(intArrayOf(magicLightEntity))
        stageLightEntities.add(magicLightEntity)
    }

    private fun addAmbient() {
        val sky = floatArrayOf(0.34f, 0.42f, 0.55f)
        val sh = FloatArray(27)
        val l0 = 0.282095f
        for (channel in 0 until 3) {
            sh[channel] = l0 * sky[channel]
            sh[9 + channel] = l0 * sky[channel] * 0.45f
        }
        indirectLight = IndirectLight.Builder()
            .irradiance(3, sh)
            .intensity(24_000f)
            .build(engine)
        scene.indirectLight = indirectLight
    }

    private fun load(key: String) {
        creature?.let {
            scene.removeEntities(it.entities)
            assetLoader.destroyAsset(it)
        }
        creature = null; animator = null; animIndex = -1; mouthValid = false
        bones.clear(); boneAxes.clear(); preModify.clear(); lastSet.clear(); eyes = emptyList(); nameOfEntity.clear()
        customStatic=key=="texture-fixture"
        spec = CreatureLabRig.spec(if(customStatic)"trex" else key)
        loadFailed = false
        val started = System.nanoTime()
        val asset = try {
            if(customStatic) CustomStaticRenderer.load(customBytes ?: error("fixture missing"),assetLoader,resourceLoader,scene) else {
            val bytes = context.assets.open(spec.assetName).use { it.readBytes() }
            val buffer = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
            buffer.put(bytes); buffer.flip()
            Log.i(TAG, "STAGE_MODEL_LOAD ${spec.assetName} bytes=${bytes.size}")
            assetLoader.createAsset(buffer)
            }
        } catch (error: Exception) {
            Log.e(TAG, "STAGE_MODEL_ERROR ${spec.assetName}: ${error.javaClass.simpleName} ${error.message}")
            null
        }
        if (asset == null) {
            loadFailed = true
            Log.e(TAG, "STAGE_MODEL_MISSING ${spec.assetName}")
            return
        }
        if(!customStatic){resourceLoader.loadResources(asset);scene.addEntities(asset.entities)}
        creature = asset
        if(customStatic)Log.i(TAG,"CUSTOM_TEXTURE_LAB_LOADED entities=${asset.entities.size}")
        for (entity in asset.entities) {
            val name = asset.getName(entity) ?: continue
            bones[name] = entity
            nameOfEntity[entity] = name
        }
        jawEntity = if(customStatic)0 else asset.getFirstEntityByName(spec.jawBone)
        headEntity = if(customStatic)0 else asset.getFirstEntityByName(spec.headBone)
        eyes = if(customStatic)emptyList() else spec.eyeBones.mapNotNull { bones[it] }

        // normalise to about 1 unit tall with the feet on y = 0, then place it with the stage frame
        val box = asset.boundingBox
        val height = max(0.0001f, box.halfExtent[1] * 2f)
        val s = 1f / height
        val normalise = CreatureLabRig.identity()
        normalise[0] = s; normalise[5] = s; normalise[10] = s
        normalise[12] = -box.center[0] * s
        normalise[13] = (-box.center[1] + box.halfExtent[1]) * s
        normalise[14] = -box.center[2] * s
        normaliseMatrix = normalise
        stageBounds = CreatureStageCore.Bounds.centred(
            box.center[0], box.center[1], box.center[2],
            box.halfExtent[0], box.halfExtent[1], box.halfExtent[2]
        )
        framing = null
        framingWidth = 0
        framingHeight = 0
        modelMatrix = CreatureLabRig.multiply(
            CreatureLabRig.multiply(CreatureStageCore.rootMatrix(), normalise),
            CreatureLabRig.rotation(floatArrayOf(0f, 1f, 0f), customYaw)
        )

        val anim = asset.instance?.animator
        animator = anim
        if (anim != null && anim.animationCount > 0) {
            animIndex = (0 until anim.animationCount).firstOrNull {
                anim.getAnimationName(it)?.contains(spec.preferredAnimation, true) == true
            } ?: 0
            animDuration = anim.getAnimationDuration(animIndex).coerceAtLeast(0.1f)
        } else {
            animIndex = -1
            animDuration = 1f
        }
        // the animator resets the pose every frame; sample it once so the bone axes are exact
        if (anim != null && animIndex >= 0) anim.applyAnimation(animIndex, 0f)
        anim?.updateBoneMatrices()
        applyRoot()
        Log.i(
            TAG,
            "STAGE_MODEL ${spec.key} entities=${asset.entities.size} jaw=$jawEntity head=$headEntity" +
                " anim=$animIndex dur=$animDuration box=${box.center.joinToString(",")}" +
                " half=${box.halfExtent.joinToString(",")} ms=${(System.nanoTime() - started) / 1_000_000}"
        )
        invalidateFrame()
    }

    private fun applyRoot() {
        val root = creature?.root ?: return
        val instance = transforms.getInstance(root)
        if (instance != 0) transforms.setTransform(instance, modelMatrix)
    }

    private fun invalidateFrame() {
        // the Choreographer loop renders while the screen is visible; nothing to request here
    }

    // ------------------------------------------------------------------ frame loop

    private val frameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!running) return
            draw(frameTimeNanos)
            Choreographer.getInstance().postFrameCallback(this)
        }
    }

    private fun draw(frameTimeNanos: Long) {
        // hidden (3D off) or not laid out yet: keep the loop alive but do no GPU work
        if (visibility != VISIBLE || width <= 0 || height <= 0) { lastFrameNanos = 0L; return }
        val seconds = (frameTimeNanos - startNanos) / 1e9f
        val dt = if (lastFrameNanos == 0L) 1f / 60f else ((frameTimeNanos - lastFrameNanos) / 1e9f)
        lastFrameNanos = frameTimeNanos

        // A zero viewport means Filament draws an empty frame, so it is repaired here every frame.
        if (view.viewport.width <= 0 || view.viewport.height <= 0) applyViewport(width, height, "frame")
        val widthPx = view.viewport.width
        val heightPx = view.viewport.height
        if (widthPx <= 0 || heightPx <= 0) return

        if(customStatic){
            updateCamera(widthPx,heightPx,framingFor(widthPx.toFloat(),heightPx.toFloat()))
            stageBounds?.let{b->
                val local=floatArrayOf(b.minX+(b.maxX-b.minX)*customAnchor[0],b.minY+(b.maxY-b.minY)*customAnchor[1],b.minZ+(b.maxZ-b.minZ)*customAnchor[2])
                val world=CreatureLabRig.transformPoint(modelMatrix,local)
                val p=CreatureStageCore.project(world,viewProjection,widthPx.toFloat(),heightPx.toFloat())
                mouthValid=p.visible;mouthScreen.set(p.x,p.y)
                val lamp=engine.lightManager.getInstance(magicLightEntity)
                if(lamp!=0){
                    // No.026-B: use the same attack/release as the built-in creatures.
                    val targetIntensity=if(mouthValid)1800f*rawPower*rawPower else 0f
                    val blend=1f-kotlin.math.exp(-dt.coerceIn(0f,.05f)*10f)
                    magicIntensity+=(targetIntensity-magicIntensity)*blend
                    if(magicIntensity<.5f)magicIntensity=0f
                    val color=magicColors[effect];engine.lightManager.setColor(lamp,color[0],color[1],color[2]);engine.lightManager.setIntensity(lamp,magicIntensity);engine.lightManager.setPosition(lamp,world[0],world[1]+.06f,world[2]+.12f)
                }
            }
            renderFrame(frameTimeNanos,widthPx,heightPx);return
        }
        animator?.let { anim -> if (animIndex >= 0) anim.applyAnimation(animIndex, seconds % animDuration) }

        // mouth and aim need the *animated* pose, so sample it before the performance step
        animator?.updateBoneMatrices()
        restoreBones()
        val headBefore = headEntity
        val proxyMouth = CreatureLabRig.mouthWorld(spec, boneWorld(headBefore), boneWorld(jawEntity))
        val proxy = CreatureStageCore.project(proxyMouth, viewProjection, widthPx.toFloat(), heightPx.toFloat())
        state = CreatureStageCore.step(
            state,
            CreatureStageCore.Input(
                rawPower = rawPower,
                seconds = seconds,
                dt = dt,
                targeting = aiming,
                targetX = aimX,
                targetY = aimY,
                anchorX = proxy.x,
                anchorY = proxy.y,
                width = widthPx.toFloat(),
                height = heightPx.toFloat()
            ),
            spec
        )

        applyPerformance(seconds)
        animator?.updateBoneMatrices()

        // pose again after our bone edits so the mouth socket matches what is drawn
        val mouthWorld = CreatureLabRig.mouthWorld(spec, boneWorld(headEntity), boneWorld(jawEntity))
        updateCamera(widthPx, heightPx, framingFor(widthPx.toFloat(), heightPx.toFloat()))
        // Same six-color light palette as iOS; one GPU light, not one per particle.
        val lamp = engine.lightManager.getInstance(magicLightEntity)
        if (lamp != 0) {
            val targetIntensity = 1800f * state.power * state.power
            val blend = 1f - kotlin.math.exp(-dt.coerceIn(0f,.05f)*10f)
            magicIntensity += (targetIntensity-magicIntensity)*blend
            if (magicIntensity < .5f) magicIntensity = 0f
            val color = magicColors[effect]
            engine.lightManager.setColor(lamp,color[0],color[1],color[2])
            engine.lightManager.setIntensity(lamp,magicIntensity)
            engine.lightManager.setPosition(lamp,mouthWorld[0],mouthWorld[1]+.06f,mouthWorld[2]+.12f)
        }
        val projected = CreatureStageCore.project(mouthWorld, viewProjection, widthPx.toFloat(), heightPx.toFloat())
        mouthScreen.set(projected.x, projected.y)
        mouthValid = projected.visible
        val feet = CreatureStageCore.project(
            CreatureLabRig.transformPoint(modelMatrix, floatArrayOf(0f, 0f, 0f)),
            viewProjection, widthPx.toFloat(), heightPx.toFloat()
        )
        feetScreen.set(feet.x, feet.y)

        renderFrame(frameTimeNanos,widthPx,heightPx)
    }

    private fun renderFrame(frameTimeNanos:Long,widthPx:Int,heightPx:Int) {
        val chain = swapChain
        if (chain == null) {
            if (!noChainLogged) {
                noChainLogged = true
                Log.w(TAG, "STAGE_NO_CHAIN available=$isAvailable visible=$visibility viewport=${widthPx}x$heightPx")
            }
            return
        }
        if (renderer.beginFrame(chain, frameTimeNanos)) {
            renderer.render(view)
            renderer.endFrame()
            framesDrawn++
            firstFailureNanos = 0L
            stallLoggedNanos = 0L
            when {
                framesDrawn == 1L -> Log.i(
                    TAG,
                    "STAGE_FIRSTFRAME viewport=${widthPx}x$heightPx entities=${creature?.entities?.size ?: 0}"
                )
                framesDrawn % 120L == 0L -> Log.i(
                    TAG,
                    "STAGE_FRAME n=$framesDrawn viewport=${widthPx}x$heightPx entities=${creature?.entities?.size ?: 0}"
                )
            }
            maybeWriteProbe()
        } else {
            beginFrameFailures++
            if(firstFailureNanos==0L)firstFailureNanos=frameTimeNanos
            // No.023-G: a stalled beginFrame no longer takes the 3D away. No.023-D hid the view
            // after 2 s + 2 s and handed the screen to the software creature, and on this CI
            // emulator Filament stops accepting frames about a second after the first one, so
            // every later capture showed the substitute instead of the GLB. No.022-F, which had no
            // cut-off, showed the real textured T. rex under exactly the same failures. The view
            // therefore stays visible (the last presented frame is kept), post-processing is
            // dropped once as the cheap recovery, and the stall is logged once: nothing is
            // hidden and no native handle is thrown away.
            if(frameTimeNanos-firstFailureNanos>=2_000_000_000L){
                if(!recoveryAttempted){
                    recoveryAttempted=true
                    // Reduce pressure once; do not repeatedly recreate native handles.
                    view.setPostProcessingEnabled(false)
                    Log.w(TAG,"STAGE_RECOVERY disable-post-processing n=$beginFrameFailures drawn=$framesDrawn")
                }else if(stallLoggedNanos==0L){
                    stallLoggedNanos=frameTimeNanos
                    Log.w(TAG,"STAGE_STALL_PERSIST n=$beginFrameFailures drawn=$framesDrawn" +
                        " viewport=${widthPx}x$heightPx (3D stays visible, last frame kept)")
                    // No.023-K: keeping the last frame only helps when a real frame was drawn.
                    // When the stall starts before the creature ever appeared, that frame is
                    // empty, so hand the screen to the software creature once instead of
                    // leaving an empty area where the model should be.
                    if(!stallFallbackDelivered && framesDrawn<=2L && visibility==View.VISIBLE && isAvailable && drawnCoveragePercent()<3){
                        stallFallbackDelivered=true
                        // Hide this (empty) view first: it is opaque and would sit over the
                        // software creature that onRenderStall asks for.
                        visibility=View.GONE
                        Log.w(TAG,"STAGE_STALL_FALLBACK drawn=$framesDrawn empty=true hidden=true")
                        onRenderStall?.invoke()
                    }
                }
                // Once the compositor stops taking frames, this view's own buffer is the only
                // picture of what Filament drew, so a pending probe is written from it now.
                maybeWriteProbe(true)
            }
            if (beginFrameFailures == 1 || beginFrameFailures % 120 == 0) {
                Log.w(TAG, "STAGE_BEGINFRAME_FAIL n=$beginFrameFailures viewport=${widthPx}x$heightPx")
            }
        }
    }

    // ------------------------------------------------------------------ CI probe

    /**
     * Debug/CI only: after [atFrame] more drawn frames, write what the TextureView buffer holds to
     * [file] and log how much of it is not transparent. It answers, without the compositor, whether
     * Filament drew the creature at all.
     */
    fun probeTo(file: File, atFrame: Long = 30L) {
        probeFile = file
        probeAtFrame = framesDrawn + atFrame
    }

    /**
     * No.023-K: how much of the drawn buffer is not transparent, sampled sparsely. Used only on
     * the stall path, so the cost is paid once. A failure to read returns 100 (assume a picture)
     * so a read problem can never force the substitute creature.
     */
    private fun drawnCoveragePercent():Int = runCatching {
        if(view.viewport.width<=0 || view.viewport.height<=0) return@runCatching 100
        val w=(view.viewport.width/4).coerceAtLeast(1)
        val h=(view.viewport.height/4).coerceAtLeast(1)
        val bitmap=getBitmap(w,h) ?: return@runCatching 100
        var opaque=0;var counted=0
        var y=0
        while(y<bitmap.height){
            var x=0
            while(x<bitmap.width){
                if(((bitmap.getPixel(x,y) ushr 24) and 0xFF)>8) opaque++
                counted++
                x+=(bitmap.width/48).coerceAtLeast(1)
            }
            y+=(bitmap.height/48).coerceAtLeast(1)
        }
        bitmap.recycle()
        opaque*100/counted.coerceAtLeast(1)
    }.getOrDefault(100)

    private fun maybeWriteProbe(force: Boolean = false) {
        val file = probeFile ?: return
        // A forced call comes from the stall path: frames have stopped arriving, so the waiting
        // frame count can never be reached and the buffer that is on screen would be lost.
        if (framesDrawn <= 0L) return
        if (!force && framesDrawn < probeAtFrame) return
        probeFile = null
        val w = (view.viewport.width / 2).coerceAtLeast(1)
        val h = (view.viewport.height / 2).coerceAtLeast(1)
        val bitmap = try {
            getBitmap(w, h)
        } catch (error: Exception) {
            Log.e(TAG, "STAGE_PROBE_NULL ${file.name} ${error.javaClass.simpleName} ${error.message}")
            null
        }
        if (bitmap == null) {
            Log.w(TAG, "STAGE_PROBE_NULL ${file.name} frames=$framesDrawn")
            return
        }
        var opaque = 0
        var counted = 0
        val colours = HashSet<Int>()
        val stepX = (bitmap.width / 60).coerceAtLeast(1)
        val stepY = (bitmap.height / 60).coerceAtLeast(1)
        var y = 0
        while (y < bitmap.height) {
            var x = 0
            while (x < bitmap.width) {
                val colour = bitmap.getPixel(x, y)
                counted++
                if ((colour ushr 24) and 0xFF > 8) opaque++
                colours.add(colour)
                x += stepX
            }
            y += stepY
        }
        try {
            file.parentFile?.mkdirs()
            FileOutputStream(file).use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            Log.i(
                TAG,
                "STAGE_PROBE ${file.absolutePath} ${bitmap.width}x${bitmap.height}" +
                    " opaque=${opaque * 100 / counted.coerceAtLeast(1)}% colours=${colours.size}" +
                    " frames=$framesDrawn viewport=${view.viewport.width}x${view.viewport.height}"
            )
        } catch (error: Exception) {
            Log.e(TAG, "STAGE_PROBE_FAIL ${error.message}")
        }
        bitmap.recycle()
    }

    private fun updateCamera(widthPx: Int, heightPx: Int, framing: CreatureStageCore.Framing) {
        val cam = framing.camera
        val aspect = widthPx.toFloat() / heightPx.toFloat()
        camera.setProjection(
            cam.fovDegrees.toDouble(), aspect.toDouble(),
            cam.near.toDouble(), cam.far.toDouble(), Camera.Fov.VERTICAL
        )
        val yr = Math.toRadians(cam.yawDegrees.toDouble())
        val pr = Math.toRadians(cam.pitchDegrees.toDouble())
        val x = cam.distance * kotlin.math.cos(pr) * kotlin.math.sin(yr)
        val y = cam.targetY + cam.distance * kotlin.math.sin(pr)
        val z = cam.distance * kotlin.math.cos(pr) * kotlin.math.cos(yr)
        camera.lookAt(x, y, z, 0.0, cam.targetY.toDouble(), 0.0, 0.0, 1.0, 0.0)
        val projection = DoubleArray(16)
        camera.getProjectionMatrix(projection)
        for (i in 0 until 16) scratchProjection[i] = projection[i].toFloat()
        camera.getViewMatrix(scratchView)
        viewProjection = CreatureLabRig.multiply(scratchProjection, scratchView)
    }

    private val scratchView = FloatArray(16)
    private val scratchProjection = FloatArray(16)

    /**
     * Resolves, once per viewport, the placement and camera that keep the whole creature (wings
     * and tail included) inside the frame. A layout change re-solves it; every frame reuses the
     * cached result, so the draw loop does no extra arithmetic.
     */
    private fun framingFor(width: Float, height: Float): CreatureStageCore.Framing {
        val cached = framing
        if (cached != null && framingWidth == width.toInt() && framingHeight == height.toInt()) return cached
        val bounds = stageBounds
            ?: return cached ?: CreatureStageCore.framing(
                CreatureStageCore.Bounds(-0.5f, 0f, -0.5f, 0.5f, 1f, 0.5f), width = width, height = height,
                guide = CreatureStageCore.FramingGuide.WHOLE
            )
        // No.028-B: the dragon is framed on its body and head (wing tips may leave the sides);
        // the T. rex and imported characters keep the whole-silhouette fit they shipped with.
        val guide = if (kind == DRAGON) CreatureStageCore.FramingGuide.DRAGON
                    else CreatureStageCore.FramingGuide.WHOLE
        val resolved = CreatureStageCore.framing(bounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, width, height, guide)
        framing = resolved
        framingWidth = width.toInt()
        framingHeight = height.toInt()
        normaliseMatrix?.let {
            modelMatrix = CreatureLabRig.multiply(CreatureStageCore.rootMatrix(resolved.frame), it)
            applyRoot()
        }
        return resolved
    }

    // ------------------------------------------------------------------ bone performance

    /**
     * The animator rewrites animated bones every frame, so our extra rotations are applied on top
     * of the sampled pose. Bones the clip does not touch would otherwise accumulate, so we undo
     * our own previous delta first when it is still the value we wrote.
     */
    private fun restoreBones() {
        for ((name, instanceOrEntity) in bones.entries) {
            val previous = lastSet[name] ?: continue
            val instance = transforms.getInstance(instanceOrEntity)
            if (instance == 0) continue
            val current = transforms.getTransform(instance, FloatArray(16))
            if (current.contentEquals(previous)) {
                preModify[name]?.let { transforms.setTransform(instance, it) }
            }
            lastSet.remove(name)
        }
    }

    private fun writeBone(name: String, entity: Int, rotation: FloatArray) {
        val instance = transforms.getInstance(entity)
        if (instance == 0) return
        val local = transforms.getTransform(instance, FloatArray(16))
        if (!preModify.containsKey(name)) preModify[name] = local.copyOf()
        val out = CreatureLabRig.multiply(local, rotation)
        transforms.setTransform(instance, out)
        lastSet[name] = out
    }

    /** Bone-local axes that correspond to the model's up and right, so head turns are clean. */
    private fun axesFor(name: String, entity: Int): Array<FloatArray>? {
        boneAxes[name]?.let { return it }
        val world = boneWorld(entity)
        val up = CreatureLabRig.inverseDirection(world, floatArrayOf(0f, 1f, 0f))
        val right = CreatureLabRig.inverseDirection(world, floatArrayOf(1f, 0f, 0f))
        if (up == null || right == null) return null
        val pair = arrayOf(up, right)
        boneAxes[name] = pair
        return pair
    }

    private fun applyPerformance(seconds: Float) {
        val pose = state
        // jaw: independent of the authored clip, driven by the real breath
        if (jawEntity != 0) {
            writeBone(spec.jawBone, jawEntity, CreatureLabRig.rotation(spec.jawAxis, spec.jawOpenSign * pose.jawDegrees))
        }
        // head: yaw toward the target, a small dip on the blink
        if (headEntity != 0) {
            axesFor(spec.headBone, headEntity)?.let { (up, right) ->
                val yaw = CreatureLabRig.rotation(up, pose.headYaw)
                val pitch = CreatureLabRig.rotation(right, pose.headPitch + pose.blinkDip)
                writeBone(spec.headBone, headEntity, CreatureLabRig.multiply(yaw, pitch))
            }
        }
        // the last neck bone carries a share of the turn so the neck bends rather than snapping
        spec.neckBones.lastOrNull()?.let { name ->
            val entity = bones[name] ?: return@let
            axesFor(name, entity)?.let { (up, right) ->
                val yaw = CreatureLabRig.rotation(up, pose.neckYaw)
                val pitch = CreatureLabRig.rotation(right, pose.neckPitch + pose.blinkDip * 0.5f)
                writeBone(name, entity, CreatureLabRig.multiply(yaw, pitch))
            }
        }
        // secondary life on the remaining neck bones, wings and tail
        for (name in spec.neckBones.dropLast(1)) {
            val entity = bones[name] ?: continue
            val degrees = CreatureLabRig.secondaryDegrees(spec, name, seconds, pose.power)
            axesFor(name, entity)?.let { (up, _) -> writeBone(name, entity, CreatureLabRig.rotation(up, degrees)) }
        }
        for (name in spec.wingBones) {
            val entity = bones[name] ?: continue
            axesFor(name, entity)?.let { (_, right) ->
                writeBone(name, entity, CreatureLabRig.rotation(right, pose.wingKick))
            }
        }
        val tailCount = spec.tailBones.size
        for ((index, name) in spec.tailBones.withIndex()) {
            val entity = bones[name] ?: continue
            val falloff = 1f - index / (tailCount + 1f)
            axesFor(name, entity)?.let { (up, _) ->
                writeBone(name, entity, CreatureLabRig.rotation(up, pose.tailKick * falloff))
            }
        }
        // eyes: the models have no eyelids, so the eye meshes squash; the head dip above sells it
        for (entity in eyes) {
            val name = nameOfEntity[entity] ?: continue
            val local = transforms.getInstance(entity).let { if (it == 0) null else transforms.getTransform(it, FloatArray(16)) } ?: continue
            if (!preModify.containsKey(name)) preModify[name] = local.copyOf()
            val scale = 1f - 0.80f * pose.eyesClosed
            val m = local.copyOf()
            m[5] *= scale
            transforms.setTransform(transforms.getInstance(entity), m)
            lastSet[name] = m
        }
    }

    private fun boneWorld(entity: Int): FloatArray {
        if (entity == 0) return CreatureLabRig.identity()
        var instance = transforms.getInstance(entity)
        if (instance == 0) return CreatureLabRig.identity()
        var matrix = transforms.getTransform(instance, FloatArray(16))
        var parent = transforms.getParent(instance)
        var guard = 0
        while (parent != 0 && guard++ < 64) {
            matrix = CreatureLabRig.multiply(transforms.getTransform(parent, FloatArray(16)), matrix)
            parent = transforms.getParent(parent)
        }
        return matrix
    }

    /** Draws the last frame into a canvas (used when the caller already has the target bitmap). */
    fun snapshotInto(canvas: Canvas, width: Int, height: Int): Boolean {
        val bitmap = snapshotBitmap(width, height) ?: return false
        canvas.drawBitmap(bitmap, Rect(0, 0, bitmap.width, bitmap.height), Rect(0, 0, width, height), null)
        bitmap.recycle()
        return true
    }
}

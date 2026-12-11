package jp.signlink.blowmagic

import androidx.activity.ComponentActivity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Choreographer
import android.view.Gravity
import android.view.MotionEvent
import android.view.TextureView
import android.view.View
import android.view.SurfaceView
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import androidx.camera.core.CameraSelector
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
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
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

/**
 * No.022 creature render lab (debug only).
 *
 * Loads a rigged GLB through Filament's gltfio (PBR materials, textures, GPU skinning,
 * authored idle clip), adds the measured jaw control, mouth socket, breath-driven magic,
 * studio lighting with shadows and an optional camera backdrop.
 *
 * The lab never touches the shipping screens: it is compiled into the debug APK only.
 */
class CreatureLabActivity : ComponentActivity() {

    companion object {
        private const val TAG = "CreatureLab"
        private const val SPARK_COUNT = 24
        init { Gltfio.init() }
    }

    // ------------------------------------------------------------------ filament core
    private lateinit var engine: Engine
    private lateinit var renderer: Renderer
    private lateinit var scene: Scene
    private lateinit var view: FilamentView
    private lateinit var camera: Camera
    private var cameraEntity = 0
    private var swapChain: SwapChain? = null
    private lateinit var uiHelper: UiHelper
    private lateinit var materialProvider: MaterialProvider
    private lateinit var assetLoader: AssetLoader
    private lateinit var resourceLoader: ResourceLoader
    private var indirectLight: IndirectLight? = null

    private val transforms get() = engine.transformManager
    private val lights get() = engine.lightManager

    // ------------------------------------------------------------------ content
    private var spec = CreatureLabRig.TREX
    private var creature: FilamentAsset? = null
    private var animator: Animator? = null
    private var labSet: FilamentAsset? = null
    private val bones = HashMap<String, Int>()
    private val preModify = HashMap<String, FloatArray>()
    private val lastSet = HashMap<String, FloatArray>()
    private val sparks = ArrayList<Int>()
    private var jawEntity = 0
    private var headEntity = 0
    private var animIndex = 0
    private var animDuration = 1f

    // normalisation so every creature stands ~1 unit tall on y = 0
    private var modelScale = 1f
    private var modelShift = FloatArray(3)

    // ------------------------------------------------------------------ interaction
    private var running = false
    private var startNanos = 0L
    private var breathStart = -1.0
    private var breathPower = 0f
    private var jawOverride = -1f
    private var liveSparks: List<CreatureLabRig.Spark> = emptyList()
    private var sparkSeed = 0

    private var yaw = 26f
    private var pitch = 9f
    private var distance = 2.35f
    private var targetY = 0.52f

    private var frames = 0
    private var fpsWindowStart = 0L
    private var fps = 0f
    private var lastStatus = 0L
    private var mouthNow = FloatArray(3)
    private var aimNow = FloatArray(3)

    private lateinit var status: TextView
    private lateinit var jawSlider: SeekBar
    private var filmView: View? = null
    private var previewView: PreviewView? = null
    private var cameraMode = false
    private var cameraProvider: ProcessCameraProvider? = null

    private val main = Handler(Looper.getMainLooper())
    private var shotDir: File? = null

    // ------------------------------------------------------------------ lifecycle

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        cameraMode = intent.getBooleanExtra("camera", false)
        spec = CreatureLabRig.spec(intent.getStringExtra("model"))
        jawOverride = intent.getFloatExtra("jaw", -1f)
        shotDir = intent.getStringExtra("shots")?.let { raw ->
            // A relative name lands in the app's own files/ directory, which `adb exec-out run-as`
            // can read on a debug build (scoped storage keeps /sdcard out of reach on API 34).
            (if (raw.startsWith("/")) File(raw) else File(filesDir, raw)).also { d -> d.mkdirs() }
        }

        engine = Engine.create()
        renderer = engine.createRenderer()
        scene = engine.createScene()
        view = engine.createView()
        cameraEntity = engine.entityManager.create()
        camera = engine.createCamera(cameraEntity)

        materialProvider = UbershaderProvider(engine)
        assetLoader = AssetLoader(engine, materialProvider, EntityManager.get())
        resourceLoader = ResourceLoader(engine)

        configureView()
        addLights()
        addAmbient()
        loadLabSet()

        uiHelper = UiHelper(UiHelper.ContextErrorPolicy.DONT_CHECK)
        uiHelper.renderCallback = object : UiHelper.RendererCallback {
            override fun onNativeWindowChanged(surface: android.view.Surface) {
                swapChain?.let { engine.destroySwapChain(it) }
                swapChain = engine.createSwapChain(surface, uiHelper.swapChainFlags)
            }

            override fun onDetachedFromSurface() {
                swapChain?.let { engine.destroySwapChain(it); swapChain = null }
            }

            override fun onResized(width: Int, height: Int) {
                // UiHelper reports its unset desired size as 0x0 on the first attach; a zero
                // Filament viewport draws nothing at all (same bug as the shipping stage view).
                val w = if (width > 0) width else filmView?.width ?: 0
                val h = if (height > 0) height else filmView?.height ?: 0
                if (w > 0 && h > 0) {
                    view.viewport = com.google.android.filament.Viewport(0, 0, w, h)
                    Log.i(TAG, "CREATURELAB_VIEWPORT ${w}x$h")
                }
            }
        }

        setContentView(buildUi())
        if (cameraMode) uiHelper.setOpaque(false)
        attachFilamentView()

        loadCreature(spec.key)
        startNanos = System.nanoTime()
        fpsWindowStart = startNanos
        if (shotDir != null) scheduleCiShots()
    }

    override fun onResume() {
        super.onResume()
        running = true
        Choreographer.getInstance().postFrameCallback(frameCallback)
        if (cameraMode) startCamera()
    }

    override fun onPause() {
        running = false
        Choreographer.getInstance().removeFrameCallback(frameCallback)
        cameraProvider?.unbindAll()
        super.onPause()
    }

    override fun onDestroy() {
        swapChain?.let { engine.destroySwapChain(it) }
        creature?.let { assetLoader.destroyAsset(it) }
        labSet?.let { assetLoader.destroyAsset(it) }
        engine.flushAndWait()
        engine.destroyRenderer(renderer)
        engine.destroyView(view)
        engine.destroyScene(scene)
        engine.destroyCameraComponent(cameraEntity)
        engine.entityManager.destroy(cameraEntity)
        indirectLight?.let { engine.destroyIndirectLight(it) }
        materialProvider.destroy()
        assetLoader.destroy()
        resourceLoader.destroy()
        engine.destroy()
        super.onDestroy()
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
            strength = 0.12f
            threshold = true
            resolution = 256
            levels = 5
            quality = FilamentView.QualityLevel.MEDIUM
        })
        view.setSoftShadowOptions(FilamentView.SoftShadowOptions().apply {
            penumbraScale = 1.2f
            penumbraRatioScale = 1.1f
        })
        renderer.setClearOptions(
            Renderer.ClearOptions().apply {
                clear = true
                clearColor = doubleArrayOf(0.031, 0.043, 0.062, if (cameraMode) 0.0 else 1.0)
            }
        )
    }

    private fun addLights() {
        val shadow = LightManager.ShadowOptions().apply {
            mapSize = 2048
            shadowCascades = 1
            constantBias = 0.002f
            normalBias = 0.6f
            shadowFar = 12f
            stable = true
        }
        val key = EntityManager.get().create()
        LightManager.Builder(LightManager.Type.DIRECTIONAL)
            .color(1.0f, 0.955f, 0.90f)
            .intensity(105_000f)
            .direction(-0.38f, -0.82f, -0.42f)
            .castShadows(true)
            .shadowOptions(shadow)
            .build(engine, key)
        lights.setShadowCaster(lights.getInstance(key), true)

        val rim = EntityManager.get().create()
        LightManager.Builder(LightManager.Type.DIRECTIONAL)
            .color(0.55f, 0.70f, 1.0f)
            .intensity(38_000f)
            .direction(0.55f, -0.25f, 0.75f)
            .castShadows(false)
            .build(engine, rim)
    }

    /** Cheap constant environment: one SH band of a cool sky plus a warm floor bounce. */
    private fun addAmbient() {
        val sky = floatArrayOf(0.34f, 0.42f, 0.55f)
        val sh = FloatArray(27)
        val l0 = 0.282095f
        for (c in 0 until 3) {
            sh[c] = l0 * sky[c]
            sh[9 + c] = l0 * sky[c] * 0.45f // floor-ish second band to avoid a flat look
        }
        indirectLight = IndirectLight.Builder()
            .irradiance(3, sh)
            .intensity(22_000f)
            .build(engine)
        scene.indirectLight = indirectLight
    }

    private fun loadLabSet() {
        val bytes = assets.open("models/lab-set.glb").use { it.readBytes() }
        val buffer = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buffer.put(bytes).flip()
        val asset = assetLoader.createAsset(buffer) ?: run {
            Log.e(TAG, "lab-set.glb failed to load"); return
        }
        resourceLoader.loadResources(asset)
        scene.addEntities(asset.entities)
        labSet = asset
        for (i in 0 until SPARK_COUNT) {
            val e = asset.getFirstEntityByName("Spark%02d".format(i))
            if (e != 0) sparks.add(e)
        }
    }

    private fun loadCreature(key: String) {
        creature?.let {
            scene.removeEntities(it.entities)
            assetLoader.destroyAsset(it)
        }
        bones.clear()
        preModify.clear(); lastSet.clear()
        spec = CreatureLabRig.spec(key)
        val bytes = assets.open(spec.assetName).use { it.readBytes() }
        val buffer = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buffer.put(bytes).flip()
        val asset = assetLoader.createAsset(buffer) ?: run {
            Log.e(TAG, "failed to parse ${spec.assetName}")
            status.text = "GLB解析失敗: ${spec.assetName}"
            return
        }
        resourceLoader.loadResources(asset)
        scene.addEntities(asset.entities)
        creature = asset

        for (entity in asset.entities) {
            val name = asset.getName(entity) ?: continue
            bones[name] = entity
        }
        jawEntity = asset.getFirstEntityByName(spec.jawBone)
        headEntity = asset.getFirstEntityByName(spec.headBone)

        // Normalise: stand on y = 0, centred, about 1 unit tall.
        val box = asset.boundingBox
        val height = max(0.0001f, box.halfExtent[1] * 2f)
        modelScale = 1.0f / height
        modelShift = floatArrayOf(
            -box.center[0] * modelScale,
            (-box.center[1] + box.halfExtent[1]) * modelScale,
            -box.center[2] * modelScale
        )
        applyRootTransform()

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
        status.text = "${spec.displayName}: 顎=${spec.jawBone}($jawEntity) 頭=${spec.headBone}($headEntity) idle=$animIndex/${animDuration}s"
        Log.i(TAG, "CREATURELAB_MODEL ${spec.key} jaw=$jawEntity head=$headEntity anim=$animIndex dur=$animDuration scale=$modelScale")
    }

    private fun applyRootTransform() {
        val root = creature?.root ?: return
        val instance = transforms.getInstance(root)
        if (instance == 0) return
        val m = CreatureLabRig.identity()
        m[0] = modelScale; m[5] = modelScale; m[10] = modelScale
        m[12] = modelShift[0]; m[13] = modelShift[1]; m[14] = modelShift[2]
        transforms.setTransform(instance, m)
    }

    // ------------------------------------------------------------------ UI

    private fun buildUi(): View {
        val root = FrameLayout(this)
        if (cameraMode) {
            val preview = PreviewView(this).apply {
                implementationMode = PreviewView.ImplementationMode.COMPATIBLE
                scaleType = PreviewView.ScaleType.FILL_CENTER
                setBackgroundColor(Color.BLACK)
            }
            previewView = preview
            root.addView(preview, FrameLayout.LayoutParams(-1, -1))
        }
        val texture = TextureView(this).apply { isOpaque = !cameraMode }
        filmView = texture
        root.addView(texture, FrameLayout.LayoutParams(-1, -1))

        status = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 11f
            setPadding(18, 12, 18, 6)
            text = "読み込み中"
        }
        jawSlider = SeekBar(this).apply {
            max = 100
            progress = if (jawOverride >= 0f) (jawOverride * 100).toInt() else 0
            if (jawOverride >= 0f) breathPower = jawOverride
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, value: Int, fromUser: Boolean) {
                    breathPower = value / 100f
                    breathStart = -1.0
                }
                override fun onStartTrackingTouch(bar: SeekBar) {}
                override fun onStopTrackingTouch(bar: SeekBar) {}
            })
        }
        val burst = Button(this).apply {
            text = "息を吹く"
            setOnClickListener { startBreath() }
        }
        val modelButton = Button(this).apply {
            text = "モデル切替"
            setOnClickListener {
                val next = if (spec.key == "trex") "fire-dragon" else "trex"
                loadCreature(next)
                yaw = 26f; pitch = 9f; distance = 2.35f
            }
        }
        val cameraButton = Button(this).apply {
            text = if (cameraMode) "スタジオ" else "カメラ合成"
            setOnClickListener {
                val intent = Intent(this@CreatureLabActivity, CreatureLabActivity::class.java)
                    .putExtra("camera", !cameraMode)
                    .putExtra("model", spec.key)
                startActivity(intent)
                finish()
            }
        }
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(burst, LinearLayout.LayoutParams(0, -2, 1f))
            addView(modelButton, LinearLayout.LayoutParams(0, -2, 1f))
            addView(cameraButton, LinearLayout.LayoutParams(0, -2, 1f))
        }
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xCC0D1520.toInt())
            addView(status)
            addView(jawSlider)
            addView(row)
        }
        root.addView(panel, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        return root
    }

    private fun attachFilamentView() {
        when (val v = filmView) {
            is TextureView -> {
                v.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
                    override fun onSurfaceTextureAvailable(st: android.graphics.SurfaceTexture, w: Int, h: Int) {
                        if (w > 0 && h > 0) uiHelper.setDesiredSize(w, h)
                        uiHelper.attachTo(v)
                    }
                    override fun onSurfaceTextureSizeChanged(st: android.graphics.SurfaceTexture, w: Int, h: Int) {}
                    override fun onSurfaceTextureDestroyed(st: android.graphics.SurfaceTexture): Boolean {
                        uiHelper.detach(); return true
                    }
                    override fun onSurfaceTextureUpdated(st: android.graphics.SurfaceTexture) {}
                }
                if (v.isAvailable) uiHelper.attachTo(v)
            }
            is SurfaceView -> uiHelper.attachTo(v)
        }
        filmView?.setOnTouchListener { _, event -> handleTouch(event) }
    }

    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                val provider = future.get()
                cameraProvider = provider
                val preview = Preview.Builder().build()
                previewView?.let { preview.surfaceProvider = it.surfaceProvider }
                provider.unbindAll()
                provider.bindToLifecycle(this, CameraSelector.DEFAULT_BACK_CAMERA, preview)
            } catch (error: Exception) {
                Log.w(TAG, "camera backdrop unavailable: ${error.message}")
                status.text = "カメラ合成: 利用不可（${error.message}）"
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private var lastTouchX = 0f
    private var lastTouchY = 0f

    private fun handleTouch(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                lastTouchX = event.x; lastTouchY = event.y; return true
            }
            MotionEvent.ACTION_MOVE -> {
                yaw -= (event.x - lastTouchX) * 0.22f
                pitch = (pitch + (event.y - lastTouchY) * 0.18f).coerceIn(-12f, 55f)
                lastTouchX = event.x; lastTouchY = event.y
                return true
            }
        }
        return true
    }

    // ------------------------------------------------------------------ breathing

    private fun startBreath() {
        breathStart = (System.nanoTime() - startNanos) / 1e9
        sparkSeed++
        liveSparks = emptyList()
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
        val seconds = (frameTimeNanos - startNanos) / 1e9f

        // ---- animation
        val anim = animator
        if (anim != null && animIndex >= 0) {
            anim.applyAnimation(animIndex, (seconds % animDuration))
        }

        // ---- breath and jaw
        var power = breathPower
        if (breathStart >= 0.0) {
            val t = (seconds - breathStart).toFloat()
            val env = CreatureLabRig.breathEnvelope(t)
            power = max(power, env)
            if (t > 2.6f) breathStart = -1.0
        }
        if (jawOverride >= 0f) power = max(power, jawOverride)
        val jawDegrees = CreatureLabRig.jawDegrees(spec, power, seconds)
        applyJaw(jawDegrees)
        applySecondary(seconds, power)
        anim?.updateBoneMatrices()

        // ---- mouth socket + magic
        val headWorld = boneWorld(headEntity)
        val jawWorld = boneWorld(jawEntity)
        mouthNow = CreatureLabRig.mouthWorld(spec, headWorld, jawWorld)
        aimNow = CreatureLabRig.aimWorld(spec, headWorld)
        updateSparks(seconds, power)

        // ---- camera
        updateCamera()

        // ---- render
        val chain = swapChain
        if (chain != null) {
            if (renderer.beginFrame(chain, frameTimeNanos)) {
                renderer.render(view)
                renderer.endFrame()
            }
        }

        frames++
        if (frameTimeNanos - fpsWindowStart > 1_000_000_000L) {
            fps = frames * 1e9f / (frameTimeNanos - fpsWindowStart)
            frames = 0
            fpsWindowStart = frameTimeNanos
        }
        if (frameTimeNanos - lastStatus > 300_000_000L) {
            lastStatus = frameTimeNanos
            status.text = "%s  mouth=%.3f,%.3f,%.3f  jaw=%.1f°  breath=%.2f  %.0ffps".format(
                spec.displayName, mouthNow[0], mouthNow[1], mouthNow[2], jawDegrees, power, fps
            )
        }
    }

    /**
     * Bone transforms driven by the authored clip are reset by the animator every frame,
     * so the extra rotation is applied on top of the sampled pose. Bones the clip does not
     * touch would otherwise accumulate rotation, so we remember what we wrote and undo our
     * own delta first when the value is still ours.
     */
    private fun modifyBone(name: String, entity: Int, rotation: FloatArray) {
        if (entity == 0) return
        val instance = transforms.getInstance(entity)
        if (instance == 0) return
        var local = transforms.getTransform(instance, FloatArray(16))
        val previous = lastSet[name]
        if (previous != null && previous.contentEquals(local)) {
            local = preModify[name]?.copyOf() ?: local
        } else {
            preModify[name] = local.copyOf()
        }
        val out = CreatureLabRig.multiply(local, rotation)
        transforms.setTransform(instance, out)
        lastSet[name] = out
    }

    private fun applyJaw(degrees: Float) {
        modifyBone(spec.jawBone, jawEntity, CreatureLabRig.rotation(spec.jawAxis, spec.jawOpenSign * degrees))
    }

    private fun applySecondary(seconds: Float, power: Float) {
        for (name in spec.neckBones + spec.tailBones + spec.wingBones) {
            if (name == spec.jawBone) continue
            val entity = bones[name] ?: continue
            val deg = CreatureLabRig.secondaryDegrees(spec, name, seconds, power)
            if (deg == 0f) continue
            val axis = if (name in spec.tailBones) floatArrayOf(0f, 1f, 0f) else floatArrayOf(1f, 0f, 0f)
            modifyBone(name, entity, CreatureLabRig.rotation(axis, deg))
        }
    }

    /** World matrix of a bone, composed from its local transform and its parents. */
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

    private fun updateSparks(seconds: Float, power: Float) {
        if (liveSparks.isEmpty() && breathStart >= 0.0) {
            liveSparks = CreatureLabRig.burst(mouthNow, aimNow, max(0.35f, power), sparkSeed)
        }
        if (liveSparks.isNotEmpty()) {
            liveSparks = CreatureLabRig.step(liveSparks, 1f / 60f)
        }
        for ((index, entity) in sparks.withIndex()) {
            val instance = transforms.getInstance(entity)
            if (instance == 0) continue
            val spark = liveSparks.getOrNull(index)
            val m = CreatureLabRig.identity()
            if (spark != null) {
                val s = spark.size * (0.6f + spark.fade)
                m[0] = s; m[5] = s; m[10] = s
                m[12] = spark.x; m[13] = spark.y; m[14] = spark.z
            } else {
                m[0] = 0.0001f; m[5] = 0.0001f; m[10] = 0.0001f
                m[13] = -50f
            }
            transforms.setTransform(instance, m)
        }
    }

    private fun updateCamera() {
        val width = view.viewport.width.takeIf { it > 0 } ?: filmView?.width ?: 1080
        val height = view.viewport.height.takeIf { it > 0 } ?: filmView?.height ?: 1920
        val aspect = width.toDouble() / height.toDouble()
        camera.setProjection(42.0, aspect, 0.05, 40.0, Camera.Fov.VERTICAL)
        val yr = Math.toRadians(yaw.toDouble())
        val pr = Math.toRadians(pitch.toDouble())
        val x = distance * cos(pr) * sin(yr)
        val y = targetY + distance * sin(pr)
        val z = distance * cos(pr) * cos(yr)
        camera.lookAt(x, y, z, 0.0, targetY.toDouble(), 0.0, 0.0, 1.0, 0.0)
    }

    // ------------------------------------------------------------------ CI capture

    private fun scheduleCiShots() {
        val dir = shotDir ?: return
        fun shot(name: String) {
            main.postDelayed({
                captureTo(File(dir, name))
            }, 250)
        }
        main.postDelayed({
            breathPower = 0f
            shot("01-idle.png")
        }, 5000)
        main.postDelayed({
            breathPower = 1f
            breathStart = -1.0
            shot("02-jaw-open.png")
        }, 8000)
        main.postDelayed({ startBreath(); breathPower = 1f }, 9000)
        main.postDelayed({ shot("03-magic.png") }, 11000)
        main.postDelayed({ Log.i(TAG, "CREATURELAB_SHOTS_DONE $dir"); finish() }, 14000)
    }

    private fun captureTo(file: File) {
        val view = window.decorView
        val bitmap = Bitmap.createBitmap(
            view.width.coerceAtLeast(1), view.height.coerceAtLeast(1), Bitmap.Config.ARGB_8888
        )
        android.view.PixelCopy.request(window, bitmap, { result ->
            if (result == android.view.PixelCopy.SUCCESS) {
                try {
                    FileOutputStream(file).use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
                    Log.i(TAG, "CREATURELAB_SHOT ${file.absolutePath} ${file.length()}B")
                } catch (error: Exception) {
                    Log.e(TAG, "CREATURELAB_SHOT_FAIL ${error.message}")
                }
            } else {
                Log.e(TAG, "CREATURELAB_SHOT_FAIL pixelcopy=$result")
            }
        }, main)
    }
}

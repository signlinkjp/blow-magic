import jp.signlink.blowmagic.CreatureLabRig
import jp.signlink.blowmagic.CreatureStageCore
import kotlin.math.abs
import kotlin.math.max

/**
 * No.022-B stage checks: the performance layer that drives the real creature in the AR screen.
 * Run with:  kotlinc CreatureLabRig.kt CreatureStageCore.kt tests/CreatureStageTest.kt -include-runtime -d stage.jar
 */
private var failures = 0
private var checks = 0

private fun check(name: String, condition: Boolean, detail: String = "") {
    checks++
    if (!condition) {
        failures++
        println("FAIL $name $detail")
    }
}

private fun close(a: Float, b: Float, tolerance: Float = 1e-3f) = abs(a - b) <= tolerance

private fun feed(
    spec: CreatureLabRig.CreatureSpec,
    frames: Int,
    raw: (Int) -> Float,
    dt: Float = 1f / 60f,
    targeting: Boolean = false,
    targetX: Float = 0f,
    targetY: Float = 0f,
    anchorX: Float = 0f,
    anchorY: Float = 0f
): CreatureStageCore.State {
    var state = CreatureStageCore.State()
    var t = 0f
    for (i in 0 until frames) {
        t += dt
        state = CreatureStageCore.step(
            state,
            CreatureStageCore.Input(
                rawPower = raw(i), seconds = t, dt = dt,
                targeting = targeting, targetX = targetX, targetY = targetY,
                anchorX = anchorX, anchorY = anchorY, width = 390f, height = 844f
            ),
            spec
        )
    }
    return state
}

fun main() {
    val trex = CreatureLabRig.TREX
    val dragon = CreatureLabRig.FIRE_DRAGON

    // ---- breath smoothing: attack, release, and a real zero at rest
    var p = 0f
    var peak = 0f
    for (i in 0 until 30) { p = CreatureStageCore.smoothPower(p, 1f, 1f / 60f); peak = max(peak, p) }
    check("power reaches the breath in 0.5s", peak > 0.95f, "peak=$peak")
    var decayed = p
    for (i in 0 until 90) decayed = CreatureStageCore.smoothPower(decayed, 0f, 1f / 60f)
    check("power returns to zero when the breath stops", decayed == 0f, "value=$decayed")
    check("power is clamped", CreatureStageCore.smoothPower(1f, 4f, 1f / 60f) <= 1f, "")

    // ---- jaw follows the breath on both rigs, and only opens
    for (spec in listOf(trex, dragon)) {
        val idle = CreatureLabRig.jawDegrees(spec, 0f, 0.4f)
        val full = CreatureLabRig.jawDegrees(spec, 1f, 0.4f)
        check("${spec.key} jaw opens with breath", full > idle + 5f, "idle=$idle full=$full")
        check("${spec.key} jaw caps at the measured limit", full <= spec.maxExtraJawDegrees + 1e-3f, "full=$full")
        check("${spec.key} idle jaw keeps breathing", idle > 0f && idle < 3.5f, "idle=$idle")
    }

    // ---- a full cast then release: the creature breathes back to idle
    val casting = feed(trex, 60, { 1f })
    check("cast opens the jaw wide", casting.jawDegrees > 30f, "jaw=${casting.jawDegrees}")
    check("cast raises the wings", casting.wingKick > 1f, "wing=${casting.wingKick}")
    var after = casting
    var t = 1.0f
    for (i in 0 until 120) {
        t += 1f / 60f
        after = CreatureStageCore.step(
            after,
            CreatureStageCore.Input(rawPower = 0f, seconds = t, dt = 1f / 60f, width = 390f, height = 844f),
            trex
        )
    }
    check("settle returns to zero after a cast", after.settle == 0f, "settle=${after.settle}")
    check("jaw returns to the breathing idle", after.jawDegrees < 4f, "jaw=${after.jawDegrees}")
    check("power returns to rest", after.power == 0f, "power=${after.power}")

    // ---- gaze: direction, clamping, dead zone, damping
    val right = CreatureStageCore.aimDegrees(300f, 420f, 120f, 420f, 390f, 844f)
    check("looking right is positive yaw", right.yaw > 5f, "yaw=${right.yaw}")
    check("yaw is clamped", CreatureStageCore.aimDegrees(390f, 0f, 0f, 844f, 390f, 844f).yaw <= CreatureStageCore.MAX_HEAD_YAW + 1e-3f, "")
    check("pitch is clamped", CreatureStageCore.aimDegrees(0f, 844f, 0f, 0f, 390f, 844f).pitch <= CreatureStageCore.MAX_HEAD_PITCH + 1e-3f, "")
    val still = CreatureStageCore.aimDegrees(122f, 421f, 120f, 420f, 390f, 844f)
    check("dead zone keeps tiny offsets still", still.yaw == 0f && still.pitch == 0f, "$still")
    val turned = feed(trex, 45, { 0f }, targeting = true, targetX = 340f, targetY = 640f, anchorX = 90f, anchorY = 520f)
    check("head turns toward the face", turned.headYaw > 15f, "yaw=${turned.headYaw}")
    val neckShare = turned.neckYaw
    check("neck follows with a smaller share", neckShare > 0f && neckShare < turned.headYaw, "neck=$neckShare head=${turned.headYaw}")
    check("target below the head tilts it down", turned.headPitch > 0f, "pitch=${turned.headPitch}")

    // ---- damping: a moving target does not snap the neck in one frame
    val snap = CreatureStageCore.step(
        CreatureStageCore.State(),
        CreatureStageCore.Input(rawPower = 0f, seconds = 0f, dt = 1f / 60f, targeting = true, targetX = 390f, targetY = 0f, anchorX = 0f, anchorY = 844f, width = 390f, height = 844f),
        trex
    )
    check("head turn is damped", snap.headYaw < CreatureStageCore.MAX_HEAD_YAW * 0.3f, "yaw=${snap.headYaw}")

    // ---- blink: closed for a short time, opens again, suppressed mid-cast, linked follow-through
    var maxBlink = 0f
    var framesClosed = 0
    var blinkSamples = 0
    for (i in 0 until 60 * 9) {
        val cue = CreatureStageCore.blinkCue(i / 60f, 0f)
        if (cue.amount > 0.5f) framesClosed++
        if (cue.amount > 0f) blinkSamples++
        maxBlink = max(maxBlink, cue.amount)
    }
    check("blink reaches a full close", maxBlink > 0.95f, "max=$maxBlink")
    check("blink is brief", framesClosed in 6..40, "frames=$framesClosed")
    check("blink happens a few times in 9s", blinkSamples in 15..120, "samples=$blinkSamples")
    check("no blink mid-cast", CreatureStageCore.blinkCue(1.0f, 0.9f).amount == 0f, "")
    val blinkState = CreatureStageCore.step(
        CreatureStageCore.State(),
        CreatureStageCore.Input(rawPower = 0f, seconds = 0.06f, dt = 1f / 60f, width = 390f, height = 844f),
        trex
    )
    check("blink dips the head", blinkState.blinkDip > 0f && blinkState.blink > 0f, "blink=${blinkState.blink} dip=${blinkState.blinkDip}")
    check("blink moves the wings and tail", blinkState.wingKick > 0f && blinkState.tailKick > 0f, "")

    // ---- projection: camera centre, orientation and mouth socket
    val vp = CreatureStageCore.viewProjection(CreatureStageCore.CAMERA, 390f, 844f)
    val centre = CreatureStageCore.project(
        floatArrayOf(0f, CreatureStageCore.CAMERA.targetY, 0f), vp, 390f, 844f
    )
    check("camera target lands in the middle", close(centre.x, 195f, 2f) && close(centre.y, 422f, 2f), "$centre")
    val higher = CreatureStageCore.project(
        floatArrayOf(0f, CreatureStageCore.CAMERA.targetY + 0.4f, 0f), vp, 390f, 844f
    )
    check("up is up", higher.y < centre.y, "y=${higher.y}")
    check("depth is inside the frustum", centre.depth > -1.2f && centre.depth < 1.2f, "z=${centre.depth}")
    val behind = CreatureStageCore.project(floatArrayOf(0f, 0f, -40f), vp, 390f, 844f)
    check("points behind the camera are not visible", !behind.visible, "$behind")

    // the mouth socket sits on the creature and moves down when the jaw opens
    val headWorld = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0.95f, 0.18f, 1f)
    val jawClosed = CreatureLabRig.multiply(
        floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0.95f, 0.18f, 1f),
        CreatureLabRig.rotation(trex.jawAxis, 0f)
    )
    val jawOpen = CreatureLabRig.multiply(
        floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0.95f, 0.18f, 1f),
        CreatureLabRig.rotation(trex.jawAxis, trex.jawOpenSign * 40f)
    )
    val mouthClosed = CreatureLabRig.mouthWorld(trex, headWorld, jawClosed)
    val mouthOpen = CreatureLabRig.mouthWorld(trex, headWorld, jawOpen)
    val screenClosed = CreatureStageCore.project(mouthClosed, vp, 390f, 844f)
    val screenOpen = CreatureStageCore.project(mouthOpen, vp, 390f, 844f)
    check("mouth socket is on screen", screenClosed.visible, "$screenClosed")
    check("open jaw moves the mouth socket", abs(screenOpen.y - screenClosed.y) > 0.5f, "closed=${screenClosed.y} open=${screenOpen.y}")
    check("magic origin stays near the head", abs(screenOpen.x - screenClosed.x) < 40f, "dx=${screenOpen.x - screenClosed.x}")

    // ---- framing: the whole silhouette fits inside the frame on every screen shape
    // Measured from the shipped GLBs with the node transforms applied: the same numbers Filament
    // reports as its asset bounding box and the iOS node-transformed vertex bounds now match.
    val trexBounds = CreatureStageCore.Bounds(-0.1436f, 0f, -0.499f, 0.1436f, 0.4158f, 0.4996f)
    val dragonBounds = CreatureStageCore.Bounds(-3.9923f, 0f, -5.6166f, 3.9923f, 3.7975f, 2.5628f)
    val screens = listOf(
        floatArrayOf(390f, 844f),   // iPhone portrait
        floatArrayOf(1080f, 2400f), // tall Android portrait (9:20)
        floatArrayOf(1179f, 2556f), // iPhone 15 Pro
        floatArrayOf(768f, 1024f),  // iPad portrait
        floatArrayOf(2400f, 1080f)  // landscape
    )
    for ((label, bounds) in listOf("trex" to trexBounds, "dragon" to dragonBounds)) {
        for (screen in screens) {
            val w = screen[0]
            val h = screen[1]
            val fr = CreatureStageCore.framing(bounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, w, h)
            val tag = "$label ${w.toInt()}x${h.toInt()}"
            check("$tag box fits the frame", fr.fits, "w=${fr.widthFraction} h=${fr.heightFraction}")
            check("$tag stays within 85% of the width", fr.widthFraction <= 0.86f, "w=${fr.widthFraction}")
            check("$tag stays within 72% of the height", fr.heightFraction <= 0.73f, "h=${fr.heightFraction}")
            check(
                "$tag is inside the screen",
                fr.left >= -0.01f && fr.right <= 1.01f && fr.top >= -0.01f && fr.bottom <= 1.01f,
                "x=[${fr.left},${fr.right}] y=[${fr.top},${fr.bottom}]"
            )
            check("$tag keeps the ground line on screen", fr.bottom <= 0.89f && fr.bottom > 0.35f, "bottom=${fr.bottom}")
            // on a tall phone the width is what binds, so the creature must actually fill it
            if (w / h < 0.6f) check("$tag still fills the width", fr.widthFraction >= 0.80f, "w=${fr.widthFraction}")
            println(
                String.format(
                    java.util.Locale.US,
                    "framing %-6s %4dx%-4d distance=%.2f width=%.1f%% height=%.1f%% x=[%.0f,%.0f] y=[%.0f,%.0f]",
                    label, w.toInt(), h.toInt(), fr.camera.distance, fr.widthFraction * 100f, fr.heightFraction * 100f,
                    fr.left * w, fr.right * w, fr.top * h, fr.bottom * h
                )
            )
            // the mouth the magic leaves from must stay on screen with the resolved camera
            val frVp = CreatureStageCore.viewProjection(fr.camera, w, h)
            val mouth = CreatureStageCore.project(
                CreatureLabRig.mouthWorld(trex, headWorld, jawOpen), frVp, w, h
            )
            check("$tag keeps the magic origin on screen", mouth.visible, "$mouth")
            // running the solver on its own answer must not drift (the renderers reuse one result)
            val again = CreatureStageCore.framing(bounds, fr.camera, fr.frame, w, h)
            check(
                "$tag framing is stable",
                abs(again.widthFraction - fr.widthFraction) < 2e-3f && abs(again.heightFraction - fr.heightFraction) < 2e-3f,
                "${again.widthFraction}/${fr.widthFraction}"
            )
        }
    }
    // a wide dragon on a tall phone needs a longer lens than the long, narrow T. rex
    val trexPortrait = CreatureStageCore.framing(trexBounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, 1080f, 2400f)
    val dragonPortrait = CreatureStageCore.framing(dragonBounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, 1080f, 2400f)
    check(
        "wide creature pulls the camera back further",
        dragonPortrait.camera.distance > trexPortrait.camera.distance + 1f,
        "trex=${trexPortrait.camera.distance} dragon=${dragonPortrait.camera.distance}"
    )
    val short = CreatureStageCore.framing(trexBounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, 2400f, 1080f)
    check(
        "wide screen frames by height instead",
        short.heightFraction > 0.70f && short.widthFraction < 0.40f,
        "w=${short.widthFraction} h=${short.heightFraction}"
    )
    check(
        "framing clamps a degenerate viewport",
        CreatureStageCore.framing(trexBounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, 0f, 0f).fits
    )
    val root = CreatureStageCore.rootMatrix()
    val feet = CreatureStageCore.project(CreatureLabRig.transformPoint(root, floatArrayOf(0f, 0f, 0f)), vp, 390f, 844f)
    val top = CreatureStageCore.project(CreatureLabRig.transformPoint(root, floatArrayOf(0f, 1f, 0f)), vp, 390f, 844f)
    check("the default placement is centred", abs(feet.x - 195f) < 2f, "x=${feet.x}")
    check("creature stands on screen", feet.y > 0f && feet.y < 844f, "y=${feet.y}")
    check("default placement is a readable size", abs(feet.y - top.y) / 844f in 0.15f..0.85f, "fraction=${abs(feet.y - top.y) / 844f}")

    // ---- deterministic digest shared with the Swift test for cross-language parity
    var digestState = CreatureStageCore.State()
    var digest = 0.0
    var tt = 0f
    for (i in 0 until 120) {
        tt += 1f / 60f
        val raw = if (i in 30..70) 0.75f else 0f
        digestState = CreatureStageCore.step(
            digestState,
            CreatureStageCore.Input(rawPower = raw, seconds = tt, dt = 1f / 60f, targeting = i > 40, targetX = 300f, targetY = 380f, anchorX = 110f, anchorY = 500f, width = 390f, height = 844f),
            trex
        )
        digest += digestState.jawDegrees * (i + 1) * 0.5 + digestState.headYaw * 0.9 + digestState.blink * 3.0 + digestState.settle
    }
    val digestRounded = Math.round(digest * 1000.0) / 1000.0
    println("stage-digest=" + String.format(java.util.Locale.US, "%.3f", digestRounded))
    check("digest is finite", digestRounded > 0.0, "$digestRounded")

    println("CreatureStage checks: ${checks - failures}/$checks PASS")
    if (failures > 0) kotlin.system.exitProcess(1)
}

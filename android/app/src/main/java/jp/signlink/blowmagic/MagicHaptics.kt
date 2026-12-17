package jp.signlink.blowmagic

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * No.028-C: the vibration the phone gives while the magic happens (T-set「バイブ」).
 *
 * [HapticCore] is the whole decision layer and is mirrored line for line in `MagicHaptics.swift`:
 * which moment vibrates, how hard, and the edge detection that turns a continuous breath into a
 * start, a peak and a release instead of a buzz that runs for as long as the child blows. The
 * renderer and the audio engine only call it, so both phones feel the same thing and the desktop
 * tests can check the timings without a device.
 *
 * [MagicHaptics] is the thin Android player: it reads the 設定 「バイブ」 switch and drives the
 * Vibrator, falling back to HapticFeedbackConstants when the device has no vibrator.
 */
object HapticCore {

    /** One thing the player feels. The raw table lives in [cue]. */
    enum class Event {
        CAST_START,      // a breath or a hold becomes a cast
        CAST_PEAK,       // the breath climbs into the strong end of the same cast
        CAST_END,        // the cast is released
        MAGIC_SELECT,    // another magic was picked
        CAMERA_SWITCH,   // front / back camera
        CREATURE_TOGGLE, // 3D character on / off
        PANEL_TOGGLE,    // the control panel was shown or hidden
        CAPTURE_SHUTTER, // a photo was taken
        RECORD_START,    // a video recording started
        RECORD_STOP,     // …and stopped
        SAVED,           // a photo or video reached the library
        FAILED           // a cast, a save or a recording failed
    }

    /** What the player should do, in the terms both platforms have. */
    data class Cue(
        val kind: Kind,
        val intensity: Float,
        val sharpness: Float,
        /** How long the buzz lasts, in seconds. */
        val duration: Float
    ) {
        enum class Kind { IMPACT, SELECTION, SUCCESS, WARNING, ERROR }
    }

    // ---------------------------------------------------------------- the table

    /** Breath that reaches this much power starts a cast; dropping below [RELEASE_POWER] ends it. */
    const val START_POWER = 0.12f
    const val RELEASE_POWER = 0.05f
    /** A cast that climbs to this power gives the deep second pulse, once. */
    const val PEAK_POWER = 0.80f
    /** The same moment cannot re-trigger inside this many seconds (a breath wobbles at the edges). */
    const val RETRIGGER_SECONDS = 0.35f

    fun cue(event: Event, power: Float = 0.5f): Cue {
        val p = if (power.isFinite()) power.coerceIn(0f, 1f) else 0.5f
        return when (event) {
            // A gentle breath is a light tick; a full blow is a solid thump.
            Event.CAST_START -> Cue(Cue.Kind.IMPACT, 0.45f + 0.55f * p, 0.35f, 0.045f)
            Event.CAST_PEAK -> Cue(Cue.Kind.IMPACT, 1.0f, 0.8f, 0.07f)
            Event.CAST_END -> Cue(Cue.Kind.IMPACT, 0.3f, 0.2f, 0.03f)
            Event.MAGIC_SELECT -> Cue(Cue.Kind.SELECTION, 0.55f, 0.5f, 0.02f)
            Event.CAMERA_SWITCH -> Cue(Cue.Kind.IMPACT, 0.55f, 0.4f, 0.04f)
            Event.CREATURE_TOGGLE -> Cue(Cue.Kind.IMPACT, 0.7f, 0.5f, 0.05f)
            Event.PANEL_TOGGLE -> Cue(Cue.Kind.SELECTION, 0.4f, 0.3f, 0.02f)
            Event.CAPTURE_SHUTTER -> Cue(Cue.Kind.IMPACT, 0.85f, 0.9f, 0.05f)
            Event.RECORD_START -> Cue(Cue.Kind.IMPACT, 0.75f, 0.6f, 0.05f)
            Event.RECORD_STOP -> Cue(Cue.Kind.SUCCESS, 0.7f, 0.4f, 0.06f)
            Event.SAVED -> Cue(Cue.Kind.SUCCESS, 0.8f, 0.4f, 0.06f)
            Event.FAILED -> Cue(Cue.Kind.ERROR, 0.9f, 0.6f, 0.09f)
        }
    }

    /**
     * The media layer already announces itself through the kit's sound names; the same moment
     * gets the same buzz without every button having to remember.
     */
    fun eventForSound(name: String): Event? = when (name) {
        "ui_switch_camera" -> Event.CAMERA_SWITCH
        "ui_shutter" -> Event.CAPTURE_SHUTTER
        "rec_start" -> Event.RECORD_START
        "rec_stop" -> Event.RECORD_STOP
        else -> null
    }

    // ---------------------------------------------------------------- breath -> events

    /**
     * Turns the breath stream into the few moments worth a buzz. Pure state: feed it the same
     * numbers and both platforms emit the same sequence (the tests do exactly that).
     */
    class Session {
        var casting = false
            private set
        var peaked = false
            private set
        private var lastStart = -1.0e9f

        fun update(power: Float, touch: Boolean, seconds: Float): List<Event> {
            val p = if (power.isFinite()) power.coerceIn(0f, 1f) else 0f
            val t = if (seconds.isFinite()) seconds else 0f
            val active = touch || p > (if (casting) RELEASE_POWER else START_POWER)
            val out = ArrayList<Event>(1)
            if (active && !casting) {
                casting = true
                peaked = false
                // A breath that wobbles around the threshold must not machine-gun the motor.
                if (t - lastStart >= RETRIGGER_SECONDS) {
                    lastStart = t
                    out.add(Event.CAST_START)
                }
            } else if (active && !peaked && p >= PEAK_POWER) {
                peaked = true
                out.add(Event.CAST_PEAK)
            } else if (!active && casting) {
                casting = false
                peaked = false
                out.add(Event.CAST_END)
            }
            return out
        }

        /** Leaves a cast that was cut off by leaving the screen, so returning starts fresh. */
        fun reset() {
            casting = false
            peaked = false
        }
    }
}

/** The Android player for [HapticCore]. Main thread only, like [MagicAudio]. */
class MagicHaptics(context: Context) {
    private val app = context.applicationContext
    private var session = HapticCore.Session()

    /** The 設定 「バイブ」 switch. Absent means on, which is what a fresh install should feel. */
    fun enabled(): Boolean = MagicPreferences.store(app).getBoolean("haptic", true)

    private val vibrator: Vibrator? = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (app.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            app.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    } catch (error: Exception) {
        null
    }

    private val hasVibrator: Boolean = try { vibrator?.hasVibrator() == true } catch (error: Exception) { false }

    /** A view to ask for the system haptic when the device has no vibrator. */
    var feedbackView: android.view.View? = null

    fun play(event: HapticCore.Event, power: Float = 0.5f) {
        if (!enabled()) return
        val cue = HapticCore.cue(event, power)
        val motor = vibrator
        if (hasVibrator && motor != null) {
            // One vibration per call: a new moment replaces the tail of the previous one instead
            // of queueing behind it, which is what makes repeated casts feel immediate.
            val durationMs = (cue.duration * 1000f).toLong().coerceIn(10L, 120L)
            val amplitude = (cue.intensity.coerceIn(0.05f, 1f) * 255f).toInt().coerceIn(1, 255)
            try {
                motor.cancel()
                motor.vibrate(VibrationEffect.createOneShot(durationMs, amplitude))
            } catch (error: Exception) {
                // A device that refuses the effect still answers the fallback below.
            }
            return
        }
        feedbackView?.performHapticFeedback(constant(cue))
    }

    private fun constant(cue: HapticCore.Cue): Int = when (cue.kind) {
        HapticCore.Cue.Kind.SUCCESS -> android.view.HapticFeedbackConstants.CONFIRM
        HapticCore.Cue.Kind.ERROR -> android.view.HapticFeedbackConstants.REJECT
        HapticCore.Cue.Kind.SELECTION -> android.view.HapticFeedbackConstants.CLOCK_TICK
        HapticCore.Cue.Kind.WARNING -> android.view.HapticFeedbackConstants.LONG_PRESS
        HapticCore.Cue.Kind.IMPACT ->
            if (cue.intensity >= 0.7f) android.view.HapticFeedbackConstants.LONG_PRESS
            else android.view.HapticFeedbackConstants.CONTEXT_CLICK
    }

    /** A sound the media layer just played, translated into its haptic (if it has one). */
    fun playSound(name: String) {
        val event = HapticCore.eventForSound(name) ?: return
        play(event)
    }

    /**
     * Called from the same frame callback that drives the magic: [power] is the breath (or the
     * held cast button), [ready] false means there is no source yet so nothing should buzz.
     */
    fun update(power: Float, touch: Boolean, ready: Boolean, seconds: Float = System.nanoTime() / 1e9f) {
        if (!enabled() || !ready) {
            session.reset()
            return
        }
        for (event in session.update(power, touch, seconds)) play(event, power)
    }

    fun reset() { session.reset() }
}

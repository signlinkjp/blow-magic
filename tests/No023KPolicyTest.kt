package jp.signlink.blowmagic

import kotlin.math.abs
import kotlin.math.hypot

fun main() {
    var n = 0
    fun checkIt(ok: Boolean, name: String) {
        check(ok) { name }
        n++
        println("PASS $name")
    }
    fun near(a: Double, b: Double) = abs(a - b) < 1e-9
    val probes = ARPlacementPolicy.neighbors(0.5, 0.4, 0.25)
    checkIt(probes.size == 4, "four adjacent probes")
    checkIt(near(probes[0].first, 0.25) && near(probes[0].second, 0.4), "first probe is left")
    checkIt(near(probes[1].first, 0.75) && near(probes[1].second, 0.4), "second probe is right")
    checkIt(near(probes[2].first, 0.5) && near(probes[2].second, 0.15), "third probe is up")
    checkIt(near(probes[3].first, 0.5) && near(probes[3].second, 0.65), "fourth probe is down")
    checkIt(probes.all { abs(hypot(it.first - 0.5, it.second - 0.4) - 0.25) < 1e-9 }, "every probe is exactly one radius away")
    checkIt(near(probes.sumOf { it.first }, 2.0) && near(probes.sumOf { it.second }, 1.6), "probes are symmetric about the tap")
    checkIt(ARPlacementPolicy.neighbors(0.5, 0.5, 0.0).isEmpty(), "zero radius is rejected")
    checkIt(ARPlacementPolicy.neighbors(0.5, 0.5, -1.0).isEmpty(), "negative radius is rejected")
    checkIt(ARPlacementPolicy.neighbors(Double.NaN, 0.5, 0.1).isEmpty(), "NaN tap is rejected")
    checkIt(ARPlacementPolicy.neighbors(0.5, Double.POSITIVE_INFINITY, 0.1).isEmpty(), "infinite tap is rejected")
    checkIt(ARPlacementPolicy.neighbors(0.5, 0.5, Double.NaN).isEmpty(), "NaN radius is rejected")
    println("Kotlin No.023-K probe policy $n/$n PASS")
}

package org.motionstudy.live

import com.tapcall.FallClassifier
import replay.Review
import java.util.ArrayDeque

internal data class Trigger(val at: Long, val score: Double, val impact: Double, val tilt: Double) {
    fun wire() = "[$at,$score,$impact,$tilt]"
}

/** A peak moves left as the 150-sample window slides. Its absolute sample number
 * stays the same. Count it once even if its score briefly crosses back and forth.
 * A new peak after a below-threshold window is eligible immediately. */
internal class Impacts {
    private var latest = -1L
    private var active = false
    fun below() { active = false }
    fun accept(peak: Long): Boolean {
        val fresh = !active && peak > latest
        latest = maxOf(latest, peak)
        active = true
        return fresh
    }
}

internal class LiveDetector {
    data class Frame(val number: Long, val axes: DoubleArray, val reading: FallClassifier.Reading?,
                     val rule: Double?, val gate: Boolean, val reason: Int, val trigger: Trigger?) {
        fun wire(tone: Boolean, silent: Boolean, sync: Int, threshold: Double): String {
            val values = if (reading == null) "null,null,null,null"
                else "${reading.score},$rule,$gate,${reading.features.contentToString()}"
            return "[$number,$tone,$silent,$sync,$threshold,$reason,${trigger?.wire()},[${axes[0]},${axes[1]},${axes[2]},$values]]"
        }
    }

    private val window = ArrayDeque<DoubleArray>(FallClassifier.window)
    private var previous: DoubleArray? = null
    private var last = 0L
    private var next = 0L
    private var number = 0L
    private var impacts = Impacts()
    var threshold = 0.8
        set(limit) {
            require(limit == 0.65 || limit == 0.8 || limit == 0.9)
            field = limit
        }

    // time is the monotonic sensor timestamp. atMs is its corresponding wall time.
    fun accept(time: Long, atMs: Long, values: FloatArray, emit: (Frame) -> Unit) {
        val old = previous
        if (old != null && time <= last) return
        val input = DoubleArray(3) { values[it].toDouble() / 9.80665 }
        if (!input.all { it.isFinite() }) return
        if (old == null || time - last > 250_000_000L) {
            window.clear()
            number = 0
            impacts = Impacts()
            emit(frame(input, atMs))
            next = time + 20_000_000L
        } else {
            while (next <= time) {
                val fraction = (next - last).toDouble() / (time - last)
                val axes = DoubleArray(3) { old[it] + fraction * (input[it] - old[it]) }
                emit(frame(axes, atMs - (time-next)/1_000_000L))
                next += 20_000_000L
            }
        }
        last = time
        previous = input
    }

    private fun frame(axes: DoubleArray, atMs: Long): Frame {
        if (window.size == FallClassifier.window) window.removeFirst()
        window.addLast(axes)
        number++
        if (window.size < FallClassifier.window) return Frame(number,axes,null,null,false,-1,null)
        val samples = window.toList()
        val nn = FallClassifier.classify(samples)
        val rule = FallClassifier.classify(samples, false).score
        val f = nn.features
        // Diagnostic gate label only. Keep the original score even on a veto.
        val gate = f[1] >= 2 && (f[0] >= 0.22 || f[4] >= 35) ||
            f[1] >= 1.55 && f[4] >= 50 && f[5] <= 0.08
        var reason = -1
        var trigger: Trigger? = null
        if (nn.score >= threshold) {
            reason = Review.reason(samples, f)
            if (reason == Review.PASS) reason = Review.phase(samples, f)
            if (reason == Review.PASS) {
                val p = (25..100).maxBy { i -> samples[i].sumOf { it * it } }
                if (impacts.accept(number - samples.lastIndex + p))
                    trigger = Trigger(atMs, nn.score, f[1], f[4])
            }
        } else impacts.below()
        return Frame(number,axes,nn,rule,gate,reason,trigger)
    }
}

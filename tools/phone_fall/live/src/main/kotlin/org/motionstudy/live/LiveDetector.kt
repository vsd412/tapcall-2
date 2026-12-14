package org.motionstudy.live

import com.tapcall.FallClassifier
import java.util.ArrayDeque

/** Event timestamps drive interpolation. Callback time drives the v2 cooldown. */
internal class LiveDetector {
    data class Frame(val number: Long, val axes: DoubleArray, val reading: FallClassifier.Reading?,
                     val rule: Double?, val gate: Boolean, val count: Int,
                     val remainingMs: Long, val alert: Boolean) {
        fun wire(silent: Boolean, threshold: Double): String {
            val values = if (reading == null) "null,null,null,null"
                else "${reading.score},$rule,$gate,${reading.features.contentToString()}"
            return "[$number,$silent,$threshold,$count,$remainingMs,[${axes[0]},${axes[1]},${axes[2]},$values]]"
        }
    }

    private val window = ArrayDeque<DoubleArray>(150)
    private var previous: DoubleArray? = null
    private var last = 0L
    private var next = 0L
    private var number = 0L
    private var resumeAt = 0L
    private var count = 0
    var threshold = 0.8
        private set

    fun reset(limit: Double = threshold) {
        require(limit == 0.65 || limit == 0.8 || limit == 0.9)
        threshold = limit
        previous = null
        window.clear()
        number = 0
        resumeAt = 0
        count = 0
    }

    fun accept(time: Long, now: Long, values: FloatArray, emit: (Frame) -> Unit) {
        val old = previous
        if (old != null && time <= last) return
        val input = DoubleArray(3) { values[it].toDouble() / 9.80665 }
        if (!input.all { it.isFinite() }) return
        if (old == null || time - last > 250_000_000L) {
            window.clear()
            number = 0
            emit(frame(input, now))
            next = time + 20_000_000L
        } else {
            while (next <= time) {
                val fraction = (next - last).toDouble() / (time - last)
                val axes = DoubleArray(3) { old[it] + fraction * (input[it] - old[it]) }
                emit(frame(axes, now))
                next += 20_000_000L
            }
        }
        last = time
        previous = input
    }

    private fun frame(axes: DoubleArray, now: Long): Frame {
        if (window.size == FallClassifier.window) window.removeFirst()
        window.addLast(axes)
        number++
        val samples = if (window.size == FallClassifier.window) window.toList() else null
        val nn = samples?.let { FallClassifier.classify(it) }
        val rule = samples?.let { FallClassifier.classify(it, false).score }
        // Diagnostic gate label only. Decisions always use the original classifier.
        val gate = nn?.features?.let { f ->
            f[1] >= 2 && (f[0] >= 0.22 || f[4] >= 35) ||
                f[1] >= 1.55 && f[4] >= 50 && f[5] <= 0.08
        } ?: false
        val alert = nn != null && nn.score >= threshold && now >= resumeAt
        if (alert) {
            count++
            resumeAt = now + 60_000L
        }
        return Frame(number, axes, nn, rule, gate, count, (resumeAt-now).coerceAtLeast(0), alert)
    }
}

package replay

import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.sqrt

// Offline shadow experiment. Uses only the current complete v2 window.
// A rejected window consumes no cooldown. Subsequent windows are independent.
internal object Review {
    const val PASS = 0
    const val LOW_G = 1
    const val REBOUND = 2
    const val HANDLING = 3
    const val EARLY_TURN = 4
    const val SMOOTH_FLIP = 5

    private fun norm(v: DoubleArray) = sqrt(v.sumOf { it * it })

    // Additional offline test after review B. These are patterns in phone motion,
    // not observations of the user's posture. No device axis has a special role.
    fun phase(samples: List<DoubleArray>, f: DoubleArray): Int {
        val p = (25..100).maxBy { norm(samples[it]) }
        fun mean(start: Int, length: Int) = DoubleArray(3) { axis ->
            (start until start + length).sumOf { samples[it][axis] } / length
        }
        fun angle(a: DoubleArray, b: DoubleArray): Double {
            val scale = norm(a) * norm(b)
            if (scale == 0.0) return Double.NaN
            val dot = a.indices.sumOf { a[it] * b[it] }
            return Math.toDegrees(acos((dot / scale).coerceIn(-1.0, 1.0)))
        }
        var total = 0.0
        var largest = 0.0
        for (i in p-14..p+14) {
            val step = sqrt((0..2).sumOf { axis ->
                val d = samples[i][axis] - samples[i-1][axis]
                d * d
            })
            total += step
            largest = maxOf(largest, step)
        }
        // Did most of the tilt already occur before the peak?
        if (f[1] < 3.0 && total / 29 < 0.40) {
            val before = mean(p-25, 15)
            if (norm(before) > 0.75 && angle(mean(0,25), before) >= 30 &&
                angle(before, mean(110,40)) < 25) return EARLY_TURN
        }
        // Compare adjacent 400 ms means at 200 ms intervals. Ignore near-zero means.
        if (largest < 1.0) {
            for (start in 0..110 step 10) {
                val a = mean(start,20)
                val b = mean(start+20,20)
                if (norm(a) > 0.5 && norm(b) > 0.5 && angle(a,b) > 120) return SMOOTH_FLIP
            }
        }
        return PASS
    }

    // null uses rotation-invariant statistics. A supplied axis runs the first,
    // placement-sensitive experiment for comparison only.
    fun reason(samples: List<DoubleArray>, f: DoubleArray, longAxis: Int? = null): Int {
        val g = DoubleArray(samples.size) { norm(samples[it]) }
        val p = (25..100).maxBy { g[it] }
        val light = (p-25 until p).count { g[it] < 0.18 }
        if (light >= 6) return LOW_G

        fun mean(start: Int, n: Int) = DoubleArray(3) { axis ->
            (start until start+n).sumOf { samples[it][axis] } / n
        }
        // Near-zero means cannot establish a reliable gravity direction.
        if (f[1] > 4 && (norm(mean(0,25)) < 0.4 || f[4] < 25) &&
            (f[5] > 0.1 || light >= 3)) return REBOUND

        val roughness = (p-14..p+14).sumOf { i ->
            sqrt((0..2).sumOf { axis ->
                val d = samples[i][axis] - samples[i-1][axis]
                d * d
            })
        } / 29
        if (longAxis == null) {
            // Keep the original model's soft-impact path. On harder peaks, look
            // for smooth transfers with large rotations, busy starts or narrow impulses.
            if (roughness >= 0.50 || f[1] < 2.0) return PASS
            val deviation = (p-20..p+20).sumOf { abs(g[it] - 1) } / 41
            return if (f[4] > 110 || f[6] > 0.10 || deviation < 0.25) HANDLING else PASS
        }
        val end = mean(125,25)
        if (abs(end[longAxis]) <= 0.75 * norm(end)) return PASS
        if (roughness >= 0.55) return PASS
        val least = (p-25..p-5).minOf { i -> (i..i+4).sumOf { g[it] } / 5 }
        return if (f[4] > 110 || least > 0.50 || f[6] > 0.04) HANDLING else PASS
    }
}

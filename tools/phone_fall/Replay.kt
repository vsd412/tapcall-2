package replay

import com.tapcall.FallClassifier
import com.tapcall.FallModelWeights
import java.io.File
import java.util.ArrayDeque

private const val STEP = 20_000_000L
private const val GAP = 250_000_000L
private val thresholds = listOf(0.65, 0.8, 0.9)

private class Detector(val name: String) {
    val events = thresholds.associateWith { mutableListOf<List<Long>>() }
    var peak = 0.0
    var peakMs = 0L

    fun score(time: Long, now: Long, score: Double) {
        if (score > peak) {
            peak = score
            peakMs = time
        }
        for ((limit, hits) in events) {
            if (score >= limit && (hits.isEmpty() || now - hits.last()[1] >= 60_000L))
                hits.add(listOf(time, now))
        }
    }

    fun summary(): String {
        val crossings = events.entries.joinToString { (limit, hits) -> """"$limit":$hits""" }
        return """"$name":{"peak":$peak,"peak_ms":$peakMs,"events":{$crossings}}"""
    }
}

// Sensor timestamps define the 50 Hz grid. Delivery time governs cooldown and latency.
// Each invocation represents one fresh Shadow Mode run, never a pending SOS.
private class Replay(val trace: Boolean, review: Boolean, phases: Boolean) {
    private val neural = Detector("neural")
    private val rule = Detector("rule")
    private val phase = if (phases) Detector("phase") else null
    private val checks = if (phases) mapOf(Detector("review") to null) else if (review) mapOf(
        Detector("review") to null, Detector("axisX") to 0,
        Detector("axisY") to 1, Detector("axisZ") to 2
    ) else emptyMap()
    private val ring = ArrayDeque<DoubleArray>(FallClassifier.window)
    private var previous: DoubleArray? = null
    private var last = 0L
    private var next = 0L
    private var delivered = 0L
    private var skipped = 0
    private var resets = 0
    private var windows = 0
    private var candidates = 0
    private var frames = 0
    private var maxDelay = 0L
    private val detail = StringBuilder()

    fun accept(row: String) {
        // Internal CSV: relative sample ns, callback ms, xyz (m/s²), optional gyro rad/s.
        val fields = row.split(',')
        val time = fields[0].toLong()
        val now = fields[1].toLong()
        val old = previous
        if (old != null && time <= last) { skipped++; return }
        require(now >= delivered && now >= time / 1_000_000)
        delivered = now
        maxDelay = maxOf(maxDelay, now - time / 1_000_000)
        val input = DoubleArray(fields.size - 2) {
            val value = fields[it + 2].toFloat().toDouble()
            require(value.isFinite())
            if (it < 3) value / 9.80665 else value
        }
        if (old == null || time - last > GAP) {
            if (old != null) resets++
            ring.clear()
            frame(time, now, input)
            next = time + STEP
        } else {
            while (next <= time) {
                val t = (next - last).toDouble() / (time - last)
                frame(next, now, DoubleArray(input.size) { old[it] + t * (input[it] - old[it]) })
                next += STEP
            }
        }
        previous = input
        last = time
    }

    private fun frame(ns: Long, now: Long, axes: DoubleArray) {
        val time = ns / 1_000_000
        if (ring.size == FallClassifier.window) ring.removeFirst()
        ring.addLast(if (axes.size == 3) axes else axes.copyOf(3))
        if (trace) {
            if (frames > 0) detail.append(',')
            detail.append("[$time,$now,${axes[0]},${axes[1]},${axes[2]},")
            detail.append(if (axes.size == 3) "null" else axes.copyOfRange(3,6).contentToString())
        }
        frames++
        if (ring.size == FallClassifier.window) {
            windows++
            val samples = ring.toList()
            val nn = FallClassifier.classify(samples)
            val classic = FallClassifier.classify(samples, false)
            neural.score(time, now, nn.score)
            rule.score(time, now, classic.score)
            val f = nn.features
            // Diagnostic only. Neither decision uses this copy of the candidate gate.
            val gate = f[1] >= 2 && (f[0] >= 0.22 || f[4] >= 35) ||
                f[1] >= 1.55 && f[4] >= 50 && f[5] <= 0.08
            if (gate) candidates++
            if (trace) detail.append(",${nn.score},${classic.score},$gate,${f.contentToString()}")
            for ((model, axis) in checks) {
                // Review only windows eligible at one of the three operating points.
                val reason = if (nn.score < thresholds.first()) null
                             else Review.reason(samples, f, axis)
                if (reason == Review.PASS) model.score(time, now, nn.score)
                if (trace && axis == null) detail.append(",$reason")
                if (phase != null) {
                    val checked = if (reason == Review.PASS) Review.phase(samples, f) else reason
                    if (checked == Review.PASS) phase.score(time, now, nn.score)
                    if (trace) detail.append(",$checked")
                }
            }
        }
        if (trace) detail.append(']')
    }

    fun summary(): String {
        val data = if (trace) ""","frames":[$detail]""" else ""
        val models = (listOfNotNull(neural, rule, phase) + checks.keys).joinToString(",") { it.summary() }
        return """{"version":${FallModelWeights.version},"windows":$windows,"candidates":$candidates,"dropped":$skipped,"resets":$resets,"delay_ms":$maxDelay,"duration_ms":${last / 1_000_000},$models$data}"""
    }
}

fun main(args: Array<String>) {
    if ("--demo" in args) return demoCheck()
    if ("--weights" in args) {
        with(FallModelWeights) {
            println("""{"mean":${mean.contentToString()},"std":${std.contentToString()},"w1":${w1.contentDeepToString()},"b1":${b1.contentToString()},"w2":${w2.contentToString()},"b2":$b2}""")
        }
        return
    }
    val writer = System.out.bufferedWriter()
    generateSequence(::readlnOrNull).forEach { path ->
        val replay = Replay("--trace" in args, "--review" in args, "--phase" in args)
        File(path).forEachLine { replay.accept(it) }
        writer.appendLine(replay.summary())
    }
    writer.flush()
}

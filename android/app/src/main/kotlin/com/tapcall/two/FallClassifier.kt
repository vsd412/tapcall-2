package com.tapcall.two

import kotlin.math.*

// Version 2 Colab-trained MLP (UMAFall + SisFall + synthetic phone drops, 50 Hz accel-only).
// W1[hidden][feature]; transpose a Keras Dense kernel.
object FallModelWeights {
 const val version = 2
 val mean = doubleArrayOf(0.6881997507672926, 3.9337841767381785, 2.3487926671392256, 1.8895263156572422, 36.832066118921524, 0.6639347800085624, 0.4502401577898839, 0.43520846572268296)
 val std = doubleArrayOf(0.1839339417666008, 1.829673976806809, 2.719420533786111, 1.450050787671553, 42.16798547138592, 0.8496746730242732, 0.6035645679891529, 0.45871252464419976)
 val w1 = arrayOf(
        doubleArrayOf(-0.48229387402534485, -0.3651777505874634, -0.7746649384498596, -0.17665529251098633, -1.4826066493988037, -1.021700382232666, -0.013578973710536957, -0.8838382363319397),
        doubleArrayOf(-0.23509001731872559, 0.5057657957077026, 0.34672224521636963, -0.428031861782074, 0.14901040494441986, -0.10664203017950058, 0.014908534474670887, -0.354905903339386),
        doubleArrayOf(-0.20735576748847961, 0.5508388876914978, 0.2709082365036011, -0.39912503957748413, -0.09395046532154083, -0.21134282648563385, 0.011609953828155994, -0.1978360414505005),
        doubleArrayOf(-0.7122769951820374, -0.20379413664340973, 1.1167491674423218, -0.2139274626970291, 0.41430148482322693, -1.3344721794128418, -0.7305006980895996, -0.5130780935287476),
        doubleArrayOf(-0.126552015542984, 0.7674334049224854, 1.1451255083084106, -0.9786586165428162, 0.7058845162391663, -0.46987515687942505, 0.008951093070209026, -0.901537299156189),
        doubleArrayOf(-1.4445562362670898, -0.9353043437004089, -0.519963264465332, -1.37741219997406, -0.22490017116069794, 1.3926422595977783, 1.0312104225158691, 0.5308282971382141),
        doubleArrayOf(-0.6335281133651733, 0.2176285684108734, 0.9516736268997192, -0.47811681032180786, 0.3103249669075012, -1.284801959991455, -0.8017918467521667, -0.4310690462589264),
        doubleArrayOf(-0.11592452973127365, 0.8012409210205078, 0.3715931475162506, 0.6468716263771057, -1.6380149126052856, -0.4622644782066345, -0.4115200340747833, -0.9382359385490417),
 )
 val b1 = doubleArrayOf(1.1668903827667236, 1.2715531587600708, 1.1989891529083252, 0.16323111951351166, 1.9307667016983032, 0.24511843919754028, 0.39470672607421875, 1.51054048538208)
 val w2 = doubleArrayOf(-1.6522634029388428, 0.9513366222381592, 0.688356876373291, 1.2845993041992188, 1.2403074502944946, -1.592555284500122, 0.8488682508468628, -1.4025256633758545)
 const val b2 = -1.154116153717041
}

object FallClassifier {
    const val window = 150
    data class Reading(val score: Double, val features: DoubleArray)
    // Keep operation order identical to Dart. Platform acos/exp can differ by one ulp.
    private fun angle(cosine: Double): Double {
        val c = cosine.coerceIn(-1.0, 1.0)
        var t = sqrt((1 - abs(c)) / (1 + abs(c)))
        repeat(3) { t /= 1 + sqrt(1 + t * t) }
        val square = t * t
        var series = 0.0
        for (i in 10 downTo 0) series = (if (i%2 == 0) 1.0 else -1.0) / (2 * i + 1) + square * series
        val degrees = 16 * t * series * 180 / PI
        return if (c<0) 180 - degrees else degrees
    }

    private fun sigmoid(value: Double): Double {
        val x = -abs(value)
        if (x < -745) return if (value<0) 0.0 else 1.0
        val ln2 = 0.6931471805599453
        val k = floor(x / ln2 + 0.5).toInt()
        val r = x - k * ln2
        var sum = 1.0
        for (i in 15 downTo 1) sum = 1 + r * sum / i
        val e = sum * Math.scalb(1.0, k)
        return if (value<0) e / (1 + e) else 1 / (1 + e)
    }

    fun classify(samples: List<DoubleArray>, useNeural: Boolean = true): Reading {
        val invalid = Reading(0.0, DoubleArray(8))
        if (samples.size != window || samples.any { it.size != 3 }) return invalid
        fun sq(x: Double) = x * x
        fun norm(a: DoubleArray) = sqrt(sq(a[0]) + sq(a[1]) + sq(a[2]))
        val g = samples.map(::norm)
        if (g.any { !it.isFinite() }) return invalid
        val p = (25..100).maxBy { g[it] }
        fun mean(range: IntRange) = DoubleArray(3) { axis -> range.sumOf { samples[it][axis] } / range.count() }
        val a = mean(0..24)
        val b = mean(110..149)
        val n = norm(a)
        val m = norm(b)
        if (n == 0.0 || m == 0.0) return invalid
        val dot = a.indices.sumOf { a[it] * b[it] }
        val impact = p - 5..p + 5
        val f = doubleArrayOf(
            (1 - (p - 25..p).minOf { g[it] }).coerceIn(0.0, 1.0), g[p],
            impact.sumOf { sq(g[it] - 1) } / 11, impact.maxOf { abs(g[it] - g[it - 1]) },
            angle(dot / (n * m)),
            (110..149).sumOf { i -> b.indices.sumOf { sq(samples[i][it] - b[it]) } } / 40,
            (0..24).sumOf { sq(g[it] - 1) } / 25, abs(b.indices.sumOf { b[it] * (a[it] / n) }-n))
        if (!useNeural) {
            val score = if (f[1] < 1.8) {
                ((f[1] - 1.0) / 1.6).coerceIn(0.0, 0.35)
            } else {
                val impactTerm = ((f[1] - 1.8) / 1.8).coerceIn(0.0, 1.0)
                val unloadTerm = (f[0] / 0.45).coerceIn(0.0, 1.0)
                val tiltTerm = (f[4] / 60.0).coerceIn(0.0, 1.0)
                (0.50 * impactTerm + 0.25 * unloadTerm + 0.25 * tiltTerm).coerceIn(0.0, 1.0)
            }
            return Reading(score, f)
        }
        if (!(f[1] >= 2 && (f[0] >= 0.22 || f[4] >= 35) || f[1] >= 1.55 && f[4] >= 50 && f[5] <= 0.08)) return Reading(0.0, f)
        return with(FallModelWeights) {
            var logit = b2
            for (h in 0..7) {
                var v = b1[h]
                for (i in 0..7) v += w1[h][i] * ((f[i] - FallModelWeights.mean[i]) / std[i])
                logit += w2[h] * max(0.0, v)
            }
            Reading(sigmoid(logit), f)
        }
    }
}

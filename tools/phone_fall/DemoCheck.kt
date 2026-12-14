package replay

import org.motionstudy.live.LiveDetector
import java.io.File

// Re-run the exact USB engine on normalized files. Only event times leave this process.
internal fun demoCheck() {
    generateSequence(::readlnOrNull).forEach { path ->
        val demo = LiveDetector()
        val hits = mutableListOf<Long>()
        var raw: Long? = null
        var evaluated = 0
        File(path).forEachLine { line ->
            val row = line.split(',')
            val time = row[0].toLong()
            demo.accept(time,time/1_000_000,FloatArray(3) { row[it+2].toFloat() }) { frame ->
                if (frame.reading != null) evaluated++
                if (raw == null && frame.reading != null && frame.reading.score >= demo.threshold)
                    raw = time/1_000_000
                frame.trigger?.let { hits.add(it.at) }
            }
        }
        println("""{"raw":$raw,"hits":$hits,"windows":$evaluated}""")
    }
}

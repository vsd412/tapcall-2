package org.motionstudy.live

import com.tapcall.FallClassifier
import kotlin.math.*
import org.junit.Assert.*
import org.junit.Test

class LiveDetectorTest {
    private val engine = LiveDetector()
    private val frames = mutableListOf<LiveDetector.Frame>()
    private fun sample(ms: Long, xyz: FloatArray) {
        engine.accept(ms * 1_000_000, ms, xyz) { frames.add(it) }
    }

    // Synthetic input only. No recordings or hardware needed.
    private fun movement(start: Long, size: Int = 150) {
        repeat(size) { i ->
            val angle = PI/2 * ((i-85)/10.0).coerceIn(0.0, 1.0)
            val g = 1 + 1.6 * exp(-0.5*((i-90)/4.0).pow(2)) - if (i in 75..82) .65 else 0.0
            sample(start + i*20L, floatArrayOf(0f, (9.80665*g*sin(angle)).toFloat(),
                (9.80665*g*cos(angle)).toFloat()))
        }
    }

    @Test fun firstWindowAndEveryFollowingWindowMatchV2() {
        movement(0, 325)
        assertEquals(325, frames.size)
        val axes = frames.map { it.axes }
        frames.forEachIndexed { i, f ->
            assertEquals(i+1L, f.number)
            if (i < 149) {
                assertNull(f.reading)
                assertNull(f.rule)
                assertFalse(f.alert)
                assertTrue(f.wire(true,.8).endsWith(",null,null,null,null]]"))
            } else {
                val window = axes.subList(i-149, i+1)
                val nn = FallClassifier.classify(window)
                assertArrayEquals(nn.features, f.reading!!.features, 0.0)
                assertEquals(nn.score, f.reading.score, 0.0)
                assertEquals(FallClassifier.classify(window,false).score, f.rule!!, 0.0)
                assertEquals(nn.score > 0, f.gate)
            }
        }
        assertTrue(frames[149].reading!!.score > .99)
        assertTrue(frames[149].alert)
        assertEquals(1, frames.count { it.alert })
        assertFalse(frames.last().gate)
    }

    @Test fun cooldownSurvivesSensorGapButNextGuestStartsFresh() {
        movement(0)
        assertEquals(60_000L, frames.last().remainingMs)
        movement(4_000)
        assertEquals(1L, frames[150].number)
        assertNull(frames[150].reading)
        assertTrue(frames.last().gate)
        assertFalse(frames.last().alert)
        assertEquals(56_000L, frames.last().remainingMs)
        movement(60_000)
        assertTrue(frames.last().alert)
        assertEquals(2, frames.last().count)
        engine.reset(.9)
        movement(63_000)
        assertEquals(0L, frames[450].remainingMs)
        assertEquals(0, frames[450].count)
        assertTrue(frames.last().alert)
        assertTrue(frames.last().wire(false,engine.threshold).startsWith("[150,false,0.9,1,60000,"))
        engine.reset()
        assertEquals(.9,engine.threshold,0.0)
    }

    @Test fun interpolationSkipsInvalidAndOutOfOrderInput() {
        sample(0,floatArrayOf(0f,0f,0f))
        sample(0,floatArrayOf(1f,1f,1f))
        sample(5,floatArrayOf(0f,Float.NaN,0f))
        sample(40,floatArrayOf(0f,0f,19.6133f))
        sample(30,floatArrayOf(1f,1f,1f))
        assertEquals(3,frames.size)
        assertEquals(1.0,frames[1].axes[2],1e-6)
        assertEquals(2.0,frames[2].axes[2],1e-6)
        sample(291,floatArrayOf(0f,0f,9.80665f))
        assertEquals(4,frames.size)
        assertEquals(1L,frames.last().number)
    }
}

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
    private fun movement(start: Long, size: Int = 150, flip: Boolean = false) {
        repeat(size) { i ->
            val turn = if (flip) Math.toRadians(150.0)*(((i-31)/7.0).coerceIn(0.0,1.0) -
                ((i-54)/7.0).coerceIn(0.0,1.0)) else 0.0
            val angle = turn + PI/2 * ((i-85)/10.0).coerceIn(0.0, 1.0)
            val g = 1 + 1.6 * exp(-0.5*((i-90)/4.0).pow(2)) - if (i in 75..82) .65 else 0.0
            sample(start + i*20L, floatArrayOf(0f, (9.80665*g*sin(angle)).toFloat(),
                (9.80665*g*cos(angle)).toFloat()))
        }
    }

    @Test fun firstWindowAndEveryFollowingWindowMatchClassifier() {
        movement(0, 325)
        assertEquals(325, frames.size)
        val axes = frames.map { it.axes }
        frames.forEachIndexed { i, f ->
            assertEquals(i+1L, f.number)
            if (i < 149) {
                assertNull(f.reading)
                assertNull(f.rule)
                assertNull(f.trigger)
                assertTrue(f.wire(false,true,1,.8).endsWith(",null,null,null,null]]"))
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
        assertEquals(2980L,frames[149].trigger!!.at)
        assertEquals(1, frames.count { it.trigger != null })
        assertFalse(frames.last().gate)
    }

    @Test fun newImpactIsEligibleImmediately() {
        val peaks = Impacts()
        assertTrue(peaks.accept(80))
        assertFalse(peaks.accept(81))
        peaks.below()
        assertFalse(peaks.accept(81))
        peaks.below()
        assertTrue(peaks.accept(82))
        movement(0)
        engine.threshold = .9
        movement(3000)
        assertEquals(300L,frames.last().number)
        val hits = frames.mapNotNull { it.trigger }
        assertTrue(hits.size >= 2)
        assertTrue(hits.last().at - hits.first().at <= 3000)
        movement(7000)
        assertEquals(1L,frames[300].number)
        assertEquals(9980L,frames.last().trigger!!.at)
        assertTrue(frames.last().wire(false,true,1,engine.threshold)
            .startsWith("[150,false,true,1,0.9,0,[9980,"))
    }

    @Test fun smoothFlipVetoPreservesTheNetworkScore() {
        movement(0,flip=true)
        val f = frames.last()
        assertTrue(f.reading!!.score > .99)
        assertEquals(replay.Review.SMOOTH_FLIP,f.reason)
        assertNull(f.trigger)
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

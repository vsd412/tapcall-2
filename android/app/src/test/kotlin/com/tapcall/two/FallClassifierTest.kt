package com.tapcall.two

import kotlin.math.*
import org.junit.Assert.*
import org.junit.Test

class FallClassifierTest {
    private fun trace(peak: Double, degrees: Double, bounce: Double = 0.0) = List(150) { i ->
        val angle = if (i>65) degrees * PI / 180 else 0.0
        val g = when (i) { in 60..64 -> 0.5; 65 -> peak; in 110..149 -> 1 + if (i%2 == 0) bounce else -bounce; else -> 1.0 }
        doubleArrayOf(g * sin(angle), 0.0, g * cos(angle))
    }

    @Test fun modelContract() {
        assertEquals(2, FallModelWeights.version)
        assertEquals(150, FallClassifier.window)
        val exactRef = List(150) { i ->
            doubleArrayOf(
                if (i > 65) 1.0 else 0.0,
                0.0,
                when {
                    i > 65 -> 0.0
                    i == 65 -> 2.0
                    i >= 60 -> 0.5
                    else -> 1.0
                }
            )
        }
        val ref = FallClassifier.classify(exactRef)
        assertEquals(4603351004776600650L, ref.score.toBits())
        assertArrayEquals(doubleArrayOf(0.5, 2.0, 2.25 / 11, 1.5, 90.0, 0.0, 0.0, 1.0), ref.features, 1e-12)
        assertTrue(FallClassifier.classify(trace(3.2, 70.0)).score >= 0.90)
        assertTrue(FallClassifier.classify(trace(3.8, 90.0)).score >= 0.95)
    }

    @Test fun activitiesAndSpikes() {
        for (angle in listOf(0.0, 50.0)) {
            val activity = List(150) {i -> val g = 1 + 0.25 * sin(i * 0.4); val t = angle * min(i / 100.0, 1.0) * PI / 180
                doubleArrayOf(g * sin(t), 0.0, g * cos(t)) }
            assertEquals(0.0, FallClassifier.classify(activity).score, 0.0)
        }
        assertTrue(FallClassifier.classify(trace(3.0, 0.0)).score < 0.05)
        // High post-fall movement (resumed running/walking variance) suppresses NN score,
        // while classic threshold-only mode still triggers because it ignores post-impact stillness.
        assertTrue(FallClassifier.classify(trace(3.2, 70.0, 1.2), useNeural = true).score < 0.45)
        assertTrue(FallClassifier.classify(trace(3.2, 70.0, 1.2), useNeural = false).score >= 0.80)
        // Walking remains low in threshold-only mode as well.
        val walk = List(150) { i -> val g = 1 + 0.22 * sin(i * 0.4); doubleArrayOf(0.0, 0.0, g) }
        assertTrue(FallClassifier.classify(walk, useNeural = false).score < 0.35)
    }
}

package com.tapcall.two

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CallLaunchTest {
    private val number = "85223456789"
    private fun session() = CallLaunchSession(1, "com.whatsapp", number, setOf("Ann"), 0)
    private fun candidate() = session().apply {
        onPause()
        assertTrue(onResume(220, true))
    }

    @Test fun fastBounceDispatchesOnlyOnce() {
        val launch = candidate()
        assertEquals(LaunchPhase.BOUNCE_CANDIDATE, launch.phase)
        assertTrue(launch.confirmBounce(true, true))
        assertEquals(LaunchPhase.CHAT_DISPATCHED, launch.phase)
        assertTrue(launch.fallbackAttempted)
        assertFalse(launch.confirmBounce(true, true))
        launch.onPause()
        assertFalse(launch.onResume(800, true))
    }

    @Test fun dialogOrCallSuppressesBounceBeforeOrDuringCheck() {
        for (observe in listOf(CallLaunchSession::onDialogSeen, CallLaunchSession::onCallSeen)) {
            val early = session()
            early.onPause()
            observe(early)
            assertFalse(early.onResume(200, true))
            val late = candidate()
            observe(late)
            assertFalse(late.confirmBounce(true, true))
        }
    }

    @Test fun requiresPauseFastResumeAccessibilityAndStableFocus() {
        assertFalse(session().onResume(100, true))
        assertFalse(session().apply { onPause() }.onResume(1801, true))
        assertTrue(session().apply { onPause() }.onResume(1800, true))
        assertFalse(session().apply { onPause() }.onResume(100, false))
        assertFalse(candidate().confirmBounce(true, false))
        assertFalse(candidate().confirmBounce(false, true))
        assertFalse(candidate().apply { onPause() }.confirmBounce(true, true))
        assertFalse(candidate().apply { cancel() }.confirmBounce(true, true))
    }

    @Test fun repeatedBouncesRouteOnlyThisNumberForTenMinutes() {
        val cache = BounceCache()
        cache.record(number, 0)
        assertFalse(cache.preferChat(number, 100, true))
        cache.record(number, 2000)
        assertTrue(cache.preferChat(number, 3000, true))
        assertFalse(cache.preferChat(number, 3000, false))
        assertFalse(cache.preferChat("85223456788", 3000, true))
        assertFalse(cache.preferChat(number, 602000, true))
    }

    @Test fun requiresFullTitleOrInternationalNumberWithoutConflict() {
        fun matches(vararg header: String) = chatRecipient(header.toList(), number, setOf("Ann", "媽"))
        assertTrue(matches("ANN", "online"))
        assertTrue(matches("媽"))
        assertTrue(matches("+852 2345-6789"))
        assertFalse(matches("Joanne"))
        assertFalse(matches("Ann Lee"))
        assertFalse(matches("媽媽"))
        assertFalse(matches("Other"))
        assertFalse(matches("Ann", "+852 2345 6788"))
        assertFalse(matches("+852 2345 6789", "+852 2345 6788"))
    }

    @Test fun requiresOneTrilingualVideoControl() {
        for (label in listOf("视频通话", "发起视频通话", "视频", "視像通話", "視訊通話", "Video call", "Video")) {
            assertEquals(1, chatVideoIndex(listOf(listOf("Voice call"), listOf(label))))
        }
        for (label in listOf("语音", "語音", "Voice call", "Audio call", "Send video", "Video message")) {
            assertNull(chatVideoIndex(listOf(listOf(label))))
        }
        assertNull(chatVideoIndex(listOf(listOf("Video", "Audio call"))))
        assertNull(chatVideoIndex(listOf(listOf("Video"), listOf("視像通話"))))
    }
}

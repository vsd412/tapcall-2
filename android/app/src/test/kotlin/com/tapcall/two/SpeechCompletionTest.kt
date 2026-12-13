package com.tapcall.two

import org.junit.Assert.assertEquals
import org.junit.Test

class SpeechCompletionTest {
    @Test fun replacedSpeechAndLateCallbacksCannotDismissTheNextReply() {
        val completion = SpeechCompletion()
        val results = mutableListOf<Boolean>()
        completion.track("one") { results.add(it) }
        completion.track("two") { results.add(it) }
        completion.finish("one", true)
        completion.finish("one", false)
        assertEquals(listOf(false), results)
        completion.finish("two", true)
        completion.finish("two", true)
        completion.cancel()
        assertEquals(listOf(false, true), results)
    }

    @Test fun stopAndErrorReleasePendingRepliesOnce() {
        val completion = SpeechCompletion()
        val results = mutableListOf<Boolean>()
        completion.track("stopped") { results.add(it) }
        completion.cancel()
        completion.finish("stopped", true)
        completion.track("failed") { results.add(it) }
        completion.finish("failed", false)
        completion.finish("failed", true)
        assertEquals(listOf(false, false), results)
    }
}

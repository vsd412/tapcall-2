package com.tapcall.two

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReliabilityTest {
    @Test fun freshCacheUsesElapsedTimeAndIncludesFiveMinuteBoundary() {
        val now = 600_000_000_000L
        assertTrue(freshSosFix(now, now))
        assertTrue(freshSosFix(now, now - 300_000_000_000L))
        assertFalse(freshSosFix(now, now - 300_000_000_001L))
        assertFalse(freshSosFix(now, now + 1))
        assertFalse(freshSosFix(now, 0))
    }

    @Test fun smsFailureUnlocksOnlyItsOwnAttempt() {
        val gate = SmsCooldown()
        assertTrue(gate.reserve("family", "first", 0))
        assertFalse(gate.reserve("family", "duplicate", 40_000))
        gate.failed("first")
        assertTrue(gate.reserve("family", "retry", 40_001))
        gate.submitted("family", "retry", 40_002)
        gate.failed("first")
        assertFalse(gate.reserve("family", "duplicate", 70_001))
        assertTrue(gate.reserve("family", "next", 70_002))
        gate.submitted("family", "next", 70_003)
        gate.failed("next")
        assertTrue(gate.reserve("family", "after carrier error", 70_004))
    }

    @Test fun sameDisplayNameCannotAuthorizeVideo() {
        val recipient = "85223456789"
        assertFalse(matchesRecipient(listOf("Family"), recipient))
        assertFalse(matchesRecipient(listOf("Family", "+852 9999 9999"), recipient))
        assertFalse(matchesRecipient(listOf(recipient, "+852 9999 9999"), recipient))
        assertTrue(matchesRecipient(listOf("Family", "+852 2345 6789"), recipient))
    }

    @Test fun incomingCallRequiresBothActionsFromThePostingWhatsAppClient() {
        for (owner in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            assertTrue(ownedIncomingActions(owner, owner, owner))
            assertFalse(ownedIncomingActions(owner, owner, "another.app"))
            assertFalse(ownedIncomingActions(owner, null, owner))
        }
        assertFalse(ownedIncomingActions("another.app", "another.app", "another.app"))
    }
}

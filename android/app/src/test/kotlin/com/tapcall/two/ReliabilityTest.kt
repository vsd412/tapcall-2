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

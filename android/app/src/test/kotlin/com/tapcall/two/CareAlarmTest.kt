package com.tapcall.two

import org.junit.Assert.assertEquals
import org.junit.Test

class CareAlarmTest {
    @Test fun carrierResponseControlsAlertResult() {
        assertEquals("pending", careResult(1, 0, 1))
        assertEquals("pending", careResult(2, 1, 1))
        assertEquals("failed", careResult(1, 0, 0))
        assertEquals("partial", careResult(2, 1, 0))
        assertEquals("submitted", careResult(2, 2, 0))
    }

    @Test fun timeoutSurvivesLateDeliveryAndDeduplicates() {
        assertEquals(CareAction.SCHEDULE, careAction(99, 100, 10, 0))
        assertEquals(CareAction.ALERT, careAction(100, 100, 10, 0))
        assertEquals(CareAction.ALERT, careAction(140, 100, 10, 0))
        assertEquals(CareAction.CANCEL, careAction(140, 100, 10, 10))
        assertEquals(CareAction.SCHEDULE, careAction(140, 200, 110, 10))
        assertEquals(CareAction.CANCEL, careAction(140, 0, 0, 10))
    }

    @Test fun targetsAreUniqueValidInternationalNumbers() {
        assertEquals(listOf("85212345678", "85223456789"),
            careTargets(listOf("0", "85212345678", "85223456789", "85212345678", "bad")))
    }
}

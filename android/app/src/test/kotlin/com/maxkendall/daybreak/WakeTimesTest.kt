package com.maxkendall.daybreak

import java.time.Instant
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WakeTimesTest {
    private fun time(iso: String) = Instant.parse(iso).toEpochMilli()
    private val zone = ZoneId.of("America/New_York")

    @Test fun dstGapRingsAtFirstValidMinute() {
        val next = nextWeekly(time("2026-03-08T05:01:00Z"), setOf(7), 2, 30, zone)
        assertEquals(time("2026-03-08T07:00:00Z"), next)
    }

    @Test fun overlapRingsOnlyOnceAtEarlierOffset() {
        val before = time("2026-11-01T04:45:00Z")
        val first = nextWeekly(before, setOf(7), 1, 30, zone)
        assertEquals(time("2026-11-01T05:30:00Z"), first)
        assertEquals(time("2026-11-08T06:30:00Z"), nextWeekly(first, setOf(7), 1, 30, zone))
    }

    @Test fun fridaySkipsToNextWorkday() {
        val friday = time("2026-05-01T11:00:00Z")
        val next = nextWeekly(friday, (1..5).toSet(), 7, 0, zone)
        assertEquals(time("2026-05-04T11:00:00Z"), next)
    }

    @Test fun snoozeDoesNotDuplicateOrPrecedeNearBackup() {
        val now = time("2026-05-01T11:00:00Z")
        assertFalse(mergeBackup(now, 5, null))
        assertTrue(mergeBackup(now, 5, now + 5 * MINUTE))
        assertTrue(mergeBackup(now, 10, now + 5 * MINUTE))
        assertFalse(mergeBackup(now, 1, now + 5 * MINUTE))
    }
}

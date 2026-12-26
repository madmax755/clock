package com.maxkendall.daybreak

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class AlarmEntryTest {
    private val rule = mapOf(
        "id" to "test-id", "revision" to "first-edit",
        "next" to 1_870_000_000_000L, "days" to listOf(1, 2, 3, 4, 5),
        "hour" to 7, "minute" to 0, "snoozeLimit" to 1, "snoozeMinutes" to 5,
        "label" to "A private appointment", "travel" to true, "challenge" to true,
        "quietSeconds" to 30, "backup" to true, "kind" to "alarm",
        "target" to "A tag that should never be copied to native alarms",
    )

    @Test fun deviceProtectedSnapshotExcludesPrivateFields() {
        val primary = AlarmEntry.primary(rule)
        val persisted = JSONObject(primary.toString())
        assertFalse(persisted.has("label"))
        assertFalse(persisted.has("target"))
        val restored = AlarmEntry(persisted)
        assertEquals("first-edit", restored.revision)
        assertEquals(primary.at, restored.at)
        assertTrue(restored.repeat)
    }

    @Test fun backupUsesTheSameChallengeAndCannotBeSnoozed() {
        val (primary, backup) = AlarmEntry.primary(rule).withBackup()
        assertNotEquals(primary.token, backup.token)
        assertEquals(primary.occurrence, backup.occurrence)
        assertEquals(primary.at + 5 * MINUTE, backup.at)
        val active = primary.ring(null).quiet().silence()
        val again = backup.ring(active)
        assertFalse(again.silent)
        assertFalse(again.canSnooze)
        assertTrue(again.isBackup)
        assertEquals(active.occurrence, again.occurrence)
        assertTrue(again.quietUntil < System.currentTimeMillis())
    }

    @Test fun snoozeConsumesAllowanceAndPersistsChallengeIdentity() {
        val active = AlarmEntry.primary(rule).ring(null)
        val again = active.snooze(active.at + 5 * MINUTE).ring(null)
        assertTrue(active.canSnooze)
        assertFalse(again.canSnooze)
        assertEquals(active.occurrence, again.occurrence)
        assertEquals(1, again.snoozes)
    }

    @Test fun earlyReplacementDoesNotTriggerOriginalAlarmOrRepeatTravel() {
        val original = 1_870_000_000_000L
        val primary = AlarmEntry.primary(rule + mapOf(
            "overrideAt" to original, "next" to original - 3_600_000L,
        ))
        val next = primary.following(primary.at)
        assertTrue(next.at > original)
        assertEquals(0L, next.exception)
        assertEquals(false, next.state()["travel"])
        assertNotEquals(primary.occurrence, next.occurrence)
    }

    @Test fun quietDoesNotRestartOnReentry() {
        val quiet = AlarmEntry.primary(rule).ring(null).quiet()
        assertTrue(quiet.quietUntil > System.currentTimeMillis())
        assertSame(quiet, quiet.quiet())
    }
}

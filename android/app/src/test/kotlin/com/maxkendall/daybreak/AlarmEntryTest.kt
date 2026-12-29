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
        val active = primary.ring(null).mute()
        val again = backup.ring(active)
        assertTrue(again.muteUsed)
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

    @Test fun pendingSnoozeLocksTheAlarmUntilItRingsOrExpires() {
        val (primary, backup) = AlarmEntry.primary(rule).withBackup()
        val active = primary.ring(null)
        val snooze = active.snooze(1_000_000L)
        assertTrue(snooze.locked(999_000L))
        assertTrue(snooze.locked(1_000_000L + 4 * MINUTE))
        assertFalse(snooze.locked(1_000_000L + 5 * MINUTE))
        assertFalse(snooze.ring(null).locked(999_000L))
        // A snooze merged into the backup leaves only the backup pending.
        assertFalse(backup.locked(backup.at - 1))
        assertFalse(backup.isTimer)
        val merged = AlarmEntry(JSONObject(backup.afterSnooze(active).toString()))
        assertTrue(merged.locked(merged.at - 1))
        assertTrue(merged.isTimer)
        assertFalse(primary.locked(primary.at - 1))
        assertFalse(primary.following(primary.at).locked(primary.at))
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

    @Test fun muteIsTimedAndCannotBeResetBySnoozingOrReloading() {
        val (primary, backup) = AlarmEntry.primary(rule + ("muteSeconds" to 30)).withBackup()
        val first = primary.ring(null).mute(1000L)
        assertEquals(31000L, first.quietUntil)
        val restored = AlarmEntry(JSONObject(first.toString()))
        assertSame(restored, restored.mute(40000L))
        assertSame(restored, restored.quiet())
        assertTrue(restored.snooze(90000L).ring(null).muteUsed)
        assertTrue(backup.afterSnooze(restored).ring(null).muteUsed)
        assertFalse(primary.following(primary.at).ring(null).muteUsed)
        val disabled = AlarmEntry.primary(rule + ("muteSeconds" to 0)).ring(null)
        assertSame(disabled, disabled.mute())
    }

    @Test fun fixedAndGradualVolumeUseBoundedSavedLevels() {
        val entry = AlarmEntry.primary(rule + mapOf("volume" to 80, "fadeStart" to 20))
        assertEquals(8, alarmIndex(entry.volume, 10))
        assertEquals(1, alarmIndex(10, 5))
        assertEquals(0.25f, rampGain(entry.fadeStart, entry.volume, 0), 0.001f)
        assertEquals(0.625f, rampGain(20, 80, 15000), 0.001f)
        assertEquals(1f, rampGain(20, 80, 60000), 0.001f)
    }

    @Test fun quietDoesNotRestartOnReentry() {
        val quiet = AlarmEntry.primary(rule).ring(null).quiet()
        assertTrue(quiet.quietUntil > System.currentTimeMillis())
        assertSame(quiet, quiet.quiet())
    }
}

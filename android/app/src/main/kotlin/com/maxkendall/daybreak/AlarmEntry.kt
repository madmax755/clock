package com.maxkendall.daybreak

import org.json.JSONObject
import java.util.UUID

internal enum class Role { PRIMARY, BACKUP, SNOOZE, ACTIVE }

/**
 * Snapshot of one OS registration or one active firing. Only scheduling preferences are
 * in device-protected storage. Labels and all challenge material stay behind normal unlock.
 */
internal class AlarmEntry(private val data: JSONObject) {
    val id: String get() = data.getString("id")
    val occurrence: String get() = data.getString("occurrence")
    val token: String get() = data.getString("token")
    val revision: String get() = data.optString("revision")
    val role: Role get() = Role.valueOf(data.getString("role"))
    val at: Long get() = data.getLong("next")
    val snoozes: Int get() = data.optInt("snoozes")
    val snoozeMinutes: Int get() = data.getInt("snoozeMinutes")
    val canSnooze: Boolean get() = !isBackup && snoozes < data.optInt("snoozeLimit")
    val repeat: Boolean get() = data.getJSONArray("days").length() > 0
    val challenge: Boolean get() = data.optBoolean("challenge") || data.optBoolean("travel")
    val muteUsed get() = data.optBoolean("muteUsed")
    val muteSeconds get() = data.optInt("muteSeconds", 60).coerceIn(0, 120)
    val volume get() = data.optInt("volume", 70).coerceIn(10, 100)
    val fadeStart get() = data.optInt("fadeStart", 20).coerceIn(10, volume)
    val quietUntil: Long get() = data.optLong("quietUntil")
    val quietSeconds: Int get() = data.optInt("quietSeconds")
    val sound: String get() = data.getString("sound")
    val fade: Boolean get() = data.optBoolean("fade")
    val pattern: String get() = data.optString("vibrationPattern", "double")
    val vibrate: Boolean get() = data.optBoolean("vibrate")
    val isBackup: Boolean get() = data.optBoolean("backupRing")
    val exception: Long get() = data.optLong("overrideAt")
    val elapsedAt: Long get() = data.optLong("elapsedAt")
    /** Waiting to ring again. A snooze near the backup leaves only the backup registered. */
    private val snoozed get() = role == Role.SNOOZE || (role == Role.BACKUP && snoozes > 0)
    val isTimer: Boolean get() = data.optString("kind") != "alarm" || snoozed

    /** Expires with the restore window so a lost registration can never lock an alarm for good. */
    fun locked(now: Long) = snoozed && at > now - 5 * MINUTE

    override fun toString(): String = data.toString()

    fun state() = mapOf(
        "id" to id, "occurrence" to occurrence, "snoozes" to snoozes,
        "quietUntil" to quietUntil.takeIf { it > 0 }, "muteUsed" to muteUsed,
        "travel" to data.optBoolean("travel"), "backup" to isBackup,
    )

    private fun copy(update: JSONObject.() -> Unit) =
        AlarmEntry(JSONObject(toString()).apply(update))

    private fun registration(role: Role, time: Long) = copy {
        put("role", role.name)
        put("token", UUID.randomUUID().toString())
        put("next", time)
    }

    fun withBackup(): List<AlarmEntry> {
        if (!challenge || !data.optBoolean("backup")) return listOf(this)
        return listOf(this, registration(Role.BACKUP, at + 5 * MINUTE))
    }

    fun following(now: Long, consume: Boolean = true): AlarmEntry {
        val days = data.getJSONArray("days")
        val next = nextWeekly(
            maxOf(now, exception),
            (0 until days.length()).map { days.getInt(it) }.toSet(),
            data.getInt("hour"), data.getInt("minute"),
        )
        return copy {
            put("occurrence", UUID.randomUUID().toString())
            if (consume) {
                remove("overrideAt")
                put("travel", false)
            }
        }.registration(Role.PRIMARY, next)
    }

    fun reschedule(time: Long) = registration(role, time)
    fun timed(elapsedAt: Long) = copy { put("elapsedAt", elapsedAt) }

    fun ring(previous: AlarmEntry?) = registration(Role.ACTIVE, System.currentTimeMillis()).copy {
        put("snoozes", previous?.snoozes ?: snoozes)
        put("backupRing", role == Role.BACKUP || isBackup)
        remove("silent")
        if (previous?.muteUsed == true) put("muteUsed", true)
        // An already consumed quiet period must not silence a fresh backup.
        if ((previous?.quietUntil ?: 0) > 0) put("quietUntil", 1L)
    }

    fun snooze(time: Long) = registration(Role.SNOOZE, time).copy {
        put("snoozes", snoozes + 1)
        remove("silent")
        if (quietUntil > 0) put("quietUntil", 1L)
    }

    fun afterSnooze(active: AlarmEntry) = copy {
        put("snoozes", active.snoozes + 1)
        if (active.muteUsed) put("muteUsed", true)
        if (active.quietUntil > 0) put("quietUntil", 1L)
    }
    fun quiet() = if (quietUntil != 0L || quietSeconds <= 0) this else copy {
        put("quietUntil", System.currentTimeMillis() + quietSeconds * 1000L)
    }
    fun mute(now: Long = System.currentTimeMillis()): AlarmEntry {
        if (!challenge || muteUsed || muteSeconds == 0 || quietUntil > now) return this
        return copy {
            put("muteUsed", true)
            put("quietUntil", now + muteSeconds * 1000L)
        }
    }

    companion object {
        fun primary(rule: Map<*, *>): AlarmEntry {
            val fields = listOf(
                "revision", "id", "next", "days", "hour", "minute", "overrideAt", "travel",
                "challenge", "quietSeconds", "backup", "snoozeMinutes", "snoozeLimit",
                "sound", "vibrate", "vibrationPattern", "fade", "kind", "volume", "fadeStart", "muteSeconds",
            )
            val data = JSONObject(fields.associateWith { rule[it] })
            data.put("occurrence", UUID.randomUUID().toString())
            return AlarmEntry(data).registration(Role.PRIMARY, data.getLong("next"))
        }
    }
}

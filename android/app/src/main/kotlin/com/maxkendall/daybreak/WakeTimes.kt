package com.maxkendall.daybreak

import java.time.Instant
import java.time.ZoneId

/** Local weekly alarms ring once in an overlap, or at the first valid minute after a DST gap. */
internal fun nextWeekly(
    after: Long,
    weekdays: Set<Int>,
    hour: Int,
    minute: Int,
    zone: ZoneId = ZoneId.systemDefault(),
): Long {
    require(weekdays.isNotEmpty() && weekdays.all { it in 1..7 })
    val today = Instant.ofEpochMilli(after).atZone(zone).toLocalDate()
    for (offset in 0L..7L) {
        val date = today.plusDays(offset)
        if (date.dayOfWeek.value !in weekdays) continue
        val wallTime = date.atTime(hour, minute)
        val transition = zone.rules.getTransition(wallTime)
        val instant = if (transition?.isGap == true) {
            transition.instant
        } else {
            wallTime.atZone(zone).withEarlierOffsetAtOverlap().toInstant()
        }
        if (instant.toEpochMilli() > after) return instant.toEpochMilli()
    }
    error("No upcoming weekday")
}

internal const val MINUTE = 60_000L

/** Never ring twice for snooze and backup. A snooze near the backup time consumes it. */
internal fun mergeBackup(now: Long, minutes: Int, backup: Long?): Boolean =
    backup != null && backup <= now + minutes * MINUTE + 30_000L

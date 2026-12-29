package com.maxkendall.daybreak

import android.app.ActivityManager
import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.os.UserManager
import android.util.Log
import org.json.JSONObject

/** All callers (platform channel, receivers and service) run on the app's main thread. */
internal class AlarmStore(private val context: Context) {
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notices = context.getSystemService(NotificationManager::class.java)
    private val prefs = context.createDeviceProtectedStorageContext()
        .getSharedPreferences("registrations-v1", Context.MODE_PRIVATE)
    private val labels get() = context.getSharedPreferences("labels-v1", Context.MODE_PRIVATE)
    private val entries: List<AlarmEntry> get() = prefs.all.values.map { AlarmEntry(JSONObject(it as String)) }
    val active get() = entries.filter { it.role == Role.ACTIVE }.sortedBy { it.at }
    val authorized get() = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
    val notifications get() = notices.areNotificationsEnabled() &&
        notices.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    val fullScreen get() = (Build.VERSION.SDK_INT < 34 || notices.canUseFullScreenIntent()) &&
        (notices.getNotificationChannel(CHANNEL)?.importance ?: NotificationManager.IMPORTANCE_HIGH) >=
        NotificationManager.IMPORTANCE_HIGH && notifications

    fun label(entry: AlarmEntry): String =
        if (context.getSystemService(UserManager::class.java).isUserUnlocked) {
            labels.getString(entry.id, "").orEmpty().ifBlank { "Daybreak" }
        } else "Daybreak"

    fun status(): Map<String, Any> {
        val records = entries
        val nextTimes = records.filter {
            it.role != Role.ACTIVE && authorized && operation(it, false) != null
        }.groupBy { it.id }.mapValues { (_, queue) -> queue.minOf { it.at } }
        val audio = context.getSystemService(AudioManager::class.java)
        return mapOf(
            "authorized" to authorized, "notifications" to notifications, "fullScreen" to fullScreen,
            "audible" to (audio.getStreamVolume(AudioManager.STREAM_ALARM) > 0 &&
                !audio.isStreamMute(AudioManager.STREAM_ALARM)),
            "recovered" to recovery.getBoolean("notice", false),
            "scheduled" to nextTimes.keys.toList(), "nextTimes" to nextTimes,
            "revisions" to records.associate { it.id to it.revision },
            "active" to active.map { it.state() },
            "snoozed" to records.filter { it.locked(System.currentTimeMillis()) }.map { it.id }.distinct(),
        )
    }

    private fun operation(entry: AlarmEntry, create: Boolean): PendingIntent? {
        val intent = Intent(context, AlarmReceiver::class.java)
            .setData(Uri.parse("daybreak://ring/${entry.token}"))
        val flags = PendingIntent.FLAG_IMMUTABLE or if (create) 0 else PendingIntent.FLAG_NO_CREATE
        return PendingIntent.getBroadcast(context, 0, intent, flags)
    }

    private fun register(entry: AlarmEntry) {
        check(authorized) { "Allow Alarms & reminders in Android settings." }
        val show = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        val operation = checkNotNull(operation(entry, true))
        try {
            alarms.setAlarmClock(AlarmManager.AlarmClockInfo(entry.at, show), operation)
        } catch (e: RuntimeException) {
            operation.cancel()
            throw e
        }
    }

    private fun revoke(entry: AlarmEntry) {
        if (entry.role == Role.ACTIVE) return
        operation(entry, false)?.let {
            alarms.cancel(it)
            it.cancel()
        }
    }

    /** Stage new registrations before retiring old ones. Their unique tokens fence stale broadcasts. */
    private fun replace(remove: List<AlarmEntry>, add: List<AlarmEntry>) {
        val retained = add.map { it.token }.intersect(remove.map { it.token }.toSet())
        val staged = add.filter { it.role != Role.ACTIVE && it.token !in retained }
        try {
            staged.forEach(::register)
            val edit = prefs.edit()
            remove.forEach { edit.remove(it.token) }
            add.forEach { edit.putString(it.token, it.toString()) }
            check(edit.commit()) { "Could not save the alarm on this device." }
        } catch (e: Exception) {
            staged.forEach(::revoke)
            // SharedPreferences may have changed in memory even on disk failure.
            val rollback = prefs.edit()
            add.forEach { rollback.remove(it.token) }
            remove.forEach { rollback.putString(it.token, it.toString()) }
            rollback.commit()
            throw e
        }
        remove.filterNot { it.token in retained }.forEach(::revoke)
    }

    /** Snoozing must not open a way around the wake-up task. */
    private fun checkUnlocked(entries: List<AlarmEntry>) {
        check(entries.none { it.role == Role.ACTIVE }) { "Finish the ringing alarm before changing it." }
        val now = System.currentTimeMillis()
        check(entries.none { it.locked(now) }) {
            "This alarm is snoozed. Finish it when it rings again before changing it."
        }
    }

    fun schedule(rule: Map<*, *>) {
        check(notifications) { "Allow alarm notifications in Android settings." }
        val primary = AlarmEntry.primary(rule)
        check(primary.at > System.currentTimeMillis()) { "Choose a time in the future." }
        val previous = entries.filter { it.id == primary.id }
        checkUnlocked(previous)
        val newEntry = if (primary.isTimer) {
            primary.timed(SystemClock.elapsedRealtime() + primary.at - System.currentTimeMillis())
        } else primary
        replace(previous, newEntry.withBackup())
        labels.edit().putString(primary.id, rule["label"] as? String).apply()
    }

    fun cancel(id: String) {
        val previous = entries.filter { it.id == id }
        checkUnlocked(previous)
        replace(previous, emptyList())
        labels.edit().remove(id).apply()
        refresh()
    }

    fun fire(token: String) {
        val current = entries
        val incoming = current.firstOrNull { it.token == token && it.role != Role.ACTIVE } ?: return
        val same = current.filter { it.occurrence == incoming.occurrence }
        val previous = same.firstOrNull { it.role == Role.ACTIVE }
        val remove = same.filter { it.token == token || it.role == Role.ACTIVE ||
            (incoming.role == Role.BACKUP && it.role == Role.SNOOZE) }
        // Persist and ring even if we hit an OS scheduling limit on the *next* repeat.
        replace(remove, listOf(incoming.ring(previous)))
        refresh()
        if (incoming.role == Role.PRIMARY && incoming.repeat) {
            val future = incoming.following(maxOf(System.currentTimeMillis(), incoming.at)).withBackup()
            runCatching { replace(emptyList(), future) }.onFailure {
                Log.e("Daybreak", "Next repeat needs recovery", it)
                val edit = prefs.edit()
                future.forEach { item -> edit.putString(item.token, item.toString()) }
                edit.commit()
            }
        }
    }

    fun action(id: String, occurrence: String, action: String) {
        val same = entries.filter { it.id == id && it.occurrence == occurrence }
        val item = same.firstOrNull { it.role == Role.ACTIVE } ?: return
        when (action) {
            "finish" -> replace(same, emptyList())
            "snooze" -> {
                check(item.canSnooze) { "No snoozes left." }
                val now = System.currentTimeMillis()
                val backup = same.firstOrNull { it.role == Role.BACKUP }
                val keep = mutableListOf<AlarmEntry>()
                // Track elapsed time so moving the phone's clock can't drop or postpone the next ring.
                if (backup != null) {
                    keep.add(backup.afterSnooze(item).timed(SystemClock.elapsedRealtime() + backup.at - now))
                }
                if (!mergeBackup(now, item.snoozeMinutes, backup?.at)) {
                    val delay = item.snoozeMinutes * MINUTE
                    keep.add(item.snooze(now + delay).timed(SystemClock.elapsedRealtime() + delay))
                }
                // Retain the existing registration even if the user hits snooze just before backup.
                replace(same, keep)
            }
            "quiet" -> replace(listOf(item), listOf(item.quiet()))
            "silence" -> replace(listOf(item), listOf(item.mute()))
            else -> error("Unknown alarm action")
        }
        refresh()
    }

    private fun refresh() {
        val service = Intent(context, RingService::class.java)
        if (active.isEmpty()) context.stopService(service) else {
            runCatching { context.startForegroundService(service) }
                .onFailure { Log.e("Daybreak", "Could not start ringing service", it) }
        }
        notifyChange()
    }

    private val recovery by lazy {
        context.getSharedPreferences("recovery-v1", Context.MODE_PRIVATE)
    }

    fun acknowledgeRecovery() {
        recovery.edit().remove("notice").apply()
    }

    // Only repair on a normal app launch or a system restore event. A stopped
    // package must stay stopped until the user launches it again.
    fun onOpen() {
        if (!checkedLaunch && Build.VERSION.SDK_INT >= 35) {
            val stopped = runCatching {
                context.getSystemService(ActivityManager::class.java)
                    .getHistoricalProcessStartReasons(1)
                    .firstOrNull { it.pid == android.os.Process.myPid() }?.wasForceStopped()
            }.getOrNull()
            if (stopped != null) checkedLaunch = true
            if (stopped == true && (prefs.all.isNotEmpty() || recovery.contains("opened"))) {
                recovery.edit().putBoolean("notice", true).apply()
            }
            recovery.edit().putBoolean("opened", true).apply()
        }
        restore(null)
    }

    /** Re-arm from device-protected snapshots even before the first unlock. */
    fun restore(reason: String?) {
        if (!authorized) return
        val now = System.currentTimeMillis()
        val clockChange = reason == Intent.ACTION_TIME_CHANGED || reason == Intent.ACTION_TIMEZONE_CHANGED
        val pending = entries.filter { it.role != Role.ACTIVE }
        pending.groupBy { it.occurrence }.values.forEach { group ->
            runCatching {
                val first = group.minBy { it.at }
                when {
                    first.role == Role.PRIMARY && first.repeat &&
                        ((clockChange && first.exception == 0L) || first.at < now - 5 * MINUTE) -> {
                        replace(group, first.following(now, consume = first.at < now).withBackup())
                    }
                    first.isTimer && first.elapsedAt > 0 && reason == Intent.ACTION_TIME_CHANGED -> {
                        val at = now + (first.elapsedAt - SystemClock.elapsedRealtime()).coerceAtLeast(1)
                        replace(group, group.map { it.reschedule(it.at + at - first.at) })
                    }
                    first.isTimer && first.elapsedAt > 0 && reason == Intent.ACTION_LOCKED_BOOT_COMPLETED &&
                        first.at >= now - 5 * MINUTE -> {
                        // Elapsed time starts at zero after reboot. Rebase the remaining intervals.
                        val edit = prefs.edit()
                        group.filter { it.elapsedAt > 0 }.forEach {
                            val rebased = it.timed(SystemClock.elapsedRealtime() + (it.at - now).coerceAtLeast(1))
                            edit.putString(it.token, rebased.toString())
                        }
                        edit.commit()
                        group.forEach(::register)
                    }
                    first.at < now - 5 * MINUTE -> replace(group, emptyList())
                    else -> group.forEach {
                        // A surviving PendingIntent alone doesn't prove that
                        // AlarmManager retained a future alarm after a stop.
                        if (reason != null || it.at > now || operation(it, false) == null) register(it)
                    }
                }
            }.onFailure { Log.e("Daybreak", "Could not restore alarm", it) }
        }
        if (active.isNotEmpty()) refresh() else if (reason != null) notifyChange()
    }

    companion object {
        private var checkedLaunch = false
        const val CHANNEL = "daybreak.alarms"
        var flutterListener: (() -> Unit)? = null
        var lockListener: (() -> Unit)? = null
        fun notifyChange() {
            flutterListener?.invoke()
            lockListener?.invoke()
        }
    }
}

class RestoreReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AlarmStore(context).restore(intent.action)
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val uri = intent.data ?: return
        val store = AlarmStore(context)
        val token = uri.lastPathSegment ?: return
        if (uri.host == "ring") {
            store.fire(token)
            return
        }
        val entry = store.active.firstOrNull { it.token == token } ?: return
        val action = uri.host ?: return
        if (action == "snooze" && entry.canSnooze || action == "finish" && !entry.challenge) {
            runCatching { store.action(entry.id, entry.occurrence, action) }
                .onFailure { Log.e("Daybreak", "Alarm action requires attention", it) }
        }
    }
}

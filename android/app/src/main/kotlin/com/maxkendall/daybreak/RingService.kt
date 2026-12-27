package com.maxkendall.daybreak

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager

/** The alarm outlives the Flutter engine. Sound resumes after a quiet walk even with the UI closed. */
class RingService : Service() {
    private val audio by lazy { AlarmAudio(this) }
    private val store by lazy { AlarmStore(this) }
    private val handler = Handler(Looper.getMainLooper())
    private var playing: String? = null
    private var showing: String? = null
    private val quietLock by lazy {
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Daybreak:quiet")
    }

    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        update()
        return START_STICKY
    }

    private fun update() {
        val queue = store.active
        val first = queue.firstOrNull()
        if (first == null) {
            stopSelf()
            return
        }
        val now = System.currentTimeMillis()
        val ringing = queue.firstOrNull { it.quietUntil <= now }
        val notice = ringing ?: first
        startForeground(1, notification(notice, ringing == null))
        showing = notice.token
        if (playing != ringing?.token) {
            if (ringing == null) audio.stop()
            else audio.play(ringing.sound, ringing.vibrate, ringing.fade, pattern = ringing.pattern, volume = ringing.volume, fadeStart = ringing.fadeStart)
            playing = ringing?.token
        }
        clearQuietTimer()
        queue.filter { it.quietUntil > now }.minOfOrNull { it.quietUntil }?.let { end ->
            val remaining = (end - now).coerceIn(1L, 120_000L)
            quietLock.acquire(remaining + 2000)
            handler.postDelayed({
                update()
                AlarmStore.notifyChange()
            }, remaining)
        }
    }

    private fun clearQuietTimer() {
        handler.removeCallbacksAndMessages(null)
        if (quietLock.isHeld) quietLock.release()
    }

    override fun onDestroy() {
        clearQuietTimer()
        audio.stop()
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private fun notification(entry: AlarmEntry, quiet: Boolean): Notification {
        val channel = NotificationChannel(
            AlarmStore.CHANNEL, "Ringing alarms", NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            // Playback is owned by the service so it can be faded or temporarily silenced.
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, AlarmActivity::class.java)
                .setData(Uri.parse("daybreak://open/${entry.token}")),
            PendingIntent.FLAG_IMMUTABLE,
        )
        fun action(name: String, label: String): Notification.Action {
            val intent = Intent(this, AlarmReceiver::class.java)
                .setData(Uri.parse("daybreak://$name/${entry.token}"))
            val send = PendingIntent.getBroadcast(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
            return Notification.Action.Builder(null, label, send).build()
        }
        return Notification.Builder(this, AlarmStore.CHANNEL)
            .setSmallIcon(R.drawable.ic_alarm)
            .setContentTitle(store.label(entry))
            .setContentText(when {
                quiet -> "Temporarily muted · Tap to finish"
                entry.challenge -> "Open your wake-up challenge"
                else -> "Alarm ringing"
            })
            .setOnlyAlertOnce(showing == entry.token)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setOngoing(true)
            .apply {
                if (Build.VERSION.SDK_INT >= 31) {
                    setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
                }
                if (!quiet && store.fullScreen) setFullScreenIntent(open, true)
                if (entry.canSnooze) addAction(action("snooze", "Snooze ${entry.snoozeMinutes} min"))
                if (entry.challenge) addAction(Notification.Action.Builder(null, "Start challenge", open).build())
                else addAction(action("finish", "Dismiss"))
            }.build()
    }
}

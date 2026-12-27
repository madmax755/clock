package com.maxkendall.daybreak

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.KeyEvent
import kotlin.math.roundToInt

internal fun KeyEvent.isAlarmVolumeKey() = keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
    keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_MUTE

internal fun alarmIndex(percent: Int, maximum: Int): Int =
    (maximum * percent.coerceIn(10, 100) / 100f).roundToInt().coerceAtLeast(1)

internal fun rampGain(start: Int, target: Int, elapsed: Long): Float {
    val floor = start.toFloat() / target
    return floor + (1f - floor) * (elapsed / 30_000f).coerceIn(0f, 1f)
}

internal class AlarmAudio(private val context: Context) {
    private val audio = context.getSystemService(AudioManager::class.java)
    @Suppress("DEPRECATION")
    private val vibrator = context.getSystemService(Vibrator::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(attributes)
        .build()
    private var vibrating = false

    private var savedVolume: Int? = null
    private var floor = 20
    private var target = 70

    private fun holdVolume() {
        val stream = AudioManager.STREAM_ALARM
        if (audio.isVolumeFixed) return
        try {
            val level = alarmIndex(target, audio.getStreamMaxVolume(stream))
            val current = audio.getStreamVolume(stream)
            if (savedVolume == null) savedVolume = current
            if (current != level) audio.setStreamVolume(stream, level, 0)
        } catch (_: SecurityException) {
            // System audio policies take precedence. Keep playing at the allowed level.
            return
        }
        handler.postDelayed(::holdVolume, 500)
    }

    fun play(sound: String, vibrate: Boolean = false, fade: Boolean = false, preview: Boolean = false, pattern: String = "double", volume: Int = 70, fadeStart: Int = 20) {
        stop()
        if (sound == "stop") return
        target = volume
        floor = fadeStart
        if (!preview) holdVolume()
        audio.requestAudioFocus(focus)
        if (vibrate) vibrate(pattern)
        prepare(sound, fade, preview)
        if (preview) handler.postDelayed(::stop, 6000)
    }

    @Suppress("DEPRECATION")
    private fun vibrate(pattern: String = "double") {
        val beats = when (pattern) {
            "steady" -> longArrayOf(0, 900, 900)
            "quick" -> longArrayOf(0, 200, 150, 200, 150, 200, 700)
            else -> longArrayOf(0, 500, 250, 350, 1200)
        }
        vibrating = true
        vibrator.vibrate(
            VibrationEffect.createWaveform(beats, 0),
            attributes,
        )
    }

    private fun prepare(sound: String, fade: Boolean, preview: Boolean) {
        val uri: Uri = when (sound) {
            "dawn" -> Uri.parse("android.resource://${context.packageName}/${R.raw.dawn}")
            "pulse" -> Uri.parse("android.resource://${context.packageName}/${R.raw.pulse}")
            else -> if (sound.startsWith("content://")) Uri.parse(sound)
                    else RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        }
        val next = MediaPlayer()
        player = next
        fun fallback() {
            if (player !== next) return
            next.release()
            player = null
            if (sound != "dawn") prepare("dawn", fade, preview)
            else if (!preview && !vibrating) vibrate()
        }
        next.setOnErrorListener { _, _, _ -> fallback(); true }
        next.setOnPreparedListener {
            if (player !== next) return@setOnPreparedListener
            next.isLooping = !preview
            if (fade) {
                val start = SystemClock.elapsedRealtime()
                fun ramp() {
                    if (player !== next) return
                    val volume = rampGain(floor, target, SystemClock.elapsedRealtime() - start)
                    next.setVolume(volume, volume)
                    if (volume < 1f) handler.postDelayed(::ramp, 250)
                }
                ramp()
            }
            next.start()
        }
        try {
            next.setAudioAttributes(attributes)
            next.setWakeMode(context, PowerManager.PARTIAL_WAKE_LOCK)
            next.setDataSource(context, uri)
            next.prepareAsync()
        } catch (_: Exception) {
            fallback()
        }
    }

    fun stop() {
        handler.removeCallbacksAndMessages(null)
        player?.release()
        player = null
        savedVolume?.let { previous ->
            runCatching { audio.setStreamVolume(AudioManager.STREAM_ALARM, previous, 0) }
        }
        savedVolume = null
        if (vibrating) vibrator.cancel()
        vibrating = false
        audio.abandonAudioFocusRequest(focus)
    }
}

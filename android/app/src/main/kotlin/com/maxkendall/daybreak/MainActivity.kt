package com.maxkendall.daybreak

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.view.KeyEvent
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.provider.AlarmClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val store by lazy { AlarmStore(this) }
    private val protection by lazy { UninstallProtection(this) }
    private val preview by lazy { AlarmAudio(this) }
    private val adminRequest = 503
    private var pendingAdmin: MethodChannel.Result? = null
    private var pendingPermission: MethodChannel.Result? = null
    private lateinit var channel: MethodChannel
    private val changed = {
        if (store.active.isNotEmpty()) preview.stop()
        channel.invokeMethod("changed", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "daybreak/alarms")
        AlarmStore.flutterListener = changed
        store.onOpen()
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "status" -> return@setMethodCallHandler result.success(
                        store.status() + ("admin" to runCatching { protection.status() }.getOrDefault("unavailable")),
                    )
                    "setAdmin" -> {
                        val intent = protection.setEnabled(requireNotNull(call.argument<Boolean>("enabled")))
                        if (intent != null) {
                            check(pendingAdmin == null) { "Device Admin setup is already open." }
                            pendingAdmin = result
                            try {
                                startActivityForResult(intent, adminRequest)
                            } catch (e: Exception) {
                                pendingAdmin = null
                                throw e
                            }
                            return@setMethodCallHandler
                        }
                    }
                    "clockBackup" -> clockBackup(
                        requireNotNull(call.argument<Int>("hour")),
                        requireNotNull(call.argument<Int>("minute")),
                        requireNotNull(call.argument<List<Int>>("days")),
                    )
                    "acknowledgeRecovery" -> store.acknowledgeRecovery()
                    "request" -> return@setMethodCallHandler request(result)
                    "settings" -> openSettings(call.argument<String>("kind"))
                    "schedule" -> store.schedule(call.arguments as Map<*, *>)
                    "cancel" -> store.cancel(requireNotNull(call.argument<String>("id")))
                    "tones" -> return@setMethodCallHandler result.success(deviceTones())
                    "preview" -> preview.play(requireNotNull(call.argument<String>("sound")), preview = true)
                    "quiet", "silence", "snooze", "finish" -> store.action(
                        requireNotNull(call.argument<String>("id")),
                        requireNotNull(call.argument<String>("occurrence")), call.method,
                    )
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            } catch (e: Exception) {
                result.error("alarm_error", e.message ?: "Alarm action failed", null)
            }
        }
    }

    @Deprecated("FlutterActivity uses the platform activity result callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != adminRequest || pendingAdmin == null) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        // Flutter refreshes isAdminActive after the system screen returns.
        val reply = pendingAdmin
        pendingAdmin = null
        reply?.success(null)
    }

    override fun onResume() {
        super.onResume()
        if (::channel.isInitialized) changed()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.isAlarmVolumeKey() && store.active.isNotEmpty()) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onStop() {
        preview.stop()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (AlarmStore.flutterListener === changed) AlarmStore.flutterListener = null
        channel.setMethodCallHandler(null)
        pendingAdmin?.success(null)
        pendingAdmin = null
        pendingPermission?.success(false)
        pendingPermission = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // The receiving app owns this alarm. Android doesn't report whether
    // the user saved it, so never mark it as a confirmed Daybreak alarm.
    private fun clockBackup(hour: Int, minute: Int, days: List<Int>) {
        require(hour in 0..23 && minute in 0..59 && days.all { it in 1..7 })
        val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
            putExtra(AlarmClock.EXTRA_HOUR, hour)
            putExtra(AlarmClock.EXTRA_MINUTES, minute)
            putExtra(AlarmClock.EXTRA_MESSAGE, "Daybreak backup")
            putExtra(AlarmClock.EXTRA_SKIP_UI, false)
            if (days.isNotEmpty()) putIntegerArrayListExtra(AlarmClock.EXTRA_DAYS, ArrayList(days))
        }
        try {
            startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            error("No compatible clock found. Set this alarm manually in another clock app.")
        }
    }

    private fun request(result: MethodChannel.Result) {
        if (!store.authorized) {
            openSettings("exact")
            result.success(false)
        } else if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            check(pendingPermission == null) { "A permission request is already open." }
            pendingPermission = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 502)
        } else {
            result.success(store.notifications)
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 502) {
            pendingPermission?.success(store.authorized && store.notifications)
            pendingPermission = null
        }
    }

    private fun deviceTones(): Map<String, String> {
        val manager = RingtoneManager(applicationContext).apply { setType(RingtoneManager.TYPE_ALARM) }
        return buildMap {
            manager.cursor.use { cursor ->
                while (cursor.moveToNext()) {
                    val uri = manager.getRingtoneUri(cursor.position) ?: continue
                    val title = cursor.getString(RingtoneManager.TITLE_COLUMN_INDEX) ?: continue
                    if (uri.scheme == "content") put(uri.toString(), title)
                }
            }
        }
    }

    private fun openSettings(kind: String?) {
        val uri = Uri.parse("package:$packageName")
        val app = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri)
        val target = when {
            kind == "exact" && Build.VERSION.SDK_INT >= 31 ->
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, uri)
            kind == "fullScreen" && Build.VERSION.SDK_INT >= 34 ->
                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, uri)
            kind == "notifications" || kind == "fullScreen" ->
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            kind == "security" -> Intent(Settings.ACTION_SECURITY_SETTINGS)
            kind == "sound" -> Intent(Settings.ACTION_SOUND_SETTINGS)
            else -> app
        }
        runCatching { startActivity(target) }.getOrElse { startActivity(app) }
    }
}

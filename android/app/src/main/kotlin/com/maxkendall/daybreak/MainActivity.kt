package com.maxkendall.daybreak

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val store by lazy { AlarmStore(this) }
    private val preview by lazy { AlarmAudio(this) }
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
        store.restore(null)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "status" -> return@setMethodCallHandler result.success(store.status())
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

    override fun onResume() {
        super.onResume()
        if (::channel.isInitialized) changed()
    }

    override fun onStop() {
        preview.stop()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (AlarmStore.flutterListener === changed) AlarmStore.flutterListener = null
        channel.setMethodCallHandler(null)
        pendingPermission?.success(false)
        pendingPermission = null
        super.cleanUpFlutterEngine(flutterEngine)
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
            kind == "sound" -> Intent(Settings.ACTION_SOUND_SETTINGS)
            else -> app
        }
        runCatching { startActivity(target) }.getOrElse { startActivity(app) }
    }
}

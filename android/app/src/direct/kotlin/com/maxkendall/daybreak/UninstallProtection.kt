package com.maxkendall.daybreak

import android.app.Activity
import android.app.admin.DeviceAdminReceiver
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager

// No policies, custom deactivation handling or interceptors. Android owns
// activation and removal, even when Daybreak isn't running.
class DaybreakAdmin : DeviceAdminReceiver()

internal class UninstallProtection(private val activity: Activity) {
    private val manager = activity.getSystemService(DevicePolicyManager::class.java)
    private val component = ComponentName(activity, DaybreakAdmin::class.java)

    fun status(): String {
        if (manager == null || !activity.packageManager.hasSystemFeature(PackageManager.FEATURE_DEVICE_ADMIN)) {
            return "unavailable"
        }
        return if (manager.isAdminActive(component)) "on" else "off"
    }

    fun setEnabled(enabled: Boolean): Intent? {
        val state = status()
        check(state != "unavailable") { "This phone does not support Device Admin." }
        if (enabled && state == "off") {
            return Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, component)
                putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, activity.getString(R.string.admin_description))
            }
        } else if (!enabled && state == "on") {
            checkNotNull(manager).removeActiveAdmin(component)
        }
        return null
    }
}

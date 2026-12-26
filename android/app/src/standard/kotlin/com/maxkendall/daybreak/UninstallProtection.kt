package com.maxkendall.daybreak

import android.app.Activity

@Suppress("UNUSED_PARAMETER")
internal class UninstallProtection(activity: Activity) {
    fun status() = "absent"
    fun setEnabled(enabled: Boolean): Unit = error("Unavailable in this build.")
}

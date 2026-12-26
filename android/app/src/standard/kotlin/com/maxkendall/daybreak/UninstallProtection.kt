package com.maxkendall.daybreak

import android.app.Activity
import android.content.Intent

@Suppress("UNUSED_PARAMETER")
internal class UninstallProtection(activity: Activity) {
    fun status() = "absent"
    fun setEnabled(enabled: Boolean): Intent? = error("Unavailable in this build.")
}

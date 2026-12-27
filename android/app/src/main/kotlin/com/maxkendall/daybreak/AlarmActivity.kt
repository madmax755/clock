package com.maxkendall.daybreak

import android.app.Activity
import android.app.KeyguardManager
import android.content.Intent
import android.view.KeyEvent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextClock
import android.widget.TextView
import android.widget.Toast

/** A tiny, direct-boot-safe surface. Never expose the normal Flutter app over the keyguard. */
class AlarmActivity : Activity() {
    private val store by lazy { AlarmStore(this) }
    private val guard by lazy { getSystemService(KeyguardManager::class.java) }
    private val changed: () -> Unit = { render() }
    private val ivory = Color.rgb(255, 251, 248)
    private val peach = Color.rgb(255, 183, 145)
    private val navy = Color.rgb(19, 20, 34)
    private val card = Color.rgb(44, 44, 64)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun onStart() {
        super.onStart()
        AlarmStore.lockListener = changed
        render()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.isAlarmVolumeKey() && store.active.isNotEmpty()) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onStop() {
        if (AlarmStore.lockListener === changed) AlarmStore.lockListener = null
        super.onStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        render()
    }

    private fun openApp() {
        startActivity(Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))
        finish()
    }

    private fun unlock() {
        if (!guard.isKeyguardLocked) return openApp()
        guard.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
            override fun onDismissSucceeded() = openApp()
        })
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private fun render() {
        val queue = store.active
        val current = queue.firstOrNull { it.token == intent.data?.lastPathSegment } ?: queue.firstOrNull()
        if (current == null) {
            finish()
            return
        }
        if (!guard.isKeyguardLocked) return openApp()

        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(28), dp(64), dp(28), dp(48))
        }

        fun action(name: String) {
            runCatching { store.action(current.id, current.occurrence, name) }
                .onFailure { Toast.makeText(this, it.message, Toast.LENGTH_LONG).show() }
        }
        fun button(label: String, primary: Boolean = false, click: () -> Unit) {
            val button = Button(this).apply {
                text = label
                isAllCaps = false
                textSize = 18f
                minHeight = dp(64)
                setPadding(dp(12), dp(14), dp(12), dp(14))
                setTextColor(if (primary) navy else ivory)
                background = GradientDrawable().apply {
                    cornerRadius = dp(24).toFloat()
                    setColor(if (primary) peach else card)
                }
                setOnClickListener { click() }
            }
            content.addView(button, LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = dp(14) })
        }

        content.addView(TextView(this).apply {
            text = if (current.isBackup) "DAYBREAK  ·  BACKUP" else "DAYBREAK  ·  ALARM"
            letterSpacing = 0.13f
            setTextColor(peach)
            textSize = 14f
        })
        content.addView(TextClock(this).apply {
            textSize = 58f
            gravity = Gravity.CENTER
            setTextColor(ivory)
            setPadding(0, dp(18), 0, dp(40))
            typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
        })
        if (current.challenge) {
            button("Unlock for challenge", true) { unlock() }
        } else {
            button("Dismiss", true) { action("finish") }
        }
        if (current.canSnooze) {
            button("Snooze ${current.snoozeMinutes} min") { action("snooze") }
        }
        if (current.quietUntil > System.currentTimeMillis()) {
            content.addView(android.widget.Chronometer(this).apply {
                isCountDown = true
                base = android.os.SystemClock.elapsedRealtime() + current.quietUntil - System.currentTimeMillis()
                format = "Sound resumes in %s"
                setTextColor(peach)
                textSize = 18f
                start()
            })
        } else if (current.challenge && !current.muteUsed && current.muteSeconds > 0) {
            button("Mute once · ${current.muteSeconds}s") { action("silence") }
        }
        setContentView(ScrollView(this).apply {
            isFillViewport = true
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(Color.rgb(55, 57, 100), navy, navy),
            )
            addView(content)
        })
    }
}

package com.pouchai.pouchai

import android.animation.ObjectAnimator
import android.animation.PropertyValuesHolder
import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.animation.AccelerateDecelerateInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

/** Full-screen alarm that shows over the lock screen when the destination is near. */
class AlarmActivity : Activity() {

    companion object {
        private var current: WeakReference<AlarmActivity>? = null
        fun closeIfOpen() { current?.get()?.finish() }
    }

    private var en = false
    private fun t(bn: String, enText: String) = if (en) enText else bn

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        current = WeakReference(this)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            // Deliberately NOT dismissing the keyguard: that would pop the PIN prompt over the
            // alarm. The alarm shows on top of the lock screen and can be stopped without unlocking.
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.statusBarColor = Color.parseColor("#1A1036")
        window.navigationBarColor = Color.parseColor("#1A1036")

        en = intent.getStringExtra(TrackingService.EXTRA_LANG) == "en"
        val name = intent.getStringExtra(TrackingService.EXTRA_NAME) ?: t("গন্তব্য", "Destination")
        setContentView(buildUi(name))
    }

    private fun buildUi(name: String): View {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#1A1036"))
        }

        // Pulsing rings
        val pulseHolder = FrameLayout(this)
        for (i in 0 until 3) {
            val ring = View(this).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor("#336C4DFF"))
                }
            }
            pulseHolder.addView(ring, FrameLayout.LayoutParams(dp(220), dp(220), Gravity.CENTER))
            ObjectAnimator.ofPropertyValuesHolder(
                ring,
                PropertyValuesHolder.ofFloat(View.SCALE_X, 0.5f, 1.6f),
                PropertyValuesHolder.ofFloat(View.SCALE_Y, 0.5f, 1.6f),
                PropertyValuesHolder.ofFloat(View.ALPHA, 0.9f, 0f),
            ).apply {
                duration = 2400
                startDelay = i * 800L
                repeatCount = ObjectAnimator.INFINITE
                interpolator = AccelerateDecelerateInterpolator()
                start()
            }
        }
        val core = TextView(this).apply {
            text = "🚏"
            textSize = 64f
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#6C4DFF"))
            }
        }
        pulseHolder.addView(core, FrameLayout.LayoutParams(dp(150), dp(150), Gravity.CENTER))

        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(28), dp(80), dp(28), dp(56))
        }
        column.addView(TextView(this).apply {
            text = t("জেগে উঠুন!", "WAKE UP!")
            setTextColor(Color.parseColor("#B9A8FF"))
            textSize = 16f
            letterSpacing = 0.2f
            gravity = Gravity.CENTER
        })
        column.addView(TextView(this).apply {
            text = t("গন্তব্যের কাছে চলে এসেছেন", "You're near your stop")
            setTextColor(Color.WHITE)
            textSize = 28f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(0, dp(10), 0, dp(8))
        })
        column.addView(TextView(this).apply {
            text = "📍 $name"
            setTextColor(Color.parseColor("#E6E0FF"))
            textSize = 17f
            gravity = Gravity.CENTER
            maxLines = 2
        })
        column.addView(pulseHolder, LinearLayout.LayoutParams(dp(340), 0, 1f))

        val stop = TextView(this).apply {
            text = t("অ্যালার্ম বন্ধ করুন", "Stop alarm")
            setTextColor(Color.parseColor("#1A1036"))
            textSize = 18f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                cornerRadius = dp(32).toFloat()
                setColor(Color.WHITE)
            }
            setOnClickListener {
                TrackingService.send(this@AlarmActivity, TrackingService.ACTION_DISMISS)
                finish()
            }
        }
        column.addView(stop, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(64)))
        column.addView(TextView(this).apply {
            text = t("ব্যাগ নিন, নামার প্রস্তুতি নিন 🎒", "Grab your bag and get ready 🎒")
            setTextColor(Color.parseColor("#9C93C9"))
            textSize = 14f
            gravity = Gravity.CENTER
            setPadding(0, dp(16), 0, 0)
        })

        root.addView(column, FrameLayout.LayoutParams(-1, -1))
        return root
    }

    @Deprecated("Back must not silently dismiss the alarm")
    override fun onBackPressed() { /* ignore — user must press the stop button */ }

    override fun onDestroy() {
        if (current?.get() === this) current = null
        super.onDestroy()
    }
}

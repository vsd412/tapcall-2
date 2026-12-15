package org.motionstudy.live

import android.app.Activity
import android.content.Intent
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.widget.*
import java.text.SimpleDateFormat
import java.util.Locale

class LiveActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var verdict: TextView
    private lateinit var reading: TextView
    private lateinit var detail: TextView
    private lateinit var info: TextView
    private lateinit var tone: Switch
    private lateinit var silent: Switch
    private lateinit var sync: TextView
    private var autoHide = false
    private var painting = false
    private val mint = 0xff56e8c5.toInt()
    private val light = 0xfff2f7fc.toInt()
    private val soft = 0xffb2c3d3.toInt()
    private val ink = 0xff0a111c.toInt()


    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        fun dp(n: Int) = (n * resources.displayMetrics.density).toInt()
        val scroll = ScrollView(this).apply {
            setBackgroundColor(ink)
            fitsSystemWindows = true
            isFillViewport = true
        }
        val stack = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(22),dp(16),dp(22),dp(20))
        }
        scroll.addView(stack)
        fun panel(color: Int) = GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(20).toFloat()
        }
        fun label(size: Int, color: Int, container: LinearLayout = stack, bold: Boolean = false) =
            TextView(this).apply {
                textSize = size.toFloat()
                setTextColor(color)
                if (bold) setTypeface(typeface, Typeface.BOLD)
                setPadding(0, dp(4), 0, dp(4))
                container.addView(this, -1, -2)
            }
        fun button(title: Int, bright: Boolean, action: () -> Unit) = Button(this).apply {
            setText(title)
            isAllCaps = false
            textSize = 18f
            setTextColor(if (bright) ink else light)
            background = panel(if (bright) mint else 0xff233649.toInt())
            setOnClickListener { action() }
            stack.addView(this, LinearLayout.LayoutParams(-1,dp(52)).apply { topMargin=dp(9) })
        }
        status = label(16, mint, bold=true)
        label(28, light, bold=true).setText(R.string.head)
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = panel(0xff122437.toInt())
            setPadding(dp(20),dp(16),dp(20),dp(16))
        }
        stack.addView(card, LinearLayout.LayoutParams(-1,-2).apply {
            topMargin=dp(18)
            bottomMargin=dp(12)
        })
        verdict = label(28,mint,card,true)
        reading = label(20,light,card,true)
        detail = label(16,soft,card)
        info = label(16,soft,card)
        fun toggle(title: Int) = Switch(this).apply {
            setText(title)
            setTextColor(light)
            textSize = 18f
            stack.addView(this,-1,dp(50))
        }
        tone = toggle(R.string.tone)
        tone.setOnCheckedChangeListener { _, checked ->
            if (!painting) LiveService.current?.control(if (checked) 'T' else 't')
        }
        silent = toggle(R.string.silent)
        silent.isEnabled = false
        sync = label(15,soft)
        button(R.string.back,true) { moveTaskToBack(true) }
        button(R.string.stop,false) {
            stopService(Intent(this,LiveService::class.java))
            finish()
        }
        setContentView(scroll)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    private val refresh = { render() }

    override fun onResume() {
        super.onResume()
        LiveService.observer = refresh
        if (intent.action == "org.motionstudy.live.CONNECT") {
            intent.action = Intent.ACTION_MAIN
            autoHide = true
            startForegroundService(Intent(this,LiveService::class.java))
        }
        render()
    }

    override fun onPause() {
        if (LiveService.observer === refresh) LiveService.observer = null
        super.onPause()
    }

    private val clock = SimpleDateFormat("MM-dd HH:mm:ss", Locale.US)
    private fun render() {
        val service = LiveService.current?.takeIf { it.connected }
        val f = service?.frame
        val hit = service?.last
        val readingNow = f?.reading
        painting = true
        tone.isEnabled = service != null
        tone.isChecked = service?.tone == true
        silent.isChecked = service?.shadow?.silent ?: true
        painting = false
        sync.setText(when (service?.shadow?.status) {
            1 -> if (silent.isChecked) R.string.synced else R.string.armed
            2 -> R.string.local_only
            3 -> R.string.unavailable
            4 -> R.string.pending
            else -> R.string.syncing
        })
        status.setText(if (service != null) R.string.connected else R.string.usb)
        val accepted = f?.reason == 0
        verdict.setTextColor(if (accepted) 0xffffb77c.toInt() else mint)
        verdict.setText(when {
            service == null -> R.string.link
            readingNow == null -> R.string.warm
            accepted -> R.string.yes
            f.reason > 0 -> R.string.filtered
            else -> R.string.no
        })
        reading.text = when {
            service == null -> getString(R.string.hint)
            readingNow == null -> getString(R.string.progress_samples, f?.number ?: 0L)
            else -> getString(R.string.score,
                if (f.gate) String.format(Locale.US,"%.3f",readingNow.score) else "—",
                String.format(Locale.US,"%.2f",service.threshold))
        }
        detail.text = hit?.let { getString(R.string.last,clock.format(java.util.Date(it.at))) }
            ?: getString(R.string.last,"—")
        info.text = hit?.let { String.format(Locale.US,"v2  %.3f   ·   %.2f g   ·   %.1f°",
            it.score,it.impact,it.tilt) } ?: getString(R.string.background)
        if (autoHide && f != null) {
            autoHide = false
            moveTaskToBack(true)
        }
    }
}

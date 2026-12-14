package org.motionstudy.live

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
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
    private lateinit var help: Switch
    private lateinit var options: LinearLayout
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
        fun button(title: Int, bright: Boolean, parent: LinearLayout = stack, action: () -> Unit) = Button(this).apply {
            setText(title)
            isAllCaps = false
            textSize = 18f
            setTextColor(if (bright) ink else light)
            background = panel(if (bright) mint else 0xff233649.toInt())
            setOnClickListener { action() }
            parent.addView(this, LinearLayout.LayoutParams(-1,dp(52)).apply { topMargin=dp(9) })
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
        fun toggle(title: Int, on: Char, off: Char) = Switch(this).apply {
            setText(title)
            setTextColor(light)
            textSize = 18f
            setOnCheckedChangeListener { _, checked ->
                if (!painting) {
                    LiveService.current?.control(if (checked) on else off)
                    if (checked && on == 'A' && Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)
                            != PackageManager.PERMISSION_GRANTED)
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),1)
                }
            }
            stack.addView(this, -1, dp(50))
        }
        tone = toggle(R.string.tone,'T','t')
        help = toggle(R.string.help,'A','a')
        label(14,soft).setText(R.string.manual)
        options = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        stack.addView(options,-1,-2)
        button(R.string.dial,false,options) { offer(Intent(Intent.ACTION_DIAL,Uri.parse("tel:"))) }
        button(R.string.sms,false,options) {
            offer(Intent(Intent.ACTION_SENDTO,Uri.parse("smsto:"))
                .putExtra("sms_body",getString(R.string.message)))
        }
        button(R.string.sos,false,options) {
            val share = Intent(Intent.ACTION_SEND).setType("text/plain")
                .putExtra(Intent.EXTRA_TEXT,getString(R.string.message))
            offer(Intent.createChooser(share,getString(R.string.sos)))
        }
        button(R.string.back,true) { moveTaskToBack(true) }
        button(R.string.stop,false) {
            stopService(Intent(this,LiveService::class.java))
            finish()
        }
        setContentView(scroll)
    }

    // The socket has no command for placing a call or sending a message.
    private fun offer(intent: Intent) {
        val service = LiveService.current ?: return
        if (!service.connected || !service.help || service.last == null) return
        try { startActivity(intent) }
        catch (_: android.content.ActivityNotFoundException) {
            Toast.makeText(this,R.string.unavailable,Toast.LENGTH_LONG).show()
        }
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
        help.isEnabled = service != null
        tone.isChecked = service?.tone == true
        help.isChecked = service?.help == true
        painting = false
        options.visibility = if (help.isChecked && hit != null) View.VISIBLE else View.GONE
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

package org.motionstudy.live

import android.app.Activity
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.hardware.*
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Bundle
import android.os.SystemClock
import android.view.Gravity
import android.view.WindowManager
import android.widget.*
import java.util.Locale
import kotlin.math.sqrt

class LiveActivity : Activity(), SensorEventListener {
    private val engine = LiveDetector()
    private val sensors by lazy { getSystemService(SensorManager::class.java) }
    private var client: UsbStream.Client? = null
    private var tone: ToneGenerator? = null
    private lateinit var status: TextView
    private lateinit var verdict: TextView
    private lateinit var reading: TextView
    private lateinit var detail: TextView
    private lateinit var info: TextView
    private lateinit var audio: TextView
    private lateinit var again: Button
    private lateinit var mute: Switch
    private val mint = 0xff56e8c5.toInt()
    private val light = 0xfff2f7fc.toInt()
    private val soft = 0xffb2c3d3.toInt()
    private val ink = 0xff0a111c.toInt()
    private var lastPaint = 0L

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
            setPadding(dp(24),dp(16),dp(24),dp(20))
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
            stack.addView(this, LinearLayout.LayoutParams(-1,dp(56)).apply { topMargin=dp(12) })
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
        verdict = label(32,mint,card,true)
        reading = label(22,light,card,true)
        detail = label(16,soft,card)
        info = label(16,soft,card)
        mute = Switch(this).apply {
            setText(R.string.mute)
            setTextColor(light)
            textSize = 20f
            isChecked = true
            setOnCheckedChangeListener { _, silent ->
                audio.setText(if (silent) R.string.muted else R.string.sound)
                if (silent) tone?.stopTone()
            }
            stack.addView(this, -1, dp(52))
        }
        audio = label(16,soft)
        again = button(R.string.again,true) { reset() }
        button(R.string.stop,false) { finish() }
        label(15,soft).apply {
            setPadding(0,dp(18),0,dp(4))
            setText(R.string.safe)
        }
        setContentView(scroll)
        idle()
    }

    private fun idle() {
        engine.reset(0.8)
        status.setText(R.string.usb)
        verdict.setTextColor(mint)
        verdict.setText(R.string.link)
        reading.text = ""
        detail.setText(R.string.hint)
        info.text = ""
        mute.isChecked = true
        mute.isEnabled = false
        audio.setText(R.string.muted)
        again.isEnabled = false
        again.alpha = 0.4f
    }

    private fun reset(limit: Double = engine.threshold) {
        engine.reset(limit)
        lastPaint = 0L
        tone?.stopTone()
    }

    internal fun unavailable() {
        detail.setText(R.string.fail)
    }

    internal fun attach(connection: UsbStream.Client) {
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER, true)
            ?: sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER, false)
        if (sensor == null || !sensors.registerListener(this, sensor, 20000, 0)) {
            connection.close()
            unavailable()
            return
        }
        client = connection
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        status.setText(R.string.connected)
        mute.isChecked = true
        mute.isEnabled = true
        again.isEnabled = true
        again.alpha = 1f
        reset(0.8)
    }

    internal fun detach(connection: UsbStream.Client) {
        if (client !== connection) return
        client = null
        sensors.unregisterListener(this)
        connection.close()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        tone?.release()
        tone = null
        idle()
    }

    internal fun command(connection: UsbStream.Client, code: Char) {
        if (client !== connection) return
        when (code) {
            'R' -> reset()
            'L' -> reset(0.65)
            'M' -> reset(0.8)
            'H' -> reset(0.9)
            'S', 'B' -> mute.isChecked = code == 'S'
        }
    }

    override fun onResume() {
        super.onResume()
        UsbStream.listen(this)
    }

    override fun onPause() {
        UsbStream.leave(this)
        client?.let { detach(it) }
        super.onPause()
    }

    override fun onSensorChanged(e: SensorEvent) {
        val target = client ?: return
        if (!target.open) return
        val now = SystemClock.elapsedRealtime()
        engine.accept(e.timestamp,now,e.values) { frame ->
            target.send(frame.wire(mute.isChecked,engine.threshold))
            if (frame.alert && !mute.isChecked) {
                runCatching {
                    if (tone == null) tone = ToneGenerator(AudioManager.STREAM_MUSIC, 48)
                    tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 220)
                }
            }
            if (frame.alert || frame.number == 1L || now-lastPaint >= 80) {
                lastPaint = now
                paint(frame)
            }
        }
    }

    private fun paint(f: LiveDetector.Frame) {
        val cooling = f.remainingMs > 0
        verdict.setTextColor(if (cooling) 0xffffb77c.toInt() else mint)
        verdict.setText(when {
            f.remainingMs >= 58_000 -> R.string.yes
            cooling -> R.string.prior
            f.reading == null -> R.string.warm
            else -> R.string.no
        })
        fun fmt(value: Double) = String.format(Locale.US,"%.3f",value)
        val score = if (f.gate) fmt(f.reading!!.score) else "—"
        reading.text = getString(R.string.score, score)
        val threshold = String.format(Locale.US,"%.2f",engine.threshold)
        detail.text = if (f.reading == null) getString(R.string.progress_samples, f.number) else
            getString(if (f.gate) R.string.limit else R.string.gate, threshold)
        val state = if (cooling) getString(R.string.cool) + " " + (f.remainingMs+999)/1000 + " s"
                    else getString(R.string.events) + " " + f.count
        info.text = getString(R.string.magnitude, fmt(sqrt(f.axes.sumOf { it*it })), state)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
